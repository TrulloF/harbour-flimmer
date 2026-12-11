/*
 * Android hardware video decoding on Sailfish OS through droidmedia.
 *
 * Decoders h264_droid, hevc_droid and vp9_droid hand the compressed stream
 * to the device's Codec2/OMX decoders (via libdroidmedia, loaded with
 * libhybris) and return the decoded pictures as software frames (I420 or
 * NV12). mpv lists them as hwdec "droidmedia-copy".
 *
 * Only 8-bit 4:2:0 streams are accepted; everything else fails in init, so
 * the caller falls back to the software decoders. Every wait has a time
 * limit: a stuck hardware decoder turns into an error instead of a hang.
 *
 * This file is part of Flimmer and is copied into libavcodec when the
 * bundled FFmpeg is built (see 3rdparty/build-deps.sh). LGPL-2.1-or-later,
 * like FFmpeg.
 */

#include <pthread.h>
#include <string.h>
#include <time.h>

#include "libavutil/buffer.h"
#include "libavutil/common.h"
#include "libavutil/imgutils.h"
#include "libavutil/mem.h"
#include "libavutil/pixdesc.h"

#include "avcodec.h"
#include "codec_internal.h"
#include "decode.h"

#include "droidglue.h"

#define MAX_IN_FLIGHT   8    /* input buffers handed to droidmedia, not yet released */
#define MAX_OUT         24   /* decoded frames waiting to be returned */
#define STALL_TIMEOUT   5000 /* ms without progress before giving up */
#define DRAIN_TIMEOUT   3000 /* ms to wait for end of stream when draining */

/* shared with the input buffer release callbacks, which may in theory come
 * late; reference counted so it outlives the decoder context if needed */
typedef struct DroidShared {
    pthread_mutex_t lock;
    pthread_cond_t cond;
    int in_flight;
    int refs;
} DroidShared;

typedef struct DroidInput {
    AVBufferRef *ref;
    DroidShared *sh;
} DroidInput;

typedef struct DroidDecContext {
    DroidMediaCodec *codec;
    DroidShared *sh;            /* lock + cond also guard the fields below */

    AVFrame *out[MAX_OUT];
    int out_head, out_count;
    int eos;                    /* decoder signalled end of stream */
    int error;                  /* AVERROR code from a callback */
    int shutdown;               /* codec is being stopped: callbacks must not block */
    int draining;               /* drain requested */
    int queued;                 /* packets queued since (re)creation */
    int need_keyframe;

    /* output geometry, written by size_changed on the codec thread */
    enum AVPixelFormat pix_fmt;
    int width, height;          /* visible size */
    int stride, slice_height;
    int crop_left, crop_top;
    AVBufferPool *pool;
    int pool_size;
    int linesize[3];

    const char *mime;
    AVPacket *pkt;
} DroidDecContext;

static int64_t now_ms(void)
{
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (int64_t)ts.tv_sec * 1000 + ts.tv_nsec / 1000000;
}

static void timed_wait(DroidShared *sh, int ms)
{
    struct timespec until;
    clock_gettime(CLOCK_REALTIME, &until);
    until.tv_nsec += (long)ms * 1000000;
    until.tv_sec += until.tv_nsec / 1000000000;
    until.tv_nsec %= 1000000000;
    pthread_cond_timedwait(&sh->cond, &sh->lock, &until);
}

static void shared_unref(DroidShared *sh)
{
    int last;
    pthread_mutex_lock(&sh->lock);
    last = --sh->refs == 0;
    pthread_mutex_unlock(&sh->lock);
    if (last) {
        pthread_cond_destroy(&sh->cond);
        pthread_mutex_destroy(&sh->lock);
        av_free(sh);
    }
}

/* ---- callbacks (droidmedia codec thread) ------------------------------ */

static void input_ref(void *data) { (void)data; }

static void input_unref(void *data)
{
    DroidInput *in = data;
    DroidShared *sh = in->sh;
    av_buffer_unref(&in->ref);
    av_free(in);
    pthread_mutex_lock(&sh->lock);
    sh->in_flight--;
    pthread_cond_broadcast(&sh->cond);
    pthread_mutex_unlock(&sh->lock);
    shared_unref(sh);
}

static int on_size_changed(void *opaque, int32_t width, int32_t height)
{
    DroidDecContext *s = opaque;
    DroidMediaCodecMetaData md;
    DroidMediaRect crop;
    DroidMediaColourFormatConstants c;
    enum AVPixelFormat fmt = AV_PIX_FMT_NONE;

    memset(&md, 0, sizeof(md));
    memset(&crop, 0, sizeof(crop));
    droid_media_colour_format_constants_init(&c);
    droid_media_codec_get_output_info(s->codec, &md, &crop);

    if (md.hal_format == c.OMX_COLOR_FormatYUV420Planar
            || md.hal_format == c.OMX_COLOR_FormatYUV420PackedPlanar)
        fmt = AV_PIX_FMT_YUV420P;
    else if (md.hal_format == c.OMX_COLOR_FormatYUV420SemiPlanar)
        fmt = AV_PIX_FMT_NV12;

    pthread_mutex_lock(&s->sh->lock);
    if (fmt == AV_PIX_FMT_NONE) {
        s->error = AVERROR_PATCHWELCOME;
        pthread_cond_broadcast(&s->sh->cond);
        pthread_mutex_unlock(&s->sh->lock);
        return 0;
    }
    s->pix_fmt = fmt;
    if (crop.right > crop.left && crop.bottom > crop.top) {
        s->crop_left = crop.left & ~1;
        s->crop_top = crop.top & ~1;
        s->width = crop.right - crop.left;
        s->height = crop.bottom - crop.top;
    } else {
        s->crop_left = s->crop_top = 0;
        s->width = md.width > 0 ? md.width : width;
        s->height = md.height > 0 ? md.height : height;
    }
    /* the codec's buffer layout; 0 means tightly packed */
    s->stride = md.stride > 0 ? md.stride : (md.width > 0 ? md.width : width);
    s->slice_height = md.slice_height > 0 ? md.slice_height : (md.height > 0 ? md.height : height);

    s->linesize[0] = FFALIGN(s->width, 64);
    s->linesize[1] = fmt == AV_PIX_FMT_NV12 ? s->linesize[0] : FFALIGN((s->width + 1) / 2, 64);
    s->linesize[2] = fmt == AV_PIX_FMT_NV12 ? 0 : s->linesize[1];
    {
        int ch = (s->height + 1) / 2;
        int size = s->linesize[0] * s->height + s->linesize[1] * ch + s->linesize[2] * ch;
        if (size != s->pool_size) {
            av_buffer_pool_uninit(&s->pool); /* frames still out keep the old one alive */
            s->pool = av_buffer_pool_init(size + 64, NULL);
            s->pool_size = size;
        }
    }
    pthread_mutex_unlock(&s->sh->lock);
    return 0;
}

static void copy_plane(uint8_t *dst, int dst_stride, const uint8_t *src, int src_stride,
                       int bytes, int rows)
{
    for (int y = 0; y < rows; y++) {
        memcpy(dst, src, bytes);
        dst += dst_stride;
        src += src_stride;
    }
}

static void on_data(void *opaque, DroidMediaCodecData *enc)
{
    DroidDecContext *s = opaque;
    const uint8_t *src = enc->data.data;
    int stride = s->stride, slice = s->slice_height;
    int w = s->width, h = s->height, cw = (w + 1) / 2, ch = (h + 1) / 2;
    AVFrame *f;

    if (s->pix_fmt == AV_PIX_FMT_NONE || !s->pool || w <= 0 || h <= 0)
        return;
    /* some codecs report a padded layout they don't use: fall back to tight */
    if ((int64_t)stride * slice * 3 / 2 > enc->data.size) {
        stride = s->crop_left + w;
        slice = s->crop_top + h;
        if ((int64_t)stride * slice * 3 / 2 > enc->data.size)
            return;
    }

    f = av_frame_alloc();
    if (!f)
        return;
    f->buf[0] = av_buffer_pool_get(s->pool);
    if (!f->buf[0]) {
        av_frame_free(&f);
        return;
    }
    f->format = s->pix_fmt;
    f->width = w;
    f->height = h;
    f->linesize[0] = s->linesize[0];
    f->linesize[1] = s->linesize[1];
    f->linesize[2] = s->linesize[2];
    f->data[0] = f->buf[0]->data;
    f->data[1] = f->data[0] + f->linesize[0] * h;
    f->data[2] = s->pix_fmt == AV_PIX_FMT_NV12 ? NULL : f->data[1] + f->linesize[1] * ch;

    copy_plane(f->data[0], f->linesize[0], src + s->crop_top * stride + s->crop_left, stride, w, h);
    if (s->pix_fmt == AV_PIX_FMT_NV12) {
        const uint8_t *uv = src + stride * slice + (s->crop_top / 2) * stride + s->crop_left;
        copy_plane(f->data[1], f->linesize[1], uv, stride, cw * 2, ch);
    } else {
        int cstride = stride / 2;
        const uint8_t *u = src + stride * slice;
        const uint8_t *v = u + cstride * (slice / 2);
        int off = (s->crop_top / 2) * cstride + s->crop_left / 2;
        copy_plane(f->data[1], f->linesize[1], u + off, cstride, cw, ch);
        copy_plane(f->data[2], f->linesize[2], v + off, cstride, cw, ch);
    }
    f->pts = enc->ts / 1000; /* ns -> us, rescaled in receive_frame */

    pthread_mutex_lock(&s->sh->lock);
    /* back-pressure: the caller is not taking frames (paused, slow) */
    while (s->out_count >= MAX_OUT && !s->shutdown)
        timed_wait(s->sh, 100);
    if (s->shutdown) {
        pthread_mutex_unlock(&s->sh->lock);
        av_frame_free(&f);
        return;
    }
    s->out[(s->out_head + s->out_count) % MAX_OUT] = f;
    s->out_count++;
    pthread_cond_broadcast(&s->sh->cond);
    pthread_mutex_unlock(&s->sh->lock);
}

static void on_eos(void *opaque)
{
    DroidDecContext *s = opaque;
    pthread_mutex_lock(&s->sh->lock);
    s->eos = 1;
    pthread_cond_broadcast(&s->sh->cond);
    pthread_mutex_unlock(&s->sh->lock);
}

static void on_error(void *opaque, int err)
{
    DroidDecContext *s = opaque;
    pthread_mutex_lock(&s->sh->lock);
    if (!s->shutdown)
        s->error = AVERROR_EXTERNAL;
    pthread_cond_broadcast(&s->sh->cond);
    pthread_mutex_unlock(&s->sh->lock);
    (void)err;
}

/* ---- codec life cycle ------------------------------------------------- */

static void destroy_codec(AVCodecContext *avctx)
{
    DroidDecContext *s = avctx->priv_data;
    int64_t until;

    if (s->codec) {
        pthread_mutex_lock(&s->sh->lock);
        s->shutdown = 1;
        pthread_cond_broadcast(&s->sh->cond);
        pthread_mutex_unlock(&s->sh->lock);

        droid_media_codec_stop(s->codec);
        droid_media_codec_destroy(s->codec);
        s->codec = NULL;
    }

    pthread_mutex_lock(&s->sh->lock);
    until = now_ms() + 1000;
    while (s->sh->in_flight > 0 && now_ms() < until)
        timed_wait(s->sh, 50);
    if (s->sh->in_flight > 0)
        av_log(avctx, AV_LOG_WARNING, "%d input buffers not released\n", s->sh->in_flight);
    while (s->out_count > 0) {
        av_frame_free(&s->out[s->out_head]);
        s->out_head = (s->out_head + 1) % MAX_OUT;
        s->out_count--;
    }
    s->out_head = 0;
    s->eos = s->error = s->draining = s->queued = 0;
    s->shutdown = 0;
    pthread_mutex_unlock(&s->sh->lock);
}

static int create_codec(AVCodecContext *avctx)
{
    DroidDecContext *s = avctx->priv_data;
    DroidMediaCodecDecoderMetaData md;
    DroidMediaCodecCallbacks cb;
    DroidMediaCodecDataCallbacks dcb;

    memset(&md, 0, sizeof(md));
    md.parent.type = s->mime;
    md.parent.width = avctx->width;
    md.parent.height = avctx->height;
    md.parent.fps = avctx->framerate.num > 0 && avctx->framerate.den > 0
            ? (avctx->framerate.num + avctx->framerate.den - 1) / avctx->framerate.den : 30;
    md.parent.flags = DROID_MEDIA_CODEC_HW_ONLY | DROID_MEDIA_CODEC_NO_MEDIA_BUFFER;
    /* no codec_data: parameter sets come in-band (mp4toannexb), passing
     * avcC/hvcC through droidmedia makes some codecs fail or stall */

    s->codec = droid_media_codec_create_decoder(&md);
    if (!s->codec) {
        av_log(avctx, AV_LOG_ERROR, "cannot create %s hardware decoder\n", s->mime);
        return AVERROR_EXTERNAL;
    }
    cb.signal_eos = on_eos;
    cb.error = on_error;
    cb.size_changed = on_size_changed;
    droid_media_codec_set_callbacks(s->codec, &cb, s);
    dcb.data_available = on_data;
    droid_media_codec_set_data_callbacks(s->codec, &dcb, s);
    if (!droid_media_codec_start(s->codec)) {
        av_log(avctx, AV_LOG_ERROR, "cannot start %s hardware decoder\n", s->mime);
        droid_media_codec_destroy(s->codec);
        s->codec = NULL;
        return AVERROR_EXTERNAL;
    }
    s->need_keyframe = 1;
    return 0;
}

static int supported_format(AVCodecContext *avctx)
{
    const AVPixFmtDescriptor *d = av_pix_fmt_desc_get(avctx->pix_fmt);
    if (d && (d->comp[0].depth != 8 || d->log2_chroma_w != 1 || d->log2_chroma_h != 1))
        return 0;
    switch (avctx->codec_id) {
    case AV_CODEC_ID_HEVC: /* Main and Main Still Picture only */
        return avctx->profile < 0 || avctx->profile == 1 || avctx->profile == 3;
    case AV_CODEC_ID_H264: /* no High 10 / 4:2:2 / 4:4:4 */
        return avctx->profile < 0 || (avctx->profile & 0xff) <= 100;
    case AV_CODEC_ID_VP9:  /* profile 0: 8-bit 4:2:0 */
        return avctx->profile <= 0;
    default:
        return 0;
    }
}

static av_cold int droid_init(AVCodecContext *avctx)
{
    DroidDecContext *s = avctx->priv_data;
    DroidShared *sh;

    switch (avctx->codec_id) {
    case AV_CODEC_ID_H264: s->mime = "video/avc"; break;
    case AV_CODEC_ID_HEVC: s->mime = "video/hevc"; break;
    case AV_CODEC_ID_VP9:  s->mime = "video/x-vnd.on2.vp9"; break;
    default: return AVERROR_BUG;
    }
    if (!supported_format(avctx)) {
        av_log(avctx, AV_LOG_VERBOSE, "profile %d / %s not supported in hardware\n",
               avctx->profile, av_get_pix_fmt_name(avctx->pix_fmt));
        return AVERROR(ENOSYS);
    }
    if (avctx->width <= 0 || avctx->height <= 0)
        return AVERROR(ENOSYS);
    if (!droid_glue_available()) {
        av_log(avctx, AV_LOG_VERBOSE, "droidmedia not available\n");
        return AVERROR(ENOSYS);
    }

    sh = av_mallocz(sizeof(*sh));
    if (!sh)
        return AVERROR(ENOMEM);
    pthread_mutex_init(&sh->lock, NULL);
    pthread_cond_init(&sh->cond, NULL);
    sh->refs = 1;
    s->sh = sh;
    s->pix_fmt = AV_PIX_FMT_NONE;
    s->pkt = av_packet_alloc();
    if (!s->pkt)
        return AVERROR(ENOMEM);

    avctx->pix_fmt = AV_PIX_FMT_YUV420P;
    return create_codec(avctx);
}

static av_cold int droid_close(AVCodecContext *avctx)
{
    DroidDecContext *s = avctx->priv_data;
    if (s->sh) {
        destroy_codec(avctx);
        av_buffer_pool_uninit(&s->pool);
        shared_unref(s->sh);
        s->sh = NULL;
    }
    av_packet_free(&s->pkt);
    return 0;
}

static av_cold void droid_flush(AVCodecContext *avctx)
{
    DroidDecContext *s = avctx->priv_data;
    /* droidmedia's flush is not reliable across codecs: start afresh */
    destroy_codec(avctx);
    av_packet_unref(s->pkt);
    if (create_codec(avctx) < 0) {
        pthread_mutex_lock(&s->sh->lock);
        s->error = AVERROR_EXTERNAL;
        pthread_mutex_unlock(&s->sh->lock);
    }
}

static int queue_packet(AVCodecContext *avctx, AVPacket *pkt)
{
    DroidDecContext *s = avctx->priv_data;
    DroidMediaCodecData data;
    DroidMediaBufferCallbacks cb;
    DroidInput *in;
    int64_t ts = pkt->pts != AV_NOPTS_VALUE ? pkt->pts : pkt->dts;

    if (s->need_keyframe && !(pkt->flags & AV_PKT_FLAG_KEY))
        return 0; /* a fresh decoder can't start here */
    s->need_keyframe = 0;

    in = av_mallocz(sizeof(*in));
    if (!in)
        return AVERROR(ENOMEM);
    in->ref = pkt->buf ? av_buffer_ref(pkt->buf) : av_buffer_alloc(pkt->size);
    if (!in->ref) {
        av_free(in);
        return AVERROR(ENOMEM);
    }
    if (!pkt->buf)
        memcpy(in->ref->data, pkt->data, pkt->size);
    in->sh = s->sh;

    memset(&data, 0, sizeof(data));
    data.data.data = pkt->buf ? pkt->data : in->ref->data;
    data.data.size = pkt->size;
    data.ts = ts == AV_NOPTS_VALUE ? 0
            : av_rescale_q(ts, avctx->pkt_timebase.num ? avctx->pkt_timebase : (AVRational){ 1, 1000000 },
                           (AVRational){ 1, 1000000 });
    data.sync = (pkt->flags & AV_PKT_FLAG_KEY) != 0;
    cb.ref = input_ref;
    cb.unref = input_unref;
    cb.data = in;

    pthread_mutex_lock(&s->sh->lock);
    s->sh->in_flight++;
    s->sh->refs++;
    s->queued++;
    pthread_mutex_unlock(&s->sh->lock);

    droid_media_codec_queue(s->codec, &data, &cb);
    return 0;
}

static int droid_receive_frame(AVCodecContext *avctx, AVFrame *frame)
{
    DroidDecContext *s = avctx->priv_data;
    int64_t progress = now_ms();
    int ret;

    if (!s->codec)
        return AVERROR_EXTERNAL;

    for (;;) {
        AVFrame *f = NULL;
        int in_flight, eos, err, draining, queued;

        pthread_mutex_lock(&s->sh->lock);
        if (s->out_count > 0) {
            f = s->out[s->out_head];
            s->out_head = (s->out_head + 1) % MAX_OUT;
            s->out_count--;
            pthread_cond_broadcast(&s->sh->cond);
        }
        in_flight = s->sh->in_flight;
        eos = s->eos;
        err = s->error;
        draining = s->draining;
        queued = s->queued;
        pthread_mutex_unlock(&s->sh->lock);

        if (f) {
            AVRational us = { 1, 1000000 };
            av_frame_move_ref(frame, f);
            av_frame_free(&f);
            if (avctx->pkt_timebase.num)
                frame->pts = av_rescale_q(frame->pts, us, avctx->pkt_timebase);
            frame->pkt_dts = AV_NOPTS_VALUE;
            frame->sample_aspect_ratio = avctx->sample_aspect_ratio;
            frame->color_range = avctx->color_range;
            frame->color_primaries = avctx->color_primaries;
            frame->color_trc = avctx->color_trc;
            frame->colorspace = avctx->colorspace;
            frame->chroma_location = avctx->chroma_sample_location;
            if (avctx->width != frame->width || avctx->height != frame->height) {
                ret = ff_set_dimensions(avctx, frame->width, frame->height);
                if (ret < 0)
                    return ret;
            }
            avctx->pix_fmt = frame->format;
            return 0;
        }
        if (err)
            return err;
        if (eos || (draining && queued == 0))
            return AVERROR_EOF;

        if (!draining && in_flight < MAX_IN_FLIGHT) {
            if (!s->pkt->data) {
                ret = ff_decode_get_packet(avctx, s->pkt);
                if (ret == AVERROR_EOF) {
                    pthread_mutex_lock(&s->sh->lock);
                    s->draining = 1;
                    pthread_mutex_unlock(&s->sh->lock);
                    if (queued > 0)
                        droid_media_codec_drain(s->codec);
                    progress = now_ms();
                    continue;
                }
                if (ret < 0)
                    return ret; /* EAGAIN: feed me */
            }
            ret = queue_packet(avctx, s->pkt);
            av_packet_unref(s->pkt);
            if (ret < 0)
                return ret;
            progress = now_ms();
            continue;
        }

        /* input is full or we are draining: wait for the decoder */
        pthread_mutex_lock(&s->sh->lock);
        if (s->out_count == 0 && !s->eos && !s->error)
            timed_wait(s->sh, 20);
        if (s->sh->in_flight != in_flight || s->out_count)
            progress = now_ms();
        pthread_mutex_unlock(&s->sh->lock);
        if (now_ms() - progress > (draining ? DRAIN_TIMEOUT : STALL_TIMEOUT)) {
            if (draining)
                return AVERROR_EOF;
            av_log(avctx, AV_LOG_ERROR, "hardware decoder stalled\n");
            pthread_mutex_lock(&s->sh->lock);
            s->error = AVERROR_EXTERNAL;
            pthread_mutex_unlock(&s->sh->lock);
            return AVERROR_EXTERNAL;
        }
    }
}

#define DECLARE_DROID_VDEC(short_name, full_name, codec_id, bsf)                              \
const FFCodec ff_##short_name##_droid_decoder = {                                             \
    .p.name         = #short_name "_droid",                                                   \
    CODEC_LONG_NAME(full_name " Android hardware decoder (droidmedia)"),                     \
    .p.type         = AVMEDIA_TYPE_VIDEO,                                                     \
    .p.id           = codec_id,                                                               \
    .priv_data_size = sizeof(DroidDecContext),                                                \
    .init           = droid_init,                                                             \
    FF_CODEC_RECEIVE_FRAME_CB(droid_receive_frame),                                           \
    .flush          = droid_flush,                                                            \
    .close          = droid_close,                                                            \
    .p.capabilities = AV_CODEC_CAP_DELAY | AV_CODEC_CAP_AVOID_PROBING | AV_CODEC_CAP_HARDWARE, \
    .caps_internal  = FF_CODEC_CAP_NOT_INIT_THREADSAFE | FF_CODEC_CAP_INIT_CLEANUP,           \
    .bsfs           = bsf,                                                                    \
    .p.wrapper_name = "droidmedia",                                                           \
};

DECLARE_DROID_VDEC(h264, "H.264", AV_CODEC_ID_H264, "h264_mp4toannexb")
DECLARE_DROID_VDEC(hevc, "H.265", AV_CODEC_ID_HEVC, "hevc_mp4toannexb")
DECLARE_DROID_VDEC(vp9,  "VP9",   AV_CODEC_ID_VP9,  NULL)

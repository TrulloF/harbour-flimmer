/*
 * droidtest: feeds a video file's stream to the Android hardware decoder
 * through droidmedia (data mode) and reports the output format and speed.
 *
 *   droidtest FILE [SECONDS] [SEEK_TO_SECONDS]
 */

#include "droidglue.h"

#include <libavcodec/avcodec.h>
#include <libavcodec/bsf.h>
#include <libavformat/avformat.h>
#include <libavutil/pixdesc.h>

#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t cond = PTHREAD_COND_INITIALIZER;
static int in_flight;
static int frames;
static int eos;
static int error;
static DroidMediaCodec *codec;
static size_t frame_bytes;
static int64_t first_ts = -1, last_ts;

static double now(void)
{
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return ts.tv_sec + ts.tv_nsec / 1e9;
}

static void unref_cb(void *data)
{
    free(data);
    pthread_mutex_lock(&lock);
    in_flight--;
    pthread_cond_broadcast(&cond);
    pthread_mutex_unlock(&lock);
}

static void noop_cb(void *data) { (void)data; }

static void report_output(void)
{
    DroidMediaCodecMetaData md;
    DroidMediaRect crop;
    DroidMediaColourFormatConstants c;
    memset(&md, 0, sizeof(md));
    memset(&crop, 0, sizeof(crop));
    droid_media_colour_format_constants_init(&c);
    droid_media_codec_get_output_info(codec, &md, &crop);
    printf("output: hal_format=0x%x (YUV420Planar=0x%x SemiPlanar=0x%x Flexible=0x%x PackedSP32m=0x%x)\n",
           md.hal_format, c.OMX_COLOR_FormatYUV420Planar, c.OMX_COLOR_FormatYUV420SemiPlanar,
           c.OMX_COLOR_FormatYUV420Flexible, c.QOMX_COLOR_FormatYUV420PackedSemiPlanar32m);
    printf("output: %dx%d stride=%d slice_height=%d crop=%d,%d-%d,%d\n", md.width, md.height,
           md.stride, md.slice_height, crop.left, crop.top, crop.right, crop.bottom);
}

static void data_available(void *data, DroidMediaCodecData *out)
{
    (void)data;
    pthread_mutex_lock(&lock);
    if (frames == 0) {
        printf("first frame: %zd bytes, ts=%lld ns\n", out->data.size, (long long)out->ts);
        frame_bytes = out->data.size;
        pthread_mutex_unlock(&lock);
        report_output();
        /* a few luma bytes to see that there is a picture */
        const uint8_t *p = out->data.data;
        printf("first bytes: %02x %02x %02x %02x ... mid %02x %02x\n", p[0], p[1], p[2], p[3],
               p[out->data.size / 3], p[out->data.size / 3 + 1]);
        pthread_mutex_lock(&lock);
    }
    if (first_ts < 0)
        first_ts = out->ts;
    last_ts = out->ts;
    frames++;
    pthread_cond_broadcast(&cond);
    pthread_mutex_unlock(&lock);
}

static void signal_eos(void *data)
{
    (void)data;
    pthread_mutex_lock(&lock);
    eos = 1;
    pthread_cond_broadcast(&cond);
    pthread_mutex_unlock(&lock);
}

static void on_error(void *data, int err)
{
    (void)data;
    printf("codec error %d\n", err);
    pthread_mutex_lock(&lock);
    error = err ? err : -1;
    pthread_cond_broadcast(&cond);
    pthread_mutex_unlock(&lock);
}

static int size_changed(void *data, int32_t w, int32_t h)
{
    (void)data;
    printf("size changed: %dx%d\n", w, h);
    return 0;
}

int main(int argc, char **argv)
{
    if (argc < 2) {
        fprintf(stderr, "usage: %s FILE [SECONDS] [SEEK]\n", argv[0]);
        return 2;
    }
    double seconds = argc > 2 ? atof(argv[2]) : 20;
    double seek = argc > 3 ? atof(argv[3]) : 0;
    setvbuf(stdout, NULL, _IOLBF, 0);
    alarm((unsigned)seconds + 25); /* never hang the test run */

    double t0 = now();
    if (!droid_glue_available()) {
        printf("droidmedia not available\n");
        return 1;
    }
    printf("droidmedia loaded in %.0f ms\n", (now() - t0) * 1000);

    AVFormatContext *fmt = NULL;
    if (avformat_open_input(&fmt, argv[1], NULL, NULL) < 0 || avformat_find_stream_info(fmt, NULL) < 0) {
        printf("cannot open %s\n", argv[1]);
        return 1;
    }
    int vi = av_find_best_stream(fmt, AVMEDIA_TYPE_VIDEO, -1, -1, NULL, 0);
    if (vi < 0) {
        printf("no video\n");
        return 1;
    }
    AVStream *st = fmt->streams[vi];
    AVCodecParameters *par = st->codecpar;

    const char *mime = NULL, *bsfname = NULL;
    int lengthPrefixed = par->extradata_size > 0 && par->extradata[0] == 1;
    switch (par->codec_id) {
    case AV_CODEC_ID_H264: mime = "video/avc"; bsfname = lengthPrefixed ? "h264_mp4toannexb" : NULL; break;
    case AV_CODEC_ID_HEVC: mime = "video/hevc"; bsfname = lengthPrefixed ? "hevc_mp4toannexb" : NULL; break;
    case AV_CODEC_ID_VP9: mime = "video/x-vnd.on2.vp9"; break;
    default:
        printf("codec %s not handled\n", avcodec_get_name(par->codec_id));
        return 1;
    }
    printf("stream: %s %dx%d profile=%d format=%s extradata=%d (%s)\n", avcodec_get_name(par->codec_id),
           par->width, par->height, par->profile, av_get_pix_fmt_name(par->format), par->extradata_size,
           lengthPrefixed ? "length-prefixed" : "annex-b/none");

    AVBSFContext *bsf = NULL;
    if (bsfname) {
        const AVBitStreamFilter *f = av_bsf_get_by_name(bsfname);
        if (!f || av_bsf_alloc(f, &bsf) < 0) {
            printf("no bsf %s\n", bsfname);
            return 1;
        }
        avcodec_parameters_copy(bsf->par_in, par);
        bsf->time_base_in = st->time_base;
        av_bsf_init(bsf);
    }

    DroidMediaCodecDecoderMetaData md;
    memset(&md, 0, sizeof(md));
    md.parent.type = mime;
    md.parent.width = par->width;
    md.parent.height = par->height;
    md.parent.fps = st->avg_frame_rate.den ? st->avg_frame_rate.num / st->avg_frame_rate.den : 25;
    md.parent.flags = DROID_MEDIA_CODEC_HW_ONLY | DROID_MEDIA_CODEC_NO_MEDIA_BUFFER;
    if (lengthPrefixed && getenv("DT_CSD")) {
        md.codec_data.data = par->extradata;
        md.codec_data.size = par->extradata_size;
    }

    printf("checking support...\n");
    printf("is_supported(hw): %d\n", droid_media_codec_is_supported(&md.parent, false));
    t0 = now();
    printf("creating decoder...\n");
    codec = droid_media_codec_create_decoder(&md);
    if (!codec) {
        printf("create_decoder failed\n");
        return 1;
    }
    DroidMediaCodecCallbacks cb = { signal_eos, on_error, size_changed };
    droid_media_codec_set_callbacks(codec, &cb, NULL);
    DroidMediaCodecDataCallbacks dcb = { data_available };
    droid_media_codec_set_data_callbacks(codec, &dcb, NULL);
    if (!droid_media_codec_start(codec)) {
        printf("start failed\n");
        return 1;
    }
    printf("decoder created+started in %.0f ms\n", (now() - t0) * 1000);

    if (seek > 0)
        av_seek_frame(fmt, -1, (int64_t)(seek * AV_TIME_BASE), AVSEEK_FLAG_BACKWARD);

    AVPacket *pkt = av_packet_alloc();
    int packets = 0;
    double start = now();
    int first_frame_reported = 0;
    while (now() - start < seconds) {
        if (av_read_frame(fmt, pkt) < 0)
            break;
        if (pkt->stream_index != vi) {
            av_packet_unref(pkt);
            continue;
        }
        if (bsf) {
            av_bsf_send_packet(bsf, pkt);
            if (av_bsf_receive_packet(bsf, pkt) < 0)
                continue;
        }
        pthread_mutex_lock(&lock);
        while (in_flight >= 8 && !error) {
            struct timespec until;
            clock_gettime(CLOCK_REALTIME, &until);
            until.tv_sec += 2;
            if (pthread_cond_timedwait(&cond, &lock, &until) != 0)
                printf("waiting: queued=%d in_flight=%d frames=%d\n", packets, in_flight, frames);
        }
        int err = error;
        in_flight++;
        pthread_mutex_unlock(&lock);
        if (err)
            break;

        void *copy = malloc(pkt->size);
        memcpy(copy, pkt->data, pkt->size);
        int64_t pts = pkt->pts != AV_NOPTS_VALUE ? pkt->pts : pkt->dts;
        DroidMediaCodecData d;
        memset(&d, 0, sizeof(d));
        d.data.data = copy;
        d.data.size = pkt->size;
        d.ts = av_rescale_q(pts, st->time_base, (AVRational){ 1, 1000000 });
        d.sync = (pkt->flags & AV_PKT_FLAG_KEY) != 0;
        DroidMediaBufferCallbacks bcb = { noop_cb, unref_cb, copy };
        droid_media_codec_queue(codec, &d, &bcb);
        packets++;
        av_packet_unref(pkt);

        if (!first_frame_reported) {
            pthread_mutex_lock(&lock);
            if (frames > 0) {
                printf("first frame after %.0f ms, %d packets\n", (now() - start) * 1000, packets);
                first_frame_reported = 1;
            }
            pthread_mutex_unlock(&lock);
        }
    }
    double elapsed = now() - start;

    pthread_mutex_lock(&lock);
    int f = frames;
    pthread_mutex_unlock(&lock);
    double stream_secs = (last_ts - first_ts) / 1e9;
    printf("decoded %d frames from %d packets in %.1f s: %.1f fps (%.2fx realtime), frame %zu bytes\n", f,
           packets, elapsed, f / elapsed, stream_secs > 0 ? stream_secs / elapsed : 0, frame_bytes);

    t0 = now();
    droid_media_codec_stop(codec);
    droid_media_codec_destroy(codec);
    printf("stopped in %.0f ms\n", (now() - t0) * 1000);
    av_packet_free(&pkt);
    av_bsf_free(&bsf);
    avformat_close_input(&fmt);
    return error ? 1 : 0;
}

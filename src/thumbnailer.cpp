#include "thumbnailer.h"

#include <QAtomicInt>
#include <QCryptographicHash>
#include <QDateTime>
#include <QDir>
#include <QElapsedTimer>
#include <QFile>
#include <QFileInfo>
#include <QImage>
#include <QMutex>
#include <QRunnable>
#include <QSaveFile>
#include <QSet>
#include <QStandardPaths>
#include <QUrl>
#include <QQuickTextureFactory>

extern "C" {
#include <libavcodec/avcodec.h>
#include <libavformat/avformat.h>
#include <libavutil/imgutils.h>
#include <libswscale/swscale.h>
}

namespace {

QString cacheDir()
{
    static const QString dir = [] {
        QString d = QStandardPaths::writableLocation(QStandardPaths::CacheLocation) + QStringLiteral("/thumbs");
        QDir().mkpath(d);
        return d;
    }();
    return dir;
}

QString cacheBase(const QFileInfo &fi)
{
    QByteArray key = fi.absoluteFilePath().toUtf8() + '\n'
            + QByteArray::number(fi.size()) + '\n'
            + QByteArray::number(fi.lastModified().toMSecsSinceEpoch());
    return cacheDir() + QLatin1Char('/')
            + QString::fromLatin1(QCryptographicHash::hash(key, QCryptographicHash::Sha1).toHex());
}

struct Deadline {
    QElapsedTimer timer;
    const QAtomicInt *cancelled;
    bool passed = false;
};

int interruptCb(void *opaque)
{
    Deadline *d = static_cast<Deadline *>(opaque);
    if (d->timer.elapsed() > 20000)
        d->passed = true;
    return d->cancelled->load() || d->passed;
}

// mean brightness 0..255 of a RGB32 image (sampled)
int brightness(const QImage &img)
{
    qint64 sum = 0;
    int n = 0;
    for (int y = 0; y < img.height(); y += 4) {
        const QRgb *line = reinterpret_cast<const QRgb *>(img.constScanLine(y));
        for (int x = 0; x < img.width(); x += 4) {
            sum += qGray(line[x]);
            n++;
        }
    }
    return n ? int(sum / n) : 0;
}

QImage toImage(const AVFrame *frame, AVRational sar)
{
    if (frame->width <= 0 || frame->height <= 0)
        return QImage();
    double aspect = double(frame->width) / frame->height;
    if (sar.num > 0 && sar.den > 0)
        aspect *= av_q2d(sar);
    int w = qMin(Thumbnailer::Width, frame->width);
    // a nonsense aspect ratio in the file must not ask for a giant image
    int h = int(qBound(2.0, w / aspect + 0.5, 4.0 * Thumbnailer::Width)) & ~1;

    QImage img(w, h, QImage::Format_RGB32);
    if (img.isNull())
        return QImage();
    SwsContext *sws = sws_getContext(frame->width, frame->height, AVPixelFormat(frame->format),
                                     w, h, AV_PIX_FMT_BGRA, SWS_BILINEAR, nullptr, nullptr, nullptr);
    if (!sws)
        return QImage();
    uint8_t *dst[4] = { img.bits(), nullptr, nullptr, nullptr };
    int dstStride[4] = { int(img.bytesPerLine()), 0, 0, 0 };
    sws_scale(sws, frame->data, frame->linesize, 0, frame->height, dst, dstStride);
    sws_freeContext(sws);
    return img;
}

// Decodes a keyframe at about 10 % of the video; skips dark frames
// (fade-ins, black openings) a few times.
QImage extract(const QString &path, const QAtomicInt &cancelled, bool &timedOut)
{
    Deadline deadline;
    deadline.timer.start();
    deadline.cancelled = &cancelled;

    AVFormatContext *fmt = avformat_alloc_context();
    fmt->interrupt_callback.callback = interruptCb;
    fmt->interrupt_callback.opaque = &deadline;
    if (avformat_open_input(&fmt, QFile::encodeName(path).constData(), nullptr, nullptr) < 0) {
        timedOut = deadline.passed;
        return QImage(); // fmt is freed on failure
    }

    QImage result;
    AVCodecContext *dec = nullptr;
    AVPacket *pkt = av_packet_alloc();
    AVFrame *frame = av_frame_alloc();
    int index = -1;

    if (avformat_find_stream_info(fmt, nullptr) >= 0) {
        // the real video stream, not cover art
        for (unsigned i = 0; i < fmt->nb_streams; i++) {
            AVStream *st = fmt->streams[i];
            if (st->codecpar->codec_type == AVMEDIA_TYPE_VIDEO
                    && !(st->disposition & AV_DISPOSITION_ATTACHED_PIC)) {
                index = int(i);
                break;
            }
        }
    }

    const AVCodec *codec = index >= 0 ? avcodec_find_decoder(fmt->streams[index]->codecpar->codec_id) : nullptr;
    if (codec) {
        AVStream *st = fmt->streams[index];
        dec = avcodec_alloc_context3(codec);
        avcodec_parameters_to_context(dec, st->codecpar);
        dec->thread_count = 2;
        dec->skip_frame = AVDISCARD_NONKEY;  // keyframes are enough and much faster
        dec->skip_loop_filter = AVDISCARD_ALL;
        if (avcodec_open2(dec, codec, nullptr) < 0) {
            avcodec_free_context(&dec);
        }
    }

    if (dec) {
        AVStream *st = fmt->streams[index];
        if (fmt->duration > 0) {
            int64_t target = fmt->duration / 10;
            if (fmt->start_time != AV_NOPTS_VALUE)
                target += fmt->start_time;
            av_seek_frame(fmt, -1, target, AVSEEK_FLAG_BACKWARD);
        }
        QImage fallback;
        int frames = 0;
        int packets = 0;
        bool draining = false;
        while (!cancelled.load() && frames < 6 && packets < 3000) {
            int ret;
            if (!draining) {
                ret = av_read_frame(fmt, pkt);
                if (ret < 0) {
                    draining = true;
                    avcodec_send_packet(dec, nullptr);
                } else {
                    if (pkt->stream_index == index) {
                        packets++;
                        avcodec_send_packet(dec, pkt);
                    }
                    av_packet_unref(pkt);
                }
            }
            bool got = false;
            while ((ret = avcodec_receive_frame(dec, frame)) >= 0) {
                got = true;
                frames++;
                QImage img = toImage(frame, frame->sample_aspect_ratio.num ? frame->sample_aspect_ratio
                                                                           : st->sample_aspect_ratio);
                av_frame_unref(frame);
                if (img.isNull())
                    continue;
                if (fallback.isNull())
                    fallback = img;
                if (brightness(img) >= 24) {
                    result = img;
                    break;
                }
            }
            if (!result.isNull() || (draining && !got))
                break;
        }
        if (result.isNull())
            result = fallback;
    }

    av_frame_free(&frame);
    av_packet_free(&pkt);
    avcodec_free_context(&dec);
    avformat_close_input(&fmt);
    timedOut = deadline.passed;
    return result;
}

// files that took too long: no second try in this session, but again after
// the next start (a slow card or a busy phone says nothing about the file)
QMutex s_slowMutex;
QSet<QString> s_slow;

// previews of videos that are long gone would pile up otherwise
class CacheCleanup : public QRunnable
{
public:
    void run() override
    {
        const QDateTime limit = QDateTime::currentDateTime().addDays(-180);
        const QFileInfoList files = QDir(cacheDir()).entryInfoList(QDir::Files);
        for (const QFileInfo &fi : files) {
            if (fi.lastModified() < limit)
                QFile::remove(fi.absoluteFilePath());
        }
    }
};

class ThumbResponse : public QQuickImageResponse, public QRunnable
{
public:
    ThumbResponse(const QString &path, const QSize &requestedSize)
        : m_path(path), m_requested(requestedSize)
    {
        setAutoDelete(false);
    }

    QQuickTextureFactory *textureFactory() const override
    {
        return QQuickTextureFactory::textureFactoryForImage(m_image);
    }

    QString errorString() const override { return m_error; }

    void cancel() override { m_cancelled.store(1); }

    void run() override
    {
        if (!m_cancelled.load())
            produce();
        emit finished();
    }

private:
    void produce()
    {
        QFileInfo fi(m_path);
        if (!fi.isFile()) {
            m_error = QStringLiteral("no such file");
            return;
        }
        const QString base = cacheBase(fi);
        const QString jpg = base + QStringLiteral(".jpg");
        const QString fail = base + QStringLiteral(".fail");

        QImage img;
        if (QFile::exists(jpg)) {
            img.load(jpg);
        } else if (QFile::exists(fail)) {
            m_error = QStringLiteral("no preview");
            return;
        } else {
            {
                QMutexLocker lock(&s_slowMutex);
                if (s_slow.contains(base)) {
                    m_error = QStringLiteral("no preview");
                    return;
                }
            }
            bool timedOut = false;
            img = extract(m_path, m_cancelled, timedOut);
            if (m_cancelled.load()) {
                m_error = QStringLiteral("cancelled");
                return;
            }
            if (img.isNull()) {
                if (timedOut) {
                    QMutexLocker lock(&s_slowMutex);
                    s_slow.insert(base);
                } else {
                    QFile f(fail);
                    f.open(QIODevice::WriteOnly); // remember, don't try again
                }
                m_error = QStringLiteral("no preview");
                return;
            }
            QSaveFile out(jpg);
            if (out.open(QIODevice::WriteOnly) && img.save(&out, "JPEG", 85))
                out.commit();
        }
        if (img.isNull()) {
            m_error = QStringLiteral("cannot read preview");
            return;
        }
        if (m_requested.width() > 0 && m_requested.width() < img.width())
            img = img.scaledToWidth(m_requested.width(), Qt::SmoothTransformation);
        else if (m_requested.height() > 0 && m_requested.height() < img.height())
            img = img.scaledToHeight(m_requested.height(), Qt::SmoothTransformation);
        m_image = img;
    }

    QString m_path;
    QSize m_requested;
    QImage m_image;
    QString m_error;
    QAtomicInt m_cancelled;
};

} // namespace

Thumbnailer::Thumbnailer()
{
    // two decoders at a time keep the list responsive on the phone
    m_pool.setMaxThreadCount(2);
    m_pool.start(new CacheCleanup);
}

Thumbnailer::~Thumbnailer()
{
    m_pool.waitForDone();
}

QQuickImageResponse *Thumbnailer::requestImageResponse(const QString &id, const QSize &requestedSize)
{
    QString path = QUrl::fromPercentEncoding(id.toUtf8());
    ThumbResponse *response = new ThumbResponse(path, requestedSize);
    m_pool.start(response);
    return response;
}

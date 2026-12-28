#include "mediainfo.h"
#include "remotebrowser.h"

#include <QCollator>
#include <QDir>
#include <QElapsedTimer>
#include <QFile>
#include <QFileInfo>
#include <QMetaObject>
#include <QPointer>
#include <QRunnable>
#include <algorithm>

extern "C" {
#include <libavformat/avformat.h>
}

namespace {

// a damaged file must not keep a worker (and the end of the app) waiting
int tooLong(void *opaque)
{
    return static_cast<QElapsedTimer *>(opaque)->elapsed() > 10000;
}

double readDuration(const QString &path)
{
    QElapsedTimer timer;
    timer.start();
    AVFormatContext *fmt = avformat_alloc_context();
    if (!fmt)
        return 0;
    fmt->interrupt_callback.callback = tooLong;
    fmt->interrupt_callback.opaque = &timer;
    if (avformat_open_input(&fmt, QFile::encodeName(path).constData(), nullptr, nullptr) < 0)
        return 0;
    // Matroska and MP4 carry the duration in the header; probe streams
    // only for containers that don't
    if (fmt->duration <= 0)
        avformat_find_stream_info(fmt, nullptr);
    double seconds = fmt->duration > 0 ? fmt->duration / double(AV_TIME_BASE) : 0;
    avformat_close_input(&fmt);
    return seconds;
}

class DurationJob : public QRunnable
{
public:
    DurationJob(MediaInfo *owner, const QString &path) : m_owner(owner), m_path(path) { }

    void run() override
    {
        double seconds = readDuration(m_path);
        if (m_owner)
            QMetaObject::invokeMethod(m_owner.data(), "onRead", Qt::QueuedConnection,
                                      Q_ARG(QString, m_path), Q_ARG(double, seconds));
    }

private:
    QPointer<MediaInfo> m_owner;
    QString m_path;
};

} // namespace

MediaInfo::MediaInfo(QObject *parent)
    : QObject(parent)
{
    m_pool.setMaxThreadCount(2);
}

MediaInfo::~MediaInfo()
{
    m_pool.clear();
    m_pool.waitForDone();
}

void MediaInfo::requestDuration(const QString &path)
{
    auto it = m_known.constFind(path);
    if (it != m_known.constEnd()) {
        double seconds = it.value();
        QMetaObject::invokeMethod(this, "durationReady", Qt::QueuedConnection,
                                  Q_ARG(QString, path), Q_ARG(double, seconds));
        return;
    }
    if (m_pending.contains(path))
        return;
    m_pending.insert(path);
    m_pool.start(new DurationJob(this, path));
}

void MediaInfo::onRead(const QString &path, double seconds)
{
    m_pending.remove(path);
    m_known.insert(path, seconds);
    emit durationReady(path, seconds);
}

QStringList MediaInfo::folderOf(const QString &path) const
{
    const QFileInfo file(path);
    const QString kind = RemoteBrowser::kindOf(file.fileName());
    if (kind != QLatin1String("video") && kind != QLatin1String("audio"))
        return { path };
    QStringList names;
    for (const QString &name : file.dir().entryList(QDir::Files | QDir::Readable)) {
        if (RemoteBrowser::kindOf(name) == kind)
            names << name;
    }
    if (!names.contains(file.fileName())) // hidden, or gone meanwhile
        return { path };
    QCollator collator;
    collator.setNumericMode(true);
    collator.setCaseSensitivity(Qt::CaseInsensitive);
    std::sort(names.begin(), names.end(), [&collator](const QString &a, const QString &b) {
        return collator.compare(a, b) < 0;
    });
    QStringList out;
    for (const QString &name : names)
        out << (name == file.fileName() ? path : file.path() + QLatin1Char('/') + name);
    return out;
}

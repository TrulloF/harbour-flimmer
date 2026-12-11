#ifndef MEDIAINFO_H
#define MEDIAINFO_H

#include <QHash>
#include <QObject>
#include <QSet>
#include <QThreadPool>

// Reads what the media library may lack (currently the duration) from
// local files with the bundled FFmpeg, in the background.
class MediaInfo : public QObject
{
    Q_OBJECT
public:
    explicit MediaInfo(QObject *parent = nullptr);
    ~MediaInfo();

    // emits durationReady(path, seconds) later; seconds is 0 if unknown
    Q_INVOKABLE void requestDuration(const QString &path);

signals:
    void durationReady(const QString &path, double seconds);

private slots:
    void onRead(const QString &path, double seconds);

private:
    QThreadPool m_pool;
    QHash<QString, double> m_known;
    QSet<QString> m_pending;
};

#endif // MEDIAINFO_H

#ifndef RECENTPICTURES_H
#define RECENTPICTURES_H

#include <QObject>
#include <QStringList>

// Pictures of videos on servers for "recently played": the frame at which the
// video was left, saved by the player (MpvObject::saveFrame). Local videos have
// previews by the Thumbnailer instead; reading a server for them would be slow.
// URLs are passed without password. The files belong to the history: what is no
// longer listed there is deleted.
class RecentPictures : public QObject
{
    Q_OBJECT

public:
    explicit RecentPictures(QObject *parent = nullptr);

    // where the player saves a new picture of url
    Q_INVOKABLE QString newFileFor(const QString &url) const;
    // image source, different after every change of the file; "" without picture
    // (takes over a new picture first)
    Q_INVOKABLE QString source(const QString &url) const;
    Q_INVOKABLE void keepOnly(const QStringList &urls);

private:
    QString fileFor(const QString &url) const;

    QString m_dir;
};

#endif // RECENTPICTURES_H

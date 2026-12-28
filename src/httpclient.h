#ifndef HTTPCLIENT_H
#define HTTPCLIENT_H

#include "mediaentry.h"

#include <QByteArray>
#include <QObject>
#include <QUrl>
#include <QVariantList>

class QNetworkAccessManager;
class QNetworkReply;
class QUdpSocket;

// Folders on WebDAV servers (Nextcloud, NAS). Addresses are dav:// and
// davs:// with the path as it is, like for FTP.
namespace Dav {
MediaListing list(const QString &url);   // blocks, for a worker thread
QString httpUrl(const QString &url);     // the same file for FFmpeg: http(s)://, path encoded
}

// Folders of media servers (DLNA/UPnP ContentDirectory). A folder is
// "dlna://host:port/control/path#object id"; files have ordinary http addresses.
namespace Dlna {
MediaListing list(const QString &url);   // blocks, for a worker thread
}

// QML type "MediaServers": finds the media servers of the home network (SSDP).
class MediaServers : public QObject
{
    Q_OBJECT
    // [{ name, info, url }]
    Q_PROPERTY(QVariantList servers READ servers NOTIFY serversChanged)
public:
    explicit MediaServers(QObject *parent = nullptr);
    QVariantList servers() const { return m_servers; }
    Q_INVOKABLE void search();

signals:
    void serversChanged();

private:
    void readReplies(QUdpSocket *socket);
    void describe(const QUrl &location);
    void onDescription(QNetworkReply *reply);

    QNetworkAccessManager *m_net;
    QStringList m_asked;
    QVariantList m_servers;
};

#endif // HTTPCLIENT_H

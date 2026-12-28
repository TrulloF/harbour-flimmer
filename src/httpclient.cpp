#include "httpclient.h"
#include "remotebrowser.h"

#include <QAuthenticator>
#include <QBuffer>
#include <QCoreApplication>
#include <QEventLoop>
#include <QNetworkAccessManager>
#include <QNetworkInterface>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QTimer>
#include <QUdpSocket>
#include <QXmlStreamReader>

#include <algorithm>

namespace {

const int kMaxAnswer = 32 * 1024 * 1024;

QString text(const char *german)
{
    return QCoreApplication::translate("HttpClient", german);
}

struct Answer {
    QByteArray body;
    int status = 0;
    QString error;
};

// One request in the calling (worker) thread.
Answer request(const QByteArray &verb, QNetworkRequest req, const QByteArray &body,
               const QString &user = QString(), const QString &password = QString())
{
    Answer answer;
    QNetworkAccessManager net;
    QByteArray data = body;
    QBuffer buffer(&data);
    buffer.open(QIODevice::ReadOnly);
    int asked = 0;
    QObject::connect(&net, &QNetworkAccessManager::authenticationRequired,
                     [&](QNetworkReply *, QAuthenticator *auth) {
        if (asked++ == 0 && !user.isEmpty()) { // refused once: do not try again
            auth->setUser(user);
            auth->setPassword(password);
        }
    });
    QNetworkReply *reply = net.sendCustomRequest(req, verb, &buffer);
    QEventLoop loop;
    QTimer timer;
    bool late = false;
    timer.setSingleShot(true);
    QObject::connect(&timer, &QTimer::timeout, [&]() { late = true; reply->abort(); });
    QObject::connect(reply, &QNetworkReply::finished, &loop, &QEventLoop::quit);
    QObject::connect(reply, &QNetworkReply::downloadProgress, [&](qint64 got, qint64) {
        timer.start(20000);
        if (got > kMaxAnswer)
            reply->abort();
    });
    timer.start(20000);
    loop.exec();

    answer.status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
    answer.body = reply->readAll();
    if (answer.status == 401)
        answer.error = text(QT_TRANSLATE_NOOP("HttpClient", "Anmeldung fehlgeschlagen – Benutzer und Passwort prüfen"));
    else if (answer.status == 403)
        answer.error = text(QT_TRANSLATE_NOOP("HttpClient", "Zugriff verweigert"));
    else if (answer.status == 404)
        answer.error = text(QT_TRANSLATE_NOOP("HttpClient", "Datei oder Ordner nicht gefunden"));
    else if (late)
        answer.error = text(QT_TRANSLATE_NOOP("HttpClient", "Der Server antwortet nicht"));
    else if (reply->error() == QNetworkReply::SslHandshakeFailedError)
        answer.error = text(QT_TRANSLATE_NOOP("HttpClient", "Das Zertifikat des Servers ist nicht gültig, es wurde kein Passwort gesendet"));
    else if (reply->error() != QNetworkReply::NoError)
        // without the address: it may hold the password
        answer.error = answer.status ? QStringLiteral("HTTP %1").arg(answer.status)
                                     : text(QT_TRANSLATE_NOOP("HttpClient", "Keine Verbindung zum Server"));
    delete reply;
    return answer;
}

} // namespace

// ---------------------------------------------------------------- WebDAV

QString Dav::httpUrl(const QString &url)
{
    if (!url.startsWith(QLatin1String("dav://")) && !url.startsWith(QLatin1String("davs://")))
        return url;
    const int start = url.indexOf(QLatin1String("://")) + 3;
    const int slash = url.indexOf('/', start);
    const QString authority = slash < 0 ? url.mid(start) : url.mid(start, slash - start);
    const QString path = slash < 0 ? QStringLiteral("/") : url.mid(slash);
    return (url.startsWith(QLatin1String("davs")) ? QStringLiteral("https://") : QStringLiteral("http://"))
            + authority + QString::fromLatin1(QUrl::toPercentEncoding(path, "/"));
}

MediaListing Dav::list(const QString &url)
{
    MediaListing result;
    QUrl http = QUrl::fromEncoded(httpUrl(url).toUtf8(), QUrl::StrictMode);
    const QString user = http.userName(QUrl::FullyDecoded);
    const QString password = http.password(QUrl::FullyDecoded);
    http.setUserInfo(QString());

    QNetworkRequest req(http);
    req.setHeader(QNetworkRequest::ContentTypeHeader, "application/xml; charset=utf-8");
    req.setRawHeader("Depth", "1");
    const Answer answer = request("PROPFIND", req,
        "<?xml version=\"1.0\" encoding=\"utf-8\"?><d:propfind xmlns:d=\"DAV:\"><d:prop>"
        "<d:resourcetype/><d:getcontentlength/></d:prop></d:propfind>", user, password);
    if (!answer.error.isEmpty()) {
        result.error = answer.error;
        return result;
    }
    if (answer.status != 207) {
        result.error = text(QT_TRANSLATE_NOOP("HttpClient", "Unter dieser Adresse antwortet kein WebDAV-Server"));
        return result;
    }

    auto trimmed = [](QString p) {
        while (p.endsWith('/')) p.chop(1);
        return p;
    };
    const QString self = trimmed(http.path(QUrl::FullyDecoded));
    QXmlStreamReader xml(answer.body);
    const QString ns = QStringLiteral("DAV:");
    MediaEntry e;
    QString path;
    while (!xml.atEnd()) {
        xml.readNext();
        if (xml.namespaceUri() != ns)
            continue;
        if (xml.isStartElement()) {
            if (xml.name() == QLatin1String("response")) {
                e = MediaEntry();
                path.clear();
            } else if (xml.name() == QLatin1String("href")) {
                // a path or a whole address, percent-encoded
                QByteArray href = xml.readElementText().trimmed().toUtf8();
                const int scheme = href.indexOf("://");
                if (scheme > 0 && !href.startsWith('/'))
                    href = href.mid(qMax(0, href.indexOf('/', scheme + 3)));
                path = trimmed(QUrl::fromPercentEncoding(href));
            } else if (xml.name() == QLatin1String("collection")) {
                e.isDir = true;
            } else if (xml.name() == QLatin1String("getcontentlength")) {
                bool ok = false;
                const qint64 size = xml.readElementText().toLongLong(&ok);
                if (ok)
                    e.size = size;
            }
        } else if (xml.isEndElement() && xml.name() == QLatin1String("response")) {
            e.name = path.mid(path.lastIndexOf('/') + 1);
            if (path != self && !e.name.isEmpty() && !e.name.startsWith(QLatin1String("._")))
                result.entries.append(e);
        }
    }
    if (xml.hasError())
        result.error = text(QT_TRANSLATE_NOOP("HttpClient", "Die Antwort des Servers ist nicht lesbar"));
    return result;
}

// ---------------------------------------------------------------- DLNA

namespace {

// the text of a DIDL-Lite list of a media server
void readDidl(const QString &didl, const QString &base, const QUrl &control, QVector<MediaEntry> *entries)
{
    QXmlStreamReader xml(didl);
    MediaEntry e;
    QString id, upnpClass;
    bool converted = false; // the chosen address is a version made by the server
    while (!xml.atEnd()) {
        xml.readNext();
        const QStringRef name = xml.name();
        if (xml.isStartElement()) {
            if (name == QLatin1String("container") || name == QLatin1String("item")) {
                e = MediaEntry();
                upnpClass.clear();
                converted = false;
                e.isDir = name == QLatin1String("container");
                id = xml.attributes().value(QLatin1String("id")).toString();
            } else if (name == QLatin1String("title")) {
                e.name = xml.readElementText(QXmlStreamReader::SkipChildElements).simplified();
            } else if (name == QLatin1String("class")) {
                upnpClass = xml.readElementText(QXmlStreamReader::SkipChildElements);
            } else if (name == QLatin1String("res") || name.startsWith(QLatin1String("CaptionInfo"))) {
                const QString info = xml.attributes().value(QLatin1String("protocolInfo")).toString();
                const qint64 size = xml.attributes().hasAttribute(QLatin1String("size"))
                        ? xml.attributes().value(QLatin1String("size")).toLongLong() : -1;
                const bool caption = name != QLatin1String("res");
                const QUrl url = control.resolved(QUrl(xml.readElementText(QXmlStreamReader::SkipChildElements).trimmed()));
                if (url.scheme() != QLatin1String("http") && url.scheme() != QLatin1String("https"))
                    continue;
                const QString address = QString::fromLatin1(url.toEncoded());
                const QString mime = info.section(':', 2, 2).toLower();
                if (caption || mime.startsWith(QLatin1String("text/")) || mime.contains(QLatin1String("subrip"))
                        || mime.contains(QLatin1String("smi"))) {
                    if (!e.subtitles.contains(address))
                        e.subtitles << address;
                } else if (!mime.startsWith(QLatin1String("image/"))) {
                    const bool made = info.contains(QLatin1String("DLNA.ORG_CI=1"));
                    if (e.url.isEmpty() || (converted && !made)) { // the original file if there is one
                        e.url = address;
                        e.size = size;
                        converted = made;
                    }
                }
            }
        } else if (xml.isEndElement() && (name == QLatin1String("container") || name == QLatin1String("item"))) {
            if (e.isDir)
                e.url = base + id;
            else if (upnpClass.startsWith(QLatin1String("object.item.videoItem")))
                e.kind = QStringLiteral("video");
            else if (upnpClass.startsWith(QLatin1String("object.item.audioItem")))
                e.kind = QStringLiteral("audio");
            else
                continue; // pictures
            if (!e.name.isEmpty() && !e.url.isEmpty())
                entries->append(e);
        }
    }
}

} // namespace

MediaListing Dlna::list(const QString &url)
{
    MediaListing result;
    result.keepOrder = true;
    const int hash = url.indexOf('#');
    const QString base = url.left(hash < 0 ? url.size() : hash) + '#';
    const QString id = hash < 0 ? QStringLiteral("0") : url.mid(hash + 1);
    const QUrl control(QStringLiteral("http") + base.mid(4, base.size() - 5));

    const int step = 200;
    for (int start = 0; start < 5000; ) {
        QNetworkRequest req(control);
        req.setHeader(QNetworkRequest::ContentTypeHeader, "text/xml; charset=\"utf-8\"");
        req.setRawHeader("SOAPACTION", "\"urn:schemas-upnp-org:service:ContentDirectory:1#Browse\"");
        const QString body = QStringLiteral(
            "<?xml version=\"1.0\" encoding=\"utf-8\"?>"
            "<s:Envelope xmlns:s=\"http://schemas.xmlsoap.org/soap/envelope/\" "
            "s:encodingStyle=\"http://schemas.xmlsoap.org/soap/encoding/\"><s:Body>"
            "<u:Browse xmlns:u=\"urn:schemas-upnp-org:service:ContentDirectory:1\">"
            "<ObjectID>%1</ObjectID><BrowseFlag>BrowseDirectChildren</BrowseFlag><Filter>*</Filter>"
            "<StartingIndex>%2</StartingIndex><RequestedCount>%3</RequestedCount><SortCriteria></SortCriteria>"
            "</u:Browse></s:Body></s:Envelope>").arg(id.toHtmlEscaped(), QString::number(start), QString::number(step));
        const Answer answer = request("POST", req, body.toUtf8());
        if (!answer.error.isEmpty()) {
            result.error = answer.error;
            return result;
        }
        QString didl;
        int returned = 0, total = 0;
        QXmlStreamReader xml(answer.body);
        while (!xml.atEnd()) {
            xml.readNext();
            if (!xml.isStartElement())
                continue;
            if (xml.name() == QLatin1String("Result"))
                didl = xml.readElementText();
            else if (xml.name() == QLatin1String("NumberReturned"))
                returned = xml.readElementText().toInt();
            else if (xml.name() == QLatin1String("TotalMatches"))
                total = xml.readElementText().toInt();
        }
        if (xml.hasError()) {
            result.error = text(QT_TRANSLATE_NOOP("HttpClient", "Die Antwort des Servers ist nicht lesbar"));
            return result;
        }
        readDidl(didl, base, control, &result.entries);
        start += returned;
        // some servers do not know the total and send 0
        if (returned <= 0 || (total > 0 ? start >= total : returned < step))
            break;
    }
    return result;
}

MediaServers::MediaServers(QObject *parent)
    : QObject(parent)
    , m_net(new QNetworkAccessManager(this))
{
}

void MediaServers::search()
{
    m_asked.clear();
    if (!m_servers.isEmpty()) {
        m_servers.clear();
        emit serversChanged();
    }
    const QByteArray query = "M-SEARCH * HTTP/1.1\r\nHOST: 239.255.255.250:1900\r\nMAN: \"ssdp:discover\"\r\nMX: 2\r\n"
                             "ST: urn:schemas-upnp-org:device:MediaServer:1\r\n\r\n";
    for (const QNetworkInterface &net : QNetworkInterface::allInterfaces()) {
        const auto flags = net.flags();
        if (!(flags & QNetworkInterface::IsUp) || !(flags & QNetworkInterface::CanMulticast)
                || (flags & (QNetworkInterface::IsLoopBack | QNetworkInterface::IsPointToPoint)))
            continue;
        for (const QNetworkAddressEntry &a : net.addressEntries()) {
            if (a.ip().protocol() != QAbstractSocket::IPv4Protocol)
                continue;
            auto *socket = new QUdpSocket(this);
            if (!socket->bind(a.ip(), 0)) {
                delete socket;
                continue;
            }
            socket->setMulticastInterface(net);
            connect(socket, &QUdpSocket::readyRead, this, [this, socket]() { readReplies(socket); });
            // twice: UDP may get lost
            const auto send = [socket, query]() {
                socket->writeDatagram(query, QHostAddress(QStringLiteral("239.255.255.250")), 1900);
            };
            send();
            QTimer::singleShot(700, socket, send);
            QTimer::singleShot(6000, socket, SLOT(deleteLater()));
        }
    }
}

void MediaServers::readReplies(QUdpSocket *socket)
{
    while (socket->hasPendingDatagrams()) {
        QByteArray data(int(socket->pendingDatagramSize()), 0);
        QHostAddress sender;
        socket->readDatagram(data.data(), data.size(), &sender);
        for (const QByteArray &line : data.split('\n')) {
            if (!line.toLower().startsWith("location:"))
                continue;
            const QUrl url(QString::fromUtf8(line.mid(9).trimmed()));
            // only the server that answered, not some other address
            if (url.scheme() == QLatin1String("http") && QHostAddress(url.host()) == QHostAddress(sender.toIPv4Address()))
                describe(url);
        }
    }
}

void MediaServers::describe(const QUrl &location)
{
    if (m_asked.contains(location.toString()) || m_asked.size() >= 50)
        return;
    m_asked << location.toString();
    QNetworkReply *reply = m_net->get(QNetworkRequest(location));
    QTimer::singleShot(8000, reply, SLOT(abort()));
    connect(reply, &QNetworkReply::downloadProgress, reply, [reply](qint64 got, qint64) {
        if (got > 1024 * 1024)
            reply->abort();
    });
    connect(reply, &QNetworkReply::finished, this, [this, reply]() { onDescription(reply); });
}

void MediaServers::onDescription(QNetworkReply *reply)
{
    reply->deleteLater();
    if (reply->error() != QNetworkReply::NoError)
        return;
    QString name, model, service, control;
    QUrl base = reply->url();
    QXmlStreamReader xml(reply->readAll());
    while (!xml.atEnd()) {
        xml.readNext();
        if (!xml.isStartElement())
            continue;
        const QString tag = xml.name().toString();
        if (tag == QLatin1String("friendlyName") && name.isEmpty())
            name = xml.readElementText().simplified();
        else if (tag == QLatin1String("modelName") && model.isEmpty())
            model = xml.readElementText().simplified();
        else if (tag == QLatin1String("URLBase"))
            base = QUrl(xml.readElementText().trimmed());
        else if (tag == QLatin1String("serviceType"))
            service = xml.readElementText().trimmed();
        else if (tag == QLatin1String("controlURL") && control.isEmpty()
                 && service.contains(QLatin1String(":ContentDirectory:")))
            control = xml.readElementText().trimmed();
    }
    const QUrl url = base.resolved(QUrl(control));
    if (control.isEmpty() || url.scheme() != QLatin1String("http") || url.host() != reply->url().host())
        return;
    const QString address = QStringLiteral("dlna") + QString::fromLatin1(url.toEncoded(QUrl::RemoveFragment)).mid(4) + QStringLiteral("#0");
    for (const QVariant &s : m_servers) {
        if (s.toMap().value(QStringLiteral("url")) == address)
            return;
    }
    QVariantMap server;
    server[QStringLiteral("name")] = name.isEmpty() ? url.host() : name;
    server[QStringLiteral("info")] = (model.isEmpty() ? QString() : model + QStringLiteral(" · ")) + url.host();
    server[QStringLiteral("url")] = address;
    m_servers.append(server);
    std::sort(m_servers.begin(), m_servers.end(), [](const QVariant &a, const QVariant &b) {
        const QVariantMap x = a.toMap(), y = b.toMap();
        const int c = QString::localeAwareCompare(x.value(QStringLiteral("name")).toString(), y.value(QStringLiteral("name")).toString());
        return c != 0 ? c < 0 : x.value(QStringLiteral("url")).toString() < y.value(QStringLiteral("url")).toString();
    });
    emit serversChanged();
}

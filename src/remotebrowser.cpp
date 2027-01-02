#include "remotebrowser.h"
#include "httpclient.h"
#include "smbclient.h"

#include <QCollator>
#include <QFile>
#include <QFutureWatcher>
#include <QSaveFile>
#include <QSet>
#include <QUrl>
#include <QtConcurrent>

#include <algorithm>

extern "C" {
#include <libavformat/avio.h>
#include <libavutil/dict.h>
#include <libavutil/error.h>
}

namespace {

// Remote URLs are handled as plain strings: FFmpeg's ftp(s)/sftp protocols take
// the path verbatim (no percent decoding), so QUrl normalisation would break
// names with spaces or '%'.
struct UrlParts {
    QString prefix; // scheme://authority
    QString path;   // starts with '/'
};

UrlParts splitUrl(const QString &url)
{
    UrlParts parts;
    const int schemeEnd = url.indexOf(QLatin1String("://"));
    if (schemeEnd < 0) {
        parts.path = url;
        return parts;
    }
    const int pathStart = url.indexOf('/', schemeEnd + 3);
    if (pathStart < 0) {
        parts.prefix = url;
        parts.path = QStringLiteral("/");
    } else {
        parts.prefix = url.left(pathStart);
        parts.path = url.mid(pathStart);
    }
    return parts;
}

QString withTrailingSlash(const QString &s)
{
    return s.endsWith('/') ? s : s + '/';
}

QString s_knownHosts;
QString s_knownCertificates;

bool isFtps(const QString &url)
{
    return url.startsWith(QLatin1String("ftps://"), Qt::CaseInsensitive);
}

// The server as it is written in the files, lower case. known_hosts: "host" or
// "[host]:port"; certificates: always "host:port", also for IPv6.
QByteArray knownName(const QString &url)
{
    const QString prefix = splitUrl(url).prefix;
    QString host = prefix.mid(prefix.indexOf(QLatin1String("://")) + 3);
    host = host.mid(host.lastIndexOf('@') + 1).toLower();
    const bool ftps = isFtps(url);
    QString port = ftps ? QStringLiteral("21") : QStringLiteral("22");
    const int colon = host.lastIndexOf(':');
    if (host.startsWith('[')) {
        const int end = host.indexOf(']');
        if (colon > end)
            port = host.mid(colon + 1);
        host = host.mid(1, end - 1);
    } else if (colon >= 0) {
        port = host.mid(colon + 1);
        host = host.left(colon);
    }
    if (ftps)
        host += ':' + port;
    else if (port != QLatin1String("22"))
        host = QStringLiteral("[%1]:%2").arg(host, port);
    return host.toUtf8();
}

// folders first, then by name with numbers in their natural order
void sortEntries(QVector<MediaEntry> &entries)
{
    QCollator collator;
    collator.setNumericMode(true);
    collator.setCaseSensitivity(Qt::CaseInsensitive);
    std::sort(entries.begin(), entries.end(), [&collator](const MediaEntry &a, const MediaEntry &b) {
        if (a.isDir != b.isDir)
            return a.isDir;
        return collator.compare(a.name, b.name) < 0;
    });
}

} // namespace

void RemoteBrowser::setKnownServerFiles(const QString &hosts, const QString &certificates)
{
    s_knownHosts = hosts;
    s_knownCertificates = certificates;
    qputenv("FLIMMER_KNOWN_HOSTS", QFile::encodeName(hosts));
    qputenv("FLIMMER_KNOWN_CERTS", QFile::encodeName(certificates));
}

void RemoteBrowser::trustHostKey()
{
    const QByteArray host = knownName(m_url);
    const QString file = isFtps(m_url) ? s_knownCertificates : s_knownHosts;
    QFile in(file);
    if (in.open(QIODevice::ReadOnly)) {
        QByteArray rest;
        while (!in.atEnd()) {
            const QByteArray line = in.readLine();
            if (line.left(line.indexOf(' ')) != host)
                rest += line;
        }
        in.close();
        QSaveFile out(file);
        if (out.open(QIODevice::WriteOnly)) {
            out.write(rest);
            out.commit();
        }
    }
    reload();
}

RemoteBrowser::RemoteBrowser(QObject *parent)
    : QAbstractListModel(parent)
{
}

int RemoteBrowser::rowCount(const QModelIndex &parent) const
{
    return parent.isValid() ? 0 : m_visible.size();
}

QVariant RemoteBrowser::data(const QModelIndex &index, int role) const
{
    if (!index.isValid() || index.row() >= m_visible.size())
        return QVariant();
    const Entry &e = m_visible.at(index.row());
    switch (role) {
    case NameRole: return e.name;
    case UrlRole: return urlOf(e);
    case IsDirRole: return e.isDir;
    case SizeRole: return e.size;
    case KindRole: return e.kind;
    default: return QVariant();
    }
}

QHash<int, QByteArray> RemoteBrowser::roleNames() const
{
    return {
        { NameRole, "name" },
        { UrlRole, "url" },
        { IsDirRole, "isDir" },
        { SizeRole, "size" },
        { KindRole, "kind" },
    };
}

QString RemoteBrowser::displayUrl() const
{
    return hidePassword(m_url);
}

QString RemoteBrowser::path() const
{
    if (m_url.startsWith(QLatin1String("dlna://")))
        return QString(); // object numbers say nothing
    return splitUrl(m_url).path;
}

bool RemoteBrowser::atRoot() const
{
    return path() == QLatin1String("/");
}

void RemoteBrowser::setShowAllFiles(bool all)
{
    if (all == m_showAllFiles)
        return;
    m_showAllFiles = all;
    emit showAllFilesChanged();
    beginResetModel();
    rebuildVisible();
    endResetModel();
}

void RemoteBrowser::open(const QString &url)
{
    const UrlParts parts = splitUrl(url);
    const QString normalized = url.startsWith(QLatin1String("dlna://"))
            ? url : parts.prefix + withTrailingSlash(parts.path);
    if (normalized != m_url) {
        m_url = normalized;
        emit urlChanged();
    }
    reload();
}

void RemoteBrowser::reload()
{
    if (m_url.isEmpty())
        return;
    const int generation = ++m_generation;
    if (!m_busy) {
        m_busy = true;
        emit busyChanged();
    }
    if (!m_error.isEmpty()) {
        m_error.clear();
        m_hostKeyChanged = false;
        emit errorChanged();
    }

    auto *watcher = new QFutureWatcher<Listing>(this);
    connect(watcher, &QFutureWatcher<Listing>::finished, this, [this, watcher]() {
        applyListing(watcher->result());
        watcher->deleteLater();
    });
    watcher->setFuture(QtConcurrent::run(&RemoteBrowser::list, generation, m_url));
}

void RemoteBrowser::up()
{
    UrlParts parts = splitUrl(m_url);
    QString p = parts.path;
    if (p.endsWith('/'))
        p.chop(1);
    const int slash = p.lastIndexOf('/');
    if (slash < 0)
        return;
    open(parts.prefix + p.left(slash + 1));
}

QString RemoteBrowser::childUrl(const QString &name) const
{
    return withTrailingSlash(m_url) + name;
}

QStringList RemoteBrowser::videoUrls() const
{
    QStringList urls;
    for (const Entry &e : m_visible) {
        if (e.kind == QLatin1String("video") || e.kind == QLatin1String("audio"))
            urls << urlOf(e);
    }
    return urls;
}

QVariantMap RemoteBrowser::titles() const
{
    QVariantMap map;
    for (const Entry &e : m_all) {
        if (!e.isDir && !e.url.isEmpty())
            map.insert(e.url, e.name);
    }
    return map;
}

QString RemoteBrowser::playUrl(const QString &url)
{
    if (url.startsWith(QLatin1String("smb://")))
        return QStringLiteral("flimmer") + url;
    return Dav::httpUrl(url);
}

QVariantMap RemoteBrowser::subtitleMap() const
{
    QVariantMap map;
    QVector<const Entry *> subs;
    for (const Entry &e : m_all) {
        if (e.kind == QLatin1String("subtitle"))
            subs << &e;
    }
    for (const Entry &e : m_all) {
        if (e.kind != QLatin1String("video"))
            continue;
        if (!e.subtitles.isEmpty()) {
            map.insert(urlOf(e), e.subtitles);
            continue;
        }
        const QString base = e.name.left(e.name.lastIndexOf('.')).toLower();
        QStringList urls;
        for (const Entry *s : subs) {
            if (s->name.toLower().startsWith(base))
                urls << childUrl(s->name);
        }
        if (!urls.isEmpty())
            map.insert(childUrl(e.name), urls);
    }
    return map;
}

QString RemoteBrowser::hidePassword(const QString &url)
{
    const UrlParts parts = splitUrl(url);
    const int schemeEnd = parts.prefix.indexOf(QLatin1String("://"));
    if (schemeEnd < 0)
        return url;
    QString authority = parts.prefix.mid(schemeEnd + 3);
    const int at = authority.lastIndexOf('@');
    if (at >= 0) {
        QString cred = authority.left(at);
        const int colon = cred.indexOf(':');
        if (colon >= 0)
            cred = cred.left(colon);
        authority = QUrl::fromPercentEncoding(cred.toUtf8()) + authority.mid(at);
    }
    return parts.prefix.left(schemeEnd + 3) + authority + parts.path;
}

QString RemoteBrowser::kindOf(const QString &fileName)
{
    static const QSet<QString> video = {
        "mkv", "mp4", "m4v", "avi", "mov", "webm", "wmv", "asf", "flv", "mpg", "mpeg",
        "m2ts", "mts", "ts", "vob", "ogv", "3gp", "3g2", "divx", "xvid", "rm", "rmvb",
        "f4v", "mxf", "dv", "y4m", "m3u8", "nut", "ivf", "obu", "hevc", "h264", "264", "265",
    };
    static const QSet<QString> audio = {
        "mp3", "m4a", "aac", "flac", "ogg", "oga", "opus", "wav", "wma", "ac3", "eac3",
        "dts", "mka", "ape", "wv", "alac", "aiff", "aif", "mpc", "tta", "thd",
    };
    static const QSet<QString> subtitle = {
        "srt", "ass", "ssa", "vtt", "sub", "idx", "sup", "smi", "txt", "lrc",
    };
    const QString ext = fileName.section('.', -1).toLower();
    if (!fileName.contains('.'))
        return QStringLiteral("other");
    if (video.contains(ext)) return QStringLiteral("video");
    if (audio.contains(ext)) return QStringLiteral("audio");
    if (subtitle.contains(ext)) return QStringLiteral("subtitle");
    return QStringLiteral("other");
}

// Runs on a worker thread.
RemoteBrowser::Listing RemoteBrowser::list(int generation, const QString &url)
{
    Listing result;
    result.generation = generation;
    result.url = url;

    const QString scheme = url.left(url.indexOf(QLatin1String("://")));
    if (scheme != QLatin1String("ftp") && scheme != QLatin1String("ftps") && scheme != QLatin1String("sftp")) {
        MediaListing other = scheme == QLatin1String("smb") ? SmbClient(url).list()
                           : scheme == QLatin1String("dlna") ? Dlna::list(url)
                           : Dav::list(url);
        result.error = other.error;
        result.entries = other.entries;
        for (Entry &e : result.entries) {
            if (e.isDir)
                e.kind = QStringLiteral("dir");
            else if (e.kind.isEmpty())
                e.kind = kindOf(e.name);
        }
        // A media server may mean its order (newest first, episodes), but a
        // plain alphabetical one puts "Folge 10" before "Folge 2".
        const bool plain = std::is_sorted(result.entries.constBegin(), result.entries.constEnd(),
                                          [](const Entry &a, const Entry &b) {
            return a.name.compare(b.name, Qt::CaseInsensitive) < 0;
        });
        if (!other.keepOrder || plain)
            sortEntries(result.entries);
        return result;
    }

    AVDictionary *opts = nullptr;
    av_dict_set(&opts, "timeout", "15000000", 0);     // µs, ftp(s) and sftp
    av_dict_set(&opts, "rw_timeout", "15000000", 0);  // µs, generic

    AVIODirContext *dir = nullptr;
    int ret = avio_open_dir(&dir, url.toUtf8().constData(), &opts);
    av_dict_free(&opts);
    if (ret < 0) {
        result.hostKeyChanged = ret == AVERROR(EKEYREJECTED);
        char buf[AV_ERROR_MAX_STRING_SIZE] = { 0 };
        av_strerror(ret, buf, sizeof(buf));
        result.error = ret == AVERROR(EPROTONOSUPPORT) && scheme == QLatin1String("ftps")
                ? tr("Der Server bietet keine Verschlüsselung (FTPS) an") : QString::fromUtf8(buf);
        return result;
    }

    AVIODirEntry *entry = nullptr;
    while ((ret = avio_read_dir(dir, &entry)) >= 0 && entry) {
        const QString name = QString::fromUtf8(entry->name);
        if (name != QLatin1String(".") && name != QLatin1String("..") && !name.isEmpty()) {
            Entry e;
            e.name = name;
            e.size = entry->size;
            e.kind = kindOf(name);
            switch (entry->type) {
            case AVIO_ENTRY_DIRECTORY:
                e.isDir = true;
                break;
            case AVIO_ENTRY_FILE:
                e.isDir = false;
                break;
            default:
                // Symlinks and servers that only answer NLST: anything without
                // a known media extension is offered as a directory.
                e.isDir = e.kind == QLatin1String("other") && e.size <= 0;
                break;
            }
            if (e.isDir)
                e.kind = QStringLiteral("dir");
            result.entries.append(e);
        }
        avio_free_directory_entry(&entry);
    }
    if (ret < 0 && result.entries.isEmpty()) {
        char buf[AV_ERROR_MAX_STRING_SIZE] = { 0 };
        av_strerror(ret, buf, sizeof(buf));
        result.error = QString::fromUtf8(buf);
    }
    avio_close_dir(&dir);

    sortEntries(result.entries);
    return result;
}

void RemoteBrowser::applyListing(const Listing &listing)
{
    if (listing.generation != m_generation)
        return; // superseded by a newer request

    beginResetModel();
    m_all = listing.entries;
    rebuildVisible();
    endResetModel();

    m_busy = false;
    emit busyChanged();
    if (m_error != listing.error) {
        m_error = listing.error;
        m_hostKeyChanged = listing.hostKeyChanged;
        emit errorChanged();
    }
}

void RemoteBrowser::rebuildVisible()
{
    m_visible.clear();
    for (const Entry &e : m_all) {
        if (m_showAllFiles || e.isDir || e.kind != QLatin1String("other"))
            m_visible.append(e);
    }
}

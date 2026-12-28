#include "smbclient.h"

#include <QCoreApplication>
#include <QElapsedTimer>
#include <QMutex>
#include <QUrl>

#include <mpv/client.h>
#include <mpv/stream_cb.h>

#include <cerrno>
#include <cstdint>
#include <cstring>
#include <ctime>
#include <fcntl.h>
#include <poll.h>
#include <vector>

extern "C" {
#include <smb2/smb2.h>
#include <smb2/libsmb2.h>
#include <smb2/libsmb2-raw.h>
#include <smb2/libsmb2-dcerpc-srvsvc.h>
}

namespace {

QMutex s_contexts; // libsmb2 keeps all contexts in one list without a lock
QMutex s_errorLock;
QString s_fileError;

void setFileError(const QString &error)
{
    QMutexLocker locker(&s_errorLock);
    s_fileError = error;
}

QString text(const char *german)
{
    return QCoreApplication::translate("SmbClient", german);
}

} // namespace

struct SmbClient::Reply
{
    bool done = false;
    int status = 0;
    void *data = nullptr;
};

SmbClient::SmbClient(const QString &url)
{
    QString rest = url.mid(url.indexOf(QLatin1String("://")) + 3);
    const int slash = rest.indexOf('/');
    QString path = slash < 0 ? QString() : rest.mid(slash + 1);
    QString authority = slash < 0 ? rest : rest.left(slash);
    const int at = authority.lastIndexOf('@');
    if (at >= 0) {
        const QString cred = authority.left(at);
        authority = authority.mid(at + 1);
        const int colon = cred.indexOf(':');
        m_user = QUrl::fromPercentEncoding(cred.left(colon < 0 ? cred.size() : colon).toUtf8());
        if (colon >= 0)
            m_password = QUrl::fromPercentEncoding(cred.mid(colon + 1).toUtf8());
    }
    m_host = authority;
    // DOMAIN\user, DOMAIN;user
    const int sep = qMax(m_user.indexOf('\\'), m_user.indexOf(';'));
    if (sep >= 0) {
        m_domain = m_user.left(sep);
        m_user = m_user.mid(sep + 1);
    }
    while (path.endsWith('/'))
        path.chop(1);
    m_share = path.section('/', 0, 0);
    m_path = path.section('/', 1);
}

SmbClient::~SmbClient()
{
    disconnect();
}

void SmbClient::onReply(smb2_context *, int status, void *data, void *self)
{
    Reply *reply = static_cast<Reply *>(self);
    reply->done = true;
    reply->status = status;
    reply->data = data;
}

void SmbClient::setError(int status)
{
    const quint32 nt = m_smb ? quint32(smb2_get_nterror(m_smb)) : 0;
    const QString detail = m_smb ? QString::fromUtf8(smb2_get_error(m_smb)).simplified() : QString();
    if (nt == SMB2_STATUS_LOGON_FAILURE)
        m_error = text(QT_TRANSLATE_NOOP("SmbClient", "Anmeldung fehlgeschlagen – Benutzer und Passwort prüfen"));
    else if (nt == SMB2_STATUS_ACCESS_DENIED || status == -EACCES)
        m_error = text(QT_TRANSLATE_NOOP("SmbClient", "Zugriff verweigert"));
    else if (nt == SMB2_STATUS_BAD_NETWORK_NAME)
        m_error = text(QT_TRANSLATE_NOOP("SmbClient", "Diese Freigabe gibt es auf dem Server nicht"));
    else if (status == -ENOENT)
        m_error = text(QT_TRANSLATE_NOOP("SmbClient", "Datei oder Ordner nicht gefunden"));
    else if (detail.startsWith(QLatin1String("Socket connect")) || detail.startsWith(QLatin1String("Invalid address"))
             || detail.contains(QLatin1String("resolve")))
        m_error = text(QT_TRANSLATE_NOOP("SmbClient", "Keine Verbindung zum Server"));
    else if (status == -ETIMEDOUT)
        m_error = text(QT_TRANSLATE_NOOP("SmbClient", "Der Server antwortet nicht"));
    else
        m_error = detail.isEmpty() ? QString::fromLocal8Bit(strerror(status < 0 ? -status : EIO)) : detail;
}

bool SmbClient::wait(Reply &reply, int seconds)
{
    QElapsedTimer timer;
    timer.start();
    while (!reply.done) {
        if (m_cancelled) {
            m_error = QStringLiteral("cancelled");
            return false;
        }
        if (timer.elapsed() > seconds * 1000) {
            setError(-ETIMEDOUT);
            return false;
        }
        size_t count = 0;
        int next = -1; // while connecting: when to try the next address, too
        const t_socket *fds = smb2_get_fds(m_smb, &count, &next);
        if (count == 0) {
            setError(-ECONNREFUSED);
            return false;
        }
        std::vector<pollfd> polls(count);
        for (size_t i = 0; i < count; ++i) {
            polls[i].fd = fds[i];
            polls[i].events = short(smb2_which_events(m_smb));
            polls[i].revents = 0;
        }
        // short waits, to notice cancel()
        const int ready = poll(polls.data(), nfds_t(count), next >= 0 ? qMin(next, 200) : 200);
        if (ready < 0 && errno != EINTR) {
            setError(-errno);
            return false;
        }
        int ret = 0;
        if (ready == 0 && next >= 0) {
            ret = smb2_service_fd(m_smb, -1, 0);
        } else {
            for (const pollfd &p : polls) {
                if (p.revents && !reply.done && (ret = smb2_service_fd(m_smb, p.fd, p.revents)) < 0)
                    break;
            }
        }
        if (ret < 0 && !reply.done) {
            setError(-EIO);
            return false;
        }
    }
    if (reply.status < 0) {
        setError(reply.status);
        return false;
    }
    return true;
}

bool SmbClient::connectShare(const QString &share)
{
    disconnect();
    m_error.clear();
    {
        QMutexLocker locker(&s_contexts);
        m_smb = smb2_init_context();
    }
    if (!m_smb) {
        setError(-ENOMEM);
        return false;
    }
    smb2_set_security_mode(m_smb, SMB2_NEGOTIATE_SIGNING_ENABLED);
    if (!m_domain.isEmpty())
        smb2_set_domain(m_smb, m_domain.toUtf8().constData());
    const QByteArray user = m_user.isEmpty() ? QByteArray("Guest") : m_user.toUtf8();
    smb2_set_user(m_smb, user.constData());
    smb2_set_password(m_smb, m_password.toUtf8().constData());

    Reply reply;
    const int ret = smb2_connect_share_async(m_smb, m_host.toUtf8().constData(), share.toUtf8().constData(),
                                             user.constData(), onReply, &reply);
    bool ok = ret >= 0;
    if (!ok)
        setError(ret);
    else
        ok = wait(reply, 15);
    if (!ok)
        disconnect(); // before reply goes away: a late callback would write to it
    return ok;
}

void SmbClient::disconnect()
{
    if (!m_smb)
        return;
    QMutexLocker locker(&s_contexts);
    smb2_destroy_context(m_smb); // closes the socket; the server drops open files
    m_smb = nullptr;
    m_file = nullptr;
}

MediaListing SmbClient::list()
{
    MediaListing result;
    if (m_share.isEmpty()) {
        Reply reply;
        if (connectShare(QStringLiteral("IPC$"))) {
            const int ret = smb2_share_enum_async(m_smb, SHARE_INFO_1, onReply, &reply);
            if (ret < 0) {
                setError(ret);
            } else if (wait(reply, 20) && reply.data) {
                auto *rep = static_cast<srvsvc_NetrShareEnum_rep *>(reply.data);
                const auto &level = rep->ses.ShareInfo.Level1;
                for (quint32 i = 0; level.Buffer && i < level.EntriesRead; ++i) {
                    const auto &info = level.Buffer->share_info_1[i];
                    const QString name = QString::fromUtf8(info.netname.utf8);
                    if ((info.type & 3) != SHARE_TYPE_DISKTREE || (info.type & SHARE_TYPE_HIDDEN)
                            || name.endsWith('$') || name.isEmpty())
                        continue;
                    MediaEntry e;
                    e.name = name;
                    e.isDir = true;
                    result.entries.append(e);
                }
                smb2_free_data(m_smb, rep);
            }
            disconnect(); // while reply still exists
        }
    } else if (connectShare(m_share)) {
        Reply reply;
        const int ret = smb2_opendir_async(m_smb, m_path.toUtf8().constData(), onReply, &reply);
        if (ret < 0) {
            setError(ret);
        } else if (wait(reply, 30) && reply.data) {
            auto *dir = static_cast<smb2dir *>(reply.data);
            while (const smb2dirent *d = smb2_readdir(m_smb, dir)) {
                MediaEntry e;
                e.name = QString::fromUtf8(d->name);
                if (e.name == QLatin1String(".") || e.name == QLatin1String("..")
                        || e.name.startsWith(QLatin1String("._"))) // macOS leaves these
                    continue;
                e.isDir = d->st.smb2_type == SMB2_TYPE_DIRECTORY;
                e.size = qint64(d->st.smb2_size);
                result.entries.append(e);
            }
            smb2_closedir(m_smb, dir);
        }
        disconnect();
    }
    result.error = m_error;
    return result;
}

bool SmbClient::openFile()
{
    if (m_file)
        return true;
    if (m_failed)
        return false;
    m_failed = m_size < 0; // until it was open once
    if (!connectShare(m_share))
        return false;
    Reply open;
    int ret = smb2_open_async(m_smb, m_path.toUtf8().constData(), O_RDONLY, onReply, &open);
    if (ret < 0) {
        setError(ret);
    } else if (wait(open, 20) && open.data) {
        m_file = static_cast<smb2fh *>(open.data);
        smb2_stat_64 st;
        memset(&st, 0, sizeof(st));
        Reply stat;
        ret = smb2_fstat_async(m_smb, m_file, &st, onReply, &stat);
        if (ret < 0) {
            setError(ret);
        } else if (wait(stat, 20)) {
            m_size = qint64(st.smb2_size);
            m_failed = false;
            return true;
        }
        disconnect(); // while st and stat still exist
        return false;
    }
    disconnect();
    return false;
}

qint64 SmbClient::size()
{
    return openFile() ? m_size : -1;
}

qint64 SmbClient::read(char *buffer, quint64 bytes, quint64 offset)
{
    for (int attempt = 0; attempt < 2 && !m_cancelled; ++attempt) {
        if (!openFile())
            continue;
        if (qint64(offset) >= m_size)
            return 0;
        const quint32 count = quint32(qMin<quint64>(qMin<quint64>(bytes, 1024 * 1024), smb2_get_max_read_size(m_smb)));
        Reply reply;
        const int ret = smb2_pread_async(m_smb, m_file, reinterpret_cast<uint8_t *>(buffer), count, offset,
                                         onReply, &reply);
        if (ret < 0)
            setError(ret);
        else if (wait(reply, 20))
            return reply.status;
        disconnect(); // so that nothing writes to buffer later
    }
    return -1;
}

// ---------------------------------------------------------------- mpv stream

namespace {

const quint64 kFirstBlock = 128 * 1024;
const quint64 kBiggestBlock = 1024 * 1024;

struct Stream
{
    explicit Stream(const QString &url) : client(url) {}
    SmbClient client;
    quint64 offset = 0;
    // mpv asks for small pieces; one round trip for each would be slow over
    // Wi-Fi. While it reads on, bigger blocks are fetched ahead.
    std::vector<char> block;
    quint64 blockStart = 0;
    quint64 blockSize = 0;
    quint64 nextBlock = kFirstBlock;
};

int64_t streamRead(void *cookie, char *buf, uint64_t bytes)
{
    Stream *s = static_cast<Stream *>(cookie);
    const quint64 blockEnd = s->blockStart + s->blockSize;
    if (s->offset < s->blockStart || s->offset >= blockEnd) {
        const bool readingOn = s->blockSize > 0 && s->offset == blockEnd;
        s->nextBlock = readingOn ? qMin(s->nextBlock * 2, kBiggestBlock) : kFirstBlock;
        if (s->block.size() < s->nextBlock)
            s->block.resize(s->nextBlock);
        s->blockSize = 0;
        const qint64 n = s->client.read(s->block.data(), s->nextBlock, s->offset);
        if (n < 0)
            setFileError(s->client.error());
        if (n <= 0)
            return n;
        s->blockStart = s->offset;
        s->blockSize = quint64(n);
    }
    const quint64 at = s->offset - s->blockStart;
    const quint64 n = qMin<quint64>(bytes, s->blockSize - at);
    memcpy(buf, s->block.data() + at, n);
    s->offset += n;
    return int64_t(n);
}

int64_t streamSeek(void *cookie, int64_t offset)
{
    static_cast<Stream *>(cookie)->offset = quint64(offset);
    return offset;
}

int64_t streamSize(void *cookie)
{
    Stream *s = static_cast<Stream *>(cookie);
    const qint64 n = s->client.size();
    if (n < 0)
        setFileError(s->client.error());
    return n < 0 ? int64_t(MPV_ERROR_UNSUPPORTED) : n;
}

void streamCancel(void *cookie) { static_cast<Stream *>(cookie)->client.cancel(); }
void streamClose(void *cookie) { delete static_cast<Stream *>(cookie); }

// Connects only when mpv reads: from then on leaving the page can cancel it.
int streamOpen(void *, char *uri, mpv_stream_cb_info *info)
{
    setFileError(QString());
    info->cookie = new Stream(QString::fromUtf8(uri));
    info->read_fn = streamRead;
    info->seek_fn = streamSeek;
    info->size_fn = streamSize;
    info->close_fn = streamClose;
    info->cancel_fn = streamCancel;
    return 0;
}

} // namespace

void SmbClient::registerProtocol(mpv_handle *mpv)
{
    if (mpv_stream_cb_add_ro(mpv, "flimmersmb", nullptr, streamOpen) < 0)
        qWarning("[flimmer] could not register the SMB protocol");
}

QString SmbClient::lastFileError()
{
    QMutexLocker locker(&s_errorLock);
    return s_fileError;
}

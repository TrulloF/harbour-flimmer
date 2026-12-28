#ifndef SMBCLIENT_H
#define SMBCLIENT_H

#include "mediaentry.h"

#include <atomic>

struct mpv_handle;
struct smb2_context;
struct smb2fh;

// A connection to an SMB2/3 share with libsmb2, used by one thread at a time;
// only cancel() may be called from another one. Addresses are plain strings,
// like for FTP: smb://user:password@host:port/share/folder/file with the
// credentials percent-encoded and the path as it is.
class SmbClient
{
public:
    explicit SmbClient(const QString &url);
    ~SmbClient();

    // the folder of the address; without a share the shares of the server
    MediaListing list();

    // reading the file of the address; connects when needed, once more when
    // the connection was lost
    qint64 size();
    qint64 read(char *buffer, quint64 bytes, quint64 offset); // 0: end, -1: error
    void cancel() { m_cancelled = true; }
    QString error() const { return m_error; }

    // makes "flimmersmb://" known to mpv ("smb" would be taken by FFmpeg)
    static void registerProtocol(mpv_handle *mpv);
    // why the last file could not be opened or read; empty if it could
    static QString lastFileError();

private:
    struct Reply;
    static void onReply(smb2_context *smb2, int status, void *data, void *self);

    bool connectShare(const QString &share);
    bool openFile();
    void disconnect();
    // runs the connection until the reply is there; false: failed, see m_error
    bool wait(Reply &reply, int seconds);
    void setError(int status);

    QString m_host, m_user, m_domain, m_password, m_share, m_path;
    QString m_error;
    std::atomic<bool> m_cancelled{false};
    smb2_context *m_smb = nullptr;
    smb2fh *m_file = nullptr;
    qint64 m_size = -1;
    bool m_failed = false; // never could be opened: no use in trying again
};

#endif // SMBCLIENT_H

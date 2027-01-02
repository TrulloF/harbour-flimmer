#ifndef REMOTEBROWSER_H
#define REMOTEBROWSER_H

#include "mediaentry.h"

#include <QAbstractListModel>
#include <QVector>

// QML type "RemoteBrowser": lists a folder on a server. ftp(s):// and sftp:// use
// FFmpeg's avio_open_dir, so browsing and playback use the same protocol code
// and the same credentials in the URL; smb:// see smbclient.h, dav://, davs://
// and dlna:// see httpclient.h.
class RemoteBrowser : public QAbstractListModel
{
    Q_OBJECT
    Q_PROPERTY(QString url READ url NOTIFY urlChanged)
    Q_PROPERTY(QString displayUrl READ displayUrl NOTIFY urlChanged)
    Q_PROPERTY(QString path READ path NOTIFY urlChanged)
    Q_PROPERTY(bool atRoot READ atRoot NOTIFY urlChanged)
    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)
    Q_PROPERTY(QString error READ error NOTIFY errorChanged)
    // the SFTP or FTPS server shows another key than the remembered one
    Q_PROPERTY(bool hostKeyChanged READ hostKeyChanged NOTIFY errorChanged)
    Q_PROPERTY(bool showAllFiles READ showAllFiles WRITE setShowAllFiles NOTIFY showAllFilesChanged)

public:
    enum Roles { NameRole = Qt::UserRole + 1, UrlRole, IsDirRole, SizeRole, KindRole };

    using Entry = MediaEntry;

    explicit RemoteBrowser(QObject *parent = nullptr);

    int rowCount(const QModelIndex &parent = QModelIndex()) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

    QString url() const { return m_url; }
    QString displayUrl() const;
    QString path() const;
    bool atRoot() const;
    bool busy() const { return m_busy; }
    QString error() const { return m_error; }
    bool hostKeyChanged() const { return m_hostKeyChanged; }
    bool showAllFiles() const { return m_showAllFiles; }
    void setShowAllFiles(bool all);

    Q_INVOKABLE void open(const QString &url);
    Q_INVOKABLE void reload();
    Q_INVOKABLE void up();
    // Accepts the server's new key: forgets the old one and connects again.
    Q_INVOKABLE void trustHostKey();
    // files with the known servers for FFmpeg, set once in main(): known_hosts
    // for SFTP (patch 0003), the certificates for FTPS (patch 0005)
    static void setKnownServerFiles(const QString &hosts, const QString &certificates);
    // URL of an entry of the current directory.
    Q_INVOKABLE QString childUrl(const QString &name) const;
    // {url: name} of the files, if the name does not follow from the URL
    // (media servers); otherwise empty.
    Q_INVOKABLE QVariantMap titles() const;
    // The address mpv gets for url: SMB and WebDAV have their own there.
    static QString playUrl(const QString &url);
    // URLs of all video files in the current directory, in list order.
    Q_INVOKABLE QStringList videoUrls() const;
    // Subtitle files next to a video that share its base name
    // ("Film.mkv" -> "Film.srt", "Film.de.srt", ...). Keys are video URLs.
    Q_INVOKABLE QVariantMap subtitleMap() const;

    // URL without password, for display.
    static QString hidePassword(const QString &url);
    static QString kindOf(const QString &fileName);

signals:
    void urlChanged();
    void busyChanged();
    void errorChanged();
    void showAllFilesChanged();

private:
    struct Listing {
        int generation;
        QString url;
        QVector<Entry> entries;
        QString error;
        bool hostKeyChanged = false;
    };
    static Listing list(int generation, const QString &url);
    void applyListing(const Listing &listing);
    void rebuildVisible();
    QString urlOf(const Entry &e) const { return e.url.isEmpty() ? childUrl(e.name) : e.url; }

    QString m_url;
    bool m_busy = false;
    QString m_error;
    bool m_hostKeyChanged = false;
    bool m_showAllFiles = false;
    int m_generation = 0;
    QVector<Entry> m_all;
    QVector<Entry> m_visible;
};

#endif // REMOTEBROWSER_H

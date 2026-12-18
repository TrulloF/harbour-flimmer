#ifndef REMOTEBROWSER_H
#define REMOTEBROWSER_H

#include <QAbstractListModel>
#include <QVector>

// QML type "RemoteBrowser": lists a remote directory (ftp://, sftp://) with
// FFmpeg's avio_open_dir, so browsing and playback use the same protocol code
// and the same credentials in the URL.
class RemoteBrowser : public QAbstractListModel
{
    Q_OBJECT
    Q_PROPERTY(QString url READ url NOTIFY urlChanged)
    Q_PROPERTY(QString displayUrl READ displayUrl NOTIFY urlChanged)
    Q_PROPERTY(QString path READ path NOTIFY urlChanged)
    Q_PROPERTY(bool atRoot READ atRoot NOTIFY urlChanged)
    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)
    Q_PROPERTY(QString error READ error NOTIFY errorChanged)
    // the SFTP server shows another key than the remembered one
    Q_PROPERTY(bool hostKeyChanged READ hostKeyChanged NOTIFY errorChanged)
    Q_PROPERTY(bool showAllFiles READ showAllFiles WRITE setShowAllFiles NOTIFY showAllFilesChanged)

public:
    enum Roles { NameRole = Qt::UserRole + 1, UrlRole, IsDirRole, SizeRole, KindRole };

    struct Entry {
        QString name;
        bool isDir = false;
        qint64 size = -1;
        QString kind; // "dir", "video", "audio", "subtitle", "other"
    };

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
    // known_hosts file for FFmpeg (patch 0003), set once in main()
    static void setKnownHostsFile(const QString &path);
    // URL of an entry of the current directory.
    Q_INVOKABLE QString childUrl(const QString &name) const;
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

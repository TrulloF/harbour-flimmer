#include "recentpictures.h"

#include <QCryptographicHash>
#include <QDateTime>
#include <QDir>
#include <QFileInfo>
#include <QStandardPaths>
#include <QUrl>

RecentPictures::RecentPictures(QObject *parent)
    : QObject(parent)
    , m_dir(QStandardPaths::writableLocation(QStandardPaths::CacheLocation) + QStringLiteral("/recent"))
{
    QDir().mkpath(m_dir);
}

QString RecentPictures::fileFor(const QString &url) const
{
    return m_dir + QLatin1Char('/')
            + QString::fromLatin1(QCryptographicHash::hash(url.toUtf8(), QCryptographicHash::Sha1).toHex())
            + QStringLiteral(".jpg");
}

QString RecentPictures::newFileFor(const QString &url) const
{
    QString file = fileFor(url);
    file.chop(4);
    return file + QStringLiteral("-new.jpg"); // mpv takes the format from the ending
}

QString RecentPictures::source(const QString &url) const
{
    const QString file = fileFor(url);
    const QFileInfo added(newFileFor(url));
    if (added.size() > 0) {
        // A frame of one colour (fades, the end) compresses to almost nothing:
        // it must not replace a picture that shows something.
        if (added.size() < 12000 && QFile::exists(file)) {
            QFile::remove(added.filePath());
        } else {
            QFile::remove(file);
            QFile::rename(added.filePath(), file);
        }
    }

    const QFileInfo fi(file);
    if (!fi.isFile() || fi.size() == 0)
        return QString();
    // the query is ignored for local files, but makes QML load a new picture
    return QUrl::fromLocalFile(fi.filePath()).toString() + QLatin1Char('?')
            + QString::number(fi.lastModified().toMSecsSinceEpoch());
}

void RecentPictures::keepOnly(const QStringList &urls)
{
    QStringList keep;
    for (const QString &url : urls)
        keep << fileFor(url) << newFileFor(url);
    const QFileInfoList files = QDir(m_dir).entryInfoList(QStringList(QStringLiteral("*.jpg")), QDir::Files);
    for (const QFileInfo &fi : files) {
        if (!keep.contains(fi.filePath()))
            QFile::remove(fi.filePath());
    }
}

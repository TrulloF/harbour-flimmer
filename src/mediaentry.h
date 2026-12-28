#ifndef MEDIAENTRY_H
#define MEDIAENTRY_H

#include <QString>
#include <QStringList>
#include <QVector>

// One line of a folder on a server, however it was read.
struct MediaEntry {
    QString name;
    bool isDir = false;
    qint64 size = -1;
    QString kind;           // "dir", "video", "audio", "subtitle", "other"
    // only from media servers (DLNA), whose addresses do not follow from the name
    QString url;
    QStringList subtitles;  // addresses of subtitle files of a video
};

struct MediaListing {
    QVector<MediaEntry> entries;
    QString error;          // empty: ok
    bool keepOrder = false; // the server's order is meant
};

#endif // MEDIAENTRY_H

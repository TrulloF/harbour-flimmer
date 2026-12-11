#ifndef THUMBNAILER_H
#define THUMBNAILER_H

#include <QQuickAsyncImageProvider>
#include <QThreadPool>

// Video previews made with the bundled FFmpeg, so they also work for
// formats the system thumbnailer cannot decode (HEVC, AV1, ...).
//
// QML: Image { source: "image://flimmerthumb/" + encodeURIComponent(filePath) }
// Previews are cached as JPEG under the app's cache directory, keyed by
// path, size and modification time; failures are remembered too.
class Thumbnailer : public QQuickAsyncImageProvider
{
public:
    Thumbnailer();
    ~Thumbnailer();

    QQuickImageResponse *requestImageResponse(const QString &id, const QSize &requestedSize) override;

    static const int Width = 384; // stored preview width in pixels

private:
    QThreadPool m_pool;
};

#endif // THUMBNAILER_H

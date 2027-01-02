#ifdef QT_QML_DEBUG
#include <QtQuick>
#endif

#include <sailfishapp.h>
#include "appsettings.h"
#include <QDir>
#include <QFile>
#include <QGuiApplication>
#include <QQmlContext>
#include <QQuickView>
#include <QStandardPaths>
#include <QUrl>
#include <QtQml>

#include <clocale>

extern "C" {
#include <libavformat/avformat.h>
}

#include "mpvobject.h"
#include "remotebrowser.h"
#include "httpclient.h"
#include "secretstore.h"
#include "thumbnailer.h"
#include "mediainfo.h"
#include "filejobs.h"
#include "openrequests.h"
#include "recentpictures.h"

Q_DECL_EXPORT int main(int argc, char *argv[])
{
    // Classify our PulseAudio stream as media playback, so Sailfish's audio
    // policy routes it like other players and the volume keys control it.
    qputenv("PULSE_PROP_media.role", "x-maemo");

    QScopedPointer<QGuiApplication> app(SailfishApp::application(argc, argv));
    app->setOrganizationName(QStringLiteral("io.github.trullof"));
    app->setApplicationName(QStringLiteral("harbour-flimmer"));

    // libmpv requires the C locale for numbers; Qt sets the user's locale.
    std::setlocale(LC_NUMERIC, "C");
    const QString dataDir = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation);
    QDir().mkpath(dataDir);
    RemoteBrowser::setKnownServerFiles(dataDir + QStringLiteral("/known_hosts"),
                                       dataDir + QStringLiteral("/known_certificates"));
    avformat_network_init();

    // settings file of the app, the same type in all of our dconf-free apps
    qmlRegisterType<AppSettings>("io.github.trullof", 1, 0, "AppSettings");
    qmlRegisterType<MpvObject>("harbour.flimmer", 1, 0, "MpvPlayer");
    qmlRegisterType<RemoteBrowser>("harbour.flimmer", 1, 0, "RemoteBrowser");
    qmlRegisterType<MediaServers>("harbour.flimmer", 1, 0, "MediaServers");

    // Files to play: the command line ("Open with" when started that way) and
    // D-Bus openUrl(), which also reaches an already running Flimmer.
    OpenRequests openRequests;
    openRequests.openUrl(app->arguments().mid(1));
    openRequests.registerOnBus();

    // declared before the view, so they outlive the QML engine
    SecretStore secrets;
    MediaInfo mediaInfo;
    FileJobs fileJobs;
    RecentPictures recentPictures;
    // the position to resume at follows a moved file and goes with a deleted one
    QObject::connect(&fileJobs, &FileJobs::finished,
                     [](const QString &op, const QString &path, const QString &target, bool ok) {
        if (!ok || op == QLatin1String("copy"))
            return;
        const QString from = MpvObject::watchLaterFile(path);
        if (op == QLatin1String("move")) {
            const QString to = MpvObject::watchLaterFile(target);
            QFile::remove(to); // of an earlier file with this path
            QFile::rename(from, to);
        } else {
            QFile::remove(from);
        }
    });
    QScopedPointer<QQuickView> view(SailfishApp::createView());
    // Keep the GL context and scene graph while in the background, otherwise
    // the mpv render context would be torn down and video would stop.
    view->setPersistentOpenGLContext(true);
    view->setPersistentSceneGraph(true);
    view->rootContext()->setContextProperty(QStringLiteral("appVersion"), QStringLiteral(APP_VERSION));
    view->rootContext()->setContextProperty(QStringLiteral("openRequests"), &openRequests);
    view->rootContext()->setContextProperty(QStringLiteral("secrets"), &secrets);
    view->rootContext()->setContextProperty(QStringLiteral("mediaInfo"), &mediaInfo);
    view->rootContext()->setContextProperty(QStringLiteral("fileJobs"), &fileJobs);
    view->rootContext()->setContextProperty(QStringLiteral("recentPictures"), &recentPictures);
    view->engine()->addImageProvider(QStringLiteral("flimmerthumb"), new Thumbnailer); // engine owns it
    view->setSource(SailfishApp::pathToMainQml());
    view->showFullScreen();

    return app->exec();
}

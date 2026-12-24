#pragma once
// Files and URLs to play, from the command line and over D-Bus.
//
// A file manager's "open" starts Flimmer through D-Bus (X-Maemo-Service in the
// desktop file) and calls openUrl(). If Flimmer runs already, the call reaches
// the running app, which plays the new file; before, the second file was lost
// (the launcher only raised the running window).

#include <QObject>
#include <QString>
#include <QStringList>

class OpenRequests : public QObject
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "io.github.trullof.flimmer")

public:
    static const char *serviceName();  // "io.github.trullof.harbour-flimmer"
    static const char *objectPath();   // "/io/github/trullof/flimmer"

    explicit OpenRequests(QObject *parent = nullptr);

    // Registers on the session bus. False if the name is taken.
    bool registerOnBus();
    // A command-line argument or URL as a local path or URL, empty if none.
    static QString normalize(const QString &arg);

    // For QML: the file that came before QML was ready, then cleared.
    // From then on new files arrive as openRequested().
    Q_INVOKABLE QString takePending();

public slots:
    // Called over D-Bus with the files or URLs to open (the first is played).
    Q_SCRIPTABLE void openUrl(const QStringList &urls);

signals:
    void openRequested(const QString &url);

private:
    QString m_pending;
    bool m_ready = false;  // QML has taken the pending file and listens
};

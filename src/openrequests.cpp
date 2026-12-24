#include "openrequests.h"

#include <QDBusConnection>
#include <QDBusError>
#include <QDir>
#include <QUrl>

const char *OpenRequests::serviceName() { return "io.github.trullof.harbour-flimmer"; }
const char *OpenRequests::objectPath() { return "/io/github/trullof/flimmer"; }

OpenRequests::OpenRequests(QObject *parent)
    : QObject(parent)
{
}

bool OpenRequests::registerOnBus()
{
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.registerObject(QString::fromLatin1(objectPath()), this,
                            QDBusConnection::ExportScriptableSlots)) {
        qWarning("Flimmer: cannot register %s on the session bus", objectPath());
        return false;
    }
    if (!bus.registerService(QString::fromLatin1(serviceName()))) {
        qWarning("Flimmer: cannot own %s: %s", serviceName(),
                 qPrintable(bus.lastError().message()));
        return false;
    }
    return true;
}

QString OpenRequests::normalize(const QString &arg)
{
    const QString a = arg.trimmed();
    if (a.isEmpty() || a.startsWith(QLatin1Char('-')))
        return QString();
    if (a.contains(QLatin1String("://")))
        return a.startsWith(QLatin1String("file://")) ? QUrl(a).toLocalFile() : a;
    return QDir::current().absoluteFilePath(a);
}

QString OpenRequests::takePending()
{
    const QString url = m_pending;
    m_pending.clear();
    m_ready = true;
    return url;
}

void OpenRequests::openUrl(const QStringList &urls)
{
    for (const QString &u : urls) {
        const QString url = normalize(u);
        if (url.isEmpty())
            continue;
        if (m_ready)
            emit openRequested(url);
        else
            m_pending = url;  // QML is not loaded yet: it asks with takePending()
        return;
    }
}

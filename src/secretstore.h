#ifndef SECRETSTORE_H
#define SECRETSTORE_H

#include <QObject>
#include <QString>
#include <QStringList>

#include <Secrets/secretmanager.h>

/*
 * Keeps server passwords in Sailfish Secrets (encrypted, bound to the device
 * lock) instead of in the app's plain dconf settings.
 *
 * The calls block for the few milliseconds the secrets daemon needs; the
 * collection unlocks together with the device (DeviceLockKeepUnlocked), so no
 * extra prompt appears. Needs the "Secrets" permission in the desktop file.
 */
class SecretStore : public QObject
{
    Q_OBJECT

public:
    explicit SecretStore(QObject *parent = nullptr);

    // Stores or replaces the secret. Returns false (see lastError()) if the
    // the last load() found nothing because Secrets refused, not because nothing is stored
    Q_INVOKABLE bool loadFailed() const { return m_loadFailed; }
    // secrets service is not available.
    Q_INVOKABLE bool store(const QString &name, const QString &value);

    // The secret, or an empty string if there is none or it cannot be read.
    Q_INVOKABLE QString load(const QString &name);

    // Deletes the secret; a missing secret counts as success.
    Q_INVOKABLE bool remove(const QString &name);

    Q_INVOKABLE QString lastError() const { return m_error; }

    // Name under which the password for a credential key such as
    // "ftp://user@host:21" is stored (a hash, so the key itself is not
    // readable from the secret names).
    Q_INVOKABLE QString nameFor(const QString &credentialKey) const;

private:
    QStringList storagePlugins() const;
    bool ensureCollection();
    bool storeNew(const QString &name, const QString &value);
    Sailfish::Secrets::Secret::Identifier identifier(const QString &name, const QString &plugin) const;

    Sailfish::Secrets::SecretManager m_manager;
    QString m_error;
    bool m_loadFailed = false;
    QString m_plugin;      // storage plugin that holds our collection (found by ensureCollection/load)
};

#endif // SECRETSTORE_H

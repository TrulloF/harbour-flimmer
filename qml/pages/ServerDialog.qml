import QtQuick 2.6
import Sailfish.Silica 1.0
import "../components/Util.js" as Util

Dialog {
    id: dialog

    // existing entry to edit, or null for a new one
    property var server: null
    // password: in = stored one, out = entered one (kept out of `result`,
    // which is saved in the settings)
    property string password
    // there is a stored password, but Sailfish Secrets did not hand it out
    property bool passwordUnreadable: false
    property var result: null

    readonly property var schemes: ["smb", "dav", "davs", "ftp", "ftps", "sftp"]
    readonly property var ports: ["445", "80", "443", "21", "21", "22"]
    readonly property string scheme: schemes[schemeBox.currentIndex]

    allowedOrientations: Orientation.All
    canAccept: Util.parseHostInput(hostField.text).host.length > 0

    onAccepted: {
        // the server field may hold a whole address ("host:port", "ftp://user@host/dir");
        // what the dedicated fields say wins over what is found there
        var parsed = Util.parseHostInput(hostField.text)
        var scheme = dialog.scheme
        var typed = ({ http: "dav", https: "davs" })[parsed.scheme] || parsed.scheme
        if (typed && schemes.indexOf(typed) >= 0)
            scheme = typed
        result = {
            name: nameField.text.trim(),
            scheme: scheme,
            host: parsed.host,
            port: parseInt(portField.text) || parsed.port || 0,
            user: userField.text.trim() || parsed.user || "",
            path: pathField.text.trim() || parsed.path || "/"
        }
        password = passwordField.text
    }

    SilicaFlickable {
        anchors.fill: parent
        contentHeight: column.height + Theme.paddingLarge

        Column {
            id: column
            width: parent.width

            DialogHeader {
                title: dialog.server ? qsTr("Server bearbeiten") : qsTr("Server hinzufügen")
                acceptText: qsTr("Speichern")
            }

            ComboBox {
                id: schemeBox
                label: qsTr("Protokoll")
                currentIndex: dialog.server ? Math.max(0, dialog.schemes.indexOf(dialog.server.scheme)) : 0
                description: dialog.scheme === "smb" ? qsTr("Freigaben von NAS, Router und Windows (SMB 2 und 3)")
                           : dialog.scheme === "dav" ? qsTr("Ohne Verschlüsselung, nur für das Heimnetz")
                           : dialog.scheme === "davs" ? qsTr("Nextcloud, ownCloud und NAS")
                           : dialog.scheme === "ftp" ? qsTr("Ohne Verschlüsselung, nur für das Heimnetz")
                           : dialog.scheme === "ftps" ? qsTr("Verschlüsselt (explizites TLS), auch für die Fritz!Box aus dem Internet") : ""
                menu: ContextMenu {
                    MenuItem { text: "SMB" }
                    MenuItem { text: "WebDAV (HTTP)" }
                    MenuItem { text: "WebDAV (HTTPS)" }
                    MenuItem { text: "FTP" }
                    MenuItem { text: "FTPS (TLS)" }
                    MenuItem { text: "SFTP (SSH)" }
                }
            }

            TextField {
                id: nameField
                width: parent.width
                label: qsTr("Name (optional)")
                text: dialog.server ? dialog.server.name || "" : ""
                EnterKey.iconSource: "image://theme/icon-m-enter-next"
                EnterKey.onClicked: hostField.focus = true
            }

            TextField {
                id: hostField
                width: parent.width
                label: qsTr("Server")
                placeholderText: "192.168.1.10"
                text: dialog.server ? dialog.server.host : ""
                focus: !dialog.server
                inputMethodHints: Qt.ImhUrlCharactersOnly | Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText
                EnterKey.iconSource: "image://theme/icon-m-enter-next"
                EnterKey.onClicked: portField.focus = true
            }

            TextField {
                id: portField
                width: parent.width
                label: qsTr("Port")
                placeholderText: dialog.ports[schemeBox.currentIndex]
                text: dialog.server && dialog.server.port > 0 ? String(dialog.server.port) : ""
                inputMethodHints: Qt.ImhDigitsOnly
                validator: IntValidator { bottom: 1; top: 65535 }
                EnterKey.iconSource: "image://theme/icon-m-enter-next"
                EnterKey.onClicked: userField.focus = true
            }

            TextField {
                id: userField
                width: parent.width
                label: qsTr("Benutzer")
                placeholderText: dialog.scheme === "ftp" ? qsTr("leer für anonym")
                               : dialog.scheme === "smb" ? qsTr("leer für Gast") : ""
                text: dialog.server ? dialog.server.user || "" : ""
                inputMethodHints: Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText
                EnterKey.iconSource: "image://theme/icon-m-enter-next"
                EnterKey.onClicked: passwordField.focus = true
            }

            PasswordField {
                id: passwordField
                width: parent.width
                label: qsTr("Passwort")
                text: dialog.password
                placeholderText: dialog.passwordUnreadable ? qsTr("nicht lesbar – leer lassen, um es zu behalten") : label
                EnterKey.iconSource: "image://theme/icon-m-enter-next"
                EnterKey.onClicked: pathField.focus = true
            }

            TextField {
                id: pathField
                width: parent.width
                label: qsTr("Startordner")
                description: dialog.scheme === "smb" ? qsTr("„/“ zeigt alle Freigaben des Servers")
                           : dialog.scheme === "davs" ? qsTr("Nextcloud: /remote.php/dav/files/BENUTZER") : ""
                placeholderText: "/"
                text: dialog.server ? dialog.server.path || "/" : "/"
                inputMethodHints: Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText
                EnterKey.iconSource: "image://theme/icon-m-enter-accept"
                EnterKey.enabled: dialog.canAccept
                EnterKey.onClicked: dialog.accept()
            }

            Label {
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * Theme.horizontalPageMargin
                wrapMode: Text.Wrap
                font.pixelSize: Theme.fontSizeExtraSmall
                color: Theme.secondaryHighlightColor
                text: qsTr("Das Passwort wird verschlüsselt in Sailfish Secrets gespeichert und ist an die Gerätesperre gebunden. Bei SFTP und FTPS merkt sich Flimmer den Schlüssel des Servers beim ersten Verbinden und verbindet sich nicht, wenn er sich ändert.")
            }
        }

        VerticalScrollDecorator { }
    }
}

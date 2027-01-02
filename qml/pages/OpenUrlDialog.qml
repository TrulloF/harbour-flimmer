import QtQuick 2.6
import Sailfish.Silica 1.0

Dialog {
    id: dialog

    allowedOrientations: Orientation.All
    readonly property string url: {
        var u = urlField.text.trim()
        if (u.length > 0 && u.indexOf("://") < 0 && u.charAt(0) !== "/")
            u = "http://" + u
        return u
    }

    canAccept: url.length > 0
    onAccepted: appWindow.playLater(url)

    Column {
        width: parent.width
        spacing: Theme.paddingMedium

        DialogHeader {
            acceptText: qsTr("Abspielen")
        }

        TextField {
            id: urlField
            width: parent.width
            focus: true
            text: appWindow.clipboardUrl()
            Component.onCompleted: selectAll()
            label: qsTr("Adresse")
            placeholderText: "https://… / smb://… / ftp://…"
            inputMethodHints: Qt.ImhUrlCharactersOnly | Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText
            EnterKey.iconSource: "image://theme/icon-m-enter-accept"
            EnterKey.enabled: dialog.canAccept
            EnterKey.onClicked: dialog.accept()
        }

        Label {
            x: Theme.horizontalPageMargin
            width: parent.width - 2 * Theme.horizontalPageMargin
            wrapMode: Text.Wrap
            font.pixelSize: Theme.fontSizeSmall
            color: Theme.secondaryHighlightColor
            text: qsTr("Unterstützt werden u. a. HTTP(S), HLS (.m3u8), DASH, SMB, WebDAV (dav://, davs://), FTP(S), SFTP, RTSP, RTMP und UDP. Zugangsdaten können in der Adresse stehen: ftp://benutzer:passwort@server/pfad/film.mkv")
        }
    }
}

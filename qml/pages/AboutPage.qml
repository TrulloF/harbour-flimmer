import QtQuick 2.0
import Sailfish.Silica 1.0

// The same layout in all of our apps (github/CLAUDE.md, "About pages"): icon,
// name and version, what the app does, notes, then license and components.
Page {
    id: page

    SilicaFlickable {
        anchors.fill: parent
        contentHeight: column.height + Theme.paddingLarge

        Column {
            id: column
            width: parent.width
            spacing: Theme.paddingLarge

            PageHeader { title: qsTr("Über Flimmer") }

            Image {
                anchors.horizontalCenter: parent.horizontalCenter
                source: "/usr/share/icons/hicolor/172x172/apps/harbour-flimmer.png"
                width: Theme.iconSizeExtraLarge
                height: width
            }

            Label {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "Flimmer" + " " + appVersion
                font.pixelSize: Theme.fontSizeLarge
                color: Theme.highlightColor
            }

            Label {
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * x
                wrapMode: Text.Wrap
                color: Theme.highlightColor
                text: qsTr("Videoplayer für praktisch alle Formate (HEVC, AV1, VP9, DTS, TrueHD …) aus lokalen Dateien, dem Netz (HTTP, HLS, DASH, RTSP), von Servern (SMB, WebDAV, FTP, SFTP) und Medienservern (DLNA). Spielt jede Datei dort weiter, wo du aufgehört hast.")
            }

            Label {
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * x
                wrapMode: Text.Wrap
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.secondaryHighlightColor
                text: qsTr("Flimmer bringt eigene Bibliotheken mit, weil dem FFmpeg des Systems viele Formate fehlen.")
            }

            Label {
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * x
                wrapMode: Text.Wrap
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.secondaryColor
                text: qsTr("Lizenz: GPLv3\nBenutzt libmpv, FFmpeg, libssh und libsmb2.")
            }
        }

        VerticalScrollDecorator {}
    }
}

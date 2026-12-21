import QtQuick 2.6
import Sailfish.Silica 1.0
import "../components/Util.js" as Util

CoverBackground {
    id: cover

    readonly property var player: appWindow.player
    readonly property bool active: player !== null && player.loaded

    Column {
        anchors {
            left: parent.left; right: parent.right
            margins: Theme.paddingLarge
            verticalCenter: parent.verticalCenter
            verticalCenterOffset: -Theme.paddingLarge * 2
        }
        spacing: Theme.paddingMedium

        Image {
            anchors.horizontalCenter: parent.horizontalCenter
            source: "/usr/share/icons/hicolor/86x86/apps/harbour-flimmer.png"
            visible: !cover.active
        }

        Label {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: cover.active ? cover.player.mediaTitle : "Flimmer"
            wrapMode: Text.Wrap
            maximumLineCount: 3
            elide: Text.ElideRight
            color: Theme.primaryColor
            font.pixelSize: cover.active ? Theme.fontSizeSmall : Theme.fontSizeLarge
        }

        Label {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            visible: cover.active
            text: cover.active
                  ? Util.formatTime(cover.player.position) + " / " + Util.formatTime(cover.player.duration)
                  : ""
            color: Theme.secondaryColor
            font.pixelSize: Theme.fontSizeExtraSmall
        }
    }

    CoverActionList {
        enabled: cover.active
        CoverAction {
            iconSource: cover.player && !cover.player.paused ? "image://theme/icon-cover-pause"
                                                             : "image://theme/icon-cover-play"
            onTriggered: cover.player.togglePause()
        }
    }

    // nothing open: go on with the last video
    CoverActionList {
        enabled: cover.player === null && appWindow.settings.recent !== "[]"
        CoverAction {
            iconSource: "image://theme/icon-cover-play"
            onTriggered: appWindow.playLast()
        }
    }
}

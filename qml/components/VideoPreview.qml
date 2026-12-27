import QtQuick 2.6
import Sailfish.Silica 1.0

// Preview of a local video, made by Flimmer's own thumbnailer (bundled FFmpeg),
// or the given picture. A bar at the bottom shows how far the video was watched.
// Shows a video icon until the preview is ready or when there is none.
Rectangle {
    id: root

    property string path
    property string picture
    property real progress: 0 // 0..1
    property bool highlighted
    property int requestWidth: width

    color: Theme.rgba(Theme.primaryColor, 0.08)
    clip: true

    Image {
        id: image
        anchors.fill: parent
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        smooth: true
        sourceSize.width: root.requestWidth
        source: root.picture ? root.picture
              : root.path ? "image://flimmerthumb/" + encodeURIComponent(root.path) : ""
        opacity: status === Image.Ready ? 1 : 0
        // no FadeAnimator: it never ends when the picture loads on a hidden page
        Behavior on opacity { NumberAnimation { duration: 150 } }
    }

    Icon {
        anchors.centerIn: parent
        visible: image.status !== Image.Ready
        source: "image://theme/icon-m-file-video"
        highlighted: root.highlighted
    }

    Rectangle {
        anchors.fill: parent
        visible: root.highlighted
        color: Theme.rgba(Theme.highlightBackgroundColor, Theme.highlightBackgroundOpacity)
    }

    Rectangle {
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        visible: root.progress > 0
        height: Math.max(4, Math.round(Theme.paddingSmall / 2))
        color: Qt.rgba(0, 0, 0, 0.6)

        Rectangle {
            width: Math.round(parent.width * Math.min(1, root.progress))
            height: parent.height
            color: Theme.highlightColor
        }
    }
}

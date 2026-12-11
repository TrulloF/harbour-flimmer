import QtQuick 2.6
import Sailfish.Silica 1.0

// Preview of a local video, made by Flimmer's own thumbnailer (bundled FFmpeg).
// Shows a video icon until the preview is ready or when there is none.
Rectangle {
    id: root

    property string path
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
        source: root.path ? "image://flimmerthumb/" + encodeURIComponent(root.path) : ""
        opacity: status === Image.Ready ? 1 : 0
        Behavior on opacity { FadeAnimator { duration: 150 } }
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
}

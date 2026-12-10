import QtQuick 2.6
import Sailfish.Silica 1.0

BackgroundItem {
    id: root

    property alias icon: image.source
    property alias text: label.text
    property alias description: desc.text

    height: Theme.itemSizeMedium

    Icon {
        id: image
        anchors {
            left: parent.left
            leftMargin: Theme.horizontalPageMargin
            verticalCenter: parent.verticalCenter
        }
        highlighted: root.highlighted
    }

    Column {
        anchors {
            left: image.right; leftMargin: Theme.paddingLarge
            right: parent.right; rightMargin: Theme.horizontalPageMargin
            verticalCenter: parent.verticalCenter
        }
        Label {
            id: label
            width: parent.width
            truncationMode: TruncationMode.Fade
            color: root.highlighted ? Theme.highlightColor : Theme.primaryColor
        }
        Label {
            id: desc
            width: parent.width
            visible: text.length > 0
            truncationMode: TruncationMode.Fade
            font.pixelSize: Theme.fontSizeExtraSmall
            color: root.highlighted ? Theme.secondaryHighlightColor : Theme.secondaryColor
        }
    }
}

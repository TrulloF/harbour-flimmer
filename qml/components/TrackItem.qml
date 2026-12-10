import QtQuick 2.6
import Sailfish.Silica 1.0

BackgroundItem {
    id: root

    property alias text: label.text
    property alias description: desc.text
    property bool selected

    height: Math.max(Theme.itemSizeSmall, textColumn.height + 2 * Theme.paddingSmall)
    highlighted: down || selected

    Icon {
        id: check
        anchors {
            left: parent.left
            leftMargin: Theme.horizontalPageMargin
            verticalCenter: parent.verticalCenter
        }
        source: "image://theme/icon-m-acknowledge"
        opacity: root.selected ? 1 : 0
        highlighted: true
    }

    Column {
        id: textColumn
        anchors {
            left: check.right; leftMargin: Theme.paddingMedium
            right: parent.right; rightMargin: Theme.horizontalPageMargin
            verticalCenter: parent.verticalCenter
        }
        Label {
            id: label
            width: parent.width
            wrapMode: Text.Wrap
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

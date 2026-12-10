import QtQuick 2.6
import Sailfish.Silica 1.0
import "../components/Util.js" as Util

Page {
    id: page

    property var player

    allowedOrientations: Orientation.All

    SilicaListView {
        anchors.fill: parent
        model: page.player.chapters
        header: PageHeader { title: qsTr("Kapitel") }

        delegate: BackgroundItem {
            id: item
            readonly property real start: modelData.time
            readonly property bool current: page.player.position >= start
                && (index + 1 >= page.player.chapters.length
                    || page.player.position < page.player.chapters[index + 1].time)
            highlighted: down || current

            Label {
                anchors {
                    left: parent.left; leftMargin: Theme.horizontalPageMargin
                    right: timeLabel.left; rightMargin: Theme.paddingMedium
                    verticalCenter: parent.verticalCenter
                }
                text: modelData.title || qsTr("Kapitel %1").arg(index + 1)
                truncationMode: TruncationMode.Fade
                color: item.highlighted ? Theme.highlightColor : Theme.primaryColor
            }
            Label {
                id: timeLabel
                anchors {
                    right: parent.right; rightMargin: Theme.horizontalPageMargin
                    verticalCenter: parent.verticalCenter
                }
                text: Util.formatTime(item.start)
                font.pixelSize: Theme.fontSizeSmall
                color: item.highlighted ? Theme.secondaryHighlightColor : Theme.secondaryColor
            }
            onClicked: {
                page.player.seek(item.start)
                pageStack.pop()
            }
        }

        VerticalScrollDecorator { }
    }
}

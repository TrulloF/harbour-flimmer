import QtQuick 2.6
import Sailfish.Silica 1.0
import Sailfish.Pickers 1.0
import "../components"
import "../components/Util.js" as Util

Page {
    id: page

    allowedOrientations: Orientation.All

    readonly property var videoFilters: [
        "*.mkv", "*.mp4", "*.m4v", "*.avi", "*.mov", "*.webm", "*.wmv", "*.asf",
        "*.flv", "*.mpg", "*.mpeg", "*.m2ts", "*.mts", "*.ts", "*.vob", "*.ogv",
        "*.3gp", "*.divx", "*.rm", "*.rmvb", "*.f4v", "*.m3u8",
        "*.mp3", "*.m4a", "*.flac", "*.ogg", "*.opus", "*.wav", "*.mka"
    ]

    Component {
        id: filePicker
        FilePickerPage {
            title: qsTr("Datei wählen")
            nameFilters: page.videoFilters
            onSelectedContentPropertiesChanged: appWindow.playLater(selectedContentProperties.filePath)
        }
    }

    Component {
        id: videoPicker
        VideoPickerPage {
            onSelectedContentPropertiesChanged: appWindow.playLater(selectedContentProperties.filePath)
        }
    }

    ListModel { id: recentModel }

    function reloadRecent() {
        recentModel.clear()
        var list = appWindow.recentList()
        for (var i = 0; i < list.length; i++)
            recentModel.append({ url: list[i].url, title: list[i].title || "" })
    }

    Connections {
        target: appWindow.settings
        onRecentChanged: page.reloadRecent()
    }
    Component.onCompleted: reloadRecent()

    SilicaListView {
        id: listView
        anchors.fill: parent
        model: recentModel

        PullDownMenu {
            MenuItem {
                text: qsTr("Einstellungen")
                onClicked: pageStack.push(Qt.resolvedUrl("SettingsPage.qml"))
            }
            MenuItem {
                text: qsTr("Adresse öffnen")
                onClicked: pageStack.push(Qt.resolvedUrl("OpenUrlDialog.qml"))
            }
        }

        header: Column {
            width: listView.width

            PageHeader { title: "Flimmer" }

            SourceItem {
                icon: "image://theme/icon-m-file-video"
                text: qsTr("Videos")
                description: qsTr("Aus der Medienbibliothek")
                onClicked: appWindow.settings.videoList ? pageStack.push(Qt.resolvedUrl("VideoListPage.qml"))
                                                     : pageStack.push(videoPicker)
            }
            SourceItem {
                icon: "image://theme/icon-m-file-folder"
                text: qsTr("Dateien")
                description: qsTr("Alle Ordner und Speicherkarte")
                onClicked: pageStack.push(filePicker)
            }
            SourceItem {
                icon: "image://theme/icon-m-computer"
                text: qsTr("Netzwerk")
                description: qsTr("FTP- und SFTP-Server")
                onClicked: pageStack.push(Qt.resolvedUrl("ServersPage.qml"))
            }
            SourceItem {
                icon: "image://theme/icon-m-link"
                text: qsTr("Adresse öffnen")
                description: qsTr("HTTP, HLS, FTP, SFTP, RTSP …")
                onClicked: pageStack.push(Qt.resolvedUrl("OpenUrlDialog.qml"))
            }

            SectionHeader {
                text: qsTr("Zuletzt abgespielt")
                visible: recentModel.count > 0
            }
        }

        delegate: ListItem {
            id: item
            contentHeight: Theme.itemSizeMedium
            menu: ContextMenu {
                MenuItem {
                    text: qsTr("Aus Verlauf entfernen")
                    onClicked: item.remorseDelete(function () { appWindow.removeRecent(model.url) })
                }
            }
            onClicked: appWindow.play(appWindow.completeUrl(model.url))

            Column {
                anchors {
                    left: parent.left; right: parent.right
                    leftMargin: Theme.horizontalPageMargin; rightMargin: Theme.horizontalPageMargin
                    verticalCenter: parent.verticalCenter
                }
                Label {
                    width: parent.width
                    text: model.title || Util.fileName(model.url)
                    truncationMode: TruncationMode.Fade
                    color: item.highlighted ? Theme.highlightColor : Theme.primaryColor
                }
                Label {
                    width: parent.width
                    text: Util.hidePassword(model.url)
                    font.pixelSize: Theme.fontSizeExtraSmall
                    truncationMode: TruncationMode.Elide
                    elide: Text.ElideMiddle
                    color: item.highlighted ? Theme.secondaryHighlightColor : Theme.secondaryColor
                }
            }
        }

        VerticalScrollDecorator { }
    }
}

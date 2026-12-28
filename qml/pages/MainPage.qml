import QtQuick 2.6
import Sailfish.Silica 1.0
import Sailfish.Pickers 1.0
import "../components"
import "../components/Util.js" as Util

Page {
    id: page

    allowedOrientations: Orientation.All

    readonly property bool sideBySide: isLandscape && recentModel.count > 0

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

    ListModel { id: recentModel }

    // the row of a history entry; picture is empty for local videos
    function recentRow(entry) {
        return {
            url: entry.url,
            title: entry.title || "",
            position: entry.position || 0,
            duration: entry.duration || 0,
            picture: Util.localPath(entry.url) ? "" : recentPictures.source(entry.url)
        }
    }

    // Changes only the rows that differ, so that a removed row can close its
    // gap and other rows keep their countdown.
    function reloadRecent() {
        var y = listView.contentY - listView.originY
        var list = appWindow.recentList()
        var reordered = false
        var i, j
        for (i = recentModel.count - 1; i >= 0; i--) {
            for (j = 0; j < list.length && list[j].url !== recentModel.get(i).url; j++) { }
            if (j === list.length)
                recentModel.remove(i)
        }
        for (i = 0; i < list.length; i++) {
            for (j = i; j < recentModel.count && recentModel.get(j).url !== list[i].url; j++) { }
            if (j === recentModel.count) {
                recentModel.insert(i, recentRow(list[i]))
                reordered = true
            } else {
                if (j !== i) {
                    recentModel.move(j, i, 1)
                    reordered = true
                }
                recentModel.set(i, recentRow(list[i]))
            }
        }
        if (recentModel.count > list.length)
            recentModel.remove(list.length, recentModel.count - list.length)
        if (reordered) {
            listView.contentY = listView.originY + y
            listView.returnToBounds()
        }
    }

    Connections {
        target: appWindow.settings
        onRecentChanged: page.reloadRecent()
    }
    Component.onCompleted: reloadRecent()

    // the player saves its last picture while its page closes
    onStatusChanged: if (status === PageStatus.Active) pictureTimer.restart()
    Timer {
        id: pictureTimer
        interval: 700
        onTriggered: page.reloadRecent()
    }

    // Only carries the pulley menu, so it can be pulled from the whole page.
    SilicaFlickable {
        anchors.fill: parent
        contentHeight: Math.max(page.height, sources.y + sources.height)

        PullDownMenu {
            // at the top, farthest from the finger, so it is not hit by accident
            MenuItem {
                text: qsTr("Verlauf löschen")
                visible: recentModel.count > 0
                onClicked: Remorse.popupAction(page, qsTr("Verlauf gelöscht"), function () {
                    appWindow.settings.recent = "[]"
                })
            }
            MenuItem {
                text: qsTr("Einstellungen")
                onClicked: pageStack.push(Qt.resolvedUrl("SettingsPage.qml"))
            }
            MenuItem {
                text: qsTr("Adresse aus der Zwischenablage abspielen")
                visible: Clipboard.hasText && appWindow.clipboardUrl() !== ""
                onClicked: appWindow.play(appWindow.clipboardUrl())
            }
        }

        PageHeader {
            id: header
            title: "Flimmer"
        }

        // The sources stay in place, only the history scrolls: below them in
        // portrait, next to them in landscape.
        Column {
            id: sources
            anchors.top: header.bottom
            width: page.sideBySide ? Math.round(page.width / 2) : page.width

            SourceItem {
                icon: "image://theme/icon-m-file-video"
                text: qsTr("Videos")
                description: qsTr("Aus der Medienbibliothek")
                onClicked: pageStack.push(Qt.resolvedUrl("VideoListPage.qml"))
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
                description: qsTr("SMB, WebDAV, FTP, SFTP und Medienserver")
                onClicked: pageStack.push(Qt.resolvedUrl("ServersPage.qml"))
            }
            SourceItem {
                icon: "image://theme/icon-m-link"
                text: qsTr("Adresse öffnen")
                description: qsTr("HTTP, HLS, SMB, WebDAV, FTP, RTSP …")
                onClicked: pageStack.push(Qt.resolvedUrl("OpenUrlDialog.qml"))
            }
        }

        SectionHeader {
            id: recentHeader
            anchors {
                top: page.sideBySide ? header.bottom : sources.bottom
                right: parent.right
                rightMargin: Theme.horizontalPageMargin
            }
            width: listView.width - 2 * Theme.horizontalPageMargin
            text: qsTr("Zuletzt abgespielt")
            visible: recentModel.count > 0
        }

        SilicaListView {
            id: listView
            anchors {
                top: recentHeader.bottom
                right: parent.right
            }
            width: page.sideBySide ? page.width - sources.width : page.width
            height: Math.max(0, page.height - y)
            clip: true
            // an empty list must not take touches from the page
            visible: recentModel.count > 0
            model: recentModel

            delegate: ListItem {
                id: item
                contentHeight: Math.max(preview.height, textColumn.height) + 2 * Theme.paddingMedium
                readonly property bool finished: model.duration > 0 && model.position >= model.duration
                // the player does not offer to resume in the first seconds either
                readonly property bool started: model.duration > 0 && model.position >= 5
                ListView.onRemove: animateRemoval(item)

                // Removing one entry needs no remorse timer: it only forgets the
                // entry, the file stays. Clearing whole lists keeps one (user's
                // rule, 2026-12-22).
                function forget() {
                    appWindow.removeRecent(model.url)
                }

                menu: Component {
                    ContextMenu {
                        readonly property string path: Util.localPath(model.url)
                        readonly property bool isFile: path !== "" && fileJobs.exists(path)

                        MenuItem {
                            text: qsTr("Aus Verlauf entfernen")
                            onClicked: item.forget()
                        }
                        MenuItem {
                            visible: isFile
                            text: qsTr("Kopieren")
                            onClicked: fileActions.transfer(path, false, fileJobs.subtitlesOf(path))
                        }
                        MenuItem {
                            visible: isFile
                            text: qsTr("Verschieben")
                            onClicked: fileActions.transfer(path, true, fileJobs.subtitlesOf(path))
                        }
                        MenuItem {
                            visible: isFile
                            text: qsTr("Datei löschen")
                            onClicked: fileActions.remove(page, path)
                        }
                    }
                }
                onClicked: appWindow.play(appWindow.completeUrl(model.url))

                VideoPreview {
                    id: preview
                    x: Theme.horizontalPageMargin
                    anchors.verticalCenter: parent.verticalCenter
                    width: Theme.itemSizeExtraLarge
                    height: Math.round(width * 9 / 16)
                    path: Util.localPath(model.url)
                    picture: model.picture
                    progress: item.started ? model.position / model.duration : 0
                    highlighted: item.highlighted
                }

                Column {
                    id: textColumn
                    anchors {
                        left: preview.right; right: parent.right
                        leftMargin: Theme.paddingMedium; rightMargin: Theme.horizontalPageMargin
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
                    Label {
                        width: parent.width
                        visible: item.started
                        text: item.finished ? qsTr("Zu Ende abgespielt")
                                            : qsTr("%1 von %2").arg(Util.formatTime(model.position))
                                                               .arg(Util.formatTime(model.duration))
                        font.pixelSize: Theme.fontSizeExtraSmall
                        truncationMode: TruncationMode.Fade
                        color: item.highlighted ? Theme.secondaryHighlightColor : Theme.secondaryColor
                    }
                }
            }

            VerticalScrollDecorator { }
        }
    }
}

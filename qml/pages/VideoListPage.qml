import QtQuick 2.6
import QtDocGallery 5.0
import Sailfish.Silica 1.0
import "../components/Util.js" as Util

// Videos of the media library as a plain list, like a file manager:
// no thumbnails, sortable, optionally grouped by folder.
Page {
    id: page

    allowedOrientations: Orientation.All

    property string sortMode: appWindow.settings.videoSort  // date, name, size, folder
    property string filter: ""
    property bool searching: false

    onSortModeChanged: rebuild()
    onFilterChanged: rebuild()

    DocumentGalleryModel {
        id: gallery
        rootType: DocumentGallery.Video
        properties: ["filePath", "fileName", "fileSize", "duration", "lastModified"]
        sortProperties: ["-lastModified"]
        autoUpdate: true
        onStatusChanged: if (status === DocumentGalleryModel.Finished) page.rebuild()
        onCountChanged: if (status === DocumentGalleryModel.Finished) page.rebuild()
    }

    ListModel { id: videoModel }

    function folderOf(path) {
        var i = path.lastIndexOf("/")
        return i > 0 ? path.substring(0, i) : "/"
    }

    // shorter folder names: ~ for home, the card's label stays
    function prettyFolder(folder) {
        var home = "/home/defaultuser"
        if (folder.indexOf(home) === 0)
            return "~" + folder.substring(home.length)
        return folder
    }

    function rebuild() {
        var items = []
        var needle = filter.toLowerCase()
        for (var i = 0; i < gallery.count; i++) {
            var g = gallery.get(i)
            var path = String(g.filePath)
            var name = String(g.fileName || Util.fileName(path))
            if (needle && name.toLowerCase().indexOf(needle) < 0)
                continue
            items.push({
                path: path,
                name: name,
                folder: prettyFolder(folderOf(path)),
                size: Number(g.fileSize) || 0,
                duration: Number(g.duration) || 0,
                modified: g.lastModified ? new Date(g.lastModified).getTime() : 0
            })
        }
        var byName = function (a, b) {
            return a.name.toLowerCase().localeCompare(b.name.toLowerCase())
        }
        if (sortMode === "name")
            items.sort(byName)
        else if (sortMode === "size")
            items.sort(function (a, b) { return b.size - a.size })
        else if (sortMode === "folder")
            items.sort(function (a, b) {
                var f = a.folder.toLowerCase().localeCompare(b.folder.toLowerCase())
                return f !== 0 ? f : byName(a, b)
            })
        else
            items.sort(function (a, b) { return b.modified - a.modified })

        videoModel.clear()
        for (var j = 0; j < items.length; j++)
            videoModel.append(items[j])
    }

    function playlistFor(index) {
        // grouped by folder: play on through that folder only
        var folder = videoModel.get(index).folder
        var list = []
        for (var i = 0; i < videoModel.count; i++) {
            var v = videoModel.get(i)
            if (sortMode !== "folder" || v.folder === folder)
                list.push(v.path)
        }
        return list
    }

    function setSort(mode) {
        appWindow.settings.videoSort = mode
    }

    SilicaListView {
        id: listView
        anchors.fill: parent
        model: videoModel

        PullDownMenu {
            MenuItem {
                text: page.searching ? qsTr("Suche schließen") : qsTr("Suchen")
                onClicked: {
                    page.searching = !page.searching
                    if (!page.searching)
                        page.filter = ""
                }
            }
            MenuItem {
                text: qsTr("Nach Ordner")
                font.bold: page.sortMode === "folder"
                onClicked: page.setSort("folder")
            }
            MenuItem {
                text: qsTr("Nach Größe")
                font.bold: page.sortMode === "size"
                onClicked: page.setSort("size")
            }
            MenuItem {
                text: qsTr("Nach Name")
                font.bold: page.sortMode === "name"
                onClicked: page.setSort("name")
            }
            MenuItem {
                text: qsTr("Nach Datum")
                font.bold: page.sortMode === "date"
                onClicked: page.setSort("date")
            }
        }

        header: Column {
            width: listView.width

            PageHeader {
                title: qsTr("Videos")
                description: videoModel.count > 0 ? qsTr("%n Datei(en)", "", videoModel.count) : ""
            }

            SearchField {
                id: searchField
                width: parent.width
                visible: page.searching
                placeholderText: qsTr("Dateiname")
                inputMethodHints: Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText
                onTextChanged: page.filter = text.trim()
                EnterKey.iconSource: "image://theme/icon-m-enter-close"
                EnterKey.onClicked: focus = false
                onVisibleChanged: {
                    if (visible)
                        forceActiveFocus()
                    else
                        text = ""
                }
            }
        }

        section.property: page.sortMode === "folder" ? "folder" : ""
        section.criteria: ViewSection.FullString
        section.delegate: SectionHeader {
            text: section
            truncationMode: TruncationMode.Fade
            horizontalAlignment: Text.AlignLeft
        }

        delegate: ListItem {
            id: item
            contentHeight: Math.max(Theme.itemSizeMedium, textColumn.height + 2 * Theme.paddingSmall)

            Icon {
                id: icon
                x: Theme.horizontalPageMargin
                anchors.verticalCenter: parent.verticalCenter
                source: "image://theme/icon-m-file-video"
                highlighted: item.highlighted
            }

            Column {
                id: textColumn
                anchors {
                    left: icon.right
                    leftMargin: Theme.paddingMedium
                    right: parent.right
                    rightMargin: Theme.horizontalPageMargin
                    verticalCenter: parent.verticalCenter
                }

                Label {
                    width: parent.width
                    text: model.name
                    truncationMode: TruncationMode.Fade
                    color: item.highlighted ? Theme.highlightColor : Theme.primaryColor
                }
                Label {
                    width: parent.width
                    visible: page.sortMode !== "folder"
                    text: model.folder
                    truncationMode: TruncationMode.Fade
                    font.pixelSize: Theme.fontSizeExtraSmall
                    color: item.highlighted ? Theme.secondaryHighlightColor : Theme.secondaryColor
                }
                Label {
                    width: parent.width
                    text: {
                        var parts = [Util.formatSize(model.size)]
                        if (model.duration > 0)
                            parts.push(Util.formatTime(model.duration))
                        if (model.modified > 0)
                            parts.push(Format.formatDate(new Date(model.modified), Formatter.DateMedium))
                        return parts.join(" · ")
                    }
                    truncationMode: TruncationMode.Fade
                    font.pixelSize: Theme.fontSizeExtraSmall
                    color: item.highlighted ? Theme.secondaryHighlightColor : Theme.secondaryColor
                }
            }

            onClicked: appWindow.play(model.path, page.playlistFor(index))
        }

        ViewPlaceholder {
            enabled: videoModel.count === 0 && gallery.status === DocumentGalleryModel.Finished
            text: page.filter ? qsTr("Nichts gefunden") : qsTr("Keine Videos")
            hintText: page.filter ? "" : qsTr("Die Medienbibliothek kennt noch keine Videos")
        }

        BusyIndicator {
            anchors.centerIn: parent
            size: BusyIndicatorSize.Large
            running: gallery.status === DocumentGalleryModel.Active && videoModel.count === 0
        }

        VerticalScrollDecorator { }
    }
}

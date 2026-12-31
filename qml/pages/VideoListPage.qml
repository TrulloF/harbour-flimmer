import QtQuick 2.6
import QtDocGallery 5.0
import Sailfish.Silica 1.0
import "../components"
import "../components/Util.js" as Util

// Videos of the media library as a preview grid or a file-manager list,
// sortable, the list optionally grouped by folder. Previews come from
// Flimmer's own thumbnailer, so HEVC/AV1 files get one too.
Page {
    id: page

    allowedOrientations: Orientation.All

    property string sortMode: appWindow.settings.videoSort  // date, name, size, folder
    readonly property var sortModes: ["date", "name", "size", "folder"]
    property string filter: ""
    property bool searching: false
    readonly property bool gridMode: !appWindow.settings.videoList
    // durations read by Flimmer itself where the media library has none
    property var ownDurations: ({})
    // moved or deleted here; the media library needs a moment to notice
    property var gone: ({})

    onSortModeChanged: rebuild()
    onFilterChanged: rebuild()

    DocumentGalleryModel {
        id: gallery
        rootType: DocumentGallery.Video
        properties: ["filePath", "fileName", "fileSize", "duration", "lastModified"]
        sortProperties: ["-lastModified"]
        autoUpdate: true
        onStatusChanged: if (status === DocumentGalleryModel.Finished) page.refresh()
        onCountChanged: if (status === DocumentGalleryModel.Finished) page.refresh()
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

    // rebuild after a change in the media library, without losing the place
    function refresh() {
        var view = gridMode ? gridView : listView
        var y = view.contentY - view.originY
        rebuild()
        view.contentY = view.originY + y
        view.returnToBounds()
    }

    Connections {
        target: fileActions
        onDone: {
            if (target)
                delete page.gone[target]
            if (op === "copy")
                return // the media library reports the new file
            page.gone[path] = true
            for (var i = 0; i < videoModel.count; i++) {
                if (videoModel.get(i).path === path) {
                    videoModel.remove(i)
                    break
                }
            }
        }
    }

    function rebuild() {
        var items = []
        var needle = filter.toLowerCase()
        for (var i = 0; i < gallery.count; i++) {
            var g = gallery.get(i)
            var path = String(g.filePath)
            if (gone[path])
                continue
            var name = String(g.fileName || Util.fileName(path))
            if (needle && name.toLowerCase().indexOf(needle) < 0)
                continue
            items.push({
                path: path,
                name: name,
                folder: prettyFolder(folderOf(path)),
                size: Number(g.fileSize) || 0,
                duration: Number(g.duration) || ownDurations[path] || 0,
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
        for (var j = 0; j < items.length; j++) {
            videoModel.append(items[j])
            if (!items[j].duration && ownDurations[items[j].path] === undefined)
                mediaInfo.requestDuration(items[j].path)
        }
    }

    Connections {
        target: mediaInfo
        onDurationReady: {
            page.ownDurations[path] = seconds
            if (!(seconds > 0))
                return
            for (var i = 0; i < videoModel.count; i++) {
                if (videoModel.get(i).path === path) {
                    videoModel.setProperty(i, "duration", seconds)
                    break
                }
            }
        }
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


    Component {
        id: headerComponent

        Column {
            width: page.width

            PageHeader {
                title: qsTr("Videos")
                description: videoModel.count > 0
                             ? qsTr("%n Datei(en)", "", videoModel.count) : ""
            }

            ComboBox {
                label: qsTr("Sortierung")
                // assigned, not bound: ComboBox overwrites currentIndex, and
                // grid and list have a header each
                readonly property int mode: Math.max(0, page.sortModes.indexOf(page.sortMode))
                onModeChanged: currentIndex = mode
                currentIndex: 0
                menu: ContextMenu {
                    MenuItem { text: qsTr("Nach Datum"); onClicked: page.setSort("date") }
                    MenuItem { text: qsTr("Nach Name"); onClicked: page.setSort("name") }
                    MenuItem { text: qsTr("Nach Größe"); onClicked: page.setSort("size") }
                    MenuItem { text: qsTr("Nach Ordner"); onClicked: page.setSort("folder") }
                }
            }

            SearchField {
                width: parent.width
                visible: page.searching
                text: page.filter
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
    }

    function metaText(size, duration, modified) {
        var parts = [Util.formatSize(size)]
        if (duration > 0)
            parts.push(Util.formatTime(duration))
        if (modified > 0)
            parts.push(Format.formatDate(new Date(modified), Formatter.DateMedium))
        return parts.join(" · ")
    }

    // ---- grid -------------------------------------------------------------

    SilicaGridView {
        id: gridView
        anchors.fill: parent
        visible: page.gridMode
        model: page.gridMode ? videoModel : null
        header: headerComponent

        property int columns: page.isPortrait ? 2 : 4
        cellWidth: Math.floor(width / columns)
        cellHeight: Math.round(cellWidth * 9 / 16)

        VideoPulley { videoPage: page }

        delegate: GridItem {
            id: cell
            width: gridView.cellWidth
            contentHeight: gridView.cellHeight
            menu: Component { FileMenu { path: model.path; owner: page } }

            CountdownRow {
                countdowns: fileActions.countdowns
                owner: page
                path: model.path
                target: cell.contentItem
            }

            VideoPreview {
                id: preview
                anchors { fill: parent; margins: Theme.paddingSmall / 2 }
                path: model.path
                highlighted: cell.highlighted
                requestWidth: 384 // as stored, scaled only once

                Rectangle {
                    anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                    height: nameLabel.height + 2 * Theme.paddingSmall
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: "transparent" }
                        GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.75) }
                    }
                }

                Label {
                    id: nameLabel
                    anchors {
                        left: parent.left; right: durationLabel.left; bottom: parent.bottom
                        margins: Theme.paddingSmall
                    }
                    text: model.name
                    font.pixelSize: Theme.fontSizeExtraSmall
                    truncationMode: TruncationMode.Fade
                    color: "white"
                }

                Label {
                    id: durationLabel
                    anchors { right: parent.right; bottom: parent.bottom; margins: Theme.paddingSmall }
                    text: model.duration > 0 ? Util.formatTime(model.duration) : ""
                    font.pixelSize: Theme.fontSizeExtraSmall
                    color: "white"
                }
            }

            onClicked: appWindow.play(model.path, page.playlistFor(index))
        }

        ViewPlaceholder {
            enabled: page.gridMode && videoModel.count === 0 && gallery.status === DocumentGalleryModel.Finished
            text: page.filter ? qsTr("Nichts gefunden") : qsTr("Keine Videos")
            hintText: page.filter ? "" : qsTr("Die Medienbibliothek kennt noch keine Videos")
        }

        VerticalScrollDecorator { }
    }

    // ---- list -------------------------------------------------------------

    SilicaListView {
        id: listView
        anchors.fill: parent
        visible: !page.gridMode
        model: page.gridMode ? null : videoModel
        header: headerComponent

        VideoPulley { videoPage: page }

        section.property: page.sortMode === "folder" ? "folder" : ""
        section.criteria: ViewSection.FullString
        section.delegate: SectionHeader {
            text: section
            truncationMode: TruncationMode.Fade
            horizontalAlignment: Text.AlignLeft
        }

        delegate: ListItem {
            id: item
            contentHeight: Math.max(preview.height, textColumn.height) + 2 * Theme.paddingMedium
            menu: Component { FileMenu { path: model.path; owner: page } }

            CountdownRow {
                countdowns: fileActions.countdowns
                owner: page
                path: model.path
                target: item.contentItem
            }

            VideoPreview {
                id: preview
                x: Theme.horizontalPageMargin
                anchors.verticalCenter: parent.verticalCenter
                width: Theme.itemSizeExtraLarge
                height: Math.round(width * 9 / 16)
                path: model.path
                highlighted: item.highlighted
            }

            Column {
                id: textColumn
                anchors {
                    left: preview.right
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
                    text: page.metaText(model.size, model.duration, model.modified)
                    truncationMode: TruncationMode.Fade
                    font.pixelSize: Theme.fontSizeExtraSmall
                    color: item.highlighted ? Theme.secondaryHighlightColor : Theme.secondaryColor
                }
            }

            onClicked: appWindow.play(model.path, page.playlistFor(index))
        }

        ViewPlaceholder {
            enabled: !page.gridMode && videoModel.count === 0 && gallery.status === DocumentGalleryModel.Finished
            text: page.filter ? qsTr("Nichts gefunden") : qsTr("Keine Videos")
            hintText: page.filter ? "" : qsTr("Die Medienbibliothek kennt noch keine Videos")
        }

        VerticalScrollDecorator { }
    }

    BusyIndicator {
        anchors.centerIn: parent
        size: BusyIndicatorSize.Large
        running: gallery.status === DocumentGalleryModel.Active && videoModel.count === 0
    }
}

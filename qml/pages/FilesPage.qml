import QtQuick 2.6
import Sailfish.Silica 1.0
import Sailfish.FileManager 1.0
import Nemo.FileManager 1.0
import "../components"
import "../components/Util.js" as Util

// One folder of the phone or memory card: its folders and media files.
// Takes the place of the system's file picker, which has no context menu.
Page {
    id: page

    property alias path: fileModel.path
    property alias includeHiddenFiles: fileModel.includeHiddenFiles
    property alias sortBy: fileModel.sortBy
    property alias sortOrder: fileModel.sortOrder
    property alias directorySort: fileModel.directorySort
    property string title: fileModel.directoryName

    allowedOrientations: Orientation.All

    FileModel {
        id: fileModel
        active: page.status === PageStatus.Active
        includeDirectories: true
        // always there in a readable folder: tells an empty one from a locked one
        includeParentDirectory: true
        sortBy: FileModel.SortByName
        directorySort: FileModel.SortDirectoriesBeforeFiles
        caseSensitivity: Qt.CaseInsensitive
        nameFilters: appWindow.mediaFilters
    }

    Component {
        id: sortingPage
        SortingPage {
            allowedOrientations: Orientation.All
            // its signal names the first two values the wrong way round
            Component.onCompleted: selected.connect(function(by, order, folders) {
                page.sortBy = by
                page.sortOrder = order
                page.directorySort = folders
                pageStack.pop()
            })
        }
    }

    SilicaListView {
        id: listView
        anchors.fill: parent
        currentIndex: -1
        model: fileModel

        header: PageHeader { title: page.title }

        PullDownMenu {
            MenuItem {
                text: fileModel.includeHiddenFiles ? qsTr("Versteckte Dateien ausblenden") : qsTr("Versteckte Dateien zeigen")
                onDelayedClick: fileModel.includeHiddenFiles = !fileModel.includeHiddenFiles
            }
            MenuItem {
                text: qsTr("Sortieren")
                visible: fileModel.count > 1
                onClicked: pageStack.push(sortingPage)
            }
        }

        delegate: ListItem {
            id: item

            readonly property bool isParent: model.fileName === ".."
            readonly property string filePath: model.absolutePath

            visible: !isParent
            contentHeight: isParent ? 0 : Theme.itemSizeMedium
            menu: model.isDir ? null : fileMenu

            onClicked: {
                if (model.isDir) {
                    pageStack.push(Qt.resolvedUrl("FilesPage.qml"), {
                                       path: filePath,
                                       includeHiddenFiles: page.includeHiddenFiles,
                                       sortBy: page.sortBy,
                                       sortOrder: page.sortOrder,
                                       directorySort: page.directorySort
                                   })
                } else {
                    appWindow.play(filePath)
                }
            }

            Component {
                id: fileMenu
                FileMenu { path: item.filePath; owner: page }
            }

            CountdownRow {
                countdowns: fileActions.countdowns
                owner: page
                path: item.filePath
                target: item.contentItem
            }

            Icon {
                id: icon
                anchors {
                    left: parent.left; leftMargin: Theme.horizontalPageMargin
                    verticalCenter: parent.verticalCenter
                }
                source: model.isDir ? "image://theme/icon-m-file-folder" : Theme.iconForMimeType(model.mimeType)
                highlighted: item.highlighted
            }
            Column {
                anchors {
                    left: icon.right; leftMargin: Theme.paddingMedium
                    right: parent.right; rightMargin: Theme.horizontalPageMargin
                    verticalCenter: parent.verticalCenter
                }
                Label {
                    width: parent.width
                    text: model.fileName
                    truncationMode: TruncationMode.Fade
                    color: item.highlighted ? Theme.highlightColor : Theme.primaryColor
                }
                Label {
                    width: parent.width
                    text: (model.isDir ? "" : Util.formatSize(model.size) + " · ")
                          + Format.formatDate(model.modified, Formatter.DateMedium)
                    truncationMode: TruncationMode.Fade
                    font.pixelSize: Theme.fontSizeExtraSmall
                    color: item.highlighted ? Theme.secondaryHighlightColor : Theme.secondaryColor
                }
            }
        }

        ViewPlaceholder {
            enabled: fileModel.populated && fileModel.count <= 1
            text: fileModel.count === 0 ? qsTr("Ordner kann nicht geöffnet werden") : qsTr("Keine Mediendateien")
        }

        VerticalScrollDecorator { }
    }
}

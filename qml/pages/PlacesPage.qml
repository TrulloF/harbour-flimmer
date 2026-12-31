import QtQuick 2.6
import QtQml 2.2
import Sailfish.Silica 1.0
import org.nemomobile.systemsettings 1.0
import "../components"

// Where to look for files: home folder, memory cards, whole system
Page {
    id: page

    allowedOrientations: Orientation.All

    function open(name, path) {
        pageStack.push(Qt.resolvedUrl("FilesPage.qml"), { title: name, path: path })
    }

    SilicaFlickable {
        anchors.fill: parent
        contentHeight: column.height + Theme.paddingLarge

        Column {
            id: column
            width: parent.width

            PageHeader { title: qsTr("Dateien") }

            SourceItem {
                icon: "image://theme/icon-m-device"
                text: qsTr("Persönlicher Ordner")
                onClicked: page.open(text, StandardPaths.home)
            }
            SourceItem {
                icon: "image://theme/icon-m-file-folder"
                text: qsTr("Systemdateien")
                onClicked: page.open(text, "/")
            }
            Repeater {
                model: PartitionModel {
                    storageTypes: PartitionModel.External | PartitionModel.ExcludeParents
                }
                delegate: SourceItem {
                    visible: model.status === PartitionModel.Mounted
                    icon: "image://theme/icon-m-sd-card"
                    text: model.deviceLabel || qsTr("Speicherkarte")
                    onClicked: page.open(text, model.mountPath)
                }
            }
        }

        VerticalScrollDecorator { }
    }
}

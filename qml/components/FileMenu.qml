import QtQuick 2.6
import Sailfish.Silica 1.0

// Context menu of a local video file. Copying and moving take the subtitle
// files beside it along; deleting removes only the video itself.
ContextMenu {
    property string path
    property Item owner // page with the list, see CountdownRow

    MenuItem {
        text: qsTr("Kopieren")
        onClicked: fileActions.transfer(path, false, fileJobs.subtitlesOf(path))
    }
    MenuItem {
        text: qsTr("Verschieben")
        onClicked: fileActions.transfer(path, true, fileJobs.subtitlesOf(path))
    }
    MenuItem {
        text: qsTr("Löschen")
        onClicked: fileActions.remove(owner, path)
    }
}

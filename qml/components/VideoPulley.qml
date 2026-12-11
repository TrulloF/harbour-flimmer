import QtQuick 2.6
import Sailfish.Silica 1.0

// Pull-down menu of the video page, shared by its grid and list views.
PullDownMenu {
    property Item videoPage

    MenuItem {
        text: appWindow.settings.videoList ? qsTr("Als Raster anzeigen") : qsTr("Als Liste anzeigen")
        onClicked: appWindow.settings.videoList = !appWindow.settings.videoList
    }
    MenuItem {
        text: videoPage.searching ? qsTr("Suche schließen") : qsTr("Suchen")
        onClicked: {
            videoPage.searching = !videoPage.searching
            if (!videoPage.searching)
                videoPage.filter = ""
        }
    }
    MenuItem {
        text: qsTr("Nach Ordner")
        font.bold: videoPage.sortMode === "folder"
        onClicked: videoPage.setSort("folder")
    }
    MenuItem {
        text: qsTr("Nach Größe")
        font.bold: videoPage.sortMode === "size"
        onClicked: videoPage.setSort("size")
    }
    MenuItem {
        text: qsTr("Nach Name")
        font.bold: videoPage.sortMode === "name"
        onClicked: videoPage.setSort("name")
    }
    MenuItem {
        text: qsTr("Nach Datum")
        font.bold: videoPage.sortMode === "date"
        onClicked: videoPage.setSort("date")
    }
}

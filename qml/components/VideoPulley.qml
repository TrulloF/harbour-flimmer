import QtQuick 2.6
import Sailfish.Silica 1.0

// Pull-down menu of the video page, shared by its grid and list views. The
// current order is not offered again; the page header names it.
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
}

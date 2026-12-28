import QtQuick 2.6
import Sailfish.Silica 1.0
import harbour.flimmer 1.0
import "../components/Util.js" as Util

Page {
    id: page

    property string title
    property string url
    // folder on a media server, where the address does not hold the name
    property string folderName

    allowedOrientations: Orientation.All

    RemoteBrowser {
        id: browser
        showAllFiles: appWindow.settings.showAllFiles
    }

    Component.onCompleted: browser.open(url)

    SilicaListView {
        id: listView
        anchors.fill: parent
        model: browser

        header: PageHeader {
            title: page.title
            description: page.folderName || browser.path
        }

        PullDownMenu {
            busy: browser.busy
            MenuItem {
                text: appWindow.settings.showAllFiles ? qsTr("Nur Medien zeigen") : qsTr("Alle Dateien zeigen")
                onClicked: appWindow.settings.showAllFiles = !appWindow.settings.showAllFiles
            }
            MenuItem {
                text: qsTr("Alle Videos abspielen")
                visible: listView.count > 1 && !browser.busy && browser.videoUrls().length > 1
                onClicked: {
                    var urls = browser.videoUrls()
                    appWindow.play(urls[0], urls, browser.subtitleMap(), browser.titles())
                }
            }
            MenuItem {
                text: qsTr("Neuen Serverschlüssel annehmen")
                visible: browser.hostKeyChanged
                onClicked: browser.trustHostKey()
            }
            MenuItem {
                text: qsTr("Neu laden")
                onClicked: browser.reload()
            }
        }

        BusyIndicator {
            anchors.centerIn: parent
            size: BusyIndicatorSize.Large
            running: browser.busy && listView.count === 0
        }

        ViewPlaceholder {
            enabled: !browser.busy && listView.count === 0
            text: browser.hostKeyChanged ? qsTr("Der Server hat einen anderen Schlüssel")
                : browser.error ? qsTr("Ordner kann nicht geöffnet werden") : qsTr("Keine Mediendateien")
            hintText: browser.hostKeyChanged
                      ? qsTr("Es wurde kein Passwort gesendet. Nach einer Neuinstallation des Servers ist das normal: dann den neuen Schlüssel im Menü oben annehmen. Sonst könnte sich jemand als der Server ausgeben.")
                      : browser.error
        }

        delegate: ListItem {
            id: item
            contentHeight: Theme.itemSizeSmall
            enabled: model.isDir || model.kind === "video" || model.kind === "audio"

            onClicked: {
                if (model.isDir) {
                    pageStack.push(Qt.resolvedUrl("BrowserPage.qml"), {
                                       title: page.title, url: model.url,
                                       folderName: model.url.indexOf("dlna://") === 0 ? model.name : ""
                                   })
                } else {
                    appWindow.play(model.url, browser.videoUrls(), browser.subtitleMap(), browser.titles())
                }
            }

            Icon {
                id: icon
                anchors {
                    left: parent.left; leftMargin: Theme.horizontalPageMargin
                    verticalCenter: parent.verticalCenter
                }
                source: model.isDir ? "image://theme/icon-m-file-folder"
                      : model.kind === "video" ? "image://theme/icon-m-file-video"
                      : model.kind === "audio" ? "image://theme/icon-m-file-audio"
                      : model.kind === "subtitle" ? "image://theme/icon-m-note"
                      : "image://theme/icon-m-document"
                highlighted: item.highlighted
                opacity: item.enabled ? 1 : Theme.opacityLow
            }
            Label {
                anchors {
                    left: icon.right; leftMargin: Theme.paddingMedium
                    right: sizeLabel.left; rightMargin: Theme.paddingMedium
                    verticalCenter: parent.verticalCenter
                }
                text: model.name
                truncationMode: TruncationMode.Fade
                color: item.highlighted ? Theme.highlightColor
                     : item.enabled ? Theme.primaryColor : Theme.secondaryColor
            }
            Label {
                id: sizeLabel
                anchors {
                    right: parent.right; rightMargin: Theme.horizontalPageMargin
                    verticalCenter: parent.verticalCenter
                }
                text: model.isDir ? "" : Util.formatSize(model.size)
                font.pixelSize: Theme.fontSizeExtraSmall
                color: item.highlighted ? Theme.secondaryHighlightColor : Theme.secondaryColor
            }
        }

        VerticalScrollDecorator { }
    }
}

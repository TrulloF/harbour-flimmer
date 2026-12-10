import QtQuick 2.6
import Sailfish.Silica 1.0
import "../components/Util.js" as Util

Page {
    id: page

    allowedOrientations: Orientation.All

    ListModel { id: serverModel }

    function reload() {
        serverModel.clear()
        var list = appWindow.serverList()
        for (var i = 0; i < list.length; i++)
            serverModel.append({ index_: i, name: list[i].name || list[i].host, info: describe(list[i]) })
    }

    function describe(s) {
        return s.scheme + "://" + (s.user ? s.user + "@" : "") + s.host + (s.port > 0 ? ":" + s.port : "") + (s.path || "/")
    }

    // true if a server other than index `except` uses the credential key
    function keyInUse(key, list, except) {
        for (var i = 0; i < list.length; i++) {
            if (i !== except && Util.serverKey(list[i]) === key)
                return true
        }
        return false
    }

    function edit(i) {
        var list = appWindow.serverList()
        var old = i >= 0 ? list[i] : null
        var oldKey = old ? Util.serverKey(old) : ""
        var dialog = pageStack.push(Qt.resolvedUrl("ServerDialog.qml"), {
                                        server: old,
                                        password: appWindow.loadPassword(oldKey)
                                    })
        dialog.accepted.connect(function () {
            var current = appWindow.serverList()
            var server = dialog.result
            var key = Util.serverKey(server)
            if (oldKey && oldKey !== key && !keyInUse(oldKey, current, i))
                appWindow.removePassword(oldKey)
            appWindow.storePassword(key, dialog.password)
            if (i >= 0)
                current[i] = server
            else
                current.push(server)
            appWindow.saveServers(current)
        })
    }

    function remove(i) {
        var list = appWindow.serverList()
        var key = Util.serverKey(list[i])
        if (key && !keyInUse(key, list, i))
            appWindow.removePassword(key)
        list.splice(i, 1)
        appWindow.saveServers(list)
    }

    Connections {
        target: appWindow.settings
        onServersChanged: page.reload()
    }
    Component.onCompleted: reload()

    SilicaListView {
        id: listView
        anchors.fill: parent
        model: serverModel

        header: PageHeader { title: qsTr("Netzwerk") }

        PullDownMenu {
            MenuItem {
                text: qsTr("Server hinzufügen")
                onClicked: page.edit(-1)
            }
        }

        ViewPlaceholder {
            enabled: serverModel.count === 0
            text: qsTr("Keine Server")
            hintText: qsTr("Ziehe nach unten, um einen FTP- oder SFTP-Server hinzuzufügen")
        }

        delegate: ListItem {
            id: item
            contentHeight: Theme.itemSizeMedium
            menu: ContextMenu {
                MenuItem {
                    text: qsTr("Bearbeiten")
                    onClicked: page.edit(model.index_)
                }
                MenuItem {
                    text: qsTr("Löschen")
                    onClicked: {
                        var i = model.index_
                        item.remorseDelete(function () { page.remove(i) })
                    }
                }
            }
            onClicked: {
                var s = appWindow.serverList()[model.index_]
                s.password = appWindow.loadPassword(Util.serverKey(s))
                pageStack.push(Qt.resolvedUrl("BrowserPage.qml"), { title: s.name || s.host, url: Util.buildUrl(s) })
            }

            Icon {
                id: icon
                anchors {
                    left: parent.left; leftMargin: Theme.horizontalPageMargin
                    verticalCenter: parent.verticalCenter
                }
                source: "image://theme/icon-m-computer"
                highlighted: item.highlighted
            }
            Column {
                anchors {
                    left: icon.right; leftMargin: Theme.paddingLarge
                    right: parent.right; rightMargin: Theme.horizontalPageMargin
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
                    text: model.info
                    truncationMode: TruncationMode.Fade
                    font.pixelSize: Theme.fontSizeExtraSmall
                    color: item.highlighted ? Theme.secondaryHighlightColor : Theme.secondaryColor
                }
            }
        }

        VerticalScrollDecorator { }
    }
}

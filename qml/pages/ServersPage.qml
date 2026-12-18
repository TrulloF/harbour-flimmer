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
            serverModel.append({ entry: JSON.stringify(list[i]), name: list[i].name || list[i].host, info: describe(list[i]) })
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

    // Position of a saved server. The list can change while a dialog or a
    // remorse bar is open, so entries are found by content, not by index.
    function find(entry, list) {
        for (var i = 0; i < list.length; i++) {
            if (JSON.stringify(list[i]) === entry)
                return i
        }
        return -1
    }

    function edit(entry) {
        var old = entry ? JSON.parse(entry) : null
        var oldKey = old ? Util.serverKey(old) : ""
        var password = appWindow.loadPassword(oldKey)
        var unreadable = oldKey !== "" && password === "" && secrets.loadFailed()
        var dialog = pageStack.push(Qt.resolvedUrl("ServerDialog.qml"), {
                                        server: old,
                                        password: password,
                                        passwordUnreadable: unreadable
                                    })
        dialog.accepted.connect(function () {
            var current = appWindow.serverList()
            var server = dialog.result
            var key = Util.serverKey(server)
            var i = entry ? page.find(entry, current) : -1
            // an empty field says nothing if the stored password could not be shown
            if (!(unreadable && dialog.password === "")) {
                var stored = dialog.password === password && key === oldKey
                             || appWindow.storePassword(key, dialog.password)
                if (stored && oldKey && oldKey !== key && !page.keyInUse(oldKey, current, i))
                    appWindow.removePassword(oldKey)
            }
            if (i >= 0)
                current[i] = server
            else
                current.push(server)
            appWindow.saveServers(current)
        })
    }

    function remove(entry) {
        var list = appWindow.serverList()
        var i = find(entry, list)
        if (i < 0)
            return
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
                onClicked: page.edit("")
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
                    onClicked: page.edit(model.entry)
                }
                MenuItem {
                    text: qsTr("Löschen")
                    onClicked: {
                        var entry = model.entry
                        var target = page
                        item.remorseDelete(function () { target.remove(entry) })
                    }
                }
            }
            onClicked: {
                var s = JSON.parse(model.entry)
                var key = Util.serverKey(s)
                s.password = appWindow.loadPassword(key)
                if (key && !s.password && secrets.loadFailed())
                    Notices.show(qsTr("Das gespeicherte Passwort ist gerade nicht lesbar: %1").arg(secrets.lastError()),
                                 Notice.Long, Notice.Center)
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

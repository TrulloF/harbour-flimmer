import QtQuick 2.6
import Sailfish.Silica 1.0
import io.github.trullof 1.0
import "pages"
import "components"
import "components/Util.js" as Util

ApplicationWindow {
    id: appWindow

    // MpvPlayer of the open player page (for the cover), or null
    property var player: null
    property alias settings: settings

    initialPage: Component { MainPage { } }
    cover: Qt.resolvedUrl("cover/CoverPage.qml")
    allowedOrientations: defaultAllowedOrientations
    _defaultPageOrientations: Orientation.All // the about page is portrait only otherwise

    // ~/.config/io.github.trullof/harbour-flimmer/harbour-flimmer.conf; dconf up to 0.3.6
    AppSettings {
        id: settings
        dconfPath: "/apps/harbour-flimmer"

        property bool pauseInBackground: true
        property bool fastDecoding: false
        property bool hwDecoding: true        // droidmedia, falls back to software
        property bool autoNext: true
        property string resumeMode: "ask"     // started videos: ask, resume or start
        property bool keepNotchClear: true    // black bars beside the camera notch instead of video under it
        property int seekStep: 10
        property real subScale: 1.0
        property bool showAllFiles: false
        property bool videoList: false        // list instead of thumbnail grid
        property string videoSort: "date"    // date, name, size, folder
        // JSON: [{url, title, time, position, duration, fill, bars}], times of
        // the video in seconds, fill = fill mode, bars = [x, y] black bars in the
        // picture (MpvPlayer.setBars); URLs never contain passwords
        property string recent: "[]"
        onRecentChanged: recentPictures.keepOnly(appWindow.recentList().map(function (e) { return e.url }))
        // JSON: [{name, scheme, host, port, user, path}]; passwords are in
        // Sailfish Secrets under Util.serverKey(server)
        property string servers: "[]"
    }

    // ---- copy, move, delete ------------------------------------------------

    // files shown under "Dateien"
    readonly property var mediaFilters: [
        "*.mkv", "*.mp4", "*.m4v", "*.avi", "*.mov", "*.webm", "*.wmv", "*.asf",
        "*.flv", "*.mpg", "*.mpeg", "*.m2ts", "*.mts", "*.ts", "*.vob", "*.ogv",
        "*.3gp", "*.divx", "*.rm", "*.rmvb", "*.f4v", "*.m3u8",
        "*.mp3", "*.m4a", "*.flac", "*.ogg", "*.opus", "*.wav", "*.mka"
    ]

    FileActions {
        id: fileActions
        onDone: if (op !== "copy") appWindow.recentFileGone(path, target)
    }

    // "Recently played" follows moved files and forgets deleted ones.
    function recentFileGone(path, target) {
        var list = recentList()
        var changed = false
        for (var i = list.length - 1; i >= 0; i--) {
            if (Util.localPath(list[i].url) !== path)
                continue
            if (target)
                list[i].url = target
            else
                list.splice(i, 1)
            changed = true
        }
        if (changed)
            settings.recent = JSON.stringify(list)
    }

    // ---- passwords (Sailfish Secrets) -------------------------------------

    function loadPassword(key) {
        return key ? secrets.load(secrets.nameFor(key)) : ""
    }

    // Stores password for key; reports failures, never falls back to plain text.
    function storePassword(key, password) {
        if (!key)
            return true
        var name = secrets.nameFor(key)
        if (!password)
            return secrets.remove(name)
        if (secrets.load(name) === password)
            return true
        if (secrets.store(name, password))
            return true
        Notices.show(qsTr("Passwort konnte nicht verschlüsselt gespeichert werden: %1").arg(secrets.lastError()),
                     Notice.Long, Notice.Center)
        return false
    }

    function removePassword(key) {
        if (key)
            secrets.remove(secrets.nameFor(key))
    }

    // Moves the password of url into Secrets and returns url without it.
    function stripPassword(url) {
        var c = Util.splitCredentials(url)
        if (c.password)
            storePassword(c.key, c.password)
        return c.base
    }

    // Puts the stored password back into a URL that has a user but no password.
    function completeUrl(url) {
        var c = Util.splitCredentials(url)
        if (!c.key || c.password)
            return url
        return Util.withPassword(url, loadPassword(c.key))
    }

    // One-time move of passwords saved in plain text by version 0.1.0.
    function migratePasswords() {
        var servers = serverList()
        var changed = false
        for (var i = 0; i < servers.length; i++) {
            // 0.1.4 saved "host:port" typed into the server field as the host,
            // and keyed its password as "scheme://user@[host:port]"
            var host = String(servers[i].host)
            if (host.split(":").length === 2 && host.charAt(0) !== "[") {
                var oldKey = servers[i].user
                        ? Util.splitCredentials(servers[i].scheme + "://" + encodeURIComponent(servers[i].user)
                                                + "@[" + host + "]" + (servers[i].port > 0 ? ":" + servers[i].port : "")
                                                + "/").key
                        : ""
                var parsed = Util.parseHostInput(host)
                var fixed = JSON.parse(JSON.stringify(servers[i]))
                fixed.host = parsed.host
                if (!(fixed.port > 0) && parsed.port)
                    fixed.port = parsed.port
                var pw = oldKey ? loadPassword(oldKey) : ""
                if (pw && !storePassword(Util.serverKey(fixed), pw))
                    continue // try again next start
                if (pw)
                    removePassword(oldKey)
                servers[i] = fixed
                changed = true
            }
            if (servers[i].password !== undefined) {
                if (servers[i].password && !storePassword(Util.serverKey(servers[i]), servers[i].password))
                    continue // keep it until it can be stored safely
                delete servers[i].password
                changed = true
            }
        }
        if (changed)
            saveServers(servers)

        var recent = recentList()
        changed = false
        for (var j = 0; j < recent.length; j++) {
            var stripped = stripPassword(recent[j].url)
            if (stripped !== recent[j].url) {
                recent[j].url = stripped
                changed = true
            }
        }
        if (changed)
            settings.recent = JSON.stringify(recent)
    }

    function parseJson(text) {
        try {
            var v = JSON.parse(text)
            return Array.isArray(v) ? v : []
        } catch (e) {
            return []
        }
    }

    function recentList() { return parseJson(settings.recent) }

    // title: only if the address does not tell it (media servers)
    function addRecent(url, title) {
        url = stripPassword(url)
        var old = recentList()
        var entry = { url: url, title: "" }
        var list = old.filter(function (e) {
            if (e.url === url) entry = e
            return e.url !== url
        })
        entry.title = title || entry.title || ""
        if (title)
            entry.named = true
        entry.time = Date.now()
        list.unshift(entry)
        settings.recent = JSON.stringify(list.slice(0, 40))
    }

    function setRecentTitle(url, title) {
        url = Util.splitCredentials(url).base
        var list = recentList()
        for (var i = 0; i < list.length; i++) {
            if (list[i].url === url && list[i].title !== title) {
                list[i].title = title
                settings.recent = JSON.stringify(list)
                return
            }
        }
    }

    // how far the video was played; position = duration when it was finished
    function setRecentProgress(url, position, duration) {
        url = Util.splitCredentials(url).base
        position = Math.floor(position)
        duration = Math.floor(duration)
        var list = recentList()
        for (var i = 0; i < list.length; i++) {
            if (list[i].url !== url)
                continue
            if (list[i].position !== position || list[i].duration !== duration) {
                list[i].position = position
                list[i].duration = duration
                settings.recent = JSON.stringify(list)
            }
            return
        }
    }

    // What the history knows about the picture of a video: "fill"
    // (MpvPlayer.FillMode it was last watched with) or "bars"
    function recentValue(url, key, fallback) {
        url = Util.splitCredentials(url).base
        var known = recentList().filter(function (e) { return e.url === url && e[key] !== undefined })
        return known.length ? known[0][key] : fallback
    }

    function setRecentValue(url, key, value) {
        url = Util.splitCredentials(url).base
        var list = recentList()
        for (var i = 0; i < list.length; i++) {
            if (list[i].url === url && list[i][key] !== value) {
                list[i][key] = value
                settings.recent = JSON.stringify(list)
                return
            }
        }
    }

    // the web address in the clipboard, or ""
    function clipboardUrl() {
        var text = Clipboard.hasText ? Clipboard.text.trim() : ""
        return /^(https?|ftps?|sftp|smb|davs?|rtsp|rtmps?|udp|mms):\/\/\S+$/i.test(text) ? text : ""
    }

    // cover action: go on with the last video
    function playLast() {
        var list = recentList()
        if (list.length === 0)
            return
        activate()
        playLater(completeUrl(list[0].url))
    }

    function removeRecent(url) {
        settings.recent = JSON.stringify(recentList().filter(function (e) { return e.url !== url }))
    }

    function serverList() { return parseJson(settings.servers) }
    function saveServers(list) { settings.servers = JSON.stringify(list) }

    // The other videos in the folder, so that previous and next also work for
    // videos opened from the history, the file list or another app.
    function folderPlaylist(url) {
        var path = Util.localPath(url)
        if (!path)
            return [url]
        return mediaInfo.folderOf(path).map(function (p) { return p === path ? url : p })
    }

    // url: what to play; playlist: optional list of URLs it belongs to (local
    // videos without one get their folder, for videos on servers
    // the player reads it);
    // subtitles: optional {videoUrl: [subtitleUrl, ...]}
    // titles: optional {videoUrl: title}, see addRecent()
    function play(url, playlist, subtitles, titles) {
        if (!titles) {
            titles = {}
            var known = recentList().filter(function (e) { return e.url === url && e.named })
            if (known.length)
                titles[url] = known[0].title
        }
        // One player at a time: a file opened from another app while a video
        // plays replaces that player, as if going back and opening the file.
        var old = pageStack.find(function(page) { return page.objectName === "playerPage" })
        if (old) {
            var below = pageStack.previousPage(old)
            if (below)
                pageStack.pop(below, PageStackAction.Immediate)
        }
        pageStack.push(Qt.resolvedUrl("pages/PlayerPage.qml"), {
                           url: url,
                           playlist: playlist && playlist.length ? playlist : folderPlaylist(url),
                           subtitleMap: subtitles || {},
                           titles: titles,
                           findFolder: !(playlist && playlist.length) && /^(ftps?|sftp|smb|davs?):/.test(url)
                       })
    }

    // Same as play(), but waits until page transitions (closing dialogs and
    // pickers) are finished, since the page stack refuses pushes meanwhile.
    property var _pendingPlay: null
    function playLater(url, playlist, subtitles) {
        _pendingPlay = { url: url, playlist: playlist, subtitles: subtitles }
    }
    Timer {
        interval: 50
        repeat: true
        running: appWindow._pendingPlay !== null
        onTriggered: {
            if (!pageStack.busy) {
                var p = appWindow._pendingPlay
                appWindow._pendingPlay = null
                appWindow.play(p.url, p.playlist, p.subtitles)
            }
        }
    }

    // A file opened from another app (file manager, "Open with") while
    // Flimmer runs: bring Flimmer to the front and play it.
    Connections {
        target: openRequests
        onOpenRequested: {
            appWindow.activate()
            appWindow.playLater(url)
        }
    }

    Component.onCompleted: {
        migratePasswords()
        var startUrl = openRequests.takePending()
        if (startUrl)
            playLater(startUrl)
    }
}

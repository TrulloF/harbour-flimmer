import QtQuick 2.6
import Sailfish.Silica 1.0
import Nemo.KeepAlive 1.2
import Nemo.Configuration 1.0
import harbour.flimmer 1.0
import "../components"
import "../components/Util.js" as Util

Page {
    objectName: "playerPage"
    id: page

    property string url
    property var playlist: [url]
    property var subtitleMap: ({})
    property var titles: ({})
    // a video on a server, opened without the list of its folder
    property bool findFolder: false
    property int playlistIndex: 0
    property bool controlsVisible: true
    property string errorText
    property bool askingResume: false
    property real resumePosition: 0
    readonly property bool hasPrevious: playlistIndex > 0
    readonly property bool hasNext: playlistIndex + 1 < playlist.length
    readonly property int notchMargin: appWindow.settings.keepNotchClear ? Screen.topCutout.height : 0
    // The system notch band (sfos-notchband) already blacks out the strip
    // beside the camera. Then only that side needs a margin, and the video
    // uses everything else, up to the opposite screen edge.
    readonly property int notchBand: (notchBandSetting.value && Screen.hasCutouts)
                                     ? Screen.topCutout.y + Screen.topCutout.height : 0
    // Margins of the video per side. The notch is at the physical top:
    // left in Landscape, right in LandscapeInverted, bottom in PortraitInverted.
    function videoMargin(side) {
        if (notchBand > 0)
            return side === notchSide ? notchBand : 0
        return (side === notchSide || side === oppositeSide) ? notchMargin : 0
    }
    readonly property string notchSide: orientation === Orientation.Landscape ? "left"
                                      : orientation === Orientation.LandscapeInverted ? "right"
                                      : orientation === Orientation.PortraitInverted ? "bottom" : "top"
    readonly property string oppositeSide: ({ left: "right", right: "left", top: "bottom", bottom: "top" })[notchSide]

    ConfigurationValue {
        id: notchBandSetting
        key: "/desktop/lipstick-jolla-home/notchband/enabled"
        defaultValue: false
    }

    allowedOrientations: Orientation.All
    // Black background also behind the camera cutout
    cutoutMode: CutoutMode.FullScreen
    backNavigation: controlsVisible
    showNavigationIndicator: controlsVisible

    function showControls() {
        controlsVisible = true
        hideTimer.restart()
    }

    // the file that is open in the player; url is already the next one while
    // the page asks where to start
    property string openUrl: ""

    // Notes for "recently played" how far the video was watched, and the
    // picture of videos on servers.
    function remember() {
        if (!openUrl || !player.loaded)
            return
        if (player.duration > 0)
            appWindow.setRecentProgress(openUrl, player.eof ? player.duration : player.position, player.duration)
        if (!player.eof && !Util.localPath(openUrl))
            player.saveFrame(recentPictures.newFileFor(Util.splitCredentials(openUrl).base))
    }

    onStatusChanged: if (status === PageStatus.Deactivating) remember()

    // in case the app ends without leaving the page
    Timer {
        interval: 10000
        running: page.openUrl !== "" && player.loaded && !player.paused && !player.buffering
        onTriggered: page.remember()
    }

    function playIndex(i) {
        if (i < 0 || i >= playlist.length)
            return
        remember()
        openUrl = ""
        playlistIndex = i
        url = playlist[i]
        errorText = ""
        appWindow.addRecent(url, titles[url] || "")
        // Each video keeps its fill mode; a new one starts with that of the
        // video before it, or with Einpassen.
        var fill = appWindow.recentValue(url, "fill", -1)
        if (fill >= 0)
            player.fillMode = fill
        else
            appWindow.setRecentValue(url, "fill", player.fillMode)
        var bars = appWindow.recentValue(url, "bars", [-1, -1])
        player.setBars(bars[0], bars[1])
        player.setOption("force-media-title", titles[url] || "")
        var saved = player.savedPosition(url)
        var mode = appWindow.settings.resumeMode
        if (saved < 5 || mode === "resume") {
            player.load(url)
        } else if (mode === "start") {
            player.load(url, true)
        } else {
            // Ask before loading; stop the previous video meanwhile
            // (stop also saves its position).
            player.stop()
            resumePosition = saved
            askingResume = true
        }
    }

    function addSubtitles() {
        var subs = subtitleMap[url]
        if (subs) {
            for (var i = 0; i < subs.length; i++)
                player.command(["sub-add", subs[i], "auto"])
        }
    }

    // Reads the server folder while the video already plays, so that previous
    // and next also work for videos opened from the history. Without an answer
    // the video just stays alone.
    RemoteBrowser {
        id: folder
        onBusyChanged: {
            if (busy || error)
                return
            var urls = videoUrls()
            var i = urls.indexOf(page.url)
            if (i < 0)
                return
            page.playlistIndex = i
            page.playlist = urls
            page.subtitleMap = subtitleMap()
            if (player.loaded && page.openUrl === page.url)
                page.addSubtitles()
        }
    }

    // Answer to the resume question
    function startAsked(fromStart) {
        askingResume = false
        player.load(url, fromStart)
    }

    Rectangle {
        anchors.fill: parent
        color: "black"
    }

    MpvPlayer {
        id: player
        anchors {
            fill: parent
            // Keep the video clear of the camera notch: without the system
            // notch band the same margin on both sides keeps the picture
            // centred; with the band only the band's side is left out.
            // mpv letterboxes the rest with the black background behind.
            leftMargin: page.videoMargin("left")
            rightMargin: page.videoMargin("right")
            topMargin: page.videoMargin("top")
            bottomMargin: page.videoMargin("bottom")
        }

        onPausedChanged: if (paused) page.remember()
        onBarsFound: if (page.openUrl) appWindow.setRecentValue(page.openUrl, "bars", [x, y])
        onFileLoaded: {
            page.errorText = ""
            page.openUrl = page.url
            page.addSubtitles()
            if (page.findFolder) {
                page.findFolder = false
                folder.open(page.url.substring(0, page.url.lastIndexOf("/") + 1))
            }
        }
        onMediaTitleChanged: if (mediaTitle) appWindow.setRecentTitle(page.url, mediaTitle)
        onErrorOccurred: {
            page.errorText = message
            page.showControls()
        }
        onEndReached: {
            page.remember()
            if (appWindow.settings.autoNext && page.hasNext)
                page.playIndex(page.playlistIndex + 1)
            else
                page.showControls()
        }
    }

    Component.onCompleted: {
        appWindow.player = player
        player.subScale = appWindow.settings.subScale
        player.setOption("vd-lavc-skiploopfilter", appWindow.settings.fastDecoding ? "nonref" : "default")
        player.setOption("vd-lavc-fast", appWindow.settings.fastDecoding)
        player.setOption("hwdec", appWindow.settings.hwDecoding ? "droidmedia-copy" : "no")
        playIndex(Math.max(0, playlist.indexOf(url)))
    }
    Component.onDestruction: {
        remember()
        if (appWindow.player === player)
            appWindow.player = null
    }

    DisplayBlanking {
        preventBlanking: player.loaded && !player.paused && Qt.application.active
    }

    Connections {
        target: Qt.application
        onActiveChanged: {
            if (!Qt.application.active)
                page.remember()
            if (!Qt.application.active && appWindow.settings.pauseInBackground && player.loaded)
                player.paused = true
            // video output may have been lost while the app was hidden
            if (Qt.application.active)
                player.restoreVideo()
        }
    }

    Timer {
        id: hideTimer
        interval: 3500
        running: page.controlsVisible && player.loaded && !player.paused && !seekSlider.down
        onTriggered: page.controlsVisible = false
    }

    // ------------------------------------------------------------ gestures

    SwipeSeek {
        id: gestures
        anchors.fill: parent
        mpv: player
        // with the controls shown, a horizontal swipe is the page's back gesture
        seekEnabled: !page.controlsVisible

        property int seekSum: 0
        property bool doubleTapped: false

        // Single tap toggles the controls; double tap left/right seeks,
        // double tap in the middle toggles pause. Further taps on the same
        // side keep seeking. A horizontal swipe seeks (SwipeSeek).
        onClicked: {
            if (swiped)
                return
            if (tapTimer.running) {
                tapTimer.restart()
                handleDoubleTap(mouse.x)
            } else {
                seekSum = 0
                doubleTapped = false
                tapTimer.start()
            }
        }

        function handleDoubleTap(x) {
            doubleTapped = true
            var third = width / 3
            var step = appWindow.settings.seekStep
            if (x < third) {
                seekSum -= step
                player.seekRelative(-step)
            } else if (x > 2 * third) {
                seekSum += step
                player.seekRelative(step)
            } else {
                player.togglePause()
                return
            }
            seekIndicator.show(seekSum, x < third)
        }

        Timer {
            id: tapTimer
            interval: 300
            onTriggered: {
                if (!gestures.doubleTapped) {
                    if (page.controlsVisible)
                        page.controlsVisible = false
                    else
                        page.showControls()
                }
            }
        }
    }

    Label {
        id: seekIndicator
        property bool atLeft
        function show(sum, isLeft) {
            atLeft = isLeft
            text = (sum > 0 ? "+" : "−") + Math.abs(sum) + " s"
            opacity = 1
            fadeTimer.restart()
        }
        anchors {
            verticalCenter: parent.verticalCenter
            horizontalCenter: parent.horizontalCenter
            horizontalCenterOffset: (atLeft ? -1 : 1) * page.width / 3
        }
        opacity: 0
        visible: opacity > 0
        font.pixelSize: Theme.fontSizeHuge
        font.bold: true
        color: "white"
        style: Text.Outline
        styleColor: "black"
        Behavior on opacity { FadeAnimation { } }
        Timer {
            id: fadeTimer
            interval: 700
            onTriggered: seekIndicator.opacity = 0
        }
    }

    BusyIndicator {
        anchors.centerIn: parent
        size: BusyIndicatorSize.Large
        running: !page.errorText && !page.askingResume
                 && (player.buffering || !player.loaded || page.openUrl !== page.url || (player.seeking && player.paused))
    }

    Label {
        anchors {
            top: parent.verticalCenter
            topMargin: Theme.itemSizeLarge
            horizontalCenter: parent.horizontalCenter
        }
        visible: player.buffering && player.bufferingPercent > 0
        text: qsTr("Puffern … %1 %").arg(player.bufferingPercent)
        color: "white"
        font.pixelSize: Theme.fontSizeSmall
    }

    Column {
        anchors.centerIn: parent
        width: parent.width - 2 * Theme.horizontalPageMargin
        visible: page.errorText.length > 0
        spacing: Theme.paddingMedium
        Label {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            font.pixelSize: Theme.fontSizeLarge
            color: Theme.highlightColor
            text: qsTr("Wiedergabe nicht möglich")
        }
        Label {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            color: Theme.secondaryHighlightColor
            text: page.errorText
        }
    }

    // ------------------------------------------------------------ controls

    Item {
        id: controls
        anchors {
            fill: parent
            // keep the controls clear of the camera cutout (symmetric in
            // landscape) and of the system notch band
            topMargin: page.isPortrait ? Math.max(Screen.topCutout.height, page.videoMargin("top")) : 0
            bottomMargin: page.notchSide === "bottom" ? page.notchBand : 0
            leftMargin: page.isLandscape ? Math.max(Screen.topCutout.height, page.videoMargin("left")) : 0
            rightMargin: page.isLandscape ? Math.max(Screen.topCutout.height, page.videoMargin("right")) : 0
        }
        opacity: page.controlsVisible && !page.askingResume ? 1 : 0
        visible: opacity > 0
        // no FadeAnimator: it can get stuck on a hidden item (Qt 5.6), then the
        // controls came back incomplete after the question where to start
        Behavior on opacity { NumberAnimation { duration: 200 } }

        // top: title and stream info
        Rectangle {
            anchors { left: parent.left; right: parent.right; top: parent.top }
            height: titleColumn.height + 2 * Theme.paddingLarge
            gradient: Gradient {
                GradientStop { position: 0; color: Qt.rgba(0, 0, 0, 0.75) }
                GradientStop { position: 1; color: "transparent" }
            }
            Column {
                id: titleColumn
                anchors {
                    left: parent.left; right: parent.right; top: parent.top
                    margins: Theme.horizontalPageMargin
                    topMargin: Theme.paddingLarge
                }
                Label {
                    width: parent.width
                    text: player.mediaTitle || Util.fileName(page.url)
                    color: "white"
                    truncationMode: TruncationMode.Fade
                    font.pixelSize: Theme.fontSizeMedium
                }
                Label {
                    width: parent.width
                    visible: text.length > 0
                    color: Theme.rgba("white", 0.7)
                    font.pixelSize: Theme.fontSizeExtraSmall
                    truncationMode: TruncationMode.Fade
                    text: {
                        var parts = []
                        if (player.videoSize.width > 0)
                            parts.push(player.videoSize.width + "×" + player.videoSize.height)
                        if (player.videoCodec)
                            parts.push(player.videoCodec
                                       + (player.hwdecCurrent && player.hwdecCurrent !== "no" ? " (HW)" : ""))
                        if (player.audioCodec)
                            parts.push(player.audioCodec)
                        if (page.playlist.length > 1)
                            parts.push((page.playlistIndex + 1) + "/" + page.playlist.length)
                        return parts.join(" · ")
                    }
                }
            }
        }

        // center: transport
        Row {
            anchors.centerIn: parent
            spacing: Theme.paddingLarge * 2
            visible: player.loaded

            IconButton {
                anchors.verticalCenter: parent.verticalCenter
                icon.source: "image://theme/icon-m-10s-back"
                icon.color: "white"
                onClicked: { player.seekRelative(-10); page.showControls() }
            }
            IconButton {
                anchors.verticalCenter: parent.verticalCenter
                icon.source: player.paused || player.eof ? "image://theme/icon-l-play" : "image://theme/icon-l-pause"
                icon.color: "white"
                onClicked: { player.togglePause(); page.showControls() }
            }
            IconButton {
                anchors.verticalCenter: parent.verticalCenter
                icon.source: "image://theme/icon-m-10s-forward"
                icon.color: "white"
                onClicked: { player.seekRelative(10); page.showControls() }
            }
        }

        // bottom: seek bar and tools
        Rectangle {
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
            height: bottomColumn.height + Theme.paddingLarge
            gradient: Gradient {
                GradientStop { position: 0; color: "transparent" }
                GradientStop { position: 1; color: Qt.rgba(0, 0, 0, 0.75) }
            }

            Column {
                id: bottomColumn
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom; bottomMargin: Theme.paddingMedium }

                Item {
                    width: parent.width
                    height: seekSlider.height

                    Label {
                        id: posLabel
                        anchors { left: parent.left; leftMargin: Theme.horizontalPageMargin; verticalCenter: parent.verticalCenter }
                        text: Util.formatTime(seekSlider.down ? seekSlider.value : player.position)
                        color: "white"
                        font.pixelSize: Theme.fontSizeExtraSmall
                    }
                    Slider {
                        id: seekSlider
                        anchors {
                            left: posLabel.right; right: durLabel.left
                            verticalCenter: parent.verticalCenter
                        }
                        leftMargin: Theme.paddingLarge
                        rightMargin: Theme.paddingLarge
                        minimumValue: 0
                        maximumValue: Math.max(1, player.duration)
                        enabled: player.seekable && player.duration > 0
                        opacity: enabled ? 1 : 0.4
                        handleVisible: down
                        color: "white"
                        backgroundColor: Theme.rgba("white", 0.3)

                        // Fast keyframe seeks while dragging, exact on release.
                        property double lastSeek: 0
                        onValueChanged: {
                            if (down && Date.now() - lastSeek > 250) {
                                lastSeek = Date.now()
                                player.seek(value, true)
                            }
                        }
                        onDownChanged: {
                            if (!down)
                                player.seek(value, false)
                            page.showControls()
                        }
                        Binding {
                            target: seekSlider
                            property: "value"
                            value: player.position
                            when: !seekSlider.down
                        }
                    }
                    Label {
                        id: durLabel
                        anchors { right: parent.right; rightMargin: Theme.horizontalPageMargin; verticalCenter: parent.verticalCenter }
                        text: player.duration > 0 ? Util.formatTime(player.duration) : "--:--"
                        color: "white"
                        font.pixelSize: Theme.fontSizeExtraSmall
                    }
                }

                Row {
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: 2 * Theme.paddingLarge

                    IconButton {
                        icon.source: "image://theme/icon-m-previous"
                        icon.color: "white"
                        visible: page.playlist.length > 1
                        enabled: page.hasPrevious
                        onClicked: page.playIndex(page.playlistIndex - 1)
                    }
                    IconButton {
                        // audio tracks and subtitles
                        icon.source: Qt.resolvedUrl("../icons/tracks.svg")
                        icon.sourceSize { width: Math.round(Theme.iconSizeMedium * 1.15); height: Math.round(Theme.iconSizeMedium * 1.15) }
                        icon.color: "white"
                        onClicked: pageStack.push(Qt.resolvedUrl("TracksPage.qml"), { player: player })
                    }
                    IconButton {
                        id: fillButton
                        // the icon shows the active mode: Einpassen, Ausfüllen, Strecken
                        icon.source: Qt.resolvedUrl("../icons/"
                            + (player.fillMode === MpvPlayer.Crop ? "fill-crop"
                               : player.fillMode === MpvPlayer.Stretch ? "fill-stretch"
                               : "fill-fit") + ".svg")
                        icon.sourceSize { width: Math.round(Theme.iconSizeMedium * 1.15); height: Math.round(Theme.iconSizeMedium * 1.15) }
                        icon.color: "white"
                        onClicked: {
                            player.fillMode = (player.fillMode + 1) % 3
                            appWindow.setRecentValue(page.url, "fill", player.fillMode)
                            fillHint.show()
                            page.showControls()
                        }
                    }
                    IconButton {
                        // chapters: a timeline in sections with a bookmark
                        icon.source: Qt.resolvedUrl("../icons/chapters.svg")
                        icon.sourceSize { width: Math.round(Theme.iconSizeMedium * 1.15); height: Math.round(Theme.iconSizeMedium * 1.15) }
                        icon.color: "white"
                        visible: player.chapters.length > 0
                        onClicked: pageStack.push(Qt.resolvedUrl("ChaptersPage.qml"), { player: player })
                    }
                    IconButton {
                        icon.source: "image://theme/icon-m-next"
                        icon.color: "white"
                        visible: page.playlist.length > 1
                        enabled: page.hasNext
                        onClicked: page.playIndex(page.playlistIndex + 1)
                    }
                }
            }
        }
    }

    Label {
        id: fillHint
        function show() {
            opacity = 1
            fillHintTimer.restart()
        }
        anchors {
            horizontalCenter: parent.horizontalCenter
            top: parent.top
            topMargin: parent.height / 4
        }
        opacity: 0
        visible: opacity > 0
        color: "white"
        style: Text.Outline
        styleColor: "black"
        font.pixelSize: Theme.fontSizeLarge
        text: player.fillMode === MpvPlayer.Crop ? qsTr("Ausfüllen")
            : player.fillMode === MpvPlayer.Stretch ? qsTr("Strecken")
            : qsTr("Einpassen")
        Behavior on opacity { FadeAnimation { } }
        Timer {
            id: fillHintTimer
            interval: 1200
            onTriggered: fillHint.opacity = 0
        }
    }

    // ------------------------------------------------------------ resume question

    Column {
        anchors.centerIn: parent
        width: Math.min(parent.width, parent.height) - 2 * Theme.horizontalPageMargin
        visible: page.askingResume
        spacing: Theme.paddingLarge

        Label {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            maximumLineCount: 3
            elide: Text.ElideRight
            color: Theme.highlightColor
            font.pixelSize: Theme.fontSizeLarge
            text: Util.fileName(page.url)
        }
        Button {
            anchors.horizontalCenter: parent.horizontalCenter
            preferredWidth: Theme.buttonWidthLarge
            text: qsTr("Weiterschauen ab %1").arg(Util.formatTime(page.resumePosition))
            onClicked: page.startAsked(false)
        }
        Button {
            anchors.horizontalCenter: parent.horizontalCenter
            preferredWidth: Theme.buttonWidthLarge
            text: qsTr("Von vorne")
            onClicked: page.startAsked(true)
        }
    }
}

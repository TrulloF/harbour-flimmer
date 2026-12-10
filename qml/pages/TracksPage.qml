import QtQuick 2.6
import Sailfish.Silica 1.0
import Sailfish.Pickers 1.0
import "../components"
import "../components/Util.js" as Util

Page {
    id: page

    property var player

    allowedOrientations: Orientation.All

    function trackTitle(t) {
        var lang = Util.languageName(t.lang)
        if (t.title && lang && t.title.toLowerCase() !== lang.toLowerCase())
            return lang + " – " + t.title
        return t.title || lang || t.fileName || qsTr("Spur %1").arg(t.id)
    }

    function trackDetails(t) {
        var parts = []
        if (t.codec) parts.push(t.codec)
        var ch = Util.channelText(t.channels)
        if (ch) parts.push(ch)
        if (t.forced) parts.push(qsTr("erzwungen"))
        if (t.isDefault) parts.push(qsTr("Standard"))
        if (t.external) parts.push(qsTr("extern"))
        return parts.join(" · ")
    }

    Component {
        id: subtitlePicker
        FilePickerPage {
            title: qsTr("Untertiteldatei")
            nameFilters: ["*.srt", "*.ass", "*.ssa", "*.vtt", "*.sub", "*.idx", "*.sup", "*.smi", "*.txt"]
            onSelectedContentPropertiesChanged: page.player.addSubtitle(selectedContentProperties.filePath)
        }
    }

    SilicaFlickable {
        anchors.fill: parent
        contentHeight: column.height + Theme.paddingLarge

        Column {
            id: column
            width: parent.width

            PageHeader { title: qsTr("Ton und Untertitel") }

            SectionHeader { text: qsTr("Tonspur") }

            TrackItem {
                visible: page.player.audioTracks.length === 0
                enabled: false
                text: qsTr("Keine Tonspur")
            }
            Repeater {
                model: page.player.audioTracks
                TrackItem {
                    text: page.trackTitle(modelData)
                    description: page.trackDetails(modelData)
                    selected: modelData.selected
                    onClicked: page.player.audioId = modelData.id
                }
            }

            SectionHeader { text: qsTr("Untertitel") }

            TrackItem {
                text: qsTr("Aus")
                selected: page.player.subtitleId < 0
                onClicked: page.player.subtitleId = -1
            }
            Repeater {
                model: page.player.subtitleTracks
                TrackItem {
                    text: page.trackTitle(modelData)
                    description: page.trackDetails(modelData)
                    selected: modelData.selected
                    onClicked: page.player.subtitleId = modelData.id
                }
            }
            SourceItem {
                icon: "image://theme/icon-m-add"
                text: qsTr("Untertiteldatei laden …")
                onClicked: pageStack.push(subtitlePicker)
            }

            SectionHeader { text: qsTr("Anpassen") }

            Slider {
                width: parent.width
                label: qsTr("Untertitelgröße")
                minimumValue: 0.5
                maximumValue: 2.5
                stepSize: 0.05
                value: page.player.subScale
                valueText: Math.round(value * 100) + " %"
                onValueChanged: {
                    if (down) {
                        page.player.subScale = value
                        appWindow.settings.subScale = value
                    }
                }
            }
            Slider {
                width: parent.width
                label: qsTr("Untertitelposition")
                minimumValue: 50
                maximumValue: 100
                stepSize: 1
                value: page.player.subPos
                valueText: Math.round(value) + " %"
                onValueChanged: if (down) page.player.subPos = value
            }
            Slider {
                width: parent.width
                label: qsTr("Untertitelverzögerung")
                minimumValue: -10
                maximumValue: 10
                stepSize: 0.1
                value: page.player.subDelay
                valueText: (value > 0 ? "+" : "") + value.toFixed(1) + " s"
                onValueChanged: if (down) page.player.subDelay = value
            }
            Slider {
                width: parent.width
                label: qsTr("Tonverzögerung")
                minimumValue: -5
                maximumValue: 5
                stepSize: 0.05
                value: page.player.audioDelay
                valueText: (value > 0 ? "+" : "") + value.toFixed(2) + " s"
                onValueChanged: if (down) page.player.audioDelay = value
            }
            Slider {
                width: parent.width
                label: qsTr("Geschwindigkeit")
                minimumValue: 0.5
                maximumValue: 2.0
                stepSize: 0.05
                value: page.player.speed
                valueText: value.toFixed(2) + "×"
                onValueChanged: if (down) page.player.speed = value
            }
            Button {
                anchors.horizontalCenter: parent.horizontalCenter
                text: qsTr("Zurücksetzen")
                onClicked: {
                    page.player.subDelay = 0
                    page.player.audioDelay = 0
                    page.player.speed = 1
                    page.player.subPos = 100
                    page.player.subScale = 1
                    appWindow.settings.subScale = 1
                }
            }
        }

        VerticalScrollDecorator { }
    }
}

import QtQuick 2.6
import Sailfish.Silica 1.0

Page {
    id: page

    allowedOrientations: Orientation.All

    SilicaFlickable {
        anchors.fill: parent
        contentHeight: column.height + Theme.paddingLarge

        PullDownMenu {
            MenuItem {
                text: qsTr("Über Flimmer")
                onClicked: pageStack.push(Qt.resolvedUrl("AboutPage.qml"))
            }
        }

        Column {
            id: column
            width: parent.width

            PageHeader { title: qsTr("Einstellungen") }

            SectionHeader { text: qsTr("Wiedergabe") }

            TextSwitch {
                text: qsTr("Im Hintergrund anhalten")
                description: qsTr("Pausiert, wenn die App verlassen oder das Gerät gesperrt wird. Aus: der Ton läuft weiter.")
                checked: appWindow.settings.pauseInBackground
                onCheckedChanged: appWindow.settings.pauseInBackground = checked
            }

            TextSwitch {
                text: qsTr("Nächstes Video automatisch")
                description: qsTr("Spielt in einem Ordner nach dem Ende die nächste Datei ab.")
                checked: appWindow.settings.autoNext
                onCheckedChanged: appWindow.settings.autoNext = checked
            }

            ComboBox {
                id: resumeBox
                readonly property var modes: ["ask", "resume", "start"]
                label: qsTr("Angefangene Videos")
                description: qsTr("Was beim erneuten Öffnen eines Videos geschieht, das nicht zu Ende geschaut wurde.")
                currentIndex: Math.max(0, modes.indexOf(appWindow.settings.resumeMode))
                menu: ContextMenu {
                    MenuItem { text: qsTr("Fragen") }
                    MenuItem { text: qsTr("Weiterschauen") }
                    MenuItem { text: qsTr("Von vorne") }
                }
                onCurrentIndexChanged: appWindow.settings.resumeMode = modes[currentIndex]
            }

            Slider {
                width: parent.width
                label: qsTr("Sprungweite beim Doppeltippen")
                minimumValue: 5
                maximumValue: 60
                stepSize: 5
                value: appWindow.settings.seekStep
                valueText: value + " s"
                onReleased: appWindow.settings.seekStep = value
            }

            SectionHeader { text: qsTr("Ansicht") }

            TextSwitch {
                text: qsTr("Videos als Liste")
                description: qsTr("Zeigt die Videos wie ein Dateimanager mit kleinen Vorschaubildern statt als Raster. Lässt sich auch im Menü der Videoseite umschalten.")
                checked: appWindow.settings.videoList
                onCheckedChanged: appWindow.settings.videoList = checked
            }

            TextSwitch {
                text: qsTr("Kamera-Aussparung freihalten")
                description: qsTr("Lässt neben der Kamera einen schwarzen Rand frei, links und rechts gleich breit, damit die Kamera nichts vom Bild verdeckt. Aus: das Bild nutzt den ganzen Bildschirm. Gilt sofort.")
                checked: appWindow.settings.keepNotchClear
                onCheckedChanged: appWindow.settings.keepNotchClear = checked
            }

            SectionHeader { text: qsTr("Leistung") }

            TextSwitch {
                text: qsTr("Hardware-Dekodierung")
                description: qsTr("Dekodiert H.264, HEVC und VP9 (8 Bit) mit dem Videochip des Geräts: schneller und sparsamer. Andere Formate und Fehler fallen auf Software zurück. Gilt ab dem nächsten Video.")
                checked: appWindow.settings.hwDecoding
                onCheckedChanged: appWindow.settings.hwDecoding = checked
            }

            TextSwitch {
                text: qsTr("Schnelles Dekodieren")
                description: qsTr("Spart beim Dekodieren in Software Rechenzeit, etwa bei AV1, 10-Bit-HEVC und hohen Auflösungen, auf Kosten der Bildqualität (Deblocking-Filter teilweise aus). Gilt ab dem nächsten Video.")
                checked: appWindow.settings.fastDecoding
                onCheckedChanged: appWindow.settings.fastDecoding = checked
            }

            SectionHeader { text: qsTr("Verlauf") }

            Button {
                anchors.horizontalCenter: parent.horizontalCenter
                text: qsTr("Verlauf löschen")
                enabled: appWindow.settings.recent !== "[]"
                onClicked: Remorse.popupAction(page, qsTr("Verlauf gelöscht"), function () {
                    appWindow.settings.recent = "[]"
                })
            }

            Label {
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * Theme.horizontalPageMargin
                topPadding: Theme.paddingLarge
                wrapMode: Text.Wrap
                font.pixelSize: Theme.fontSizeExtraSmall
                color: Theme.secondaryHighlightColor
                text: qsTr("Flimmer verwendet libmpv und eine eigene FFmpeg-Version mit allen Decodern.")
            }
        }

        VerticalScrollDecorator { }
    }
}

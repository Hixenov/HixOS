import QtQuick
import QtQuick.Layouts

import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PlasmaComponents
import org.kde.plasma.private.mpris as Mpris

import "words.js" as Words

Rectangle {
    id: tile

    readonly property var player: mpris.currentPlayer
    readonly property bool playing: (player?.playbackStatus ?? 0) === Mpris.PlaybackStatus.Playing

    radius: Kirigami.Units.gridUnit * 1.5
    color: "#1fffffff"
    border.width: 1
    border.color: "#26ffffff"

    Mpris.Mpris2Model {
        id: mpris
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Kirigami.Units.largeSpacing
        spacing: 0

        Kirigami.Icon {
            Layout.alignment: Qt.AlignHCenter
            Layout.preferredWidth: Kirigami.Units.iconSizes.smallMedium
            Layout.preferredHeight: Kirigami.Units.iconSizes.smallMedium
            source: "emblem-music-symbolic"
            isMask: true
            color: "white"
        }
        PlasmaComponents.Label {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            text: tile.player?.track || Words.say("Nothing is playing", "Ничего не играет")
            textFormat: Text.PlainText
            elide: Text.ElideRight
            maximumLineCount: 1
            color: "white"
            font: Kirigami.Theme.smallFont
        }
        RowLayout {
            Layout.alignment: Qt.AlignHCenter
            spacing: 0
            enabled: tile.player?.canControl ?? false
            PlasmaComponents.ToolButton {
                icon.name: "media-skip-backward-symbolic"
                Accessible.name: Words.say("Previous", "Назад")
                enabled: tile.player?.canGoPrevious ?? false
                onClicked: tile.player.Previous()
            }
            PlasmaComponents.ToolButton {
                icon.name: tile.playing ? "media-playback-pause-symbolic" : "media-playback-start-symbolic"
                Accessible.name: Words.say("Play or pause", "Играть или пауза")
                onClicked: tile.player.PlayPause()
            }
            PlasmaComponents.ToolButton {
                icon.name: "media-skip-forward-symbolic"
                Accessible.name: Words.say("Next", "Дальше")
                enabled: tile.player?.canGoNext ?? false
                onClicked: tile.player.Next()
            }
        }
    }
}

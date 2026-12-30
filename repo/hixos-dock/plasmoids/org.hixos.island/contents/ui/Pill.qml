// What stands in the panel. It grows when there is something to tell.
import QtQuick
import QtQuick.Layouts

import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PlasmaComponents

Item {
    id: pill

    required property var island

    readonly property string text: island.notice !== "" ? island.notice
        : island.running ? island.clock(island.secondsLeft)
        : island.playing ? (island.player?.track ?? "") : ""
    readonly property string icon: island.notice !== "" ? "notifications-symbolic"
        : island.running ? "chronometer-symbolic"
        : island.playing ? "emblem-music-symbolic" : ""
    property real wanted: Kirigami.Units.gridUnit
        * (text !== "" ? (island.running && island.notice === "" ? 6 : 12) : hover.hovered ? 7 : 5)

    Layout.minimumWidth: wanted
    Layout.preferredWidth: wanted
    Layout.maximumWidth: wanted

    Behavior on wanted {
        NumberAnimation {
            duration: Kirigami.Units.longDuration
            easing.type: Easing.OutCubic
        }
    }

    Rectangle {
        anchors.fill: parent
        anchors.topMargin: 3
        anchors.bottomMargin: 3
        radius: height / 2
        color: pill.island.black
        clip: true

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: Kirigami.Units.largeSpacing
            anchors.rightMargin: Kirigami.Units.largeSpacing
            spacing: Kirigami.Units.smallSpacing
            visible: pill.text !== ""

            Kirigami.Icon {
                Layout.preferredWidth: Kirigami.Units.iconSizes.small
                Layout.preferredHeight: Kirigami.Units.iconSizes.small
                source: pill.icon
                color: "white"
                isMask: true
            }
            PlasmaComponents.Label {
                Layout.fillWidth: true
                text: pill.text
                textFormat: Text.PlainText
                elide: Text.ElideRight
                maximumLineCount: 1
                color: "white"
                font: Kirigami.Theme.smallFont
            }
        }
    }

    HoverHandler {
        id: hover
        cursorShape: Qt.PointingHandCursor
    }
    TapHandler {
        onTapped: pill.island.expanded = !pill.island.expanded
    }
}

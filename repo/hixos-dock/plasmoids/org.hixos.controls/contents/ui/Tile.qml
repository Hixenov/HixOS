// One switch or button: round, or wide with a text
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T

import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PlasmaComponents

T.AbstractButton {
    id: tile

    property bool lit: false
    property bool wide: false
    property string subtitle: ""

    readonly property real unit: Kirigami.Units.gridUnit

    // The wide ones take the room that is left
    Layout.fillWidth: wide
    Layout.preferredWidth: unit * 3
    Layout.preferredHeight: unit * 3
    implicitWidth: unit * 3
    implicitHeight: unit * 3
    hoverEnabled: true
    focusPolicy: Qt.TabFocus
    opacity: enabled ? 1 : 0.4

    Accessible.name: text
    Keys.onReturnPressed: click()

    background: Rectangle {
        // A round one stays round when its cell is wider
        width: tile.wide ? tile.width : Math.min(tile.width, tile.height)
        height: tile.wide ? tile.height : width
        anchors.centerIn: parent
        radius: height / 2
        color: tile.lit && !tile.wide ? "#f2f2f5" : tile.down ? "#40ffffff" : tile.hovered ? "#2effffff" : "#1fffffff"
        border.width: tile.visualFocus ? 2 : 1
        border.color: tile.visualFocus ? "#7aa2f7" : "#26ffffff"
    }

    contentItem: Item {
        Kirigami.Icon {
            anchors.centerIn: parent
            visible: !tile.wide
            width: Kirigami.Units.iconSizes.smallMedium
            height: width
            source: tile.icon.name
            isMask: true
            color: tile.lit ? "#2f6fed" : "white"
        }
        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: tile.unit * 0.5
            anchors.rightMargin: tile.unit * 0.8
            spacing: tile.unit * 0.5
            visible: tile.wide

            Rectangle {
                Layout.preferredWidth: tile.unit * 2
                Layout.preferredHeight: tile.unit * 2
                radius: height / 2
                color: tile.lit ? "#f2f2f5" : "#26ffffff"
                Kirigami.Icon {
                    anchors.centerIn: parent
                    width: Kirigami.Units.iconSizes.small
                    height: width
                    source: tile.icon.name
                    isMask: true
                    color: tile.lit ? "#2f6fed" : "white"
                }
            }
            ColumnLayout {
                spacing: 0
                PlasmaComponents.Label {
                    Layout.fillWidth: true
                    text: tile.text
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    maximumLineCount: 1
                    color: "white"
                    font.bold: true
                }
                PlasmaComponents.Label {
                    Layout.fillWidth: true
                    visible: text !== ""
                    text: tile.subtitle
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    maximumLineCount: 1
                    color: "#b0ffffff"
                    font: Kirigami.Theme.smallFont
                }
            }
        }
    }

    PlasmaComponents.ToolTip {
        text: tile.wide ? "" : tile.text
    }
}

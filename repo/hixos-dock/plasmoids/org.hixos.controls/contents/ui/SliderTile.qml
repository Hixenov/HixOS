// A long capsule with a slider, its icon is a button
import QtQuick
import QtQuick.Layouts

import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PlasmaComponents

Rectangle {
    id: tile

    property alias icon: button.icon.name
    property alias label: button.text
    property alias from: slider.from
    property alias to: slider.to
    property real value: 0

    signal moved(real value)
    signal pressed()

    Layout.fillWidth: true
    implicitHeight: Kirigami.Units.gridUnit * 2.4
    radius: height / 2
    color: "#1fffffff"
    border.width: 1
    border.color: "#26ffffff"
    opacity: enabled ? 1 : 0.4

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: Kirigami.Units.largeSpacing
        anchors.rightMargin: Kirigami.Units.gridUnit

        PlasmaComponents.ToolButton {
            id: button
            display: PlasmaComponents.AbstractButton.IconOnly
            onClicked: tile.pressed()
            PlasmaComponents.ToolTip {
                text: parent.text
            }
        }
        PlasmaComponents.Slider {
            id: slider
            Layout.fillWidth: true
            Accessible.name: tile.label
            // For the arrow keys and the wheel, without it they move by 0.1 of 10000.
            // Up to 20 steps Plasma draws a mark for each.
            stepSize: (to - from) / 25
            onMoved: tile.moved(value)

            // Follows the real value, but not while a finger is on it
            Binding {
                target: slider
                property: "value"
                value: tile.value
                when: !slider.pressed
                restoreMode: Binding.RestoreNone
            }
        }
    }
}

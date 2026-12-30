// Our own widget, because the one of Plasma stays empty when a theme adds it:
// its window is drawn before it has its settings (Plasma 6.8.4).
import QtQuick
import QtQuick.Layouts

import org.kde.kirigami as Kirigami
import org.kde.ksysguard.sensors as Sensors
import org.kde.plasma.components as PlasmaComponents
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasmoid
import org.kde.quickcharts as Charts

PlasmoidItem {
    id: root

    Plasmoid.backgroundHints: PlasmaCore.Types.DefaultBackground | PlasmaCore.Types.ConfigurableBackground
    preferredRepresentation: fullRepresentation

    fullRepresentation: RowLayout {
        spacing: Kirigami.Units.smallSpacing

        Layout.minimumWidth: Kirigami.Units.gridUnit * 9
        Layout.minimumHeight: Kirigami.Units.gridUnit * 3
        Layout.preferredWidth: Kirigami.Units.gridUnit * 13
        Layout.preferredHeight: Kirigami.Units.gridUnit * 4

        Repeater {
            model: [
                { label: "CPU", sensor: "cpu/all/usage", ring: "#7aa2f7", always: true },
                { label: "RAM", sensor: "memory/physical/usedPercent", ring: "#9ece6a", always: true },
                // Not every graphics driver tells how busy the card is
                { label: "GPU", sensor: "gpu/all/usage", ring: "#bb9af7", always: false },
                { label: "DISK", sensor: "disk/all/usedPercent", ring: "#e0af68", always: true }
            ]

            ColumnLayout {
                id: meter

                required property var modelData
                readonly property bool known: Number.isFinite(sensor.value)

                visible: modelData.always || known
                spacing: 0

                Sensors.Sensor {
                    id: sensor
                    sensorId: meter.modelData.sensor
                    updateRateLimit: 2000
                }

                Charts.PieChart {
                    id: chart

                    Layout.fillWidth: true
                    Layout.fillHeight: true

                    range {
                        from: 0
                        to: 100
                        automatic: false
                    }
                    thickness: Math.round(Kirigami.Units.gridUnit / 4)
                    smoothEnds: true
                    // The chart draws this colour without its transparency
                    backgroundColor: Kirigami.ColorUtils.linearInterpolation(Kirigami.Theme.backgroundColor, Kirigami.Theme.textColor, 0.15)
                    valueSources: Charts.SingleValueSource {
                        value: meter.known ? sensor.value : 0
                    }
                    colorSource: Charts.SingleValueSource {
                        value: meter.modelData.ring
                    }

                    PlasmaComponents.Label {
                        anchors.centerIn: parent
                        text: meter.known ? Math.round(sensor.value) + "%" : "–"
                        font.pixelSize: Math.round(Math.min(chart.width, chart.height) * 0.26)
                    }
                }

                PlasmaComponents.Label {
                    Layout.alignment: Qt.AlignHCenter
                    text: meter.modelData.label
                    font: Kirigami.Theme.smallFont
                    opacity: 0.7
                }
            }
        }
    }
}

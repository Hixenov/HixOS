import QtQuick
import QtQuick.Layouts

import org.kde.plasma.private.brightnesscontrolplugin as Brightness

// One for each screen that can be dimmed
ColumnLayout {
    visible: control.isBrightnessAvailable

    Brightness.ScreenBrightnessControl {
        id: control
        isSilent: true
    }
    Repeater {
        model: control.displays
        SliderTile {
            required property string displayName
            required property int brightness
            required property int maxBrightness
            // Not "label", the capsule has one of its own
            required property var model

            icon: "brightness-high-symbolic"
            label: model.label
            from: 0
            to: maxBrightness
            value: brightness
            onMoved: value => control.setBrightness(displayName, Math.round(value))
            onPressed: control.setBrightness(displayName, maxBrightness)
        }
    }
}

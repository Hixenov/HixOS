import org.kde.plasma.private.batterymonitor as Power

import "words.js" as Words

Tile {
    text: Words.say("Keep the screen on", "Не выключать экран")
    icon.name: "view-visible-symbolic"
    lit: power.isManuallyInhibited

    onClicked: {
        if (lit) {
            power.uninhibit();
        } else {
            power.inhibit(text);
        }
    }

    Power.InhibitionControl {
        id: power
        isSilent: true
    }
}

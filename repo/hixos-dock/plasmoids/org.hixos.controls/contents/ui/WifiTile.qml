import QtQuick

import org.kde.kcmutils as KCMUtils
import org.kde.plasma.networkmanagement as PlasmaNM

import "words.js" as Words

// Wi-Fi with a switch. Without a Wi-Fi card: the state of the cable.
Tile {
    id: tile

    readonly property bool hasWifi: devices.wirelessDeviceAvailable
    readonly property bool canSwitch: hasWifi && connections.wirelessHwEnabled && !PlasmaNM.Configuration.airplaneModeEnabled
    // "Wired Ethernet: Connected to Home", one line for each connection
    readonly property string connection: (network.activeConnections ?? "").split("\n")[0].split(": ").pop()

    wide: true
    text: hasWifi ? "Wi-Fi" : Words.say("Network", "Сеть")
    subtitle: hasWifi && !lit ? Words.say("Off", "Выключен") : connection
    icon.name: hasWifi ? "network-wireless-symbolic" : "network-wired-activated-symbolic"
    lit: hasWifi ? canSwitch && connections.wirelessEnabled : devices.wiredDeviceAvailable && connection !== ""

    onClicked: {
        if (canSwitch) {
            handler.enableWireless(!connections.wirelessEnabled);
        } else {
            KCMUtils.KCMLauncher.openSystemSettings("kcm_networkmanagement");
        }
    }

    PlasmaNM.EnabledConnections {
        id: connections
    }
    PlasmaNM.AvailableDevices {
        id: devices
    }
    PlasmaNM.NetworkStatus {
        id: network
    }
    PlasmaNM.Handler {
        id: handler
    }
}

import org.kde.bluezqt as BluezQt

Tile {
    text: "Bluetooth"
    icon.name: "network-bluetooth-symbolic"
    enabled: BluezQt.Manager.bluetoothBlocked || BluezQt.Manager.adapters.length > 0
    lit: BluezQt.Manager.bluetoothOperational

    // The same two steps as in the widget of Plasma
    onClicked: {
        const enable = !lit;
        BluezQt.Manager.bluetoothBlocked = !enable;
        BluezQt.Manager.adapters.forEach(adapter => {
            adapter.powered = enable;
        });
    }
}

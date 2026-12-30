import QtQuick
import QtQuick.Layouts

import org.kde.kcmutils as KCMUtils
import org.kde.kirigami as Kirigami
import org.kde.plasma.plasma5support as P5Support

import "words.js" as Words

FocusScope {
    id: panel

    property bool opened: false
    signal done()

    readonly property real unit: Kirigami.Units.gridUnit

    function run(command) {
        starter.connectSource(command);
        done();
    }
    function settings(page) {
        KCMUtils.KCMLauncher.openSystemSettings(page);
        done();
    }

    Layout.minimumWidth: unit * 19
    Layout.preferredWidth: unit * 19
    Layout.maximumWidth: unit * 19
    Layout.minimumHeight: content.implicitHeight + Kirigami.Units.largeSpacing * 2
    Layout.preferredHeight: Layout.minimumHeight
    Layout.maximumHeight: Layout.minimumHeight

    onOpenedChanged: {
        if (opened) {
            quiet.forceActiveFocus();
        }
    }

    P5Support.DataSource {
        id: starter
        engine: "executable"
        onNewData: source => disconnectSource(source)
    }

    // Every part that talks to a service is a file of its own behind a Loader:
    // if one of them does not start, the others still work
    ColumnLayout {
        id: content

        anchors.fill: parent
        anchors.margins: Kirigami.Units.largeSpacing
        spacing: Kirigami.Units.largeSpacing

        RowLayout {
            spacing: Kirigami.Units.largeSpacing

            ColumnLayout {
                Layout.fillWidth: false
                Layout.preferredWidth: panel.unit * 9
                spacing: Kirigami.Units.largeSpacing
                Loader {
                    Layout.fillWidth: true
                    Layout.preferredHeight: panel.unit * 3
                    source: "WifiTile.qml"
                }
                RowLayout {
                    spacing: Kirigami.Units.largeSpacing
                    Tile {
                        Layout.fillWidth: true
                        text: "KDE Connect"
                        icon.name: "kdeconnect-symbolic"
                        onClicked: panel.settings("kcm_kdeconnect")
                    }
                    Loader {
                        Layout.fillWidth: true
                        Layout.preferredWidth: panel.unit * 3
                        Layout.preferredHeight: panel.unit * 3
                        source: "BluetoothTile.qml"
                    }
                }
            }
            Loader {
                Layout.fillWidth: true
                Layout.fillHeight: true
                source: "MediaTile.qml"
            }
        }

        RowLayout {
            spacing: Kirigami.Units.largeSpacing
            Loader {
                id: quiet
                focus: true
                Layout.fillWidth: true
                Layout.preferredHeight: panel.unit * 3
                source: "QuietTile.qml"
                onLoaded: item.focus = true
            }
            Loader {
                Layout.preferredWidth: panel.unit * 3
                Layout.preferredHeight: panel.unit * 3
                source: "AwakeTile.qml"
            }
            Tile {
                text: Words.say("Night light", "Ночная подсветка")
                icon.name: "weather-clear-night-symbolic"
                onClicked: panel.settings("kcm_nightlight")
            }
        }

        RowLayout {
            spacing: Kirigami.Units.largeSpacing
            Tile {
                wide: true
                text: Words.say("Look", "Вид")
                subtitle: "HixOS Dock"
                icon.name: "preferences-desktop-theme-global-symbolic"
                onClicked: panel.settings("kcm_lookandfeel")
            }
            Tile {
                text: Words.say("Screenshot", "Снимок экрана")
                icon.name: "camera-photo-symbolic"
                onClicked: panel.run("spectacle")
            }
            Tile {
                text: Words.say("Search", "Поиск")
                icon.name: "system-search-symbolic"
                onClicked: panel.run("krunner")
            }
        }

        Loader {
            Layout.fillWidth: true
            visible: item?.available ?? false
            source: "BrightnessSliders.qml"
        }
        Loader {
            Layout.fillWidth: true
            source: "VolumeSlider.qml"
        }

        RowLayout {
            spacing: Kirigami.Units.largeSpacing
            Tile {
                Layout.fillWidth: true
                text: Words.say("System settings", "Параметры системы")
                icon.name: "configure-symbolic"
                onClicked: panel.run("systemsettings")
            }
            Tile {
                Layout.fillWidth: true
                text: Words.say("System monitor", "Системный монитор")
                icon.name: "speedometer-symbolic"
                onClicked: panel.run("plasma-systemmonitor")
            }
            Tile {
                Layout.fillWidth: true
                text: Words.say("Lock", "Заблокировать")
                icon.name: "system-lock-screen-symbolic"
                onClicked: panel.run("loginctl lock-session")
            }
            Tile {
                Layout.fillWidth: true
                text: Words.say("Shut down or log out", "Выключить или выйти")
                icon.name: "system-shutdown-symbolic"
                onClicked: panel.run("busctl --user call org.kde.LogoutPrompt /LogoutPrompt org.kde.LogoutPrompt promptAll")
            }
        }
    }
}

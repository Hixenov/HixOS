// What opens under the island
import QtQuick
import QtQuick.Layouts

import org.kde.coreaddons as KCoreAddons
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PlasmaComponents
import org.kde.plasma.plasmoid

Item {
    id: board

    required property var island
    readonly property real unit: Kirigami.Units.gridUnit
    property int page: 0
    property date today: new Date()
    property var tasks: readTasks()

    function readTasks() {
        try {
            return JSON.parse(Plasmoid.configuration.tasks);
        } catch (error) {
            return [];
        }
    }
    function saveTasks(list) {
        tasks = list;
        Plasmoid.configuration.tasks = JSON.stringify(list);
    }
    function dayFromNow(days) {
        const day = new Date(today);
        day.setDate(day.getDate() + days);
        return day;
    }

    Layout.minimumWidth: unit * 46
    Layout.preferredWidth: unit * 46
    Layout.maximumWidth: unit * 46
    Layout.minimumHeight: unit * 11
    Layout.preferredHeight: unit * 11
    Layout.maximumHeight: unit * 11

    component Line: Rectangle {
        Layout.fillHeight: true
        Layout.preferredWidth: 1
        color: "#26ffffff"
    }
    component Small: PlasmaComponents.Label {
        font: Kirigami.Theme.smallFont
        color: "#a0ffffff"
        textFormat: Text.PlainText
        elide: Text.ElideRight
    }
    component Key: PlasmaComponents.ToolButton {
        display: PlasmaComponents.AbstractButton.IconOnly
        icon.width: Kirigami.Units.iconSizes.small
        icon.height: Kirigami.Units.iconSizes.small
        PlasmaComponents.ToolTip {
            text: parent.text
        }
    }

    Keys.onLeftPressed: page = 0
    Keys.onRightPressed: page = 1

    // The date may change while the window is closed
    Connections {
        target: board.island
        function onExpandedChanged() {
            board.today = new Date();
            tabs.forceActiveFocus();
        }
    }

    Rectangle {
        anchors.fill: parent
        anchors.margins: -Kirigami.Units.smallSpacing
        radius: Kirigami.Units.cornerRadius * 2
        color: board.island.black
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Kirigami.Units.largeSpacing
        spacing: Kirigami.Units.largeSpacing

        RowLayout {
            id: tabs
            focus: true
            spacing: Kirigami.Units.smallSpacing
            Repeater {
                model: [
                    { text: board.island.say("Dashboard", "Обзор"), icon: "view-grid-symbolic" },
                    { text: board.island.say("Performance", "Нагрузка"), icon: "speedometer-symbolic" }
                ]
                PlasmaComponents.ToolButton {
                    required property var modelData
                    required property int index
                    text: modelData.text
                    icon.name: modelData.icon
                    down: board.page === index
                    focusPolicy: Qt.NoFocus
                    onClicked: board.page = index
                }
            }
        }

        StackLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            currentIndex: board.page

            RowLayout {
                spacing: Kirigami.Units.largeSpacing

                // Player
                RowLayout {
                    Layout.preferredWidth: board.unit * 11
                    Layout.maximumWidth: board.unit * 11
                    spacing: Kirigami.Units.largeSpacing

                    Rectangle {
                        Layout.preferredWidth: board.unit * 3.5
                        Layout.preferredHeight: board.unit * 3.5
                        radius: Kirigami.Units.cornerRadius
                        color: "#26263a"

                        Kirigami.Icon {
                            anchors.centerIn: parent
                            width: Kirigami.Units.iconSizes.medium
                            height: width
                            source: "emblem-music-symbolic"
                            color: "white"
                            isMask: true
                            visible: cover.status !== Image.Ready
                        }
                        Image {
                            id: cover
                            anchors.fill: parent
                            source: board.island.player?.artUrl ?? ""
                            sourceSize.width: 256
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                        }
                    }
                    ColumnLayout {
                        spacing: 0
                        PlasmaComponents.Label {
                            Layout.fillWidth: true
                            text: board.island.player?.track || board.island.say("Nothing is playing", "Ничего не играет")
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                            font.bold: true
                        }
                        Small {
                            Layout.fillWidth: true
                            text: board.island.player?.artist ?? ""
                            visible: text !== ""
                        }
                        RowLayout {
                            spacing: 0
                            enabled: board.island.player?.canControl ?? false
                            Key {
                                text: board.island.say("Previous", "Назад")
                                icon.name: "media-skip-backward-symbolic"
                                enabled: board.island.player?.canGoPrevious ?? false
                                onClicked: board.island.player.Previous()
                            }
                            Key {
                                text: board.island.playing ? board.island.say("Pause", "Пауза") : board.island.say("Play", "Играть")
                                icon.name: board.island.playing ? "media-playback-pause-symbolic" : "media-playback-start-symbolic"
                                onClicked: board.island.player.PlayPause()
                            }
                            Key {
                                text: board.island.say("Next", "Дальше")
                                icon.name: "media-skip-forward-symbolic"
                                enabled: board.island.player?.canGoNext ?? false
                                onClicked: board.island.player.Next()
                            }
                        }
                    }
                }
                Line {}

                // Calendar
                RowLayout {
                    Layout.preferredWidth: board.unit * 7.5
                    Layout.maximumWidth: board.unit * 7.5
                    PlasmaComponents.Label {
                        text: Qt.locale().standaloneMonthName(board.today.getMonth(), Locale.ShortFormat)
                        font.bold: true
                        font.pointSize: Kirigami.Theme.defaultFont.pointSize * 1.3
                    }
                    Repeater {
                        model: [-1, 0, 1]
                        ColumnLayout {
                            id: day
                            required property int modelData
                            readonly property date when: board.dayFromNow(modelData)
                            readonly property color tint: modelData === 0 ? "#7aa2f7" : "#ffffff"
                            spacing: 0
                            Small {
                                Layout.alignment: Qt.AlignHCenter
                                text: Qt.locale().standaloneDayName(day.when.getDay(), Locale.ShortFormat).toUpperCase()
                                color: day.tint
                            }
                            PlasmaComponents.Label {
                                Layout.alignment: Qt.AlignHCenter
                                text: day.when.getDate()
                                color: day.tint
                                font.bold: day.modelData === 0
                            }
                        }
                    }
                }
                Line {}

                // Tasks
                ColumnLayout {
                    Layout.preferredWidth: board.unit * 7.5
                    Layout.maximumWidth: board.unit * 7.5
                    spacing: Kirigami.Units.smallSpacing
                    PlasmaComponents.TextField {
                        Layout.fillWidth: true
                        placeholderText: board.island.say("New task", "Новая задача")
                        onAccepted: {
                            if (text.trim() !== "") {
                                board.saveTasks(board.tasks.concat([text.trim()]));
                                clear();
                            }
                        }
                    }
                    ListView {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        model: board.tasks
                        delegate: PlasmaComponents.CheckBox {
                            required property int index
                            required property string modelData
                            width: ListView.view.width
                            text: modelData
                            // Done means gone
                            onToggled: board.saveTasks(board.tasks.filter((task, i) => i !== index))
                        }
                        Small {
                            anchors.top: parent.top
                            visible: board.tasks.length === 0
                            text: board.island.say("Nothing to do", "Дел нет")
                        }
                    }
                }
                Line {}

                // Focus timer
                ColumnLayout {
                    Layout.preferredWidth: board.unit * 6
                    Layout.maximumWidth: board.unit * 6
                    spacing: 0
                    Small {
                        Layout.alignment: Qt.AlignHCenter
                        text: (board.island.resting ? board.island.say("Break", "Отдых") : board.island.say("Focus", "Фокус"))
                            + " (" + board.island.round + "/4)"
                    }
                    PlasmaComponents.Label {
                        Layout.alignment: Qt.AlignHCenter
                        text: board.island.clock(board.island.secondsLeft)
                        font.bold: true
                        font.pointSize: Kirigami.Theme.defaultFont.pointSize * 1.8
                    }
                    RowLayout {
                        Layout.alignment: Qt.AlignHCenter
                        spacing: 0
                        Key {
                            text: board.island.say("Start over", "Сначала")
                            icon.name: "view-refresh-symbolic"
                            onClicked: board.island.resetTimer()
                        }
                        Key {
                            text: board.island.running ? board.island.say("Pause", "Пауза") : board.island.say("Start", "Старт")
                            icon.name: board.island.running ? "media-playback-pause-symbolic" : "media-playback-start-symbolic"
                            onClicked: board.island.toggleTimer()
                        }
                        Key {
                            text: board.island.say("Skip", "Пропустить")
                            icon.name: "media-skip-forward-symbolic"
                            onClicked: board.island.nextRound()
                        }
                    }
                }
                Line {}

                // Notes
                PlasmaComponents.ScrollView {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    PlasmaComponents.TextArea {
                        id: notes
                        text: Plasmoid.configuration.notes
                        placeholderText: board.island.say("Notes", "Заметки")
                        wrapMode: TextEdit.Wrap
                        onTextChanged: saveNotes.restart()
                        Timer {
                            id: saveNotes
                            interval: 800
                            onTriggered: Plasmoid.configuration.notes = notes.text
                        }
                    }
                }
                Line {}

                // Who is at the computer
                Kirigami.ShadowedImage {
                    Layout.preferredWidth: board.unit * 3.5
                    Layout.preferredHeight: board.unit * 3.5
                    radius: width / 2
                    color: "#26263a"
                    source: user.faceIconUrl
                    fillMode: Image.PreserveAspectCrop

                    Kirigami.Icon {
                        anchors.fill: parent
                        anchors.margins: Kirigami.Units.largeSpacing
                        source: "hixos-menu"
                        visible: user.faceIconUrl.toString() === ""
                    }
                    KCoreAddons.KUser {
                        id: user
                    }
                }
            }

            Meters {
                spacing: board.unit
            }
        }
    }
}

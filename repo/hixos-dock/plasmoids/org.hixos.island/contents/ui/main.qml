import QtQuick
import QtQml

import org.kde.notification as KNotification
import org.kde.notificationmanager as NotificationManager
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasmoid
import org.kde.plasma.private.mpris as Mpris

PlasmoidItem {
    id: root

    readonly property color black: "#0b0b0d"

    readonly property var player: mpris.currentPlayer
    readonly property bool playing: (player?.playbackStatus ?? 0) === Mpris.PlaybackStatus.Playing

    // The last notification, for a few seconds
    property string notice: ""

    // Focus timer: four rounds of 25 minutes with short breaks
    readonly property int focusSeconds: 25 * 60
    readonly property int breakSeconds: 5 * 60
    property bool running: false
    property bool resting: false
    property int round: 1
    property int secondsLeft: focusSeconds
    property double endsAt: 0

    function say(english, russian) {
        return Qt.locale().name.startsWith("ru") ? russian : english;
    }
    function clock(seconds) {
        return Math.floor(seconds / 60) + ":" + String(seconds % 60).padStart(2, "0");
    }
    function toggleTimer() {
        endsAt = Date.now() + secondsLeft * 1000;
        running = !running;
    }
    function resetTimer() {
        running = false;
        resting = false;
        round = 1;
        secondsLeft = focusSeconds;
    }
    function nextRound() {
        if (resting) {
            round = round % 4 + 1;
        }
        resting = !resting;
        secondsLeft = resting ? breakSeconds : focusSeconds;
        endsAt = Date.now() + secondsLeft * 1000;
    }

    preferredRepresentation: compactRepresentation
    compactRepresentation: Pill {
        island: root
    }
    fullRepresentation: Dashboard {
        island: root
    }
    toolTipMainText: ""
    toolTipSubText: ""

    // A see-through bar. Plasma has no switch for it, but a panel follows this
    // property of itself.
    Binding {
        target: Plasmoid.containment
        property: "backgroundHints"
        value: PlasmaCore.Types.NoBackground
        when: Plasmoid.location === PlasmaCore.Types.TopEdge
    }

    Mpris.Mpris2Model {
        id: mpris
    }

    Instantiator {
        model: NotificationManager.Notifications {
            showExpired: true
            showDismissed: true
            showJobs: false
            groupMode: NotificationManager.Notifications.GroupDisabled
        }
        delegate: QtObject {
            required property var model
            Component.onCompleted: {
                // Not the ones from before the start
                if (Date.now() - model.created.getTime() < 5000) {
                    root.notice = model.summary || model.applicationName || "";
                    noticeTimer.restart();
                }
            }
        }
    }
    Timer {
        id: noticeTimer
        interval: 6000
        onTriggered: root.notice = ""
    }

    Timer {
        interval: 500
        repeat: true
        running: root.running
        onTriggered: {
            // By the clock, so it is right after sleep too
            root.secondsLeft = Math.max(0, Math.round((root.endsAt - Date.now()) / 1000));
            if (root.secondsLeft === 0) {
                root.nextRound();
                timerDone.title = root.resting ? root.say("Time for a break", "Пора отдохнуть") : root.say("Back to work", "Пора за дело");
                timerDone.sendEvent();
            }
        }
    }
    KNotification.Notification {
        id: timerDone
        componentName: "plasma_workspace"
        eventId: "notification"
        iconName: "hixos-menu"
    }
}

import org.kde.notificationmanager as NotificationManager

import "words.js" as Words

Tile {
    wide: true
    text: Words.say("Do not disturb", "Не беспокоить")
    subtitle: lit ? Words.say("On", "Включено") : Words.say("Off", "Выключено")
    icon.name: "notifications-disabled-symbolic"
    lit: NotificationManager.Server.inhibited

    onClicked: {
        if (lit) {
            settings.notificationsInhibitedUntil = undefined;
            settings.revokeApplicationInhibitions();
        } else {
            // Plasma writes "until turned off" as one year too
            const until = new Date();
            until.setFullYear(until.getFullYear() + 1);
            settings.notificationsInhibitedUntil = until;
        }
        settings.save();
    }

    NotificationManager.Settings {
        id: settings
    }
}

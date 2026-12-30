import QtQuick

import org.kde.plasma.plasmoid

import "words.js" as Words

PlasmoidItem {
    id: root

    Plasmoid.icon: "adjustlevels-symbolic"
    toolTipMainText: Words.say("Controls", "Управление")
    toolTipSubText: ""

    fullRepresentation: Panel {
        opened: root.expanded
        onDone: root.expanded = false
    }
}

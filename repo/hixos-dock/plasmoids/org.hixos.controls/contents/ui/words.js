.pragma library

function say(english, russian) {
    return Qt.locale().name.startsWith("ru") ? russian : english;
}

import org.kde.plasma.private.volume

import "words.js" as Words

SliderTile {
    readonly property var sink: PreferredDevice.sink

    enabled: sink !== null
    icon: sink?.muted ?? true ? "audio-volume-muted-symbolic" : "audio-volume-high-symbolic"
    label: Words.say("Mute", "Без звука")
    from: 0
    to: PulseAudio.NormalVolume
    value: sink?.volume ?? 0
    onMoved: value => {
        sink.muted = false;
        sink.volume = Math.round(value);
    }
    onPressed: sink.muted = !sink.muted
}

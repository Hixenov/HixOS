# shellcheck shell=bash
# The variables are shared with the scripts that source this file:
# shellcheck disable=SC2034,SC2154,SC2153
# Shared code of the VM tests, sourced by test-vm.sh and test-install.sh.
# Sets: code, vars, secure_code, accel, limit, tmp, agent_devices, user_prefix.
# Uses: smoke_dir (screenshots), report (check results), qemu_pid.

die() { echo "${0##*/}: $*" >&2; exit 1; }

# Arch paths first, then Debian/Ubuntu
code=''
vars=''
for pair in \
    /usr/share/edk2/x64/OVMF_CODE.4m.fd:/usr/share/edk2/x64/OVMF_VARS.4m.fd \
    /usr/share/OVMF/OVMF_CODE_4M.fd:/usr/share/OVMF/OVMF_VARS_4M.fd; do
    if [[ -f "${pair%%:*}" && -f "${pair#*:}" ]]; then
        code=${pair%%:*} vars=${pair#*:}
        break
    fi
done
[[ -n "$code" ]] || die "OVMF not found, install edk2-ovmf"
# The build with Secure Boot support, Arch only
secure_code=${code/CODE/CODE.secboot}

if [[ -r /dev/kvm && -w /dev/kvm ]]; then
    accel=(-accel kvm -cpu host)
    limit=${SMOKE_TIMEOUT:-600}
else
    echo "${0##*/}: no access to /dev/kvm, using slow TCG emulation" >&2
    accel=(-accel "tcg,thread=multi" -cpu max)
    limit=${SMOKE_TIMEOUT:-2400}
fi

tmp=$(mktemp -d)
qemu_pid=
cleanup() {
    [[ -z "$qemu_pid" ]] || kill "$qemu_pid" 2>/dev/null || true
    rm -rf -- "$tmp"
}
trap cleanup EXIT
cp -- "$vars" "$tmp/vars.fd"

# Extra QEMU options for every automated test
agent_devices=(-display none -monitor "unix:$tmp/monitor,server=on,wait=off"
    -chardev "socket,id=agent,path=$tmp/agent,server=on,wait=off" -device virtio-serial
    -device "virtserialport,chardev=agent,name=org.qemu.guest_agent.0")

verify() { # name, expected, actual
    if [[ "$3" == "$2" ]]; then echo "ok: $1 = $3"; else echo "FAIL: $1: expected '$2', got '$3'"; fi | tee -a "$report"
}

monitor() { socat - "UNIX-CONNECT:$tmp/monitor" >/dev/null; }
screenshot() {
    # Keep the monitor connected while QEMU writes the file
    { echo "screendump $smoke_dir/$1.png -f png"; sleep 2; } | monitor
    [[ -s "$smoke_dir/$1.png" ]] || echo "${0##*/}: no screenshot: $1" >&2
}
give_up() {
    screenshot failed
    die "$* (after $SECONDS s)"
}
keys() { # QEMU key names, one at a time
    local key
    for key in "$@"; do echo "sendkey $key 30"; sleep 0.15; done | monitor
}
click() { # x, y on the 1280x800 screen, needs the QMP socket and usb-tablet
    local press='{"type":"btn","data":{"button":"left","down":%s}}'
    local move='{"type":"abs","data":{"axis":"x","value":%d}},{"type":"abs","data":{"axis":"y","value":%d}}'
    local event='{"execute":"input-send-event","arguments":{"events":[%s]}}\n'
    {
        echo '{"execute":"qmp_capabilities"}'
        # shellcheck disable=SC2059
        printf "$event" "$(printf "$move" $(( $1 * 32767 / 1280 )) $(( $2 * 32767 / 800 )))"
        sleep 0.3
        # shellcheck disable=SC2059
        printf "$event" "$(printf "$press" true)"
        sleep 0.1
        # shellcheck disable=SC2059
        printf "$event" "$(printf "$press" false)"
        sleep 0.3
    } | socat - "UNIX-CONNECT:$tmp/qmp" >/dev/null
    sleep 1
}
type_text() { # lower-case Latin letters, spaces and dashes
    local i char names=()
    for (( i = 0; i < ${#1}; i++ )); do
        char=${1:i:1}
        case "$char" in ' ') char=spc ;; -) char=minus ;; esac
        names+=("$char")
    done
    keys "${names[@]}"
}

# Open a web app from its menu entry and check what KWin says about its window.
# $1 runs a command in the session of the user, inside the guest.
check_web_app() { # prefix, site, screenshot name
    local unit=test-web-${2%%.*} id info
    guest "$1 systemd-run --user --quiet --collect --unit=$unit \$(sed -n 's/^Exec=//p' /usr/share/applications/chrome-${2}__-Default.desktop)" || true
    sleep 25
    screenshot "$3"
    id=$(guest "$1 busctl --user --json=short call org.kde.KWin /WindowsRunner org.kde.krunner1 Match s '${2%%.*}'" |
        jq -r '.data[0][0][0] // empty') || true
    info=$(guest "$1 busctl --user --json=short call org.kde.KWin /KWin org.kde.KWin getWindowInfo s '${id#*_}'") || true
    echo "$info" >"$smoke_dir/$3.json"
    # The icon in the panel follows from this name
    verify "$2 has a window of its own" "chrome-${2}__-Default" "$(jq -r '.data[0].desktopFile.data' <<<"$info")"
    # Until the page answers, the title is the address, like chatgpt.com_/
    verify "$2 shows its page" yes "$(jq -r '.data[0].caption.data | if . == null or endswith("_/") then "no" else "yes" end' <<<"$info")"
    guest "$1 systemctl --user stop $unit" || true
}

# HixLamp with a stand-in for Claude Code: does the Caps Lock light really blink?
# $1 runs a command in the session of the user, inside the guest.
lamp() { # what the light does for three seconds: 0 off, 01 blinks
    # shellcheck disable=SC2016
    guest 'for i in $(seq 60); do cat /sys/class/leds/*::capslock/brightness; sleep 0.05; done | sort -u | tr -d "\n"' || true
}
lamp_caps() { # prefix; Caps Lock as KWin tells it to HixLamp
    local status locks
    status=$(guest "$1 systemd-run --user --quiet --collect --pipe --wait /usr/bin/hixlamp --status") || true
    echo "hixlamp: $status" >&2
    locks=$(sed -n 's/.*locks: Some(\([0-9]*\)).*/\1/p' <<<"$status")
    if [[ -z "$locks" ]]; then echo unknown; elif (( locks & 4 )); then echo on; else echo off; fi
}
check_hixlamp() { # prefix
    guest "cat >/home/hixos/ask <<'END'
event() { printf '{\"session_id\":\"%s\",\"hook_event_name\":\"%s\"}' \"\$1\" \"\$2\" | hixlamp --hook; }
event \"\$1\" \"\$2\"
if [ -n \"\$3\" ]; then sleep \"\$3\"; event \"\$1\" \"\$2\"; fi
exec sleep 300
END
chown hixos:hixos /home/hixos/ask"
    guest "$1 systemd-run --user --quiet --collect --unit=test-hixlamp /usr/bin/hixlamp" || true
    sleep 5
    verify 'HixLamp knows that Caps Lock is off' off "$(lamp_caps "$1")"
    keys caps_lock
    sleep 1
    verify 'HixLamp sees Caps Lock go on' on "$(lamp_caps "$1")"
    keys caps_lock

    guest "$1 systemd-run --user --quiet --collect --unit=test-working bash /home/hixos/ask one UserPromptSubmit" || true
    sleep 2
    verify 'the light is quiet while Claude works' 0 "$(lamp)"
    guest "$1 systemd-run --user --quiet --collect --unit=test-done bash /home/hixos/ask two Stop" || true
    sleep 2
    verify 'the light blinks when Claude is done' 01 "$(lamp)"
    screenshot 10-hixlamp
    keys ctrl-alt-l
    sleep 2
    verify 'Ctrl+Alt+L stops the light' 0 "$(lamp)"

    # A question in the terminal in front needs no light, one behind Kate does
    keys meta_l-ret
    sleep 8
    type_text 'bash ask three '
    keys shift-p
    type_text 'ermission'
    keys shift-r
    type_text 'equest 20'
    keys ret
    sleep 3
    verify 'no light for the window in front' 0 "$(lamp)"
    guest "$1 systemd-run --user --quiet --collect --unit=test-kate kate --startanon" || true
    sleep 20
    screenshot 11-hixlamp-behind
    verify 'the light blinks for a window behind' 01 "$(lamp)"
    guest "$1 systemctl --user stop test-kate" || true
    # The terminal is in front again, but the last key was over 30 seconds ago
    sleep 6
    screenshot 12-hixlamp-front
    verify 'the light goes on while nobody is there' 01 "$(lamp)"
    keys shift
    sleep 1
    verify 'coming back to the window stops the light' 0 "$(lamp)"

    guest "$1 systemd-run --user --quiet --collect --unit=test-again bash /home/hixos/ask four Stop" || true
    sleep 2
    guest "$1 systemctl --user stop test-hixlamp" || true
    sleep 1
    verify 'the light is off after HixLamp ends' 0 "$(lamp)"
    guest "$1 journalctl --user -u test-hixlamp --no-pager | tail -n 20" || true
}

# The second look: does it switch on, does the video stop behind a fullscreen
# window, and does the way back work?
# $1 runs a command in the session of the user, inside the guest.
shell_says() { # prefix, JavaScript without single quotes
    guest "$1 busctl --user --json=short call org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell evaluateScript s '$2'" |
        jq -r '.data[0]' || true
}
shell_cpu() { # processor time of the Plasma shell in ten seconds, in ticks of 10 ms
    # shellcheck disable=SC2016
    guest 'cpu() { awk "{print \$14 + \$15}" "/proc/$(pgrep -ox plasmashell)/stat"; }; a=$(cpu); sleep 10; echo $(( $(cpu) - a ))' || echo 0
}
video_open() {
    # shellcheck disable=SC2016
    guest 'ls -l "/proc/$(pgrep -ox plasmashell)/fd" | grep wallpaper.mp4 >/dev/null && echo yes || echo no' || true
}
switch_look() { # prefix, theme; the tool needs the display, so the user manager starts it
    guest "$1 systemd-run --user --quiet --collect --pipe --wait /usr/bin/plasma-apply-lookandfeel --apply $2 --resetLayout" >&2 || true
}
island_says() { # prefix, name of the setting
    shell_says "$1" "var w = panels().map(function(p) { return p.widgets(\"org.hixos.island\"); }).filter(function(l) { return l.length; })[0][0]; w.currentConfigGroup = [\"General\"]; print(w.readConfig(\"$2\"))"
}
brightness() { # prefix; of the first screen
    # shellcheck disable=SC2016
    guest "$1"' sh -c '"'"'s=org.kde.ScreenBrightness; o=/org/kde/ScreenBrightness
        d=$(busctl --user --json=short get-property $s $o $s DisplaysDBusNames | jq -r ".data[0]")
        busctl --user --json=short get-property $s $o/$d $s.Display Brightness | jq .data'"'" || echo 0
}
check_controls() { # prefix; the window opens with "Do not disturb" chosen
    local inhibit='org.freedesktop.PowerManagement.Inhibit /org/freedesktop/PowerManagement/Inhibit org.freedesktop.PowerManagement.Inhibit'
    local notices='org.freedesktop.Notifications /org/freedesktop/Notifications org.freedesktop.Notifications'
    keys meta_l-shift-h
    sleep 4
    screenshot 14-controls
    keys spc
    sleep 1
    verify 'controls: do not disturb goes on' 'b true' "$(guest "$1 busctl --user get-property $notices Inhibited" || true)"
    keys tab spc
    # Plasma waits five seconds before it takes such a wish seriously
    sleep 8
    verify 'controls: the screen stays on' 'b true' "$(guest "$1 busctl --user call $inhibit HasInhibit" || true)"
    # Night light, look, screenshot, search, the button of the brightness, its slider
    local full lower
    full=$(brightness "$1")
    keys tab tab tab tab tab tab left
    sleep 2
    lower=$(brightness "$1")
    echo "controls: brightness $full, after one step $lower" >&2
    verify 'controls: the slider makes the screen darker' yes "$( (( lower > 0 && lower < full )) && echo yes || echo no)"
    keys right
    # The button of the volume
    keys tab spc
    sleep 1
    verify 'controls: the sound is off' yes "$(guest "$1 wpctl get-volume @DEFAULT_AUDIO_SINK@" | grep MUTED >/dev/null && echo yes || echo no)"
    screenshot 14-controls-on
    keys spc
    sleep 1
    verify 'controls: the sound is back' no "$(guest "$1 wpctl get-volume @DEFAULT_AUDIO_SINK@" | grep MUTED >/dev/null && echo yes || echo no)"
    # Leave everything as it was
    keys esc
    sleep 1
    keys meta_l-shift-h
    sleep 2
    keys spc tab spc esc
    sleep 1
    verify 'controls: do not disturb goes off' 'b false' "$(guest "$1 busctl --user get-property $notices Inhibited" || true)"
    verify 'controls: the screen may go off again' 'b false' "$(guest "$1 busctl --user call $inhibit HasInhibit" || true)"
}
check_dock() { # prefix
    local playing paused panels='print(panels().map(function(p) { return p.location; }).sort().join(" "))'
    local widgets='.widgets().map(function(w) { return w.type.replace("org.kde.plasma.", ""); }).join(" ")'
    # A stand-in for a music player, python-dbus is there for firewalld
    guest "base64 -d >/home/hixos/player.py <<<$(base64 -w 0 "${BASH_SOURCE[0]%/*}/tests/fake-player.py")" || true
    guest 'pkill -x ghostty; pkill -x kate' || true
    switch_look "$1" org.hixos.dock
    sleep 40
    screenshot 13-dock
    verify 'dock: panels' 'bottom top' "$(shell_says "$1" "$panels")"
    verify 'dock: bar on top' 'kickoff panelspacer org.hixos.island panelspacer systemtray org.hixos.controls digitalclock' \
        "$(shell_says "$1" "print(panels().filter(function(p) { return p.location == \"top\"; })[0]$widgets)")"
    verify 'dock: programs' 'icontasks trash' \
        "$(shell_says "$1" "print(panels().filter(function(p) { return p.location == \"bottom\"; })[0]$widgets)")"
    verify 'dock: widgets' 'digitalclock org.hixos.monitor' \
        "$(shell_says "$1" "print(desktops()[0]$widgets)")"
    verify 'dock: wallpaper' luisbocanegra.smart.video.wallpaper.reborn \
        "$(shell_says "$1" 'print(desktops()[0].wallpaperPlugin)')"
    guest "$1 gdbus call --session --dest org.freedesktop.Notifications --object-path /org/freedesktop/Notifications \
        --method org.freedesktop.Notifications.Notify Test 0 '' 'Привет от HixOS' '' '[]' '{}' 9000" >/dev/null || true
    sleep 2
    screenshot 13-island-notice
    sleep 10
    guest "$1 systemd-run --user --quiet --collect --unit=test-player python3 /home/hixos/player.py" || true
    sleep 4
    screenshot 13-island-music
    keys meta_l-h
    sleep 3
    screenshot 13-island-open
    keys right
    sleep 4
    screenshot 13-island-performance
    keys left
    sleep 1
    click 343 172 # pause
    verify 'island: the pause button reaches the player' Paused "$(guest 'cat /home/hixos/player-status' || true)"
    click 805 179 # start the timer
    click 667 98
    type_text 'buy milk'
    keys ret
    click 920 150
    type_text 'note'
    sleep 2
    screenshot 13-island-used
    verify 'island: a task is kept' '["buy milk"]' "$(island_says "$1" tasks)"
    verify 'island: a note is kept' note "$(island_says "$1" notes)"
    keys esc
    sleep 2
    screenshot 13-island-timer
    guest "$1 systemctl --user stop test-player" || true
    check_controls "$1"
    guest 'journalctl -b _UID=1000 --no-pager | grep org.hixos | head -n 20' >&2 || true
    verify 'dock: errors of our widgets' 0 \
        "$(guest 'journalctl -b _UID=1000 --no-pager | grep -cE "org.hixos.(monitor|island|controls)/"' || true)"
    verify 'dock: the video is open' yes "$(video_open)"
    playing=$(shell_cpu)
    guest "$1 systemd-run --user --quiet --collect --unit=test-full konsole --fullscreen" || true
    sleep 12
    screenshot 14-dock-fullscreen
    paused=$(shell_cpu)
    echo "dock: processor time with the video $playing, behind a window $paused" >&2
    verify 'dock: a fullscreen window stops the video' yes "$( (( playing > 20 && paused * 3 < playing )) && echo yes || echo no)"
    guest "$1 systemctl --user stop test-full" || true

    switch_look "$1" org.hixos.desktop
    sleep 20
    screenshot 15-dock-off
    verify 'first look again: panels' bottom "$(shell_says "$1" "$panels")"
    verify 'first look again: wallpaper' org.kde.image "$(shell_says "$1" 'print(desktops()[0].wallpaperPlugin)')"
    verify 'first look again: the video is closed' no "$(video_open)"
    verify 'Plasma never crashed' 0 "$(guest "$1 systemctl --user show -P NRestarts plasma-plasmashell.service" || true)"
    guest 'journalctl -b _UID=1000 _COMM=plasmashell --no-pager | tail -n 80' >"$smoke_dir/plasmashell.log" 2>&1 || true
}

# --- QEMU guest agent: one JSON object per line over a socket ---
agent_request() { # json, seconds to wait
    local line
    printf '%s\n' "$1" >&"$agent_out" || return 1
    IFS= read -r -t "$2" line <&"$agent_in" || return 1
    printf '%s\n' "$line"
}
agent_connect() {
    local id=1 line until=$((SECONDS + limit))
    if [[ -n "${agent_in:-}" ]]; then
        # A previous VM or a reboot: close the old connection before the new one
        exec {agent_in}<&- {agent_out}>&-
        kill "$agent_pid" 2>/dev/null || true
        wait "$agent_pid" 2>/dev/null || true
    fi
    coproc AGENT { exec socat - "UNIX-CONNECT:$tmp/agent"; }
    # Bash closes coproc descriptors in pipelines, plain copies stay open
    exec {agent_in}<&"${AGENT[0]}" {agent_out}>&"${AGENT[1]}"
    agent_pid=$AGENT_PID
    until (( SECONDS >= until )); do
        kill -0 "$qemu_pid" 2>/dev/null || die "QEMU exited early"
        id=$((id + 1))
        # Old replies may still be queued, so read until the matching one
        printf '{"execute":"guest-sync","arguments":{"id":%d}}\n' "$id" >&"$agent_out"
        while IFS= read -r -t 2 line <&"$agent_in"; do
            if [[ "$(jq -r '.return? // empty' <<<"$line" 2>/dev/null)" == "$id" ]]; then return 0; fi
        done
    done
    return 1
}
# Run a shell script in the guest as root, print its output, return its status
guest() {
    local request pid status until=$((SECONDS + 1200))
    request=$(jq -nc --arg script "$1" '{execute: "guest-exec", arguments:
        {path: "/bin/bash", arg: ["-c", $script], "capture-output": true}}')
    pid=$(agent_request "$request" 10 | jq -e '.return.pid') || return 125
    while :; do
        status=$(agent_request "{\"execute\":\"guest-exec-status\",\"arguments\":{\"pid\":$pid}}" 10) || return 125
        [[ "$(jq -r '.return.exited' <<<"$status")" == true ]] && break
        if (( SECONDS >= until )); then echo "guest: no end after 1200 s: $1" >&2; return 124; fi
        sleep 0.5
    done
    jq -r '.return["out-data"] // empty' <<<"$status" | base64 -d
    jq -r '.return["err-data"] // empty' <<<"$status" | base64 -d >&2
    return "$(jq -r '.return.exitcode // 1' <<<"$status")"
}

# Commands of the live user's session, for use inside guest scripts
# shellcheck disable=SC2034
user_prefix='runuser -u hixos -- env XDG_RUNTIME_DIR=/run/user/1000 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus'

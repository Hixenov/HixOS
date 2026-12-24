#!/usr/bin/env bash
# Runs inside the test VM as root, sent there by test-vm.sh. Prints one
# "key=value" line per fact, then "ok" or "FAIL" lines for the checks.
set -uo pipefail
export LC_ALL=C.UTF-8

as_user() {
    runuser -u hixos -- env XDG_RUNTIME_DIR=/run/user/1000 \
        DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus "$@"
}
check() { # name, expected, actual
    if [[ "$3" == "$2" ]]; then echo "ok: $1 = $3"; else echo "FAIL: $1: expected '$2', got '$3'"; fi
}
active() { check "$1" active "$(systemctl is-active "$1")"; }
user_active() { check "user $1" active "$(as_user systemctl --user is-active "$1")"; }

echo "kernel=$(uname -r)"
echo "cmdline=$(</proc/cmdline)"

check os-release hixos "$(sed -n 's/^ID=//p' /etc/os-release)"
check hostname hixos "$(</etc/hostname)"
check timezone Asia/Yerevan "$(timedatectl show -P Timezone)"
check locales 'en_US.utf8 ru_RU.utf8' "$(locale -a | grep -E '^(en_US|ru_RU)\.utf8$' | sort | xargs)"

active plasmalogin.service
active NetworkManager.service
user_active plasma-plasmashell.service
user_active pipewire.service
user_active pipewire-pulse.socket
user_active wireplumber.service

session=$(loginctl show-user hixos -P Display)
check 'session type' wayland "$(loginctl show-session "$session" -P Type)"
check 'session language' ru_RU.UTF-8 "$(as_user systemctl --user show-environment | sed -n 's/^LANG=//p')"
check 'global theme' org.hixos.desktop "$(as_user kreadconfig6 --file kdeglobals --group KDE --key LookAndFeelPackage)"
fonts=$(fc-list ':lang=hy' family)
check 'Armenian font' yes "$([[ "$fonts" == *Noto* ]] && echo yes || echo no)"

check 'sudo without password' yes "$(as_user sudo -n true 2>/dev/null && echo yes || echo no)"
check 'owner of our files' root:root "$(stat -c %U:%G /etc/xdg/kxkbrc)"
check 'missing launchers' '' "$(
    grep -h '^launchers=' /home/hixos/.config/plasma-org.kde.plasma.desktop-appletsrc | sed 's/^launchers=//' | tr ',' '\n' |
        sed -n 's/^applications://p' | while read -r name; do [[ -e "/usr/share/applications/$name" ]] || echo "$name"; done | xargs
)"
check 'launchers are set' yes "$(grep -q '^launchers=.*ghostty' /home/hixos/.config/plasma-org.kde.plasma.desktop-appletsrc && echo yes || echo no)"

check 'Fish syntax' '' "$(as_user fish --no-execute /home/hixos/.config/fish/config.fish 2>&1)"
check 'Fish starts without errors' ready "$(as_user env HOME=/home/hixos TERM=xterm-256color fish -ic 'functions -q ll lt fish_prompt; and echo ready' 2>&1)"
check 'Ghostty config' '' "$(as_user env HOME=/home/hixos ghostty +validate-config 2>&1)"
check 'Starship config' '' "$(as_user env HOME=/home/hixos TERM=xterm-256color starship prompt 2>&1 >/dev/null)"
check 'fastfetch config' '' "$(as_user env HOME=/home/hixos fastfetch 2>&1 >/dev/null)"
fonts=$(fc-list ':family=MesloLGM Nerd Font' family)
check 'terminal font' yes "$([[ -n "$fonts" ]] && echo yes || echo no)"
# U+FF71, the matrix of Cybercenter is drawn with half-width katakana
fonts=$(fc-list ':charset=ff71' family)
check 'katakana font' yes "$([[ -n "$fonts" ]] && echo yes || echo no)"
account=$(getent passwd hixos)
check 'login shell is not Fish' yes "$([[ "$account" != */fish ]] && echo yes || echo no)"

# The folder does not exist yet, Claude Code creates it
# shellcheck disable=SC2016
check 'programs from the home folder are found at once' yes \
    "$(as_user env HOME=/home/hixos fish --interactive --command 'contains -- $HOME/.local/bin $PATH; and echo yes; or echo no' 2>/dev/null)"

check 'assistants in the menu' '' "$(cd /usr/share/applications && ls chrome-{chatgpt.com,claude.ai}__-Default.desktop hixos-claude-code.desktop 2>&1 >/dev/null)"
check 'links open in Firefox' firefox.desktop "$(as_user env HOME=/home/hixos XDG_CURRENT_DESKTOP=KDE gio mime x-scheme-handler/https | sed -n '1s/.*: //p')"

# The default of archiso is 256 MiB, too little to try out a program
check 'more than 1 GiB for new files' yes "$( (( $(df --output=size -B1M /run/archiso/cowspace | tail -n 1) > 1024 )) && echo yes || echo no)"

check 'failed system units' '' "$(systemctl --failed --plain --no-legend | awk '{print $1}' | xargs)"
check 'failed user units' '' "$(as_user systemctl --user --failed --plain --no-legend | awk '{print $1}' | xargs)"

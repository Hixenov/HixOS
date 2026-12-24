#!/usr/bin/env bash
# Runs inside the freshly installed test system as root, sent by test-install.sh.
# Logs the test user in, builds TradingView and opens it for Claude.
set -uo pipefail
export LC_ALL=C.UTF-8

check() { # name, expected, actual
    if [[ "$3" == "$2" ]]; then echo "ok: $1 = $3"; else echo "FAIL: $1: expected '$2', got '$3'"; fi
}
as_user() {
    runuser -u tester -- env HOME=/home/tester XDG_RUNTIME_DIR=/run/user/1000 \
        DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus "$@"
}

# Only for this test: no password for the login and for sudo
mkdir -p /etc/plasmalogin.conf.d
printf '[Autologin]\nUser=tester\nSession=plasma\n' >/etc/plasmalogin.conf.d/99-test.conf
echo 'tester ALL=(ALL) NOPASSWD: ALL' >/etc/sudoers.d/99-test
chmod 440 /etc/sudoers.d/99-test
systemctl restart plasmalogin
for (( i = 0; i < 90; i++ )); do
    [[ "$(as_user systemctl --user is-active plasma-plasmashell.service 2>/dev/null)" != active ]] || break
    sleep 1
done
check 'desktop of the new user' active "$(as_user systemctl --user is-active plasma-plasmashell.service)"
sleep 10

echo да | as_user hixos-extras tradingview >&2
check 'TradingView is installed' yes "$(pacman -Q tradingview >/dev/null 2>&1 && echo yes || echo no)"
check 'launchers of TradingView' 'tradingview-claude.desktop tradingview.desktop' \
    "$(cd /usr/share/applications && printf '%s\n' tradingview*.desktop | xargs)"
check 'missing libraries of TradingView' '' "$(ldd /usr/lib/tradingview/tradingview | awk '/not found/ {print $1}' | xargs)"
check 'debug port before the start' '' "$(ss -Hltn 'sport = :9222')"

as_user systemd-run --user --quiet --collect tradingview-claude >&2
for (( i = 0; i < 60; i++ )); do
    [[ -z "$(ss -Hltn 'sport = :9222')" ]] || break
    sleep 1
done
check 'debug port only on this computer' 127.0.0.1:9222 "$(ss -Hltn 'sport = :9222' | awk '{print $4}' | xargs)"
check 'the port answers like Chromium' yes \
    "$(grep webSocketDebuggerUrl <(curl -fs --max-time 5 http://127.0.0.1:9222/json/version) >/dev/null && echo yes || echo no)"
check 'nothing of it starts by itself' '' "$(grep -rl 9222 /etc/xdg/autostart /home/tester/.config/autostart 2>/dev/null | xargs)"
sleep 20

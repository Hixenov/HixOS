#!/usr/bin/env bash
# Boot an ISO in QEMU with UEFI firmware. Uses temporary files only, no host disks.
set -euo pipefail

usage() {
    cat >&2 <<'USAGE'
usage: test-vm.sh <iso>                 open the VM in a window
       test-vm.sh --smoke <dir> <iso>   no window: wait for the desktop, check it,
                                        save screenshots and logs. Needs socat, jq
environment: VM_MEM (MiB, default 4096), VM_CPUS (default 4),
             SMOKE_TIMEOUT (seconds, default 600 with KVM, 2400 without),
             SMOKE_ENTRY (boot menu entry, default 0 = first),
             SMOKE_EXPECT (regex that the kernel version or command line must match),
             SMOKE_TYPING (1: also test the keyboard layouts and the terminal)
USAGE
    exit 2
}
die() { echo "test-vm: $*" >&2; exit 1; }

smoke_dir=
if [[ "${1:-}" == --smoke ]]; then
    (( $# == 3 )) || usage
    mkdir -p -- "$2"
    smoke_dir=$(realpath -- "$2")
    shift 2
fi
(( $# == 1 )) || usage
iso=$(realpath -- "$1")
[[ -f "$iso" ]] || die "no such file: $1"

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

if [[ -r /dev/kvm && -w /dev/kvm ]]; then
    accel=(-accel kvm -cpu host)
    limit=${SMOKE_TIMEOUT:-600}
else
    echo "test-vm: no access to /dev/kvm, using slow TCG emulation" >&2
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

qemu=(qemu-system-x86_64 -name hixos-test -machine q35 "${accel[@]}"
    -m "${VM_MEM:-4096}" -smp "${VM_CPUS:-4}"
    -drive "if=pflash,format=raw,unit=0,readonly=on,file=$code"
    -drive "if=pflash,format=raw,unit=1,file=$tmp/vars.fd"
    -cdrom "$iso" -vga std -nic "user,model=virtio-net-pci")

if [[ -z "$smoke_dir" ]]; then
    "${qemu[@]}"
    exit
fi

for tool in socat jq; do
    command -v "$tool" >/dev/null || die "$tool not found"
done
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
serial=$smoke_dir/serial.log
report=$smoke_dir/report.txt
: >"$serial"
"${qemu[@]}" -display none -serial "file:$serial" \
    -monitor "unix:$tmp/monitor,server=on,wait=off" \
    -chardev "socket,id=agent,path=$tmp/agent,server=on,wait=off" -device virtio-serial \
    -device virtserialport,chardev=agent,name=org.qemu.guest_agent.0 &
qemu_pid=$!

monitor() { socat - "UNIX-CONNECT:$tmp/monitor" >/dev/null; }
screenshot() {
    # Keep the monitor connected while QEMU writes the file
    { echo "screendump $smoke_dir/$1.png -f png"; sleep 2; } | monitor
    [[ -s "$smoke_dir/$1.png" ]] || echo "test-vm: no screenshot: $1" >&2
}
give_up() {
    screenshot failed
    die "$* (after $SECONDS s)"
}
keys() { # QEMU key names, one at a time
    local key
    for key in "$@"; do echo "sendkey $key 30"; sleep 0.15; done | monitor
}
type_text() { # lower-case Latin letters and spaces
    local i char names=()
    for (( i = 0; i < ${#1}; i++ )); do
        char=${1:i:1}
        [[ "$char" == ' ' ]] && char=spc
        names+=("$char")
    done
    keys "${names[@]}"
}

# --- QEMU guest agent: one JSON object per line over a socket ---
agent_request() { # json, seconds to wait
    local line
    printf '%s\n' "$1" >&"$agent_out" || return 1
    IFS= read -r -t "$2" line <&"$agent_in" || return 1
    printf '%s\n' "$line"
}
agent_connect() {
    local id=1 line
    coproc AGENT { exec socat - "UNIX-CONNECT:$tmp/agent"; }
    # Bash closes coproc descriptors in pipelines, plain copies stay open
    exec {agent_in}<&"${AGENT[0]}" {agent_out}>&"${AGENT[1]}"
    until (( SECONDS >= limit )); do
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
    local request pid status
    request=$(jq -nc --arg script "$1" '{execute: "guest-exec", arguments:
        {path: "/bin/bash", arg: ["-c", $script], "capture-output": true}}')
    pid=$(agent_request "$request" 10 | jq -e '.return.pid') || return 125
    while :; do
        status=$(agent_request "{\"execute\":\"guest-exec-status\",\"arguments\":{\"pid\":$pid}}" 10) || return 125
        [[ "$(jq -r '.return.exited' <<<"$status")" == true ]] && break
        sleep 0.5
    done
    jq -r '.return["out-data"] // empty' <<<"$status" | base64 -d
    jq -r '.return["err-data"] // empty' <<<"$status" | base64 -d >&2
    return "$(jq -r '.return.exitcode // 1' <<<"$status")"
}
verify() { # name, expected, actual
    if [[ "$3" == "$2" ]]; then echo "ok: $1 = $3"; else echo "FAIL: $1: expected '$2', got '$3'"; fi | tee -a "$report"
}
user_prefix='runuser -u hixos -- env XDG_RUNTIME_DIR=/run/user/1000 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus'

# OVMF mirrors the boot menu to the serial port
SECONDS=0
until grep -aq 'HixOS' "$serial"; do
    kill -0 "$qemu_pid" 2>/dev/null || die "QEMU exited early"
    (( SECONDS < limit )) || give_up "no boot menu"
    sleep 1
done
echo "test-vm: boot menu after $SECONDS s"
for (( i = 0; i < ${SMOKE_ENTRY:-0}; i++ )); do keys down; sleep 0.5; done
screenshot 01-boot-menu
keys ret

agent_connect || give_up "the guest agent did not answer"
echo "test-vm: guest agent after $SECONDS s"
until guest "$user_prefix systemctl --user is-active -q plasma-plasmashell.service && ! pgrep -x ksplashqml" >/dev/null 2>&1; do
    if (( SECONDS >= limit )); then
        guest 'systemctl --failed --no-pager; journalctl -b -p warning --no-pager | tail -n 60' >&2 || true
        give_up "no Plasma desktop"
    fi
    sleep 2
done
echo "test-vm: desktop after $SECONDS s"
# Let the panel draw and late services settle
sleep 15
screenshot 02-desktop

guest "$(<"$here/guest-report.sh")" >"$report" || true
cat -- "$report"

if [[ "${SMOKE_TYPING:-0}" == 1 ]]; then
    file=/home/hixos/layouts.txt
    expected='hello привет բարեվ'
    guest "$user_prefix systemd-run --user --quiet --collect kate --startanon $file" || give_up "cannot start Kate"
    until guest 'pgrep -x kate' >/dev/null 2>&1; do sleep 1; (( SECONDS < limit )) || give_up "Kate did not start"; done
    sleep 12
    type_text 'hello '
    keys alt-shift
    type_text 'ghbdtn '
    keys alt-shift
    type_text 'barev'
    screenshot 03-keyboard-layouts
    # Third switch: back to Latin for the shortcut
    keys alt-shift ctrl-s
    sleep 3
    typed=$(guest "cat $file" 2>/dev/null) || typed='(no file)'
    if [[ "$typed" == "$expected" ]]; then
        echo "ok: keyboard layouts = $typed" | tee -a "$report"
    else
        screenshot 04-after-save
        echo "FAIL: keyboard layouts: expected '$expected', got '$typed'" | tee -a "$report"
    fi

    # Terminal: Meta+Enter opens it, Alt+Shift works inside, Ctrl+Alt+C opens
    # Claude Code on the right in the same folder. A stand-in plays Claude Code.
    guest 'install -d -o hixos -g hixos /home/hixos/.local /home/hixos/.local/bin &&
        printf "#!/bin/sh\\npwd >/home/hixos/claude-folder\\necho Claude Code stand-in\\nexec sleep 300\\n" >/home/hixos/.local/bin/claude &&
        chmod 755 /home/hixos/.local/bin/claude'
    keys meta_l-ret
    for (( i = 0; i < 30; i++ )); do
        if guest 'pgrep -x fish' >/dev/null 2>&1; then break; fi
        sleep 1
    done
    sleep 6
    screenshot 05-terminal
    type_text 'echo '
    keys alt-shift
    type_text 'ghbdtn'
    keys alt-shift alt-shift
    type_text ' '
    keys shift-dot
    type_text ' typed'
    keys ret
    sleep 2
    verify 'typing in the terminal' 'привет' "$(guest 'cat /home/hixos/typed' 2>/dev/null || true)"
    type_text 'cd '
    keys slash
    type_text 'usr'
    keys ret
    sleep 1
    keys ctrl-alt-c
    sleep 6
    screenshot 06-claude-split
    verify 'Ctrl+Alt+C opens Claude in the same folder' /usr "$(guest 'cat /home/hixos/claude-folder' 2>/dev/null || true)"
    verify 'two shells in the terminal' 2 "$(guest 'pgrep -xc fish' 2>/dev/null || true)"
fi

if grep -q '^FAIL' "$report"; then
    guest 'journalctl -b -p warning --no-pager | tail -n 80' >"$smoke_dir/journal.txt" 2>&1 || true
    die "$(grep -c '^FAIL' "$report") check(s) failed"
fi
grep -q '^ok:' "$report" || die "the guest sent no report"
facts=$(grep -E '^(kernel|cmdline)=' "$report")
grep -qE -e "${SMOKE_EXPECT:-.}" <<<"$facts" || die "no match for: $SMOKE_EXPECT"
echo "test-vm: all checks passed"

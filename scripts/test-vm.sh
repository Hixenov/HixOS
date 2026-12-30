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

smoke_dir=
if [[ "${1:-}" == --smoke ]]; then
    (( $# == 3 )) || usage
    mkdir -p -- "$2"
    smoke_dir=$(realpath -- "$2")
    shift 2
fi
(( $# == 1 )) || usage
iso=$(realpath -- "$1")
[[ -f "$iso" ]] || { echo "test-vm: no such file: $1" >&2; exit 1; }

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=scripts/vm-lib.sh
source "$here/vm-lib.sh"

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
serial=$smoke_dir/serial.log
report=$smoke_dir/report.txt
: >"$serial"
# A mouse that jumps to a point, and a sound card that nobody hears
desk_devices=(-qmp "unix:$tmp/qmp,server=on,wait=off" -device qemu-xhci -device usb-tablet
    -audiodev "none,id=quiet" -device ich9-intel-hda -device "hda-output,audiodev=quiet")
"${qemu[@]}" "${agent_devices[@]}" "${desk_devices[@]}" -serial "file:$serial" &
qemu_pid=$!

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
    # Cybercenter with the settings from /etc/skel, then quit with Ctrl+Q
    type_text 'cyber'
    keys ret
    sleep 15
    screenshot 07-cybercenter
    verify 'cyber runs with our settings' yes "$(guest 'pgrep -f "^cybercenter --config /home/hixos/.config/cybercenter/config.toml" >/dev/null && echo yes || echo no' || true)"
    keys ctrl-q
    sleep 3
    verify 'cyber quits' no "$(guest 'pgrep -x cybercenter >/dev/null && echo yes || echo no' || true)"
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

    # The real Claude Code: the first start installs it, no account needed
    guest 'pkill -x ghostty; rm /home/hixos/.local/bin/claude' || true
    version=$(guest "$user_prefix HOME=/home/hixos claude --version" 2>"$smoke_dir/claude.log") || true
    echo "$version" >>"$smoke_dir/claude.log"
    verify 'claude installs itself on the first start' yes "$([[ "$version" == *'(Claude Code)' ]] && echo yes || echo no)"
    check_web_app "$user_prefix HOME=/home/hixos" chatgpt.com 08-chatgpt
    check_web_app "$user_prefix HOME=/home/hixos" claude.ai 08-claude
    # The search of the menu shows our icons
    keys meta_l
    sleep 3
    type_text 'claude'
    sleep 3
    screenshot 09-menu
    keys esc
    sleep 1
    check_hixlamp "$user_prefix HOME=/home/hixos"
    check_dock "$user_prefix HOME=/home/hixos"
fi

if grep -q '^FAIL' "$report"; then
    guest 'journalctl -b -p warning --no-pager | tail -n 80' >"$smoke_dir/journal.txt" 2>&1 || true
    die "$(grep -c '^FAIL' "$report") check(s) failed"
fi
grep -q '^ok:' "$report" || die "the guest sent no report"
facts=$(grep -E '^(kernel|cmdline)=' "$report")
grep -qE -e "${SMOKE_EXPECT:-.}" <<<"$facts" || die "no match for: $SMOKE_EXPECT"
echo "test-vm: all checks passed"

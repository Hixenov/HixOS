#!/usr/bin/env bash
# Boot an ISO in QEMU with UEFI firmware. Uses temporary files only, no host disks.
set -euo pipefail

usage() {
    cat >&2 <<'USAGE'
usage: test-vm.sh <iso>                 open the VM in a window
       test-vm.sh --smoke <dir> <iso>   no window: wait for a root shell, then
                                        save screenshots and the serial log
environment: VM_MEM (MiB, default 4096), VM_CPUS (default 2),
             SMOKE_TIMEOUT (seconds, default 600 with KVM, 2400 without),
             SMOKE_ENTRY (boot menu entry, default 0 = first),
             SMOKE_EXPECT (regex that the kernel version or command line must match)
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
    -m "${VM_MEM:-4096}" -smp "${VM_CPUS:-2}"
    -drive "if=pflash,format=raw,unit=0,readonly=on,file=$code"
    -drive "if=pflash,format=raw,unit=1,file=$tmp/vars.fd"
    -cdrom "$iso" -vga std -nic "user,model=virtio-net-pci")

if [[ -z "$smoke_dir" ]]; then
    "${qemu[@]}"
    exit
fi

command -v socat >/dev/null || die "socat not found"
serial=$smoke_dir/serial.log
: >"$serial"
"${qemu[@]}" -display none -serial "file:$serial" \
    -monitor "unix:$tmp/monitor,server=on,wait=off" &
qemu_pid=$!

monitor() { socat - "UNIX-CONNECT:$tmp/monitor" >/dev/null; }
screenshot() {
    # Keep the monitor connected while QEMU writes the file
    { echo "screendump $smoke_dir/$1.png -f png"; sleep 2; } | monitor
    [[ -s "$smoke_dir/$1.png" ]] || echo "test-vm: no screenshot: $1" >&2
}

# Type a line on the guest keyboard (US layout), then press Enter
type_line() {
    local text=$1 char key i
    {
        for (( i = 0; i < ${#text}; i++ )); do
            char=${text:i:1}
            case "$char" in
                [a-z0-9]) key=$char ;;
                [A-Z]) key=shift-${char,,} ;;
                ' ') key=spc ;;
                '/') key=slash ;;
                '-') key=minus ;;
                '=') key=equal ;;
                '.') key='dot' ;;
                ';') key=semicolon ;;
                '>') key=shift-dot ;;
                *) die "type_line: no key for '$char'" ;;
            esac
            echo "sendkey $key 20"
            sleep 0.05
        done
        echo "sendkey ret 20"
    } | monitor
}

wait_for() { # pattern, deadline in $SECONDS
    until grep -aqE "$1" "$serial"; do
        kill -0 "$qemu_pid" 2>/dev/null || die "QEMU exited early"
        (( SECONDS < $2 )) || return 1
        sleep 1
    done
}

# OVMF mirrors the boot menu to the serial port. The ISO itself has no serial
# console, so a typed command writes there to prove that a root shell works.
SECONDS=0
if ! wait_for 'HixOS' "$limit"; then
    screenshot failed
    die "boot menu did not appear within $limit s"
fi
echo "test-vm: boot menu after $SECONDS s"
for (( i = 0; i < ${SMOKE_ENTRY:-0}; i++ )); do
    { echo "sendkey down"; sleep 0.5; } | monitor
done
screenshot 01-boot-menu
echo "sendkey ret" | monitor

# cat, not grep: the live zsh colors the output of grep. The first echo ends the
# line that the boot menu left open.
probe='echo >/dev/ttyS0; cat /etc/os-release >/dev/ttyS0; uname -r >/dev/ttyS0; cat /proc/cmdline >/dev/ttyS0; echo SMOKE-OK >/dev/ttyS0'
sleep 15
until wait_for '^SMOKE-OK' $((SECONDS + 10)); do
    if (( SECONDS >= limit )); then
        screenshot failed
        die "no root shell within $limit s"
    fi
    echo "sendkey ctrl-c" | monitor
    type_line "$probe"
done
echo "test-vm: root shell after $SECONDS s"
sleep 2
screenshot 02-root-shell
# The serial line discipline ends lines with CR LF
report=$(tr -d '\r' <"$serial" | grep -aE '^ID=|^[0-9]+\.[0-9]+|archisobasedir=') || die "the guest sent no report"
echo "$report"
grep -qx 'ID=hixos' <<<"$report" || die "os-release does not say ID=hixos"
grep -qE -e "${SMOKE_EXPECT:-.}" <<<"$report" || die "no match for: $SMOKE_EXPECT"

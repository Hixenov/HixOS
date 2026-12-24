#!/usr/bin/env bash
# Boot shim -> Limine -> Linux in QEMU with Secure Boot on, also through the
# system chooser: shim -> rEFInd -> Limine -> Linux. Works on image files only. Needs Arch Linux with: limine linux busybox sbsigntools virt-firmware
# qemu-base edk2-ovmf mtools dosfstools gptfdisk openssl cpio socat
# shim-signed-bin refind-hixos hixos-branding
set -euo pipefail

repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
(( $# == 1 )) || { echo "usage: ${0##*/} <log-dir>" >&2; exit 2; }
mkdir -p -- "$1"
logs=$(realpath -- "$1")
work=$(mktemp -d)
qemu_pid=
cleanup() {
    [[ -z "$qemu_pid" ]] || kill "$qemu_pid" 2>/dev/null || true
    rm -rf -- "$work"
}
trap cleanup EXIT
cd "$work"

ovmf=/usr/share/edk2/x64
shim=/usr/share/shim-signed
limine=/usr/share/limine/BOOTX64.EFI
pictures=/usr/share/hixos/boot-menu
shim_guid=605dab50-e046-4300-abb6-3dd810dd8b23
if [[ -r /dev/kvm && -w /dev/kvm ]]; then
    accel=(-accel kvm -cpu host) limit=90
else
    accel=(-accel "tcg,thread=multi" -cpu max) limit=600
fi

echo "== keys and loaders"
for name in mok foreign; do
    openssl req -new -x509 -newkey rsa:2048 -nodes -sha256 -days 30 \
        -subj "/CN=HixOS test $name/" -keyout "$name.key" -out "$name.crt" 2>/dev/null
done
"$repo/repo/hixos-boot/hixos-sign-limine" "$limine" mok.key mok.crt good.efi
"$repo/repo/hixos-boot/hixos-sign-limine" "$limine" foreign.key foreign.crt foreign.efi
sbsign --key mok.key --cert mok.crt --output no-sbat.efi "$limine"
objdump -h good.efi
sbsign --key mok.key --cert mok.crt --output chooser.efi /usr/share/refind-hixos/refind_x64.efi
objdump -h chooser.efi | grep -F .sbat

echo "== boot partition: kernel, initramfs, limine.conf"
mkdir -p initramfs/{bin,dev,proc,sys}
cp "$(command -v busybox)" initramfs/bin/busybox
cat >initramfs/init <<'INIT'
#!/bin/busybox sh
/bin/busybox mount -t devtmpfs dev /dev
/bin/busybox mount -t sysfs sys /sys
/bin/busybox mount -t efivarfs efivarfs /sys/firmware/efi/efivars
vars=/sys/firmware/efi/efivars
# The first 4 bytes of an efivarfs file are attributes
sb=$(/bin/busybox tail -c 1 $vars/SecureBoot-8be4df61-93ca-11d2-aa0d-00e098032b8c | /bin/busybox hexdump -e '1/1 "%d"')
shim=no
[ -e $vars/MokListRT-605dab50-e046-4300-abb6-3dd810dd8b23 ] && shim=yes
echo "HIXOS-BOOTED SecureBoot=$sb shim=$shim" >/dev/ttyS0
/bin/busybox sleep 1
/bin/busybox poweroff -f
INIT
chmod +x initramfs/init
(cd initramfs && find . | cpio -o -H newc --quiet) >initramfs.img
kernels=(/usr/lib/modules/*/vmlinuz)
cp "${kernels[0]}" vmlinuz
hash_of() { b2sum -- "$1" | cut -d' ' -f1; }
cat >limine.conf <<CONF
timeout: 0
verbose: yes

/HixOS
    protocol: linux
    path: boot():/vmlinuz#$(hash_of vmlinuz)
    module_path: boot():/initramfs.img#$(hash_of initramfs.img)
    cmdline: console=ttyS0 loglevel=7
CONF
# Same layout as a real install next to Windows: a 100 MiB ESP and /boot
truncate -s 400M boot.img
mkfs.fat -F 32 -n BOOT boot.img >/dev/null
mcopy -i boot.img vmlinuz initramfs.img limine.conf ::/

chooser_conf() { sed "s/@WINDOWS@/0001/; s/@WINDOWS_STATE@//; $1" "$repo/repo/hixos-boot/refind.conf" >refind.conf; }
chooser_conf ''
make_disk() { # loader, disk
    rm -f esp.img "$2"
    truncate -s 100M esp.img
    mkfs.fat -F 32 -n ESP esp.img >/dev/null
    mmd -i esp.img ::/EFI ::/EFI/hixos
    mcopy -i esp.img "$shim/shimx64.efi" "$shim/mmx64.efi" ::/EFI/hixos/
    mcopy -i esp.img "$1" ::/EFI/hixos/grubx64.efi
    # The same files that hixos-boot-deploy writes for the chooser
    mmd -i esp.img ::/EFI/hixos/menu ::/EFI/hixos/menu/icons
    mcopy -i esp.img "$shim/shimx64.efi" "$shim/mmx64.efi" refind.conf ::/EFI/hixos/menu/
    mcopy -i esp.img chooser.efi ::/EFI/hixos/menu/grubx64.efi
    mcopy -i esp.img "$pictures"/*.png ::/EFI/hixos/menu/icons/
    truncate -s 520M "$2"
    sgdisk -n 1:2048:+100M -t 1:ef00 -n 2:0:+400M -t 2:ea00 "$2" >/dev/null
    dd if=esp.img of="$2" bs=1M seek=1 conv=notrunc status=none
    dd if=boot.img of="$2" bs=1M seek=101 conv=notrunc status=none
}

failures=0
run_case() { # name, loader, Microsoft db keys, expected: boot | refuse, log regex, [folder]
    local name=$1 loader=$2 db=$3 expected=$4 reason=$5 folder=${6:-} log="$logs/$1.log" result=timeout deadline
    make_disk "$loader" disk.img
    virt-fw-vars --loglevel warning -i "$ovmf/OVMF_VARS.4m.fd" -o vars.fd \
        --enroll-microsoft --microsoft-db "$db" --secure-boot \
        --add-mok "$shim_guid" mok.crt --set-shim-verbose \
        --append-boot-filepath "\\EFI\\hixos\\${folder}shimx64.efi"
    : >"$log"
    qemu-system-x86_64 -machine q35,smm=on "${accel[@]}" -m 2048 -smp 2 \
        -global driver=cfi.pflash01,property=secure,value=on \
        -drive "if=pflash,format=raw,unit=0,readonly=on,file=$ovmf/OVMF_CODE.secboot.4m.fd" \
        -drive "if=pflash,format=raw,unit=1,file=vars.fd" \
        -drive "if=virtio,format=raw,file=disk.img" \
        -nic none -display none -monitor none -serial "file:$log" &
    qemu_pid=$!
    deadline=$((SECONDS + limit))
    while (( SECONDS < deadline )); do
        if grep -aq 'HIXOS-BOOTED' "$log"; then result=boot; break; fi
        if grep -aq 'Verification failed' "$log"; then result=refuse; break; fi
        kill -0 "$qemu_pid" 2>/dev/null || { result=exited; break; }
        sleep 0.5
    done
    # After a refusal, make sure that nothing boots a moment later
    if [[ "$result" == refuse ]]; then
        sleep 10
        ! grep -aqE 'HIXOS-BOOTED|Linux version' "$log" || result="boot after refusal"
    fi
    kill "$qemu_pid" 2>/dev/null || true
    wait "$qemu_pid" 2>/dev/null || true
    qemu_pid=
    if [[ "$result" == "$expected" ]] && ! grep -aqE "$reason" "$log"; then
        result="$result, but the log has no '$reason'"
    fi
    if [[ "$result" == "$expected" ]]; then
        echo "ok: $name ($result)"
    else
        echo "FAIL: $name: expected $expected, got $result" >&2
        sed 's/\x1b\[[0-9;?=]*[a-zA-Z]//g' "$log" | tr -d '\r' | tail -n 40 >&2
        failures=$((failures + 1))
    fi
}

theme_screenshot() {
    local i theme=/usr/share/hixos/limine
    {
        cat "$theme/theme.conf"
        printf 'timeout: no\n'
        for i in 'HixOS' 'HixOS (linux-lts)'; do
            printf '\n/%s\n    protocol: linux\n    path: boot():/vmlinuz\n' "$i"
        done
        printf '\n/Windows\n    protocol: efi_boot_entry\n    entry: Windows Boot Manager\n'
    } >limine.conf
    mcopy -o -i boot.img limine.conf "$theme/hixos-wallpaper.png" ::/
    make_disk good.efi disk.img
    virt-fw-vars --loglevel warning -i "$ovmf/OVMF_VARS.4m.fd" -o vars.fd \
        --enroll-microsoft --secure-boot --add-mok "$shim_guid" mok.crt \
        --append-boot-filepath '\EFI\hixos\shimx64.efi'
    qemu-system-x86_64 -machine q35,smm=on "${accel[@]}" -m 2048 -smp 2 \
        -global driver=cfi.pflash01,property=secure,value=on \
        -drive "if=pflash,format=raw,unit=0,readonly=on,file=$ovmf/OVMF_CODE.secboot.4m.fd" \
        -drive "if=pflash,format=raw,unit=1,file=vars.fd" \
        -drive "if=virtio,format=raw,file=disk.img" \
        -nic none -display none -vga std -serial null \
        -monitor "unix:monitor.sock,server=on,wait=off" &
    qemu_pid=$!
    sleep 15
    { echo "screendump $logs/limine-menu.png -f png"; sleep 2; } | socat - UNIX-CONNECT:monitor.sock >/dev/null
    kill "$qemu_pid"
    wait "$qemu_pid" 2>/dev/null || true
    qemu_pid=
    [[ -s "$logs/limine-menu.png" ]] || { echo "FAIL: no screenshot of the Limine menu" >&2; failures=$((failures + 1)); }
}

chooser_screenshots() {
    local name
    chooser_conf 's/^timeout .*/timeout 0/'
    make_disk good.efi disk.img
    virt-fw-vars --loglevel warning -i "$ovmf/OVMF_VARS.4m.fd" -o vars.fd \
        --enroll-microsoft --secure-boot --add-mok "$shim_guid" mok.crt \
        --append-boot-filepath '\EFI\hixos\menu\shimx64.efi'
    rm -f monitor.sock
    qemu-system-x86_64 -machine q35,smm=on "${accel[@]}" -m 2048 -smp 2 \
        -global driver=cfi.pflash01,property=secure,value=on \
        -drive "if=pflash,format=raw,unit=0,readonly=on,file=$ovmf/OVMF_CODE.secboot.4m.fd" \
        -drive "if=pflash,format=raw,unit=1,file=vars.fd" \
        -drive "if=virtio,format=raw,file=disk.img" \
        -nic none -display none -vga std -serial null \
        -monitor "unix:monitor.sock,server=on,wait=off" &
    qemu_pid=$!
    sleep 15
    {
        echo "screendump $logs/chooser-hixos.png -f png"; sleep 2
        echo "sendkey right"; sleep 2
        echo "screendump $logs/chooser-windows.png -f png"; sleep 2
        echo "sendkey down"; sleep 2
        echo "screendump $logs/chooser-tools.png -f png"; sleep 2
    } | socat - UNIX-CONNECT:monitor.sock >/dev/null
    kill "$qemu_pid"
    wait "$qemu_pid" 2>/dev/null || true
    qemu_pid=
    for name in hixos windows tools; do
        [[ -s "$logs/chooser-$name.png" ]] || { echo "FAIL: no screenshot chooser-$name" >&2; failures=$((failures + 1)); }
    done
}

echo "== cases"
run_case db-2011 good.efi uefi11 boot 'HIXOS-BOOTED SecureBoot=1 shim=yes'
run_case db-2023 good.efi uefi23 boot 'HIXOS-BOOTED SecureBoot=1 shim=yes'
run_case no-sbat no-sbat.efi all refuse 'No \.sbat section data'
run_case foreign-key foreign.efi all refuse 'Binary is not authorized'

# Without a key press the chooser starts HixOS by itself
run_case chooser good.efi all boot 'HIXOS-BOOTED SecureBoot=1 shim=yes' "menu\\"

echo "== pictures"
theme_screenshot
chooser_screenshots

(( failures == 0 )) || { echo "test-secure-boot: $failures case(s) failed" >&2; exit 1; }
echo "test-secure-boot: all cases passed"

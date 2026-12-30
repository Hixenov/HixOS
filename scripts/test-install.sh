#!/usr/bin/env bash
# Install HixOS next to a fake Windows in QEMU and check that Windows survives.
# Works on image files only. Needs Arch Linux with: qemu-base edk2-ovmf socat jq
# mtools dosfstools ntfsprogs gptfdisk edk2-shell virt-firmware python
# The packages of the build have to be in repo/ next to the ISO.
set -euo pipefail

usage() { echo "usage: ${0##*/} dualboot|second-disk <log-dir> <iso>" >&2; exit 2; }
(( $# == 3 )) || usage
scenario=$1
[[ "$scenario" == dualboot || "$scenario" == second-disk ]] || usage
mkdir -p -- "$2"
smoke_dir=$(realpath -- "$2")
iso=$(realpath -- "$3")
packages=$(dirname -- "$iso")/repo
report=$smoke_dir/report.txt
: >"$report"

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=scripts/vm-lib.sh
source "$here/vm-lib.sh"
work=${WORK_DIR:-$tmp}
mkdir -p -- "$work"
windows=$work/windows.img
linux=$work/linux.img
mib=1048576
SECONDS=0
log() { echo "== [$SECONDS s] $*"; }

# ---------- the fake Windows disk ----------
# 1 ESP 100 MiB, 2 reserved, 3 NTFS, and on the same disk for dual boot: 4 and 5
log "disks"
make_windows_disk() {
    local shell=/usr/share/edk2-shell/x64/Shell_Full.efi
    truncate -s 100M "$work/esp.img"
    mkfs.fat -F 32 -n SYSTEM "$work/esp.img" >/dev/null
    mmd -i "$work/esp.img" ::/EFI ::/EFI/Microsoft ::/EFI/Microsoft/Boot ::/EFI/BOOT
    # The EFI shell stands in for the Windows boot manager: it is easy to spot
    mcopy -i "$work/esp.img" "$shell" ::/EFI/Microsoft/Boot/bootmgfw.efi
    mcopy -i "$work/esp.img" "$shell" ::/EFI/BOOT/BOOTX64.EFI
    head -c 30M /dev/urandom >"$work/BCD"
    mcopy -i "$work/esp.img" "$work/BCD" ::/EFI/Microsoft/Boot/BCD
    truncate -s 300M "$work/ntfs.img"
    mkntfs --quiet --force --fast --label Windows "$work/ntfs.img"
    ntfscp --quiet --force "$work/ntfs.img" "$work/BCD" pagefile.sys

    truncate -s "$1" "$windows"
    sgdisk -n 1:2048:+100M -t 1:ef00 -c 1:'EFI system partition' \
        -n 2:0:+16M -t 2:0c01 -c 2:'Microsoft reserved partition' \
        -n 3:0:+300M -t 3:0700 -c 3:'Basic data partition' "$windows" >/dev/null
    dd if="$work/esp.img" of="$windows" bs=1M seek=1 conv=notrunc status=none
    dd if="$work/ntfs.img" of="$windows" bs=1M seek=117 conv=notrunc status=none
}
if [[ "$scenario" == dualboot ]]; then
    make_windows_disk 48G
    sgdisk -n 4:0:+2G -t 4:8300 -n 5:0:0 -t 5:8300 "$windows" >/dev/null
    disks=(-drive "if=virtio,format=raw,file=$windows")
    root=vda5 boot=vda4 esp=vda1
else
    make_windows_disk 1G
    truncate -s 48G "$linux"
    sgdisk -n 1:2048:+300M -t 1:ef00 -n 2:0:+2G -t 2:8300 -n 3:0:0 -t 3:8300 "$linux" >/dev/null
    disks=(-drive "if=virtio,format=raw,file=$windows" -drive "if=virtio,format=raw,file=$linux")
    root=vdb3 boot=vdb2 esp=vdb1
fi

region() { dd if="$windows" bs=$mib skip="$1" count="$2" status=none; }
partition_table() {
    # Primary table in the first MiB, backup in the last 33 sectors
    { region 0 1; tail -c $((33 * 512)) "$windows"; } | sha256sum | cut -d ' ' -f 1
}
esp_files() {
    region 1 100 >"$work/esp-now.img"
    rm -rf -- "$work/esp-now"
    mkdir -- "$work/esp-now"
    mcopy -s -i "$work/esp-now.img" ::/ "$work/esp-now/"
    (cd "$work/esp-now" && find . -type f -exec sha256sum {} + | sort -k 2)
}
table_before=$(partition_table)
ntfs_before=$(region 117 300 | sha256sum)
esp_before=$(esp_files)
disk_before=
[[ "$scenario" == dualboot ]] || disk_before=$(sha256sum <"$windows")

# ---------- running the VM ----------
start_vm() { # name, extra QEMU options
    local name=$1
    shift
    serial=$smoke_dir/$name-serial.log
    : >"$serial"
    qemu-system-x86_64 -name "hixos-$name" -machine q35,smm=on "${accel[@]}" -m 6144 -smp 4 \
        -global driver=cfi.pflash01,property=secure,value=on \
        -drive "if=pflash,format=raw,unit=0,readonly=on,file=$secure_code" \
        -drive "if=pflash,format=raw,unit=1,file=$tmp/vars.fd" \
        "${disks[@]}" -vga std -nic "user,model=virtio-net-pci,hostfwd=tcp:127.0.0.1:18000-:8000,hostfwd=tcp:127.0.0.1:11716-:1716" \
        "${agent_devices[@]}" -serial "file:$serial" "$@" &
    qemu_pid=$!
    while [[ ! -S "$tmp/monitor" ]]; do sleep 0.2; done
}
stop_vm() {
    guest 'systemctl poweroff' >/dev/null 2>&1 || true
    local i
    for (( i = 0; i < 90; i++ )); do
        kill -0 "$qemu_pid" 2>/dev/null || break
        sleep 1
    done
    if kill "$qemu_pid" 2>/dev/null; then echo "FAIL: the VM did not power off" | tee -a "$report"; fi
    wait "$qemu_pid" 2>/dev/null || true
    qemu_pid=
    rm -f -- "$tmp/monitor" "$tmp/agent"
}
# Wait until the serial log has the pattern again, counted from an offset
wait_serial() { # pattern, seconds, offset
    local until=$((SECONDS + $2))
    until grep -aqE "$1" <(tail -c "+$(($3 + 1))" "$serial"); do
        kill -0 "$qemu_pid" 2>/dev/null || return 1
        (( SECONDS < until )) || return 1
        sleep 0.5
    done
}
quit_vm() { # for a VM without a running system
    kill "$qemu_pid" 2>/dev/null || true
    wait "$qemu_pid" 2>/dev/null || true
    qemu_pid=
    rm -f -- "$tmp/monitor" "$tmp/agent"
}
wait_chooser() { # offset in the serial log
    wait_serial 'starting Boot[0-9A-F]+ "HixOS Boot Menu"' 120 "$1" || give_up "the system chooser did not start"
    sleep 4
}
wait_system() { # screenshot name: wait for a finished boot
    agent_connect || give_up "the guest agent did not answer"
    guest 'timeout 180 systemctl is-system-running --wait' >/dev/null 2>&1 || true
    sleep 8
    screenshot "$1"
}
# ---------- the passphrase of the disk ----------
prompt_visible() { # text on a black screen, that is the console of the kernel
    { echo "screendump $tmp/screen.ppm"; sleep 1; } | monitor
    python - "$tmp/screen.ppm" <<'PYTHON'
import sys
# P6, the size, the depth, then three bytes for each pixel. Green is enough.
green = open(sys.argv[1], 'rb').read().split(b'\n', 3)[3][1::3]
black = green.count(0) / len(green)
sys.exit(not (0.95 < black < 0.9998))
PYTHON
}
wait_prompt() { # the same twice, so not a message that passes by
    local until=$((SECONDS + 120)) seen=0
    while (( seen < 2 )); do
        (( SECONDS < until )) || return 1
        if prompt_visible; then seen=$((seen + 1)); else seen=0; fi
    done
}
unlock() { # what to type; nothing to do for a system without encryption
    [[ "$encrypted" == yes ]] || return 0
    local i
    for i in 1 2 3; do
        wait_prompt || give_up "no question about the disk"
        type_text "$1"
        keys ret
        # Keys pressed too early are lost, so look whether the system starts
        if limit=60 agent_connect; then return 0; fi
        echo "unlock: attempt $i did not work" >&2
    done
    give_up "the disk does not open"
}
# Is the name of a file somewhere on the disk? Skips the holes of the image.
on_disk() { # image, text
    python - "$1" "$2" <<'PYTHON'
import os, sys
text = sys.argv[2].encode()
found = False
with open(sys.argv[1], 'rb', buffering=0) as image:
    size, position = os.fstat(image.fileno()).st_size, 0
    while not found:
        try:
            position = os.lseek(image.fileno(), position, os.SEEK_DATA)
        except OSError:
            break
        end, tail = os.lseek(image.fileno(), position, os.SEEK_HOLE), b''
        image.seek(position)
        while position < end and not found:
            block = image.read(min(1 << 24, end - position))
            position += len(block)
            found = text in tail + block
            tail = block[-len(text):]
print('yes' if found else 'no')
PYTHON
}
run_installer() { # log name, answers line by line
    local name=$1 answers status=0
    shift
    answers=$(printf '%s\n' "$@" | base64 -w 0)
    guest "base64 -d <<<'$answers' | env HOME=/root TERM=xterm-256color LANG=ru_RU.UTF-8 HIXOS_EXTRA_PACKAGES=qemu-guest-agent $fake_card hixos-install >/root/$name.log 2>&1" || status=$?
    guest "cat /root/$name.log" >"$smoke_dir/$name.log"
    return "$status"
}
expect_refusal() { # log name, text in the message, answers
    local name=$1 text=$2 before after
    shift 2
    before=$(guest "$fingerprint")
    if run_installer "$name" "$@"; then
        echo "FAIL: $name: the installer went on" | tee -a "$report"
    elif grep -qF -- "$text" "$smoke_dir/$name.log"; then
        echo "ok: $name refused" | tee -a "$report"
    else
        echo "FAIL: $name: no '$text' in the message: $(tail -n 3 "$smoke_dir/$name.log" | xargs)" | tee -a "$report"
    fi
    after=$(guest "$fingerprint")
    verify "$name left the disks alone" "$before" "$after"
}
# Start of every partition and all of the ESP and the partition tables
# shellcheck disable=SC2016
fingerprint='sync; for d in /dev/vd[a-z] /dev/vd[a-z][0-9]; do head -c 4M $d; done 2>/dev/null | sha256sum | cut -c 1-16; sha256sum </dev/vda1 | cut -c 1-16'

log "live system"
start_vm 1-live -cdrom "$iso"
agent_connect || give_up "the live system did not start"
guest 'systemctl is-system-running --wait' >/dev/null 2>&1 || true
guest "efibootmgr --quiet --create --disk /dev/vda --part 1 --label 'Windows Boot Manager' --loader '\\EFI\\Microsoft\\Boot\\bootmgfw.efi' --unicode" ||
    give_up "cannot add the Windows boot entry"

# Dual boot gets all programs and the driver for a made-up RTX 5080, the other
# scenario only the desktop and the card of the VM
user_answers=(tester 'correct horse' 'correct horse' '')
passphrase='open the test disk'
fake_card=
# Dual boot is encrypted, because Enter means yes. The other one is not.
if [[ "$scenario" == dualboot ]]; then
    encrypted=yes
    user_answers=('' "$passphrase" "$passphrase" "${user_answers[@]}")
    user_answers+=(да)
    fake_card=HIXOS_PCI_DIR=/tmp/pci
    guest 'mkdir -p /tmp/pci/1; cd /tmp/pci/1; echo 0x030000 >class; echo 0x10de >vendor; echo 0x2c02 >device'
    log "the installer window, the way a user opens it"
    guest 'until pgrep -x plasmashell; do sleep 1; done; sleep 15' >/dev/null
    # shellcheck disable=SC2016
    guest "$user_prefix systemd-run --user --quiet --collect "'$(sed -n "s/^Exec=//p" /usr/share/applications/hixos-install.desktop)' ||
        echo "FAIL: cannot open the installer" | tee -a "$report"
    sleep 8
    keys f11
    sleep 3
    screenshot 10-installer
    # "да" to BitLocker on the Russian layout, then the ESP as the system partition
    keys alt-shift l f ret alt-shift alt-shift
    sleep 3
    keys v d a 1 ret
    sleep 3
    screenshot 11-installer-protects-esp
    guest 'pkill -x konsole' || echo "FAIL: the installer window is gone" | tee -a "$report"
    sleep 2
    log "refusals"
    expect_refusal refuse-no-bitlocker 'отменено' нет
    expect_refusal refuse-esp-as-root 'форматировать его нельзя' да vda1
    expect_refusal refuse-ntfs-as-root 'похоже на данные Windows' да vda3
    expect_refusal refuse-reserved-as-boot 'служебный раздел Windows' да vda5 vda2
    expect_refusal refuse-whole-disk 'не раздел' да vda
    expect_refusal refuse-same-partition 'разные разделы' да vda5 vda5
    expect_refusal refuse-short-passphrase 'слишком короткий' да vda5 vda4 vda1 да 'short one'
    expect_refusal refuse-russian-passphrase 'только английские' да vda5 vda4 vda1 да 'длинный русский пароль'
    expect_refusal refuse-short-password 'пароль слишком короткий' да vda5 vda4 vda1 нет tester 1234567
    expect_refusal refuse-wrong-name 'нужно было набрать' да vda5 vda4 vda1 "${user_answers[@]}" vda4
    expect_refusal refuse-esp-write 'отменено' да vda5 vda4 vda1 "${user_answers[@]}" vda5 vda4 нет
    # In a mount namespace of its own, where the desktop does not look into it
    # shellcheck disable=SC2016
    guest 'mkdir -p /tmp/e && unshare --mount bash -ec '\''mount /dev/vda1 /tmp/e; fallocate -l $(($(df --output=avail -B1 /tmp/e | tail -n 1) - 5000000)) /tmp/e/filler; umount /tmp/e'\'
    expect_refusal refuse-full-esp 'на ESP мало места' да vda5 vda4 vda1
    guest "unshare --mount bash -ec 'mount /dev/vda1 /tmp/e; rm /tmp/e/filler; umount /tmp/e'"
else
    encrypted=no
    user_answers=(нет "${user_answers[@]}" нет)
fi

log "installation"
if [[ "$scenario" == dualboot ]]; then last=да; else last=$esp; fi
if ! run_installer install да "$root" "$boot" "$esp" "${user_answers[@]}" "$root" "$boot" "$last" записал; then
    tail -n 60 "$smoke_dir/install.log"
    guest 'cat /var/log/archinstall/install.log' >"$smoke_dir/archinstall.log" 2>/dev/null || true
    give_up "the installation failed"
fi
echo "ok: installation" | tee -a "$report"
recovery_key=$(grep -oE '[a-z]{8}(-[a-z]{8}){7}' "$smoke_dir/install.log" || true)
verify 'recovery key on the screen' "$encrypted" "$([[ -n "$recovery_key" ]] && echo yes || echo no)"
verify 'type of the system partition' "$([[ $encrypted == yes ]] && echo crypto_LUKS || echo btrfs)" \
    "$(guest "blkid -p -s TYPE -o value /dev/$root")"
verify 'the installer locked the disk again' no "$(guest '[ -e /dev/mapper/hixos-root ] && echo yes || echo no')"
guest 'efibootmgr -v' >"$smoke_dir/efibootmgr.txt"
stop_vm

log "Windows after the installation"
verify 'partition table of the Windows disk' "$table_before" "$(partition_table)"
verify 'NTFS partition' "$ntfs_before" "$(region 117 300 | sha256sum)"
esp_after=$(esp_files)
if [[ "$scenario" == dualboot ]]; then
    verify 'Windows files on the ESP' "$esp_before" "$(grep -v '  ./EFI/hixos/' <<<"$esp_after")"
    verify 'new files on the ESP' \
        'grubx64.efi menu/grubx64.efi menu/mmx64.efi menu/refind.conf menu/shimx64.efi mmx64.efi shimx64.efi' \
        "$(sed -n 's|.*  \./EFI/hixos/||p' <<<"$esp_after" | grep -v '^menu/icons/' | LC_ALL=C sort | xargs)"
else
    verify 'whole Windows disk' "$disk_before" "$(sha256sum <"$windows")"
fi

log "first boot"
start_vm 2-first-boot
wait_chooser 0
screenshot 18-chooser-hixos
keys right
sleep 1
screenshot 19-chooser-windows
keys left ret
sleep 1.5
screenshot 20-limine-menu
if [[ $encrypted == yes ]]; then
    log "passphrase of the disk: a long wait, a wrong one, then the recovery key"
    wait_prompt || give_up "no question about the disk"
    # systemd gives up on an ordinary disk after 90 s
    sleep 100
    screenshot 26-disk-passphrase
    type_text 'not the right one'
    keys ret
    sleep 8
    screenshot 27-wrong-passphrase
    # Not in $(...): the connection belongs to this shell
    if limit=5 agent_connect; then opened=yes; else opened=no; fi
    verify 'the wrong passphrase does not open the disk' no "$opened"
fi
unlock "$recovery_key"
wait_system 21-login-screen
marker=marker-$(od -An -N 16 -tx1 /dev/urandom | tr -d ' \n')
guest "touch /home/tester/$marker; sync"
guest "scenario=$scenario; encrypted=$encrypted; $(<"$here/installed-report.sh")" | tee -a "$report"
guest 'cat /boot/limine.conf' >"$smoke_dir/limine.conf"
guest 'cat /etc/hixos/secureboot/mok.crt' >"$tmp/mok.crt"
guest 'stat -c "%a %U" /etc/hixos/secureboot/mok.key' | { read -r mode; verify 'private key permissions' '600 root' "$mode"; }

log "firewall, seen from outside"
# shellcheck disable=SC2016
guest 'cd /run && for port in 8000 1716; do systemd-run --quiet --unit "test-$port" python -m http.server "$port"; done; sleep 2'
verify 'KDE Connect port is open' yes "$(curl -fs --max-time 5 -o /dev/null http://127.0.0.1:11716/ && echo yes || echo no)"
verify 'other ports are closed' no "$(curl -fs --max-time 5 -o /dev/null http://127.0.0.1:18000/ && echo yes || echo no)"
guest 'systemctl stop test-8000 test-1716'

if [[ "$scenario" == dualboot ]]; then
    log "programs in the desktop of the new user"
    guest "$(<"$here/programs-report.sh")" 2>"$smoke_dir/programs.log" | tee -a "$report"
    screenshot 22-tradingview-claude
    log "update reminder"
    # Whether Arch has updates right now is a matter of luck, so make some up
    guest "mkdir -p /tmp/updates; cd /tmp/updates
        printf '#!/bin/sh\necho \"linux 1-1 -> 2-1\"\n' >checkupdates; printf '#!/bin/sh\necho linux\n' >arch-audit; chmod 755 . *
        ${user_prefix/hixos/tester} systemd-run --user --quiet --unit=test-update --setenv=PATH=/tmp/updates:/usr/bin hixos-update-check"
    sleep 6
    screenshot 25-update-reminder
    verify 'the reminder waits for an answer' active "$(guest "${user_prefix/hixos/tester} systemctl --user is-active test-update")"
    guest "${user_prefix/hixos/tester} systemctl --user stop test-update"
    guest "pkill -x tradingview; ${user_prefix/hixos/tester} systemd-run --user --quiet --unit=test-steam steam"
    # KWin lists the open windows to KRunner. A running process proves nothing:
    # Steam works for a while before it shows anything.
    steam_window="${user_prefix/hixos/tester} busctl --user call org.kde.KWin /WindowsRunner org.kde.krunner1 Match s Steam"
    verify 'Steam shows its window' yes "$(guest "for i in {1..240}; do $steam_window 2>/dev/null | grep -i '\"[^\"]*steam' >/dev/null && { echo yes; exit; }; sleep 1; done; echo no")"
    sleep 10
    screenshot 23-steam
    guest "journalctl -b _UID=1000 --no-pager | tail -n 150; $steam_window" >"$smoke_dir/steam.log" 2>&1 || true
    log "HixOS Dock on an encrypted disk"
    guest 'pkill -x steam; sleep 5' || true
    switch_look "${user_prefix/hixos/tester}" org.hixos.dock
    sleep 40
    screenshot 24-dock
    guest 'loginctl terminate-user tester; rm -f /etc/sudoers.d/99-test /etc/plasmalogin.conf.d/99-test.conf; systemctl restart plasmalogin' || true
else
    log "login with the password"
    tester="${user_prefix/hixos/tester} HOME=/home/tester"
    type_text 'correct horse'
    keys ret
    guest "for i in {1..90}; do $tester systemctl --user is-active -q plasma-plasmashell.service 2>/dev/null && exit; sleep 1; done" || true
    sleep 15
    # kwallet-pam makes it from the login password, so no program has to ask
    verify 'wallet of the new user' kdewallet.kwl "$(guest 'cd /home/tester/.local/share/kwalletd && ls *.kwl' 2>/dev/null || true)"
    check_web_app "$tester" chatgpt.com 24-chatgpt
    guest 'loginctl terminate-user tester; systemctl restart plasmalogin' || true
fi

log "Windows gets another number in the firmware"
# shellcheck disable=SC2016
if guest 'set -e
    number() { efibootmgr | sed -nE "s/^Boot([0-9A-F]{4})\*? Windows Boot Manager.*/\1/p"; }
    order=$(efibootmgr | sed -n "s/^BootOrder: //p"); old=$(number)
    efibootmgr -q -b "$old" -B
    # With a number of its own: efibootmgr would take the free one again
    efibootmgr -q -c -b 00AA -d /dev/vda -p 1 -L "Windows Boot Manager" -l "\\EFI\\Microsoft\\Boot\\bootmgfw.efi"
    new=$(number); echo "$old -> $new"; [ "$new" = 00AA ]; efibootmgr -q -o "${order//$old/$new}"
    systemctl start hixos-boot-menu.service
    . /etc/hixos/boot.conf; mount -o ro "PARTUUID=$ESP_PARTUUID" /mnt
    grep -q "firmware_bootnum $new" /mnt/EFI/hixos/menu/refind.conf; umount /mnt; efibootmgr' >"$smoke_dir/new-number.txt" 2>&1; then
    echo "ok: the chooser follows the number" | tee -a "$report"
else
    echo "FAIL: the chooser has an old number of Windows" | tee -a "$report"
fi

# ---------- updates from a repository like the public one ----------
# Its key exists only for this test. Installed systems get it the way they get
# the real one: from the files of hixos-keyring.
log "test repositories"
export GNUPGHOME=$tmp/gnupg
mkdir -m 700 "$GNUPGHOME"
new_key() { # name: a main key and a subkey for signatures, prints the fingerprint
    local fingerprint
    gpg --batch --quiet --passphrase '' --quick-generate-key "$1" ed25519 cert never
    fingerprint=$(gpg --list-keys --with-colons "=$1" | awk -F: '/^fpr/ {print $10; exit}')
    gpg --batch --quiet --passphrase '' --quick-add-key "$fingerprint" ed25519 sign 2y
    echo "$fingerprint"
}
newer_package() { # name, command to run in its files: the next pkgrel
    local file version next
    file=$(compgen -G "$packages/$1-[0-9]*.pkg.tar.zst")
    rm -rf -- "$work/package"
    mkdir -p -- "$work/package" "$work/built"
    bsdtar -xpf "$file" -C "$work/package"
    version=$(sed -n 's/^pkgver = //p' "$work/package/.PKGINFO")
    next=${version%-*}-$((${version##*-} + 1))
    sed -i "s/^pkgver = .*/pkgver = $next/" "$work/package/.PKGINFO"
    # The list of checksums is optional, and it is wrong now
    rm -f -- "$work/package/.MTREE" "$work/package/.BUILDINFO"
    (cd "$work/package" && eval "$2" && bsdtar --zstd -cf "$work/built/$(basename -- "${file/"$version"/"$next"}")" -- .[A-Z]* *)
    echo "$next"
}
cp -R -- "$packages" "$work/built"
rm -f -- "$work"/built/hixos.*
key=$(new_key 'HixOS test')
stranger=$(new_key 'Somebody else')
gpg --export "$key" >"$work/hixos.gpg"
www=$work/www
mkdir -- "$www" "$work/nothing"
# The system has the packages of the ISO, then newer ones are published
SIGN_KEY=$key KEYRING=$work/hixos.gpg "$here/prepare-repo.sh" "$work/built" "$work/nothing" "$www/first"
rm -f -- "$work"/built/{hixos-boot,shim-signed-bin}-[0-9]*
# A new comment gives another signature of Limine and another menu on the ESP
new_boot=$(newer_package hixos-boot 'echo "# update test" | tee -a usr/bin/hixos-sign-limine >>usr/share/hixos/boot-menu/refind.conf')
new_shim=$(newer_package shim-signed-bin true)
SIGN_KEY=$key KEYRING=$work/hixos.gpg "$here/prepare-repo.sh" "$work/built" "$www/first" "$www/good"
SIGN_KEY=$stranger "$here/prepare-repo.sh" "$work/built" "$www/first" "$www/stranger"
cp -R -- "$www/good" "$www/unsigned"
rm -- "$www"/unsigned/*.sig
verify 'only new versions are published' 2 "$(find "$www/good" -name '*.pkg.tar.zst' | wc -l)"
# Seen from the VM as 10.0.2.2
python -m http.server 18080 --bind 127.0.0.1 --directory "$www" >"$smoke_dir/repo-server.log" 2>&1 &
server_pid=$!

log "subscribe the installed system"
guest "base64 -d <<<'$(base64 -w 0 "$work/hixos.gpg")' >/usr/share/pacman/keyrings/hixos.gpg
    echo $key:4: >/usr/share/pacman/keyrings/hixos-trusted
    pacman-key --populate hixos
    grep -qxF '[hixos]' /etc/pacman.conf ||
        sed -i '/^\[core\]\$/i [hixos]\nSigLevel = Required DatabaseOptional\nInclude = /etc/pacman.d/hixos-mirrorlist\n' /etc/pacman.conf" \
    >"$smoke_dir/subscribe.log" 2>&1 || echo "FAIL: cannot add the test key" | tee -a "$report"
use_repo() { guest "echo 'Server = http://10.0.2.2:$1' >/etc/pacman.d/hixos-mirrorlist"; }
installed='pacman -Q hixos-boot shim-signed-bin | cut -d " " -f 2 | xargs'
old_versions=$(guest "$installed")
loader_in() { # folder on the ESP
    # shellcheck disable=SC2016
    guest '. /etc/hixos/boot.conf; mount -o ro "PARTUUID=$ESP_PARTUUID" /mnt
        cd "/mnt/EFI/'"$1"'" && sha256sum shimx64.efi mmx64.efi grubx64.efi; cd /; umount /mnt'
}
loader_before=$(loader_in hixos)
snapshots='snapper --csvout list --columns number | tail -n +2 | xargs'
snapshots_before=$(guest "$snapshots")
expect_no_update() { # name, address, text in the message
    use_repo "$2"
    if guest 'LC_ALL=C pacman -Syu --noconfirm hixos-boot shim-signed-bin' >"$smoke_dir/update-$1.log" 2>&1; then
        echo "FAIL: pacman accepted: $1" | tee -a "$report"
    fi
    verify "$1: pacman says why" yes "$(grep -qE "$3" "$smoke_dir/update-$1.log" && echo yes || echo no)"
    verify "$1: nothing was installed" "$old_versions" "$(guest "$installed")"
    guest 'rm -f /var/cache/pacman/pkg/{hixos-boot,shim-signed-bin}-*'
}
expect_no_update unreachable 18081/good 'failed to synchronize all databases'
expect_no_update unsigned 18080/unsigned 'pkg\.tar\.zst\.sig.*404|required signature'
expect_no_update stranger 18080/stranger 'required key missing from keyring|unknown trust|invalid or corrupted package'
verify 'failed updates make no snapshots' "$snapshots_before" "$(guest "$snapshots")"

log "update of everything with a new kernel image and Limine, then a removed package"
use_repo 18080/good
guest 'runuser -u tester -- hixos-update-check --print' >"$smoke_dir/update-check.log" 2>&1 || echo "FAIL: hixos-update-check" | tee -a "$report"
verify 'the check sees our packages too' 'hixos-boot shim-signed-bin' \
    "$(grep -oE '^(hixos-boot|shim-signed-bin) ' "$smoke_dir/update-check.log" | xargs)"
guest 'pacman -Syu --noconfirm linux limine' >"$smoke_dir/update.log" 2>&1 || echo "FAIL: pacman update" | tee -a "$report"
kill "$server_pid" 2>/dev/null || true
verify 'updated packages' "$new_boot $new_shim" "$(guest "$installed")"
loader_after=$(loader_in hixos)
verify 'the new loader is on the ESP' no "$([[ "$loader_after" == "$loader_before" ]] && echo yes || echo no)"
verify 'the old loader is still there' "$loader_before" "$(loader_in hixos/previous)"
# shellcheck disable=SC2016
verify 'the boot entry for it is the last one' 'HixOS Previous Loader' \
    "$(guest 'last=$(efibootmgr | sed -n "s/^BootOrder:.*,//p"); efibootmgr | sed -nE "s/^Boot$last\*? ([^\t]*).*/\1/p"')"
guest 'pacman -Rdd --noconfirm plasma-login-manager' >"$smoke_dir/break.log" 2>&1 || echo "FAIL: pacman remove" | tee -a "$report"
sleep 20
guest 'snapper --csvout list --columns number,type,description; limine-snapper-list || true' >"$smoke_dir/snapshots.txt" 2>&1 || true
guest 'cat /boot/limine.conf' >"$smoke_dir/limine-after-update.conf"
# 1 is from the installer, then a pair for each command. 0 is the running system.
expected=$(guest "$snapshots")
verify 'a pair of snapshots for each command' $(($(wc -w <<<"$snapshots_before") + 4)) "$(wc -w <<<"$expected")"
verify 'snapshots in the boot menu' "${expected#0 }" \
    "$(grep -oP '/@/\.snapshots/\K[0-9]+(?=/snapshot)' "$smoke_dir/limine-after-update.conf" | sort -nu | xargs)"
# 3 s are enough for a person, but not for the screenshots below
guest "sed -i 's/^timeout:.*/timeout: 15/' /boot/limine.conf"

log "restart into Windows from the desktop"
offset=$(stat -c %s "$serial")
guest 'systemd-run --quiet --on-active=1 hixos-windows --now'
verify 'the Windows button' yes "$(wait_serial 'starting Boot[0-9A-F]+ "Windows Boot Manager"' 120 "$offset" && wait_serial 'UEFI Interactive Shell' 60 "$offset" && echo yes || echo no)"
quit_vm

log "Secure Boot with the key of the installed system"
virt-fw-vars --loglevel warning --inplace "$tmp/vars.fd" --enroll-microsoft --secure-boot \
    --add-mok 605dab50-e046-4300-abb6-3dd810dd8b23 "$tmp/mok.crt"
start_vm 3-secure-boot
wait_chooser 0
keys ret
sleep 4
keys ret
unlock "$passphrase"
wait_system 30-broken-system
secure_boot='od -An -tu1 -j4 -N1 /sys/firmware/efi/efivars/SecureBoot-8be4df61-93ca-11d2-aa0d-00e098032b8c | tr -d " "'
verify 'Secure Boot is on' 1 "$(guest "$secure_boot")"
verify 'the login manager is gone' no "$(guest '[ -e /usr/bin/plasmalogin ] && echo yes || echo no')"

log "boot the snapshot from the menu"
offset=$(stat -c %s "$serial")
# In the background: a direct reboot never answers
guest 'systemd-run --quiet --on-active=1 systemctl reboot'
wait_chooser "$offset"
keys ret
sleep 4
# Nothing may happen. An open editor would swallow the keys below.
keys e
sleep 1
# linux → linux-lts → Snapshots, open it. The newest two belong to the removal,
# the third is after the update and the fourth before it.
keys down down ret
sleep 1
screenshot 31-snapshots-menu
keys down down down down ret
sleep 1
keys down
screenshot 32-snapshot-entry
keys ret
unlock "$passphrase"
wait_system 33-in-snapshot
guest 'cat /proc/cmdline; findmnt -no FSTYPE,SOURCE /; ls -l /usr/bin/plasmalogin' >"$smoke_dir/in-snapshot.txt" 2>&1 || true
verify 'root is a writable layer over the snapshot' overlay "$(guest 'findmnt -no FSTYPE /')"
verify 'the snapshot is from before the update' "$old_versions" "$(guest "$installed")"
verify 'the login manager is back in the snapshot' yes "$(guest '[ -e /usr/bin/plasmalogin ] && echo yes || echo no')"

log "restore the snapshot"
# It asks to confirm, then for a description. Every question reads all the input
# that is there, and the end of input is an endless loop, so answer one by one.
# shellcheck disable=SC2016
guest 'export LC_ALL=C.UTF-8; cd /run; mkfifo answers; exec 3<>answers; : >restore.log
    timeout -k 5 300 limine-snapper-restore <&3 >restore.log 2>&1 &
    answer() { for _ in {1..120}; do grep -qF "$1" restore.log && break; sleep 0.5; done; echo "$2" >&3; }
    # The prompts are translated, so look for the parts that are not
    answer "[r/l/c]" r
    answer "@: " ""
    answer "[Y/n]" n
    status=0; wait $! || status=$?
    cat restore.log; exit $status' >"$smoke_dir/restore.log" 2>&1 || echo "FAIL: limine-snapper-restore" | tee -a "$report"
stop_vm
start_vm 4-restored
wait_chooser 0
keys ret
sleep 4
# The second kernel, for a day when the first one does not work
keys down ret
unlock "$passphrase"
wait_system 40-restored
verify 'the spare kernel' yes "$(guest 'uname -r' | sed 's/.*-lts.*/yes/')"
verify 'root after the restore' btrfs "$(guest 'findmnt -no FSTYPE /')"
verify 'the login manager after the restore' active "$(guest 'systemctl is-active plasmalogin')"
verify 'Secure Boot after the restore' 1 "$(guest "$secure_boot")"
verify 'packages after the restore' "$old_versions" "$(guest "$installed")"

log "the loader from before the update"
offset=$(stat -c %s "$serial")
# shellcheck disable=SC2016
guest 'efibootmgr -q -n "$(efibootmgr | sed -nE "s/^Boot([0-9A-F]{4})\*? HixOS Previous Loader.*/\1/p")"
    systemd-run --quiet --on-active=1 systemctl reboot'
verify 'the firmware starts the previous loader' yes \
    "$(wait_serial 'starting Boot[0-9A-F]+ "HixOS Previous Loader"' 120 "$offset" && echo yes || echo no)"
sleep 4
keys ret
unlock "$passphrase"
wait_system 41-previous-loader
verify 'Secure Boot with the previous loader' 1 "$(guest "$secure_boot")"
guest hixos-boot-deploy >"$smoke_dir/deploy-old.log" 2>&1 || echo "FAIL: hixos-boot-deploy after the restore" | tee -a "$report"
verify 'the old loader is back in its place' "$loader_before" "$(loader_in hixos)"
stop_vm

log "Windows from the chooser"
# The stand-in for Windows is not signed, so this part runs without Secure Boot
virt-fw-vars --loglevel warning --inplace "$tmp/vars.fd" --set-false SecureBootEnable
windows_starts() { # name of the check
    if wait_serial 'UEFI Interactive Shell' 60 0; then
        echo "ok: $1 starts bootmgfw.efi" | tee -a "$report"
    else
        echo "FAIL: $1 did not start bootmgfw.efi" | tee -a "$report"
    fi
    verify "restart before Windows, $1" yes "$(grep -acE 'starting Boot[0-9A-F]+ "Windows Boot Manager"' "$serial" | sed 's/^[1-9].*/yes/')"
}
start_vm 5-windows
wait_chooser 0
keys right
sleep 1
keys ret
windows_starts 'the chooser'
screenshot 51-windows
quit_vm

log "Windows from Limine, without the chooser"
start_vm 6-windows-limine
wait_chooser 0
keys ret
sleep 4
# linux → HixOS → Windows
keys up up
screenshot 52-windows-in-limine
keys ret
windows_starts 'Limine'
quit_vm

log "a file of the user on the disk"
# Without encryption it has to be there, otherwise this check proves nothing
verify 'anyone can read the disk' "$([[ $encrypted == yes ]] && echo no || echo yes)" \
    "$(on_disk "$([[ "$scenario" == dualboot ]] && echo "$windows" || echo "$linux")" "$marker")"

log "Windows files at the end"
verify 'partition table at the end' "$table_before" "$(partition_table)"
verify 'NTFS partition at the end' "$ntfs_before" "$(region 117 300 | sha256sum)"
verify 'Windows files on the ESP at the end' "$esp_before" "$(esp_files | grep -v '  ./EFI/hixos/')"

! grep -q '^FAIL' "$report" || die "$(grep -c '^FAIL' "$report") check(s) failed"
echo "test-install: all checks passed"

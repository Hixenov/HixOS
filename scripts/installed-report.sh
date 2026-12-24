#!/usr/bin/env bash
# Runs inside the freshly installed test system as root, sent by test-install.sh
set -uo pipefail
export LC_ALL=C.UTF-8
# dualboot: everything is installed, second-disk: only the desktop
scenario=${scenario:-dualboot}
encrypted=${encrypted:-yes}

check() { # name, expected, actual
    if [[ "$3" == "$2" ]]; then echo "ok: $1 = $3"; else echo "FAIL: $1: expected '$2', got '$3'"; fi
}
yes_if() { if "$@" >/dev/null 2>&1; then echo yes; else echo no; fi; }

check os-release hixos "$(sed -n 's/^ID=//p' /etc/os-release)"
check hostname hixos "$(</etc/hostname)"
check timezone Asia/Yerevan "$(timedatectl show -P Timezone)"
check language LANG=ru_RU.UTF-8 "$(grep ^LANG= /etc/locale.conf)"
check locales 'en_US.utf8 ru_RU.utf8' "$(locale -a | grep -E '^(en_US|ru_RU)\.utf8$' | sort | xargs)"
for unit in plasmalogin NetworkManager limine-snapper-sync snapper-cleanup.timer; do
    check "$unit" active "$(systemctl is-active "$unit")"
done
if [[ "$encrypted" == yes ]]; then
    check 'the system is encrypted' 'crypt LUKS2' \
        "$(lsblk -dno TYPE "$(findmnt -nvo SOURCE /)") $(cryptsetup status hixos-root | awk '/type:/ {print $2}')"
    container=$(cryptsetup status hixos-root | awk '/device:/ {print $2}')
    check 'keys of the disk: passphrase and recovery key' '2 1' \
        "$(cryptsetup luksDump "$container" | grep -cE '^ +[0-9]+: luks2$') $(cryptsetup luksDump "$container" | grep -c systemd-recovery)"
    check 'TRIM works' yes "$(yes_if grep -w discards <(cryptsetup status hixos-root))"
else
    check 'the system is not encrypted' part "$(lsblk -dno TYPE "$(findmnt -nvo SOURCE /)")"
fi
check 'root subvolume' '/@' "$(findmnt -no FSROOT /)"
check 'other subvolumes' '/@home /@log /@pkg' \
    "$({ findmnt -no FSROOT /home; findmnt -no FSROOT /var/log; findmnt -no FSROOT /var/cache/pacman/pkg; } | xargs)"
esp=$(sed -n 's/^ESP_PARTUUID=//p' /etc/hixos/boot.conf)
check 'ESP is not mounted' '' "$(findmnt -no TARGET "PARTUUID=$esp")"
check 'ESP is not in fstab' '' "$(grep -iE "$esp|/efi" /etc/fstab)"
check 'both kernels in the menu' 2 "$(grep -cE '^ *//(linux|linux-lts)$' /boot/limine.conf)"
check 'kernel hashes in the menu' yes "$(yes_if grep -E 'path: boot\(\):.*#[0-9a-f]{128}' /boot/limine.conf)"
check 'Windows in the menu' yes "$(yes_if grep -x '/Windows' /boot/limine.conf)"
check 'first boot entry' 'HixOS Boot Menu' "$(efibootmgr | awk '/^BootOrder:/ {split($2, o, ",")} END {print o[1]}' |
    xargs -I{} sh -c "efibootmgr | sed -nE 's/^Boot{}\*? ([^\t]*).*/\1/p'")"
check 'spare boot entry without the chooser' 1 "$(efibootmgr | grep -cP '^Boot[0-9A-F]{4}\*? HixOS(\t|$)')"
check 'boot entries of Limine itself' 0 "$(efibootmgr | grep -c 'limine')"
check 'snapper config' root "$(snapper --csvout list-configs --columns config | tail -n 1)"
check 'snapshot of the fresh system' '1,single,,fresh install' \
    "$(snapper --csvout list --columns number,type,cleanup,description | sed -n '/^1,/p')"
check 'resolv.conf in this snapshot' ../run/systemd/resolve/stub-resolv.conf \
    "$(readlink /.snapshots/1/snapshot/etc/resolv.conf)"
check 'this snapshot is in the boot menu' yes \
    "$(yes_if grep '/@/.snapshots/1/snapshot' /boot/limine.conf)"
check 'the user is in wheel' yes "$(yes_if sh -c 'id -nG tester | grep -w wheel')"
check 'no live user' no "$(yes_if id hixos)"
check 'sudo asks for a password' no "$(yes_if runuser -u tester -- sudo -n true)"
check 'no repository of the live image' no "$(yes_if grep -F 'hixos-repo' /etc/pacman.conf)"
if [[ -e /usr/share/pacman/keyrings/hixos.gpg ]]; then
    check 'the HixOS repository comes first' hixos "$(pacman-conf --repo-list | head -n 1)"
    check 'signatures of HixOS packages' 'PackageRequired PackageTrustedOnly' \
        "$(pacman-conf --repo hixos SigLevel | grep '^Package' | sort | xargs)"
    check 'the HixOS key is trusted' yes "$(yes_if grep -E '^pub:[fu]:' \
        <(gpg --homedir /etc/pacman.d/gnupg --list-keys --with-colons "$(cut -d : -f 1 /usr/share/pacman/keyrings/hixos-trusted | head -n 1)"))"
else
    check 'no HixOS repository without a key' '' "$(pacman-conf --repo-list | grep -x hixos)"
fi
check 'terminal settings for the user' yes "$(yes_if test -s /home/tester/.config/fish/config.fish)"
check 'nothing unsigned on /boot' '' "$(find /boot -iname '*.efi' -printf '%p ')"
check 'firewall' 'active hixos' "$(systemctl is-active firewalld) $(firewall-cmd --get-default-zone)"
check 'open services' 'dhcpv6-client kdeconnect' "$(firewall-cmd --list-services | tr ' ' '\n' | sort | xargs)"
check 'kernel settings' '1 1 1' "$(sysctl -n kernel.kptr_restrict kernel.kexec_load_disabled kernel.unprivileged_bpf_disabled | xargs)"
check 'LLMNR' no "$(resolvectl llmnr | sed -n 's/^Global: //p')"
check 'editor of the boot menu' 'editor_enabled: no' "$(grep '^editor_enabled' /boot/limine.conf)"
check 'update reminder' enabled "$(yes_if test -L /usr/lib/systemd/user/timers.target.wants/hixos-update-check.timer | sed 's/yes/enabled/')"
check 'open ports' '' "$(firewall-cmd --list-ports)"
initramfs=$(find /boot -name '*initramfs*' -size +1M | sort | head -n 1)
if [[ "$scenario" == dualboot ]]; then
    # All programs, and the driver for a made-up RTX 5080
    for kernel in /usr/lib/modules/*/; do
        kernel=$(basename "$kernel")
        check "NVIDIA module for $kernel" yes "$(yes_if modinfo -k "$kernel" nvidia_drm)"
    done
    check 'NVIDIA module licence' 'Dual MIT/GPL' "$(modinfo -F license nvidia)"
    check 'nouveau is switched off' yes "$(yes_if grep -x 'blacklist nouveau' <(modprobe --showconfig))"
    check 'no nouveau in the initramfs' 0 "$(lsinitcpio "$initramfs" | grep -c nouveau)"
    check 'programs' '' "$(pacman -Q hixos-gaming hixos-dev hixos-apps lib32-nvidia-utils 2>&1 >/dev/null)"
    check 'no driver for another card' no "$(yes_if pacman -Q lib32-vulkan-radeon)"
    check 'groups of the user' 'yes no' "$(yes_if sh -c 'id -nG tester | grep -w gamemode') $(yes_if sh -c 'id -nG tester | grep -w docker')"
    check 'Docker waits for its first use' 'active inactive' "$(systemctl is-active docker.socket) $(systemctl is-active docker.service)"
    check 'Docker runs a container' yes "$(yes_if grep 'Hello from Docker' <(docker run --rm hello-world 2>&1))"
    check 'Flathub' flathub "$(flatpak remotes --system --columns=name | xargs)"
else
    check 'no programs that nobody asked for' no "$(yes_if pacman -Q steam)"
    check 'no driver of NVIDIA' no "$(yes_if pacman -Q nvidia-utils)"
fi
check 'failed units' '' "$(systemctl --failed --plain --no-legend | awk '{print $1}' | xargs)"

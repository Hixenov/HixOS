#!/usr/bin/env bash
# Second half of hixos-install: boot chain and snapshots. Runs in the live
# system with the new one mounted at $1. Formats nothing.
set -euo pipefail

target=$1 root_uuid=$2 esp_partuuid=$3 fallback=$4 windows=$5 user=$6 only_nvidia=$7
chroot() { arch-chroot "$target" "$@"; }
step() { echo "==> $*"; }

step "Локаль, консоль, pacman"
sed -i 's/^#\(en_US.UTF-8 UTF-8\)/\1/' "$target/etc/locale.gen"
chroot locale-gen
printf 'KEYMAP=us\nFONT=ter-v18n\n' >"$target/etc/vconsole.conf"

step "Настройки пользователя"
# archinstall creates the user before it installs our packages, so the home
# folder misses the files that they put into /etc/skel
chroot runuser -u "$user" -- cp -rT --update=none /etc/skel "/home/$user"
has() { [[ -e "$target/$1" ]]; }
# Lets GameMode change the priority of a game
! has usr/lib/sysusers.d/gamemode.conf || chroot usermod -aG gamemode "$user"

step "Службы и файрвол"
# Nobody gets into the docker group: it is the same as root without a password
! has usr/lib/systemd/system/docker.socket || chroot systemctl enable docker.socket
! has usr/lib/systemd/system/switcheroo-control.service || chroot systemctl enable switcheroo-control.service
chroot firewall-offline-cmd --set-default-zone=hixos
chroot systemctl enable firewalld.service

step "Загрузка: shim, Limine, ядра"
install -d "$target/etc/hixos" "$target/etc/kernel"
printf 'ESP_PARTUUID=%s\nFALLBACK=%s\nMENU=%s\n' "$esp_partuuid" "$fallback" "$windows" >"$target/etc/hixos/boot.conf"
echo "rw root=UUID=$root_uuid rootflags=subvol=/@ quiet" >"$target/etc/kernel/cmdline"
if [[ "$only_nvidia" == yes ]]; then
    install -d "$target/etc/mkinitcpio.conf.d"
    cat >"$target/etc/mkinitcpio.conf.d/zz-nvidia.conf" <<'CONF'
# Written by hixos-install, read after hixos.conf. The kms hook would only put
# nouveau and its big firmware into the initramfs, see ArchWiki: NVIDIA. Remove
# this file after a change to a card of another maker.
HOOKS=($(printf '%s\n' "${HOOKS[@]}" | grep -vx kms))
CONF
fi
cp -- "$target/usr/share/hixos/limine/hixos-wallpaper.png" "$target/boot/"
{
    cat -- "$target/usr/share/hixos/limine/theme.conf"
    # After the system chooser this menu is only for snapshots and linux-lts
    # The editor would give root to anyone at the keyboard, through init=/bin/bash
    printf 'editor_enabled: no\ntimeout: %s\ndefault_entry: HixOS/linux\n' "$([[ "$windows" == yes ]] && echo 3 || echo 5)"
    if [[ "$windows" == yes ]]; then
        # Restart through the firmware, so nothing of ours runs before Windows
        printf '\n/Windows\n    protocol: efi_boot_entry\n    entry: Windows Boot Manager\n'
    fi
} >"$target/boot/limine.conf"
# Images from the stock mkinitcpio hook. Ours go to /boot/<machine-id>/.
rm -f -- "$target"/boot/vmlinuz-* "$target"/boot/initramfs-*.img
# Not pacstrap: it reads /etc/pacman.d/hooks of the live system, so the hook
# overrides of hixos-boot would not work and limine-install would add its own
# unsigned loader and boot entry
mount --mkdir --bind /opt/hixos-repo "$target/opt/hixos-repo"
chroot pacman -Sy --noconfirm hixos-boot
umount "$target/opt/hixos-repo"
rmdir "$target/opt/hixos-repo"
if ! grep -q 'protocol: linux' "$target/boot/limine.conf"; then
    echo "post-install: no kernel entries in limine.conf" >&2
    exit 1
fi

step "Снапшоты"
chroot snapper --no-dbus -c root create-config /
chroot snapper --no-dbus -c root set-config \
    TIMELINE_CREATE=no NUMBER_CLEANUP=yes NUMBER_LIMIT=10 NUMBER_LIMIT_IMPORTANT=5 NUMBER_MIN_AGE=0
chroot systemctl enable snapper-cleanup.timer limine-snapper-sync.service

step "Обновления HixOS"
# The repository of the live medium is not there later, the public one takes its
# place. It goes before [core]: the boot packages must be the tested ones.
sed -i '/^\[hixos\]$/,/^$/d' "$target/etc/pacman.conf"
if has usr/share/pacman/keyrings/hixos.gpg; then
    chroot pacman-key --populate hixos
    sed -i '/^\[core\]$/i [hixos]\nSigLevel = Required DatabaseOptional\nInclude = /etc/pacman.d/hixos-mirrorlist\n' \
        "$target/etc/pacman.conf"
else
    echo "В этом образе нет ключа репозитория HixOS, наши пакеты сами обновляться не будут"
fi

step "Запись загрузчика на ESP"
chroot hixos-boot-deploy --register

# arch-chroot needs the resolv.conf of the live system until here
ln -sf ../run/systemd/resolve/stub-resolv.conf "$target/etc/resolv.conf"

step "Снимок чистой системы"
# Last, so it has everything above. No cleanup algorithm: it is never deleted.
# limine-snapper-sync.service only sees snapshots made while it runs, so put this
# one into the menu here. The system is ready by now, a failure must not stop it.
if ! arch-chroot -r "$target" snapper --no-dbus -c root create --description 'fresh install' ||
    ! arch-chroot -r "$target" limine-snapper-sync; then
    echo "Снимок не получился, сделай его после первого запуска: sudo snapper create --description 'fresh install'"
fi

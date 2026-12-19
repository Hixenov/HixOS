#!/usr/bin/env bash
# Second half of hixos-install: boot chain and snapshots. Runs in the live
# system with the new one mounted at $1. Formats nothing.
set -euo pipefail

target=$1 root_uuid=$2 esp_partuuid=$3 fallback=$4 windows=$5 user=$6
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

step "Загрузка: shim, Limine, ядра"
install -d "$target/etc/hixos" "$target/etc/kernel"
printf 'ESP_PARTUUID=%s\nFALLBACK=%s\n' "$esp_partuuid" "$fallback" >"$target/etc/hixos/boot.conf"
echo "rw root=UUID=$root_uuid rootflags=subvol=/@ quiet" >"$target/etc/kernel/cmdline"
cp -- "$target/usr/share/hixos/limine/hixos-wallpaper.png" "$target/boot/"
{
    cat -- "$target/usr/share/hixos/limine/theme.conf"
    printf 'timeout: 5\ndefault_entry: HixOS/linux\n'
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

# The repository lives on the live medium, so the new system cannot use it
sed -i '/^\[hixos\]$/,/^$/d' "$target/etc/pacman.conf"

step "Запись загрузчика на ESP"
chroot hixos-boot-deploy --register

# Last: arch-chroot needs the resolv.conf of the live system until here
ln -sf ../run/systemd/resolve/stub-resolv.conf "$target/etc/resolv.conf"

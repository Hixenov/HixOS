#!/usr/bin/env bash
# Build the ISO. Needs Arch Linux, root and: archiso base-devel ffmpeg git
# gnu-efi gradle librsvg python-numpy rust
# PKG_CACHE: optional folder that keeps built AUR packages between runs.
set -euo pipefail

repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
work_dir=${WORK_DIR:-/var/tmp/hixos-work}
out_dir=${OUT_DIR:-$repo/out}

die() { echo "build: $*" >&2; exit 1; }

(( EUID == 0 )) || die "run as root"
command -v mkarchiso >/dev/null || die "mkarchiso not found, install archiso"
# A checkout on exFAT or NTFS turns symlinks into plain files
[[ -L "$repo/profile/airootfs/etc/localtime" ]] ||
    die "symlinks are missing, clone the repository to a Linux file system"
[[ ! -e "$out_dir/repo" ]] || die "remove the packages of the last build: $out_dir/repo"
[[ ! -e "$work_dir" ]] || die "work directory exists, check and remove it: $work_dir"

mkdir -p -- "$out_dir" "$work_dir"

# Our own packages come from a local repository. The ISO carries a copy of it,
# because hixos-install needs these packages too.
packages=()
for pkgbuild in "$repo"/repo/*/PKGBUILD; do
    packages+=("$(basename -- "$(dirname -- "$pkgbuild")")")
done
"$repo/scripts/build-packages.sh" "$work_dir/repo" "${packages[@]}"
cp -a -- "$repo/profile" "$work_dir/profile"
mkdir -p -- "$work_dir/profile/airootfs/opt"
cp -a -- "$work_dir/repo" "$work_dir/profile/airootfs/opt/hixos-repo"
{
    cat -- "$repo/profile/pacman.conf"
    printf '\n[hixos]\nSigLevel = Optional TrustAll\nServer = file://%s\n' "$work_dir/repo"
} >"$work_dir/pacman.conf"

mkarchiso -v -r -C "$work_dir/pacman.conf" -w "$work_dir/iso" -o "$out_dir" "$work_dir/profile"

# The same files that the tests install, publish.yml signs them later
cp -a -- "$work_dir/repo" "$out_dir/repo"

cd "$out_dir"
for iso in *.iso; do
    [[ -e "$iso" ]] || die "mkarchiso produced no ISO"
    sha256sum -- "$iso" >"$iso.sha256"
done
ls -lh -- *.iso
cat -- *.iso.sha256

#!/usr/bin/env bash
# Build the ISO. Needs Arch Linux, root and the archiso package.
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
[[ ! -e "$work_dir" ]] || die "work directory exists, check and remove it: $work_dir"

mkdir -p -- "$out_dir"
mkarchiso -v -r -w "$work_dir" -o "$out_dir" "$repo/profile"

cd "$out_dir"
for iso in *.iso; do
    [[ -e "$iso" ]] || die "mkarchiso produced no ISO"
    sha256sum -- "$iso" >"$iso.sha256"
done
ls -lh -- *.iso
cat -- *.iso.sha256

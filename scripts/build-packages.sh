#!/usr/bin/env bash
# Build packages from repo/ into a local pacman repository named "hixos".
# Needs Arch Linux, root and: base-devel, plus the makedepends of the packages.
# PKG_CACHE: optional folder that keeps built packages of others (not hixos-*).
set -euo pipefail

repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
(( $# >= 2 )) || { echo "usage: ${0##*/} <output-dir> <package>..." >&2; exit 2; }
(( EUID == 0 )) || { echo "build-packages: run as root" >&2; exit 1; }
mkdir -p -- "$1"
out=$(realpath -- "$1")
shift

tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
# makepkg refuses to run as root. Build a copy as nobody (uid 65534).
mkdir "$tmp/src" "$tmp/home" "$tmp/pkg"
cp -R -- "$repo/repo" "$repo/branding" "$repo/installer" "$tmp/src/"
chown -R 65534:65534 "$tmp"
chmod 755 "$tmp"

for name in "$@"; do
    [[ -f "$repo/repo/$name/PKGBUILD" ]] || { echo "build-packages: no such package: $name" >&2; exit 1; }
    # The cache key is the content of the package folder
    key=$(find "$repo/repo/$name" -type f -print0 | sort -z | xargs -0 cat -- | sha256sum | cut -c 1-16)
    if [[ -n "${PKG_CACHE:-}" && "$name" != hixos-* ]] &&
        compgen -G "$PKG_CACHE/$key/*.pkg.tar.zst" >/dev/null; then
        echo "build-packages: $name from the cache"
        cp -- "$PKG_CACHE/$key"/*.pkg.tar.zst "$tmp/pkg/"
        continue
    fi
    mkdir "$tmp/new"
    chown 65534:65534 "$tmp/new"
    (
        cd "$tmp/src/repo/$name"
        # Dependencies between our own packages are not installed yet
        setpriv --reuid=65534 --regid=65534 --clear-groups \
            env HOME="$tmp/home" PKGDEST="$tmp/new" makepkg --nodeps --noconfirm
    )
    if [[ -n "${PKG_CACHE:-}" && "$name" != hixos-* ]]; then
        mkdir -p -- "$PKG_CACHE/$key"
        cp -- "$tmp/new"/*.pkg.tar.zst "$PKG_CACHE/$key/"
    fi
    mv -- "$tmp/new"/*.pkg.tar.zst "$tmp/pkg/"
    rmdir -- "$tmp/new"
done

install -m644 -t "$out" "$tmp"/pkg/*.pkg.tar.zst
repo-add -q "$out/hixos.db.tar.gz" "$out"/*.pkg.tar.zst
ls -l -- "$out"

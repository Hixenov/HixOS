#!/usr/bin/env bash
# Prepare the files for an update of the public package repository.
#
# usage: prepare-repo.sh <built> <published> <upload>
#   built      folder with the packages of a tested build
#   published  hixos.db.tar.gz and hixos.files.tar.gz of the public
#              repository, or an empty folder
#   upload     new folder for the files to upload, not made if nothing changed
#
# SIGN_KEY: fingerprint of the key in the GnuPG keyring of the caller. Without
# it the script only prints the changes. KEYRING: public keys that installed
# systems trust, every new signature is checked against them.
#
# A published version never changes: pacman of somebody may already have it.
# Needs pacman and gnupg.
set -euo pipefail

die() { echo "prepare-repo: $*" >&2; exit 1; }
(( $# == 3 )) || { echo "usage: ${0##*/} <built> <published> <upload>" >&2; exit 2; }
built=$1 published=$2 upload=$3
[[ -d "$built" && -d "$published" ]] || die "no such folder"
[[ ! -e "$upload" ]] || die "$upload exists"

declare -A old=() seen=()
if [[ -e "$published/hixos.db.tar.gz" ]]; then
    while IFS= read -r entry; do
        # name-version-release/
        entry=${entry%/desc}
        name=${entry%-*-*}
        old["$name"]=${entry#"$name"-}
    done < <(bsdtar -tf "$published/hixos.db.tar.gz" | grep '/desc$')
    (( ${#old[@]} > 0 )) || die "the published database is empty"
fi

new=()
for file in "$built"/*.pkg.tar.zst; do
    [[ -e "$file" ]] || die "no packages in $built"
    read -r name version < <(pacman -Qp "$file")
    # Lives only on the ISO
    [[ "$name" != hixos-installer ]] || continue
    # GitHub renames release files with other characters
    [[ "$(basename -- "$file")" =~ ^[A-Za-z0-9._+-]+$ ]] || die "bad file name: $file"
    [[ -z "${seen["$name"]:-}" ]] || die "$name is there twice"
    seen["$name"]=1
    if [[ -z "${old["$name"]:-}" ]]; then
        echo "new: $name $version"
    else
        case "$(vercmp "$version" "${old["$name"]}")" in
            0) continue ;;
            1) echo "update: $name ${old["$name"]} -> $version" ;;
            *) die "$name $version is older than the published ${old["$name"]}" ;;
        esac
    fi
    new+=("$file")
done
gone=()
for name in "${!old[@]}"; do
    [[ -z "${seen["$name"]:-}" ]] || continue
    echo "removed: $name ${old["$name"]}"
    gone+=("$name")
done
if (( ${#new[@]} + ${#gone[@]} == 0 )); then
    echo "prepare-repo: nothing to publish"
    exit 0
fi
[[ -n "${SIGN_KEY:-}" ]] || exit 0

mkdir -p -- "$upload"
if (( ${#old[@]} > 0 )); then cp -- "$published"/hixos.{db,files}.tar.gz "$upload/"; fi
for file in "${new[@]}"; do
    copy=$upload/$(basename -- "$file")
    cp -- "$file" "$copy"
    gpg --batch --quiet --local-user "$SIGN_KEY" --detach-sign --no-armor --output "$copy.sig" "$copy"
    if [[ -n "${KEYRING:-}" ]]; then
        gpgv --quiet --keyring "$(realpath -- "$KEYRING")" "$copy.sig" "$copy" ||
            die "installed systems would not trust the signature of $copy"
    fi
done
(( ${#new[@]} == 0 )) || repo-add -q "$upload/hixos.db.tar.gz" "$upload"/*.pkg.tar.zst
(( ${#gone[@]} == 0 )) || repo-remove -q "$upload/hixos.db.tar.gz" "${gone[@]}"
# A release keeps no symlinks. pacman asks for the short name.
for name in db files; do
    rm -f -- "$upload/hixos.$name" "$upload/hixos.$name".tar.gz.old
    cp -- "$upload/hixos.$name.tar.gz" "$upload/hixos.$name"
done
echo "prepare-repo: ${#new[@]} package(s) in $upload"

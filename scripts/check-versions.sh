#!/usr/bin/env bash
# Compare the packages in git with the published ones: pacman offers an update
# only for a higher version, so a changed package needs a new pkgver or pkgrel.
# Needs pacman for vercmp. The file is sources.txt of the published repository.
set -euo pipefail

(( $# == 1 )) || { echo "usage: ${0##*/} <published sources.txt>" >&2; exit 2; }
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
current=$("$here/package-sources.sh")

declare -A old_version=() old_hash=()
while read -r name version hash; do
    old_version["$name"]=$version old_hash["$name"]=$hash
done <"$1"

errors=0
while read -r name version hash; do
    old=${old_version["$name"]:-}
    [[ -n "$old" ]] || { echo "new: $name $version"; continue; }
    case "$(vercmp "$version" "$old")" in
        1) echo "update: $name $old -> $version" ;;
        0)
            [[ "$hash" == "${old_hash["$name"]}" ]] && continue
            echo "check-versions: $name was changed, but $version is already published. Raise pkgrel in repo/$name/PKGBUILD" >&2
            errors=$((errors + 1))
            ;;
        *)
            echo "check-versions: $name $version is older than the published $old" >&2
            errors=$((errors + 1))
            ;;
    esac
done <<<"$current"
(( errors == 0 )) || exit 1
echo "check-versions: ok"

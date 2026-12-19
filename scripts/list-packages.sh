#!/usr/bin/env bash
# Print every Arch package that the ISO, the installer and repo/ depend on,
# without the packages that are built from repo/ itself. Needs jq.
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
{
    grep -vE '^[[:space:]]*(#|$)' profile/packages.x86_64
    jq -r '.packages[], .kernels[]' installer/archinstall.json
    for pkgbuild in repo/*/PKGBUILD; do
        (
            depends=() makedepends=()
            # shellcheck source=/dev/null
            source "$pkgbuild"
            printf '%s\n' "${depends[@]}" "${makedepends[@]}"
        )
    done
} | sed 's/[<>=].*//' | sort -u | while read -r name; do
    if [[ -n "$name" && ! -d "repo/$name" ]]; then echo "$name"; fi
done

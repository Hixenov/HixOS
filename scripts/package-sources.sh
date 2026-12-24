#!/usr/bin/env bash
# Print "name version hash" for every package that we publish. The hash covers
# everything in git that the package is built from, so the same version with
# another hash means a forgotten pkgrel. Reads the index, not the disk.
set -euo pipefail

cd "$(git rev-parse --show-toplevel)"
for pkgbuild in repo/*/PKGBUILD; do
    name=$(basename -- "$(dirname -- "$pkgbuild")")
    # Lives only on the ISO
    [[ "$name" != hixos-installer ]] || continue
    # Folders that the recipe takes from the root of the repository
    mapfile -t extra < <(grep -oE '\.\./\.\./[a-z-]+' "$pkgbuild" | sed 's|.*/||' | sort -u)
    hash=$(git ls-files -s -- "repo/$name" "${extra[@]}" | sha256sum | cut -c 1-16)
    (
        epoch=
        # shellcheck source=/dev/null
        source "$pkgbuild"
        # shellcheck disable=SC2154
        echo "$name ${epoch:+$epoch:}$pkgver-$pkgrel $hash"
    )
done

#!/usr/bin/env bash
# Stage a symlink from a file system that cannot store one (exFAT, NTFS).
set -euo pipefail

if (( $# != 2 )); then
    echo "usage: ${0##*/} <path-in-repo> <target>" >&2
    exit 2
fi
path=$1
target=$2

cd "$(git rev-parse --show-toplevel)"
mkdir -p -- "$(dirname -- "$path")"
if [[ "$(git config --bool core.symlinks || echo true)" == false ]]; then
    # Git represents a symlink here as a file that holds the target, no newline
    printf '%s' "$target" >"$path"
else
    ln -sfn -- "$target" "$path"
fi
sha=$(printf '%s' "$target" | git hash-object -w --stdin)
git update-index --add --cacheinfo "120000,$sha,$path"
echo "staged $path -> $target"

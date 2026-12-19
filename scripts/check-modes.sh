#!/usr/bin/env bash
# Fail if the index lost a +x bit or a symlink, or gained CRLF line endings.
# Reads the index, not the disk, so it also works on exFAT.
set -euo pipefail

cd "$(git rev-parse --show-toplevel)"
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=core.quotePath GIT_CONFIG_VALUE_0=false

errors=0
fail() {
    echo "check-modes: $*" >&2
    errors=$((errors + 1))
}

declare -A mode=()
while IFS=$'\t' read -r meta path; do
    mode["$path"]=${meta%% *}
done < <(git ls-files -s)

# Scripts need +x. profiledef.sh is sourced by mkarchiso, not executed.
while IFS= read -r path; do
    [[ "$path" == profile/profiledef.sh ]] && continue
    [[ "${mode[$path]}" == 100755 ]] || fail "missing +x: $path"
done < <(git grep --cached -nE '^#!' | sed -n 's/:1:#!.*//p')

# Units are enabled through symlinks only
for path in "${!mode[@]}"; do
    if [[ "$path" == *.wants/* && "${mode[$path]}" != 120000 ]]; then
        fail "not a symlink: $path"
    fi
done

# A regular file that holds nothing but a path is a symlink that got flattened
while IFS= read -r path; do
    [[ "$path" == *.wants/* ]] && continue
    if [[ "$(git cat-file -p ":$path" | wc -l)" -eq 0 ]]; then
        fail "looks like a flattened symlink: $path"
    fi
done < <(git grep --cached -nE '^(/|\.\.?/)[^[:space:]]+$' | sed -nE 's/:1:(\/|\.).*//p')

while IFS= read -r path; do
    fail "CRLF line endings: $path"
done < <(git ls-files --eol | sed -nE 's/^i\/(crlf|mixed)[^\t]*\t//p')

# mkarchiso drops modes from airootfs and restores only those in profiledef.sh
for path in "${!mode[@]}"; do
    if [[ "$path" == profile/airootfs/* && "${mode[$path]}" == 100755 ]]; then
        git grep --cached -qF "[\"/${path#profile/airootfs/}\"]=" -- profile/profiledef.sh ||
            fail "not in file_permissions of profiledef.sh: $path"
    fi
done

if (( errors > 0 )); then
    echo "check-modes: $errors problem(s)" >&2
    exit 1
fi
echo "check-modes: ok (${#mode[@]} files)"

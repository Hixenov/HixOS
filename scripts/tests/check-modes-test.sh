#!/usr/bin/env bash
# Tests for check-modes.sh: break a small repository in one way at a time.
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"
git init -q .
git config core.autocrlf false

stage() { # mode path content
    local sha
    sha=$(printf '%b' "$3" | git hash-object -w --stdin)
    git update-index --add --cacheinfo "$1,$sha,$2"
}
reset_good() {
    git read-tree --empty
    stage 100644 profile/profiledef.sh '#!/usr/bin/env bash\n  ["/usr/local/bin/tool"]="0:0:755"\n'
    stage 100755 profile/airootfs/usr/local/bin/tool '#!/bin/sh\n'
    stage 120000 profile/airootfs/etc/localtime '/usr/share/zoneinfo/UTC'
    stage 120000 profile/airootfs/etc/a.wants/b.service '../b.service'
    stage 100644 README.md 'text\n'
}
expect_fail() { # message
    local out
    if out=$("$here/check-modes.sh" 2>&1); then
        echo "FAIL: expected an error: $1" >&2
        exit 1
    fi
    if [[ "$out" != *"$1"* ]]; then
        printf 'FAIL: expected "%s", got:\n%s\n' "$1" "$out" >&2
        exit 1
    fi
    echo "ok: $1"
}

reset_good
"$here/check-modes.sh" >/dev/null
echo "ok: clean repository passes"

stage 100644 profile/airootfs/usr/local/bin/tool '#!/bin/sh\n'
expect_fail "missing +x: profile/airootfs/usr/local/bin/tool"

reset_good
stage 100644 profile/airootfs/etc/localtime '/usr/share/zoneinfo/UTC'
expect_fail "looks like a flattened symlink: profile/airootfs/etc/localtime"

reset_good
stage 100644 profile/airootfs/etc/a.wants/b.service '../b.service'
expect_fail "not a symlink: profile/airootfs/etc/a.wants/b.service"

reset_good
stage 100644 README.md 'text\r\n'
expect_fail "CRLF line endings: README.md"

reset_good
stage 100755 profile/airootfs/usr/local/bin/other '#!/bin/sh\n'
expect_fail "not in file_permissions of profiledef.sh: profile/airootfs/usr/local/bin/other"

echo "all check-modes tests passed"

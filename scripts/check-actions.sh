#!/usr/bin/env bash
# Every action in the workflows has to be named by the hash of a commit: a tag can
# be moved to other code. Also tells about newer versions, without failing.
set -euo pipefail

cd "$(git rev-parse --show-toplevel)"
errors=0
declare -A seen=()
while read -r action hash version; do
    if [[ ! "$hash" =~ ^[0-9a-f]{40}$ || ! "$version" =~ ^v[0-9.]+$ ]]; then
        echo "check-actions: write $action@<commit> # v1.2.3 instead of $action@$hash" >&2
        errors=$((errors + 1))
        continue
    fi
    # actions/cache/restore is a folder of actions/cache
    project=$(cut -d / -f 1-2 <<<"$action")
    [[ -z "${seen["$project"]:-}" ]] || continue
    seen["$project"]=1
    tags=$(git ls-remote --tags "https://github.com/$project" "v*") || continue
    # An annotated tag has a second line with the commit
    actual=$(awk -v tag="refs/tags/$version" '$2 == tag || $2 == tag "^{}" {hash = $1} END {print hash}' <<<"$tags")
    if [[ "$actual" != "$hash" ]]; then
        echo "check-actions: $project $version is $actual now, not $hash" >&2
        errors=$((errors + 1))
    fi
    newest=$(sed -nE 's|.*refs/tags/(v[0-9]+\.[0-9]+\.[0-9]+)$|\1|p' <<<"$tags" | sort -V | tail -n 1)
    if [[ "$newest" == "$version" ]]; then
        echo "ok: $project $version"
    else
        echo "::notice::$project has a new version: $version -> $newest"
    fi
done < <(grep -hoE '^[^#]*uses: [^ ]+@[^ ]+( +# *[^ ]+)?' .github/workflows/*.yml |
    sed -E 's/.*uses: ([^@]+)@([^ ]+)( +# *)?/\1 \2 /')
(( errors == 0 )) || exit 1

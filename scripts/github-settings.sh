#!/usr/bin/env bash
# Security settings of the repository on GitHub, in one place.
#
# usage: github-settings.sh           show what is set now
#        github-settings.sh --apply   set everything
#
# Run it by hand as the owner, after the repository became public: most of this
# does not exist for private repositories. Needs gh.
set -euo pipefail

repo=Hixenov/HixOS
api() { gh api "repos/$repo$1" "${@:2}"; }
show() { # title, endpoint, jq filter
    local value
    # On an error gh prints the answer of the server, that is not the value
    value=$(api "$2" --jq "$3" 2>/dev/null) || value='not available'
    printf '%-34s %s\n' "$1" "${value:-not set}"
}
status() {
    show 'private' '' .private
    show 'allowed actions' /actions/permissions '"\(.allowed_actions), by hash only: \(.sha_pinning_required)"'
    show 'token of the workflows' /actions/permissions/workflow .default_workflow_permissions
    show 'pull requests of strangers' /actions/permissions/fork-pr-contributor-approval .approval_policy
    show 'secret scanning' '' .security_and_analysis.secret_scanning.status
    show 'refuse a push with a secret' '' .security_and_analysis.secret_scanning_push_protection.status
    show 'private vulnerability reports' /private-vulnerability-reporting .enabled
    show 'rules' /rulesets 'map(.name) | join(", ")'
    show 'who approves a publication' /environments/packages \
        '[.protection_rules[] | select(.type == "required_reviewers") | .reviewers[].reviewer.login] | join(", ")'
}

case "${1:-}" in
    '') status; exit 0 ;;
    --apply) ;;
    *) echo "usage: ${0##*/} [--apply]" >&2; exit 2 ;;
esac
[[ "$(api '' --jq .private)" == false ]] || { echo "github-settings: make the repository public first" >&2; exit 1; }

api /actions/permissions -X PUT --silent -F enabled=true -f allowed_actions=selected -F sha_pinning_required=true
# Only actions/*, nobody else
api /actions/permissions/selected-actions -X PUT --silent -F github_owned_allowed=true -F verified_allowed=false
api /actions/permissions/workflow -X PUT --silent -f default_workflow_permissions=read -F can_approve_pull_request_reviews=false
api /actions/permissions/fork-pr-contributor-approval -X PUT --silent -f approval_policy=all_external_contributors
api '' -X PATCH --silent --input - <<'JSON'
{"security_and_analysis": {
    "secret_scanning": {"status": "enabled"},
    "secret_scanning_push_protection": {"status": "enabled"}}}
JSON
api /private-vulnerability-reporting -X PUT --silent

# main only grows. ci-screenshots is not covered: CI replaces it every time.
if [[ "$(api /rulesets --jq 'map(select(.name == "main")) | length')" == 0 ]]; then
    api /rulesets -X POST --silent --input - <<'JSON'
{"name": "main", "target": "branch", "enforcement": "active",
 "conditions": {"ref_name": {"include": ["~DEFAULT_BRANCH"], "exclude": []}},
 "rules": [{"type": "deletion"}, {"type": "non_fast_forward"}]}
JSON
fi

# The signing key is a secret of this environment: only for main, and only after
# the owner has pressed "Approve"
owner=$(gh api "users/${repo%/*}" --jq .id)
api /environments/packages -X PUT --silent --input - <<JSON
{"reviewers": [{"type": "User", "id": $owner}], "prevent_self_review": false,
 "deployment_branch_policy": {"protected_branches": false, "custom_branch_policies": true}}
JSON
if [[ "$(api /environments/packages/deployment-branch-policies --jq '[.branch_policies[] | select(.name == "main")] | length')" == 0 ]]; then
    api /environments/packages/deployment-branch-policies -X POST --silent -f name=main
fi
status

#!/usr/bin/env bash
# Make the key that signs the public package repository. Run once, by the owner,
# after scripts/github-settings.sh --apply. See docs/updates.md.
#
# usage: make-signing-key.sh <flash drive> [<public folder>]
#   flash drive    existing folder outside of this repository. Gets the main key,
#                  hixos-master.gpg, protected by a passphrase
#   public folder  for the public key, normally repo/hixos-keyring
#
# The main key is protected from the start, it is never written without the
# passphrase. GitHub gets only a subkey for signatures, as the secret
# PACKAGES_SIGNING_KEY of the environment "packages". It lasts 2 years and can be
# replaced with the main key. For tests: STORE is a command that takes the subkey
# instead of GitHub, PASSPHRASE_FILE has the passphrase.
set -euo pipefail

die() { echo "make-signing-key: $*" >&2; exit 1; }
(( $# == 1 || $# == 2 )) || { echo "usage: ${0##*/} <flash drive> [<public folder>]" >&2; exit 2; }
repo=Hixenov/HixOS
project=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
[[ -d "$1" ]] || die "no folder $1"
drive=$(cd "$1" && pwd)
public=${2:-$project/repo/hixos-keyring}
[[ -d "$public" ]] || die "no folder $public"
[[ "$drive/" != "$project/"* ]] || die "the main key must not be in the repository"
[[ ! -e "$drive/hixos-master.gpg" ]] || die "$drive/hixos-master.gpg exists"
[[ ! -e "$public/hixos.gpg" ]] || die "$public/hixos.gpg exists, there is a key already"

if [[ -z "${STORE:-}" ]]; then
    # Without an approval anybody who can start a workflow could use the key
    reviewers=$(gh api "repos/$repo/environments/packages" \
        --jq '[.protection_rules[] | select(.type == "required_reviewers")] | length' 2>/dev/null) || reviewers=0
    [[ "$reviewers" == 1 ]] || die "run scripts/github-settings.sh --apply first"
fi
store() {
    if [[ -n "${STORE:-}" ]]; then
        bash -c "$STORE"
    else
        gh secret set PACKAGES_SIGNING_KEY --env packages --repo "$repo"
    fi
}

if [[ -n "${PASSPHRASE_FILE:-}" ]]; then
    passphrase=$(<"$PASSPHRASE_FILE")
else
    echo "Passphrase for the main key: at least 16 characters, English letters, digits and signs."
    echo "Nothing appears while you type."
    read -rsp 'Passphrase: ' passphrase; echo
    read -rsp 'Once more: ' again; echo
    [[ "$passphrase" == "$again" ]] || die "the passphrases differ, start again"
fi
(( ${#passphrase} >= 16 )) || die "the passphrase is too short"
# Other letters can have different bytes on another system
(LC_ALL=C; [[ "$passphrase" =~ ^[\ -~]*$ ]]) || die "only English letters, digits and signs"

tmp=$(mktemp -d)
finish() {
    local home
    for home in "$tmp/make" "$tmp/check" "$tmp/other"; do gpgconf --homedir "$home" --kill all 2>/dev/null || true; done
    rm -rf -- "${tmp:?}"
}
trap finish EXIT
# mktemp gives a private folder. Git Bash on Windows cannot set modes, gpg only warns.
mkdir "$tmp/make" "$tmp/check" "$tmp/other"
chmod 700 "$tmp/make" "$tmp/check" "$tmp/other" 2>/dev/null || true
# The script asks for the passphrase itself, so no window of gpg may appear
echo "pinentry-program $(type -P false)" |
    tee "$tmp/make/gpg-agent.conf" "$tmp/check/gpg-agent.conf" >"$tmp/other/gpg-agent.conf"
make=(gpg --homedir "$tmp/make" --batch --quiet)
check=(gpg --homedir "$tmp/check" --batch --quiet)
other=(gpg --homedir "$tmp/other" --batch --quiet)
with_passphrase() { "$@" --pinentry-mode loopback --passphrase-fd 3 "${last[@]}" 3< <(printf '%s' "$passphrase"); }

last=(--quick-generate-key 'HixOS packages' ed25519 cert never)
with_passphrase "${make[@]}"
main=$("${make[@]}" --list-keys --with-colons | awk -F: '$1 == "fpr" {print $10; exit}')
[[ "$main" =~ ^[0-9A-F]{40}$ ]] || die "no key"

# Before the subkey exists: that one has no passphrase and must not be in the file
last=(--export-secret-keys "$main")
with_passphrase "${make[@]}" >"$tmp/hixos-master.gpg"
# Can the file be used with this passphrase? Another name needs a signature.
last=(--import "$tmp/hixos-master.gpg")
with_passphrase "${check[@]}"
last=(--quick-add-uid "$main" 'test')
with_passphrase "${check[@]}" || die "the main key does not work"

# GitHub needs a subkey without a passphrase, but gpg gives a new subkey the
# passphrase of the main key. So make a separate key without one, copy its secret
# part and add it as a subkey for signatures. Only the key editor can do that.
"${other[@]}" --passphrase '' --quick-generate-key 'subkey' ed25519 sign never
grip=$("${other[@]}" --list-secret-keys --with-colons --with-keygrip | awk -F: '$1 == "grp" {print $10; exit}')
[[ "$grip" =~ ^[0-9A-F]{40}$ ]] || die "no subkey"
cp -- "$tmp/other/private-keys-v1.d/$grip.key" "$tmp/make/private-keys-v1.d/"
# 13 is "Existing key", q accepts "sign"
printf '%s\n' addkey 13 "$grip" q 2y save |
    gpg --homedir "$tmp/make" --quiet --expert --no-tty --command-fd 0 --pinentry-mode loopback \
        --passphrase-fd 3 --edit-key "$main" 3< <(printf '%s' "$passphrase") >/dev/null
passphrase='' again=''
subkey=$("${make[@]}" --list-keys --with-colons "$main" | awk -F: '$1 == "sub" && $12 == "s" && $7 != "" {ok = 1} ok && $1 == "fpr" {print $10; exit}')
[[ "$subkey" =~ ^[0-9A-F]{40}$ && "$main" != "$subkey" ]] || die "no subkey"

cp -- "$tmp/hixos-master.gpg" "$drive/hixos-master.gpg"
[[ "$(sha256sum <"$tmp/hixos-master.gpg")" == "$(sha256sum <"$drive/hixos-master.gpg")" ]] || die "the copy on the drive is damaged"
# The exclamation mark: this subkey only, the main key stays out
"${make[@]}" --armor --export-secret-subkeys "$subkey!" | store
"${make[@]}" --export "$main" >"$public/hixos.gpg"
echo "$main:4:" >"$public/hixos-trusted"
: >"$public/hixos-revoked"

echo "Main key:  $drive/hixos-master.gpg, copy it to a second flash drive"
echo "Public:    $public"
echo "Key:       $main"

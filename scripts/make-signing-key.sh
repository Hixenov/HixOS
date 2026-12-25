#!/usr/bin/env bash
# Make the key that signs the public package repository. Run once, by the owner,
# after scripts/github-settings.sh --apply. See docs/updates.md.
#
# usage: make-signing-key.sh <flash drive> [<public folder>]
#   flash drive    existing folder outside of this repository. Gets the main key,
#                  hixos-master.gpg, encrypted with a passphrase. While the script
#                  works, the unencrypted key is also there and nowhere else.
#   public folder  for the public key, normally repo/hixos-keyring
#
# GitHub gets only a subkey for signatures, as the secret PACKAGES_SIGNING_KEY of
# the environment "packages". It lasts 2 years and can be replaced with the main
# key. For tests: STORE is a command that takes the subkey instead of GitHub,
# PASSPHRASE_FILE has the passphrase.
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

GNUPGHOME=$(mktemp -d "$drive/hixos-key.XXXXXX")
export GNUPGHOME
trap 'gpgconf --kill all || true; rm -rf -- "$GNUPGHOME"' EXIT
chmod 700 "$GNUPGHOME"
if [[ -t 0 ]]; then GPG_TTY=$(tty); export GPG_TTY; fi
ask=()
if [[ -n "${PASSPHRASE_FILE:-}" ]]; then
    ask=(--batch --pinentry-mode loopback --passphrase-file "$PASSPHRASE_FILE")
fi

gpg --batch --quiet --passphrase '' --quick-generate-key 'HixOS packages' ed25519 cert never
main=$(gpg --list-keys --with-colons | awk -F: '$1 == "fpr" {print $10; exit}')
gpg --batch --quiet --passphrase '' --quick-add-key "$main" ed25519 sign 2y
subkey=$(gpg --list-keys --with-colons "$main" | awk -F: '$1 == "fpr" {last = $10} END {print last}')
[[ "$main" =~ ^[0-9A-F]{40}$ && "$subkey" =~ ^[0-9A-F]{40}$ && "$main" != "$subkey" ]] || die "no key"

echo "The passphrase for the main key: once to set it, then again to check the file."
gpg --batch --export-secret-keys "$main" |
    gpg "${ask[@]}" --quiet --no-symkey-cache --symmetric --cipher-algo AES256 --output "$drive/hixos-master.gpg"
# Is the file readable, and is it the same key?
saved=$(gpg "${ask[@]}" --quiet --no-symkey-cache --decrypt "$drive/hixos-master.gpg" |
    gpg --batch --with-colons --show-keys | awk -F: '$1 == "fpr" {print $10; exit}')
[[ "$saved" == "$main" ]] || die "cannot read $drive/hixos-master.gpg, delete it and start again"

# The exclamation mark: this subkey only, the main key stays out
gpg --batch --armor --export-secret-subkeys "$subkey!" | store
gpg --batch --export "$main" >"$public/hixos.gpg"
echo "$main:4:" >"$public/hixos-trusted"
: >"$public/hixos-revoked"

echo "Main key:  $drive/hixos-master.gpg, copy it to a second flash drive"
echo "Public:    $public"
echo "Key:       $main"

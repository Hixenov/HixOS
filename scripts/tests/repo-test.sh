#!/usr/bin/env bash
# Tests for package-sources.sh, check-versions.sh, make-signing-key.sh and
# prepare-repo.sh with tiny packages and throwaway keys. Needs pacman, gnupg and git.
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
tmp=$(mktemp -d)
export GNUPGHOME=$tmp/gnupg
trap 'gpgconf --kill all; rm -rf "$tmp"' EXIT
mkdir -m 700 "$GNUPGHOME"
cd "$tmp"

fail() { echo "FAIL: $*" >&2; exit 1; }
expect() { # name, expected, actual
    [[ "$3" == "$2" ]] || fail "$1: expected '$2', got '$3'"
    echo "ok: $1"
}
expect_fail() { # message, command
    local text=$1 out
    shift
    if out=$("$@" 2>&1); then fail "expected an error: $text"; fi
    [[ "$out" == *"$text"* ]] || fail "expected '$text', got: $out"
    echo "ok: $text"
}

# ---------- versions ----------
git init -q project
cd project
git config core.autocrlf false
recipe() { # name, pkgrel, one more line
    mkdir -p "repo/$1"
    printf "pkgname='%s'\npkgver='1.0.0'\npkgrel='%s'\n%s\n" "$1" "$2" "${3:-}" >"repo/$1/PKGBUILD"
}
recipe hixos-one 1
# shellcheck disable=SC2016
recipe hixos-art 1 '# ${startdir}/../../branding/logo.svg'
recipe hixos-installer 1
mkdir branding
echo one >branding/logo.svg
git add .
"$here/package-sources.sh" >../sources.txt
expect 'packages to publish' 'hixos-art hixos-one' "$(cut -d ' ' -f 1 ../sources.txt | xargs)"
"$here/check-versions.sh" ../sources.txt >/dev/null
echo "ok: unchanged packages pass"
recipe hixos-one 1 '# changed'
git add .
expect_fail 'hixos-one was changed' "$here/check-versions.sh" ../sources.txt
recipe hixos-one 2 '# changed'
git add .
expect 'raised pkgrel' 'update: hixos-one 1.0.0-1 -> 1.0.0-2' "$("$here/check-versions.sh" ../sources.txt | head -n 1)"
recipe hixos-one 0
git add .
expect_fail 'hixos-one 1.0.0-0 is older' "$here/check-versions.sh" ../sources.txt
recipe hixos-one 1
echo two >branding/logo.svg
git add .
expect_fail 'hixos-art was changed' "$here/check-versions.sh" ../sources.txt
cd ..

# ---------- the repository ----------
package() { # folder, name, version, content
    rm -rf root
    mkdir -p root "$1"
    printf 'pkgname = %s\npkgbase = %s\npkgver = %s\npkgdesc = test\nurl = none\nbuilddate = 1\npackager = test\nsize = 1\narch = any\n' \
        "$2" "$2" "$3" >root/.PKGINFO
    echo "$4" >root/file
    bsdtar --zstd -cf "$1/$2-$3-any.pkg.tar.zst" -C root .PKGINFO file
}
names() { bsdtar -tf "$1/hixos.db.tar.gz" | sed -n 's|/desc$||p' | sort | xargs; }
new_key() { # name: a main key and, like in production, a subkey for signatures
    gpg --batch --quiet --passphrase '' --quick-generate-key "$1" ed25519 cert never
    fingerprint=$(gpg --list-keys --with-colons "=$1" | awk -F: '/^fpr/ {print $10; exit}')
    gpg --batch --quiet --passphrase '' --quick-add-key "$fingerprint" ed25519 sign 2y
}
mkdir drive public
echo 'a long test passphrase' >passphrase
make_key() { env PASSPHRASE_FILE="$tmp/passphrase" STORE="cat >'$tmp/subkey.asc'" "$here/make-signing-key.sh" "$@"; }
make_key drive public
expect 'only the encrypted main key is on the drive' hixos-master.gpg "$(ls -A drive)"
expect 'public files' 'hixos-revoked hixos-trusted hixos.gpg' "$(cd public && printf '%s\n' * | LC_ALL=C sort | xargs)"
expect_fail 'hixos-master.gpg exists' make_key drive public
mkdir drive2
expect_fail 'there is a key already' make_key drive2 public
expect_fail 'must not be in the repository' make_key "$here" public
key=$(cut -d : -f 1 public/hixos-trusted)
expect 'owner trust' "$key:4:" "$(cat public/hixos-trusted)"
main_key() { # packets of the file, without the need of a passphrase
    gpg --batch --list-packets drive/hixos-master.gpg
}
expect 'the main key is protected and alone' '1 1 0' \
    "$(main_key | grep -c ':secret key packet:') $(main_key | grep -c 'protect count:') $(main_key | grep -c ':secret sub key packet:' || true)"
echo 'too short' >short
mkdir public2
expect_fail 'the passphrase is too short' env PASSPHRASE_FILE=short STORE=cat "$here/make-signing-key.sh" drive2 public2
# From here on like on GitHub: only the subkey
gpg --batch --quiet --import subkey.asc
expect 'GitHub gets no main key, only one subkey' 'sec:# ssb:+' \
    "$(gpg --list-secret-keys --with-colons | awk -F: '$1 == "sec" || $1 == "ssb" {print $1 ":" $15}' | xargs)"
new_key stranger
stranger=$fingerprint
export KEYRING=public/hixos.gpg

package built hixos-one 1.0.0-1 first
package built hixos-two 1.0.0-1 first
package built hixos-installer 1.0.0-1 first
mkdir nothing
expect 'without a key only a list' 'new: hixos-one 1.0.0-1 new: hixos-two 1.0.0-1 no' \
    "$("$here/prepare-repo.sh" built nothing first | xargs) $([[ -e first ]] && echo yes || echo no)"
SIGN_KEY=$key "$here/prepare-repo.sh" built nothing first
expect 'first publication' 'hixos-one-1.0.0-1 hixos-two-1.0.0-1' "$(names first)"
expect 'files to upload' 'hixos-one-1.0.0-1-any.pkg.tar.zst hixos-one-1.0.0-1-any.pkg.tar.zst.sig hixos-two-1.0.0-1-any.pkg.tar.zst hixos-two-1.0.0-1-any.pkg.tar.zst.sig hixos.db hixos.db.tar.gz hixos.files hixos.files.tar.gz' \
    "$(cd first && printf '%s\n' * | LC_ALL=C sort | xargs)"

rm -r built
package built hixos-one 1.0.0-1 rebuilt
package built hixos-two 1.0.0-2 second
package built hixos-new 1.0.0-1 first
SIGN_KEY=$key "$here/prepare-repo.sh" built first second
expect 'update' 'hixos-new-1.0.0-1 hixos-one-1.0.0-1 hixos-two-1.0.0-2' "$(names second)"
expect 'a published version stays as it is' no "$([[ -e second/hixos-one-1.0.0-1-any.pkg.tar.zst ]] && echo yes || echo no)"
sum() { bsdtar -xOf "$1/hixos.db.tar.gz" hixos-one-1.0.0-1/desc | sed -n '/%SHA256SUM%/{n;p}'; }
expect 'its checksum too' "$(sum first)" "$(sum second)"
expect 'nothing new' 'prepare-repo: nothing to publish' "$("$here/prepare-repo.sh" built second third)"

rm built/hixos-two-*
SIGN_KEY=$key "$here/prepare-repo.sh" built second third
expect 'removed package' 'hixos-new-1.0.0-1 hixos-one-1.0.0-1' "$(names third)"

package built hixos-new 1.0.0-0 old
rm built/hixos-new-1.0.0-1-*
expect_fail 'hixos-new 1.0.0-0 is older' "$here/prepare-repo.sh" built third fourth
rm built/hixos-new-1.0.0-0-*
package built hixos-new 1.0.0-2 second
package built hixos-new 1.0.0-3 third
expect_fail 'is there twice' "$here/prepare-repo.sh" built third fourth
rm built/hixos-new-1.0.0-3-*
# gpgv says why, too
expect_fail 'would not trust the signature' env SIGN_KEY="$stranger" "$here/prepare-repo.sh" built third fourth
echo "repo-test: ok"

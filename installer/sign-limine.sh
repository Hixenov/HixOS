#!/usr/bin/env bash
# Make Limine loadable by shim: add an .sbat section, then sign with the MOK key.
set -euo pipefail

if (( $# != 4 )); then
    echo "usage: ${0##*/} <BOOTX64.EFI> <mok.key> <mok.crt> <output.efi>" >&2
    exit 2
fi
input=$1 key=$2 cert=$3 output=$4
die() { echo "sign-limine: $*" >&2; exit 1; }

tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT

version=$(limine --version | sed -nE '1s/^Limine ([0-9][0-9.]*).*/\1/p')
[[ -n "$version" ]] || die "cannot read the Limine version"
[[ "$(objdump -h -- "$input")" != *' .sbat '* ]] || die "$input already has an .sbat section"

cat >"$tmp/sbat.csv" <<CSV
sbat,1,SBAT Version,sbat,1,https://github.com/rhboot/shim/blob/main/SBAT.md
limine.hixos,1,HixOS,limine,$version,https://github.com/Hixenov/HixOS
CSV

# Place the section after the last one. PE headers print these values in hex.
headers=$(objdump -p -- "$input")
field() { awk -v name="$1" '$1 == name { print $2; exit }' <<<"$headers"; }
base=$(field ImageBase)
size=$(field SizeOfImage)
align=$(field SectionAlignment)
[[ -n "$base" && -n "$size" && -n "$align" ]] || die "cannot read the PE headers of $input"
address=$(( (16#$base + 16#$size + 16#$align - 1) / 16#$align * 16#$align ))

objcopy --add-section ".sbat=$tmp/sbat.csv" \
    --set-section-flags .sbat=contents,alloc,load,readonly,data \
    --change-section-address ".sbat=$address" \
    -- "$input" "$tmp/limine.efi"

# Sign last: any later change breaks the signature
sbsign --key "$key" --cert "$cert" --output "$tmp/signed.efi" "$tmp/limine.efi"
sbverify --cert "$cert" "$tmp/signed.efi"
[[ "$(objdump -h -- "$tmp/signed.efi")" == *' .sbat '* ]] || die "the .sbat section is missing"

# Never leave a half-written loader behind
cp -- "$tmp/signed.efi" "$output.new"
mv -f -- "$output.new" "$output"
echo "sign-limine: wrote $output (Limine $version)"

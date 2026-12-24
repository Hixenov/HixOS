#!/usr/bin/env bash
# Check hixos-gpu on fake PCI devices
set -euo pipefail

gpu=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)/repo/hixos-gpu/hixos-gpu
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
failures=0

card() { # vendor:device ... builds a fake /sys/bus/pci/devices with a network card
    local n=0 id
    rm -rf -- "$tmp/pci"
    mkdir -p "$tmp/pci/net"
    echo 0x020000 >"$tmp/pci/net/class"; echo 0x10de >"$tmp/pci/net/vendor"; echo 0x2c02 >"$tmp/pci/net/device"
    for id in "$@"; do
        n=$((n + 1))
        mkdir "$tmp/pci/$n"
        echo 0x030000 >"$tmp/pci/$n/class"
        echo "0x${id%:*}" >"$tmp/pci/$n/vendor"
        echo "0x${id#*:}" >"$tmp/pci/$n/device"
    done
}
expect() { # name, chassis, expected packages, only-nvidia yes|no, cards...
    local name=$1 chassis=$2 packages=$3 only=$4 got alone=no
    shift 4
    card "$@"
    got=$(HIXOS_PCI_DIR="$tmp/pci" HIXOS_CHASSIS=$chassis "$gpu" packages --games | xargs)
    if HIXOS_PCI_DIR="$tmp/pci" HIXOS_CHASSIS=$chassis "$gpu" only-nvidia; then alone=yes; fi
    if [[ "$got" == "$packages" && "$alone" == "$only" ]]; then
        echo "ok: $name"
    else
        echo "FAIL: $name: got '$got' ($alone), expected '$packages' ($only)" >&2
        failures=$((failures + 1))
    fi
}

nvidia='nvidia-open nvidia-open-lts nvidia-utils'
expect 'RTX 5080' 3 "$nvidia lib32-mesa lib32-nvidia-utils" yes 10de:2c02
expect 'RTX 5070 and the graphics of Ryzen, desktop' 3 \
    "$nvidia nvidia-prime lib32-mesa lib32-nvidia-utils lib32-vulkan-radeon" no 1002:13c0 10de:2c09
expect 'RTX 5080 laptop with Intel' 10 \
    "$nvidia intel-media-driver nvidia-prime switcheroo-control lib32-mesa lib32-nvidia-utils lib32-vulkan-intel" no 8086:7d67 10de:2c19
expect 'RTX 2080 Ti, the first supported family' 3 "$nvidia lib32-mesa lib32-nvidia-utils" yes 10de:1e04
expect 'Titan V, too old' 3 'lib32-mesa lib32-vulkan-nouveau' no 10de:1d81
expect 'GTX 1080, too old' 3 'lib32-mesa lib32-vulkan-nouveau' no 10de:1b80
expect 'Radeon' 3 'lib32-mesa lib32-vulkan-radeon' no 1002:7550
expect 'Intel' 3 'intel-media-driver lib32-mesa lib32-vulkan-intel' no 8086:e20b
expect 'virtual machine' 1 'lib32-mesa lib32-vulkan-swrast' no 1234:1111
expect 'no card' 3 'lib32-mesa lib32-vulkan-swrast' no

card 10de:2c02
[[ "$(HIXOS_PCI_DIR="$tmp/pci" "$gpu" packages | xargs)" == "$nvidia" ]] || { echo 'FAIL: without games' >&2; failures=$((failures + 1)); }
[[ "$(HIXOS_PCI_DIR="$tmp/pci" "$gpu")" == *'nvidia-open (10de:2c02)' ]] || { echo 'FAIL: show' >&2; failures=$((failures + 1)); }
(( failures == 0 )) || exit 1
echo 'gpu-test: ok'

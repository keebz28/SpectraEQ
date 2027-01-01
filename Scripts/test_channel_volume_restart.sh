#!/bin/bash
# Exercises the production volume orchestration in two helper processes with simulated hardware.
set -euo pipefail
cd "$(dirname "$0")/.."
swift build --disable-sandbox
bin="$(swift build --disable-sandbox --show-bin-path)"
test_dir="$(mktemp -d /private/tmp/spectra-volume-restart.XXXXXX)"
trap 'rm -rf "$test_dir"' EXIT
if [[ -f "$bin/SpectraEQAudio.o" ]]; then
    modulemap="$(find .build -name SpectraEQAtomics.modulemap -print -quit)"
    include="$bin"
    objects=("$bin/SpectraEQAudio.o" "$bin/SpectraEQCore.o" "$bin/SpectraEQAtomics.o")
else
    modulemap="$bin/SpectraEQAtomics.build/module.modulemap"
    include="$bin/Modules"
    objects=("$bin"/SpectraEQAudio.build/*.swift.o "$bin"/SpectraEQCore.build/*.swift.o "$bin"/SpectraEQAtomics.build/*.o)
fi
xcrun swiftc Tests/Support/ChannelVolumeRestart.swift -I "$include" -Xcc "-fmodule-map-file=$modulemap" \
    "${objects[@]}" \
    -framework CoreAudio -framework AudioToolbox -framework Accelerate -o "$test_dir/check"
"$test_dir/check" "$test_dir/device.json" zero
"$test_dir/check" "$test_dir/device.json" restore
"$test_dir/check" "$test_dir/device.json" crash
"$test_dir/check" "$test_dir/device.json" restore
"$test_dir/check" "$test_dir/device.json" crash-first
"$test_dir/check" "$test_dir/device.json" restore

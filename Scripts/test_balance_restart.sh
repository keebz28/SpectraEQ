#!/bin/bash
# Exercises AudioDeviceManager across two debug app launches with a simulated Core Audio device.
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d /private/tmp/spectra-balance-restart.XXXXXXXX)
bundle_id="com.spectraeq.balance-selftest.$(basename "$work" | tr -cd '[:alnum:]')"
cleanup() {
    unset DYLD_INSERT_LIBRARIES SPECTRA_STEREO_STATE SPECTRA_INTERRUPT_FIRST_WRITE
    defaults delete "$bundle_id" >/dev/null 2>&1 || true
    rm -rf "$work"
}
trap cleanup EXIT

swift build --disable-sandbox
binary_dir=$(swift build --disable-sandbox --show-bin-path)
xcrun clang -dynamiclib Scripts/SimulatedStereoHAL.c -framework CoreAudio -framework CoreFoundation -o "$work/hal.dylib"
mkdir -p "$work/SpectraEQ.app/Contents/MacOS"
cp "$binary_dir/SpectraEQ" "$work/SpectraEQ.app/Contents/MacOS/SpectraEQ"
cat > "$work/SpectraEQ.app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>$bundle_id</string>
<key>CFBundleExecutable</key><string>SpectraEQ</string>
<key>CFBundlePackageType</key><string>APPL</string>
</dict></plist>
PLIST
export DYLD_INSERT_LIBRARIES="$work/hal.dylib"
export SPECTRA_STEREO_STATE="$work/channels.txt"
"$work/SpectraEQ.app/Contents/MacOS/SpectraEQ" --self-test "$work" --balance-restart zero
"$work/SpectraEQ.app/Contents/MacOS/SpectraEQ" --self-test "$work" --balance-restart restore
"$work/SpectraEQ.app/Contents/MacOS/SpectraEQ" --self-test "$work" --balance-restart zero
printf '0 0.4\n' > "$work/channels.txt"
"$work/SpectraEQ.app/Contents/MacOS/SpectraEQ" --self-test "$work" --balance-restart restore-external
if SPECTRA_INTERRUPT_FIRST_WRITE=1 "$work/SpectraEQ.app/Contents/MacOS/SpectraEQ" --self-test "$work" --balance-restart interrupt; then
    echo "FAIL  simulated interruption did not occur" >&2
    exit 1
else
    status=$?
    if [[ $status -ne 86 ]]; then
        echo "FAIL  unexpected interruption exit status: $status" >&2
        exit 1
    fi
fi
if ! awk 'NF != 2 || $1 != 0 || $2 < 0.3999 || $2 > 0.4001 { exit 1 } END { if (NR != 1) exit 1 }' "$work/channels.txt"; then
    echo "FAIL  simulated device was not interrupted between channel writes" >&2
    exit 1
fi
"$work/SpectraEQ.app/Contents/MacOS/SpectraEQ" --self-test "$work" --balance-restart restore-partial

#!/bin/sh
set -eu
cd "$(dirname "$0")"

if [ "$(uname -s)" != "Darwin" ]; then
    echo "Building the app bundle requires macOS." >&2
    exit 1
fi

swift build -c release
bin_dir=$(swift build -c release --show-bin-path)
app="$PWD/.build/cbhis.app"
mkdir -p "$app/Contents/MacOS"
cp "$bin_dir/cbhis" "$app/Contents/MacOS/cbhis"
cp Support/Info.plist "$app/Contents/Info.plist"
echo "Built $app"

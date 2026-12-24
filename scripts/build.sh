#!/bin/bash
# Builds the server and the collector for this Mac into build/.
set -euo pipefail
cd "$(dirname "$0")/.."

server_commit=a29eb58129bd2b2fe15aa66865cb675b819a1e2c # aw-server-rust as shipped in ActivityWatch v0.14.5
server_source=${ACTIVITYD_SERVER_SOURCE:-$HOME/dev/opensource/activitywatch/aw-server-rust}

found=$(git -C "$server_source" rev-parse HEAD)
if [[ $found != "$server_commit" ]]; then
    echo "error: $server_source is at $found, expected $server_commit" >&2
    exit 1
fi

rm -rf build && mkdir build
(cd "$server_source" && cargo install --locked --path aw-server --bin aw-server --root "$OLDPWD/build" --no-track --force)
swift build -c release --product collector --scratch-path .build

app="build/Activity Collector.app"
mkdir -p "$app/Contents/MacOS"
cp launchd/Info.plist "$app/Contents/Info.plist"
cp .build/release/collector "$app/Contents/MacOS/collector"

# macOS ties the Accessibility permission to the signature. A real identity
# keeps the permission across rebuilds; an ad-hoc signature loses it each time.
identity=${ACTIVITYD_IDENTITY:-$(security find-identity -v -p codesigning | awk '/Apple Development|Developer ID Application/ {print $2; exit}')}
codesign --force --options runtime --timestamp=none --entitlements launchd/collector.entitlements --sign "${identity:--}" "$app"
codesign --verify --strict "$app"
file build/bin/aw-server "$app/Contents/MacOS/collector"

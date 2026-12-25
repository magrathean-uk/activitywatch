#!/bin/bash
# Runs build.sh and install.sh against stub tools, a temporary HOME and a
# temporary server checkout. Nothing is built, installed or started.
# build and install are run through check; the launchctl stub expands later.
# shellcheck disable=SC2329,SC2016
set -uo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
# The caller's settings would reach the scripts, and ACTIVITYD_HOME is where install.sh writes.
unset ACTIVITYD_HOME ACTIVITYD_ALLOW_LOCAL_SERVER
failed=0

stub() { printf '#!/bin/sh\n%s\n' "$2" > "$tmp/stubs/$1"; chmod +x "$tmp/stubs/$1"; }
check() { # <description> <expected status> <expected text> <command...>
    local name=$1 want=$2 text=$3 output status
    shift 3
    output=$("$@" 2>&1); status=$?
    if [[ $status == "$want" && $output == *"$text"* ]]; then
        echo "ok: $name"
    else
        printf 'FAILED: %s\nstatus %s, wanted %s with "%s"\n%s\n' "$name" "$status" "$want" "$text" "$output"
        failed=1
    fi
}

mkdir -p "$tmp/stubs" "$tmp/repo/build/bin" "$tmp/repo/build/Activity Collector.app" "$tmp/server/aw-server/src"
cp -R "$root/scripts" "$root/launchd" "$tmp/repo/"

# build.sh, up to the point where it would start to build.
git -C "$tmp/server" init -q
echo dist > "$tmp/server/.gitignore"
echo 'fn main() {}' > "$tmp/server/aw-server/src/main.rs"
git -C "$tmp/server" add .
git -C "$tmp/server" -c user.name=t -c user.email=t@example.com -c commit.gpgsign=false commit -qm server
commit=$(git -C "$tmp/server" rev-parse HEAD)
sed -i '' "s/^server_commit=[0-9a-f]*/server_commit=$commit/" "$tmp/repo/scripts/build.sh"
stub cargo 'echo "cargo ran"
[ -d "$AW_WEBUI_DIR" ] && [ -z "$(ls -A "$AW_WEBUI_DIR")" ] && echo "the web UI folder is empty"
exit 3'
build() { env PATH="$tmp/stubs:/usr/bin:/bin" ACTIVITYD_SERVER_SOURCE="$tmp/server" "$@" bash "$tmp/repo/scripts/build.sh"; }
# build.sh empties build/, which install.sh needs below.
check "a clean server checkout is built" 3 "cargo ran" build
mkdir -p "$tmp/server/aw-webui/dist" && touch "$tmp/server/aw-webui/dist/index.html"
check "ignored generated folders do not matter" 3 "cargo ran" build
check "a built web UI is not embedded" 3 "the web UI folder is empty" build
echo '// changed' >> "$tmp/server/aw-server/src/main.rs"
check "a changed file is refused" 1 "has local changes" build
check "the override builds with a warning" 3 "warning: building the server with local changes" build ACTIVITYD_ALLOW_LOCAL_SERVER=1
git -C "$tmp/server" checkout -q aw-server/src/main.rs
touch "$tmp/server/aw-server/src/new.rs"
check "an untracked source file is refused" 1 "has local changes" build

# install.sh
mkdir -p "$tmp/repo/build/bin" "$tmp/repo/build/Activity Collector.app"
touch "$tmp/repo/build/bin/aw-server"
chmod +x "$tmp/repo/build/bin/aw-server"
stub launchctl 'case "$1 $2" in "print "*"/${LOADED:-none}") exit 0;; print*|bootout*) exit 1;; esac'
# pgrep -f <pattern>, against the one command line in RUNNING.
stub pgrep 'printf "%s\n" "${RUNNING:-}" | grep -Eq -- "$2"'
stub hostname 'echo system-name.example'
# $HOME is one directory per case.
install() { env HOME="$tmp/$1" PATH="$tmp/stubs:/usr/bin:/bin" LOADED="${LOADED:-}" RUNNING="${RUNNING:-}" bash "$tmp/repo/scripts/install.sh"; }

check "a first installation records the host name" 0 "recording as system-name.example" install fresh
webpath() { plutil -extract ProgramArguments json -o - "$tmp/fresh/Library/LaunchAgents/eu.bolyki.activityd.server.plist"; }
check "the server is told where the web page is" 0 '--webpath","' webpath
check "an installation without a web page works" 1 "No such file" ls "$tmp/fresh/dev/tools/activityd/webui"
mkdir -p "$tmp/repo/build/webui" && echo page > "$tmp/repo/build/webui/index.html"
stub hostname 'echo another-name.example'
check "a reinstallation keeps the installed name" 0 "recording as system-name.example" install fresh
check "a built web page is installed" 0 "page" cat "$tmp/fresh/dev/tools/activityd/webui/index.html"
rm -rf "$tmp/repo/build/webui"
check "installing without a built page" 0 "recording as" install fresh
check "the installed web page stays" 0 "page" cat "$tmp/fresh/dev/tools/activityd/webui/index.html"

for label in net.activitywatch.ActivityWatch net.activitywatch.aw-qt aw-tauri; do
    mkdir -p "$tmp/$label/Library/LaunchAgents"
    touch "$tmp/$label/Library/LaunchAgents/$label.plist"
    check "the $label plist is refused" 1 "Start at login" install "$label"
    LOADED=$label check "the loaded $label job is refused" 1 "Start at login" install "loaded-$label"
done

app=/Applications/ActivityWatch.app/Contents
for command in "$app/MacOS/aw-tauri" "$app/MacOS/aw-qt" "$app/Resources/aw-server-rust/aw-server --port 5600" aw-watcher-window; do
    RUNNING=$command check "a running $command is refused" 1 "desktop app is running" install running
done
RUNNING="$tmp/fresh/dev/tools/activityd/aw-server --port 5600" check "our own server is not taken for the app" 0 "installed in" install fresh
exit $failed

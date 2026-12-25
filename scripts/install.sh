#!/bin/bash
# Installs the built programs and starts both launchd jobs.
#
# Usage: install.sh [hostname]
# The name is written into every record. Without an argument the installed name
# is kept, and a first installation takes the output of hostname, as ActivityWatch
# does. It stays fixed, so that a new network name does not split the history
# into another set of buckets.
set -euo pipefail
cd "$(dirname "$0")/.."

target=${ACTIVITYD_HOME:-$HOME/dev/tools/activityd}
logs=$HOME/Library/Logs/activityd
agents=$HOME/Library/LaunchAgents
domain=gui/$(id -u)
installed=$agents/eu.bolyki.activityd.collector.plist

hostname=${1:-}
if [[ -z $hostname && -f $installed ]]; then
    hostname=$(plutil -extract ProgramArguments.4 raw "$installed" 2>/dev/null) || hostname=
fi
[[ -n $hostname ]] || hostname=$(hostname)

[[ -x build/bin/aw-server && -d "build/Activity Collector.app" ]] || { echo "error: run scripts/build.sh first" >&2; exit 1; }

# The name goes into a plist and into bucket URLs. LC_ALL=C keeps the ranges to ASCII.
(LC_ALL=C; [[ $hostname =~ ^[A-Za-z0-9._-]+$ ]]) ||
    { echo "error: the name '$hostname' may only contain letters A-Z, digits, dots, underscores and hyphens" >&2; exit 1; }

# The desktop app would use the same port and write into the same buckets.
# Its server is matched by the app's path, so that ours is not taken for it.
if pgrep -f '^([^ ]*/|/.*/)?(aw-qt|aw-tauri|aw-watcher-window|aw-watcher-afk)( |$)' >/dev/null ||
    pgrep -f 'ActivityWatch\.app/Contents/[^ ]*aw-server' >/dev/null; then
    echo "error: the ActivityWatch desktop app is running; quit it first" >&2; exit 1
fi
for desktop in net.activitywatch.ActivityWatch net.activitywatch.aw-qt aw-tauri; do
    if launchctl print "$domain/$desktop" >/dev/null 2>&1 || [[ -e $agents/$desktop.plist ]]; then
        echo "error: the launchd job $desktop would start the desktop app again; turn off \"Start at login\" in the old app, or unload the job and remove $agents/$desktop.plist" >&2; exit 1
    fi
done

stop() {
    launchctl bootout "$domain/$1" 2>/dev/null || return 0
    for _ in {1..100}; do launchctl print "$domain/$1" >/dev/null 2>&1 || return 0; sleep 0.1; done
    echo "error: $1 did not stop" >&2; exit 1
}
stop eu.bolyki.activityd.collector
stop eu.bolyki.activityd.server

mkdir -p "$target" "$logs" "$agents"
install -m 755 build/bin/aw-server "$target/aw-server"
rsync -a --delete "build/Activity Collector.app" "$target/"
# The web page is optional. An installed one stays when none was built.
if [[ -f build/webui/index.html ]]; then rsync -a --delete build/webui "$target/"; fi

for job in server collector; do
    plist=$agents/eu.bolyki.activityd.$job.plist
    sed -e "s|@TARGET@|$target|g" -e "s|@LOGS@|$logs|g" -e "s|@HOSTNAME@|$hostname|g" "launchd/$job.plist" > "$plist"
    plutil -lint -s "$plist"
    launchctl bootstrap "$domain" "$plist"
done
echo "installed in $target, recording as $hostname"

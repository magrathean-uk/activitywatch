#!/bin/bash
# Installs the built programs and starts both launchd jobs.
#
# Usage: install.sh [hostname]
# The name is written into every record. It stays fixed, so that a new network
# name does not split the history into another set of buckets.
set -euo pipefail
cd "$(dirname "$0")/.."

hostname=${1:-$(scutil --get LocalHostName).local}
target=${ACTIVITYD_HOME:-$HOME/dev/tools/activityd}
logs=$HOME/Library/Logs/activityd
agents=$HOME/Library/LaunchAgents
domain=gui/$(id -u)

[[ -x build/bin/aw-server && -d "build/Activity Collector.app" ]] || { echo "error: run scripts/build.sh first" >&2; exit 1; }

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

for job in server collector; do
    plist=$agents/eu.bolyki.activityd.$job.plist
    sed -e "s|@TARGET@|$target|g" -e "s|@LOGS@|$logs|g" -e "s|@HOSTNAME@|$hostname|g" "launchd/$job.plist" > "$plist"
    plutil -lint -s "$plist"
    launchctl bootstrap "$domain" "$plist"
done
echo "installed in $target, recording as $hostname"

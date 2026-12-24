#!/bin/bash
# Shows both jobs and the newest record of each kind. Exits 1 when a job is
# not running or window and idle records have stopped.
set -uo pipefail
server=http://127.0.0.1:5600/api/0
failed=0
for job in server collector; do
    pid=$(launchctl print "gui/$(id -u)/eu.bolyki.activityd.$job" 2>/dev/null | awk '$1 == "pid" {print $3; exit}')
    if [[ $pid ]]; then echo "$job: running, process $pid"; else echo "$job: not running"; failed=1; fi
done
name=$(plutil -extract ProgramArguments.4 raw "$HOME/Library/LaunchAgents/eu.bolyki.activityd.collector.plist")
now=$(date +%s)
for kind in window afk web-chrome; do
    event=$(curl -fsS --max-time 10 "$server/buckets/aw-watcher-${kind}_$name/events?limit=1")
    age=$(jq -r --argjson now "$now" '.[0] | if . == null then "none" else ($now - ((.timestamp | sub("\\.[0-9]+"; "") | sub("\\+00:00$"; "Z") | fromdateiso8601) + .duration) | floor) end' <<<"$event")
    # A record from this very second can have a small negative age.
    if [[ $age =~ ^-?[0-9]+$ ]]; then
        echo "$kind: newest record ended ${age}s ago"
        stale=$(( age > 300 ))
    else
        echo "$kind: no record found"
        stale=1
    fi
    # Chrome only reports while it is in front, so its age proves nothing.
    if [[ $kind != web-chrome ]] && (( stale )); then failed=1; fi
done
tail -n 1 "$HOME/Library/Logs/activityd/collector.log"
exit $failed

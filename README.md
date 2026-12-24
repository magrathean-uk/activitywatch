# activityd

Records which app and window is in front, when you are away from the keyboard, and which page is open in Chrome. It runs as two background jobs on macOS. There is no window, no menu bar icon and no web page. All data stays on this Mac.

It replaces the ActivityWatch desktop app and keeps ActivityWatch's data format, so existing history and tools continue to work.

| Part | What it does |
| --- | --- |
| Server | [aw-server-rust](https://github.com/ActivityWatch/aw-server-rust), unchanged, built from the commit pinned in `scripts/build.sh`. It stores the data and answers on `127.0.0.1:5600` only. |
| Collector | The Swift program in `Sources`. It records the front window every second and the idle state every five seconds. |
| Chrome | The [ActivityWatch Web Watcher](https://chromewebstore.google.com/detail/nglaklhklhcoonedhgnpgddginnjdadi) extension sends the open page to the server. |

## Install

```sh
scripts/build.sh
scripts/install.sh
```

The build needs Rust, Xcode and a checkout of aw-server-rust. Set `ACTIVITYD_SERVER_SOURCE` if it is not in the default place.

When Chrome is first in front, macOS asks whether **Activity Collector** may control Google Chrome. Allow it. The collector reads the title and address of the front tab, and whether the window is private.

### Optional: window titles of other apps

Without further permission, apps other than Chrome are recorded by name only. To record their window titles too, add **Activity Collector** (in `~/dev/tools/activityd`) under System Settings, Privacy & Security, **System & App Protection Override**. This list was called Device Control and Data Access before macOS 27.3 and Accessibility before macOS 27.

macOS has no smaller permission for reading titles. Bypassing the protections for all apps lets the collector control the whole Mac, although it only reads titles, and macOS then shows an indicator in the menu bar. The collector notices the change within 30 seconds.

`install.sh` takes the computer name to record under as an optional argument. Without one it keeps the name of the installed collector, and on a first installation it uses the current network name. The name stays fixed, because ActivityWatch starts new buckets whenever the network name of the Mac changes.

## Check

```sh
scripts/status.sh
```

It shows both jobs and the age of the newest records, and exits 1 when recording has stopped.

## Data

| What | Where |
| --- | --- |
| Database (SQLite) | `~/Library/Application Support/activitywatch/aw-server-rust/sqlite.db` |
| Logs | `~/Library/Logs/activityd` and `~/Library/Logs/activitywatch/aw-server-rust` |
| Programs | `~/dev/tools/activityd` |

The [ActivityWatch REST API](https://docs.activitywatch.net/en/latest/api/rest.html) gives access to everything:

```sh
curl 'http://127.0.0.1:5600/api/0/buckets/'
```

`scripts/compare-history.py` proves that a database of the old Python server was imported completely.

## Behaviour worth knowing

- Private Chrome windows are recorded without app name, title or address.
- If Chrome does not answer or permission is missing, only the app name is recorded, because the window might be private.
- Time asleep is not credited to the last window. ActivityWatch's own watcher extends the last window over it.
- If the server is down, the collector keeps its records in memory and delivers them later with their original times. They are lost if the collector itself stops during that time.
- launchd restarts either job when it stops.

## Tests

```sh
swift test
```

The idle rules follow [aw-watcher-afk](https://github.com/ActivityWatch/aw-watcher-afk) and the Chrome scripting interface follows [aw-watcher-window](https://github.com/ActivityWatch/aw-watcher-window), both MPL-2.0.

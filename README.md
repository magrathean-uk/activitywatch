# activityd

Records which app and window is in front, when you are away from the keyboard, and which page is open in Chrome and browsers built like it. It runs as two background jobs on macOS. There is no app window and no menu bar icon. The history is shown on a local [web page](#look-at-the-history). All data stays on this Mac.

It replaces the ActivityWatch desktop app and keeps ActivityWatch's data format, so existing history and tools continue to work. History of the old Python server needs a [one-time import](#import-history-of-the-old-python-server).

| Part | What it does |
| --- | --- |
| Server | [aw-server-rust](https://github.com/ActivityWatch/aw-server-rust), unchanged, built from the commit pinned in `scripts/build.sh`. It stores the data and answers on `127.0.0.1:5600` only. |
| Collector | The Swift program in `Sources`. It records the front window every second and the idle state every five seconds. |
| Chrome | The [ActivityWatch Web Watcher](https://chromewebstore.google.com/detail/nglaklhklhcoonedhgnpgddginnjdadi) extension sends the open page to the server. |

## Install

First quit ActivityWatch and turn off "Start at login" in it, or remove it under System Settings, General, Login Items. `install.sh` refuses to run beside a running desktop app or its launch agents, but it cannot see a Login Item.

```sh
scripts/build.sh
scripts/webui.sh   # optional: the web page
scripts/install.sh
```

The build needs Rust, Xcode and a checkout of aw-server-rust. Set `ACTIVITYD_SERVER_SOURCE` if it is not in the default place. The checkout must have no changed or untracked files; ignored folders such as `target` do not count. A web UI built in `aw-webui/dist` is left out of the server. `webui.sh` needs Node and builds ActivityWatch's own page from the commit pinned in it, in `~/dev/cache/builds` or `ACTIVITYD_WEBUI_SOURCE`. `ACTIVITYD_ALLOW_LOCAL_SERVER=1` builds local changes anyway, with a warning.

When Chrome is first in front, macOS asks whether **Activity Collector** may control Google Chrome. Allow it. The collector reads the title and address of the front tab, and whether the window is private. It reads Chromium, Brave, Edge and Vivaldi in the same way, including the Beta, Dev, Canary and Nightly builds of these browsers and of Chrome, and macOS asks for each one separately.

### Optional: window titles of other apps

Without further permission, all other apps are recorded by name only. To record their window titles too, add **Activity Collector** (in `~/dev/tools/activityd`) under System Settings, Privacy & Security, **System & App Protection Override**. This list was called Device Control and Data Access before macOS 27.3 and Accessibility before macOS 27.

Safari (also Technology Preview), Firefox (also Developer Edition and Nightly), LibreWolf, Waterfox, Zen, Mullvad Browser and Tor Browser do not say whether a window is private, so they are recorded by name only even with this permission. Any browser not named here counts as an ordinary app: with this permission, the titles of its private windows are recorded too.

macOS has no smaller permission for reading titles. Bypassing the protections for all apps lets the collector control the whole Mac, although it only reads titles, and macOS then shows an indicator in the menu bar. The collector notices the change within 30 seconds.

`install.sh` takes the computer name to record under as an optional argument. Without one it keeps the name of the installed collector, and on a first installation it uses the output of `hostname`, as ActivityWatch does, and prints it. The name stays fixed, because ActivityWatch starts new buckets whenever the network name of the Mac changes. If your history is under another name, pass the part after `aw-watcher-window_` in its bucket name.

## Import history of the old Python server

The installed server never imports on its own. If your history is in `aw-server/peewee-sqlite.v2.db`, import it once, after `scripts/build.sh` and before the first `scripts/install.sh`, with ActivityWatch quit:

```sh
build/bin/aw-server --host 127.0.0.1 --port 5799 --import-legacy
```

Wait for `Successfully imported legacy database`, stop the server with Ctrl-C, and check that nothing is missing:

```sh
data="$HOME/Library/Application Support/activitywatch"
scripts/compare-history.py "$data/aw-server/peewee-sqlite.v2.db" "$data/aw-server-rust/sqlite.db"
```

## Look at the history

Open <http://127.0.0.1:5600/> on this Mac. It is ActivityWatch's own web page, served by the server that is already running, so it needs no further process. The page can contact the outside in two ways. It asks GitHub once a day for a newer ActivityWatch, without sending any activity; that is for the desktop app, so turn it off in the page's settings. Its AI summary sends activity to OpenAI or Anthropic, but only after you enter an API key there.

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

`scripts/compare-history.py` checks that a database of the old Python server was [imported](#import-history-of-the-old-python-server) completely.

## Behaviour worth knowing

- Private windows of Chrome, Chromium, Brave, Edge and Vivaldi are recorded without app name, title or address.
- If one of these browsers does not answer or permission is missing, only the app name is recorded, because the window might be private.
- Time asleep is not credited to the last window. ActivityWatch's own watcher extends the last window over it.
- If the server is down, the collector keeps up to 50,000 records in memory (at most about two days of use) and delivers them later with their original times. Beyond that the oldest are dropped. All of them are lost if the collector itself stops during that time.
- launchd restarts either job when it stops.

## Tests

```sh
swift test
Tests/scripts.sh
```

The idle rules follow [aw-watcher-afk](https://github.com/ActivityWatch/aw-watcher-afk) and the Chrome scripting interface follows [aw-watcher-window](https://github.com/ActivityWatch/aw-watcher-window), both MPL-2.0.

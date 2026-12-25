#!/bin/bash
# Builds ActivityWatch's web page for the server into build/webui. Optional:
# without it the server only answers on its API. Run it after build.sh, which
# empties build/, and before install.sh.
set -euo pipefail
cd "$(dirname "$0")/.."

webui_commit=ca520b25bd04bd830dc6e2f5799dbf4dcd841cb0 # the aw-webui of the server commit in build.sh
source=${ACTIVITYD_WEBUI_SOURCE:-$HOME/dev/cache/builds/aw-webui-${webui_commit:0:8}}

if [[ ! -d $source/.git ]]; then
    git init -q "$source"
    git -C "$source" fetch -q --depth 1 https://github.com/ActivityWatch/aw-webui.git "$webui_commit"
    git -C "$source" checkout -q FETCH_HEAD
fi
found=$(git -C "$source" rev-parse HEAD)
if [[ $found != "$webui_commit" ]]; then
    echo "error: $source is at $found, expected $webui_commit" >&2
    exit 1
fi
git -C "$source" submodule update -q --init --depth 1 media

# The packages come from the lock file. Of their own install scripts only the one
# of vue-demi runs, because it sets that package up for Vue 2.
(cd "$source" && npm ci --ignore-scripts --no-audit --no-fund && npm rebuild vue-demi && make build)
[[ -f $source/dist/index.html ]] || { echo "error: the build made no index.html" >&2; exit 1; }
mkdir -p build/webui
rsync -a --delete "$source/dist/" build/webui/

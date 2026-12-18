#!/bin/sh
# Runs shell.qml in Quickshell against the plugin's own Store, on a scratch
# data directory. Needs a graphical session. Exits 0 on PASS.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work/config" "$work/data"
cp "$here/shell.qml" "$here/../../src/Store.qml" "$here/../../src/Model.js" "$work/config/"
out=$(XDG_DATA_HOME="$work/data" timeout 60 qs -p "$work/config" 2>&1 || true)
printf '%s\n' "$out" | grep -E 'store [0-9]|PASS|FAIL|ERROR' | sed 's/^.*qml[^:]*: //'
printf '%s\n' "$out" | grep -q 'PASS$'

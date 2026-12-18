#!/bin/sh
# Runs shell.qml in Quickshell against the plugin's own Store, once per
# scenario, each on a scratch data directory. Needs a graphical session.
# Exits 0 when every scenario passes.
set -u
here=$(cd "$(dirname "$0")" && pwd)
status=0
for scenario in race fail large merge; do
  work=$(mktemp -d)
  mkdir "$work/config" "$work/data"
  cp "$here/shell.qml" "$here/../../src/Store.qml" "$here/../../src/Model.js" "$work/config/"
  if [ "$scenario" = large ]; then
    mkdir -m 700 "$work/data/omarchy-task-groups"
    { printf '{"notes":[{"id":"n","text":"'; head -c 1100000 /dev/zero | tr '\0' x; printf '"}]}\n'; } \
      > "$work/data/omarchy-task-groups/tasks.json"
  fi
  if [ "$scenario" = merge ]; then
    mkdir -m 700 "$work/data/omarchy-task-groups"
    awk 'BEGIN { printf "{\"notes\":["; for (i = 1; i < 500; i++) printf "%s{\"id\":\"n%d\",\"text\":\"note\"}", (i > 1 ? "," : ""), i; print "]}" }' \
      > "$work/data/omarchy-task-groups/tasks.json"
  fi
  out=$(TG_SCENARIO=$scenario XDG_DATA_HOME="$work/data" timeout 60 qs -p "$work/config" 2>&1)
  echo "$scenario:"
  printf '%s\n' "$out" | grep -E 'qml.*: |ERROR' | sed 's/^.*qml[^:]*: /  /'
  printf '%s\n' "$out" | grep -q 'PASS$' || status=1
  chmod -R u+w "$work"
  rm -rf "$work"
done
exit $status

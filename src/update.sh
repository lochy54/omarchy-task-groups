#!/bin/sh
# Installs one exact commit of this plugin: the one Updates.qml found to be the
# version the user chose and the snapshot the Marketplace verified. Omarchy's
# own update command takes whatever is newest, so it isn't used. Anything
# unexpected ends it before a file has changed.
# usage: update.sh <plugin folder> <repository> <commit> <plugin id> <version>
set -eu
dir=$1 from=$2 commit=$3 id=$4 version=$5
export GIT_TERMINAL_PROMPT=0

here() { git -C "$dir" -c core.hooksPath=/dev/null "$@"; }

case $commit in *[!0-9a-f]*) exit 1 ;; esac
[ "${#commit}" = 40 ]
[ -d "$dir/.git" ]
# Files changed by hand would run along with it.
[ -z "$(here status --porcelain --untracked-files=no)" ]

here fetch --quiet --no-tags -- "$from" "$commit"
[ "$(here rev-parse --verify "$commit^{commit}")" = "$commit" ]
[ "$(here show "$commit:manifest.json" | jq -r '.id + " " + .version')" = "$id $version" ]
here merge-base --is-ancestor HEAD "$commit"

# Checked on the side: Omarchy loads the plugin's files as soon as they change.
aside=$(mktemp -d)
trap 'rm -rf -- "${aside:?}"' EXIT
here archive "$commit" | tar -x -C "$aside"
omarchy-plugin-validate "$aside"

here merge --quiet --ff-only "$commit"
[ "$(here rev-parse HEAD)" = "$commit" ]
omarchy-shell shell rescanPlugins

#!/bin/sh
# Stands in for Jira.qml's curl helper in tests: same stdin (email,
# address, body), same output (the body on stdout, "HTTP <code> <retry-after>" on
# stderr, exit 28 for a timeout). Replies come from files beside it:
#   myself, epics, tasks, post, get, statuses, transitions, move, projects,
#   types, fields-<type>, people, create, made, issue, assign, bulk,
#   words, may, form, about, delete, edit, retype, queue, type
#                                    - "<code> [retry-after]", then the body
#   <name>.<n>                       - the reply to the n-th such request
#   <name>.wait                      - seconds before each such reply
# Every request is appended to ./log.
dir=$(dirname "$0")
IFS= read -r email
IFS= read -r url
IFS= read -r body
case "$url" in
  */myself) f=myself ;;
  */search/jql) case "$body" in *created*) f=made ;; *Epic*) f=epics ;; *) f=tasks ;; esac ;;
  */project/*/statuses) f=statuses ;;
  */project/search*) f=projects ;;
  */issuetypes\?*) f=types ;;
  */issuetypes/*) f=${url##*/issuetypes/}; f=fields-${f%%\?*} ;;
  */user/assignable/*startAt=0) f=people ;;
  */user/assignable/*) printf 'HTTP 200\n' >&2; echo '[]'; exit 0 ;;
  */suggestions\?*) f=words ;;
  */issue) f=create ;;
  */issue/bulkfetch) f=bulk ;;
  */assignee) f=assign ;;
  */mypermissions*) f=may ;;
  */bulk/issues/move) f=retype ;;
  */bulk/queue/*) f=queue ;;
  */issue/*\?expand=editmeta) f=form ;;
  */issue/*\?fields=issuetype,parent) f=type ;;
  */issue/*\?fields=summary,subtasks*) f=about ;;
  */issue/*\?deleteSubtasks=*) f=delete ;;
  */issue/*\?fields=status) f=issue ;;
  */transitions) if [ "$1" = POST ]; then f=move; else f=transitions; fi ;;
  */worklog*) if [ "$1" = POST ]; then f=post; else f=get; fi ;;
  */issue/*) f=edit ;;
  *) f=unknown ;;
esac
printf '%s %s %s %s %s\n' "$1" "$f" "$email" "$url" "$body" >> "$dir/log"
n=$(( $(cat "$dir/$f.count" 2>/dev/null || echo 0) + 1 ))
echo "$n" > "$dir/$f.count"
[ ! -e "$dir/$f.wait" ] || sleep "$(cat "$dir/$f.wait")"
reply="$dir/$f.$n"
[ -e "$reply" ] || reply="$dir/$f"
[ -e "$reply" ] || { echo "HTTP 404 " >&2; exit 0; }
IFS= read -r first < "$reply"
if [ "$first" = TIMEOUT ]; then echo "curl: (28) Operation timed out" >&2; exit 28; fi
printf 'HTTP %s\n' "$first" >&2
tail -n +2 "$reply"

#!/bin/sh
# Runs shell.qml in Quickshell against the plugin's own Store, once per
# scenario, each on a scratch data directory. Needs a graphical session.
# Exits 0 when every scenario passes.
set -u
here=$(cd "$(dirname "$0")" && pwd)
status=0
for scenario in ${TG_ONLY:-race fail large merge jira jira-send jira-retry jira-auth jira-move jira-switch jira-setup jira-start jira-create jira-epic jira-now jira-tree jira-full jira-odd jira-meant jira-edit jira-delete jira-fields jira-types jira-retype jira-cancel jira-loose jira-phone jira-desk alert update}; do
  work=$(mktemp -d)
  mkdir "$work/config" "$work/data"
  cp "$here/shell.qml" "$here/../../src/Store.qml" "$here/../../src/Model.js" \
    "$here/../../src/Jira.qml" "$here/../../src/Jira.js" "$here/../../src/JiraCreate.qml" "$here/../../src/Create.js" "$here/../../src/JiraEdit.qml" "$here/../../src/Edit.js" "$here/../../src/TimerAlert.qml" "$here/../../src/Updates.qml" "$here/../../src/Updates.js" "$work/config/"
  cp "$here/../../src/Phone.qml" "$here/../../src/Phone.js" "$here/../../src/PhoneDesk.qml" "$here/../../src/EditDraft.qml" "$work/config/"
  # In place of what talks to the phone: it writes down what it's told.
  cp "$here/phone_stub.py" "$work/config/phone_link.py"
  # What TimerAlert needs: the shell's Commons, the texts, and a stand-in for
  # the command that notifies, which writes down what it was given.
  ln -s "${OMARCHY_PATH:-/usr/share/omarchy}/shell/Commons" "$work/config/Commons"
  cp -r "$here/../../i18n" "$work/i18n"
  mkdir "$work/bin"
  printf '#!/bin/sh\nline=$(printf "%%s|" "$@")\necho "$line" >> "%s/told"\n' "$work" > "$work/bin/omarchy-notification-send"
  # Stand-ins for git, which finds 1.7.0 and a 1.8.0 not verified yet; for curl,
  # with the Marketplace's catalog in catalog.json; and for the script that installs, which fails
  # the first time. The second time it outlives the shell.
  sha=1111111111111111111111111111111111111111
  printf '#!/bin/sh\necho "$@" >> "%s/asked"\nprintf "%%s\\trefs/tags/v1.7.0\\n%%s\\trefs/tags/v1.8.0\\n" %s 2222222222222222222222222222222222222222\n' "$work" "$sha" > "$work/bin/git"
  printf '#!/bin/sh\necho "$@" >> "%s/catalogs"\ncat "%s"\n' "$work" "$here/catalog.json" > "$work/bin/curl"
  printf '#!/bin/sh\necho "$2 $3 $4 $5" >> "%s/ran"\n[ "$(wc -l < "%s/ran")" -gt 1 ] || exit 1\nsleep 3\n' "$work" "$work" > "$work/bin/install-version"
  chmod +x "$work/bin/"*
  fake=""
  case "$scenario" in jira*)
    fake="$work/jira"
    cp -r "$here/jira" "$fake"
    mkdir -p "$work/confighome/omarchy-task-groups"
    install -m 600 /dev/null "$work/confighome/omarchy-task-groups/jira-token"
    echo "ATATTtesttoken0123456789" > "$work/confighome/omarchy-task-groups/jira-token"
    if [ "$scenario" = jira-retry ]; then
      echo TIMEOUT > "$fake/post.1"
      printf '%s\n' 200 '{"worklogs":[{"author":{"accountId":"acc-1"},"started":"2026-12-19T09:00:00.000+0000","timeSpentSeconds":300}]}' > "$fake/get"
    fi
    # The first new issue gets no answer, though Jira made it.
    if [ "$scenario" = jira-create ]; then
      echo TIMEOUT > "$fake/create.1"
      printf '%s\n' 200 '{"issues":[{"id":"70","key":"PRJ-70","fields":{},"properties":{"task-groups":{"id":"m1"}}}],"isLast":true}' > "$fake/made"
    fi
    [ "$scenario" = jira-epic ] && printf '%s\n' 201 '{"id":"71","key":"PRJ-71"}' > "$fake/create.2"
    # Whether the first worklog arrived can't be read.
    if [ "$scenario" = jira-odd ]; then
      echo TIMEOUT > "$fake/post.1"
      printf '%s\n' 200 'not what Jira sends' > "$fake/get"
    fi
    # Time to change things while Jira is being asked.
    if [ "$scenario" = jira-meant ]; then
      echo 2 > "$fake/types.wait"
      echo 2 > "$fake/made.wait"
      printf '%s\n' 200 '{"issues":[],"isLast":true}' > "$fake/made"
    fi
    # Editing, and a second subtask turning up between the question and the yes.
    if [ "$scenario" = jira-edit ] || [ "$scenario" = jira-delete ]; then
      echo 204 > "$fake/edit"
      printf '%s\n' 400 '{"errors":{"summary":"Not that one."}}' > "$fake/edit.2"
      printf '%s\n' 200 '{"id":"1","key":"PRJ-1","fields":{"summary":"Website","assignee":{"accountId":"acc-1","displayName":"Luca"},"customfield_1":{"id":"10","value":"Web"}},"editmeta":{"fields":{"summary":{"name":"Summary","required":true,"schema":{"type":"string","system":"summary"},"operations":["set"]},"assignee":{"name":"Assignee","schema":{"type":"user","system":"assignee"},"operations":["set"]},"customfield_1":{"name":"Product","schema":{"type":"option"},"operations":["set"],"allowedValues":[{"id":"10","value":"Web"},{"id":"11","value":"App"}]}}}}' > "$fake/form"
      printf '%s\n' 200 '{"permissions":{"DELETE_ISSUES":{"havePermission":true}}}' > "$fake/may"
      if [ "$scenario" = jira-edit ]; then
        printf '%s\n' 200 '{"id":"1","key":"PRJ-1","fields":{"summary":"Website","subtasks":[{"id":"30","key":"PRJ-30"}]}}' > "$fake/about"
        echo 204 > "$fake/delete"
      else
        printf '%s\n' 200 '{"permissions":{"DELETE_ISSUES":{"havePermission":false}}}' > "$fake/may.1"
        printf '%s\n' 200 '{"id":"11","key":"PRJ-11","fields":{"summary":"Pay","subtasks":[{"id":"30","key":"PRJ-30"},{"id":"31","key":"PRJ-31"}],"aggregatetimespent":3600}}' > "$fake/about"
        for n in 1 2; do printf '%s\n' 200 '{"id":"11","key":"PRJ-11","fields":{"summary":"Pay","subtasks":[{"id":"30","key":"PRJ-30"}]}}' > "$fake/about.$n"; done
        echo 404 > "$fake/about.5"
        echo TIMEOUT > "$fake/delete.1"
      fi
    fi
    # The same from a phone.
    if [ "$scenario" = jira-desk ]; then
      echo 204 > "$fake/edit"
      echo 204 > "$fake/delete"
      printf '%s\n' 200 '{"id":"1","key":"PRJ-1","fields":{"summary":"Website","assignee":{"accountId":"acc-1","displayName":"Luca"},"customfield_1":{"id":"10","value":"Web"}},"editmeta":{"fields":{"summary":{"name":"Summary","required":true,"schema":{"type":"string","system":"summary"},"operations":["set"]},"assignee":{"name":"Assignee","schema":{"type":"user","system":"assignee"},"operations":["set"]},"customfield_1":{"name":"Product","schema":{"type":"option"},"operations":["set"],"allowedValues":[{"id":"10","value":"Web"},{"id":"11","value":"App"}]}}}}' > "$fake/form"
      printf '%s\n' 200 '{"permissions":{"DELETE_ISSUES":{"havePermission":true}}}' > "$fake/may"
      printf '%s\n' 200 '{"id":"11","key":"PRJ-11","fields":{"summary":"Pay","subtasks":[{"id":"30","key":"PRJ-30"},{"id":"31","key":"PRJ-31"}]}}' > "$fake/about"
      printf '%s\n' 200 '{"id":"11","key":"PRJ-11","fields":{"summary":"Pay","subtasks":[{"id":"30","key":"PRJ-30"}]}}' > "$fake/about.1"
      printf '%s\n' 201 '{"id":"81","key":"PRJ-81"}' > "$fake/create.1"
      printf '%s\n' 201 '{"id":"82","key":"PRJ-82"}' > "$fake/create.2"
    fi
    # A project with bugs, which have a field of their own.
    if [ "$scenario" = jira-types ]; then
      printf '%s\n' 200 '{"issueTypes":[{"id":"10004","name":"Bug","hierarchyLevel":0},{"id":"10001","name":"Task","untranslatedName":"Task","hierarchyLevel":0},{"id":"10003","name":"Sub-task","subtask":true,"hierarchyLevel":-1}]}' > "$fake/types"
      printf '%s\n' 200 '{"fields":[{"fieldId":"customfield_9","name":"Severity","required":true,"schema":{"type":"option"},"allowedValues":[{"id":"90","value":"High"}]}]}' > "$fake/fields-10004"
      printf '%s\n' 201 '{"id":"81","key":"PRJ-81"}' > "$fake/create.1"
      printf '%s\n' 201 '{"id":"82","key":"PRJ-82"}' > "$fake/create.2"
    fi
    # A task that an edit makes a feature, and only a move a bug: refused once,
    # then slow.
    if [ "$scenario" = jira-retype ] || [ "$scenario" = jira-cancel ]; then
      printf '%s\n' 200 '{"issueTypes":[{"id":"10001","name":"Task","untranslatedName":"Task","hierarchyLevel":0},{"id":"10004","name":"Bug","hierarchyLevel":0},{"id":"10005","name":"Feature","hierarchyLevel":0},{"id":"10003","name":"Sub-task","subtask":true,"hierarchyLevel":-1}]}' > "$fake/types"
      printf '%s\n' 200 '{"fields":[{"fieldId":"customfield_3","name":"Customer","required":true,"schema":{"type":"array","items":"string"}}]}' > "$fake/fields-10004"
      printf '%s\n' 200 '{"fields":[]}' > "$fake/fields-10005"
      form() { printf '200\n{"id":"11","key":"PRJ-11","fields":{"summary":"Header","issuetype":{"id":"%s","hierarchyLevel":0},"parent":{"id":"1","key":"PRJ-1"}},"editmeta":{"fields":{"summary":{"name":"Summary","required":true,"schema":{"type":"string","system":"summary"},"operations":["set"]},"issuetype":{"name":"Type","schema":{"type":"issuetype"},"operations":[],"allowedValues":[{"id":"10001","name":"Task","hierarchyLevel":0},{"id":"10005","name":"Feature","hierarchyLevel":0}]},"customfield_3":{"name":"Customer","schema":{"type":"array","items":"string"},"operations":["add","set","remove"]}}}}\n' "$1"; }
      form 10001 > "$fake/form"
      form 10005 > "$fake/form.2"
      echo 204 > "$fake/edit"
      printf '%s\n' 200 '{"permissions":{"MOVE_ISSUES":{"havePermission":true},"BULK_CHANGE":{"havePermission":true}}}' > "$fake/may"
      printf '%s\n' 200 '{"permissions":{"MOVE_ISSUES":{"havePermission":true},"BULK_CHANGE":{"havePermission":false}}}' > "$fake/may.1"
      printf '%s\n' 201 '{"taskId":"900"}' > "$fake/retype"
      printf '%s\n' 200 '{"taskId":"900","status":"COMPLETE","failedAccessibleIssues":{"11":["Not now."]}}' > "$fake/queue.1"
      printf '%s\n' 200 '{"taskId":"900","status":"RUNNING"}' > "$fake/queue.2"
      printf '%s\n' 200 '{"taskId":"900","status":"COMPLETE","processedAccessibleIssues":[11]}' > "$fake/queue"
      printf '%s\n' 200 '{"id":"11","key":"PRJ-11","fields":{"issuetype":{"id":"10005","name":"Feature","hierarchyLevel":0},"parent":{"id":"1"}}}' > "$fake/type"
      printf '%s\n' 200 '{"id":"11","key":"PRJ-11","fields":{"issuetype":{"id":"10004","name":"Bug","hierarchyLevel":0},"parent":{"id":"1"}}}' > "$fake/type.3"
      # Every move works, and each answer takes long enough to cancel meanwhile.
      if [ "$scenario" = jira-cancel ]; then
        form 10001 > "$fake/form.2"
        sed 's/{"issues":\[\({.*}\)\],"isLast"/{"issues":[\1,{"id":"12","key":"PRJ-12","fields":{"summary":"Footer","status":{"name":"Da fare","statusCategory":{"key":"new"}},"issuetype":{"id":"10001","hierarchyLevel":0}}}],"isLast"/' "$here/jira/tasks" > "$fake/tasks"
        cp "$fake/may" "$fake/may.1"
        cp "$fake/queue" "$fake/queue.1"
        cp "$fake/queue" "$fake/queue.2"
        cp "$fake/type" "$fake/type.3"
        for f in may edit type transitions; do echo 0.5 > "$fake/$f.wait"; done
      fi
    fi
    # A task in no epic with a subtask, found by the next search beside one made
    # in Jira itself.
    if [ "$scenario" = jira-loose ]; then
      open='"status":{"name":"Da fare","statusCategory":{"key":"new"}}'
      call='"id":"81","key":"PRJ-81","fields":{"summary":"Call them",'"$open"',"issuetype":{"id":"10001","hierarchyLevel":0}}'
      printf '%s\n' 201 '{"id":"81","key":"PRJ-81"}' > "$fake/create.1"
      printf '%s\n' 201 '{"id":"82","key":"PRJ-82"}' > "$fake/create.2"
      printf '200\n{"issues":[{%s,"properties":{"task-groups":{"id":"m1"}}},{"id":"82","key":"PRJ-82","fields":{"summary":"Dial",%s,"issuetype":{"id":"10003","subtask":true,"hierarchyLevel":-1},"parent":{%s}}},{"id":"90","key":"PRJ-90","fields":{"summary":"Elsewhere",%s,"issuetype":{"id":"10001","hierarchyLevel":0}}}],"isLast":true}\n' \
        "$call" "$open" "$call" "$open" > "$fake/tasks.2"
      cp "$fake/tasks.2" "$fake/tasks.3"
      cp "$fake/tasks.2" "$fake/tasks.4"
    fi
    # Jira's fields, people and projects change after they were first read, and
    # the second task lacks a field that's required by then.
    if [ "$scenario" = jira-fields ]; then
      field() { printf '{"fieldId":"customfield_%s","name":"%s","required":%s,"schema":{"type":"option"},"allowedValues":[%s]}' "$@"; }
      printf '200\n{"fields":[%s,%s]}\n' "$(field 1 Supplier true '{"id":"10","value":"Rossi"},{"id":"12","value":"Verdi"}')" "$(field 2 Product false '{"id":"20","value":"Web"}')" > "$fake/fields-10000.2"
      printf '200\n{"fields":[%s]}\n' "$(field 2 Product true '{"id":"20","value":"Web"}')" > "$fake/fields-10001.2"
      printf '%s\n' 200 '[{"accountId":"acc-7","displayName":"Nina","active":true}]' > "$fake/people.2"
      echo 500 > "$fake/people.3"
      printf '%s\n' 200 '{"values":[{"key":"PRJ","name":"Project"},{"key":"NEW","name":"New one"}],"isLast":true}' > "$fake/projects.2"
      printf '%s\n' 201 '{"id":"81","key":"PRJ-81"}' > "$fake/create.1"
      printf '%s\n' 400 '{"errors":{"customfield_2":"Product is required."}}' > "$fake/create.2"
      printf '%s\n' 201 '{"id":"82","key":"PRJ-82"}' > "$fake/create.3"
    fi
    # A subtask of the user's, in somebody else's task and epic.
    if [ "$scenario" = jira-tree ]; then
      theirs='"assignee":{"accountId":"acc-9"},"status":{"name":"Da fare","statusCategory":{"key":"new"}}'
      sed 's/{"issues":\[/{"issues":[{"id":"22","key":"PRJ-22","fields":{"summary":"Icon","status":{"name":"Da fare","statusCategory":{"key":"new"}},"issuetype":{"id":"10003","subtask":true,"hierarchyLevel":-1},"parent":{"id":"21","key":"PRJ-21","fields":{"summary":"Cart","issuetype":{"id":"10001","hierarchyLevel":0}}}}},/' \
        "$here/jira/tasks" > "$fake/tasks"
      printf '%s\n' 200 '{"issues":[{"id":"21","key":"PRJ-21","fields":{"summary":"Cart",'"$theirs"',"issuetype":{"id":"10001","hierarchyLevel":0},"parent":{"id":"2","key":"PRJ-2","fields":{"summary":"Shop","status":{"statusCategory":{"key":"new"}},"issuetype":{"hierarchyLevel":1}}}}}]}' > "$fake/bulk"
    fi
    [ "$scenario" = jira-setup ] && rm -r "$work/confighome/omarchy-task-groups"
    [ "$scenario" = jira-auth ] && printf '%s\n' 401 '{}' > "$fake/myself" ;;
  esac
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
  if [ "$scenario" = jira-start ]; then
    mkdir -m 700 "$work/data/omarchy-task-groups"
    flock "$work/data/omarchy-task-groups/tasks.lock" sleep 4 &
  fi
  out=$(PATH="$work/bin:$PATH" TG_PHONE="$work/phone" TG_TOLD="$work/told" TG_INSTALL="$work/bin/install-version" TG_I18N="$work/i18n" TG_SCENARIO=$scenario TG_JIRA_FAKE=$fake XDG_CONFIG_HOME="$work/confighome" XDG_DATA_HOME="$work/data" \
    timeout 60 qs -p "$work/config" 2>&1)
  echo "$scenario:"
  printf '%s\n' "$out" | grep -E 'qml.*: |ERROR' | sed 's/^.*qml[^:]*: /  /'
  printf '%s\n' "$out" | grep -q 'PASS$' || status=1
  if [ "$scenario" = jira-setup ]; then
    token="$work/confighome/omarchy-task-groups/jira-token"
    echo "  token file: mode $(stat -c %a "$token"), files beside it: $(($(ls -A "$(dirname "$token")" | wc -l) - 1))"
    [ "$(stat -c %a "$token")" = 600 ] && [ "$(cat "$token")" = pasted-test-token-9876543210 ] || status=1
  fi
  if [ "$scenario" = jira-phone ]; then
    echo "  key left behind: $(ls "$work/confighome/omarchy-task-groups" | grep -c phone-key)"
    [ ! -e "$work/confighome/omarchy-task-groups/phone-key" ] || status=1
  fi
  if [ "$scenario" = update ]; then
    sleep 3
    echo "  asked: $(cat "$work/asked")"
    echo "  told: $(cat "$work/told" 2>/dev/null)"
    [ "$(wc -l < "$work/asked")" = 1 ] && [ "$(wc -l < "$work/catalogs")" = 1 ] \
      && [ "$(sort -u "$work/ran")" = "https://github.com/lochy54/omarchy-task-groups $sha lochy.task-groups 1.7.0" ] && [ "$(wc -l < "$work/ran")" = 2 ] \
      && grep -q "|Task Groups 1.7.0|" "$work/told" || status=1
  fi
  chmod -R u+w "$work"
  rm -rf "$work"
done
exit $status

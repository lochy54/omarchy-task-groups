// Runs the plugin's Store in Quickshell. tests/store/run.sh starts it once per
// scenario, on a scratch data directory; it prints PASS or FAIL and exits.
//   race   three Stores on one file, as three bars without the shared service
//          would be, saving over each other
//   fail   a write that fails is kept and retried, not dropped
//   large  a file past the limits is neither loaded nor written
//   merge  two edits that each fit, but not together, never make a file past
//          the limits
//   jira        the service Store syncs from a fake Jira (tests/store/jira)
//   jira-send   a 5-minute session on a Jira task is sent as one worklog
//   jira-retry  the first POST times out; the next round finds it already in
//               Jira's worklogs and doesn't post again
//   jira-auth   after Jira refuses the token, polls leave Jira alone until the
//               token file changes
//   jira-move   closing a task closes it in Jira, after its worklog; with two
//               statuses to choose from, nothing happens until one is chosen
//   jira-setup  a token typed in the panel makes the connection work, and is
//               saved for the user's eyes only (run.sh checks the file)
//   jira-start  Jira is read as soon as the data file is, even when that takes
//               longer than checking the settings (run.sh holds the lock)
//   jira-create a task added to an epic is made in Jira once, though the first
//               request got no answer, and its time goes on it
//   jira-epic   an epic made from the form, for somebody else, stays and takes
//               a task
//   jira-now    whole minutes are in Jira as soon as the timer stops; less than one
//               waits for the next session
//   jira-tree   a subtask in somebody else's task shows under it; one added here is
//               made in its task, with its own time
//   jira-full   a file with no room left to note that a worklog is going out:
//               it isn't sent, and nothing spins
//   jira-odd    answers that make no sense are asked for again only after a wait
//   jira-meant  a task moved, or an epic called off, while Jira is being asked
//               is made where it is now, or not at all
//   jira-edit   a title, then an epic's form, change in Jira first, sending only
//               what changed; an epic is deleted without the tasks in it
//   jira-delete nothing is deleted without permission, or before the user has seen
//               all that goes with it; one with no answer is deleted once
//   jira-fields what Jira asks for is read again each time a form opens, and
//               when it turns a task down
//   jira-types  a project's types and the words a field has had are offered, and a bug is made as a bug, with
//               the fields that bugs have
//   jira-retype a task becomes a feature in an edit, and a bug by moving it, in
//               its epic and with the field bugs require; not without
//               permission, and a move Jira turns down is told
//   jira-cancel a change of type called off while Jira is being asked is never
//               sent, nor for a task that's gone or was opened again meanwhile
//   jira-loose  a task under No group is made in the project picked, in no epic,
//               with the time from before; it stays there, with its subtask and
//               the others in no epic
//   jira-phone  a phone is linked with a key only the user can read; a session from
//               it, whose end comes first, is logged once, a status that Jira
//               offers several of is picked there, and unlinking leaves nothing
//   jira-desk   from a phone, a task is made in no epic, an epic made and edited
//               and a task deleted, each once: not for an old message sent
//               again, nor after a yes to a question that has changed since
//   alert       a timer running for hours is told once each time they go by, with
//               a title that can't pass for markup or an option
//   update      the newer version the Marketplace verified is found once and
//               offered, not one it hasn't, unless turned off; it
//               isn't installed while an edit is unsaved, a failure is told, and
//               an update outlives the plugin it reloads (run.sh checks)
//   jira-switch a worklog made for one site is never sent to another
import QtQuick
import Quickshell
import Quickshell.Io
import "Model.js" as Model
import "Create.js" as Create
import "Edit.js" as Edit

ShellRoot {
  id: shell
  readonly property string scenario: Quickshell.env("TG_SCENARIO")
  readonly property var stores: [a, b, c]
  property int n: 0
  readonly property int edits: 120

  Store {
    id: a
    // The service is the Store the shell hands a manifest to.
    manifest: shell.scenario.indexOf("jira") === 0 || ["alert", "update"].indexOf(shell.scenario) >= 0 ? ({ id: "lochy.task-groups", version: "1.6.0" }) : null
  }
  Store { id: b }
  Store { id: c }

  function finish(ok, lines) {
    lines.forEach(function(l) { console.log(l) })
    console.log(ok ? "PASS" : "FAIL")
    Qt.exit(ok ? 0 : 1)
  }

  function fileText() {
    disk.reload()
    return disk.text()
  }

  FileView { id: disk; path: a.path; blockAllReads: true; printErrors: false }
  Process { id: sh }

  // ---- race: each tick one Store adds a task; some ticks also add a note,
  // start a timer, or delete an older task.
  Timer {
    interval: 5
    repeat: true
    running: shell.scenario === "race" && a.ready && b.ready && c.ready
    onTriggered: {
      var s = shell.stores[shell.n % 3]
      var i = shell.n
      s.apply(Model.addTask(s.data_, "task " + i, "", "t" + i, Date.now()))
      if (i % 4 === 0) s.apply(Model.addNote(s.data_, "note " + i, "n" + i, Date.now()))
      if (i % 7 === 3) s.apply(Model.toggleTimer(s.data_, "t" + (i - 1), Date.now()))
      if (i % 10 === 9) s.apply(Model.removeTask(s.data_, "t" + (i - 9)))
      if (++shell.n === shell.edits) { stop(); raceDone.start() }
    }
  }

  Timer {
    id: raceDone
    interval: 4000
    onTriggered: {
      var want = []
      for (var i = 0; i < shell.edits; i++) if (i % 10 !== 0) want.push("t" + i)
      var file = Model.parse(shell.fileText())
      var ok = true, lines = []
      shell.stores.forEach(function(s, k) {
        var ids = s.data_.tasks.map(function(t) { return t.id }).sort()
        var running = s.data_.tasks.filter(function(t) { return t.timer.isRunning }).length
        var good = !s.dirty && s.problem === "" && JSON.stringify(ids) === JSON.stringify(want.slice().sort())
          && s.data_.notes.length === shell.edits / 4 && running <= 1 && Model.same(s.data_, file)
        lines.push("store " + k + ": " + ids.length + " tasks, " + s.data_.notes.length + " notes, " + running + " timer running" + (good ? "" : "  <- wrong"))
        ok = ok && good
      })
      shell.finish(ok, lines)
    }
  }

  // ---- fail: the data directory turns read-only, an edit is made, and the
  // directory is restored.
  property int step: 0
  Timer {
    interval: 1500
    repeat: true
    running: shell.scenario === "fail" && a.ready && b.ready && c.ready
    onTriggered: {
      shell.step++
      if (shell.step === 1) {
        sh.exec(["chmod", "500", a.dir])
      } else if (shell.step === 2) {
        a.apply(Model.addTask(a.data_, "kept", "", "k1", Date.now()))
      } else if (shell.step === 4) {
        var failed = a.problem === "save" && a.dirty && Model.find(a.data_.tasks, "k1") !== null
          && Model.find(Model.parse(shell.fileText()).tasks, "k1") === null
        console.log("while read-only: problem=" + a.problem + " dirty=" + a.dirty + (failed ? "" : "  <- wrong"))
        if (!failed) shell.finish(false, [])
        sh.exec(["chmod", "700", a.dir])
      } else if (shell.step === 10) {
        stop()
        var inFile = Model.find(Model.parse(shell.fileText()).tasks, "k1") !== null
        var good = inFile && a.problem === "" && !a.dirty && shell.stores.every(function(s) { return Model.find(s.data_.tasks, "k1") !== null })
        shell.finish(good, ["after restore: in file=" + inFile + " problem=" + a.problem + " dirty=" + a.dirty + (good ? "" : "  <- wrong")])
      }
    }
  }

  // ---- merge: run.sh leaves a file one note short of Model.MAX_NOTES, and two
  // Stores each add a note at once.
  Timer {
    interval: 500
    running: shell.scenario === "merge" && a.ready && b.ready && c.ready
    onTriggered: {
      var first = a.apply(Model.addNote(a.data_, "from a", "na", Date.now()))
      var second = b.apply(Model.addNote(b.data_, "from b", "nb", Date.now()))
      mergeDone.accepted = first && second
      mergeDone.start()
    }
  }
  Timer {
    id: mergeDone
    property bool accepted: false
    interval: 4000
    onTriggered: {
      var file = Model.parse(shell.fileText())
      var notes = file ? file.notes.length : -1
      var settled = shell.stores.every(function(s) { return !s.dirty && Model.same(s.data_, file) })
      var told = a.full || b.full
      var good = accepted && notes === Model.MAX_NOTES && settled && told
      shell.finish(good, ["both accepted=" + accepted + " notes in file=" + notes + " (limit " + Model.MAX_NOTES + ") all match file=" + settled + " refusal shown=" + told])
    }
  }

  // ---- jira: one sync from the fake Jira.
  readonly property var jiraSettings: ({ jira: "On", jiraSite: "acme.atlassian.net", jiraEmail: "me@example.com" })
  Timer {
    interval: 300
    running: shell.scenario === "jira" && a.ready
    onTriggered: {
      a.applySettings(shell.jiraSettings)
      a.jira.syncNow()
      jiraDone.start()
    }
  }
  Timer {
    id: jiraDone
    interval: 4000
    onTriggered: {
      var file = Model.parse(shell.fileText())
      var group = Model.find(file.groups, "jira-1")
      var task = Model.find(file.tasks, "jira-11")
      var good = !!group && group.name === "Website" && group.jira.mine && !!task && task.groupId === "jira-1"
        && task.status === "todo" && file.jiraAccount && file.jiraAccount.displayName === "Test User"
        && a.jira.state === "ok" && !b.jira && !c.jira
      shell.finish(good, ["group=" + (group ? group.name : "none") + " task=" + (task ? task.title + "/" + task.status : "none")
        + " account=" + (file.jiraAccount ? file.jiraAccount.displayName : "none") + " state=" + a.jira.state + " problem=" + a.jira.problem
        + " fallback stores without jira=" + (!b.jira && !c.jira)])
    }
  }

  // ---- jira-send and jira-retry
  FileView { id: fakeLog; path: Quickshell.env("TG_JIRA_FAKE") ? Quickshell.env("TG_JIRA_FAKE") + "/log" : ""; blockAllReads: true; printErrors: false }
  function fakeRequests(kind) {
    fakeLog.reload()
    return fakeLog.text().split("\n").filter(function(l) { return l.indexOf(kind) === 0 })
  }
  readonly property double sessionStart: Date.parse("2026-12-19T09:00:00.000Z")
  property int sendStep: 0
  Timer {
    interval: 1500
    repeat: true
    running: (shell.scenario === "jira-send" || shell.scenario === "jira-retry") && a.ready
    onTriggered: {
      shell.sendStep++
      if (shell.sendStep === 1) {
        a.applySettings(shell.jiraSettings)
        a.jira.syncNow()
      } else if (shell.sendStep === 2) {
        var d = Model.toggleTimer(a.data_, "jira-11", shell.sessionStart)
        a.apply(Model.toggleTimer(d, "jira-11", shell.sessionStart + 300000))
      } else if (shell.sendStep === 3) {
        a.jira.syncNow()
      } else if (shell.sendStep === 5 && shell.scenario === "jira-retry") {
        a.jira.pauseUntil = 0
        a.jira.syncNow()
      } else if (shell.sendStep === 7) {
        stop()
        var file = Model.parse(shell.fileText())
        var posts = shell.fakeRequests("POST post")
        var gets = shell.fakeRequests("GET get")
        var wantGets = shell.scenario === "jira-retry" ? 1 : 0
        var good = file.pendingWorklogs.length === 0 && posts.length === 1 && gets.length === wantGets
          && posts[0].indexOf('"timeSpentSeconds":300') >= 0 && posts[0].indexOf('"started":"2026-12-19T09:00:00.000+0000"') >= 0
          && a.jira.state === "ok"
        shell.finish(good, ["queue left=" + file.pendingWorklogs.length + " posts=" + posts.length + " worklog checks=" + gets.length
          + " state=" + a.jira.state + " problem=" + a.jira.problem])
      }
    }
  }

  // ---- jira-auth: the fake answers /myself with 401.
  property int authStep: 0
  Process {
    id: newToken
    // A token saved again: same name, a later modification time.
    command: ["sh", "-c", "touch -d @$(( $(date +%s) + 10 )) \"$1\"", "sh", Quickshell.env("XDG_CONFIG_HOME") + "/omarchy-task-groups/jira-token"]
  }
  Timer {
    interval: 1500
    repeat: true
    running: shell.scenario === "jira-auth" && a.ready
    onTriggered: {
      shell.authStep++
      if (shell.authStep === 1) {
        a.applySettings(shell.jiraSettings)
        a.jira.syncNow()
      } else if (shell.authStep === 2) {
        shell.authFirst = shell.fakeRequests("GET myself").length
        a.jira.checkToken() // what each 30-second poll does now
        a.jira.syncNow()    // and what opening the panel does
      } else if (shell.authStep === 4) {
        shell.authPolled = shell.fakeRequests("GET myself").length
        newToken.running = true
      } else if (shell.authStep === 5) {
        a.jira.checkToken()
      } else if (shell.authStep === 7) {
        stop()
        var after = shell.fakeRequests("GET myself").length
        var good = shell.authFirst === 1 && shell.authPolled === 1 && after === 2 && a.jira.problem === "auth"
        shell.finish(good, ["requests: first=" + shell.authFirst + " after polls=" + shell.authPolled
          + " after the token changed=" + after + " problem=" + a.jira.problem])
      }
    }
  }
  property int authFirst: -1
  property int authPolled: -1

  // ---- jira-move
  property int moveStep: 0
  property var seen: ({})
  Timer {
    interval: 1500
    repeat: true
    running: shell.scenario === "jira-move" && a.ready
    onTriggered: {
      var task = Model.find(a.data_.tasks, "jira-11")
      shell.moveStep++
      if (shell.moveStep === 1) {
        a.applySettings(shell.jiraSettings)
        a.jira.syncNow()
      } else if (shell.moveStep === 2) {
        shell.seen.tabs = Model.tabs(a.data_, "jira-1").map(function(t) { return t.name }).join(",")
        a.jira.changeStatus("jira-11", { status: "in_progress" }) // two of those
      } else if (shell.moveStep === 3) {
        shell.seen.asked = a.jira.change ? a.jira.change.options.map(function(o) { return o.name }).join(",") : "nothing"
        shell.seen.untouched = task.status === "todo" && shell.fakeRequests("POST move").length === 0
        a.jira.changeStatus("jira-11", a.jira.change.options[1])
      } else if (shell.moveStep === 4) {
        shell.seen.chosen = task.jira.step
        var d = Model.toggleTimer(a.data_, "jira-11", shell.sessionStart)
        a.apply(Model.pauseTask(d, "jira-11", shell.sessionStart + 300000))
        a.jira.changeStatus("jira-11", { status: "done" })
      } else if (shell.moveStep === 5) {
        a.jira.syncNow() // the fake's search still says "Da fare"
      } else if (shell.moveStep === 7) {
        stop()
        var file = Model.parse(shell.fileText())
        var saved = Model.find(file.tasks, "jira-11")
        var writes = shell.fakeRequests("POST").filter(function(l) { return / (post|move) /.test(l) })
          .map(function(l) { return l.split(" ")[1] + (/"id":"(\d+)"/.exec(l) || ["", ""])[1] }).join(",")
        var good = shell.seen.tabs === "Da fare,In corso,In revisione,Completata" && shell.seen.asked === "In corso,In revisione,Completata"
          && shell.seen.untouched && shell.seen.chosen === "In revisione" && writes === "move31,post,move41"
          && saved.status === "done" && saved.jira.step === "Completata" && a.jira.change === null
        shell.finish(good, ["tabs=" + shell.seen.tabs + " asked=" + shell.seen.asked + " chosen=" + shell.seen.chosen
          + " writes=" + writes + " ended=" + saved.jira.step + "/" + saved.status])
      }
    }
  }

  // ---- jira-setup
  property int setupStep: 0
  Timer {
    interval: 1200
    repeat: true
    running: shell.scenario === "jira-setup" && a.ready
    onTriggered: {
      shell.setupStep++
      if (shell.setupStep === 1) {
        a.applySettings(shell.jiraSettings)
      } else if (shell.setupStep === 2) {
        shell.seen.before = a.jira.state + "/" + a.jira.tokenState
        a.jira.saveToken("no good", function(ok) { shell.seen.bad = ok })
        a.jira.saveToken(" pasted-test-token-9876543210\n", function(ok) { shell.seen.saved = ok })
      } else if (shell.setupStep === 4) {
        stop()
        var good = shell.seen.before === "setup/missing" && shell.seen.bad === false && shell.seen.saved === true
          && a.jira.state === "ok" && a.data_.groups.length === 1
        shell.finish(good, ["before=" + shell.seen.before + " bad token taken=" + shell.seen.bad + " saved=" + shell.seen.saved
          + " after=" + a.jira.state])
      }
    }
  }

  // ---- jira-create
  property int createStep: 0
  Timer {
    interval: 1500
    repeat: true
    running: shell.scenario === "jira-create" && a.ready
    onTriggered: {
      shell.createStep++
      if (shell.createStep === 1) {
        a.applySettings(shell.jiraSettings)
      } else if (shell.createStep === 2) {
        var d = Model.forJira(Model.addTask(a.data_, "Call", "jira-1", "m1", Date.now()), "m1")
        d = Model.toggleTimer(d, "m1", shell.sessionStart)
        a.apply(Model.toggleTimer(d, "m1", shell.sessionStart + 300000))
      } else if (shell.createStep === 3) {
        shell.seen.early = shell.fakeRequests("POST post").length
        // A minute later.
        var later = Model.copy(a.data_)
        Model.find(later.tasks, "m1").create.triedAt = new Date(Date.now() - 61000).toISOString()
        a.apply(later)
        a.jira.pauseUntil = 0
        a.jira.syncNow()
      } else if (shell.createStep === 5) {
        a.jira.syncNow()
      } else if (shell.createStep === 6) {
        stop()
        var task = Model.find(Model.parse(shell.fileText()).tasks, "m1")
        var creates = shell.fakeRequests("POST create"), posts = shell.fakeRequests("POST post")
        var good = creates.length === 1 && creates[0].indexOf('"parent":{"key":"PRJ-1"}') > 0 && creates[0].indexOf('"accountId":"acc-1"') > 0
          && shell.seen.early === 0 && posts.length === 1 && posts[0].indexOf("/issue/PRJ-70/worklog") > 0
          && !!task.jira && task.jira.key === "PRJ-70" && !task.create
        shell.finish(good, ["creates=" + creates.length + " worklogs before=" + shell.seen.early + " after=" + posts.length
          + " task=" + JSON.stringify(task.jira || task.create)])
      }
    }
  }

  // ---- jira-epic
  property int epicStep: 0
  Timer {
    interval: 1500
    repeat: true
    running: shell.scenario === "jira-epic" && a.ready
    onTriggered: {
      shell.epicStep++
      var c = a.jira.creator
      if (shell.epicStep === 1) {
        a.applySettings(shell.jiraSettings)
      } else if (shell.epicStep === 2) {
        c.loadProjects()
        c.loadProject("PRJ")
      } else if (shell.epicStep === 3) {
        shell.seen.offered = c.projects.length + "/" + c.people.PRJ.length + "/" + c.metas["PRJ/epic"].fields.length + "/" + c.waiting + c.problem
        c.createEpic({ name: "Launch", project: "PRJ", assignee: "acc-9", values: { customfield_1: "10" } }, function(id) { shell.seen.group = id })
      } else if (shell.epicStep === 4) {
        a.apply(Model.forJira(Model.addTask(a.data_, "Call", "jira-70", "m1", Date.now()), "m1"))
      } else if (shell.epicStep === 5) {
        a.jira.syncNow()
      } else if (shell.epicStep === 6) {
        stop()
        var file = Model.parse(shell.fileText())
        var creates = shell.fakeRequests("POST create"), assigns = shell.fakeRequests("PUT assign")
        var task = Model.find(file.tasks, "m1")
        var good = shell.seen.offered === "1/2/1/0" && shell.seen.group === "jira-70" && creates.length === 2 && assigns.length === 1
          && creates[0].indexOf('"customfield_1":{"id":"10"}') > 0 && assigns[0].indexOf('"accountId":"acc-9"') > 0
          && creates[1].indexOf('"parent":{"key":"PRJ-70"}') > 0 && !!Model.find(file.groups, "jira-70") && !!task.jira && task.jira.step === "To Do"
        shell.finish(good, ["offered=" + shell.seen.offered + " group=" + shell.seen.group + " creates=" + creates.length + " assigns=" + assigns.length
          + " task=" + JSON.stringify(task.jira || task.create) + " problem=" + c.problem + c.detail])
      }
    }
  }

  // ---- jira-fields
  Timer {
    property int step: 0
    property var seen: []
    interval: 1500
    repeat: true
    running: shell.scenario === "jira-fields" && a.ready
    function look() {
      var c = a.jira.creator
      seen.push([c.projects.length, (c.people.PRJ || []).map(function(p) { return p.value }).join(), ((c.metas["PRJ/epic"] || {}).fields || []).map(function(f) { return f.name + f.options.length }).join()].join(" "))
    }
    function open() {
      a.jira.creator.loadProjects()
      a.jira.creator.loadProject("PRJ")
      a.jira.creator.loadProject("PRJ")       // twice at once asks once
    }
    function add(id) { a.apply(Model.forJira(Model.addTask(a.data_, "Call " + id, "jira-1", id, Date.now()), id)) }
    function problem(id) {
      var t = Model.find(a.data_.tasks, id)
      return t.jira ? t.jira.key : t.create.problem
    }
    onTriggered: {
      switch (step++) {
      case 0: return a.applySettings(shell.jiraSettings)
      case 1: return open()
      case 2: look(); return open()
      case 3: look(); return a.jira.creator.loadPeople("PRJ")
      case 4: look(); return add("m1")
      case 5: seen.push(problem("m1")); return add("m2")
      case 6:
        seen.push(problem("m2"))
        return a.apply(Create.retry(a.data_, "m2", { customfield_2: "20" }))
      case 7: return a.jira.syncNow()
      case 8:
        stop()
        seen.push(problem("m2"))
        var asked = shell.fakeRequests("GET fields-10000").length, creates = shell.fakeRequests("POST create")
        var want = ["1 acc-1,acc-9 Supplier2", "2 acc-1,acc-7 Supplier2,Product1", "2 acc-1,acc-7 Supplier2,Product1", "PRJ-81", "fields", "PRJ-82"]
        shell.finish(JSON.stringify(seen) === JSON.stringify(want) && asked === 2 && creates.length === 3 && creates[2].indexOf('"customfield_2":{"id":"20"}') > 0,
          [JSON.stringify(seen), "epic fields asked=" + asked + " creates=" + creates.length])
      }
    }
  }

  // ---- jira-types
  Timer {
    property int step: 0
    property var seen: []
    interval: 1500
    repeat: true
    running: shell.scenario === "jira-types" && a.ready
    onTriggered: {
      var c = a.jira.creator
      switch (step++) {
      case 0: return a.applySettings(shell.jiraSettings)
      case 1:
        c.needTypes("PRJ")
        c.needTypes("PRJ")                    // asks once
        c.needWords("customfield_7", "Ma")
        c.needWords("customfield_7", "ma")
        return c.needWords("labels", "")
      case 2:
        var types = c.types["PRJ/task"] || []
        seen.push(types.map(function(t) { return t.name }).join(), (c.types["PRJ/subtask"] || []).length, shell.fakeRequests("GET types").length)
        var asked = shell.fakeRequests("GET words")
        seen.push((c.words["customfield_7/ma"] || []).join(), JSON.stringify(c.words["labels/"]), asked.length,
          asked[0].indexOf("fieldName=cf%5B7%5D&fieldValue=Ma") > 0 && asked[1].indexOf("fieldName=labels&fieldValue=") > 0, c.problem)
        a.apply(Model.forJira(Model.addTask(a.data_, "Plain", "jira-1", "m1", Date.now()), "m1"))
        a.apply(Model.forJira(Model.addTask(a.data_, "Broken", "jira-1", "m2", Date.now()), "m2", Object.assign({ "for": "PRJ/task" }, types[1])))
        return
      case 3:
        seen.push(Model.find(a.data_.tasks, "m2").create.problem, (c.metas["PRJ/task/10004"] || {}).fields.length)
        a.apply(Create.retry(a.data_, "m2", { customfield_9: "90" }))
        return
      case 4: return
      case 5:
        stop()
        var creates = shell.fakeRequests("POST create")
        ;["m1", "m2"].forEach(function(id) { var t = Model.find(a.data_.tasks, id); seen.push(t.jira ? t.jira.key + " " + t.jira.typeName : t.create.problem) })
        shell.finish(JSON.stringify(seen) === JSON.stringify(["Task,Bug", 1, 1, "MARS,M&M", "[]", 2, true, "", "fields", 1, "PRJ-81 Task", "PRJ-82 Bug"]) && creates.length === 2
          && creates[0].indexOf('"issuetype":{"id":"10001"}') > 0 && creates[1].indexOf('"issuetype":{"id":"10004"}') > 0 && creates[1].indexOf('"customfield_9":{"id":"90"}') > 0,
          [JSON.stringify(seen), "creates=" + creates.length])
      }
    }
  }

  // ---- jira-loose
  Timer {
    property int step: 0
    property var seen: []
    interval: 1500
    repeat: true
    running: shell.scenario === "jira-loose" && a.ready
    onTriggered: {
      switch (step++) {
      case 0: return a.applySettings(shell.jiraSettings)
      case 1:
        var d = Model.forJira(Model.addTask(a.data_, "Call", "", "m1", Date.now()), "m1", null, "PRJ")
        d = Model.forJira(Model.addTask(d, "Dial", "m1", "s1", Date.now()), "s1")
        d = Model.toggleTimer(d, "m1", shell.sessionStart)
        a.apply(Model.toggleTimer(d, "m1", shell.sessionStart + 300000))
        seen.push(a.data_.pendingWorklogs[0].issueKey)
        return
      case 2: return
      case 3: return a.jira.syncNow()
      case 4: return
      case 5:
        stop()
        var saved = Model.parse(shell.fileText())
        var creates = shell.fakeRequests("POST create"), posts = shell.fakeRequests("POST post")
        saved.tasks.filter(function(t) { return !t.groupId }).forEach(function(t) { seen.push(t.title + " " + (t.jira ? t.jira.key : "-") + (t.parentId ? " in " + t.parentId : "")) })
        shell.finish(JSON.stringify(seen) === JSON.stringify(["", "Elsewhere PRJ-90", "Dial PRJ-82 in m1", "Call them PRJ-81"])
          && creates.length === 2 && creates[0].indexOf('"parent"') < 0 && creates[0].indexOf('"project":{"key":"PRJ"}') > 0
          && creates[1].indexOf('"parent":{"key":"PRJ-81"}') > 0
          && posts.length === 1 && posts[0].indexOf("/issue/PRJ-81/worklog") > 0 && posts[0].indexOf('"timeSpentSeconds":300') > 0,
          [JSON.stringify(seen), "creates=" + creates.length + " worklogs=" + posts.length])
      }
    }
  }

  // ---- jira-now: nothing but the timer is touched after the first sync.
  // 90 s send a minute, 20 more send nothing, and 20 more make up a second one.
  property int nowStep: 0
  Timer {
    interval: 1500
    repeat: true
    running: shell.scenario === "jira-now" && a.ready
    onTriggered: {
      shell.nowStep++
      var at = shell.sessionStart + shell.nowStep * 600000
      if (shell.nowStep === 1) return a.applySettings(shell.jiraSettings)
      var posts = shell.fakeRequests("POST post")
      if (shell.nowStep > 2) shell.seen["after" + (shell.nowStep - 2)] = posts.length
      if (shell.nowStep < 5) {
        a.apply(Model.toggleTimer(a.data_, "jira-11", at))
        a.apply(Model.pauseTask(a.data_, "jira-11", at + (shell.nowStep === 2 ? 90000 : 20000)))
        return
      }
      stop()
      var counts = [shell.seen.after1, shell.seen.after2, shell.seen.after3].join(" ")
      var minutes = posts.every(function(p) { return p.indexOf('"timeSpentSeconds":60') > 0 })
      var left = Model.find(a.data_.tasks, "jira-11").unloggedSeconds
      shell.finish(counts === "1 1 2" && minutes && left === 10 && a.data_.pendingWorklogs.length === 0,
        ["posts after each stop=" + counts + " minutes=" + minutes + " left=" + left + " queue=" + a.data_.pendingWorklogs.length])
    }
  }

  // ---- jira-tree
  property int treeStep: 0
  Timer {
    interval: 1500
    repeat: true
    running: shell.scenario === "jira-tree" && a.ready
    onTriggered: {
      shell.treeStep++
      if (shell.treeStep === 1) {
        a.applySettings(shell.jiraSettings)
      } else if (shell.treeStep === 2) {
        shell.seen.tree = Model.tree(a.data_, "").map(function(r) { return r.name }).join(">")
        shell.seen.shown = Model.inView(a.data_, "all").map(function(t) { return t.title }).sort().join()
        var d = Model.forJira(Model.addTask(a.data_, "Menu", "jira-11", "m1", Date.now()), "m1")
        d = Model.toggleTimer(d, "m1", shell.sessionStart)
        a.apply(Model.toggleTimer(d, "m1", shell.sessionStart + 120000))
      } else if (shell.treeStep === 4) {
        stop()
        var task = Model.find(Model.parse(shell.fileText()).tasks, "m1")
        var asked = shell.fakeRequests("POST bulk"), creates = shell.fakeRequests("POST create"), posts = shell.fakeRequests("POST post")
        var good = asked.length === 1 && asked[0].indexOf('"issueIdsOrKeys":["21"]') > 0
          && shell.seen.tree === "Website>Header>Shop>Cart>Icon>" && shell.seen.shown === "Header,Icon"
          && creates.length === 1 && creates[0].indexOf('"parent":{"key":"PRJ-11"}') > 0 && creates[0].indexOf('"issuetype":{"id":"10003"}') > 0
          && posts.length === 1 && posts[0].indexOf("/issue/PRJ-70/worklog") > 0
          && task.parentId === "jira-11" && !!task.jira && task.jira.key === "PRJ-70"
        shell.finish(good, ["tree=" + shell.seen.tree + " shown=" + shell.seen.shown + " asked=" + asked.length + " creates=" + creates.length
          + " worklogs=" + posts.length + " task=" + JSON.stringify(task.jira || task.create) + " in " + task.parentId])
      }
    }
  }

  // ---- jira-full, jira-odd
  property int spinStep: 0
  Timer {
    interval: 1500
    repeat: true
    running: (shell.scenario === "jira-full" || shell.scenario === "jira-odd") && a.ready
    onTriggered: {
      shell.spinStep++
      var full = shell.scenario === "jira-full"
      if (shell.spinStep === 1) {
        a.applySettings(shell.jiraSettings)
      } else if (shell.spinStep === 2) {
        a.jira.pauseUntil = full ? Date.now() + 3600000 : 0
        var d = Model.toggleTimer(a.data_, "jira-11", shell.sessionStart)
        d = Model.toggleTimer(d, "jira-11", shell.sessionStart + 120000)
        // Notes up to 10 bytes short of the limit; "€" takes three.
        function room() { return Model.MAX_BYTES - Model.byteLength(Model.serialize(d)) }
        for (var i = 0; full && room() > 400; i++)
          d.notes.push({ id: "n" + i, text: new Array(Math.min(2000, Math.floor((room() - 200) / 3)) + 1).join("€"), createdAt: null })
        if (full) d.notes[d.notes.length - 1].text += new Array(room() - 10 + 1).join("x")
        shell.seen.applied = a.apply(d)
        shell.seen.room = Model.MAX_BYTES - Model.byteLength(Model.serialize(a.data_))
      } else if (shell.spinStep === 3) {
        a.jira.pauseUntil = 0
        a.jira.sendNow()
      } else if (shell.spinStep === 5) {
        stop()
        var posts = shell.fakeRequests("POST post").length, gets = shell.fakeRequests("GET get").length
        var waiting = a.data_.pendingWorklogs.length === 1
        var good = shell.seen.applied && waiting && !a.jira.busy && (full ? posts === 0 && shell.seen.room < 22 : posts === 1 && gets === 1)
        shell.finish(good, ["applied=" + shell.seen.applied + " room=" + shell.seen.room + " posts=" + posts + " checks=" + gets + " waiting=" + waiting + " busy=" + a.jira.busy])
      }
    }
  }

  // ---- jira-meant
  property int meantStep: 0
  Timer {
    interval: 1000
    repeat: true
    running: shell.scenario === "jira-meant" && a.ready
    onTriggered: {
      shell.meantStep++
      function creates() { return shell.fakeRequests("POST create") }
      if (shell.meantStep === 1) {
        a.applySettings(shell.jiraSettings)
      } else if (shell.meantStep === 3) {
        a.apply(Model.forJira(Model.addTask(a.data_, "Private", "jira-1", "m1", Date.now()), "m1"))
      } else if (shell.meantStep === 4) {
        shell.seen.asked = shell.fakeRequests("GET types").length
        a.apply(Model.setGroup(a.data_, "m1", "", Date.now()))
      } else if (shell.meantStep === 8) {
        // One tried before is looked for first; meanwhile it changes place.
        shell.seen.left = creates().length
        var d = Model.forJira(Model.addTask(a.data_, "Old name", "jira-1", "m2", Date.now()), "m2")
        var c = Model.find(d.tasks, "m2").create
        c.attempts = 1
        c.triedAt = new Date(Date.now() - 61000).toISOString()
        a.apply(d)
      } else if (shell.meantStep === 9) {
        shell.seen.looked = shell.fakeRequests("POST made").length
        a.apply(Model.editTask(Model.forJira(Model.setGroup(a.data_, "m2", "jira-11", Date.now()), "m2"), "m2", "New name"))
      } else if (shell.meantStep === 15) {
        shell.seen.moved = creates()
        // An epic called off before it was sent.
        a.jira.creator.metas = ({})
        a.jira.creator.createEpic({ name: "Never", project: "PRJ", assignee: "acc-1", values: {} }, function() { shell.seen.epic = true })
      } else if (shell.meantStep === 16) {
        a.jira.creator.cancelEpic()
      } else if (shell.meantStep === 20) {
        stop()
        var moved = shell.seen.moved
        var good = shell.seen.asked === 1 && shell.seen.left === 0 && shell.seen.looked === 1 && moved.length === 1
          && moved[0].indexOf('"parent":{"key":"PRJ-11"}') > 0 && moved[0].indexOf("New name") > 0
          && creates().length === 1 && !shell.seen.epic && !a.jira.creator.creating && !a.jira.busy
        shell.finish(good, ["asked=" + shell.seen.asked + " after leaving=" + shell.seen.left + " looked=" + shell.seen.looked
          + " after moving=" + moved.length + " " + (moved[0] || "").slice(-230) + " after calling off=" + creates().length + " busy=" + a.jira.busy])
      }
    }
  }

  // ---- jira-edit
  property int editStep: 0
  Timer {
    interval: 1200
    repeat: true
    running: shell.scenario === "jira-edit" && a.ready
    onTriggered: {
      shell.editStep++
      var e = a.jira.editor, s = shell.seen
      function title() { return Model.find(a.data_.tasks, "jira-11").title }
      if (shell.editStep === 1) {
        a.applySettings(shell.jiraSettings)
      } else if (shell.editStep === 2) {
        e.retitle("jira-11", "Top  bar")
        s.before = title()
      } else if (shell.editStep === 3) {
        s.after = title()
        e.retitle("jira-11", "Bad")
      } else if (shell.editStep === 4) {
        s.refused = e.titles["jira-11"] ? e.titles["jira-11"].problem + " " + e.titles["jira-11"].detail : ""
        a.jira.syncNow()     // the search still has the old title
        e.open("jira-1")
      } else if (shell.editStep === 6) {
        s.late = title()
        s.form = e.editing && e.editing.form ? JSON.stringify(e.editing.form.values) : ""
        e.save({ name: "Website", assignee: "acc-1", values: { customfield_1: "11" } })
      } else if (shell.editStep === 7) {
        s.closed = e.editing === null
        e.askDelete("jira-1")
      } else if (shell.editStep === 8) {
        e.confirmDelete()
      } else if (shell.editStep === 10) {
        stop()
        var puts = shell.fakeRequests("PUT edit"), deletes = shell.fakeRequests("DELETE delete")
        var good = s.before === "Header" && s.after === "Top bar" && s.late === "Top bar" && s.refused === "rejected Not that one."
          && s.form === '{"customfield_1":"10"}' && s.closed && puts.length === 3
          && puts[0].indexOf('/issue/11 {"fields":{"summary":"Top bar"}}') > 0 && puts[2].indexOf('/issue/1 {"fields":{"customfield_1":{"id":"11"}}}') > 0
          && deletes.length === 1 && deletes[0].indexOf("/issue/1?deleteSubtasks=false") > 0
          && Model.find(a.data_.groups, "jira-1") === null && e.removal === null && !a.jira.busy
        shell.finish(good, [JSON.stringify(s), "puts=" + puts.map(function(p) { return p.replace(/^.*issue/, "") }).join(" | "), "deletes=" + deletes.map(function(p) { return p.replace(/^.*issue/, "") }) + " removal=" + JSON.stringify(e.removal) + " busy=" + a.jira.busy])
      }
    }
  }

  // ---- jira-retype
  property int retypeStep: 0
  Timer {
    interval: 1200
    repeat: true
    running: shell.scenario === "jira-retype" && a.ready
    onTriggered: {
      shell.retypeStep++
      var e = a.jira.editor, s = shell.seen
      function type() { return (Model.typeOf(Model.find(a.data_.tasks, "jira-11")) || { name: "" }).name }
      function bug() { return e.save({ name: "Header", assignee: "", values: { customfield_3: "acme" }, type: "10004" }, a.jira.creator.metas["PRJ/task/10004"]) }
      if (shell.retypeStep === 1) {
        a.applySettings(shell.jiraSettings)
      } else if (shell.retypeStep === 2) {
        e.open("jira-11")
        a.jira.creator.needTaskMeta("PRJ", "task", "10004")
        a.jira.creator.needTaskMeta("PRJ", "task", "10005")
      } else if (shell.retypeStep === 4) {
        e.save({ name: "Header", assignee: "", values: {}, type: "10005" }, a.jira.creator.metas["PRJ/task/10005"])
      } else if (shell.retypeStep === 5) {
        s.feature = type() + (e.editing === null)
        e.open("jira-11")
      } else if (shell.retypeStep === 6) {
        bug()
      } else if (shell.retypeStep === 7) {
        s.denied = e.editing.problem + shell.fakeRequests("PUT edit").length
        bug()
      } else if (shell.retypeStep === 8) {
        s.refused = e.editing.problem + " " + e.editing.detail + " " + type()
        bug()
      } else if (shell.retypeStep === 11) {
        stop()
        s.bug = type() + (e.editing === null)
        var puts = shell.fakeRequests("PUT edit"), moves = shell.fakeRequests("POST retype")
        var good = s.feature === "Featuretrue" && s.denied === "move1" && s.refused === "notMoved Not now. Feature" && s.bug === "Bugtrue"
          && puts.length === 3 && puts[0].indexOf('/issue/11 {"fields":{"issuetype":{"id":"10005"}}}') > 0 && puts[1].indexOf('{"fields":{"customfield_3":["acme"]}}') > 0
          && moves.length === 2 && moves[1].indexOf('"PRJ,10004,1":{"issueIdsOrKeys":["11"]') > 0 && moves[1].indexOf('"inferFieldDefaults":true') > 0 && !a.jira.busy
        shell.finish(good, [JSON.stringify(s) + " puts=" + puts.length + " moves=" + moves.length + " busy=" + a.jira.busy])
      }
    }
  }

  // ---- jira-phone: the helper is a stand-in that writes down what it's told.
  FileView { id: phoneLog; path: Quickshell.env("TG_PHONE"); blockAllReads: true; printErrors: false }
  Process { id: keyMode; stdout: StdioCollector { id: keyModeText } }
  Timer {
    interval: 200
    repeat: true
    running: shell.scenario === "jira-phone" && a.ready
    property string stage: "start"
    property var seen: ({})
    property double from: Date.now() - 600000
    property int ticks: 0
    function told() {
      phoneLog.reload()
      return phoneLog.text().split("\n").filter(function(l) { return l }).map(function(l) { return JSON.parse(l) })
    }
    function list() {
      var all = told()
      all = all.filter(function(m) { return m.name === "state" })
      return all.length > 0 ? all[all.length - 1].state : null
    }
    function press(c) { a.phone.heard(JSON.stringify({ command: c })) }
    onTriggered: {
      var p = a.phone, now = list()
      if (++ticks > 200) {
        stop()
        return shell.finish(false, ["stuck at " + stage, JSON.stringify(seen), JSON.stringify(now)])
      }
      if (stage === "start") {
        a.applySettings(shell.jiraSettings)
        stage = "synced"
      } else if (stage === "synced") {
        if (a.jira.state !== "ok" || a.jira.busy) return
        seen.quiet = told().length
        stage = "linking"
        p.link(function(ok) {
          seen.key = ok && p.key.length
          keyMode.command = ["stat", "-c", "%a", p.keyPath]
          keyMode.running = true
          a.applySettings(Object.assign({ phone: "On" }, shell.jiraSettings))
          stage = "linked"
        })
      } else if (stage === "linked") {
        if (!now || !now.types || !now.types["PRJ/task"] || keyMode.running) return
        seen.mode = keyModeText.text.trim()
        seen.seed = told()[0].seed === p.key
        seen.shown = now.tasks.map(function(t) { return t.key + " " + t.title }).join()
        // The end of the session gets here first, and twice.
        var end = { id: "command-2", after: "command-1", "do": "stop", task: "jira-11", at: from + 300000, comment: "On the train" }
        press(end)
        press(end)
        stage = "end first"
      } else if (stage === "end first") {
        press({ id: "command-1", "do": "start", task: "jira-11", at: from })
        stage = "session"
      } else if (stage === "session") {
        if (!now.choose || a.jira.busy) return
        seen.posts = shell.fakeRequests("POST post").length
        seen.confirmed = now.seen.map(function(s) { return s.join(":") }).join()
        seen.spent = now.tasks[0].ms
        seen.offered = now.choose.options.length
        press({ id: "command-3", "do": "status", task: "jira-11", at: Date.now(), option: now.choose.options[1].id })
        stage = "status"
      } else if (stage === "status") {
        if (now.choose || a.jira.busy || Model.find(a.data_.tasks, "jira-11").status !== "in_progress") return
        seen.step = Model.find(a.data_.tasks, "jira-11").jira.step
        a.applySettings(Object.assign({}, a.settings, { phoneTitles: "Off" }))
        stage = "codes"
      } else if (stage === "codes") {
        if (now.tasks[0].title !== "") return
        seen.codes = JSON.stringify(now).indexOf("Header") < 0
        p.unlink()
        stage = "unlinking"
      } else if (stage === "unlinking") {
        if (p.key !== "") return
        seen.last = JSON.stringify(now.unlinked) + (now.tasks === undefined)
        stage = "unlinked"
        ticks = 190
      } else if (ticks > 196) {
        stop()
        var want = { quiet: 0, key: 43, mode: "600", seed: true, shown: "PRJ-11 Header", posts: 1, confirmed: "command-1:ok,command-2:ok", spent: 300000, offered: 3, step: "In revisione", codes: true, last: "truetrue" }
        shell.finish(JSON.stringify(seen) === JSON.stringify(want), [JSON.stringify(seen)])
      }
    }
  }

  // ---- jira-desk: said is the phone's last message, sent again until answered.
  Timer {
    interval: 150
    repeat: true
    running: shell.scenario === "jira-desk" && a.ready
    property string stage: "start"
    property var said: null
    property string pass: ""
    property var seen: ({})
    property int ticks: 0
    function count(kind) { return shell.fakeRequests(kind).length }
    function body(kind) { return shell.fakeRequests(kind).pop().replace(/^[^{]*/, "") }
    function answers() {
      phoneLog.reload()
      return phoneLog.text().split("\n").filter(function(l) { return l.indexOf("{\"say\"") === 0 }).map(function(l) { return JSON.parse(l).say.answer })
    }
    function say(more) {
      said = Object.assign({}, said, { act: "", step: said.step + 1, pass: pass }, more)
      press()
    }
    function open(q, more) {
      said = Object.assign({ "do": "talk", q: q, step: 1 }, more)
      press()
    }
    function press() { a.phone.heard(JSON.stringify({ talk: said })) }
    onTriggered: {
      if (++ticks > 260) {
        stop()
        return shell.finish(false, ["stuck at " + stage, JSON.stringify(seen), JSON.stringify(answers().pop())])
      }
      if (stage === "start") {
        a.applySettings(shell.jiraSettings)
        a.phone.link(function() { a.applySettings(Object.assign({ phone: "On" }, shell.jiraSettings)) })
        stage = "linked"
        return
      }
      if (stage === "linked") {
        if (a.jira.state !== "ok" || a.jira.busy || !a.phone.connected) return
        open("question-0", { step: 4, what: "delete", id: "jira-11", act: "delete", about: 1 })
        stage = "lost"
        return
      }
      var all = answers(), got = all[all.length - 1]
      if (!got || got.q !== said.q || got.step !== said.step || got.busy || a.jira.busy) return
      if (got.pass) pass = got.pass
      if (stage === "lost") {
        seen.lost = got.lost === true
        open("question-1", { what: "new", place: "" })
        stage = "loose"
      } else if (stage === "loose") {
        if (!got.ready) return
        seen.loose = got.project + " " + got.kind + " " + got.projects.length
        a.phone.heard(JSON.stringify({ command: { id: "command-1", "do": "add", at: Date.now(), title: "Renew", place: "", project: got.project, type: got.types[0], fill: {} } }))
        stage = "made"
      } else if (stage === "made") {
        if (!(Model.find(a.data_.tasks, "command-1") || {}).jira) return
        seen.made = body("POST create").indexOf("parent") < 0
        open("question-2", { what: "edit", id: "jira-1" })
        stage = "form"
      } else if (stage === "form") {
        if (!got.fields) return
        seen.form = got.name + " " + got.values.customfield_1
        // An old message sent again by a relay has another pass.
        a.phone.heard(JSON.stringify({ talk: Object.assign({}, said, { step: 2, pass: "old", act: "save", name: "Hacked" }) }))
        say({ act: "save", name: "Site", values: { customfield_1: "11", customfield_77: "x" } })
        press()
        stage = "saved"
      } else if (stage === "saved") {
        if (!got.done) return
        press()
        seen.edit = count("PUT edit") + body("PUT edit") + Model.find(a.data_.groups, "jira-1").name
        open("question-3", { what: "delete", id: "jira-11" })
        stage = "asked"
      } else if (stage === "asked") {
        if (!got.about) return
        seen.about = got.about.number + ":" + got.about.many
        say({ act: "delete", about: 1 })
        stage = "news"
      } else if (stage === "news") {
        if (!got.news) return
        seen.news = got.about.number + ":" + got.about.many + ":" + count("DELETE delete")
        press()
        say({ act: "delete", about: 1 })
        stage = "old yes"
      } else if (stage === "old yes") {
        seen.old = count("DELETE delete")
        say({ act: "delete", about: 2 })
        stage = "gone"
      } else if (stage === "gone") {
        if (!got.done) return
        seen.gone = count("DELETE delete") + ":" + (Model.find(a.data_.tasks, "jira-11") === null)
        open("question-4", { what: "epic" })
        stage = "epic"
      } else if (stage === "epic") {
        if (!got.ready) return
        say({ act: "make", name: "Shop", values: {} })
        stage = "epic wrong"
      } else if (stage === "epic wrong") {
        seen.wrong = got.wrong.join()
        say({ act: "make", name: "Shop", values: { customfield_1: "10" } })
        stage = "epic made"
      } else if (stage === "epic made") {
        if (!got.done) return
        press()
        seen.epic = count("POST create") + ":" + (Model.find(a.data_.groups, "jira-82") || {}).name
        a.applySettings(Object.assign({}, a.settings, { phoneTitles: "Off" }))
        open("question-5", { what: "edit", id: "jira-1" })
        stage = "codes"
      } else if (stage === "codes") {
        if (!got.fields) return
        seen.codes = got.hidden === true && JSON.stringify(got).indexOf("Site") < 0
        stop()
        var want = { lost: true, loose: "PRJ task 1", made: true, form: "Website 10", edit: "1" + JSON.stringify({ fields: { summary: "Site", customfield_1: { id: "11" } } }) + "Site",
          about: "1:1", news: "2:2:0", old: 0, gone: "1:true", wrong: "customfield_1", epic: "2:Shop", codes: true }
        shell.finish(JSON.stringify(seen) === JSON.stringify(want), [JSON.stringify(seen)])
      }
    }
  }

  // ---- jira-cancel: each case acts the moment a request of its kind goes out,
  // while its answer is on the way. Then: how many edits and moves were sent.
  Timer {
    id: cancelling
    interval: 40
    repeat: true
    running: shell.scenario === "jira-cancel" && a.ready
    property int at: -1
    property string stage: "start"
    property var before: null
    property var seen: []
    readonly property var cases: [
      ["asked if it may", "GET may", function(e) { e.close() }],
      ["edit sent", "PUT edit", function(e) { e.close() }],
      ["issue read", "GET type", function(e) { e.close() }],
      ["opened again", "GET type", function(e) { e.close(); e.open("jira-11") }],
      ["left alone", "GET type", function(e) {}],
      ["task gone", "GET type", function(e) { a.apply(Edit.deleted(a.data_, "jira-11", Date.now(), false)) }]
    ]
    function count(kind) { return shell.fakeRequests(kind).length }
    onTriggered: {
      var e = a.jira.editor, bug = a.jira.creator.metas["PRJ/task/10004"]
      if (stage === "start") {
        a.applySettings(shell.jiraSettings)
        stage = "ready"
      } else if (stage === "ready") {
        if (!a.jira.account || a.jira.busy || !Model.find(a.data_.tasks, "jira-11")) return
        if (!bug) return a.jira.creator.needTaskMeta("PRJ", "task", "10004")
        at++
        e.open("jira-11")
        stage = "open"
      } else if (stage === "open") {
        if (!e.editing.form || a.jira.busy) return
        before = [count(cases[at][1]), count("PUT edit"), count("POST retype")]
        e.save({ name: "Header", assignee: "", values: { customfield_3: "acme" }, type: "10004" }, bug)
        stage = "saving"
      } else if (stage === "saving") {
        if (count(cases[at][1]) === before[0]) return
        cases[at][2](e)
        stage = "sent"
      } else if (stage === "sent") {
        if (a.jira.busy) return
        seen.push(cases[at][0] + " " + (count("PUT edit") - before[1]) + "," + (count("POST retype") - before[2]))
        e.close()
        if (at < cases.length - 1) return stage = "ready"
        // A status, for a task that goes while Jira is asked which it offers.
        before = [count("GET transitions"), count("POST move")]
        a.jira.changeStatus("jira-12", { status: "done" })
        stage = "status"
      } else if (stage === "status") {
        if (count("GET transitions") === before[0]) return
        a.apply(Edit.deleted(a.data_, "jira-12", Date.now(), false))
        stage = "status sent"
      } else if (stage === "status sent") {
        if (a.jira.busy) return
        seen.push("status " + (count("POST move") - before[1]))
        stop()
        shell.finish(JSON.stringify(seen) === JSON.stringify(["asked if it may 0,0", "edit sent 1,0", "issue read 1,0", "opened again 1,0", "left alone 1,1", "task gone 1,0", "status 0"]), seen)
      }
    }
  }

  // ---- jira-delete
  property int deleteStep: 0
  Timer {
    interval: 1200
    repeat: true
    running: shell.scenario === "jira-delete" && a.ready
    onTriggered: {
      shell.deleteStep++
      var e = a.jira.editor, s = shell.seen
      function deletes() { return shell.fakeRequests("DELETE delete") }
      if (shell.deleteStep === 1) {
        a.applySettings(shell.jiraSettings)
      } else if (shell.deleteStep === 2) {
        a.jira.pauseUntil = 0
        e.askDelete("jira-11")
      } else if (shell.deleteStep === 3) {
        s.denied = e.removal.problem
        e.confirmDelete()    // nothing to say yes to
        e.askDelete("jira-11")
      } else if (shell.deleteStep === 4) {
        s.asked = JSON.stringify(e.removal.about ? e.removal.about.subtasks : null) + e.removal.busy
        e.confirmDelete()
      } else if (shell.deleteStep === 5) {
        s.news = JSON.stringify(e.removal.about.subtasks) + e.removal.news + deletes().length
        // Seconds not sent yet, which go with it.
        a.apply(Model.toggleTimer(Model.toggleTimer(a.data_, "jira-11", shell.sessionStart), "jira-11", shell.sessionStart + 30000))
        e.confirmDelete()
      } else if (shell.deleteStep === 6) {
        s.unsure = e.removal.problem + deletes().length + (Model.find(a.data_.tasks, "jira-11") !== null)
        e.confirmDelete()
      } else if (shell.deleteStep === 7) {
        s.gone = Model.find(a.data_.tasks, "jira-11") === null && e.removal === null
        a.jira.pauseUntil = 0
        a.jira.syncNow()     // the search still finds it
      } else if (shell.deleteStep === 9) {
        stop()
        var all = deletes()
        var good = s.denied === "denied" && s.asked === '["PRJ-30"]false' && s.news === '["PRJ-30","PRJ-31"]true0' && s.unsure === "unsure1true"
          && s.gone && all.length === 1 && all[0].indexOf("/issue/11?deleteSubtasks=true") > 0
          && Model.find(a.data_.tasks, "jira-11") === null && (a.data_.jiraDrafts || []).length === 0 && !a.jira.busy
        shell.finish(good, [JSON.stringify(s) + " deletes=" + all.length + " drafts=" + (a.data_.jiraDrafts || []).length + " busy=" + a.jira.busy])
      }
    }
  }

  // ---- jira-start
  Component.onCompleted: if (scenario === "jira-start") a.applySettings(jiraSettings)
  Timer {
    interval: 9000
    running: shell.scenario === "jira-start"
    onTriggered: shell.finish(a.jira.state === "ok" && a.data_.groups.length === 1,
      ["after 9 s: " + a.jira.state + ", groups=" + a.data_.groups.length])
  }

  // ---- jira-switch
  property int switchStep: 0
  Timer {
    interval: 1500
    repeat: true
    running: shell.scenario === "jira-switch" && a.ready
    onTriggered: {
      shell.switchStep++
      if (shell.switchStep === 1) {
        a.applySettings(shell.jiraSettings)
        a.jira.syncNow()
      } else if (shell.switchStep === 2) {
        a.apply(Model.addTask(a.data_, "by hand", "jira-1", "mine", Date.now()))
        var d = Model.toggleTimer(a.data_, "jira-11", shell.sessionStart)
        a.apply(Model.toggleTimer(d, "jira-11", shell.sessionStart + 300000))
        // A round begun for the old site, with the settings changed halfway.
        a.jira.syncNow()
        a.applySettings({ jira: "On", jiraSite: "other.atlassian.net", jiraEmail: "me@other.example" })
      } else if (shell.switchStep === 5) {
        stop()
        var file = Model.parse(shell.fileText())
        var posts = shell.fakeRequests("POST post")
        var mixed = shell.fakeRequests("").filter(function(l) {
          return l !== "" && (l.indexOf("me@other.example") >= 0) !== (l.indexOf("https://other.atlassian.net/") >= 0)
        })
        var mine = Model.find(file.tasks, "mine")
        var good = posts.length === 0 && mixed.length === 0 && file.pendingWorklogs.length === 1
          && file.pendingWorklogs[0].site === "acme.atlassian.net" && file.jiraAccount.site === "other.atlassian.net"
          && !!mine && mine.groupId === "" && a.jira.state === "ok"
        shell.finish(good, ["posts=" + posts.length + " mixed requests=" + mixed.length + " kept for=" + (file.pendingWorklogs[0] || {}).site
          + " now on=" + file.jiraAccount.site + " own task kept=" + !!mine + " state=" + a.jira.state])
      }
    }
  }

  // ---- alert
  FileView { id: toldFile; path: Quickshell.env("TG_TOLD"); blockLoading: true; preload: false; printErrors: false }
  Timer {
    property int step: 0
    interval: 1000
    repeat: true
    running: shell.scenario === "alert" && a.ready
    onTriggered: {
      var hour = 3600000, t0 = Date.now()
      if (step++ === 0) {
        a.timerAlert.texts = Quickshell.env("TG_I18N")
        a.apply(Model.toggleTimer(Model.addTask(a.data_, "--exec <b>Pay</b> & go", "", "x1", t0), "x1", t0))
        a.timerAlert.check(t0 + hour)          // too soon
        a.timerAlert.check(t0 + 2.1 * hour)    // told
        a.timerAlert.check(t0 + 3 * hour)      // told already
        a.timerAlert.check(t0 + 6.1 * hour)    // told, once
        a.applySettings({ timerAlert: "Off" })
        a.timerAlert.check(t0 + 20 * hour)     // not wanted
        return
      }
      if (step < 3) return
      toldFile.reload()
      var lines = toldFile.text().trim().split("\n").sort()
      var title = "|--exec &lt;b&gt;Pay&lt;/b&gt; &amp; go|"
      shell.finish(lines.length === 2 && lines.every(function(l) { return l.indexOf(title) > 0 })
        && / 2 /.test(lines[0]) && / 6 /.test(lines[1]), lines)
    }
  }

  // ---- update
  Timer {
    property int step: 0
    property var seen: []
    interval: 1000
    repeat: true
    running: shell.scenario === "update" && a.ready
    onTriggered: {
      var u = a.updates
      switch (step++) {
      case 0:
        u.texts = Quickshell.env("TG_I18N")
        u.installScript = Quickshell.env("TG_INSTALL")
        a.applySettings({ updates: "Off" })
        u.look()                              // not wanted
        a.applySettings({})
        u.look()
        break
      case 1:
        seen.push(u.offer === "1.7.0")
        u.look()                              // too soon
        a.applySettings({ updates: "Off" })
        seen.push(u.offer === "")
        a.applySettings({})
        a.dirty = true
        u.install()
        break
      case 2:
        seen.push(u.stage === "updating")
        a.dirty = false
        break
      case 3:
        seen.push(u.stage === "failed")
        u.install()
        break
      case 4:
        seen.push(u.stage === "updating")
        shell.finish(seen.every(function(ok) { return ok }), [JSON.stringify(seen)])
      }
    }
  }

  // ---- large: run.sh leaves a file past Model.MAX_BYTES.
  Timer {
    interval: 2000
    running: shell.scenario === "large"
    onTriggered: {
      var before = shell.fileText()
      var refused = !a.apply(Model.addTask(a.data_, "x", "", "x1", Date.now()))
      var good = a.problem === "large" && a.readOnly && refused && a.data_.tasks.length === 0
      later.before = before
      later.good = good
      later.start()
    }
  }
  Timer {
    id: later
    property string before: ""
    property bool good: false
    interval: 1500
    onTriggered: {
      var untouched = shell.fileText() === before
      shell.finish(good && untouched, ["problem=" + a.problem + " tasks shown=" + a.data_.tasks.length + " file untouched=" + untouched])
    }
  }
}

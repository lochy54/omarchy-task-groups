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
import QtQuick
import Quickshell
import Quickshell.Io
import "Model.js" as Model

ShellRoot {
  id: shell
  readonly property string scenario: Quickshell.env("TG_SCENARIO")
  readonly property var stores: [a, b, c]
  property int n: 0
  readonly property int edits: 120

  Store {
    id: a
    // The service is the Store the shell hands a manifest to.
    manifest: shell.scenario.indexOf("jira") === 0 ? ({ id: "lochy.task-groups" }) : null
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

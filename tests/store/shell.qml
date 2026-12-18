// Three Stores on one file, as three bars without the shared service would
// be, saving over each other. Run in a graphical session:
//   tests/store/run.sh
// It prints PASS or FAIL and exits.
import QtQuick
import Quickshell
import "Model.js" as Model

ShellRoot {
  id: shell
  property int n: 0
  readonly property int edits: 120
  readonly property var stores: [a, b, c]
  Store { id: a }
  Store { id: b }
  Store { id: c }

  // Each tick, one Store adds a task; some ticks also add a note, start a
  // timer, or delete an older task.
  Timer {
    interval: 5
    repeat: true
    running: a.ready && b.ready && c.ready
    onTriggered: {
      var s = shell.stores[shell.n % 3]
      var i = shell.n
      s.apply(Model.addTask(s.data_, "task " + i, "", "t" + i, Date.now()))
      if (i % 4 === 0) s.apply(Model.addNote(s.data_, "note " + i, "n" + i, Date.now()))
      if (i % 7 === 3) s.apply(Model.toggleTimer(s.data_, "t" + (i - 1), Date.now()))
      if (i % 10 === 9) s.apply(Model.removeTask(s.data_, "t" + (i - 9)))
      if (++shell.n === shell.edits) { stop(); settle.start() }
    }
  }

  Timer {
    id: settle
    interval: 4000
    onTriggered: {
      var want = []
      for (var i = 0; i < shell.edits; i++) if (i % 10 !== 0) want.push("t" + i)
      var ok = true
      shell.stores.forEach(function(s, k) {
        var ids = s.data_.tasks.map(function(t) { return t.id }).sort()
        var running = s.data_.tasks.filter(function(t) { return t.timer.isRunning }).length
        var good = !s.dirty && !s.broken && JSON.stringify(ids) === JSON.stringify(want.slice().sort())
          && s.data_.notes.length === shell.edits / 4 && running <= 1
          && Model.same(s.data_, Model.parse(s.lastText))
        console.log("store " + k + ": " + ids.length + " tasks, " + s.data_.notes.length + " notes, " + running + " timer running" + (good ? "" : "  <- wrong"))
        ok = ok && good
      })
      console.log(ok ? "PASS" : "FAIL")
      Qt.exit(ok ? 0 : 1)
    }
  }
}

import QtQuick
import Quickshell
import Quickshell.Io
import "Model.js" as Model

// The task file, and the only code that writes it.
//
// The plugin's service holds one Store that every monitor's bar shares. A bar
// that can't reach the service (a replacement bar) makes a Store of its own.
// Either way every save is a read-modify-write under an exclusive lock: read
// the file as it is now, fold this Store's unsaved edits into it, write the
// result, release. No writer can replace a version of the file it hasn't read,
// so one Store's save never discards another's.
Item {
  id: root
  visible: false

  property var data_: Model.empty()  // the file plus this Store's unsaved edits
  property var base_: Model.empty()  // the file as last read
  property bool ready: false
  property bool broken: false
  property bool dirty: false         // data_ holds edits the file doesn't
  property string lastText: ""

  readonly property bool timerRunning: Model.runningTask(data_) !== null
  readonly property string dir: (Quickshell.env("XDG_DATA_HOME") || Quickshell.env("HOME") + "/.local/share") + "/omarchy-task-groups"
  readonly property string path: dir + "/tasks.json"
  readonly property string lockPath: dir + "/tasks.lock"

  function serialize(data) { return JSON.stringify(data, null, 2) + "\n" }

  function apply(next) {
    if (!ready || broken || next === data_) return
    data_ = next
    dirty = true
    save()
  }

  function save() {
    if (dirty && ready && !broken && !locker.running) locker.running = true
  }

  // Takes in the file's current text. Unsaved edits are rebased onto it, so
  // what's shown is always the file plus this Store's own changes.
  function absorb(text) {
    var parsed = Model.parse(text)
    broken = parsed === null
    if (!parsed) return false
    lastText = text
    var shown = dirty ? Model.merge(base_, data_, parsed) : parsed
    base_ = parsed
    // Unchanged data keeps its identity, which the undo bar depends on.
    if (!Model.same(shown, data_)) data_ = shown
    return true
  }

  function refresh() {
    disk.reload()
    var text = disk.text()
    if (ready && text === lastText) return
    absorb(text)
    ready = true
    save()
  }

  // Runs while this Store holds the lock.
  function commit() {
    disk.reload()
    var text = disk.text()
    if (absorb(text) && dirty) {
      var out = serialize(data_)
      if (out !== text) {
        lastText = out
        disk.setText(out)
      }
      base_ = Model.parse(out)
      dirty = false
    }
    locker.write("\n")
  }

  // Only an existing file can be watched, so a first run creates it. noclobber
  // keeps two Stores starting together from overwriting anything.
  Process {
    running: true
    command: ["sh", "-c", "umask 077; mkdir -p \"$1\"; set -C; [ -e \"$1/tasks.json\" ] || echo '{}' > \"$1/tasks.json\"", "sh", root.dir]
    onExited: {
      disk.path = root.path
      root.refresh()
    }
  }

  // Holds the lock from its first line of output until it reads a line from
  // us. flock waits up to 10 seconds; if it gives up, the save is retried.
  Process {
    id: locker
    command: ["flock", "-w", "10", root.lockPath, "sh", "-c", "echo locked; read _"]
    stdinEnabled: true
    stdout: SplitParser { onRead: root.commit() }
    onExited: function(exitCode) {
      if (!root.dirty) return
      if (exitCode === 0) root.save()
      else retry.start()
    }
  }

  Timer {
    id: retry
    interval: 1000
    onTriggered: root.save()
  }

  // Every read and write is synchronous, so a read never sees a file older
  // than one this Store has just written, and commit() runs start to finish
  // while the lock is held.
  FileView {
    id: disk
    blockAllReads: true
    blockWrites: true
    atomicWrites: true
    watchChanges: true
    printErrors: false
    onFileChanged: root.refresh()
  }
}

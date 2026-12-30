import QtQuick
import Quickshell
import Quickshell.Io
import "Model.js" as Model

// The task file, and the only code that writes it.
//
// The plugin's service holds one Store that every monitor's bar shares. A bar
// that can't reach the service (a replacement bar) makes a Store of its own.
//
// Every sync holds an exclusive lock from start to finish: a helper process
// takes the lock and sends the file over (never more than Model.MAX_BYTES + 1
// bytes of it, so a file past the limit is seen as such and nothing more),
// the Store folds its unsaved edits into what it got, writes the result, and
// releases the lock once the write has succeeded or failed. So no writer
// replaces a version of the file it hasn't read, the shell's thread never
// blocks on the disk, and a failed write keeps the edits for the next try.
Item {
  id: root
  visible: false

  property var data_: Model.empty()  // the file plus this Store's unsaved edits
  property var base_: Model.empty()  // the file as last read
  property bool ready: false
  property bool dirty: false         // data_ holds edits the file doesn't
  property bool full: false          // the last edit was refused: past the limits
  // "" | "unreadable" | "large": the file is left alone, and edits are refused
  // | "save": the last write failed; edits are kept and retried
  property string problem: ""
  property string lastText: ""

  property bool wanted: false        // a sync is due
  property bool answered: false      // the locker's reply for this sync came
  property var writing: null         // data_ as it was when the write began
  property string written: ""

  // Set by the shell on the plugin's service only; the service alone talks
  // to Jira.
  property var manifest: null
  readonly property bool isService: manifest !== null
  property var settings: ({})
  readonly property var jira: jiraLoader.item
  readonly property var timerAlert: alertLoader.item
  readonly property var updates: updatesLoader.item
  readonly property var phone: phoneLoader.item

  function applySettings(next) { settings = next || {} }

  readonly property bool readOnly: problem === "unreadable" || problem === "large"
  readonly property bool broken: readOnly
  readonly property bool timerRunning: Model.runningTask(data_) !== null
  readonly property string dir: (Quickshell.env("XDG_DATA_HOME") || Quickshell.env("HOME") + "/.local/share") + "/omarchy-task-groups"
  readonly property string path: dir + "/tasks.json"
  readonly property string lockPath: dir + "/tasks.lock"

  function apply(next) {
    if (!ready || readOnly || next === data_) return false
    if (!Model.writable(next)) {
      full = true
      return false
    }
    full = false
    data_ = next
    dirty = true
    sync()
    return true
  }

  // Asks for a sync; one waiting out a retry happens when the wait is over.
  function sync() {
    wanted = true
    if (!retry.running) start()
  }

  function start() {
    if (disk.path === "" || locker.running) return
    answered = false
    locker.running = true
  }

  // Takes in the file's text: unsaved edits are rebased onto it, so what's
  // shown is always the file plus this Store's own changes.
  function absorb(text) {
    var parsed = Model.parse(text)
    if (!parsed) return "unreadable"
    if (!Model.fits(parsed)) return "large"
    lastText = text
    var shown = dirty ? Model.merge(base_, data_, parsed) : parsed
    // Edits that fit on their own can pass the limits once merged with
    // another Store's. Those are dropped, and the panel says so, rather than
    // written into a file the next read would refuse.
    if (dirty && !Model.writable(shown)) {
      shown = parsed
      dirty = false
      full = true
    }
    base_ = parsed
    // Unchanged data keeps its identity, which the undo bar depends on.
    if (!Model.same(shown, data_)) data_ = shown
    return ""
  }

  // Called with the lock held. reply is "ok", a newline and the file's first
  // MAX_BYTES + 1 bytes, or empty if the file can't be read.
  function received(reply) {
    // One reply per lock. A file holding the separator byte arrives in
    // pieces; the first is then not valid JSON, and the rest is ignored.
    if (!locker.running || answered) return
    answered = true
    wanted = false
    var newline = reply.indexOf("\n")
    var status = newline < 0 ? reply : reply.slice(0, newline)
    var text = newline < 0 ? "" : reply.slice(newline + 1)
    // The helper sends at most one byte past the limit, so more than the
    // limit here means the file is past it.
    var found = status !== "ok" ? "unreadable"
      : Model.byteLength(text) > Model.MAX_BYTES ? "large"
      : text === lastText && ready ? "" : absorb(text)
    ready = true
    if (found !== "" || problem !== "save") problem = found
    if (readOnly || !dirty) return release()

    var out = Model.serialize(data_)
    // absorb() already kept the merge within the limits; this makes sure
    // nothing past them is ever written.
    if (!Model.writable(data_)) {
      data_ = base_
      dirty = false
      full = true
      return release()
    }
    if (out === text) {
      dirty = false
      return release()
    }
    writing = data_
    written = out
    // A FileView that failed a write ignores the same text set again, so
    // each write gets its own.
    var writer = writerComponent.createObject(root, { path: root.path })
    if (!writer) return wrote(false)
    writer.saved.connect(function() { writer.destroy(); root.wrote(true) })
    writer.saveFailed.connect(function() { writer.destroy(); root.wrote(false) })
    writer.setText(out)
  }

  function wrote(ok) {
    if (ok) {
      lastText = written
      base_ = Model.parse(written)
      if (data_ === writing) dirty = false
      if (problem === "save") problem = ""
    } else {
      problem = "save"
      retry.start()
    }
    release()
  }

  function release() {
    locker.write("\n")
  }

  // Only an existing file can be watched, so a first run creates it. noclobber
  // keeps two Stores starting together from overwriting anything.
  Process {
    running: true
    command: ["sh", "-c", "umask 077; mkdir -p \"$1\"; set -C; [ -e \"$1/tasks.json\" ] || echo '{}' > \"$1/tasks.json\"", "sh", root.dir]
    onExited: {
      disk.path = root.path
      root.sync()
    }
  }

  // Holds the lock from when it sends the file until it reads a line back.
  // flock waits up to 10 seconds; if it gives up, the sync is retried. With -o
  // only flock itself holds the lock, so it goes the moment flock does. Only a
  // regular file is read: a FIFO or a device there could block head forever.
  Process {
    id: locker
    command: ["flock", "-o", "-w", "10", root.lockPath, "sh", "-c",
      "if [ -f \"$1\" ] && [ -r \"$1\" ]; then printf 'ok\\n'; head -c \"$2\" \"$1\"; fi; printf '\\036'\n" +
      "read -r _",
      "sh", root.path, String(Model.MAX_BYTES + 1)]
    stdinEnabled: true
    stdout: SplitParser {
      splitMarker: "\u001e"
      onRead: function(reply) { root.received(reply) }
    }
    onExited: function(exitCode) {
      root.writing = null
      if (exitCode !== 0) retry.start()
      else if (root.wanted || (root.dirty && !root.readOnly)) root.sync()
    }
  }

  // After a failed write or a lock that never came, wait before trying again.
  Timer {
    id: retry
    interval: 5000
    onTriggered: root.start()
  }

  Loader {
    id: jiraLoader
    active: root.isService
    sourceComponent: Component { Jira { store: root; settings: root.settings } }
  }

  Loader {
    id: alertLoader
    active: root.isService
    sourceComponent: Component { TimerAlert { store: root } }
  }

  Loader {
    id: updatesLoader
    active: root.isService
    sourceComponent: Component { Updates { store: root } }
  }

  Loader {
    id: phoneLoader
    active: root.isService
    sourceComponent: Component { Phone { store: root } }
  }

  Component {
    id: writerComponent
    FileView {
      preload: false
      atomicWrites: true
      printErrors: false
    }
  }

  // Tells the Store when the file changes. Every read goes through the
  // locker, off the shell's thread.
  FileView {
    id: disk
    preload: false
    watchChanges: true
    printErrors: false
    onFileChanged: root.sync()
  }
}

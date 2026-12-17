import QtQuick
import Quickshell
import Quickshell.Io
import "Model.js" as Model

// The task file. There is one Store per monitor's bar; they stay in step by
// watching the file.
Item {
  id: root
  visible: false

  property var data_: Model.empty()
  property var base_: Model.empty()
  property bool ready: false
  property bool broken: false
  property string lastText: ""

  function serialize(data) { return JSON.stringify(data, null, 2) + "\n" }

  readonly property bool timerRunning: Model.runningTask(data_) !== null
  readonly property string dir: (Quickshell.env("XDG_DATA_HOME") || Quickshell.env("HOME") + "/.local/share") + "/omarchy-task-groups"
  readonly property string path: dir + "/tasks.json"

  function apply(next) {
    if (!ready || broken || next === data_) return
    data_ = next
    lastText = serialize(next)
    file.setText(lastText)
  }

  // Only an existing file can be watched, so a first run creates it. noclobber
  // keeps two monitors starting together from overwriting anything.
  Process {
    running: true
    command: ["sh", "-c", "umask 077; mkdir -p \"$1\"; set -C; [ -e \"$1/tasks.json\" ] || echo '{}' > \"$1/tasks.json\"", "sh", root.dir]
    onExited: file.path = root.path
  }

  FileView {
    id: file
    watchChanges: true
    atomicWrites: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      var text = file.text()
      root.ready = true
      var parsed = Model.parse(text)
      root.broken = parsed === null
      if (parsed) {
        if (text === root.lastText) {
          root.base_ = parsed
          return
        }
        var merged = Model.merge(root.base_, root.data_, parsed)
        root.base_ = parsed
        root.data_ = merged
        if (JSON.stringify(merged) !== JSON.stringify(parsed)) {
          root.lastText = root.serialize(merged)
          file.setText(root.lastText)
        } else {
          root.lastText = text
        }
      }
    }
    onLoadFailed: root.broken = path !== ""
  }
}

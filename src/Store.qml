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
  property bool ready: false
  property bool broken: false
  property string lastText: ""

  readonly property bool timerRunning: Model.runningTask(data_) !== null
  readonly property string dir: (Quickshell.env("XDG_DATA_HOME") || Quickshell.env("HOME") + "/.local/share") + "/omarchy-task-groups"
  readonly property string path: dir + "/tasks.json"

  function apply(next) {
    if (!ready || broken || next === data_) return
    data_ = next
    lastText = JSON.stringify(next, null, 2) + "\n"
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
      if (text === root.lastText) return
      var parsed = Model.parse(text)
      root.broken = parsed === null
      if (parsed) {
        root.lastText = text
        root.data_ = parsed
      }
    }
    onLoadFailed: root.broken = path !== ""
  }
}

import QtQuick
import Quickshell
import qs.Commons as Commons
import "Model.js" as Model

// Says so when a timer has been running for hours, in case it was forgotten,
// and again each time as many hours go by. One for the whole shell: the
// service's Store has it.
Item {
  id: root
  visible: false

  required property var store
  readonly property var task: Model.runningTask(store.data_)
  readonly property int hours: Model.alertHours(store.settings.timerAlert)

  property string session: ""   // the one last looked at
  property int told: 0          // how many times it's been told
  property alias texts: strings.directory

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("../i18n") }

  function check(nowMs) {
    if (!task) return
    var mine = task.id + " " + task.timer.lastStartedAt + " " + hours
    if (mine !== session) told = 0
    session = mine
    var due = Model.overdue(task, hours, nowMs)
    if (due <= told) return
    told = due
    var ran = Model.overdue(task, 1, nowMs)
    // The body may hold markup, so the title is escaped.
    Quickshell.execDetached(["omarchy-notification-send", "-g", "󰔛",
      strings.tn("alert.title", ran).arg(ran),
      Model.cleanLine(task.title, 100).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;")])
  }

  Timer {
    interval: 60000
    repeat: true
    running: root.task !== null && root.hours > 0
    onTriggered: root.check(Date.now())
  }
}

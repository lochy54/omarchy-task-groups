import QtQuick
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

BarWidget {
  id: root
  moduleName: "lochy.task-groups"

  readonly property bool opened: panel.opened

  function open() { panel.open() }
  function close() { panel.close() }
  function toggle() { panel.toggle() }

  implicitWidth: button.implicitWidth + (label.visible ? label.implicitWidth : 0)
  implicitHeight: button.implicitHeight

  Commons.Translations { id: catalog; directory: Qt.resolvedUrl("../i18n") }

  // The plugin's service holds the one Store every monitor's bar shares. A
  // replacement bar hands out no services, so there the widget keeps a Store
  // of its own; Store's lock makes that safe alongside the shared one.
  readonly property var sharedStore: bar && bar.shell && typeof bar.shell.serviceFor === "function"
    ? bar.shell.serviceFor(moduleName) : null
  readonly property var taskStore: sharedStore || ownStore.item
  readonly property bool timerRunning: !!taskStore && taskStore.timerRunning
  readonly property var runningTask: timerRunning ? Model.runningTask(taskStore.data_) : null
  // A bar on the side has no room for it: there it's in the tooltip only.
  readonly property string runningText: vertical ? "" : Model.barLabel(runningTask, setting("barTimer", "Task and time"), now)
  property real now: Date.now()

  onRunningTaskChanged: now = Date.now()
  Timer {
    interval: 1000
    repeat: true
    running: root.runningText !== ""
    onTriggered: root.now = Date.now()
  }

  readonly property string tip: runningTask ? catalog.t("bar.running").arg(Model.cleanLine(runningTask.title, 100)) : catalog.t("bar.tooltip")

  // The service talks to Jira, with this widget's settings from shell.json.
  function passSettings() {
    if (sharedStore && typeof sharedStore.applySettings === "function") sharedStore.applySettings(root.settings)
  }
  // Keeps this widget's other settings as they are.
  function saveSettings(changes) {
    if (!bar || !bar.shell || typeof bar.shell.updateEntryInline !== "function") return false
    return bar.shell.updateEntryInline(moduleName, Object.assign({}, root.settings, changes))
  }
  onSharedStoreChanged: passSettings()
  onSettingsChanged: passSettings()
  onOpenedChanged: {
    if (!opened || !sharedStore) return
    if (sharedStore.jira) sharedStore.jira.syncNow()
    if (sharedStore.updates) sharedStore.updates.look()
  }

  // The service can register after the widget, so wait for it a moment.
  Timer {
    id: serviceWait
    interval: 3000
    running: true
  }

  Loader {
    id: ownStore
    active: root.sharedStore === null && !serviceWait.running
    sourceComponent: Component { Store {} }
  }

  BarIconButton {
    id: button
    anchors.left: parent.left
    anchors.top: parent.top
    anchors.bottom: parent.bottom
    width: root.vertical ? parent.width : implicitWidth
    bar: root.bar
    text: ""
    active: root.timerRunning
    tooltipText: root.tip
    onPressed: root.toggle()
  }

  // The running task and its time.
  WidgetButton {
    id: label
    anchors.left: button.right
    anchors.top: parent.top
    anchors.bottom: parent.bottom
    bar: root.bar
    text: root.runningText
    horizontalMargin: 4
    tooltipText: root.tip
    onPressed: root.toggle()
  }

  TasksPanel {
    id: panel
    visible: false
    bar: root.bar
    host: root
    anchorItem: button
    store: taskStore
    strings: catalog
    saveSettings: root.saveSettings
    settings: root.settings
  }
}

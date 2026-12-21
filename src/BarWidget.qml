import QtQuick
import qs.Commons as Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "lochy.task-groups"

  readonly property bool opened: panel.opened

  function open() { panel.open() }
  function close() { panel.close() }
  function toggle() { panel.toggle() }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  Commons.Translations { id: catalog; directory: Qt.resolvedUrl("../i18n") }

  // The plugin's service holds the one Store every monitor's bar shares. A
  // replacement bar hands out no services, so there the widget keeps a Store
  // of its own; Store's lock makes that safe alongside the shared one.
  readonly property var sharedStore: bar && bar.shell && typeof bar.shell.serviceFor === "function"
    ? bar.shell.serviceFor(moduleName) : null
  readonly property var taskStore: sharedStore || ownStore.item
  readonly property bool timerRunning: !!taskStore && taskStore.timerRunning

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
  onOpenedChanged: if (opened && sharedStore && sharedStore.jira) sharedStore.jira.syncNow()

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
    anchors.fill: parent
    bar: root.bar
    text: ""
    active: root.timerRunning
    tooltipText: root.timerRunning ? catalog.t("bar.running") : catalog.t("bar.tooltip")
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
  }
}

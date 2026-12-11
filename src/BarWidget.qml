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

  Store { id: taskStore }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: ""
    active: taskStore.timerRunning
    tooltipText: taskStore.timerRunning ? catalog.t("bar.running") : catalog.t("bar.tooltip")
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
  }
}

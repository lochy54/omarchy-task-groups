import QtQuick
import qs.Commons
import qs.Ui as Ui

Item {
  id: root

  property var bar: null
  property var host: null
  property var anchorItem: null
  required property var store
  required property var strings
  property var saveSettings: null
  property var settings: ({})
  property bool opened: false
  readonly property bool large: settings !== null && settings !== undefined && settings.panelSize === "Large"

  function open() {
    opened = true
    view.begin()
  }

  function close() {
    opened = false
    view.reset()
  }

  function toggle() { opened ? close() : open() }

  Ui.KeyboardPanel {
    id: popup
    anchorItem: root.anchorItem
    owner: root.host
    bar: root.bar
    open: root.opened
    focusTarget: view.input
    // Never past the screen's edges.
    contentWidth: popup.fittedContentWidth(Style.space(root.large ? 1080 : 840))
    contentHeight: popup.fittedContentHeight(Style.space(root.large ? 800 : 600))

    TasksView {
      id: view
      anchors.fill: parent
      shown: root.opened
      store: root.store
      strings: root.strings
      saveSettings: root.saveSettings
      settings: root.settings
      onCloseRequested: root.close()
    }
  }
}

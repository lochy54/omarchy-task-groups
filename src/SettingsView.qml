import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui as Ui
import "Model.js" as Model

// The widget's settings, saved to shell.json: the timer, the
// panel, updates and Jira.
Page {
  id: root

  required property var strings
  required property var settings
  required property var store
  // Saves widget settings to shell.json: function(changes) -> bool.
  property var saveSettings: null

  readonly property color fg: Commons.Color.popups.text
  readonly property string barTimer: settings && ["Time", "Off"].indexOf(settings.barTimer) >= 0 ? settings.barTimer : "Task and time"
  property bool failed: false

  property bool atJira: false        // open the page at Jira, once

  // Where the keyboard goes when the page opens.
  function focusPage() {
    failed = false
    contentY = 0
    if (atJira) {
      showJira()
      jiraView.focusForm()
    } else barChoice.forceActiveFocus()
    atJira = false
  }

  function showJira() { contentY = Math.max(0, Math.min(jiraView.y, contentHeight - height)) }

  function save(changes) { failed = !(saveSettings && saveSettings(changes)) }

  function hours(n) { return strings.tn("settings.alert.hours", n).arg(n) }

  component Choice: Ui.ButtonGroup {
    foreground: root.fg
    fontSize: Style.font.bodySmall
  }

  // The form is taller than what it takes the place of: once it's laid out,
  // the page moves to it.
  Timer { id: formShown; interval: 50; onTriggered: root.showJira() }

  Heading { text: root.strings.t("settings.bar"); topPadding: Style.space(4) }
  Body { text: root.strings.t("settings.bar.about") }
  Choice {
    id: barChoice
    options: [
      { value: "Task and time", label: root.strings.t("settings.bar.both") },
      { value: "Time", label: root.strings.t("settings.bar.time") },
      { value: "Off", label: root.strings.t("settings.bar.off") }
    ]
    value: root.barTimer
    onChanged: function(value) { root.save({ barTimer: value }) }
  }

  Heading { text: root.strings.t("settings.alert") }
  Body { text: root.strings.t("settings.alert.about") }
  Choice {
    options: [
      { value: "1 hour", label: root.hours(1) },
      { value: "2 hours", label: root.hours(2) },
      { value: "4 hours", label: root.hours(4) },
      { value: "Off", label: root.strings.t("settings.alert.off") }
    ]
    value: ({ 0: "Off", 1: "1 hour", 2: "2 hours", 4: "4 hours" })[Model.alertHours(root.settings.timerAlert)]
    onChanged: function(value) { root.save({ timerAlert: value }) }
  }

  Heading { text: root.strings.t("settings.panel") }
  Choice {
    options: [
      { value: "Normal", label: root.strings.t("settings.panel.normal") },
      { value: "Large", label: root.strings.t("settings.panel.large") }
    ]
    value: root.settings.panelSize === "Large" ? "Large" : "Normal"
    onChanged: function(value) { root.save({ panelSize: value }) }
  }

  Heading { text: root.strings.t("settings.updates") }
  Body { text: root.strings.t("settings.updates.about") }
  Choice {
    options: [
      { value: "On", label: root.strings.t("settings.updates.on") },
      { value: "Off", label: root.strings.t("settings.updates.off") }
    ]
    value: root.settings.updates === "Off" ? "Off" : "On"
    onChanged: function(value) { root.save({ updates: value }) }
  }
  Body {
    visible: root.failed
    color: Commons.Color.urgent
    text: root.strings.t("setup.wrong.settings")
  }

  PhoneView {
    width: parent.width
    visible: phone !== null
    phone: root.store && root.store.phone ? root.store.phone : null
    strings: root.strings
    settings: root.settings
    saveSettings: root.saveSettings
  }

  JiraView {
    id: jiraView
    onAskingChanged: if (asking && editing) formShown.start()
    width: parent.width
    store: root.store
    strings: root.strings
    saveSettings: root.saveSettings
  }
}

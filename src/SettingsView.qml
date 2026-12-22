import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui as Ui

// The widget's settings, saved to shell.json: the timer in the bar, and Jira.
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
      scroll(jiraView.y)
      jiraView.focusForm()
    } else barChoice.forceActiveFocus()
    atJira = false
  }

  function save(changes) { failed = !(saveSettings && saveSettings(changes)) }

  Heading { text: root.strings.t("settings.bar"); topPadding: Style.space(4) }
  Body { text: root.strings.t("settings.bar.about") }
  Ui.ButtonGroup {
    id: barChoice
    foreground: root.fg
    fontSize: Style.font.bodySmall
    options: [
      { value: "Task and time", label: root.strings.t("settings.bar.both") },
      { value: "Time", label: root.strings.t("settings.bar.time") },
      { value: "Off", label: root.strings.t("settings.bar.off") }
    ]
    value: root.barTimer
    onChanged: function(value) { root.save({ barTimer: value }) }
    Keys.onTabPressed: function(event) {
      if (jiraView.asking) jiraView.focusForm()
      else event.accepted = false
    }
  }
  Body {
    visible: root.failed
    color: Commons.Color.urgent
    text: root.strings.t("setup.wrong.settings")
  }

  JiraView {
    id: jiraView
    width: parent.width
    store: root.store
    strings: root.strings
    saveSettings: root.saveSettings
  }
}

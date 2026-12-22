import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui as Ui

// The widget's settings, saved to shell.json, and the way to the Jira page.
Page {
  id: root

  required property var strings
  required property var settings
  required property string jiraText   // how Jira is doing, "" when it's off
  required property bool jiraBad
  // Saves widget settings to shell.json: function(changes) -> bool.
  property var saveSettings: null
  signal jiraWanted()

  readonly property color fg: Commons.Color.popups.text
  readonly property string barTimer: settings && ["Time", "Off"].indexOf(settings.barTimer) >= 0 ? settings.barTimer : "Task and time"
  property bool failed: false

  // Where the keyboard goes when the page opens.
  function focusPage() {
    failed = false
    barChoice.forceActiveFocus()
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
  }
  Body {
    visible: root.failed
    color: Commons.Color.urgent
    text: root.strings.t("setup.wrong.settings")
  }

  Heading { text: root.strings.t("view.jira") }
  Body {
    color: root.jiraBad ? Commons.Color.urgent : Util.alpha(root.fg, 0.75)
    text: root.jiraText !== "" ? root.jiraText : root.strings.t("settings.jira.off")
  }
  Ui.Button {
    text: root.strings.t("settings.jira.open")
    bordered: true
    foreground: root.fg
    fontSize: Style.font.bodySmall
    onClicked: root.jiraWanted()
  }
}

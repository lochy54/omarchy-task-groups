import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui as Ui

// The statuses Jira lets a task move to, or why it can't move.
Column {
  id: root

  required property var change   // { options, busy, problem }, from Jira.qml
  required property var strings
  signal picked(var option)
  signal openRequested()

  spacing: Style.space(6)

  Text {
    visible: text !== ""
    width: root.width
    textFormat: Text.PlainText
    wrapMode: Text.Wrap
    text: root.change.busy ? root.strings.t("move.loading")
      : root.change.problem !== "" ? root.strings.t("move.error." + root.change.problem)
      : root.strings.t("move.title")
    color: root.change.problem !== "" ? Commons.Color.urgent : Util.alpha(Commons.Color.popups.text, 0.65)
    font.family: Style.font.family
    font.pixelSize: Style.font.bodySmall
  }

  Flow {
    width: root.width
    spacing: Style.space(4)

    Repeater {
      model: root.change.options

      Ui.Button {
        required property var modelData
        // Two ways to the same status are told apart by the transition's name.
        readonly property bool twice: root.change.options.filter(function(o) { return o.name === modelData.name }).length > 1
        text: modelData.name + (twice && modelData.via ? " (" + modelData.via + ")" : "")
        bordered: true
        foreground: Commons.Color.popups.text
        fontSize: Style.font.bodySmall
        onClicked: root.picked(modelData)
      }
    }

    Ui.Button {
      visible: root.change.problem === "rejected" || root.change.problem === "none"
      text: root.strings.t("task.open")
      bordered: true
      foreground: Commons.Color.popups.text
      fontSize: Style.font.bodySmall
      onClicked: root.openRequested()
    }
  }
}

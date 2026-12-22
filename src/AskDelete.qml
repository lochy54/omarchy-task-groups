import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui as Ui
import "Model.js" as Model

// Asks before something is deleted from Jira, saying all that goes with it, or
// says why it can't be.
Column {
  id: root

  required property var removal   // see JiraEdit.qml
  required property bool epic
  required property var strings
  signal agreed()
  signal cancelled()

  readonly property var about: removal.about

  spacing: Style.space(6)

  function keys(list) { return list.slice(0, 5).join(", ") + (list.length > 5 ? "…" : "") }

  readonly property string question: !about ? "" : [
    root.removal.news ? root.strings.t("delete.news") : "",
    root.strings.t("delete.ask").arg(about.key + " " + about.title),
    about.who ? root.strings.t("delete.who").arg(about.who) : "",
    root.epic ? root.strings.t("delete.epic") : "",
    !root.epic && about.subtasks.length > 0 ? root.strings.t("delete.subtasks").arg(about.subtasks.length).arg(keys(about.subtasks)) : "",
    about.seconds > 0 ? root.strings.t("delete.time").arg(Model.clock(about.seconds)) : "",
    root.strings.t("delete.forever")
  ].filter(function(s) { return s !== "" }).join(" ")

  Text {
    width: root.width
    visible: root.about !== null
    textFormat: Text.PlainText
    wrapMode: Text.Wrap
    text: root.question
    color: Util.alpha(Commons.Color.popups.text, 0.75)
    font.family: Style.font.family
    font.pixelSize: Style.font.bodySmall
  }

  Text {
    width: root.width
    visible: root.removal.busy || root.removal.problem !== ""
    textFormat: Text.PlainText
    wrapMode: Text.Wrap
    text: root.removal.busy ? root.strings.t(root.removal.going ? "delete.going" : "move.loading")
      : root.removal.problem === "" ? ""
      : root.strings.t((["denied", "gone", "unsure"].indexOf(root.removal.problem) >= 0 ? "delete.error." : "create.error.") + root.removal.problem)
        + (root.removal.detail ? " " + root.removal.detail : "")
    color: root.removal.busy ? Util.alpha(Commons.Color.popups.text, 0.65) : Commons.Color.urgent
    font.family: Style.font.family
    font.pixelSize: Style.font.bodySmall
  }

  Flow {
    width: root.width
    visible: !root.removal.going
    spacing: Style.space(4)

    Ui.Button {
      visible: root.about !== null && !root.removal.busy
      text: root.strings.t("delete.confirm")
      bordered: true
      foreground: Commons.Color.urgent
      fontSize: Style.font.bodySmall
      onClicked: root.agreed()
    }
    Ui.Button {
      text: root.strings.t("setup.cancel")
      foreground: Util.alpha(Commons.Color.popups.text, 0.75)
      fontSize: Style.font.bodySmall
      onClicked: root.cancelled()
    }
  }
}

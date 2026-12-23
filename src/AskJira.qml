import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui as Ui

// Asks before a task that was only here goes to Jira, along with a move.
Column {
  id: root

  required property var sends    // see Model.sendsToJira()
  required property var strings
  property var types: []         // what it can be made as: see TypePicker
  property var type: null
  signal typePicked(string id)
  signal agreed()
  signal keptHere()
  signal cancelled()

  spacing: Style.space(6)

  Text {
    width: root.width
    textFormat: Text.PlainText
    wrapMode: Text.Wrap
    text: root.strings.t("ask.jira").arg((root.sends.key + " " + root.sends.name).trim())
      + (root.sends.subtasks > 0 ? " " + root.strings.t("ask.subtasks").arg(root.sends.subtasks) : "")
      + "\n" + root.strings.t("ask.time").arg(root.sends.key || root.sends.name)
    color: Util.alpha(Commons.Color.popups.text, 0.75)
    font.family: Style.font.family
    font.pixelSize: Style.font.bodySmall
  }

  TypePicker {
    visible: root.types.length > 0
    width: root.width
    types: root.types
    current: root.type ? root.type.id : ""
    strings: root.strings
    onPicked: function(id) { root.typePicked(id) }
  }

  Flow {
    width: root.width
    spacing: Style.space(4)

    Ui.Button {
      text: root.strings.t("ask.create")
      bordered: true
      foreground: Commons.Color.popups.text
      fontSize: Style.font.bodySmall
      onClicked: root.agreed()
    }
    Ui.Button {
      text: root.strings.t("create.keepHere")
      bordered: true
      foreground: Commons.Color.popups.text
      fontSize: Style.font.bodySmall
      onClicked: root.keptHere()
    }
    Ui.Button {
      text: root.strings.t("setup.cancel")
      foreground: Util.alpha(Commons.Color.popups.text, 0.75)
      fontSize: Style.font.bodySmall
      onClicked: root.cancelled()
    }
  }
}

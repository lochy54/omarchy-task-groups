import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui as Ui

// Choose a group from chips, or type the name of a new one.
Column {
  id: root

  required property var groups
  required property var strings
  property string current: ""
  signal picked(string groupId)
  signal created(string name)

  spacing: Style.space(6)

  Flow {
    width: root.width
    spacing: Style.space(4)

    Repeater {
      model: [{ id: "", name: root.strings.t("view.none") }].concat(root.groups)

      Ui.Button {
        required property var modelData
        text: modelData.name
        selected: modelData.id === root.current
        bordered: true
        foreground: Commons.Color.popups.text
        fontSize: Style.font.bodySmall
        onClicked: root.picked(modelData.id)
      }
    }
  }

  Ui.TextField {
    width: root.width
    maximumLength: 40
    foreground: Commons.Color.popups.text
    placeholderText: root.strings.t("group.new") + "…"
    onAccepted: if (text.trim() !== "") root.created(text)
  }
}

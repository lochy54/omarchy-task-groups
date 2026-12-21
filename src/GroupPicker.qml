import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui as Ui
import "Model.js" as Model

// Choose a group from chips, or a task that holds others, or type the name of
// a new group.
Column {
  id: root

  required property var places       // rows of Model.tree()
  required property var strings
  property string current: ""
  signal picked(string groupId)
  signal created(string name)

  spacing: Style.space(6)

  Flow {
    width: root.width
    spacing: Style.space(4)

    Repeater {
      model: [{ id: "", name: root.strings.t("view.none"), depth: 0 }].concat(root.places)

      Ui.Button {
        required property var modelData
        text: modelData.depth > 0 ? "󰘍 " + Model.clean(modelData.name, 40) : modelData.name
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

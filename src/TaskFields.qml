import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui as Ui

// What Jira asks for a new task or subtask, over the list until it's made. Its
// title is the field above.
Page {
  id: root

  required property var fields       // see Create.meta()
  required property var strings
  property var values: ({})
  property var people: []
  property var wrong: []
  property color fg
  signal edited(string id, var value)
  signal made()

  FieldForm {
    width: parent.width
    fields: root.fields
    strings: root.strings
    values: root.values
    wrong: root.wrong
    people: root.people
    onEdited: function(id, value) { root.edited(id, value) }
    onPopupOpened: function(item) {
      var y = item.mapToItem(root.contentItem, 0, 0).y
      if (y - root.contentY + Style.space(300) > root.height) root.contentY = Math.max(0, Math.min(root.contentHeight - root.height, y - Style.space(24)))
    }
  }

  Row {
    topPadding: Style.space(8)
    spacing: Style.space(8)

    Ui.Button {
      id: go
      text: root.strings.t("create.make")
      bordered: true
      selected: true
      foreground: root.fg
      onClicked: root.made()
    }
    Text {
      visible: root.wrong.length > 0
      anchors.verticalCenter: go.verticalCenter
      textFormat: Text.PlainText
      text: root.strings.t("create.wrong")
      color: Commons.Color.urgent
      font.family: Style.font.family
      font.pixelSize: Style.font.bodySmall
    }
  }

  // Room for the last menus to drop down.
  Item { width: 1; height: Style.space(240) }
}

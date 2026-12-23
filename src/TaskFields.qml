import QtQuick
import QtQuick.Controls as QQC
import qs.Commons
import qs.Commons as Commons

// What Jira asks for a new task or subtask, side by side under its title and
// its type. With many fields it scrolls, to leave room for the list.
Flickable {
  id: root

  required property var fields       // see Create.meta()
  required property var strings
  property var values: ({})
  property var people: []
  property var wrong: []
  property real room                 // as tall as it may be
  signal edited(string id, var value)
  signal accepted()                  // Enter in one of them
  signal done()                      // back to the title

  implicitHeight: Math.min(form.height, room)
  contentHeight: form.height
  clip: true
  boundsBehavior: Flickable.StopAtBounds
  QQC.ScrollBar.vertical: QQC.ScrollBar { policy: QQC.ScrollBar.AsNeeded }

  // Tab goes through the fields, then back to the title.
  function step(forward) {
    var from = Window.activeFocusItem
    var next = from ? from.nextItemInFocusChain(forward) : null
    for (var p = next; p; p = p.parent) if (p === root) {
      next.forceActiveFocus()
      var y = next.mapToItem(contentItem, 0, 0).y
      contentY = Math.max(0, Math.min(contentHeight - height, Math.max(y + next.height - height, Math.min(contentY, y - Style.space(20)))))
      return
    }
    done()
  }
  Keys.onTabPressed: step(true)
  Keys.onBacktabPressed: step(false)
  Keys.onEscapePressed: done()

  Column {
    id: form
    width: root.width - (root.contentHeight > root.room ? Style.space(12) : 0)
    spacing: Style.space(4)

    FieldForm {
      width: parent.width
      columns: Math.min(Math.max(2, root.fields.length), width > Style.space(500) ? 3 : 2)
      compact: true
      fields: root.fields
      strings: root.strings
      values: root.values
      wrong: root.wrong
      people: root.people
      onEdited: function(id, value) { root.edited(id, value) }
      onAccepted: root.accepted()
    }
    Text {
      visible: root.wrong.length > 0
      width: parent.width
      textFormat: Text.PlainText
      wrapMode: Text.Wrap
      text: root.strings.t("create.wrong")
      color: Commons.Color.urgent
      font.family: Style.font.family
      font.pixelSize: Style.font.bodySmall
    }
  }
}

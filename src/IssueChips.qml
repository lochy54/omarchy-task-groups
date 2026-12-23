import QtQuick
import Quickshell
import qs.Commons

// An issue's type and its other fields, all in a line.
TypePicker {
  id: root

  property var fields: []            // see Create.meta()
  property var values: ({})          // by field id
  property var people: []
  property var creator: null         // JiraCreate.qml
  property var wrong: []             // ids to point out
  signal edited(string id, var value)
  signal done()                      // Tab past the last one, or one was filled in
  signal popupOpened(var item)
  signal followed(string url)        // a link to open

  // One menu at a time.
  property QtObject menu: null
  function only(next) {
    if (menu && menu !== next) menu.close()
    menu = next
    if (next) popupOpened(next)
  }
  onPicked: only(null)

  // Goes into the first field, or opens the one with this id.
  function enter(id) {
    for (var i = 0; i < chips.count; i++) {
      var chip = chips.itemAt(i)
      if (chip && (!id || chip.field.id === id)) return chip.enter(!!id)
    }
    done()
  }
  function step(forward) {
    var from = Window.activeFocusItem
    var next = from ? from.nextItemInFocusChain(forward) : null
    for (var p = next; p; p = p.parent) if (p === root) return next.forceActiveFocus()
    done()
  }
  Keys.onTabPressed: step(true)
  Keys.onBacktabPressed: step(false)

  Repeater {
    id: chips
    model: ScriptModel { values: root.fields; objectProp: "id" }

    FieldChip {
      required property var modelData
      field: modelData
      strings: root.strings
      creator: root.creator
      tint: root.tint
      value: root.values[modelData.id]
      people: root.people
      wrong: root.wrong.indexOf(modelData.id) >= 0
      room: root.width
      onEdited: function(value) { root.edited(modelData.id, value) }
      onOpened: function(menu) { root.only(menu) }
      onDone: root.done()
      onFollowed: function(url) { root.followed(url) }
    }
  }
}

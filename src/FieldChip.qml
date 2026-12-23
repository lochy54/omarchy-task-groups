import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui as Ui
import "Create.js" as Create

// One field of a Jira issue, as small as the types beside it: its name, then
// what it holds. It drops down a menu, or a line to type in.
FocusScope {
  id: root

  required property var field        // see Create.meta()
  required property var strings
  required property var creator      // JiraCreate.qml, or null
  property var value                 // a text, or a list of choices
  property var people: []            // choices for a user field
  property bool wrong: false
  property color tint: Commons.Color.accent
  property real room: 0              // how wide the line it's in is
  signal edited(var value)
  signal opened(var menu)            // its menu dropped down
  signal followed(string url)        // a link to open
  signal done()                      // typed or picked in it, with nothing more to do there

  readonly property color fg: Commons.Color.popups.text
  readonly property bool picks: ["one", "many", "user"].indexOf(field.kind) >= 0
  readonly property var choices: field.kind === "user" ? people : field.options
  readonly property string shown: {
    if (!picks) return field.kind === "words" ? Create.wordsOf(value).join(", ") : field.kind === "link" ? Create.siteOf(String(value || "").trim()) : String(value || "")
    var ids = [].concat(value || [])
    return choices.filter(function(o) { return ids.indexOf(o.value) >= 0 }).map(function(o) { return o.label }).join(", ")
  }
  readonly property bool set: shown !== ""
  readonly property bool active: activeFocus || (menu.item !== null && menu.item.popupOpen)
  readonly property real menuX: Math.min(0, room - x - menu.width)

  implicitWidth: Math.min(room, Style.space(260), Math.ceil(name.implicitWidth + Style.space(21) + arrow.implicitWidth + (set ? held.implicitWidth + Style.space(6) : 0)))
  implicitHeight: Style.space(24)
  clip: true      // the kit's button is wider than this, for its menu to be

  // Goes into it, and with drop opens it.
  function enter(drop) {
    if (!menu.item) return
    if (drop) menu.item.open()
    else if (picks) menu.item.nextItemInFocusChain(true).forceActiveFocus()
    else menu.item.forceActiveFocus()
  }

  HoverHandler { id: hover }

  Rectangle {
    anchors.fill: parent
    radius: Style.cornerRadius
    color: Util.alpha(root.set ? root.tint : root.fg, root.set ? 0.14 : (hover.hovered || root.active ? 0.08 : 0))
    border.width: 1
    border.color: root.wrong ? Commons.Color.urgent : Util.alpha(root.set || root.active ? root.tint : root.fg, root.active ? 0.9 : root.set ? 0.45 : 0.15)
  }

  Text {
    id: name
    anchors.left: parent.left
    anchors.leftMargin: Style.space(8)
    anchors.verticalCenter: parent.verticalCenter
    width: Math.min(implicitWidth, root.width - Style.space(21) - arrow.implicitWidth)
    elide: Text.ElideRight
    textFormat: Text.PlainText
    text: root.field.name + (root.field.required ? " *" : "")
    color: root.wrong ? Commons.Color.urgent : Util.alpha(root.fg, root.set ? 0.6 : 0.7)
    font.family: Style.font.family
    font.pixelSize: Style.font.bodySmall
  }
  Text {
    id: held
    visible: root.set
    anchors.left: name.right
    anchors.leftMargin: Style.space(6)
    anchors.right: arrow.left
    anchors.rightMargin: Style.space(5)
    anchors.verticalCenter: parent.verticalCenter
    elide: Text.ElideRight
    textFormat: Text.PlainText
    text: root.shown
    color: root.fg
    font.family: Style.font.family
    font.pixelSize: Style.font.bodySmall
  }
  Text {
    id: arrow
    anchors.right: parent.right
    anchors.rightMargin: Style.space(8)
    anchors.verticalCenter: parent.verticalCenter
    textFormat: Text.PlainText
    text: "󰅀"
    color: Util.alpha(root.fg, 0.55)
    font.family: Style.font.family
    font.pixelSize: Style.font.bodySmall
  }

  // Only the menus of these show: the chip is drawn above.
  Loader {
    id: menu
    focus: true
    x: root.picks ? root.menuX : 0
    width: root.picks ? Math.max(root.width, Style.space(240)) : item ? item.menuWidth : 0
    height: root.height
    sourceComponent: root.field.kind === "many" ? many : root.picks ? one : line
  }
  Component {
    id: one
    Ui.SearchableDropdown {
      opacity: 0
      showLabel: false
      rowHeight: root.height
      options: (root.field.required ? [] : [{ value: "", label: "—" }]).concat(root.choices)
      value: root.value || ""
      onChanged: function(v) { root.edited(v) }
      onPopupOpenChanged: if (popupOpen) root.opened(this)
    }
  }
  Component {
    id: many
    Ui.MultiSelect {
      opacity: 0
      showLabel: false
      rowHeight: root.height
      options: root.field.options
      values: root.value || []
      onChanged: function(v) { root.edited(v) }
      onPopupOpenChanged: if (popupOpen) root.opened(this)
    }
  }
  Component {
    id: line
    FieldMenu {
      field: root.field
      strings: root.strings
      creator: root.creator
      value: root.value
      tint: root.tint
      menuX: root.menuX
      onEdited: function(v) { root.edited(v) }
      onPopupOpenChanged: if (popupOpen) root.opened(this)
      onDone: root.done()
      onFollowed: function(url) { root.followed(url) }
    }
  }
}

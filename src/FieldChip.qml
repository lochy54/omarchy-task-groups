import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui as Ui

// One field of a Jira issue, as small as the types beside it: its name, then
// what it holds. A choice drops a menu down, and a text is typed right in it.
FocusScope {
  id: root

  required property var field        // see Create.meta()
  required property var strings
  property var value                 // a text, or a list of choices
  property var people: []            // choices for a user field
  property bool wrong: false
  property color tint: Commons.Color.accent
  property real most: Style.space(260)
  signal edited(var value)
  signal opened(var menu)            // its menu dropped down
  signal accepted()                  // Enter in a text

  readonly property color fg: Commons.Color.popups.text
  readonly property bool picks: ["one", "many", "user"].indexOf(field.kind) >= 0
  readonly property var choices: field.kind === "user" ? people : field.options
  readonly property string shown: {
    if (!picks) return ""
    var ids = [].concat(value || [])
    return choices.filter(function(o) { return ids.indexOf(o.value) >= 0 }).map(function(o) { return o.label }).join(", ")
  }
  readonly property bool set: picks ? shown !== "" : String(value || "") !== ""
  readonly property bool active: activeFocus || (body.item !== null && body.item.popupOpen === true)

  implicitWidth: Math.min(most, Math.ceil(name.implicitWidth + Style.space(16)
    + (picks ? (set ? held.implicitWidth + Style.space(6) : 0) + arrow.implicitWidth + Style.space(5)
      : set || activeFocus ? Math.max(Style.space(activeFocus ? 90 : 10), body.item ? body.item.contentWidth + Style.space(4) : 0) + Style.space(6) : 0)))
  implicitHeight: Style.space(24)
  clip: true      // the menu's own button is wider than this, for the menu to be

  HoverHandler { id: hover; cursorShape: root.picks ? Qt.PointingHandCursor : Qt.IBeamCursor }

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
    width: Math.min(implicitWidth, root.width - Style.space(16))
    elide: Text.ElideRight
    textFormat: Text.PlainText
    text: root.field.name + (root.field.required ? " *" : "")
    color: root.wrong ? Commons.Color.urgent : Util.alpha(root.fg, root.set ? 0.6 : 0.7)
    font.family: Style.font.family
    font.pixelSize: Style.font.bodySmall
  }
  Text {
    id: held
    visible: root.picks && root.set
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
    visible: root.picks
    anchors.right: parent.right
    anchors.rightMargin: Style.space(8)
    anchors.verticalCenter: parent.verticalCenter
    textFormat: Text.PlainText
    text: "󰅀"
    color: Util.alpha(root.fg, 0.55)
    font.family: Style.font.family
    font.pixelSize: Style.font.bodySmall
  }

  Loader {
    id: body
    focus: true
    x: root.picks ? 0 : name.x + name.width + Style.space(6)
    width: root.picks ? Math.max(root.width, Style.space(240)) : Math.max(0, root.width - x - Style.space(8))
    height: root.height
    sourceComponent: root.field.kind === "many" ? many : root.picks ? one : line
  }

  // Only the menus of these two show: the chip is drawn above.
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
    TextInput {
      focus: true
      activeFocusOnTab: true
      clip: true
      verticalAlignment: TextInput.AlignVCenter
      maximumLength: 250
      color: root.fg
      selectionColor: Util.alpha(root.tint, 0.4)
      selectedTextColor: root.fg
      font.family: Style.font.family
      font.pixelSize: Style.font.bodySmall
      onAccepted: root.accepted()
      onTextEdited: root.edited(text)
      onActiveFocusChanged: if (activeFocus) root.opened(null)
      readonly property string given: root.value || ""
      onGivenChanged: if (text !== given) text = given
      Component.onCompleted: text = given
    }
  }
  // The rest of the chip is the text's too.
  TapHandler {
    enabled: !root.picks
    onTapped: root.enter()
  }
  Ui.PanelToolTip {
    visible: !root.picks && (hover.hovered || root.activeFocus) && ["number", "date", "words"].indexOf(root.field.kind) >= 0
    text: visible ? root.strings.t("field." + root.field.kind) : ""
  }

  function enter() { if (body.item) (root.picks ? body.item.nextItemInFocusChain(true) : body.item).forceActiveFocus() }
}

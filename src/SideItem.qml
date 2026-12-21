import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui as Ui

// One destination in the sidebar.
Rectangle {
  id: root

  property string view: ""
  property string label: ""
  property int amount: -1
  property color swatch: "transparent"
  property string badge: ""          // set for a Jira epic: the row shows Jira's glyph
  property bool selected: false
  property bool dropTarget: false
  // The tree: a task sits one step in from its group, and a group with tasks
  // to show or hide has an arrow. gutter is the room for arrows.
  property int depth: 0
  property real gutter: 0
  property bool foldable: false
  property bool folded: false
  signal chosen()
  signal foldToggled()

  readonly property color tint: swatch.a > 0 ? swatch : Commons.Color.accent
  readonly property color fg: Commons.Color.popups.text

  implicitHeight: Style.space(30)
  radius: Style.cornerRadius
  color: dropTarget ? Util.alpha(Commons.Color.accent, 0.25)
    : Util.alpha(selected ? tint : fg, selected ? 0.22 : (mouse.containsMouse ? 0.06 : 0))

  Rectangle {
    visible: root.depth > 0
    x: LayoutMirroring.enabled ? parent.width - Style.space(14) - root.gutter : Style.space(14) + root.gutter
    y: -Style.space(2)
    width: 1
    height: parent.height + Style.space(2)
    color: Util.alpha(root.tint, 0.35)
  }

  // A Jira epic shows Jira's glyph in place of the colour square.
  Text {
    id: glyph
    visible: root.badge !== ""
    anchors.left: parent.left
    anchors.leftMargin: Style.space(8) + root.gutter
    anchors.verticalCenter: parent.verticalCenter
    width: Style.space(14)
    textFormat: Text.PlainText
    text: "󰌃"
    color: root.tint
    font.family: Style.font.family
    font.pixelSize: Style.font.body
  }

  Rectangle {
    id: mark
    visible: root.swatch.a > 0 && root.badge === "" && root.depth === 0
    anchors.left: parent.left
    anchors.leftMargin: Style.space(10) + root.gutter
    anchors.verticalCenter: parent.verticalCenter
    width: Style.space(10)
    height: width
    color: root.swatch
  }

  Text {
    id: name
    anchors.left: glyph.visible ? glyph.right : (mark.visible ? mark.right : parent.left)
    anchors.leftMargin: glyph.visible ? Style.space(4) : Style.space(10) + (mark.visible ? 0 : root.gutter + root.depth * Style.space(14))
    anchors.right: amountText.left
    anchors.rightMargin: Style.space(6)
    anchors.verticalCenter: parent.verticalCenter
    textFormat: Text.PlainText
    elide: Text.ElideRight
    text: root.label
    color: Util.alpha(root.fg, root.selected || root.dropTarget ? 1 : 0.75)
    font.family: Style.font.family
    font.pixelSize: Style.font.body
    font.bold: root.selected
  }

  Text {
    id: amountText
    anchors.right: parent.right
    anchors.rightMargin: Style.space(10)
    anchors.verticalCenter: parent.verticalCenter
    textFormat: Text.PlainText
    text: root.amount > 0 ? Commons.I18n.formatNumber(root.amount, 0) : ""
    color: root.swatch.a > 0 ? root.swatch : Util.alpha(root.fg, 0.55)
    font.family: Style.font.family
    font.pixelSize: Style.font.bodySmall
  }

  MouseArea {
    id: mouse
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onClicked: root.chosen()
    Ui.PanelToolTip { visible: mouse.containsMouse && name.truncated; text: root.label }
  }

  Text {
    visible: root.foldable
    anchors.left: parent.left
    width: Style.space(20)
    height: parent.height
    horizontalAlignment: Text.AlignHCenter
    verticalAlignment: Text.AlignVCenter
    textFormat: Text.PlainText
    text: root.folded ? "󰅂" : "󰅀"
    color: Util.alpha(root.fg, foldMouse.containsMouse ? 1 : 0.55)
    font.family: Style.font.family
    font.pixelSize: Style.font.body

    MouseArea {
      id: foldMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: root.foldToggled()
    }
  }
}

import QtQuick
import qs.Commons
import qs.Commons as Commons

// One destination in the sidebar.
Rectangle {
  id: root

  property string view: ""
  property string label: ""
  property int amount: -1
  property color swatch: "transparent"
  property string badge: ""          // a Jira epic's key
  property bool selected: false
  property bool dropTarget: false
  signal chosen()

  readonly property color tint: swatch.a > 0 ? swatch : Commons.Color.accent
  readonly property color fg: Commons.Color.popups.text

  implicitHeight: Style.space(30)
  radius: Style.cornerRadius
  color: dropTarget ? Util.alpha(Commons.Color.accent, 0.25)
    : Util.alpha(selected ? tint : fg, selected ? 0.22 : (mouse.containsMouse ? 0.06 : 0))

  // A Jira epic shows Jira's glyph in place of the colour square.
  Text {
    id: glyph
    visible: root.badge !== ""
    anchors.left: parent.left
    anchors.leftMargin: Style.space(8)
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
    visible: root.swatch.a > 0 && root.badge === ""
    anchors.left: parent.left
    anchors.leftMargin: Style.space(10)
    anchors.verticalCenter: parent.verticalCenter
    width: Style.space(10)
    height: width
    color: root.swatch
  }

  Text {
    anchors.left: glyph.visible ? glyph.right : (mark.visible ? mark.right : parent.left)
    anchors.leftMargin: glyph.visible ? Style.space(4) : Style.space(10)
    anchors.right: badgeText.left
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
    id: badgeText
    anchors.right: amountText.left
    anchors.rightMargin: root.badge !== "" ? Style.space(6) : 0
    anchors.verticalCenter: parent.verticalCenter
    textFormat: Text.PlainText
    text: root.badge
    color: Util.alpha(root.fg, 0.45)
    font.family: Style.font.family
    font.pixelSize: Style.font.caption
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
  }
}

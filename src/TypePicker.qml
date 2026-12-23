import QtQuick
import qs.Commons
import qs.Commons as Commons

// The types a new issue can have, with the one it gets picked out.
Flow {
  id: root

  required property var types        // see Create.types()
  required property string current   // the id of one
  required property var strings
  property color tint: Commons.Color.accent
  signal picked(string id)

  spacing: Style.space(4)

  Text {
    visible: root.types.length > 0
    height: Style.space(24)
    rightPadding: Style.space(4)
    verticalAlignment: Text.AlignVCenter
    textFormat: Text.PlainText
    text: root.strings.t("type.label")
    color: Util.alpha(Commons.Color.popups.text, 0.55)
    font.family: Style.font.family
    font.pixelSize: Style.font.bodySmall
  }

  Repeater {
    model: root.types

    Rectangle {
      id: chip
      required property var modelData
      readonly property bool selected: modelData.id === root.current
      width: Math.min(root.width, mark.width + label.implicitWidth + Style.space(20))
      height: Style.space(24)
      radius: Style.cornerRadius
      color: Util.alpha(selected ? root.tint : Commons.Color.popups.text, selected ? 0.24 : (mouse.containsMouse ? 0.08 : 0))
      border.width: 1
      border.color: Util.alpha(selected ? root.tint : Commons.Color.popups.text, selected ? 0.7 : 0.15)

      TypeMark {
        id: mark
        anchors.left: parent.left
        anchors.leftMargin: Style.space(7)
        anchors.verticalCenter: parent.verticalCenter
        look: chip.modelData.look
      }
      Text {
        id: label
        anchors.left: mark.right
        anchors.leftMargin: Style.space(5)
        anchors.right: parent.right
        anchors.rightMargin: Style.space(8)
        anchors.verticalCenter: parent.verticalCenter
        elide: Text.ElideRight
        textFormat: Text.PlainText
        text: chip.modelData.name
        color: Util.alpha(Commons.Color.popups.text, chip.selected ? 1 : 0.7)
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
        font.bold: chip.selected
      }
      MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.picked(chip.modelData.id)
      }
    }
  }
}

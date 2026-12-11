import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui as Ui

// A task's checkbox in its group's colour: empty, part filled once started,
// ticked when done.
Item {
  id: root

  property string status: "todo"
  property bool running: false
  property color tint: Commons.Color.popups.text
  property string tooltip: ""
  signal clicked()

  readonly property bool done: status === "done"

  implicitWidth: Style.space(22)
  implicitHeight: Style.space(22)

  Rectangle {
    anchors.centerIn: parent
    width: Style.space(15)
    height: width
    color: Util.alpha(root.tint, root.done ? 0.85 : 0.14)
    border.width: root.done ? 0 : Math.max(1, Style.space(1.5))
    border.color: Util.alpha(root.tint, mouse.containsMouse || root.running ? 1 : 0.85)

    Rectangle {
      visible: root.status === "in_progress" && !mouse.containsMouse
      anchors.centerIn: parent
      width: Style.space(7)
      height: width
      color: Util.alpha(root.tint, root.running ? 1 : 0.75)
    }

    Text {
      visible: root.done || mouse.containsMouse
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: "󰄬"
      color: root.done ? Util.alpha(Commons.Color.popups.background, 1) : root.tint
      font.family: Style.font.family
      font.pixelSize: Style.font.bodySmall
      font.bold: true
    }
  }

  MouseArea {
    id: mouse
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onClicked: root.clicked()
  }

  Ui.PanelToolTip {
    visible: root.tooltip !== "" && mouse.containsMouse
    text: root.tooltip
  }
}

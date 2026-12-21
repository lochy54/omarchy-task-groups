import QtQuick
import QtQuick.Controls as QQC
import qs.Commons

// A page of text and controls in the main area, scrolled with the wheel or
// the arrow keys. Other keys go on to the panel.
Flickable {
  id: root

  default property alias content: column.data

  contentHeight: column.height + Style.space(12)
  clip: true
  boundsBehavior: Flickable.StopAtBounds
  QQC.ScrollBar.vertical: QQC.ScrollBar { policy: QQC.ScrollBar.AsNeeded }

  function scroll(by) {
    contentY = Math.max(0, Math.min(Math.max(0, contentHeight - height), contentY + by))
  }

  Keys.onPressed: function(event) {
    if (event.key === Qt.Key_Down || event.key === Qt.Key_J) scroll(Style.space(40))
    else if (event.key === Qt.Key_Up || event.key === Qt.Key_K) scroll(-Style.space(40))
    else if (event.key === Qt.Key_PageDown) scroll(height * 0.9)
    else if (event.key === Qt.Key_PageUp) scroll(-height * 0.9)
    else return
    event.accepted = true
  }

  Column {
    id: column
    width: root.width - Style.space(12)
    spacing: Style.space(6)
  }
}

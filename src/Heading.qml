import QtQuick
import qs.Commons
import qs.Commons as Commons

Text {
  width: parent ? parent.width : 0
  topPadding: Style.space(14)
  bottomPadding: Style.space(4)
  textFormat: Text.PlainText
  wrapMode: Text.Wrap
  color: Commons.Color.accent
  font.family: Style.font.family
  font.pixelSize: Style.font.title
  font.bold: true
}

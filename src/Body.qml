import QtQuick
import qs.Commons
import qs.Commons as Commons

Text {
  width: parent ? parent.width : 0
  textFormat: Text.PlainText
  wrapMode: Text.Wrap
  color: Util.alpha(Commons.Color.popups.text, 0.85)
  lineHeight: 1.15
  font.family: Style.font.family
  font.pixelSize: Style.font.body
}

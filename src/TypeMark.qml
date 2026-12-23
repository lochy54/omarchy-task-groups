import QtQuick
import qs.Commons
import qs.Commons as Commons

// What kind of work an issue is, a bug or a story for example, by the look
// Create.lookOf() gave its type. Colours are close to Jira's own, in the
// theme's strength.
Text {
  id: root

  property string look: ""
  property bool faded: false

  readonly property var glyphs: ({ bug: "󰃤", story: "󰃀", feature: "󰓎", improvement: "󰁝", task: "󰅌", subtask: "󰄷", other: "󰝦" })
  readonly property var hues: ({ bug: 0, story: 0.36, feature: 0.12, improvement: 0.47, task: 0.59, subtask: 0.54, other: 0.75 })
  readonly property string known: glyphs[look] ? look : "other"

  visible: look !== ""
  width: Style.space(13)         // the same for all, so what follows lines up
  horizontalAlignment: Text.AlignHCenter
  textFormat: Text.PlainText
  text: glyphs[known]
  color: {
    var a = Commons.Color.accent
    return Qt.hsla(hues[known], Util.clamp(a.hslSaturation, 0.45, 0.7), Util.clamp(a.hslLightness, 0.45, 0.72), faded ? 0.5 : 1)
  }
  font.family: Style.font.family
  font.pixelSize: Style.font.body
}

import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui as Ui

// Links a phone: turns it on, shows the code to scan, and unlinks.
Column {
  id: root

  spacing: Style.space(6)

  property var phone: null
  required property var strings
  required property var settings
  // Saves widget settings to shell.json: function(changes) -> bool.
  property var saveSettings: null

  readonly property color fg: Commons.Color.popups.text
  readonly property bool on: phone !== null && phone.on && phone.key !== ""
  readonly property bool coded: on && phone.code.length > 0
  property bool wrong: false

  // Nobody should find the code still there the next time.
  onVisibleChanged: if (!visible && phone) phone.hideCode()

  function save(changes) {
    wrong = !(saveSettings && saveSettings(changes))
    return !wrong
  }

  function link() {
    phone.link(function(ok) {
      if (ok && root.save({ phone: "On" })) root.phone.showCode()
    })
  }

  function unlink() {
    phone.unlink()
    off.start()
  }
  // The phones are told first.
  Timer {
    id: off
    interval: 2000
    onTriggered: root.save({ phone: "Off" })
  }

  Heading { text: root.strings.t("phone.title") }
  Body { text: root.strings.t("phone.about") }
  Body {
    color: Util.alpha(root.fg, 0.7)
    text: root.strings.t("phone.privacy")
  }

  Body {
    visible: text !== ""
    color: root.wrong || (root.phone && root.phone.problem !== "") ? Commons.Color.urgent : root.on && root.phone.connected > 0 ? Commons.Color.accent : Util.alpha(root.fg, 0.7)
    text: root.wrong ? root.strings.t("setup.wrong.settings")
      : !root.phone ? ""
      : root.phone.problem === "file" ? root.strings.t("phone.file")
      : !root.on ? ""
      : root.phone.problem !== "" ? root.strings.t("phone.failed")
      : root.phone.connected === 0 ? root.strings.t("phone.connecting")
      : root.phone.seenAt > 0 ? "󰄬 " + root.strings.t("phone.seen").arg(Qt.formatTime(new Date(root.phone.seenAt), Locale.ShortFormat))
      : "󰄬 " + root.strings.t("phone.connected")
  }

  Row {
    spacing: Style.space(8)
    topPadding: Style.space(4)

    Ui.Button {
      text: root.strings.t(!root.on ? "phone.link" : root.coded ? "phone.code.hide" : "phone.code")
      iconText: "󰐲"
      iconSize: Style.font.body
      bordered: true
      foreground: root.fg
      enabled: !off.running
      onClicked: !root.on ? root.link() : root.coded ? root.phone.hideCode() : root.phone.showCode()
    }
    Ui.Button {
      visible: root.on
      text: root.strings.t("phone.unlink")
      bordered: true
      foreground: root.fg
      enabled: !off.running
      onClicked: root.unlink()
    }
  }

  Body { visible: root.coded; text: root.strings.t("phone.code.how") }

  // Dark on white whatever the theme: cameras want it so.
  Rectangle {
    visible: root.coded
    width: Math.min(parent.width, Style.space(260))
    height: width
    color: "white"

    Canvas {
      id: canvas
      anchors.fill: parent
      readonly property var rows: root.phone ? root.phone.code : []
      onRowsChanged: requestPaint()
      onPaint: {
        var c = getContext("2d"), n = rows.length, unit = n > 0 ? Math.floor(width / n) : 0, from = Math.floor((width - unit * n) / 2)
        c.clearRect(0, 0, width, height)
        c.fillStyle = "black"
        for (var y = 0; y < n; y++) for (var x = 0; x < rows[y].length; x++) if (rows[y][x]) c.fillRect(from + x * unit, from + y * unit, unit, unit)
      }
    }
  }

  Body { visible: root.on; topPadding: Style.space(6); text: root.strings.t("phone.titles") }
  Ui.ButtonGroup {
    visible: root.on
    foreground: root.fg
    fontSize: Style.font.bodySmall
    options: [
      { value: "On", label: root.strings.t("phone.titles.on") },
      { value: "Off", label: root.strings.t("phone.titles.off") }
    ]
    value: root.settings.phoneTitles === "Off" ? "Off" : "On"
    onChanged: function(value) { root.save({ phoneTitles: value }) }
  }
}

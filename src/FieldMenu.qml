import QtQuick
import QtQuick.Controls as QQC
import qs.Commons
import qs.Commons as Commons
import qs.Ui as Ui
import "Create.js" as Create

// Drops down what a field that's typed needs: a line as wide as a link takes,
// or, for words such as labels, those already used in Jira to pick from. What
// opens it is drawn by whoever has it, in the same place.
Item {
  id: root

  required property var field        // see Create.meta()
  required property var strings
  required property var creator      // JiraCreate.qml, or null: it knows the words
  property var value                 // a text
  property color tint: Commons.Color.accent
  property real menuX: 0
  property real menuWidth: Style.space(field.kind === "link" || field.kind === "text" ? 380 : 240)
  signal edited(var value)
  signal done()                      // picked, or typed with Enter
  signal followed(string url)        // the link is to be opened

  readonly property color fg: Commons.Color.popups.text
  readonly property bool words: field.kind === "words"
  readonly property bool popupOpen: popup.opened
  function open() { popup.open() }
  function close() { popup.close() }

  // What Jira said about what's typed, or null while it hasn't.
  readonly property string asked: words ? Create.asWord(typed.text) : ""
  readonly property var all: words && creator ? creator.words[creator.wordsKey(field.id, "")] || null : null
  readonly property var found: words && creator ? creator.words[creator.wordsKey(field.id, asked)] || null : null
  readonly property bool waits: words && found === null && creator !== null && creator.waiting > 0
  readonly property var offered: words ? Create.offered(value, typed.text, (found || []).concat((all || []).filter(function(w) { return !found || found.indexOf(w) < 0 })))
    .filter(function(o) { return !o.fresh || !root.waits }) : []
  property int at: -1                // the one Enter picks, or -1 for none
  onAskedChanged: {
    at = asked === "" ? -1 : 0
    if (popup.opened) asking.restart()
  }
  Timer {
    id: asking
    interval: 250
    onTriggered: if (root.creator && popup.opened) root.creator.needWords(root.field.id, root.asked)
  }

  function finish() {
    popup.close()
    Qt.callLater(function() { root.done() })
  }
  function pick(word) {
    root.edited(Create.toggled(root.value, word))
    finish()
  }

  activeFocusOnTab: true
  Keys.onPressed: function(event) {
    if ([Qt.Key_Return, Qt.Key_Enter, Qt.Key_Space, Qt.Key_Down].indexOf(event.key) < 0) return
    event.accepted = true
    popup.open()
  }
  MouseArea {
    anchors.fill: parent
    cursorShape: Qt.PointingHandCursor
    onClicked: {
      root.forceActiveFocus()
      popup.opened ? popup.close() : popup.open()
    }
  }

  QQC.Popup {
    id: popup
    x: root.menuX
    y: root.height + Style.space(2)
    width: root.menuWidth
    padding: Style.space(6)
    focus: true
    closePolicy: QQC.Popup.CloseOnPressOutsideParent | QQC.Popup.CloseOnEscape
    background: Rectangle {
      radius: Style.cornerRadius
      color: Commons.Color.popups.background
      border.width: 1
      border.color: Commons.Color.popups.border
    }
    onOpened: {
      typed.text = root.words ? "" : String(root.value || "")
      root.at = -1
      typed.forceActiveFocus()
      typed.selectAll()
      if (root.words && root.creator) root.creator.needWords(root.field.id, "")
    }

    contentItem: Column {
      spacing: Style.space(4)

      Row {
        width: parent.width
        spacing: Style.space(6)

        Ui.TextField {
          id: typed
          width: parent.width - (go.visible ? go.width + parent.spacing : 0)
          foreground: root.fg
          maximumLength: root.field.kind === "link" ? 2000 : 250
          onTextEdited: if (!root.words) root.edited(text)
          Keys.onPressed: function(event) {
            if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
              event.accepted = true
              if (!root.words || root.at < 0) root.finish()
              else if (root.offered[root.at]) root.pick(root.offered[root.at].word)
            } else if (root.words && (event.key === Qt.Key_Down || event.key === Qt.Key_Up)) {
              event.accepted = true
              root.at = Math.max(0, Math.min(root.offered.length - 1, root.at + (event.key === Qt.Key_Down ? 1 : -1)))
              if (root.at >= 0) list.positionViewAtIndex(root.at, ListView.Contain)
            }
          }

          Text {
            visible: parent.text === ""
            anchors.left: parent.left
            anchors.leftMargin: Style.space(10)
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            elide: Text.ElideRight
            text: root.words ? root.strings.t("field.search") : ["number", "date", "link"].indexOf(root.field.kind) >= 0 ? root.strings.t("field." + root.field.kind) : root.field.name
            color: Util.alpha(root.fg, 0.45)
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
          }
        }

        Ui.Button {
          id: go
          readonly property var url: root.field.kind === "link" ? Create.valueFor(root.field, root.value) : null
          visible: !!url
          height: typed.height
          text: root.strings.t("field.open")
          bordered: true
          foreground: root.fg
          fontSize: Style.font.bodySmall
          onClicked: {
            popup.close()
            root.followed(url)
          }
        }
      }

      ListView {
        id: list
        visible: root.words && count > 0
        width: parent.width
        height: Math.min(contentHeight, Style.space(26) * 7)
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        QQC.ScrollBar.vertical: QQC.ScrollBar { policy: QQC.ScrollBar.AsNeeded }
        model: root.offered

        delegate: Rectangle {
          id: entry
          required property var modelData
          required property int index
          width: list.width
          height: Style.space(26)
          radius: Style.cornerRadius
          color: Util.alpha(root.tint, index === root.at ? 0.22 : mouse.containsMouse ? 0.12 : 0)

          Text {
            anchors.left: parent.left
            anchors.leftMargin: Style.space(8)
            anchors.right: parent.right
            anchors.rightMargin: Style.space(8)
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            elide: Text.ElideRight
            text: entry.modelData.fresh ? root.strings.t("field.add").arg(entry.modelData.word) : (entry.modelData.on ? "󰄬 " : "") + entry.modelData.word
            color: entry.modelData.on ? root.tint : Util.alpha(root.fg, entry.modelData.fresh ? 0.7 : 1)
            font.family: Style.font.family
            font.pixelSize: Style.font.body
          }
          MouseArea {
            id: mouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.pick(entry.modelData.word)
          }
        }
      }
      Text {
        visible: root.waits
        leftPadding: Style.space(8)
        textFormat: Text.PlainText
        text: root.strings.t("move.loading")
        color: Util.alpha(root.fg, 0.6)
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
      }
    }
  }
}

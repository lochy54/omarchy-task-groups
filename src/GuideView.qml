import QtQuick
import qs.Commons
import qs.Commons as Commons

// How to use the panel, and its keys.
Page {
  id: root

  required property var strings

  Heading { text: root.strings.t("guide.use.title"); topPadding: Style.space(4) }
  Body { text: root.strings.t("guide.use.body") }

  Heading { text: root.strings.t("guide.keys.title") }
  Repeater {
    model: [
      ["Tab  ⇧Tab", "keys.groups"],
      ["↑ ↓  J K", "keys.move"],
      ["← →  Ctrl+1…9", "keys.tabs"],
      ["Ctrl+F  /", "keys.search"],
      ["Ctrl+T", "keys.type"],
      ["Space", "keys.done"],
      ["Enter", "keys.timer"],
      ["M", "keys.group"],
      ["S", "keys.subtasks"],
      ["O", "keys.open"],
      ["Ctrl+O", "keys.openEpic"],
      ["E", "keys.edit"],
      ["Del", "keys.delete"],
      ["Ctrl+Z", "keys.undo"],
      ["⇧Enter", "keys.newline"]
    ]

    Item {
      id: row
      required property var modelData
      width: parent ? parent.width : 0
      height: Math.max(keyName.implicitHeight, keyText.implicitHeight)

      Body {
        id: keyName
        width: Style.space(130)
        text: row.modelData[0]
        color: Commons.Color.accent
      }
      Body {
        id: keyText
        anchors.left: keyName.right
        width: row.width - keyName.width
        text: root.strings.t(row.modelData[1])
      }
    }
  }

  Heading { text: root.strings.t("guide.jira.title") }
  Body { text: root.strings.t("guide.jira.where") + " " + root.strings.t("guide.jira.what") }

  Heading { text: root.strings.t("guide.time.title") }
  Body { text: root.strings.t("guide.time.body") }
}

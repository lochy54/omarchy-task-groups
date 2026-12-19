import QtQuick
import QtQuick.Controls as QQC
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui as Ui
import "Model.js" as Model
import "Jira.js" as Jira

// How to use the panel, its keys, and a Jira checklist that follows the
// settings, the token file and the connection as they change.
Flickable {
  id: root

  required property var store
  required property var strings
  readonly property var tasksData: store ? store.data_ : Model.empty()
  readonly property var jira: store && store.jira ? store.jira : null
  readonly property var check: jira ? jira.check : Jira.checkSettings({})
  readonly property string tokenState: jira ? jira.tokenState : ""
  readonly property bool tokenRefused: tokenState === "bad" || (jira !== null && jira.problem === "auth")
  readonly property string tokenFile: {
    var path = jira ? jira.tokenPath : ""
    var home = Quickshell.env("HOME") || ""
    return home && path.indexOf(home + "/") === 0 ? "~" + path.slice(home.length) : (path || "~/.config/omarchy-task-groups/jira-token")
  }
  readonly property var refused: (tasksData.pendingWorklogs || []).filter(function(w) { return w.problem === "rejected" })
  readonly property color fg: Commons.Color.popups.text
  readonly property color accent: Commons.Color.accent
  readonly property string widget: "lochy.task-groups"

  contentHeight: page.height + Style.space(12)
  clip: true
  boundsBehavior: Flickable.StopAtBounds
  QQC.ScrollBar.vertical: QQC.ScrollBar { policy: QQC.ScrollBar.AsNeeded }

  function scroll(by) {
    contentY = Math.max(0, Math.min(contentHeight - height, contentY + by))
  }

  // Tab, Shift+Tab and Escape go on to the panel.
  Keys.onPressed: function(event) {
    if (event.key === Qt.Key_Down || event.key === Qt.Key_J) scroll(Style.space(40))
    else if (event.key === Qt.Key_Up || event.key === Qt.Key_K) scroll(-Style.space(40))
    else if (event.key === Qt.Key_PageDown) scroll(height * 0.9)
    else if (event.key === Qt.Key_PageUp) scroll(-height * 0.9)
    else return
    event.accepted = true
  }

  component Heading: Text {
    width: page.width
    topPadding: Style.space(14)
    bottomPadding: Style.space(4)
    textFormat: Text.PlainText
    wrapMode: Text.Wrap
    color: root.accent
    font.family: Style.font.family
    font.pixelSize: Style.font.title
    font.bold: true
  }

  component Body: Text {
    width: page.width
    textFormat: Text.PlainText
    wrapMode: Text.Wrap
    color: Util.alpha(root.fg, 0.85)
    lineHeight: 1.15
    font.family: Style.font.family
    font.pixelSize: Style.font.body
  }

  // A command to paste into a terminal.
  component Command: Rectangle {
    id: cmd
    property string text: ""
    visible: text !== ""
    width: parent ? parent.width : 0
    height: visible ? Math.max(copy.height, line.implicitHeight) + Style.space(8) : 0
    radius: Style.cornerRadius
    color: Util.alpha(root.fg, 0.07)

    Text {
      id: line
      anchors.left: parent.left
      anchors.leftMargin: Style.space(8)
      anchors.right: copy.left
      anchors.rightMargin: Style.space(6)
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      wrapMode: Text.WrapAnywhere
      text: cmd.text
      color: root.fg
      font.family: Style.font.family
      font.pixelSize: Style.font.bodySmall
    }

    Ui.PanelActionButton {
      id: copy
      anchors.right: parent.right
      anchors.rightMargin: Style.space(4)
      anchors.verticalCenter: parent.verticalCenter
      iconText: "󰆏"
      tooltipText: root.strings.t("guide.jira.copy")
      foreground: root.fg
      onClicked: Quickshell.clipboardText = cmd.text
    }
  }

  // One step of the Jira checklist: what to do, or what is already done.
  component Step: Item {
    id: step
    property bool done: false
    property bool problem: false
    property string label: ""
    property string command: ""
    width: page.width
    height: Math.max(mark.implicitHeight, detail.height) + Style.space(6)

    Text {
      id: mark
      width: Style.space(24)
      textFormat: Text.PlainText
      text: step.done ? "󰄬" : (step.problem ? "󰀦" : "󰄱")
      color: step.done ? root.accent : (step.problem ? Commons.Color.urgent : Util.alpha(root.fg, 0.6))
      font.family: Style.font.family
      font.pixelSize: Style.font.body
    }

    Column {
      id: detail
      anchors.left: mark.right
      anchors.right: parent.right
      spacing: Style.space(4)

      Body {
        width: detail.width
        text: step.label
        color: step.problem ? Commons.Color.urgent : Util.alpha(root.fg, step.done ? 0.65 : 0.9)
      }
      Command { text: step.done ? "" : step.command }
    }
  }

  Column {
    id: page
    width: root.width - Style.space(12)
    spacing: Style.space(6)

    Heading { text: root.strings.t("guide.use.title"); topPadding: Style.space(4) }
    Body { text: root.strings.t("guide.use.body") }

    Heading { text: root.strings.t("guide.keys.title") }
    Repeater {
      model: [
        ["Tab  ⇧Tab", "keys.groups"],
        ["↑ ↓  J K", "keys.move"],
        ["← →  Ctrl+1 2 3", "keys.tabs"],
        ["Space", "keys.done"],
        ["Enter", "keys.timer"],
        ["M", "keys.group"],
        ["E", "keys.edit"],
        ["Del", "keys.delete"],
        ["Ctrl+Z", "keys.undo"],
        ["⇧Enter", "keys.newline"]
      ]

      Item {
        required property var modelData
        width: page.width
        height: Math.max(keyName.implicitHeight, keyText.implicitHeight)

        Text {
          id: keyName
          width: Style.space(130)
          textFormat: Text.PlainText
          text: modelData[0]
          color: root.accent
          font.family: Style.font.family
          font.pixelSize: Style.font.body
        }
        Body {
          id: keyText
          anchors.left: keyName.right
          width: page.width - keyName.width
          text: root.strings.t(modelData[1])
        }
      }
    }

    Heading { text: root.strings.t("guide.jira.title") }
    Body { text: root.strings.t("guide.jira.intro") }

    Body {
      visible: root.jira === null
      color: Commons.Color.urgent
      text: root.strings.t("guide.jira.unavailable")
    }

    Column {
      visible: root.jira !== null
      width: page.width
      spacing: Style.space(4)
      topPadding: Style.space(4)

      Step {
        done: root.check.on
        label: root.strings.t(done ? "guide.jira.on.done" : "guide.jira.step.on")
        command: "omarchy bar set " + root.widget + " jira On"
      }
      Step {
        done: root.check.problems.indexOf("site") < 0
        label: done ? root.strings.t("guide.jira.site.done").arg(root.check.site) : root.strings.t("guide.jira.step.site")
        command: "omarchy bar set " + root.widget + " jiraSite yourcompany.atlassian.net"
      }
      Step {
        done: root.check.problems.indexOf("email") < 0
        label: done ? root.strings.t("guide.jira.email.done").arg(root.check.email) : root.strings.t("guide.jira.step.email")
        command: "omarchy bar set " + root.widget + " jiraEmail you@example.com"
      }
      Step {
        // The file is checked only once Jira is on.
        done: root.check.on && root.tokenState === "" && !root.tokenRefused
        problem: root.tokenRefused || root.tokenState === "owner"
        label: root.tokenRefused ? root.strings.t("guide.jira.token.bad")
          : root.tokenState === "owner" ? root.strings.t("guide.jira.token.owner")
          : root.tokenState === "mode" ? root.strings.t("guide.jira.token.mode")
          : done ? root.strings.t("guide.jira.token.done")
          : root.strings.t("guide.jira.step.token") + " " + root.tokenFile
        command: root.tokenState === "mode" ? "chmod 600 " + root.tokenFile
          : root.tokenState === "owner" ? ""
          : "install -D -m 600 /dev/null " + root.tokenFile + " && $EDITOR " + root.tokenFile
      }
      Step {
        done: root.jira !== null && root.jira.state === "ok"
        problem: root.jira !== null && root.jira.state === "error"
        label: done ? root.strings.t("guide.jira.connected").arg(root.tasksData.jiraAccount ? root.tasksData.jiraAccount.displayName : "")
          : problem ? root.strings.t("jira.error." + root.jira.problem)
          : root.strings.t("guide.jira.step.connect")
      }
    }

    Body {
      visible: root.check.on
      topPadding: Style.space(6)
      color: Util.alpha(root.fg, 0.7)
      font.pixelSize: Style.font.bodySmall
      text: root.strings.t("guide.jira.what").arg(root.check.site || "Jira")
    }

    Heading {
      visible: root.refused.length > 0
      text: root.strings.t("guide.jira.refused")
    }

    Repeater {
      model: root.refused

      Item {
        required property var modelData
        width: page.width
        height: Math.max(discard.height, refusedText.implicitHeight)

        Text {
          id: refusedText
          anchors.left: parent.left
          anchors.right: discard.left
          anchors.rightMargin: Style.space(8)
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          elide: Text.ElideRight
          text: modelData.issueKey + "  " + Model.clock(modelData.seconds) + "  " + Qt.formatDateTime(new Date(modelData.started), Locale.ShortFormat)
          color: root.fg
          font.family: Style.font.family
          font.pixelSize: Style.font.body
        }
        Ui.Button {
          id: discard
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          text: root.strings.t("guide.jira.discard")
          bordered: true
          foreground: root.fg
          onClicked: if (root.store) root.store.apply(Jira.discard(root.tasksData, modelData.id))
        }
      }
    }
  }
}

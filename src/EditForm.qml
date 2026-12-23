import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui as Ui

// Changes an epic or a task in Jira, in a line under its title, which is typed
// where it's shown: its type, who it's for and the fields Jira lets the user
// change.
Column {
  id: root

  required property var draft        // EditDraft.qml
  required property var strings
  property color tint: Commons.Color.accent
  signal cancelled()
  signal done()                      // back to the title
  signal popupOpened(var item)       // a menu dropped down from this item
  signal followed(string url)        // a link to open

  readonly property color fg: Commons.Color.popups.text
  readonly property var form: draft.form

  spacing: Style.space(6)

  function enter() { chips.enter("") }
  Connections {
    target: root.draft
    function onRefused(id) { chips.enter(id) }
  }
  Keys.onEscapePressed: cancelled()

  component Label: Text {
    width: parent ? parent.width : 0
    textFormat: Text.PlainText
    wrapMode: Text.Wrap
    color: Util.alpha(root.fg, 0.65)
    font.family: Style.font.family
    font.pixelSize: Style.font.bodySmall
  }

  IssueChips {
    id: chips
    width: parent.width
    types: root.draft.types.length > 1 ? root.draft.types : []
    current: root.draft.type
    strings: root.strings
    tint: root.tint
    fields: (root.form && root.form.assignable ? [{ id: "assignee", name: root.strings.t("create.assignee"), kind: "user", required: false, options: [] }] : []).concat(root.draft.asked.fields)
    values: root.draft.values
    people: root.draft.people
    wrong: root.draft.wrong
    onPicked: function(id) { root.draft.setType(id) }
    onEdited: function(id, value) { root.draft.setValue(id, value) }
    creator: root.draft.creator
    onDone: root.done()
    onPopupOpened: function(item) { root.popupOpened(item) }
    onFollowed: function(url) { root.followed(url) }

    Ui.Button {
      visible: root.form !== null
      height: Style.space(24)
      text: root.strings.t("edit.save")
      bordered: true
      enabled: !root.draft.busy && root.draft.ready
      opacity: enabled ? 1 : 0.5
      foreground: root.fg
      fontSize: Style.font.bodySmall
      onClicked: root.draft.submit()
    }
    Ui.Button {
      height: Style.space(24)
      text: root.strings.t("setup.cancel")
      foreground: Util.alpha(root.fg, 0.75)
      fontSize: Style.font.bodySmall
      onClicked: root.cancelled()
    }
  }

  // Being read or saved, or why it wasn't.
  Label {
    readonly property string problem: root.draft.problem
    visible: text !== ""
    color: problem !== "" ? Commons.Color.urgent : Util.alpha(root.fg, 0.65)
    text: root.draft.busy && (root.form !== null || root.draft.sending) ? root.strings.t("edit.saving")
      : problem !== "" ? root.strings.t((["denied", "gone", "move", "notMoved", "unsure"].indexOf(problem) >= 0 ? "edit.error." : "create.error.") + problem) + (root.draft.detail ? " " + root.draft.detail : "")
      : root.form === null ? root.strings.t("move.loading") : ""
  }
  // Why it can't have that type here, or that Jira is being asked.
  Label {
    readonly property var creator: root.draft.creator
    readonly property bool asking: root.draft.target === null && (creator === null || creator.problem === "")
    visible: root.draft.retyping && !root.draft.ready
    color: asking ? Util.alpha(root.fg, 0.65) : Commons.Color.urgent
    text: !visible ? "" : root.draft.shuffles ? root.strings.t("edit.type.subtasks")
      : root.draft.asked.blocked.length > 0 ? root.strings.t("edit.type.blocked").arg(root.draft.asked.blocked.join(", "))
      : asking ? root.strings.t("move.loading")
      : root.strings.t("create.error." + creator.problem) + (creator.detail ? " " + creator.detail : "")
  }
  Label {
    visible: root.draft.given
    text: root.strings.t("edit.assignee.other")
  }
}

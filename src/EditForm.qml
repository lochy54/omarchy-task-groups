import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui as Ui

// Changes an epic or a task in Jira, right under it: its type, its title, who
// it's for and the fields Jira lets the user change.
Column {
  id: root

  required property var draft        // EditDraft.qml
  required property var strings
  signal cancelled()
  signal popupOpened(var item)       // a menu dropped down from this item

  readonly property color fg: Commons.Color.popups.text
  readonly property var form: draft.form

  spacing: Style.space(6)

  // Tab stays in the form.
  function step(forward) {
    var from = Window.activeFocusItem
    var next = from ? from.nextItemInFocusChain(forward) : null
    for (var p = next; p; p = p.parent) if (p === root) return next.forceActiveFocus()
    name.forceActiveFocus()
  }
  Keys.onTabPressed: step(true)
  Keys.onBacktabPressed: step(false)
  Keys.onEscapePressed: cancelled()

  component Label: Text {
    width: parent ? parent.width : 0
    textFormat: Text.PlainText
    wrapMode: Text.Wrap
    color: Util.alpha(root.fg, 0.65)
    font.family: Style.font.family
    font.pixelSize: Style.font.bodySmall
  }

  function problemText() {
    var p = draft.problem
    return p === "" ? "" : strings.t((["denied", "gone", "move", "notMoved", "unsure"].indexOf(p) >= 0 ? "edit.error." : "create.error.") + p) + (draft.detail ? " " + draft.detail : "")
  }

  // Still loading, or why there's no form.
  Label {
    visible: root.form === null
    color: root.draft.problem !== "" ? Commons.Color.urgent : Util.alpha(root.fg, 0.65)
    text: root.draft.problem === "" ? root.strings.t("move.loading") : root.problemText()
  }

  TypePicker {
    visible: root.draft.types.length > 1
    width: parent.width
    types: root.draft.types
    current: root.draft.type
    strings: root.strings
    onPicked: function(id) { root.draft.setType(id) }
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

  Column {
    visible: root.form !== null
    width: parent.width
    spacing: Style.space(3)

    Label { text: root.strings.t("create.name") + " *"; color: root.draft.nameWrong ? Commons.Color.urgent : Util.alpha(root.fg, 0.75) }
    Ui.TextField {
      id: name
      width: parent.width
      maximumLength: 255
      foreground: root.fg
      text: root.draft.name
      onAccepted: root.draft.submit()
      onTextEdited: {
        root.draft.name = text
        root.draft.nameWrong = false
      }
      // Ready to type once the form is there. Drawn again, it leaves the focus
      // alone: what was being typed elsewhere mustn't end up here.
      readonly property bool begins: root.draft.fresh && visible
      onBeginsChanged: begin()
      Component.onCompleted: begin()
      function begin() {
        if (!begins) return
        forceActiveFocus()
        Qt.callLater(function() { root.draft.fresh = false })
      }
    }
  }

  FieldForm {
    visible: root.form !== null
    width: parent.width
    columns: width > Style.space(500) ? 3 : 2
    fields: (root.form && root.form.assignable ? [{ id: "assignee", name: root.strings.t("create.assignee"), kind: "user", required: false, options: [] }] : []).concat(root.draft.asked.fields)
    strings: root.strings
    values: root.draft.values
    wrong: root.draft.wrong
    people: root.draft.people
    onEdited: function(id, value) { root.draft.setValue(id, value) }
    onAccepted: root.draft.submit()
    onPopupOpened: function(item) { root.popupOpened(item) }
  }
  Label {
    visible: root.draft.given
    text: root.strings.t("edit.assignee.other")
  }
  Label {
    visible: root.form !== null && root.form.later.length > 0
    text: visible ? root.strings.t("edit.later").arg(root.form.later.join(", ")) : ""
  }

  Row {
    width: parent.width
    spacing: Style.space(4)

    Ui.Button {
      id: go
      visible: root.form !== null
      text: root.strings.t("edit.save")
      bordered: true
      enabled: !root.draft.busy && root.draft.ready
      opacity: enabled ? 1 : 0.5
      foreground: root.fg
      fontSize: Style.font.bodySmall
      onClicked: root.draft.submit()
    }
    Ui.Button {
      text: root.strings.t("setup.cancel")
      foreground: Util.alpha(root.fg, 0.75)
      fontSize: Style.font.bodySmall
      onClicked: root.cancelled()
    }
    Label {
      visible: root.form !== null
      width: parent.width - x
      anchors.verticalCenter: go.verticalCenter
      color: root.draft.wrong.length > 0 || root.draft.problem !== "" ? Commons.Color.urgent : Util.alpha(root.fg, 0.65)
      text: root.draft.wrong.length > 0 ? root.strings.t("create.wrong") : root.draft.busy ? root.strings.t("edit.saving") : root.problemText()
    }
  }
}

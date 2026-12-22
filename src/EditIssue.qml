import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui as Ui
import "Edit.js" as Edit
import "Jira.js" as Jira

// An epic or a task that's in Jira: its title, who it's for and the fields
// Jira lets the user change, or the question before deleting it.
Page {
  id: root

  required property var store
  required property var strings
  property string issueId: ""        // the group's or the task's id here
  property bool deleting: false
  signal closed()

  readonly property var editor: store && store.jira ? store.jira.editor : null
  readonly property var creator: store && store.jira ? store.jira.creator : null
  readonly property var account: store && store.jira ? store.jira.account : null
  readonly property var issue: store && issueId !== "" ? Edit.issueOf(store.data_, issueId) : null
  readonly property var state_: editor && editor.editing && editor.editing.id === issueId ? editor.editing : null
  readonly property var form: state_ ? state_.form : null
  readonly property var removal: editor && editor.removal && editor.removal.id === issueId ? editor.removal : null
  readonly property color fg: Commons.Color.popups.text

  property string assignee: ""
  property var values: ({})
  property var wrong: []
  property bool nameWrong: false
  // Those who can have it, whoever has it now, and nobody.
  readonly property var people: {
    var list = issue && creator ? creator.people[Jira.project(issue.key)] || [] : []
    var more = (form ? form.people : []).filter(function(p) { return !list.some(function(q) { return q.value === p.value }) })
    return more.concat(list)
  }

  function start(id, toDelete) {
    issueId = id
    deleting = toDelete
    contentY = 0
    wrong = []
    nameWrong = false
    forceActiveFocus()
    if (!editor) return
    if (toDelete) editor.askDelete(id)
    else editor.open(id)
  }

  // The form is filled in once, when Jira has answered: a failed save keeps
  // what was typed.
  property var filled: null
  onFormChanged: {
    if (!form || form === filled) return
    filled = form
    name.text = form.name
    assignee = form.assignee
    values = Object.assign({}, form.values)
    name.forceActiveFocus()
  }

  // Deleted, or no longer the user's to see.
  onRemovalChanged: if (deleting && !removal && visible) closed()

  function edit(id, value) {
    var next = Object.assign({}, values)
    next[id] = value
    values = next
    wrong = wrong.filter(function(w) { return w !== id })
  }

  function submit() {
    if (!form || state_.busy) return
    var now = { name: name.text, assignee: assignee, values: values }
    nameWrong = Edit.cleanTitle(name.text) === ""
    if (nameWrong) return name.forceActiveFocus()
    wrong = Edit.wrong(form, now)
    if (wrong.length === 0) editor.save(now)
  }

  function cancel() {
    if (deleting && removal) return editor.cancelDelete()   // closes this page, if it can
    if (editor) editor.close()
    closed()
  }

  function reveal(item) {
    var y = item.mapToItem(contentItem, 0, 0).y
    if (y - contentY + Style.space(300) > height) contentY = Math.max(0, Math.min(contentHeight - height, y - Style.space(24)))
  }

  function step(forward) {
    var from = Window.activeFocusItem
    var next = from ? from.nextItemInFocusChain(forward) : null
    for (var p = next; p; p = p.parent) if (p === root) return next.forceActiveFocus()
    name.forceActiveFocus()
  }
  Keys.onTabPressed: step(true)
  Keys.onBacktabPressed: step(false)
  Keys.onEscapePressed: cancel()

  Connections {
    target: root.editor
    function onEdited(id) { if (root.visible && !root.deleting && id === root.issueId) root.closed() }
  }

  component Label: Text {
    width: parent ? parent.width : 0
    textFormat: Text.PlainText
    wrapMode: Text.Wrap
    color: Util.alpha(root.fg, 0.75)
    font.family: Style.font.family
    font.pixelSize: Style.font.bodySmall
  }

  Heading {
    text: root.issue ? root.strings.t(root.deleting ? "delete.title" : "edit.title").arg(root.issue.key) : ""
    topPadding: Style.space(4)
  }

  AskDelete {
    visible: root.deleting && root.removal !== null
    width: parent.width
    removal: root.removal || { about: null, busy: false, going: false, news: false, problem: "", detail: "" }
    epic: root.issue !== null && root.issue.epic
    strings: root.strings
    onAgreed: root.editor.confirmDelete()
    onCancelled: root.cancel()
  }

  // Still loading, or why there's no form.
  Label {
    visible: !root.deleting && !root.form
    color: root.state_ && root.state_.problem !== "" ? Commons.Color.urgent : Util.alpha(root.fg, 0.65)
    text: !root.state_ || root.state_.problem === "" ? root.strings.t("move.loading") : root.problemText()
  }
  function problemText() {
    var p = state_ ? state_.problem : ""
    return p === "" ? "" : strings.t((p === "denied" || p === "gone" ? "edit.error." : "create.error.") + p) + (state_.detail ? " " + state_.detail : "")
  }

  Column {
    visible: !root.deleting && root.form !== null
    width: parent.width
    spacing: Style.space(6)

    Label { text: root.strings.t("create.name") + " *"; color: root.nameWrong ? Commons.Color.urgent : Util.alpha(root.fg, 0.75) }
    Ui.TextField {
      id: name
      width: parent.width
      maximumLength: 255
      foreground: root.fg
      onAccepted: root.submit()
      onTextEdited: root.nameWrong = false
    }

    Label { visible: root.form !== null && root.form.assignable; text: root.strings.t("create.assignee") }
    Ui.SearchableDropdown {
      visible: root.form !== null && root.form.assignable
      width: parent.width
      showLabel: false
      options: [{ value: "", label: "—" }].concat(root.people)
      value: root.assignee
      onChanged: function(v) { root.assignee = v }
      onPopupOpenChanged: if (popupOpen) root.reveal(this)
    }
    Label {
      visible: root.form !== null && root.account !== null && root.assignee !== root.form.assignee && root.assignee !== root.account.accountId
      color: Util.alpha(root.fg, 0.6)
      text: root.strings.t("edit.assignee.other")
    }

    FieldForm {
      width: parent.width
      fields: root.form ? root.form.fields : []
      strings: root.strings
      values: root.values
      wrong: root.wrong
      people: root.people
      onEdited: function(id, value) { root.edit(id, value) }
      onPopupOpened: function(item) { root.reveal(item) }
    }
    Label {
      visible: root.form !== null && root.form.later.length > 0
      color: Util.alpha(root.fg, 0.6)
      text: visible ? root.strings.t("edit.later").arg(root.form.later.join(", ")) : ""
    }
  }

  Row {
    visible: !root.deleting
    width: parent.width
    topPadding: Style.space(8)
    spacing: Style.space(8)

    Ui.Button {
      id: go
      visible: root.form !== null
      text: root.strings.t("edit.save")
      bordered: true
      selected: true
      enabled: root.state_ !== null && !root.state_.busy
      opacity: enabled ? 1 : 0.5
      foreground: root.fg
      onClicked: root.submit()
    }
    Ui.Button {
      text: root.strings.t("setup.cancel")
      foreground: Util.alpha(root.fg, 0.75)
      onClicked: root.cancel()
    }
    Label {
      visible: root.form !== null
      width: parent.width - x
      anchors.verticalCenter: parent.verticalCenter
      anchors.verticalCenterOffset: Style.space(4)
      color: root.wrong.length > 0 || (root.state_ && root.state_.problem !== "") ? Commons.Color.urgent : Util.alpha(root.fg, 0.65)
      text: root.wrong.length > 0 ? root.strings.t("create.wrong") : root.state_ && root.state_.busy ? root.strings.t("edit.saving") : root.problemText()
    }
  }

  // Room for the last menus to drop down.
  Item { visible: !root.deleting; width: 1; height: Style.space(240) }
}

import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui as Ui
import "Create.js" as Create
import "Model.js" as Model

// A new group, which can also be a new epic in Jira: then it asks for the
// project, who it's for, and whatever Jira's own form asks.
Page {
  id: root

  required property var store
  required property var strings
  signal groupWanted(string name)
  signal epicMade(string groupId)
  signal cancelled()

  readonly property var creator: store && store.jira ? store.jira.creator : null
  readonly property var account: store && store.jira ? store.jira.account || store.data_.jiraAccount : null
  readonly property color fg: Commons.Color.popups.text

  property bool epic: false
  property string project: ""
  property string assignee: ""
  property var values: ({})
  property var wrong: []
  property bool nameWrong: false
  readonly property var meta: creator && project ? creator.metas[project + "/epic"] || null : null
  readonly property var people: creator && project ? creator.people[project] || [] : []
  readonly property var required_: meta ? meta.fields.filter(function(f) { return f.required }) : []
  readonly property var optional: meta ? meta.fields.filter(function(f) { return !f.required }) : []
  readonly property bool full: epic && !!store && store.data_.groups.length >= Model.MAX_GROUPS

  function start() {
    name.text = ""
    epic = false
    values = {}
    wrong = []
    nameWrong = false
    contentY = 0
    name.forceActiveFocus()
  }

  function setEpic(on) {
    epic = on
    if (!on || !creator) return
    assignee = account ? account.accountId : ""
    creator.loadProjects()
    if (project) creator.loadProject(project)
    fillUsual()
  }

  function setProject(key) {
    project = key
    values = {}
    wrong = []
    assignee = account ? account.accountId : ""
    creator.loadProject(key)
  }

  // Jira's usual choices, until the user makes others.
  onMetaChanged: fillUsual()
  function fillUsual() {
    if (!meta) return
    var next = Object.assign({}, values)
    meta.fields.forEach(function(f) { if (f.initial && next[f.id] === undefined) next[f.id] = f.initial })
    values = next
  }
  // One project needs no choosing.
  readonly property var projects: creator ? creator.projects : []
  onProjectsChanged: if (epic && project === "" && projects.length === 1) setProject(projects[0].value)

  function edit(id, value) {
    var next = Object.assign({}, values)
    next[id] = value
    values = next
    wrong = wrong.filter(function(w) { return w !== id })
  }

  function submit() {
    var title = name.text.trim()
    nameWrong = title === ""
    if (nameWrong) return name.forceActiveFocus()
    if (!epic) return groupWanted(title)
    if (!creator || creator.creating || !meta || meta.blocked.length > 0 || full) return
    wrong = Create.wrong(meta.fields, values)
    if (wrong.length > 0) return
    // Only what this form asks, in case the project changed.
    var asked = {}
    meta.fields.forEach(function(f) { if (values[f.id] !== undefined) asked[f.id] = values[f.id] })
    creator.createEpic({ name: title, project: project, assignee: assignee, values: asked }, function(id) { root.epicMade(id) })
  }

  // Makes room below a menu that just opened.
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

  function cancel() {
    if (creator) creator.cancelEpic()
    cancelled()
  }

  component Label: Text {
    width: parent ? parent.width : 0
    textFormat: Text.PlainText
    wrapMode: Text.Wrap
    color: Util.alpha(root.fg, 0.75)
    font.family: Style.font.family
    font.pixelSize: Style.font.bodySmall
  }

  Heading { text: root.strings.t("group.new"); topPadding: Style.space(4) }

  Label { text: root.strings.t("create.name"); color: root.nameWrong ? Commons.Color.urgent : Util.alpha(root.fg, 0.75) }
  Ui.TextField {
    id: name
    width: parent.width
    maximumLength: root.epic ? 255 : 40
    foreground: root.fg
    onAccepted: root.submit()
    onTextEdited: root.nameWrong = false
  }

  Ui.Button {
    text: root.strings.t("create.epic")
    iconText: root.epic ? "󰄲" : "󰄱"
    iconSize: Style.font.title
    leftAlign: true
    foreground: root.epic ? Commons.Color.accent : root.fg
    onClicked: root.setEpic(!root.epic)
  }
  Label {
    color: Util.alpha(root.fg, 0.6)
    text: root.strings.t(root.epic ? "create.epic.on" : "create.epic.off")
  }

  Column {
    visible: root.epic
    width: parent.width
    topPadding: Style.space(6)
    spacing: Style.space(3)

    Label { text: root.strings.t("create.project") + " *" }
    Ui.SearchableDropdown {
      width: parent.width
      showLabel: false
      options: root.projects
      value: root.project
      triggerLabel: root.strings.t("field.choose")
      onChanged: function(v) { root.setProject(v) }
      onPopupOpenChanged: if (popupOpen) root.reveal(this)
    }
  }

  Column {
    visible: root.epic && root.people.length > 0
    width: parent.width
    topPadding: Style.space(2)
    spacing: Style.space(3)

    Label { text: root.strings.t("create.assignee") }
    Ui.SearchableDropdown {
      width: parent.width
      showLabel: false
      options: root.people
      value: root.assignee
      onChanged: function(v) { root.assignee = v }
      onPopupOpenChanged: if (popupOpen) root.reveal(this)
    }
    Label {
      visible: root.account !== null && root.assignee !== root.account.accountId
      color: Util.alpha(root.fg, 0.6)
      text: root.strings.t("create.assignee.other")
    }
  }

  FieldForm {
    visible: root.epic && root.required_.length > 0
    width: parent.width
    topPadding: Style.space(2)
    fields: root.required_
    strings: root.strings
    values: root.values
    wrong: root.wrong
    people: root.people
    creator: root.creator
    onEdited: function(id, value) { root.edit(id, value) }
    onPopupOpened: function(item) { root.reveal(item) }
  }

  Row {
    width: parent.width
    topPadding: Style.space(8)
    spacing: Style.space(8)

    Ui.Button {
      id: go
      text: root.strings.t("create.make")
      bordered: true
      selected: true
      enabled: !root.epic || (root.meta !== null && root.creator !== null && !root.creator.creating)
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
      readonly property string problem: root.creator ? root.creator.problem : ""
      readonly property bool bad: problem !== "" || root.full || root.wrong.length > 0 || (root.meta !== null && root.meta.blocked.length > 0)
      visible: root.epic
      width: parent.width - x
      anchors.verticalCenter: go.verticalCenter
      color: bad ? Commons.Color.urgent : Util.alpha(root.fg, 0.65)
      text: root.full ? root.strings.t("create.error.full")
        : root.meta && root.meta.blocked.length > 0 ? root.strings.t("create.blocked").arg(root.meta.blocked.join(", "))
        : root.wrong.length > 0 ? root.strings.t("create.wrong")
        : problem !== "" ? root.strings.t("create.error." + problem) + (root.creator.detail ? " " + root.creator.detail : "")
        : root.creator && root.creator.creating ? root.strings.t("create.creating")
        : root.creator && root.creator.waiting > 0 ? root.strings.t("move.loading") : ""
    }
  }

  // What Jira can do without comes after the button.
  Label {
    visible: root.epic && root.optional.length > 0
    topPadding: Style.space(12)
    font.bold: true
    text: root.strings.t("create.optional")
  }
  FieldForm {
    visible: root.epic && root.optional.length > 0
    width: parent.width
    fields: root.optional
    strings: root.strings
    values: root.values
    wrong: root.wrong
    people: root.people
    creator: root.creator
    onEdited: function(id, value) { root.edit(id, value) }
    onPopupOpened: function(item) { root.reveal(item) }
  }
  Label {
    visible: root.epic && root.meta !== null && root.meta.later.length > 0
    color: Util.alpha(root.fg, 0.6)
    text: visible ? root.strings.t("create.later").arg(root.meta.later.join(", ")) : ""
  }

  // Room for the last menus to drop down.
  Item { visible: root.epic; width: 1; height: Style.space(240) }
}

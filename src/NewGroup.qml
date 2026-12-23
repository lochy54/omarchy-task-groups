import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui as Ui
import "Create.js" as Create
import "Model.js" as Model

// A new group, in a line under its name, which is typed where the page's title
// is. It can also be a new epic in Jira: then it asks for the project, who it's
// for, and whatever Jira's own form asks.
Column {
  id: root

  required property var store
  required property var strings
  signal groupWanted(string name)
  signal epicMade(string groupId)
  signal cancelled()
  signal done()                      // back to the name
  signal popupOpened(var item)       // a menu dropped down from this item
  signal followed(string url)        // a link to open

  readonly property var creator: store && store.jira ? store.jira.creator : null
  readonly property var account: store && store.jira ? store.jira.account || store.data_.jiraAccount : null
  readonly property color fg: Commons.Color.popups.text

  property string name: ""
  property bool epic: false
  property string project: ""
  property string assignee: ""
  property var values: ({})
  property var wrong: []
  property bool nameWrong: false
  readonly property bool filled: name.trim() !== ""
  readonly property var meta: creator && project ? creator.metas[project + "/epic"] || null : null
  readonly property var people: creator && project ? creator.people[project] || [] : []
  readonly property bool full: epic && !!store && store.data_.groups.length >= Model.MAX_GROUPS
  // Everything it asks, the project and who it's for first.
  readonly property var fields: !epic ? [] : [{ id: "project", name: strings.t("create.project"), kind: "one", required: true, options: projects }]
    .concat(people.length > 0 ? [{ id: "assignee", name: strings.t("create.assignee"), kind: "user", required: false, options: [] }] : [])
    .concat(meta ? meta.fields : [])

  function clear() {
    name = ""
    epic = false
    values = {}
    wrong = []
    nameWrong = false
  }

  function setName(text) {
    name = text
    nameWrong = false
  }

  function setEpic(on) {
    epic = on
    if (!on) name = name.slice(0, 40)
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
    if (key) creator.loadProject(key)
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
    wrong = wrong.filter(function(w) { return w !== id })
    if (id === "project") return setProject(value)
    if (id === "assignee") return assignee = value
    var next = Object.assign({}, values)
    next[id] = value
    values = next
  }

  function submit() {
    var title = name.trim()
    nameWrong = title === ""
    if (nameWrong) return done()
    if (!epic) return groupWanted(title)
    if (!creator || creator.creating || full) return
    if (project === "") wrong = ["project"]
    else if (!meta || meta.blocked.length > 0) return
    else wrong = Create.wrong(meta.fields, values)
    if (wrong.length > 0) return chips.enter(wrong[0])
    // Only what this form asks, in case the project changed.
    var asked = {}
    meta.fields.forEach(function(f) { if (values[f.id] !== undefined) asked[f.id] = values[f.id] })
    creator.createEpic({ name: title, project: project, assignee: assignee, values: asked }, function(id) { root.epicMade(id) })
  }

  function enter() { chips.enter("") }
  function cancel() {
    if (creator) creator.cancelEpic()
    clear()
    cancelled()
  }
  Keys.onEscapePressed: cancel()

  spacing: Style.space(6)

  component Label: Text {
    width: parent ? parent.width : 0
    textFormat: Text.PlainText
    wrapMode: Text.Wrap
    color: Util.alpha(root.fg, 0.6)
    font.family: Style.font.family
    font.pixelSize: Style.font.bodySmall
  }

  Ui.Button {
    text: root.strings.t("create.epic")
    iconText: root.epic ? "󰄲" : "󰄱"
    iconSize: Style.font.title
    leftAlign: true
    foreground: root.epic ? Commons.Color.accent : root.fg
    onClicked: {
      root.setEpic(!root.epic)
      root.done()
    }
  }

  IssueChips {
    id: chips
    width: parent.width
    types: []
    current: ""
    strings: root.strings
    creator: root.creator
    fields: root.fields
    values: Object.assign({ project: root.project, assignee: root.assignee }, root.values)
    people: root.people
    wrong: root.wrong
    onEdited: function(id, value) { root.edit(id, value) }
    onDone: root.done()
    onPopupOpened: function(item) { root.popupOpened(item) }
    onFollowed: function(url) { root.followed(url) }

    Ui.Button {
      height: Style.space(24)
      text: root.strings.t("create.make")
      bordered: true
      enabled: !root.epic || (root.creator !== null && !root.creator.creating)
      opacity: enabled ? 1 : 0.5
      foreground: root.fg
      fontSize: Style.font.bodySmall
      onClicked: root.submit()
    }
    Ui.Button {
      height: Style.space(24)
      text: root.strings.t("setup.cancel")
      foreground: Util.alpha(root.fg, 0.75)
      fontSize: Style.font.bodySmall
      onClicked: root.cancel()
    }
  }

  // What it's about, how it's going, or why it can't be made.
  Label {
    readonly property string problem: root.epic && root.creator ? root.creator.problem : ""
    readonly property bool blocked: root.epic && root.meta !== null && root.meta.blocked.length > 0
    color: root.full || blocked || problem !== "" ? Commons.Color.urgent : Util.alpha(root.fg, 0.6)
    text: !root.epic ? root.strings.t("create.epic.off")
      : root.full ? root.strings.t("create.error.full")
      : blocked ? root.strings.t("create.blocked").arg(root.meta.blocked.join(", "))
      : problem !== "" ? root.strings.t("create.error." + problem) + (root.creator.detail ? " " + root.creator.detail : "")
      : root.creator && root.creator.creating ? root.strings.t("create.creating")
      : root.creator && root.creator.waiting > 0 ? root.strings.t("move.loading")
      : root.strings.t("create.epic.on")
  }
  Label {
    visible: root.epic && root.account !== null && root.people.length > 0 && root.assignee !== root.account.accountId
    text: root.strings.t("create.assignee.other")
  }
}

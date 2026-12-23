import QtQuick
import "Create.js" as Create
import "Edit.js" as Edit
import "Jira.js" as Jira

// The epic or the task from Jira being edited, and what the user has put in so
// far. It's kept here because the list, and with it the row the form is under,
// is drawn again whenever a task changes.
Item {
  id: root
  visible: false

  required property var store
  property string issueId: ""        // the group's or the task's id here, or "" for none
  signal closed()
  signal refused(string fieldId)     // not saved: this field isn't filled in right

  readonly property var editor: store && store.jira ? store.jira.editor : null
  readonly property var creator: store && store.jira ? store.jira.creator : null
  readonly property var account: store && store.jira ? store.jira.account : null
  readonly property var issue: store && issueId !== "" ? Edit.issueOf(store.data_, issueId) : null
  // See JiraEdit.qml: null once it's saved.
  readonly property var progress: editor && editor.editing && editor.editing.id === issueId ? editor.editing : null
  readonly property var form: progress ? progress.form : null
  readonly property bool busy: progress !== null && progress.busy
  readonly property string problem: progress ? progress.problem : ""
  readonly property string detail: progress ? progress.detail : ""

  property string name: ""
  property string type: ""
  property var values: ({})          // by field id, and who it's for under "assignee"
  property var wrong: []
  property bool nameWrong: false
  property bool renamed: false       // the name isn't Jira's any more: it was typed in
  property bool fresh: false         // just opened: the title takes the focus
  property bool sending: false       // Enter came before the form did

  // Those who can have it, and whoever has it now.
  readonly property string project: issue ? Jira.project(issue.key) : ""
  readonly property var people: {
    var list = creator && project ? creator.people[project] || [] : []
    return (form ? form.people : []).filter(function(p) { return !list.some(function(q) { return q.value === p.value }) }).concat(list)
  }
  readonly property bool given: form !== null && account !== null && values.assignee !== form.assignee && values.assignee !== account.accountId

  // The types it can have: those Jira changes it to in an edit, and the rest of
  // the project's.
  readonly property var types: {
    if (!form || form.kind === "") return []
    var easy = Create.types(form.swaps, form.kind), all = creator ? creator.types[project + "/" + form.kind] || [] : []
    return all.concat(easy.filter(function(t) { return !all.some(function(o) { return o.id === t.id }) }))
  }
  readonly property bool retyping: form !== null && type !== form.type
  // What Jira asks for another type, null until it has said.
  readonly property var target: retyping && creator ? creator.metas[creator.metaKey(project, form.kind, type)] || null : null
  readonly property var asked: form ? Edit.asks(form, target) : { fields: [], blocked: [] }
  // Moving it would give its subtasks any of the project's subtask types.
  readonly property bool shuffles: retyping && form.subtasks > 0 && !form.swaps.some(function(t) { return String(t.id) === root.type })
    && creator !== null && (creator.types[project + "/subtask"] || []).length > 1
  readonly property bool ready: form !== null && (!retyping || (target !== null && asked.blocked.length === 0 && !shuffles))

  // Closing it would lose something.
  readonly property bool dirty: issueId !== "" && (form === null ? renamed : Edit.dirty(form, { name: name, type: type, assignee: values.assignee, values: values }))

  function open(id) {
    if (!editor) return
    filled = null
    wrong = []
    nameWrong = false
    renamed = false
    sending = false
    var it = Edit.issueOf(store.data_, id)
    name = it ? it.title : ""
    type = ""
    values = {}
    fresh = true
    issueId = id       // last: the title shows with what is set above
    editor.open(id)
  }

  function close() {
    if (issueId === "") return
    issueId = ""
    filled = null
    if (editor) editor.close()
  }

  // Filled in once, when Jira has answered: a failed save keeps what was typed.
  property var filled: null
  onFormChanged: {
    if (!form || form === filled) return
    filled = form
    if (!renamed) name = form.name
    type = form.type
    values = Object.assign({ assignee: form.assignee }, form.values)
    if (!sending) return
    sending = false
    submit()
  }
  onProblemChanged: if (problem !== "") sending = false

  function setName(text) {
    if (text === name) return
    name = text
    renamed = true
    nameWrong = false
  }

  function setType(id) {
    if (busy) return
    type = id
    wrong = []
    if (!retyping || !creator) return
    creator.problem = ""
    creator.needTaskMeta(project, form.kind, id)
  }

  function setValue(id, value) {
    var next = Object.assign({}, values)
    next[id] = value
    values = next
    wrong = wrong.filter(function(w) { return w !== id })
  }

  function submit() {
    if (form === null && busy) sending = true
    if (!ready || busy) return
    nameWrong = Edit.cleanTitle(name) === ""
    var now = { name: name, assignee: values.assignee, values: values, type: type }
    wrong = Edit.wrong(form, now).concat(target ? Edit.missing(asked.fields, values) : [])
    if (!nameWrong && wrong.length === 0) editor.save(now, target)
    else if (!nameWrong) refused(wrong[0])
  }

  Connections {
    target: root.editor
    function onEdited(id) {
      if (id !== root.issueId) return
      root.issueId = ""
      root.closed()
    }
  }
}

import QtQuick
import "Create.js" as Create
import "Edit.js" as Edit
import "Model.js" as Model
import "Phone.js" as Phone

// What a phone does that needs Jira's answer meanwhile: the fields of a new
// task or epic, editing, deleting, picking a status. The phone says which and
// what's filled in; this answers with what the form shows, again each time that
// changes. It works on the same pieces as the panel, but not on the panel's own
// form. One talk at a time: a new one ends the one before.
Item {
  id: root
  visible: false

  required property var phone        // Phone.qml
  readonly property var store: phone.store
  readonly property var jira: store.jira
  readonly property var data_: store.data_
  readonly property var creator: jira ? jira.farCreator : null
  readonly property var editor: jira ? jira.farEditor : null

  property var talk: null            // as the phone last said it: see Phone.talk()
  property string pass: ""
  property bool finished: false      // saved, made or gone: the phone closes its form
  property bool begun: false
  property var wrong: []             // fields not filled in right
  property int aboutNumber: 0        // goes up when what would be deleted changes
  property double number: 0
  property double heardAt: 0

  readonly property var said: talk || blank
  readonly property var blank: ({ q: "", what: "", id: "", place: "", project: "", type: "", seek: null })
  readonly property string what: said.what
  readonly property bool usable: jira !== null && jira.state !== "off" && jira.state !== "setup"

  function heard(message) {
    var said = Phone.talk(message)
    if (!said) return
    heardAt = Date.now()
    if (!talk || talk.q !== said.q) {
      // One this computer knows nothing of, after a restart or once it's over.
      if (said.step !== 1 || said.act === "close") return said.act === "close" ? undefined : phone.say({ answer: { q: said.q, k: count(), step: said.step, lost: true } })
      end()
      begin(said)
    } else if (said.step > talk.step) {
      if (said.pass !== pass) return
      var before = talk
      talk = said
      if (said.act === "close") return end()
      carryOn(before)
    }
    tell(true)
  }

  function count() { return number = Math.max(Date.now(), number + 1) }

  function begin(said) {
    pass = Model.newId()
    finished = false
    wrong = []
    aboutNumber = 0
    talk = said
    if (!usable) return
    creator.problem = ""
    creator.detail = ""
    if (what === "new" && said.place === "") creator.loadProjects()
    else if (what === "edit") Edit.issueOf(data_, said.id) ? draft.open(said.id) : finished = true
    else if (what === "delete") askDelete()
    else if (what === "status") jira.changeStatus(said.id, null)
    else if (what === "epic") {
      creator.loadProjects()
      if (project) creator.loadProject(project)
    }
    begun = true
    learn()
  }

  function carryOn(before) {
    if (!usable || finished) return
    wrong = []
    if (what === "epic" && talk.project && talk.project !== before.project) creator.loadProject(talk.project)
    if (what === "edit" && draft.form && talk.type) draft.setType(talk.type)
    if (talk.seek && creator && (!before.seek || before.seek.field !== talk.seek.field || before.seek.text !== talk.seek.text)
      && fields.some(function(f) { return f.id === talk.seek.field && f.kind === "words" })) creator.needWords(talk.seek.field, talk.seek.text)
    if (talk.act === "save" && what === "edit") save()
    else if (talk.act === "make" && what === "epic") makeEpic()
    else if (talk.act === "delete" && what === "delete") {
      // Yes to the question shown on the phone, not to another.
      if (editor.removal && talk.about === aboutNumber) editor.confirmDelete()
    } else if (talk.act === "pick" && what === "status") {
      var option = change ? Model.find(change.options, talk.option) : null
      if (option && !change.busy) jira.changeStatus(talk.id, option)
    }
  }

  function end() {
    if (!talk) return
    begun = false
    if (draft.issueId !== "") draft.close()
    if (what === "delete" && editor) editor.cancelDelete()
    if (what === "epic" && creator) creator.cancelEpic()
    if (what === "status" && change && !change.busy) jira.closeChange()
    talk = null
  }
  // A phone that went away without a word.
  Timer {
    interval: 30000
    repeat: true
    running: root.talk !== null
    onTriggered: if (Date.now() - root.heardAt > 120000 && !root.answer.busy) root.end()
  }

  // ---- a new task, and one Jira wants more about

  readonly property var waiting: what === "fix" ? Model.find(data_.tasks, said.id) : null
  readonly property var stuck: waiting && waiting.create && waiting.create.problem !== "" ? waiting : null
  readonly property string loose: what === "new" && creator ? Model.looseProject(data_, creator.projects, said.project) : ""
  readonly property var makes: {
    if (what === "new") return Phone.makes(data_, said.place, loose)
    var place = stuck ? Create.placeOf(data_, stuck) : null
    return place && place.project ? { project: place.project, kind: place.kind } : null
  }
  readonly property var types: makes && creator ? creator.types[makes.project + "/" + makes.kind] || [] : []
  readonly property string type: stuck ? Create.pickOf(stuck, makes ? makes.project : "", makes ? makes.kind : "")
    : (Model.find(types, said.type) || types[0] || { id: "" }).id
  // Nothing to ask about until the type is known, unless it's the usual one.
  readonly property string metaKey: makes && creator && (type !== "" || stuck) ? creator.metaKey(makes.project, makes.kind, type) : ""
  readonly property var meta: metaKey && creator ? creator.metas[metaKey] || null : null
  onMakesChanged: if (begun) Qt.callLater(learn)
  onMetaKeyChanged: if (begun) Qt.callLater(learn)
  function learn() {
    if (!makes || !usable) return
    if (what === "new") creator.needTypes(makes.project)
    if (metaKey && (what === "new" || stuck.create.problem === "fields")) creator.needTaskMeta(makes.project, makes.kind, type)
  }

  // ---- editing

  EditDraft {
    id: draft
    store: root.store
    editor: root.editor
    creator: root.creator
    onClosed: root.finished = true
  }

  function save() {
    if (!draft.ready || draft.busy) return
    if (talk.name !== null) draft.setName(talk.name)
    Object.keys(talk.values).forEach(function(id) {
      if (id === "assignee" || fields.some(function(f) { return f.id === id })) draft.setValue(id, talk.values[id])
    })
    draft.submit()
  }

  // ---- deleting

  readonly property var removal: what === "delete" && editor && editor.removal && editor.removal.id === said.id ? editor.removal : null
  readonly property string aboutText: removal && removal.about ? JSON.stringify(removal.about) : ""
  onAboutTextChanged: if (aboutText !== "") aboutNumber++
  property bool ours: false          // that question was asked
  function askDelete() {
    ours = false
    if (!Edit.issueOf(data_, said.id)) return finished = true
    editor.askDelete(said.id)
    ours = editor.removal !== null && editor.removal.id === said.id
  }
  Connections {
    target: root.editor
    function onRemovalChanged() {
      if (!root.begun || root.what !== "delete" || root.editor.removal !== null) return
      // One from before was still on its way.
      if (root.ours) root.finished = true
      else Qt.callLater(root.askDelete)
    }
  }

  // ---- a status

  readonly property var change: what === "status" && jira && jira.change && jira.change.taskId === said.id ? jira.change : null
  readonly property bool moving: what === "status" && jira !== null && jira.moving(said.id)

  // ---- a new epic

  readonly property string project: what !== "epic" ? "" : said.project || (creator && creator.projects.length === 1 ? creator.projects[0].value : "")
  onProjectChanged: if (begun && project && !said.project) creator.loadProject(project)
  readonly property var epicMeta: project && creator ? creator.metas[project + "/epic"] || null : null

  function makeEpic() {
    if (!epicMeta || creator.creating || epicMeta.blocked.length > 0) return
    if (data_.groups.length >= Model.MAX_GROUPS) return creator.problem = "full"
    var asked = {}
    epicMeta.fields.forEach(function(f) { if (talk.values[f.id] !== undefined) asked[f.id] = talk.values[f.id] })
    wrong = (talk.name ? [] : ["name"]).concat(Create.wrong(epicMeta.fields, asked))
    if (wrong.length > 0) return
    var made = talk.q
    creator.createEpic({ name: talk.name, project: project, assignee: talk.values.assignee || jira.account.accountId, values: asked }, function() {
      if (root.talk && root.talk.q === made) root.finished = true
    })
  }

  // ---- the answer

  // The fields the form asks, all their choices included.
  readonly property var fields: {
    if (what === "new") return meta ? Create.quick(meta.fields) : []
    if (what === "fix") return meta && stuck && stuck.create.problem === "fields" ? meta.fields.filter(function(f) { return f.required }) : []
    if (what === "epic") return epicMeta ? person.concat(epicMeta.fields) : []
    if (what === "edit") return draft.form ? (draft.form.assignable ? person : []).concat(draft.asked.fields) : []
    return []
  }
  readonly property var person: [{ id: "assignee", name: "", kind: "user", required: false, options: [] }]
  readonly property var people: {
    if (what === "edit") return draft.people
    var at = what === "epic" ? project : makes ? makes.project : ""
    return at && creator ? creator.people[at] || [] : []
  }

  readonly property var answer: {
    if (!talk) return {}
    if (!usable) return { problem: "setup", busy: false }
    var out = { busy: false, problem: "", detail: "" }, held = {}
    if (finished) return { done: true, busy: false }
    function creating() {
      out.problem = creator.problem
      out.detail = creator.detail
    }
    if (what === "new") {
      creating()
      if (said.place === "") {
        out.projects = Phone.some(creator.projects, [loose], Phone.MANY)
        out.manyProjects = creator.projects.length > Phone.MANY
      }
      if (makes) {
        out.project = makes.project
        out.kind = makes.kind
        out.types = types
        out.type = type
        // What's typed waits for the fields, unless Jira doesn't say.
        out.ready = meta !== null
        var group = Model.find(data_.groups, said.place)
        if (meta) held = Object.assign(Create.startOf(meta, jira.creator.answers[metaKey]), group && group.jira ? group.jira.fill : null)
      } else out.local = true
      out.busy = creator.waiting > 0
    } else if (what === "fix") {
      if (!stuck) return { done: true, busy: false }
      out.why = stuck.create.problem
      out.detail = stuck.create.detail
      out.problem = creator.problem
      out.ready = out.why !== "fields" || meta !== null
      out.busy = !out.ready && creator.problem === ""
      held = Object.assign({}, jira.creator.answers[metaKey], Create.filled(data_, stuck))
    } else if (what === "edit") {
      out.busy = draft.busy
      out.saving = draft.busy && draft.form !== null
      out.problem = draft.problem
      out.detail = draft.detail
      if (draft.form) {
        if (phone.codes) out.hidden = true
        else out.name = draft.form.name
        out.types = draft.types.length > 1 ? draft.types : []
        out.type = draft.type
        out.ready = draft.ready
        out.blocked = draft.asked.blocked
        out.shuffles = draft.shuffles
        if (draft.retyping && draft.target === null && out.problem === "") creating()
        held = draft.values
        out.wrong = (draft.nameWrong ? ["name"] : []).concat(draft.wrong)
      }
    } else if (what === "delete") {
      if (!removal) return { busy: true }
      out = { busy: removal.busy, going: removal.going, news: removal.news, problem: removal.problem, detail: removal.detail, about: null }
      if (removal.about) {
        var issue = Edit.issueOf(data_, said.id)
        out.about = Object.assign({}, removal.about, { number: aboutNumber, epic: issue !== null && issue.epic, subtasks: removal.about.subtasks.slice(0, 6), many: removal.about.subtasks.length })
        if (phone.codes) out.about.title = ""
      }
      return out
    } else if (what === "status") {
      if (moving || (change && change.busy)) return { busy: true, options: [] }
      if (!change) return { done: true, busy: false }
      out.problem = change.problem
      out.options = change.options.slice(0, 30).map(function(o) { return { id: String(o.id), name: Model.cleanLine(o.name, 60) } })
      return out
    } else {
      creating()
      out.projects = Phone.some(creator.projects, [project], Phone.MANY)
      out.manyProjects = creator.projects.length > Phone.MANY
      out.project = project
      out.busy = creator.creating || creator.waiting > 0
      out.saving = creator.creating
      out.ready = epicMeta !== null
      out.blocked = epicMeta ? epicMeta.blocked : []
      out.wrong = wrong
      if (epicMeta) held = Object.assign({ assignee: jira.account ? jira.account.accountId : "" }, Create.startOf(epicMeta, {}))
    }
    Object.assign(out, Phone.form(fields, held, people, phone.codes && what !== "new"))
    if (said.seek) {
      var words = creator.words[creator.wordsKey(said.seek.field, said.seek.text)]
      var known = creator.words[creator.wordsKey(said.seek.field, "")] || []
      known = (words || []).concat(known.filter(function(w) { return (words || []).indexOf(w) < 0 }))
      out.found = said.seek.field === "project" ? Phone.sought(said.seek, [], creator.projects, []) : Phone.sought(said.seek, fields, people, known)
      out.found.waits = words === undefined && fields.some(function(f) { return f.id === said.seek.field && f.kind === "words" })
    }
    return out
  }
  onAnswerChanged: if (talk && !soon.running) soon.start()
  Timer { id: soon; interval: 80; onTriggered: root.tell(false) }

  property string told: ""
  function tell(again) {
    if (!talk) return
    var text = JSON.stringify(answer) + talk.q + talk.step
    if (!again && text === told) return
    told = text
    phone.say({ answer: Object.assign({ q: talk.q, k: count(), step: talk.step, pass: pass }, answer) })
  }
}

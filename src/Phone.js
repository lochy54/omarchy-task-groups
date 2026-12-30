.import "Model.js" as Model
.import "Create.js" as Create

// What the phone is shown, and what its commands do, with no I/O. Phone.qml
// does the talking.

var PAGE = "https://lochy54.github.io/task-groups-phone-test/app/"
// The page uses the same ones.
var RELAYS = ["wss://nos.lol", "wss://relay.primal.net", "wss://relay.snort.social", "wss://nostr.mom"]
var MAX_SHOWN = 200          // tasks
var MAX_DONE = 60
var MAX_SIZE = 40000         // bytes, so that every relay takes it
var LATE = 8 * 86400000      // a command older than this isn't carried out
var ID = /^[A-Za-z0-9_-]{8,40}$/

function project(key) { return key.slice(0, key.lastIndexOf("-")) }

// The tasks not done yet, each followed by its subtasks, the running one first.
function open(data) {
  var out = []
  function add(t) { if (t.status !== "done" && !Model.holder(t)) out.push(t) }
  data.groups.concat([{ id: "" }]).forEach(function(g) {
    data.tasks.forEach(function(t) {
      if (t.groupId !== g.id || t.parentId) return
      add(t)
      Model.childrenOf(data, t.id).forEach(add)
    })
  })
  var now = Model.runningTask(data)
  return now ? [now].concat(out.filter(function(t) { return t !== now })) : out
}

// How: { codes, colors, types, choose, trouble, bad }.
//   codes    show only the key of what's in Jira, never its title
//   colors   a colour by group id
//   types    the types a project has, by "<project>/task" or "/subtask"
//   choose   a status to pick: { task, options }, see Jira.qml's change
//   trouble  the id of a task whose status Jira didn't change
//   bad      what's wrong with Jira, for a line that says so
function shown(how, title, jira, max) { return how.codes && jira ? "" : Model.clean(title, max) }

function seenOf(data) { return (data.phone || []).slice(-100).map(function(s) { return [s.id, s.how] }) }

function view(data, how) {
  var types = {}, account = data.jiraAccount
  function typesAt(where) {
    var all = (how.types || {})[where] || []
    if (all.length > 0 && !types[where]) types[where] = all.slice(0, 12).map(function(t) { return { id: t.id, name: t.name, look: t.look } })
  }
  function typesOf(p) {
    typesAt(p + "/task")
    typesAt(p + "/subtask")
  }
  var groups = data.groups.map(function(g) {
    var out = { id: g.id, name: shown(how, g.name, g.jira, 120) || g.jira.key, color: how.colors[g.id] || "", size: data.tasks.filter(function(t) { return t.groupId === g.id }).length }
    if (g.jira) {
      out.key = g.jira.key
      out.project = project(g.jira.key)
      typesOf(out.project)
    }
    return out
  })
  var usual = account ? Model.usualProject(data) : ""
  if (usual) typesOf(usual)
  var all = open(data), tasks = all.slice(0, MAX_SHOWN).map(function(t) {
    // One about to be made in Jira is as good as there.
    var type = Model.typeOf(t), parent = Model.parentOf(data, t), kids = Model.childrenOf(data, t.id).length
    var out = { id: t.id, title: shown(how, t.title, t.jira || t.create, Model.MAX_TEXT), group: t.groupId, ms: t.timeSpentSeconds * 1000 }
    if (t.jira) {
      out.key = t.jira.key
      if (t.jira.step) out.step = t.jira.step
    } else if (t.status === "in_progress") out.doing = true
    if (type) out.look = type.look
    if (t.timer.isRunning) out.since = Date.parse(t.timer.lastStartedAt)
    if (kids > 0) out.kids = kids
    if (parent) out.under = parent.status !== "done" && !Model.holder(parent) ? parent.id : ""
    if (parent && !out.under) out.of = shown(how, parent.title, parent.jira || parent.create, 120) || (parent.jira ? parent.jira.key : "")
    if (Model.logs(data, t)) out.logs = true
    if (t.comment && out.logs && !how.codes) out.comment = t.comment
    if (t.create) out.make = t.create.problem ? "stuck" : "wait"
    if (how.trouble === t.id) out.trouble = true
    return out
  })
  var out = { groups: groups, tasks: tasks, types: types, seen: seenOf(data), more: all.length - tasks.length, jira: account !== null }
  if (usual) out.usual = usual
  if (account && account.site) out.site = account.site
  if (how.bad) out.bad = how.bad
  if (how.choose && Model.find(data.tasks, how.choose.task))
    out.choose = { task: how.choose.task, options: how.choose.options.slice(0, 20).map(function(o) { return { id: String(o.id), name: Model.cleanLine(o.name, 60) } }) }
  while (tasks.length > 1 && Model.byteLength(JSON.stringify(out)) > MAX_SIZE) {
    tasks.splice(Math.max(1, tasks.length - 10))
    out.more = all.length - tasks.length
  }
  return out
}

// What's looked at less: the tasks done last, and the notes.
function rest(data, how) {
  var done = Model.tasksIn(data, "all", "done"), notes = data.notes
  var out = { done: done.slice(0, MAX_DONE).map(function(t) {
    var parent = Model.parentOf(data, t), kids = Model.childrenOf(data, t.id).length, type = Model.typeOf(t)
    var x = { id: t.id, title: shown(how, t.title, t.jira || t.create, Model.MAX_TEXT), group: t.groupId, ms: t.timeSpentSeconds * 1000 }
    if (t.completedAt) x.at = Date.parse(t.completedAt)
    if (t.jira) x.key = t.jira.key
    if (t.jira && t.jira.step) x.step = t.jira.step
    if (type) x.look = type.look
    if (kids > 0) x.kids = kids
    if (parent) x.of = shown(how, parent.title, parent.jira || parent.create, 120) || (parent.jira ? parent.jira.key : "")
    return x
  }), notes: [], moreDone: 0, moreNotes: 0 }
  while (out.done.length > 0 && Model.byteLength(JSON.stringify(out)) > MAX_SIZE / 2) out.done.splice(Math.max(0, out.done.length - 5))
  out.moreDone = done.length - out.done.length
  var size = Model.byteLength(JSON.stringify(out)) + 20
  notes.every(function(n) {
    var x = { id: n.id, text: n.text, at: Date.parse(n.createdAt) || 0 }
    size += Model.byteLength(JSON.stringify(x)) + 1
    if (size <= MAX_SIZE) out.notes.push(x)
    return size <= MAX_SIZE
  })
  out.moreNotes = notes.length - out.notes.length
  return out
}

function known(data, id) { return (data.phone || []).some(function(s) { return s.id === id }) }

var ACTS = ["start", "stop", "done", "add", "status", "todo", "rename", "move", "delete", "comment", "note", "group", "retry", "keep"]

// Values for Jira's fields, by field id: a text or a list of choices. Empty
// ones stay: they were emptied. null when there are none.
function values(raw, max) {
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) return null
  var out = {}
  Object.keys(raw).slice(0, 60).forEach(function(k) {
    var v = raw[k]
    if (!Model.FILL_KEY.test(k)) return
    if (Array.isArray(v)) out[k] = v.filter(function(x) { return typeof x === "string" && Model.FILL_VALUE.test(x) }).slice(0, 50)
    else if (typeof v === "string") out[k] = v.slice(0, max)
  })
  return out
}

// A command as it came from the phone, or null if it's none. task: what it's
// about, which may be a group or a note too. place: where it goes, a group's id,
// a task's, or "". told: how many tasks the phone said would be deleted along.
function clean(c) {
  if (!c || typeof c !== "object" || typeof c.id !== "string" || !ID.test(c.id) || !Number.isFinite(c.at) || ACTS.indexOf(c["do"]) < 0) return null
  return { id: c.id, "do": c["do"], at: c.at, after: typeof c.after === "string" && ID.test(c.after) ? c.after : "", task: Model.cleanId(c.task), place: Model.cleanId(c.place),
    title: Model.cleanLine(c.title, 255), text: Model.clean(c.text, Model.MAX_TEXT), comment: Model.cleanLine(c.comment, Model.MAX_COMMENT), option: Model.cleanId(c.option),
    type: c.type && typeof c.type === "object" ? { id: String(c.type.id), name: Model.cleanLine(c.type.name, 60), look: String(c.type.look) } : null,
    project: Model.cleanProject(c.project), fill: values(c.fill, Model.MAX_COMMENT), jira: c.jira === true, told: Number.isInteger(c.told) ? c.told : 0 }
}

// Which of the commands waiting is next: the one pressed first. One that came
// before the one pressed before it waits for that, but not for ever. Relays
// send what they kept newest first.
// waiting: [{ c, since }]. -1 for none yet.
function next(data, waiting, nowMs) {
  var at = -1
  waiting.forEach(function(w, i) {
    if (w.c.after && !known(data, w.c.after) && nowMs - w.since < 10000) return
    if (at < 0 || w.c.at < waiting[at].c.at) at = i
  })
  return at
}

// What a new task is made as in Jira, by where it goes: { project, kind }, or
// null when it stays here. loose: the project, for one in no group.
function makes(data, place, loose) {
  if (place === "") return loose ? { project: loose, kind: "task" } : null
  var group = Model.find(data.groups, place), task = group ? null : Model.find(data.tasks, place)
  if (group) return group.jira ? { project: project(group.jira.key), kind: "task" } : null
  task = task && (Model.parentOf(data, task) || task)
  if (!task || (!task.jira && !task.create)) return null
  var at = Model.projectOf(data, task)
  return at ? { project: at, kind: "subtask" } : null
}

// Carries out a command, once. Gives { data, how, move }: data as it is after,
// with the command noted in it; how it went, "ok" or why not; and the status to
// ask Jira for, { id, want }, or null.
//   gone  it isn't here, or the task is done   idle   nothing to do
//   late  too old, or a timer started since is running
//   more  deleting it would delete more than the phone said
//   taken another group has that name          bad    it makes no sense
// What's in Jira is renamed and deleted only through the form: see PhoneDesk.qml.
function take(data, c, nowMs, choose) {
  if (known(data, c.id)) return { data: data, how: "", move: null }
  // A phone whose clock is ahead can't start a timer in the future.
  var at = Math.min(c.at, nowMs), next = data, how = "ok", move = null
  var task = Model.find(data.tasks, c.task), group = Model.find(data.groups, c.task), note = Model.find(data.notes, c.task)
  var now = Model.runningTask(data), act = c["do"]
  function begun(t) { return Date.parse(t.timer.lastStartedAt) }
  function there(place) { return place === "" || Model.find(data.groups, place) !== null || Model.find(data.tasks, place) !== null }
  function type(place, loose) {
    var where = makes(next, place, loose)
    return where && c.type ? Object.assign({ "for": where.project + "/" + where.kind }, c.type) : null
  }

  if (nowMs - at > LATE) how = "late"
  else if (act === "add") {
    if (!c.title || !there(c.place)) how = c.title ? "gone" : "bad"
    else {
      next = Model.addTask(data, c.title, c.place, c.id, at)
      var epic = Model.find(data.groups, c.place)
      // What the phone wasn't asked still follows the epic.
      var fill = c.fill ? Object.assign({}, epic && epic.jira ? epic.jira.fill : null, c.fill) : null
      if (makes(data, c.place, c.project)) next = Model.forJira(next, c.id, type(c.place, c.project), c.place === "" ? c.project : "", fill)
    }
  } else if (act === "note") {
    if (c.text) next = Model.addNote(data, c.text, c.id, at)
    else how = "bad"
  } else if (act === "group") {
    if (!Model.cleanName(c.title)) how = "bad"
    else if (Model.groupNamed(data, c.title)) how = "taken"
    else next = Model.addGroup(data, c.title, c.id)
  } else if (act === "rename") {
    var it = task || group
    if (!it && !note) how = "gone"
    else if (!c.text || (it && it.jira)) how = "bad"
    else if (note) next = Model.editNote(data, note.id, c.text)
    else if (task) next = Model.editTask(data, task.id, c.text)
    else {
      var same = Model.groupNamed(data, c.text)
      if (same && same !== group) how = "taken"
      else next = Model.renameGroup(data, group.id, c.text)
    }
  } else if (act === "delete") {
    var goes = task ? Model.childrenOf(data, task.id).length : group ? data.tasks.filter(function(t) { return t.groupId === group.id }).length : 0
    if (!task && !group && !note) how = "gone"
    else if ((task || group || {}).jira) how = "bad"
    else if (goes > c.told) how = "more"
    else next = task ? Model.removeTask(data, task.id) : group ? Model.removeGroup(data, group.id) : Model.removeNote(data, note.id)
  } else if (!task || Model.holder(task)) how = "gone"
  else if (act === "todo") {
    if (task.status === "todo") how = "idle"
    else if (task.jira) move = { id: task.id, want: { status: "todo" } }
    else next = Model.setStatus(data, task.id, "todo", now === task ? Math.max(at, begun(task)) : at)
  } else if (act === "move") {
    if (!there(c.place)) how = "gone"
    else if (task.jira || !Model.accepts(data, c.place, task.id)) how = "bad"
    else {
      next = Model.setGroup(data, task.id, c.place, now === task ? Math.max(at, begun(task)) : at)
      if (c.jira) next = Model.forJira(next, task.id, type(c.place, ""))
    }
  } else if (act === "retry" || act === "keep") {
    if (!task.create) how = "idle"
    else next = act === "keep" ? Create.keepHere(data, task.id) : Create.retry(data, task.id, c.fill)
  } else if (task.status === "done") how = "gone"
  else if (act === "comment") next = Model.setComment(data, task.id, c.comment)
  else if (act === "start") {
    if (now === task) how = "idle"
    else if (now && begun(now) > at) how = "late"
    else {
      next = Model.toggleTimer(data, task.id, at)
      if (task.jira && task.status === "todo") move = { id: task.id, want: { status: "in_progress" } }
    }
  } else if (act === "stop") {
    if (now !== task) how = "idle"
    else {
      if (c.comment) next = Model.setComment(next, task.id, c.comment)
      next = Model.pauseTask(next, task.id, Math.max(at, begun(task)))
    }
  } else if (act === "done") {
    if (now === task) at = Math.max(at, begun(task))
    if (task.jira) {
      next = Model.pauseTask(data, task.id, at)
      move = { id: task.id, want: { status: "done" } }
    } else next = Model.setStatus(data, task.id, "done", at)
  } else {
    var option = choose && choose.task === task.id ? Model.find(choose.options, c.option) : null
    if (option) move = { id: task.id, want: option }
    else how = "gone"
  }
  next = Model.change(next, function(d) { Model.withSeen(d, (d.phone || []).concat([{ id: c.id, how: how }])) })
  return { data: next, how: how, move: move }
}

// ---- the talk about what needs Jira's answer: see PhoneDesk.qml

var TOPICS = ["new", "fix", "edit", "delete", "status", "epic"]
var TALK_ACTS = ["save", "make", "delete", "pick", "close"]
var MAX_FORM = 36000   // bytes
var MANY = 40          // choices sent of a long list: the rest are looked for

// What the phone says, or null if it's nothing. q: tells one talk from another.
// step: goes up with each thing said. pass: what this computer answered first,
// so that an old talk sent again changes nothing. about: the question the user
// said yes to. name: null when it wasn't touched, and values has only the
// fields that were.
function talk(m) {
  if (!m || typeof m !== "object" || typeof m.q !== "string" || !ID.test(m.q) || !Number.isInteger(m.step) || m.step < 1 || TOPICS.indexOf(m.what) < 0) return null
  var seek = m.seek && typeof m.seek === "object" && Model.FILL_KEY.test(m.seek.field) ? { field: m.seek.field, text: Model.cleanLine(m.seek.text, 60) } : null
  return { q: m.q, step: m.step, what: m.what, id: Model.cleanId(m.id), pass: Model.cleanId(m.pass), place: Model.cleanId(m.place), project: Model.cleanProject(m.project),
    type: Model.JIRA_ID.test(m.type) ? String(m.type) : "", act: TALK_ACTS.indexOf(m.act) >= 0 ? m.act : "", about: Number.isInteger(m.about) ? m.about : 0,
    option: Model.cleanId(m.option), name: typeof m.name === "string" ? Model.cleanLine(m.name, 255) : null, values: values(m.values, Model.MAX_TEXT) || {}, seek: seek }
}

function pair(o) { return [o.value, o.label] }

// The first choices of a list, and the ones picked.
function some(options, picked, many) {
  if (options.length <= many) return options.map(pair)
  return options.filter(function(o, i) { return i < many || picked.indexOf(o.value) >= 0 }).map(pair)
}

// The fields a form asks, as the phone draws them, small enough for a message.
// With codes, what's written in them isn't told.
function form(fields, held, people, codes) {
  function at(many) {
    var kept = {}, out = { fields: fields.map(function(f) {
      var x = { id: f.id, name: f.name, kind: f.kind, required: f.required === true }
      var v = held[f.id], all = f.kind === "user" ? people : f.options || [], picked = [].concat(v === undefined ? [] : v)
      if (codes && ["text", "long", "link", "words"].indexOf(f.kind) >= 0) {
        if (picked.join("") !== "") x.hidden = true
      } else if (picked.join("") !== "") kept[f.id] = v
      if (all.length > 0) {
        x.options = some(all, picked, many)
        if (all.length > many) x.more = true
      }
      return x
    }) }
    out.values = kept
    return out
  }
  var many = MANY, out = at(many)
  while (many > 2 && Model.byteLength(JSON.stringify(out)) > MAX_FORM) out = at(many = Math.floor(many / 2))
  while (out.fields.length > 0 && Model.byteLength(JSON.stringify(out)) > MAX_FORM) out.fields.pop()
  return out
}

// The choices that match what's typed in a field.
function sought(seek, fields, people, words) {
  var f = Model.find(fields, seek.field), text = Model.plainText(seek.text)
  var all = f && f.kind === "words" ? words.map(function(w) { return { value: w, label: w } }) : f && f.kind !== "user" ? f.options || [] : people
  return { field: seek.field, text: seek.text, list: all.filter(function(o) { return Model.plainText(o.label).indexOf(text) >= 0 }).slice(0, 30).map(pair) }
}

// The lines of `qrencode -t ASCII` as rows of true and false.
function squares(text) {
  return text.split("\n").filter(function(l) { return l.length > 0 }).map(function(l) {
    var row = []
    for (var i = 0; i < l.length; i += 2) row.push(l[i] === "#")
    return row
  })
}

.import "Model.js" as Model

// Making epics and tasks in Jira, with no I/O: which tasks are waiting to be
// made, what Jira's create screens ask for, and the requests' bodies.
// JiraCreate.qml does the requests.

// Every issue made here carries this property, holding the id it has here. It
// tells an epic made here from others, and shows whether a request that got
// no answer went through.
var PROPERTY = "task-groups"
var RETRY_MS = 60 * 1000   // Jira's search can lag behind a new issue

// ---- tasks waiting to be made

// Whether a sync still has to find what was made here a moment ago.
function fresh(link, nowMs) { return !!link.since && nowMs - Date.parse(link.since) < 10 * 60 * 1000 }

// The next task to make for this account. One whose last try got no answer
// waits a minute, so that a search can tell whether it's there.
function nextToCreate(data, nowMs, account) {
  if (!account) return null
  return data.tasks.filter(function(t) {
    var c = t.create, parent = Model.parentOf(data, t)
    if (parent && !parent.jira) return false    // that one goes first
    return c && c.problem === "" && c.site === account.site && c.accountId === account.accountId
      && (c.attempts === 0 || !c.triedAt || nowMs - Date.parse(c.triedAt) >= RETRY_MS)
  }).pop() || null    // the oldest: new tasks go on top
}

function update(data, id, fn) {
  return Model.change(data, function(d) {
    var t = Model.find(d.tasks, id)
    if (t && t.create) fn(t, d)
  })
}

function claimed(data, id, nowMs) {
  return update(data, id, function(t) {
    t.create.attempts++
    t.create.triedAt = new Date(nowMs).toISOString()
  })
}

function refused(data, id, problem, detail) {
  return update(data, id, function(t) {
    t.create.problem = problem
    t.create.detail = Model.cleanLine(detail, Model.MAX_DETAIL)
  })
}

// Tries again, with these values for the fields Jira asked for. The epic's
// group remembers them for its next tasks; in no epic, or with fields of its
// own, the task does.
function retry(data, id, values) {
  return update(data, id, function(t, d) {
    t.create = Object.assign(t.create, { attempts: 0, triedAt: null, problem: "", detail: "" })
    if (!values) return
    var group = Model.find(d.groups, t.groupId), epic = group && group.jira
    if (epic) Model.withFill(epic, Object.assign({}, epic.fill, values))
    if (!epic || t.create.asked) Model.withFill(t.create, Object.assign({}, t.create.fill, values))
  })
}

// The values known for a waiting task's fields.
function filled(data, task) {
  var group = Model.find(data.groups, task.groupId)
  return (group && group.jira && !task.create.asked ? group.jira : task.create).fill || {}
}

// Leaves a task here only, with its subtasks, their time going on the epic.
function keepHere(data, id) {
  return update(data, id, function(t, d) { Model.dropCreate(d, t) })
}

// The mark on an issue made here, or "".
function mark(issue) {
  var p = issue && issue.properties ? issue.properties[PROPERTY] : null
  return p && typeof p.id === "string" ? p.id : ""
}

function findMade(issues, id) {
  return (issues || []).filter(function(i) { return mark(i) === id && Model.JIRA_KEY.test(i.key) && Model.JIRA_ID.test(i.id) })[0] || null
}

// What a task is made as, in which project, and the key of what it goes in: ""
// for no epic, or a task not made itself yet.
function placeOf(data, task) {
  var parent = Model.parentOf(data, task), into = parent || Model.find(data.groups, task.groupId)
  return { kind: parent ? "subtask" : "task", parent: into && into.jira ? into.jira.key : "", project: Model.projectOf(data, task) }
}

// The id of the type picked for a task, or "" for the usual one: also when it
// has moved to another project, or in or out of a task, since.
function pickOf(task, project, kind) {
  var type = task.create && task.create.type
  return type && type["for"] === project + "/" + kind ? type.id : ""
}

// What a waiting task is to be made as, as things are now; null once it isn't
// waiting for this account any more.
function order(data, id, account) {
  var t = Model.find(data.tasks, id), c = t && t.create
  if (!account || !c || c.problem !== "" || c.site !== account.site || c.accountId !== account.accountId) return null
  var place = placeOf(data, t)
  if (!place.project || (!place.parent && place.kind === "subtask")) return null
  return {
    id: id, project: place.project, kind: place.kind, type: pickOf(t, place.project, place.kind), parent: place.parent, summary: t.title,
    assignee: account.accountId, values: filled(data, t)
  }
}

// The task is now this issue; its time so far goes on it, and so does that of
// its subtasks until they have issues of their own.
function link(d, task, issue, nowMs) {
  var drafts = [task].concat(Model.childrenOf(d, task.id)).filter(function(t) {
    var from = Model.originOf(d, t)
    return from && t.draftOf && Model.follows(t.draftOf, from)
  })
  delete task.create
  task.jira = { key: issue.key, id: String(issue.id), step: "" }
  if (issue.type) Model.withType(task.jira, issue.type.name, issue.type.look)
  Model.withSince(task.jira, new Date(nowMs).toISOString())
  drafts.forEach(function(t) { t.draftOf = Model.originOf(d, t) })
  ;(d.pendingWorklogs || []).forEach(function(w) {
    if (w.taskId !== task.id) return
    w.issueKey = issue.key
    delete w.taskId
  })
}

function made(data, id, issue, account, nowMs) {
  return update(data, id, function(t, d) {
    if (t.create.site !== account.site || t.create.accountId !== account.accountId) return
    // A sync may have found it already.
    d.tasks = d.tasks.filter(function(x) {
      if (!x.jira || x.jira.id !== String(issue.id)) return true
      Model.childrenOf(d, x.id).forEach(function(k) { k.parentId = id })
      Model.stop(d, x, nowMs)
      Model.keepDrafts(d, x, nowMs)
      return false
    })
    link(d, t, issue, nowMs)
    Model.regainDraft(d, t)
  })
}

// The group of an epic just made here.
function addEpic(data, issue, name, values, account, mine, nowMs) {
  var id = "jira-" + issue.id
  return Model.change(data, function(d) {
    if (Model.find(d.groups, id) || !d.jiraAccount && d.groups.some(function(g) { return g.jira })) return
    if (!d.jiraAccount) d.jiraAccount = { accountId: account.accountId, displayName: Model.clean(account.displayName, 100), site: account.site }
    var jira = { key: issue.key, id: String(issue.id), mine: mine, steps: [], own: true, since: new Date(nowMs).toISOString() }
    d.groups.push({ id: id, name: Model.cleanName(name), slot: Model.freeSlot(d.groups), jira: Model.withFill(jira, values) })
  })
}

// ---- what Jira's create screen asks for

// What kind of work a type is for, to draw it: one of Model.LOOKS. Names are
// the site's own, so the icons Jira comes with help where a name doesn't.
var NAMES = [
  ["bug", /\bbug|\berror|\bdifett|\bdefect|\bfehler|\bbogue/],
  ["improvement", /\bimprove|\bmiglior|\benhance|\bverbesser|\bamélior|\bmejora/],
  ["feature", /\bfeature|\bfunzionalit|\bfunktion|\bfonctionnalit|\bfuncionalidad/],
  ["story", /\bstory|\bstori[ae]|\bhistori|\brécit/]
]
var AVATARS = { 10303: "bug", 10310: "improvement", 10311: "feature", 10315: "story", 10316: "subtask", 10318: "task" }

function lookOf(type) {
  if (!type || typeof type !== "object") return "other"
  var name = Model.cleanLine((type.untranslatedName || "") + " " + (type.name || ""), 200).toLowerCase()
  var named = NAMES.filter(function(n) { return n[1].test(name) })[0]
  if (named) return named[0]
  if (type.subtask === true || type.hierarchyLevel === -1) return "subtask"
  return /\btask\b|\battività|\baufgabe|\btâche|\btarea/.test(name) ? "task" : AVATARS[type.avatarId] || "other"
}

function fitting(types, kind) {
  var level = { epic: 1, task: 0, subtask: -1 }[kind]
  return (Array.isArray(types) ? types : []).filter(function(t) {
    return t && Model.JIRA_ID.test(t.id) && !!t.subtask === (kind === "subtask") && t.hierarchyLevel === level
  })
}

// The types a "task" or a "subtask" can be made as: { id, name, look }, the
// usual one first.
function types(list, kind) {
  var usual = issueType(list, kind)
  var out = fitting(list, kind).map(function(t) { return { id: String(t.id), name: Model.cleanLine(t.name, 60), look: lookOf(t) } })
    .filter(function(t) { return t.name })
  return out.filter(function(t) { return t.id === usual }).concat(out.filter(function(t) { return t.id !== usual })).slice(0, 30)
}

// The type an "epic", a "task" or a "subtask" is made as, or "".
function issueType(types, kind) {
  var fit = fitting(types, kind)
  var plain = fit.filter(function(t) { return t.untranslatedName === "Task" || /^(task|attività)$/i.test(t.name) })
  var best = (kind === "task" ? plain : []).concat(fit)[0]
  return best ? String(best.id) : ""
}

// Set by the plugin itself, or meaningless on a new issue.
var OWN = ["summary", "project", "issuetype", "parent", "reporter", "assignee", "attachment", "issuelinks"]

function choices(values) {
  var out = []
  ;(Array.isArray(values) ? values : []).forEach(function(v) {
    if (!v || v.disabled || v.archived || !Model.FILL_VALUE.test(String(v.id))) return
    var label = Model.cleanLine(v.value || v.name || v.key, 100)
    if (!label) return
    out.push({ value: String(v.id), label: label })
    ;(Array.isArray(v.children) ? v.children : []).forEach(function(c) {
      if (c && !c.disabled && Model.FILL_VALUE.test(String(c.id))) out.push({ value: v.id + ">" + c.id, label: label + " / " + Model.cleanLine(c.value, 100) })
    })
  })
  return out
}

// How the form asks for a field, or "" when it can't.
function kindOf(field, options) {
  var s = field.schema || {}
  if (options.length > 0) return s.type === "array" ? "many" : "one"
  if (field.allowedValues) return ""
  if (s.type === "array") return s.items === "string" ? "words" : ""
  if (s.type === "string" && /:url$/.test(s.custom || "")) return "link"
  if (s.type === "string") return /:textarea$/.test(s.custom || "") || s.system === "description" || s.system === "environment" ? "long" : "text"
  return ["number", "date", "user"].indexOf(s.type) >= 0 ? s.type : ""
}

// fields: what the form asks, required ones first. blocked and later: names
// of the fields it can't ask, required or not.
function meta(type, list) {
  var out = { type: type, fields: [], blocked: [], later: [], epicName: "", assignee: false, description: false }
  ;(Array.isArray(list) ? list : []).forEach(function(f) {
    if (!f || !Model.FILL_KEY.test(f.fieldId)) return
    if (f.fieldId === "assignee") out.assignee = true
    if (f.fieldId === "description") out.description = true
    if (OWN.indexOf(f.fieldId) >= 0) return
    if (/:gh-epic-label$/.test((f.schema && f.schema.custom) || "")) {
      out.epicName = f.fieldId
      return
    }
    var options = choices(f.allowedValues)
    var kind = kindOf(f, options)
    var name = Model.cleanLine(f.name, 60) || f.fieldId
    var required = f.required === true && f.hasDefaultValue !== true
    if (kind === "") {
      (required ? out.blocked : out.later).push(name)
      return
    }
    var usual = f.defaultValue && kind === "one" ? String(f.defaultValue.id) : ""
    out.fields.push({
      id: f.fieldId, name: name, kind: kind, required: required, options: options,
      initial: options.some(function(o) { return o.value === usual }) ? usual : ""
    })
  })
  out.fields = out.fields.filter(function(f) { return f.required }).concat(out.fields.filter(function(f) { return !f.required }))
  return out
}

function blank(value) { return value === undefined || value === null || String(value).trim() === "" }

// One value as Jira wants it: undefined when empty, null when it isn't one.
function valueFor(field, raw) {
  if (blank(raw)) return undefined
  function offered(v) { return field.options.some(function(o) { return o.value === v }) }
  var text = String(raw).trim()
  if (field.kind === "one") {
    if (!offered(text)) return null
    var ids = text.split(">")
    return ids.length > 1 ? { id: ids[0], child: { id: ids[1] } } : { id: text }
  }
  if (field.kind === "many") return Array.isArray(raw) && raw.every(offered) ? raw.map(function(v) { return { id: v } }) : null
  if (field.kind === "words") return wordsOf(text)
  if (field.kind === "link") return text.length <= 250 && /^https?:\/\/[^\s\/]+\S*$/i.test(text) ? text : null
  if (field.kind === "long") return Model.richText(text)
  if (field.kind === "user") return { accountId: text }
  if (field.kind === "number") return /^-?\d+([.,]\d+)?$/.test(text) ? Number(text.replace(",", ".")) : null
  if (field.kind === "date") return /^\d{4}-\d{2}-\d{2}$/.test(text) && !isNaN(Date.parse(text)) ? text : null
  return text
}

// ---- words, such as labels: any will do, but most are used again

function wordsOf(text) { return String(text || "").split(/\s+/).filter(Boolean) }

// What's typed as a single word: Jira has no spaces in them.
function asWord(text) { return wordsOf(text).join("-") }

function toggled(text, word) {
  var list = wordsOf(text)
  return (list.indexOf(word) >= 0 ? list.filter(function(w) { return w !== word }) : list.concat([word])).join(" ")
}

// The words used so far, from the suggestions Jira has for its searches. Those
// with odd characters are in quotes there.
function suggested(json) {
  var out = []
  ;(json && Array.isArray(json.results) ? json.results : []).forEach(function(r) {
    var word = String((r && r.value) || "")
    if (/^".*"$/.test(word)) word = word.slice(1, -1).replace(/\\(.)/g, "$1")
    if (word !== "" && word.length <= 255 && !/\s/.test(word) && out.indexOf(word) < 0) out.push(word)
  })
  return out
}

// The menu: { word, on, fresh }. The ones it has, then the ones that match
// what's typed, then that itself when it's a new one.
function offered(text, typed, known) {
  var held = wordsOf(text), word = asWord(typed), low = word.toLowerCase()
  function fits(w) { return w.toLowerCase().indexOf(low) >= 0 }
  var out = held.filter(fits).map(function(w) { return { word: w, on: true, fresh: false } })
    .concat(known.filter(function(w) { return fits(w) && held.indexOf(w) < 0 }).map(function(w) { return { word: w, on: false, fresh: false } }))
  if (word !== "" && !out.some(function(o) { return o.word.toLowerCase() === low })) out.push({ word: word, on: false, fresh: true })
  return out
}

// A link as short as it can be told.
function siteOf(url) {
  var found = /^https?:\/\/(?:www\.)?([^\/?#\s]+)/i.exec(url)
  return found ? found[1] : url
}

// The fields to ask for while a task is typed: the required ones and those the
// site added itself, but for long texts and Jira's flag (a list with a single
// choice). The rest can wait.
function quick(fields) {
  return fields.filter(function(f) {
    return f.required || (/^customfield_/.test(f.id) && f.kind !== "long" && !(f.kind === "many" && f.options.length === 1))
  })
}

// The values to start a form with: Jira's usual choices, then what's known.
function startOf(meta, known) {
  var out = {}
  meta.fields.forEach(function(f) { if (f.initial) out[f.id] = f.initial })
  return Object.assign(out, known)
}

// The ids of the fields still missing, or not filled in right.
function wrong(fields, values) {
  return fields.filter(function(f) {
    var v = valueFor(f, values[f.id])
    return v === null || (f.required && v === undefined)
  }).map(function(f) { return f.id })
}

// The body that makes an issue. what: { id, project, summary, parent,
// assignee, values }.
function issueBody(meta, what) {
  var summary = Model.cleanLine(what.summary, 255)
  var fields = { project: { key: what.project }, issuetype: { id: meta.type }, summary: summary }
  if (what.parent) fields.parent = { key: what.parent }
  if (what.assignee && meta.assignee) fields.assignee = { accountId: what.assignee }
  if (meta.epicName) fields[meta.epicName] = summary
  meta.fields.forEach(function(f) {
    var v = valueFor(f, what.values[f.id])
    if (v !== undefined && v !== null) fields[f.id] = v
  })
  // A summary is one line of 255 characters at most.
  if (meta.description && !fields.description && summary !== String(what.summary).trim()) fields.description = Model.richText(what.summary)
  return { fields: fields, properties: [{ key: PROPERTY, value: { id: what.id } }] }
}

// Why Jira refused, in its own words.
function reason(json) {
  if (!json || typeof json !== "object") return ""
  var errors = json.errors && typeof json.errors === "object" ? json.errors : {}
  var said = (Array.isArray(json.errorMessages) ? json.errorMessages : []).concat(Object.keys(errors).map(function(k) { return errors[k] }))
  return Model.cleanLine(said.filter(function(s) { return typeof s === "string" }).join(" "), Model.MAX_DETAIL)
}

function projects(values) {
  return (Array.isArray(values) ? values : []).filter(function(p) { return p && Model.JIRA_KEY.test(p.key + "-1") }).map(function(p) {
    return { value: p.key, label: Model.cleanLine(p.name, 60) + " (" + p.key + ")" }
  })
}

// The user first, then everyone else an issue can be assigned to.
function people(users, me) {
  return [{ value: me.accountId, label: Model.cleanLine(me.displayName, 100) || me.accountId }].concat((Array.isArray(users) ? users : []).filter(function(u) {
    return u && u.active !== false && Model.cleanAccountId(u.accountId) && u.accountId !== me.accountId
  }).map(function(u) { return { value: u.accountId, label: Model.cleanLine(u.displayName, 100) || u.accountId } }))
}

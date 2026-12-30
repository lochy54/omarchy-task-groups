// Pure task logic: every function that changes data returns a new object.

var STATUSES = ["todo", "in_progress", "done"]
var MAX_TEXT = 2000
var MAX_NAME = 40
var MAX_ID = 64
// The file is read whole, on the shell's thread, and every bar renders it,
// so it has a ceiling. A file past any of these is left alone, unloaded.
var MAX_BYTES = 1024 * 1024
var MAX_GROUPS = 50
var MAX_TASKS = 2000
var MAX_NOTES = 500
var MAX_SECONDS = 10 * 366 * 24 * 3600
var MAX_WORKLOGS = 500
var JIRA_KEY = /^[A-Z][A-Z0-9_]*-\d{1,12}$/
var JIRA_ID = /^\d{1,20}$/
var JIRA_SITE = /^[a-z0-9][a-z0-9-]*\.atlassian\.net$/
var MAX_STEPS = 30     // Jira statuses kept for an epic's group
var MAX_COMMENT = 250
var MAX_BAR = 24        // characters of a title in the bar
var MAX_DETAIL = 300   // of what Jira says about a task it refused
var LOOKS = ["bug", "story", "feature", "improvement", "task", "subtask", "other"]   // kinds of issue types: see Create.lookOf()
var FILL_KEY = /^[A-Za-z][A-Za-z0-9_]{0,60}$/
var FILL_VALUE = /^[A-Za-z0-9_:.-]{1,128}$/
var MAX_HELD = 10      // drafts for other issues kept on a task
var MAX_BRANCH = 30    // tasks listed under a group in the sidebar
var MAX_SEEN = 200      // commands from the phone remembered
var MAX_DRAFTS = 500   // drafts of Jira tasks no longer here

function newId() {
  return Date.now().toString(36) + "-" + Math.random().toString(36).slice(2, 8)
}

// Every field parse() fills in, so new data reads back exactly as it was.
function empty() {
  return { version: 1, groups: [], tasks: [], notes: [], pendingWorklogs: [], jiraDrafts: [], jiraAccount: null, jiraHidden: 0, jiraQueueFull: false }
}

function clean(text, max) { return String(text === undefined || text === null ? "" : text).trim().slice(0, max) }

function cleanLine(text, max) { return clean(String(text === undefined || text === null ? "" : text).replace(/\s+/g, " "), max) }

function cleanName(name) { return clean(name, MAX_NAME).replace(/\s+/g, " ") }

function cleanId(id) {
  if (typeof id !== "string" && typeof id !== "number") return ""
  id = String(id)
  return id.length <= MAX_ID ? id : ""
}

// An ISO time, or null.
function cleanTime(value) {
  return typeof value === "string" && value.length <= 40 && isFinite(Date.parse(value)) ? value : null
}

// Keeps the first record with each id, and only those with a usable one.
function unique(list, keep) {
  var seen = {}
  return list.filter(function(x) {
    if (!x || typeof x !== "object" || !keep(x)) return false
    var id = cleanId(x.id)
    if (!id || seen[id]) return false
    seen[id] = true
    return true
  })
}

// Returns null when the text isn't a task file, so the caller never
// overwrites a file it could not understand.
function parse(text) {
  var raw
  try { raw = JSON.parse(text) } catch (e) { return null }
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) return null
  var keys = ["groups", "tasks", "notes", "pendingWorklogs", "jiraDrafts"]
  for (var k = 0; k < keys.length; k++)
    if (raw[keys[k]] !== undefined && !Array.isArray(raw[keys[k]])) return null

  var data = Object.assign(empty(), raw)
  data.groups = unique(data.groups, function(g) { return cleanName(g.name) })
    .map(function(g) { return withFolded(withJira(Object.assign({}, g, { id: cleanId(g.id), name: cleanName(g.name) }), cleanGroupJira(g.jira)), g.folded) })
  var slots = {}
  data.groups.forEach(function(g) {
    if (!(g.slot >= 0 && g.slot < 1000 && g.slot === Math.floor(g.slot)) || slots[g.slot]) g.slot = -1
    else slots[g.slot] = true
  })
  data.groups.forEach(function(g) { if (g.slot < 0) g.slot = freeSlot(data.groups) })
  var known = {}, epics = {}
  data.groups.forEach(function(g) {
    known[g.id] = true
    if (g.jira) epics[g.id] = true
  })
  data.tasks = unique(data.tasks, function(t) { return clean(t.title, MAX_TEXT) }).map(function(t) {
    var timer = t.timer && typeof t.timer === "object" ? t.timer : {}
    var started = cleanTime(timer.lastStartedAt)
    var status = STATUSES.indexOf(t.status) >= 0 ? t.status : "todo"
    return withCreate(withDrafts(withJira(withParent(withFolded(Object.assign({}, t, {
      id: cleanId(t.id),
      title: clean(t.title, MAX_TEXT),
      status: status,
      groupId: known[t.groupId] ? t.groupId : "",
      createdAt: cleanTime(t.createdAt),
      completedAt: status === "done" ? cleanTime(t.completedAt) : null,
      timeSpentSeconds: Math.min(MAX_SECONDS, Math.max(0, Math.floor(Number(t.timeSpentSeconds)) || 0)),
      unloggedSeconds: Math.min(MAX_SECONDS, Math.max(0, Math.floor(Number(t.unloggedSeconds)) || 0)),
      comment: cleanLine(t.comment, MAX_COMMENT),
      timer: { isRunning: timer.isRunning === true && started !== null && status !== "done", lastStartedAt: started }
    }), t.folded), t.parentId), cleanTaskJira(t.jira)), t.draftOf, t.held), epics[t.groupId] || !known[t.groupId] ? t.create : null)
  })
  data.notes = unique(data.notes, function(n) { return clean(n.text, MAX_TEXT) })
    .map(function(n) { return Object.assign({}, n, { id: cleanId(n.id), text: clean(n.text, MAX_TEXT), createdAt: cleanTime(n.createdAt) }) })
  // Two timers can't run at once; keep the latest.
  var running = data.tasks.filter(function(t) { return t.timer.isRunning })
  running.sort(function(a, b) { return Date.parse(b.timer.lastStartedAt) - Date.parse(a.timer.lastStartedAt) })
  running.slice(1).forEach(function(t) { stop(null, t, Date.parse(running[0].timer.lastStartedAt)) })

  data.pendingWorklogs = unique(data.pendingWorklogs, function(w) {
    return (JIRA_KEY.test(w.issueKey) || (w.issueKey === "" && cleanId(w.taskId))) && cleanTime(w.started) !== null && w.seconds >= 60 && w.seconds <= MAX_SECONDS
  }).slice(0, MAX_WORKLOGS).map(function(w) {
    var entry = {
      id: cleanId(w.id), issueKey: w.issueKey, started: w.started, seconds: Math.floor(w.seconds),
      attempts: Math.min(1000, Math.max(0, Math.floor(Number(w.attempts)) || 0)),
      sendingSince: cleanTime(w.sendingSince), problem: w.problem === "rejected" ? "rejected" : "",
      site: cleanSite(w.site), accountId: cleanAccountId(w.accountId), comment: cleanLine(w.comment, MAX_COMMENT)
    }
    if (typeof w.taskId === "string" && w.taskId) entry.taskId = cleanId(w.taskId)
    return entry
  })
  data.jiraDrafts = unique(data.jiraDrafts, function(k) { return JIRA_KEY.test(k.issueKey) }).map(function(k) {
    return Object.assign({ id: cleanId(k.id) }, cleanOrigin(k, null), {
      seconds: Math.min(MAX_SECONDS, Math.max(0, Math.floor(Number(k.seconds)) || 0)), comment: cleanLine(k.comment, MAX_COMMENT), at: cleanTime(k.at)
    })
  }).filter(function(k) { return k.seconds > 0 || k.comment })
  var account = data.jiraAccount
  data.jiraAccount = account && typeof account === "object" && cleanAccountId(account.accountId)
    ? { accountId: account.accountId, displayName: clean(account.displayName, 100), site: cleanSite(account.site) } : null
  data.jiraHidden = Math.min(1000, Math.max(0, Math.floor(Number(data.jiraHidden)) || 0))
  data.jiraQueueFull = data.jiraQueueFull === true
  if (data.looseFolded !== true) delete data.looseFolded
  withSeen(data, raw.phone)
  return tidy(data)
}

// The commands from the phone already carried out, oldest first: { id, how }.
// They're saved with what they changed, so that none counts twice.
function withSeen(data, seen) {
  seen = unique(Array.isArray(seen) ? seen : [], function(s) { return typeof s.how === "string" })
    .map(function(s) { return { id: cleanId(s.id), how: s.how.slice(0, 10) } }).slice(-MAX_SEEN)
  if (seen.length > 0) data.phone = seen
  else delete data.phone
  return data
}

// Whether a group or a task is folded in the sidebar.
function withFolded(record, folded) {
  if (folded === true) record.folded = true
  else delete record.folded
  return record
}

// The task a subtask is in.
function withParent(task, parentId) {
  if (cleanId(parentId)) task.parentId = cleanId(parentId)
  else delete task.parentId
  return task
}

// Subtasks go one level deep and share their task's group: one that lost its
// task stands on its own, and isn't made in Jira as something else. Nothing
// waits to be made where it can't be.
function tidy(d) {
  var byId = {}
  d.tasks.forEach(function(t) { byId[t.id] = t })
  d.tasks.forEach(function(t) {
    if (t.parentId === undefined) return
    var p = byId[t.parentId]
    if (p && p !== t && p.parentId === undefined) t.groupId = p.groupId
    else {
      delete t.parentId
      dropCreate(d, t)
    }
  })
  d.tasks.forEach(function(t) { if (t.create && !makeable(d, t)) dropCreate(d, t) })
  placeTime(d)
  return d
}

// A record's `jira` link, or none when it isn't one.
function withJira(record, jira) {
  if (jira) record.jira = jira
  else delete record.jira
  return record
}

// The issue a draft was made on. One that doesn't say (from 1.4.1 or older) is
// a Jira task's own; any other matches no issue, and is never sent. An empty
// key with a site is for an issue still to be made.
function cleanOrigin(o, task) {
  if (o && typeof o === "object" && (JIRA_KEY.test(o.issueKey) || (o.issueKey === "" && !(task && task.jira))))
    return { site: cleanSite(o.site), accountId: cleanAccountId(o.accountId), issueKey: o.issueKey }
  return task && task.jira ? null : { site: "", accountId: "", issueKey: "" }
}

// A task's drafts: which issue its own is for, and those held for others (see
// settle). Neither is there without a draft.
function withDrafts(task, draftOf, held) {
  held = (Array.isArray(held) ? held : []).filter(function(h) { return h && typeof h === "object" }).map(function(h) {
    return Object.assign(cleanOrigin(h, null), {
      seconds: Math.min(MAX_SECONDS, Math.max(0, Math.floor(Number(h.seconds)) || 0)), comment: cleanLine(h.comment, MAX_COMMENT)
    })
  }).filter(function(h) { return h.seconds > 0 || h.comment }).slice(-MAX_HELD)
  if (held.length > 0) task.held = held
  else delete task.held
  var origin = hasDraft(task) ? cleanOrigin(draftOf, task) : null
  if (origin) task.draftOf = origin
  else delete task.draftOf
  return task
}

// A task still to be made in Jira, for one site and account (see Create.js):
// attempts and triedAt tell how it's going, problem and detail why it stopped.
// One in no group says the project, and keeps its own answers to what Jira
// asks (fill); so does one whose fields the user filled in (asked).
function withCreate(task, c) {
  var type = c && typeof c === "object" ? cleanPick(c.type) : null
  if (c && typeof c === "object" && !task.jira && cleanSite(c.site) && cleanAccountId(c.accountId))
    task.create = {
      site: c.site, accountId: c.accountId, attempts: Math.min(1000, Math.max(0, Math.floor(Number(c.attempts)) || 0)),
      triedAt: cleanTime(c.triedAt), problem: ["rejected", "fields", "type"].indexOf(c.problem) >= 0 ? c.problem : "", detail: cleanLine(c.detail, MAX_DETAIL)
    }
  else delete task.create
  if (!task.create) return task
  if (type) task.create.type = type
  if (cleanProject(c.project)) task.create.project = c.project
  if (c.asked === true) task.create.asked = true
  withFill(task.create, c.fill)
  return task
}

function cleanProject(key) { return typeof key === "string" && JIRA_KEY.test(key + "-1") ? key : "" }

// The issue type picked for a new task: Jira's id, its name and look, and the
// project and kind it's for, like "PRJ/task".
function cleanPick(t) {
  if (!t || typeof t !== "object" || !JIRA_ID.test(t.id) || !cleanLine(t.name, 60) || !/^[A-Z][A-Z0-9_]*\/(task|subtask)$/.test(t["for"])) return null
  return { id: t.id, name: cleanLine(t.name, 60), look: LOOKS.indexOf(t.look) >= 0 ? t.look : "other", "for": t["for"] }
}

// An issue's type on its link: its name in Jira, and its look.
function withType(jira, name, look) {
  name = cleanLine(name, 60)
  if (!name) return jira
  jira.typeName = name
  jira.look = LOOKS.indexOf(look) >= 0 ? look : "other"
  return jira
}

// A task's issue type, or the one it's about to be made as: { name, look }, or
// null when there's none or Jira hasn't said.
function typeOf(task) {
  if (task.jira) return task.jira.typeName ? { name: task.jira.typeName, look: task.jira.look } : null
  return task.create && task.create.type ? { name: task.create.type.name, look: task.create.type.look } : null
}

// What was filled in for an epic, kept for the tasks made in it, or for a task
// in no epic: a text, or a list of choices, by Jira's field id.
function withFill(jira, fill) {
  var out = {}
  Object.keys(fill && typeof fill === "object" ? fill : {}).slice(0, 40).forEach(function(k) {
    var v = fill[k]
    v = Array.isArray(v) ? v.filter(function(x) { return FILL_VALUE.test(x) }).slice(0, 50) : typeof v === "string" ? v.slice(0, MAX_COMMENT) : ""
    if (FILL_KEY.test(k) && v.length > 0) out[k] = v
  })
  if (Object.keys(out).length > 0) jira.fill = out
  else delete jira.fill
  return jira
}

// Jira's rich text, a paragraph for each line.
function richText(text) {
  return { type: "doc", version: 1, content: String(text).trim().split(/\n+/).map(function(line) {
    return { type: "paragraph", content: line.trim() ? [{ type: "text", text: line.trim() }] : [] }
  }) }
}

function cleanSite(site) { return typeof site === "string" && JIRA_SITE.test(site) ? site : "" }

function cleanAccountId(id) { return typeof id === "string" && id.length <= 128 ? id : "" }

// Jira statuses: a name, and which of the three plugin statuses it counts as.
function cleanSteps(steps) {
  var seen = {}
  return (Array.isArray(steps) ? steps : []).map(function(s) {
    return s && typeof s === "object" ? { name: cleanLine(s.name, 60), status: s.status } : { name: "" }
  }).filter(function(s) {
    var id = tabId(s)
    if (!s.name || STATUSES.indexOf(s.status) < 0 || seen[id]) return false
    return seen[id] = true
  }).slice(0, MAX_STEPS)
}

function cleanGroupJira(j) {
  if (!j || typeof j !== "object" || !JIRA_KEY.test(j.key) || !JIRA_ID.test(j.id)) return null
  var out = { key: j.key, id: j.id, mine: j.mine === true, steps: cleanSteps(j.steps) }
  if (j.own === true) out.own = true
  return withFill(withSince(out, j.since), j.fill)
}

function cleanTaskJira(j) {
  if (!j || typeof j !== "object" || !JIRA_KEY.test(j.key) || !JIRA_ID.test(j.id)) return null
  var out = { key: j.key, id: j.id, step: cleanLine(j.step, 60) }
  if (j.holder === true) out.holder = true
  return withSince(withType(out, j.typeName, j.look), j.since)
}

// When something was made here, until a sync first finds it.
function withSince(jira, since) {
  if (cleanTime(since)) jira.since = since
  return jira
}

// UTF-8 length of a string.
function byteLength(text) {
  var n = 0
  for (var i = 0; i < text.length; i++) {
    var c = text.charCodeAt(i)
    n += c < 0x80 ? 1 : c < 0x800 ? 2 : c >= 0xd800 && c < 0xdc00 ? 4 : c >= 0xdc00 && c < 0xe000 ? 0 : 3
  }
  return n
}

function serialize(data) { return JSON.stringify(data, null, 2) + "\n" }

// Whether data is within the record limits a file may hold.
function fits(data) {
  return data.groups.length <= MAX_GROUPS && data.tasks.length <= MAX_TASKS && data.notes.length <= MAX_NOTES
    && data.jiraDrafts.length <= MAX_DRAFTS
}

// Whether data may be written: within the record limits, and its file within
// MAX_BYTES.
function writable(data) {
  return fits(data) && byteLength(serialize(data)) <= MAX_BYTES
}

function same(a, b) { return JSON.stringify(a) === JSON.stringify(b) }

function mergeValue(base, local, remote) {
  if (same(base, local)) return remote
  if (same(base, remote)) return local
  if (local && remote && typeof local === "object" && typeof remote === "object" &&
      !Array.isArray(local) && !Array.isArray(remote)) {
    var merged = {}
    var keys = {}
    Object.keys(base || {}).forEach(function(k) { keys[k] = true })
    Object.keys(local).forEach(function(k) { keys[k] = true })
    Object.keys(remote).forEach(function(k) { keys[k] = true })
    Object.keys(keys).forEach(function(k) {
      var value = mergeValue(base && base[k], local[k], remote[k])
      if (value !== undefined) merged[k] = value
    })
    return merged
  }
  return local
}

// Merges lists of records by id. The result follows the remote order, and a
// record only this side added goes in after its neighbour here, so a task
// added at the top stays at the top.
function mergeEntities(base, local, remote) {
  var before = {}, ours = {}, theirs = {}, merged = {}
  ;(base || []).forEach(function(x) { before[x.id] = x })
  ;(local || []).forEach(function(x) { ours[x.id] = x })
  ;(remote || []).forEach(function(x) { theirs[x.id] = x })

  Object.keys(before).concat(Object.keys(ours), Object.keys(theirs)).forEach(function(id) {
    if (Object.prototype.hasOwnProperty.call(merged, id)) return
    merged[id] = mergeValue(before[id], ours[id], theirs[id])
  })

  var order = (remote || []).map(function(x) { return x.id })
  var prev = null
  ;(local || []).forEach(function(x) {
    if (!Object.prototype.hasOwnProperty.call(theirs, x.id)) order.splice(prev === null ? 0 : order.indexOf(prev) + 1, 0, x.id)
    prev = x.id
  })
  return order.filter(function(id) { return merged[id] !== undefined })
    .map(function(id) { return merged[id] })
}

function copy(data) { return JSON.parse(JSON.stringify(data)) }

// Rebases one side's edits (local) onto the other's (remote), both made from
// base. Never changes its arguments.
function merge(base, local, remote) {
  if (same(base, local)) return copy(remote)
  if (same(base, remote)) return copy(local)
  base = copy(base)
  local = copy(local)
  remote = copy(remote)
  var result = mergeValue(base, local, remote)
  result.groups = mergeEntities(base.groups, local.groups, remote.groups)
  result.tasks = mergeEntities(base.tasks, local.tasks, remote.tasks)
  result.notes = mergeEntities(base.notes, local.notes, remote.notes)
  result.pendingWorklogs = mergeEntities(base.pendingWorklogs, local.pendingWorklogs, remote.pendingWorklogs)
  result.jiraDrafts = mergeEntities(base.jiraDrafts, local.jiraDrafts, remote.jiraDrafts)
  withSeen(result, mergeEntities(base.phone, local.phone, remote.phone))

  // Each side may have started a timer: the later start wins.
  var running = result.tasks.filter(function(t) { return t.timer.isRunning })
  running.sort(function(a, b) {
    var aStart = Date.parse(a.timer.lastStartedAt) || 0
    var bStart = Date.parse(b.timer.lastStartedAt) || 0
    return bStart - aStart || String(a.id).localeCompare(String(b.id))
  })
  if (running.length > 1) {
    var stopAt = Date.parse(running[0].timer.lastStartedAt) || 0
    running.slice(1).forEach(function(t) { stop(result, t, stopAt) })
  }

  // A task moved into a group the other side deleted goes ungrouped.
  var known = {}
  result.groups.forEach(function(g) { known[g.id] = true })
  result.tasks.forEach(function(t) {
    if (!t.groupId || known[t.groupId]) return
    t.groupId = ""
    dropCreate(result, t)
  })
  return tidy(result)
}

function change(data, fn) {
  var next = copy(data)
  fn(next)
  return next
}

function find(list, id) {
  for (var i = 0; i < list.length; i++) if (list[i].id === id) return list[i]
  return null
}

function without(list, id) { return list.filter(function(x) { return x.id !== id }) }

// Each group keeps a colour slot, so deleting one doesn't recolour the rest.
function freeSlot(groups) {
  var used = groups.map(function(g) { return g.slot })
  var slot = 0
  while (used.indexOf(slot) >= 0) slot++
  return slot
}

// Manual groups only: an epic's group may share a manual group's name.
function groupNamed(data, name) {
  var wanted = cleanName(name).toLowerCase()
  for (var i = 0; i < data.groups.length; i++)
    if (!data.groups[i].jira && data.groups[i].name.toLowerCase() === wanted) return data.groups[i]
  return null
}

function addGroup(data, name, id) {
  if (!cleanName(name) || groupNamed(data, name)) return data
  return change(data, function(d) { d.groups.push({ id: id, name: cleanName(name), slot: freeSlot(d.groups) }) })
}

// Groups and tasks from Jira change only on Jira: these leave them alone.
function fromJira(list, id) {
  var x = find(list, id)
  return !!(x && x.jira)
}

function renameGroup(data, id, name) {
  var same = groupNamed(data, name)
  if (!cleanName(name) || (same && same.id !== id) || fromJira(data.groups, id)) return data
  return change(data, function(d) { var g = find(d.groups, id); if (g) g.name = cleanName(name) })
}

// The group's tasks go with it.
function removeGroup(data, id) {
  if (fromJira(data.groups, id)) return data
  return change(data, function(d) {
    d.groups = without(d.groups, id)
    d.tasks = d.tasks.filter(function(t) { return t.groupId !== id })
  })
}

// Folds a branch of the tree, or opens it: a group's, a task's, or "none".
function setFolded(data, id, folded) {
  return change(data, function(d) {
    var row = find(d.groups, id) || find(d.tasks, id)
    if (row) withFolded(row, folded)
    else if (id === "none" && folded) d.looseFolded = true
    else if (id === "none") delete d.looseFolded
  })
}

// ---- subtasks

function parentOf(data, task) { return task.parentId ? find(data.tasks, task.parentId) : null }

function childrenOf(data, id) { return data.tasks.filter(function(t) { return t.parentId === id }) }

// Where something put in `place` goes: a group, a task, or neither. A subtask
// holds none, so there it goes beside it.
function spot(data, place) {
  var task = find(data.groups, place) ? null : find(data.tasks, place)
  if (!task) return { groupId: find(data.groups, place) ? place : "", parentId: "" }
  return { groupId: task.groupId, parentId: (parentOf(data, task) || task).id }
}

// Whether a task can be put there: not in itself, nor in another task while it
// holds some.
function accepts(data, place, id) {
  var parentId = spot(data, place).parentId
  return parentId === "" || (parentId !== id && childrenOf(data, id).length === 0)
}

// place: a group's id, a task's, or "" for no group.
function addTask(data, title, place, id, nowMs) {
  if (!clean(title, MAX_TEXT)) return data
  return change(data, function(d) {
    var to = spot(d, place)
    d.tasks.unshift(withParent({
      id: id, title: clean(title, MAX_TEXT), status: "todo", groupId: to.groupId,
      createdAt: new Date(nowMs).toISOString(), completedAt: null,
      timeSpentSeconds: 0, unloggedSeconds: 0, comment: "", timer: { isRunning: false, lastStartedAt: null }
    }, to.parentId))
  })
}

function editTask(data, id, title) {
  if (!clean(title, MAX_TEXT) || fromJira(data.tasks, id)) return data
  return change(data, function(d) { var t = find(d.tasks, id); if (t) t.title = clean(title, MAX_TEXT) })
}

// Its subtasks go with it.
function removeTask(data, id) {
  if (fromJira(data.tasks, id)) return data
  return change(data, function(d) {
    d.tasks = without(d.tasks, id).filter(function(t) { return t.parentId !== id })
    placeTime(d)
  })
}

// Moves a task of your own, and its subtasks with it, to `place`: see spot().
// With the timer running, the session is split: the time so far stays with the
// issue it was spent on.
function setGroup(data, id, place, nowMs) {
  if (fromJira(data.tasks, id) || !accepts(data, place, id)) return data
  return change(data, function(d) {
    var task = find(d.tasks, id), to = spot(d, place)
    if (!task || (task.groupId === to.groupId && (task.parentId || "") === to.parentId)) return
    function put(t, parentId) {
      var running = t.timer.isRunning && logs(d, t)
      if (running) stop(d, t, nowMs)
      t.groupId = to.groupId
      withParent(t, parentId)
      dropCreate(d, t)
      if (running) t.timer = { isRunning: true, lastStartedAt: new Date(nowMs).toISOString() }
      settle(d, t)
    }
    childrenOf(d, id).forEach(function(t) { put(t, id) })
    put(task, to.parentId)
  })
}

// Whether a task of the user's own can be made in Jira where it is: in an epic,
// in a task that's there or will be, or in no group, once it has a project.
function makeable(d, t) {
  var parent = parentOf(d, t), group = t.groupId ? find(d.groups, t.groupId) : null
  if (group && !group.jira) return false
  if (parent) return !!parent.jira || !!parent.create
  return !!group || !!(t.create && t.create.project)
}

// Marks a task of your own as one to make in Jira, with its subtasks: one in an
// epic's group, or in no group when given a project. A subtask of a task kept
// here stays here too. fill: its fields as the user filled them in, if they did.
function forJira(data, id, type, project, fill) {
  var account = data.jiraAccount
  function fits(d, t) {
    return !!t && !t.jira && !t.create && (makeable(d, t) || (!t.groupId && !t.parentId && cleanProject(project) !== ""))
  }
  if (!account || !account.site || !fits(data, find(data.tasks, id))) return data
  return change(data, function(d) {
    [find(d.tasks, id)].concat(childrenOf(d, id)).forEach(function(t) {
      if (fits(d, t)) t.create = { site: account.site, accountId: account.accountId, attempts: 0, triedAt: null, problem: "", detail: "" }
    })
    var pick = cleanPick(type), task = find(d.tasks, id)
    if (pick && task.create) task.create.type = pick
    if (!task.groupId && !task.parentId) task.create.project = project
    if (fill) {
      task.create.asked = true
      withFill(task.create, fill)
    }
  })
}

// What moving a task there would let Jira have, if forJira() came after it:
// { name, key, project, subtasks }, all but the last of what it goes in, whose
// key is "" while it isn't made itself. null for nothing.
function sendsToJira(data, id, place) {
  var into = find(data.groups, place) || find(data.tasks, place)
  if (!into) return null
  var moved = setGroup(data, id, place, 0), sent = forJira(moved, id)
  if (sent === moved) return null
  var task = find(sent.tasks, id), target = parentOf(sent, task) || find(sent.groups, task.groupId)
  return { name: target.name || target.title, key: worklogTarget(sent, task), project: projectOf(sent, task), subtasks: childrenOf(sent, id).length }
}

// Calls that off, for its subtasks too. Time logged meanwhile goes on the epic
// after all; in no epic, nowhere.
function dropCreate(d, task) {
  ;[task].concat(childrenOf(d, task.id)).forEach(function(t) {
    delete t.create
    ;(d.pendingWorklogs || []).forEach(function(w) { if (w.taskId === t.id && w.issueKey) delete w.taskId })
  })
  placeTime(d)
}

// Finds where time queued with no issue goes, as things are now.
function placeTime(d) {
  if (!(d.pendingWorklogs || []).some(function(w) { return !w.issueKey })) return
  d.pendingWorklogs = d.pendingWorklogs.filter(function(w) {
    if (w.issueKey) return true
    var task = find(d.tasks, w.taskId), key = task ? worklogTarget(d, task) : ""
    w.issueKey = key
    if (!key) w.taskId = task ? awaited(d, task) : ""
    else if (!task.create) delete w.taskId
    return key !== "" || w.taskId !== ""
  })
}

function spent(task, nowMs) {
  var total = task.timeSpentSeconds || 0
  if (task.timer && task.timer.isRunning)
    total += Math.max(0, Math.floor((nowMs - Date.parse(task.timer.lastStartedAt)) / 1000) || 0)
  return total
}

// The issue a task's time is logged on: its own, or for one kept here, that of
// the task or the epic it's in. "" logs nothing.
function worklogTarget(data, task) {
  if (task.jira) return task.jira.key
  var parent = parentOf(data, task)
  if (parent && parent.jira) return parent.jira.key
  var group = task.groupId ? find(data.groups, task.groupId) : null
  return group && group.jira ? group.jira.key : ""
}

// The task whose issue will get this one's time, when there's none to log it on
// yet: itself, or the task it's in. "" for no such thing.
function awaited(data, task) {
  if (worklogTarget(data, task) !== "") return ""
  if (task.create) return task.id
  var parent = parentOf(data, task)
  return parent && parent.create ? parent.id : ""
}

// Whether a task's time goes to Jira, now or once it's made there.
function logs(data, task) { return worklogTarget(data, task) !== "" || awaited(data, task) !== "" }

// The project a task's issue is in, or will be. "" when it has none to be in.
function projectOf(data, task) {
  var key = worklogTarget(data, task)
  if (key) return key.slice(0, key.lastIndexOf("-"))
  var from = parentOf(data, task) || task
  return from.create && from.create.project || ""
}

// The project most used here: by the tasks in no epic, or else by the epics.
function usualProject(data) {
  var loose = data.tasks.filter(function(t) { return t.jira && !t.groupId && !t.parentId })
  var keys = (loose.length > 0 ? loose : data.groups.filter(function(g) { return g.jira })).map(function(x) { return x.jira.key.slice(0, x.jira.key.lastIndexOf("-")) })
  function count(key) { return keys.filter(function(k) { return k === key }).length }
  return keys.reduce(function(best, key) { return best === "" || count(key) > count(best) ? key : best }, "")
}

// The project for a new task in no group: the one picked, the usual one, or the
// only one. all: the projects there are, as { value }, empty when not known.
function looseProject(data, all, picked) {
  function there(key) { return key !== "" && (all.length === 0 || all.some(function(p) { return p.value === key })) }
  var usual = usualProject(data)
  return there(picked) ? picked : there(usual) ? usual : all.length === 1 ? all[0].value : ""
}

// The address of an issue in the browser, or "".
function issueUrl(data, key) {
  var site = data.jiraAccount ? data.jiraAccount.site : ""
  return site && JIRA_KEY.test(key) ? "https://" + site + "/browse/" + key : ""
}

// A task's draft is what isn't queued yet: leftover seconds and a comment. It
// belongs to the issue it was made on, on one site and account.
function hasDraft(task) { return task.unloggedSeconds > 0 || !!task.comment }

function originOf(data, task) {
  var key = worklogTarget(data, task), account = data.jiraAccount
  return key || awaited(data, task) ? { site: account ? account.site : "", accountId: account ? account.accountId : "", issueKey: key } : null
}

function sameOrigin(a, b) { return !!a.issueKey && a.site === b.site && a.accountId === b.accountId && a.issueKey === b.issueKey }

// The same, or both for an issue still to be made.
function follows(a, b) {
  return sameOrigin(a, b) || (a.issueKey === "" && b.issueKey === "" && a.site !== "" && a.site === b.site && a.accountId === b.accountId)
}

// Before a task's draft is used: one made on another issue is put aside in
// `held`, and one held for this issue comes back. Outside any epic it just
// stays.
function settle(data, task) {
  var here = originOf(data, task)
  if (!here) return
  var held = task.held || []
  if (hasDraft(task)) {
    var from = task.draftOf || (task.jira ? here : cleanOrigin(null, null))
    if (follows(from, here)) return
    held = held.concat([Object.assign({}, from, { seconds: task.unloggedSeconds, comment: task.comment })])
  }
  var back = held.filter(function(h) { return sameOrigin(h, here) })[0]
  held = held.filter(function(h) { return h !== back })
  setDraft(task, here, back ? back.seconds : 0, back ? back.comment : "")
  held.slice(0, -MAX_HELD).forEach(function(h) { keepDraft(data, h, null) })
  if (held.length > 0) task.held = held.slice(-MAX_HELD)
  else delete task.held
}

function setDraft(task, origin, seconds, comment) {
  task.unloggedSeconds = seconds
  task.comment = comment || ""
  if (hasDraft(task)) task.draftOf = origin
  else delete task.draftOf
}

// ---- drafts of Jira tasks no longer here, in data.jiraDrafts: one for each
// issue, on its site and account, until the issue is back or the user discards
// it.

// Keeps a draft: { site, accountId, issueKey, seconds, comment }. Two different
// comments stay apart. Past the limit, the oldest with only seconds goes.
function keepDraft(d, draft, nowMs) {
  if (!d.jiraDrafts) d.jiraDrafts = []
  var known = d.jiraDrafts.filter(function(k) {
    return sameOrigin(k, draft) && (!k.comment || !draft.comment || k.comment === draft.comment)
  })[0]
  if (!known) {
    known = { id: newId(), site: draft.site, accountId: draft.accountId, issueKey: draft.issueKey, seconds: 0, comment: "", at: null }
    d.jiraDrafts.push(known)
  }
  known.seconds = Math.min(MAX_SECONDS, known.seconds + draft.seconds)
  known.comment = known.comment || draft.comment
  if (nowMs !== null) known.at = new Date(nowMs).toISOString()
  while (d.jiraDrafts.length > MAX_DRAFTS) {
    var least = d.jiraDrafts.filter(function(k) { return !k.comment && k.seconds < 60 })[0]
    if (!least) return
    d.jiraDrafts = without(d.jiraDrafts, least.id)
  }
}

// Keeps every draft of a Jira task about to go.
function keepDrafts(d, task, nowMs) {
  if (hasDraft(task)) keepDraft(d, Object.assign({}, task.draftOf || originOf(d, task), { seconds: task.unloggedSeconds, comment: task.comment }), nowMs)
  ;(task.held || []).forEach(function(h) { if (h.issueKey) keepDraft(d, h, nowMs) })
}

function clearDrafts(task) {
  setDraft(task, null, 0, "")
  delete task.held
}

// Drops all time and comments not sent yet for these issues, by key, of this
// site and account.
function dropTime(d, keys, account) {
  function goes(o) { return !!o && keys[o.issueKey] === true && !!account && o.site === account.site && o.accountId === account.accountId }
  d.pendingWorklogs = (d.pendingWorklogs || []).filter(function(w) { return !goes(w) })
  d.jiraDrafts = (d.jiraDrafts || []).filter(function(k) { return !goes(k) })
  d.tasks.forEach(function(t) {
    if (goes(t.draftOf)) setDraft(t, null, 0, "")
    var held = (t.held || []).filter(function(h) { return !goes(h) })
    if (held.length > 0) t.held = held
    else delete t.held
  })
}

// Gives a Jira task that's here the draft kept for its issue.
function regainDraft(d, task) {
  var here = originOf(d, task)
  var back = hasDraft(task) ? null : (d.jiraDrafts || []).filter(function(k) { return sameOrigin(k, here) })[0]
  if (!back) return
  d.jiraDrafts = without(d.jiraDrafts, back.id)
  setDraft(task, here, back.seconds, back.comment)
}

// Whole minutes kept because the queue was full go in it once it has room.
function queueDrafts(d, account, nowMs) {
  ;(d.jiraDrafts || []).forEach(function(k) {
    if (k.seconds < 60 || k.site !== account.site || k.accountId !== account.accountId || d.pendingWorklogs.length >= MAX_WORKLOGS) return
    var started = new Date((k.at ? Date.parse(k.at) : nowMs) - k.seconds * 1000).toISOString()
    var seconds = Math.floor(k.seconds / 60) * 60
    d.pendingWorklogs.push({
      id: k.issueKey + "@" + started, issueKey: k.issueKey, started: started, seconds: seconds,
      attempts: 0, sendingSince: null, problem: "", site: k.site, accountId: k.accountId, comment: k.comment
    })
    k.seconds -= seconds
    k.comment = ""
  })
  d.jiraDrafts = (d.jiraDrafts || []).filter(function(k) { return k.seconds > 0 || k.comment })
}

// Stops a task's timer. With data, a session on a Jira-linked task is queued
// as a worklog in whole minutes; the seconds left over wait in
// unloggedSeconds for the next session. The worklog keeps the site and the
// account the issue came from, and is only ever sent there.
function stop(data, task, nowMs) {
  var running = task.timer && task.timer.isRunning
  var started = running ? task.timer.lastStartedAt : null
  var before = task.timeSpentSeconds || 0
  task.timeSpentSeconds = Math.min(MAX_SECONDS, spent(task, nowMs))
  task.timer = { isRunning: false, lastStartedAt: null }
  if (!data || !running) return
  if (!logs(data, task)) return
  var issueKey = worklogTarget(data, task), waits = awaited(data, task)
  settle(data, task)
  var origin = originOf(data, task)
  var total = Math.min(MAX_SECONDS, task.timeSpentSeconds - before + (task.unloggedSeconds || 0))
  var seconds = Math.floor(total / 60) * 60
  if (!data.pendingWorklogs) data.pendingWorklogs = []
  if (seconds < 60) return setDraft(task, origin, total, task.comment)
  if (data.pendingWorklogs.length >= MAX_WORKLOGS) {
    data.jiraQueueFull = true
    return setDraft(task, origin, total, task.comment)
  }
  var entry = {
    id: (issueKey || waits) + "@" + started, issueKey: issueKey, started: started, seconds: seconds,
    attempts: 0, sendingSince: null, problem: "",
    site: origin.site, accountId: origin.accountId,
    comment: task.comment || ""
  }
  // Once the task is made in Jira, its time goes there instead.
  if (task.create || waits) entry.taskId = waits || task.id
  data.pendingWorklogs.push(entry)
  setDraft(task, origin, total - seconds, "")
}

// A Jira task's status changes only once Jira says so (Jira.js's moved).
function setStatus(data, id, status, nowMs) {
  if (fromJira(data.tasks, id)) return data
  return change(data, function(d) {
    var t = find(d.tasks, id)
    if (!t) return
    stop(d, t, nowMs)
    t.status = status
    t.completedAt = status === "done" ? new Date(nowMs).toISOString() : null
  })
}

function pauseTask(data, id, nowMs) {
  var task = find(data.tasks, id)
  if (!task || !task.timer.isRunning) return data
  return change(data, function(d) { stop(d, find(d.tasks, id), nowMs) })
}

// What the session was about, sent with its worklog.
function setComment(data, id, text) {
  return change(data, function(d) {
    var t = find(d.tasks, id)
    var origin = t ? originOf(d, t) : null
    if (!origin) return
    settle(d, t)
    setDraft(t, origin, t.unloggedSeconds, cleanLine(text, MAX_COMMENT))
  })
}

// One timer runs at a time; starting a to-do task of your own puts it in
// progress.
function toggleTimer(data, id, nowMs) {
  return change(data, function(d) {
    var t = find(d.tasks, id)
    if (!t || t.status === "done") return
    var start = !t.timer.isRunning
    d.tasks.forEach(function(x) { if (x.timer.isRunning) stop(d, x, nowMs) })
    if (!start) return
    settle(d, t)
    if (!t.jira) t.status = "in_progress"
    t.timer = { isRunning: true, lastStartedAt: new Date(nowMs).toISOString() }
  })
}

function addNote(data, text, id, nowMs) {
  if (!clean(text, MAX_TEXT)) return data
  return change(data, function(d) {
    d.notes.unshift({ id: id, text: clean(text, MAX_TEXT), createdAt: new Date(nowMs).toISOString() })
  })
}

function editNote(data, id, text) {
  if (!clean(text, MAX_TEXT)) return data
  return change(data, function(d) { var n = find(d.notes, id); if (n) n.text = clean(text, MAX_TEXT) })
}

function removeNote(data, id) {
  return change(data, function(d) { d.notes = without(d.notes, id) })
}

function runningTask(data) {
  for (var i = 0; i < data.tasks.length; i++) if (data.tasks[i].timer.isRunning) return data.tasks[i]
  return null
}

// How long a timer may run before it's called forgotten: 0 is never.
function alertHours(setting) {
  return setting === "Off" ? 0 : setting === "1 hour" ? 1 : setting === "4 hours" ? 4 : 2
}

// How many times that long this session has lasted.
function overdue(task, hours, nowMs) {
  if (!task || !task.timer.isRunning || hours <= 0) return 0
  return Math.max(0, Math.floor((nowMs - Date.parse(task.timer.lastStartedAt)) / (hours * 3600000)) || 0)
}

// What the bar says beside its icon while a timer runs. show: "Task and time",
// "Time" or "Off".
function barLabel(task, show, nowMs) {
  if (!task || show === "Off") return ""
  var time = clock(spent(task, nowMs))
  if (show === "Time") return time
  var title = Array.from(cleanLine(task.title, MAX_TEXT))
  return (title.length > MAX_BAR ? title.slice(0, MAX_BAR - 1).join("").trim() + "…" : title.join("")) + "  " + time
}

// Somebody else's task in Jira, here only as the branch the user's subtasks
// are on.
function holder(task) { return !!task.jira && task.jira.holder === true }

// A view is "all", "none" (ungrouped), a group's id, or a task's for its
// subtasks. A group shows the subtasks in it too.
function inView(data, view) {
  var branch = view !== "all" && view !== "none" && !find(data.groups, view)
  var groupId = view === "none" ? "" : view
  return data.tasks.filter(function(t) {
    return !holder(t) && (view === "all" || (branch ? t.parentId === view : t.groupId === groupId))
  })
}

// The sidebar's rows: each group, its tasks not done yet, and their subtasks,
// with at most MAX_BRANCH in each. `open` is the task whose page is shown,
// which is always there. A row says its depth, the group it belongs to, whether
// it holds rows, folded or not, and whether it's a task with subtasks (branch),
// `open` counting those not done. A row with `more` stands for the ones left
// out, on the page it goes to.
function tree(data, open) {
  var kids = {}, tops = {}, out = []
  data.tasks.forEach(function(t) {
    var list = t.parentId ? kids : tops, key = t.parentId || t.groupId
    ;(list[key] = list[key] || []).push(t)
  })
  function unfinished(t) { return t.status !== "done" }
  function add(tasks, depth, groupId, goes) {
    tasks.forEach(function(t, i) {
      if (i >= MAX_BRANCH && t.id !== open) return
      var under = kids[t.id] || [], left = under.filter(unfinished)
      var type = typeOf(t) || { name: "", look: "" }
      out.push({ id: t.id, name: cleanLine(t.title, 100), type: type.name, look: type.look, group: groupId, depth: depth, jira: !!t.jira, holds: left.length > 0, folded: t.folded === true,
        branch: under.length > 0, open: left.length, more: 0, goes: "" })
      if (!t.folded) add(left, depth + 1, groupId, t.id)
    })
    if (tasks.length > MAX_BRANCH)
      out.push({ id: "", name: "", group: groupId, depth: depth, jira: false, holds: false, folded: false, branch: false, open: 0, more: tasks.length - MAX_BRANCH, goes: goes })
  }
  data.groups.concat([{ id: "", name: "", folded: data.looseFolded }]).forEach(function(g) {
    var shown = (tops[g.id] || []).filter(function(t) { return t.id === open || [t].concat(kids[t.id] || []).some(unfinished) })
    if (g.id === "" && data.groups.length === 0 && shown.length === 0 && !data.jiraAccount) return
    out.push({ id: g.id || "none", name: g.name, group: g.id, depth: 0, jira: !!g.jira, holds: shown.length > 0, folded: g.folded === true,
      branch: false, open: 0, more: 0, goes: "" })
    add(g.folded ? shown.filter(function(t) { return t.id === open }) : shown, 1, g.id, g.id || "none")
  })
  return out
}

function tally(data, view) {
  var tasks = inView(data, view)
  var done = tasks.filter(function(t) { return t.status === "done" }).length
  return { total: tasks.length, done: done, open: tasks.length - done }
}

function tabId(step) { return step.name ? step.status + ":" + step.name.toLowerCase() : step.status }

// The tabs of a view: To do, In progress and Done, or in an epic's group the
// statuses its tasks have in Jira. A tab without a name is one of the three.
function tabs(data, view) {
  var task = find(data.groups, view) ? null : find(data.tasks, view)
  var group = find(data.groups, task ? task.groupId : view)
  var steps = []
  if (group && group.jira) {
    steps = cleanSteps((group.jira.steps || []).concat(inView(data, group.id)
      .filter(function(t) { return t.jira && t.jira.step })
      .map(function(t) { return { name: t.jira.step, status: t.status } })))
  }
  var out = []
  STATUSES.forEach(function(status) {
    var own = steps.filter(function(s) { return s.status === status })
    out = out.concat(own.length > 0 ? own : [{ name: "", status: status }])
  })
  return out.map(function(s) { return { id: tabId(s), name: s.name, status: s.status } })
}

// What the plain status of each kind tends to be called, in Jira's languages.
var PLAIN = {
  todo: /^(to ?do|da (fare|completare)|open|apert|zu erledigen|a faire|por hacer|pendiente|backlog)/,
  in_progress: /^(in progress|in corso|in arbeit|en cours|en curso|doing)/,
  done: /^(done|fatt[oa]|complet|fertig|termine|finalizad|closed|chius)/
}

// The tab with this id, or else the plainest of the same kind.
function tabFor(tabs, id) {
  var status = String(id).split(":")[0]
  var kind = tabs.filter(function(t) { return t.status === status })
  return find(tabs, id) || kind.filter(function(t) { return PLAIN[status].test(plainText(t.name)) })[0] || kind[0] || tabs[0]
}

// Tasks added by hand have no Jira status: they sit in the plainest tab of
// their kind.
function tabOf(tabs, task) {
  return tabFor(tabs, tabId({ name: task.jira ? task.jira.step || "" : "", status: task.status })).id
}

// A view's tasks in one tab (by default, with one status); finished ones
// latest first.
function tasksIn(data, view, status, tabs) {
  var tasks = inView(data, view).filter(function(t) { return tabs ? tabOf(tabs, t) === status : t.status === status })
  if (String(status).split(":")[0] === "done")
    tasks.sort(function(a, b) { return (Date.parse(b.completedAt) || 0) - (Date.parse(a.completedAt) || 0) })
  // Subtasks follow their task, when it's in the same tab.
  var here = {}, below = {}
  tasks.forEach(function(t) { here[t.id] = true })
  var tops = tasks.filter(function(t) {
    if (!t.parentId || !here[t.parentId]) return true
    ;(below[t.parentId] = below[t.parentId] || []).push(t)
    return false
  })
  return tops.reduce(function(out, t) { return out.concat(t, below[t.id] || []) }, [])
}

// Whether a subtask is listed right under its task in this view.
function under(data, view, tabs, task) {
  var parent = parentOf(data, task)
  if (!parent || holder(parent) || parent.id === view) return false
  return tabs ? tabOf(tabs, parent) === tabOf(tabs, task) : parent.status === task.status
}

// Tasks in no group by their status in Jira: first the ones Jira hasn't yet
// ("waiting"), then a "step" for each status, then the user's own ("here"). A
// subtask stays with its task. Only the user's own make one plain list.
function byStep(data, tasks) {
  var steps = {}, waiting = [], here = [], at = {}
  tasks.forEach(function(t) {
    var list = (t.parentId && at[t.parentId]) || null
    if (!list) {
      var step = t.jira ? t.jira.step : ""
      if (step) list = (steps[step.toLowerCase()] = steps[step.toLowerCase()] || { name: step, tasks: [] }).tasks
      else list = t.jira || t.create ? waiting : here
    }
    at[t.id] = list
    list.push(t)
  })
  var named = Object.keys(steps).sort(function(a, b) { return a.localeCompare(b) }).map(function(k) { return { id: "step", name: steps[k].name, tasks: steps[k].tasks } })
  if (named.length === 0 && waiting.length === 0) return [{ id: "none", name: "", tasks: tasks }]
  return [{ id: "waiting", name: "", tasks: waiting }].concat(named, { id: "here", name: "", tasks: here }).filter(function(s) { return s.tasks.length > 0 })
}

// "all" is split by group, and no group by status in Jira; any other view is
// one section.
function sections(data, view, status, tabs) {
  if (view === "none") return byStep(data, tasksIn(data, view, status, tabs))
  if (view !== "all") return [{ id: view, name: "", tasks: tasksIn(data, view, status, tabs) }]
  return data.groups.map(function(g) { return { id: g.id, name: g.name, tasks: tasksIn(data, g.id, status) } })
    .concat([{ id: "none", name: "", tasks: tasksIn(data, "none", status) }])
    .filter(function(s) { return s.tasks.length > 0 })
}

// Letters only: no capitals, no accents.
function plainText(text) { return String(text).normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase() }

// What has every word of the query, in its text or its Jira key: groups, tasks
// by group with the finished ones last, and notes.
function search(data, query) {
  var words = plainText(query).split(/\s+/).filter(function(w) { return w !== "" })
  function fits(text, jira) {
    text = plainText(text + (jira ? " " + jira.key : ""))
    return words.length > 0 && words.every(function(w) { return text.indexOf(w) >= 0 })
  }
  var tasks = data.tasks.filter(function(t) { return !holder(t) && fits(t.title, t.jira) })
  tasks = tasks.filter(function(t) { return t.status !== "done" }).concat(tasks.filter(function(t) { return t.status === "done" }))
  return {
    groups: data.groups.filter(function(g) { return fits(g.name, g.jira) }),
    sections: data.groups.concat([{ id: "", name: "" }]).map(function(g) {
      return { id: g.id || "none", name: g.name, tasks: tasks.filter(function(t) { return t.groupId === g.id }) }
    }).filter(function(s) { return s.tasks.length > 0 }),
    notes: data.notes.filter(function(n) { return fits(n.text) })
  }
}

// The first `limit` tasks across sections, and how many more there are. Every
// row shown is a live item, so a long list is shown a page at a time. key: tells
// the sections apart, and is the same for the same one later.
function capSections(sections, limit) {
  var left = limit, hidden = 0, out = []
  sections.forEach(function(s) {
    var shown = s.tasks.slice(0, Math.max(0, left))
    hidden += s.tasks.length - shown.length
    left -= shown.length
    if (shown.length > 0) out.push({ key: s.id === "step" ? "step/" + s.name.toLowerCase() : s.id, id: s.id, name: s.name, tasks: shown })
  })
  return { sections: out, hidden: hidden }
}

function clock(seconds) {
  function pad(n) { return (n < 10 ? "0" : "") + n }
  var h = Math.floor(seconds / 3600), m = Math.floor(seconds % 3600 / 60), s = Math.floor(seconds % 60)
  return (h > 0 ? pad(h) + ":" : "") + pad(m) + ":" + pad(s)
}

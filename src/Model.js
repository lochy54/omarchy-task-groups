// Pure task logic: every function that changes data returns a new object.

var STATUSES = ["todo", "in_progress", "done"]
var MAX_TEXT = 2000
var MAX_NAME = 40

function newId() {
  return Date.now().toString(36) + "-" + Math.random().toString(36).slice(2, 8)
}

function empty() { return { version: 1, groups: [], tasks: [], notes: [] } }

function clean(text, max) { return String(text === undefined || text === null ? "" : text).trim().slice(0, max) }

function cleanName(name) { return clean(name, MAX_NAME).replace(/\s+/g, " ") }

// Returns null when the text isn't a task file, so the caller never
// overwrites a file it could not understand.
function parse(text) {
  var raw
  try { raw = JSON.parse(text) } catch (e) { return null }
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) return null
  var keys = ["groups", "tasks", "notes"]
  for (var k = 0; k < keys.length; k++)
    if (raw[keys[k]] !== undefined && !Array.isArray(raw[keys[k]])) return null

  var data = Object.assign(empty(), raw)
  data.groups = data.groups.filter(function(g) { return g && g.id && cleanName(g.name) })
    .map(function(g) { return Object.assign({}, g, { id: String(g.id), name: cleanName(g.name) }) })
  data.groups.forEach(function(g) { if (!(g.slot >= 0)) g.slot = freeSlot(data.groups) })
  var known = {}
  data.groups.forEach(function(g) { known[g.id] = true })
  data.tasks = data.tasks.filter(function(t) { return t && t.id && clean(t.title, MAX_TEXT) }).map(function(t) {
    var timer = t.timer || {}
    return Object.assign({}, t, {
      id: String(t.id),
      title: clean(t.title, MAX_TEXT),
      status: STATUSES.indexOf(t.status) >= 0 ? t.status : "todo",
      groupId: known[t.groupId] ? t.groupId : "",
      timeSpentSeconds: Math.max(0, Number(t.timeSpentSeconds) || 0),
      timer: { isRunning: timer.isRunning === true && !!timer.lastStartedAt, lastStartedAt: timer.lastStartedAt || null }
    })
  })
  data.notes = data.notes.filter(function(n) { return n && n.id && clean(n.text, MAX_TEXT) })
    .map(function(n) { return Object.assign({}, n, { id: String(n.id), text: clean(n.text, MAX_TEXT) }) })
  return data
}

function change(data, fn) {
  var copy = JSON.parse(JSON.stringify(data))
  fn(copy)
  return copy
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

function groupNamed(data, name) {
  var wanted = cleanName(name).toLowerCase()
  for (var i = 0; i < data.groups.length; i++)
    if (data.groups[i].name.toLowerCase() === wanted) return data.groups[i]
  return null
}

function addGroup(data, name, id) {
  if (!cleanName(name) || groupNamed(data, name)) return data
  return change(data, function(d) { d.groups.push({ id: id, name: cleanName(name), slot: freeSlot(d.groups) }) })
}

function renameGroup(data, id, name) {
  var same = groupNamed(data, name)
  if (!cleanName(name) || (same && same.id !== id)) return data
  return change(data, function(d) { var g = find(d.groups, id); if (g) g.name = cleanName(name) })
}

// The group's tasks go with it.
function removeGroup(data, id) {
  return change(data, function(d) {
    d.groups = without(d.groups, id)
    d.tasks = d.tasks.filter(function(t) { return t.groupId !== id })
  })
}

function addTask(data, title, groupId, id, nowMs) {
  if (!clean(title, MAX_TEXT)) return data
  return change(data, function(d) {
    d.tasks.unshift({
      id: id, title: clean(title, MAX_TEXT), status: "todo",
      groupId: find(d.groups, groupId) ? groupId : "",
      createdAt: new Date(nowMs).toISOString(), completedAt: null,
      timeSpentSeconds: 0, timer: { isRunning: false, lastStartedAt: null }
    })
  })
}

function editTask(data, id, title) {
  if (!clean(title, MAX_TEXT)) return data
  return change(data, function(d) { var t = find(d.tasks, id); if (t) t.title = clean(title, MAX_TEXT) })
}

function removeTask(data, id) {
  return change(data, function(d) { d.tasks = without(d.tasks, id) })
}

function setGroup(data, id, groupId) {
  return change(data, function(d) {
    var t = find(d.tasks, id)
    if (t) t.groupId = find(d.groups, groupId) ? groupId : ""
  })
}

function spent(task, nowMs) {
  var total = task.timeSpentSeconds || 0
  if (task.timer && task.timer.isRunning)
    total += Math.max(0, Math.floor((nowMs - Date.parse(task.timer.lastStartedAt)) / 1000) || 0)
  return total
}

function stop(task, nowMs) {
  task.timeSpentSeconds = spent(task, nowMs)
  task.timer = { isRunning: false, lastStartedAt: null }
}

function setStatus(data, id, status, nowMs) {
  return change(data, function(d) {
    var t = find(d.tasks, id)
    if (!t) return
    stop(t, nowMs)
    t.status = status
    t.completedAt = status === "done" ? new Date(nowMs).toISOString() : null
  })
}

// One timer runs at a time; starting a to-do task puts it in progress.
function toggleTimer(data, id, nowMs) {
  return change(data, function(d) {
    var t = find(d.tasks, id)
    if (!t || t.status === "done") return
    var start = !t.timer.isRunning
    d.tasks.forEach(function(x) { if (x.timer.isRunning) stop(x, nowMs) })
    if (!start) return
    t.status = "in_progress"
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

// A view is "all", "none" (ungrouped) or a group's id.
function inView(data, view) {
  if (view === "all") return data.tasks
  var groupId = view === "none" ? "" : view
  return data.tasks.filter(function(t) { return t.groupId === groupId })
}

function tally(data, view) {
  var tasks = inView(data, view)
  var done = tasks.filter(function(t) { return t.status === "done" }).length
  return { total: tasks.length, done: done, open: tasks.length - done }
}

// A view's tasks with one status; finished ones latest first.
function tasksIn(data, view, status) {
  var tasks = inView(data, view).filter(function(t) { return t.status === status })
  if (status === "done")
    tasks.sort(function(a, b) { return (Date.parse(b.completedAt) || 0) - (Date.parse(a.completedAt) || 0) })
  return tasks
}

// "all" is split by group; any other view is one section.
function sections(data, view, status) {
  if (view !== "all") return [{ id: view, name: "", tasks: tasksIn(data, view, status) }]
  return data.groups.map(function(g) { return { id: g.id, name: g.name, tasks: tasksIn(data, g.id, status) } })
    .concat([{ id: "none", name: "", tasks: tasksIn(data, "none", status) }])
    .filter(function(s) { return s.tasks.length > 0 })
}

function clock(seconds) {
  function pad(n) { return (n < 10 ? "0" : "") + n }
  var h = Math.floor(seconds / 3600), m = Math.floor(seconds % 3600 / 60), s = Math.floor(seconds % 60)
  return (h > 0 ? pad(h) + ":" : "") + pad(m) + ":" + pad(s)
}

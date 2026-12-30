.import "Model.js" as Model

// What the phone is shown, and what its commands do, with no I/O. Phone.qml
// does the talking.

var PAGE = "https://lochy54.github.io/task-groups-phone-test/app/"
// The page uses the same ones.
var RELAYS = ["wss://nos.lol", "wss://relay.primal.net", "wss://relay.snort.social", "wss://nostr.mom"]
var MAX_SHOWN = 200          // tasks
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

// How: { codes, colors, types, choose, trouble }.
//   codes    show only the key of what's in Jira, never its title
//   colors   a colour by group id
//   types    the types a project has, by "<project>/task"
//   choose   a status to pick: { task, options }, see Jira.qml's change
//   trouble  the id of a task whose status Jira didn't change
function view(data, how) {
  var types = {}
  function name(title, jira) { return how.codes && jira ? "" : Model.cleanLine(title, 120) }
  var groups = data.groups.map(function(g) {
    var out = { id: g.id, name: name(g.name, g.jira) || g.jira.key, color: how.colors[g.id] || "" }
    if (g.jira) {
      out.project = project(g.jira.key)
      var all = (how.types || {})[out.project + "/task"] || []
      if (all.length > 0) types[out.project] = all.slice(0, 12).map(function(t) { return { id: t.id, name: t.name, look: t.look } })
    }
    return out
  })
  var all = open(data), tasks = all.slice(0, MAX_SHOWN).map(function(t) {
    // One about to be made in Jira is as good as there.
    var type = Model.typeOf(t), parent = Model.parentOf(data, t)
    var out = { id: t.id, title: name(t.title, t.jira || t.create), group: t.groupId, ms: t.timeSpentSeconds * 1000 }
    if (t.jira) out.key = t.jira.key
    if (type) out.look = type.look
    if (t.timer.isRunning) out.since = Date.parse(t.timer.lastStartedAt)
    if (parent) out.under = parent.status !== "done" && !Model.holder(parent) ? parent.id : ""
    if (parent && !out.under) out.of = name(parent.title, parent.jira || parent.create) || (parent.jira ? parent.jira.key : "")
    if (Model.logs(data, t)) out.logs = true
    if (t.create) out.make = t.create.problem ? "stuck" : "wait"
    if (how.trouble === t.id) out.trouble = true
    return out
  })
  var out = { groups: groups, tasks: tasks, types: types, seen: (data.phone || []).slice(-100).map(function(s) { return [s.id, s.how] }), more: all.length - tasks.length }
  if (how.choose && Model.find(data.tasks, how.choose.task))
    out.choose = { task: how.choose.task, options: how.choose.options.slice(0, 20).map(function(o) { return { id: String(o.id), name: Model.cleanLine(o.name, 60) } }) }
  while (tasks.length > 1 && Model.byteLength(JSON.stringify(out)) > MAX_SIZE) {
    tasks.splice(Math.max(1, tasks.length - 10))
    out.more = all.length - tasks.length
  }
  return out
}

function known(data, id) { return (data.phone || []).some(function(s) { return s.id === id }) }

// A command as it came from the phone, or null if it's none.
function clean(c) {
  if (!c || typeof c !== "object" || typeof c.id !== "string" || !ID.test(c.id) || !Number.isFinite(c.at) || ["start", "stop", "done", "add", "status"].indexOf(c["do"]) < 0) return null
  return { id: c.id, "do": c["do"], at: c.at, after: typeof c.after === "string" && ID.test(c.after) ? c.after : "", task: Model.cleanId(c.task), group: Model.cleanId(c.group),
    title: Model.cleanLine(c.title, 255), comment: Model.cleanLine(c.comment, Model.MAX_COMMENT), type: Model.cleanId(c.type), option: Model.cleanId(c.option) }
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

// Carries out a command, once. Gives { data, how, move }: data as it is after,
// with the command noted in it; how it went, "ok" or why not; and the status to
// ask Jira for, { id, want }, or null.
//   gone  the task isn't here, or is done   idle  nothing to do
//   late  too old, or a timer started since is running
//   bad   it makes no sense
function take(data, c, nowMs, types, choose) {
  if (known(data, c.id)) return { data: data, how: "", move: null }
  // A phone whose clock is ahead can't start a timer in the future.
  var at = Math.min(c.at, nowMs), task = Model.find(data.tasks, c.task), next = data, how = "ok", move = null
  var now = Model.runningTask(data)
  function begun(t) { return Date.parse(t.timer.lastStartedAt) }

  if (nowMs - at > LATE) how = "late"
  else if (c["do"] === "add") {
    var group = Model.find(data.groups, c.group)
    if (!c.title || (c.group && !group)) how = c.title ? "gone" : "bad"
    else {
      next = Model.addTask(data, c.title, c.group, c.id, at)
      if (group && group.jira) {
        var where = project(group.jira.key) + "/task", type = Model.find((types || {})[where] || [], c.type)
        next = Model.forJira(next, c.id, type ? Object.assign({ "for": where }, type) : null)
      }
    }
  } else if (!task || task.status === "done" || Model.holder(task)) how = "gone"
  else if (c["do"] === "start") {
    if (now === task) how = "idle"
    else if (now && begun(now) > at) how = "late"
    else {
      next = Model.toggleTimer(data, task.id, at)
      if (task.jira && task.status === "todo") move = { id: task.id, want: { status: "in_progress" } }
    }
  } else if (c["do"] === "stop") {
    if (now !== task) how = "idle"
    else {
      if (c.comment) next = Model.setComment(next, task.id, c.comment)
      next = Model.pauseTask(next, task.id, Math.max(at, begun(task)))
    }
  } else if (c["do"] === "done") {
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

// The lines of `qrencode -t ASCII` as rows of true and false.
function squares(text) {
  return text.split("\n").filter(function(l) { return l.length > 0 }).map(function(l) {
    var row = []
    for (var i = 0; i < l.length; i += 2) row.push(l[i] === "#")
    return row
  })
}

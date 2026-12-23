.import "Model.js" as Model
.import "Create.js" as Create

// Jira Cloud logic with no I/O: settings, mapping search results onto the task
// data, and the worklog queue. Jira.qml does the requests.

var EMAIL = /^[^"\\\s]{3,254}$/
var TOKEN = /^[A-Za-z0-9_=+\/.-]{16,1024}$/

// What the settings say, and which of them stop Jira from working.
function checkSettings(settings) {
  settings = settings || {}
  var site = String(settings.jiraSite || "").trim().toLowerCase()
  var email = String(settings.jiraEmail || "").trim()
  var problems = []
  if (!Model.JIRA_SITE.test(site)) problems.push("site")
  if (!EMAIL.test(email) || email.indexOf("@") < 1) problems.push("email")
  return { on: settings.jira === "On", site: site, email: email, problems: problems }
}

// The site from what someone types or pastes: a bare name, an address, or a
// whole link to a page in Jira.
function siteFrom(text) {
  var site = String(text || "").trim().toLowerCase().replace(/^https?:\/\//, "").replace(/[\/?#].*$/, "")
  return site !== "" && site.indexOf(".") < 0 ? site + ".atlassian.net" : site
}

// statLine is `stat -c '%a %u'` of the token file, or "" if there is none.
// Only the owner may read it.
function tokenProblem(statLine, uid) {
  var parts = String(statLine || "").trim().split(" ")
  if (parts.length !== 2) return "missing"
  if (parts[1] !== String(uid)) return "owner"
  if (!/^[0-7]?[0-7]00$/.test(parts[0])) return "mode"
  return ""
}

function cleanToken(text) {
  var token = String(text || "").trim()
  return TOKEN.test(token) ? token : null
}

// ---- reading Jira

// The user's epics, and those made here for somebody else: sync() tells them
// from the others the user created.
var EPIC_JQL = "(assignee = currentUser() OR creator = currentUser()) AND issuetype = Epic AND statusCategory != Done"
var TASK_JQL = "assignee = currentUser() AND (statusCategory != Done OR updated >= -14d)"
var FIELDS = ["summary", "status", "parent", "issuetype", "updated", "assignee"]
var STATUS_OF = { "new": "todo", "indeterminate": "in_progress", "done": "done" }

function category(fields) {
  var key = fields && fields.status && fields.status.statusCategory && fields.status.statusCategory.key
  return STATUS_OF[key] !== undefined ? key : "new"
}

function isEpic(fields) {
  return !!(fields && fields.issuetype && fields.issuetype.hierarchyLevel === 1)
}

function isSubtask(fields) {
  return !!(fields && fields.issuetype && (fields.issuetype.subtask === true || fields.issuetype.hierarchyLevel === -1))
}

// Whether it's an epic, or something that holds epics.
function isAbove(fields) {
  return !!(fields && fields.issuetype && fields.issuetype.hierarchyLevel > 0)
}

// The epic a task is in, while it isn't done.
function epicOf(issue) {
  var parent = issue.fields.parent
  return valid(parent) && isEpic(parent.fields) && category(parent.fields) !== "done" ? parent : null
}

// Where a task goes: { epic }, null for one in no epic. null when it doesn't
// show: what's above tasks, and what's in an epic that's done.
function placeFor(issue) {
  var epic = epicOf(issue)
  return epic || (!issue.fields.parent && !isAbove(issue.fields)) ? { epic: epic } : null
}

// The tasks the user's subtasks are in that a search didn't find, being
// somebody else's: a subtask alone doesn't say its epic.
function missingParents(tasks) {
  var found = {}, out = []
  ;(tasks || []).forEach(function(t) { if (valid(t)) found[String(t.id)] = true })
  ;(tasks || []).forEach(function(t) {
    if (!valid(t) || !isSubtask(t.fields) || !valid(t.fields.parent)) return
    var id = String(t.fields.parent.id)
    if (!found[id]) out.push(id)
    found[id] = true
  })
  return out
}

function valid(issue) {
  return !!(issue && typeof issue === "object" && Model.JIRA_KEY.test(issue.key)
    && Model.JIRA_ID.test(String(issue.id)) && issue.fields && typeof issue.fields === "object")
}

function groupIdFor(epicId) { return "jira-" + epicId }

// The task an issue already is here: linked to it, or made from here with no
// answer yet.
function taskOf(d, issue) {
  var id = String(issue.id), made = Create.mark(issue)
  return d.tasks.filter(function(t) { return t.jira ? t.jira.id === id : !!t.create && t.id === made })[0] || null
}

function statusOf(fields) { return STATUS_OF[category(fields)] }

function stepName(fields) { return Model.cleanLine(fields.status && fields.status.name, 60) }

// The project part of an issue key.
function project(key) { return key.slice(0, key.lastIndexOf("-")) }

// Those whose statuses make tabs.
function projects(tasks) {
  var seen = {}
  ;(tasks || []).forEach(function(t) { if (valid(t) && (isSubtask(t.fields) || placeFor(t))) seen[project(t.key)] = true })
  return Object.keys(seen)
}

// Statuses by issue type, from /project/<key>/statuses.
function projectSteps(types) {
  var out = {}
  ;(Array.isArray(types) ? types : []).forEach(function(type) {
    if (!type || !Array.isArray(type.statuses)) return
    out[String(type.id)] = Model.cleanSteps(type.statuses.map(function(s) {
      var key = s && s.statusCategory ? s.statusCategory.key : ""
      return { name: s && s.name, status: STATUS_OF[key] }
    }))
  })
  return out
}

// Whether what's in data came from this account on this site. A file from
// 1.3.0 doesn't say which site: the same account is taken to be on the same.
function sameSource(known, account) {
  return !!known && known.accountId === account.accountId && (known.site === account.site || !known.site)
}

// Takes Jira tasks out, keeping their time and comments not sent yet.
function takeOut(d, goes, nowMs) {
  d.tasks.forEach(function(t) {
    if (!goes(t)) return
    if (t.timer.isRunning) Model.stop(d, t, nowMs)
    Model.keepDrafts(d, t, nowMs)
  })
  d.tasks = d.tasks.filter(function(t) { return !goes(t) })
}

// Drops these groups and the Jira tasks in them. Tasks added there by hand are
// the user's own, so they stay, outside any group, with the seconds and the
// comment that couldn't be queued. Timers stop first, while their time still
// has an issue to go to.
function dropGroups(d, gone, nowMs) {
  d.tasks.forEach(function(t) { if (gone[t.groupId] && t.timer.isRunning) Model.stop(d, t, nowMs) })
  takeOut(d, function(t) { return gone[t.groupId] && !!t.jira }, nowMs)
  d.tasks.forEach(function(t) {
    if (!gone[t.groupId]) return
    t.groupId = ""
    Model.dropCreate(d, t)
  })
  d.groups = d.groups.filter(function(g) { return !gone[g.id] })
}

// The same for what's in no epic.
function dropLoose(d, nowMs) {
  takeOut(d, function(t) { return !!t.jira }, nowMs)
  d.tasks.forEach(function(t) { if (t.create) Model.dropCreate(d, t) })
}

// After disconnecting: everything from Jira goes. Tasks added by hand stay,
// and so do worklogs not sent yet, for when the same account connects again.
function forget(data, nowMs) {
  var d = Model.copy(data)
  var all = {}
  d.groups.forEach(function(g) { if (g.jira) all[g.id] = true })
  dropGroups(d, all, nowMs)
  dropLoose(d, nowMs)
  d.jiraAccount = null
  d.jiraHidden = 0
  delete d.looseSteps
  return Model.tidy(d)
}

// Makes the Jira part of data match a search: epics assigned to the user, and
// the user's tasks, in an epic or in none, with their subtasks. Groups and
// tasks made by hand are left alone. options.complete is false when Jira didn't send
// everything: then nothing is removed. options.steps holds projectSteps() by
// project, and options.parents the issues missingParents() asked for.
function sync(data, epics, tasks, account, nowMs, options) {
  var complete = !options || options.complete !== false
  var steps = (options && options.steps) || {}
  var d = Model.copy(data)
  if (!d.pendingWorklogs) d.pendingWorklogs = []

  // Another site or account: ids mean something else there, so start afresh.
  if (!sameSource(d.jiraAccount, account)) {
    var old = {}
    d.groups.forEach(function(g) { if (g.jira) old[g.id] = true })
    dropGroups(d, old, nowMs)
    dropLoose(d, nowMs)
  }
  d.jiraAccount = { accountId: account.accountId, displayName: Model.clean(account.displayName, 100), site: account.site }

  // Which epics get a group: the user's, and those with tasks or subtasks of
  // the user's.
  var wanted = {}, order = []
  function want(issue, mine, updated) {
    var id = String(issue.id)
    if (!wanted[id]) {
      wanted[id] = { key: issue.key, id: id, summary: issue.fields.summary, mine: false, updated: 0, steps: [] }
      order.push(id)
    }
    if (mine) wanted[id].mine = true
    wanted[id].updated = Math.max(wanted[id].updated, Date.parse(updated) || 0)
  }
  ;(epics || []).forEach(function(e) {
    if (!valid(e) || !isEpic(e.fields) || category(e.fields) === "done") return
    var who = e.fields.assignee
    var mine = who === undefined || (who !== null && who.accountId === account.accountId)
    var known = Model.find(d.groups, groupIdFor(e.id))
    if (mine || Create.mark(e) !== "" || (known && known.jira && known.jira.own)) want(e, mine, e.fields.updated)
  })
  // Every task to show, with its epic: those that hold others come first. byId
  // holds placeFor() by issue id.
  var found = [], byId = {}, loose = { steps: [] }
  function show(t, epic, parentId, holds) {
    if (epic) want(epic, false, t.fields.updated)
    var types = steps[project(t.key)] || {}
    var type = t.fields.issuetype ? String(t.fields.issuetype.id) : ""
    var into = epic ? wanted[String(epic.id)] : loose
    if (!holds) into.steps = into.steps.concat(types[type] || [])
    found.push({ issue: t, epicId: epic ? String(epic.id) : "", parentId: parentId, holder: holds })
  }
  var own = (tasks || []).filter(valid)
  own.forEach(function(t) {
    var place = isSubtask(t.fields) ? null : placeFor(t)
    if (!place) return
    byId[String(t.id)] = place
    show(t, place.epic, "", false)
  })
  var others = {}
  ;((options && options.parents) || []).forEach(function(t) { if (valid(t) && placeFor(t)) others[String(t.id)] = t })
  own.filter(function(t) { return isSubtask(t.fields) && valid(t.fields.parent) }).forEach(function(t) {
    var id = String(t.fields.parent.id)
    if (!byId[id] && others[id]) {
      var who = others[id].fields.assignee
      byId[id] = placeFor(others[id])
      show(others[id], byId[id].epic, "", !who || who.accountId !== account.accountId)
    }
    if (byId[id]) show(t, byId[id].epic, id, false)
  })
  found = found.filter(function(f) { return f.parentId === "" }).concat(found.filter(function(f) { return f.parentId !== "" }))

  // Room left after the groups that stay anyway. Epics holding tasks added by
  // hand come first, then the most recently updated.
  var shown = {}, holding = {}
  d.groups.forEach(function(g) { if (g.jira) shown[g.jira.id] = true })
  d.tasks.forEach(function(t) {
    var g = !t.jira && t.groupId ? Model.find(d.groups, t.groupId) : null
    if (g && g.jira) holding[g.jira.id] = true
  })
  // One made here moments ago may not be in the search yet.
  function stays(g) { return !g.jira || (!wanted[g.jira.id] && (!complete || Create.fresh(g.jira, nowMs))) }
  var staying = d.groups.filter(stays).length
  var room = Math.max(0, Model.MAX_GROUPS - staying)
  function rank(id) { return holding[id] ? 2 : !complete && shown[id] ? 1 : 0 }
  order.sort(function(a, b) { return rank(b) - rank(a) || wanted[b].updated - wanted[a].updated })
  var kept = {}
  order.slice(0, room).forEach(function(id) { kept[id] = true })
  d.jiraHidden = Math.max(0, order.length - room)

  // Without an answer about statuses, the ones known before stay.
  var some = found.some(function(f) { return f.epicId === "" && !f.holder })
  Model.withLooseSteps(d, loose.steps.length > 0 ? loose.steps : some || !complete ? d.looseSteps : [])

  var gone = {}
  d.groups.forEach(function(g) { if (!stays(g) && !kept[g.jira.id]) gone[g.id] = true })
  dropGroups(d, gone, nowMs)

  order.forEach(function(id) {
    if (!kept[id]) return
    var e = wanted[id]
    var name = Model.cleanName(e.summary) || e.key
    var g = Model.find(d.groups, groupIdFor(id))
    var link = { key: e.key, id: id, mine: e.mine, steps: Model.cleanSteps(e.steps) }
    if (g) {
      // Without an answer about statuses, the ones known before stay.
      if (link.steps.length === 0) link.steps = g.jira.steps || []
      if (g.jira.own) link.own = true
      Model.withFill(link, g.jira.fill)
      g.name = name
      g.jira = link
    } else {
      d.groups.push({ id: groupIdFor(id), name: name, slot: Model.freeSlot(d.groups), jira: link })
    }
  })

  // Tasks: title, epic, task they're in and status are always Jira's.
  var present = {}, hereOf = {}
  found.forEach(function(f) {
    var t = f.issue
    if ((f.epicId !== "" && !kept[f.epicId]) || (f.parentId !== "" && !hereOf[f.parentId])) return
    var task = taskOf(d, t)
    if (task && !task.jira) Create.link(d, task, t, nowMs)
    if (!task) {
      if (d.tasks.length >= Model.MAX_TASKS) return
      task = {
        id: "jira-" + t.id, title: "", status: "todo", groupId: "", createdAt: new Date(nowMs).toISOString(), completedAt: null,
        timeSpentSeconds: 0, unloggedSeconds: 0, comment: "", timer: { isRunning: false, lastStartedAt: null },
        jira: { key: t.key, id: String(t.id), step: "" }
      }
      d.tasks.unshift(task)
    }
    present[task.id] = true
    hereOf[String(t.id)] = task.id
    if (!f.holder) delete task.jira.holder
    else if (!Model.holder(task)) {
      // No longer the user's: what they still had to send leaves with it.
      if (task.timer.isRunning) Model.stop(d, task, nowMs)
      Model.keepDrafts(d, task, nowMs)
      Model.clearDrafts(task)
      task.jira.holder = true
    }
    delete task.jira.since
    task.title = Model.clean(t.fields.summary, Model.MAX_TEXT) || t.key
    task.groupId = f.epicId ? groupIdFor(f.epicId) : ""
    Model.withParent(task, hereOf[f.parentId])
    // An issue moved to another project has another key: drafts follow.
    ;[task].concat(Model.childrenOf(d, task.id)).forEach(function(x) {
      if (x.draftOf && x.draftOf.issueKey === task.jira.key) x.draftOf.issueKey = t.key
    })
    task.jira.key = t.key
    if (t.fields.issuetype) Model.withType(task.jira, t.fields.issuetype.name, Create.lookOf(t.fields.issuetype))
    // Its parts in the order a file has them, so that nothing seems to change.
    task.jira = Model.cleanTaskJira(task.jira)
    if (!f.holder) Model.regainDraft(d, task)
    setStep(d, task, { name: stepName(t.fields), status: statusOf(t.fields) }, nowMs)
  })

  // Jira tasks no longer in the search: unassigned, or closed long ago.
  if (complete) {
    var left = function(t) { return !!t.jira && !present[t.id] && !Create.fresh(t.jira, nowMs) }
    // Time on a subtask kept here is logged on its task, while it's there.
    d.tasks.forEach(function(t) {
      var parent = Model.parentOf(d, t)
      if (t.timer.isRunning && parent && left(parent)) Model.stop(d, t, nowMs)
    })
    takeOut(d, left, nowMs)
  }
  Model.queueDrafts(d, account, nowMs)
  return Model.tidy(d)
}

// Discards a draft kept for a task no longer here.
function dropDraft(data, id) {
  var d = Model.copy(data)
  d.jiraDrafts = Model.without(d.jiraDrafts, id)
  return d
}

// ---- status changes, made in Jira first

// Puts a task in the status Jira has it in.
function setStep(d, task, step, nowMs) {
  if (step.status === "done" && task.timer.isRunning) Model.stop(d, task, nowMs)
  if (step.status !== "done") task.completedAt = null
  else if (task.status !== "done" || !task.completedAt) task.completedAt = new Date(nowMs).toISOString()
  task.status = step.status
  task.jira.step = Model.cleanLine(step.name, 60)
}

function moved(data, taskId, step, nowMs) {
  var d = Model.copy(data)
  var task = Model.find(d.tasks, taskId)
  if (task && task.jira) setStep(d, task, step, nowMs)
  return d
}

// What /transitions offers a task, leaving out the status it is in. `via` is
// the transition's own name.
function options(transitions, task) {
  return (Array.isArray(transitions) ? transitions : []).filter(function(t) {
    return t && Model.JIRA_ID.test(t.id) && t.isAvailable !== false && t.to && t.to.statusCategory
      && STATUS_OF[t.to.statusCategory.key] && Model.cleanLine(t.to.name, 60)
  }).map(function(t) {
    return { id: String(t.id), name: Model.cleanLine(t.to.name, 60), status: STATUS_OF[t.to.statusCategory.key], via: Model.cleanLine(t.name, 60) }
  }).filter(function(o) {
    return !(o.status === task.status && o.name === task.jira.step)
  }).slice(0, Model.MAX_STEPS)
}

// The one option that gives the wanted status, or null when there are none or
// several to choose from.
function choose(options, want) {
  var fits = options.filter(function(o) { return o.status === want.status })
  return fits.length === 1 ? fits[0] : null
}

// Jira's search can lag a few seconds behind a change. recent holds, by issue
// id, the statuses just confirmed; until they expire they win over a search.
function withRecent(tasks, recent, nowMs) {
  var key = { todo: "new", in_progress: "indeterminate", done: "done" }
  ;(tasks || []).forEach(function(t) {
    var r = valid(t) ? recent[String(t.id)] : null
    if (r && nowMs < r.until) t.fields.status = { name: r.name, statusCategory: { key: key[r.status] } }
  })
  return tasks
}

// ---- the worklog queue

function target(data, task) { return Model.worklogTarget(data, task) }

var CLAIM_MS = 2 * 60 * 1000

// Whether a worklog was made for this account ({ accountId, site }). Any other
// is never sent: its issue key means nothing there, or somebody else's issue.
function belongs(entry, account) {
  return !!account && !!entry.site && entry.site === account.site && entry.accountId === account.accountId
}

// Worklogs that won't go out on their own: refused by Jira, or made for
// another site or account.
function unsendable(data) {
  return (data.pendingWorklogs || []).filter(function(w) { return w.problem === "rejected" || !belongs(w, data.jiraAccount) })
}

// The next worklog to send: this account's, not refused by Jira, and not being
// sent right now (a claim older than two minutes is taken to have died).
function nextToSend(data, nowMs, account) {
  var list = data.pendingWorklogs || []
  for (var i = 0; i < list.length; i++) {
    var w = list[i]
    if (w.problem !== "" || !belongs(w, account)) continue
    if (w.sendingSince && nowMs - Date.parse(w.sendingSince) < CLAIM_MS) continue
    if (!w.issueKey) continue
    // Its task is about to have an issue of its own.
    var task = w.taskId ? Model.find(data.tasks, w.taskId) : null
    if (task && task.create) continue
    return w
  }
  return null
}

// Whether an earlier try may have reached Jira: then Jira's worklogs are
// checked before posting again.
function uncertain(entry, nowMs) {
  return entry.attempts > 0 || (!!entry.sendingSince && nowMs - Date.parse(entry.sendingSince) >= CLAIM_MS)
}

function update(data, id, fn) {
  var d = Model.copy(data)
  var w = Model.find(d.pendingWorklogs || [], id)
  if (w) fn(d, w)
  return d
}

function claim(data, id, nowMs) {
  return update(data, id, function(d, w) { w.sendingSince = new Date(nowMs).toISOString(); w.attempts++ })
}

function released(data, id) {
  return update(data, id, function(d, w) { w.sendingSince = null })
}

function rejected(data, id) {
  return update(data, id, function(d, w) { w.sendingSince = null; w.problem = "rejected" })
}

function remove(data, id) {
  return update(data, id, function(d) {
    d.pendingWorklogs = Model.without(d.pendingWorklogs, id)
    d.jiraQueueFull = false
  })
}

function sent(data, id) { return remove(data, id) }
function discard(data, id) { return remove(data, id) }

// Whether Jira already holds this worklog: same author, same length, started
// within a minute.
function alreadyLogged(entry, worklogs, accountId) {
  var at = Date.parse(entry.started)
  return (worklogs || []).some(function(w) {
    return w && w.author && w.author.accountId === accountId && w.timeSpentSeconds === entry.seconds
      && Math.abs(Date.parse(w.started) - at) <= 60000
  })
}

// Jira wants "2026-12-19T09:30:00.000+0000".
function startedFormat(iso) {
  return new Date(Date.parse(iso)).toISOString().replace("Z", "+0000")
}

// The body of a worklog; the comment in Jira's document format.
function worklogBody(entry) {
  var body = { timeSpentSeconds: entry.seconds, started: startedFormat(entry.started) }
  if (entry.comment) body.comment = Model.richText(entry.comment)
  return body
}

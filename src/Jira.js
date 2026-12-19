.import "Model.js" as Model

// Jira Cloud logic with no I/O: settings, mapping search results onto the task
// data, and the worklog queue. Jira.qml does the requests.

var SITE = /^[a-z0-9][a-z0-9-]*\.atlassian\.net$/
var EMAIL = /^[^"\\\s]{3,254}$/
var TOKEN = /^[A-Za-z0-9_=+\/.-]{16,1024}$/

// What the settings say, and which of them stop Jira from working.
function checkSettings(settings) {
  settings = settings || {}
  var site = String(settings.jiraSite || "").trim().toLowerCase()
  var email = String(settings.jiraEmail || "").trim()
  var problems = []
  if (!SITE.test(site)) problems.push("site")
  if (!EMAIL.test(email) || email.indexOf("@") < 1) problems.push("email")
  return { on: settings.jira === "On", site: site, email: email, problems: problems }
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

var EPIC_JQL = "assignee = currentUser() AND issuetype = Epic AND statusCategory != Done"
var TASK_JQL = "assignee = currentUser() AND parent is not EMPTY AND issuetype not in subTaskIssueTypes()"
  + " AND (statusCategory != Done OR updated >= -14d)"
var FIELDS = ["summary", "status", "parent", "issuetype", "updated"]
var STATUS_OF = { "new": "todo", "indeterminate": "in_progress", "done": "done" }

function category(fields) {
  var key = fields && fields.status && fields.status.statusCategory && fields.status.statusCategory.key
  return STATUS_OF[key] !== undefined ? key : "new"
}

function isEpic(fields) {
  return !!(fields && fields.issuetype && fields.issuetype.hierarchyLevel === 1)
}

function valid(issue) {
  return !!(issue && typeof issue === "object" && Model.JIRA_KEY.test(issue.key)
    && Model.JIRA_ID.test(String(issue.id)) && issue.fields && typeof issue.fields === "object")
}

function groupIdFor(epicId) { return "jira-" + epicId }
function taskIdFor(issueId) { return "jira-" + issueId }

// Makes the Jira part of data match a search: epics assigned to the user, and
// the user's tasks under an epic. Groups and tasks made by hand are left
// alone, except tasks added to an epic's group, which go with the group.
function sync(data, epics, tasks, account, nowMs) {
  var d = Model.copy(data)
  if (!d.pendingWorklogs) d.pendingWorklogs = []

  // Which epics get a group: the user's, and the parents of the user's tasks.
  var wanted = {}, order = []
  function want(issue, mine, updated) {
    var id = String(issue.id)
    if (!wanted[id]) {
      wanted[id] = { key: issue.key, id: id, summary: issue.fields.summary, mine: false, updated: 0 }
      order.push(id)
    }
    if (mine) wanted[id].mine = true
    wanted[id].updated = Math.max(wanted[id].updated, Date.parse(updated) || 0)
  }
  ;(epics || []).forEach(function(e) {
    if (valid(e) && isEpic(e.fields) && category(e.fields) !== "done") want(e, true, e.fields.updated)
  })
  var mineTasks = []
  ;(tasks || []).forEach(function(t) {
    if (!valid(t)) return
    var parent = t.fields.parent
    if (!valid(parent) || !isEpic(parent.fields) || category(parent.fields) === "done") return
    want(parent, false, t.fields.updated)
    mineTasks.push(t)
  })

  // Room left after the manual groups; the most recently updated epics win.
  var manual = d.groups.filter(function(g) { return !g.jira }).length
  var room = Math.max(0, Model.MAX_GROUPS - manual)
  order.sort(function(a, b) { return wanted[b].updated - wanted[a].updated })
  var kept = {}
  order.slice(0, room).forEach(function(id) { kept[id] = true })
  d.jiraHidden = Math.max(0, order.length - room)

  // Groups whose epic went: their tasks go too, timers stopped first.
  var gone = {}
  d.groups.forEach(function(g) { if (g.jira && !kept[g.jira.id]) gone[g.id] = true })
  d.tasks.forEach(function(t) { if (gone[t.groupId] && t.timer.isRunning) Model.stop(d, t, nowMs) })
  d.tasks = d.tasks.filter(function(t) { return !gone[t.groupId] })
  d.groups = d.groups.filter(function(g) { return !gone[g.id] })

  order.forEach(function(id) {
    if (!kept[id]) return
    var e = wanted[id]
    var name = Model.cleanName(e.summary) || e.key
    var g = Model.find(d.groups, groupIdFor(id))
    if (g) {
      g.name = name
      g.jira = { key: e.key, id: id, mine: e.mine }
    } else {
      d.groups.push({ id: groupIdFor(id), name: name, slot: Model.freeSlot(d.groups), jira: { key: e.key, id: id, mine: e.mine } })
    }
  })

  // Tasks: Jira's title always; Jira's status only when it changed on Jira.
  var present = {}
  mineTasks.forEach(function(t) {
    var epicId = String(t.fields.parent.id)
    if (!kept[epicId]) return
    var id = taskIdFor(t.id)
    var cat = category(t.fields)
    var title = Model.clean(t.fields.summary, Model.MAX_TEXT) || t.key
    present[id] = true
    var task = Model.find(d.tasks, id)
    if (!task) {
      if (d.tasks.length >= Model.MAX_TASKS) return
      d.tasks.unshift({
        id: id, title: title, status: STATUS_OF[cat], groupId: groupIdFor(epicId),
        createdAt: new Date(nowMs).toISOString(), completedAt: cat === "done" ? new Date(nowMs).toISOString() : null,
        timeSpentSeconds: 0, unloggedSeconds: 0, timer: { isRunning: false, lastStartedAt: null },
        jira: { key: t.key, id: String(t.id), seen: cat }
      })
      return
    }
    task.title = title
    task.groupId = groupIdFor(epicId)
    if (task.jira.seen !== cat) {
      var status = STATUS_OF[cat]
      if (status !== task.status) {
        if (status !== "in_progress") Model.stop(d, task, nowMs)
        task.status = status
        task.completedAt = status === "done" ? new Date(nowMs).toISOString() : null
      }
    }
    task.jira = { key: t.key, id: String(t.id), seen: cat }
  })

  // Jira tasks no longer in the search: unassigned, or closed long ago.
  d.tasks.forEach(function(t) { if (t.jira && !present[t.id] && t.timer.isRunning) Model.stop(d, t, nowMs) })
  d.tasks = d.tasks.filter(function(t) { return !t.jira || present[t.id] })

  if (account && typeof account.accountId === "string")
    d.jiraAccount = { accountId: account.accountId, displayName: Model.clean(account.displayName, 100) }
  return d
}

// ---- the worklog queue

function target(data, task) { return Model.worklogTarget(data, task) }

var CLAIM_MS = 2 * 60 * 1000

// The next worklog to send: not refused by Jira, and not being sent right now
// (a claim older than two minutes is taken to have died).
function nextToSend(data, nowMs) {
  var list = data.pendingWorklogs || []
  for (var i = 0; i < list.length; i++) {
    var w = list[i]
    if (w.problem !== "") continue
    if (w.sendingSince && nowMs - Date.parse(w.sendingSince) < CLAIM_MS) continue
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

.import "Model.js" as Model
.import "Create.js" as Create
.import "Jira.js" as Jira

// Changing and deleting what's in Jira already, with no I/O. JiraEdit.qml does
// the requests.

// The issue behind a group or a task here, or null for one of the user's own.
function issueOf(data, id) {
  var group = Model.find(data.groups, id), it = group || Model.find(data.tasks, id)
  return it && it.jira ? { id: it.jira.id, key: it.jira.key, epic: !!group, title: group ? group.name : it.title } : null
}

function cleanTitle(text) { return Model.cleanLine(text, 255) }

function renamed(data, id, title) {
  return Model.change(data, function(d) {
    var group = Model.find(d.groups, id), task = Model.find(d.tasks, id)
    if (group && group.jira) group.name = Model.cleanName(title) || group.jira.key
    else if (task && task.jira) task.title = Model.clean(title, Model.MAX_TEXT) || task.jira.key
  })
}

// Takes out what Jira no longer has: a task with its subtasks, or an epic's
// group, whose tasks go on without it in Jira. With purge, so does the time for
// it that wasn't sent: there's nowhere left to send it.
function deleted(data, id, nowMs, purge) {
  var issue = issueOf(data, id)
  if (!issue) return data
  return Model.change(data, function(d) {
    var keys = {}
    keys[issue.key] = true
    if (issue.epic) {
      var gone = {}
      gone[id] = true
      Jira.dropGroups(d, gone, nowMs)
    } else {
      var goes = function(t) { return t.id === id || (t.parentId === id && !!t.jira) }
      d.tasks.forEach(function(t) {
        if (goes(t)) keys[t.jira.key] = true
        // Time on a subtask kept here is logged on this one.
        else if (t.parentId === id && t.timer.isRunning) Model.stop(d, t, nowMs)
      })
      Jira.takeOut(d, goes, nowMs)
    }
    if (purge) Model.dropTime(d, keys, d.jiraAccount)
    Model.tidy(d)
  })
}

// Jira's search can lag behind a change. edits holds, by issue id, the titles
// just saved and what was just deleted: { titles: { title, until }, gone: until }.
function settle(issues, edits, nowMs) {
  function gone(issue) { return !!issue && nowMs < (edits.gone[String(issue.id)] || 0) }
  function title(issue) {
    var t = issue && issue.fields ? edits.titles[String(issue.id)] : null
    if (t && nowMs < t.until) issue.fields.summary = t.title
  }
  return (issues || []).filter(function(i) {
    if (!i || !i.fields) return false
    if (gone(i) || (gone(i.fields.parent) && Jira.isSubtask(i.fields))) return false
    if (gone(i.fields.parent)) delete i.fields.parent
    title(i)
    title(i.fields.parent)
    return true
  })
}

// ---- deleting

// What goes with an issue, for the question before deleting it. who: whose it
// is, when it isn't the user's.
function about(json, account) {
  var f = (json && json.fields) || {}, who = f.assignee
  return {
    key: Model.JIRA_KEY.test(json.key) ? json.key : "",
    title: cleanTitle(f.summary),
    subtasks: (Array.isArray(f.subtasks) ? f.subtasks : []).filter(function(s) { return s && Model.JIRA_KEY.test(s.key) }).map(function(s) { return s.key }),
    seconds: Math.max(0, Math.floor(Number(f.aggregatetimespent || f.timespent)) || 0),
    who: who && who.accountId !== account.accountId ? Model.cleanLine(who.displayName, 100) : ""
  }
}

// Whether the user has already been told all this. Time may have been added
// meanwhile, by the user's own worklogs too.
function sameAbout(a, b) {
  return a.key === b.key && a.who === b.who && a.subtasks.slice().sort().join() === b.subtasks.slice().sort().join()
}

// ---- the form

// What a field of an issue holds, as the form has it: a text or a list of
// choices. undefined when the form can't show all of it.
function rawOf(field, v) {
  if (v === undefined || v === null) return field.kind === "many" ? [] : ""
  if (field.kind === "one") return String(v.id) + (v.child ? ">" + v.child.id : "")
  if (field.kind === "many") return Array.isArray(v) ? v.map(function(x) { return String(x.id) }) : undefined
  if (field.kind === "words") return Array.isArray(v) ? v.join(" ") : undefined
  if (field.kind === "user") return String(v.accountId || "")
  if (field.kind === "number") return String(v)
  return typeof v === "string" && v.length <= 250 && !/[\r\n]/.test(v) ? v : undefined
}

function person(u) { return { value: u.accountId, label: Model.cleanLine(u.displayName, 100) || u.accountId } }

// An issue read with ?expand=editmeta, as a form: { name, assignee, assignable,
// fields, values, later, people }. later: names of the fields to change in
// Jira itself, and people: those it names. null when the user can't edit it.
function formOf(json) {
  var can = (json && json.editmeta && json.editmeta.fields) || {}, has = (json && json.fields) || {}
  if (!can.summary) return null
  var meta = Create.meta("", Object.keys(can).filter(function(id) {
    return can[id] && Array.isArray(can[id].operations) && can[id].operations.indexOf("set") >= 0
  }).map(function(id) { return Object.assign({}, can[id], { fieldId: id, hasDefaultValue: false }) }))
  var out = { name: cleanTitle(has.summary), assignee: "", assignable: meta.assignee, fields: [], values: {}, later: meta.blocked.concat(meta.later), people: [] }
  if (has.assignee && has.assignee.accountId) {
    out.assignee = has.assignee.accountId
    out.people.push(person(has.assignee))
  }
  meta.fields.forEach(function(f) {
    var v = has[f.id], raw = f.kind === "long" ? undefined : rawOf(f, v)
    if (raw === undefined) return out.later.push(f.name)
    // A choice no longer offered is still the one it has.
    if (f.kind === "one" || f.kind === "many") [].concat(raw).forEach(function(id, i) {
      if (id === "" || f.options.some(function(o) { return o.value === id })) return
      var x = f.kind === "many" ? v[i] : v
      f.options = f.options.concat([{ value: id, label: Model.cleanLine(x.value || x.name || x.key, 100) || id }])
    })
    if (f.kind === "user" && raw !== "") out.people.push(person(v))
    out.fields.push(f)
    if (raw.length > 0) out.values[f.id] = raw
  })
  return out
}

function touched(form, now) {
  function text(v) { return Array.isArray(v) ? v.slice().sort().join("\n") : String(v === undefined || v === null ? "" : v).trim() }
  return form.fields.filter(function(f) { return text(form.values[f.id]) !== text(now.values[f.id]) })
}

// The ids of the fields the user changed to something Jira wouldn't take.
function wrong(form, now) { return Create.wrong(touched(form, now), now.values) }

// The fields to send: only those the user changed, so nothing else changed in
// Jira meanwhile is undone. now: { name, assignee, values }.
function changes(form, now) {
  var out = {}, name = cleanTitle(now.name)
  if (name !== "" && name !== form.name) out.summary = name
  if (form.assignable && now.assignee !== form.assignee) out.assignee = now.assignee ? { accountId: now.assignee } : null
  touched(form, now).forEach(function(f) {
    var v = Create.valueFor(f, now.values[f.id])
    out[f.id] = v !== undefined ? v : f.kind === "many" || f.kind === "words" ? [] : null
  })
  return out
}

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

// Whether that's still the issue a change was planned for: the same one, in the
// project whose types and fields it was planned with.
function stays(now, issue) { return String(now.id) === issue.id && Jira.project(String(now.key)) === Jira.project(issue.key) }

function cleanTitle(text) { return Model.cleanLine(text, 255) }

function renamed(data, id, title) {
  return Model.change(data, function(d) {
    var group = Model.find(d.groups, id), task = Model.find(d.tasks, id)
    if (group && group.jira) group.name = Model.cleanName(title) || group.jira.key
    else if (task && task.jira) task.title = Model.clean(title, Model.MAX_TEXT) || task.jira.key
  })
}

// type: as Jira has it.
function retyped(data, id, type) {
  return Model.change(data, function(d) {
    var task = Model.find(d.tasks, id)
    if (task && task.jira) Model.withType(task.jira, type.name, Create.lookOf(type))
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
// and types just saved and what was just deleted: { titles: { title, until },
// types: { type, until }, gone: until }.
function settle(issues, edits, nowMs) {
  function gone(issue) { return !!issue && nowMs < (edits.gone[String(issue.id)] || 0) }
  function saved(issue) {
    if (!issue || !issue.fields) return
    var t = edits.titles[String(issue.id)], y = (edits.types || {})[String(issue.id)]
    if (t && nowMs < t.until) issue.fields.summary = t.title
    if (y && nowMs < y.until) issue.fields.issuetype = y.type
  }
  return (issues || []).filter(function(i) {
    if (!i || !i.fields) return false
    if (gone(i) || (gone(i.fields.parent) && Jira.isSubtask(i.fields))) return false
    if (gone(i.fields.parent)) delete i.fields.parent
    saved(i)
    saved(i.fields.parent)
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
// fields, values, people }, people being those it names. A field that can only
// be changed in Jira itself isn't there. null when the user can't edit it.
// For another type: { type, kind, swaps, subtasks }, the one it has, "task" or
// "subtask" ("" for an epic, which stays one), those Jira changes it to in an
// edit, as Jira has them, and how many subtasks it has; and { can, held, rich },
// the ids an edit can set, the names of the fields with something in them, and
// long texts by id.
function formOf(json) {
  var can = (json && json.editmeta && json.editmeta.fields) || {}, has = (json && json.fields) || {}
  if (!can.summary) return null
  var meta = Create.meta("", Object.keys(can).filter(function(id) {
    return can[id] && Array.isArray(can[id].operations) && can[id].operations.indexOf("set") >= 0
  }).map(function(id) { return Object.assign({}, can[id], { fieldId: id, hasDefaultValue: false }) }))
  var out = { name: cleanTitle(has.summary), assignee: "", assignable: meta.assignee, fields: [], values: {}, people: [],
    type: "", kind: "", swaps: [], subtasks: Array.isArray(has.subtasks) ? has.subtasks.length : 0, can: [], held: [], rich: {} }
  var type = has.issuetype
  if (type && Model.JIRA_ID.test(type.id) && (type.subtask || type.hierarchyLevel === 0)) {
    out.type = String(type.id)
    out.kind = type.subtask ? "subtask" : "task"
    out.swaps = Create.fitting(can.issuetype && can.issuetype.allowedValues, out.kind)
  }
  Object.keys(can).forEach(function(id) {
    var v = has[id]
    if (Array.isArray(can[id].operations) && can[id].operations.indexOf("set") >= 0) out.can.push(id)
    if (v !== undefined && v !== null && v !== "" && !(Array.isArray(v) && v.length === 0)) out.held.push(Model.cleanLine(can[id].name, 60) || id)
  })
  if (has.assignee && has.assignee.accountId) {
    out.assignee = has.assignee.accountId
    out.people.push(person(has.assignee))
  }
  meta.fields.forEach(function(f) {
    var v = has[f.id], raw = f.kind === "long" ? undefined : rawOf(f, v)
    if (f.kind === "long" && v && typeof v === "object") out.rich[f.id] = v
    if (raw === undefined) return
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

// Whether the user has changed anything, right or wrong.
function dirty(form, now) { return now.name !== form.name || now.type !== form.type || now.assignee !== form.assignee || touched(form, now).length > 0 }

// ---- another type

// What the form asks to make it the type target is about (see Create.meta()),
// or as it is with null: { fields, blocked }. Besides its own fields, those the
// new type requires and it hasn't got; blocked: names of those that can't be
// asked here.
function asks(form, target) {
  if (!target) return { fields: form.fields, blocked: [] }
  var needs = target.fields.filter(function(f) { return f.required })
  return {
    fields: form.fields.map(function(f) { return Model.find(needs, f.id) ? Object.assign({}, f, { required: true }) : f })
      .concat(needs.filter(function(f) { return !Model.find(form.fields, f.id) && form.held.indexOf(f.name) < 0 })),
    blocked: target.blocked.filter(function(name) { return form.held.indexOf(name) < 0 })
  }
}

// The ids of the fields that aren't filled in right, untouched ones too: a new
// type may require what the old one didn't.
function missing(fields, values) {
  return Create.wrong(fields.filter(function(f) { return f.required }), values)
}

// How to save the form: { fields, move }. fields go in an edit, and move is
// null unless the type is one that Jira changes only by moving the issue, which
// takes another request: see moveBody(). target: about the new type.
function plan(form, target, now) {
  var out = { fields: changes(form, now), move: null }
  if (!now.type || now.type === form.type || !target) return out
  var direct = Model.find(form.swaps, now.type) !== null, shown = asks(form, target).fields, rest = {}
  shown.forEach(function(f) {
    if (Model.find(form.fields, f.id)) return
    var v = Create.valueFor(f, now.values[f.id])
    if (v === undefined || v === null) return
    if (direct || form.can.indexOf(f.id) >= 0) out.fields[f.id] = v
    else rest[f.id] = true
  })
  if (direct) {
    out.fields.issuetype = { id: now.type }
    return out
  }
  out.move = { type: now.type, fields: null }
  if (Object.keys(rest).length === 0) return out
  // Jira keeps what the issue has only when it's told of no field at all.
  out.move.fields = {}
  target.fields.forEach(function(f) {
    if (!f.required) return
    var v = Model.find(shown, f.id) ? now.values[f.id] : undefined
    var long = f.kind === "long" ? form.rich[f.id] || Create.valueFor(f, v) : null
    if (long) out.move.fields[f.id] = { retain: true, type: "adf", value: long }
    else if (v !== undefined) out.move.fields[f.id] = { retain: true, type: "raw", value: rawList(f, v) }
  })
  return out
}

// A value as a list of texts, which is how a move takes it.
function rawList(field, raw) {
  if (Array.isArray(raw)) return raw
  var text = String(raw).trim()
  return field.kind === "words" ? text.split(/\s+/) : field.kind === "one" ? text.split(">") : [field.kind === "number" ? text.replace(",", ".") : text]
}

// The body that moves an issue, { id, parent }, to another type of its project.
// It stays in its epic or its task, and in its status if the new type has it.
function moveBody(project, issue, move) {
  var how = { issueIdsOrKeys: [issue.id], inferClassificationDefaults: true, inferFieldDefaults: move.fields === null, inferStatusDefaults: true, inferSubtaskTypeDefault: true }
  if (move.fields) how.targetMandatoryFields = [{ fields: move.fields }]
  var to = {}
  to[project + "," + move.type + (issue.parent ? "," + issue.parent : "")] = how
  return { sendBulkNotification: false, targetToSourcesMapping: to }
}

// How a move is going, from Jira's queue: null while it's on, then { ok, detail }.
function moved(json, id) {
  if (["ENQUEUED", "RUNNING", "CANCEL_REQUESTED"].indexOf(json.status) >= 0) return null
  var why = json.failedAccessibleIssues ? json.failedAccessibleIssues[id] : null
  return { ok: json.status === "COMPLETE" && !why, detail: Model.cleanLine(Array.isArray(why) ? why.join(" ") : "", Model.MAX_DETAIL) }
}

// Run: node --test tests/
import test from "node:test"
import assert from "node:assert/strict"
import fs from "node:fs"
import vm from "node:vm"

function load(name, globals) {
  const src = fs.readFileSync(new URL(`../src/${name}`, import.meta.url), "utf8")
    .split("\n").filter(l => !l.startsWith(".import")).join("\n")
  const context = vm.createContext(globals)
  vm.runInContext(src, context)
  return context
}
const M = load("Model.js", {})
const C = load("Create.js", { Model: M })
const J = load("Jira.js", { Model: M, Create: C })
const plain = x => JSON.parse(JSON.stringify(x))

const NOW = Date.parse("2026-12-19T10:00:00Z"), MIN = 60000
const me = { accountId: "acc-1", displayName: "Luca", site: "acme.atlassian.net" }
const other = { ...me, site: "other.atlassian.net" }
const status = cat => ({ name: cat, statusCategory: { key: cat } })
const epic = (n, extra = {}) => ({ id: String(n), key: "PRJ-" + n, fields: { summary: "Epic " + n, status: status("new"), issuetype: { id: "1", hierarchyLevel: 1 }, updated: "2026-12-18T10:00:00.000+0000", ...extra } })
const issue = (n, title, parent, cat = "new", more = {}) => ({ id: String(n), key: "PRJ-" + n, fields: { summary: title, status: status(cat), issuetype: { id: "2", hierarchyLevel: 0 }, updated: "2026-12-18T10:00:00.000+0000", parent }, ...more })
const task = d => M.find(d.tasks, "m1")
// An epic's group with a task just added to it here.
function added(title = "Call the client") {
  const d = J.sync(M.empty(), [epic(1)], [], me, NOW)
  return M.forJira(M.addTask(d, title, "jira-1", "m1", NOW), "m1")
}

test("a task added to an epic's group is to be made in Jira; elsewhere it isn't", () => {
  let d = added()
  assert.deepEqual(plain(task(d).create), { site: me.site, accountId: me.accountId, attempts: 0, triedAt: null, problem: "", detail: "" })
  assert.equal(C.nextToCreate(d, NOW, me).id, "m1")
  assert.equal(C.nextToCreate(d, NOW, other), null)
  assert.equal(C.nextToCreate(d, NOW, null), null)
  assert.ok(M.same(M.parse(M.serialize(d)), d))
  d = M.addGroup(M.empty(), "Home", "g1")
  assert.equal(task(M.forJira(M.addTask(d, "x", "g1", "m1", NOW), "m1")).create, undefined)
  assert.equal(task(M.forJira(M.addTask(d, "x", "", "m1", NOW), "m1")).create, undefined)
})

test("leaving the epic, or the epic leaving, calls it off", () => {
  assert.equal(task(M.setGroup(added(), "m1", "")).create, undefined)
  assert.equal(task(J.sync(added(), [], [], me, NOW)).create, undefined)
  assert.equal(task(J.forget(added(), NOW)).create, undefined)
  assert.equal(task(J.sync(added(), [epic(1)], [], other, NOW)).create, undefined)
})

test("made: the same task becomes Jira's, and isn't lost while the search lags", () => {
  let d = C.claimed(added(), "m1", NOW)
  d = C.made(d, "m1", { id: "50", key: "PRJ-50" }, me, NOW)
  assert.equal(task(d).create, undefined)
  assert.deepEqual([task(d).jira.key, task(d).jira.id], ["PRJ-50", "50"])
  assert.ok(M.same(M.parse(M.serialize(d)), d))
  assert.ok(task(J.sync(d, [epic(1)], [], me, NOW + MIN)))
  // Once found it follows Jira as any other, keeping its place here.
  d = J.sync(d, [epic(1)], [issue(50, "Call the client!", epic(1), "indeterminate")], me, NOW + MIN)
  assert.deepEqual(plain(d.tasks).map(t => [t.id, t.title, t.status]), [["m1", "Call the client!", "in_progress"]])
  assert.equal(J.sync(d, [epic(1)], [], me, NOW + 2 * MIN).tasks.length, 0)
})

test("made for another account: left alone", () => {
  assert.equal(task(C.made(added(), "m1", { id: "50", key: "PRJ-50" }, other, NOW)).jira, undefined)
})

test("no answer: found by its mark instead of made twice", () => {
  const d = C.claimed(added(), "m1", NOW)
  assert.equal(C.nextToCreate(d, NOW + 30000, me), null)
  assert.equal(C.nextToCreate(d, NOW + MIN, me).id, "m1")
  const marked = issue(50, "Renamed since", epic(1), "new", { properties: { "task-groups": { id: "m1" } } })
  assert.equal(C.findMade([issue(49, "Call the client", epic(1)), marked], "m1").key, "PRJ-50")
  assert.equal(C.findMade([issue(49, "Call the client", epic(1))], "m1"), null)
  // A sync that sees it first links it too.
  const synced = J.sync(d, [epic(1)], [marked], me, NOW + MIN)
  assert.deepEqual(plain(synced.tasks).map(t => [t.id, t.jira.key]), [["m1", "PRJ-50"]])
})

test("refused: kept with the reason, until tried again or kept here only", () => {
  let d = C.refused(C.claimed(added(), "m1", NOW), "m1", "rejected", "Supplier is required.")
  assert.equal(C.nextToCreate(d, NOW + 9 * MIN, me), null)
  assert.equal(task(d).create.detail, "Supplier is required.")
  const again = C.retry(d, "m1", { customfield_1: "10" })
  assert.equal(C.nextToCreate(again, NOW, me).id, "m1")
  assert.deepEqual(plain(M.find(again.groups, "jira-1").jira.fill), { customfield_1: "10" })
  assert.deepEqual(plain(M.find(J.sync(again, [epic(1)], [], me, NOW).groups, "jira-1").jira.fill), { customfield_1: "10" })
  assert.ok(M.same(M.parse(M.serialize(again)), again))
  assert.equal(task(C.keepHere(d, "m1")).create, undefined)
})

test("time logged meanwhile waits for the task, then goes on it", () => {
  let d = M.toggleTimer(added(), "m1", NOW)
  d = M.pauseTask(d, "m1", NOW + 2 * MIN)
  assert.equal(J.nextToSend(d, NOW, me), null)
  assert.ok(M.same(M.parse(M.serialize(d)), d))
  assert.equal(J.nextToSend(C.made(d, "m1", { id: "50", key: "PRJ-50" }, me, NOW), NOW, me).issueKey, "PRJ-50")
  // Kept here only, or deleted: on the epic, as for any task of your own.
  assert.equal(J.nextToSend(C.keepHere(d, "m1"), NOW, me).issueKey, "PRJ-1")
  assert.equal(J.nextToSend(M.removeTask(d, "m1"), NOW, me).issueKey, "PRJ-1")
})

test("an epic made here stays, whoever has it", () => {
  let d = C.addEpic(M.empty(), { id: "7", key: "PRJ-7" }, "Launch", { customfield_1: "10" }, me, true, NOW)
  assert.deepEqual(plain(d.groups).map(g => [g.id, g.name, g.jira.own, g.jira.mine]), [["jira-7", "Launch", true, true]])
  assert.ok(M.same(M.parse(M.serialize(d)), d))
  d = J.sync(d, [], [], me, NOW + MIN)
  assert.equal(d.groups.length, 1)
  const theirs = epic(7, { assignee: { accountId: "acc-9" } })
  d = J.sync(d, [theirs], [], me, NOW + 20 * MIN)
  assert.deepEqual(plain(d.groups).map(g => [g.id, g.jira.mine]), [["jira-7", false]])
  // One I made in Jira itself, for somebody else, isn't shown.
  assert.equal(J.sync(M.empty(), [theirs], [], me, NOW).groups.length, 0)
  assert.equal(J.sync(M.empty(), [{ ...theirs, properties: { "task-groups": { id: "e1" } } }], [], me, NOW).groups.length, 1)
  assert.equal(J.sync(M.empty(), [epic(7, { assignee: { accountId: "acc-1" } })], [], me, NOW).groups.length, 1)
  assert.equal(J.sync(d, [], [], me, NOW + 30 * MIN).groups.length, 0)
})

test("a comment typed while the task waits goes with it, and nowhere else", () => {
  let d = M.setComment(M.toggleTimer(added(), "m1", NOW), "m1", "called")
  d = C.made(M.pauseTask(d, "m1", NOW + 30000), "m1", { id: "50", key: "PRJ-50" }, me, NOW + 31000)
  d = M.pauseTask(M.toggleTimer(d, "m1", NOW + 40000), "m1", NOW + 70000)
  assert.deepEqual(plain(d.pendingWorklogs).map(w => [w.issueKey, w.seconds, w.comment]), [["PRJ-50", 60, "called"]])
  // Moved to another epic while waiting: that time and comment stay with the first.
  d = J.sync(M.setComment(M.toggleTimer(added(), "m1", NOW), "m1", "called"), [epic(1), epic(2)], [], me, NOW)
  d = M.forJira(M.setGroup(d, "m1", "jira-2", NOW + 2 * MIN), "m1")
  d = C.made(d, "m1", { id: "50", key: "PRJ-50" }, me, NOW + 2 * MIN)
  d = M.pauseTask(d, "m1", NOW + 3 * MIN)
  assert.deepEqual(plain(d.pendingWorklogs).map(w => [w.issueKey, w.seconds, w.comment]), [["PRJ-1", 120, "called"], ["PRJ-50", 60, ""]])
})

const types = [{ id: "3", name: "Sotto-task", subtask: true, hierarchyLevel: -1 }, { id: "4", name: "Bug", hierarchyLevel: 0 },
  { id: "2", name: "Attività", untranslatedName: "Task", hierarchyLevel: 0 }, { id: "1", name: "Epic", hierarchyLevel: 1 }]
const C_ = "com.atlassian.jira.plugin.system.customfieldtypes:"
const field = (fieldId, name, schema, more = {}) => ({ fieldId, name, required: false, hasDefaultValue: false, schema, ...more })
const META = [
  field("summary", "Riepilogo", { type: "string", system: "summary" }, { required: true }),
  field("assignee", "Assegnatario", { type: "user", system: "assignee" }),
  field("customfield_9", "Nome epic", { type: "any", custom: "com.pyxis.greenhopper.jira:gh-epic-label" }, { required: true }),
  field("priority", "Priorità", { type: "priority" }, { required: true, hasDefaultValue: true, defaultValue: { id: "3" }, allowedValues: [{ id: "2", name: "Alta" }, { id: "3", name: "Media" }] }),
  field("customfield_1", "Fornitore", { type: "option", custom: C_ + "select" }, { required: true, allowedValues: [{ id: "10", value: "Rossi" }, { id: "11", value: "Bianchi", disabled: true }] }),
  field("customfield_2", "Prodotto", { type: "array", items: "option", custom: C_ + "multiselect" }, { allowedValues: [{ id: "20", value: "A" }, { id: "21", value: "B" }] }),
  field("customfield_3", "Zona", { type: "option-with-child", custom: C_ + "cascadingselect" }, { allowedValues: [{ id: "30", value: "Nord", children: [{ id: "31", value: "Milano" }] }] }),
  field("customfield_4", "Note", { type: "string", custom: C_ + "textarea" }),
  field("customfield_5", "Costo", { type: "number", custom: C_ + "float" }),
  field("duedate", "Scadenza", { type: "date", system: "duedate" }),
  field("labels", "Etichette", { type: "array", items: "string", system: "labels" }),
  field("customfield_6", "Referente", { type: "user", custom: C_ + "userpicker" }),
  field("customfield_7", "Sprint", { type: "array", items: "json", custom: "com.pyxis.greenhopper.jira:gh-sprint" })
]

test("types: the epic, and the plain task", () => {
  assert.equal(C.issueType(types, "epic"), "1")
  assert.equal(C.issueType(types, "task"), "2")
  assert.equal(C.issueType([types[1]], "task"), "4")
  assert.equal(C.issueType([types[1]], "epic"), "")
  assert.equal(C.issueType(null, "epic"), "")
})

test("fields: what the form can ask, required ones first", () => {
  const m = plain(C.meta("1", META))
  assert.deepEqual(m.fields.map(f => [f.name, f.kind, f.required]), [["Fornitore", "one", true], ["Priorità", "one", false], ["Prodotto", "many", false],
    ["Zona", "one", false], ["Note", "long", false], ["Costo", "number", false], ["Scadenza", "date", false], ["Etichette", "words", false], ["Referente", "user", false]])
  assert.deepEqual(m.fields[0].options, [{ value: "10", label: "Rossi" }])
  assert.deepEqual(m.fields[3].options, [{ value: "30", label: "Nord" }, { value: "30>31", label: "Nord / Milano" }])
  assert.equal(m.fields[1].initial, "3")
  assert.deepEqual([m.later, m.blocked, m.epicName, m.assignee], [["Sprint"], [], "customfield_9", true])
  assert.deepEqual(plain(C.meta("1", [{ ...META[12], required: true }])).blocked, ["Sprint"])
})

test("values: checked, then as Jira wants them", () => {
  const m = C.meta("1", META)
  const values = { customfield_1: "10", customfield_2: ["20", "21"], customfield_3: "30>31", customfield_4: "one\ntwo", customfield_5: "12,5", duedate: "2027-01-31", labels: " a  b ", customfield_6: "acc-9", gone: "x" }
  assert.deepEqual(plain(C.wrong(m.fields, values)), [])
  assert.deepEqual(plain(C.wrong(m.fields, { customfield_5: "abc", duedate: "31/01/2027" })).sort(), ["customfield_1", "customfield_5", "duedate"])
  assert.deepEqual(plain(C.wrong(m.fields, { customfield_1: "99" })), ["customfield_1"])
  const body = plain(C.issueBody(m, { id: "e1", project: "PRJ", summary: "Launch", assignee: "acc-1", values }))
  const para = text => ({ type: "paragraph", content: [{ type: "text", text }] })
  assert.deepEqual(body, { properties: [{ key: "task-groups", value: { id: "e1" } }], fields: {
    project: { key: "PRJ" }, issuetype: { id: "1" }, summary: "Launch", assignee: { accountId: "acc-1" }, customfield_9: "Launch",
    customfield_1: { id: "10" }, customfield_2: [{ id: "20" }, { id: "21" }], customfield_3: { id: "30", child: { id: "31" } },
    customfield_4: { type: "doc", version: 1, content: [para("one"), para("two")] }, customfield_5: 12.5, duedate: "2027-01-31", labels: ["a", "b"], customfield_6: { accountId: "acc-9" } } })
})

test("a task's body: under its epic; long text goes whole in the description", () => {
  const m = C.meta("2", [META[0], field("description", "Descrizione", { type: "string", system: "description" })])
  const long = "First line\n" + "x".repeat(300)
  const body = plain(C.issueBody(m, { id: "m1", project: "PRJ", summary: long, parent: "PRJ-1", assignee: "acc-1", values: {} }))
  assert.equal(body.fields.summary.length, 255)
  assert.ok(!body.fields.summary.includes("\n"))
  assert.equal(body.fields.description.content.length, 2)
  assert.deepEqual(body.fields.parent, { key: "PRJ-1" })
  assert.equal(body.fields.assignee, undefined)
  assert.equal(plain(C.issueBody(m, { id: "m1", project: "PRJ", summary: "Short", values: {} })).fields.description, undefined)
})

test("what Jira says is wrong, in one line", () => {
  assert.equal(C.reason({ errorMessages: ["No."], errors: { customfield_1: "Supplier\nis required." } }), "No. Supplier is required.")
  assert.equal(C.reason(null), "")
  assert.equal(C.reason({ errors: { a: "x".repeat(900) } }).length, 300)
})

test("projects and people, as the menus want them", () => {
  assert.deepEqual(plain(C.projects([{ key: "PRJ", name: "Prodotti" }, { key: "bad key", name: "x" }, null])), [{ value: "PRJ", label: "Prodotti (PRJ)" }])
  assert.deepEqual(plain(C.people([{ accountId: "b", displayName: "Bea", active: true }, { accountId: "c", displayName: "Old", active: false }], me)),
    [{ value: "acc-1", label: "Luca" }, { value: "b", label: "Bea" }])
})

test("moving tasks that are here already says first what Jira would get", () => {
  let d = M.addGroup(J.sync(M.empty(), [epic(1), epic(2)], [issue(11, "Pay page", epic(1))], me, NOW), "Home", "g1")
  d = M.addTask(d, "Trip", "g1", "m1", NOW)
  d = M.addTask(d, "Flight", "m1", "m2", NOW)
  d = M.addTask(d, "Alone", "", "m3", NOW)
  const sent = (data, id, place) => plain(M.sendsToJira(data, id, place))
  assert.deepEqual(sent(d, "m1", "jira-1"), { name: "Epic 1", key: "PRJ-1", project: "PRJ", subtasks: 1 })
  assert.deepEqual(sent(d, "m3", "jira-11"), { name: "Pay page", key: "PRJ-11", project: "PRJ", subtasks: 0 })
  assert.equal(sent(d, "m1", ""), null)
  assert.equal(sent(d, "m3", "m1"), null)
  assert.equal(sent(d, "m1", "gone"), null)
  // The move alone sends nothing, and can be followed by a yes.
  const moved = M.setGroup(d, "m1", "jira-1", NOW)
  assert.deepEqual(plain(moved.tasks).filter(t => t.create), [])
  assert.deepEqual(plain(M.forJira(moved, "m1").tasks).filter(t => t.create).map(t => t.id).sort(), ["m1", "m2"])
  // One waiting to be made is asked about again in another epic, not in its own.
  const waiting = M.forJira(moved, "m1")
  assert.deepEqual(sent(waiting, "m1", "jira-2"), { name: "Epic 2", key: "PRJ-2", project: "PRJ", subtasks: 1 })
  assert.equal(sent(waiting, "m1", "jira-1"), null)
})

test("order: what a waiting task is made as, by where it is and what it says now", () => {
  let d = J.sync(added(), [epic(1), epic(2)], [issue(11, "Pay page", epic(1))], me, NOW)
  assert.deepEqual(plain(C.order(d, "m1", me)), { id: "m1", project: "PRJ", kind: "task", parent: "PRJ-1", summary: "Call the client", assignee: "acc-1", type: "", values: {} })
  d = M.forJira(M.setGroup(M.editTask(d, "m1", "Call"), "m1", "jira-11", NOW), "m1")
  assert.deepEqual([C.order(d, "m1", me).kind, C.order(d, "m1", me).parent, C.order(d, "m1", me).summary], ["subtask", "PRJ-11", "Call"])
  assert.equal(C.order(d, "m1", other), null)
  assert.equal(C.order(d, "m1", null), null)
  assert.equal(C.order(C.refused(d, "m1", "rejected", ""), "m1", me), null)
  assert.equal(C.order(M.setGroup(d, "m1", "", NOW), "m1", me), null)
  assert.equal(C.order(M.removeTask(d, "m1"), "m1", me), null)
})

test("fields filled in for one task are its own, not the epic's", () => {
  const start = J.sync(M.empty(), [epic(1)], [], me, NOW)
  let d = M.change(start, x => { M.withFill(M.find(x.groups, "jira-1").jira, { customfield_1: "10", customfield_2: "x" }) })
  const add = (id, fill) => M.forJira(M.addTask(d, "Fix", "jira-1", id, NOW), id, null, "", fill)
  const values = (x, id) => plain(C.order(x, id, me).values)
  assert.deepEqual(values(add("m1"), "m1"), { customfield_1: "10", customfield_2: "x" })
  const own = add("m2", { customfield_1: "11", customfield_2: "" })
  assert.deepEqual(values(own, "m2"), { customfield_1: "11" })
  // Emptied on purpose, so not the epic's either.
  assert.deepEqual(values(add("m3", { customfield_1: "" }), "m3"), {})
  assert.ok(M.same(M.parse(M.serialize(own)), own))
  // What Jira wanted besides is kept with it, and for the epic's next tasks.
  const again = C.retry(C.refused(own, "m2", "fields", ""), "m2", { customfield_3: "z" })
  assert.deepEqual(values(again, "m2"), { customfield_1: "11", customfield_3: "z" })
  assert.deepEqual(plain(M.find(again.groups, "jira-1").jira.fill), { customfield_1: "10", customfield_2: "x", customfield_3: "z" })
})

test("the form starts with Jira's usual choices, then what's known", () => {
  const m = C.meta("2", META)
  const v = C.startOf(m, { customfield_1: "10" })
  assert.deepEqual(plain(v), { priority: "3", customfield_1: "10" })
})

test("a new task asks only what's required and the site's own fields", () => {
  const flag = field("customfield_8", "Flagged", { type: "array", items: "option" }, { allowedValues: [{ id: "80", value: "Impediment" }] })
  const ids = list => plain(C.quick(C.meta("2", list).fields)).map(f => f.id)
  // Not the priority, the due date or the labels, nor long notes or the flag.
  assert.deepEqual(ids(META.concat([flag])), ["customfield_1", "customfield_2", "customfield_3", "customfield_5", "customfield_6"])
  assert.deepEqual(ids([{ ...META.find(f => f.fieldId === "duedate"), required: true }, { ...flag, required: true }]), ["duedate", "customfield_8"])
})

test("a link: its own kind of field, a whole address, shown by its site", () => {
  const [f] = plain(C.meta("1", [{ fieldId: "customfield_7", name: "Analysis", schema: { type: "string", custom: "com.atlassian.jira.plugin.system.customfieldtypes:url" } }])).fields
  assert.equal(f.kind, "link")
  assert.equal(C.valueFor(f, " https://docs.example.com/d/1?a=b#c "), "https://docs.example.com/d/1?a=b#c")
  for (const bad of ["docs.example.com", "https://", "https://a b", "javascript:alert(1)", "https://x.example/" + "a".repeat(250)]) assert.equal(C.valueFor(f, bad), null, bad)
  assert.equal(C.siteOf("https://www.example.com:8080/a/b"), "example.com:8080")
  assert.equal(C.siteOf("ftp://x/y"), "ftp://x/y")
})

test("words: what Jira suggests, and picking one", () => {
  assert.deepEqual(plain(C.suggested({ results: [{ value: "ACME", displayName: "<b>AC</b>ME" }, { value: '"ROSSI&SONS"', displayName: "ROSSI&amp;SONS" }, { value: '"A\\"B"' }, { value: "ACME" }, { value: '"two words"' }, { value: "" }, null] })),
    ["ACME", "ROSSI&SONS", 'A"B'])
  assert.deepEqual(plain(C.suggested(null)), [])
  assert.deepEqual(plain(C.wordsOf("  a  b ")), ["a", "b"])
  assert.equal(C.toggled("a b", "c"), "a b c")
  assert.equal(C.toggled("a b", "a"), "b")
  assert.equal(C.toggled("", "a"), "a")
  assert.equal(C.asWord("  Marmi   Rossi "), "Marmi-Rossi")
})

test("the words offered: the picked ones first, then those that match, then the new one", () => {
  const list = (held, typed, known) => plain(C.offered(held, typed, known)).map(o => (o.on ? "+" : o.fresh ? "*" : "") + o.word)
  assert.deepEqual(list("B", "", ["A", "B", "C"]), ["+B", "A", "C"])
  assert.deepEqual(list("B", "a", ["A", "AB", "C"]), ["A", "AB"])
  assert.deepEqual(list("B", "ab", ["A", "ABC"]), ["ABC", "*ab"])
  assert.deepEqual(list("", "new one", []), ["*new-one"])
  assert.deepEqual(list("B", "b", []), ["+B"])
})

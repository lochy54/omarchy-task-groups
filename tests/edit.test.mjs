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
const E = load("Edit.js", { Model: M, Create: C, Jira: J })
const plain = x => JSON.parse(JSON.stringify(x))

const NOW = Date.parse("2026-12-22T10:00:00Z"), MIN = 60000
const me = { accountId: "acc-1", displayName: "Luca", site: "acme.atlassian.net" }
const status = cat => ({ name: cat, statusCategory: { key: cat } })
const epic = (n, title = "Epic " + n) => ({ id: String(n), key: "PRJ-" + n, fields: { summary: title, status: status("new"), issuetype: { id: "1", hierarchyLevel: 1 }, updated: "2026-12-18T10:00:00.000+0000" } })
const issue = (n, title, parent, level = 0) => ({ id: String(n), key: "PRJ-" + n, fields: { summary: title, status: status("new"), issuetype: { id: level < 0 ? "3" : "2", subtask: level < 0, hierarchyLevel: level }, updated: "2026-12-18T10:00:00.000+0000", parent } })
const page = issue(11, "Pay page", epic(1))
const all = [page, issue(12, "Fees", page, -1), issue(13, "Cart", epic(1)), issue(21, "Icons", epic(2))]
const start = () => J.sync(M.empty(), [epic(1), epic(2)], all, me, NOW)
const ids = d => plain(d.tasks).map(t => t.id).sort()

test("issueOf: epics by group, tasks by task, nothing for your own", () => {
  let d = M.addTask(M.addGroup(start(), "Home", "g1"), "Mine", "g1", "m1", NOW)
  assert.deepEqual(plain(E.issueOf(d, "jira-1")), { id: "1", key: "PRJ-1", epic: true, title: "Epic 1" })
  assert.deepEqual(plain(E.issueOf(d, "jira-12")), { id: "12", key: "PRJ-12", epic: false, title: "Fees" })
  for (const id of ["g1", "m1", "gone"]) assert.equal(E.issueOf(d, id), null)
})

test("renamed: the task or the epic's group takes the title", () => {
  let d = E.renamed(E.renamed(start(), "jira-11", "Payment page"), "jira-1", "Shop")
  assert.equal(M.find(d.tasks, "jira-11").title, "Payment page")
  assert.equal(M.find(d.groups, "jira-1").name, "Shop")
  assert.ok(M.same(E.renamed(d, "gone", "x"), d))
})

test("deleting a task takes its Jira subtasks and unsent time, and nothing else", () => {
  let d = M.addTask(start(), "Kept here", "jira-11", "k", NOW)
  d = M.toggleTimer(d, "jira-12", NOW)
  d = M.setComment(d, "jira-12", "half way")
  d = M.toggleTimer(d, "k", NOW + 5 * MIN)                // queues five minutes on PRJ-12
  d = M.pauseTask(d, "k", NOW + 7 * MIN)                  // and two on PRJ-11
  d = M.pauseTask(M.toggleTimer(d, "jira-13", NOW + 8 * MIN), "jira-13", NOW + 9 * MIN)
  assert.deepEqual(plain(d.pendingWorklogs).map(w => w.issueKey), ["PRJ-12", "PRJ-11", "PRJ-13"])
  const after = E.deleted(d, "jira-11", NOW + 10 * MIN, true)
  assert.deepEqual(ids(after), ["jira-13", "jira-21", "k"])
  assert.deepEqual([M.find(after.tasks, "k").groupId, M.find(after.tasks, "k").parentId], ["jira-1", undefined])
  assert.deepEqual(plain(after.pendingWorklogs).map(w => w.issueKey), ["PRJ-13"])
  assert.ok(M.same(M.parse(M.serialize(after)), after))
})

test("deleting with a timer running, and seconds left over, leaves no trace of the issue", () => {
  let d = M.setComment(M.toggleTimer(start(), "jira-11", NOW), "jira-11", "x")
  let after = E.deleted(d, "jira-11", NOW + 90000, true)
  assert.equal((after.pendingWorklogs || []).length + (after.jiraDrafts || []).length, 0)
  // One that Jira no longer shows, but wasn't deleted from here, keeps its time.
  after = E.deleted(d, "jira-11", NOW + 90000, false)
  assert.equal((after.pendingWorklogs || []).length + (after.jiraDrafts || []).length, 2)
})

test("deleting an epic: its group goes, its tasks leave with their time, your own stay", () => {
  let d = M.addTask(start(), "Mine", "jira-1", "m1", NOW)
  d = M.pauseTask(M.toggleTimer(d, "jira-13", NOW), "jira-13", NOW + 2 * MIN)
  const after = E.deleted(d, "jira-1", NOW + 3 * MIN, true)
  assert.deepEqual(plain(after.groups).map(g => g.id), ["jira-2"])
  assert.deepEqual(ids(after), ["jira-21", "m1"])
  assert.equal(M.find(after.tasks, "m1").groupId, "")
  assert.deepEqual(plain(after.pendingWorklogs).map(w => w.issueKey), ["PRJ-13"])
})

test("a search that lags behind doesn't bring back what was deleted or the old title", () => {
  const edits = { titles: { 13: { title: "Basket", until: NOW + MIN }, 2: { title: "Phone", until: NOW + MIN } }, gone: { 11: NOW + MIN } }
  let d = J.sync(M.empty(), E.settle([epic(1), epic(2)], edits, NOW), E.settle(plain(all), edits, NOW), me, NOW)
  assert.deepEqual(ids(d), ["jira-13", "jira-21"])
  assert.equal(M.find(d.tasks, "jira-13").title, "Basket")
  assert.equal(M.find(d.groups, "jira-2").name, "Phone")
  // A deleted epic isn't found again through its tasks.
  const goneEpic = { titles: {}, gone: { 1: NOW + MIN } }
  d = J.sync(M.empty(), E.settle([epic(1), epic(2)], goneEpic, NOW), E.settle(plain(all), goneEpic, NOW), me, NOW)
  assert.deepEqual(plain(d.groups).map(g => g.id), ["jira-2"])
  // Later, Jira is right.
  d = J.sync(M.empty(), E.settle([epic(1), epic(2)], edits, NOW + 2 * MIN), E.settle(plain(all), edits, NOW + 2 * MIN), me, NOW)
  assert.equal(d.tasks.length, 4)
})

test("about: what goes with an issue, and whether it's still the same", () => {
  const json = { id: "11", key: "PRJ-11", fields: { summary: "Pay page", subtasks: [{ id: "12", key: "PRJ-12" }, { id: "99", key: "PRJ-99" }], timespent: 600, aggregatetimespent: 5400, assignee: { accountId: "acc-9", displayName: "Sam" } } }
  const a = E.about(json, me)
  assert.deepEqual(plain(a), { key: "PRJ-11", title: "Pay page", subtasks: ["PRJ-12", "PRJ-99"], seconds: 5400, who: "Sam" })
  assert.equal(E.about({ ...json, fields: { summary: "x", assignee: { accountId: "acc-1", displayName: "Luca" } } }, me).who, "")
  assert.ok(E.sameAbout(a, E.about(json, me)))
  assert.ok(!E.sameAbout(a, E.about({ ...json, fields: { ...json.fields, subtasks: json.fields.subtasks.concat([{ id: "100", key: "PRJ-100" }]) } }, me)))
})

const T = "com.atlassian.jira.plugin.system.customfieldtypes:"
const EDIT = {
  id: "1", key: "PRJ-1",
  fields: {
    summary: "A long name for an epic, longer than a group's", assignee: { accountId: "acc-9", displayName: "Sam" },
    customfield_1: { id: "10", value: "Web" }, customfield_2: ["a", "b"], customfield_3: 2.5, customfield_4: "x".repeat(300),
    customfield_5: [{ id: "7", value: "Old" }], duedate: "2027-01-10", description: { type: "doc" }, customfield_6: { accountId: "acc-8", displayName: "Kim" }
  },
  editmeta: {
    fields: {
      summary: { name: "Summary", required: true, schema: { type: "string", system: "summary" }, operations: ["set"] },
      assignee: { name: "Assignee", schema: { type: "user", system: "assignee" }, operations: ["set"] },
      customfield_1: { name: "Product", required: true, schema: { type: "option", custom: T + "select" }, operations: ["set"], allowedValues: [{ id: "10", value: "Web" }, { id: "11", value: "App" }] },
      customfield_2: { name: "Customer", schema: { type: "array", items: "string", custom: T + "labels" }, operations: ["add", "set", "remove"] },
      customfield_3: { name: "Points", schema: { type: "number" }, operations: ["set"] },
      customfield_4: { name: "Long text", schema: { type: "string", custom: T + "textfield" }, operations: ["set"] },
      customfield_5: { name: "Teams", schema: { type: "array", items: "option" }, operations: ["set"], allowedValues: [{ id: "8", value: "New" }] },
      customfield_6: { name: "Owner", schema: { type: "user" }, operations: ["set"] },
      duedate: { name: "Due", schema: { type: "date", system: "duedate" }, operations: ["set"] },
      description: { name: "Description", schema: { type: "string", system: "description" }, operations: ["set"] },
      comment: { name: "Comment", schema: { type: "comments-page" }, operations: ["add"] }
    }
  }
}

test("formOf: the values an issue has; what can't be shown whole is left for Jira", () => {
  const f = E.formOf(EDIT)
  assert.equal(f.name, EDIT.fields.summary)
  assert.equal(f.assignee, "acc-9")
  assert.equal(f.assignable, true)
  assert.deepEqual(plain(f.values), { customfield_1: "10", customfield_2: "a b", customfield_3: "2.5", customfield_5: ["7"], customfield_6: "acc-8", duedate: "2027-01-10" })
  assert.deepEqual(plain(f.people).map(p => p.label).sort(), ["Kim", "Sam"])
  assert.ok(M.find(f.fields, "customfield_5").options.some(o => o.value === "7" && o.label === "Old"))
  assert.equal(E.formOf({ id: "1", key: "PRJ-1", fields: {}, editmeta: { fields: {} } }), null)
})

test("changes: only what the user changed is sent", () => {
  const f = E.formOf(EDIT)
  const now = more => ({ name: f.name, assignee: f.assignee, values: { ...plain(f.values), ...more } })
  assert.deepEqual(plain(E.changes(f, now({}))), {})
  assert.deepEqual(plain(E.changes(f, { ...now({}), name: " New  name " })), { summary: "New name" })
  assert.deepEqual(plain(E.changes(f, { ...now({}), assignee: "" })), { assignee: null })
  assert.deepEqual(plain(E.changes(f, { ...now({}), assignee: "acc-1" })), { assignee: { accountId: "acc-1" } })
  assert.deepEqual(plain(E.changes(f, now({ customfield_1: "11", customfield_2: "", customfield_3: "3", duedate: "" }))),
    { customfield_1: { id: "11" }, customfield_2: [], customfield_3: 3, duedate: null })
  assert.deepEqual(plain(E.wrong(f, now({ customfield_1: "", customfield_3: "many" }))).sort(), ["customfield_1", "customfield_3"])
  assert.deepEqual(plain(E.wrong(f, now({}))), [])
})

test("stays: what's about to be moved is still the issue it was planned for", () => {
  const issue = { id: "11", key: "PRJ-11" }
  assert.equal(E.stays({ id: "11", key: "PRJ-11" }, issue), true)
  assert.equal(E.stays({ id: "11", key: "PRJ-90" }, issue), true)   // same project: the types are the same
  assert.equal(E.stays({ id: "11", key: "OPS-3" }, issue), false)
  assert.equal(E.stays({ id: "12", key: "PRJ-11" }, issue), false)
  assert.equal(E.stays({ id: "11" }, issue), false)
})

test("dirty: whether closing the form would lose something", () => {
  const f = E.formOf(TYPED), same = { name: f.name, assignee: f.assignee, values: plain(f.values), type: f.type }
  assert.equal(E.dirty(f, same), false)
  assert.equal(E.dirty(f, { ...same, name: "Other" }), true)
  assert.equal(E.dirty(f, { ...same, name: "" }), true)
  assert.equal(E.dirty(f, { ...same, type: "5" }), true)
  assert.equal(E.dirty(f, { ...same, values: { ...same.values, customfield_3: "x" } }), true)
})

// ---- another type

const TASK = { id: "2", name: "Task", hierarchyLevel: 0 }, FEATURE = { id: "5", name: "Feature", hierarchyLevel: 0 }
const TYPED = {
  ...EDIT,
  fields: { ...EDIT.fields, issuetype: TASK, parent: { id: "7", key: "PRJ-7" }, subtasks: [{ id: "8" }] },
  editmeta: { fields: { ...EDIT.editmeta.fields, issuetype: { name: "Type", required: true, schema: { type: "issuetype", system: "issuetype" }, operations: [], allowedValues: [TASK, FEATURE] } } }
}
const field = (fieldId, name, schema, more = {}) => ({ fieldId, name, required: true, schema, ...more })
const BUG = C.meta("4", [
  field("summary", "Summary", { type: "string", system: "summary" }), field("project", "Project", { type: "project" }), field("issuetype", "Type", { type: "issuetype" }),
  field("customfield_2", "Customer", { type: "array", items: "string", custom: T + "labels" }),
  field("description", "Description", { type: "string", system: "description" }),
  field("customfield_8", "Severity", { type: "option" }, { allowedValues: [{ id: "80", value: "High" }] }),
  field("customfield_9", "Found in", { type: "string" }, { required: false })
])
const now = (f, type, more = {}) => ({ name: f.name, assignee: f.assignee, values: { ...plain(f.values), ...more }, type })

test("formOf: the type it has, and those Jira changes it to in an edit", () => {
  const f = E.formOf(TYPED)
  assert.equal(f.type, "2")
  assert.equal(f.kind, "task")
  assert.deepEqual(plain(f.swaps).map(t => t.id), ["2", "5"])
  assert.equal(f.subtasks, 1)
  assert.equal(E.formOf({ ...TYPED, fields: { ...TYPED.fields, issuetype: { id: "3", subtask: true, hierarchyLevel: -1 } } }).kind, "subtask")
  // An epic stays one.
  assert.equal(E.formOf({ ...TYPED, fields: { ...TYPED.fields, issuetype: { id: "1", hierarchyLevel: 1 } } }).kind, "")
  assert.equal(E.formOf(EDIT).kind, "")
})

test("another type asks what it requires and the issue lacks, and no more", () => {
  const f = E.formOf(TYPED), asks = E.asks(f, BUG)
  assert.deepEqual(plain(E.asks(f, null).fields), plain(f.fields))
  assert.equal(M.find(asks.fields, "customfield_2").required, true)
  assert.equal(M.find(asks.fields, "customfield_8").required, true)
  // The description is there already, and Found in can do without.
  assert.equal(M.find(asks.fields, "description"), null)
  assert.equal(M.find(asks.fields, "customfield_9"), null)
  assert.ok(M.find(E.asks(E.formOf({ ...TYPED, fields: { ...TYPED.fields, description: null } }), BUG).fields, "description"))
  // One that can't be asked here only matters when it's empty.
  const odd = C.meta("4", [field("customfield_7", "Sprint", { type: "any" }), field("customfield_4", "Long text", { type: "any" })])
  assert.deepEqual(plain(E.asks(f, odd).blocked), ["Sprint"])
  assert.deepEqual(plain(E.missing(asks.fields, now(f, "4").values)), ["customfield_8"])
})

test("a type Jira takes in an edit goes with the other changes", () => {
  const f = E.formOf(TYPED)
  assert.deepEqual(plain(E.plan(f, null, now(f, "2", { customfield_1: "11" }))), { fields: { customfield_1: { id: "11" } }, move: null })
  assert.deepEqual(plain(E.plan(f, C.meta("5", []), now(f, "5", { customfield_1: "11" }))), { fields: { customfield_1: { id: "11" }, issuetype: { id: "5" } }, move: null })
})

test("any other type is a move in the same project, once the values are in", () => {
  const f = E.formOf(TYPED)
  // Everything it requires is on the issue: Jira keeps it.
  const kept = E.plan(f, C.meta("4", [field("customfield_2", "Customer", { type: "array", items: "string" })]), now(f, "4", { customfield_2: "c" }))
  assert.deepEqual(plain(kept.fields), { customfield_2: ["c"] })
  assert.deepEqual(plain(E.moveBody("PRJ", { id: "1", parent: "7" }, kept.move)), {
    sendBulkNotification: false,
    targetToSourcesMapping: { "PRJ,4,7": { issueIdsOrKeys: ["1"], inferClassificationDefaults: true, inferFieldDefaults: true, inferStatusDefaults: true, inferSubtaskTypeDefault: true } }
  })
  // Severity isn't on a task, so it goes with the move, and then so does all that's required.
  const more = E.plan(f, BUG, now(f, "4", { customfield_8: "80" }))
  assert.deepEqual(plain(more.fields), {})
  const body = plain(E.moveBody("PRJ", { id: "1", parent: "" }, more.move)).targetToSourcesMapping["PRJ,4"]
  assert.equal(body.inferFieldDefaults, false)
  assert.deepEqual(body.targetMandatoryFields, [{ fields: {
    customfield_2: { retain: true, type: "raw", value: ["a", "b"] }, description: { retain: true, type: "adf", value: { type: "doc" } }, customfield_8: { retain: true, type: "raw", value: ["80"] }
  } }])
})

test("how a move went", () => {
  assert.equal(E.moved({ status: "RUNNING" }, "1"), null)
  assert.deepEqual(plain(E.moved({ status: "COMPLETE", processedAccessibleIssues: [1] }, "1")), { ok: true, detail: "" })
  assert.deepEqual(plain(E.moved({ status: "COMPLETE", failedAccessibleIssues: { 1: ["Customer is required."] } }, "1")), { ok: false, detail: "Customer is required." })
  assert.deepEqual(plain(E.moved({ status: "FAILED" }, "1")), { ok: false, detail: "" })
})

test("the new type shows at once, though the search still has the old one", () => {
  const bug = { id: "4", name: "Bug", hierarchyLevel: 0 }
  let d = E.retyped(start(), "jira-11", bug)
  assert.deepEqual(plain(M.typeOf(M.find(d.tasks, "jira-11"))), { name: "Bug", look: "bug" })
  const late = E.settle([issue(11, "Pay page", epic(1))], { titles: {}, gone: {}, types: { 11: { type: bug, until: NOW + 1 } } }, NOW)
  assert.equal(late[0].fields.issuetype.name, "Bug")
  assert.equal(E.settle([issue(11, "Pay page", epic(1))], { titles: {}, gone: {}, types: { 11: { type: bug, until: NOW } } }, NOW)[0].fields.issuetype.name, undefined)
})

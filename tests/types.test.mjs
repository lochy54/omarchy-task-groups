// Issue types: bug, story, task and so on, as Jira has them.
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
const find = (d, id) => M.find(d.tasks, id)
const roundTrips = d => assert.ok(M.same(M.parse(M.serialize(d)), d))

const NOW = Date.parse("2026-12-19T10:00:00Z")
const me = { accountId: "acc-1", displayName: "Luca", site: "acme.atlassian.net" }
const issue = (n, title, issuetype, parent) => ({ id: String(n), key: "PRJ-" + n, fields: {
  summary: title, status: { name: "new", statusCategory: { key: "new" } }, issuetype, parent,
  updated: "2026-12-18T10:00:00.000+0000", assignee: { accountId: "acc-1" } } })
const site = issue(1, "Website", { id: "1", name: "Epic", hierarchyLevel: 1 })
const bug = { id: "4", name: "Bug", hierarchyLevel: 0 }
const TYPES = [
  { id: "9", name: "Epic", hierarchyLevel: 1 }, { id: "4", name: "Bug", hierarchyLevel: 0 }, { id: "5", name: "Story", hierarchyLevel: 0 },
  { id: "2", name: "Attività", untranslatedName: "Task", hierarchyLevel: 0 }, { id: "3", name: "Sottotask", subtask: true, hierarchyLevel: -1 }
]
const added = type => M.forJira(M.addTask(J.sync(M.empty(), [site], [], me, NOW), "Call", "jira-1", "m1", NOW), "m1", type)
const asBug = { id: "4", name: "Bug", look: "bug", for: "PRJ/task" }

test("a type's look comes from its name, then its icon in Jira", () => {
  const look = (name, more = {}) => C.lookOf({ name, hierarchyLevel: 0, ...more })
  assert.deepEqual(["Bug", "Errore", "Story", "Storia", "New Feature", "Nuova funzionalità", "Improvement", "Miglioramento", "Task", "Attività"].map(n => look(n)),
    ["bug", "bug", "story", "story", "feature", "feature", "improvement", "improvement", "task", "task"])
  assert.equal(look("Sottotask", { subtask: true, hierarchyLevel: -1 }), "subtask")
  assert.equal(look("Sub-bug", { subtask: true, hierarchyLevel: -1 }), "bug")
  assert.equal(look("Usterka", { avatarId: 10303 }), "bug")
  assert.equal(look("Debugging"), "other")
  assert.equal(C.lookOf({ name: "Zadanie", untranslatedName: "Task" }), "task")
  assert.equal(C.lookOf(null), "other")
})

test("what a project can make: the usual type first, then as Jira lists them", () => {
  assert.deepEqual(plain(C.types(TYPES, "task")), [{ id: "2", name: "Attività", look: "task" }, { id: "4", name: "Bug", look: "bug" }, { id: "5", name: "Story", look: "story" }])
  assert.deepEqual(plain(C.types(TYPES, "subtask")), [{ id: "3", name: "Sottotask", look: "subtask" }])
  assert.deepEqual(plain(C.types(null, "task")), [])
})

test("tasks from Jira have their type, in the tree too, and it follows Jira", () => {
  let d = J.sync(M.empty(), [site], [issue(11, "Pay", bug, site)], me, NOW)
  assert.deepEqual([find(d, "jira-11").jira.typeName, find(d, "jira-11").jira.look], ["Bug", "bug"])
  assert.deepEqual(plain(M.typeOf(find(d, "jira-11"))), { name: "Bug", look: "bug" })
  const row = M.tree(d, "").filter(r => r.id === "jira-11")[0]
  assert.deepEqual([row.type, row.look], ["Bug", "bug"])
  roundTrips(d)
  d = J.sync(d, [site], [issue(11, "Pay", { id: "5", name: "Story", hierarchyLevel: 0 }, site)], me, NOW)
  assert.equal(find(d, "jira-11").jira.look, "story")
  // Of the user's own: none.
  assert.equal(M.typeOf(find(M.addTask(d, "x", "", "m1", NOW), "m1")), null)
})

test("a type from the file is checked", () => {
  const d = plain(J.sync(M.empty(), [site], [issue(11, "Pay", bug, site)], me, NOW))
  d.tasks[0].jira.look = "nonsense"
  d.tasks[0].jira.typeName = "x".repeat(500) + "\n"
  const t = find(M.parse(JSON.stringify(d)), "jira-11")
  assert.equal(t.jira.look, "other")
  assert.ok(t.jira.typeName.length <= 60)
  const w = plain(added(asBug))
  find(w, "m1").create.type.id = "../4"
  assert.equal(find(M.parse(JSON.stringify(w)), "m1").create.type, undefined)
})

test("a task is made as the type picked for it, while it's still in a place that has it", () => {
  let d = added(asBug)
  roundTrips(d)
  assert.equal(C.order(d, "m1", me).type, "4")
  assert.deepEqual(plain(M.typeOf(find(d, "m1"))), { name: "Bug", look: "bug" })
  assert.equal(C.order(added(), "m1", me).type, "")
  // Now a subtask: a bug is a task's type.
  d = J.sync(d, [site], [issue(11, "Pay", bug, site)], me, NOW)
  d = M.forJira(M.setGroup(d, "m1", "jira-11", NOW), "m1")
  assert.equal(C.order(d, "m1", me).type, "")
  const moved = plain(added(asBug))
  find(moved, "m1").create.type.for = "OTHER/task"
  assert.equal(C.order(moved, "m1", me).type, "")
})

test("once made it has the type it was made as", () => {
  const d = C.made(added(asBug), "m1", { id: "50", key: "PRJ-50", type: { name: "Bug", look: "bug" } }, me, NOW)
  assert.deepEqual([find(d, "m1").jira.typeName, find(d, "m1").jira.look], ["Bug", "bug"])
  roundTrips(d)
})

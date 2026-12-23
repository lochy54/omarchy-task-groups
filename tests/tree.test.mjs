// Subtasks: a task that holds others, here and in Jira.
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

const NOW = Date.parse("2026-12-19T10:00:00Z"), MIN = 60000
const me = { accountId: "acc-1", displayName: "Luca", site: "acme.atlassian.net" }
const other = { ...me, site: "other.atlassian.net" }
const status = cat => ({ name: cat, statusCategory: { key: cat } })
const issue = (n, title, level, parent, extra = {}) => ({ id: String(n), key: "PRJ-" + n, fields: {
  summary: title, status: status("new"), issuetype: { id: String(5 - level), hierarchyLevel: level, subtask: level < 0 },
  updated: "2026-12-18T10:00:00.000+0000", assignee: { accountId: "acc-1" }, ...(parent ? { parent } : {}), ...extra } })
const theirs = { assignee: { accountId: "acc-9" } }
const site = issue(1, "Website", 1)
const header = issue(11, "Header", 0, site)
const logo = issue(12, "Logo", -1, header)
const sync = (d, epics, tasks, parents = [], at = NOW, more = {}) => J.sync(d, epics, tasks, me, at, { parents, ...more })
const at = (d, id) => { const t = find(d, id); return t ? [t.groupId, t.parentId || ""] : null }
const names = list => plain(list).map(t => t.title)
const logged = d => plain(d.pendingWorklogs).map(w => [w.issueKey, w.seconds, w.comment])

// A group of the user's own: Trip > Book > (Flight, Hotel).
function trip() {
  let d = M.addGroup(M.empty(), "Trip", "g1")
  d = M.addTask(d, "Book", "g1", "book", NOW)
  d = M.addTask(d, "Hotel", "book", "hotel", NOW)
  return M.addTask(d, "Flight", "book", "flight", NOW)
}

test("a task holds subtasks, one level deep, in its own group", () => {
  const d = trip()
  assert.deepEqual([at(d, "flight"), at(d, "book")], [["g1", "book"], ["g1", ""]])
  roundTrips(d)
  // A subtask holds none: what's added to it goes beside it.
  assert.deepEqual(at(M.addTask(d, "Seat", "flight", "seat", NOW), "seat"), ["g1", "book"])
})

test("a task's page shows its subtasks; its group shows everything, subtasks under their task", () => {
  let d = M.addTask(trip(), "Pack", "g1", "pack", NOW)
  assert.deepEqual(names(M.tasksIn(d, "book", "todo")), ["Flight", "Hotel"])
  assert.deepEqual(names(M.tasksIn(d, "g1", "todo")), ["Pack", "Book", "Flight", "Hotel"])
  assert.deepEqual(plain(M.tally(d, "book")), { total: 2, done: 0, open: 2 })
  assert.equal(M.under(d, "g1", null, find(d, "flight")), true)
  assert.equal(M.under(d, "book", null, find(d, "flight")), false)
  // Its task in another tab: it stands on its own.
  d = M.setStatus(d, "book", "done", NOW)
  assert.deepEqual(names(M.tasksIn(d, "g1", "todo")), ["Pack", "Flight", "Hotel"])
  assert.equal(M.under(d, "g1", null, find(d, "flight")), false)
})

const rows = (d, open) => plain(M.tree(d, open || "")).map(r => "  ".repeat(r.depth) + (r.more ? "+" + r.more : r.name || "-") + (r.holds ? (r.folded ? " >" : " v") : ""))

test("the tree: every group, its open tasks, and their open subtasks", () => {
  let d = M.addTask(M.addGroup(trip(), "Home", "g2"), "Loose", "", "loose", NOW)
  assert.deepEqual(rows(d), ["Trip v", "  Book v", "    Flight", "    Hotel", "Home", "- v", "  Loose"])
  assert.deepEqual(plain(M.tree(d, "")).filter(r => r.branch).map(r => [r.id, r.open]), [["book", 2]])
  // Any of them folds, and stays so.
  for (const [id, left] of [["g1", ["Trip >", "Home", "- v", "  Loose"]], ["book", ["Trip v", "  Book >", "Home", "- v", "  Loose"]], ["none", ["Trip v", "  Book v", "    Flight", "    Hotel", "Home", "- >"]]]) {
    const folded = M.setFolded(d, id, true)
    roundTrips(folded)
    assert.deepEqual(rows(folded), left)
    assert.ok(M.same(M.setFolded(folded, id, false), d))
  }
  // The task whose page is open is always there.
  assert.deepEqual(rows(M.setFolded(d, "g1", true), "book").slice(0, 3), ["Trip >", "  Book v", "    Flight"])
  // What's done leaves, unless something in it isn't.
  d = trip()
  for (const id of ["book", "flight"]) d = M.setStatus(d, id, "done", NOW)
  assert.deepEqual(rows(d), ["Trip v", "  Book v", "    Hotel", "-"])
  d = M.setStatus(d, "hotel", "done", NOW)
  assert.deepEqual(rows(d), ["Trip", "-"])
  assert.deepEqual(rows(d, "book"), ["Trip v", "  Book", "-"])
  assert.deepEqual(rows(M.empty()), [])
})

test("a long group is cut short in the tree", () => {
  let d = M.addGroup(M.empty(), "Long", "g1")
  for (let i = 0; i < M.MAX_BRANCH + 5; i++) d = M.addTask(d, "t" + i, "g1", "t" + i, NOW)
  const all = rows(d)
  assert.equal(all.length, M.MAX_BRANCH + 3)
  assert.equal(all[M.MAX_BRANCH + 1], "  +5")
  assert.equal(plain(M.tree(d, "")).find(r => r.more).goes, "g1")
  assert.ok(rows(d, "t0").includes("  t0"))
})

test("moving: into a task, out of it, and a task with what it holds", () => {
  let d = M.addTask(M.addGroup(trip(), "Home", "g2"), "Loose", "", "loose", NOW)
  assert.deepEqual(at(M.setGroup(d, "loose", "book", NOW), "loose"), ["g1", "book"])
  assert.deepEqual(at(M.setGroup(d, "flight", "g1", NOW), "flight"), ["g1", ""])
  assert.deepEqual(at(M.setGroup(d, "flight", "", NOW), "flight"), ["", ""])
  const moved = M.setGroup(d, "book", "g2", NOW)
  assert.deepEqual([at(moved, "book"), at(moved, "hotel")], [["g2", ""], ["g2", "book"]])
  // Not into itself, nor into another task while it holds some.
  assert.equal(M.accepts(d, "book", "book"), false)
  assert.equal(M.accepts(d, "loose", "book"), false)
  assert.equal(M.accepts(d, "book", "loose"), true)
  assert.equal(M.accepts(d, "g2", "book"), true)
  assert.ok(M.same(M.setGroup(d, "book", "loose", NOW), d))
  assert.deepEqual(plain(M.removeTask(d, "book").tasks).map(t => t.id), ["loose"])
  assert.deepEqual(plain(M.removeGroup(d, "g1").tasks).map(t => t.id), ["loose"])
})

test("a broken file, or two bars editing at once, never leaves a subtask astray", () => {
  const raw = plain(trip())
  raw.tasks.push({ ...raw.tasks[0], id: "a", parentId: "gone" }, { ...raw.tasks[0], id: "b", parentId: "b" }, { ...raw.tasks[0], id: "c", parentId: "flight" }, { ...raw.tasks[0], id: "e", parentId: 7 })
  raw.tasks.find(t => t.id === "hotel").groupId = "elsewhere"
  const d = M.parse(JSON.stringify(raw))
  for (const id of ["a", "b", "c", "e"]) assert.deepEqual(at(d, id), ["g1", ""], id)
  assert.deepEqual(at(d, "hotel"), ["g1", "book"])
  roundTrips(d)
  const base = M.addGroup(trip(), "Home", "g2")
  let merged = M.merge(base, M.addTask(base, "Seat", "book", "seat", NOW), M.setGroup(base, "book", "g2", NOW))
  assert.deepEqual(at(merged, "seat"), ["g2", "book"])
  merged = M.merge(base, M.addTask(base, "Seat", "book", "seat", NOW), M.removeTask(base, "book"))
  assert.deepEqual(at(merged, "seat"), ["g1", ""])
})

// ---- from Jira

test("the user's subtasks sit under their task", () => {
  const d = sync(M.empty(), [site], [logo, header])
  assert.deepEqual([at(d, "jira-12"), at(d, "jira-11")], [["jira-1", "jira-11"], ["jira-1", ""]])
  assert.deepEqual(names(M.tasksIn(d, "jira-1", "todo")), ["Header", "Logo"])
  roundTrips(d)
  assert.ok(M.same(sync(d, [site], [logo, header]), d))
  // No longer the user's: gone, the task stays.
  assert.deepEqual(names(sync(d, [site], [header]).tasks), ["Header"])
  // Moved to another task in Jira.
  const footer = issue(13, "Footer", 0, site)
  assert.deepEqual(at(sync(d, [site], [header, footer, issue(12, "Logo", -1, footer)]), "jira-12"), ["jira-1", "jira-13"])
})

test("a subtask shows even when its task and epic are somebody else's", () => {
  const shop = issue(2, "Shop", 1, null, theirs), cart = issue(21, "Cart", 0, shop, theirs), icon = issue(22, "Icon", -1, cart)
  assert.deepEqual(plain(J.missingParents([icon, logo, header])), ["21"])
  const d = sync(M.empty(), [], [icon], [cart])
  assert.deepEqual(plain(d.groups).map(g => [g.name, g.jira.mine]), [["Shop", false]])
  // The task is only a branch of the tree: not the user's to time or count.
  assert.deepEqual(plain(M.tree(d, "")).map(r => r.name), ["Shop", "Cart", "Icon", "", ""])
  for (const view of ["all", "jira-2"]) assert.deepEqual(names(M.inView(d, view)), ["Icon"])
  assert.deepEqual(names(M.tasksIn(d, "jira-21", "todo")), ["Icon"])
  assert.equal(M.under(d, "jira-2", null, find(d, "jira-22")), false)
  roundTrips(d)
  assert.ok(M.same(sync(d, [], [icon], [cart]), d))
  // It becomes the user's, and stops being so with its timer running.
  let mine = sync(d, [], [icon, issue(21, "Cart", 0, shop)])
  assert.deepEqual(names(M.inView(mine, "all")).sort(), ["Cart", "Icon"])
  mine = sync(M.toggleTimer(mine, "jira-21", NOW), [], [icon], [cart], NOW + 2 * MIN)
  assert.deepEqual(names(M.inView(mine, "all")), ["Icon"])
  assert.deepEqual(logged(mine), [["PRJ-21", 120, ""]])
  // Seconds and a comment too little to send are kept until it's back.
  mine = M.setComment(M.toggleTimer(sync(d, [], [icon, issue(21, "Cart", 0, shop)]), "jira-21", NOW), "jira-21", "asked")
  mine = sync(mine, [], [icon], [cart], NOW + 40000)
  assert.deepEqual(plain(mine.jiraDrafts).map(k => [k.issueKey, k.seconds, k.comment]), [["PRJ-21", 40, "asked"]])
  roundTrips(mine)
  assert.ok(M.same(sync(mine, [], [icon], [cart], NOW + 40000), mine))
  mine = sync(mine, [], [icon, issue(21, "Cart", 0, shop)], [], NOW + MIN)
  assert.deepEqual([find(mine, "jira-21").unloggedSeconds, find(mine, "jira-21").comment, mine.jiraDrafts.length], [40, "asked", 0])
  // Without its subtask, neither is there.
  assert.deepEqual([sync(d, [], []).groups.length, sync(d, [], []).tasks.length], [0, 0])
})

test("a subtask whose task can't be read, or whose epic is done, isn't shown; one whose task has no epic is", () => {
  const lone = issue(31, "Lone", 0), closed = issue(3, "Old", 1, null, { status: status("done") })
  assert.equal(sync(M.empty(), [site], [logo]).tasks.length, 0)
  assert.equal(sync(M.empty(), [site], [issue(32, "x", -1, lone)], [lone]).tasks.length, 2)
  const old = issue(33, "y", 0, closed)
  assert.equal(sync(M.empty(), [site], [old, issue(34, "z", -1, old)]).tasks.length, 0)
  // An incomplete answer removes nothing.
  const d = sync(M.empty(), [site], [header, logo])
  assert.equal(sync(d, [site], [logo], [], NOW, { complete: false }).tasks.length, 2)
})

test("time on a subtask goes on the subtask", () => {
  let d = sync(M.empty(), [site], [header, logo])
  d = M.setComment(M.toggleTimer(d, "jira-12", NOW), "jira-12", "drew it")
  assert.deepEqual(logged(M.pauseTask(d, "jira-12", NOW + 2 * MIN)), [["PRJ-12", 120, "drew it"]])
})

// ---- subtasks added here

function added() {
  const d = sync(M.empty(), [site], [header])
  return M.forJira(M.addTask(d, "Menu", "jira-11", "m1", NOW), "m1")
}

test("one added to a Jira task is made in Jira; in a task kept here it isn't", () => {
  let d = added()
  assert.equal(C.nextToCreate(d, NOW, me).id, "m1")
  roundTrips(d)
  d = C.made(d, "m1", { id: "50", key: "PRJ-50" }, me, NOW)
  assert.deepEqual(at(d, "m1"), ["jira-1", "jira-11"])
  d = sync(d, [site], [header, issue(50, "Menu", -1, header)], [], NOW + MIN)
  assert.deepEqual(names(d.tasks), ["Menu", "Header"])
  d = M.addTask(sync(M.empty(), [site], []), "Local", "jira-1", "p", NOW)
  assert.equal(find(M.forJira(M.addTask(d, "x", "p", "k", NOW), "k"), "k").create, undefined)
  d = M.addTask(trip(), "x", "book", "k", NOW)
  assert.equal(find(M.forJira(d, "k"), "k").create, undefined)
})

test("a subtask waits for its task to be made, and its time and comment follow", () => {
  let d = M.forJira(M.addTask(sync(M.empty(), [site], []), "Call", "jira-1", "p", NOW), "p")
  d = M.forJira(M.addTask(d, "Dial", "p", "k", NOW), "k")
  assert.equal(C.nextToCreate(d, NOW, me).id, "p")
  d = M.setComment(M.pauseTask(M.toggleTimer(d, "k", NOW), "k", NOW + 90000), "k", "rang twice")
  assert.equal(J.nextToSend(d, NOW, me), null)
  d = C.made(C.claimed(d, "p", NOW), "p", { id: "60", key: "PRJ-60" }, me, NOW)
  roundTrips(d)
  assert.equal(C.nextToCreate(d, NOW, me).id, "k")
  assert.equal(J.nextToSend(d, NOW, me), null)
  d = C.made(d, "k", { id: "61", key: "PRJ-61" }, me, NOW)
  d = M.pauseTask(M.toggleTimer(d, "k", NOW + 5 * MIN), "k", NOW + 5 * MIN + 30000)
  assert.deepEqual(logged(d), [["PRJ-61", 60, ""], ["PRJ-61", 60, "rang twice"]])
  assert.equal(find(d, "k").held, undefined)
})

test("a task moved into an epic is made in Jira with what it holds; kept here, they all are", () => {
  let d = sync(trip(), [site], [])
  d = M.forJira(M.setGroup(d, "book", "jira-1", NOW), "book")
  assert.deepEqual(plain(d.tasks).filter(t => t.create).map(t => t.id).sort(), ["book", "flight", "hotel"])
  d = C.keepHere(d, "book")
  assert.equal(d.tasks.some(t => t.create), false)
})

test("a subtask kept here logs on its task, and stays in the epic when that goes", () => {
  let d = C.keepHere(added(), "m1")
  d = M.toggleTimer(d, "m1", NOW)
  d = sync(d, [site], [], [], NOW + 2 * MIN)
  assert.deepEqual(logged(d), [["PRJ-11", 120, ""]])
  assert.deepEqual(at(d, "m1"), ["jira-1", ""])
  // One still to be made isn't then made as something else.
  d = sync(added(), [site], [], [], NOW + 2 * MIN)
  assert.equal(find(d, "m1").create, undefined)
})

test("the epic leaving, disconnecting or another site: subtasks of your own stay", () => {
  for (const go of [d => sync(d, [], []), d => J.forget(d, NOW), d => J.sync(d, [], [], other, NOW, {})]) {
    const d = go(added())
    assert.deepEqual(plain(d.tasks).map(t => [t.id, t.groupId, t.parentId, t.create]), [["m1", "", undefined, undefined]])
    roundTrips(d)
  }
})

test("what a subtask is made as, and where", () => {
  const types = [{ id: "4", name: "Task", hierarchyLevel: 0 }, { id: "3", name: "Sotto-task", subtask: true, hierarchyLevel: -1 }, { id: "1", name: "Epic", hierarchyLevel: 1 }]
  assert.deepEqual(["epic", "task", "subtask"].map(k => C.issueType(types, k)), ["1", "4", "3"])
  assert.equal(C.issueType(types.slice(0, 1), "subtask"), "")
  let d = added()
  assert.deepEqual(plain(C.placeOf(d, find(d, "m1"))), { kind: "subtask", parent: "PRJ-11", project: "PRJ" })
  d = M.forJira(M.addTask(d, "x", "jira-1", "m2", NOW), "m2")
  assert.deepEqual(plain(C.placeOf(d, find(d, "m2"))), { kind: "task", parent: "PRJ-1", project: "PRJ" })
  d = C.refused(d, "m1", "type", "")
  assert.equal(find(M.parse(M.serialize(d)), "m1").create.problem, "type")
})

test("time put on a new subtask that a sync found first isn't lost", () => {
  let d = C.claimed(added(), "m1", NOW)
  d = sync(d, [site], [header, issue(50, "Menu", -1, header)])
  d = M.setComment(M.toggleTimer(d, "jira-50", NOW), "jira-50", "drew it")
  d = C.made(d, "m1", { id: "50", key: "PRJ-50" }, me, NOW + 30000)
  assert.deepEqual([find(d, "m1").jira.key, find(d, "m1").unloggedSeconds, find(d, "m1").comment, d.jiraDrafts.length], ["PRJ-50", 30, "drew it", 0])
  assert.equal(find(d, "jira-50"), null)
})

test("search: tasks, subtasks, groups and notes, by words, key and without accents", () => {
  let d = J.sync(trip(), [site], [header, logo], me, NOW)
  d = M.addTask(M.addNote(d, "Perché l'hotel costa di più", "n1", NOW), "Città da vedere", "", "loose", NOW)
  d = M.setStatus(d, "hotel", "done", NOW)
  const hits = q => { const f = plain(M.search(d, q)); return [f.groups.map(g => g.name), f.sections.map(s => [s.name, ...s.tasks.map(t => t.title)]), f.notes.map(n => n.id)] }
  assert.deepEqual(hits("HOTEL"), [[], [["Trip", "Hotel"]], ["n1"]])
  assert.deepEqual(hits("citta vedere"), [[], [["", "Città da vedere"]], []])
  assert.deepEqual(hits("vedere mare"), [[], [], []])
  assert.deepEqual(hits("perche"), [[], [], ["n1"]])
  assert.deepEqual(hits("prj-12"), [[], [["Website", "Logo"]], []])
  assert.deepEqual(hits("prj-1"), [["Website"], [["Website", "Logo", "Header"]], []])
  assert.deepEqual(hits("trip"), [["Trip"], [], []])
  assert.deepEqual(hits("  "), [[], [], []])
  // What's still to do comes first.
  d = M.setStatus(M.addTask(M.addTask(d, "Pack one", "g1", "p1", NOW), "Pack two", "g1", "p2", NOW), "p2", "done", NOW)
  assert.deepEqual(hits("pack")[1], [["Trip", "Pack one", "Pack two"]])
  // Somebody else's task isn't one of the user's.
  const shop = issue(2, "Shop", 1, null, theirs), cart = issue(21, "Cart", 0, shop, theirs)
  d = sync(M.empty(), [], [issue(22, "Icon", -1, cart)], [cart])
  assert.deepEqual(hits("cart"), [[], [], []])
})

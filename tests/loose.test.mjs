// Tasks in Jira that are in no epic, and making them from No group.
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
const roundTrips = d => assert.ok(M.same(M.parse(M.serialize(d)), d), M.serialize(d))

const NOW = Date.parse("2026-12-19T10:00:00Z")
const MIN = 60000
const me = { accountId: "acc-1", displayName: "Luca", site: "acme.atlassian.net" }
const TASK = { id: "2", name: "Task", hierarchyLevel: 0 }
const SUB = { id: "3", name: "Sub-task", subtask: true, hierarchyLevel: -1 }
const issue = (n, title, issuetype = TASK, parent, mark, who = "acc-1") => ({ id: String(n), key: "PRJ-" + n, fields: {
  summary: title, status: { name: "Da fare", statusCategory: { key: "new" } }, issuetype, parent,
  updated: "2026-12-18T10:00:00.000+0000", assignee: { accountId: who } },
  properties: mark ? { "task-groups": mark } : undefined })
const site = issue(1, "Website", { id: "1", name: "Epic", hierarchyLevel: 1 })
const start = J.sync(M.empty(), [site], [], me, NOW)
const add = (d, id, title = "Call", place = "", project = "PRJ", type) => M.forJira(M.addTask(d, title, place, id, NOW), id, type, project)
const waiting = add(start, "m1")
const made = (d, id = "m1", n = 81, at = NOW) => C.made(d, id, { id: String(n), key: "PRJ-" + n }, me, at)
const loose = made(waiting)

test("a task in no group waits for Jira only when given a project", () => {
  assert.equal(find(waiting, "m1").create.project, "PRJ")
  assert.equal(find(waiting, "m1").groupId, "")
  roundTrips(waiting)
  assert.equal(find(add(start, "m1", "Call", "", ""), "m1").create, undefined)
  assert.equal(find(add(start, "m1", "Call", "", "../x"), "m1").create, undefined)
  // Never from a group of the user's own.
  const own = M.addGroup(start, "Home", "g1")
  assert.equal(find(add(own, "m1", "Call", "g1"), "m1").create, undefined)
})

test("from the file, one with no project isn't made", () => {
  const d = plain(waiting)
  d.tasks[0].create.project = "no/such"
  assert.equal(find(M.parse(JSON.stringify(d)), "m1").create, undefined)
})

test("it's made with no parent, in the project and as the type picked", () => {
  const bug = { id: "4", name: "Bug", look: "bug", for: "PRJ/task" }
  const what = C.order(add(start, "m1", "Call", "", "PRJ", bug), "m1", me)
  assert.deepEqual([what.project, what.kind, what.type, what.parent], ["PRJ", "task", "4", ""])
  const body = plain(C.issueBody(C.meta("4", [{ fieldId: "assignee" }]), what))
  assert.equal(body.fields.parent, undefined)
  assert.deepEqual(body.fields.project, { key: "PRJ" })
  assert.deepEqual(body.properties, [{ key: "task-groups", value: { id: "m1" } }])
  assert.equal(C.nextToCreate(waiting, NOW, me).id, "m1")
})

test("the fields Jira wants are kept with the task, and gone once it's made", () => {
  let d = C.refused(waiting, "m1", "fields", "")
  d = C.retry(d, "m1", { customfield_1: "10" })
  assert.deepEqual(plain(C.order(d, "m1", me).values), { customfield_1: "10" })
  roundTrips(d)
  d = made(d)
  assert.equal(find(d, "m1").create, undefined)
  assert.equal(find(d, "m1").jira.key, "PRJ-81")
  roundTrips(d)
})

test("time and comments before it's made go on it afterwards, a session each", () => {
  let d = M.toggleTimer(waiting, "m1", NOW)
  d = M.setComment(d, "m1", "called them")
  d = M.pauseTask(d, "m1", NOW + 5 * MIN + 20000)
  roundTrips(d)
  assert.equal(J.nextToSend(d, NOW + 6 * MIN, me), null)
  d = M.pauseTask(M.toggleTimer(d, "m1", NOW + 10 * MIN), "m1", NOW + 10 * MIN + 45000)
  roundTrips(d)
  d = made(d, "m1", 81, NOW + 12 * MIN)
  assert.deepEqual(plain(d.pendingWorklogs.map(w => [w.issueKey, w.seconds, w.comment, w.started, w.taskId])), [
    ["PRJ-81", 300, "called them", new Date(NOW).toISOString(), null], ["PRJ-81", 60, "", new Date(NOW + 10 * MIN).toISOString(), null]])
  assert.equal(find(d, "m1").unloggedSeconds, 5)
  assert.equal(find(d, "m1").draftOf.issueKey, "PRJ-81")
  assert.equal(J.nextToSend(d, NOW + 12 * MIN, me).issueKey, "PRJ-81")
  roundTrips(d)
})

test("a timer running while it's made goes on it whole", () => {
  let d = made(M.toggleTimer(waiting, "m1", NOW), "m1", 81, NOW + MIN)
  d = M.pauseTask(d, "m1", NOW + 3 * MIN)
  assert.deepEqual(plain(d.pendingWorklogs.map(w => [w.issueKey, w.seconds])), [["PRJ-81", 180]])
})

test("kept here, deleted or disconnected, its time isn't sent anywhere", () => {
  const timed = M.pauseTask(M.toggleTimer(waiting, "m1", NOW), "m1", NOW + 5 * MIN)
  assert.equal(timed.pendingWorklogs.length, 1)
  for (const d of [C.keepHere(timed, "m1"), M.removeTask(timed, "m1"), J.forget(timed, NOW), J.sync(timed, [], [], { ...me, accountId: "acc-2" }, NOW)]) {
    assert.equal(d.pendingWorklogs.length, 0)
    assert.ok(!find(d, "m1") || (!find(d, "m1").create && find(d, "m1").timeSpentSeconds === 300))
    roundTrips(d)
  }
})

test("moved to an epic first, its time goes there", () => {
  const timed = M.pauseTask(M.toggleTimer(waiting, "m1", NOW), "m1", NOW + 5 * MIN)
  const d = M.setGroup(timed, "m1", "jira-1", NOW + 6 * MIN)
  assert.deepEqual(plain(d.pendingWorklogs.map(w => [w.issueKey, w.taskId])), [["PRJ-1", null]])
  roundTrips(d)
})

test("moved with the timer running, the session so far goes with it", () => {
  const d = M.setGroup(M.toggleTimer(waiting, "m1", NOW), "m1", "jira-1", NOW + 5 * MIN)
  assert.deepEqual(plain(d.pendingWorklogs.map(w => [w.issueKey, w.seconds])), [["PRJ-1", 300]])
})

test("made on another monitor, time tracked here follows it", () => {
  const timed = M.pauseTask(M.toggleTimer(waiting, "m1", NOW), "m1", NOW + 5 * MIN)
  const d = M.merge(waiting, timed, loose)
  assert.deepEqual(plain(d.pendingWorklogs.map(w => [w.issueKey, w.taskId])), [["PRJ-81", null]])
})

test("its subtasks wait for it, then are made in it", () => {
  let d = add(waiting, "s1", "Dial", "m1", "")
  assert.ok(find(d, "s1").create)
  assert.equal(M.projectOf(d, find(d, "s1")), "PRJ")
  roundTrips(d)
  assert.equal(C.order(d, "s1", me), null)
  assert.equal(C.nextToCreate(d, NOW, me).id, "m1")
  d = M.pauseTask(M.toggleTimer(d, "s1", NOW), "s1", NOW + 2 * MIN)
  d = made(d)
  assert.equal(J.nextToSend(d, NOW + 3 * MIN, me), null)
  const what = C.order(d, "s1", me)
  assert.deepEqual([what.kind, what.parent, what.project], ["subtask", "PRJ-81", "PRJ"])
  d = made(d, "s1", 82)
  assert.deepEqual(plain(d.pendingWorklogs.map(w => w.issueKey)), ["PRJ-82"])
  roundTrips(d)
})

test("a subtask kept here logs on the task, before and after it's made", () => {
  let d = M.addTask(waiting, "Dial", "m1", "s1", NOW)
  d = M.pauseTask(M.toggleTimer(d, "s1", NOW), "s1", NOW + 2 * MIN)
  roundTrips(d)
  assert.deepEqual(plain(made(d).pendingWorklogs.map(w => w.issueKey)), ["PRJ-81"])
})

test("moving a task into one asks, and says where it goes", () => {
  const d = M.addTask(loose, "Dial", "", "s1", NOW)
  assert.deepEqual(plain(M.sendsToJira(d, "s1", "m1")), { name: "Call", key: "PRJ-81", project: "PRJ", subtasks: 0 })
  assert.deepEqual(plain(M.sendsToJira(M.addTask(waiting, "Dial", "", "s1", NOW), "s1", "m1")), { name: "Call", key: "", project: "PRJ", subtasks: 0 })
  assert.equal(M.sendsToJira(M.addTask(start, "x", "", "s1", NOW), "s1", ""), null)
})

test("the user's tasks in no epic show under No group, whoever made them", () => {
  const big = issue(95, "Initiative", { id: "8", name: "Initiative", hierarchyLevel: 2 })
  let d = J.sync(loose, [site], [issue(81, "Call them"), issue(90, "Other"), big, issue(1, "Website", site.fields.issuetype)], me, NOW)
  assert.deepEqual(plain(d.tasks.map(t => [t.id, t.title, t.groupId, t.jira.key])), [["jira-90", "Other", "", "PRJ-90"], ["m1", "Call them", "", "PRJ-81"]])
  roundTrips(d)
  // Time on them goes on them.
  assert.equal(M.worklogTarget(d, find(d, "jira-90")), "PRJ-90")
  // The search can lag behind a new one.
  assert.ok(find(J.sync(loose, [site], [], me, NOW), "m1"))
  // Later, one that's gone from the search is gone here, unless Jira didn't send everything.
  assert.equal(J.sync(d, [site], [], me, NOW + 60 * MIN).tasks.length, 0)
  assert.equal(J.sync(d, [site], [], me, NOW + 60 * MIN, { complete: false }).tasks.length, 2)
})

test("a sync finds one whose request got no answer", () => {
  const d = J.sync(C.claimed(waiting, "m1", NOW), [site], [issue(81, "Call", TASK, undefined, { id: "m1" })], me, NOW)
  assert.equal(d.tasks.length, 1)
  assert.equal(find(d, "m1").jira.key, "PRJ-81")
})

test("put in an epic in Jira it moves to its group, and back", () => {
  const mark = { id: "m1" }
  let d = J.sync(loose, [site], [issue(81, "Call", TASK, site, mark)], me, NOW)
  assert.equal(find(d, "m1").groupId, "jira-1")
  d = J.sync(d, [site], [issue(81, "Call", TASK, undefined, mark)], me, NOW)
  assert.equal(find(d, "m1").groupId, "")
  // One in an epic that's done goes with it, as any other.
  const over = plain(site)
  over.fields.status.statusCategory.key = "done"
  assert.equal(find(J.sync(d, [], [issue(81, "Call", TASK, over, mark)], me, NOW), "m1"), null)
})

test("its subtasks show under it, even once it's somebody else's", () => {
  const mark = { id: "m1" }, parent = issue(81, "Call", TASK, undefined, mark), sub = issue(82, "Dial", SUB, parent)
  let d = J.sync(loose, [site], [parent, sub], me, NOW)
  assert.deepEqual([find(d, "jira-82").parentId, find(d, "jira-82").groupId], ["m1", ""])
  assert.deepEqual(plain(J.missingParents([sub])), ["81"])
  d = J.sync(d, [site], [sub], me, NOW, { parents: [issue(81, "Call", TASK, undefined, mark, "acc-9")] })
  assert.ok(M.holder(find(d, "m1")))
  assert.ok(find(d, "jira-82"))
  roundTrips(d)
})

test("disconnecting takes the ones in Jira away", () => {
  assert.equal(find(J.forget(loose, NOW), "m1"), null)
})

test("the search asks for all the user's tasks", () => {
  assert.equal(J.TASK_JQL, "assignee = currentUser() AND (statusCategory != Done OR updated >= -14d)")
})

test("the project offered first is the one most used here", () => {
  const other = { ...issue(2, "Shop", { id: "1", name: "Epic", hierarchyLevel: 1 }), key: "SHOP-2" }
  const third = { ...issue(3, "Till", { id: "1", name: "Epic", hierarchyLevel: 1 }), key: "SHOP-3" }
  assert.equal(M.usualProject(M.empty()), "")
  assert.equal(M.usualProject(start), "PRJ")
  const d = J.sync(M.empty(), [site, other, third], [], me, NOW)
  assert.equal(M.usualProject(d), "SHOP")
  // Tasks in no epic say more than epics do.
  assert.equal(M.usualProject(made(add(d, "m1"))), "PRJ")
})

test("No epic and No group can be reached with Jira on and nothing here yet", () => {
  assert.deepEqual(plain(M.tree(M.empty(), "")), [])
  assert.deepEqual(plain(M.tree(J.sync(M.empty(), [], [], me, NOW), "")).map(r => r.id), ["noepic", "none"])
})

test("statuses are asked for the projects of all that shows", () => {
  const closed = plain(site)
  closed.fields.status.statusCategory.key = "done"
  assert.deepEqual(plain(J.projects([issue(90, "Other")])), ["PRJ"])
  assert.deepEqual(plain(J.projects([issue(11, "Pay", TASK, closed)])), [])
})

const st = (name, key) => ({ name, statusCategory: { key } })
const steps = { PRJ: J.projectSteps([
  { id: "2", statuses: [st("To release", "indeterminate"), st("Opportunity", "new"), st("Da completare", "new"), st("In corso", "indeterminate"), st("Scartata", "done"), st("Completata", "done")] },
  { id: "1", statuses: [st("Epic only", "new")] }]) }
const at = (n, name, key, title = "t" + n) => { const i = issue(n, title); i.fields.status = st(name, key); return i }

test("No epic's tabs are the Jira statuses of the tasks there", () => {
  let d = J.sync(start, [site], [at(81, "Opportunity", "new"), at(82, "To release", "indeterminate")], me, NOW, { steps })
  const tabs = M.tabs(d, "noepic")
  assert.deepEqual(plain(tabs.map(t => [t.name, t.status])), [["Opportunity", "todo"], ["Da completare", "todo"],
    ["To release", "in_progress"], ["In corso", "in_progress"], ["Scartata", "done"], ["Completata", "done"]])
  const names = (d, i) => plain(M.tasksIn(d, "noepic", tabs[i].id, tabs).map(t => t.id))
  assert.deepEqual([names(d, 0), names(d, 1), names(d, 2)], [["jira-81"], [], ["jira-82"]])
  // The page of a task there has the same ones.
  assert.deepEqual(plain(M.tabs(d, "jira-81")), plain(tabs))
  roundTrips(d)
  // Kept while Jira can't be asked for them; gone with the last task.
  d = J.sync(d, [site], [at(81, "Opportunity", "new")], me, NOW)
  assert.equal(M.tabs(d, "noepic").length, 6)
  d = J.sync(d, [site], [], me, NOW, { steps })
  assert.deepEqual(plain(M.tabs(d, "noepic").map(t => t.id)), ["todo", "in_progress", "done"])
  roundTrips(d)
  // Nor do they outlive the connection.
  d = J.forget(J.sync(start, [site], [at(81, "Opportunity", "new")], me, NOW, { steps }), NOW)
  assert.equal(M.tabs(d, "noepic").length, 3)
})

test("the user's own tasks sit in the plainest tab of their kind, not just the first", () => {
  let d = J.sync(start, [site], [at(81, "Opportunity", "new")], me, NOW, { steps })
  d = M.addTask(d, "Water the plants", "jira-81", "b1", NOW)
  const tabs = M.tabs(d, "noepic"), name = d => tabs.find(t => t.id === M.tabOf(tabs, find(d, "b1"))).name
  assert.equal(name(d), "Da completare")
  assert.equal(name(M.toggleTimer(d, "b1", NOW)), "In corso")
  assert.equal(name(M.setStatus(d, "b1", "done", NOW)), "Completata")
  assert.equal(M.tabFor(tabs, "todo").name, "Da completare")
  // With no such name, the first.
  assert.equal(M.tabFor([{ id: "todo:a", name: "A", status: "todo" }, { id: "todo:b", name: "B", status: "todo" }], "todo").name, "A")
})

test("tasks in Jira and the user's own never share a page without a group", () => {
  let d = J.sync(start, [site], [at(81, "Opportunity", "new")], me, NOW, { steps })
  d = M.addTask(d, "Water the plants", "", "b1", NOW)
  d = M.addTask(d, "Kept here", "jira-81", "b2", NOW)       // a subtask goes with its task
  d = add(d, "m1")                                          // and one on its way to Jira is there already
  const ids = v => plain(M.inView(d, v).map(t => t.id))
  assert.deepEqual(ids("noepic"), ["m1", "b2", "jira-81"])
  assert.deepEqual(ids("none"), ["b1"])
  assert.equal(ids("all").length, 4)
  assert.deepEqual(plain(M.tabs(d, "none").map(t => t.id)), ["todo", "in_progress", "done"])
  assert.deepEqual(["b1", "b2", "m1", "jira-81"].map(id => M.homeOf(d, find(d, id))), ["none", "noepic", "noepic", "noepic"])
  assert.deepEqual(plain(M.tree(d, "")).filter(r => r.depth < 2).map(r => [r.id, r.depth, r.jira]), [["jira-1", 0, true],
    ["noepic", 0, true], ["m1", 1, false], ["jira-81", 1, true], ["none", 0, false], ["b1", 1, false]])
  assert.deepEqual(plain(M.sections(d, "all", "todo").map(s => s.id)), ["noepic", "none"])
  assert.deepEqual(plain(M.search(d, "t").sections.map(s => s.id)), ["noepic", "none"])
  // Kept here after all, it's the user's own.
  assert.equal(M.homeOf(C.keepHere(d, "m1"), find(C.keepHere(d, "m1"), "m1")), "none")
  // Each folds by itself.
  d = M.setFolded(d, "noepic", true)
  roundTrips(d)
  assert.deepEqual(plain(M.tree(d, "")).filter(r => !r.depth).map(r => r.folded), [false, true, false])
  roundTrips(M.setFolded(d, "noepic", false))
})

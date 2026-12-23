// Run: node --test tests/
import test from "node:test"
import assert from "node:assert/strict"
import fs from "node:fs"
import vm from "node:vm"

// QML's ".import" lines aren't JavaScript; Model is handed in instead.
function load(name, globals) {
  const src = fs.readFileSync(new URL(`../src/${name}`, import.meta.url), "utf8")
    .split("\n").filter(l => !l.startsWith(".import") && !l.startsWith(".pragma")).join("\n")
  const context = vm.createContext(globals)
  vm.runInContext(src, context)
  return context
}

const M = load("Model.js", {})
const J = load("Jira.js", { Model: M, Create: load("Create.js", { Model: M }) })
const plain = x => JSON.parse(JSON.stringify(x))

test("settings: site and email validated", () => {
  const ok = plain(J.checkSettings({ jira: "On", jiraSite: " ACME.atlassian.net ", jiraEmail: "a@b.c" }))
  assert.deepEqual(ok, { on: true, site: "acme.atlassian.net", email: "a@b.c", problems: [] })
  assert.deepEqual(plain(J.checkSettings({ jira: "On", jiraSite: "evil.com", jiraEmail: "a@b.c" })).problems, ["site"])
  assert.deepEqual(plain(J.checkSettings({ jira: "On", jiraSite: "x.atlassian.net.evil.com", jiraEmail: "" })).problems, ["site", "email"])
  assert.deepEqual(plain(J.checkSettings({ jira: "On", jiraSite: "a.atlassian.net", jiraEmail: 'a"b@c.d' })).problems, ["email"])
  assert.equal(J.checkSettings({ jira: "Off", jiraSite: "a.atlassian.net", jiraEmail: "a@b.c" }).on, false)
  assert.equal(J.checkSettings({}).on, false)
  assert.equal(J.checkSettings(null).on, false)
})

test("site: a name, an address or a pasted link", () => {
  for (const typed of ["acme", " Acme.atlassian.net ", "https://acme.atlassian.net/jira/software/projects/PRJ/boards/1?x=1", "acme.atlassian.net/"])
    assert.equal(J.siteFrom(typed), "acme.atlassian.net", typed)
  assert.equal(J.siteFrom(""), "")
  assert.deepEqual(plain(J.checkSettings({ jiraSite: J.siteFrom("https://evil.com/acme.atlassian.net"), jiraEmail: "a@b.c" })).problems, ["site"])
})

test("token file mode and owner", () => {
  assert.equal(J.tokenProblem("600 1000", "1000"), "")
  assert.equal(J.tokenProblem("400 1000", "1000"), "")
  assert.equal(J.tokenProblem("644 1000", "1000"), "mode")
  assert.equal(J.tokenProblem("660 1000", "1000"), "mode")
  assert.equal(J.tokenProblem("600 0", "1000"), "owner")
  assert.equal(J.tokenProblem("", "1000"), "missing")
})

test("token cleaned", () => {
  assert.equal(J.cleanToken("abcDEF0123456789xyz\n"), "abcDEF0123456789xyz")
  assert.equal(J.cleanToken("  ATATT3xFfGF0abc_def-ghi=1234  \r\n"), "ATATT3xFfGF0abc_def-ghi=1234")
  assert.equal(J.cleanToken('abcdefghijklmnop"q'), null)
  assert.equal(J.cleanToken("short"), null)
  assert.equal(J.cleanToken("abcdefgh ijklmnopq"), null)
})

// ---- mapping Jira onto the data

const NOW = Date.parse("2026-12-19T10:00:00Z")
const NAMES = { new: "Da fare", indeterminate: "In corso", done: "Completata" }
const status = (cat, name) => ({ name: name || NAMES[cat], statusCategory: { key: cat } })
function epic(n, summary, cat = "indeterminate", updated = "2026-12-18T10:00:00.000+0000") {
  return { id: String(n), key: "PRJ-" + n, fields: { summary, status: status(cat), issuetype: { hierarchyLevel: 1 }, updated } }
}
function task(n, summary, cat, parent, step) {
  return {
    id: String(n), key: "PRJ-" + n,
    fields: {
      summary, status: status(cat, step), issuetype: { id: "10001", hierarchyLevel: 0 }, updated: "2026-12-18T10:00:00.000+0000",
      parent: parent && { id: parent.id, key: parent.key, fields: { summary: parent.fields.summary, status: parent.fields.status, issuetype: { hierarchyLevel: 1 } } }
    }
  }
}
const me = { accountId: "acc-1", displayName: "Luca", site: "acme.atlassian.net" }
const byKey = (list, key) => list.find(x => x.jira && x.jira.key === key)

test("epics become groups, and only mine", () => {
  const e1 = epic(1, "Website")
  const d = J.sync(M.empty(), [e1], [task(11, "Header", "new", e1)], me, NOW)
  assert.equal(d.groups.length, 1)
  assert.deepEqual(plain(d.groups[0].jira), { key: "PRJ-1", id: "1", mine: true, steps: [] })
  assert.equal(d.groups[0].name, "Website")
  const t = byKey(d.tasks, "PRJ-11")
  assert.equal(t.groupId, d.groups[0].id)
  assert.equal(t.status, "todo")
  assert.deepEqual(plain(d.jiraAccount), me)
})

test("an epic not mine appears through my task", () => {
  const other = epic(2, "Someone else's", "indeterminate")
  const d = J.sync(M.empty(), [], [task(21, "Mine", "indeterminate", other)], me, NOW)
  assert.equal(d.groups.length, 1)
  assert.equal(d.groups[0].jira.mine, false)
  assert.equal(byKey(d.tasks, "PRJ-21").status, "in_progress")
})

test("tasks under a closed epic, or under something that isn't one, are left out; those in none aren't", () => {
  const closed = epic(3, "Closed", "done")
  const notEpic = { id: "4", key: "PRJ-4", fields: { summary: "story", status: status("new"), issuetype: { hierarchyLevel: 0 } } }
  const t = task(41, "under a story", "new", notEpic)
  t.fields.parent.fields.issuetype.hierarchyLevel = 0
  const d = J.sync(M.empty(), [], [task(31, "x", "new", closed), t, task(51, "orphan", "new", null)], me, NOW)
  assert.equal(d.groups.length, 0)
  assert.deepEqual(plain(d.tasks.map(x => [x.jira.key, x.groupId])), [["PRJ-51", ""]])
})

test("closed epic: its group and Jira tasks go, tasks added by hand stay", () => {
  const e1 = epic(1, "Website")
  let d = J.sync(M.empty(), [e1], [task(11, "Header", "new", e1)], me, NOW)
  d = M.addTask(d, "my own task", d.groups[0].id, "m1", NOW)
  d = M.toggleTimer(d, "m1", NOW)
  d = J.sync(d, [], [], me, NOW + 120000)
  assert.equal(d.groups.length, 0)
  assert.deepEqual(plain(d.tasks).map(t => [t.id, t.groupId, t.timeSpentSeconds, t.timer.isRunning]), [["m1", "", 120, false]])
  // The session was on the epic, so it is still logged there.
  assert.deepEqual(plain(d.pendingWorklogs).map(w => [w.issueKey, w.seconds]), [["PRJ-1", 120]])
})

test("an incomplete search removes nothing", () => {
  const e1 = epic(1, "Website"), e2 = epic(2, "Shop")
  let d = J.sync(M.empty(), [e1, e2], [task(11, "Header", "new", e1), task(21, "Cart", "new", e2)], me, NOW)
  d = M.addTask(d, "mine", "jira-2", "m1", NOW)
  d = J.sync(d, [e1], [task(11, "Header 2", "new", e1)], me, NOW, { complete: false })
  assert.deepEqual(plain(d.groups).map(g => g.id).sort(), ["jira-1", "jira-2"])
  assert.deepEqual(plain(d.tasks).map(t => t.id).sort(), ["jira-11", "jira-21", "m1"])
  assert.equal(byKey(d.tasks, "PRJ-11").title, "Header 2")
  assert.equal(M.find(d.tasks, "m1").groupId, "jira-2")
})

test("an incomplete search never pushes groups past the limit", () => {
  const many = []
  for (let i = 1; i <= M.MAX_GROUPS; i++) many.push(epic(i, "e" + i))
  let d = J.sync(M.empty(), many, [], me, NOW)
  d = J.sync(d, [epic(900, "newer", "new", "2026-12-19T00:00:00.000+0000")], [], me, NOW, { complete: false })
  assert.equal(d.groups.length, M.MAX_GROUPS)
  assert.ok(!byKey(d.groups, "PRJ-900"))
})

test("past the group limit, an epic holding tasks added by hand keeps its place", () => {
  const old = epic(1, "old", "new", "2026-01-01T00:00:00.000+0000")
  let d = J.sync(M.empty(), [old], [], me, NOW)
  d = M.addTask(d, "mine", "jira-1", "m1", NOW)
  const many = [old]
  for (let i = 2; i <= M.MAX_GROUPS + 1; i++) many.push(epic(i, "e" + i))
  d = J.sync(d, many, [], me, NOW)
  assert.equal(d.groups.length, M.MAX_GROUPS)
  assert.equal(M.find(d.tasks, "m1").groupId, "jira-1")
  assert.equal(d.jiraHidden, 1)
})

test("another site or account starts afresh, and keeps tasks added by hand", () => {
  const e1 = epic(1, "Website")
  for (const other of [{ ...me, site: "other.atlassian.net" }, { ...me, accountId: "acc-2" }]) {
    let d = J.sync(M.empty(), [e1], [task(11, "Header", "new", e1)], me, NOW)
    d = M.addTask(d, "mine", "jira-1", "m1", NOW)
    d = M.toggleTimer(d, "jira-11", NOW)
    // Same issue ids on the other side; even an incomplete search clears the old ones.
    d = J.sync(d, [epic(1, "Unrelated")], [], other, NOW + 60000, { complete: false })
    assert.deepEqual(plain(d.groups).map(g => g.name), ["Unrelated"])
    assert.deepEqual(plain(d.tasks).map(t => [t.id, t.groupId]), [["m1", ""]])
    assert.deepEqual(plain(d.pendingWorklogs).map(w => [w.site, w.accountId]), [[me.site, me.accountId]])
    assert.deepEqual(plain(d.jiraAccount), other)
  }
})

// A task added by hand to an epic, with 40 seconds and a comment that are too
// little to send yet.
function withDraft() {
  let d = J.sync(M.empty(), [epic(1, "Website")], [], me, NOW)
  d = M.toggleTimer(M.addTask(d, "mine", "jira-1", "m1", NOW), "m1", NOW)
  return M.setComment(d, "m1", "called the client")
}
const draft = d => { const t = M.find(d.tasks, "m1"); return [t.groupId, t.unloggedSeconds, t.comment] }

test("an epic that goes leaves its task's unsent seconds and comment", () => {
  let d = J.sync(withDraft(), [], [], me, NOW + 40000)
  assert.deepEqual(draft(d), ["", 40, "called the client"])
  assert.equal(d.pendingWorklogs.length, 0)
  // Back in an epic, they go out with the next session.
  d = M.setGroup(J.sync(d, [epic(1, "Website")], [], me, NOW + 50000), "m1", "jira-1", NOW + 50000)
  d = M.pauseTask(M.toggleTimer(d, "m1", NOW + 60000), "m1", NOW + 80000)
  assert.deepEqual(plain(d.pendingWorklogs).map(w => [w.issueKey, w.seconds, w.comment]), [["PRJ-1", 60, "called the client"]])
})

test("an epic that goes with the queue full leaves the time on its task", () => {
  let d = withDraft()
  for (let i = 0; i < M.MAX_WORKLOGS; i++) d.pendingWorklogs.push({ id: "w" + i, issueKey: "PRJ-9", started: "2026-12-19T09:00:00.000Z", seconds: 60, attempts: 0, sendingSince: null, problem: "", site: me.site, accountId: me.accountId, comment: "" })
  d = J.sync(d, [], [], me, NOW + 600000)
  assert.deepEqual(draft(d), ["", 600, "called the client"])
})

const logged = d => plain(d.pendingWorklogs).map(w => [w.site, w.issueKey, w.seconds, w.comment])
const session = (d, from, seconds) => M.pauseTask(M.toggleTimer(d, "m1", from), "m1", from + seconds * 1000)

test("unsent seconds and comments wait for their own site and account", () => {
  const other = { ...me, site: "other.atlassian.net" }
  const theirs = d => J.sync(d, [epic(1, "Theirs")], [], other, NOW + 40000)
  // The last one is moved out of the epic before the switch.
  for (const go of [theirs, d => theirs(J.forget(d, NOW + 40000)), d => theirs(M.setGroup(M.pauseTask(d, "m1", NOW + 40000), "m1", "", NOW + 40000))]) {
    // The same key on the other site is another issue.
    let d = M.setGroup(go(withDraft()), "m1", "jira-1", NOW + 50000)
    assert.deepEqual(draft(d), ["jira-1", 0, ""])
    d = session(d, NOW + 60000, 90)
    assert.deepEqual(logged(d), [[other.site, "PRJ-1", 60, ""]])
    assert.ok(M.same(M.parse(M.serialize(d)), d))
    d = M.setGroup(J.sync(d, [epic(1, "Website")], [], me, NOW + 200000), "m1", "jira-1", NOW + 200000)
    assert.deepEqual(draft(d), ["jira-1", 40, "called the client"])
    d = M.setGroup(J.sync(d, [epic(1, "Theirs")], [], other, NOW + 200000), "m1", "jira-1", NOW + 200000)
    assert.deepEqual(draft(d), ["jira-1", 30, ""])
  }
})

test("unsent seconds and comments wait for their own issue", () => {
  const both = [epic(1, "Website"), epic(2, "Shop")]
  const ways = [
    // Its epic went, and it was put in another.
    d => J.sync(J.sync(d, [epic(2, "Shop")], [], me, NOW + 40000), both, [], me, NOW + 41000),
    // Moved by hand, paused or with the timer running.
    d => J.sync(M.pauseTask(d, "m1", NOW + 40000), both, [], me, NOW + 41000),
    d => M.pauseTask(M.setGroup(J.sync(d, both, [], me, NOW + 1000), "m1", "", NOW + 40000), "m1", NOW + 41000)
  ]
  for (const go of ways) {
    let d = M.setGroup(go(withDraft()), "m1", "jira-2", NOW + 50000)
    assert.deepEqual(draft(d), ["jira-2", 0, ""])
    assert.ok(M.same(M.parse(M.serialize(d)), d))
    d = session(d, NOW + 60000, 60)
    assert.deepEqual(logged(d), [[me.site, "PRJ-2", 60, ""]])
    d = session(M.setGroup(d, "m1", "jira-1", NOW + 200000), NOW + 200000, 20)
    assert.deepEqual(logged(d)[1], [me.site, "PRJ-1", 60, "called the client"])
  }
})

test("moving a task with its timer running splits the session between the epics", () => {
  let d = M.setGroup(J.sync(withDraft(), [epic(1, "Website"), epic(2, "Shop")], [], me, NOW + 1000), "m1", "jira-2", NOW + 120000)
  assert.equal(M.find(d.tasks, "m1").timer.isRunning, true)
  d = M.pauseTask(d, "m1", NOW + 300000)
  assert.deepEqual(logged(d), [[me.site, "PRJ-1", 120, "called the client"], [me.site, "PRJ-2", 180, ""]])
  assert.equal(M.find(d.tasks, "m1").timeSpentSeconds, 300)
})

test("a draft from before its issue was noted is never sent elsewhere", () => {
  let d = plain(J.sync(M.empty(), [epic(1, "Website")], [task(11, "Header", "new", epic(1, "Website"))], me, NOW))
  d = plain(M.addTask(d, "mine", "jira-1", "m1", NOW))
  for (const t of d.tasks) Object.assign(t, { unloggedSeconds: 30, comment: "old" })
  d = session(M.parse(JSON.stringify(d)), NOW, 60)
  assert.deepEqual(logged(d), [[me.site, "PRJ-1", 60, ""]])
  // A Jira task's draft can only be its own.
  d = M.pauseTask(M.toggleTimer(d, "jira-11", NOW + 100000), "jira-11", NOW + 130000)
  assert.deepEqual(logged(d)[1], [me.site, "PRJ-11", 60, "old"])
})

test("disconnecting clears Jira but not the user's own tasks or unsent time", () => {
  const e1 = epic(1, "Website")
  let d = M.addGroup(M.empty(), "Home", "g1")
  d = J.sync(d, [e1], [task(11, "Header", "new", e1)], me, NOW)
  d = M.addTask(d, "mine", "jira-1", "m1", NOW)
  d = M.toggleTimer(d, "m1", NOW)
  d = J.forget(d, NOW + 60000)
  assert.deepEqual(plain(d.groups).map(g => g.id), ["g1"])
  assert.deepEqual(plain(d.tasks).map(t => [t.id, t.groupId]), [["m1", ""]])
  assert.equal(d.jiraAccount, null)
  assert.equal(J.nextToSend(d, NOW, me).issueKey, "PRJ-1")
})

test("a file from 1.3.0, which has no site, is adopted by the same account", () => {
  const e1 = epic(1, "Website")
  let d = plain(J.sync(M.empty(), [e1], [], me, NOW))
  delete d.jiraAccount.site
  d = M.addTask(M.parse(JSON.stringify(d)), "mine", "jira-1", "m1", NOW)
  d = J.sync(d, [e1], [], me, NOW)
  assert.equal(M.find(d.tasks, "m1").groupId, "jira-1")
  assert.equal(d.jiraAccount.site, me.site)
})

test("manual groups untouched", () => {
  let d = M.addGroup(M.empty(), "Home", "g1")
  d = M.addTask(d, "groceries", "g1", "t1", NOW)
  d = J.sync(d, [epic(1, "Website")], [], me, NOW)
  d = J.sync(d, [], [], me, NOW)
  assert.deepEqual(plain(d.groups).map(g => g.id), ["g1"])
  assert.deepEqual(plain(d.tasks).map(t => t.id), ["t1"])
})

test("status always follows Jira, and isn't changed here", () => {
  const e1 = epic(1, "Website")
  let d = J.sync(M.empty(), [e1], [task(11, "Header", "indeterminate", e1, "In revisione")], me, NOW)
  assert.equal(M.setStatus(d, "jira-11", "done", NOW), d)
  assert.deepEqual([d.tasks[0].status, d.tasks[0].jira.step], ["in_progress", "In revisione"])
  d = J.sync(d, [e1], [task(11, "Header", "done", e1)], me, NOW)
  assert.deepEqual([d.tasks[0].status, d.tasks[0].jira.step], ["done", "Completata"])
  assert.equal(d.tasks[0].completedAt, new Date(NOW).toISOString())
  d = J.sync(d, [e1], [task(11, "Header renamed", "new", e1)], me, NOW)
  assert.deepEqual([d.tasks[0].status, d.tasks[0].completedAt, d.tasks[0].title], ["todo", null, "Header renamed"])
})

test("a timer leaves a Jira task's status alone, and stops when Jira closes it", () => {
  const e1 = epic(1, "Website")
  let d = J.sync(M.empty(), [e1], [task(11, "Header", "new", e1)], me, NOW)
  d = M.toggleTimer(d, "jira-11", NOW)
  assert.deepEqual([d.tasks[0].status, d.tasks[0].timer.isRunning], ["todo", true])
  d = J.sync(d, [e1], [task(11, "Header", "new", e1)], me, NOW + 30000)
  assert.equal(d.tasks[0].timer.isRunning, true)
  d = J.sync(d, [e1], [task(11, "Header", "done", e1)], me, NOW + 60000)
  assert.equal(d.tasks[0].timer.isRunning, false)
  assert.equal(d.pendingWorklogs.length, 1)
})

// ---- Jira's own statuses

const PROJECT = [
  { id: "10001", subtask: false, statuses: [status("new"), status("done"), status("indeterminate"), status("indeterminate", "In revisione"), { name: "?" }] },
  { id: "10002", subtask: false, statuses: [status("new", "Aperto")] }
]

test("an epic's tabs are its tasks' Jira statuses", () => {
  const e1 = epic(1, "Website")
  const steps = { PRJ: J.projectSteps(PROJECT) }
  let d = J.sync(M.empty(), [e1], [task(11, "A", "indeterminate", e1, "In revisione"), task(12, "B", "new", e1)], me, NOW, { steps })
  const tabs = M.tabs(d, "jira-1")
  assert.deepEqual(plain(tabs).map(t => [t.name, t.status]), [["Da fare", "todo"], ["In corso", "in_progress"], ["In revisione", "in_progress"], ["Completata", "done"]])
  d = M.addTask(d, "by hand", "jira-1", "m1", NOW)
  const at = i => plain(M.tasksIn(d, "jira-1", tabs[i].id, tabs)).map(t => t.id)
  assert.deepEqual([at(0).sort(), at(1), at(2), at(3)], [["jira-12", "m1"], [], ["jira-11"], []])
  // Kept while Jira can't be asked for them, and read back the same.
  d = J.sync(d, [e1], [task(11, "A", "indeterminate", e1, "In revisione")], me, NOW)
  assert.equal(M.tabs(d, "jira-1").length, 4)
  assert.ok(M.same(M.parse(M.serialize(d)), d))
})

test("tabs: a status Jira didn't list still shows; other views keep the three", () => {
  const e1 = epic(1, "Website")
  const d = J.sync(M.empty(), [e1], [task(11, "A", "indeterminate", e1, "Bloccata")], me, NOW)
  assert.deepEqual(plain(M.tabs(d, "jira-1")).map(t => [t.id, t.name]), [["todo", ""], ["in_progress:bloccata", "Bloccata"], ["done", ""]])
  assert.deepEqual(plain(M.tabs(d, "all")).map(t => t.id), ["todo", "in_progress", "done"])
  assert.equal(M.tabFor(M.tabs(d, "jira-1"), "in_progress").id, "in_progress:bloccata")
  assert.equal(M.tabFor(M.tabs(d, "all"), "in_progress:bloccata").id, "in_progress")
})

const transition = (id, name, cat, extra = {}) => ({ id, name: "→ " + name, to: status(cat, name), ...extra })

test("transitions: what Jira offers, without where the task already is", () => {
  const jiraTask = { status: "in_progress", jira: { step: "In corso" } }
  const list = J.options([transition("11", "In corso", "indeterminate"), transition("21", "Completata", "done"),
    transition("31", "Annullata", "done", { isAvailable: false }), { id: "x", to: status("new") }, null], jiraTask)
  assert.deepEqual(plain(list), [{ id: "21", name: "Completata", status: "done", via: "→ Completata" }])
})

test("choosing: only an unambiguous status is taken without asking", () => {
  const list = J.options([transition("21", "Completata", "done"), transition("31", "Annullata", "done"), transition("41", "Da fare", "new")], { status: "in_progress", jira: { step: "In corso" } })
  assert.equal(J.choose(list, { status: "todo" }).id, "41")
  assert.equal(J.choose(list, { status: "done" }), null)
  assert.equal(J.choose(list, { status: "in_progress" }), null)
})

test("moved: the status Jira confirmed, stopping the timer when done", () => {
  const e1 = epic(1, "Website")
  let d = J.sync(M.empty(), [e1], [task(11, "A", "new", e1)], me, NOW)
  d = M.toggleTimer(d, "jira-11", NOW)
  d = J.moved(d, "jira-11", { name: "In revisione", status: "in_progress" }, NOW)
  assert.deepEqual([d.tasks[0].status, d.tasks[0].jira.step, d.tasks[0].timer.isRunning], ["in_progress", "In revisione", true])
  d = J.moved(d, "jira-11", { name: "Completata", status: "done" }, NOW + 60000)
  assert.deepEqual([d.tasks[0].status, d.tasks[0].timer.isRunning, d.pendingWorklogs.length], ["done", false, 1])
})

test("a search that hasn't caught up doesn't undo a change just made", () => {
  const e1 = epic(1, "Website")
  const recent = { 11: { name: "Completata", status: "done", until: NOW + 30000 } }
  const found = () => [task(11, "A", "new", e1)]
  assert.equal(J.sync(M.empty(), [e1], J.withRecent(found(), recent, NOW), me, NOW).tasks[0].status, "done")
  assert.equal(J.sync(M.empty(), [e1], J.withRecent(found(), recent, NOW + 30000), me, NOW).tasks[0].status, "todo")
})

test("the address of an issue, only on a real Jira site", () => {
  const d = J.sync(M.empty(), [], [], me, NOW)
  assert.equal(M.issueUrl(d, "PRJ-1"), "https://acme.atlassian.net/browse/PRJ-1")
  assert.equal(M.issueUrl(d, "PRJ-1/../x"), "")
  assert.equal(M.issueUrl(M.empty(), "PRJ-1"), "")
  assert.equal(M.parse('{"jiraAccount":{"accountId":"a","site":"evil.com"}}').jiraAccount.site, "")
})

test("summary over 40 chars is cut; same name as a manual group is allowed", () => {
  let d = M.addGroup(M.empty(), "Website", "g1")
  d = J.sync(d, [epic(1, "Website"), epic(2, "x".repeat(80))], [], me, NOW)
  assert.equal(d.groups.length, 3)
  assert.equal(byKey(d.groups, "PRJ-2").name.length, M.MAX_NAME)
  assert.equal(M.addGroup(d, "website", "g9").groups.length, 3)
})

test("groups past the limit: most recently updated epics kept", () => {
  let d = M.empty()
  for (let i = 0; i < M.MAX_GROUPS - 1; i++) d = M.addGroup(d, "manual " + i, "m" + i)
  d = J.sync(d, [epic(1, "old", "new", "2026-01-01T00:00:00.000+0000"), epic(2, "new", "new", "2026-12-01T00:00:00.000+0000")], [], me, NOW)
  assert.equal(d.groups.length, M.MAX_GROUPS)
  assert.ok(byKey(d.groups, "PRJ-2"))
  assert.equal(d.jiraHidden, 1)
})

test("task vanishing with a running timer queues its session", () => {
  const e1 = epic(1, "Website")
  let d = J.sync(M.empty(), [e1], [task(11, "Header", "new", e1)], me, NOW)
  d = M.toggleTimer(d, byKey(d.tasks, "PRJ-11").id, NOW)
  d = J.sync(d, [e1], [], me, NOW + 5 * 60000)
  assert.equal(d.tasks.length, 0)
  assert.deepEqual(plain(d.pendingWorklogs).map(w => [w.issueKey, w.seconds, w.started]), [["PRJ-11", 300, new Date(NOW).toISOString()]])
})

// ---- worklogs

test("target: jira task, manual task in epic group, manual group", () => {
  const e1 = epic(1, "Website")
  let d = J.sync(M.addGroup(M.empty(), "Home", "g1"), [e1], [task(11, "Header", "new", e1)], me, NOW)
  d = M.addTask(d, "manual in epic", byKey(d.groups, "PRJ-1").id, "m1", NOW)
  d = M.addTask(d, "manual in home", "g1", "m2", NOW)
  d = M.addTask(d, "no group", "", "m3", NOW)
  assert.equal(J.target(d, byKey(d.tasks, "PRJ-11")), "PRJ-11")
  assert.equal(J.target(d, M.find(d.tasks, "m1")), "PRJ-1")
  assert.equal(J.target(d, M.find(d.tasks, "m2")), "")
  assert.equal(J.target(d, M.find(d.tasks, "m3")), "")
})

test("sessions on manual groups queue nothing", () => {
  let d = M.addTask(M.empty(), "x", "", "t1", NOW)
  d = M.toggleTimer(d, "t1", NOW)
  d = M.toggleTimer(d, "t1", NOW + 600000)
  assert.equal(d.pendingWorklogs.length, 0)
  assert.equal(M.find(d.tasks, "t1").timeSpentSeconds, 600)
})

test("under a minute carries over", () => {
  const e1 = epic(1, "Website")
  let d = J.sync(M.empty(), [e1], [task(11, "Header", "new", e1)], me, NOW)
  const id = byKey(d.tasks, "PRJ-11").id
  d = M.toggleTimer(d, id, NOW)
  d = M.toggleTimer(d, id, NOW + 50000)
  assert.equal(d.pendingWorklogs.length, 0)
  assert.equal(M.find(d.tasks, id).unloggedSeconds, 50)
  d = M.toggleTimer(d, id, NOW + 100000)
  d = M.pauseTask(d, id, NOW + 130000)
  assert.deepEqual(plain(d.pendingWorklogs).map(w => w.seconds), [60])
  assert.equal(M.find(d.tasks, id).unloggedSeconds, 20)
  assert.equal(M.find(d.tasks, id).timeSpentSeconds, 80)
})

test("switching the timer to another task queues the first session", () => {
  const e1 = epic(1, "Website")
  let d = J.sync(M.empty(), [e1], [task(11, "A", "new", e1), task(12, "B", "new", e1)], me, NOW)
  d = M.toggleTimer(d, byKey(d.tasks, "PRJ-11").id, NOW)
  d = M.toggleTimer(d, byKey(d.tasks, "PRJ-12").id, NOW + 120000)
  assert.deepEqual(plain(d.pendingWorklogs).map(w => [w.issueKey, w.seconds]), [["PRJ-11", 120]])
})

test("queue: claim, sent, rejected, released, discard, uncertain after 2 min", () => {
  const e1 = epic(1, "Website")
  let d = J.sync(M.empty(), [e1], [task(11, "A", "new", e1), task(12, "B", "new", e1)], me, NOW)
  for (const key of ["PRJ-11", "PRJ-12"]) {
    const id = byKey(d.tasks, key).id
    d = M.toggleTimer(d, id, NOW)
    d = M.toggleTimer(d, id, NOW + 60000)
  }
  const [a, b] = plain(d.pendingWorklogs)
  const next = at => J.nextToSend(d, at, me)
  assert.equal(J.nextToSend(d, NOW, { ...me, site: "other.atlassian.net" }), null)
  assert.equal(J.nextToSend(d, NOW, { ...me, accountId: "acc-2" }), null)
  assert.equal(next(NOW).id, a.id)
  assert.equal(J.uncertain(next(NOW), NOW), false)
  d = J.claim(d, a.id, NOW)
  assert.equal(next(NOW + 1000).id, b.id)
  assert.equal(next(NOW + 121000).id, a.id)
  assert.equal(J.uncertain(next(NOW + 121000), NOW + 121000), true)
  d = J.released(d, a.id)
  assert.equal(J.uncertain(M.find(d.pendingWorklogs, a.id), NOW), true)
  d = J.sent(d, a.id)
  d = J.rejected(d, b.id)
  assert.equal(next(NOW), null)
  assert.equal(M.find(d.pendingWorklogs, b.id).problem, "rejected")
  d = J.discard(d, b.id)
  assert.equal(d.pendingWorklogs.length, 0)
})

test("alreadyLogged matches same author, start ±60 s, same seconds", () => {
  const entry = { issueKey: "PRJ-1", started: "2026-12-19T10:00:00.000Z", seconds: 300 }
  const w = (acc, started, s) => ({ author: { accountId: acc }, started, timeSpentSeconds: s })
  assert.equal(J.alreadyLogged(entry, [w("acc-1", "2026-12-19T11:00:30.000+0100", 300)], "acc-1"), true)
  assert.equal(J.alreadyLogged(entry, [w("acc-2", "2026-12-19T10:00:00.000+0000", 300)], "acc-1"), false)
  assert.equal(J.alreadyLogged(entry, [w("acc-1", "2026-12-19T10:02:00.000+0000", 300)], "acc-1"), false)
  assert.equal(J.alreadyLogged(entry, [w("acc-1", "2026-12-19T10:00:00.000+0000", 240)], "acc-1"), false)
  assert.equal(J.alreadyLogged(entry, null, "acc-1"), false)
})

test("startedFormat is what Jira takes", () => {
  assert.equal(J.startedFormat("2026-12-19T09:30:00.000Z"), "2026-12-19T09:30:00.000+0000")
})

test("queue capped at 500; the time is kept, not lost", () => {
  const e1 = epic(1, "Website")
  let d = J.sync(M.empty(), [e1], [task(11, "A", "new", e1)], me, NOW)
  const id = byKey(d.tasks, "PRJ-11").id
  d = plain(d)
  for (let i = 0; i < M.MAX_WORKLOGS; i++) d.pendingWorklogs.push({ id: "w" + i, issueKey: "PRJ-11", started: "2026-12-19T09:00:00.000Z", seconds: 60, attempts: 0, sendingSince: null, problem: "" })
  d = M.toggleTimer(d, id, NOW)
  d = M.toggleTimer(d, id, NOW + 120000)
  assert.equal(d.pendingWorklogs.length, M.MAX_WORKLOGS)
  assert.equal(d.jiraQueueFull, true)
  assert.equal(M.find(d.tasks, id).unloggedSeconds, 120)
})

test("parse keeps valid jira fields and drops broken ones", () => {
  const d = M.parse(JSON.stringify({
    groups: [{ id: "jira-1", name: "W", jira: { key: "PRJ-1", id: "1", mine: true } }, { id: "g2", name: "X", jira: { key: "bad key", id: "1" } }],
    tasks: [
      { id: "a", title: "a", groupId: "jira-1", jira: { key: "PRJ-11", id: "11", seen: "new", step: " In  corso ", type: "10001" }, unloggedSeconds: 30 },
      { id: "b", title: "b", jira: { key: "PRJ-12", id: "x12", seen: "new" }, unloggedSeconds: -4 }
    ],
    pendingWorklogs: [
      { id: "w1", issueKey: "PRJ-11", started: "2026-12-19T09:00:00.000Z", seconds: 120, attempts: 1, sendingSince: null, problem: "" },
      { id: "w2", issueKey: "PRJ-11", started: "2026-12-19T09:00:00.000Z", seconds: -60 },
      { id: "w3", issueKey: "nope", started: "2026-12-19T09:00:00.000Z", seconds: 60 }
    ],
    jiraAccount: { accountId: "acc-1", displayName: "Luca", extra: 1 }
  }))
  assert.deepEqual(plain(d.groups[0].jira), { key: "PRJ-1", id: "1", mine: true, steps: [] })
  assert.equal(d.groups[1].jira, undefined)
  assert.deepEqual(plain(d.tasks[0].jira), { key: "PRJ-11", id: "11", step: "In corso" })
  assert.equal(d.tasks[0].unloggedSeconds, 30)
  assert.equal(d.tasks[1].jira, undefined)
  assert.equal(d.tasks[1].unloggedSeconds, 0)
  assert.deepEqual(plain(d.pendingWorklogs).map(w => w.id), ["w1"])
  assert.deepEqual(plain(d.jiraAccount), { accountId: "acc-1", displayName: "Luca", site: "" })
  // Written by 1.3.0: nobody knows whose it was, so it is never sent.
  assert.equal(J.nextToSend(d, NOW, me), null)
  assert.equal(d.pendingWorklogs[0].site, "")
})

test("a comment goes with the session's worklog, once", () => {
  const e1 = epic(1, "Website")
  let d = J.sync(M.empty(), [e1], [task(11, "A", "new", e1)], me, NOW)
  d = M.setComment(d, "jira-11", "  Fixed the menu\n on mobile ")
  assert.equal(d.tasks[0].comment, "Fixed the menu on mobile")
  d = M.toggleTimer(d, "jira-11", NOW)
  d = M.toggleTimer(d, "jira-11", NOW + 30000)
  assert.equal(d.tasks[0].comment, "Fixed the menu on mobile") // too short to log yet
  d = M.toggleTimer(d, "jira-11", NOW + 60000)
  d = M.toggleTimer(d, "jira-11", NOW + 120000)
  assert.equal(d.pendingWorklogs[0].comment, "Fixed the menu on mobile")
  assert.equal(d.tasks[0].comment, "")
  const body = plain(J.worklogBody(d.pendingWorklogs[0]))
  assert.deepEqual(body.comment, { type: "doc", version: 1, content: [{ type: "paragraph", content: [{ type: "text", text: "Fixed the menu on mobile" }] }] })
  assert.equal(body.timeSpentSeconds, 60)
  assert.equal("comment" in plain(J.worklogBody({ ...d.pendingWorklogs[0], comment: "" })), false)
})

test("jira items: removeTask, editTask, setGroup, renameGroup, removeGroup refuse", () => {
  const e1 = epic(1, "Website")
  let d = J.sync(M.addGroup(M.empty(), "Home", "g1"), [e1], [task(11, "Header", "new", e1)], me, NOW)
  const tid = byKey(d.tasks, "PRJ-11").id
  const gid = byKey(d.groups, "PRJ-1").id
  assert.equal(M.removeTask(d, tid), d)
  assert.equal(M.editTask(d, tid, "renamed"), d)
  assert.equal(M.setGroup(d, tid, "g1"), d)
  assert.equal(M.renameGroup(d, gid, "renamed"), d)
  assert.equal(M.removeGroup(d, gid), d)
  d = M.addTask(d, "mine", "g1", "m1", NOW)
  assert.equal(M.find(M.setGroup(d, "m1", gid).tasks, "m1").groupId, gid)
})

test("merge keeps both sides' queued worklogs", () => {
  const e1 = epic(1, "Website")
  const base = J.sync(M.empty(), [e1], [task(11, "A", "new", e1), task(12, "B", "new", e1)], me, NOW)
  const run = (d, key) => { const id = byKey(d.tasks, key).id; return M.toggleTimer(M.toggleTimer(d, id, NOW), id, NOW + 60000) }
  const merged = M.merge(base, run(base, "PRJ-11"), run(base, "PRJ-12"))
  assert.deepEqual(plain(merged.pendingWorklogs).map(w => w.issueKey).sort(), ["PRJ-11", "PRJ-12"])
})

// ---- unsent time and comments of Jira tasks that leave the widget

const other = { accountId: "acc-1", displayName: "Luca", site: "other.atlassian.net" }
const kept = d => plain(d.jiraDrafts).map(k => [k.site, k.issueKey, k.seconds, k.comment])
// A Jira task with 40 seconds and a comment that are too little to send yet.
function shortSession() {
  const e1 = epic(1, "Website")
  let d = M.toggleTimer(J.sync(M.empty(), [e1], [task(11, "Header", "new", e1)], me, NOW), "jira-11", NOW)
  return M.setComment(d, "jira-11", "called the client")
}

test("a Jira task that goes leaves its unsent seconds and comment, and gets them back", () => {
  const e1 = epic(1, "Website"), found = [task(11, "Header", "new", e1)]
  const ways = {
    "no longer in the search": d => J.sync(d, [e1], [], me, NOW + 40000),
    "its epic goes too": d => J.sync(d, [], [], me, NOW + 40000),
    "disconnected": d => J.forget(d, NOW + 40000),
    "another site": d => J.sync(d, [], [], other, NOW + 40000)
  }
  for (const [name, go] of Object.entries(ways)) {
    let d = go(shortSession())
    assert.equal(d.tasks.length, 0, name)
    assert.deepEqual(kept(d), [[me.site, "PRJ-11", 40, "called the client"]], name)
    assert.ok(M.same(M.parse(M.serialize(d)), d), name)
    // The same key on another site or account is another issue.
    const wrong = J.sync(d, [e1], found, other, NOW + 50000)
    assert.deepEqual([wrong.tasks[0].comment, kept(wrong).length], ["", 1], name)
    d = J.sync(d, [e1], found, me, NOW + 50000)
    assert.deepEqual([d.tasks[0].unloggedSeconds, d.tasks[0].comment, kept(d)], [40, "called the client", []], name)
    d = M.pauseTask(M.toggleTimer(d, "jira-11", NOW + 60000), "jira-11", NOW + 80000)
    assert.deepEqual(logged(d), [[me.site, "PRJ-11", 60, "called the client"]], name)
  }
})

test("an incomplete answer, or a task that stays, keeps nothing aside", () => {
  const e1 = epic(1, "Website")
  assert.deepEqual(kept(J.sync(shortSession(), [e1], [], me, NOW + 40000, { complete: false })), [])
  assert.deepEqual(kept(J.sync(shortSession(), [e1], [task(11, "Header", "new", e1)], me, NOW + 40000)), [])
})

test("whole minutes a full queue left on a Jira task go out once there's room", () => {
  let d = plain(shortSession())
  for (let i = 0; i < M.MAX_WORKLOGS; i++) d.pendingWorklogs.push({ id: "w" + i, issueKey: "PRJ-9", started: "2026-12-19T09:00:00.000Z", seconds: 60, attempts: 0, sendingSince: null, problem: "", site: me.site, accountId: me.accountId, comment: "" })
  d = J.sync(d, [], [], me, NOW + 150000)
  assert.deepEqual(kept(d), [[me.site, "PRJ-11", 150, "called the client"]])
  d = plain(d)
  d.pendingWorklogs = []
  // Not on another account.
  assert.equal(J.sync(d, [], [], other, NOW + 200000).pendingWorklogs.length, 0)
  d = J.sync(d, [], [], me, NOW + 200000)
  assert.deepEqual(plain(d.pendingWorklogs).map(w => [w.site, w.accountId, w.issueKey, w.seconds, w.comment, w.started]),
    [[me.site, me.accountId, "PRJ-11", 120, "called the client", "2026-12-19T10:00:00.000Z"]])
  assert.deepEqual(kept(d), [[me.site, "PRJ-11", 30, ""]])
  assert.ok(M.same(M.parse(M.serialize(d)), d))
})

test("kept drafts: one an issue, discarded only by hand, and seconds alone go first when there are too many", () => {
  let d = M.empty()
  for (let i = 0; i < 3; i++) d = J.sync(shortSessionOn(d), [], [], me, NOW + 10000)
  assert.deepEqual(kept(d), [[me.site, "PRJ-11", 30, "called the client"]])
  assert.deepEqual(kept(J.dropDraft(d, d.jiraDrafts[0].id)), [])
  d = plain(d)
  const base = d.jiraDrafts[0]
  for (let i = 0; i < M.MAX_DRAFTS; i++) d.jiraDrafts.push({ ...base, id: "k" + i, issueKey: "OLD-" + i, seconds: 5, comment: i === 0 ? "keep me" : "" })
  d.jiraDrafts.pop()
  d = J.sync({ ...plain(shortSession()), jiraDrafts: d.jiraDrafts.map(k => ({ ...k, issueKey: k.issueKey === "PRJ-11" ? "PRJ-12" : k.issueKey })) }, [], [], me, NOW + 40000)
  assert.equal(d.jiraDrafts.length, M.MAX_DRAFTS)
  assert.deepEqual(plain(d.jiraDrafts).map(k => k.issueKey).filter(k => /PRJ|OLD-[012]$/.test(k)), ["PRJ-12", "OLD-0", "OLD-2", "PRJ-11"])
  assert.equal(M.fits({ ...plain(d), jiraDrafts: plain(d.jiraDrafts).concat(d.jiraDrafts) }), false)
})
// Another session on the task, unknown to what's kept.
function shortSessionOn(d) {
  return { ...plain(shortSession()), jiraDrafts: plain(d.jiraDrafts) }
}

test("a draft follows its issue to another key", () => {
  const e1 = epic(1, "Website"), renamed = { ...task(11, "Header", "new", e1), key: "NEW-3" }
  let d = J.sync(M.pauseTask(shortSession(), "jira-11", NOW + 40000), [e1], [renamed], me, NOW + 50000)
  d = M.pauseTask(M.toggleTimer(d, "jira-11", NOW + 60000), "jira-11", NOW + 80000)
  assert.deepEqual(logged(d), [[me.site, "NEW-3", 60, "called the client"]])
})

test("broken kept drafts are dropped, and two bars' are merged", () => {
  const good = { id: "k1", site: me.site, accountId: me.accountId, issueKey: "PRJ-1", seconds: 5, comment: "a", at: "2026-12-19T10:00:00.000Z" }
  const d = M.parse(JSON.stringify({ ...plain(M.empty()), jiraDrafts: [good, null, { ...good, id: "k2", issueKey: "no" }, { ...good, id: "k3", seconds: 0, comment: "" }, { ...good, id: "k4", at: "never" }] }))
  assert.deepEqual(plain(d.jiraDrafts), [good, { ...good, id: "k4", at: null }])
  assert.equal(M.parse(JSON.stringify({ jiraDrafts: {} })), null)
  const base = { ...plain(M.empty()), jiraDrafts: [good] }
  assert.deepEqual(plain(M.merge(base, M.empty(), { ...base, jiraDrafts: [good, { ...good, id: "k5" }] }).jiraDrafts).map(k => k.id), ["k5"])
})

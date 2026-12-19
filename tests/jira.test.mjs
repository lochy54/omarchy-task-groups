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
const J = load("Jira.js", { Model: M })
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
const status = cat => ({ statusCategory: { key: cat } })
function epic(n, summary, cat = "indeterminate", updated = "2026-12-18T10:00:00.000+0000") {
  return { id: String(n), key: "PRJ-" + n, fields: { summary, status: status(cat), issuetype: { hierarchyLevel: 1 }, updated } }
}
function task(n, summary, cat, parent) {
  return {
    id: String(n), key: "PRJ-" + n,
    fields: {
      summary, status: status(cat), issuetype: { hierarchyLevel: 0 }, updated: "2026-12-18T10:00:00.000+0000",
      parent: parent && { id: parent.id, key: parent.key, fields: { summary: parent.fields.summary, status: parent.fields.status, issuetype: { hierarchyLevel: 1 } } }
    }
  }
}
const me = { accountId: "acc-1", displayName: "Luca" }
const byKey = (list, key) => list.find(x => x.jira && x.jira.key === key)

test("epics become groups, and only mine", () => {
  const e1 = epic(1, "Website")
  const d = J.sync(M.empty(), [e1], [task(11, "Header", "new", e1)], me, NOW)
  assert.equal(d.groups.length, 1)
  assert.deepEqual(plain(d.groups[0].jira), { key: "PRJ-1", id: "1", mine: true })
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

test("tasks without an epic, or under a closed epic, are left out", () => {
  const closed = epic(3, "Closed", "done")
  const notEpic = { id: "4", key: "PRJ-4", fields: { summary: "story", status: status("new"), issuetype: { hierarchyLevel: 0 } } }
  const t = task(41, "under a story", "new", notEpic)
  t.fields.parent.fields.issuetype.hierarchyLevel = 0
  const d = J.sync(M.empty(), [], [task(31, "x", "new", closed), t, task(51, "orphan", "new", null)], me, NOW)
  assert.equal(d.groups.length, 0)
  assert.equal(d.tasks.length, 0)
})

test("closed epic: group, its tasks and manual tasks go", () => {
  const e1 = epic(1, "Website")
  let d = J.sync(M.empty(), [e1], [task(11, "Header", "new", e1)], me, NOW)
  const gid = d.groups[0].id
  d = M.addTask(d, "my own note-task", gid, "m1", NOW)
  d = J.sync(d, [], [], me, NOW)
  assert.equal(d.groups.length, 0)
  assert.equal(d.tasks.length, 0)
})

test("manual groups untouched", () => {
  let d = M.addGroup(M.empty(), "Home", "g1")
  d = M.addTask(d, "groceries", "g1", "t1", NOW)
  d = J.sync(d, [epic(1, "Website")], [], me, NOW)
  d = J.sync(d, [], [], me, NOW)
  assert.deepEqual(plain(d.groups).map(g => g.id), ["g1"])
  assert.deepEqual(plain(d.tasks).map(t => t.id), ["t1"])
})

test("status follows Jira only when Jira changes", () => {
  const e1 = epic(1, "Website")
  let d = J.sync(M.empty(), [e1], [task(11, "Header", "indeterminate", e1)], me, NOW)
  const id = byKey(d.tasks, "PRJ-11").id
  d = M.setStatus(d, id, "done", NOW)
  d = J.sync(d, [e1], [task(11, "Header", "indeterminate", e1)], me, NOW)
  assert.equal(byKey(d.tasks, "PRJ-11").status, "done")
  d = J.sync(d, [e1], [task(11, "Header", "done", e1)], me, NOW)
  assert.equal(byKey(d.tasks, "PRJ-11").status, "done")
  d = J.sync(d, [e1], [task(11, "Header renamed", "new", e1)], me, NOW)
  assert.equal(byKey(d.tasks, "PRJ-11").status, "todo")
  assert.equal(byKey(d.tasks, "PRJ-11").title, "Header renamed")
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
  d = M.setStatus(d, id, "done", NOW + 130000)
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
  assert.equal(J.nextToSend(d, NOW).id, a.id)
  assert.equal(J.uncertain(J.nextToSend(d, NOW), NOW), false)
  d = J.claim(d, a.id, NOW)
  assert.equal(J.nextToSend(d, NOW + 1000).id, b.id)
  assert.equal(J.nextToSend(d, NOW + 121000).id, a.id)
  assert.equal(J.uncertain(J.nextToSend(d, NOW + 121000), NOW + 121000), true)
  d = J.released(d, a.id)
  assert.equal(J.uncertain(M.find(d.pendingWorklogs, a.id), NOW), true)
  d = J.sent(d, a.id)
  d = J.rejected(d, b.id)
  assert.equal(J.nextToSend(d, NOW), null)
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
      { id: "a", title: "a", groupId: "jira-1", jira: { key: "PRJ-11", id: "11", seen: "new" }, unloggedSeconds: 30 },
      { id: "b", title: "b", jira: { key: "PRJ-12", id: "x12", seen: "new" }, unloggedSeconds: -4 }
    ],
    pendingWorklogs: [
      { id: "w1", issueKey: "PRJ-11", started: "2026-12-19T09:00:00.000Z", seconds: 120, attempts: 1, sendingSince: null, problem: "" },
      { id: "w2", issueKey: "PRJ-11", started: "2026-12-19T09:00:00.000Z", seconds: -60 },
      { id: "w3", issueKey: "nope", started: "2026-12-19T09:00:00.000Z", seconds: 60 }
    ],
    jiraAccount: { accountId: "acc-1", displayName: "Luca", extra: 1 }
  }))
  assert.deepEqual(plain(d.groups[0].jira), { key: "PRJ-1", id: "1", mine: true })
  assert.equal(d.groups[1].jira, undefined)
  assert.equal(d.tasks[0].jira.key, "PRJ-11")
  assert.equal(d.tasks[0].unloggedSeconds, 30)
  assert.equal(d.tasks[1].jira, undefined)
  assert.equal(d.tasks[1].unloggedSeconds, 0)
  assert.deepEqual(plain(d.pendingWorklogs).map(w => w.id), ["w1"])
  assert.deepEqual(plain(d.jiraAccount), { accountId: "acc-1", displayName: "Luca" })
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

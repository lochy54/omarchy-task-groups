import test from "node:test"
import assert from "node:assert/strict"
import fs from "node:fs"
import vm from "node:vm"

function load(name, globals) {
  const c = vm.createContext(globals)
  vm.runInContext(fs.readFileSync(new URL(`../src/${name}`, import.meta.url), "utf8").split("\n").filter(l => !l.startsWith(".")).join("\n"), c)
  return c
}
const M = load("Model.js", {}), P = load("Phone.js", { Model: M })
const plain = x => JSON.parse(JSON.stringify(x))
const T = Date.parse("2026-12-30T09:00:00Z"), MIN = 60000
const account = { accountId: "acc-1", displayName: "Ada", site: "acme.atlassian.net" }
const types = { "PRJ/task": [{ id: "10001", name: "Task", look: "task" }, { id: "10004", name: "Bug", look: "bug" }] }

// An epic with a task that has a subtask, and a group and a task of the user's.
function sample() {
  const task = (id, title, groupId, more) => ({ id, title, status: "todo", groupId, timer: {}, ...more })
  return M.parse(JSON.stringify({ jiraAccount: account,
    groups: [{ id: "g1", name: "Website", jira: { id: "1", key: "PRJ-1" } }, { id: "g2", name: "Home" }],
    tasks: [task("j1", "Header", "g1", { jira: { id: "11", key: "PRJ-11" } }), task("j2", "Icons", "g1", { parentId: "j1", jira: { id: "12", key: "PRJ-12" } }), task("h1", "Boiler", "g2"), task("n1", "Loose", ""), task("d1", "Old", "g2", { status: "done" })] }))
}
let n = 0
const cmd = (what, at, more) => P.clean({ id: "command-" + ++n, do: what, at, ...more })
const run = (d, ...list) => list.reduce((r, c) => P.take(r.data, c, T + 60 * MIN, types), { data: d })

test("a session from the phone is logged from when it was pressed, with its comment", () => {
  const a = run(sample(), cmd("start", T, { task: "j1" }))
  assert.equal(a.how, "ok")
  assert.deepEqual(plain(a.move), { id: "j1", want: { status: "in_progress" } })
  const b = run(a.data, cmd("stop", T + 12 * MIN, { task: "j1", comment: " Fixed\nit " }))
  assert.deepEqual(plain(b.data.pendingWorklogs).map(w => [w.issueKey, w.started, w.seconds, w.comment]), [["PRJ-11", new Date(T).toISOString(), 720, "Fixed it"]])
})

test("a command counts once, also after the file is read back", () => {
  const s = cmd("start", T, { task: "h1" }), e = cmd("stop", T + 5 * MIN, { task: "h1" })
  const d = M.parse(M.serialize(run(sample(), s, e).data)), again = P.take(d, s, T + 9 * MIN, types)
  assert.equal(again.data, d)
  assert.equal(again.move, null)
  assert.equal(M.runningTask(again.data), null)
  assert.equal(M.find(d.tasks, "h1").timeSpentSeconds, 300)
})

test("two bars that save at once lose no command", () => {
  const base = sample(), a = run(base, cmd("start", T, { task: "h1" })).data, b = M.addNote(run(base, cmd("add", T, { title: "x" })).data, "note", "n", T)
  assert.equal(M.merge(base, a, b).phone.length, 2)
})

test("commands kept by a relay come newest first, and are carried out as pressed", () => {
  const d = sample(), s = cmd("start", T, { task: "h1" }), e = cmd("stop", T + MIN, { task: "h1", after: s.id })
  assert.equal(P.next(d, [{ c: e, since: T }], T + 100), -1)
  assert.equal(P.next(d, [{ c: e, since: T }, { c: s, since: T }], T + 100), 1)
  assert.equal(P.next(run(d, s).data, [{ c: e, since: T }], T + 100), 0)
  assert.equal(P.next(d, [{ c: e, since: T }], T + 10000), 0)   // it never came
})

test("one pressed on its own waits for nothing", () => {
  const c = cmd("start", T, { task: "h1" })
  assert.equal(c.after, "")
  assert.equal(P.next(sample(), [{ c, since: T }], T), 0)
  assert.equal(P.clean({ do: "start", at: T, task: "h1" }), null)
})

test("what comes too late leaves things as they are", () => {
  const d = M.toggleTimer(sample(), "h1", T + 10 * MIN)
  const late = run(d, cmd("start", T, { task: "n1" }))
  assert.equal(late.how, "late")
  assert.equal(M.runningTask(late.data).id, "h1")
  assert.equal(P.take(d, cmd("start", T - 9 * 86400000, { task: "n1" }), T, types).how, "late")
  assert.equal(run(d, cmd("stop", T, { task: "h1" })).data.tasks.find(t => t.id === "h1").timeSpentSeconds, 0)
  assert.equal(run(d, cmd("stop", T, { task: "n1" })).how, "idle")
})

test("a phone ahead of time doesn't start a timer in the future", () => {
  const r = P.take(sample(), cmd("start", T + 60 * MIN, { task: "h1" }), T, types)
  assert.equal(Date.parse(M.runningTask(r.data).timer.lastStartedAt), T)
})

test("completing: one's own here, Jira's in Jira, which may offer several statuses", () => {
  assert.equal(M.find(run(sample(), cmd("done", T, { task: "h1" })).data.tasks, "h1").status, "done")
  const j = run(sample(), cmd("done", T, { task: "j1" }))
  assert.equal(M.find(j.data.tasks, "j1").status, "todo")
  assert.deepEqual(plain(j.move), { id: "j1", want: { status: "done" } })
  const choose = { task: "j1", options: [{ id: "41", name: "Done", status: "done" }, { id: "42", name: "Won't do", status: "done" }] }
  assert.equal(P.take(j.data, cmd("status", T, { task: "j1", option: "42" }), T, types, choose).move.want.name, "Won't do")
  assert.equal(P.take(j.data, cmd("status", T, { task: "j1", option: "99" }), T, types, choose).how, "gone")
  assert.equal(P.take(j.data, cmd("status", T, { task: "j2", option: "42" }), T, types, choose).how, "gone")
})

test("adding: in an epic it's made in Jira, with the type picked; elsewhere it stays here", () => {
  const c = cmd("add", T, { title: " Pay\nbutton ", group: "g1", type: "10004" }), d = run(sample(), c).data, t = M.find(d.tasks, c.id)
  assert.equal(t.title, "Pay button")
  assert.deepEqual([t.create.type.id, t.create.type.for], ["10004", "PRJ/task"])
  const h = cmd("add", T, { title: "Milk", group: "g2" }), l = cmd("add", T, { title: "Bread" }), e = run(sample(), h, l).data
  assert.equal(M.find(e.tasks, h.id).create, undefined)
  assert.equal(M.find(e.tasks, l.id).groupId, "")
  assert.equal(run(sample(), cmd("add", T, { title: "x", group: "zz" })).how, "gone")
})

test("anything else isn't a command", () => {
  for (const c of [null, 1, {}, { id: "x", do: "start", at: 1 }, { id: "command-x", do: "delete", at: T }, { id: "command-x", do: "start", at: "now" }, { id: "command-x", do: "start", at: Infinity }]) assert.equal(P.clean(c), null)
  assert.equal(run(sample(), cmd("start", T, { task: "d1" })).how, "gone")
  assert.equal(run(sample(), cmd("start", T, {})).how, "gone")
  assert.equal(P.clean({ id: "command-x", do: "add", at: T, title: "x".repeat(9999) }).title.length, 255)
})

const how = { codes: false, colors: { g1: "#aa00ff" }, types }
test("the phone sees what isn't done, the running one first, and nothing it doesn't need", () => {
  const v = plain(P.view(M.toggleTimer(sample(), "h1", T), how))
  assert.deepEqual(v.tasks.map(t => t.id), ["h1", "j1", "j2", "n1"])
  assert.deepEqual(v.tasks[2], { id: "j2", title: "Icons", group: "g1", ms: 0, key: "PRJ-12", under: "j1", logs: true })
  assert.deepEqual(v.groups[0], { id: "g1", name: "Website", color: "#aa00ff", project: "PRJ" })
  assert.equal(v.types.PRJ[1].name, "Bug")
  assert.doesNotMatch(JSON.stringify(v), /acc-1|Ada|atlassian/)
})

test("with codes only, no title from Jira leaves the computer", () => {
  let d = run(sample(), cmd("add", T, { title: "Secret", group: "g1" })).data
  d = M.setComment(d, "j1", "Private words")
  const v = P.view(d, { ...how, codes: true }), text = JSON.stringify(v)
  assert.doesNotMatch(text, /Website|Header|Icons|Secret|Private/)
  assert.match(text, /PRJ-1"/)
  assert.match(text, /Boiler/)
})

test("a long list is cut to what a relay takes, keeping the running task", () => {
  let d = plain(sample())
  d.tasks = Array.from({ length: 900 }, (_, i) => ({ ...d.tasks[2], id: "t" + i, title: "è".repeat(200) }))
  d = M.toggleTimer(M.parse(JSON.stringify(d)), "t899", T)
  const v = P.view(d, how)
  assert.ok(M.byteLength(JSON.stringify(v)) <= 40000)
  assert.equal(v.tasks[0].id, "t899")
  assert.equal(v.tasks.length + v.more, 900)
})

test("the code's squares", () => assert.deepEqual(plain(P.squares("##  ##\n  ##  \n")), [[true, false, true], [false, true, false]]))

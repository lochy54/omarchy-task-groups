import test from "node:test"
import assert from "node:assert/strict"
import fs from "node:fs"
import vm from "node:vm"

function load(name, globals) {
  const c = vm.createContext(globals)
  vm.runInContext(fs.readFileSync(new URL(`../src/${name}`, import.meta.url), "utf8").split("\n").filter(l => !l.startsWith(".")).join("\n"), c)
  return c
}
const M = load("Model.js", {}), C = load("Create.js", { Model: M }), P = load("Phone.js", { Model: M, Create: C })
const plain = x => JSON.parse(JSON.stringify(x))
const T = Date.parse("2026-12-30T09:00:00Z"), MIN = 60000
const account = { accountId: "acc-1", displayName: "Ada", site: "acme.atlassian.net" }
const types = { "PRJ/task": [{ id: "10001", name: "Task", look: "task" }, { id: "10004", name: "Bug", look: "bug" }] }

// An epic with a task that has a subtask, and a group and a task of the user's.
function sample() {
  const task = (id, title, groupId, more) => ({ id, title, status: "todo", groupId, timer: {}, ...more })
  return M.parse(JSON.stringify({ jiraAccount: account,
    groups: [{ id: "g1", name: "Website", jira: { id: "1", key: "PRJ-1" } }, { id: "g2", name: "Home" }],
    tasks: [task("j1", "Header", "g1", { jira: { id: "11", key: "PRJ-11" } }), task("j2", "Icons", "g1", { parentId: "j1", jira: { id: "12", key: "PRJ-12", step: "Review" } }), task("h1", "Boiler", "g2"), task("n1", "Loose", ""), task("d1", "Old", "g2", { status: "done" })] }))
}
let n = 0
const cmd = (what, at, more) => P.clean({ id: "command-" + ++n, do: what, at, ...more })
const run = (d, ...list) => list.reduce((r, c) => P.take(r.data, c, T + 60 * MIN), { data: d })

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
  assert.equal(P.take(d, cmd("start", T - 9 * 86400000, { task: "n1" }), T).how, "late")
  assert.equal(run(d, cmd("stop", T, { task: "h1" })).data.tasks.find(t => t.id === "h1").timeSpentSeconds, 0)
  assert.equal(run(d, cmd("stop", T, { task: "n1" })).how, "idle")
})

test("a phone ahead of time doesn't start a timer in the future", () => {
  const r = P.take(sample(), cmd("start", T + 60 * MIN, { task: "h1" }), T)
  assert.equal(Date.parse(M.runningTask(r.data).timer.lastStartedAt), T)
})

test("completing: one's own here, Jira's in Jira, which may offer several statuses", () => {
  assert.equal(M.find(run(sample(), cmd("done", T, { task: "h1" })).data.tasks, "h1").status, "done")
  const j = run(sample(), cmd("done", T, { task: "j1" }))
  assert.equal(M.find(j.data.tasks, "j1").status, "todo")
  assert.deepEqual(plain(j.move), { id: "j1", want: { status: "done" } })
  const choose = { task: "j1", options: [{ id: "41", name: "Done", status: "done" }, { id: "42", name: "Won't do", status: "done" }] }
  assert.equal(P.take(j.data, cmd("status", T, { task: "j1", option: "42" }), T, choose).move.want.name, "Won't do")
  assert.equal(P.take(j.data, cmd("status", T, { task: "j1", option: "99" }), T, choose).how, "gone")
  assert.equal(P.take(j.data, cmd("status", T, { task: "j2", option: "42" }), T, choose).how, "gone")
})

test("adding: in an epic it's made in Jira, with the type picked; elsewhere it stays here", () => {
  const c = cmd("add", T, { title: " Pay\nbutton ", place: "g1", type: types["PRJ/task"][1] }), d = run(sample(), c).data, t = M.find(d.tasks, c.id)
  assert.equal(t.title, "Pay button")
  assert.deepEqual([t.create.type.id, t.create.type.for], ["10004", "PRJ/task"])
  const h = cmd("add", T, { title: "Milk", place: "g2" }), l = cmd("add", T, { title: "Bread" }), e = run(sample(), h, l).data
  assert.equal(M.find(e.tasks, h.id).create, undefined)
  assert.equal(M.find(e.tasks, l.id).groupId, "")
  assert.equal(run(sample(), cmd("add", T, { title: "x", place: "zz" })).how, "gone")
})

test("anything else isn't a command", () => {
  for (const c of [null, 1, {}, { id: "x", do: "start", at: 1 }, { id: "command-x", do: "explode", at: T }, { id: "command-x", do: "start", at: "now" }, { id: "command-x", do: "start", at: Infinity }]) assert.equal(P.clean(c), null)
  assert.equal(run(sample(), cmd("start", T, { task: "d1" })).how, "gone")
  assert.equal(run(sample(), cmd("start", T, {})).how, "gone")
  assert.equal(P.clean({ id: "command-x", do: "add", at: T, title: "x".repeat(9999) }).title.length, 255)
})

const how = { codes: false, colors: { g1: "#aa00ff" }, types }
test("the phone sees what isn't done, the running one first, and nothing it doesn't need", () => {
  const v = plain(P.view(M.toggleTimer(sample(), "h1", T), how))
  assert.deepEqual(v.tasks.map(t => t.id), ["h1", "j1", "j2", "n1"])
  assert.deepEqual(v.tasks[2], { id: "j2", title: "Icons", group: "g1", ms: 0, key: "PRJ-12", step: "Review", under: "j1", logs: true })
  assert.deepEqual(v.groups[0], { id: "g1", name: "Website", color: "#aa00ff", size: 2, key: "PRJ-1", project: "PRJ" })
  assert.equal(v.types["PRJ/task"][1].name, "Bug")
  assert.equal(v.site, "acme.atlassian.net")
  assert.doesNotMatch(JSON.stringify(v), /acc-1|Ada/)
})

test("with codes only, no title from Jira leaves the computer", () => {
  let d = run(sample(), cmd("add", T, { title: "Secret", place: "g1" })).data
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

// ---- everything else the panel does

test("a task under No group goes to Jira when it names a project, with what was filled in", () => {
  const c = cmd("add", T, { title: "Renew licence", project: "OPS", type: { id: "10004", name: "Bug", look: "bug" }, fill: { customfield_1: "10", labels: "" } })
  const t = M.find(run(sample(), c).data.tasks, c.id)
  assert.deepEqual(plain([t.groupId, t.create.project, t.create.type.id, t.create.type.for, t.create.asked, t.create.fill]), ["", "OPS", "10004", "OPS/task", true, { customfield_1: "10" }])
  const bad = cmd("add", T, { title: "x", project: "no such" })
  assert.equal(M.find(run(sample(), bad).data.tasks, bad.id).create, undefined)
})

test("in an epic, fields the phone wasn't asked for still follow the epic, and emptied ones are empty", () => {
  let d = plain(sample())
  d.groups[0].jira.fill = { customfield_1: "10", customfield_2: "x" }
  const c = cmd("add", T, { title: "New", place: "g1", fill: { customfield_2: "" } })
  assert.deepEqual(plain(M.find(run(M.parse(JSON.stringify(d)), c).data.tasks, c.id).create.fill), { customfield_1: "10" })
})

test("subtasks: in a task of Jira's they're made there, in one's own they stay", () => {
  const a = cmd("add", T, { title: "Part", place: "j1", type: { id: "10003", name: "Sub-task", look: "subtask" } }), b = cmd("add", T, { title: "Bit", place: "h1" })
  const d = run(sample(), a, b).data, x = M.find(d.tasks, a.id), y = M.find(d.tasks, b.id)
  assert.deepEqual([x.parentId, x.groupId, x.create.type.for], ["j1", "g1", "PRJ/subtask"])
  assert.deepEqual([y.parentId, y.create], ["h1", undefined])
})

test("renaming: one's own at once; what's in Jira isn't renamed like this", () => {
  const d = run(sample(), cmd("rename", T, { task: "h1", text: "Call\nthe boiler man" }), cmd("rename", T, { task: "g2", text: "House" })).data
  assert.equal(M.find(d.tasks, "h1").title, "Call\nthe boiler man")
  assert.equal(M.find(d.groups, "g2").name, "House")
  assert.equal(run(sample(), cmd("rename", T, { task: "j1", text: "x" })).how, "bad")
  assert.equal(run(sample(), cmd("rename", T, { task: "g1", text: "x" })).how, "bad")
  assert.equal(run(sample(), cmd("rename", T, { task: "zz", text: "x" })).how, "gone")
  const two = run(sample(), cmd("group", T, { title: "Shop" })).data
  assert.equal(run(two, cmd("rename", T, { task: "g2", text: "shop" })).how, "taken")
})

test("moving: Jira gets it only when told so", () => {
  const stay = run(sample(), cmd("move", T, { task: "n1", place: "g1" })), go = run(sample(), cmd("move", T, { task: "n1", place: "g1", jira: true, type: types["PRJ/task"][0] }))
  assert.deepEqual([M.find(stay.data.tasks, "n1").groupId, M.find(stay.data.tasks, "n1").create], ["g1", undefined])
  assert.equal(M.find(go.data.tasks, "n1").create.type.id, "10001")
  assert.equal(M.find(run(sample(), cmd("move", T, { task: "h1", place: "" })).data.tasks, "h1").groupId, "")
  assert.equal(M.find(run(sample(), cmd("move", T, { task: "n1", place: "h1" })).data.tasks, "n1").parentId, "h1")
  assert.equal(run(sample(), cmd("move", T, { task: "n1", place: "zz" })).how, "gone")
  assert.equal(run(sample(), cmd("move", T, { task: "n1", place: "n1" })).how, "bad")
  assert.equal(run(sample(), cmd("move", T, { task: "j1", place: "g2" })).how, "bad")
})

test("a running task that's moved keeps its time on what it was spent on", () => {
  let d = run(sample(), cmd("add", T, { title: "Here", place: "g1" })).data
  const id = d.tasks[0].id
  d = M.toggleTimer(C.keepHere(d, id), id, T)
  d = run(d, cmd("move", T + 10 * MIN, { task: id, place: "g2" })).data
  assert.deepEqual([d.pendingWorklogs[0].issueKey, d.pendingWorklogs[0].seconds], ["PRJ-1", 600])
  assert.equal(M.runningTask(d).id, id)
})

test("deleting: only one's own, and only what the phone said would go", () => {
  const all = run(sample(), cmd("add", T, { title: "Bit", place: "h1" })).data
  assert.equal(run(all, cmd("delete", T, { task: "h1", told: 0 })).how, "more")
  assert.equal(run(all, cmd("delete", T, { task: "h1" })).how, "more")
  assert.equal(M.find(run(all, cmd("delete", T, { task: "h1", told: 1 })).data.tasks, "h1"), null)
  assert.equal(run(all, cmd("delete", T, { task: "g2", told: 2 })).how, "more")
  const d = run(all, cmd("delete", T, { task: "g2", told: 3 })).data
  assert.deepEqual([M.find(d.groups, "g2"), d.tasks.filter(t => t.groupId === "g2").length], [null, 0])
  for (const id of ["j1", "g1"]) assert.equal(run(sample(), cmd("delete", T, { task: id, told: 99 })).how, "bad")
  assert.equal(M.find(run(sample(), cmd("delete", T, { task: "d1", told: 0 })).data.tasks, "d1"), null)
})

test("reopening: one's own here, Jira's in Jira", () => {
  const d = run(sample(), cmd("todo", T, { task: "d1" }))
  assert.equal(M.find(d.data.tasks, "d1").status, "todo")
  const j = plain(sample())
  j.tasks[0].status = "done"
  assert.deepEqual(plain(run(M.parse(JSON.stringify(j)), cmd("todo", T, { task: "j1" })).move), { id: "j1", want: { status: "todo" } })
})

test("notes and groups", () => {
  const a = cmd("note", T, { text: "One\ntwo" }), g = cmd("group", T, { title: "Shop" })
  const d = run(sample(), a, g, cmd("rename", T, { task: a.id, text: "Three" })).data
  assert.deepEqual(plain(d.notes), [{ id: a.id, text: "Three", createdAt: new Date(T).toISOString() }])
  assert.equal(M.find(d.groups, g.id).name, "Shop")
  assert.equal(run(d, cmd("delete", T, { task: a.id })).data.notes.length, 0)
  assert.equal(run(sample(), cmd("note", T, { text: " " })).how, "bad")
})

test("a comment while the timer runs", () => {
  const d = M.toggleTimer(sample(), "j1", T)
  assert.equal(M.find(run(d, cmd("comment", T, { task: "j1", comment: "On it" })).data.tasks, "j1").comment, "On it")
  assert.equal(M.find(run(d, cmd("comment", T, { task: "j1", comment: "On it" }), cmd("comment", T, { task: "j1", comment: "" })).data.tasks, "j1").comment, "")
})

test("a task Jira turned down is tried again with what it asked, or kept here", () => {
  const c = cmd("add", T, { title: "New", place: "g1" }), d = C.refused(run(sample(), c).data, c.id, "fields", "")
  const again = M.find(run(d, cmd("retry", T, { task: c.id, fill: { customfield_1: "10" } })).data.tasks, c.id)
  assert.equal(again.create.problem, "")
  assert.equal(M.find(run(d, cmd("keep", T, { task: c.id })).data.tasks, c.id).create, undefined)
  assert.equal(run(sample(), cmd("retry", T, { task: "h1" })).how, "idle")
})

test("done tasks and notes go apart, the latest first, cut to size", () => {
  let d = plain(sample())
  d.notes = Array.from({ length: 200 }, (_, i) => ({ id: "note" + i, text: "è".repeat(900), createdAt: new Date(T).toISOString() }))
  d.tasks.push({ ...d.tasks[4], id: "d2", completedAt: new Date(T).toISOString() })
  const v = plain(P.rest(M.parse(JSON.stringify(d)), how))
  assert.deepEqual(v.done.map(t => [t.id, t.title, t.group]), [["d2", "Old", "g2"], ["d1", "Old", "g2"]])
  assert.equal(v.notes[0].text.length, 900)
  assert.equal(v.notes.length + v.moreNotes, 200)
  assert.ok(M.byteLength(JSON.stringify(v)) <= 40000)
})

test("with codes only, neither do titles of what's done", () => {
  let d = plain(sample())
  d.tasks[0].status = "done"
  assert.doesNotMatch(JSON.stringify(P.rest(M.parse(JSON.stringify(d)), { ...how, codes: true })), /Header/)
})

test("what a task holds is told, with its done subtasks, for the question before deleting it", () => {
  const v = plain(P.view(sample(), how))
  assert.equal(v.tasks[0].kids, 1)
  assert.equal(v.groups[1].size, 2)
  assert.deepEqual([v.jira, v.usual], [true, "PRJ"])
})

// ---- the talk about what needs Jira's answer

test("a question from the phone is cleaned", () => {
  const good = { q: "question-1", step: 2, what: "edit", id: "j1", pass: "p", act: "save", name: "New", values: { labels: "a b", customfield_1: ["10", "<x>"], "bad key": "x", n: 5 }, seek: { field: "labels", text: "a" } }
  const t = plain(P.talk(good))
  assert.deepEqual(t.values, { labels: "a b", customfield_1: ["10"] })
  assert.deepEqual(t.seek, { field: "labels", text: "a" })
  for (const bad of [null, { ...good, q: "x" }, { ...good, step: 0 }, { ...good, step: 1.5 }, { ...good, what: "token" }]) assert.equal(P.talk(bad), null)
  assert.equal(P.talk({ ...good, name: undefined }).name, null)
  assert.equal(P.talk({ ...good, act: "format" }).act, "")
})

const field = (id, kind, more) => ({ id, name: id.toUpperCase(), kind, required: false, options: [], initial: "", ...more })
test("a form fits in a message: long lists are cut, but not what's chosen", () => {
  const options = Array.from({ length: 900 }, (_, i) => ({ value: String(i), label: "Choice number " + i }))
  const a = plain(P.form([field("a", "one", { options }), field("b", "text", { required: true })], { a: "850" }, options, false))
  assert.equal(a.fields[0].options.length, 41)
  assert.deepEqual(a.fields[0].options.at(-1), ["850", "Choice number 850"])
  assert.equal(a.fields[0].more, true)
  assert.equal(a.fields[1].more, undefined)
  const many = P.form(Array.from({ length: 60 }, (_, i) => field("f" + i, "one", { options })), {}, options, false)
  assert.ok(M.byteLength(JSON.stringify(many)) <= 36000)
})

test("with codes only, what's written in Jira's fields stays here", () => {
  const a = plain(P.form([field("a", "text"), field("labels", "words"), field("n", "number")], { a: "Secret", labels: "secret", n: "3" }, [], true))
  assert.deepEqual(a.values, { n: "3" })
  assert.deepEqual(a.fields.map(f => !!f.hidden), [true, true, false])
})

test("looking for a choice ignores capitals and accents", () => {
  const people = [{ value: "1", label: "Zoë Rossi" }, { value: "2", label: "Bea" }]
  assert.deepEqual(plain(P.sought({ field: "assignee", text: "zoe" }, [], people, [])), { field: "assignee", text: "zoe", list: [["1", "Zoë Rossi"]] })
  assert.deepEqual(plain(P.sought({ field: "labels", text: "ma" }, [field("labels", "words")], [], ["MARS", "x"])).list, [["MARS", "MARS"]])
})

test("what a new task is made as, by where it goes", () => {
  assert.deepEqual(plain(P.makes(sample(), "g1", "")), { project: "PRJ", kind: "task" })
  assert.deepEqual(plain(P.makes(sample(), "j1", "")), { project: "PRJ", kind: "subtask" })
  assert.deepEqual(plain(P.makes(sample(), "", "OPS")), { project: "OPS", kind: "task" })
  for (const place of ["g2", "h1", "zz", ""]) assert.equal(P.makes(sample(), place, ""), null)
})

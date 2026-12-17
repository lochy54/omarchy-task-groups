// Run: node --test tests/
import test from "node:test"
import assert from "node:assert/strict"
import fs from "node:fs"
import vm from "node:vm"

const M = vm.createContext({})
vm.runInContext(fs.readFileSync(new URL("../src/Model.js", import.meta.url), "utf8"), M)
const plain = x => JSON.parse(JSON.stringify(x))
const T = Date.parse("2026-01-01T00:00:00Z")

function sample() {
  let d = M.addGroup(M.empty(), "  My   site ", "g1")
  d = M.addTask(d, "a", "g1", "t1", T)
  return M.addTask(d, "b", "", "t2", T)
}

test("groups are named, unique, and hold tasks", () => {
  const d = sample()
  assert.equal(d.groups[0].name, "My site")
  assert.equal(M.addGroup(d, "my SITE", "g2").groups.length, 1)
  assert.equal(M.addGroup(d, "   ", "g2").groups.length, 1)
  assert.deepEqual(plain(M.sections(d, "all", "todo")).map(s => [s.name, s.tasks.map(t => t.id)]), [["My site", ["t1"]], ["", ["t2"]]])
})

test("rename refuses another group's name", () => {
  const d = M.addGroup(sample(), "Other", "g2")
  assert.equal(M.renameGroup(d, "g2", "My site").groups[1].name, "Other")
  assert.equal(M.renameGroup(d, "g2", "other").groups[1].name, "other")
})

test("moving keeps tasks; removing a group removes only its own", () => {
  assert.deepEqual(plain(M.removeGroup(sample(), "g1")).tasks.map(t => t.id), ["t2"])
  const d = M.setGroup(sample(), "t2", "g1")
  assert.equal(d.tasks.filter(t => t.groupId === "g1").length, 2)
  assert.equal(M.setGroup(d, "t2", "nope").tasks[0].groupId, "")
  assert.equal(M.removeGroup(d, "g1").tasks.length, 0)
})

test("views: one status at a time, empty groups left out of all", () => {
  let d = M.addTask(sample(), "c", "g1", "t3", T)
  d = M.addGroup(d, "Empty", "g9")
  d = M.toggleTimer(d, "t1", T)
  assert.deepEqual(plain(M.tasksIn(d, "g1", "in_progress")).map(t => t.id), ["t1"])
  assert.deepEqual(plain(M.tasksIn(d, "g1", "todo")).map(t => t.id), ["t3"])
  assert.deepEqual(plain(M.sections(d, "all", "todo")).map(s => s.id), ["g1", "none"])
  assert.equal(M.runningTask(d).id, "t1")
  d = M.setStatus(d, "t1", "done", T)
  d = M.setStatus(d, "t3", "done", T + 1)
  assert.deepEqual(plain(M.tasksIn(d, "g1", "done")).map(t => t.id), ["t3", "t1"])
  assert.deepEqual(plain(M.tally(d, "all")), { total: 3, done: 2, open: 1 })
  assert.equal(M.runningTask(d), null)
})

test("one timer at a time, time survives completion and restore", () => {
  let d = M.toggleTimer(sample(), "t1", T)
  assert.equal(M.find(d.tasks, "t1").status, "in_progress")
  d = M.toggleTimer(d, "t2", T + 5000)
  assert.equal(M.find(d.tasks, "t1").timeSpentSeconds, 5)
  assert.equal(M.find(d.tasks, "t1").timer.isRunning, false)
  d = M.setStatus(d, "t2", "done", T + 8000)
  assert.equal(M.find(d.tasks, "t2").timeSpentSeconds, 3)
  d = M.setStatus(d, "t2", "todo", T + 9000)
  assert.equal(M.find(d.tasks, "t2").timeSpentSeconds, 3)
  assert.equal(M.find(d.tasks, "t2").completedAt, null)
})

test("unreadable files are refused, odd ones repaired", () => {
  for (const bad of ["", "nope", "[]", "null", '{"tasks":{}}']) assert.equal(M.parse(bad), null)
  const d = M.parse('{"tasks":[{"id":"1","title":"x","groupId":"gone","status":"?","timer":null,"extra":7}]}')
  assert.equal(d.tasks[0].groupId, "")
  assert.equal(d.tasks[0].status, "todo")
  assert.equal(d.tasks[0].extra, 7)
  assert.equal(M.runningTask(d), null)
})

test("concurrent stores preserve disjoint edits and merge fields", () => {
  const base = sample()
  const local = M.editTask(base, "t1", "renamed")
  const remote = M.addNote(base, "from another bar", "n1", T)
  const merged = M.merge(base, local, remote)
  assert.equal(M.find(merged.tasks, "t1").title, "renamed")
  assert.equal(merged.notes[0].text, "from another bar")

  const remoteTask = M.toggleTimer(base, "t1", T)
  const localTask = M.editTask(base, "t1", "also renamed")
  const mergedTask = M.merge(base, localTask, remoteTask)
  assert.equal(M.find(mergedTask.tasks, "t1").title, "also renamed")
  assert.equal(M.find(mergedTask.tasks, "t1").timer.isRunning, true)
})

test("concurrent timer starts retain only the latest timer", () => {
  const base = sample()
  const local = M.toggleTimer(base, "t1", T)
  const remote = M.toggleTimer(base, "t2", T + 5000)
  const merged = M.merge(base, local, remote)
  assert.equal(M.find(merged.tasks, "t1").timer.isRunning, false)
  assert.equal(M.find(merged.tasks, "t1").timeSpentSeconds, 5)
  assert.equal(M.find(merged.tasks, "t2").timer.isRunning, true)
})

test("markup stays literal text", () => {
  const evil = '<img src="https://example.invalid/t">'
  assert.equal(M.addTask(M.empty(), evil, "", "t", T).tasks[0].title, evil)
})

// Text defaults to AutoText, which would render that markup.
test("every Text in the plugin is plain text", () => {
  const dir = new URL("../src/", import.meta.url)
  for (const f of fs.readdirSync(dir).filter(f => f.endsWith(".qml"))) {
    const src = fs.readFileSync(new URL(f, dir), "utf8")
    const texts = (src.match(/\bText \{/g) || []).length
    const safe = (src.match(/textFormat: Text\.PlainText/g) || []).length
    assert.equal(safe, texts, f)
  }
})

test("groups keep their colour slot", () => {
  let d = M.parse('{"groups":[{"id":"a","name":"A"},{"id":"b","name":"B"}]}')
  assert.deepEqual(plain(d.groups).map(g => g.slot), [0, 1])
  d = M.addGroup(M.removeGroup(d, "a"), "C", "c")
  assert.deepEqual(plain(d.groups).map(g => [g.id, g.slot]), [["b", 1], ["c", 0]])
})

test("clock", () => {
  assert.equal(M.clock(65), "01:05")
  assert.equal(M.clock(97414), "27:03:34")
})

test("translations carry the same keys", () => {
  const load = l => Object.keys(JSON.parse(fs.readFileSync(new URL(`../i18n/${l}.json`, import.meta.url)))).sort()
  assert.deepEqual(load("it"), load("en"))
})

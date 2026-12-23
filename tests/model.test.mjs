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

test("files are validated: ids, times, slots, timers", () => {
  const long = "x".repeat(65)
  const d = M.parse(JSON.stringify({
    groups: [{ id: "g", name: "A", slot: 1e9 }, { id: "g", name: "B" }, { id: {}, name: "C" }],
    tasks: [
      { id: "a", title: "one", status: "in_progress", timer: { isRunning: true, lastStartedAt: "2026-01-01T00:00:00Z" } },
      { id: "a", title: "dup" },
      { id: long, title: "long id" },
      { id: "b", title: "two", status: "in_progress", createdAt: "nope", timeSpentSeconds: -5, timer: { isRunning: true, lastStartedAt: "2026-01-02T00:00:00Z" } },
      { id: "c", title: "three", timer: { isRunning: true, lastStartedAt: "garbage" }, timeSpentSeconds: 1e30 }
    ],
    notes: [{ id: 5, text: "n", createdAt: 12 }]
  }))
  assert.deepEqual(plain(d.groups).map(g => [g.id, g.slot]), [["g", 0]])
  assert.deepEqual(plain(d.tasks).map(t => t.id), ["a", "b", "c"])
  assert.equal(M.find(d.tasks, "b").createdAt, null)
  assert.equal(M.find(d.tasks, "b").timeSpentSeconds, 0)
  assert.equal(M.find(d.tasks, "c").timer.isRunning, false)
  assert.equal(M.find(d.tasks, "c").timeSpentSeconds, M.MAX_SECONDS)
  assert.equal(M.runningTask(d).id, "b")
  assert.equal(M.find(d.tasks, "a").timeSpentSeconds, 86400)
  assert.equal(d.notes[0].id, "5")
  assert.equal(d.notes[0].createdAt, null)
})

test("limits: byte length and record counts", () => {
  assert.equal(M.byteLength("aé€😀"), 1 + 2 + 3 + 4)
  assert.ok(M.fits(sample()))
  let d = M.empty()
  for (let i = 0; i <= M.MAX_NOTES; i++) d.notes.push({ id: "n" + i, text: "x" })
  assert.equal(M.fits(d), false)
  assert.equal(M.writable(d), false)
  assert.equal(M.writable(M.addNote(M.empty(), "x".repeat(M.MAX_TEXT), "n", T)), true)
  let big = M.empty()
  for (let i = 0; i < 200; i++) big.notes.push({ id: "n" + i, text: "€".repeat(M.MAX_TEXT) })
  assert.equal(M.fits(big), true)
  assert.equal(M.writable(big), false)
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

test("merge keeps new tasks where they were added", () => {
  const base = sample()
  const local = M.addTask(base, "mine", "", "t3", T)
  const remote = M.addTask(base, "theirs", "", "t4", T)
  assert.deepEqual(plain(M.merge(base, local, base)).tasks.map(t => t.id), ["t3", "t2", "t1"])
  assert.deepEqual(plain(M.merge(base, local, remote)).tasks.map(t => t.id), ["t3", "t4", "t2", "t1"])
  const group = M.addGroup(base, "Later", "g2")
  assert.deepEqual(plain(M.merge(base, group, M.addNote(base, "n", "n1", T))).groups.map(g => g.id), ["g1", "g2"])
})

test("merge never changes its arguments", () => {
  const base = sample()
  const local = M.toggleTimer(base, "t1", T)
  const remote = M.toggleTimer(base, "t2", T + 5000)
  const before = JSON.stringify([base, local, remote])
  const merged = M.merge(base, local, remote)
  assert.equal(JSON.stringify([base, local, remote]), before)
  merged.tasks[0].title = "changed"
  assert.equal(JSON.stringify([base, local, remote]), before)
  assert.notEqual(M.merge(base, base, remote), remote)
})

test("merge: deletions win, and tasks of a deleted group stay", () => {
  const base = sample()
  const merged = M.merge(base, M.removeTask(base, "t2"), M.editTask(base, "t2", "edited"))
  assert.equal(M.find(merged.tasks, "t2"), null)
  const moved = M.merge(base, M.setGroup(base, "t2", "g1"), M.removeGroup(base, "g1"))
  assert.equal(moved.groups.length, 0)
  assert.equal(M.find(moved.tasks, "t2").groupId, "")
})

// A file written by several Stores, each folding its edits into the file as
// it finds it (what Store.commit does under its lock), loses nothing.
test("interleaved saves keep every edit", () => {
  let file = M.empty()
  const stores = [0, 1, 2].map(() => ({ base: file, data: file }))
  for (let i = 0; i < 60; i++) {
    const s = stores[i % 3]
    s.data = M.addTask(s.data, "task " + i, "", "t" + i, T + i)
    if (i % 2 === 0) s.data = M.addNote(s.data, "note " + i, "n" + i, T + i)
    if (i % 5 === 0 || i % 3 === 1) {
      s.data = M.merge(s.base, s.data, file)
      file = JSON.parse(JSON.stringify(s.data))
      s.base = s.data = file
    }
  }
  for (const s of stores) file = M.merge(s.base, s.data, file)
  assert.equal(file.tasks.length, 60)
  assert.equal(file.notes.length, 30)
})

// A Store compares what it holds with what it reads back; data made by the
// Model must read back the same, or Stores never agree they're in step.
test("data survives a write and read back unchanged", () => {
  let d = M.addGroup(M.empty(), "G", "g1")
  d = M.addTask(d, "a", "g1", "t1", T)
  d = M.addNote(d, "n", "n1", T)
  d = M.toggleTimer(d, "t1", T)
  assert.ok(M.same(d, M.parse(M.serialize(d))))
  assert.ok(M.same(M.empty(), M.parse(M.serialize(M.empty()))))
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

// Qt Quick Controls draw placeholderText as AutoText, so it gets no user data.
test("placeholders hold only the plugin's own strings", () => {
  const dir = new URL("../src/", import.meta.url)
  for (const f of fs.readdirSync(dir).filter(f => f.endsWith(".qml"))) {
    const src = fs.readFileSync(new URL(f, dir), "utf8")
    for (const line of src.split("\n").filter(l => /placeholderText:/.test(l)))
      assert.match(line, /placeholderText: root\.strings\.t\("[\w.]+"\)( \+ "…")?$/, f)
  }
})

test("groups keep their colour slot", () => {
  let d = M.parse('{"groups":[{"id":"a","name":"A"},{"id":"b","name":"B"}]}')
  assert.deepEqual(plain(d.groups).map(g => g.slot), [0, 1])
  d = M.addGroup(M.removeGroup(d, "a"), "C", "c")
  assert.deepEqual(plain(d.groups).map(g => [g.id, g.slot]), [["b", 1], ["c", 0]])
})

test("long lists are shown a page at a time", () => {
  const sections = [{ id: "a", name: "A", tasks: [1, 2, 3] }, { id: "b", name: "B", tasks: [4, 5] }, { id: "c", name: "C", tasks: [6] }]
  assert.deepEqual(plain(M.capSections(sections, 4)), { sections: [{ key: "a", id: "a", name: "A", tasks: [1, 2, 3] }, { key: "b", id: "b", name: "B", tasks: [4] }], hidden: 2 })
  assert.equal(M.capSections(sections, 10).hidden, 0)
  // Those of a status share their id: only the key tells them apart.
  assert.deepEqual(plain(M.capSections([{ id: "step", name: "To Do", tasks: [1] }, { id: "step", name: "Done", tasks: [2] }], 4)).sections.map(s => s.key), ["step/to do", "step/done"])
})

test("clock", () => {
  assert.equal(M.clock(65), "01:05")
  assert.equal(M.clock(97414), "27:03:34")
})

test("translations carry the same keys", () => {
  const load = l => Object.keys(JSON.parse(fs.readFileSync(new URL(`../i18n/${l}.json`, import.meta.url)))).sort()
  assert.deepEqual(load("it"), load("en"))
})

test("the bar shows the running task and its time", () => {
  const t0 = Date.parse("2026-12-22T09:00:00Z")
  const task = (title) => ({ title, timeSpentSeconds: 60, timer: { isRunning: true, lastStartedAt: new Date(t0).toISOString() } })
  assert.equal(M.barLabel(task("Pay\n form"), "Task and time", t0 + 5000), "Pay form  01:05")
  assert.equal(M.barLabel(task("Pay"), "Time", t0 + 5000), "01:05")
  assert.equal(M.barLabel(task("Pay"), "Off", t0), "")
  assert.equal(M.barLabel(null, "Task and time", t0), "")
  // Cut at 24 characters, never in the middle of one.
  assert.equal(M.barLabel(task("a".repeat(24)), "Task and time", t0), "a".repeat(24) + "  01:00")
  assert.equal(M.barLabel(task("a".repeat(22) + "😀bc"), "Task and time", t0), "a".repeat(22) + "😀…  01:00")
})

test("a timer left running is noticed every so many hours", () => {
  assert.deepEqual([undefined, "2 hours", "1 hour", "4 hours", "Off", "x"].map(M.alertHours), [2, 2, 1, 4, 0, 2])
  const t0 = Date.parse("2026-12-22T09:00:00Z"), h = 3600000
  const task = { timeSpentSeconds: 99999, timer: { isRunning: true, lastStartedAt: new Date(t0).toISOString() } }
  // Only this session counts, not the time from before it.
  assert.equal(M.overdue(task, 2, t0 + 2 * h - 1000), 0)
  assert.equal(M.overdue(task, 2, t0 + 2 * h), 1)
  assert.equal(M.overdue(task, 2, t0 + 5 * h), 2)
  assert.equal(M.overdue(task, 0, t0 + 50 * h), 0)
  assert.equal(M.overdue(null, 2, t0), 0)
  assert.equal(M.overdue({ timer: { isRunning: false, lastStartedAt: null } }, 2, t0), 0)
})

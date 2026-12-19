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

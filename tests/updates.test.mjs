// The update offer: Updates.js, and Updates.qml's own command with the real
// git, on repositories made here. Run: node --test tests/
import test from "node:test"
import assert from "node:assert/strict"
import fs from "node:fs"
import os from "node:os"
import path from "node:path"
import vm from "node:vm"
import { execFileSync, spawnSync } from "node:child_process"

const read = name => fs.readFileSync(new URL("../" + name, import.meta.url), "utf8")
const U = {}
vm.createContext(U)
vm.runInContext(read("src/Updates.js").replace(/^\.pragma library/m, ""), U)

const a = "a".repeat(40), b = "b".repeat(40), c = "c".repeat(40)

test("a newer version is offered when its tag is on the commit an update installs", () => {
  assert.equal(U.offered(`${a}\tHEAD\n${b}\trefs/tags/v1.6.0\n${a}\trefs/tags/v1.7.0\n`, "1.6.0"), "1.7.0")
  assert.equal(U.offered(`${a}\tHEAD\n${a}\trefs/tags/v1.10.0\n`, "1.9.3"), "1.10.0")
  // An annotated tag names its commit on a line of its own.
  assert.equal(U.offered(`${a}\tHEAD\n${c}\trefs/tags/v2.0.0\n${a}\trefs/tags/v2.0.0^{}\n`, "1.9.3"), "2.0.0")
})

test("nothing is offered for the same version, an older one, or commits not published yet", () => {
  assert.equal(U.offered(`${a}\tHEAD\n${a}\trefs/tags/v1.6.0\n`, "1.6.0"), "")
  assert.equal(U.offered(`${a}\tHEAD\n${a}\trefs/tags/v1.6.0\n`, "1.7.0"), "")
  assert.equal(U.offered(`${b}\tHEAD\n${a}\trefs/tags/v1.7.0\n`, "1.6.0"), "")
})

test("answers that make no sense offer nothing", () => {
  for (const text of ["", "<html>", `${a}\tHEAD`, `\tHEAD\n\trefs/tags/v9.0.0`, `${a}\tHEAD\n${a}\trefs/tags/v9.0.0<b>x</b>`, `${a}\tHEAD\n${a}\trefs/tags/v9.0`])
    assert.equal(U.offered(text, "1.6.0"), "", text)
  for (const current of ["", undefined, "dev", "1.6"])
    assert.equal(U.offered(`${a}\tHEAD\n${a}\trefs/tags/v9.0.0`, current), "", String(current))
})

test("the command that looks for versions gets them from a repository", () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "tg-updates-"))
  try {
    const git = (...args) => execFileSync("git", ["-C", dir, "-c", "user.name=t", "-c", "user.email=t@t.example", ...args], { stdio: "pipe" })
    const command = new Function("return " + read("src/Updates.qml").match(/readonly property string lookScript: (.*)/)[1])()
    const look = url => spawnSync("sh", ["-c", command, "sh", url], { encoding: "utf8" }).stdout
    git("init", "-q")
    git("commit", "-q", "--allow-empty", "-m", "one")
    git("tag", "v1.7.0")
    assert.equal(U.offered(look(dir), "1.6.0"), "1.7.0")
    git("commit", "-q", "--allow-empty", "-m", "two")
    assert.equal(U.offered(look(dir), "1.6.0"), "")
    git("tag", "--no-sign", "-a", "v1.8.0", "-m", "x")
    assert.equal(U.offered(look(dir), "1.6.0"), "1.8.0")
    assert.equal(look(path.join(dir, "missing")), "")
  } finally {
    fs.rmSync(dir, { recursive: true })
  }
})

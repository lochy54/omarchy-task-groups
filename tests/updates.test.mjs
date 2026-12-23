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

const plain = x => JSON.parse(JSON.stringify(x))

test("newer versions are the ones tagged, each with its commit", () => {
  const text = `${c}\tHEAD\n${b}\trefs/tags/v1.6.0\n${a}\trefs/tags/v1.7.0\n${c}\trefs/tags/v1.10.0\n`
  assert.deepEqual(plain(U.releases(text, "1.6.0")), [{ version: "1.7.0", commit: a }, { version: "1.10.0", commit: c }])
  assert.deepEqual(plain(U.releases(text, "1.10.0")), [])
  // An annotated tag names its commit on a line of its own.
  assert.deepEqual(plain(U.releases(`${c}\trefs/tags/v2.0.0\n${a}\trefs/tags/v2.0.0^{}\n`, "1.9.3")), [{ version: "2.0.0", commit: a }])
})

test("only the commit the Marketplace verified is offered", () => {
  const found = [{ version: "1.7.0", commit: a }, { version: "1.8.0", commit: b }]
  assert.deepEqual(plain(U.verified(found, a + "\n")), { version: "1.7.0", commit: a })
  for (const answer of [c, "", "null", a.slice(1), a + "\n" + b, "<html>"]) assert.equal(U.verified(found, answer), null, answer)
  assert.equal(U.verified([], a), null)
})

test("answers that make no sense offer nothing", () => {
  for (const text of ["", "<html>", `\trefs/tags/v9.0.0`, `${a}\trefs/tags/v9.0.0<b>x</b>`, `${a}\trefs/tags/v9.0`, `${a.slice(1)}\trefs/tags/v9.0.0`, `${a}\trefs/heads/v9.0.0`])
    assert.deepEqual(plain(U.releases(text, "1.6.0")), [], text)
  for (const current of ["", undefined, "dev", "1.6"])
    assert.deepEqual(plain(U.releases(`${a}\trefs/tags/v9.0.0`, current)), [], String(current))
})

// A command written in Updates.qml, as a string.
const command = name => new Function("return " + read("src/Updates.qml").match(new RegExp(`property string ${name}: (.*)`))[1])()

function scratch(run) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "tg-updates-"))
  try { run(dir) } finally { fs.rmSync(dir, { recursive: true }) }
}
const git = (dir, ...args) => execFileSync("git", ["-C", dir, "-c", "user.name=t", "-c", "user.email=t@t.example", ...args], { stdio: "pipe", encoding: "utf8" }).trim()

test("the command that looks for versions gets them from a repository", () => scratch(dir => {
  const look = url => spawnSync("sh", ["-c", command("lookScript"), "sh", url], { encoding: "utf8" }).stdout
  git(dir, "init", "-q")
  git(dir, "commit", "-q", "--allow-empty", "-m", "one")
  git(dir, "tag", "v1.7.0")
  git(dir, "commit", "-q", "--allow-empty", "-m", "two")
  git(dir, "tag", "--no-sign", "-a", "v1.8.0", "-m", "x")
  assert.deepEqual(plain(U.releases(look(dir), "1.6.0")), [{ version: "1.7.0", commit: git(dir, "rev-parse", "HEAD~1") }, { version: "1.8.0", commit: git(dir, "rev-parse", "HEAD") }])
  assert.equal(look(path.join(dir, "missing")), "")
}))

test("the verified commit is read from the Marketplace's catalog, for this plugin and repository only", () => scratch(dir => {
  const repo = "https://github.com/lochy54/omarchy-task-groups"
  const entry = { id: "lochy.task-groups", repo, verificationSnapshotStatus: "verified", verificationCommit: a }
  // Stands in for curl, and says what it was asked.
  fs.writeFileSync(path.join(dir, "curl"), `#!/bin/sh\necho "$@" > "${dir}/asked"\ncat "${dir}/catalog"\n`, { mode: 0o755 })
  const ask = catalog => {
    fs.writeFileSync(path.join(dir, "catalog"), typeof catalog === "string" ? catalog : JSON.stringify({ plugins: catalog }))
    return spawnSync("sh", ["-c", command("verifyScript"), "sh", "https://plugins.omarchy.org/catalog.json", "lochy.task-groups", repo], { encoding: "utf8", env: { ...process.env, PATH: dir + ":" + process.env.PATH } }).stdout.trim()
  }
  assert.equal(ask([{ ...entry, id: "other" }, entry]), a)
  assert.match(fs.readFileSync(path.join(dir, "asked"), "utf8"), /--proto =https .*-- https:\/\/plugins\.omarchy\.org\/catalog\.json/)
  assert.equal(ask([{ ...entry, verificationSnapshotStatus: "unverified" }]), "")
  assert.equal(ask([{ ...entry, repo: "https://github.com/other/omarchy-task-groups" }]), "")
  assert.equal(ask([{ ...entry, id: "other" }]), "")
  assert.equal(ask("<html>"), "")
}))

test("installing takes that commit and no other, or changes nothing", () => scratch(dir => {
  const from = path.join(dir, "from"), here = path.join(dir, "here"), bin = path.join(dir, "bin")
  fs.mkdirSync(from), fs.mkdirSync(bin)
  const stub = (name, body) => fs.writeFileSync(path.join(bin, name), "#!/bin/sh\n" + body, { mode: 0o755 })
  stub("omarchy-plugin-validate", `[ ! -e "$1/bad" ]`)
  stub("omarchy-shell", `echo "$@" >> "${dir}/rescans"`)
  const publish = (version, file) => {
    fs.writeFileSync(path.join(from, "manifest.json"), JSON.stringify({ id: "lochy.task-groups", version }))
    if (file) fs.writeFileSync(path.join(from, file), "x")
    git(from, "add", "-A")
    git(from, "commit", "-q", "--allow-empty", "-m", version)
    return git(from, "rev-parse", "HEAD")
  }
  git(from, "init", "-q")
  const one = publish("1.7.0")
  fs.cpSync(from, here, { recursive: true })
  const two = publish("1.8.0"), later = publish("1.8.0", "later"), bad = publish("1.9.0", "bad")
  git(from, "checkout", "-q", "--orphan", "aside")
  const aside = publish("1.8.0")
  const install = (commit, version = "1.8.0", id = "lochy.task-groups") => spawnSync("sh", [new URL("../src/update.sh", import.meta.url).pathname, here, from, commit, id, version],
    { encoding: "utf8", env: { ...process.env, PATH: bin + ":" + process.env.PATH } }).status
  const at = () => git(here, "rev-parse", "HEAD")
  const refuses = (why, ...args) => {
    assert.notEqual(install(...args), 0, why)
    assert.equal(at(), one, why)
    assert.equal(git(here, "status", "--porcelain", "--untracked-files=no"), "", why)
  }

  refuses("another version than the one shown", two, "1.8.1")
  refuses("another plugin", two, "1.8.0", "other")
  refuses("one that isn't valid", bad, "1.9.0")
  refuses("one that doesn't follow this one", aside)
  refuses("one that isn't there", "f".repeat(40))
  refuses("a name, not a commit", "HEAD")
  refuses("an option", "--upload-pack=touch " + path.join(dir, "ran"))
  assert.ok(!fs.existsSync(path.join(dir, "ran")) && !fs.existsSync(path.join(dir, "rescans")))

  // Changed files would run along with it.
  fs.writeFileSync(path.join(here, "manifest.json"), "{}")
  assert.notEqual(install(two), 0)
  assert.equal(fs.readFileSync(path.join(here, "manifest.json"), "utf8"), "{}")
  git(here, "checkout", "-q", "manifest.json")

  // There's newer code by now, and it stays there.
  assert.equal(install(two), 0)
  assert.equal(at(), two)
  assert.ok(!fs.existsSync(path.join(here, "later")) && at() !== later)
  assert.equal(git(here, "status", "--porcelain"), "")
  assert.equal(fs.readFileSync(path.join(dir, "rescans"), "utf8"), "shell rescanPlugins\n")
}))

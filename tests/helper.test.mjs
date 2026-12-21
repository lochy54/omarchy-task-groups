// Runs Jira.qml's request helper itself, with the real curl, against a server
// on this machine. Run: node --test tests/
import test from "node:test"
import assert from "node:assert/strict"
import fs from "node:fs"
import http from "node:http"
import os from "node:os"
import path from "node:path"
import { spawn, execFileSync } from "node:child_process"

const qml = fs.readFileSync(new URL("../src/Jira.qml", import.meta.url), "utf8")
const helper = new Function("return " + qml.match(/readonly property string helper:\n([\s\S]*?)\n\n/)[1])()

test("a request reaches Jira whole, with nothing private in any process's arguments", async () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "tg-helper-"))
  const token = path.join(dir, "token")
  fs.writeFileSync(token, "test-token-0123456789\n", { mode: 0o600 })
  // Notes curl's arguments, then lets it use http for this server only.
  const curl = execFileSync("sh", ["-c", "command -v curl"], { encoding: "utf8" }).trim()
  fs.writeFileSync(path.join(dir, "curl"), `#!/bin/sh\nprintf '%s\\n' "$@" > "${dir}/args"\nexec "${curl}" "$@" --proto =http\n`, { mode: 0o755 })

  let got = null
  const server = http.createServer((req, res) => {
    let body = ""
    req.setEncoding("utf8")
    req.on("data", d => { body += d })
    req.on("end", () => {
      got = { method: req.method, url: req.url, auth: req.headers.authorization, type: req.headers["content-type"], body }
      res.writeHead(201).end('{"id":"1"}')
    })
  })
  await new Promise(done => server.listen(0, "127.0.0.1", done))
  try {
    const url = `http://127.0.0.1:${server.address().port}/rest/api/3/issue/PRJ-1/worklog?x=1&y=2`
    const body = JSON.stringify({ comment: '@secret "quoted" C:\\new\\tab\n perché 100% $HOME `id` \u{1F600}' })
    const child = spawn("sh", ["-c", helper, "sh", "POST", "1000", token], { env: { ...process.env, PATH: dir + ":" + process.env.PATH } })
    let out = "", err = ""
    child.stdout.on("data", d => { out += d })
    child.stderr.on("data", d => { err += d })
    child.stdin.end(`me@acme.example\n${url}\n${body}\n`)
    const code = await new Promise(done => child.on("close", done))

    assert.equal(code, 0, err)
    assert.equal(out, '{"id":"1"}')
    assert.match(err, /HTTP 201/)
    assert.deepEqual(got, { method: "POST", url: "/rest/api/3/issue/PRJ-1/worklog?x=1&y=2", body, type: "application/json",
      auth: "Basic " + Buffer.from("me@acme.example:test-token-0123456789").toString("base64") })
    const args = fs.readFileSync(path.join(dir, "args"), "utf8")
    for (const secret of ["secret", "PRJ-1", "me@acme.example", "test-token"]) assert.ok(!args.includes(secret), secret + " in curl's arguments")
  } finally {
    server.close()
    fs.rmSync(dir, { recursive: true })
  }
})

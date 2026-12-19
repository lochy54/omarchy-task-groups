import QtQuick
import Quickshell
import Quickshell.Io
import "Model.js" as Model
import "Jira.js" as Jira

// Keeps the Store in step with Jira Cloud, and sends the worklogs it queues.
// Only the plugin's service Store runs one.
//
// Every request goes through a helper: sh reads the token file (owner-only),
// hands it and the email to curl through a config on stdin, so neither ever
// appears in a process's arguments, and caps the reply with curl's own
// limits and head -c. Only https://<site>.atlassian.net is ever contacted.
Item {
  id: root
  visible: false

  required property var store
  property var settings: ({})

  readonly property var check: Jira.checkSettings(settings)
  property string tokenState: ""     // "" | "missing" | "mode" | "owner" | "bad"
  property bool busy: false
  property bool again: false         // a sync was asked for while one ran
  property string problem: ""        // "" | "auth" | "network" | "rate" | "server" | "large" | "reply"
  property double lastSync: 0
  property double pauseUntil: 0      // backing off after 429 or 5xx
  property int failures: 0
  property var account: null
  property string tokenStamp: ""     // the token file's mtime and size, last seen
  property string settingsSeen: ""

  // off: turned off in settings. setup: a setting or the token isn't right.
  readonly property string state: !check.on ? "off"
    : check.problems.length > 0 || tokenState !== "" ? "setup"
    : busy && lastSync === 0 ? "syncing"
    : problem !== "" ? "error"
    : lastSync > 0 ? "ok" : "syncing"

  readonly property string configDir: (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/omarchy-task-groups"
  readonly property string tokenPath: configDir + "/jira-token"
  readonly property string fake: Quickshell.env("TG_JIRA_FAKE") || ""
  readonly property int maxBytes: Model.MAX_BYTES

  onSettingsChanged: {
    account = null
    // New settings deserve a try at once, even after Jira refused the old ones.
    var seen = JSON.stringify(check)
    if (seen !== settingsSeen) {
      settingsSeen = seen
      pauseUntil = 0
      failures = 0
    }
    checkToken()
  }

  function syncNow() {
    if (!check.on) return
    if (busy) {
      again = true
      return
    }
    if (check.problems.length > 0 || tokenState !== "") return checkToken()
    // Refused credentials are tried again only once the token file changes.
    if (problem === "auth" && Date.now() < pauseUntil) return checkToken()
    if (Date.now() < pauseUntil || !store.ready || store.readOnly) return
    busy = true
    if (account) searchAll()
    else request("GET", "/rest/api/3/myself", "", function(reply) {
      if (!reply.ok) return failed(reply)
      account = { accountId: String(reply.json.accountId || ""), displayName: String(reply.json.displayName || "") }
      if (!account.accountId) return failed({ problem: "reply" })
      searchAll()
    })
  }

  function searchAll() {
    search(Jira.EPIC_JQL, function(epics) {
      search(Jira.TASK_JQL, function(tasks) {
        var next = Jira.sync(store.data_, epics, tasks, account, Date.now())
        if (!Model.same(next, store.data_)) store.apply(next)
        lastSync = Date.now()
        problem = ""
        failures = 0
        sendQueue()
      })
    })
  }

  // All pages of one query, up to 21 of 100 issues.
  function search(jql, done) {
    var issues = []
    function page(token, count) {
      var body = { jql: jql, fields: Jira.FIELDS, maxResults: 100 }
      if (token) body.nextPageToken = token
      request("POST", "/rest/api/3/search/jql", JSON.stringify(body), function(reply) {
        if (!reply.ok || !Array.isArray(reply.json.issues)) return failed(reply.ok ? { problem: "reply" } : reply)
        issues = issues.concat(reply.json.issues)
        var more = reply.json.isLast === false && typeof reply.json.nextPageToken === "string"
        if (more && count < 21) page(reply.json.nextPageToken, count + 1)
        else done(issues)
      })
    }
    page("", 1)
  }

  // ---- worklogs: one at a time, at most 10 a round (Jira takes 20 writes
  // per issue every 2 seconds).

  function sendQueue() { sendNext(0) }

  function sendNext(count) {
    var entry = Jira.nextToSend(store.data_, Date.now())
    if (!entry || count >= 10 || !account) return finish()
    // An earlier try may have reached Jira without our hearing back: look
    // before posting again, so no time is ever logged twice.
    var unsure = Jira.uncertain(entry, Date.now())
    if (!store.apply(Jira.claim(store.data_, entry.id, Date.now()))) return finish()
    if (!unsure) return post(entry, count)
    var at = Date.parse(entry.started)
    request("GET", "/rest/api/3/issue/" + entry.issueKey + "/worklog?startedAfter=" + (at - 60000)
      + "&startedBefore=" + (at + 60000) + "&maxResults=1000", "", function(reply) {
      if (!reply.ok) return settled(entry, reply, count)
      if (Jira.alreadyLogged(entry, reply.json.worklogs, account.accountId)) {
        store.apply(Jira.sent(store.data_, entry.id))
        return sendNext(count + 1)
      }
      post(entry, count)
    })
  }

  function post(entry, count) {
    var body = JSON.stringify({ timeSpentSeconds: entry.seconds, started: Jira.startedFormat(entry.started) })
    request("POST", "/rest/api/3/issue/" + entry.issueKey + "/worklog", body, function(reply) {
      if (reply.ok) {
        store.apply(Jira.sent(store.data_, entry.id))
        return sendNext(count + 1)
      }
      settled(entry, reply, count)
    })
  }

  // A worklog Jira refused (the issue is gone, or the request was wrong) is
  // kept for the user to see and discard; anything else is tried again later.
  function settled(entry, reply, count) {
    if (reply.problem === "rejected") {
      store.apply(Jira.rejected(store.data_, entry.id))
      return sendNext(count + 1)
    }
    store.apply(Jira.released(store.data_, entry.id))
    failed(reply)
  }

  function finish() {
    busy = false
    if (again) {
      again = false
      syncNow()
    }
  }

  function failed(reply) {
    problem = reply.problem || "reply"
    // Atlassian asks for a CAPTCHA after repeated failed logins, which stops
    // the API until you sign in on the web: wait for a new token or settings.
    if (problem === "auth") pauseUntil = Date.now() + 3600 * 1000
    else if (problem === "rate" || problem === "server" || problem === "network") {
      failures++
      var wait = reply.retryAfter > 0 ? reply.retryAfter : Math.min(600, 30 * Math.pow(2, failures - 1))
      pauseUntil = Date.now() + (wait + Math.random() * 5) * 1000
    }
    finish()
  }

  // ---- the request helper

  readonly property string helper:
    "method=$1 url=$2 max=$3 tokenfile=$4\n" +
    "IFS= read -r email; IFS= read -r body\n" +
    "st=$(stat -L -c '%a %u' -- \"$tokenfile\" 2>/dev/null)\n" +
    "case \"$st\" in \"600 $(id -u)\"|\"400 $(id -u)\") ;; *) printf 'TOKEN %s|%s\\n' \"$st\" \"$(id -u)\" >&2; exit 91 ;; esac\n" +
    "tok=$(head -c 1100 -- \"$tokenfile\" | tr -d ' \\r\\n\\t')\n" +
    "case \"$tok\" in ''|*[!A-Za-z0-9_=+/.-]*) echo 'TOKEN bad' >&2; exit 92 ;; esac\n" +
    "[ ${#tok} -ge 16 ] || { echo 'TOKEN bad' >&2; exit 92; }\n" +
    "case \"$email\" in ''|*[\\\"\\\\[:space:]]*) exit 93 ;; esac\n" +
    "set -- -sS --proto =https --max-time 15 --max-filesize \"$max\" -K - -X \"$method\"" +
    " -H 'Accept: application/json' -H 'Content-Type: application/json'" +
    " -w '%{stderr}HTTP %{http_code} %header{retry-after}\\n'\n" +
    "[ -n \"$body\" ] && set -- \"$@\" --data-raw \"$body\"\n" +
    "set -o pipefail\n" +
    "printf 'user = \"%s:%s\"\\n' \"$email\" \"$tok\" | curl \"$@\" -- \"$url\" | head -c \"$max\"\n"

  // Calls done({ ok, status, json, problem, retryAfter }).
  function request(method, path, body, done) {
    var url = "https://" + check.site + path
    var command = fake !== ""
      ? ["sh", fake + "/fake.sh", method, url]
      : ["sh", "-c", helper, "sh", method, url, String(maxBytes + 1), tokenPath]
    var proc = requestComponent.createObject(root, { command: command })
    if (!proc) return done({ ok: false, problem: "network" })
    proc.finished.connect(function(exitCode, out, err) {
      proc.destroy()
      done(reply(exitCode, out, err))
    })
    proc.running = true
    proc.write(check.email + "\n" + body + "\n")
  }

  function reply(exitCode, out, err) {
    var token = /TOKEN ([^\n]*)/.exec(err)
    if (exitCode === 91 || exitCode === 92) {
      if (token && token[1] !== "bad") {
        var parts = token[1].split("|")
        tokenState = Jira.tokenProblem(parts[0], parts[1]) || "mode"
      } else tokenState = "bad"
      return { ok: false, problem: "setup" }
    }
    if (exitCode === 28) return { ok: false, problem: "network", timeout: true }
    // 63: past --max-filesize; 23 or 141: head stopped reading at the cap.
    if (exitCode === 63 || exitCode === 23 || exitCode === 141) return { ok: false, problem: "large" }
    var http = /HTTP (\d{3}) ?(\d*)/.exec(err)
    var status = http ? Number(http[1]) : 0
    var retryAfter = http && http[2] ? Math.min(600, Number(http[2])) : 0
    if (Model.byteLength(out) > maxBytes) return { ok: false, status: status, problem: "large" }
    if (status === 0) return { ok: false, problem: "network" }
    if (status === 401 || status === 403) return { ok: false, status: status, problem: "auth" }
    if (status === 429) return { ok: false, status: status, problem: "rate", retryAfter: retryAfter }
    if (status >= 500) return { ok: false, status: status, problem: "server", retryAfter: retryAfter }
    var json = null
    try { json = out.length > 0 ? JSON.parse(out) : {} } catch (e) { json = null }
    if (status >= 200 && status < 300 && json && typeof json === "object") return { ok: true, status: status, json: json }
    return { ok: false, status: status, json: json, problem: status >= 400 ? "rejected" : "reply" }
  }

  Component {
    id: requestComponent
    Process {
      id: proc
      signal finished(int exitCode, string out, string err)
      property int code: -1
      property int pending: 3        // stdout, stderr, exit
      function settle() {
        if (--pending === 0) finished(code, outText.text, errText.text)
      }
      stdinEnabled: true
      stdout: StdioCollector { id: outText; onStreamFinished: proc.settle() }
      stderr: StdioCollector { id: errText; onStreamFinished: proc.settle() }
      onExited: function(exitCode) {
        code = exitCode
        settle()
      }
    }
  }

  // ---- the token file: there, and readable by its owner alone

  function checkToken() {
    if (!check.on || tokenCheck.running) return
    tokenCheck.running = true
  }

  Process {
    id: tokenCheck
    // Three lines: mode and owner, mtime and size, the user's uid.
    command: ["sh", "-c", "printf '%s\\n' \"$(stat -L -c '%a %u' -- \"$1\" 2>/dev/null)\" \"$(stat -L -c '%Y %s' -- \"$1\" 2>/dev/null)\" \"$(id -u)\"", "sh", root.tokenPath]
    stdout: StdioCollector {
      onStreamFinished: {
        var lines = text.split("\n")
        // The first look is no change: it's the file the last request read.
        var changed = root.tokenStamp !== "" && lines[1] !== root.tokenStamp
        root.tokenStamp = lines[1] || ""
        // A token that Jira or the helper refused ("bad") is tried again
        // here, so fixing the file is picked up within 30 seconds.
        root.tokenState = Jira.tokenProblem(lines[0], (lines[2] || "").trim())
        if (root.problem === "auth") {
          if (!changed) return
          root.pauseUntil = 0
          root.failures = 0
        }
        if (root.tokenState === "") root.syncNow()
      }
    }
  }

  Timer {
    interval: 30000
    repeat: true
    running: root.check.on
    onTriggered: root.state === "setup" || root.problem === "auth" ? root.checkToken() : root.syncNow()
  }

  Component.onCompleted: checkToken()
}

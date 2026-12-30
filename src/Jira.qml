import QtQuick
import Quickshell
import Quickshell.Io
import "Model.js" as Model
import "Create.js" as Create
import "Edit.js" as Edit
import "Jira.js" as Jira

// Keeps the Store in step with Jira Cloud, sends the worklogs it queues, and
// makes the changes, epics and tasks asked for in the panel.
// Only the plugin's service Store runs one.
//
// Every request goes through a helper: sh reads the token file (owner-only)
// and hands it, the email, the address and the body to curl through a config
// on stdin, so none of them ever appears in a process's arguments. It caps
// the reply with curl's own limits and head -c. Only https://<site>.atlassian.net is ever contacted.
Item {
  id: root
  visible: false

  required property var store
  property var settings: ({})

  readonly property var check: Jira.checkSettings(settings)
  property string tokenState: ""     // "" | "missing" | "mode" | "owner" | "bad"
  property bool busy: false
  property bool again: false         // a sync was asked for while one ran
  property string problem: ""        // "" | "auth" | "site" | "network" | "rate" | "server" | "large" | "reply"
  property double lastSync: 0
  property double pauseUntil: 0      // backing off after 429 or 5xx
  property int failures: 0
  property double heldUntil: 0       // nothing is sent until then: see hold()
  property var account: null
  property string tokenStamp: ""     // the token file's mtime and size, last seen
  property string settingsSeen: ""

  // Each round of requests keeps the site and email it started with, so new
  // settings halfway never send one account's data to another.
  property var run: ({ site: "", email: "", seen: -1 })
  function stale() { return run.seen !== round }
  property int round: 0              // goes up when the settings or token change

  // Status changes waiting for Jira: { taskId, want }, where want is null to
  // only list what Jira offers, { status } or one of those offers.
  property var moves: []
  // The task whose status is being chosen, or whose change failed.
  property var change: null          // { taskId, options, busy, problem }
  property var recent: ({})          // changes just confirmed, by issue id
  property var steps: ({})           // each project's statuses, asked once an hour
  property double stepsAt: 0

  // Other work for when no request is out: { run(next), fail(problem) }.
  property var jobs: []
  readonly property JiraCreate creator: JiraCreate { jira: root }
  readonly property JiraEdit editor: JiraEdit { jira: root }
  // The same for what's done from a phone, so that neither is in the other's way.
  readonly property JiraCreate farCreator: JiraCreate { jira: root }
  readonly property JiraEdit farEditor: JiraEdit { jira: root; creator: root.farCreator; main: root.editor }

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

  // On check, not settings: check is worked out from settings a step later.
  onCheckChanged: {
    // New settings deserve a try at once, even after Jira refused the old ones.
    var seen = JSON.stringify(check)
    if (seen !== settingsSeen) {
      settingsSeen = seen
      startOver()
    }
    checkToken()
  }

  function startOver() {
    round++
    account = null
    lastSync = 0
    steps = {}
    recent = {}
    moves = []
    jobs = []
    change = null
    creator.reset()
    editor.reset()
    farCreator.reset()
    farEditor.reset()
    problem = ""
    pauseUntil = 0
    failures = 0
    heldUntil = 0
  }

  // Replaces the token file, readable by the user alone from the start. The
  // token goes over stdin, never in an argument. Calls done(ok).
  function saveToken(text, done) {
    var token = Jira.cleanToken(text)
    if (token === null) return done(false)
    tokenWriter.done = done
    tokenWriter.command = ["sh", "-c", "umask 077; mkdir -p -- \"$1\" && t=$(mktemp \"$1/.jira-token.XXXXXX\") || exit 1\n"
      + "IFS= read -r v && printf '%s\\n' \"$v\" > \"$t\" && mv -f -- \"$t\" \"$1/jira-token\" || { rm -f -- \"$t\"; exit 1; }", "sh", configDir]
    tokenWriter.running = true
    tokenWriter.write(token + "\n")
  }

  function deleteToken() {
    tokenWriter.done = null
    tokenWriter.command = ["rm", "-f", "--", tokenPath]
    tokenWriter.running = true
  }

  Process {
    id: tokenWriter
    property var done: null
    stdinEnabled: true
    onExited: function(exitCode) {
      if (exitCode === 0) {
        root.startOver()
        root.tokenStamp = ""
        root.checkToken()
      }
      if (done) done(exitCode === 0)
    }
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
    start(searchAll)
  }

  // Begins a round, knowing who the user is.
  function start(then) {
    busy = true
    run = { site: check.site, email: check.email, seen: round }
    if (account) return then()
    read("GET", "/rest/api/3/myself", "", function(reply) {
      // No Jira answers at this address.
      if (reply.status === 404) return failed({ problem: "site" })
      if (!reply.ok) return failed(reply)
      var id = Model.cleanAccountId(reply.json.accountId)
      if (!id) return failed({ problem: "reply" })
      account = { accountId: id, displayName: String(reply.json.displayName || ""), site: run.site }
      then()
    })
  }

  function searchAll() {
    search(Jira.EPIC_JQL, function(epics, allEpics) {
      search(Jira.TASK_JQL, function(tasks, allTasks) {
        askParents(Jira.missingParents(tasks), function(parents, allParents) {
          askSteps(Jira.projects(tasks), function() {
            var now = Date.now()
            var settled = function(issues) { return Edit.settle(issues, editor.edits, now) }
            var next = Jira.sync(store.data_, settled(epics), settled(Jira.withRecent(tasks, recent, now)), account, now,
              { complete: allEpics && allTasks && allParents, steps: steps, parents: settled(parents) })
            if (!Model.same(next, store.data_)) store.apply(next)
            lastSync = now
            problem = ""
            failures = 0
            wrapUp()
          })
        })
      })
    })
  }

  // Somebody else's tasks, by id, that subtasks of the user's are in. Jira
  // leaves out the ones the user may not see. Calls done(issues, complete).
  function askParents(ids, done) {
    var found = []
    function next(at) {
      if (at >= ids.length) return done(found, true)
      if (at >= 1000) return done(found, false)
      var body = { issueIdsOrKeys: ids.slice(at, at + 100), fields: Jira.FIELDS, properties: [Create.PROPERTY] }
      read("POST", "/rest/api/3/issue/bulkfetch", JSON.stringify(body), function(reply) {
        if (reply.problem === "rejected") return done(found, false)
        if (!reply.ok || !Array.isArray(reply.json.issues)) return failed(reply.ok ? { problem: "reply" } : reply)
        found = found.concat(reply.json.issues)
        next(at + 100)
      })
    }
    next(0)
  }

  // What waits to go to Jira. New tasks go first: time may wait for them.
  function wrapUp() { creator.makeTasks(sendQueue, failed) }

  // Whether a task or a worklog can go now.
  function toSend() {
    var now = Date.now()
    return account !== null && tokenState === "" && now >= pauseUntil && now >= heldUntil
      && (Create.nextToCreate(store.data_, now, account) !== null || Jira.nextToSend(store.data_, now, account) !== null)
  }

  // What's about to be sent is noted in the data first. If that can't be
  // written (the file is full), nothing goes out, and asking again at once
  // would never end: the next syncs try again.
  function hold() { heldUntil = Date.now() + 30000 }

  // Each stopped timer and new task goes to Jira right away, not at the next
  // sync. While a round is on, finish() looks for them.
  function sendNow() {
    if (!busy && state !== "off" && state !== "setup" && toSend()) start(wrapUp)
  }
  Connections {
    target: root.store
    function onData_Changed() { Qt.callLater(root.sendNow) }
  }

  // Runs job(next) once no request is out; fail(problem) if it can't be.
  function ask(job, fail) {
    if (state === "off" || state === "setup") return fail("setup")
    if (Date.now() < pauseUntil && (problem === "auth" || problem === "rate")) return fail(problem)
    jobs = jobs.concat([{ run: job, fail: fail }])
    if (!busy) start(wrapUp)
  }

  // All pages of one query, up to 21 of 100 issues. Calls done(issues,
  // complete), where complete is false when Jira has more than was read.
  function search(jql, done) {
    var issues = []
    function page(token, count) {
      var body = { jql: jql, fields: Jira.FIELDS, properties: [Create.PROPERTY], maxResults: 100 }
      if (token) body.nextPageToken = token
      read("POST", "/rest/api/3/search/jql", JSON.stringify(body), function(reply) {
        if (!reply.ok || !Array.isArray(reply.json.issues)) return failed(reply.ok ? { problem: "reply" } : reply)
        issues = issues.concat(reply.json.issues)
        var next = reply.json.nextPageToken
        var more = reply.json.isLast === false || (reply.json.isLast !== true && !!next)
        if (more && typeof next === "string" && next !== "" && count < 21) page(next, count + 1)
        else done(issues, !more)
      })
    }
    page("", 1)
  }

  // The statuses of each project, so an epic's group can show them all. The
  // sync goes on without them if Jira doesn't answer.
  function askSteps(projects, done) {
    if (Date.now() - stepsAt > 3600 * 1000) {
      steps = {}
      stepsAt = Date.now()
    }
    var missing = projects.filter(function(p) { return !steps[p] }).slice(0, 10)
    function next() {
      if (missing.length === 0) return done()
      var project = missing.shift()
      read("GET", "/rest/api/3/project/" + project + "/statuses", "", function(reply) {
        // "Not allowed" is remembered too; no answer is asked for again.
        if (reply.ok || reply.status === 403 || reply.status === 404) steps[project] = reply.ok ? Jira.projectSteps(reply.json) : {}
        else missing = []
        next()
      })
    }
    next()
  }

  // ---- status changes. The panel shows a new status once Jira has made it.

  function moving(taskId) {
    return moves.some(function(m) { return m.taskId === taskId && m.want !== null })
  }

  // want: null lists the statuses Jira offers; { status } takes the only one
  // of that kind, or asks when there are several; an offer is that one.
  function changeStatus(taskId, want) {
    if (moving(taskId)) return
    var trouble = state === "off" || state === "setup" ? "setup" : Date.now() < pauseUntil ? problem : ""
    if (trouble !== "" || want === null) change = { taskId: taskId, options: [], busy: trouble === "", problem: trouble }
    else if (change && change.taskId === taskId) change = null
    if (trouble !== "") return
    moves = moves.concat([{ taskId: taskId, want: want }])
    // Queued time goes first: Jira may take no worklogs on a closed issue.
    if (!busy) start(wrapUp)
  }

  function closeChange() { change = null }

  function nextMove() {
    var move = moves[0]
    var task = Model.find(store.data_.tasks, move.taskId)
    function end(options, trouble) {
      moves = moves.filter(function(m) { return m !== move })
      var open = change !== null && change.taskId === move.taskId
      // A list closed before it came stays closed.
      if (move.want === null && !open) return finish()
      if (move.want === null && !options && !trouble) change = null
      else if (options || trouble) change = { taskId: move.taskId, options: options || [], busy: false, problem: trouble }
      finish()
    }
    if (!task || !task.jira || !Jira.sameSource(store.data_.jiraAccount, account)) return end(null, "")
    if (Date.now() < pauseUntil) return end(null, problem)
    var path = "/rest/api/3/issue/" + task.jira.key + "/transitions"
    function trouble(reply) {
      // Not allowed on this one issue is not a refused token.
      if (reply.status === 403) return "rejected"
      if (reply.problem === "auth" || reply.problem === "rate") note(reply)
      return reply.problem
    }
    function make(option) {
      write(path, JSON.stringify({ transition: { id: option.id } }), function(reply) {
        if (!reply.ok) return end(null, trouble(reply))
        if (!stale()) {
          recent[task.jira.id] = { name: option.name, status: option.status, until: Date.now() + 30000 }
          store.apply(Jira.moved(store.data_, move.taskId, option, Date.now()))
        }
        end(null, "")
      })
    }
    if (move.want && move.want.id) return make(move.want)
    read("GET", path, "", function(reply) {
      if (!reply.ok) return end(null, trouble(reply))
      // Gone, or another issue, since it was asked.
      var now = Model.find(store.data_.tasks, move.taskId)
      if (!now || !now.jira || now.jira.id !== task.jira.id) return end(null, "")
      var options = Jira.options(reply.json.transitions, task)
      var only = move.want ? Jira.choose(options, move.want) : null
      if (only) make(only)
      else end(options, options.length === 0 ? "none" : "")
    })
  }

  // ---- worklogs: one at a time, at most 10 a round (Jira takes 20 writes
  // per issue every 2 seconds).

  function sendQueue() { sendNext(0) }

  function sendNext(count) {
    var entry = stale() ? null : Jira.nextToSend(store.data_, Date.now(), account)
    if (!entry || count >= 10) return finish()
    // An earlier try may have reached Jira without our hearing back: look
    // before posting again, so no time is ever logged twice.
    var unsure = Jira.uncertain(entry, Date.now())
    if (!store.apply(Jira.claim(store.data_, entry.id, Date.now()))) {
      hold()
      return finish()
    }
    if (!unsure) return post(entry, count)
    var at = Date.parse(entry.started)
    read("GET", "/rest/api/3/issue/" + entry.issueKey + "/worklog?startedAfter=" + (at - 60000)
      + "&startedBefore=" + (at + 60000) + "&maxResults=1000", "", function(reply) {
      if (!reply.ok) return settled(entry, reply, count)
      if (Jira.alreadyLogged(entry, reply.json.worklogs, account.accountId)) {
        store.apply(Jira.sent(store.data_, entry.id))
        return sendNext(count + 1)
      }
      // Gone from the queue meanwhile, it isn't sent.
      if (!Model.find(store.data_.pendingWorklogs, entry.id)) return sendNext(count + 1)
      post(entry, count)
    })
  }

  function post(entry, count) {
    write("/rest/api/3/issue/" + entry.issueKey + "/worklog", JSON.stringify(Jira.worklogBody(entry)), function(reply) {
      if (reply.ok) {
        store.apply(Jira.sent(store.data_, entry.id))
        return sendNext(count + 1)
      }
      settled(entry, reply, count)
    })
  }

  // A worklog Jira refused (the issue is gone, closed, or not one the user may
  // log time on) is kept for the user to see and discard; anything else is
  // tried again later. A 403 here is about the issue: the same token has just
  // read the user's name and tasks.
  function settled(entry, reply, count) {
    if (reply.problem === "rejected" || reply.status === 403) {
      store.apply(Jira.rejected(store.data_, entry.id))
      return sendNext(count + 1)
    }
    store.apply(Jira.released(store.data_, entry.id))
    failed(reply)
  }

  function finish() {
    if (moves.length > 0 && !stale()) {
      if (account) return nextMove()
      // Nobody to make them for: the round failed at the first step.
      change = { taskId: moves[0].taskId, options: [], busy: false, problem: problem }
      moves = []
    }
    if (jobs.length > 0 && !stale()) {
      var job = jobs[0]
      jobs = jobs.slice(1)
      if (account) return job.run(finish)
      job.fail(problem)
      return finish()
    }
    // One added while the last requests were out.
    if (!stale() && toSend()) return wrapUp()
    busy = false
    if (again) {
      again = false
      syncNow()
    }
  }

  function failed(reply) {
    note(reply)
    finish()
  }

  function note(reply) {
    problem = reply.problem || "reply"
    // Atlassian asks for a CAPTCHA after repeated failed logins, which stops
    // the API until you sign in on the web: wait for a new token or settings.
    if (problem === "auth") pauseUntil = Date.now() + 3600 * 1000
    // An answer that makes no sense, or too much of it, needs a wait as well.
    else if (problem !== "rejected" && problem !== "setup") {
      failures++
      var wait = reply.retryAfter > 0 ? reply.retryAfter : Math.min(600, 30 * Math.pow(2, failures - 1))
      pauseUntil = Date.now() + (wait + Math.random() * 5) * 1000
    }
  }

  // ---- the request helper

  readonly property string helper:
    "method=$1 max=$2 tokenfile=$3\n" +
    "IFS= read -r email; IFS= read -r url; IFS= read -r body\n" +
    "st=$(stat -L -c '%a %u' -- \"$tokenfile\" 2>/dev/null)\n" +
    "case \"$st\" in \"600 $(id -u)\"|\"400 $(id -u)\") ;; *) printf 'TOKEN %s|%s\\n' \"$st\" \"$(id -u)\" >&2; exit 91 ;; esac\n" +
    "tok=$(head -c 1100 -- \"$tokenfile\" | tr -d ' \\r\\n\\t')\n" +
    "case \"$tok\" in ''|*[!A-Za-z0-9_=+/.-]*) echo 'TOKEN bad' >&2; exit 92 ;; esac\n" +
    "[ ${#tok} -ge 16 ] || { echo 'TOKEN bad' >&2; exit 92; }\n" +
    "case \"$email\" in ''|*[\\\"\\\\[:space:]]*) exit 93 ;; esac\n" +
    "set -- -sS --proto =https --max-time 15 --max-filesize \"$max\" -K - -X \"$method\"" +
    " -H 'Accept: application/json' -H 'Content-Type: application/json'" +
    " -w '%{stderr}HTTP %{http_code} %header{retry-after}\\n'\n" +
    "set -o pipefail\n" +
    // printf is part of sh, so its arguments are no process's. In curl's
    // config, only backslashes and quotes need escaping inside quotes.
    "{ printf 'user = \"%s:%s\"\\n' \"$email\" \"$tok\"\n" +
    "printf '%s\\n' \"$url\" | sed 's/[\\\\\"]/\\\\&/g; s/.*/url = \"&\"/'\n" +
    "[ -z \"$body\" ] || printf '%s\\n' \"$body\" | sed 's/[\\\\\"]/\\\\&/g; s/.*/data-raw = \"&\"/'\n" +
    "} | curl \"$@\" | head -c \"$max\"\n"

  // A read whose settings changed meanwhile is dropped, and the round ends.
  // A write is always followed up: Jira may have taken it.
  function read(method, path, body, done) {
    request(method, path, body, function(reply) {
      if (stale()) finish()
      else done(reply)
    })
  }

  function write(path, body, done) { request("POST", path, body, done) }

  // Calls done({ ok, status, json, problem, retryAfter }).
  function request(method, path, body, done) {
    var url = "https://" + run.site + path
    var command = fake !== ""
      ? ["sh", fake + "/fake.sh", method]
      : ["sh", "-c", helper, "sh", method, String(maxBytes + 1), tokenPath]
    var proc = requestComponent.createObject(root, { command: command })
    if (!proc) return done({ ok: false, problem: "network" })
    proc.finished.connect(function(exitCode, out, err) {
      proc.destroy()
      done(reply(exitCode, out, err))
    })
    proc.running = true
    proc.write(run.email + "\n" + url + "\n" + body + "\n")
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

  // The settings are often checked before the data file has been read.
  Connections {
    target: root.store
    function onReadyChanged() { root.syncNow() }
  }

  Component.onCompleted: checkToken()
}

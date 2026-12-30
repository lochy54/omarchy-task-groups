import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons as Commons
import "Jira.js" as Jira
import "Model.js" as Model
import "Phone.js" as Phone

// Links phones to the tasks here. phone_link.py has the network and the
// encryption; this gives it the list, and carries out what it hears. Off until
// the user links a phone. The service's Store has the only one.
Item {
  id: root
  visible: false

  required property var store
  readonly property bool on: store.settings.phone === "On"
  readonly property bool codes: store.settings.phoneTitles === "Off"
  readonly property string configDir: (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/omarchy-task-groups"
  readonly property string keyPath: configDir + "/phone-key"
  property var relays: Phone.RELAYS

  property string key: ""
  property int connected: 0            // relays
  property double seenAt: 0            // when a phone last said something
  property string problem: ""          // "" | "failed" | "file"
  property var code: []                // the QR code: see Phone.squares()

  property var waiting: []             // commands not carried out yet: { c, since }
  property var moves: []               // statuses to ask Jira for: { id, want }
  property var asked: ({})             // tasks whose status was changed from the phone
  property var sent: ({})              // what was last left for the phone, by name
  property double sentAt: 0            // in seconds: relays keep the latest
  property double number: 0
  property bool leaving: false

  readonly property var jira: store.jira
  // What's wrong with Jira, for the phone to say.
  readonly property string bad: !jira || jira.state === "off" ? "" : jira.state === "setup" ? "setup" : jira.state === "error" ? jira.problem
    : Jira.unsendable(store.data_).length > 0 ? "refused" : ""
  readonly property var change: jira ? jira.change : null
  readonly property var choose: change && !change.busy && change.options.length > 0 && asked[change.taskId] ? { task: change.taskId, options: change.options } : null
  readonly property string trouble: change && !change.busy && change.problem !== "" && asked[change.taskId] ? change.taskId : ""

  onOnChanged: on ? readKey() : stop()
  Component.onCompleted: if (on) readKey()

  // ---- the key: 32 random bytes, in a file only the user can read

  function readKey() {
    keyReader.make = false
    keyReader.running = true
  }

  // Calls done(ok) once there's a key, and settings can be turned on.
  function link(done) {
    keyReader.done = done
    keyReader.make = true
    keyReader.running = true
  }

  Process {
    id: keyReader
    property bool make: false
    property var done: null
    command: ["sh", "-c", "umask 077\n"
      + "if [ \"$3\" = make ] && [ ! -s \"$2\" ]; then mkdir -p -- \"$1\" && head -c 32 /dev/urandom | base64 | tr '+/' '-_' | tr -d '=\\n' > \"$2.new\" && mv -f -- \"$2.new\" \"$2\" || exit 1; fi\n"
      + "head -c 64 -- \"$2\"", "sh", root.configDir, root.keyPath, make ? "make" : "read"]
    stdout: StdioCollector { id: keyText }
    onExited: function(exitCode) {
      var text = keyText.text.trim(), ok = exitCode === 0 && /^[A-Za-z0-9_-]{43}$/.test(text), then = done
      done = null
      // Nothing to read is a phone not linked, not a trouble.
      root.problem = ok || !make ? "" : "file"
      if (ok) root.key = text
      if (then) then(ok)
      root.start()
    }
  }

  // Leaves an empty list in place of the last one, so that the phones know and
  // relays no longer have it, then forgets the key.
  function unlink() {
    code = []
    waiting = []
    moves = []
    desk.end()
    if (helper.running && connected > 0) {
      leaving = true
      stamp()
      leave("rest", {})
      leave("state", { unlinked: true })
      farewell.start()
    } else forget()
  }
  Timer { id: farewell; interval: 1500; onTriggered: root.forget() }
  function forget() {
    leaving = false
    key = ""
    seenAt = 0
    stop()
    Quickshell.execDetached(["rm", "-f", "--", keyPath])
  }

  // ---- the helper

  function start() {
    if (on && key !== "" && !helper.running && !again.running) helper.running = true
  }
  function stop() {
    again.stop()
    code = []
    helper.running = false
  }

  Process {
    id: helper
    command: ["/usr/bin/python3", "-IB", decodeURIComponent(String(Qt.resolvedUrl("phone_link.py")).replace(/^file:\/\//, ""))]
    stdinEnabled: true
    onStarted: {
      root.connected = 0
      root.sent = ({})
      write(JSON.stringify({ seed: root.key, relays: root.relays }) + "\n")
      root.publish()
    }
    stdout: SplitParser { onRead: function(line) { root.heard(line) } }
    onExited: {
      root.connected = 0
      if (!root.on || root.key === "") return
      root.problem = "failed"
      again.start()
    }
  }
  Timer { id: again; interval: 10000; onTriggered: root.start() }

  function heard(line) {
    var m
    try { m = JSON.parse(line) } catch (e) { return }
    if (m.relays !== undefined) {
      connected = m.relays
      if (connected > 0) problem = ""
    }
    if (m.seen || m.command) seenAt = Date.now()
    if (m.talk && !leaving) return desk.heard(m.talk)
    var c = Phone.clean(m.command)
    if (!c || leaving) return
    if (Phone.known(store.data_, c.id)) return
    waiting = waiting.concat([{ c: c, since: Date.now() }]).slice(-500)
    // The ones pressed before it may be right behind.
    if (!settle.running && !full.running) settle.start()
  }

  Timer { id: settle; interval: 150; onTriggered: root.carryOut() }
  Timer { id: full; interval: 10000; onTriggered: root.carryOut() }

  function carryOut() {
    while (store.ready && !store.readOnly && !leaving) {
      var i = Phone.next(store.data_, waiting, Date.now())
      if (i < 0) break
      var c = waiting[i].c
      var done = Phone.take(store.data_, c, Date.now(), choose)
      // No room for it: not confirmed, and tried again in a while.
      if (done.how !== "" && !store.apply(done.data)) {
        full.start()
        return
      }
      waiting = waiting.filter(function(w, k) { return k !== i })
      if (done.move) {
        var next = Object.assign({}, asked)
        next[done.move.id] = true
        asked = next
        moves = moves.concat([done.move])
      }
    }
    if (waiting.length > 0) settle.restart()
    askJira()
  }

  // Once Jira can be asked, one at a time, in order.
  function askJira() {
    if (moves.length === 0 || !jira) return
    if (jira.state === "off" || jira.state === "setup") {
      moves = []
      return
    }
    if (jira.state !== "ok" || jira.moving(moves[0].id)) return
    var move = moves[0], task = Model.find(store.data_.tasks, move.id)
    moves = moves.slice(1)
    if (task && task.jira && (move.want.id || task.status !== move.want.status)) jira.changeStatus(move.id, move.want)
    if (moves.length > 0) Qt.callLater(askJira)
  }
  Connections {
    target: root.jira
    function onStateChanged() { root.askJira() }
    function onBusyChanged() { root.askJira() }
  }

  // ---- the list for the phone, left again when what it shows changes

  function colors() {
    var out = {}
    store.data_.groups.forEach(function(g) {
      var a = Commons.Color.accent
      out[g.id] = String(Qt.hsla((Math.max(0, a.hslHue) + 0.12 + g.slot * 0.382) % 1, 0.65, 0.72, 1))
    })
    return out
  }

  // Only what's saved: a command is confirmed by the list that has it, and
  // from then on the phone forgets it.
  function publish() {
    if (!helper.running || leaving || !store.ready || store.dirty || store.readOnly) return
    var how = { codes: codes, colors: colors(), types: jira ? jira.creator.types : {}, choose: choose, trouble: trouble, bad: bad }
    var list = Phone.view(store.data_, how), rest = Phone.rest(store.data_, how)
    var text = JSON.stringify(list), more = JSON.stringify(rest)
    if (text === sent.state && more === sent.rest) return
    if (Date.now() < sentAt * 1000 + 1000) return soon.start()
    stamp()
    // The list says which of the rest goes with it.
    if (more !== sent.rest) restNumber = leave("rest", rest)
    leave("state", Object.assign({ rest: restNumber }, list))
    sent = { state: text, rest: more }
  }
  property double restNumber: 0
  function stamp() { sentAt = Math.max(Math.floor(Date.now() / 1000), sentAt + 1) }
  function leave(name, list) {
    number = Math.max(Date.now(), number + 1)
    helper.write(JSON.stringify({ name: name, state: Object.assign({ n: number, at: Date.now() }, list), at: sentAt }) + "\n")
    return number
  }
  // To the phones that are open now, and to nobody later.
  function say(message) { if (helper.running && !leaving) helper.write(JSON.stringify({ say: message }) + "\n") }
  PhoneDesk { id: desk; phone: root }
  Timer { id: soon; interval: 300; onTriggered: root.publish() }
  function later() { if (helper.running && !soon.running) soon.start() }

  Connections {
    target: root.store
    function onData_Changed() { root.later() }
    function onDirtyChanged() { root.later() }
    function onReadyChanged() { root.carryOut(); root.later() }
  }
  onCodesChanged: later()
  onChooseChanged: later()
  onTroubleChanged: later()
  onBadChanged: later()
  // Relays drop it after four weeks.
  Timer {
    interval: 86400000
    repeat: true
    running: helper.running
    onTriggered: { root.sent = ({}); root.publish() }
  }

  // The types to pick from for a new task in an epic.
  readonly property string projects: {
    var seen = {}
    if (on && jira && jira.state === "ok") {
      store.data_.groups.forEach(function(g) { if (g.jira) seen[Phone.project(g.jira.key)] = true })
      var usual = Model.usualProject(store.data_)
      if (usual) seen[usual] = true
    }
    return Object.keys(seen).slice(0, 10).join(" ")
  }
  onProjectsChanged: if (projects !== "") projects.split(" ").forEach(function(p) { jira.creator.needTypes(p) })
  Connections {
    target: root.jira ? root.jira.creator : null
    function onTypesChanged() { root.later() }
  }

  // ---- the code to scan. The link holds the key, so it goes over stdin.

  function showCode() { if (key !== "") drawer.running = true }
  function hideCode() { code = [] }

  Process {
    id: drawer
    command: ["qrencode", "-t", "ASCII", "-m", "3", "-o", "-"]
    stdinEnabled: true
    onStarted: {
      write(Phone.PAGE + "#" + root.key)
      stdinEnabled = false
    }
    onExited: stdinEnabled = true
    stdout: StdioCollector { onStreamFinished: root.code = Phone.squares(text) }
  }
}

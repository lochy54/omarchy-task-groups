import QtQuick
import "Model.js" as Model
import "Create.js" as Create
import "Edit.js" as Edit
import "Jira.js" as Jira

// Changes and deletes issues in Jira, for Jira.qml: its requests go out one at
// a time with the rest. The panel shows a change once Jira has made it. Every
// request names the issue by its id, which never becomes another's.
Item {
  id: root
  visible: false

  required property var jira
  readonly property var store: jira.store
  property var creator: jira.creator
  property var main: root            // whose edits count: see there

  // New titles on their way, by group or task id: { title, busy, problem, detail }.
  property var titles: ({})
  // The deletion being asked about: { id, about, busy, going, sent, news,
  // problem, detail }. about: see Edit.about(), null until Jira has said. going:
  // the request is on its way. sent: an earlier one got no answer. news:
  // something changed since the question.
  property var removal: null
  // The issue open in the form: { id, form, busy, problem, detail }. form: see
  // Edit.formOf(), null until it's there.
  property var editing: null
  signal edited(string id)

  // What Jira's search may not know yet: see Edit.settle(). The main one's has
  // what every one of these changed.
  property var edits: ({ titles: {}, types: {}, gone: {} })

  function reset() {
    titles = {}
    removal = null
    editing = null
    edits = { titles: {}, types: {}, gone: {} }
  }

  function issueOf(id) {
    return Jira.sameSource(store.data_.jiraAccount, jira.account) ? Edit.issueOf(store.data_, id) : null
  }

  // "Not allowed" is about this issue, not a refused token.
  function trouble(reply) {
    if (reply.status === 403) return "denied"
    if (reply.status === 404) return "gone"
    if (["auth", "rate", "server", "network"].indexOf(reply.problem) >= 0) jira.note(reply)
    return reply.problem || "reply"
  }

  // ---- titles

  function setTitle(id, value) {
    var all = Object.assign({}, titles)
    if (value) all[id] = value
    else delete all[id]
    titles = all
  }

  function retitle(id, text) {
    var issue = Edit.issueOf(store.data_, id), title = Edit.cleanTitle(text)
    if (!issue || title === "" || title === issue.title) return setTitle(id, null)
    var mine = { title: title, busy: true, problem: "", detail: "" }
    setTitle(id, mine)
    function fail(problem, detail) {
      if (titles[id] === mine) setTitle(id, { title: title, busy: false, problem: problem, detail: detail })
    }
    jira.ask(function(next) {
      var now = root.issueOf(id)
      // Another title was typed meanwhile, or it's gone.
      if (titles[id] !== mine || !now) {
        if (titles[id] === mine) setTitle(id, null)
        return next()
      }
      jira.request("PUT", "/rest/api/3/issue/" + now.id, JSON.stringify({ fields: { summary: title } }), function(reply) {
        if (reply.ok && !jira.stale()) {
          keepTitle(id, now.id, title)
          if (titles[id] === mine) setTitle(id, null)
        } else if (!reply.ok) fail(trouble(reply), Create.reason(reply.json))
        next()
      })
    }, function(why) { fail(why, "") })
  }

  function keepTitle(id, issueId, title) {
    main.edits.titles[issueId] = { title: title, until: Date.now() + 60000 }
    store.apply(Edit.renamed(store.data_, id, title))
  }

  // ---- the form

  function open(id) {
    var mine = { id: id, form: null, busy: true, problem: "", detail: "" }
    editing = mine
    function fail(problem, detail) {
      if (editing === mine) editing = { id: id, form: null, busy: false, problem: problem, detail: detail }
    }
    jira.ask(function(next) {
      var now = root.issueOf(id)
      if (editing !== mine) return next()
      if (!now) {
        fail("gone", "")
        return next()
      }
      jira.read("GET", "/rest/api/3/issue/" + now.id + "?expand=editmeta", "", function(reply) {
        var form = reply.ok ? Edit.formOf(reply.json) : null
        if (!reply.ok) fail(trouble(reply), Create.reason(reply.json))
        else if (!form) fail("denied", "")
        else if (editing === mine) editing = { id: id, form: form, busy: false, problem: "", detail: "" }
        next()
      })
    }, function(why) { fail(why, "") })
    var issue = Edit.issueOf(store.data_, id)
    if (!issue) return
    creator.loadPeople(Jira.project(issue.key))
    if (!issue.epic) creator.needTypes(Jira.project(issue.key))
  }

  function close() { editing = null }

  // now: { name, assignee, values, type }. target: what Jira asks for that type,
  // when it's another one: see Create.meta().
  function save(now, target) {
    if (!editing || !editing.form || editing.busy) return
    var id = editing.id, form = editing.form, plan = Edit.plan(form, target, now), fields = plan.fields
    var nothing = Object.keys(fields).length === 0
    if (nothing && !plan.move) {
      editing = null
      return edited(id)
    }
    var mine = { id: id, form: form, busy: true, problem: "", detail: "" }
    editing = mine
    function fail(problem, detail) {
      if (editing === mine) editing = { id: id, form: form, busy: false, problem: problem, detail: detail }
    }
    function saved() {
      // Whose it is decides what the panel shows, and a new type may have
      // started it over.
      if (fields.assignee !== undefined || now.type !== form.type) jira.again = true
      if (editing !== mine) return
      editing = null
      edited(id)
    }
    jira.ask(function(next) {
      var issue = root.issueOf(id)
      // Closed before it went out: called off.
      if (editing !== mine) return next()
      if (!issue) {
        fail("gone", "")
        return next()
      }
      // Asked right before each request that changes something: what was read
      // for it took time, and meanwhile the user may have called it off, or the
      // task may have gone or become another issue.
      function wanted() {
        if (editing !== mine) return false
        var there = root.issueOf(id)
        if (there && Edit.stays(there, issue)) return true
        fail("gone", "")
        return false
      }
      function put() {
        if (!wanted()) return next()
        jira.request("PUT", "/rest/api/3/issue/" + issue.id, JSON.stringify({ fields: fields }), function(reply) {
          if (!reply.ok) fail(trouble(reply), Create.reason(reply.json))
          else if (!jira.stale()) {
            if (fields.summary) keepTitle(id, issue.id, fields.summary)
            if (fields.issuetype) keepType(id, issue.id, Model.find(form.swaps, now.type))
            if (plan.move) {
              // The rest is saved by now, even if the move is called off.
              jira.again = true
              return move(id, issue, plan.move, wanted, fail, saved, next)
            }
            saved()
          }
          next()
        })
      }
      if (!plan.move) return put()
      // Asked first, so that the rest isn't saved without the type.
      jira.read("GET", "/rest/api/3/mypermissions?issueId=" + issue.id + "&permissions=MOVE_ISSUES,BULK_CHANGE", "", function(reply) {
        var may = reply.ok ? reply.json.permissions || {} : {}
        function has(name) { return !!may[name] && may[name].havePermission === true }
        if (!reply.ok) fail(trouble(reply), Create.reason(reply.json))
        else if (!has("MOVE_ISSUES") || !has("BULK_CHANGE")) fail("move", "")
        else return nothing ? move(id, issue, plan.move, wanted, fail, saved, next) : put()
        next()
      })
    }, function(why) { fail(why, "") })
  }

  // Moves an issue to a type Jira doesn't change it to in an edit. Jira queues
  // the move, so its end is waited for, at most a minute. wanted() says whether
  // it may still be sent.
  function move(id, issue, to, wanted, fail, saved, next) {
    var project = Jira.project(issue.key), path = "/rest/api/3/issue/" + issue.id + "?fields=issuetype,parent"
    function end(problem, detail) {
      if (problem === "unsure") jira.again = true
      fail(problem, detail)
      next()
    }
    // No answer to a request that changes something: it may have gone through.
    function lost(reply) { return ["network", "server", "reply", "large"].indexOf(reply.problem) >= 0 }
    if (!wanted()) return next()
    jira.read("GET", path, "", function(reply) {
      if (!wanted()) return next()
      if (!reply.ok) return end(trouble(reply), Create.reason(reply.json))
      if (!Edit.stays(reply.json, issue)) return end("gone", "")
      var parent = reply.json.fields && reply.json.fields.parent, tries = 0
      var body = Edit.moveBody(project, { id: issue.id, parent: parent && Model.JIRA_ID.test(parent.id) ? parent.id : "" }, to)
      jira.request("POST", "/rest/api/3/bulk/issues/move", JSON.stringify(body), function(reply) {
        if (jira.stale()) return next()
        if (!reply.ok) return end(lost(reply) ? "unsure" : reply.problem === "rejected" ? "notMoved" : trouble(reply), Create.reason(reply.json))
        var task = String(reply.json.taskId)
        if (!/^[A-Za-z0-9-]{1,64}$/.test(task)) return end("unsure", "")
        function look() {
          if (jira.stale()) return next()
          jira.read("GET", "/rest/api/3/bulk/queue/" + task, "", function(reply) {
            var went = reply.ok ? Edit.moved(reply.json, issue.id) : null
            if (went && !went.ok) return end("notMoved", went.detail)
            if (went) return check()
            if (++tries >= 40) return end("unsure", "")
            pause.then = look
            pause.start()
          })
        }
        look()
      })
      // The type it has now is what counts.
      function check() {
        jira.read("GET", path, "", function(reply) {
          var type = reply.ok && reply.json.fields ? reply.json.fields.issuetype : null
          if (!type || String(type.id) !== to.type) return end("unsure", "")
          keepType(id, issue.id, type)
          saved()
          next()
        })
      }
    })
  }
  Timer {
    id: pause
    property var then: null
    interval: 1500
    onTriggered: then()
  }

  function keepType(id, issueId, type) {
    main.edits.types[issueId] = { type: type, until: Date.now() + 60000 }
    store.apply(Edit.retyped(store.data_, id, type))
  }

  // ---- deleting: Jira says first what would go, and whether the user may

  function askDelete(id) {
    if (removal && removal.going) return
    var mine = { id: id, about: null, busy: true, going: false, sent: false, news: false, problem: "", detail: "" }
    removal = mine
    jira.ask(function(next) { look(mine, next, function(issue, about) {
      if (issue) removal = Object.assign({}, mine, { about: about, busy: false })
      next()
    }) }, function(why) { failed(mine, why, "") })
  }

  function failed(mine, problem, detail) {
    if (removal === mine) removal = Object.assign({}, mine, { busy: false, going: false, problem: problem, detail: detail })
  }

  // Calls done(issue, about), or done(null) if there's nothing left to ask.
  function look(mine, next, done) {
    var issue = root.issueOf(mine.id)
    if (removal !== mine) return next()
    if (!issue) {
      removal = null
      return next()
    }
    jira.read("GET", "/rest/api/3/issue/" + issue.id + "?fields=summary,subtasks,timespent,aggregatetimespent,assignee", "", function(reply) {
      if (removal !== mine) return next()
      if (reply.status === 404) {
        gone(mine, issue)
        return next()
      }
      if (!reply.ok || String(reply.json.id) !== issue.id) {
        failed(mine, reply.ok ? "reply" : trouble(reply), Create.reason(reply.json))
        return next()
      }
      var about = Edit.about(reply.json, jira.account)
      jira.read("GET", "/rest/api/3/mypermissions?issueId=" + issue.id + "&permissions=DELETE_ISSUES", "", function(reply) {
        if (removal !== mine) return next()
        var may = reply.ok && reply.json.permissions ? reply.json.permissions.DELETE_ISSUES : null
        if (!reply.ok) failed(mine, trouble(reply), Create.reason(reply.json))
        else if (!may || may.havePermission !== true) failed(mine, "denied", "")
        else return done(issue, about)
        next()
      })
    })
  }

  // The user has read the question and said yes to it.
  function confirmDelete() {
    if (!removal || !removal.about || removal.busy) return
    var told = removal.about
    var mine = Object.assign({}, removal, { busy: true, news: false, problem: "", detail: "" })
    removal = mine
    jira.ask(function(next) { look(mine, next, function(issue, about) {
      // More would go than the user was told: ask again.
      if (!Edit.sameAbout(told, about)) {
        removal = Object.assign({}, mine, { about: about, busy: false, news: true })
        return next()
      }
      // An epic's tasks aren't its subtasks, and are never deleted with it.
      var along = about.subtasks.length > 0 && !issue.epic
      mine = Object.assign({}, mine, { about: about, going: true })
      removal = mine
      jira.request("DELETE", "/rest/api/3/issue/" + issue.id + "?deleteSubtasks=" + along, "", function(reply) {
        if (reply.ok || reply.status === 404) gone(Object.assign(mine, { sent: true }), issue)
        else {
          var unsure = ["network", "server", "reply", "large"].indexOf(reply.problem) >= 0
          var why = trouble(reply)
          if (unsure) mine.sent = true
          failed(mine, unsure ? "unsure" : why, Create.reason(reply.json))
        }
        next()
      })
    }) }, function(why) { failed(mine, why, "") })
  }

  // Not once the request is on its way.
  function cancelDelete() {
    if (removal && !removal.going) removal = null
  }

  // Jira doesn't have it any more. Time not sent yet goes too only if it was
  // deleted from here: otherwise it may just be out of the user's sight.
  function gone(mine, issue) {
    if (removal === mine) removal = null
    if (jira.stale()) return
    main.edits.gone[issue.id] = Date.now() + 5 * 60000
    store.apply(Edit.deleted(store.data_, mine.id, Date.now(), mine.sent))
  }
}

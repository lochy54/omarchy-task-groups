import QtQuick
import "Model.js" as Model
import "Create.js" as Create
import "Jira.js" as Jira

// Makes epics and tasks in Jira, for Jira.qml: its requests go out one at a
// time with the rest, never two for the same thing. The form for a new epic
// reads its choices and progress here.
Item {
  id: root
  visible: false

  required property var jira
  readonly property var store: jira.store

  property var projects: []          // { value, label }, for menus
  property var people: ({})          // the same, by project
  property var metas: ({})           // Create.meta() by "<project>/epic", "/task" or "/subtask", then "/<type>" when one was picked
  property var types: ({})           // Create.types() by "<project>/task" or "/subtask"
  property var typesAt: ({})         // when each project's were read
  property var metasAt: ({})         // when each was read
  property var words: ({})           // Create.suggested() by wordsKey()
  property var wordsAt: ({})         // when each was read
  property var answers: ({})         // what was last filled in for a task, the same way: a start for the next
  property var reading: ({})         // what the form has asked for and waits for
  property int waiting: 0            // reads for the form still to come
  property bool creating: false
  property string problem: ""        // a key under create.error
  property string detail: ""         // what Jira said about it
  // The epic being made keeps its mark until it's there, so trying again
  // after no answer can find it instead of making another.
  property string epicId: ""
  property double epicTriedAt: 0
  property int epicTurn: 0           // goes up when one is called off
  property bool epicSent: false      // too late for that

  function reset() {
    epicTurn++
    epicSent = false
    projects = []
    people = {}
    metas = {}
    metasAt = {}
    words = {}
    wordsAt = {}
    answers = {}
    types = {}
    typesAt = {}
    reading = {}
    waiting = 0
    creating = false
    problem = ""
    detail = ""
    epicId = ""
    epicTriedAt = 0
  }

  // The same again changes nothing: the form being filled in stays as it is.
  function remember(name, key, value) {
    if (Model.same(root[name][key], value)) return
    var all = Object.assign({}, root[name])
    all[key] = value
    root[name] = all
  }

  // "Not allowed" is about this project, not a refused token.
  function trouble(reply) {
    if (reply.status === 403 || reply.status === 404) return "rejected"
    return reply.problem || "reply"
  }

  // Slows everything down when that is what the problem asks for.
  function backOff(reply) {
    if (reply.status !== 403 && ["auth", "rate", "server", "network"].indexOf(reply.problem) >= 0) jira.note(reply)
  }

  // ---- what the form offers. Jira is asked each time a form opens, as fields,
  // choices and people change there; what it said last time shows meanwhile.

  function load(what, job) {
    if (reading[what]) return
    reading[what] = true
    waiting++
    var round = jira.round
    function done(reply) {
      if (round !== jira.round) return
      waiting--
      delete reading[what]
      if (!reply) return
      problem = trouble(reply)
      detail = Create.reason(reply.json)
      backOff(reply)
    }
    jira.ask(function(next) {
      job(function(reply) {
        done(reply)
        next()
      })
    }, function(why) { done({ problem: why }) })
  }

  function loadProjects() {
    problem = ""
    detail = ""
    load("projects", function(done) {
      function page(at, found) {
        jira.read("GET", "/rest/api/3/project/search?action=create&orderBy=name&maxResults=100&startAt=" + at, "", function(reply) {
          if (!reply.ok) return done(reply)
          var values = Array.isArray(reply.json.values) ? reply.json.values : []
          found = found.concat(values)
          if (reply.json.isLast === false && values.length > 0 && found.length < 500) return page(at + values.length, found)
          var now = Create.projects(found)
          if (!Model.same(now, projects)) projects = now
          done(projects.length > 0 ? null : { problem: "projects" })
        })
      }
      page(0, [])
    })
  }

  function loadProject(project) {
    problem = ""
    detail = ""
    loadMeta(project, "epic", "")
    loadPeople(project)
  }

  function metaKey(project, kind, type) { return project + "/" + kind + (type ? "/" + type : "") }

  function loadMeta(project, kind, type) {
    load(metaKey(project, kind, type), function(done) { readMeta(project, kind, type, function(meta, reply) { done(meta ? null : reply) }) })
  }

  function loadPeople(project) {
    load(project + " people", function(done) {
      // Without the list, an epic can still be the user's own.
      function page(at, found) {
        jira.read("GET", "/rest/api/3/user/assignable/search?project=" + project + "&maxResults=200&startAt=" + at, "", function(reply) {
          if (!reply.ok && people[project]) return done(null)
          var users = reply.ok && Array.isArray(reply.json) ? reply.json : []
          found = found.concat(users)
          if (users.length > 0 && at < 800) return page(at + 200, found)
          remember("people", project, Create.people(found, jira.account))
          done(null)
        })
      }
      page(0, [])
    })
  }

  // For a new task, or one Jira wants more about. Those are drawn again and
  // again, so not each time.
  function needTaskMeta(project, kind, type) {
    var key = metaKey(project, kind, type)
    if (!metas[key] || Date.now() - metasAt[key] > 60000) loadMeta(project, kind, type)
    if (!people[project]) loadPeople(project)
  }

  // The types of a project, for the choice of one. They seldom change.
  function needTypes(project) {
    if (typesAt[project] && Date.now() - typesAt[project] < 5 * 60000) return
    load(project + " types", function(done) {
      jira.read("GET", "/rest/api/3/issue/createmeta/" + project + "/issuetypes?maxResults=100", "", function(reply) {
        if (reply.ok) keepTypes(project, reply.json)
        done(reply.ok ? null : reply)
      })
    })
  }

  // The words a field such as labels has had, starting with what's typed: Jira
  // tells a few at a time. Without them, any can still be typed.
  function wordsKey(field, typed) { return field + "/" + typed.toLowerCase() }
  function needWords(field, typed) {
    var key = wordsKey(field, typed), custom = /^customfield_(\d+)$/.exec(field)
    if (words[key] && Date.now() - wordsAt[key] < 60000) return
    load("words " + key, function(done) {
      jira.read("GET", "/rest/api/3/jql/autocompletedata/suggestions?fieldName=" + encodeURIComponent(custom ? "cf[" + custom[1] + "]" : field) + "&fieldValue=" + encodeURIComponent(typed), "", function(reply) {
        if (reply.ok) wordsAt[key] = Date.now()
        else backOff(reply)
        if (reply.ok || !words[key]) remember("words", key, reply.ok ? Create.suggested(reply.json) : [])
        done(null)
      })
    })
  }

  function keepTypes(project, json) {
    var list = json.issueTypes || json.values
    typesAt[project] = Date.now()
    remember("types", project + "/task", Create.types(list, "task"))
    remember("types", project + "/subtask", Create.types(list, "subtask"))
    return list
  }

  // What was read last, or else what Jira says now.
  function askMeta(project, kind, type, done) {
    var known = metas[metaKey(project, kind, type)]
    if (known) done(known, null)
    else readMeta(project, kind, type, done)
  }

  // kind: "epic", "task" or "subtask". wanted: the id of a type of that kind,
  // or "" for the usual one. Calls done(meta) or done(null, reply).
  function readMeta(project, kind, wanted, done) {
    var key = metaKey(project, kind, wanted)
    var path = "/rest/api/3/issue/createmeta/" + project + "/issuetypes"
    jira.read("GET", path + "?maxResults=100", "", function(reply) {
      if (!reply.ok) return done(null, reply)
      var list = keepTypes(project, reply.json)
      var made = wanted ? Model.find(Create.types(list, kind), wanted) : null
      var type = !wanted ? Create.issueType(list, kind) : made ? wanted : ""
      if (type === "") return done(null, { problem: "type" })
      jira.read("GET", path + "/" + type + "?maxResults=200", "", function(reply) {
        if (!reply.ok) return done(null, reply)
        metasAt[key] = Date.now()
        var meta = Create.meta(type, reply.json.fields || reply.json.values)
        meta.made = made || Model.find(Create.types(list, kind), type)
        remember("metas", key, meta)
        done(metas[key], null)
      })
    })
  }

  // ---- making one

  // order() says what to make, see Create.issueBody(), or null if it isn't
  // wanted any more: it's asked again right before the request goes out, as
  // things can change while Jira answers another, then with last true. look:
  // whether an earlier try may have made it. Calls done(issue) or
  // done(null, reply).
  function make(meta, order, look, done) {
    var what = order(false)
    if (!what) return done(null, { problem: "gone" })
    function post() {
      what = order(true)
      if (!what) return done(null, { problem: "gone" })
      jira.request("POST", "/rest/api/3/issue", JSON.stringify(Create.issueBody(meta, what)), function(reply) {
        if (!reply.ok) return done(null, reply)
        var issue = { id: String(reply.json.id), key: String(reply.json.key), type: meta.made }
        if (!Model.JIRA_ID.test(issue.id) || !Model.JIRA_KEY.test(issue.key)) return done(null, { problem: "reply" })
        if (meta.assignee || !what.assignee) return done(issue, null)
        // The create screen doesn't ask who it's for, so say it after.
        jira.request("PUT", "/rest/api/3/issue/" + issue.key + "/assignee", JSON.stringify({ accountId: what.assignee }), function() { done(issue, null) })
      })
    }
    if (!look) return post()
    var body = { jql: 'project = "' + what.project + '" AND creator = currentUser() AND created >= -14d ORDER BY created DESC',
      fields: Jira.FIELDS, properties: [Create.PROPERTY], maxResults: 100 }
    jira.read("POST", "/rest/api/3/search/jql", JSON.stringify(body), function(reply) {
      if (!reply.ok) return done(null, reply)
      var found = Create.findMade(reply.json.issues, what.id)
      if (found) done({ id: String(found.id), key: found.key, type: meta.made }, null)
      else post()
    })
  }

  // form: { name, project, assignee, values }. Calls done(groupId) once the
  // epic is in Jira.
  function createEpic(form, done) {
    if (creating) return
    problem = ""
    detail = ""
    // A search needs a moment to know about an epic that got no answer.
    if (epicTriedAt > 0 && Date.now() - epicTriedAt < 20000) {
      problem = "unsure"
      return
    }
    creating = true
    epicSent = false
    var turn = epicTurn
    if (epicId === "") epicId = Model.newId()
    var round = jira.round
    function wanted() { return round === jira.round && turn === epicTurn }
    function fail(reply) {
      if (!wanted()) return
      creating = false
      // No answer: it may be there. Anything else says it isn't.
      var unsure = reply.sent === true && (reply.problem === "network" || reply.problem === "server" || reply.problem === "reply" || reply.problem === "large")
      if (unsure) epicTriedAt = Date.now()
      problem = unsure ? "unsure" : trouble(reply)
      detail = Create.reason(reply.json)
      backOff(reply)
      // The form may have changed in Jira while it was being filled in.
      if (problem === "rejected") loadMeta(form.project, "epic", "")
    }
    jira.ask(function(next) {
      if (!wanted()) return next()
      askMeta(form.project, "epic", "", function(meta, reply) {
        if (!meta) {
          fail(reply)
          return next()
        }
        var account = jira.account
        var id = epicId, look = epicTriedAt > 0
        function order(last) {
          if (last && wanted()) epicSent = true
          return wanted() ? { id: id, project: form.project, summary: form.name, assignee: form.assignee, values: form.values } : null
        }
        make(meta, order, look, function(issue, reply) {
          if (!issue) {
            fail(Object.assign({ sent: epicSent || look }, reply))
            return next()
          }
          if (wanted()) {
            epicId = ""
            epicTriedAt = 0
            creating = false
            store.apply(Create.addEpic(store.data_, issue, form.name, form.values, account, form.assignee === account.accountId, Date.now()))
            done("jira-" + issue.id)
          }
          next()
        })
      })
    }, function(why) { fail({ problem: why }) })
  }

  // Calls off an epic whose request hasn't gone out.
  function cancelEpic() {
    if (!creating || epicSent) return
    epicTurn++
    creating = false
  }

  // Makes the tasks waiting for it, at most 10 a round, then calls done().
  // stop(reply) ends the round instead: Jira can't be asked now.
  function makeTasks(done, stop) {
    function next(count) {
      var task = jira.stale() || count >= 10 ? null : Create.nextToCreate(store.data_, Date.now(), jira.account)
      if (!task) return done()
      var first = Create.order(store.data_, task.id, jira.account)
      if (!first) {
        jira.hold()
        return done()
      }
      // The user can delete, move or rename it while Jira is being asked. In
      // another place it's another request, which starts over.
      function order() {
        var now = Create.order(store.data_, task.id, jira.account)
        return now && now.parent === first.parent && now.project === first.project && now.kind === first.kind && now.type === first.type ? now : null
      }
      function refuse(why, detail) {
        if (store.apply(Create.refused(store.data_, task.id, why, detail))) return next(count + 1)
        jira.hold()
        done()
      }
      function failed(reply) {
        var why = trouble(reply)
        if (!order() && (why === "gone" || why === "rejected" || why === "type")) return next(count + 1)
        if (why === "rejected" || why === "type") return refuse(why, Create.reason(reply.json))
        stop(reply)
      }
      // Why it can't be made as it is: [problem, detail], or null.
      function lacks(meta, now) {
        if (meta.blocked.length > 0) return ["rejected", meta.blocked.join(", ")]
        return Create.wrong(meta.fields, now.values).some(function(id) { return Model.find(meta.fields, id).required }) ? ["fields", ""] : null
      }
      // What was read earlier may not be what Jira wants now, so before the
      // task is turned down, it's read again. Calls then(why).
      var known = !!metas[metaKey(first.project, first.kind, first.type)]
      function recheck(why, then) {
        if (!known) return then(why)
        known = false
        readMeta(first.project, first.kind, first.type, function(meta, reply) {
          var now = order()
          if (!meta) failed(reply)
          else if (!now) next(count + 1)
          else then(lacks(meta, now), meta)
        })
      }
      askMeta(first.project, first.kind, first.type, function(meta, reply) {
        if (!meta) return failed(reply)
        var now = order()
        if (!now) return next(count + 1)
        var why = lacks(meta, now)
        if (why) recheck(why, function(why, fresh) {
          if (why) refuse(why[0], why[1])
          else send(fresh)
        })
        else send(meta)
      })
      function send(meta) {
        var look = Model.find(store.data_.tasks, task.id).create.attempts > 0
        if (!store.apply(Create.claimed(store.data_, task.id, Date.now()))) {
          jira.hold()
          return done()
        }
        make(meta, order, look, function(issue, reply) {
          if (!issue && trouble(reply) === "rejected" && order()) return recheck(null, function(why) {
            if (why) refuse(why[0], why[1])
            else failed(reply)
          })
          if (!issue) return failed(reply)
          store.apply(Create.made(store.data_, task.id, issue, jira.account || { site: jira.run.site, accountId: task.create.accountId }, Date.now()))
          settle(task.id, issue, function() { next(count + 1) })
        })
      }
    }
    next(0)
  }

  // The status Jira starts it in, and the one it has here if that's another.
  function settle(taskId, issue, done) {
    jira.read("GET", "/rest/api/3/issue/" + issue.key + "?fields=status", "", function(reply) {
      var task = Model.find(store.data_.tasks, taskId)
      if (reply.ok && task && task.jira && reply.json.fields && reply.json.fields.status) {
        var here = task.status
        var step = { name: Jira.stepName(reply.json.fields), status: Jira.statusOf(reply.json.fields) }
        store.apply(Jira.moved(store.data_, taskId, step, Date.now()))
        if (here !== step.status) jira.changeStatus(taskId, { status: here })
      }
      done()
    })
  }
}

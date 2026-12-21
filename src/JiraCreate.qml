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
  property var metas: ({})           // Create.meta() by "<project>/epic", "/task" or "/subtask"
  property int waiting: 0            // reads for the form still to come
  property bool creating: false
  property string problem: ""        // a key under create.error
  property string detail: ""         // what Jira said about it
  // The epic being made keeps its mark until it's there, so trying again
  // after no answer can find it instead of making another.
  property string epicId: ""
  property double epicTriedAt: 0

  function reset() {
    projects = []
    people = {}
    metas = {}
    waiting = 0
    creating = false
    problem = ""
    detail = ""
    epicId = ""
    epicTriedAt = 0
  }

  function remember(name, key, value) {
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

  // ---- what the form offers

  function load(job) {
    waiting++
    var round = jira.round
    function done(reply) {
      if (round !== jira.round) return
      waiting--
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
    if (projects.length > 0) return
    load(function(done) {
      function page(at, found) {
        jira.read("GET", "/rest/api/3/project/search?action=create&orderBy=name&maxResults=100&startAt=" + at, "", function(reply) {
          if (!reply.ok) return done(reply)
          var values = Array.isArray(reply.json.values) ? reply.json.values : []
          found = found.concat(values)
          if (reply.json.isLast === false && values.length > 0 && found.length < 500) return page(at + values.length, found)
          projects = Create.projects(found)
          done(projects.length > 0 ? null : { problem: "projects" })
        })
      }
      page(0, [])
    })
  }

  function loadProject(project) {
    problem = ""
    detail = ""
    if (!metas[project + "/epic"]) load(function(done) { askMeta(project, "epic", function(meta, reply) { done(meta ? null : reply) }) })
    if (!people[project]) load(function(done) {
      // Without the list, an epic can still be the user's own.
      function page(at, found) {
        jira.read("GET", "/rest/api/3/user/assignable/search?project=" + project + "&maxResults=200&startAt=" + at, "", function(reply) {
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

  // For a task Jira wants more about, asked again after a restart.
  function needTaskMeta(project, kind) {
    if (!metas[project + "/" + kind]) load(function(done) { askMeta(project, kind, function(meta, reply) { done(meta ? null : reply) }) })
  }

  // kind: "epic", "task" or "subtask". Calls done(meta) or done(null, reply).
  function askMeta(project, kind, done) {
    var key = project + "/" + kind
    if (metas[key]) return done(metas[key], null)
    var path = "/rest/api/3/issue/createmeta/" + project + "/issuetypes"
    jira.read("GET", path + "?maxResults=100", "", function(reply) {
      if (!reply.ok) return done(null, reply)
      var type = Create.issueType(reply.json.issueTypes || reply.json.values, kind)
      if (type === "") return done(null, { problem: "type" })
      jira.read("GET", path + "/" + type + "?maxResults=200", "", function(reply) {
        if (!reply.ok) return done(null, reply)
        remember("metas", key, Create.meta(type, reply.json.fields || reply.json.values))
        done(metas[key], null)
      })
    })
  }

  // ---- making one

  // what: see Create.issueBody(). look: whether an earlier try may have made
  // it. Calls done(issue) or done(null, reply).
  function make(meta, what, look, done) {
    function post() {
      jira.request("POST", "/rest/api/3/issue", JSON.stringify(Create.issueBody(meta, what)), function(reply) {
        if (!reply.ok) return done(null, reply)
        var issue = { id: String(reply.json.id), key: String(reply.json.key) }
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
      if (found) done({ id: String(found.id), key: found.key }, null)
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
    if (epicId === "") epicId = Model.newId()
    var round = jira.round
    function fail(reply) {
      if (round !== jira.round) return
      creating = false
      // No answer: it may be there. Anything else says it isn't.
      var unsure = reply.sent === true && (reply.problem === "network" || reply.problem === "server" || reply.problem === "reply" || reply.problem === "large")
      if (unsure) epicTriedAt = Date.now()
      problem = unsure ? "unsure" : trouble(reply)
      detail = Create.reason(reply.json)
      backOff(reply)
    }
    jira.ask(function(next) {
      askMeta(form.project, "epic", function(meta, reply) {
        if (!meta) {
          fail(reply)
          return next()
        }
        var account = jira.account
        make(meta, { id: epicId, project: form.project, summary: form.name, assignee: form.assignee, values: form.values }, epicTriedAt > 0, function(issue, reply) {
          if (!issue) {
            fail(Object.assign({ sent: true }, reply))
            return next()
          }
          epicId = ""
          epicTriedAt = 0
          creating = false
          if (round === jira.round) {
            store.apply(Create.addEpic(store.data_, issue, form.name, form.values, account, form.assignee === account.accountId, Date.now()))
            done("jira-" + issue.id)
          }
          next()
        })
      })
    }, function(why) { fail({ problem: why }) })
  }

  // Makes the tasks waiting for it, at most 10 a round, then calls done().
  // stop(reply) ends the round instead: Jira can't be asked now.
  function makeTasks(done, stop) {
    function next(count) {
      var task = jira.stale() || count >= 10 ? null : Create.nextToCreate(store.data_, Date.now(), jira.account)
      if (!task) return done()
      var group = Model.find(store.data_.groups, task.groupId)
      var place = Create.placeOf(store.data_, task)
      var project = Jira.project(place.parent)
      function refuse(why, detail) {
        if (store.apply(Create.refused(store.data_, task.id, why, detail))) return next(count + 1)
        jira.hold()
        done()
      }
      function failed(reply) {
        var why = trouble(reply)
        if (why === "rejected" || why === "type") return refuse(why, Create.reason(reply.json))
        stop(reply)
      }
      askMeta(project, place.kind, function(meta, reply) {
        if (!meta) return failed(reply)
        var values = group.jira.fill || {}
        var missing = Create.wrong(meta.fields, values).filter(function(id) { return Model.find(meta.fields, id).required })
        if (meta.blocked.length > 0) return refuse("rejected", meta.blocked.join(", "))
        if (missing.length > 0) return refuse("fields", "")
        var look = task.create.attempts > 0
        if (!store.apply(Create.claimed(store.data_, task.id, Date.now()))) {
          jira.hold()
          return done()
        }
        make(meta, { id: task.id, project: project, summary: task.title, parent: place.parent, assignee: jira.account.accountId, values: values }, look, function(issue, reply) {
          if (!issue) return failed(reply)
          store.apply(Create.made(store.data_, task.id, issue, jira.account || { site: jira.run.site, accountId: task.create.accountId }, Date.now()))
          settle(task.id, issue, function() { next(count + 1) })
        })
      })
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

.import "Model.js" as Model

// Jira Cloud logic with no I/O: settings, mapping search results onto the task
// data, and the worklog queue. Jira.qml does the requests.

var SITE = /^[a-z0-9][a-z0-9-]*\.atlassian\.net$/
var EMAIL = /^[^"\\\s]{3,254}$/
var TOKEN = /^[A-Za-z0-9_=+\/.-]{16,1024}$/

// What the settings say, and which of them stop Jira from working.
function checkSettings(settings) {
  settings = settings || {}
  var site = String(settings.jiraSite || "").trim().toLowerCase()
  var email = String(settings.jiraEmail || "").trim()
  var problems = []
  if (!SITE.test(site)) problems.push("site")
  if (!EMAIL.test(email) || email.indexOf("@") < 1) problems.push("email")
  return { on: settings.jira === "On", site: site, email: email, problems: problems }
}

// statLine is `stat -c '%a %u'` of the token file, or "" if there is none.
// Only the owner may read it.
function tokenProblem(statLine, uid) {
  var parts = String(statLine || "").trim().split(" ")
  if (parts.length !== 2) return "missing"
  if (parts[1] !== String(uid)) return "owner"
  if (!/^[0-7]?[0-7]00$/.test(parts[0])) return "mode"
  return ""
}

function cleanToken(text) {
  var token = String(text || "").trim()
  return TOKEN.test(token) ? token : null
}

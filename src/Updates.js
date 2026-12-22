// Which published version to offer, with no I/O. Updates.qml asks GitHub.

function parts(version) {
  var m = /^(\d{1,5})\.(\d{1,5})\.(\d{1,5})$/.exec(String(version))
  return m ? [Number(m[1]), Number(m[2]), Number(m[3])] : null
}

function newer(a, b) {
  for (var i = 0; i < 3; i++) if (a[i] !== b[i]) return a[i] > b[i]
  return false
}

// The version to offer over current, or "". text is git ls-remote's: a commit,
// a tab and a ref per line. An update installs HEAD, so only a version tagged
// on HEAD counts: commits pushed since, not published yet, are never offered.
function offered(text, current) {
  var best = parts(current)
  if (!best) return ""
  var refs = String(text).split("\n").map(function(line) { return /^([0-9a-f]{40,64})\t(\S+)$/.exec(line) })
    .filter(function(m) { return m !== null })
  var head = refs.filter(function(m) { return m[2] === "HEAD" })[0]
  var found = ""
  refs.forEach(function(m) {
    var tag = /^refs\/tags\/v([\d.]+)(\^\{\})?$/.exec(m[2])
    var version = tag && head && m[1] === head[1] ? parts(tag[1]) : null
    if (!version || !newer(version, best)) return
    best = version
    found = version.join(".")
  })
  return found
}

// Which published version to offer, with no I/O. Updates.qml asks GitHub.

function parts(version) {
  var m = /^(\d{1,5})\.(\d{1,5})\.(\d{1,5})$/.exec(String(version))
  return m ? [Number(m[1]), Number(m[2]), Number(m[3])] : null
}

function newer(a, b) {
  for (var i = 0; i < 3; i++) if (a[i] !== b[i]) return a[i] > b[i]
  return false
}

// The versions newer than current, oldest first: { version, commit }. text is
// git ls-remote's: a commit, a tab and a ref per line. An annotated tag has a
// second line, ending in ^{}, with its commit.
function releases(text, current) {
  var mine = parts(current), commits = {}
  if (!mine) return []
  String(text).split("\n").forEach(function(line) {
    var m = /^([0-9a-f]{40})\trefs\/tags\/v([\d.]+)(\^\{\})?$/.exec(line)
    var version = m ? parts(m[2]) : null
    if (version && newer(version, mine) && (m[3] || !commits[version.join(".")])) commits[version.join(".")] = m[1]
  })
  return Object.keys(commits).sort(function(a, b) { return newer(parts(a), parts(b)) ? 1 : -1 })
    .map(function(version) { return { version: version, commit: commits[version] } })
}

// The one to offer: the release whose commit the Marketplace verified, or null.
function verified(releases, commit) {
  commit = String(commit).trim()
  return releases.filter(function(r) { return r.commit === commit })[0] || null
}

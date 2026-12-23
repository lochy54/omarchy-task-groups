import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons as Commons
import "Updates.js" as Updates

// Looks for a newer version when the panel opens, at most once an hour. It
// offers only the exact commit the Omarchy Marketplace has verified, and
// installs that one, whatever has been pushed since. The service's Store has
// the only one.
Item {
  id: root
  visible: false

  required property var store
  readonly property string id: "lochy.task-groups"
  readonly property string source: "https://github.com/lochy54/omarchy-task-groups"
  readonly property string catalog: "https://plugins.omarchy.org/catalog.json"
  readonly property string version: store.manifest && store.manifest.version ? String(store.manifest.version) : ""
  readonly property bool wanted: store.settings.updates !== "Off"

  property var releases: []                            // see Updates.releases()
  property var found: null                             // the one to offer: { version, commit }
  readonly property string offer: wanted && found ? found.version : ""
  property string stage: ""                            // "" | "updating" | "failed"
  property double nextLook: 0
  property int waited: 0
  property alias texts: strings.directory
  readonly property string folder: Quickshell.env("HOME") + "/.config/omarchy/plugins/" + id
  property string installScript: decodeURIComponent(String(Qt.resolvedUrl("update.sh")).replace(/^file:\/\//, ""))

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("../i18n") }

  // Offline, git says nothing: no version is offered, and the next time the
  // panel opens looks again.
  readonly property string lookScript: "GIT_TERMINAL_PROMPT=0 timeout 20 git ls-remote -- \"$1\" 'refs/tags/v*' 2>/dev/null | head -c 65536"
  // The catalog is over 15 MB, so it's only read once there's a newer version.
  readonly property string verifyScript: "curl -fs --proto =https --compressed --max-time 60 -- \"$1\" | head -c 100000000 | jq -r --arg id \"$2\" --arg repo \"$3\" '.plugins[] | select(.id == $id and .repo == $repo and .verificationSnapshotStatus == \"verified\") | .verificationCommit' 2>/dev/null"

  function look() {
    if (!wanted || version === "" || looker.running || verifier.running || stage === "updating" || Date.now() < nextLook) return
    looker.running = true
  }

  Process {
    id: looker
    command: ["sh", "-c", root.lookScript, "sh", root.source]
    stdout: StdioCollector {
      onStreamFinished: {
        if (text === "") return
        root.nextLook = Date.now() + 3600000
        root.releases = Updates.releases(text, root.version)
        if (root.releases.length === 0) root.found = null
        else verifier.running = true
      }
    }
  }

  Process {
    id: verifier
    command: ["sh", "-c", root.verifyScript, "sh", root.catalog, root.id, root.source]
    stdout: StdioCollector { onStreamFinished: root.found = Updates.verified(root.releases, text) }
  }

  function install() {
    if (offer === "" || stage === "updating") return
    target = found
    stage = "updating"
    waited = 0
    quiet.start()
  }

  // What the button said when it was pressed.
  property var target: ({ version: "", commit: "" })

  // Updating reloads the plugin, so it waits for edits to be saved and for
  // Jira to have answered. If that doesn't happen, nothing is updated.
  Timer {
    id: quiet
    interval: 250
    repeat: true
    triggeredOnStart: true
    onTriggered: {
      if (root.store.dirty || (root.store.jira && root.store.jira.busy)) {
        if (++root.waited < 120) return
        root.stage = "failed"
      } else installer.running = true
      stop()
    }
  }

  // Omarchy reloads the plugin as soon as its files change, which ends this
  // process. The update is in a session of its own, so it runs to its end.
  Process {
    id: installer
    command: ["sh", "-c",
      "setsid sh -c 'sh \"$1\" \"$2\" \"$3\" \"$4\" \"$5\" \"$6\" && omarchy-notification-send -g \"$7\" \"$8\" \"$9\"' sh \"$@\" >/dev/null 2>&1 & wait $!",
      "sh", root.installScript, root.folder, root.source, root.target.commit, root.id, root.target.version,
      "󰚰", strings.t("update.done").arg(root.target.version), strings.t("update.done.body")]
    onExited: function(exitCode) {
      if (exitCode !== 0) root.stage = "failed"
      else reloading.start()
    }
  }

  // Still here long after a good update: it wasn't one.
  Timer {
    id: reloading
    interval: 15000
    onTriggered: root.stage = "failed"
  }
}

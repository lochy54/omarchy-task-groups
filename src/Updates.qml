import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons as Commons
import "Updates.js" as Updates

// Looks for a newer version when the panel opens, at most once an hour, and
// installs it with Omarchy's own command when the user asks. The service's
// Store has the only one.
Item {
  id: root
  visible: false

  required property var store
  readonly property string id: "lochy.task-groups"
  readonly property string source: "https://github.com/lochy54/omarchy-task-groups.git"
  readonly property string version: store.manifest && store.manifest.version ? String(store.manifest.version) : ""
  readonly property bool wanted: store.settings.updates !== "Off"

  property string found: ""
  readonly property string offer: wanted ? found : ""   // a newer version, or ""
  property string stage: ""                            // "" | "updating" | "failed"
  property double nextLook: 0
  property int waited: 0
  property alias texts: strings.directory

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("../i18n") }

  // Offline, git says nothing: no version is offered, and the next time the
  // panel opens looks again.
  readonly property string lookScript: "GIT_TERMINAL_PROMPT=0 timeout 20 git ls-remote -- \"$1\" HEAD 'refs/tags/v*' 2>/dev/null | head -c 65536"

  function look() {
    if (!wanted || version === "" || looker.running || stage === "updating" || Date.now() < nextLook) return
    looker.running = true
  }

  Process {
    id: looker
    command: ["sh", "-c", root.lookScript, "sh", root.source]
    stdout: StdioCollector {
      onStreamFinished: {
        if (text === "") return
        root.nextLook = Date.now() + 3600000
        root.found = Updates.offered(text, root.version)
      }
    }
  }

  function install() {
    if (offer === "" || stage === "updating") return
    stage = "updating"
    waited = 0
    quiet.start()
  }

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
      "setsid sh -c 'omarchy-plugin-update \"$1\" --yes && omarchy-notification-send -g \"$2\" \"$3\" \"$4\"' sh \"$@\" >/dev/null 2>&1 & wait $!",
      "sh", root.id, "󰚰", strings.t("update.done").arg(root.offer), strings.t("update.done.body")]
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

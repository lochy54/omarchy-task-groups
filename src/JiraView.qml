import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui as Ui
import "Model.js" as Model
import "Jira.js" as Jira

// Connects Jira without leaving the panel: a form for the site, the email and
// the API token, then how the connection is doing.
//
// The site and email go to the widget's settings. The token goes straight to
// its own file (Jira.qml's saveToken), and nowhere else.
Page {
  id: root

  required property var store
  required property var strings
  // Saves widget settings to shell.json: function(changes) -> bool.
  property var saveSettings: null

  readonly property var tasksData: store ? store.data_ : Model.empty()
  readonly property var jira: store && store.jira ? store.jira : null
  readonly property var check: jira ? jira.check : Jira.checkSettings({})
  readonly property string state_: jira ? jira.state : "off"
  readonly property string problem: jira ? jira.problem : ""
  readonly property var account: tasksData.jiraAccount
  readonly property var unsent: Jira.unsendable(tasksData)
  readonly property var kept: tasksData.jiraDrafts || []
  readonly property color fg: Commons.Color.popups.text

  property bool editing: false       // "Change" was pressed
  property bool saving: false
  property string wrong: ""          // what the form can't accept: a key under setup.wrong
  // A token that works, or may: only a new one needs typing.
  readonly property bool hasToken: check.on && jira !== null && jira.tokenState === "" && problem !== "auth"
  readonly property bool asking: jira !== null
    && (editing || state_ === "off" || state_ === "setup" || problem === "auth" || problem === "site")

  // Where the keyboard goes when the page opens.
  function focusPage() {
    if (asking) (site.text === "" ? site : email.text === "" ? email : token).forceActiveFocus()
    else forceActiveFocus()
  }

  function fill() {
    if (site.text === "") site.text = check.site
    if (email.text === "") email.text = check.email
  }
  onCheckChanged: fill()
  Component.onCompleted: fill()

  function connect() {
    if (saving || !jira) return
    var address = Jira.siteFrom(site.text)
    var mail = email.text.trim()
    var key = token.text.trim()
    var trial = Jira.checkSettings({ jira: "On", jiraSite: address, jiraEmail: mail })
    wrong = trial.problems.length > 0 ? trial.problems[0]
      : key === "" && !hasToken ? "token"
      : key !== "" && Jira.cleanToken(key) === null ? "badToken" : ""
    if (wrong !== "") return
    site.text = address
    if (key === "") return keep(address, mail)
    saving = true
    jira.saveToken(key, function(ok) {
      root.saving = false
      if (!ok) root.wrong = "file"
      else root.keep(address, mail)
    })
  }

  function keep(address, mail) {
    token.text = ""
    var changes = { jira: "On", jiraSite: address, jiraEmail: mail }
    var now = Jira.checkSettings(changes)
    if (JSON.stringify(now) !== JSON.stringify(check) && !(saveSettings && saveSettings(changes))) {
      wrong = "settings"
      return
    }
    editing = false
    forceActiveFocus()
  }

  function disconnect() {
    if (!saveSettings || !saveSettings({ jira: "Off" })) {
      wrong = "settings"
      return
    }
    editing = false
    token.text = ""
    jira.startOver()
    jira.deleteToken()
    store.apply(Jira.forget(tasksData, Date.now()))
  }

  component Field: Ui.TextField {
    width: parent ? parent.width : 0
    foreground: root.fg
    onAccepted: root.connect()
    onTextEdited: root.wrong = ""
  }

  component Progress: Body {
    color: root.wrong !== "" || root.state_ === "error" ? Commons.Color.urgent
      : root.state_ === "ok" ? Commons.Color.accent : Util.alpha(root.fg, 0.7)
    text: root.wrong !== "" ? root.strings.t("setup.wrong." + root.wrong)
      : root.saving || (root.state_ === "syncing" && !root.editing) ? root.strings.t("setup.connecting")
      : root.editing ? ""
      : root.state_ === "error" ? root.strings.t("jira.error." + root.problem)
      : root.state_ === "ok" && root.account ? "󰄬 " + root.strings.t("setup.connected").arg(root.account.displayName).arg(root.check.site)
      : ""
  }

  Heading { text: root.strings.t("setup.title"); topPadding: Style.space(4) }

  Body {
    visible: root.jira === null
    color: Commons.Color.urgent
    text: root.strings.t("guide.jira.unavailable")
  }

  Body {
    visible: root.asking
    text: root.strings.t("guide.jira.intro")
  }

  // ---- the form

  Column {
    visible: root.asking
    width: parent.width
    spacing: Style.space(6)
    topPadding: Style.space(6)

    Body { text: "1. " + root.strings.t("setup.site") }
    Field {
      id: site
      placeholderText: root.strings.t("setup.site.example")
      Keys.onTabPressed: email.forceActiveFocus()
    }

    Body { text: "2. " + root.strings.t("setup.email"); topPadding: Style.space(6) }
    Field {
      id: email
      placeholderText: root.strings.t("setup.email.example")
      Keys.onTabPressed: token.forceActiveFocus()
      Keys.onBacktabPressed: site.forceActiveFocus()
    }

    Body { text: "3. " + root.strings.t("setup.token"); topPadding: Style.space(6) }
    Ui.Button {
      text: root.strings.t("setup.token.create")
      iconText: "󰏌"
      iconSize: Style.font.body
      bordered: true
      foreground: root.fg
      onClicked: Qt.openUrlExternally("https://id.atlassian.com/manage-profile/security/api-tokens")
    }
    Field {
      id: token
      password: true
      placeholderText: root.strings.t("setup.token.paste")
      Keys.onBacktabPressed: email.forceActiveFocus()
    }

    Body {
      visible: root.hasToken
      color: Util.alpha(root.fg, 0.6)
      text: root.strings.t("setup.token.saved")
    }

    Row {
      width: parent.width
      topPadding: Style.space(6)
      spacing: Style.space(8)

      Ui.Button {
        id: go
        text: root.strings.t("setup.connect")
        bordered: true
        selected: true
        foreground: root.fg
        onClicked: root.connect()
      }
      Ui.Button {
        visible: root.editing
        text: root.strings.t("setup.cancel")
        foreground: Util.alpha(root.fg, 0.75)
        onClicked: {
          root.editing = false
          root.wrong = ""
          token.text = ""
          site.text = root.check.site
          email.text = root.check.email
          root.forceActiveFocus()
        }
      }
      Progress {
        width: parent.width - x
        anchors.verticalCenter: go.verticalCenter
      }
    }
  }

  // ---- how it's going

  Progress { visible: !root.asking && text !== "" }

  Row {
    visible: root.jira !== null && !root.asking
    topPadding: Style.space(4)
    spacing: Style.space(8)

    Ui.Button {
      text: root.strings.t("setup.change")
      bordered: true
      foreground: root.fg
      onClicked: {
        root.editing = true
        root.focusPage()
      }
    }
    Ui.Button {
      text: root.strings.t("setup.disconnect")
      tooltipText: root.strings.t("setup.disconnect.about")
      bordered: true
      foreground: root.fg
      onClicked: root.disconnect()
    }
  }

  Body {
    visible: root.jira !== null && !root.asking
    topPadding: Style.space(8)
    color: Util.alpha(root.fg, 0.7)
    text: root.strings.t("guide.jira.what")
  }
  Body {
    visible: root.jira !== null && !root.asking
    topPadding: Style.space(8)
    color: Util.alpha(root.fg, 0.7)
    text: root.strings.t("guide.time.body")
  }

  // ---- worklogs that won't go out on their own

  Heading {
    visible: root.unsent.length > 0
    text: root.strings.t("guide.jira.refused")
  }

  Repeater {
    model: root.unsent

    Item {
      id: entry
      required property var modelData
      width: parent ? parent.width : 0
      height: Math.max(discard.height, about.implicitHeight)

      Body {
        id: about
        width: entry.width - discard.width - Style.space(8)
        anchors.verticalCenter: parent.verticalCenter
        text: entry.modelData.issueKey + "  " + Model.clock(entry.modelData.seconds) + "  "
          + Qt.formatDateTime(new Date(entry.modelData.started), Locale.ShortFormat) + "  "
          + (entry.modelData.problem === "rejected" ? root.strings.t("guide.jira.why.refused")
            : root.strings.t("guide.jira.why.account").arg(entry.modelData.site || "?"))
      }
      Ui.Button {
        id: discard
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        text: root.strings.t("guide.jira.discard")
        bordered: true
        foreground: root.fg
        onClicked: if (root.store) root.store.apply(Jira.discard(root.tasksData, entry.modelData.id))
      }
    }
  }

  // ---- time and comments of tasks no longer here, latest first

  Heading {
    visible: root.kept.length > 0
    text: root.strings.t("kept.title")
  }

  Body {
    visible: root.kept.length > 0
    color: Util.alpha(root.fg, 0.7)
    text: root.strings.t("kept.about")
  }

  Repeater {
    model: root.kept.slice(-20).reverse()

    Item {
      id: draft
      required property var modelData
      width: parent ? parent.width : 0
      height: Math.max(drop.height, words.implicitHeight)

      Body {
        id: words
        width: draft.width - drop.width - Style.space(8)
        anchors.verticalCenter: parent.verticalCenter
        text: draft.modelData.issueKey + "  " + Model.clock(draft.modelData.seconds)
          + (draft.modelData.site !== root.check.site ? "  " + (draft.modelData.site || "?") : "")
          + (draft.modelData.comment ? "\n" + draft.modelData.comment : "")
      }
      Ui.Button {
        id: drop
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        text: root.strings.t("guide.jira.discard")
        bordered: true
        foreground: root.fg
        onClicked: if (root.store) root.store.apply(Jira.dropDraft(root.tasksData, draft.modelData.id))
      }
    }
  }
}

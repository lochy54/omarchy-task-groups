import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui as Ui
import "Create.js" as Create

// Why a task couldn't be made in Jira: the fields it wants, or its refusal.
Column {
  id: root

  required property var task
  required property var filled       // the values it has: see Create.filled()
  required property var place        // see Create.placeOf()
  required property var creator      // JiraCreate.qml, or null
  required property var strings
  signal retried(var values)
  signal keptHere()
  signal popupOpened(var item)       // a menu dropped down from this item
  signal followed(string url)        // a link to open

  readonly property bool asks: task.create.problem === "fields"
  readonly property string project: place.project
  readonly property string type: Create.pickOf(task, project, place.kind)
  readonly property string metaKey: creator ? creator.metaKey(project, place.kind, type) : ""
  readonly property var meta: creator ? creator.metas[metaKey] || null : null
  readonly property var fields: asks && meta ? meta.fields.filter(function(f) { return f.required }) : []
  property var values: Object.assign({}, creator ? creator.answers[metaKey] : null, filled)
  property var wrong: []

  Component.onCompleted: if (asks && creator && project) creator.needTaskMeta(project, place.kind, type)

  function retry() {
    wrong = Create.wrong(fields, values)
    if (wrong.length > 0) return chips.enter(wrong[0])
    if (creator && asks) creator.answers[metaKey] = values
    retried(values)
  }

  spacing: Style.space(6)

  Text {
    width: root.width
    textFormat: Text.PlainText
    wrapMode: Text.Wrap
    text: root.strings.t("create.task." + root.task.create.problem) + (root.task.create.detail ? " " + root.task.create.detail : "")
    color: root.asks ? Util.alpha(Commons.Color.popups.text, 0.75) : Commons.Color.urgent
    font.family: Style.font.family
    font.pixelSize: Style.font.bodySmall
  }

  IssueChips {
    id: chips
    width: root.width
    visible: root.fields.length > 0
    types: []
    current: ""
    fields: root.fields
    strings: root.strings
    values: root.values
    wrong: root.wrong
    creator: root.creator
    people: root.creator && root.creator.people[root.project] || []
    onEdited: function(id, value) {
      var next = Object.assign({}, root.values)
      next[id] = value
      root.values = next
      root.wrong = root.wrong.filter(function(w) { return w !== id })
    }
    onPopupOpened: function(item) { root.popupOpened(item) }
    onFollowed: function(url) { root.followed(url) }
  }

  Row {
    spacing: Style.space(4)

    Ui.Button {
      visible: !root.asks || root.fields.length > 0
      text: root.strings.t(root.asks ? "create.make" : "create.retry")
      bordered: true
      foreground: Commons.Color.popups.text
      fontSize: Style.font.bodySmall
      onClicked: root.retry()
    }
    Ui.Button {
      text: root.strings.t("create.keepHere")
      bordered: true
      foreground: Commons.Color.popups.text
      fontSize: Style.font.bodySmall
      onClicked: root.keptHere()
    }
  }
}

import QtQuick
import QtQuick.Controls as QQC
import qs.Commons
import qs.Commons as Commons
import qs.Ui as Ui
import "Model.js" as Model
import "Create.js" as Create

// One task or note. Its actions appear over the right edge on hover, or when
// the keyboard cursor is on it.
Rectangle {
  id: root

  required property var item
  required property var view   // the TasksView
  property bool note: false

  readonly property var strings: view.strings
  readonly property color fg: Commons.Color.popups.text
  readonly property color tint: view.tint(note ? "" : item.groupId)
  readonly property color accent: Commons.Color.accent
  readonly property string content: note ? item.text : item.title
  readonly property bool done: !note && item.status === "done"
  readonly property bool running: !note && item.timer.isRunning
  // Its title is typed right in the row; from Jira, the rest is under it.
  readonly property bool editing: view.editingId === item.id || changing
  readonly property bool picking: !note && view.pickingId === item.id
  // What a move being asked about would let Jira have.
  readonly property var sends: !note && view.asking && view.asking.id === item.id
    ? Model.sendsToJira(view.tasksData, item.id, view.asking.place) : null
  // In Jira: a new title on its way or refused, and the question before deleting.
  readonly property var retitled: fromJira ? view.titleOf(item.id) : null
  readonly property var removal: fromJira ? view.removalOf(item.id) : null
  readonly property bool changing: fromJira && view.draft.issueId === item.id
  readonly property bool hasCursor: view.cursorId === item.id
  readonly property bool fromJira: !note && !!item.jira
  readonly property bool queued: !note && view.hasQueuedTime(item)
  // A status change on its way to Jira, and the choice of one below the row.
  readonly property bool moving: fromJira && view.jira !== null && view.jira.moving(item.id)
  readonly property var change: fromJira ? view.changeOf(item.id) : null
  // The task's status in Jira, where neither the tab nor a heading says it.
  readonly property string step: fromJira && (view.page === "all" || view.searching || (view.page === "none" && nested) || (view.branch !== null && view.home === null)) ? item.jira.step : ""
  // Its issue type, or the one it's about to have.
  readonly property var type: note ? null : Model.typeOf(item)
  // Being made in Jira, or why it wasn't.
  readonly property var create: !note && item.create ? item.create : null
  // The task a subtask is in: this row is set in under it when it's right above,
  // and names it anywhere else but on its own page.
  readonly property var parentTask: note ? null : Model.parentOf(view.tasksData, item)
  readonly property bool nested: parentTask !== null && !view.searching && Model.under(view.tasksData, view.page, view.tabList, item)
  readonly property bool named: parentTask !== null && !nested && view.page !== parentTask.id && !editing
  readonly property real inset: nested ? Style.space(24) : 0
  readonly property var held: note || parentTask ? null : Model.tally(view.tasksData, item.id)
  readonly property bool hot: !editing && view.dragId === "" && (hover.hovered || hasCursor || picking || sends !== null || removal !== null || change !== null)

  implicitHeight: line.height + (picker.active ? picker.height + Style.space(10) : 0)
    + (statusPicker.active ? statusPicker.height + Style.space(10) : 0)
    + (ask.active ? ask.height + Style.space(10) : 0)
    + (editForm.active ? editForm.height + Style.space(10) : 0)
    + (askDelete.active ? askDelete.height + Style.space(10) : 0)
    + (titleTrouble.active ? titleTrouble.height + Style.space(10) : 0)
    + (trouble.active ? trouble.height + Style.space(10) : 0)
  radius: Style.cornerRadius
  color: view.dragId === item.id ? Util.alpha(accent, 0.12)
    : Util.alpha(tint, hasCursor ? 0.18 : (hot ? 0.1 : 0))

  onHasCursorChanged: if (hasCursor) view.reveal(root)

  HoverHandler { id: hover }

  // Drag a task onto a group in the sidebar.
  DragHandler {
    id: drag
    enabled: !root.note && !root.fromJira && !root.editing && !root.picking
    target: null
    onActiveChanged: active ? root.view.dragStart(root.item.id, root.content) : root.view.dragEnd()
    onCentroidChanged: if (active) root.view.dragMove(root.mapToItem(root.view, centroid.position))
  }

  TapHandler {
    enabled: !root.editing && (!root.fromJira || root.view.editor !== null)
    onDoubleTapped: root.view.edit(root.item.id)
  }

  Item {
    id: line
    anchors.left: parent.left
    anchors.leftMargin: root.inset
    anchors.right: parent.right
    height: Math.max(Style.space(34), (root.editing ? editor.implicitHeight : title.implicitHeight) + Style.space(14)) + (root.named ? parentName.height : 0)

    Check {
      id: check
      visible: !root.note
      x: LayoutMirroring.enabled ? parent.width - width - Style.space(6) : Style.space(6)
      y: Style.space(6)
      status: root.note ? "todo" : root.item.status
      running: root.running
      tint: root.tint
      tooltip: root.strings.t(root.done ? "task.restore" : "task.done")
      onClicked: root.view.toggleDone(root.item.id)
    }

    TypeMark {
      id: typeMark
      visible: look !== "" && !root.editing
      look: root.type ? root.type.look : ""
      faded: root.done
      anchors.left: parent.left
      anchors.leftMargin: Style.space(36)
      anchors.baseline: title.baseline

      HoverHandler { id: typeHover }
      Ui.PanelToolTip { visible: typeHover.hovered; text: root.type ? root.type.name : "" }
    }

    // The issue's key, in the group's colour.
    Text {
      id: key
      visible: root.fromJira && !root.editing
      anchors.left: typeMark.visible ? typeMark.right : parent.left
      anchors.leftMargin: typeMark.visible ? Style.space(6) : Style.space(36)
      anchors.baseline: title.baseline
      rightPadding: Style.space(8)
      textFormat: Text.PlainText
      text: root.fromJira ? root.item.jira.key : ""
      color: Util.alpha(root.tint, root.done ? 0.5 : 0.95)
      font.family: Style.font.family
      font.pixelSize: Style.font.bodySmall
      font.bold: true
      font.underline: keyMouse.containsMouse

      MouseArea {
        id: keyMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.view.openIssue(key.text)
      }
      Ui.PanelToolTip { visible: keyMouse.containsMouse; text: root.strings.t("task.open") }
    }

    Text {
      id: title
      visible: !root.editing
      anchors.left: key.visible ? key.right : typeMark.visible ? typeMark.right : parent.left
      anchors.leftMargin: key.visible ? 0 : typeMark.visible ? Style.space(6) : (root.note ? Style.space(10) : Style.space(36))
      anchors.right: heldMark.visible ? heldMark.left : stepText.visible ? stepText.left : (queuedMark.visible ? queuedMark.left : (time.visible ? time.left : parent.right))
      anchors.rightMargin: Style.space(10)
      anchors.verticalCenter: parent.verticalCenter
      anchors.verticalCenterOffset: root.named ? -parentName.height / 2 : 0
      textFormat: Text.PlainText
      wrapMode: Text.Wrap
      text: root.content
      color: Util.alpha(root.fg, root.done ? 0.5 : 1)
      font.family: Style.font.family
      font.pixelSize: Style.font.body
      font.strikeout: root.done
    }

    Text {
      id: parentName
      visible: root.named
      anchors.left: parent.left
      anchors.leftMargin: Style.space(36)
      anchors.right: title.right
      anchors.top: title.bottom
      height: Style.space(16)
      textFormat: Text.PlainText
      elide: Text.ElideRight
      maximumLineCount: 1
      text: root.named ? "󰘍 " + Model.cleanLine(root.parentTask.title, 100) : ""
      color: Util.alpha(root.fg, 0.5)
      font.family: Style.font.family
      font.pixelSize: Style.font.bodySmall

      MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onClicked: root.view.go(root.item.parentId)
      }
    }

    // How many of its subtasks are done.
    Text {
      id: heldMark
      visible: root.held !== null && root.held.total > 0 && !root.editing
      opacity: root.hot ? 0 : 1    // its actions go over it
      anchors.right: stepText.visible ? stepText.left : (queuedMark.visible ? queuedMark.left : (time.visible ? time.left : parent.right))
      anchors.rightMargin: Style.space(10)
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: root.held ? "󰙅 " + Commons.I18n.formatNumber(root.held.done, 0) + "/" + Commons.I18n.formatNumber(root.held.total, 0) : ""
      color: heldMouse.containsMouse ? root.tint : Util.alpha(root.fg, 0.55)
      font.family: Style.font.family
      font.pixelSize: Style.font.bodySmall

      MouseArea {
        id: heldMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.view.go(root.item.id)
      }
    }

    Text {
      id: stepText
      visible: root.step !== "" && !root.editing
      opacity: root.hot ? 0 : 1    // its actions go over it
      anchors.right: queuedMark.visible ? queuedMark.left : (time.visible ? time.left : parent.right)
      anchors.rightMargin: Style.space(10)
      anchors.verticalCenter: parent.verticalCenter
      width: Math.min(implicitWidth, Style.space(110))
      elide: Text.ElideRight
      textFormat: Text.PlainText
      text: root.step
      color: Util.alpha(root.fg, 0.5)
      font.family: Style.font.family
      font.pixelSize: Style.font.bodySmall
    }

    // The task, its time or a new status, on its way to Jira.
    Text {
      id: queuedMark
      visible: (root.moving || (root.retitled !== null && root.retitled.busy) || (root.queued && !root.running) || (root.create !== null && root.create.problem === "")) && !root.editing
      anchors.right: time.visible ? time.left : parent.right
      anchors.rightMargin: time.visible ? Style.space(6) : Style.space(10)
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: root.moving || (root.retitled !== null && root.retitled.busy) ? "󰑓" : "󰔟"
      color: Util.alpha(root.fg, 0.55)
      font.family: Style.font.family
      font.pixelSize: Style.font.bodySmall
    }

    Text {
      id: time
      visible: !root.note && !root.editing && !root.running && root.item.timeSpentSeconds > 0
      anchors.right: parent.right
      anchors.rightMargin: Style.space(10)
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: root.note ? "" : Model.clock(root.item.timeSpentSeconds)
      color: Util.alpha(root.tint, 0.9)
      font.family: Style.font.family
      font.pixelSize: Style.font.bodySmall
    }

    QQC.TextArea {
      id: editor
      visible: root.editing
      anchors.left: title.left
      anchors.right: parent.right
      anchors.rightMargin: Style.space(10)
      anchors.verticalCenter: parent.verticalCenter
      wrapMode: TextEdit.Wrap
      textFormat: TextEdit.PlainText
      color: root.fg
      selectionColor: Util.alpha(root.accent, 0.4)
      font.family: Style.font.family
      font.pixelSize: Style.font.body
      padding: 0
      leftPadding: 0
      background: Rectangle {
        y: parent.height + Style.space(2)
        height: 1
        color: root.changing && root.view.draft.nameWrong ? Commons.Color.urgent : root.accent
      }
      onTextChanged: {
        // Jira takes no longer titles.
        if (root.fromJira && length > 255) return remove(255, length)
        if (started && root.changing) root.view.draft.setName(text)
        else if (started && root.editing) root.view.typedTitle = { id: root.item.id, text: text }
      }
      property bool started: false
      function start() {
        started = false
        if (!root.editing) return
        var typed = root.view.typedTitle
        text = root.changing ? root.view.draft.name : typed && typed.id === root.item.id ? typed.text : root.content
        started = true
        // Drawn again, it leaves the focus alone: what was being typed under it
        // mustn't end up here.
        if (root.changing && !root.view.draft.fresh) return
        forceActiveFocus()
        cursorPosition = length
        if (root.changing) Qt.callLater(function() { root.view.draft.fresh = false })
      }
      // The panel is open again.
      Connections {
        target: root.editing ? root.view : null
        function onResumed() {
          editor.forceActiveFocus()
          editor.cursorPosition = editor.length
        }
      }
      Connections {
        target: root.changing ? root.view.draft : null
        function onNameChanged() {
          if (!editor.started || editor.text === root.view.draft.name) return
          editor.text = root.view.draft.name
          editor.cursorPosition = editor.length
        }
      }
      onVisibleChanged: start()
      Component.onCompleted: start()
      Keys.onPressed: function(event) {
        if (event.key === Qt.Key_Escape) {
          event.accepted = true
          if (root.changing) root.view.closeEditor()
          else root.view.stopEditing()
        } else if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && !(event.modifiers & Qt.ShiftModifier)) {
          event.accepted = true
          if (root.changing) root.view.draft.submit()
          else root.view.saveEdit(root.item.id, text, root.note)
        } else if (root.changing && event.key === Qt.Key_Tab && editForm.item) {
          event.accepted = true
          editForm.item.enter()
        }
      }
    }

    Rectangle {
      visible: root.hot
      anchors.right: parent.right
      anchors.rightMargin: Style.space(4)
      anchors.verticalCenter: parent.verticalCenter
      width: actions.width + Style.space(4)
      height: actions.height + Style.space(2)
      radius: Style.cornerRadius
      color: Qt.tint(Util.alpha(Commons.Color.popups.background, 1), Util.alpha(root.tint, root.hasCursor ? 0.18 : 0.1))

      Row {
        id: actions
        anchors.centerIn: parent
        spacing: Style.space(2)

        Ui.PanelActionButton {
          visible: !root.note && !root.done
          iconText: root.running ? "󰏤" : "󰐊"
          tooltipText: root.strings.t(root.running ? "task.pause" : "task.start")
          foreground: root.running ? root.accent : root.fg
          hoverColor: root.accent
          onClicked: root.view.toggleTimer(root.item.id)
        }
        Ui.PanelActionButton {
          visible: !root.note && !root.fromJira && root.item.status === "in_progress"
          iconText: "󰕌"
          tooltipText: root.strings.t("task.reset")
          foreground: root.fg
          onClicked: root.view.resetTask(root.item.id)
        }
        Ui.PanelActionButton {
          visible: root.held !== null
          iconText: "󰙅"
          tooltipText: root.strings.t("task.subtasks")
          foreground: root.fg
          onClicked: root.view.go(root.item.id)
        }
        Ui.PanelActionButton {
          visible: !root.note && !root.fromJira
          iconText: "󰉋"
          tooltipText: root.strings.t("task.group")
          foreground: root.picking ? root.accent : root.fg
          onClicked: root.view.pick(root.item.id)
        }
        Ui.PanelActionButton {
          visible: root.fromJira
          iconText: "󰁔"
          tooltipText: root.strings.t("task.status")
          foreground: root.change !== null ? root.accent : root.fg
          onClicked: root.view.pick(root.item.id)
        }
        Ui.PanelActionButton {
          visible: root.fromJira
          iconText: "󰏌"
          tooltipText: root.strings.t("task.open")
          foreground: root.fg
          onClicked: root.view.openTask(root.item.id)
        }
        Ui.PanelActionButton {
          visible: root.note
          iconText: "󰆏"
          tooltipText: root.strings.t("item.copy")
          foreground: root.fg
          onClicked: root.view.copy(root.content)
        }
        Ui.PanelActionButton {
          visible: !root.fromJira || root.view.editor !== null
          iconText: "󰏫"
          tooltipText: root.strings.t(root.fromJira ? "edit.open" : "item.edit")
          foreground: root.fg
          onClicked: root.view.change(root.item.id)
        }
        Ui.PanelActionButton {
          visible: !root.fromJira || root.view.editor !== null
          iconText: "󰅖"
          tooltipText: root.strings.t(root.fromJira ? "delete.open" : "item.delete")
          foreground: root.fg
          hoverColor: Commons.Color.urgent
          onClicked: root.view.remove(root.item.id, root.note)
        }
      }
    }
  }

  Loader {
    id: picker
    active: root.picking
    anchors.top: line.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.leftMargin: Style.space(36) + root.inset
    anchors.rightMargin: Style.space(10)
    sourceComponent: GroupPicker {
      places: root.view.placesFor(root.item.id)
      strings: root.strings
      current: root.item.parentId || root.item.groupId
      onPicked: function(groupId) { root.view.moveTask(root.item.id, groupId) }
      onCreated: function(name) {
        // Creating the group rebuilds the list, and this row with it.
        var view = root.view
        var id = root.item.id
        view.moveTask(id, view.createGroup(name))
      }
    }
  }

  Loader {
    id: ask
    active: root.sends !== null
    anchors.top: line.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.leftMargin: Style.space(36) + root.inset
    anchors.rightMargin: Style.space(10)
    sourceComponent: AskJira {
      sends: root.sends || { name: "", key: "", subtasks: 0 }
      strings: root.strings
      types: root.view.asked ? root.view.typesOf(root.view.asked) : []
      type: root.view.asked ? root.view.pickedType(root.view.asked) : null
      onTypePicked: function(id) { root.view.pickType(root.view.asked, id) }
      onAgreed: root.view.moveAsked(true)
      onKeptHere: root.view.moveAsked(false)
      onCancelled: root.view.dontMove()
    }
  }

  Loader {
    id: statusPicker
    active: root.change !== null
    anchors.top: line.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.leftMargin: Style.space(36) + root.inset
    anchors.rightMargin: Style.space(10)
    sourceComponent: StatusPicker {
      change: root.change || { options: [], busy: false, problem: "" }
      strings: root.strings
      onPicked: function(option) { root.view.changeStatus(root.item.id, option) }
      onOpenRequested: root.view.openTask(root.item.id)
    }
  }

  Loader {
    id: editForm
    active: root.changing
    anchors.top: line.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.leftMargin: Style.space(36) + root.inset
    anchors.rightMargin: Style.space(10)
    onLoaded: Qt.callLater(function() { if (root.changing) root.view.reveal(root) })
    onHeightChanged: Qt.callLater(function() { if (root.changing) root.view.reveal(root) })
    sourceComponent: EditForm {
      draft: root.view.draft
      strings: root.strings
      tint: root.tint
      onDone: editor.forceActiveFocus()
      onCancelled: root.view.closeEditor()
      onPopupOpened: function(item) { root.view.makeRoom(item) }
      onFollowed: function(url) { root.view.openLink(url) }
    }
  }

  Loader {
    id: askDelete
    active: root.removal !== null
    anchors.top: statusPicker.active ? statusPicker.bottom : line.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.leftMargin: Style.space(36) + root.inset
    anchors.rightMargin: Style.space(10)
    sourceComponent: AskDelete {
      removal: root.removal || { about: null, busy: false, going: false, news: false, problem: "", detail: "" }
      epic: false
      strings: root.strings
      onAgreed: root.view.editor.confirmDelete()
      onCancelled: root.view.dontDelete()
    }
  }

  // Why a new title isn't in Jira, with what was typed.
  Loader {
    id: titleTrouble
    active: root.retitled !== null && root.retitled.problem !== ""
    anchors.top: askDelete.active ? askDelete.bottom : statusPicker.active ? statusPicker.bottom : line.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.leftMargin: Style.space(36) + root.inset
    anchors.rightMargin: Style.space(10)
    sourceComponent: Column {
      spacing: Style.space(6)

      Text {
        width: parent.width
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        text: root.retitled ? root.strings.t("edit.notSaved").arg(root.retitled.title) + " "
          + root.strings.t((["denied", "gone"].indexOf(root.retitled.problem) >= 0 ? "edit.error." : "create.error.") + root.retitled.problem)
          + (root.retitled.detail ? " " + root.retitled.detail : "") : ""
        color: Commons.Color.urgent
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
      }
      Row {
        spacing: Style.space(4)

        Ui.Button {
          text: root.strings.t("create.retry")
          bordered: true
          foreground: root.fg
          fontSize: Style.font.bodySmall
          onClicked: root.view.editor.retitle(root.item.id, root.retitled.title)
        }
        Ui.Button {
          text: root.strings.t("setup.cancel")
          foreground: Util.alpha(root.fg, 0.75)
          fontSize: Style.font.bodySmall
          onClicked: root.view.editor.setTitle(root.item.id, null)
        }
      }
    }
  }

  Loader {
    id: trouble
    active: root.create !== null && root.create.problem !== ""
    anchors.top: picker.active ? picker.bottom : ask.active ? ask.bottom : line.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.leftMargin: Style.space(36) + root.inset
    anchors.rightMargin: Style.space(10)
    sourceComponent: CreateTrouble {
      task: root.item
      filled: Create.filled(root.view.tasksData, root.item)
      place: Create.placeOf(root.view.tasksData, root.item)
      creator: root.view.jira ? root.view.jira.creator : null
      strings: root.strings
      onRetried: function(values) { root.view.retryCreate(root.item.id, values) }
      onKeptHere: root.view.keepHere(root.item.id)
      onPopupOpened: function(item) { root.view.makeRoom(item) }
      onFollowed: function(url) { root.view.openLink(url) }
    }
  }
}

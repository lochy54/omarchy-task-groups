import QtQuick
import QtQuick.Controls as QQC
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui as Ui
import "Model.js" as Model
import "Create.js" as Create
import "Edit.js" as Edit
import "Jira.js" as Jira

// Groups down the side, the chosen group's tasks beside them, and the running
// timer along the bottom.
Item {
  id: root

  required property var store       // null until the bar hands one over
  required property var strings
  property bool shown: false
  property alias input: input
  // Saves widget settings: function(changes) -> bool. See SettingsView.
  property var saveSettings: null
  property var settings: ({})
  signal closeRequested()

  property string chosen: "all"      // "all" | "none" | "notes" | "guide" | "settings" | a group's id, or a task's for its subtasks
  property string editingId: ""
  property string pickingId: ""
  property var asking: null          // { id, place }: a move that would send a task to Jira
  property string cursorId: ""       // the row the keyboard is on
  property string dragId: ""
  property string dropView: ""
  property bool namingGroup: false
  property bool renaming: false
  property bool making: false        // a new group, with Jira on: its name goes where the page's title is
  property var typedTitle: null      // { id, text }: a title of the user's own being changed
  signal resumed()                   // open again, with something still to finish
  // Typing what the running session is about: the task it belongs to, so the
  // words never end up on another one.
  property string commentingId: ""
  property string commentBefore: ""
  readonly property bool commenting: running !== null && running.id === commentingId
  property string status: "todo"     // the tab asked for, by id: see Model.tabs
  property var undoBefore: null
  property var undoAfter: null
  property int undoTasks: -1         // tasks deleted along with a group
  property double now: Date.now()

  readonly property var tasksData: store ? store.data_ : Model.empty()
  readonly property var group: searching ? null : Model.find(tasksData.groups, chosen)
  // The task whose subtasks are shown, and the group shown or that it's in.
  readonly property var branch: {
    var task = group || searching ? null : Model.find(tasksData.tasks, chosen)
    return task && !task.parentId ? task : null
  }
  readonly property var home: branch ? Model.find(tasksData.groups, branch.groupId) : group
  // The Jira issue this page is about, or "".
  readonly property string pageKey: branch ? (branch.jira ? branch.jira.key : "") : group && group.jira ? group.jira.key : ""
  // Falls back to "all" if the chosen group was deleted on another monitor.
  readonly property string page: searching ? "search" : ["all", "none", "notes", "guide", "settings"].indexOf(chosen) >= 0 || group || branch ? chosen : "all"
  // The sidebar's rows, replaced only when they differ: typing a comment
  // changes the data at every key.
  readonly property var newTree: Model.tree(tasksData, branch ? chosen : "")
  property var tree: []
  onNewTreeChanged: {
    if (Model.same(newTree, tree)) return
    // New rows would put the sidebar back at its top.
    var at = sideFlick.contentY
    tree = newTree
    Qt.callLater(function() {
      side.forceLayout()
      sideFlick.contentY = Math.max(0, Math.min(at, sideFlick.contentHeight - sideFlick.height))
    })
  }

  // The sidebar scrolls to the row picked, and stays put otherwise.
  onPageChanged: Qt.callLater(revealPicked)
  onCursorIdChanged: Qt.callLater(revealPicked)
  function revealPicked() {
    side.forceLayout()
    var picked = null
    for (var i = 0; i < side.children.length; i++) {
      var child = side.children[i]
      if (child.selected === true && (!picked || child.view === cursorId)) picked = child
    }
    if (picked) sideFlick.reveal(picked)
  }
  Component.onCompleted: tree = newTree
  readonly property bool foldable: tree.some(function(r) { return r.holds })
  readonly property bool notes: page === "notes"
  // Typing in the search field shows what it finds in place of the page, which
  // comes back when it's emptied.
  readonly property bool searching: searchField.text.trim() !== ""
  readonly property var found: searching ? Model.search(tasksData, searchField.text) : { groups: [], sections: [], notes: [] }
  readonly property bool guide: page === "guide" || page === "settings" // without tasks
  readonly property int page_: 100 // rows shown at first, and per "show more"
  property int limit: page_
  // The tabs of this page, and the open one: a page without the tab asked for
  // opens the first of the same kind.
  readonly property var tabList: Model.tabs(tasksData, page)
  readonly property var tab: Model.tabFor(tabList, status)
  readonly property var capped: Model.capSections(notes || guide ? [] : searching ? found.sections : Model.sections(tasksData, page, tab.id, tabList), limit)
  readonly property var sections: capped.sections
  readonly property var shownNotes: notes ? tasksData.notes.slice(0, limit) : found.notes.slice(0, page_)
  readonly property int hidden: notes ? Math.max(0, tasksData.notes.length - limit) : capped.hidden
  readonly property var running: Model.runningTask(tasksData)
  readonly property var tally: notes || guide || searching ? { total: 0, done: 0, open: 0 } : Model.tally(tasksData, page)
  readonly property bool canUndo: undoAfter !== null && undoAfter === tasksData
  readonly property color fg: Commons.Color.popups.text
  readonly property color accent: Commons.Color.accent

  // ---- Jira, run by the shared Store; null with a Store of the widget's own
  readonly property var jira: store && store.jira ? store.jira : null
  readonly property string jiraState: jira ? jira.state : "off"
  readonly property var updates: store && store.updates ? store.updates : null
  // What a task typed here is made as in Jira, or null when it stays here: the
  // project and "task" or "subtask".
  readonly property var makes: {
    if (!jira || jiraState === "off" || jiraState === "setup" || searching) return null
    if (page === "none") return looseInJira && looseProject ? { project: looseProject, kind: "task" } : null
    if (branch) return branch.jira || branch.create ? { project: Model.projectOf(tasksData, branch), kind: "subtask" } : null
    return group && group.jira ? { project: Jira.project(group.jira.key), kind: "task" } : null
  }
  // Under No group, a task is made in Jira only while this is ticked, in this
  // project: the one picked, or the one most used here.
  property bool looseInJira: false
  property string pickedProject: ""
  property bool projectMissing: false
  readonly property bool looseOffered: jira !== null && jiraState !== "off" && jiraState !== "setup" && page === "none"
  readonly property string looseProject: {
    var all = jira ? jira.creator.projects : []
    function there(key) { return key !== "" && (all.length === 0 || all.some(function(p) { return p.value === key })) }
    var usual = Model.usualProject(tasksData)
    return there(pickedProject) ? pickedProject : there(usual) ? usual : all.length === 1 ? all[0].value : ""
  }
  onLooseProjectChanged: if (looseProject) projectMissing = false
  function setLooseInJira(on) {
    looseInJira = on
    projectMissing = false
    if (on) jira.creator.loadProjects()
    focusInput()
  }
  // The same for a move being asked about.
  readonly property var asked: {
    var sends = asking && jira ? Model.sendsToJira(tasksData, asking.id, asking.place) : null
    return sends ? { project: sends.project, kind: Model.find(tasksData.groups, asking.place) ? "task" : "subtask" } : null
  }
  readonly property string wantTypes: !shown ? "" : asked ? asked.project : makes ? makes.project : ""
  onWantTypesChanged: if (wantTypes) jira.creator.needTypes(wantTypes)
  property var picks: ({})           // the types picked since the panel opened, by project and kind

  function typesOf(where) { return where && jira ? jira.creator.types[where.project + "/" + where.kind] || [] : [] }
  // The type picked there, or the usual one: null before Jira has said.
  function pickedType(where) {
    var all = typesOf(where)
    return all.length > 0 ? Model.find(all, picks[where.project + "/" + where.kind]) || all[0] : null
  }
  function pickType(where, id) {
    var next = Object.assign({}, picks)
    next[where.project + "/" + where.kind] = id
    picks = next
  }
  function nextType() {
    var all = typesOf(makes)
    if (all.length > 1) pickType(makes, all[(all.indexOf(pickedType(makes)) + 1) % all.length].id)
  }
  // As Model.forJira() takes it.
  function orderType(where) {
    var type = pickedType(where)
    return type ? Object.assign({ "for": where.project + "/" + where.kind }, type) : null
  }

  // The fields asked for what's being typed, besides its title. They start
  // with its usual choices, the last answers and what the epic's group remembers.
  readonly property var makesType: pickedType(makes)
  readonly property string makesKey: makes && makesType ? jira.creator.metaKey(makes.project, makes.kind, makesType.id) : ""
  readonly property var makesMeta: makesKey ? jira.creator.metas[makesKey] || null : null
  readonly property var makesFields: makesMeta ? Create.quick(makesMeta.fields) : []
  onMakesKeyChanged: if (makesKey && shown) jira.creator.needTaskMeta(makes.project, makes.kind, makesType.id)
  readonly property var remembered: home && home.jira && home.jira.fill ? home.jira.fill : {}
  property var typed: ({})           // what the user put in, by field id
  property var fieldsWrong: []
  readonly property var fieldValues: makesMeta ? Object.assign(Create.startOf(makesMeta, jira.creator.answers[makesKey]), remembered, typed) : {}

  readonly property var peopleThere: makes ? jira.creator.people[makes.project] || [] : []
  function typeField(id, value) {
    var next = Object.assign({}, typed)
    next[id] = value
    typed = next
    fieldsWrong = fieldsWrong.filter(function(w) { return w !== id })
  }
  function forgetFields() {
    typed = {}
    fieldsWrong = []
  }

  readonly property var queuedKeys: {
    var keys = {}
    ;(tasksData.pendingWorklogs || []).forEach(function(w) { if (w.problem === "" && w.issueKey) keys[w.issueKey] = true })
    return keys
  }
  readonly property int refusedCount: Jira.unsendable(tasksData).length
  readonly property int waitingCount: (tasksData.pendingWorklogs || []).length - refusedCount
  // What the line at the foot of the sidebar says, and whether it's a problem.
  readonly property var jiraLine: {
    var s = jiraState
    if (s === "off") return { text: "", bad: false }
    if (s === "setup") return { text: strings.t("jira.setup"), bad: true }
    if (s === "error") return { text: strings.t("jira.error." + jira.problem), bad: true }
    if (refusedCount > 0) return { text: strings.tn("jira.refusedCount", refusedCount).arg(Commons.I18n.formatNumber(refusedCount, 0)), bad: true }
    if (tasksData.jiraQueueFull) return { text: strings.t("jira.queueFull"), bad: true }
    if (s === "syncing") return { text: strings.t("jira.syncing"), bad: false }
    if (waitingCount > 0) return { text: strings.tn("jira.queue", waitingCount).arg(Commons.I18n.formatNumber(waitingCount, 0)), bad: false }
    if (tasksData.jiraHidden > 0) return { text: strings.tn("jira.hidden", tasksData.jiraHidden).arg(Commons.I18n.formatNumber(tasksData.jiraHidden, 0)), bad: true }
    return { text: strings.t("jira.connected").arg(tasksData.jiraAccount ? tasksData.jiraAccount.displayName : ""), bad: false }
  }

  // Groups and tasks from Jira follow Jira: they aren't moved here, and what
  // the user changes or deletes is changed in Jira first, then here.
  function fromJira(id) {
    var task = Model.find(tasksData.tasks, id)
    return !!(task && task.jira)
  }

  function hasQueuedTime(task) {
    return task.timeSpentSeconds > 0 && queuedKeys[Model.worklogTarget(tasksData, task)] === true
  }

  // A group's colour: the theme's accent, turned round the wheel by slot.
  function tint(groupId) {
    var g = Model.find(tasksData.groups, groupId)
    if (!g) return Util.alpha(fg, 0.7)
    var hue = (Math.max(0, accent.hslHue) + 0.12 + g.slot * 0.382) % 1
    return Qt.hsla(hue, Util.clamp(accent.hslSaturation, 0.4, 0.65), Util.clamp(accent.hslLightness, 0.45, 0.72), 1)
  }

  readonly property color pageTint: home ? tint(home.id) : accent

  function begin() {
    now = Date.now()
    projectMissing = false
    if (input.text.trim() === "") {
      picks = ({})
      looseInJira = false
      forgetFields()
    }
    // Jira may have been turned off, or the task may be gone.
    if (draft.issueId !== "" && (draft.issue === null || draft.progress === null)) draft.close()
    if (editingId !== "" && titleHere(editingId) === null) editingId = ""
    if (editingId === "" && draft.issueId === "" && !makingHere) return focusInput()
    Qt.callLater(function() { root.resumed() })
  }

  function titleHere(id) {
    var task = Model.find(tasksData.tasks, id), note = Model.find(tasksData.notes, id)
    return task ? task.title : note ? note.text : null
  }

  // The panel is closing: what's only being looked at goes, and what was typed
  // and not saved is still there when it opens again.
  function pause() {
    closeMenu()
    pickingId = ""
    asking = null
    cursorId = ""
    namingGroup = false
    renaming = false
    commentingId = ""
    closeChange()
    if (editor) editor.cancelDelete()
    if (!draft.dirty) draft.close()
    if (typedTitle === null || typedTitle.text === titleHere(editingId)) stopTyping()
    if (!newGroup.filled) making = false
    if (editingId === "" && draft.issueId === "") searchField.text = ""
  }
  function stopTyping() {
    editingId = ""
    typedTitle = null
  }

  function reset() {
    closeMenu()
    forgetFields()
    stopTyping()
    draft.close()
    making = false
    newGroup.clear()
    pause()
  }

  function focusInput() {
    cursorId = ""
    Qt.callLater(function() {
      if (root.searching) searchField.forceActiveFocus()
      else if (root.page === "settings") settingsView.focusPage()
      else (root.guide ? guideView : input).forceActiveFocus()
    })
  }

  function refocus() {
    if (cursorId === "") focusInput()
    else Qt.callLater(function() { keys.forceActiveFocus() })
  }

  function go(view) {
    reset()
    chosen = view
    limit = page_
    flick.contentY = 0
    focusInput()
  }

  // From the tree: a group or a task with subtasks opens its page; any other
  // task is shown where it is, with the cursor on it.
  function goTo(row) {
    if (row.more > 0) return go(row.goes)
    if (row.depth === 0 || row.branch) return go(row.id)
    var task = Model.find(tasksData.tasks, row.id)
    if (!task) return
    reset()
    chosen = task.parentId || task.groupId || "none"
    var tabs = Model.tabs(tasksData, chosen)
    status = Model.tabOf(tabs, task)
    var at = Model.sections(tasksData, chosen, status, tabs).reduce(function(all, s) { return all.concat(s.tasks) }, []).findIndex(function(t) { return t.id === row.id })
    limit = Math.max(page_, at + 1)
    flick.contentY = 0
    // Once its row is there, so that it scrolls into view.
    Qt.callLater(function() {
      cursorId = row.id
      keys.forceActiveFocus()
    })
  }

  function goNext(step) {
    var pages = tree.filter(function(r) { return r.more === 0 && (r.depth === 0 || r.branch || r.id === page) })
    var views = ["all"].concat(pages.map(function(r) { return r.id }), ["notes", "guide", "settings"])
    go(views[(views.indexOf(page) + step + views.length) % views.length])
  }

  // The status being chosen for this task, or why it didn't change.
  function changeOf(id) {
    if (jira) return jira.change && jira.change.taskId === id ? jira.change : null
    return alone === id ? { options: [], busy: false, problem: "unavailable" } : null
  }
  property string alone: ""          // the task asked about with no Jira to ask

  function changeStatus(id, want) {
    if (jira) jira.changeStatus(id, want)
    else alone = id
  }

  function closeChange() {
    alone = ""
    if (jira) jira.closeChange()
  }

  function openIssue(key) {
    var url = Model.issueUrl(tasksData, key)
    if (!url) return
    openLink(url)
  }
  function openLink(url) {
    Qt.openUrlExternally(url)
    closeRequested()
  }

  function openTask(id) {
    var task = Model.find(tasksData.tasks, id)
    if (task) openIssue(Model.worklogTarget(tasksData, task))
  }

  // ---- changes

  // False if the Store refused the change: no file yet, or past its limits.
  function save(next) { return !!store && store.apply(next) }

  function submit(text) {
    if (text.trim() === "") return false
    if (notes) return save(Model.addNote(tasksData, text, Model.newId(), Date.now()))
    // Meant for Jira, so not kept here only for want of a project.
    if (looseOffered && looseInJira && !makes) {
      projectMissing = true
      return false
    }
    var fill = null
    if (makes && makesMeta) {
      // Jira wouldn't take it like this.
      fieldsWrong = Create.wrong(makesFields, fieldValues)
      if (fieldsWrong.length > 0) {
        typePicker.enter(fieldsWrong[0])
        return false
      }
      // The ones that aren't shown still follow the epic.
      fill = Object.assign({}, remembered)
      makesFields.forEach(function(f) { fill[f.id] = fieldValues[f.id] === undefined ? "" : fieldValues[f.id] })
    }
    status = "todo"
    var id = Model.newId()
    // One typed in an epic's group, or in a task that's in Jira, is made there
    // too: the field says so.
    return save(Model.forJira(Model.addTask(tasksData, text, group || branch ? page : "", id, Date.now()), id, orderType(makes), looseOffered && makes ? makes.project : "", fill))
  }

  function retryCreate(id, values) { save(Create.retry(tasksData, id, values)) }

  function keepHere(id) { save(Create.keepHere(tasksData, id)) }

  function show(next) {
    status = next
    limit = page_
    editingId = ""
    pickingId = ""
    draft.close()
    asking = null
    flick.contentY = 0
    focusInput()
  }

  function showNext(step) {
    var i = tabList.indexOf(tab) + step
    if (!notes && !guide && !searching && i >= 0 && i < tabList.length) show(tabList[i].id)
  }

  // Acting on the row under the cursor can move it to another tab, so the
  // cursor steps to its neighbour first.
  function leaveRow(id) {
    if (cursorId !== id) return
    var list = rows()
    var at = list.findIndex(function(t) { return t.id === id })
    var next = list[at + 1] || list[at - 1]
    if (next) cursorId = next.id
    else focusInput()
  }

  function resetTask(id) {
    leaveRow(id)
    save(Model.setStatus(tasksData, id, "todo", Date.now()))
  }

  function toggleTimer(id) {
    var task = Model.find(tasksData.tasks, id)
    if (!task) return
    if (task.status === "todo" && !task.jira) leaveRow(id)
    now = Date.now()
    var starting = !task.timer.isRunning && task.status !== "done"
    if (!save(Model.toggleTimer(tasksData, id, now))) return
    commentingId = ""
    // Work has begun, so Jira should say so too.
    if (starting && task.jira && task.status === "todo" && jiraState !== "off" && jiraState !== "setup")
      changeStatus(id, { status: "in_progress" })
  }

  function toggleDone(id) {
    var task = Model.find(tasksData.tasks, id)
    if (!task) return
    if (task.jira) {
      save(Model.pauseTask(tasksData, id, Date.now()))
      return changeStatus(id, { status: task.status === "done" ? "todo" : "done" })
    }
    leaveRow(id)
    save(Model.setStatus(tasksData, id, task.status === "done" ? "todo" : "done", Date.now()))
  }

  // Where a task goes next: a group for one of your own, a status for Jira's.
  function pick(id) {
    asking = null
    if (!fromJira(id)) pickingId = pickingId === id ? "" : id
    else if (changeOf(id)) closeChange()
    else changeStatus(id, null)
  }

  function saveComment(text) {
    if (commenting) save(Model.setComment(tasksData, commentingId, text))
    commentingId = ""
    refocus()
  }

  // Where a task of your own can go: a group, or a task that holds others.
  function placesFor(id) {
    return Model.tree(tasksData, "").filter(function(r) { return r.id !== "none" && (r.depth === 0 || r.branch) && Model.accepts(tasksData, r.id, id) })
  }

  // place: a group's id, a task's, or "" for no group. A task written to stay
  // here goes to Jira only if the user says so.
  function moveTask(id, place) {
    pickingId = ""
    asking = null
    if (fromJira(id)) return refocus()
    if (Model.sendsToJira(tasksData, id, place)) asking = { id: id, place: place }
    else save(Model.setGroup(tasksData, id, place, Date.now()))
    refocus()
  }

  // The answer to that: whether Jira gets it too.
  function moveAsked(toJira) {
    var id = asking.id, place = asking.place, type = orderType(asked)
    asking = null
    // Its place may have gone meanwhile.
    if (Model.find(tasksData.tasks, id) && (Model.find(tasksData.groups, place) || Model.find(tasksData.tasks, place))) {
      var next = Model.setGroup(tasksData, id, place, Date.now())
      save(toJira ? Model.forJira(next, id, type) : next)
    }
    refocus()
  }

  function dontMove() {
    asking = null
    refocus()
  }

  // The new group's id, or that of the group already called this.
  function createGroup(name) {
    var existing = Model.groupNamed(tasksData, name)
    if (existing) return existing.id
    var id = Model.newId()
    save(Model.addGroup(tasksData, name, id))
    return id
  }

  function removeWithUndo(next) {
    undoBefore = tasksData
    undoTasks = -1
    save(next)
    undoAfter = tasksData
    undoTimer.restart()
  }

  function remove(id, note) {
    if (!note && fromJira(id)) return askDelete(id)
    leaveRow(id)
    removeWithUndo(note ? Model.removeNote(tasksData, id) : Model.removeTask(tasksData, id))
  }

  function openSubtasks(id) {
    var task = Model.find(tasksData.tasks, id)
    if (task) go(task.parentId || id)
  }

  function setFolded(id, folded) {
    if (folded && branch && (branch.groupId || "none") === id) go(id)
    save(Model.setFolded(tasksData, id, folded))
  }

  function removeGroup() {
    var id = page
    if (!group || group.jira) return
    var amount = Model.tally(tasksData, id).total
    go("all")
    removeWithUndo(Model.removeGroup(tasksData, id))
    undoTasks = amount
  }

  function undo() {
    if (canUndo) save(undoBefore)
    undoAfter = null
    undoBefore = null
  }

  function edit(id) {
    if (fromJira(id) && !editor) return
    draft.close()
    if (editor) editor.setTitle(id, null)
    pickingId = ""
    typedTitle = null
    editingId = id
  }

  // The pencil: for what's in Jira, all that can be changed there.
  function change(id) {
    if (fromJira(id)) openEditor(id)
    else edit(id)
  }

  function stopEditing() {
    stopTyping()
    refocus()
  }

  function saveEdit(id, text, note) {
    stopEditing()
    if (!note && fromJira(id)) return editor ? editor.retitle(id, text) : undefined
    save(note ? Model.editNote(tasksData, id, text) : Model.editTask(tasksData, id, text))
  }

  // ---- changing and deleting what's in Jira

  readonly property var editor: jira ? jira.editor : null

  // The new title of this row on its way to Jira, or why it didn't get there.
  function titleOf(id) { return editor ? editor.titles[id] || null : null }

  // The deletion being asked about in this row.
  function removalOf(id) { return editor && editor.removal && editor.removal.id === id ? editor.removal : null }

  function askDelete(id) {
    if (!editor) return
    pickingId = ""
    editingId = ""
    closeChange()
    draft.close()
    editor.askDelete(id)
  }

  function dontDelete() {
    if (editor) editor.cancelDelete()
    refocus()
  }

  // All that can be changed in Jira: the title right where it's shown, in its
  // row or at the top of its own page, and the rest in a line under it.
  readonly property alias draft: draft
  function openEditor(id) {
    if (draft.issueId === id) return closeEditor()
    if (!editor || !Edit.issueOf(tasksData, id)) return
    pickingId = ""
    editingId = ""
    closeChange()
    editor.cancelDelete()
    draft.open(id)
  }
  function closeEditor() {
    closeMenu()
    draft.close()
    refocus()
  }
  readonly property bool draftingPage: !searching && draft.issueId === page
  readonly property bool makingHere: making && !searching && !guide
  readonly property bool changingPage: makingHere || draftingPage || (!searching && removalOf(page) !== null)

  function makeGroup() {
    if (makingHere) return newName.forceActiveFocus()
    if (guide || searching) go("all")
    pickingId = ""
    stopTyping()
    draft.close()
    if (editor) editor.cancelDelete()
    making = true
    Qt.callLater(function() { newName.forceActiveFocus() })
  }

  function copy(text) { Quickshell.clipboardText = text }

  // ---- keyboard cursor

  function rows() {
    if (notes) return shownNotes
    var out = []
    sections.forEach(function(s) { out = out.concat(s.tasks) })
    return out.concat(shownNotes)
  }

  function isNote(id) { return Model.find(tasksData.notes, id) !== null }

  function moveCursor(step) {
    var list = rows()
    var at = list.findIndex(function(t) { return t.id === cursorId })
    var next = at + step
    if (next < 0) return focusInput()
    if (next >= list.length) return
    cursorId = list[next].id
    keys.forceActiveFocus()
  }

  function reveal(row) {
    var y = row.mapToItem(list, 0, 0).y
    if (y < flick.contentY) flick.contentY = y
    else if (y + row.height > flick.contentY + flick.height) flick.contentY = y + row.height - flick.height
  }

  // Scrolls a form up when the menu that just opened would end below the panel.
  property real menuRoom: 0          // how far past its end that may go
  property QtObject openMenu: null
  function closeMenu() {
    if (openMenu && openMenu.popupOpen) openMenu.close()
    openMenu = null
  }
  function makeRoom(item) {
    openMenu = item
    var past = item.mapToItem(root, 0, item.height).y + Style.space(250) - root.height
    if (past <= 0) return
    var area = changingPage ? pageChange : flick
    menuRoom = Style.space(250)
    area.contentY += Math.min(past, Math.max(0, item.mapToItem(area, 0, 0).y))
  }

  // ---- dragging a task onto the sidebar

  function dragStart(id, text) {
    if (fromJira(id)) return
    asking = null
    dragId = id
    ghostText.text = text
  }

  function dragMove(point) {
    ghost.x = point.x + Style.space(10)
    ghost.y = point.y + Style.space(6)
    dropView = ""
    for (var i = 0; i < side.children.length; i++) {
      var child = side.children[i]
      if (child.view === undefined || !child.visible || !child.drops || !Model.accepts(tasksData, child.view, dragId)) continue
      var p = side.mapFromItem(root, point.x, point.y)
      if (p.x >= 0 && p.x <= side.width && p.y >= child.y && p.y < child.y + child.height) dropView = child.view
    }
  }

  function dragEnd() {
    var id = dragId
    var to = dropView
    dragId = ""
    dropView = ""
    if (id && to) moveTask(id, to === "none" ? "" : to)
  }

  Timer {
    interval: 1000
    repeat: true
    running: root.shown && root.running !== null
    onTriggered: root.now = Date.now()
  }

  Timer {
    id: undoTimer
    interval: 15000
    onTriggered: {
      root.undoAfter = null
      root.undoBefore = null
    }
  }

  // Keys that reach here from the input, or while the cursor is on a row.
  Keys.onPressed: function(event) {
    if (event.key === Qt.Key_Escape && root.asking) root.dontMove()
    else if (event.key === Qt.Key_Escape && root.editor && root.editor.removal && !root.editor.removal.going) root.dontDelete()
    else if (event.key === Qt.Key_Escape && root.makingHere) newGroup.cancel()
    else if (event.key === Qt.Key_Escape && draft.issueId !== "") root.closeEditor()
    else if (event.key === Qt.Key_Escape) root.closeRequested()
    else if (event.key === Qt.Key_Backtab || (event.key === Qt.Key_Tab && event.modifiers & Qt.ShiftModifier)) root.goNext(-1)
    else if (event.key === Qt.Key_Tab) root.goNext(1)
    else if (event.modifiers & Qt.ControlModifier && event.key >= Qt.Key_1 && event.key <= Qt.Key_9 && !root.notes && !root.guide && !root.searching) {
      var wanted = root.tabList[event.key - Qt.Key_1]
      if (wanted) root.show(wanted.id)
    }
    else if (event.key === Qt.Key_O && event.modifiers & Qt.ControlModifier && root.pageKey) root.openIssue(root.pageKey)
    else if (event.key === Qt.Key_F && event.modifiers & Qt.ControlModifier) searchField.start()
    else if (event.key === Qt.Key_T && event.modifiers & Qt.ControlModifier && root.makes) root.nextType()
    else if (event.key === Qt.Key_Z && event.modifiers & Qt.ControlModifier && root.canUndo) root.undo()
    else return
    event.accepted = true
  }

  Item {
    id: keys
    Keys.onPressed: function(event) {
      var id = root.cursorId
      var note = root.isNote(id)
      event.accepted = true
      if (event.key === Qt.Key_Left) root.showNext(LayoutMirroring.enabled ? 1 : -1)
      else if (event.key === Qt.Key_Right) root.showNext(LayoutMirroring.enabled ? -1 : 1)
      else if (event.key === Qt.Key_Down || event.key === Qt.Key_J) root.moveCursor(1)
      else if (event.key === Qt.Key_Up || event.key === Qt.Key_K) root.moveCursor(-1)
      else if (event.key === Qt.Key_E) root.change(id)
      else if (event.key === Qt.Key_Delete) root.remove(id, note)
      else if (event.key === Qt.Key_Slash) searchField.start()
      else if (!note && event.key === Qt.Key_Space) root.toggleDone(id)
      else if (!note && (event.key === Qt.Key_Return || event.key === Qt.Key_Enter)) root.toggleTimer(id)
      else if (!note && event.key === Qt.Key_M) root.pick(id)
      else if (!note && event.key === Qt.Key_O) root.openTask(id)
      else if (!note && event.key === Qt.Key_S) root.openSubtasks(id)
      else event.accepted = false
    }
  }

  // ---- sidebar

  Item {
    id: sidebar
    anchors.left: parent.left
    anchors.top: parent.top
    anchors.bottom: footer.top
    width: Style.space(230)

    Ui.TextField {
      id: searchField
      width: parent.width
      foreground: root.fg
      placeholderText: root.strings.t("search.placeholder")
      onTextChanged: {
        root.limit = root.page_
        root.cursorId = ""
        root.renaming = false
        flick.contentY = 0
      }
      onActiveFocusChanged: if (activeFocus) root.cursorId = ""
      onAccepted: root.moveCursor(1)
      Keys.onDownPressed: root.moveCursor(1)
      Keys.onEscapePressed: function(event) {
        event.accepted = root.searching
        text = ""
        if (event.accepted) root.focusInput()
      }
      function start() {
        forceActiveFocus()
        selectAll()
      }
    }

    Flickable {
      id: sideFlick
      anchors.fill: parent
      anchors.topMargin: searchField.height + Style.space(8)
      anchors.bottomMargin: bottomItems.height + Style.space(8)
      contentHeight: side.height
      clip: true
      boundsBehavior: Flickable.StopAtBounds
      QQC.ScrollBar.vertical: QQC.ScrollBar { policy: QQC.ScrollBar.AsNeeded }

      function reveal(item) {
        if (item.y < contentY) contentY = item.y
        else if (item.y + item.height > contentY + height) contentY = item.y + item.height - height
      }

      Column {
        id: side
        width: parent.width
        spacing: Style.space(2)

        SideItem {
          view: "all"
          drops: false
          width: side.width
          label: root.strings.t("view.all")
          amount: Model.tally(root.tasksData, "all").open
          selected: root.page === view
          onChosen: root.go(view)
        }

        Ui.Button {
          visible: !root.namingGroup
          width: side.width
          leftAlign: true
          iconText: "󰐕"
          text: root.strings.t("group.new")
          foreground: Util.alpha(root.fg, 0.75)
          iconSize: Style.font.body
          onClicked: {
            // With Jira on, a new group can be an epic too.
            if (root.jira && root.jiraState !== "off") return root.makeGroup()
            root.namingGroup = true
            groupName.forceActiveFocus()
          }
        }

        Ui.TextField {
          id: groupName
          visible: root.namingGroup
          width: side.width
          maximumLength: 40
          foreground: root.fg
          placeholderText: root.strings.t("group.name")
          onAccepted: {
            var name = text.trim()
            text = ""
            if (name) root.go(root.createGroup(name))
            else cancel()
          }
          function cancel() {
            text = ""
            root.namingGroup = false
            root.focusInput()
          }
          Keys.onEscapePressed: cancel()
        }

        Item { width: 1; height: Style.space(4) }

        Repeater {
          model: root.tree

          SideItem {
            required property var modelData
            view: modelData.id
            width: side.width
            label: modelData.more > 0 ? root.strings.tn("list.more", modelData.more).arg(Commons.I18n.formatNumber(modelData.more, 0))
              : modelData.name || root.strings.t("view.none")
            drops: modelData.more === 0
            depth: modelData.depth
            gutter: root.foldable ? Style.space(12) : 0
            foldable: modelData.holds
            folded: modelData.folded
            badge: modelData.jira && modelData.depth === 0 ? modelData.id : ""
            swatch: modelData.group ? root.tint(modelData.group) : "transparent"
            look: modelData.look || ""
            typeName: modelData.type || ""
            amount: modelData.depth === 0 ? Model.tally(root.tasksData, view).open : modelData.open
            selected: view !== "" && (root.page === view || root.cursorId === view)
            dropTarget: view !== "" && root.dropView === view
            onChosen: root.goTo(modelData)
            onFoldToggled: root.setFolded(view, !folded)
          }
        }
      }
    }

    Column {
      id: bottomItems
      anchors.bottom: parent.bottom
      anchors.bottomMargin: Style.space(4)
      width: parent.width
      spacing: Style.space(2)

      SideItem {
        view: "notes"
        width: parent.width
        label: root.strings.t("view.notes")
        amount: root.tasksData.notes.length
        selected: root.notes
        onChosen: root.go(view)
      }

      SideItem {
        view: "guide"
        width: parent.width
        label: root.strings.t("view.guide")
        selected: root.page === view
        onChosen: root.go(view)
      }

      SideItem {
        view: "settings"
        width: parent.width
        label: root.strings.t("view.settings")
        selected: root.page === view
        onChosen: root.go(view)
      }

      Text {
        id: jiraStatus
        visible: root.jiraLine.text !== ""
        width: parent.width
        leftPadding: Style.space(10)
        rightPadding: Style.space(6)
        topPadding: Style.space(4)
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        maximumLineCount: 2
        elide: Text.ElideRight
        text: root.jiraLine.text
        color: root.jiraLine.bad ? Commons.Color.urgent : Util.alpha(root.fg, 0.55)
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall

        MouseArea {
          anchors.fill: parent
          cursorShape: Qt.PointingHandCursor
          onClicked: {
            settingsView.atJira = true
            root.go("settings")
          }
        }
      }

      Text {
        visible: root.updates !== null && root.updates.version !== ""
        width: parent.width
        leftPadding: Style.space(10)
        rightPadding: Style.space(6)
        topPadding: Style.space(4)
        bottomPadding: Style.space(4)
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        text: !root.updates ? "" : root.updates.stage === "failed" ? root.strings.t("update.failed")
          : root.strings.t("update.version").arg(root.updates.version)
        color: root.updates && root.updates.stage === "failed" ? Commons.Color.urgent : Util.alpha(root.fg, 0.55)
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
      }

      Ui.Button {
        visible: root.updates !== null && root.updates.offer !== ""
        enabled: visible && root.updates.stage !== "updating"
        width: parent.width
        leftAlign: true
        bordered: true
        selected: true
        iconText: "󰚰"
        iconSize: Style.font.body
        foreground: root.fg
        text: !root.updates ? "" : root.updates.stage === "updating" ? root.strings.t("update.updating") : root.strings.t("update.go").arg(root.updates.offer)
        onClicked: root.updates.install()
      }
    }
  }

  Rectangle {
    id: divider
    anchors.left: sidebar.right
    anchors.leftMargin: Style.space(12)
    anchors.top: parent.top
    anchors.bottom: footer.top
    anchors.bottomMargin: Style.space(4)
    width: 1
    color: Util.alpha(root.fg, 0.12)
  }

  // ---- the chosen group

  GuideView {
    id: guideView
    visible: root.page === "guide"
    anchors.fill: main
    strings: root.strings
  }

  SettingsView {
    id: settingsView
    visible: root.page === "settings"
    anchors.fill: main
    strings: root.strings
    settings: root.settings
    saveSettings: root.saveSettings
    store: root.store
  }

  EditDraft {
    id: draft
    store: root.store
    onClosed: root.refocus()
    onIssueIdChanged: root.menuRoom = 0
  }

  Item {
    id: main
    visible: !root.guide
    anchors.left: divider.right
    anchors.leftMargin: Style.space(16)
    anchors.right: parent.right
    anchors.top: parent.top
    anchors.bottom: footer.top

    Item {
      id: head
      width: parent.width
      height: Style.space(34)

      HoverHandler { id: headHover }

      Text {
        id: heading
        visible: !rename.visible && !newName.visible
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        width: Math.min(implicitWidth, parent.width - summary.width - (groupActions.visible ? groupActions.width : epicKey.visible ? epicKey.width + issueActions.anchors.leftMargin + issueActions.width + Style.space(4) : 0) - Style.space(20))
        textFormat: Text.PlainText
        elide: Text.ElideRight
        text: root.group ? root.group.name : root.branch ? Model.cleanLine(root.branch.title, 200) : root.strings.t("view." + root.page)
        color: root.pageTint
        font.family: Style.font.family
        font.pixelSize: Style.font.title
        font.bold: true
      }

      // The key of the epic or the task, where a group of your own has its actions.
      Text {
        id: epicKey
        visible: root.pageKey !== "" && heading.visible
        anchors.left: heading.right
        anchors.leftMargin: Style.space(10)
        anchors.baseline: heading.baseline
        textFormat: Text.PlainText
        text: root.pageKey
        color: Util.alpha(root.fg, 0.5)
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
      }

      TypeMark {
        id: pageType
        readonly property var type: root.branch ? Model.typeOf(root.branch) : null
        look: type && heading.visible ? type.look : ""
        anchors.left: epicKey.right
        anchors.leftMargin: Style.space(8)
        anchors.baseline: heading.baseline

        Text {
          id: pageTypeName
          anchors.left: parent.right
          anchors.leftMargin: Style.space(5)
          anchors.baseline: parent.baseline
          textFormat: Text.PlainText
          text: pageType.type ? pageType.type.name : ""
          color: Util.alpha(root.fg, 0.6)
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
        }
      }

      Row {
        id: issueActions
        visible: epicKey.visible
        anchors.left: epicKey.right
        anchors.leftMargin: pageType.visible ? pageType.width + pageTypeName.width + Style.space(17) : Style.space(4)
        anchors.verticalCenter: parent.verticalCenter
        spacing: Style.space(2)

        Ui.PanelActionButton {
          iconText: "󰏌"
          tooltipText: root.strings.t(root.branch ? "task.open" : "epic.open")
          foreground: root.fg
          onClicked: root.openIssue(epicKey.text)
        }
        Ui.PanelActionButton {
          visible: root.editor !== null
          opacity: headHover.hovered ? 1 : 0.4
          iconText: "󰏫"
          tooltipText: root.strings.t("edit.open")
          foreground: root.fg
          onClicked: root.openEditor(root.page)
        }
        Ui.PanelActionButton {
          visible: root.editor !== null
          opacity: headHover.hovered ? 1 : 0.4
          iconText: "󰅖"
          tooltipText: root.strings.t("delete.open")
          foreground: root.fg
          hoverColor: Commons.Color.urgent
          onClicked: root.askDelete(root.page)
        }
      }

      Row {
        id: groupActions
        visible: root.group !== null && !root.group.jira && heading.visible
        opacity: headHover.hovered ? 1 : 0.4
        anchors.left: heading.right
        anchors.leftMargin: Style.space(8)
        anchors.verticalCenter: parent.verticalCenter
        spacing: Style.space(2)

        Ui.PanelActionButton {
          iconText: "󰏫"
          tooltipText: root.strings.t("group.rename")
          foreground: root.fg
          onClicked: {
            root.renaming = true
            rename.text = root.group.name
            rename.forceActiveFocus()
            rename.selectAll()
          }
        }
        Ui.PanelActionButton {
          iconText: "󰅖"
          tooltipText: root.strings.t("group.delete")
          foreground: root.fg
          hoverColor: Commons.Color.urgent
          onClicked: root.removeGroup()
        }
      }

      Ui.TextField {
        id: rename
        visible: (root.renaming || root.draftingPage) && !root.makingHere
        anchors.left: parent.left
        anchors.right: summary.left
        anchors.rightMargin: Style.space(12)
        anchors.verticalCenter: parent.verticalCenter
        maximumLength: root.draftingPage ? 255 : 40
        foreground: root.draftingPage && draft.nameWrong ? Commons.Color.urgent : root.fg
        // An epic's or a task's title, with the rest of it below.
        readonly property bool drafts: root.draftingPage
        onDraftsChanged: {
          if (!drafts) return
          text = draft.name
          forceActiveFocus()
          draft.fresh = false
        }
        onTextEdited: if (drafts) draft.setName(text)
        Connections {
          target: root
          function onResumed() { if (rename.drafts) rename.forceActiveFocus() }
        }
        Connections {
          target: draft
          function onNameChanged() { if (rename.drafts && rename.text !== draft.name) rename.text = draft.name }
        }
        function finish() {
          root.renaming = false
          root.focusInput()
        }
        onAccepted: {
          if (drafts) return draft.submit()
          root.save(Model.renameGroup(root.tasksData, root.page, text))
          finish()
        }
        Keys.onEscapePressed: drafts ? root.closeEditor() : finish()
        Keys.onTabPressed: function(event) {
          event.accepted = drafts
          if (drafts && pageForm.item) pageForm.item.enter()
        }
      }

      Ui.TextField {
        id: newName
        visible: root.makingHere
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        maximumLength: newGroup.epic ? 255 : 40
        foreground: newGroup.nameWrong ? Commons.Color.urgent : root.fg
        placeholderText: root.strings.t("group.name")
        text: newGroup.name
        onTextEdited: newGroup.setName(text)
        onAccepted: newGroup.submit()
        Keys.onEscapePressed: newGroup.cancel()
        Keys.onTabPressed: newGroup.enter()
        Connections {
          target: root
          function onResumed() { if (newName.visible) newName.forceActiveFocus() }
        }
      }

      Text {
        id: summary
        visible: root.tally.total > 0 && !root.makingHere
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: root.strings.t("view.progress").arg(Commons.I18n.formatNumber(root.tally.done, 0)).arg(Commons.I18n.formatNumber(root.tally.total, 0))
        color: Util.alpha(root.fg, 0.6)
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
      }
    }

    // How much of the group is done.
    Rectangle {
      id: track
      anchors.top: head.bottom
      anchors.topMargin: Style.space(4)
      width: parent.width
      height: Math.max(2, Style.space(2))
      color: Util.alpha(root.fg, 0.12)

      Rectangle {
        anchors.left: parent.left
        height: parent.height
        width: root.tally.total > 0 && !root.makingHere ? parent.width * root.tally.done / root.tally.total : 0
        color: root.pageTint
        Behavior on width { NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }
      }
    }

    Text {
      id: broken
      readonly property string problem: !root.store ? ""
        : root.store.problem === "unreadable" ? "error.file"
        : root.store.problem !== "" ? "error." + root.store.problem
        : root.store.full ? "error.full" : ""
      visible: problem !== ""
      anchors.top: track.bottom
      anchors.topMargin: visible ? Style.space(8) : 0
      height: visible ? implicitHeight : 0
      width: parent.width
      textFormat: Text.PlainText
      wrapMode: Text.Wrap
      text: problem === "" ? "" : problem === "error.full" ? root.strings.t(problem) : root.strings.t(problem).arg(root.store.path)
      color: Commons.Color.urgent
      font.family: Style.font.family
      font.pixelSize: Style.font.bodySmall
    }

    // Changing the epic or the task this page is about, deleting it, or making
    // a new group.
    Flickable {
      id: pageChange
      visible: root.changingPage
      anchors.top: broken.bottom
      anchors.topMargin: visible ? Style.space(12) : 0
      width: parent.width
      height: visible ? Math.min(contentHeight, main.height * 0.7) : 0
      contentHeight: root.makingHere ? newGroup.height : pageForm.height
      bottomMargin: root.menuRoom
      clip: true
      boundsBehavior: Flickable.StopAtBounds
      QQC.ScrollBar.vertical: QQC.ScrollBar { policy: QQC.ScrollBar.AsNeeded }

      Loader {
        id: pageForm
        active: root.changingPage && !root.makingHere
        width: pageChange.width
        sourceComponent: root.draft.issueId === root.page ? changing : deleting
      }
      NewGroup {
        id: newGroup
        visible: root.makingHere
        width: pageChange.width
        store: root.store
        strings: root.strings
        onGroupWanted: function(name) { root.go(root.createGroup(name)) }
        onEpicMade: function(groupId) { if (root.making) root.go(groupId) }
        onCancelled: {
          root.making = false
          root.refocus()
        }
        onDone: newName.forceActiveFocus()
        onPopupOpened: function(item) { root.makeRoom(item) }
        onFollowed: function(url) { root.openLink(url) }
      }
      Component {
        id: changing
        EditForm {
          draft: root.draft
          strings: root.strings
          tint: root.pageTint
          onDone: rename.forceActiveFocus()
          onCancelled: root.closeEditor()
          onPopupOpened: function(item) { root.makeRoom(item) }
          onFollowed: function(url) { root.openLink(url) }
        }
      }
      Component {
        id: deleting
        AskDelete {
          removal: root.removalOf(root.page) || { about: null, busy: false, going: false, news: false, problem: "", detail: "" }
          epic: root.group !== null
          strings: root.strings
          onAgreed: root.editor.confirmDelete()
          onCancelled: root.dontDelete()
        }
      }
    }

    Rectangle {
      id: inputBox
      anchors.top: pageChange.bottom
      anchors.topMargin: visible ? Style.space(12) : 0
      width: parent.width
      visible: !root.searching && !root.changingPage
      height: visible ? Math.min(input.implicitHeight, Style.space(110)) : 0
      radius: Style.cornerRadius
      color: Util.alpha(root.pageTint, input.activeFocus ? 0.12 : 0.07)
      clip: true

      QQC.TextArea {
        id: input
        width: parent.width
        wrapMode: TextEdit.Wrap
        textFormat: TextEdit.PlainText
        color: root.fg
        selectionColor: Util.alpha(root.accent, 0.4)
        font.family: Style.font.family
        font.pixelSize: Style.font.body
        background: null
        padding: Style.space(10)
        onActiveFocusChanged: if (activeFocus) root.cursorId = ""
        Keys.onPressed: function(event) {
          if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && !(event.modifiers & Qt.ShiftModifier)) {
            event.accepted = true
            if (root.submit(text)) text = ""
          } else if (event.key === Qt.Key_Down && cursorPosition === length) {
            event.accepted = true
            root.moveCursor(1)
          } else if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
            event.accepted = true
            root.goNext(event.key === Qt.Key_Backtab || event.modifiers & Qt.ShiftModifier ? -1 : 1)
          }
        }
      }

      // The control's own placeholder renders AutoText, and this one shows a
      // group's name, so it is drawn here as plain text instead.
      Text {
        visible: input.length === 0 && input.preeditText === ""
        x: input.leftPadding
        y: input.topPadding
        width: input.width - input.leftPadding - input.rightPadding
        textFormat: Text.PlainText
        elide: Text.ElideRight
        text: root.notes ? root.strings.t("input.note")
          : root.branch ? root.strings.t(root.branch.jira || root.branch.create ? "input.subJira" : "input.sub").arg(Model.cleanLine(root.branch.title, 100))
          : root.page === "none" && root.makes ? root.strings.t("input.epic").arg(root.makes.project)
          : (root.group ? root.strings.t(root.group.jira ? "input.epic" : "input.in").arg(root.group.name) : root.strings.t("input.task"))
        color: Util.alpha(root.fg, 0.5)
        font: input.font
      }
    }

    // Under No group: whether Jira gets it, and in which project.
    Column {
      id: loose
      visible: root.looseOffered && inputBox.visible
      anchors.top: inputBox.bottom
      anchors.topMargin: visible ? Style.space(6) : 0
      width: parent.width
      height: visible ? implicitHeight : 0
      spacing: Style.space(4)

      Flow {
        width: parent.width
        spacing: Style.space(8)

        Ui.Button {
          height: into.visible ? into.height : implicitHeight
          text: root.strings.t("loose.create")
          iconText: root.looseInJira ? "󰄲" : "󰄱"
          iconSize: Style.font.title
          leftAlign: true
          foreground: root.looseInJira ? root.accent : root.fg
          onClicked: root.setLooseInJira(!root.looseInJira)
        }
        Ui.SearchableDropdown {
          id: into
          visible: root.looseInJira && options.length > 0
          width: Math.min(parent.width, Style.space(260))
          showLabel: false
          options: root.jira ? root.jira.creator.projects : []
          value: root.looseProject
          triggerLabel: root.strings.t("field.choose")
          onChanged: function(v) { root.pickedProject = v }
        }
      }
      Text {
        readonly property string problem: root.jira ? root.jira.creator.problem : ""
        visible: text !== ""
        width: parent.width
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        text: !root.looseInJira ? "" : root.jira && root.jira.creator.projects.length === 0 && problem !== "" ? root.strings.t("create.error." + problem)
          : root.projectMissing ? root.strings.t("loose.project") : ""
        color: Commons.Color.urgent
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
      }
    }

    // What it's made as in Jira, and its other fields.
    IssueChips {
      id: typePicker
      visible: root.makes !== null && types.length > 0 && inputBox.visible
      anchors.top: loose.bottom
      anchors.topMargin: visible ? Style.space(6) : 0
      width: parent.width
      height: visible ? implicitHeight : 0
      types: root.typesOf(root.makes)
      current: root.makes && root.pickedType(root.makes) ? root.pickedType(root.makes).id : ""
      strings: root.strings
      tint: root.pageTint
      onPicked: function(id) {
        root.pickType(root.makes, id)
        root.focusInput()
      }
      fields: root.makesFields
      values: root.fieldValues
      people: root.peopleThere
      creator: root.jira ? root.jira.creator : null
      wrong: root.fieldsWrong
      onEdited: function(id, value) { root.typeField(id, value) }
      onDone: root.focusInput()
      onPopupOpened: function(item) { root.openMenu = item }
      onFollowed: function(url) { root.openLink(url) }
      Keys.onEscapePressed: root.focusInput()
    }

    // Three equal tabs, or as many as an epic's tasks have statuses in Jira,
    // on more than one line when they need it.
    Flow {
      id: tabs
      visible: !root.notes && !root.searching && !root.makingHere
      anchors.top: typePicker.bottom
      anchors.topMargin: visible ? Style.space(8) : 0
      width: parent.width
      height: visible ? implicitHeight : 0
      spacing: Style.space(4)

      Repeater {
        model: root.tabList

        Rectangle {
          id: tab
          required property var modelData
          readonly property bool selected: root.tab.id === modelData.id
          width: root.tabList.length <= 3 ? (tabs.width - tabs.spacing * 2) / 3
            : Math.min(tabs.width, tabText.implicitWidth + Style.space(20))
          height: Style.space(30)
          radius: Style.cornerRadius
          color: Util.alpha(selected ? root.pageTint : root.fg, selected ? 0.24 : (tabMouse.containsMouse ? 0.06 : 0))

          Text {
            id: tabText
            anchors.centerIn: parent
            width: Math.min(implicitWidth, tab.width - Style.space(8))
            elide: Text.ElideRight
            textFormat: Text.PlainText
            color: tab.selected ? root.pageTint : Util.alpha(root.fg, 0.65)
            font.family: Style.font.family
            font.pixelSize: Style.font.body
            font.bold: tab.selected
            text: (tab.modelData.name || root.strings.t("status." + tab.modelData.status)) + " " + Commons.I18n.formatNumber(Model.tasksIn(root.tasksData, root.page, tab.modelData.id, root.tabList).length, 0)
          }

          MouseArea {
            id: tabMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.show(tab.modelData.id)
          }
        }
      }
    }

    Flickable {
      id: flick
      visible: !root.makingHere
      anchors.top: tabs.bottom
      anchors.topMargin: Style.space(8)
      anchors.bottom: parent.bottom
      anchors.bottomMargin: Style.space(4)
      width: parent.width
      contentHeight: list.height
      bottomMargin: root.menuRoom
      clip: true
      boundsBehavior: Flickable.StopAtBounds
      acceptedButtons: Qt.NoButton // the wheel scrolls; dragging moves tasks
      QQC.ScrollBar.vertical: QQC.ScrollBar { policy: QQC.ScrollBar.AsNeeded }

      Column {
        id: list
        width: flick.width
        spacing: Style.space(2)

        // Groups found by name.
        Flow {
          visible: root.found.groups.length > 0
          width: list.width
          spacing: Style.space(4)
          bottomPadding: Style.space(6)

          Repeater {
            model: root.found.groups

            Ui.Button {
              required property var modelData
              text: Model.clean(modelData.name, 60)
              bordered: true
              foreground: root.tint(modelData.id)
              onClicked: root.go(modelData.id)
            }
          }
        }

        Repeater {
          // By id, so that a row being typed in stays when the list changes.
          model: ScriptModel { values: root.sections; objectProp: "key" }

          Column {
            id: section
            required property var modelData
            required property int index
            width: list.width
            spacing: Style.space(2)

            Text {
              readonly property bool step: ["waiting", "step", "here"].indexOf(section.modelData.id) >= 0
              visible: step || ((root.page === "all" || root.searching) && root.tasksData.groups.length > 0)
              leftPadding: Style.space(10)
              topPadding: section.index > 0 ? Style.space(14) : Style.space(6)
              bottomPadding: Style.space(4)
              width: parent.width
              elide: Text.ElideRight
              textFormat: Text.PlainText
              text: section.modelData.name || root.strings.t(step ? "section." + section.modelData.id : "view.none")
              color: root.tint(section.modelData.id)
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
              font.bold: true
            }

            Repeater {
              model: ScriptModel { values: section.modelData.tasks; objectProp: "id" }

              ItemRow {
                required property var modelData
                width: section.width
                item: modelData
                view: root
              }
            }
          }
        }

        Text {
          visible: root.found.notes.length > 0
          leftPadding: Style.space(10)
          topPadding: Style.space(14)
          bottomPadding: Style.space(4)
          textFormat: Text.PlainText
          text: root.strings.t("view.notes")
          color: Util.alpha(root.fg, 0.7)
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
          font.bold: true
        }

        Repeater {
          model: ScriptModel { values: root.shownNotes; objectProp: "id" }

          ItemRow {
            required property var modelData
            width: list.width
            item: modelData
            view: root
            note: true
          }
        }

        Ui.Button {
          visible: root.hidden > 0
          width: list.width
          text: root.strings.tn("list.more", Math.min(root.hidden, root.page_)).arg(Commons.I18n.formatNumber(Math.min(root.hidden, root.page_), 0))
          foreground: Util.alpha(root.fg, 0.75)
          onClicked: root.limit += root.page_
        }

        Text {
          visible: root.searching ? root.found.groups.length + root.found.sections.length + root.found.notes.length === 0
            : root.notes ? root.tasksData.notes.length === 0 : root.sections.every(function(s) { return s.tasks.length === 0 })
          width: parent.width
          padding: Style.space(10)
          wrapMode: Text.Wrap
          textFormat: Text.PlainText
          text: root.strings.t(root.searching ? "search.none" : root.notes ? "empty.notes" : "empty." + root.tab.status)
          color: Util.alpha(root.fg, 0.6)
          font.family: Style.font.family
          font.pixelSize: Style.font.body
        }
      }
    }
  }

  // ---- what's running now, or what was just deleted

  Item {
    id: footer
    readonly property bool active: root.canUndo || root.running !== null
    readonly property bool canComment: !root.canUndo && root.running !== null && Model.logs(root.tasksData, root.running)
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    height: active ? Style.space(48) : 0
    visible: active

    Rectangle {
      anchors.fill: parent
      radius: Style.cornerRadius
      color: Util.alpha(root.accent, 0.12)
    }

    // What the session is about, for Jira's worklog.
    Ui.TextField {
      id: comment
      visible: root.commenting && footer.canComment
      anchors.left: parent.left
      anchors.leftMargin: Style.space(10)
      anchors.right: footerRight.left
      anchors.rightMargin: Style.space(12)
      anchors.verticalCenter: parent.verticalCenter
      maximumLength: Model.MAX_COMMENT
      foreground: root.fg
      placeholderText: root.strings.t("comment.placeholder")
      // Kept as it's typed: pausing or finishing the task sends it.
      onTextEdited: if (root.commenting) root.save(Model.setComment(root.tasksData, root.commentingId, text))
      onAccepted: root.saveComment(text)
      Keys.onEscapePressed: {
        root.saveComment(root.commentBefore)
      }
    }

    Text {
      visible: !comment.visible
      anchors.left: parent.left
      anchors.leftMargin: Style.space(10)
      anchors.right: footerRight.left
      anchors.rightMargin: Style.space(12)
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      elide: Text.ElideRight
      maximumLineCount: 1
      text: root.canUndo ? (root.undoTasks < 0 ? root.strings.t("undo.text") : root.strings.tn("undo.group", root.undoTasks).arg(Commons.I18n.formatNumber(root.undoTasks, 0))) : (root.running ? root.running.title : "")
      color: root.fg
      font.family: Style.font.family
      font.pixelSize: Style.font.body
    }

    Row {
      id: footerRight
      anchors.right: parent.right
      anchors.rightMargin: Style.space(10)
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(8)

      Ui.Button {
        visible: root.canUndo
        anchors.verticalCenter: parent.verticalCenter
        text: root.strings.t("undo.action")
        bordered: true
        foreground: root.fg
        onClicked: root.undo()
      }
      Text {
        visible: !root.canUndo
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: root.running ? Model.clock(Model.spent(root.running, root.now)) : ""
        color: root.accent
        font.family: Style.font.family
        font.pixelSize: Style.font.title
        font.bold: true
      }
      Ui.PanelActionButton {
        visible: footer.canComment
        anchors.verticalCenter: parent.verticalCenter
        iconText: "󰅺"
        tooltipText: root.running && root.running.comment ? root.running.comment : root.strings.t("comment.add")
        foreground: root.running && root.running.comment ? root.accent : root.fg
        onClicked: {
          if (root.commenting) return root.saveComment(comment.text)
          root.commentBefore = root.running.comment || ""
          comment.text = root.commentBefore
          root.commentingId = root.running.id
          comment.forceActiveFocus()
        }
      }
      Ui.PanelActionButton {
        visible: !root.canUndo
        anchors.verticalCenter: parent.verticalCenter
        iconText: "󰏤"
        tooltipText: root.strings.t("task.pause")
        foreground: root.fg
        onClicked: if (root.running) root.toggleTimer(root.running.id)
      }
      Ui.PanelActionButton {
        visible: !root.canUndo
        anchors.verticalCenter: parent.verticalCenter
        iconText: "󰄬"
        tooltipText: root.strings.t("task.done")
        foreground: root.fg
        onClicked: if (root.running) root.toggleDone(root.running.id)
      }
    }
  }

  Rectangle {
    id: ghost
    visible: root.dragId !== ""
    z: 10
    width: Math.min(ghostText.implicitWidth, Style.space(220)) + Style.space(20)
    height: Style.space(28)
    radius: Style.cornerRadius
    color: Util.alpha(Commons.Color.popups.background, 1)
    border.width: 1
    border.color: root.accent

    Text {
      id: ghostText
      anchors.fill: parent
      anchors.margins: Style.space(6)
      textFormat: Text.PlainText
      elide: Text.ElideRight
      maximumLineCount: 1
      verticalAlignment: Text.AlignVCenter
      color: root.fg
      font.family: Style.font.family
      font.pixelSize: Style.font.bodySmall
    }
  }
}

# Changelog

## 2.0.0 (not released)

- **Your phone**: link one from Settings by scanning a code, with nothing to install, and do what the panel does from anywhere: timers, tasks, subtasks, groups and notes, and in Jira creating, editing, changing status and deleting. What doesn't need Jira's answer can be done while the computer is off, and is carried out when it's back, with the right times. Messages are encrypted; it's off until you link a phone. See [Task Groups on your phone](docs/phone.md).

## 1.9.0 (2026-12-23)

- Change the type of a task or subtask from Jira, such as a task that is really a bug, with the pencil. If the new type requires a field the task doesn't have, it asks for it. Where Jira changes the type only by moving the task, Task Groups does that, in the same project and the same epic, if you have Jira's permission.
- A new task or subtask has the fields your site added to its type in Jira, such as product or customer, and any required one, in small boxes beside its type. Before, only the required ones were asked for, and only after the task was added. The rest, such as priority, are under the pencil.
- Fields that hold labels, which is how many sites keep their customers, have a menu with the ones already used in Jira. Type to search or to add a new one. Before, you had to type them whole. A new epic has it too.
- A field that holds a link has a line wide enough to paste it, and a button that opens it. Its box shows just the site.
- The pencil on a task from Jira, or E, edits it where it is: you type the title right in its row, like your own tasks, and its type, fields and who it's assigned to are in small boxes under it. An epic is edited the same way at the top of its page. Before, the pencil in the list changed only the title, and the rest was on a page of its own. Deleting an epic asks in place too. To change just the title, double-click it.
- With Jira on, **New group** is made in place as well: its name goes where the page's title is, and what Jira asks for an epic is in small boxes under it.
- Closing the panel keeps what you were typing and hadn't saved: a title, the changes to a task or an epic, or a new group. It's there when you open it again.
- Fixed: when the list changed while you were typing a title, such as when Jira was checked, the title went back to what it was.
- Fixed: a status you picked for a task that then went from the panel, while Jira was being asked, is no longer sent.

## 1.8.0 (2026-12-23)

- The Update button shows only for a version the Omarchy Marketplace has verified, and installs exactly that commit. Before, it used Omarchy's update command, which takes the newest code, so something pushed after you were shown the version could have been installed instead.
- Tasks assigned to you that are in no epic now show, under **No group**. Each tab there lists them by their status in Jira, and then the ones you keep only here. Deleting an epic moves your tasks there.
- Tasks you keep here only in an epic's group sit in the plainest status of each kind, such as To Do or In Progress, not just the first one Jira lists.
- Create a task in Jira that isn't in an epic: under **No group**, tick **Create the task in Jira** and pick the project and the type. It stays under No group, with its status, time and subtasks, like any task from Jira. Without the tick, a task there stays in the widget, as before.
- Every task and subtask from Jira shows its type, such as bug, story or task, with an icon: in the sidebar, in the lists and at the top of its page. Hover over it for the name.
- Pick the type of a new task or subtask under the field you type it in, or with Ctrl+T. The types are those your Jira project has. You can pick one when moving a task of your own to an epic, too.
- New group reads the project's fields, their choices, the projects and the people from Jira each time you open it, so what changes there shows up here. Before, that took a restart. The edit form does the same for people.
- When Jira turns down an epic or a task, its fields are read again: if a new one is required, the panel asks for it.
- Jira's usual choices are filled in every time you open the form, not only the first.

## 1.7.0 (2026-12-22)

- The version you have shows at the bottom of the sidebar. When there's a newer one, a button there installs it.
- To know, the panel asks GitHub when you open it, at most once an hour. You can turn that off in Settings.

## 1.6.0 (2026-12-22)

- While a timer runs, the bar shows the task and its time beside the icon. In Settings it can be the time only, or the icon alone.
- A notification when a timer has been running for 2 hours without a stop, and again every 2 hours. In Settings it can be 1 or 4 hours, or never.
- A larger panel, if you choose it in Settings.
- A **Settings** page in the sidebar, for all of this and for connecting Jira. It takes the place of the Jira page.
- Edit epics, tasks and subtasks in Jira from the panel: a task's title in its row; the name, the person it's assigned to and your project's fields in a form. Only what you change is sent.
- Delete epics, tasks and subtasks from Jira. The panel first says what would go: subtasks, logged time, and whose it is. It checks again just before deleting.

## 1.5.2 (2026-12-21)

- A shorter README with pictures, a page of its own for Jira, and this changelog. The plugin itself hasn't changed.

## 1.5.1 (2026-12-21)

- Moving a task of your own to an epic, or into a task from Jira, asks first: create it in Jira too, keep it here only, or cancel.
- A task you delete, move or rename while Jira is being asked is created as it is by then, or not at all. The same goes for an epic you cancel.

## 1.5.0 (2026-12-21)

- Create epics in Jira from **New group**, with your project's fields and the person to assign them to. Create tasks and subtasks by typing them in an epic's group or in a task from Jira.
- Subtasks, yours and Jira's, under their task.
- A tree in the sidebar with every group, task and subtask.
- Search through tasks, subtasks, groups and notes.
- Time goes to Jira as soon as a timer stops, in whole minutes. Less than a minute waits for the next session.
- A larger panel.
- After an answer from Jira that makes no sense, or with no room left in the tasks file, sending waits before trying again.

## 1.4.0 to 1.4.3 (2026-12-21)

- An epic's tabs are the statuses your tasks have in Jira, and changing one changes it there.
- Connect, change and disconnect Jira from the panel, no terminal needed.
- Open epics and tasks in the browser.
- Add a comment to the time you log.
- Tasks you added yourself are kept when their epic goes, and so is time not sent yet. Each worklog goes only to the site and account it was made on.

## 1.3.0 (2026-12-19)

- Jira Cloud sync: epics as groups, your tasks in them, and timer sessions as worklogs.
- A guide inside the panel.

## 1.1.0 to 1.2.1 (2026-12-18)

- Bars on several monitors share the same tasks, and no edit is lost.
- A save that fails is kept and tried again.
- Limits on the size of the tasks file, and long lists shown a page at a time.

## 1.0.0 (2026-12-11)

- Tasks in named groups, with timers and notes.

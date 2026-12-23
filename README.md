# Task Groups

Tasks and subtasks in groups you name, with timers, notes and search, one click away in the [Omarchy](https://omarchy.org) bar. Work in Jira Cloud? Your epics and tasks can be there too, and the time you spend goes to Jira for you.

![Task Groups in use: an epic's tasks, a new subtask, a timer with a comment, search, and a new epic](preview.gif)

## Install

```bash
omarchy plugin add https://github.com/lochy54/omarchy-task-groups.git --enable
```

Click the checklist icon in the bar, type a task and press Enter. Hover over a task to time, move, edit or delete it, or to open its subtasks. **Guide**, at the bottom of the sidebar, explains the rest.

Needs Omarchy 4.5 or newer. Jira also uses `curl`, and updates `git`; Omarchy includes both. English and Italian, following Omarchy's language.

## What you get

- **Groups and subtasks**, always in view as a tree. A task can hold others, and opens like a group. Drag a task onto a group to move it.
- **Timers**: one at a time, with a comment on what you did. The running task and its time show in the bar too, and a notification tells you if you leave one running.
- **Search** through tasks, subtasks, groups and notes, finished ones too.
- **Notes** you can copy with a click.
- **Undo** for anything you delete, except from Jira, and [keys](#keys) for what you do most.
- **Jira Cloud, if you want it**: see below.

| Search everything | Start an epic from the panel |
| --- | --- |
| ![Search results by group, with each task's status](docs/images/search.png) | ![A new group that is also an epic in Jira, with the fields Jira asks for](docs/images/new-epic.png) |

## New in 1.7

- **The version you have**, at the bottom of the sidebar.
- **An Update button** there when a newer one is out: [how it works](#updates).

<img src="docs/images/settings.png" alt="Settings, with the version and the Update button at the bottom of the sidebar" width="560">

## New in 1.6

- **The running task in the bar**, with its time. In **Settings** you can have the time only, or the icon alone.
- **A notification when a timer is left running**, after 2 hours unless you choose otherwise.
- **A Settings page**: what the bar shows, the notification, a larger panel, and connecting Jira, which had a page of its own.
- **Edit in Jira**: change a task's title in its row, or open the form for the person it's assigned to and your project's fields.
- **Delete from Jira**: epics, tasks and subtasks, after the panel has told you what would go with them.

Earlier versions are in the [changelog](CHANGELOG.md).

## With Jira

Jira is off until you connect it. Open **Settings** at the bottom of the sidebar, give your address and email, and paste an API token: the page opens the right place to make one. No terminal needed.

- **Your epics become groups**, with the tasks and subtasks assigned to you, under the statuses they have in Jira. Your tasks in no epic are under **No epic**, apart from your own.
- **Tick, start or move a task** and its status changes in Jira.
- **Add a task** to an epic's group and it's created in Jira. Under No epic, it's created in the project you pick.
- **Stop a timer** and the time goes on the task as a worklog, with your comment. Nothing is lost while you're offline, and nothing is logged twice.
- **Your own groups stay yours**: nothing in them is ever sent.

<img src="docs/images/ask.png" alt="Moving a task to an epic asks: Create in Jira, Keep it here only, or Cancel" width="560">

[**Task Groups and Jira**](docs/jira.md) covers all of it: connecting, what shows up, how time is logged, what each message means, and every request it makes.

## Keys

| Key | Action |
| --- | --- |
| Tab, Shift+Tab | Next or previous group |
| Down, Up (or J, K) | Move between the input and the tasks |
| Left, Right, or Ctrl+1 to 9 | Change tab (arrows from the task list) |
| Ctrl+F, or / from the task list | Search |
| Ctrl+T | Next type for a new task in Jira |
| Space | Mark done |
| Enter | Start or pause the timer |
| M | Move to a group, or change a Jira status |
| S | Open the task's subtasks |
| O | Open in Jira |
| Ctrl+O | Open the group's epic, or the open task, in Jira |
| E | Edit |
| Delete | Delete |
| Ctrl+Z | Undo a deletion |
| Shift+Enter | New line while typing |

## Updates

The version you have is at the bottom of the sidebar. When there's a newer one, a button there installs it with Omarchy's own command, `omarchy plugin update lochy.task-groups --yes`. Like that command, it takes the newest code from this repository; the button only shows when that code is a published version. Nothing is installed until you press it.

## Data and privacy

- **Your tasks are kept on your computer**, in `~/.local/share/omarchy-task-groups/tasks.json`.
- **Updates**: when you open the panel, at most once an hour, it asks GitHub for this repository's versions (`git ls-remote`). It sends nothing about you or your tasks, and you can turn it off in Settings.
- **Jira**: with Jira off, that's the only network request. With Jira on, it also contacts `https://<your site>.atlassian.net`, and nothing else: [every request is listed here](docs/jira.md#what-it-asks-jira).
- **Your token** is kept in `~/.config/omarchy-task-groups/jira-token`, readable only by you. It's never written to a log or to Omarchy's settings, and never appears in a process list.

The plugin's service owns the tasks file, and the bar on every monitor shares it. Every save is a read-modify-write under a lock (`tasks.lock`, next to the file), so a writer never replaces a version it hasn't read. The file is read by a helper process, never by blocking the shell. If a save fails (a full disk, a read-only folder), your changes stay in the panel, a message says so, and saving is retried every few seconds.

## Limits

The file holds at most 50 groups (epics from Jira included), 2,000 tasks, 500 notes and 500 worklogs waiting to be sent, up to 1 MB. A file past those limits is shown as an error and left untouched, and the panel refuses additions past them and says so. When the worklog queue is full, new time stays on the tasks and goes out with their next session, or once there's room if the task has left the panel. Unsent time is kept for up to 500 issues that left it; past that, the oldest with less than a minute and no comment goes first.

## Remove

```bash
omarchy plugin remove lochy.task-groups
```

Your tasks stay on disk. To delete them too, remove `~/.local/share/omarchy-task-groups`, and `~/.config/omarchy-task-groups` for the Jira token. Worklogs already sent stay in Jira.

## Tests

```bash
node --test tests/
```

In a graphical session, `tests/store/run.sh` runs the real store in Quickshell, on scratch data:

- **the tasks file**: several bars saving at once, a save that fails, files and edits past the limits;
- **Jira**, against a stand-in: syncing, creating, changing statuses and logging time; and what happens when a request gets no answer, a token is refused, the site changes halfway, or a task changes while Jira is being asked;
- **updates**, against stand-ins: what is offered, a failed update, and one that outlives the plugin it reloads.

The top of [`tests/store/shell.qml`](tests/store/shell.qml) says what each run checks.

## License

[MIT](LICENSE)

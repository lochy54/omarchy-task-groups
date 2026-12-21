# Task Groups

Tasks in groups you name, with timers and notes, one click away in the [Omarchy](https://omarchy.org) bar. If you work in Jira Cloud, it shows your epics and tasks there too, with their real statuses, and logs the time you spend.

![Task Groups](preview.gif)

- **Groups** sit down the side. Pick one to see only its tasks; anything you add goes into it. Drag a task onto a group to move it.
- **Subtasks**: a task can hold others, and opens like a group.
- **A tree** in the sidebar, always there: every group, its tasks and their subtasks, until they're done. Click one to go to it, or an arrow to fold a branch.
- **Search** finds tasks, subtasks, groups and notes, by their words or Jira key, finished ones too.
- **To do, In progress and Done** tabs in every group.
- **Timers**: time one task at a time, always in view along the bottom.
- **Notes**: quick text you can copy with a click.
- **Undo** for anything you delete.
- **Jira Cloud, optional**: your epics become groups with your tasks in them, under the statuses they have in Jira. Close or move a task here and it changes there; every timer session becomes a worklog. New epics and tasks can start here too. Connect it from the panel, no terminal needed.
- **A guide inside the panel** covers all of this.
- English and Italian, following Omarchy's language.

## Install

```bash
omarchy plugin add https://github.com/lochy54/omarchy-task-groups.git --enable
```

Click the checklist icon in the bar, type a task and press Enter. Hover over a task to time, move, edit or delete it, or to open its subtasks. **Guide**, at the bottom of the sidebar, explains the rest.

## Jira

Jira is off until you connect it. Then Task Groups reads your epics and tasks from Jira Cloud, and writes back only what you do in the panel: the time you spend, the status changes you make, and the epics and tasks you create.

### Connect it

Open the panel and pick **Jira** at the bottom of the sidebar. No terminal needed:

1. Paste your Jira address, like `yourcompany.atlassian.net`. A link to any page in it works too.
2. Type the email you sign in with.
3. Press **Create a token in the browser**. On that page choose **Create API token**, not the one with scopes, copy it, and paste it in the panel.
4. Press **Connect**.

Your epics appear as groups within seconds. **Change** and **Disconnect** are on the same page; disconnecting deletes the token from your computer and clears what came from Jira, but not your own tasks.

<details>
<summary>Or from a terminal</summary>

```bash
install -D -m 600 /dev/null ~/.config/omarchy-task-groups/jira-token && $EDITOR ~/.config/omarchy-task-groups/jira-token
omarchy bar set lochy.task-groups jiraSite yourcompany.atlassian.net
omarchy bar set lochy.task-groups jiraEmail you@example.com
omarchy bar set lochy.task-groups jira On
```

</details>

### What shows up

- **An epic becomes a group** when it's assigned to you, or when it holds a task or subtask assigned to you. The button beside its name opens it in Jira.
- **Your tasks appear in their epic's group**, with their key; click it to open the task in Jira. Tasks assigned to other people don't appear, and neither do those outside an epic.
- **Your subtasks appear under their task.** When you have a subtask of somebody else's task, that task is in the sidebar only, so you can open it and find yours; its epic gets a group too.
- **The group's tabs are the statuses your tasks have in Jira**, whatever your team calls them.
- **An epic's group goes away** when the epic is done, or when it's no longer yours and holds none of your tasks. An epic you created here stays until it's done, whoever has it. Tasks not in Jira stay, under No group. Nothing is removed when Jira's answer is incomplete.
- Groups and tasks from Jira can't be renamed, regrouped or deleted in the panel.

Task Groups checks Jira every 30 seconds and each time you open the panel.

### Creating epics and tasks

With Jira on, **New group** has a box, **Create an epic in Jira**:

- **Unticked**, it makes a group of your own. Nothing in it ever goes to Jira.
- **Ticked**, it asks for the project, who to assign the epic to, and the fields your Jira has for an epic, such as supplier or product, with Jira's own choices. Required fields come first, marked *.

**Each task you add to an epic's group is created in Jira too**, in that epic and assigned to you. That goes for every epic's group. **Moving one of your own tasks there asks first**: create it in Jira too, or keep it here only, with just its time and comments going on the epic. A subtask you add to a task in Jira is created there as a subtask. If Jira requires more fields for a task, the panel asks once and remembers them for that epic. **Keep it here only** leaves the task, and any subtasks you add to it, out of Jira.

Your team can see what you create, and deleting it is done in Jira. A task waits, with a small hourglass, while Jira can't be reached. When a request gets no answer, Task Groups looks for the epic or task in Jira before trying again, so nothing is made twice.

### Changing a status

A status you change in the panel changes in Jira first, and shows here once Jira confirms it:

- tick a task to close it, or untick it to reopen it;
- start the timer on a task to do, and it goes in progress;
- press the arrow on a task, or M, to choose from every status Jira allows next.

When more than one status fits, Task Groups asks you which. If Jira refuses, the task stays as it was and the panel says why.

### How your time is logged

Each time a timer stops (you pause it, mark the task done, or start another), the session is sent to Jira as a worklog:

- on the task or subtask itself, for one from Jira;
- on the epic, for a task in its group that you kept here only, or on the task, for a subtask you kept here only. The task's title is not sent.

To say what you did, press the speech bubble beside the running timer: the comment goes with that session's worklog.

Every stop goes to Jira at once, in whole minutes. Less than a minute isn't sent: it waits, with its comment, for the next session on the same task, and so do leftover seconds. Worklogs wait in a queue while Jira can't be reached, and go out when it's back, each one once: after a request with an unknown outcome, Task Groups checks Jira's worklogs before sending it again. A small hourglass shows time still waiting. Each worklog belongs to the site and account it was made on and is never sent to another, even if you change the settings meanwhile. The same goes for leftover seconds and a comment not sent yet: they stay with the epic they were made for. Move the task to another epic and they wait on it, unsent, until it comes back; with the timer running, the time so far goes to the first epic.

**When a task from Jira leaves the panel** (it's no longer yours, was closed long ago, or you disconnected), its time and comment not sent yet are kept for that issue, on its site and account. They go back on the task if it returns. Until then the Jira page lists them, where you can read or discard them.

### When something's wrong

The line at the bottom of the sidebar says how Jira is doing; click it for the Jira page.

| Message | What to do |
| --- | --- |
| Jira refused the email or token | Check the email, and paste a new token. A token with scopes doesn't work here. Until you change them, Task Groups stops asking, so Atlassian doesn't lock your account behind a CAPTCHA. |
| No Jira at this address | Check the address on the Jira page. |
| Can't reach Jira; retrying | No network. Nothing is lost: worklogs wait. |
| Jira asked to slow down; retrying | Jira's rate limit. Task Groups waits as long as Jira asks. |
| Jira didn't accept the change | Your workflow may want more details for that status, or a permission you don't have. Open the task in Jira. |
| Worklogs not sent, see Jira | Jira turned a worklog down, usually because the issue is closed or you can't log work on it, or it was made for another account. The Jira page lists them; discard them there. |
| Epics not shown: the group limit is reached | You have more than 50 groups with the epics. Delete some groups of your own to make room. |

## Keys

| Key | Action |
| --- | --- |
| Tab, Shift+Tab | Next or previous group |
| Down, Up (or J, K) | Move between the input and the tasks |
| Left, Right, or Ctrl+1 to 9 | Change tab (arrows from the task list) |
| Ctrl+F, or / from the task list | Search |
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

## Data and privacy

Your tasks are stored in `~/.local/share/omarchy-task-groups/tasks.json`.

**With Jira off, the plugin makes no network requests.** With Jira on, it contacts only `https://<your site>.atlassian.net`, over HTTPS, and nothing else (links you click open in your browser):

- once per session, who you are: `GET /rest/api/3/myself`;
- every 30 seconds and when you open the panel, your epics and tasks: `POST /rest/api/3/search/jql` (a search, which changes nothing), and the tasks your subtasks are in when they're somebody else's: `POST /rest/api/3/issue/bulkfetch` (which only reads);
- once an hour, the statuses of your tasks' projects: `GET /rest/api/3/project/<key>/statuses`;
- when you change a status, what Jira allows and then the change: `GET` and `POST /rest/api/3/issue/<key>/transitions`;
- when you open the form for a new epic or add a task to one, what can be created: `GET /rest/api/3/project/search`, `GET /rest/api/3/issue/createmeta/<project>/issuetypes` and `/<type>`, and `GET /rest/api/3/user/assignable/search`. The people it lists are never saved;
- when you create an epic or a task: `POST /rest/api/3/issue`, then `GET` of its status, and `PUT /rest/api/3/issue/<key>/assignee` if the project's form has no assignee. Each one carries an issue property, `task-groups`, holding a random id;
- each timer session, the worklog: `POST /rest/api/3/issue/<key>/worklog`, and `GET` of that issue's worklogs when an earlier try may have gone through.

The token you paste goes straight to `~/.config/omarchy-task-groups/jira-token`, created readable only by you. It is read from there only if the file is yours and no one else can read it. It is handed to `curl` on its standard input, like everything else in a request (your email, the address, your comments), so none of it appears in a process list. The token is never written to `shell.json`, `tasks.json` or a log. Each request times out after 15 seconds and reads at most 1 MB. After errors the plugin backs off, up to 10 minutes; after Jira refuses the email or token, it waits until you change one of them.

The plugin's service owns the tasks file, and the bar on every monitor shares it. Every save is a read-modify-write under a lock (`tasks.lock`, next to the file), so a writer never replaces a version it hasn't read. The file is read by a helper process, never by blocking the shell. If a save fails (a full disk, a read-only folder), your changes stay in the panel, a message says so, and saving is retried every few seconds.

## Limits

The file holds at most 50 groups (epics from Jira included), 2,000 tasks, 500 notes and 500 worklogs waiting to be sent, up to 1 MB. A file past those limits is shown as an error and left untouched, and the panel refuses additions past them and says so. When the worklog queue is full, new time stays on the tasks and goes out with their next session, or once there's room if the task has left the panel. Unsent time is kept for up to 500 issues that left it; past that, the oldest with less than a minute and no comment goes first.

## Remove

```bash
omarchy plugin remove lochy.task-groups
```

Your tasks stay on disk. To delete them too, remove `~/.local/share/omarchy-task-groups`, and `~/.config/omarchy-task-groups` for the Jira token. Worklogs already sent stay in Jira.

## Dependencies

Omarchy 4.5 or newer. Jira uses `curl`, which Omarchy includes.

## Tests

```bash
node --test tests/
```

In a graphical session, `tests/store/run.sh` runs the real store in Quickshell: three stores saving over one file at once (no edit may be lost), a failed save that is retried, a file past the size limit, edits that pass the limits only once merged, and fifteen Jira runs against a stand-in for Jira: a sync; a worklog sent; a worklog whose first request timed out (it must reach Jira exactly once); a refused token (Jira must not be asked again until the token file changes); status changes (the worklog goes before the task is closed, and nothing moves until you choose between two statuses); a change of site halfway (nothing made for one site may reach the other); a token pasted in the panel (its file must be readable by you alone); a slow start (Jira is read as soon as the tasks are); a task created in Jira whose first request got no answer (it must be created once); an epic created for somebody else (it must stay, and take a task); changes made while Jira is being asked (a task moved or renamed meanwhile must be created as it is now, or not at all, and so must an epic called off); an unreadable answer (Jira must not be asked again at once); a full data file (nothing may be sent that can't be noted first); subtasks (one in somebody else's task must show, and a new one must be created in its task and get its own time); and three short sessions (whole minutes must be in Jira as soon as the timer stops, and less than a minute must not).

## License

[MIT](LICENSE)

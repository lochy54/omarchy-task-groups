# Task Groups

Tasks in groups you name, with timers and notes, one click away in the [Omarchy](https://omarchy.org) bar. If you work in Jira Cloud, it can show your epics and tasks there too and send the time you spend to Jira.

![Task Groups](preview.gif)

- **Groups** sit down the side. Pick one to see only its tasks; anything you add goes into it. Drag a task onto a group to move it.
- **To do, In progress and Done** tabs in every group.
- **Timers**: time one task at a time, always in view along the bottom.
- **Notes**: quick text you can copy with a click.
- **Undo** for anything you delete.
- **Jira Cloud, optional**: your epics become groups with your tasks in them, and every timer session on them becomes a worklog in Jira.
- **A guide inside the panel** covers all of this, and checks your Jira setup step by step.
- English and Italian, following Omarchy's language.

## Install

```bash
omarchy plugin add https://github.com/lochy54/omarchy-task-groups.git --enable
```

Click the checklist icon in the bar, type a task and press Enter. Hover over a task to time, move, edit or delete it. **Guide**, at the bottom of the sidebar, explains the rest.

## Jira

Jira is off until you turn it on. Task Groups reads your epics and tasks from Jira Cloud, and the only thing it ever writes to Jira is worklogs.

### What shows up

- **An epic becomes a group** when it's assigned to you, or when it holds a task assigned to you. Its name follows the epic's summary.
- **Your tasks appear in their epic's group.** Tasks assigned to other people don't appear, and neither do subtasks.
- **A task's status follows Jira** when it changes there. Changing it here doesn't change Jira.
- **An epic's group goes away** when the epic is done, or when it's no longer yours and holds none of your tasks. The tasks you added to it go with it. Groups you made yourself are never touched.
- Groups and tasks from Jira can't be renamed, moved or deleted in the panel. They carry the issue's key.

Task Groups checks Jira every 30 seconds and each time you open the panel.

### How your time is logged

Each time a timer stops (you pause it, mark the task done, or start another), the session is sent to Jira as a worklog:

- on the task itself, for a task from Jira;
- on the epic, for a task you added by hand to an epic's group.

Time goes in whole minutes. Leftover seconds wait for the next session on the same task. Worklogs wait in a queue while Jira can't be reached, and go out when it's back, each one once: after a request with an unknown outcome, Task Groups checks Jira's worklogs before sending it again. A task shows a small hourglass while its time is waiting.

### Set it up

The same steps are in the panel under **Guide**, which ticks each one off as it's done.

1. Turn Jira on. Run this in a terminal:

   ```bash
   omarchy bar set lochy.task-groups jira On
   ```

2. Set your Jira site, the address you open Jira at:

   ```bash
   omarchy bar set lochy.task-groups jiraSite yourcompany.atlassian.net
   ```

3. Set the email of your Atlassian account:

   ```bash
   omarchy bar set lochy.task-groups jiraEmail you@example.com
   ```

4. Create an API token at [id.atlassian.com](https://id.atlassian.com/manage-profile/security/api-tokens), under Security, then API tokens: choose **Create API token**, not the one with scopes. Save it in this file, readable only by you: `~/.config/omarchy-task-groups/jira-token`

   ```bash
   install -D -m 600 /dev/null ~/.config/omarchy-task-groups/jira-token && $EDITOR ~/.config/omarchy-task-groups/jira-token
   ```

   Paste the token, save, and close the editor.

5. Connect to Jira: open the panel. Guide says **Connected as** your name, and your epics appear as groups.

### When something's wrong

The line at the bottom of the sidebar says how Jira is doing; click it to open Guide.

| Message | What to do |
| --- | --- |
| Finish the setup in Guide | A step in Guide isn't ticked. It says what's missing. |
| Jira refused the email or token | Check the email, and paste the token again with nothing else in the file. A token with scopes doesn't work here. Until you change the token file or the settings, Task Groups stops asking, so Atlassian doesn't lock your account behind a CAPTCHA. |
| Can't reach Jira; retrying | No network, or the site is wrong. Nothing is lost: worklogs wait. |
| Jira asked to slow down; retrying | Jira's rate limit. Task Groups waits as long as Jira asks. |
| Worklogs refused, see Guide | Jira turned a worklog down, usually because the issue is closed or you can't log work on it. Guide lists them; discard them there. |
| Epics not shown: the group limit is reached | You have more than 50 groups with the epics. Delete some groups of your own, and the most recently updated epics fill the room. |

## Keys

| Key | Action |
| --- | --- |
| Tab, Shift+Tab | Next or previous group |
| Down, Up (or J, K) | Move between the input and the tasks |
| Left, Right, or Ctrl+1 to 3 | Change tab (arrows from the task list) |
| Space | Mark done |
| Enter | Start or pause the timer |
| M | Move to a group |
| E | Edit |
| Delete | Delete |
| Ctrl+Z | Undo a deletion |
| Shift+Enter | New line while typing |

## Data and privacy

Your tasks are stored in `~/.local/share/omarchy-task-groups/tasks.json`.

**With Jira off, the plugin makes no network requests.** With Jira on, it contacts only `https://<your site>.atlassian.net`, over HTTPS, and nothing else:

- once per session, who you are: `GET /rest/api/3/myself`;
- every 30 seconds and when you open the panel, your epics and tasks: `POST /rest/api/3/search/jql` (a search, which changes nothing);
- each timer session, the worklog: `POST /rest/api/3/issue/<key>/worklog`, and `GET` of that issue's worklogs when an earlier try may have gone through.

The token is read from `~/.config/omarchy-task-groups/jira-token` only if the file is yours and no one else can read it. It is handed to `curl` on its standard input, so it never appears in a process list, and it is never written to `shell.json`, `tasks.json` or a log. Each request times out after 15 seconds and reads at most 1 MB. After errors the plugin backs off, up to 10 minutes; after Jira refuses the email or token, it waits until you change one of them.

The plugin's service owns the tasks file, and the bar on every monitor shares it. Every save is a read-modify-write under a lock (`tasks.lock`, next to the file), so a writer never replaces a version it hasn't read. The file is read by a helper process, never by blocking the shell. If a save fails (a full disk, a read-only folder), your changes stay in the panel, a message says so, and saving is retried every few seconds.

## Limits

The file holds at most 50 groups (epics from Jira included), 2,000 tasks, 500 notes and 500 worklogs waiting to be sent, up to 1 MB. A file past those limits is shown as an error and left untouched, and the panel refuses additions past them and says so. When the worklog queue is full, new time stays on the tasks and goes out with their next session.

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

In a graphical session, `tests/store/run.sh` runs the real store in Quickshell: three stores saving over one file at once (no edit may be lost), a failed save that is retried, a file past the size limit, edits that pass the limits only once merged, and four Jira runs against a stand-in for Jira: a sync, a worklog sent, a worklog whose first request timed out (it must reach Jira exactly once), and a refused token (Jira must not be asked again until the token file changes).

## License

[MIT](LICENSE)

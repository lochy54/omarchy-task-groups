# Task Groups and Jira

How Task Groups works with Jira Cloud, in full. Jira is off until you connect it, and Task Groups works without it. [Back to the README](../README.md).

- [Connect it](#connect-it)
- [What shows up](#what-shows-up)
- [Creating epics, tasks and subtasks](#creating-epics-tasks-and-subtasks)
- [Editing](#editing)
- [Deleting](#deleting)
- [Changing a status](#changing-a-status)
- [How your time is logged](#how-your-time-is-logged)
- [When something's wrong](#when-somethings-wrong)
- [What it asks Jira](#what-it-asks-jira)

## Connect it

<img src="images/connect.png" alt="Settings: address, email, token, Connect" width="560">

Open the panel and pick **Settings** at the bottom of the sidebar. Jira is the last part of the page. No terminal needed:

1. Paste your Jira address, like `yourcompany.atlassian.net`. A link to any page in it works too.
2. Type the email you sign in with.
3. Press **Create a token in the browser**. On that page choose **Create API token**, not the one with scopes, copy it, and paste it in the panel.
4. Press **Connect**.

Your epics appear as groups within seconds. **Change** and **Disconnect** are in the same place; disconnecting deletes the token from your computer and clears what came from Jira, but not your own tasks.

<details>
<summary>Or from a terminal</summary>

```bash
install -D -m 600 /dev/null ~/.config/omarchy-task-groups/jira-token && $EDITOR ~/.config/omarchy-task-groups/jira-token
omarchy bar set lochy.task-groups jiraSite yourcompany.atlassian.net
omarchy bar set lochy.task-groups jiraEmail you@example.com
omarchy bar set lochy.task-groups jira On
```

</details>

## What shows up

- **An epic becomes a group** when it's assigned to you, or when it holds a task or subtask assigned to you. The button beside its name opens it in Jira.
- **Your tasks appear in their epic's group**, with an icon for their type (bug, story, task…) and their key; click the key to open the task in Jira. Tasks assigned to other people don't appear.
- **Your tasks in no epic are under No group**, with the ones you keep here only. It has To do, In progress and Done, as All tasks does, and in each your Jira tasks are listed by their status in Jira, and then the ones only here. In All tasks a Jira task's status is at the end of its row.
- **Your subtasks appear under their task.** When you have a subtask of somebody else's task, that task is in the sidebar only, so you can open it and find yours; its epic gets a group too.
- **The group's tabs are the statuses your tasks have in Jira**, whatever your team calls them. In an epic's group, tasks you keep here only sit in the plainest one of each kind, such as To Do, In Progress or Done.
- **An epic's group goes away** when the epic is done, or when it's no longer yours and holds none of your tasks. An epic you created here stays until it's done, whoever has it. Tasks not in Jira stay, under No group. Nothing is removed when Jira's answer is incomplete.
- Tasks from Jira can't be moved to another group in the panel. You can [edit](#editing) and [delete](#deleting) them.

Task Groups checks Jira every 30 seconds and each time you open the panel.

## Creating epics, tasks and subtasks

<img src="images/new-epic.png" alt="New group, with Create an epic in Jira ticked and what Jira asks for in small boxes under its name" width="560">

With Jira on, **New group** has a box, **Create an epic in Jira**:

- **Unticked**, it makes a group of your own. Nothing in it ever goes to Jira.
- **Ticked**, it asks for the project, who to assign the epic to, and the fields your Jira has for an epic, such as supplier or product, with Jira's own choices. They're read from Jira each time you open the form, so a field or a choice added there shows up here. Required fields come first, marked *.

**A task you type in an epic's group is created in Jira too**, in that epic and assigned to you. A subtask you type in a task from Jira is created there as a subtask. The field you type in says so, and under it are the types the project has, such as task, bug or story: pick one, or press Ctrl+T for the next. It starts on the plain task each time you open the panel. If a type has required fields of its own, the panel asks for them.

**For a task in no epic**, open **No group** and tick **Create the task in Jira**. Pick the project beside it, and the type. The task is assigned to you and stays under No group, where its status, time, subtasks, editing and deleting work as in an epic. If somebody puts it in an epic in Jira, it moves to that epic's group. The box starts unticked each time you open the panel, and without it a task there stays in the widget only. Time you track before Jira has made the task goes on it afterwards.

**A task of your own that you move there asks first**, with its subtasks:

<img src="images/ask.png" alt="Create it in Jira too? Create in Jira, Keep it here only, Cancel" width="560">

- **Create in Jira** makes it there, with its title.
- **Keep it here only** moves it, and Jira never gets its title. The time and comments you add to it still go on the epic, or on the task it's in.
- **Cancel** leaves it where it was.

Beside the type, in small boxes, are the fields your site added to it in Jira, such as product or customer, with their choices, and any that's required, marked *. Click one for its menu. Fields that hold labels list the ones already used in Jira: type to search, or to add a new one. A link has a line wide enough to paste it, and **Open** once it's there; the box shows just its site. The others, such as priority, are under the [pencil](#editing) once it's created; long texts, such as the description, are changed in Jira. Fill in what you want and press Enter. They stay filled in for the next task until you go to another page.

If a required one is missing, it turns red and the task isn't added yet. If Jira asks for more only once it's been sent, the panel asks under the task and remembers it for that epic; for a task in no epic it asks each time, with your last answers filled in. **Keep it here only** is there too. If you delete, move or rename a task before it's been sent, it's created as it is by then, or not at all.

Your team can see what you create. A task waits, with a small hourglass, while Jira can't be reached. When a request gets no answer, Task Groups looks for the epic or task in Jira before trying again, so nothing is made twice.

## Editing

**A task's title** changes in its row: double-click it. Enter saves it in Jira, and the panel shows the new title once Jira has it. If Jira refuses, the old title stays and the panel says why, with what you typed ready to try again.

**Everything else** is under the pencil. Press it on a task, or E, or the pencil beside the key at the top of an epic's or a task's page: you type the title right where it is, and under it, in small boxes, are the type, who it's assigned to and the fields your Jira lets you change, filled in with what they hold now. Enter or **Save** sends it, and Esc leaves it as it was. Only what you change is sent. Fields of a kind the panel can't show, such as long descriptions, are changed in Jira. If you close the panel before saving, your changes are still there when you open it again; going to another page drops them.

<img src="images/edit.png" alt="A task edited in its row: title, type and fields, with the menu of customers already used in Jira open" width="560">

**A task's type** comes first there. Pick another and, if it requires a field the task hasn't filled in, that box shows up marked *. Jira changes some types in a plain edit; others, often because they have fields of their own, only by moving the task. Task Groups then moves it within its project: its key, its epic and its time stay, and so does its status if the new type has it. That needs Jira's **Move issues** and **Bulk change** permissions; without them nothing is saved and the panel says so. An epic stays an epic, a subtask can become only another kind of subtask, and a task with subtasks is left for Jira when moving it could change their type too.

If you assign it to somebody else it may leave the panel, which follows [what's yours](#what-shows-up).

## Deleting

<img src="images/delete.png" alt="Delete SHOP-31 from Jira, for everyone? It lists the subtasks and the time that would go too" width="560">

The cross on a task from Jira, or the Delete key, deletes it **from Jira, for everyone**. So does the cross at the top of an epic's page or of an open task. It can't be undone, so nothing is deleted until you've read what would go and pressed **Delete from Jira**:

- **a task** goes with its subtasks, whoever has them, and the time logged on them. The panel says how many there are, their keys, how much time, and whose task it is if it isn't yours. Subtasks you kept here only stay, in the epic's group;
- **an epic** goes alone. Its tasks stay in Jira without an epic: yours move to No group, and so do tasks you kept here only.

Task Groups looks at the issue again just before deleting it. If it has new subtasks or was given to somebody else since you were asked, it asks again. You need Jira's permission to delete issues in that project; without it the panel tells you and stops there.

Time not sent yet on what you delete goes with it. If Jira doesn't answer, nothing is sent again by itself: the panel says it isn't sure, and looks first when you try again.

## Changing a status

A status you change in the panel changes in Jira first, and shows here once Jira confirms it:

- tick a task to close it, or untick it to reopen it;
- start the timer on a task to do, and it goes in progress;
- press the arrow on a task, or M, to choose from every status Jira allows next.

When more than one status fits, Task Groups asks you which. If Jira refuses, the task stays as it was and the panel says why.

## How your time is logged

Each time a timer stops (you pause it, mark the task done, or start another), the session is sent to Jira as a worklog:

- on the task or subtask itself, for one from Jira;
- on the epic, for a task in its group that you kept here only, or on the task, for a subtask you kept here only. The task's title is not sent.

To say what you did, press the speech bubble beside the running timer: the comment goes with that session's worklog.

Every stop goes to Jira at once, in whole minutes. Less than a minute isn't sent: it waits, with its comment, for the next session on the same task, and so do leftover seconds. Worklogs wait in a queue while Jira can't be reached, and go out when it's back, each one once: after a request with an unknown outcome, Task Groups checks Jira's worklogs before sending it again. A small hourglass shows time still waiting. Each worklog belongs to the site and account it was made on and is never sent to another, even if you change the settings meanwhile. The same goes for leftover seconds and a comment not sent yet: they stay with the epic they were made for. Move the task to another epic and they wait on it, unsent, until it comes back; with the timer running, the time so far goes to the first epic.

**When a task from Jira leaves the panel** (it's no longer yours, was closed long ago, or you disconnected), its time and comment not sent yet are kept for that issue, on its site and account. They go back on the task if it returns. Until then Settings lists them, where you can read or discard them.

## When something's wrong

The line at the bottom of the sidebar says how Jira is doing; click it for Settings.

| Message | What to do |
| --- | --- |
| Jira refused the email or token | Check the email, and paste a new token. A token with scopes doesn't work here. Until you change them, Task Groups stops asking, so Atlassian doesn't lock your account behind a CAPTCHA. |
| No Jira at this address | Check the address in Settings. |
| Can't reach Jira; retrying | No network. Nothing is lost: worklogs wait. |
| Jira asked to slow down; retrying | Jira's rate limit. Task Groups waits as long as Jira asks. |
| Jira didn't accept the change | Your workflow may want more details for that status, or a permission you don't have. Open the task in Jira. |
| Worklogs not sent, see Settings | Jira turned a worklog down, usually because the issue is closed or you can't log work on it, or it was made for another account. Settings lists them; discard them there. |
| Epics not shown: the group limit is reached | You have more than 50 groups with the epics. Delete some groups of your own to make room. |

## What it asks Jira

**With Jira off, the plugin never contacts Jira.** With Jira on, it contacts only `https://<your site>.atlassian.net` for it, over HTTPS (links you click open in your browser):

- once per session, who you are: `GET /rest/api/3/myself`;
- every 30 seconds and when you open the panel, your epics and tasks: `POST /rest/api/3/search/jql` (a search, which changes nothing), and the tasks your subtasks are in when they're somebody else's: `POST /rest/api/3/issue/bulkfetch` (which only reads);
- once an hour, the statuses of your tasks' projects: `GET /rest/api/3/project/<key>/statuses`;
- when you change a status, what Jira allows and then the change: `GET` and `POST /rest/api/3/issue/<key>/transitions`;
- when you open an epic's page, a task's page or the form for a new epic, tick the box under No group, or add a task, what can be created: `GET /rest/api/3/project/search`, `GET /rest/api/3/issue/createmeta/<project>/issuetypes` and `/<type>`, and `GET /rest/api/3/user/assignable/search`. The people it lists are never saved;
- when you create an epic or a task: `POST /rest/api/3/issue`, then `GET` of its status, and `PUT /rest/api/3/issue/<key>/assignee` if the project's form has no assignee. Each one carries an issue property, `task-groups`, holding a random id;
- when you open the menu of a field that holds labels, or type in it: `GET /rest/api/3/jql/autocompletedata/suggestions`, with what you typed
- when you edit an epic, task or subtask: `PUT /rest/api/3/issue/<id>`, after `GET /rest/api/3/issue/<id>?expand=editmeta` for the form. For a type that needs a move: `GET /rest/api/3/mypermissions`, `POST /rest/api/3/bulk/issues/move` for that one issue, with no notification email, `GET /rest/api/3/bulk/queue/<task>` until it's done, and `GET /rest/api/3/issue/<id>` before and after;
- when you ask to delete one, what would go and whether you may: `GET /rest/api/3/issue/<id>` and `GET /rest/api/3/mypermissions`, and both again after you confirm, then `DELETE /rest/api/3/issue/<id>`;
- each timer session, the worklog: `POST /rest/api/3/issue/<key>/worklog`, and `GET` of that issue's worklogs when an earlier try may have gone through.

The token you paste goes straight to `~/.config/omarchy-task-groups/jira-token`, created readable only by you. It is read from there only if the file is yours and no one else can read it. It is handed to `curl` on its standard input, like everything else in a request (your email, the address, your comments), so none of it appears in a process list. The token is never written to `shell.json`, `tasks.json` or a log. Each request times out after 15 seconds and reads at most 1 MB. After errors the plugin backs off, up to 10 minutes; after Jira refuses the email or token, it waits until you change one of them.

# Jira sync for Task Groups

## Intent

The user works from Jira epics and wants to log the time they spend on them without
typing anything twice. The widget should mirror the Jira epics and tasks assigned to
them as groups and tasks, so they can run the widget's timer on a task. When a timer
session ends (paused, or the task is completed) the time goes to Jira as a worklog on
the right issue.

The plugin reads from Jira and writes only worklogs. It never creates, edits,
transitions or comments on issues.

## Goals

- An epic assigned to the user, or holding at least one task assigned to the user,
  appears as a group. Its tasks assigned to the user appear in it.
- Changes on Jira show up quickly: within about 30 seconds, and right away when the
  panel opens.
- Each timer session on a Jira-linked task becomes one worklog:
  - on a task that came from Jira, the worklog goes on that task;
  - on a task the user added by hand inside an epic's group, it goes on the epic.
- No time is lost: worklogs that can't be sent wait in a queue, and none is logged
  twice.
- The plugin passes marketplace review. In earlier rounds the reviewers looked hard at
  concurrency, bounded reads, and failure handling.

## Non-goals

- Writing anything to Jira except worklogs: no new issues, no status changes, no
  comments, no edits.
- Jira Server or Data Center: only Atlassian Cloud.
- Sub-tasks: only tasks directly under an epic.
- Webhooks or push. A desktop has no public endpoint, so the plugin polls.

## Anti-goals

The feature fails, even if it technically works, if any of these happens:

- Time logged twice, or lost.
- The API token shows up in `shell.json`, in process arguments, in logs or in
  `tasks.json`.
- The shell stalls on the network, or on a large response.
- Groups and tasks the user made by hand are touched by the sync.

## Constraints

- Jira Cloud authentication uses the user's email and an API token, sent as Basic
  auth.
- Omarchy plugin settings have no secret field type, so the token lives in its own
  file.
- Plugin UI safety guidance: use fixed HTTPS sources, timeouts and response size
  limits, and validate data. A periodic background refresh must be disclosed and the
  user must be able to turn it off.
- Jira rate limits:
  - a 429 response comes with `Retry-After`;
  - a single issue takes at most 20 writes per 2 s and 100 per 30 s;
  - Atlassian recommends exponential backoff with jitter.
- The existing Store limits stay: 50 groups, 2,000 tasks, 500 notes, 1 MiB file, 40
  characters per group name and 2,000 per title.

## Approaches

1. **Requests from QML** (`XMLHttpRequest` inside the shell). Rejected: the response
   can't be bounded or aborted by size, and the token would pass through QML. The
   reviewers already objected three times to unbounded work in the shell process.
2. **Requests through `curl`, started by the plugin's service.** Chosen. It is the
   same pattern as the Store's locked file read:
   - `--max-time` gives a timeout, and `head -c` caps the response;
   - the token is read by the helper script and never appears in argv;
   - curl ships with Omarchy, so nothing new needs installing.
3. **A separate daemon** (for example Python under systemd) writing `tasks.json`
   under the same lock. Rejected: the marketplace can't install it, and it is a second
   program to keep in step with the plugin.

The user handed the choice of approach to Claude ("fai tu, basta che funzioni e passi
le revisioni").

## Decided with the user

- **Jira Cloud.** The user is identified by the token, through `/rest/api/3/myself`.
- **What appears:**
  - an epic appears as a group if it is assigned to the user, or holds a task
    assigned to the user;
  - only tasks assigned to the user appear in it;
  - a task assigned to someone else never appears.
- **When a group goes:**
  - an epic's group disappears when the epic is closed, or when it is no longer the
    user's and holds no task of theirs;
  - tasks the user added by hand in that group go with it;
  - groups the user made never change.
- **Which issue gets the time:**
  - a Jira task's time goes on that task;
  - a task added by hand in an epic's group logs on the epic, including an epic that
    isn't the user's (Claude's proposal; the user did not object);
  - a task in a manual group, or in no group, logs nothing.
- **Nothing added in the widget goes to Jira**, except worklogs.
- **Fast:** polling every 30 s, and immediately when the panel opens.

## Calls made by Claude (to check)

1. **Status, last change wins.** A Jira task's tab follows its Jira status category
   (To Do → To do, In Progress → In progress, Done → Done), but only when that
   category changes on Jira. Starting a timer, or completing a task in the widget,
   moves it locally, and the next poll does not undo that unless Jira's status
   actually changed.
2. **Done tasks** come from Jira only while recently updated (last 14 days), so
   years of closed tasks don't flood the Done tab.
3. **Jira-owned items can't be edited or deleted in the widget.** That covers an
   epic's group (name, deletion) and a Jira task (title, deletion, moving it to
   another group). They change only on Jira. Starting a timer, completing a task,
   adding tasks into the group and moving manual tasks into it all work as before.
4. **Sessions under a minute.** Jira logs whole minutes, so the seconds left over
   from a session are carried to the next session on the same issue, never dropped.
5. **A disappearing task with a running timer:** the timer stops, and the session is
   queued like any other.
6. **Group names.** The group name is the epic's summary, cut to 40 characters, and
   the epic key (`PROJ-12`) shows beside it. Jira groups don't count against the
   duplicate-name rule for manual groups.
7. **Limits.** If more than 50 epics qualify, the 50 most recently updated are shown
   and the panel says some are hidden. Tasks follow the existing 2,000 limit.
8. **Status line.** A small Jira line in the panel shows: "connected as <name>",
   "last synced <time>", "<n> worklogs waiting", or the error.
9. **Off by default.** It is turned on in the widget's Omarchy settings.

## Design

### Settings

These go in the manifest `barWidget.schema`, so they live in `shell.json` and are not
secret:

| Setting | Values |
| --- | --- |
| `jira` | `On` / `Off`, default `Off` |
| `jiraSite` | `yourcompany.atlassian.net`; must match `^[a-z0-9][a-z0-9-]*\.atlassian\.net$` |
| `jiraEmail` | the Atlassian account email |

The token is in `~/.config/omarchy-task-groups/jira-token`:

- one line, created by the user;
- the plugin refuses it unless the file is mode 600 and owned by the user, and says
  why in the panel;
- the README shows how to create it with `umask 077`.

BarWidget passes `settings` to the service, as the Spotify plugin does
(`applySettings`). Only the service instance runs the sync; a fallback Store (under a
replacement bar) shows Jira items but does not sync.

### Requests

One helper script per request, started through Quickshell `Process`:

```
sh -c '<script>' sh <method> <url> <max-bytes>
```

- It reads the token file. The email is passed on stdin together with the request
  body.
- It writes a curl config on stdin (`user = "email:token"`), so neither the email
  nor the token appears in argv. Both are validated against strict character sets
  first.
- It runs `curl -sS --proto =https --max-time 15 --max-filesize <max>`, piped
  through `head -c <max+1>`, and prints the HTTP status, then the body.
- The base URL is always `https://<jiraSite>`, so no other host can be reached.
- Responses larger than 1 MiB are refused. JSON is parsed in QML only after the size
  check.

Endpoints to confirm with a real call first (the official docs didn't render during
design):

| Purpose | Request |
| --- | --- |
| Who the token belongs to | `GET /rest/api/3/myself` → `accountId`, `displayName` |
| Search | `POST /rest/api/3/search/jql`, with `jql`, `fields`, `maxResults` (≤ 100) and `nextPageToken` |
| Add a worklog | `POST /rest/api/3/issue/{key}/worklog` with `{ timeSpentSeconds, started: "2026-12-19T09:30:00.000+0000" }` → 201 |
| Check worklogs | `GET /rest/api/3/issue/{key}/worklog?startedAfter=<ms>&startedBefore=<ms>` |

### What is read

1. **Epics assigned to the user:**
   `assignee = currentUser() AND issuetype = Epic AND statusCategory != Done`.
2. **The user's tasks under any epic:**
   `assignee = currentUser() AND parent is not EMPTY AND issuetype not in subTaskIssueTypes() AND (statusCategory != Done OR updated >= -14d)`.
   Fields: `summary`, `status`, `parent`. Keep only tasks whose parent is an epic,
   that is, whose parent issuetype `hierarchyLevel` is 1. The parent's `summary` and
   `status` give the group for epics that aren't the user's.

The whole result replaces the Jira-owned part of the data:

- groups and tasks carry `jira: { key, id }`;
- the Jira status category last seen is stored on each task, for call 1.

The new data goes through `Store.apply`, so the locked merge, the limits and the
failure handling all apply. Manual items are never changed by a sync.

Paging:

- at most 100 results per page;
- at most 21 pages per query, so no more than about 2,000 tasks;
- a poll that doesn't finish leaves the data as it was.

### Worklogs

When a session ends on a Jira-linked task (pause, complete, stop because the task
disappeared, or a timer moving to another task), the Store queues
`{ id, issueKey, started, seconds }` in `tasks.json` under `pendingWorklogs`.

- `seconds` is whole minutes. The remainder is carried in the task's
  `unloggedSeconds`.
- The queue is capped at 500 entries. Past that, the oldest entries are kept and the
  panel warns.

Sending, one entry at a time:

1. **Claim it under the lock:** set `sendingSince` to now and `attempts` += 1.
2. **POST the worklog.**
   - On 201, remove the entry.
   - On 400 or 404 (the issue is gone, or the request was refused), keep the entry
     and show it in the panel with a "discard" action. Never drop time silently.
   - On 401 or 403, pause the queue and show a token error.
   - On 429 or 5xx, back off, honouring `Retry-After`, with jitter, up to 10 minutes.
3. **No double logging.** A timeout, or an entry claimed more than 2 minutes ago, is
   an unknown outcome. Before posting such an entry again, the sender fetches that
   issue's worklogs for the session's `started` ±1 minute, by the user's
   `accountId`, with the same `timeSpentSeconds`. If one exists, the entry counts as
   sent.

### UI

- Jira groups show an icon and the epic key.
- On Jira-owned items the delete, rename, move and edit actions are hidden.
- The Jira status line sits at the bottom of the sidebar.
- All Jira text is shown as PlainText, and is cleaned and cut like other text.

### Failure and privacy

- Offline or an expired token: the panel says so, the queue keeps everything, and
  the timers work as before.
- README, Data and privacy section:
  - the plugin contacts only `https://<your site>` and only when Jira is turned on;
  - every 30 s;
  - what it reads, and that it writes only worklogs;
  - where the token lives.

## Tests

- **Node:**
  - mapping Jira results onto the data: appear, disappear, last change wins for
    status, epics that aren't the user's;
  - choosing the worklog target;
  - minute rounding and carrying the remainder;
  - queue claims and the double-send check, driven by fake responses.
- **Quickshell (`tests/store/run.sh`):** a sync scenario against a local HTTPS stub
  is not possible, because the site must be `*.atlassian.net`. The request helper
  therefore gets a test hook: a `TG_JIRA_FAKE` directory of canned responses, read
  instead of curl and used only by tests. Scenarios:
  - a sync;
  - a worklog that succeeds;
  - a timeout followed by the double-send check finding the entry.
- **Real check before release:** a run against the user's Jira.

## Left to the builder

- Exact field shapes, after the first real call.
- Icon glyphs and the layout of the status line.
- The internal structure of the service: one Jira component next to the Store.

## Added after approval (2026-12-19)

The user approved the design and asked for three more things: a guide inside the
widget, a better GitHub page, and a better store listing. They left the details to
Claude ("pensa a tutto tu"). Task Groups 1.2.1 was approved and listed on the
marketplace the same day, so this work ships as a listing update.

### Guide in the widget

A "Guide" entry sits at the bottom of the sidebar, beside Notes. It opens a
read-only page in the main area with three short sections:

1. **Using Task Groups:** groups, tabs, timers, notes, undo and drag to move.
2. **Keys:** the same table as the README.
3. **Connect Jira:** a live checklist. Each step shows a tick or what's wrong:
   - Jira turned on in the widget's settings, with how to get there;
   - site set and valid;
   - email set;
   - token file present, mode 600, owned by the user, with the exact command to
     create it;
   - connected as `<displayName>`, or the error Jira returned.

It also names what is sent where: the site only, worklogs only.

All text comes from the i18n catalogs, in English and Italian, and is shown as
PlainText. The guide stays reachable from the keyboard: Tab cycles to it like any
other sidebar entry.

### GitHub page (README)

Rewritten for someone deciding whether to install:

1. a one-line pitch and the animated preview;
2. what it does, in short bullets;
3. install;
4. a Jira section: what syncs, how time is logged, a step-by-step setup that matches
   the in-widget checklist, and troubleshooting;
5. keys;
6. data and privacy, including the network behaviour Jira adds;
7. limits;
8. removal;
9. tests;
10. license.

### Store listing

The listing is built from `manifest.json` (name, description), the README, and the
root preview. A root `preview.gif` takes priority and animates.

- New `manifest.json` description that names the Jira time logging.
- New `preview.gif`, a short loop recorded from the real panel with demo data:
  groups, a running timer, a Jira epic group, the guide. Keep `preview.png` as the
  static frame.
- The tags stay `bar` and `quickshell`. Tags are set on the submission, not in the
  repository.

### Release

- Work happens on the `jira-sync` branch. `main` only moves when the update is ready
  to submit, because every new commit on `main` shows "Update unverified" on the
  listing until it is approved.
- After the merge, submit the update with the marketplace's "Plugin verification"
  form, using the full SHA of `main` HEAD. Expect a security baseline result of
  `review-required`, because the plugin now makes network requests. The README and
  the issue notes explain the capability up front.

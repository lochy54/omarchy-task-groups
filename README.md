# Task Groups

A checklist for the [Omarchy](https://omarchy.org) bar that sorts your tasks into groups you name yourself.

![Task Groups](preview.png)

- **Groups** sit down the side. Pick one to see only its tasks; anything you add goes into it.
- **Drag** a task onto a group to move it.
- **To do, In progress and Done** tabs in every group.
- **Timers**: time one task at a time, always in view along the bottom.
- **Notes**: quick text you can copy with a click.
- **Undo** for anything you delete. Deleting a group deletes its tasks too.
- English and Italian, following Omarchy's language.

## Install

```bash
omarchy plugin add https://github.com/lochy54/omarchy-task-groups.git --enable
```

## Use

Click the checklist icon in the bar, type a task and press Enter. Hover over a task to time, move, edit or delete it.

| Key | Action |
| --- | --- |
| Tab, Shift+Tab | Next or previous group |
| Down, Up | Move between the input and the tasks |
| Left, Right, or Ctrl+1 to 3 | Change tab (arrows from the task list) |
| Space | Mark done |
| Enter | Start or pause the timer |
| M | Move to a group |
| E | Edit |
| Delete | Delete |
| Ctrl+Z | Undo a deletion |
| Shift+Enter | New line while typing |

## Dependencies

None beyond Omarchy 4.5 or newer.

## Data and privacy

Everything is stored in `~/.local/share/omarchy-task-groups/tasks.json`. The plugin makes no network requests.

The plugin's service owns this file, and the bar on every monitor shares it. Every save is a read-modify-write under a lock (`tasks.lock`, next to the file), so a writer never replaces a version it hasn't read. That also holds under a replacement bar, which gets a store of its own, and when the file changes on disk while you edit. The file is read by a helper process, never by blocking the shell, and only up to 1 MB of it is parsed.

If a save fails (a full disk, a read-only folder), your changes stay in the panel, a message says so, and saving is retried every few seconds.

The file holds at most 50 groups, 2,000 tasks and 500 notes, up to 1 MB. A file past those limits is shown as an error and left untouched. The panel refuses additions past them, including edits that would pass them only once merged with another bar's, and says so.

## Remove

```bash
omarchy plugin remove lochy.task-groups
```

Your tasks stay on disk. To delete them too, remove `~/.local/share/omarchy-task-groups`.

## Tests

```bash
node --test tests/
```

In a graphical session, `tests/store/run.sh` runs the real store in Quickshell four times: three stores on one file saving over each other (no edit may be lost), a save that fails and is retried, a file past the size limit (it must be neither loaded nor written), and two edits that each fit but together would pass the limits (the file must never pass them).

## License

[MIT](LICENSE)

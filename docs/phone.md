# Task Groups on your phone

Do what the panel does from your phone, at home or away: timers, tasks, groups, notes and Jira. It's off until you link a phone.

![On the phone: the running timer and what can be done with a task, a new task in Jira with its fields, and the question before deleting one](images/phone.png)

## Link a phone

1. In the panel, open **Settings** and choose **Link a phone**.
2. Scan the code with the phone's camera and open the link.
3. If you like, press **Add** on the page to put it on the Home screen. On an iPhone, the page tells you how.

There's nothing to install and no account to make. You can link as many phones as you want with the same code.

**Unlink every phone** makes the old code useless. The phones that are open clear their list at once; the others, the next time they connect. If this computer is offline when you unlink, a phone keeps the last list it had, but can't do anything with it.

## What you can do

Tap a task, a group or a note to see what you can do with it.

- **Timer**: start, stop and complete. For a task that logs to Jira, it asks what you did.
- **Add** a task to a group, to a task or to no group. In an epic's group it's made in Jira. Under No group, tick **Create it in Jira** and pick the project. Either way you pick the type and fill in the same fields as in the panel.
- **Edit** in Jira: title, type, who it's for and the other fields, for tasks and epics. Your own tasks, groups and notes are renamed at once.
- **Status**: pick any that Jira offers. **Done** has the last 60 tasks done, to reopen them.
- **Move** a task of your own, and choose whether Jira gets it too.
- **Groups and epics**: make, rename and delete them.
- **Notes**: write, edit, copy and delete them.
- **Delete**: your own tasks and groups ask first, as there's no undo on the phone. What's in Jira is deleted only after the computer has asked Jira what would go with it and you've said yes to that. If something changes meanwhile, it asks again.

The page shows up to 200 tasks not done yet, and says how many more there are. Settings, linking Jira and time that Jira refused stay on the computer.

## When the computer is off

The computer does all the work, Jira included, so it has to be on. What you do meanwhile stays on the phone and on the relays, and is carried out when the computer is back, in order and with the time you did it. That holds for about a week. A timer started on the computer after the one you started on the phone stays as it is.

Some things need Jira's answer, so they wait until the computer is on: editing or deleting what's in Jira, picking a status, making an epic, and the fields of a new task. You can still add the task without them. If Jira then asks for more, the task says so, and you finish it from the phone or the computer.

## Privacy

The computer and the phone leave each other messages on four public [Nostr](https://nostr.com) relays: `nos.lol`, `relay.primal.net`, `relay.snort.social` and `nostr.mom`. They work together, so one that's down changes nothing.

- **Messages are encrypted and signed** ([NIP-44](https://github.com/nostr-protocol/nips/blob/master/44.md), [BIP-340](https://github.com/bitcoin/bips/blob/master/bip-0340.mediawiki)) with a key made on this computer. It's only in the code you scan, on the phones you link and in `~/.config/omarchy-task-groups/phone-key`, readable only by you.
- **Relays see** your internet address, when messages are sent and how large they are. They may keep the encrypted messages longer than asked, so someone who had both those and the key could read them.
- **The phone gets** the titles, groups, times and Jira codes of your tasks, your notes, the comment of a session not sent yet and your Jira site's address. When you open a form, it also gets what that form shows: fields, choices and the names of people you can assign to. It never gets Jira's token or your email. With **Titles from Jira on the phone** set to **Only their codes**, titles and epics' names from Jira don't leave this computer, nor do the texts in its fields when you edit.
- **The page** is hosted on GitHub Pages, from [its own repository](https://github.com/lochy54/task-groups-phone), and holds no data. The key is in a part of the link that browsers don't send. As with any page, whoever controls it could change it.

On the computer, `src/phone_link.py` does this, with only Python's own library. It makes no request while the phone is off in Settings.

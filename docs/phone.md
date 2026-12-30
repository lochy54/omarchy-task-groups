# Task Groups on your phone

Start and stop timers, complete tasks and add new ones from your phone, at home or away. It's off until you link a phone.

## Link a phone

1. In the panel, open **Settings** and choose **Link a phone**.
2. Scan the code with the phone's camera and open the link.
3. If you like, press **Add** on the page to put it on the Home screen. On an iPhone, the page tells you how.

There's nothing to install and no account to make. You can link as many phones as you want with the same code.

**Unlink every phone** makes the old code useless. The phones that are open clear their list at once; the others, the next time they connect. If this computer is offline when you unlink, a phone keeps the last list it had, but can't do anything with it.

## What you can do

- **See** the tasks you haven't done, with their time. Up to 200; the page says how many more there are.
- **Start and stop** the timer. For a task that logs to Jira, it asks what you did.
- **Complete** a task. If Jira has more than one status for that, you pick it on the phone.
- **Add** a task to a group. In an epic's group it's made in Jira, with the type you pick. If Jira asks for more, you finish it on the computer.

Deleting, editing, notes and settings stay on the computer.

## When the computer is off

The computer does all the work, Jira included, so it has to be on. What you press meanwhile stays on the phone and on the relays, and is carried out when the computer is back, in order and with the time you pressed it. That holds for about a week. A timer started on the computer after the one you pressed on the phone stays as it is.

## Privacy

The computer and the phone leave each other messages on four public [Nostr](https://nostr.com) relays: `nos.lol`, `relay.primal.net`, `relay.snort.social` and `nostr.mom`. They work together, so one that's down changes nothing.

- **Messages are encrypted and signed** ([NIP-44](https://github.com/nostr-protocol/nips/blob/master/44.md), [BIP-340](https://github.com/bitcoin/bips/blob/master/bip-0340.mediawiki)) with a key made on this computer. It's only in the code you scan, on the phones you link and in `~/.config/omarchy-task-groups/phone-key`, readable only by you.
- **Relays see** your internet address, when messages are sent and how large they are. They may keep the encrypted messages longer than asked, so someone who had both those and the key could read them.
- **The phone gets** the titles, groups, times and Jira codes of your open tasks. It never gets Jira's token, your email, comments or notes. With **Titles from Jira on the phone** set to **Only their codes**, titles and epics' names from Jira don't leave this computer.
- **The page** is hosted on GitHub Pages and holds no data. The key is in a part of the link that browsers don't send. As with any page, whoever controls it could change it.

On the computer, `src/phone_link.py` does this, with only Python's own library. It makes no request while the phone is off in Settings.

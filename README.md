# Alfred

A small round bubble that floats above every app on your Mac and shows how many to-dos are still open. Click it to open your list for the day, add tasks, tick them off or delete them. Anything left open carries over to the next day. Days run from 4 am to 4 am.

Personal project. See [PLAN.md](PLAN.md) for the design and decisions.

## Features

- **Always on top.** A small bubble floats over every app, on every desktop and over full-screen apps, without stealing focus from what you're working on.
- **Open-task count.** A red badge shows how many tasks are still open. It disappears when you're done.
- **Drag it anywhere.** Move the bubble wherever suits you. Alfred remembers the spot and keeps it on screen if a monitor is unplugged.
- **Quick capture.** Click the bubble, type a task and press Return. Tick it off, double-click to rename, or delete it (it stays greyed out with a skull for the rest of the day).
- **Carry-over.** Anything left open moves to the next day automatically, marked with how many days it has waited. A day runs from 4 am to 4 am, so late-night work counts towards the day you started it.
- **Reminders.** Add minutes next to a task (90, 1h30 or 1:30) to get a macOS notification later, with Mark Done and Snooze buttons.
- **Daily history.** See what you added, closed and deleted each day, and what was still open.
- **Your own quotes.** A card under your tasks shows a different quote each time you open it, from a file you write yourself.
- **Your own bubble image, even a GIF.** Pick any picture and crop it to a square in a built-in crop tool. Animated GIFs (and animated PNG or WebP) keep playing in the bubble.
- **Private by default.** Everything stays on your Mac, in a JSON file with daily backups. There are no accounts, servers or tracking.

<table>
  <tr>
    <th>Floating bubble</th>
    <th>Opened</th>
  </tr>
  <tr>
    <td align="center" valign="top">
      <img src="docs/images/bubble.png" width="140" alt="Alfred's round floating bubble with a red badge showing 14 open tasks"><br>
      <sub>Floats over every app. The badge shows open tasks.</sub>
    </td>
    <td align="center" valign="top">
      <img src="docs/images/expanded.png" width="360" alt="The opened view: today's task list over a Batman background, with an add field and a quote card below"><br>
      <sub>Click the bubble: today's tasks, an add field and a quote.</sub>
    </td>
  </tr>
</table>

## Install

You need a Mac on **macOS 14 (Sonoma) or later**. There's no download: you build the app on your own Mac, which takes about five minutes. Because you build it yourself, macOS doesn't show an "unverified developer" warning.

**1. Install Apple's developer tools** (one time; free, about a 1 GB download):

```bash
xcode-select --install
```

**2. Download the code.** If the repo is private, ask the owner to add you as a collaborator first.

```bash
git clone https://github.com/bill-amanjha/alfred.git
```

**3. Build and install.** This builds a release version, copies it to `/Applications` and opens it.

```bash
cd alfred && make install
```

**4. First run**

- The bubble appears in the bottom-left of the screen, and a bat icon appears in the menu bar.
- The first time you set a reminder, macOS asks whether Alfred may send notifications. Click **Allow**.
- Optional: menu bar → Settings → **Launch at Login**, so Alfred starts when you log in.

Your tasks start empty and stay on your Mac. They are never part of the repo.

### Update

```bash
cd alfred && git pull && make install
```

### If something goes wrong

- **The build fails on an older Mac.** Alfred needs Swift 5.10 or newer. Check with `swift --version`. If it's older, update the developer tools (Software Update, or run `xcode-select --install` again).
- **You already have another app called Alfred** (for example the Alfred launcher). `make install` replaces `/Applications/Alfred.app`, so it would overwrite that app. Rename this one first, or run it from the build folder instead with `make run`.
- **Reminders don't appear.** Open System Settings → Notifications → Alfred and turn on Allow notifications. With notifications off, Alfred shows an alert instead, but only while it's running.

### Uninstall

Quit Alfred from the menu bar, then:

```bash
rm -rf /Applications/Alfred.app
```

To delete your tasks and settings as well:

```bash
rm -rf ~/Library/Application\ Support/Alfred && defaults delete com.bill-amanjha.alfred
```

## Develop

```bash
make run        # debug build, then launch build/Alfred.app
make test       # unit tests (day logic, carry-over, reminders, quotes, GIF cropping, storage, geometry)
make install    # release build copied to /Applications (needed for Launch at Login)
```

## Using it

| Do this | To |
|---|---|
| Click the bubble | Open or close today's list |
| Drag the bubble | Move it anywhere; its position is remembered |
| Type and press Return | Add a task |
| Type minutes in the ⏰ box too (90, 1h30 or 1:30) | Get a notification that many minutes later, with Mark Done and Snooze 10 min |
| Click a checkbox | Close or reopen a task |
| Double-click a task | Rename it |
| Hover, then × | Delete it (shown greyed out with a skull for the rest of the day) |
| Right-click a task | Mark done, reopen, edit, set or remove a reminder, delete or restore |
| Esc or click elsewhere | Close the list |
| Right-click the bubble, or the bat icon in the menu bar | History, show or hide the bubble, quit |
| Menu → Settings | Change the bubble image (pick a picture or GIF, then drag and resize a 1:1 square), go back to the default image, reset the bubble's position, launch at login |

A small `2d` beside a task means it has been carried over for two days, and 🔔 2:30 pm shows a reminder that's still to come.

Under the task list is a card showing one of your own quotes, with the principle it stands for. It changes each time you open Alfred. Alfred doesn't include any quotes; add yours as described below. Until you do, the quote card stays hidden.

Reminders use macOS notifications. macOS asks for permission the first time you set one. If notifications are turned off for Alfred, it shows an alert instead, but only while it's running.

## Add your own quotes

Quotes live in a small JSON file that you write. Each entry has four fields:

```json
[
  {
    "principle": "Your principle",
    "icon": "⭐️",
    "text": "Your quote goes here.",
    "author": "Who said it"
  }
]
```

| Field | What it is |
|---|---|
| `principle` | Short label, shown in bold in the pill |
| `icon` | Any emoji or short symbol, shown in the circle |
| `text` | The quote itself |
| `author` | Who said it, shown as "~ Author" |

Add as many entries as you like, separated by commas. There are two ways to use the file.

**Option 1: bake the quotes into your build.** From the `alfred` folder:

```bash
cp Resources/quotes.example.json Resources/quotes.json
```

Edit `Resources/quotes.json`, then rebuild:

```bash
make install
```

Git ignores `Resources/quotes.json`, so your quotes are never committed or pushed.

**Option 2: no rebuild.** Put the same file here:

```bash
mkdir -p ~/Library/Application\ Support/Alfred && cp Resources/quotes.example.json ~/Library/Application\ Support/Alfred/quotes.json
```

Edit it, and the next time you open Alfred's card it picks up the change. If both files exist, this one wins.

If the file has a mistake (a missing comma or quote mark, for example), Alfred skips it and hides the quote card. Check the file with:

```bash
python3 -m json.tool Resources/quotes.json
```

## Data

Tasks are stored in `~/Library/Application Support/Alfred/tasks.json` (a custom bubble image goes in `avatar.png` next to it, or `avatar.gif` if it's animated), with a daily copy in `backups/` (the last 14 are kept). If the file ever becomes unreadable, it is moved aside rather than overwritten.

## Dev aids

```bash
build/Alfred.app/Contents/MacOS/Alfred --snapshot /tmp/alfred-snap   # render bubble and card to PNGs with sample tasks
open build/Alfred.app --args --open                                   # launch with the list open
```

Inter (the design's font) is used if installed, otherwise the system font.

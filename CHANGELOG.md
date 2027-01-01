# Changelog

All notable changes to Geas. The section for a tagged version becomes the
GitHub Release notes.

## Unreleased

## 0.8.2 — 2027-01-01

The app tells you when a newer Geas is out.

- **New versions:** the app looks once a day for a newer Geas and says so
  at the foot of the sidebar and in Settings, with a link to the release.
  It asks GitHub's public API with no token and nothing about you or the
  device. **Settings → Check for new versions** turns it off.

## 0.8.1 — 2027-01-01

Tasks can stay on one device with no account, or sync through GitLab
instead of GitHub; and adding a folder on a phone works.

Nothing changes for devices already syncing with GitHub. GitLab sync is
new and has only been tested against GitLab's documented API, not a live
server: keep a copy of anything important until you've seen two devices
sync.

- **Fixed:** on a phone, adding a folder from the menu did nothing, and a
  new list was added without opening it.
- **GitLab:** the data repo can be a private project on gitlab.com or a
  self-hosted GitLab. Setup asks which host, and for your own server its
  address; in the CLI, answer `gitlab` at `geas setup`, or use
  `geas init <group/project> --host gitlab [--url <address>]`. Each device
  needs a personal or project access token with the `api` scope.
- **This device only:** Geas no longer needs a GitHub repo. Setup offers
  **Use this device only** (in the CLI, `geas init --local`, or answer
  `local` at `geas setup`): no account, no token, and nothing syncs.
  **Connect** in Settings, or `geas setup`, adds a repo later, and what
  was on the device goes into it.
- Built with Flutter 3.50.4.

## 0.8.0 — 2026-12-30

Health split into Meds, Food and Exercise tabs, and OnTrac tracking
numbers.

Update every device together: 0.7.0 and earlier can't read a task that
has an OnTrac package.

### Added
- **Health tabs:** Health is split into Meds, Food and Exercise tabs, so
  medications and sensors, food logs and exercise logs each have their
  own page. Adding from a tab starts on that tab's kind.
- **OnTrac tracking numbers:** numbers that are `C` or `D` and fourteen
  digits, and LaserShip's `1LS…` and `LX…` numbers, are recognized as
  OnTrac and open on ontrac.com. Or pick it with `--carrier ontrac`.

### Changed
- Updated `go_router`, `home_widget`, `material_ui`,
  `flutter_local_notifications` and `path_provider`.

## 0.7.0 — 2026-12-22

A food log with daily targets and an exercise log in Health, and
YunExpress tracking on yuntrack.com.

Update every device before starting a food or exercise log: 0.6.0 shows
one as a medication, and its Take button adds an empty entry.

### Added
- **Food log:** a new kind of thing to track in Health. Log what you ate
  with its calories, carbs, protein and fat, any of which can be left
  out. Typing something you've logged before offers it with the numbers
  it had. The card shows today's totals, the average day this week and a
  bar of calories for each day; the log's own screen lists every day with
  its total, and tapping an entry changes it. In the CLI,
  `geas health add Food --kind food`, then
  `geas log food Oatmeal --kcal 300 --carbs 54`.
- **Daily food targets:** edit a food log to give it a daily target for
  calories, carbs, protein or fat, any or all. Today then reads against
  them ("770 of 2000 kcal"), the log's screen has a bar for each with
  what's left or how far over, and earlier days read against them too.
  Going over on calories, carbs or fat is flagged, today and on each
  earlier day; more protein than planned isn't.
  In the CLI, `geas health target food --kcal 2000 --protein 120`; 0
  takes one away.

- **Exercise log:** another new kind of thing to track in Health. Log an
  activity and how long it took, or a strength exercise with its sets,
  each with reps and weight in lb or kg. An exercise you've done before
  starts from the sets it had last time. The card shows today and the
  week (days active, minutes, sets and weight lifted) with a bar for each
  day; the log's own screen lists every day with its total and marks a
  new best when you lift more than ever before. It can be due every so
  often, with a reminder, like a medication. In the CLI,
  `geas health add Gym --kind exercise`, then `geas log gym 30min Walk`
  or `geas log gym Squat 5@135 3x5@225`.

### Changed
- **YunExpress tracking:** `YT…` numbers now open on YunExpress's own
  tracking site, yuntrack.com, in place of GOFO's. Packages already saved
  pick this up with no change to their files.
- **License:** Geas is now free software under the GNU Affero General
  Public License, version 3 only (AGPL-3.0-only). Versions up to 0.6.0
  remain under the PolyForm Shield License 1.0.0.

## 0.6.0 — 2026-11-23

Lists sorted by hand, folders inside folders, syncing while closed on
macOS and Linux, and reminders that follow you between devices.

Update every device together: 0.5.0 ignores a hand-sorted order, shows
nested folders side by side, and doesn't clear dismissed reminders.

### Added
- **Reminders that follow you:** tapping a reminder dismisses it on your
  other devices too, once they sync, and opens the task or tracker.
  Finishing the task or logging the dose clears its reminder everywhere.
  Settings has a time for tasks with no time, in place of the fixed
  9:00. On Linux, reminders now arrive with Geas closed.
- **Syncing while closed on macOS and Linux:** with **Sync on its own**
  on, Geas now syncs in the background on the desktop too. On macOS
  (13 or later) it appears under Login Items & Extensions in System
  Settings; on Linux it's a systemd user timer, `geas-sync.timer`. After
  an update, macOS may ask once to let Geas read its token from the
  Keychain; choose Always Allow.
- **Folders inside folders:** **Move into folder** on a folder's menu
  puts it inside another. Deleting a folder now moves what was in it up
  one level. **Reorder folders** lets you drag the folders at one level
  into order, and the sidebar remembers which folders you closed. In the
  CLI, `geas folders nest`, `unnest` and `move`.
- **Sort a list by hand:** choose **Sort by hand** in a list's menu and
  drag its tasks into the order you want. New tasks go on top. Switch
  back to sorting by due date at any time. In the CLI,
  `geas lists sort <list> manual` and `geas move <id> <position>`.

## 0.5.0 — 2026-11-22

Folders that group lists, saved filters and Health trackers, and Amazon
tracking numbers.

Update every device together. 0.4.0 ignores folders, so everything looks
unfiled there, and it can't read a task that has an Amazon package.

### Added
- **Folders:** group lists, saved filters and Health trackers under a
  name. Each folder is a collapsible section in the sidebar, and Health
  shows its trackers under the folder's heading. Use **Move to folder**
  on a list's, filter's or tracker's menu; deleting a folder keeps what
  was in it. In the CLI, `geas folders`.
- **Amazon tracking numbers:** numbers starting `TBA` (or `TBC`, `TBM`)
  are recognized as Amazon and open on Amazon's tracking page.

## 0.4.0 — 2026-11-19

Recurring tasks, quick add, search and saved filters, reminders, dose
amounts and a Health widget, and syncing on its own on every platform.

Update every device together: 0.3.0 keeps a task's repeat and a
medication's unit and dose but ignores them, so a repeating task finished
there doesn't come back.

### Added
- **Recurring tasks:** set a task to repeat every day, weekday, week,
  month or year, or every so many ("10 days", "6 weeks"). Finishing it
  adds the next one, due on the next date after today, with the same
  list, tags, priority and notes and its checklist unticked. In the CLI,
  `geas add -r weekly`.
- **Quick add:** type `#tag`, `^list`, `!high` (or `!med`, `!low`) and a
  date at the end, like `Order diodes #tayda ^pedals !high fri 5pm`, in
  the app's add field or `geas add`. `geas add --plain` takes the title
  as typed.
- **Search and saved filters:** a Search view that finds tasks as you
  type: words in the title or notes, `#tag`, `^list`, `!high`,
  `due:today` (or `week`, `overdue`, `none`, `any`) and `is:done` or
  `is:all`. Save a search as a filter and it gets its own entry in the
  sidebar, synced to every device. In the CLI, `geas find`, with
  `--save <name>` and `-f <filter>`, and `geas filters`.
- **Reminders:** turn on **Remind me** in Settings and Geas notifies you
  when a task is due (at 9:00 if it has no time) and when a medication or
  sensor is due again. It's set per device. On Android and macOS they
  arrive with Geas closed; on Linux only while it's open.
- **Dose amounts in Health:** give a medication a unit and a usual dose
  ("500 mg") and each time you log it carries an amount. The card, the
  chart and `geas health` then show how much per day, not how many
  times. Log a different amount with **A different amount** or
  `geas log --amount`.
- **A Health widget on Android:** your medications and sensors on the
  home screen, with when each was last logged and is next due, and a
  button to log one without opening the app.
- **Undo:** on the Health widget, the button reads Undo for two minutes
  after you log from it. And reopening a finished repeating task removes
  the next one it made.
- **Background sync on Android:** Geas syncs about every half hour while
  it's closed, whenever there's a network, so the home-screen widget shows
  changes from your other devices without opening the app. Android may
  put a run off to save battery.
- **Syncing on its own, everywhere:** while Geas is open it now syncs on
  a timer on every platform, not only on launch, on return and after
  edits. Settings has a switch for it and how often, from 15 minutes to
  4 hours; on Android the same setting drives the background sync.

### Fixed
- **Two syncs at once on Android:** ticking a task on the home-screen
  widget while another sync was running could have both work on the same
  files. Now one waits for the other.

## 0.3.0 — 2026-11-17

A Health view for logging medication doses and CGM sensor changes, and
more tracking numbers recognized.

Update every device before adding a `YT…` package: 0.2.0 can't read a
task with a GOFO package and reports it as unreadable.

### Added
- **Health:** a new view for logging each time you take a medication or
  replace a CGM sensor. Each one shows when it was last logged and how
  often: doses today and per day over the last week and month, or for a
  sensor the day of wear and how long each has lasted on average. One tap
  logs it now (with undo), earlier times can be added, and every time is
  listed with the gap since the one before. Set how often something is due
  and it shows when the next is, and counts in the sidebar once that has
  passed. Logs sync like tasks, and times logged on two devices never
  conflict.
- **Reordering Health:** drag a card by its handle to put what you track
  in the order you want; `geas health move <name> <position>` in the CLI.
- **More tracking numbers recognized:** international postal numbers
  (two letters, nine digits and a country code, like `LA123456789CN`) open
  on USPS, and YunExpress `YT…` numbers open on GOFO, which delivers them
  in the US.
- **CLI:** `geas health` shows the same numbers, `geas health add` and
  `rm` manage what's tracked, and `geas log <name>` (or `geas take`) logs a
  time, with `--at "yesterday 9pm"`, `--note` and `--undo`.

## 0.2.0 — 2026-11-10

An Android home-screen widget for the Eisenhower matrix, an About section
in Settings, and a new icon.

### Added
- **An Android home-screen widget for the Eisenhower matrix:** the four
  quadrants with their counts and tasks, with due-soon tasks in bold amber
  and overdue ones in red. Tick a task off right there; it's finished and
  synced in the background. Tap a task to open it, or a quadrant's title
  to open the Matrix.
- **About in Settings:** the version, a link to the wiki for help, the
  source code, and a [Buy me a coffee](https://buymeacoffee.com/drlholloway)
  link.

### Changed
- **A new icon:** a cream check pressed into an amber wax seal, the
  obligation sealed. It replaces the check in a cord ring.

### Fixed
- **The Matrix on a phone:** quadrant titles show in full instead of
  being cut off, and task rows have room to breathe.

## 0.1.0 — 2026-11-09

The first release: the app on Android, macOS and Linux, and the `geas` CLI,
syncing through a private GitHub repo. Licensed under PolyForm Shield
1.0.0; how to install and use it is in the
[wiki](https://github.com/drlholloway/geas/wiki).

### Added
- **Tasks** as Markdown files with YAML frontmatter, one per task, in your
  own private repo. Files stay hand-editable; unknown keys survive.
- **Sync** through GitHub's REST API with a per-task three-way merge, never
  a textual git merge. Conflicts keep the newer change and set the other
  aside; the app's Conflicts view shows both and lets you swap them.
- **Setup** that does as much as GitHub allows: it creates the private data
  repo, opens GitHub's token form filled in (one year, Contents read and
  write, a name for this device), checks the token you paste, and stores
  it in the Keychain, the Android Keystore or the Secret Service. Geas
  warns two weeks before a token expires.
- **The app:** Inbox, Today, Next 7 days, lists and tags; quick add; a task
  sheet to edit the title, list, tags, due date and time, priority,
  checklist and notes; list and tag management. Syncs on launch, on
  resume, after edits and on demand.
- **Eisenhower matrix:** Do, Schedule, Delegate and Drop, one per priority.
  Drag a task to another quadrant to set its priority, and switch between
  all four on one screen and one at a time. Tasks due within two days (or
  `warn_days` in `geas.yaml`) are bold amber everywhere; overdue ones are
  red.
- **Orders and packages:** vendor, order number, status and packages on a
  task, with the carrier detected from the tracking number and a link to
  its tracking page. An Orders view with a button to add an order,
  packages arriving today in Today, and an offer to finish the task when
  the order is delivered.
- **The CLI:** `geas setup`, `add`, `ls`, `show`, `done`, `edit`, `rm`,
  `lists`, `tags`, `matrix`, `order`, `track`, `orders` and `sync`, each
  syncing on its own unless given `--offline`.

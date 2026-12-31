# Geas

A personal task manager in the spirit of TickTick, synced across devices
through a private GitHub or GitLab repository instead of a hosted service. Your tasks
are plain Markdown files in a repo you own.

**Runs on:** Android, macOS and Linux, plus a `geas` command-line tool.

> In Irish myth, a *geas* (also *geis*) is a binding obligation: something you
> must do, or must never do, with ruin following if you break it.

## What it does

- **Lists, tags, due dates with optional times, priorities, checklists and
  notes.** Inbox, Today and Next 7 days views. Folders group lists, saved
  filters and Health trackers.
- **Health:** log each medication dose and CGM sensor change, and see how
  often: doses or amounts a day, days of wear, and when the next is due.
  On Android, a home-screen widget logs one with a tap.
- **Food log:** what you ate, with calories, carbs, protein and fat, and
  each day's totals against your daily targets.
- **Exercise log:** activities and minutes, and strength exercises with
  sets, reps and weight; each day's totals and new bests.
- **Eisenhower matrix:** Do, Schedule, Delegate and Drop, one per priority.
  Drag a task between quadrants to change its priority. Tasks due soon are
  bold amber; overdue ones are red.
- **Reminders:** a notification when a task is due, or a medication or
  sensor is due again.
- **A home-screen widget on Android** with the four quadrants: tick tasks
  off without opening the app. Android syncs in the background, so the
  widget keeps up with your other devices.
- **Order and package tracking:** vendor, order number and status on a task,
  packages with the carrier worked out from the tracking number and a link
  to its tracking page, and packages arriving today in Today.
- **Sync through GitHub or GitLab** (gitlab.com or your own server) with
  a per-task merge, so edits on two devices
  combine instead of overwriting each other. When both change the same
  thing, Geas keeps the newer change and shows you the other.
- **No server and no account** beyond GitHub or GitLab. Each device has its
  own token; on GitHub it can reach only your tasks repo.
- **Or no account at all:** a device can keep its tasks to itself, with
  nothing to sync, and connect a repo later.

## Install

Download the latest build from the
[Releases page](https://github.com/drlholloway/geas/releases/latest):

| Platform | File |
|---|---|
| Android | `geas-android-<version>.apk` |
| macOS (Apple silicon) | `geas-macos-<version>.zip` |
| Linux (x86-64) | `Geas-<version>-x86_64.AppImage` or `geas-linux-x64-<version>.tar.gz` |
| CLI | `geas-cli-linux-x64-<version>` or `geas-cli-macos-arm64-<version>` |

The first run walks you through creating your private tasks repo and a
token for it, or lets you skip both and use that device only. The [wiki](https://github.com/drlholloway/geas/wiki) explains
installing on each platform, setup, and every feature.

## CLI

```sh
geas setup                        # walks through repo, token, device
geas add "Order 1N914s" -l pedals -t tayda -d "fri 5pm" -p high
geas ls --today
geas find order "#tayda" due:week  # search; --save <name> keeps it
geas matrix                       # Do, Schedule, Delegate, Drop
geas order S13H --vendor Tayda --number TE-1234567
geas track S13H 9400111899223397846185 --eta fri
geas orders                       # by status, with tracking links
geas health add "CGM sensor" --kind sensor --every 10d
geas take metformin               # log a dose now; --at 8am for earlier
geas health                       # last taken, doses a day, sensor wear
geas health add Food --kind food
geas log food Oatmeal --kcal 300 --carbs 54 --protein 10 --fat 5
geas health target food --kcal 2000 --protein 120
geas health add Gym --kind exercise
geas log gym 30min Walk
geas log gym Squat 5@135 3x5@225  # a set is reps@weight or sets x reps
geas done S13H                    # ids are short suffixes from ls
geas edit S13H                    # the Markdown file in $EDITOR
geas --help
```

Every command syncs with the repo first and pushes what it changed;
`--offline` works on the local copy, and the next sync sends it.

## Building from source

Needs Flutter (stable) and [just](https://github.com/casey/just).

```sh
just get          # dependencies for the whole workspace
just test         # core, CLI and app tests
just cli          # builds build/geas
just run-macos    # or run-android, run-linux
```

`TODO.md` holds the design decisions, the file format, the sync design and
the plan; `CHANGELOG.md` the release history.

## Support

Help is in the [wiki](https://github.com/drlholloway/geas/wiki), and bugs
go in [Issues](https://github.com/drlholloway/geas/issues). Geas is free; if
it keeps you on top of things, you can
[buy me a coffee](https://buymeacoffee.com/drlholloway).

## License

Copyright © 2026 Cryptid Effects (Lane Holloway). Geas is free software
under the GNU Affero General Public License, version 3 only
(AGPL-3.0-only): you may use, copy, modify and share it, and if you
distribute a changed version, or run one as a service for others, you
must publish your changes under the same license. See [LICENSE](LICENSE)
and [NOTICE](NOTICE).

Versions up to 0.6.0 were released under the PolyForm Shield License
1.0.0.

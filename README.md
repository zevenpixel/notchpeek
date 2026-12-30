# NotchPeek

A macOS notch app that shows your **Claude usage limits** (5-hour session and weekly), your **next meetings** from Calendar and your **Reminders**, all in the MacBook notch.

🇮🇩 [Baca dalam Bahasa Indonesia](README.id.md)

![Collapsed notch](docs/collapsed.png)
![Expanded: quota and agenda](docs/expanded.png)
![Task finished](docs/toast-done.png)
![Approval needed](docs/toast-approval.png)

> **Disclaimer:** community project, **not affiliated with Anthropic**. "Claude" is a trademark of Anthropic.
> Provided as is, without warranty.

## Features

- **Collapsed:** the mascot and connection status on the left (replaced by the nearest meeting or reminder when one is due within 30 minutes), a small 5-hour usage bar on the right. Green < 60%, yellow < 85%, red above.
- **Expanded (hover the notch):** session and weekly rings with reset times, plus today's agenda as a horizontal timeline whose hour spacing adapts automatically (3–6 hours visible): compact when every title fits, wider when one would be cut off.
  - Meetings are colour-coded blocks (overlaps go to a second row); click one for details and a **Join** button (Zoom, Google Meet, Teams, Webex).
  - Reminders appear as bell markers on a row below. Click one to see it and mark it **Done**.
  - A translucent orange line marks the current time. Use the arrows to move the window by 2 hours.
- **Claude Code notifications:** when a task finishes the notch drops a toast (project, duration, last message) with an **Open terminal** button. When Claude is waiting for a permission, a persistent amber toast appears. On the collapsed notch the left side shows a spinner with the name of the tool Claude is using (Edit, Bash, Read, Search...) while it works, a check mark when done, and a bell when it needs you. Terminal jump supports iTerm2 (exact tab) and JetBrains IDEs such as WebStorm (brings the app forward).
- **Tabs in the expanded notch:** Agenda (events & reminders), plus optional **Workflow**, **Status** and **Prayer Time** tabs, each with its own on/off switch in Settings.
- **Prayer Time:** daily prayer schedule for the city you set in Settings, with a countdown toast when a prayer time arrives.
- **Workflow:** follows GitHub Actions runs for the repos you choose (token kept in the Keychain) and shows a toast when a run finishes or fails. The tab shows the active run plus the last two finished ones, each removable.
- **Status:** shows the monitors on an [Uptime Kuma](https://github.com/louislam/uptime-kuma) status page (address set in Settings) and shows a toast when a service goes down or recovers. For a Kuma bound to a server's `localhost`, enter an SSH destination and NotchPeek keeps the tunnel open while it runs (key-based login only).
- **Series & anime:** follow shows in Settings (data from TVMaze and AniList, no API key) and today's episodes appear on the Agenda timeline, marked *upcoming* or *ready* by air time.
- **Settings window** (gear icon in the expanded notch, or menu bar › Settings…), in six tabs: *General* (language, launch at login, Calendar/Reminders access status), *Alerts* (Claude Code options, per-event sounds, test toasts), *Series*, *Workflow*, *Status* and *Prayer*.
- **Nano**, a small 3D-style robot mascot whose eyes and glow follow the app state (online, loading, cache/high usage, offline). Every notification card shows Nano with its own reaction (done, needs permission, workflow passed or failed, service down or recovered, prayer time); it moves for a few seconds, then holds still. On the collapsed notch Nano stays still to keep idle CPU low.
- **Power icon** (top right when expanded) hides the notch. Bring it back from the menu bar icon or by reopening the app.
- Works on Macs without a notch (uses a virtual 190 pt notch at top centre).

## Language

The interface is available in **English and Indonesian**. It follows your macOS language by default; you can switch it in Settings › General (or the menu bar icon under *Bahasa / Language*).

## Requirements

- macOS 13 or later
- Xcode Command Line Tools (`xcode-select --install`)
- [Claude Code](https://claude.com/claude-code) installed and logged in (the usage numbers come from it)

## Install

Download `NotchPeek-x.y.z.zip` from the [latest release](https://github.com/zevenpixel/notchpeek/releases/latest), unzip it and move `NotchPeek.app` to Applications. The app is not notarised, so on first launch right-click it and choose *Open* (or see Troubleshooting). Then run `./scripts/install.sh` from this repo to connect it to Claude Code (see below).

## Build and run

```bash
git clone <this repo>
cd NotchPeek
chmod +x build-app.sh scripts/*.sh
./build-app.sh
open NotchPeek.app
```

`build-app.sh` builds a release binary, creates the `.app` bundle (menu-bar-only, `LSUIElement`) and signs it ad-hoc with a fixed designated requirement, so macOS keeps your Calendar/Reminders permissions across rebuilds. For quick debugging: `swift run`.

On first launch macOS asks for **Calendar** and **Reminders** access. Choose *Allow* (full access).

## Where the usage numbers come from

Recommended: **Claude Code's status line.** Claude Code passes a `rate_limits` object (5-hour and 7-day windows) to status line scripts. NotchPeek's single script saves it to `~/.claude/notchpeek-usage.json` and the app reads that file. No network calls, no tokens.

One installer sets up everything NotchPeek needs in Claude Code (quota, notifications and the tool chip):

```bash
./scripts/install.sh
```

- It copies one script, `notchpeek.py`, to `~/.claude/` and edits `~/.claude/settings.json` (backup: `settings.json.bak-notchpeek`). Safe to run again. An older install (`notchpeek-hook.py` / `notchpeek-statusline.sh`) is migrated automatically.
- Your existing status line keeps working; the script wraps it. Your other hooks are left alone.
- Restart Claude Code and send a message, then check: `cat ~/.claude/notchpeek-usage.json`.
- Numbers refresh whenever Claude Code receives a response. After 30 minutes without an update the status shows **Cache**.
- The percentages are account-wide (shared with Claude Desktop and claude.ai), but they only update while Claude Code is in use.

Fallbacks, used only if that file does not exist:

1. **Unofficial usage endpoint** (`RemoteUsageService.swift`), using the Claude Code OAuth token from the Keychain (`Claude Code-credentials`, read through `/usr/bin/security`, kept in memory only). This endpoint is undocumented, can change at any time and often answers **HTTP 429**. The app rate-limits itself and backs off.
2. **Local logs** (`LocalUsageService.swift`) in `~/.claude/projects/**/*.jsonl` for token counts, read only when a quota window has no data. Claude Code on this Mac only, not an official percentage.

## Claude Code notifications

Claude Code can run small commands ("hooks") when a prompt starts, a tool finishes, it needs permission, a task ends and a session closes. `./scripts/install.sh` (above) adds them too; restart Claude Code afterwards. Each session writes a tiny status file to `~/.claude/notchpeek-events/`, which the app watches.

- Settings › *Alerts* (or menu bar icon › *Claude Code Notifications*): turn notifications off, only notify for tasks longer than 30 seconds, hide the toast when the terminal is already in front.
- **Open terminal** in iTerm2 asks for Automation permission once, so it can select the right tab.
- The hook only notifies. Approving a permission still happens in the terminal.
- The `PreToolUse` and `PostToolUse` hooks run on every tool call (about 20 ms): the first records which tool is in use, the second clears the "needs permission" state. Remove those entries from `settings.json` if you do not want them; the notch then shows "Bekerja" and the amber toast clears when the task ends.

## Sounds

**Silent mode** (bell button in the expanded notch, Settings › *Alerts*, or the menu bar) turns off all notification cards and sounds. Anything that arrives while it is on is not shown later; the status labels on the collapsed notch stay.

Settings › *Alerts* (or menu bar icon › *Sounds*) has one entry per event, each with an on/off switch and a choice of 14 macOS system sounds (picking one plays a preview):

- *Task Claude selesai*: played with the "done" toast.
- *Claude butuh izin*: played with the amber "needs permission" toast.
- *Meeting sebentar lagi*: played once before a meeting starts. Choose 1, 5, 10, 15 or 30 minutes before (default 5).
- *Pengingat jatuh tempo*: played once when a timed reminder comes due. Reminders more than 5 minutes overdue when the app starts stay silent.

Each item rings only once, and nothing rings during the first 20 seconds after launch.

## Calendar and Reminders

- Calendar reads every calendar in the macOS Calendar app (add Google accounts under System Settings › Internet Accounts). All-day, cancelled and declined events are ignored.
- Reminders reads every list in the Reminders app. Reminders with only a date (no time) appear as dashed markers at the left edge, labelled "all day".
- Tune the thresholds in `CalendarStore.leadTime` and `ReminderStore.leadTime` / `overdueChipWindow`.

## Privacy

Your Claude usage, Claude Code activity, Calendar and Reminders are processed locally. NotchPeek reads `~/.claude` (including the last assistant message of a finished task, shown in the toast and never stored elsewhere), Calendar and Reminders on your Mac and never sends them anywhere.

Network requests only happen for the optional features you turn on:

- **Prayer Time:** `api.aladhan.com` receives the city and date you set in Settings.
- **Series & anime:** `api.tvmaze.com` and `graphql.anilist.co` receive the titles you search for and follow.
- **Status:** only the Uptime Kuma address you enter is contacted, without any credentials. If you set an SSH destination, NotchPeek runs the system `ssh` to it; your keys and `~/.ssh/config` are handled by `ssh` itself, and no password is asked for or stored.
- **Workflow:** `api.github.com` receives your repo names and your GitHub token (kept in the Keychain).
- **Usage fallback:** Anthropic's usage endpoint is called only when the status line file is missing.

## Troubleshooting

| Problem | What to do |
|---|---|
| Header says "izin Kalender/Pengingat belum ada" | Grant access in System Settings › Privacy & Security, or click the orange text to ask again. |
| No permission dialog appears | `tccutil reset All id.web.nanio.notchpeek`, then relaunch. |
| Status stays on **Cache** | Send a message in Claude Code, then `cat ~/.claude/notchpeek-usage.json` and compare `updated` with `date +%s`. |
| HTTP 429 from the fallback endpoint | Use the status line method above; avoid reopening the app repeatedly. |
| No toast when a task finishes | `ls ~/.claude/notchpeek-events/` should list a file after you send a prompt. If empty, rerun `./scripts/install.sh` and restart Claude Code. Tasks under 30 s are skipped by default (Settings › Alerts). |
| Notch hidden | Click the menu bar gauge icon › *Turn notch on*, or `open NotchPeek.app`. |
| Gatekeeper blocks the downloaded app | Right-click `NotchPeek.app` › *Open*, or `xattr -dr com.apple.quarantine NotchPeek.app`. The app is ad-hoc signed, not notarised. You can also build from source. |

## Project layout

```
Sources/NotchPeek/
  AppDelegate.swift, main.swift        app lifecycle, menu bar item
  NotchWindowController.swift          borderless panel + notch geometry
  NotchView.swift                      collapsed/expanded UI, agenda timeline
  NotchTabs.swift                      the tabs of the expanded notch (events, workflow, status, prayer)
  NotchNotices.swift                   generic toast content (prayer time, workflow finished/failed)
  Models.swift                         quota data models
  Mascot.swift                         the "Nano" robot
  AlertStage.swift                     notification card backdrop, mascot reactions and motion
  L10n.swift                           English / Indonesian UI strings
  SettingsStore.swift                  persisted settings (tab switches, repos, followed shows)
  SettingsView.swift                   Settings window, six tabs
  PrayerService.swift, PrayerTimeView.swift   prayer times (Aladhan) and the Prayer Time tab
  SeriesService.swift                  series and anime episodes (TVMaze, AniList)
  WorkflowService.swift, WorkflowView.swift   GitHub Actions runs and the Workflow tab
  KumaService.swift, StatusView.swift  Uptime Kuma status page and the Status tab
  SSHTunnel.swift                      optional ssh port forward to Uptime Kuma
  StatuslineUsageService.swift         reads ~/.claude/notchpeek-usage.json
  RemoteUsageService.swift             unofficial endpoint (fallback)
  LocalUsageService.swift              local JSONL logs
  UsageStore.swift                     refresh logic, rate limiting, cache
  CalendarService.swift                EventKit events
  ReminderService.swift                EventKit reminders
  ClaudeActivityService.swift          watches ~/.claude/notchpeek-events, toast logic
  ClaudeActivityViews.swift            toast and collapsed status chip
  AlertSoundService.swift              sound settings, meeting/reminder sound scheduler
scripts/
  notchpeek.py                        the one script: hooks (toast, tool chip) + status line (quota)
  install.sh                           installs it into Claude Code (~/.claude/settings.json)
```

## License

[MIT](LICENSE)
# notchpeek
# notchpeek

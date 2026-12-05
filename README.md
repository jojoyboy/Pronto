# Pronto

Fast, natural-language macOS menu bar calendar and reminders app inspired by [Practical](https://david-alves.com/practical/).

Pronto sits directly on top of Apple Calendar and Reminders via `EventKit` — nothing to import, no account, and your calendar never leaves your Mac.

## Installation

### Homebrew (Recommended)

```bash
brew install --cask jojoyboy/pronto/pronto
```

To upgrade later via Homebrew:

```bash
brew upgrade --cask pronto
```

### Direct Download & Auto-Update

Download **Pronto-macOS.zip** or **Pronto-Installer.pkg** from [GitHub Releases](https://github.com/jojoyboy/Pronto/releases/latest).

Pronto also checks GitHub Releases automatically (toggleable in **Settings → General**) or manually via **Check for Updates…** in Settings or the menu bar right-click menu, verifies SHA-256 & code signature integrity, and updates & relaunches in place.

## Features

- **Menu bar countdown & progress ring**: Shows your next or ongoing event right in the menu bar (`Design review in 14m`).
- **Natural-language Quick Add**:
  - `Lunch with Gaile Friday 1pm for 90 min`
  - `Dentist 18th at 3pm alert 1 hour before`
  - `Standup every weekday at 9:30 /work`
  - `todo pay rent every month on the 1st`
  - `remind me to call Mom tomorrow at 6pm`
  - `Coffee @gaile tomorrow 10am #blue bottle`
- **"Type what's different" editing**: Open any event or reminder and type `"push it to Friday"`, `"at 4"`, `"until 11am"`, `"move to Home"`, or `"Team standup at 9:30"`. A diff preview shows what will change before you press Return.
- **Screenshot-to-Event (Vision OCR)**: Drag & drop an image onto Pronto's popover or menu bar icon, or press `⌘V` to paste a screenshot. Text and QR links are extracted completely on-device.
- **Join calls & answer invites**: `Join Zoom / Meet / Teams` pills and `⌘J` (`⌥⌘J` globally) join your active or next meeting. Inline `✓ ? ✕` buttons let you respond to invitations.
- **Reminders that don't slip**: Overdue reminders stay pinned to today in red until completed or snoozed (`In 1 hour`, `This evening`, `Tomorrow`, `Next week`).
- **Drag-and-drop & Undo**: Drag any item onto another day cell (or over `‹` / `›` to switch months) while preserving its time. `⌘Z` or the footer toast undoes adds, edits, completions, moves, and deletes.
- **Calendar Groups (`⌘1`–`⌘9`) & Time Zones**: Group calendars/lists (Work, Home, Family) and switch city time zones right next to the day's list.
- **Special Days & Birthdays**: Built-in read-only solstices, equinoxes, DST transitions, and contact birthdays with quick Message/Email wishes.

## Keyboard Shortcuts

- `⌥⌘N` — Open / close Pronto from anywhere
- `⌥⌘J` — Join active or next meeting globally
- `⇥` — Toggle between Quick Add and Notes (`⇧↩` for newline)
- `⌘F` — Search events, reminders, months (`December`), or years
- `⌘T` — Jump to Today
- `← → ↑ ↓` — Navigate days / weeks (when Quick Add is empty)
- `⌘I` — Toggle invite state for linked contacts
- `⌘Z` — Undo last action
- `⌘1`–`⌘9` — Switch calendar groups
- `⌘+` / `⌘−` — Increase / decrease text size
- `⌘0` / `⌘R` — Open Apple Calendar / Reminders
- `⌘,` — Open Settings

## Build from Source

Requires macOS 14 Sonoma or later and Swift / Apple Command Line Tools.

```bash
# Run core natural-language parser & detector tests
make test

# Build Pronto.app bundle
make app

# Build Pronto-macOS.zip and Pronto-Installer.pkg
make dist

# Install to /Applications and launch
make install && make run
```

# axwatch.swift

Tiny Swift CLI tool that logs as many Accessibility (AX) notifications as the frontmost macOS app is willing to emit.

It also polls the app's current AX window list once per second and prints diffs, which helps when `kAXWindowCreatedNotification` is missing or inconsistent for a given app.

## What it does

- Watches the frontmost app
- Reattaches automatically when the active app changes
- Tries to register a broad set of AX notifications
- Logs notification name plus useful element attributes:
  - role
  - subrole
  - title
  - description
  - identifier
  - value
  - position
  - size
- Polls `AXWindows` and prints added/removed windows as a fallback

## Build

```bash
./build_axwatch_app.sh
```

## Run

Launch the app bundle as an app:

```bash
open build/axwatch.app
```

You need to grant Accessibility to `axwatch.app`. (If there's an old `axwatch.app` already listed, remove it form the list first.)

The app writes logs to:

```bash
~/Library/Logs/axwatch.log
```

Watch the log live with:

```bash
tail -f ~/Library/Logs/axwatch.log
```

Stop the app with:

```bash
pkill axwatch
```

## Notes

- AX notifications are app-dependent. Some apps emit many; some emit very few.
- `kAXWindowCreatedNotification` is not reliable across all frameworks/apps.
- The polling fallback is there to catch practical "window opened/closed" changes even when AX notifications are sparse.
- This tool observes the **frontmost** app only, not every running app.
- Terminal-style apps are ignored by default to avoid recursive logging when watching the log with `tail -f`.

# VikuTask

English | [Русский](README.ru.md)

A lightweight native macOS desktop and menu bar client for self-hosted [Vikunja](https://vikunja.io/) servers, built with **Swift 6**, **SwiftUI**, and **AppKit** with zero external dependencies.

> **Note:** This app started as a personal hobby project. I am sharing it in case others find it useful, but I won't be implementing every feature request — only the ones I need myself. Bug reports are welcome, and you are free to fork the repository for your own needs.

![VikuTask](docs/screenshot.png)

## Features

- **Native macOS 3-column interface (`NavigationSplitView`)**
  - **Sidebar:** Smart Lists (*Today*, *Overdue*, *Upcoming*, *All Tasks*, *Favorites*), Favorite Projects, nested project tree (create, edit, archive, delete), Saved Filters, and a bottom bar with sync status plus quick *New Project* and *Refresh* buttons.
  - **Task List:** Dynamic category title and task count in the toolbar, inline quick-add (`Return`), search (`Cmd+F`), sorting (*Smart*, *Due Date*, *Priority*, *Title*, *Updated*), show/hide completed toggle, and context menu actions including moving tasks between projects.
  - **Task Inspector:** Pinned editable title bar aligned with the toolbar, completion/favorite/delete controls, project picker, debounced due date picker with quick presets (*Today*, *Tomorrow*, *Clear*), priorities (`0–5`), colored labels (attach, detach, create), reminders, subtasks & task relations, and Markdown description editor with preview.
- **Persistent Menu Bar App**
  - Stays running in the menu bar when the main window is closed, with an optional overdue + today counter.
  - Quick-add form and interactive *Overdue* & *Today* checklist inside the popover.
  - Customizable global shortcut (default: `⌥⌘N`) via Carbon `RegisterEventHotKey` — no Accessibility permission required.
- **Local Notifications**
  - Schedules macOS notifications via `UNUserNotificationCenter` for explicit task reminders and timed due dates within a 7-day window (automatically deduplicated when both match within 60 seconds).
  - Includes a **Test Notification** button in *Settings → General*.
- **Customization & Integration**
  - Independent font size settings (`11–18 pt`) for *Task List*, *Projects List*, and *Smart Lists* (*Settings → Appearance*).
  - Runtime **English / Russian** language switcher (`System`, `English`, `Русский`).
  - Optional *Launch at Login* toggle (`SMAppService.mainApp`) and configurable background sync interval (`30–300 s`).
- **Secure & Fast**
  - API token authentication (`Authorization: Bearer ...`) stored in **macOS Keychain**.
  - Online-first with atomic local JSON cache (`~/Library/Application Support/VikuTask/cache.json`) for instant startup and optimistic UI updates with rollback on API errors.
  - Compatible with Vikunja `v2.x` (`GET /api/v1/tasks`, `PATCH /api/v2/tasks/{id}`, `PATCH /api/v2/projects/{id}`, `DELETE /api/v2/.../relations/...`) with fallbacks for older `v1` endpoints.

### Out of Scope / Not Included

- No Kanban, Table, or Gantt views.
- No repeating task editor, comments, or file attachments.
- No offline write queue (editing requires connectivity to your Vikunja server).

## Requirements

- **macOS 14.0+** (tested on Apple Silicon macOS with Swift 6.4.2 Command Line Tools)
- **Vikunja** server accessible over `http://` or `https://` with an API token
- No full `Xcode.app` is required to build via Swift Package Manager

> **Build note for Command Line Tools without Xcode:** `scripts/build-app.sh` and `scripts/test.sh` automatically select `MacOSX26.5.sdk` (when present and `Xcode.app` is not installed) so SwiftUI compiles without Xcode-only `SwiftUIMacros`, and pass `libTestingMacros.dylib` for Swift Testing.

## Build, Test & Install

Clone the repository and run the helper scripts:

```bash
# Run unit tests (Swift Testing)
./scripts/test.sh

# Build release bundle and install to /Applications/VikuTask.app
./scripts/build-app.sh

# Build only to ./dist/VikuTask.app without installing to /Applications
./scripts/build-app.sh ""
```

### First Launch Setup

1. In the Vikunja web UI, open **Settings → API Tokens** and create a token with access to projects, tasks, labels, filters, relations, and user info.
2. Open `/Applications/VikuTask.app`.
3. Enter your server URL (e.g. `https://vikunja.example.com/`) and paste the API token, then click **Connect**.

> **Ad-hoc signing note:** Local builds are signed ad-hoc (`codesign --sign -`). After rebuilding and replacing `/Applications/VikuTask.app`, macOS Keychain may ask once for your password ("Always Allow") to grant the updated binary access to its token item. If you fork the project for your own distribution, you can customize `BUNDLE_ID` in `scripts/build-app.sh` and `service` in `Sources/VikunjaCore/Storage/KeychainStore.swift`.

## Project Structure

- `Sources/VikunjaCore` — domain models, Go zero-date handling, `PatchField` encoding, REST API client (`v1`/`v2`), Keychain storage, JSON cache, filtering/tree engine, and notification scheduler.
- `Sources/VikuTask` — SwiftUI views, AppKit `NSStatusItem`/`NSPopover` controller, Carbon global hotkey manager, `@Observable` `AppStore`, and runtime `EN`/`RU` localization.
- `Tests/VikunjaCoreTests` — unit tests using Swift Testing with mocked transport and notification center.
- `scripts/build-app.sh` — release build, `ImageIO` `.icns` icon generation, `.app` assembly, ad-hoc signing, and install.
- `scripts/test.sh` — Swift Testing runner configured for Command Line Tools.

## License

[MIT](LICENSE)

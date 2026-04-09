# macOS Apps — Agent Notes

## Repository Structure
- This repository contains multiple small macOS apps.
- Each app lives in its own subdirectory and should be treated as an independent project.
- Current apps:
  - `Stack/`
  - `Focus/`
- Root-level files such as `README.md`, `LICENSE`, and this `AGENTS.md` describe the umbrella repo.

## Development Methodology
- Terminal-first workflow only.
- Build from the repo root via the top-level `Makefile`.
- Use:
  - `make APP=<app> install` to build/install one app
  - `make APP=<app> build` to build one app without reinstalling
  - `make install` to install all apps
  - `make build` to build all apps without reinstalling
- The top-level `Makefile` contains the shared build/install logic for all apps; do not invoke `swift build` directly unless explicitly debugging the build system itself.
- After making changes, run `make` so the target app is:
  - rebuilt
  - re-bundled as a `.app`
  - installed into `~/Applications`
  - relaunched if it was already running
- Use `make build` only when the user explicitly wants a build without reinstalling.
- These apps target modern macOS and are built as lightweight accessory/menu bar apps.
- Keep implementations pragmatic and small. Prefer simple persistence and direct state management over heavy framework-driven architectures unless there is a clear payoff.
- Default to the shared technology choices in this file unless there is a strong reason to diverge.
- Keep this `AGENTS.md` up to date whenever behavior, build/run instructions, persistence, packaging, architecture, or tooling changes in any app subdirectory.

## Shared Technologies
- Language: Swift
- UI: SwiftUI for app UI, with AppKit integration where needed for menu bar / popover / app lifecycle behavior
- Packaging: Swift Package Manager for source layout, plus app bundling via the repo root `Makefile`
- Distribution target: native macOS accessory/menu bar apps
- Global shortcuts: Carbon hotkey APIs when app-wide shortcuts are needed
- Persistence default: JSON files in Application Support unless there is a clear need for something more complex
- Localization default: `en.lproj/Localizable.strings`
- Resource bundling: `src/Bundle/` with app icon and `Info.plist`

## Working In This Repo
- Work from the repo root by default, and use `APP=<app>` when building/installing a single app.
- Work inside the app subdirectory when making app-specific code changes.
- Treat `Stack/` and `Focus/` as separate apps with separate build and runtime behavior.
- If packaging/release automation is added later, keep that logic explicit and scriptable from CI.

## Stack
### What it does
- Native macOS menu bar app for managing one current task plus an ordered up-next queue.
- Tracks elapsed time for the active task.
- Keeps completed tasks as per-day history inside a single JSON store.
- Includes keyboard-driven task management and an in-app shortcut help screen.

### Technologies
- Follows the shared technology choices documented in `Shared Technologies` above.
- Current Stack-specific use of those shared technologies:
  - AppKit-backed status item and popover hosting
  - JSON persistence in Application Support
  - Carbon global hotkey support
  - Localized strings via `en.lproj/Localizable.strings`

### Runtime behavior
- Accessory app (`LSUIElement`) with no Dock icon.
- Menu bar status item shows the current task title and running/paused state.
- Global hotkey toggles the popover.
- Help view replaces the main popover content when invoked.
- Persistence is stored at:
  - `~/Library/Application Support/com.erazemk.Stack/tasks.json`
- If the stored JSON format is no longer recognized, the app moves it to:
  - `tasks.bak.json`
  and starts from a fresh empty store.

### Source layout
- SwiftPM root: `Stack/src/`
- Main sources: `Stack/src/Sources/Stack/`
- Bundle resources: `Stack/src/Bundle/`
- Build/install entrypoint: repo root `Makefile`

### How to run / build
From repo root:
- `make APP=Stack` — build, bundle, install to `~/Applications/Stack.app`, relaunch if needed
- `make APP=Stack build` — build/bundle only

## Focus
### What it does
- Native macOS menu bar app for tracking a single focus session timer.
- User can start and stop the timer from the menu bar.
- Timer can also be toggled via a global hotkey.
- Automatically stops when the screen locks.

### Technologies
- Follows the shared technology choices documented in `Shared Technologies` above.
- Current Focus-specific use of those shared technologies:
  - SwiftUI `MenuBarExtra` for the menu bar UI
  - AppKit app lifecycle integration
  - Carbon hotkey APIs for global toggle
  - No persistence layer at the moment; if persistence is added, default to JSON in Application Support

### Runtime behavior
- Accessory app (`LSUIElement`) with no Dock icon.
- Menu bar title is the current elapsed focus duration.
- Commands currently available in the menu:
  - Start
  - Stop
  - Quit
- Global hotkey:
  - `Ctrl + Option + F`

### Source layout
- SwiftPM root: `Focus/src/`
- Main source: `Focus/src/Sources/Focus/FocusApp.swift`
- Bundle resources: `Focus/src/Bundle/`
- Build/install entrypoint: repo root `Makefile`

### How to run / build
From repo root:
- `make APP=Focus` — build, bundle, install to `~/Applications/Focus.app`, relaunch if needed
- `make APP=Focus build` — build/bundle only

## Notes For Future Packaging
- If these apps are distributed via Homebrew, prefer a separate tap repo for packaging metadata and keep source repos focused on source/build logic.
- This repo now contains two GitHub Actions workflows:
  - `.github/workflows/release.yml`
    - triggers on pushes to `main` when files under `Stack/**` and/or `Focus/**` change
    - ignores pushes that only touch other top-level paths
    - builds only the changed app(s)
    - creates one GitHub Release per changed app per commit, named like `<App> <commit sha>` and tagged like `<app-lowercase>-<commit sha>`
    - uploads the packaged app artifact to that release as `<App>.app`
  - `.github/workflows/homebrew.yml`
    - triggers on published releases created by the release workflow
    - updates matching cask files in `github.com/erazemk/homebrew-tap` so they point to the latest release artifact for each app
- The workflow requires a repo secret named `HOMEBREW_TAP_PAT` with push access to `erazemk/homebrew-tap`.
- Keep the workflow and these packaging notes up to date whenever release automation or app packaging behavior changes.

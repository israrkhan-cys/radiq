# Changelog

All notable changes to radiq will be documented in this file.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

-  UI redesign in progress for the next version bump.

## [0.2.0] — Live App Detection — 2026-12-16

### Added
- Live app detection: `radiqd` now picks up newly installed `.desktop` entries while running, instead of only scanning at daemon startup or on `pinnedAppsChanged` — no more restarting the daemon to see a freshly installed app.

## [0.1.1] — 2026-08-22

### Fixed
- Launch failures after switching Hyprland config from `hyprland.conf` to `hyprland.lua` — `launchExec()` now branches on config format and uses `hl.dsp.exec_cmd()` for the Lua case instead of assuming classic dispatcher+args syntax.
- Various other smaller bug fixes since v0.1.0.

## [0.1.0] — 2026-07-30

Initial public release.

### Added
- Pie-slice wedge wheel UI, inspired by weapon-select wheels in games like *Call of Duty* and *PUBG*.
- Centered, fuzzy-matched application search.
- JSON configuration (`~/.config/radiq/config.json`) for pinned apps, ring radii, icon size, colors, font, and animation speed.
- Freedesktop `.desktop` entry discovery with icon resolution and graceful fallback.
- Daemon-client architecture (`radiqd` + `radiqctl`) communicating over a Unix socket.
- Application launching via `hyprctl dispatch exec --` so Hyprland window rules are respected.
- Published to the AUR (`yay -S radiq` / `paru -S radiq`).

[Unreleased]: https://github.com/israrkhan-cys/radiq/compare/v0.2.0...HEAD
[0.2.0]: https://github.com/israrkhan-cys/radiq/compare/v0.1.1...v0.2.0
[0.1.1]: https://github.com/israrkhan-cys/radiq/compare/v0.1.0...v0.1.1
[0.1.0]: https://github.com/israrkhan-cys/radiq/releases/tag/v0.1.0

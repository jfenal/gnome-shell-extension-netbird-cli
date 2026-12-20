# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project uses date-based releases rather than semantic versioning.

## [0.2.10] - 2026-12-20

### Added

- Extend the SSO session before the screen locks: when the session goes
  idle and would expire within `extend-before-lock-hours`, renew it while
  a browser-based renewal can still complete (0 disables).
- Scheduled session renewal: up to three clock slots, each with its own
  hour, run `netbird login --extend` at most once a day when the
  remaining lease is at or below `extend-min-lease-hours` (default 24)
  and the screen is unlocked, as a backstop to the idle and on-unlock
  renewals.

## [0.2.9] - 2026-12-13

### Changed

- Rewritten extension description, leading with what the Quick Settings
  menu does and with a shorter clipboard declaration.

## [0.2.8] - 2026-12-13

### Removed

- Click-to-copy in the Quick Settings menu; copy addresses from the NetBird
  window instead.

## [0.2.7] - 2026-12-13

### Added

- `make shexli` and a pre-commit hook run shexli, the extensions.gnome.org
  static analyzer.

### Fixed

- Disabling the extension no longer leaves the toggle's menu in Quick Settings.

## [0.2.6] - 2026-11-30

### Added

- Extend or reconnect the session automatically on screen unlock.

### Changed

- Compact Quick Settings menu: session info collapsed into one row.
- Smaller Extend now / Auto-extend / Open NetBird / Settings buttons.

## [0.2.5] - 2026-11-22

### Added

- About group in Extension settings: version and source code link.
- Poll interval slider, logarithmic from 1 s to 15 min.

### Fixed

- Expiry warning and auto-extend no longer missed with long poll intervals.

## [0.2.4] - 2026-11-22

### Changed

- Build the extension zip with `make dist` (was `make pack`).

## [0.2.3] - 2026-11-22

### Changed

- Open NetBird launches the NetBird desktop app when installed.

## [0.2.2] - 2026-11-21

### Changed

- Compact Quick Settings menu: click IP, IPv6 or name to copy.
- Extend now button and Auto checkbox for auto-extend on one row.
- Open NetBird and Extension Settings buttons on one row; drop Refresh.

## [0.2.1] - 2026-11-19

### Added

- Extension Settings entry in the Quick Settings menu.

## [0.2.0] - 2026-11-19

### Added

- NetBird window: Home, Peers, Networks, Profiles, Settings pages.
- Exit node and network resource selection.
- Profile management (add, rename, sign out, remove).
- NetBird daemon settings via `netbird debug config` / `netbird up`.
- Debug bundle creation.
- GNOME VPN guard while connected.
- Optional automatic SSO session renewal.
- Copy IP, IPv6, NetBird state icons, session-expired notice.
- GNOME Shell 51 (Fedora 45) support.

### Changed

- Relicensed GPL-3.0-or-later.

## [0.1.0] - 2026-11-18

### Added

- Initial package.

[0.2.10]: https://github.com/jfenal/gnome-shell-extension-netbird-cli/compare/v0.2.9...v0.2.10
[0.2.9]: https://github.com/jfenal/gnome-shell-extension-netbird-cli/compare/v0.2.8...v0.2.9
[0.2.8]: https://github.com/jfenal/gnome-shell-extension-netbird-cli/compare/v0.2.7...v0.2.8
[0.2.7]: https://github.com/jfenal/gnome-shell-extension-netbird-cli/compare/v0.2.6...v0.2.7
[0.2.6]: https://github.com/jfenal/gnome-shell-extension-netbird-cli/compare/v0.2.5...v0.2.6
[0.2.5]: https://github.com/jfenal/gnome-shell-extension-netbird-cli/compare/v0.2.4...v0.2.5
[0.2.4]: https://github.com/jfenal/gnome-shell-extension-netbird-cli/compare/v0.2.3...v0.2.4
[0.2.3]: https://github.com/jfenal/gnome-shell-extension-netbird-cli/compare/v0.2.2...v0.2.3
[0.2.2]: https://github.com/jfenal/gnome-shell-extension-netbird-cli/compare/v0.2.1...v0.2.2
[0.2.1]: https://github.com/jfenal/gnome-shell-extension-netbird-cli/compare/v0.2.0...v0.2.1
[0.2.0]: https://github.com/jfenal/gnome-shell-extension-netbird-cli/compare/v0.1.0...v0.2.0
[0.1.0]: https://github.com/jfenal/gnome-shell-extension-netbird-cli/releases/tag/v0.1.0

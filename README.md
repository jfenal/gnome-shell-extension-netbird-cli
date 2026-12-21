# NetBird CLI GNOME Shell extension

Quick Settings toggle to connect/disconnect [NetBird](https://netbird.io),
driven by the `netbird` CLI.

![Quick Settings](screenshots/quick-settings.png)

## Features

Quick Settings:

- **Toggle** runs `netbird up` / `netbird down`; subtitle shows connected
  peers. Click again while "Connecting…" to abort.
- **Menu**: IP, IPv6 and FQDN, peers, session expiry,
  profile switcher, *Extend now* with an *Auto* checkbox for auto-extend,
  and *Open NetBird* / *Extension Settings* buttons
- **Session expiry**: warning N minutes before the SSO session expires, with
  an *Extend session* action (`netbird login --extend`); a notice with a
  *Sign In* action when the session has expired
- **Auto-extend** (optional): renews the session at the warning lead time.
  It opens your browser; no input is needed if you are still signed in to
  your identity provider.
- **Extend before lock** (optional): when the session goes idle — the lock
  screen follows seconds later — renews it if it would expire within a
  configurable window, so the new expiry covers the lock.
- **Scheduled renewal** (optional): up to three wall-clock hour slots, each
  with its own toggle. When the clock reaches an enabled hour and the
  remaining lease is at or under a shared minimum-lease threshold (default
  24 h), the session is renewed — at most once per day per slot. A backstop
  that complements the idle trigger: a 36 h lease needs one slot, shorter
  leases two or three.
- **On unlock** (optional): extends the session when you unlock your screen
  (unless it was already renewed within a configurable cooldown), and can
  reconnect automatically if the session fully expired while locked —
  avoids wasting a renewal attempt on a browser nobody can see.
- **GNOME VPN guard** (optional, on by default): while NetBird is connected,
  GNOME's VPN button is disabled and NetBird's `wt0` is hidden from it;
  other VPNs are disconnected before connecting
- **Panel icon** while connected (optional), NetBird state icons

*Open NetBird* launches NetBird's desktop app (`netbird.desktop`) when
installed, otherwise the extension's NetBird window (also the extension's
preferences):

- **Home**: connect switch, state, FQDN / IPv4 / IPv6 (click to copy),
  exit-node selector
- **Peers**: search by name or IP, filter by state, latency, traffic and
  last handshake, copy a peer's IP
- **Networks**: select / deselect network resources
- **Profiles**: switch, add, rename, sign out, remove
- **Settings**: NetBird daemon settings (DNS, routes, WireGuard, SSH,
  quantum resistance…); fields managed by your organization are read-only;
  *Create Debug Bundle* (optionally anonymized and uploaded)
- **Extension**: poll interval, panel icon, expiry warning, auto-extend,
  extend before lock, scheduled renewal, extend/reconnect on unlock,
  VPN guard, CLI path

| Home | Peers |
|---|---|
| ![Home](screenshots/window-home.png) | ![Peers](screenshots/window-peers.png) |

## How it differs from the official extension

The official [NetBird for GNOME](https://github.com/netbirdio/gnome-extension)
extension talks to the daemon's HTTP/JSON socket, which is disabled by
default (`netbird service reconfigure --enable-json-socket`). This one only
runs the `netbird` CLI, so it works with a stock daemon, as your user,
without reconfiguring the service. Trade-offs:

- Status is polled (every 2 s while the menu or window is open, otherwise
  every *poll interval*), not streamed.
- The CLI writes settings only through `netbird up`, so saving a setting
  connects NetBird; if it was disconnected it is disconnected again.
- No *Check for update* (no CLI equivalent).
- Some settings (e.g. the SSH server) are refused by the daemon for
  non-root users, as with the official extension.

## Requirements

- GNOME Shell 46–51 (Fedora 40–45)
- `netbird` CLI, daemon running, and `/var/run/netbird.sock` accessible by
  your user

## Installation

Fedora/RHEL, via COPR:

```sh
sudo dnf copr enable jfenal/gnome-shell-extension-netbird-cli
sudo dnf install gnome-shell-extension-netbird-cli
```

## Development

```sh
make install     # compile schemas, symlink into ~/.local/share/gnome-shell/extensions
make test        # unit tests (gjs)
make lint        # ESLint, GNOME/GJS style (installs eslint with npm on first run)
make shexli      # static analysis extensions.gnome.org runs on uploads (pip install shexli)
make nested      # try it in a nested shell window (Wayland, in-memory settings;
                 # uses the host NetworkManager: the VPN guard acts on real VPNs)
make enable      # enable in your session (log out/in first on Wayland)
make prefs       # open preferences
make logs        # follow gnome-shell logs
make dist        # build dist/*.zip for extensions.gnome.org
make rpm         # build dist/*.rpm (noarch + src) from the current tree
make screenshot  # regenerate screenshots/quick-settings.png (headless, demo data)
make smoke       # nested headless Wayland shell, mock CLI, fails on JS errors
make smoke-container FEDORA=45  # same smoke test on Fedora 45 / GNOME 51 in podman
```

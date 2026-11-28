# Re-authenticate on screen unlock

## Intent

The extension already renews the NetBird SSO session proactively
(`auto-extend`) and watches for session expiry. Both mechanisms only act on
the regular poll loop, which keeps running while the screen is locked. Two
problems follow from that:

1. `netbird login --extend` opens a browser for the SSO flow. On a locked
   screen nobody can complete it, so the attempt just burns the 5-minute
   `AUTO_EXTEND_TIMEOUT_SECONDS` timeout for nothing.
2. If the session fully expires (`SessionExpired`/`NeedsLogin`) while locked,
   today's only recourse is a notification with a manual "Sign In" action.
   It sits unseen until the user notices it after unlocking.

This change adds unlock-triggered re-authentication: when the screen is
unlocked, extend an already-connected session if it hasn't been renewed
recently, and reconnect automatically if the session fully expired while
locked.

## Goals

- On unlock, if connected, renew the session unless it was already renewed
  within a configurable cooldown.
- On unlock, if the session fully expired while locked, reconnect
  automatically (equivalent to today's manual "Sign In" action).
- Stop wasting extend attempts while the screen is locked (an attempt that
  can't be completed is worse than no attempt: it delays the real one behind
  a 5-minute timeout).

## Non-goals

- Changing the existing poll-driven `auto-extend` behavior while the screen
  is *unlocked* — that logic (`shell/autoExtend.js`, `_checkExpiry`) is
  unchanged.
- Detecting lock state outside GNOME Shell (e.g. a generic login1/D-Bus
  watcher usable by non-GNOME clients). This extension only ever runs inside
  GNOME Shell.
- Persisting the "last extended at" timestamp across extension reload/logout.
  An extension reload is rare enough, and close enough to "it's been a
  while," that resetting the cooldown on reload is acceptable.

## Anti-goals

- Don't pop a browser window for a full `netbird up` login immediately on
  every unlock regardless of need — only when the session is actually in
  `SessionExpired`/`NeedsLogin` state.
- Don't make unlock-triggered extend silently reuse the general
  `auto-extend` setting — a user may want one without the other (e.g. no
  proactive extend while active, but always top up on unlock).

## Constraints

- `netbird login --extend` and `netbird up` both open a browser for SSO;
  neither can complete while the screen is locked. Any unlock-triggered
  action must only run after the shield is confirmed inactive.
- The extension has no persistent storage of its own beyond GSettings; an
  in-memory `_lastExtendAt` is sufficient per Non-goals above.
- Must follow `AGENTS.md`: `make test` and `make lint` before commit; a new
  runtime file needs an entry in the Makefile `dist`/`test` targets and the
  spec's `%install`/`%check` (it lives in `shell/`, an existing
  `--extra-source` directory, but it is a new test file).

## Approaches considered

1. **Hook `Main.screenShield`'s unlock signal directly in `extension.js`.**
   Matches how the file already listens to shell signals (`connectObject`),
   needs no new dependency, and is how GNOME Shell extensions normally
   detect lock/unlock from inside the shell process.
2. **Watch `org.freedesktop.login1.Session`'s `LockedHint` over D-Bus.**
   More portable (works outside GNOME Shell), but this extension is
   GNOME-Shell-only already (it drives `QuickSettings`, `Main.screenShield`
   is already there to ask) — the extra D-Bus proxy/property-parsing
   machinery buys nothing here.
3. **Watch `org.gnome.ScreenSaver`'s `ActiveChanged` on the session bus.**
   The IPC-compatibility interface GNOME Shell exposes for external
   screensaver-aware apps. Same downside as (2): an indirect path to
   information the shell already has natively, for a client that lives
   inside the shell.

**Chosen: (1).** `Main.screenShield` is already reachable through the
existing `Main` import; no new API surface, no new IPC.

## Decided

- `NetbirdToggle` (not `NetbirdExtension`) owns the new state and the
  `Main.screenShield` connection: it already owns `_cli`, `_settings`,
  `_runAction`, `_status`/`_data`, and all three "successful extend" call
  sites (periodic auto-extend, the manual "Extend session" notification
  action, and the new unlock-triggered extend), so this needs no new
  delegation plumbing between the two classes — just another
  `connectObject` alongside the existing ones in its `_init`/enable path.
- `NetbirdToggle` tracks `_locked` (boolean, from the same screenShield
  hook). `_checkExpiry()` skips calling `_autoExtend()` while `_locked` is
  true — this is what satisfies Goal 3: the periodic poll loop keeps
  running and updates status/warnings as today, it just never opens a
  browser it can't be completed on. The one-attempt-per-deadline dedup
  (`_autoExtendDeadline`) is untouched, so the skipped attempt still runs
  (via the unlock-triggered path, or the next poll) once unlocked.
- Unlock-triggered extend calls `_autoExtend(expiresAt)` directly — the
  same method the poll path uses — rather than a bare
  `_runAction('extend')`. This reuses its existing 5-minute cancellation
  timeout and success/failure notifications instead of introducing a
  second, timeout-less way to get `_pendingAction` stuck. The cooldown
  check (`extendOnUnlockDue`) decides *whether* to call it; once called, it
  behaves exactly like today's automatic extend.
- On the `active-changed`→unlocked transition, call `await this.refresh()`
  before evaluating `extendOnUnlockDue`/`reconnectOnUnlockDue`. The poll
  interval can be up to 15 minutes, so status could be stale enough after a
  long lock to pick the wrong action (extend vs. reconnect); one extra CLI
  call on unlock is cheap.
- **Three new GSettings keys**, alongside the existing `auto-extend`:
  - `extend-on-unlock` (boolean, default `false`) — try to renew the
    session on unlock.
  - `extend-on-unlock-cooldown-hours` (uint, default: builder's call, a
    "few hours" per the request — suggest 4) — skip the unlock-triggered
    extend if the last successful extend (of any kind: periodic, manual, or
    unlock-triggered) was more recent than this.
  - `reconnect-on-unlock` (boolean, default `false`) — if the session is
    `SessionExpired`/`NeedsLogin` on unlock, run `netbird up` automatically
    instead of waiting for the user to act on the notification.
- These are independent of `auto-extend` and of each other. `auto-extend`
  keeps controlling only the proactive, poll-driven renewal while unlocked.
- New pure logic module `shell/unlockActions.js` (mirrors
  `shell/autoExtend.js`), covered by a new `tests/test-unlock-actions.js`:
  - `extendOnUnlockDue({enabled, cooldownHours, lastExtendAt, now})` → bool.
  - `reconnectOnUnlockDue({enabled, status})` → bool (true iff `enabled` and
    `status` is `SESSION_EXPIRED` or `NEEDS_LOGIN`).
- `extension.js` tracks `_lastExtendAt` (a `GLib.DateTime`/epoch seconds),
  set whenever an extend succeeds — periodic auto-extend, the manual
  "Extend session" notification action, and unlock-triggered extend all
  update it.
- `extension.js` hooks `Main.screenShield`'s active/lock signal (exact
  signal name to confirm against the running GNOME Shell version — see
  below) via `connectObject`, the same pattern already used for other shell
  signals in the file. On transition to unlocked:
  1. If `reconnectOnUnlockDue(...)`, run `netbird up` (same path as the
     existing "Sign In" notification action).
  2. Else if connected and `extendOnUnlockDue(...)`, run `netbird extend`
     and update `_lastExtendAt` on success.
- New `Adw.SwitchRow`s for `extend-on-unlock` and `reconnect-on-unlock`, and
  an `Adw.SpinRow` for the cooldown, added to the existing "Session" group
  in `prefs/extensionPage.js`, next to `auto-extend`/`expiry-warning-minutes`
  — same binding pattern (`settings.bind(...)`).

## What's left to the builder

- Confirm the exact `Main.screenShield` signal/property to use (candidates:
  `active-changed` on `.active`, or `locked-changed` on `.locked`) against a
  nested GNOME Shell session (`make nested`), and guard for
  `Main.screenShield` being unavailable (log and skip, don't throw).
- Default value for `extend-on-unlock-cooldown-hours` (suggested: 4) and its
  `GSettings` range (suggested: 1-24).
- Whether the notification-dedup bug noted during brainstorming — a warn/
  expired notification fired while locked can be lost due to the "once per
  deadline" dedup (`_warnedExpiry`, `_lastConnected`) — needs a fix in this
  change or is a separate follow-up. It's related but not required to meet
  the goals above, since `reconnect-on-unlock` and `extend-on-unlock` act
  without depending on the notification having been seen.
- Whether `reconnect-on-unlock`'s `netbird up` call should route through
  `_runAction('up')` (showing the usual "Connecting…" quick-settings state)
  or a quieter path, and how it interacts with `VpnButtonGuard` if the user
  manually disconnected right before locking.
- Exact copy for the two new switch-row subtitles and the spin-row title/
  subtitle, consistent with the existing `auto-extend` row's wording.

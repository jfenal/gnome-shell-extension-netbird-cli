# Re-authenticate on screen unlock Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** On screen unlock, extend an already-connected NetBird session that hasn't been renewed in a while, and reconnect automatically if the session fully expired while the screen was locked — without wasting extend attempts on a locked screen that can't complete the browser SSO flow.

**Architecture:** Three new independent GSettings keys (`extend-on-unlock`, `extend-on-unlock-cooldown-hours`, `reconnect-on-unlock`) alongside the existing `auto-extend`. A new pure module `shell/unlockActions.js` (mirrors `shell/autoExtend.js`) holds the testable decision logic. `extension.js`'s `NetbirdToggle` tracks lock state via `Main.screenShield` and a `_lastExtendAt` timestamp (updated by every successful extend, of any kind), gates the existing poll-driven auto-extend so it never fires while locked, and runs the unlock-triggered checks once on each lock→unlock transition.

**Tech Stack:** GJS (ES modules), GNOME Shell extension APIs (`Main.screenShield`, `GObject`, `GLib`), GSettings/GSchema, Adwaita (`libadwaita`) preferences widgets, `gjs -m` unit tests, the repo's headless-nested-shell smoke test (`make smoke`).

**Spec:** `docs/superpowers/specs/2026-11-28-unlock-reauth-design.md`

## Global Constraints

- `make test` and `make lint` must pass before any commit (`AGENTS.md`).
- A new test file (`tests/test-unlock-actions.js`) must be added to both the Makefile `test` target and the spec's `%check` section (`AGENTS.md` gotcha).
- `shell/` is already in the Makefile `dist` target's `--extra-source` and the spec's `%install` `cp -pr` line — no changes needed there for a new file inside it.
- `netbird login --extend` and `netbird up` both open a browser for SSO; neither can complete while the screen is locked (design doc, Constraints).
- The three new settings are independent of each other and of `auto-extend`; `auto-extend` keeps controlling only the proactive, poll-driven renewal while unlocked (design doc, Decided/Non-goals).
- Debug visibility follows the existing `NETBIRD_DEBUG=1` → `console.debug(...)` convention (`extension.js:579`), surfaced via `make logs`.

## Review Focus

- `Main.screenShield` is absent (no lock screen configured, or a session mode without one) when the extension enables — must not throw. Pinned by Task 1's `screenShieldLocked(null)` test and Task 3's use of that helper.
- The daemon reports `Unavailable` (crashed) while locked — must never trigger an unlock-triggered reconnect or extend. Pinned by Task 1's `reconnectOnUnlockDue` test (`not due when daemon unavailable`) and Task 3's `this.isConnected` gate around the extend check (`Unavailable` is never `isConnected`).
- Unlock fires again while a previous unlock-triggered action (extend or reconnect) is still pending — must not start a second concurrent CLI call. Pinned by Task 3's `_pendingAction` guard and the "unlock while pending" smoke assertion (`tools/smoke/inner.sh`, step 4d).
- `reconnect-on-unlock` is left at its default (off) and the session expires while locked — unlock must NOT auto-reconnect; today's manual "Sign In" notification path must keep working unchanged. Pinned by Task 3's smoke step (negative check before the positive one).
- Two unlocks happen in quick succession inside the cooldown window — extend must only run once per cooldown period, not once per unlock. Pinned by Task 1's boundary tests and Task 3's smoke assertion.

---

## Task 1: Unlock decision logic (`shell/unlockActions.js`)

**Files:**
- Create: `shell/unlockActions.js`
- Create: `tests/test-unlock-actions.js`
- Modify: `Makefile:28-36` (`test` target — add a line)
- Modify: `gnome-shell-extension-netbird-cli.spec` (`%check` section — add a line)

**Interfaces:**
- Produces (consumed by Task 3):
  - `extendOnUnlockDue({enabled, cooldownHours, lastExtendAt, now}): boolean` — `lastExtendAt` is epoch seconds or `null` (never extended); `now` is epoch seconds.
  - `reconnectOnUnlockDue({enabled, status}): boolean` — `status` is one of the `Status` values from `netbird/parse.js`.
  - `screenShieldLocked(screenShield): boolean` — `screenShield` is `Main.screenShield` or `null`/`undefined`.

- [ ] **Step 1: Write the failing tests**

```js
// tests/test-unlock-actions.js — run with: gjs -m tests/test-unlock-actions.js
import System from 'system';
import {Status} from '../netbird/parse.js';
import {extendOnUnlockDue, reconnectOnUnlockDue, screenShieldLocked} from '../shell/unlockActions.js';

let failures = 0;
function check(name, actual, expected) {
    const a = JSON.stringify(actual), e = JSON.stringify(expected);
    if (a === e) {
        print(`ok   ${name}`);
    } else {
        failures++;
        print(`FAIL ${name}\n  expected ${e}\n  actual   ${a}`);
    }
}

const COOLDOWN_SECONDS = 4 * 3600;
const base = {enabled: true, cooldownHours: 4, lastExtendAt: 1000, now: 1000 + COOLDOWN_SECONDS};

check('due at exactly the cooldown boundary', extendOnUnlockDue(base), true);
check('not due before the cooldown elapses', extendOnUnlockDue({...base, now: base.now - 1}), false);
check('not due when disabled', extendOnUnlockDue({...base, enabled: false}), false);
check('due when never extended before', extendOnUnlockDue({...base, lastExtendAt: null}), true);
check('due well past the cooldown', extendOnUnlockDue({...base, now: base.now + 100000}), true);

check('due when session expired', reconnectOnUnlockDue({enabled: true, status: Status.SESSION_EXPIRED}), true);
check('due when login needed', reconnectOnUnlockDue({enabled: true, status: Status.NEEDS_LOGIN}), true);
check('not due when still connected', reconnectOnUnlockDue({enabled: true, status: Status.CONNECTED}), false);
check('not due when daemon unavailable', reconnectOnUnlockDue({enabled: true, status: Status.UNAVAILABLE}), false);
check('not due when disabled', reconnectOnUnlockDue({enabled: false, status: Status.SESSION_EXPIRED}), false);

check('no screen shield is not locked', screenShieldLocked(null), false);
check('undefined screen shield is not locked', screenShieldLocked(undefined), false);
check('active screen shield is locked', screenShieldLocked({active: true}), true);
check('inactive screen shield is not locked', screenShieldLocked({active: false}), false);

if (failures) {
    print(`\n${failures} failure(s)`);
    System.exit(1);
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `gjs -m tests/test-unlock-actions.js`
Expected: FAIL — `shell/unlockActions.js` does not exist (import error).

- [ ] **Step 3: Implement `shell/unlockActions.js`**

```js
// SPDX-License-Identifier: GPL-3.0-or-later
//
// When to act on a screen unlock (extend the session, or reconnect one
// that fully expired while locked). Pure, no Shell imports.
import {Status} from '../netbird/parse.js';

export function extendOnUnlockDue({enabled, cooldownHours, lastExtendAt, now}) { ... }
export function reconnectOnUnlockDue({enabled, status}) { ... }
export function screenShieldLocked(screenShield) { ... }
```

One line each: `extendOnUnlockDue` is `enabled && (lastExtendAt === null || now - lastExtendAt >= cooldownHours * 3600)`; `reconnectOnUnlockDue` is `enabled && (status === Status.SESSION_EXPIRED || status === Status.NEEDS_LOGIN)`; `screenShieldLocked` is `Boolean(screenShield?.active)`.

- [ ] **Step 4: Run the test to verify it passes**

Run: `gjs -m tests/test-unlock-actions.js`
Expected: PASS — all 14 checks `ok`, exit 0.

- [ ] **Step 5: Wire the new test file into `make test` and the spec `%check`**

Add `gjs -m tests/test-unlock-actions.js` as a new line after the existing `gjs -m tests/test-auto-extend.js` line in both `Makefile` and `gnome-shell-extension-netbird-cli.spec`.

- [ ] **Step 6: Run the full suite**

Run: `make test`
Expected: all test files print their checks with no `FAIL` lines, exit 0.

- [ ] **Step 7: Commit**

```bash
git add shell/unlockActions.js tests/test-unlock-actions.js Makefile gnome-shell-extension-netbird-cli.spec
git commit -m "feat: add unlock re-authentication decision logic"
```

---

## Task 2: GSettings schema keys

**Files:**
- Modify: `schemas/org.gnome.shell.extensions.netbird-cli.gschema.xml`

**Interfaces:**
- Produces (consumed by Tasks 3 and 4): GSettings keys `extend-on-unlock` (boolean, default `false`), `extend-on-unlock-cooldown-hours` (uint, default `4`, range 1-24), `reconnect-on-unlock` (boolean, default `false`).

- [ ] **Step 1: Add the three keys**

Add after the existing `auto-extend` key:

```xml
<key name="extend-on-unlock" type="b">
  <default>false</default>
  <summary>Renew the SSO session on screen unlock</summary>
  <description>Run "netbird login --extend" when the screen is unlocked, unless it was already renewed within the cooldown below. Opens the browser; usually no input is needed if you are still signed in to your identity provider.</description>
</key>
<key name="extend-on-unlock-cooldown-hours" type="u">
  <default>4</default>
  <range min="1" max="24"/>
  <summary>Minimum hours between unlock-triggered renewals</summary>
  <description>Skip the unlock renewal above if the session (of any kind: automatic, manual, or unlock-triggered) was already renewed more recently than this.</description>
</key>
<key name="reconnect-on-unlock" type="b">
  <default>false</default>
  <summary>Reconnect automatically on screen unlock if the session expired</summary>
  <description>Run "netbird up" automatically on unlock when the SSO session fully expired while the screen was locked, instead of waiting for the "Sign In" notification action.</description>
</key>
```

- [ ] **Step 2: Verify the schema compiles**

Run: `glib-compile-schemas --strict --dry-run schemas`
Expected: no output, exit 0.

- [ ] **Step 3: Commit**

```bash
git add schemas/org.gnome.shell.extensions.netbird-cli.gschema.xml
git commit -m "feat: add unlock re-authentication GSettings keys"
```

---

## Task 3: Wire lock tracking and unlock-triggered re-authentication into `extension.js`

**Files:**
- Modify: `extension.js` (`NetbirdToggle` class: `_init`, `_checkExpiry`, `_runAction`, `destroy`; new method `_onLockStateChanged`)
- Modify: `tools/smoke/inner.sh` (new steps 4c/4d)

**Interfaces:**
- Consumes: `extendOnUnlockDue`, `reconnectOnUnlockDue`, `screenShieldLocked` from `shell/unlockActions.js` (Task 1); GSettings keys from Task 2; existing `Status` (from `./netbird/cli.js`, already imported), existing `this._autoExtend(expiresAt)`, `this._runAction(action, args)`, `this.refresh()`, `this.isConnected`.
- Produces: `NetbirdToggle._locked` (boolean), `NetbirdToggle._lastExtendAt` (number epoch seconds, or `null`), `NetbirdToggle._onLockStateChanged()` (callable directly, e.g. from tests/tools).

- [ ] **Step 1: Write the failing smoke-test steps**

In `tools/smoke/inner.sh`, insert after the existing `STEP="4b (auto-extend)"` block and before `STEP="5 (disable/enable cycles)"`:

```sh
STEP="4c (reconnect-on-unlock)"
say "$STEP"
echo SessionExpired > "$SMOKE_STATE/daemon"
ev "$TILE.refresh(); 'ok'" >/dev/null
wait_for 10 "tile sees SessionExpired" js_true "$TILE._status === 'SessionExpired'"

# Default (reconnect-on-unlock off): unlock must NOT auto-reconnect.
ev "$TILE._locked = true; 'ok'" >/dev/null
calls_before=$(wc -l < "$CALLS")
ev "$TILE._onLockStateChanged(); 'ok'" >/dev/null
sleep 1
[ "$(tail -n +$((calls_before + 1)) "$CALLS" | grep -cx up)" -eq 0 ] ||
    fail "unlock reconnected while reconnect-on-unlock is off"

ev "$SETTINGS_JS.set_boolean('reconnect-on-unlock', true); 'ok'" >/dev/null
ev "$TILE._locked = true; 'ok'" >/dev/null
calls_before=$(wc -l < "$CALLS")
ev "$TILE._onLockStateChanged(); 'ok'" >/dev/null
wait_for 10 "'up' in calls.log after unlock" sh -c "tail -n +$((calls_before + 1)) '$CALLS' | grep -qx up"
wait_for 10 "tile connected after unlock reconnect" js_true "$TILE.checked === true"
ev "$SETTINGS_JS.set_boolean('reconnect-on-unlock', false); 'ok'" >/dev/null

STEP="4d (extend-on-unlock)"
say "$STEP"
ev "$SETTINGS_JS.set_boolean('extend-on-unlock', true); 'ok'" >/dev/null
ev "$SETTINGS_JS.set_uint('extend-on-unlock-cooldown-hours', 4); 'ok'" >/dev/null
ev "$TILE._lastExtendAt = null; 'ok'" >/dev/null
ev "$TILE._locked = true; 'ok'" >/dev/null
calls_before=$(wc -l < "$CALLS")
ev "$TILE._onLockStateChanged(); 'ok'" >/dev/null
wait_for 10 "'login --extend' in calls.log after unlock" sh -c "tail -n +$((calls_before + 1)) '$CALLS' | grep -qx 'login --extend'"
wait_for 10 "_lastExtendAt set after unlock extend" js_true "typeof $TILE._lastExtendAt === 'number'"

# Cooldown: a second unlock right away must not extend again.
ev "$TILE._locked = true; 'ok'" >/dev/null
calls_before=$(wc -l < "$CALLS")
ev "$TILE._onLockStateChanged(); 'ok'" >/dev/null
sleep 1
[ "$(tail -n +$((calls_before + 1)) "$CALLS" | grep -cx 'login --extend')" -eq 0 ] ||
    fail "login --extend ran again within the cooldown"

ev "$SETTINGS_JS.set_boolean('extend-on-unlock', false); 'ok'" >/dev/null

# An unlock while a previous action is still pending must not start a
# second concurrent CLI call.
ev "$TILE._pendingAction = 'up'; 'ok'" >/dev/null
ev "$TILE._locked = true; 'ok'" >/dev/null
calls_before=$(wc -l < "$CALLS")
ev "$TILE._onLockStateChanged(); 'ok'" >/dev/null
sleep 1
[ "$(wc -l < "$CALLS")" -eq "$calls_before" ] ||
    fail "unlock started a new action while one was already pending"
ev "$TILE._pendingAction = null; 'ok'" >/dev/null

ev "$TILE.emit('clicked', 1); 'ok'" >/dev/null
wait_for 10 "tile unchecked after unlock tests" js_true "$TILE.checked === false"
```

- [ ] **Step 2: Run the smoke test to verify it fails**

Run: `make smoke`
Expected: FAILED at step "4c (reconnect-on-unlock)" — `$TILE._onLockStateChanged` is not a function (or the `up`/`login --extend` assertions time out), since `extension.js` has no unlock handling yet.

- [ ] **Step 3: Implement the lock tracking and gating in `extension.js`**

In `NetbirdToggle._init` (after the existing `this._lastConnected = false;` / before `this._buildMenu();`), add:

```js
this._debugEnabled = GLib.getenv('NETBIRD_DEBUG') === '1';
this._locked = screenShieldLocked(Main.screenShield);
this._lastExtendAt = null;
```

After the existing `this._settings.connectObject(...)` block, add (guard for a session mode without a screen shield):

```js
if (Main.screenShield) {
    Main.screenShield.connectObject(
        'active-changed', () => this._onLockStateChanged(), this);
}
```

Add the import: `import {extendOnUnlockDue, reconnectOnUnlockDue, screenShieldLocked} from './shell/unlockActions.js';`

In `_checkExpiry()`, change the `autoExtendDue({...})` condition (around `extension.js:382`) to also require `!this._locked`, so the existing proactive auto-extend never opens a browser on a locked screen (it still falls through to the normal warn-once notification below):

```js
if (autoExtendDue({ ... }) && !this._locked) {
```

In `_runAction()`, right after `ok = result.ok;` (around `extension.js:529`), record successful extends from any source (manual button, notification action, periodic auto-extend, or the new unlock-triggered extend):

```js
if (ok && action === 'extend')
    this._lastExtendAt = GLib.DateTime.new_now_utc().to_unix();
```

In `destroy()`, alongside the existing `this._settings.disconnectObject(this);`, add:

```js
Main.screenShield?.disconnectObject(this);
```

- [ ] **Step 4: Implement `_onLockStateChanged()` in `extension.js`**

```js
async _onLockStateChanged() {
    const wasLocked = this._locked;
    this._locked = screenShieldLocked(Main.screenShield);
    if (!wasLocked || this._locked || this._pendingAction)
        return;

    await this.refresh();
    if (this._lifeCancellable.is_cancelled())
        return;

    if (reconnectOnUnlockDue({
        enabled: this._settings.get_boolean('reconnect-on-unlock'),
        status: this._status,
    })) {
        if (this._debugEnabled)
            console.debug('NetBird: reconnecting on unlock (session expired while locked)');
        this._runAction('up');
        return;
    }

    if (this.isConnected && extendOnUnlockDue({
        enabled: this._settings.get_boolean('extend-on-unlock'),
        cooldownHours: this._settings.get_uint('extend-on-unlock-cooldown-hours'),
        lastExtendAt: this._lastExtendAt,
        now: GLib.DateTime.new_now_utc().to_unix(),
    })) {
        if (this._debugEnabled)
            console.debug('NetBird: extending session on unlock');
        this._autoExtendDeadline = this._data?.sessionExpiresAt;
        this._autoExtend(this._data?.sessionExpiresAt);
    } else if (this._debugEnabled) {
        console.debug('NetBird: no unlock re-authentication needed');
    }
}
```

The `this._pendingAction` check at the top is the Review Focus guard: an unlock that fires while a previous unlock-triggered (or any) action is still in flight is a no-op instead of starting a second concurrent CLI call.

- [ ] **Step 5: Run the smoke test to verify it passes**

Run: `make smoke`
Expected: all steps pass including "4c (reconnect-on-unlock)" and "4d (extend-on-unlock)", exit 0.

- [ ] **Step 6: Run lint**

Run: `make lint`
Expected: no errors.

- [ ] **Step 7: Manually confirm the real `Main.screenShield` signal**

The smoke test exercises `_onLockStateChanged()` directly (headless shells have no real lock screen to drive); it does not prove `active-changed`/`.active` is the right signal/property on a real session. Run `make nested`, lock and unlock the nested shell, and use `make logs` to confirm the `NETBIRD_DEBUG=1` debug lines from Step 4 appear after a real unlock. If they don't, `Main.screenShield` likely uses a different signal/property on this GNOME Shell version (check `locked-changed`/`.locked` as a fallback) — adjust Step 3 accordingly.

- [ ] **Step 8: Commit**

```bash
git add extension.js tools/smoke/inner.sh
git commit -m "feat: extend or reconnect the NetBird session on screen unlock"
```

---

## Task 4: Preferences UI and docs

**Files:**
- Modify: `prefs/extensionPage.js:46-64` (Session group)
- Modify: `README.md` (feature list)

**Interfaces:**
- Consumes: GSettings keys from Task 2.

- [ ] **Step 1: Add the new rows to the Session group**

In `prefs/extensionPage.js`, after the existing `autoExtendRow`/`sessionGroup.add(autoExtendRow);` (around line 64), add:

```js
const extendOnUnlockRow = new Adw.SwitchRow({
    title: 'Extend on unlock',
    subtitle: 'Renew the session when you unlock your screen, unless it was renewed recently (see cooldown below)',
});
settings.bind('extend-on-unlock', extendOnUnlockRow, 'active', Gio.SettingsBindFlags.DEFAULT);
sessionGroup.add(extendOnUnlockRow);

const cooldownRow = new Adw.SpinRow({
    title: 'Unlock renewal cooldown',
    subtitle: 'Minimum hours between unlock-triggered renewals',
    adjustment: new Gtk.Adjustment({
        lower: 1, upper: 24, stepIncrement: 1, pageIncrement: 4,
    }),
});
settings.bind('extend-on-unlock-cooldown-hours', cooldownRow, 'value', Gio.SettingsBindFlags.DEFAULT);
sessionGroup.add(cooldownRow);

const reconnectOnUnlockRow = new Adw.SwitchRow({
    title: 'Reconnect on unlock',
    subtitle: 'Reconnect automatically on unlock if the session expired while the screen was locked',
});
settings.bind('reconnect-on-unlock', reconnectOnUnlockRow, 'active', Gio.SettingsBindFlags.DEFAULT);
sessionGroup.add(reconnectOnUnlockRow);
```

- [ ] **Step 2: Update `README.md`**

In the "Session expiry"/"Auto-extend" bullets, add a bullet documenting the two new unlock behaviors (extend-on-unlock with its cooldown, reconnect-on-unlock), and add "extend/reconnect on unlock" to the "Extension" settings bullet's list (`README.md:41`).

- [ ] **Step 3: Verify**

Run: `glib-compile-schemas --strict --dry-run schemas && make lint`
Expected: no output from the schema check, no lint errors.

Then run `make prefs` (with the extension installed via `make install`), open the Extension settings page, and confirm: the two new switches and the spin row appear in the Session group, toggling them persists (`gsettings get org.gnome.shell.extensions.netbird-cli extend-on-unlock` reflects the switch state), and the spin row is clamped to 1-24.

- [ ] **Step 4: Commit**

```bash
git add prefs/extensionPage.js README.md
git commit -m "feat: add unlock re-authentication preferences"
```

#!/bin/sh
# Runs inside dbus-run-session (see run.sh). Expects WORK, OUT, UUID,
# SMOKE_STATE, WAYLAND_DISPLAY. Progress goes to fd 3; on a failed step the
# reason is written to $WORK/failed and the script exits non-zero.
set -eu

CALLS="$SMOKE_STATE/calls.log"
TILE="Main.panel.statusArea.quickSettings.menu._grid.get_children().find(c => c.title === 'NetBird CLI')"
PREFS="global.get_window_actors().map(a => a.meta_window).find(w => w.get_wm_class() === 'org.gnome.Shell.Extensions')"
STEP=startup

say() { echo "smoke: $*" >&3; }
fail() { echo "step $STEP: $*" > "$WORK/failed"; exit 1; }

# ev_try JS: run JS in the shell, print its result; non-zero on JS errors
# (details in eval.log). ev JS: same, but a JS error fails the step.
ev_try() {
    out=$(gdbus call --session --dest org.gnome.Shell --object-path /org/gnome/Shell \
        --method org.gnome.Shell.Eval "$1" 2>&1) || out="gdbus: $out"
    echo "$1 => $out" >> "$WORK/eval.log"
    case "$out" in
        "(true, "*) echo "$out" | sed "s/^(true, '\(.*\)')$/\1/" ;;
        *) return 1 ;;
    esac
}
ev() { ev_try "$1" || fail "Eval error (see eval.log) for: $1"; }

# wait_for SECONDS DESCRIPTION COMMAND...: poll COMMAND every 0.25 s.
wait_for() {
    t=$(($1 * 4)); what=$2; shift 2
    while ! "$@" >/dev/null 2>&1; do
        t=$((t - 1)); [ "$t" -gt 0 ] || fail "timed out waiting for $what"
        sleep 0.25
    done
}
js_true() { [ "$(ev_try "$1")" = true ]; }
called() { grep -qx "$1" "$CALLS" 2>/dev/null; }
# idle_signal STATUS: send a Presence StatusChanged signal the way
# gnome-session does. The extension's subscription filters on the sender
# org.gnome.SessionManager, and the bus only matches signals from the
# connection that currently owns that name — so emit-presence.js owns the
# name first (dbus-send from an unowned connection would not match).
idle_signal() {
    emit-presence.js "$1" || fail "emit-presence.js $1 failed"
}
state_ok() {
    st=$(gnome-extensions info "$UUID" | sed -n 's/^ *State: //p')
    case "$st" in
        ACTIVE|ENABLED) return 0 ;;
        ERROR|"OUT OF DATE") fail "extension state is $st" ;;
        *) return 1 ;;
    esac
}
screenshot() {
    # SMOKE_SCREENSHOTS=0: containers without GPU return empty captures.
    [ "${SMOKE_SCREENSHOTS:-1}" = 0 ] && return 0
    gdbus call --session --dest org.gnome.Shell.Screenshot \
        --object-path /org/gnome/Shell/Screenshot \
        --method org.gnome.Shell.Screenshot.Screenshot false false "$OUT/$1" >/dev/null ||
        fail "screenshot $1 failed"
    [ -s "$OUT/$1" ] || fail "screenshot $1 is empty"
}
shell_ready() {
    gdbus call --session --dest org.gnome.Shell --object-path /org/gnome/Shell \
        --method org.gnome.Shell.Extensions.GetExtensionInfo unsafe@local | grep -q unsafe
}

gnome-shell --headless --wayland --no-x11 --virtual-monitor 1600x1000 \
    --wayland-display "$WAYLAND_DISPLAY" > "$WORK/shell.log" 2>&1 &
sp=$!
trap 'kill "$sp" 2>/dev/null || true' EXIT

wait_for 30 "the nested Wayland socket" test -S "$XDG_RUNTIME_DIR/$WAYLAND_DISPLAY"
wait_for 30 "org.gnome.Shell on the bus" shell_ready
gnome-extensions enable unsafe@local
wait_for 15 "unsafe mode (Eval)" js_true "global.context.unsafe_mode && !Main.layoutManager._startingUp"
ev "Main.welcomeDialog?.close(); Main.overview.hide(); Main.messageTray._bannerBin?.hide(); 'ok'" >/dev/null

STEP="1 (enable)"
say "$STEP"
gnome-extensions enable "$UUID"
wait_for 10 "State ACTIVE/ENABLED" state_ok
wait_for 10 "the NetBird CLI tile" js_true "!!$TILE"
wait_for 10 "first status poll" called "status --json"
wait_for 10 "tile unchecked (Idle)" js_true "$TILE.checked === false && !$TILE._pendingAction"

STEP="2 (toggle)"
say "$STEP"
# Safety: never click Connect with the VPN guard on — it would disconnect
# the host's real VPNs (the nested Shell shares the system NetworkManager).
js_true "Main.extensionManager.lookup('$UUID').stateObj.getSettings().get_boolean('guard-gnome-vpn') === false" ||
    fail "guard-gnome-vpn is not false in the nested session; refusing to click Connect"
ev "$TILE.emit('clicked', 1); 'ok'" >/dev/null
wait_for 10 "'netbird up' in calls.log" called up
wait_for 10 "tile checked after up" js_true "$TILE.checked === true"
ev "$TILE.emit('clicked', 1); 'ok'" >/dev/null
wait_for 10 "'netbird down' in calls.log" called down
wait_for 10 "tile unchecked after down" js_true "$TILE.checked === false"

STEP="3 (menu screenshot)"
say "$STEP"
ev "Main.panel.statusArea.quickSettings.menu.open(false); 'ok'" >/dev/null
wait_for 5 "Quick Settings open" js_true "Main.panel.statusArea.quickSettings.menu.isOpen"
ev "$TILE.menu.open(false); 'ok'" >/dev/null
wait_for 5 "tile menu open" js_true "$TILE.menu.isOpen"
sleep 1  # let the menu animation settle
screenshot menu.png
ev "Main.panel.closeQuickSettings(); 'ok'" >/dev/null

STEP="4 (prefs window screenshots)"
say "$STEP"
# Connect before opening prefs (so Networks page shows content)
ev "$TILE.emit('clicked', 1); 'ok'" >/dev/null
wait_for 10 "'netbird up' in calls.log (prefs)" sh -c "grep -qx 'up' '$CALLS'"
wait_for 10 "tile checked before prefs" js_true "$TILE.checked === true"

calls_before=$(wc -l < "$CALLS")
# Screenshot each page: Home, Peers, Networks, Profiles
for page in Home Peers Networks Profiles Settings; do
    echo "$page" > "$NETBIRD_PREFS_PAGE_FILE"
    gnome-extensions prefs "$UUID"
    wait_for 20 "the prefs window ($page)" js_true "!!$PREFS"
    wait_for 10 "prefs CLI calls ($page)" sh -c "[ \$(wc -l < '$CALLS') -gt $calls_before ]"
    sleep 2  # first refresh + rendering
    screenshot "prefs-$page.png"
    ev "$PREFS.delete(global.get_current_time()); 'ok'" >/dev/null
    wait_for 10 "prefs window closed ($page)" js_true "!$PREFS"
    calls_before=$(wc -l < "$CALLS")
done
rm -f "$NETBIRD_PREFS_PAGE_FILE"

# Check that networks list was called (since we were connected)
wait_for 5 "networks list in calls.log" sh -c "grep -qx 'networks list' '$CALLS'"

# Disconnect after closing prefs
ev "$TILE.emit('clicked', 1); 'ok'" >/dev/null
wait_for 10 "'netbird down' after prefs" sh -c "tail -1 '$CALLS' | grep -qx 'down'"
wait_for 10 "tile unchecked after prefs" js_true "$TILE.checked === false"

STEP="4b (auto-extend)"
say "$STEP"
SETTINGS_JS="Main.extensionManager.lookup('$UUID').stateObj.getSettings()"
ev "$SETTINGS_JS.set_boolean('auto-extend', true); 'ok'" >/dev/null
touch "$SMOKE_STATE/expiring"
ev "$TILE.emit('clicked', 1); 'ok'" >/dev/null
wait_for 15 "'netbird login --extend' in calls.log" sh -c "grep -qx 'login --extend' '$CALLS'"
sleep 6  # two more polls: must not retry once renewed
[ "$(grep -cx 'login --extend' "$CALLS")" -eq 1 ] || fail "login --extend ran more than once"
ev "$SETTINGS_JS.set_boolean('auto-extend', false); 'ok'" >/dev/null
ev "$TILE.emit('clicked', 1); 'ok'" >/dev/null
wait_for 10 "tile unchecked after auto-extend" js_true "$TILE.checked === false"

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
# Ignore interleaved periodic "status --json" polls: only an actual action
# call (up/down/login --extend/...) means the guard failed.
[ "$(tail -n +$((calls_before + 1)) "$CALLS" | grep -vx 'status --json' | wc -l)" -eq 0 ] ||
    fail "unlock started a new action while one was already pending"
ev "$TILE._pendingAction = null; 'ok'" >/dev/null

STEP="4e (unlock extend doesn't block the normal expiry flow)"
say "$STEP"
# Far deadline (no "expiring" flag), auto-extend off: only the
# unlock-triggered extend runs. It must not pin _autoExtendDeadline to
# this deadline, or the poll-driven warn/extend flow for it is suppressed.
ev "$SETTINGS_JS.set_boolean('extend-on-unlock', true); 'ok'" >/dev/null
ev "$TILE._lastExtendAt = null; 'ok'" >/dev/null
ev "$TILE._autoExtendDeadline = null; 'ok'" >/dev/null
ev "$TILE._locked = true; 'ok'" >/dev/null
ev "$TILE._onLockStateChanged(); 'ok'" >/dev/null
wait_for 10 "'login --extend' from unlock (far deadline)" sh -c "grep -qx 'login --extend' '$CALLS'"
wait_for 5 "_lastExtendAt set" js_true "typeof $TILE._lastExtendAt === 'number'"
js_true "$TILE._autoExtendDeadline !== $TILE._data.sessionExpiresAt" ||
    fail "unlock-triggered extend pinned _autoExtendDeadline, which would block the poll-driven warn/extend flow for this deadline"
ev "$SETTINGS_JS.set_boolean('extend-on-unlock', false); 'ok'" >/dev/null

STEP="4f (no double extend from poll + unlock together)"
say "$STEP"
ev "$SETTINGS_JS.set_boolean('auto-extend', true); 'ok'" >/dev/null
ev "$SETTINGS_JS.set_boolean('extend-on-unlock', true); 'ok'" >/dev/null
ev "$TILE._lastExtendAt = null; 'ok'" >/dev/null
ev "$TILE._autoExtendDeadline = null; 'ok'" >/dev/null
touch "$SMOKE_STATE/expiring"
ev "$TILE._locked = true; 'ok'" >/dev/null
calls_before=$(wc -l < "$CALLS")
ev "$TILE._onLockStateChanged(); 'ok'" >/dev/null
wait_for 10 "'login --extend' in calls.log" sh -c "tail -n +$((calls_before + 1)) '$CALLS' | grep -qx 'login --extend'"
sleep 2  # let a second (buggy) concurrent attempt land if the guard is missing
[ "$(tail -n +$((calls_before + 1)) "$CALLS" | grep -cx 'login --extend')" -eq 1 ] ||
    fail "unlock started a second concurrent login --extend (auto-extend and extend-on-unlock both due)"
ev "$SETTINGS_JS.set_boolean('auto-extend', false); 'ok'" >/dev/null
ev "$SETTINGS_JS.set_boolean('extend-on-unlock', false); 'ok'" >/dev/null

STEP="4g (extend-on-unlock skips a session with no expiry)"
say "$STEP"
ev "$SETTINGS_JS.set_boolean('extend-on-unlock', true); 'ok'" >/dev/null
touch "$SMOKE_STATE/no-expiry"
ev "$TILE._lastExtendAt = null; 'ok'" >/dev/null
ev "$TILE._locked = true; 'ok'" >/dev/null
calls_before=$(wc -l < "$CALLS")
ev "$TILE._onLockStateChanged(); 'ok'" >/dev/null
sleep 1
[ "$(tail -n +$((calls_before + 1)) "$CALLS" | grep -cx 'login --extend')" -eq 0 ] ||
    fail "unlock extended a session with no expiry"
rm -f "$SMOKE_STATE/no-expiry"
ev "$SETTINGS_JS.set_boolean('extend-on-unlock', false); 'ok'" >/dev/null

STEP="4h (extend cooldown applies even after a failed attempt)"
say "$STEP"
ev "$SETTINGS_JS.set_boolean('extend-on-unlock', true); 'ok'" >/dev/null
ev "$TILE._lastExtendAt = null; 'ok'" >/dev/null
touch "$SMOKE_STATE/fail-extend"
ev "$TILE._locked = true; 'ok'" >/dev/null
calls_before=$(wc -l < "$CALLS")
ev "$TILE._onLockStateChanged(); 'ok'" >/dev/null
wait_for 10 "failed 'login --extend' attempt logged" sh -c "tail -n +$((calls_before + 1)) '$CALLS' | grep -qx 'login --extend'"
wait_for 5 "_lastExtendAt set despite failure" js_true "typeof $TILE._lastExtendAt === 'number'"
rm -f "$SMOKE_STATE/fail-extend"

ev "$TILE._locked = true; 'ok'" >/dev/null
calls_before=$(wc -l < "$CALLS")
ev "$TILE._onLockStateChanged(); 'ok'" >/dev/null
sleep 1
[ "$(tail -n +$((calls_before + 1)) "$CALLS" | grep -cx 'login --extend')" -eq 0 ] ||
    fail "login --extend retried within the cooldown after a failed attempt"
ev "$SETTINGS_JS.set_boolean('extend-on-unlock', false); 'ok'" >/dev/null

STEP="4i (extend before lock)"
say "$STEP"
# gnome-session reports IDLE just before the lock screen comes up — the last
# moment a browser-based renewal can still finish. The extension must extend
# then only when the session would expire within the lead time, and ignore
# the signal when the feature is off, the session is locked, the presence
# change is not to idle, or the expiry is beyond the lead time.
ev "$TILE._locked = false; 'ok'" >/dev/null
# The unlock tests above leave the tile connected; connect only if needed
# (a blind click would toggle it off).
js_true "$TILE.checked" || {
    ev "$TILE.emit('clicked', 1); 'ok'" >/dev/null
    wait_for 10 "tile checked (pre-lock)" js_true "$TILE.checked === true"
}
wait_for 5 "no action pending before idle" js_true "!$TILE._pendingAction"
ev "$SETTINGS_JS.set_uint('extend-before-lock-hours', 6); 'ok'" >/dev/null
touch "$SMOKE_STATE/expiring"
ev "$TILE.refresh(); 'ok'" >/dev/null
wait_for 10 "near expiry in _data" \
    js_true "Date.parse($TILE._data.sessionExpiresAt) - Date.now() < 3600000"

# Idle with a soon expiry inside the 6 h lead: extend now.
ev "$TILE._autoExtendDeadline = null; 'ok'" >/dev/null
calls_before=$(wc -l < "$CALLS")
idle_signal 3
wait_for 10 "'login --extend' from the idle signal" \
    sh -c "tail -n +$((calls_before + 1)) '$CALLS' | grep -qx 'login --extend'"

# A non-idle presence change must not extend.
touch "$SMOKE_STATE/expiring"
ev "$TILE.refresh(); 'ok'" >/dev/null
wait_for 10 "near expiry in _data (2)" \
    js_true "Date.parse($TILE._data.sessionExpiresAt) - Date.now() < 3600000"
ev "$TILE._autoExtendDeadline = null; 'ok'" >/dev/null
calls_before=$(wc -l < "$CALLS")
idle_signal 0
sleep 1
[ "$(tail -n +$((calls_before + 1)) "$CALLS" | grep -cx 'login --extend')" -eq 0 ] ||
    fail "idle extend fired on a non-idle presence change"

# Locked: renewals cannot complete once the shield is up, so ignore idle.
ev "$TILE._locked = true; 'ok'" >/dev/null
calls_before=$(wc -l < "$CALLS")
idle_signal 3
sleep 1
[ "$(tail -n +$((calls_before + 1)) "$CALLS" | grep -cx 'login --extend')" -eq 0 ] ||
    fail "idle extend fired while locked"
ev "$TILE._locked = false; 'ok'" >/dev/null

# Lead time 0 disables the feature.
ev "$SETTINGS_JS.set_uint('extend-before-lock-hours', 0); 'ok'" >/dev/null
ev "$TILE._autoExtendDeadline = null; 'ok'" >/dev/null
calls_before=$(wc -l < "$CALLS")
idle_signal 3
sleep 1
[ "$(tail -n +$((calls_before + 1)) "$CALLS" | grep -cx 'login --extend')" -eq 0 ] ||
    fail "idle extend fired with the feature disabled"
ev "$SETTINGS_JS.set_uint('extend-before-lock-hours', 6); 'ok'" >/dev/null

# Expiry beyond the lead time (9 h > 6 h): nothing to do.
rm -f "$SMOKE_STATE/expiring"
ev "$TILE.refresh(); 'ok'" >/dev/null
wait_for 10 "far expiry in _data" \
    js_true "Date.parse($TILE._data.sessionExpiresAt) - Date.now() > 21600000"
ev "$TILE._autoExtendDeadline = null; 'ok'" >/dev/null
calls_before=$(wc -l < "$CALLS")
idle_signal 3
sleep 1
[ "$(tail -n +$((calls_before + 1)) "$CALLS" | grep -cx 'login --extend')" -eq 0 ] ||
    fail "idle extend fired for an expiry beyond the lead time"
ev "$SETTINGS_JS.set_uint('extend-before-lock-hours', 0); 'ok'" >/dev/null

ev "$TILE.emit('clicked', 1); 'ok'" >/dev/null
wait_for 10 "tile unchecked after unlock tests" js_true "$TILE.checked === false"

STEP="5 (disable/enable cycles)"
say "$STEP"
# The tile's menu lives in the Quick Settings overlay, not under the tile:
# destroying the tile alone leaves the menu (and its items) behind.
OVERLAY="Main.panel.statusArea.quickSettings.menu._overlay"
for i in 1 2 3 4 5; do
    n=$(ev "$OVERLAY.get_n_children()")
    gnome-extensions disable "$UUID"
    wait_for 10 "tile removed (cycle $i)" js_true "!$TILE"
    js_true "$OVERLAY.get_n_children() === $n - 1" ||
        fail "tile menu left in the Quick Settings overlay after disable (cycle $i): $(ev "$OVERLAY.get_n_children()") children, expected $((n - 1))"
    gnome-extensions enable "$UUID"
    wait_for 10 "State ACTIVE/ENABLED (cycle $i)" state_ok
    wait_for 10 "tile back (cycle $i)" js_true "!!$TILE"
done
js_true "Main.panel.statusArea.quickSettings.menu._grid.get_children().filter(c => c.title === 'NetBird CLI').length === 1" ||
    fail "expected exactly one NetBird CLI tile after cycles"
sleep 1  # let late async errors reach the log

STEP="6 (log check)"
say "$STEP"

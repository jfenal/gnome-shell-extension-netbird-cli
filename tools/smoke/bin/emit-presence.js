#!/usr/bin/gjs -m
// Emit a Presence StatusChanged signal the way gnome-session does: own
// org.gnome.SessionManager first, then send. The extension's subscription
// filters on that sender name, and the D-Bus daemon only matches signals
// from the connection that currently owns it — a plain dbus-send (from an
// unowned connection) would not match. Smoke-test helper (step 4i).
import GLib from 'gi://GLib';
import Gio from 'gi://Gio';
import System from 'system';

const status = parseInt(ARGV[0] ?? '3', 10);
const loop = GLib.MainLoop.new(null, false);
let failed = false;

function giveUp(msg) {
    print(`emit-presence: ${msg}`);
    failed = true;
    loop.quit();
}

Gio.DBus.session.call(
    'org.freedesktop.DBus', '/org/freedesktop/DBus',
    'org.freedesktop.DBus', 'RequestName',
    new GLib.Variant('(su)', ['org.gnome.SessionManager', 0]),
    null, Gio.DBusCallFlags.NONE, -1, null,
    (conn, res) => {
        let owned;
        try {
            // deep_unpack(): unpack() is shallow and leaves the reply's
            // child as a GVariant, which would pass any truthiness check.
            owned = conn.call_finish(res).deep_unpack()[0];
        } catch (e) {
            giveUp(`RequestName failed: ${e.message}`);
            return;
        }
        if (owned !== 1) {
            // 1 = primary owner. Anything else (e.g. the real desktop's
            // gnome-session owns the name) means we must not emit here.
            giveUp(`org.gnome.SessionManager not owned by us (reply ${owned})`);
            return;
        }
        Gio.DBus.session.emit_signal(
            null, '/org/gnome/SessionManager/Presence',
            'org.gnome.SessionManager.Presence', 'StatusChanged',
            new GLib.Variant('(u)', [status]));
        // Let the bus flush the signal before the connection closes.
        GLib.timeout_add(GLib.PRIORITY_DEFAULT, 200, () => {
            loop.quit();
            return false;
        });
    });

GLib.timeout_add_seconds(GLib.PRIORITY_DEFAULT, 5, () => {
    giveUp('timed out');
    return false;
});
loop.run();
if (failed)
    System.exit(1);

// SPDX-License-Identifier: GPL-3.0-or-later
//
// When to act on a screen unlock (extend the session, or reconnect one
// that fully expired while locked). Pure, no Shell imports.
import {Status} from '../netbird/parse.js';

/**
 * True when an unlock-triggered session renewal should run now.
 *
 * @param {object} state - current state
 * @param {boolean} state.enabled - extend-on-unlock setting
 * @param {number} state.cooldownHours - minimum hours between unlock renewals
 * @param {number|null} state.lastExtendAt - epoch seconds of the last successful extend, or null
 * @param {number} state.now - epoch seconds
 * @returns {boolean}
 */
export function extendOnUnlockDue({enabled, cooldownHours, lastExtendAt, now}) {
    return enabled && (lastExtendAt === null || now - lastExtendAt >= cooldownHours * 3600);
}

/**
 * True when an unlock-triggered reconnect should run now (the session
 * fully expired while the screen was locked).
 *
 * @param {object} state - current state
 * @param {boolean} state.enabled - reconnect-on-unlock setting
 * @param {string} state.status - a Status value
 * @returns {boolean}
 */
export function reconnectOnUnlockDue({enabled, status}) {
    return enabled && (status === Status.SESSION_EXPIRED || status === Status.NEEDS_LOGIN);
}

/**
 * Whether the screen is currently locked.
 *
 * @param {object|null|undefined} screenShield - Main.screenShield, or null/undefined
 * @returns {boolean}
 */
export function screenShieldLocked(screenShield) {
    return Boolean(screenShield?.active);
}

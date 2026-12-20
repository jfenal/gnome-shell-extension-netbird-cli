// SPDX-License-Identifier: GPL-3.0-or-later
//
// When to renew the SSO session automatically (`netbird login --extend`).
// Pure, no Shell imports.

// Lead time used when the expiry warning is disabled (0 minutes).
const DEFAULT_LEAD_MINUTES = 10;

/**
 * Expiry is only checked when the status is polled. Adding the poll
 * interval makes the renewal start at the last poll before the lead window
 * opens instead of being skipped by a long interval.
 *
 * @param {number} warningMinutes - the expiry-warning-minutes setting
 * @param {number} [pollSeconds] - the poll-interval setting
 * @returns {number} seconds before the deadline to renew
 */
export function autoExtendLeadSeconds(warningMinutes, pollSeconds = 0) {
    return (warningMinutes || DEFAULT_LEAD_MINUTES) * 60 + pollSeconds;
}

/**
 * True when an automatic renewal should start now. One attempt per
 * session deadline: a failed or ignored attempt is not retried.
 *
 * @param {object} state - current state
 * @param {boolean} state.enabled - auto-extend setting
 * @param {boolean} state.connected - NetBird is connected
 * @param {number|null} state.secondsLeft - until the session deadline
 * @param {number} state.leadSeconds - renew this long before the deadline
 * @param {string} state.deadline - current sessionExpiresAt
 * @param {string|null} state.lastAttemptDeadline - deadline of the last attempt
 * @returns {boolean}
 */
export function autoExtendDue({
    enabled, connected, secondsLeft, leadSeconds, deadline, lastAttemptDeadline,
}) {
    return enabled && connected && secondsLeft !== null && secondsLeft > 0 &&
        secondsLeft <= leadSeconds && deadline !== lastAttemptDeadline;
}

/**
 * True when the session should be renewed because the screen is about to
 * lock: the session manager reported idle, and the lock screen follows
 * seconds later. Same one-attempt-per-deadline rule as autoExtendDue, with
 * an hour-based lead so the renewed expiry covers the upcoming lock.
 *
 * @param {object} state - current state
 * @param {number} state.leadHours - hours before expiry that triggers renewal (0 disables)
 * @param {boolean} state.connected - NetBird is connected
 * @param {number|null} state.secondsLeft - until the session deadline
 * @param {string} state.deadline - current sessionExpiresAt
 * @param {string|null} state.lastAttemptDeadline - deadline of the last attempt
 * @returns {boolean}
 */
export function preLockExtendDue({
    leadHours, connected, secondsLeft, deadline, lastAttemptDeadline,
}) {
    return leadHours > 0 && connected && secondsLeft !== null && secondsLeft > 0 &&
        secondsLeft <= leadHours * 3600 && deadline !== lastAttemptDeadline;
}

/**
 * True when a scheduled (clock-based) renewal should start now. The caller
 * derives slotKey from the enabled hour slots and the current local hour; it
 * is null outside those hours. One attempt per slot occurrence. Renews only
 * while the remaining lease is at or below the threshold, so a session that
 * was already renewed recently is left alone. The caller must not call this
 * while the screen is locked: a browser-based renewal cannot complete then.
 *
 * @param {object} state - current state
 * @param {string|null} state.slotKey - current slot occurrence (YYYY-MM-DDTHH), null outside slots
 * @param {string|null} state.lastSlotKey - slotKey of the last attempt
 * @param {boolean} state.connected - NetBird is connected
 * @param {number|null} state.leaseLeftHours - hours until the session deadline
 * @param {number} state.thresholdHours - renew when the lease left is at or below this
 * @returns {boolean}
 */
export function scheduledExtendDue({
    slotKey, lastSlotKey, connected, leaseLeftHours, thresholdHours,
}) {
    return slotKey !== null && connected &&
        leaseLeftHours !== null && leaseLeftHours > 0 &&
        leaseLeftHours <= thresholdHours && slotKey !== lastSlotKey;
}

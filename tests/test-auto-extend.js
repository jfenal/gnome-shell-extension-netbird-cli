// Run with: gjs -m tests/test-auto-extend.js
import System from 'system';
import {autoExtendDue, autoExtendLeadSeconds, preLockExtendDue, scheduledExtendDue} from '../shell/autoExtend.js';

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

const due = {
    enabled: true, connected: true, secondsLeft: 600, leadSeconds: 1800,
    deadline: 'D1', lastAttemptDeadline: null,
};

check('due within lead time', autoExtendDue(due), true);
check('not when disabled', autoExtendDue({...due, enabled: false}), false);
check('not when disconnected', autoExtendDue({...due, connected: false}), false);
check('not before lead time', autoExtendDue({...due, secondsLeft: 3600}), false);
check('not once expired', autoExtendDue({...due, secondsLeft: 0}), false);
check('not without a deadline', autoExtendDue({...due, secondsLeft: null}), false);
check('one attempt per deadline', autoExtendDue({...due, lastAttemptDeadline: 'D1'}), false);
check('a renewed deadline is due again', autoExtendDue({...due, deadline: 'D2', lastAttemptDeadline: 'D1'}), true);

check('lead time follows the warning setting', autoExtendLeadSeconds(30), 1800);
check('lead time when the warning is disabled', autoExtendLeadSeconds(0), 600);
check('lead time covers the poll interval', autoExtendLeadSeconds(10, 900), 1500);
check('lead time covers the poll interval when the warning is disabled', autoExtendLeadSeconds(0, 300), 900);

const preLock = {
    leadHours: 6, connected: true, secondsLeft: 4 * 3600,
    deadline: 'D1', lastAttemptDeadline: null,
};

check('pre-lock: due within the lead hours', preLockExtendDue(preLock), true);
check('pre-lock: not when the lead is 0 (disabled)', preLockExtendDue({...preLock, leadHours: 0}), false);
check('pre-lock: not when disconnected', preLockExtendDue({...preLock, connected: false}), false);
check('pre-lock: not beyond the lead hours', preLockExtendDue({...preLock, secondsLeft: 7 * 3600}), false);
check('pre-lock: not once expired', preLockExtendDue({...preLock, secondsLeft: 0}), false);
check('pre-lock: not without a deadline', preLockExtendDue({...preLock, secondsLeft: null}), false);
check('pre-lock: one attempt per deadline', preLockExtendDue({...preLock, lastAttemptDeadline: 'D1'}), false);
check('pre-lock: a renewed deadline is due again', preLockExtendDue({...preLock, deadline: 'D2', lastAttemptDeadline: 'D1'}), true);

const scheduled = {
    slotKey: '2026-12-20T23', lastSlotKey: null, connected: true,
    leaseLeftHours: 12, thresholdHours: 24,
};

check('scheduled: due in a slot with a low lease', scheduledExtendDue(scheduled), true);
check('scheduled: not outside a slot', scheduledExtendDue({...scheduled, slotKey: null}), false);
check('scheduled: not when disconnected', scheduledExtendDue({...scheduled, connected: false}), false);
check('scheduled: not when the lease is above the threshold', scheduledExtendDue({...scheduled, leaseLeftHours: 30}), false);
check('scheduled: renews right at the threshold', scheduledExtendDue({...scheduled, leaseLeftHours: 24}), true);
check('scheduled: not once the session expired', scheduledExtendDue({...scheduled, leaseLeftHours: 0}), false);
check('scheduled: not on a negative lease reading', scheduledExtendDue({...scheduled, leaseLeftHours: -1}), false);
check('scheduled: a threshold of 0 disables the slots', scheduledExtendDue({...scheduled, thresholdHours: 0}), false);
check('scheduled: not without lease data', scheduledExtendDue({...scheduled, leaseLeftHours: null}), false);
check('scheduled: one attempt per slot occurrence', scheduledExtendDue({...scheduled, lastSlotKey: '2026-12-20T23'}), false);
check('scheduled: a new slot is due again', scheduledExtendDue({...scheduled, slotKey: '2026-12-21T23', lastSlotKey: '2026-12-20T23'}), true);

if (failures) {
    print(`\n${failures} failure(s)`);
    System.exit(1);
}

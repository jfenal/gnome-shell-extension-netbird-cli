// Run with: gjs -m tests/test-auto-extend.js
import System from 'system';
import {autoExtendDue, autoExtendLeadSeconds, preLockExtendDue} from '../shell/autoExtend.js';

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

if (failures) {
    print(`\n${failures} failure(s)`);
    System.exit(1);
}

// Run with: gjs -m tests/test-unlock-actions.js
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

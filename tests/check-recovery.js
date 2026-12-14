// Offline design model.  No timers, processes, filesystem or service access.
// The one-use launch below is an assumption to validate before integration.
'use strict';
var assert = require('assert');

var restartDelay = 100; // C3 audiooutputd, milliseconds
var burst = 5;
var interval = 10000;
var baseline = ['/usr/lib/libsystrim.so.3'];
var gates = ['manualConsent', 'eligible', 'policyApproved', 'baselineHealthy',
    'endpointStable', 'environmentPreserved', 'independentRecovery', 'oneUseLaunch',
    'retryBudgetAvailable'];
var recoveryChecks = ['stockProcess', 'baselineEnvironment', 'noTrialFiles',
    'noTrialMapping', 'audioVerified'];

// Model immediate failures within one burst.  In the unsafe counterexample
// the trial remains configured until an external cleanup finishes.
function launchSequence(options) {
    var result = {starts: [], state: 'blocked', loaded: false, redirected: false};
    var now = 0;
    var pending = true;
    var recent = (options.priorStarts || []).slice();
    var cleanupAt = options.cleanupAt;
    while (result.starts.length <= burst) {
        recent = recent.filter(function (t) { return now - t < interval; });
        if (recent.length >= burst) {
            result.state = 'rateLimited';
            return result;
        }

        var trial = pending;
        if (options.counterexample) {
            trial = now < cleanupAt;
        }
        // Consume before any loader or application code could fail.
        pending = false;
        recent.push(now);
        result.starts.push({ms: now, preload: trial ? baseline.concat('fixture.so') : baseline.slice()});
        if (!trial) {
            // Stop at the first stock attempt.  No retries by the app.
            var verified = recoveryChecks.every(function (key) { return options[key] === true; });
            result.state = verified ? 'stockVerified' : 'recoveryUnverified';
            return result;
        }

        if (options.failure === 'crash' || options.failure === 'loaderExit') {
            // Only the modeled service manager performs an automatic retry.
            now += (options.failureAfter || 0) + restartDelay;
            continue;
        }
        if (options.failure === 'loadSkipped') {
            result.state = 'loadUnverified';
            return result;
        }
        result.loaded = true;
        if (options.failure === 'hang' || options.failure === 'openFailed') {
            result.state = 'recoveryRequired';
            return result;
        }
        result.redirected = options.redirectObserved === true;
        result.state = result.redirected ? 'routingObserved' : 'loadedOnly';
        if (options.endTrial) {
            // Revocation cannot unload an already mapped library.
            result.state = 'recoveryRequired';
        }
        return result;
    }
    throw new Error('Model exceeded the bounded launch sequence');
}

function trial(overrides) {
    var options = {};
    gates.forEach(function (key) { options[key] = true; });
    Object.keys(overrides).forEach(function (key) { options[key] = overrides[key]; });
    if (!gates.every(function (key) { return options[key] === true; })) {
        return {state: 'blocked', starts: [], loaded: false, redirected: false};
    }
    return launchSequence(options);
}

gates.forEach(function (key) {
    [false, undefined, 'true'].forEach(function (value) {
        var change = {};
        change[key] = value;
        var result = trial(change);
        assert.strictEqual(result.state, 'blocked');
        assert.deepStrictEqual(result.starts, []);
    });
});

// Even a cleanup deadline of half a second loses the race on this model.
var unsafe = launchSequence({counterexample: true, cleanupAt: 500, failure: 'crash'});
assert.strictEqual(unsafe.state, 'rateLimited');
assert.deepStrictEqual(unsafe.starts.map(function (s) { return s.ms; }), [0, 100, 200, 300, 400]);
assert.ok(unsafe.starts.every(function (s) { return s.preload.length === 2; }));

['crash', 'loaderExit'].forEach(function (failure) {
    var result = trial({failure: failure});
    assert.deepStrictEqual(result.starts, [
        {ms: 0, preload: ['/usr/lib/libsystrim.so.3', 'fixture.so']},
        {ms: 100, preload: ['/usr/lib/libsystrim.so.3']}
    ]);
    assert.strictEqual(result.state, 'recoveryUnverified');
    var verified = {failure: failure};
    recoveryChecks.forEach(function (key) { verified[key] = true; });
    assert.strictEqual(trial(verified).state, 'stockVerified');
    recoveryChecks.forEach(function (key) {
        verified[key] = false;
        assert.strictEqual(trial(verified).state, 'recoveryUnverified');
        verified[key] = true;
    });
});

var late = trial({failure: 'crash', failureAfter: 30000});
assert.deepStrictEqual(late.starts[1], {ms: 30100, preload: baseline});

// Simulate an unexpectedly stale budget check before launch.
var exhausted = trial({failure: 'crash', priorStarts: [-800, -600, -400, -200]});
assert.strictEqual(exhausted.state, 'rateLimited');
assert.strictEqual(exhausted.starts.length, 1);
assert.strictEqual(trial({failure: 'crash', priorStarts: [-11000]}).starts.length, 2);

var skipped = trial({failure: 'loadSkipped', redirectObserved: true});
assert.strictEqual(skipped.state, 'loadUnverified');
assert.strictEqual(skipped.redirected, false);
assert.strictEqual(trial({}).state, 'loadedOnly');
assert.strictEqual(trial({redirectObserved: true}).state, 'routingObserved');
['hang', 'openFailed'].forEach(function (failure) {
    var result = trial({failure: failure});
    assert.strictEqual(result.state, 'recoveryRequired');
    assert.strictEqual(result.starts.length, 1);
    assert.strictEqual(result.redirected, false);
});
['off', 'appLost', 'deviceChanged', 'timeout'].forEach(function (endTrial) {
    var result = trial({endTrial: endTrial, redirectObserved: true});
    assert.strictEqual(result.state, 'recoveryRequired');
    assert.strictEqual(result.loaded, true);
    assert.strictEqual(result.starts.length, 1);
});
console.log('Offline recovery model passed, including the repeated-preload counterexample');

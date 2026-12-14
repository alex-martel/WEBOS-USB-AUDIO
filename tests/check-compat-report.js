'use strict';
var assert = require('assert');
var fs = require('fs');
var path = require('path');
var report = require('../scripts/firmware-audit/compat-report');
var root = fs.mkdtempSync(path.join(require('os').tmpdir(), 'ua-report-'));
var count = 0;

function fixture(name) {
    return fs.readFileSync(path.join(__dirname, 'fixtures', name), 'utf8');
}

function blocked(result, reasons) {
    var d = result.detection;
    assert.strictEqual(d.eligible, false);
    assert.strictEqual(d.reason, reasons[0]);
    assert.deepStrictEqual(d.blockers, reasons);
    assert.strictEqual(d.enabled, false);
    assert.strictEqual(d.active, null);
    assert.strictEqual(d.redirected, null);
    count++;
}

var unresolved = ['serviceScopeUnknown', 'plugUnknown', 'preloadUnknown', 'runtimeUnknown',
    'libraryUnknown'];
var staticEvidence = {
    arm32SoftFloatHeaders: true, dependencyChain: true, openSymbols: true, missingAlsa09: [],
    plugEntryPoint: true, staticMatch: true
};
var reply = {returnValue: true, modelName: 'New model', privateField: 'omit'};
var snapshot = {
    platform: {model: reply.modelName, webos: '11.2.0-3711', firmware: '43.21.96'},
    cards: fixture('cards-usb'),
    streams: [{card: 2, id: 'Device', device: 0, text: fixture('compat/a7p')}]
};
var before = JSON.stringify(snapshot);
blocked(report.combine(snapshot, staticEvidence), unresolved);
assert.strictEqual(JSON.stringify(snapshot), before);
blocked(report.combine(snapshot, {staticMatch: false, errors: {libumi: 'abiMismatch'}}),
    ['abiUnsupported', 'serviceScopeUnknown', 'alsaSymbolsUnknown'].concat(unresolved.slice(1)));
blocked(report.combine(snapshot, {arm32SoftFloatHeaders: true, staticMatch: false,
    openSymbols: false, missingAlsa09: ['libumi import snd_pcm_open']}),
    ['serviceScopeUnknown', 'alsaSymbolsUnsupported'].concat(unresolved.slice(1)));
// The format setter is diagnostic only.  It is never hooked.
blocked(report.combine(snapshot, {arm32SoftFloatHeaders: true, staticMatch: false,
    openSymbols: true, missingAlsa09: ['libumi import snd_pcm_hw_params_set_format']}), unresolved);
snapshot.streams[0].text = fixture('stream0-usb');
blocked(report.combine(snapshot, staticEvidence),
    unresolved.slice(0, -1).concat(['nativeSupported', 'libraryUnknown']));
snapshot.collectionError = 'snapshotChanged';
blocked(report.combine(snapshot, staticEvidence),
    unresolved.slice(0, -1).concat(['snapshotChanged', 'libraryUnknown']));

try {
    assert.throws(function () { report('/'); }, /capture directory/);
    fs.mkdirSync(root + '/proc/asound/card2', {recursive: true});
    fs.mkdirSync(root + '/var/run/nyx', {recursive: true});
    fs.writeFileSync(root + '/proc/asound/cards', snapshot.cards);
    fs.writeFileSync(root + '/proc/asound/card2/id', 'Device\n');
    fs.writeFileSync(root + '/proc/asound/card2/stream0', fixture('compat/a7p'));
    fs.writeFileSync(root + '/var/run/nyx/os_info.json',
        '{"core_os_release":"11.2.0-3711","webos_manufacturing_version":"43.21.96"}');
    fs.writeFileSync(root + '/system-info.json', JSON.stringify(reply));
    var result = report(root);
    assert.deepStrictEqual(result.identity, snapshot.platform);
    assert.strictEqual(result.detection.device, 'conversionCandidate');
    assert.strictEqual(result.elf.errors.libumi, 'fileUnreadable');
    assert.strictEqual(JSON.stringify(result).indexOf('Synthetic headset'), -1);
    blocked(result, ['abiUnknown', 'serviceScopeUnknown', 'alsaSymbolsUnknown'].concat(unresolved.slice(1)));
    fs.mkdirSync(root + '/usr/lib', {recursive: true});
    fs.symlinkSync(__filename, root + '/usr/lib/libumi.so.1.0.0');
    assert.strictEqual(report(root).elf.errors.libumi, 'fileUnreadable');
    fs.writeFileSync(root + '/system-info.json', '{');
    assert.ok(report(root).detection.blockers.indexOf('platformUnknown') >= 0);
} finally {
    fs.rmSync(root, {recursive: true, force: true});
}
console.log(count + ' combined report scenarios passed');

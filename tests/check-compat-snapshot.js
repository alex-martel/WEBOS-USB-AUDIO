'use strict';
var assert = require('assert');
var fs = require('fs');
var path = require('path');
var collect = require('../compat-snapshot');
var detect = require('../compat');
var root = '/fake-tv';
var info = {returnValue: true, modelName: 'OLED65C3PUA'};
var card = '/proc/asound/card2/';
var cards = '/proc/asound/cards';
var os = '/var/run/nyx/os_info.json';
var count = 0;

function fixture(name) {
    return fs.readFileSync(path.join(__dirname, 'fixtures', name), 'utf8');
}

// Expose only read methods.  Arrays simulate a change between samples.
function run(expected, change) {
    var files = {}, names = ['id', 'pcm0p', 'stream0'];
    files[os] = '{"webos_release":"11.2.0","webos_build_id":"3711","core_os_release":"11.2.0-3711","webos_manufacturing_version":"43.21.96"}';
    files[cards] = fixture('cards-usb').replace('[Device', '[A7P');
    files[card + 'id'] = 'A7P\n';
    files[card + 'stream0'] = fixture('compat/a7p');
    if (change) { change(files, names); }
    var badPath = false;
    var snapshot = collect(root, info, {
        readFileSync: function (file, encoding) {
            var key = file.slice(root.length);
            if (file.indexOf(root + '/') !== 0 || encoding !== 'utf8' ||
                    [os, cards, card + 'id', card + 'stream0'].indexOf(key) < 0) { badPath = true; }
            if (!(key in files)) { throw new Error('unreadable'); }
            return Array.isArray(files[key]) ? files[key].shift() : files[key];
        },
        readdirSync: function (dir) {
            if (dir !== root + '/proc/asound/card2') { badPath = true; }
            return names;
        }
    });
    assert.strictEqual(badPath, false);
    var result = detect(snapshot);
    assert.strictEqual(result.device, expected);
    assert.strictEqual(result.eligible, false);
    assert.strictEqual(result.reason, 'abiUnknown');
    assert.strictEqual(result.enabled, false);
    assert.strictEqual(result.active, null);
    assert.strictEqual(result.redirected, null);
    count++;
    return snapshot;
}

assert.deepStrictEqual(run('conversionCandidate').platform, {
    model: info.modelName, webos: '11.2.0-3711', firmware: '43.21.96'
});
assert.strictEqual(run('noUsbDevice', function (files) {
    files[cards] = fixture('cards-none');
    files[os] = '{"webos_release":"11.2.0"}';
}).platform.webos, '11.2.0');
// C3-shaped synthetic variant.  Keep the stereo capture fixture as a harder control.
run('conversionCandidate', function (files) {
    files[card + 'stream0'] = [
        'Playback:', '  Status: Stop', '  Interface 2', '    Altset 1',
        '    Format: S24_3LE', '    Channels: 2', '    Rates: 48000', '    Channel map: FL FR',
        'Capture:', '  Status: Stop', '  Interface 1', '    Altset 1',
        '    Format: S16_LE', '    Channels: 1', '    Rates: 48000', '    Channel map: MONO'
    ].join('\n');
});
run('nativeSupported', function (files) { files[card + 'stream0'] = fixture('stream0-usb'); });
run('noUsbDevice', function (files) { files[cards] = fixture('cards-none'); });
run('multipleUsbCards', function (files) { files[cards] += ' 3 [DAC]: USB-Audio - DAC\n'; });
run('multipleStreams', function (files, names) { names.push('stream1'); });
run('streamsUnknown', function (files, names) { names.pop(); });
run('deviceUnsupported', function (files, names) { names[2] = 'stream1'; });
run('identityMismatch', function (files) { files[card + 'id'] = 'DAC'; });
[cards, card + 'id', card + 'stream0'].forEach(function (key) {
    run('snapshotUnreadable', function (files) { delete files[key]; });
    run('snapshotChanged', function (files) { files[key] = [files[key], 'changed']; });
});
assert.deepStrictEqual(run('conversionCandidate', function (files) {
    files[os] = '{';
}).platform, {model: info.modelName});
[undefined, '', '/', '/tmp/..'].forEach(function (dir) {
    assert.throws(function () { collect(dir); }, /fake TV root/);
});
// Exercise the actual fs adapter against an isolated tree.  No mock I/O here.
var temp = fs.mkdtempSync(path.join(require('os').tmpdir(), 'ua-snapshot-'));
try {
    fs.mkdirSync(temp + card, {recursive: true});
    fs.writeFileSync(temp + cards, fixture('cards-usb'));
    fs.writeFileSync(temp + card + 'id', 'Device\n');
    fs.writeFileSync(temp + card + 'stream0', fixture('stream0-usb'));
    function contents() {
        return fs.readdirSync(temp, {recursive: true}).sort().map(function (name) {
            var file = path.join(temp, name);
            return [name, fs.statSync(file).isFile() ? fs.readFileSync(file, 'utf8') : null];
        });
    }
    var before = contents();
    var sample = collect(temp, {returnValue: false, modelName: 'ignored'});
    assert.deepStrictEqual(contents(), before);
    assert.deepStrictEqual(sample.platform, {});
    assert.strictEqual(detect(sample).device, 'nativeSupported');
    assert.strictEqual(detect(sample).eligible, false);
    count++;
    fs.symlinkSync('/', temp + '/alias');
    assert.throws(function () { collect(temp + '/alias'); }, /capture directory/);
    count++;
    fs.unlinkSync(temp + cards);
    fs.symlinkSync(__filename, temp + cards);
    assert.strictEqual(collect(temp).collectionError, 'snapshotUnreadable');
    count++;
    fs.mkdirSync(temp + '/nested');
    fs.symlinkSync(temp + '/proc', temp + '/nested/proc');
    assert.throws(function () { collect.capture(temp + '/nested').readdirSync(temp + '/nested/proc'); });
    count++;
} finally {
    fs.rmSync(temp, {recursive: true, force: true});
}
console.log(count + ' snapshot scenarios passed');

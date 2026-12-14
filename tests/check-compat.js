'use strict';
var assert = require('assert');
var fs = require('fs');
var detect = require('../compat');
var count = 0;

function fixture(name) {
    return fs.readFileSync(__dirname + '/fixtures/' + name, 'utf8');
}

function snapshot() {
    return {
        platform: {
            model: 'OLED65C3PUA', firmware: '43.21.96', webos: '11.2.0-3711',
            abi: true, serviceScope: true, alsaSymbols: true, plug: true, preload: true, runtime: true
        },
        library: 'verified',
        cards: fixture('cards-usb').replace('[Device', '[A7P'),
        streams: [{card: 2, id: 'A7P', device: 0, text: fixture('stream0-usb').replace('S16_LE', 'S24_3LE')}]
    };
}

function check(reason, change, platform, device) {
    var s = snapshot();
    if (change) { change(s, s.streams[0]); }
    var before = JSON.stringify(s);
    var result = detect(s);
    assert.strictEqual(result.trial, reason === null ? 'experimental' : null);
    assert.strictEqual(result.reason, reason);
    assert.strictEqual(result.recommended, result.device === 'conversionCandidate');
    assert.strictEqual(result.eligible, reason === null);
    assert.strictEqual(result.blockers[0] || null, reason);
    if (reason === null) { assert.deepStrictEqual(result.blockers, []); }
    assert.strictEqual(result.enabled, false);
    assert.strictEqual(result.active, null);
    assert.strictEqual(result.redirected, null);
    if (platform) { assert.strictEqual(result.platform, platform); }
    if (device) { assert.strictEqual(result.device, device); }
    assert.strictEqual(JSON.stringify(s), before);
    count++;
}

assert.strictEqual(detect().eligible, false);
check(null, function (s) {
    s.enabled = s.active = s.redirected = true;
}, 'prototypeOnly', 'conversionCandidate');
check('nativeSupported', function (s, stream) { stream.text = fixture('stream0-usb'); });
check(null, function (s, stream) {
    // A complete 16-bit stereo tuple on capture must not veto playback.
    stream.text = stream.text.replace('Channels: 1', 'Channels: 2');
});
// Any playback S16_LE excludes a trial, even when only S32_LE fits the reference.
check('s16Advertised', function (s, stream) { stream.text = fixture('compat/mixed'); });
check('s16Advertised', function (s, stream) {
    stream.text = fixture('compat/mixed').replace('S16_LE', 'S32_LE');
});
check('s16Advertised', function (s, stream) {
    stream.text = fixture('compat/dac-dsd').replace('SPECIAL DSD_U32_BE', 'S16_LE').replace('44100, 48000\n','176400\n');
});
// Without S16_LE, still require one complete conversion tuple.
check('noSupportedTuple', function (s, stream) {
    stream.text = fixture('compat/mixed').replace(/S16_LE/g, 'S24_3LE').replace('S32_LE', 'DSD_U32_BE');
});
check('capabilitiesUnknown', function (s, stream) {
    stream.text = fixture('compat/mixed').replace('Channels: 1', 'Channels: invalid');
});
check('nativeSupported', function (s, stream) {
    stream.text = fixture('compat/mixed').replace('44100', '44100, 48000');
});
check(null, function (s, stream) {
    // Hypothetical passing platform checks.  The B6 report does not provide them.
    s.platform.model = 'OLED65B6EUA';
    s.cards = s.cards.replace('A7P', 'DAC');
    stream.id = 'DAC';
    stream.text = fixture('compat/dac-dsd');
}, 'untested', 'conversionCandidate');
check('serviceScopeUnknown', function (s, stream) {
    s.platform.model = 'OLED65B6EUA';
    delete s.platform.serviceScope;
    stream.text = fixture('compat/dac-dsd');
}, 'serviceScopeUnknown', 'conversionCandidate');
check(null, function (s) { s.platform.firmware = 'other'; }, 'untested');
check(null, function (s) { s.platform.model = 'New model'; }, 'untested');
check('libraryInvalid', function (s) {
    s.platform.model = 'New model';
    s.library = 'invalid';
}, 'untested');
check('nativeSupported', function (s, stream) {
    s.platform.model = 'New model';
    stream.text = fixture('stream0-usb');
}, 'untested');
check('preloadUnknown', function (s) {
    s.platform.model = 'New model';
    delete s.platform.preload;
});
check('platformUnknown', function (s) { delete s.platform.model; });
['abi', 'serviceScope', 'alsaSymbols', 'plug', 'preload', 'runtime'].forEach(function (key) {
    check(key + 'Unsupported', function (s) { s.platform[key] = false; });
    check(key + 'Unknown', function (s) { s.platform[key] = 'true'; });
});
['missing', 'invalid', undefined].forEach(function (value, i) {
    check(['libraryMissing', 'libraryInvalid', 'libraryUnknown'][i], function (s) { s.library = value; });
});
// Recommendations are independent of permission to load a library.
var candidate = snapshot();
candidate.library = 'missing';
assert.strictEqual(detect(candidate).recommended, true);
assert.strictEqual(detect(candidate).eligible, false);
check('noUsbDevice', function (s) { s.cards = fixture('cards-none'); });
check('cardsUnknown', function (s) { s.cards = ''; });
check('cardsUnknown', function (s) { s.cards += 'bad [broken]: USB-Audio - device'; });
check('multipleUsbCards', function (s) { s.cards += ' 3 [Other]: USB-Audio - Other\n'; });
check('streamsUnknown', function (s) { s.streams = []; });
check('multipleStreams', function (s, stream) { s.streams.push(stream); });
check('identityMismatch', function (s, stream) { stream.id = 'Other'; });
check('identityMismatch', function (s, stream) { stream.card = 3; });
check('deviceUnsupported', function (s, stream) { stream.device = 1; });
check('noPlayback', function (s, stream) { stream.text = 'Capture:\n'; });
['', null, 'Playback:\n', 'Playback:\n  Format: S24_3LE'].forEach(function (text) {
    check('capabilitiesUnknown', function (s, stream) { stream.text = text; });
});
['Rates: 44100 - 96000 (continuous)', 'Rates: 48000junk', 'Rates: 48000\nRates: 96000',
    'Rates: 48000\nInterface 2', 'Rates: 48000\nAltset 2', 'Rates: 48000\nAltset broken', ''].forEach(function (line) {
    check('capabilitiesUnknown', function (s, stream) { stream.text = stream.text.replace('Rates: 48000', line); });
});
['DSD_U32_BE', 'SPECIAL DSD_U32_BE', 'S16_BE', 'SPECIAL S32_LE'].forEach(function (format, i) {
    check(i >= 2 ? 'capabilitiesUnknown' : 'noSupportedTuple', function (s, stream) {
        stream.text = stream.text.replace('S24_3LE', format);
    });
});
check('noSupportedTuple', function (s, stream) { stream.text = stream.text.replace('Rates: 48000', 'Rates: 480000'); });
check('noSupportedTuple', function (s, stream) { stream.text = stream.text.replace('Channels: 2', 'Channels: 6'); });
check('capabilitiesUnknown', function (s, stream) { stream.text = stream.text.replace('Interface 1', ''); });
check('capabilitiesUnknown', function (s, stream) { stream.text = fixture('compat/mixed').replace('Altset 2', 'Altset 1'); });
check('nativeSupported', function (s, stream) {
    stream.text = fixture('compat/mixed').replace('S32_LE', 'S16_LE').trim();
});
console.log(count + ' compatibility scenarios passed');

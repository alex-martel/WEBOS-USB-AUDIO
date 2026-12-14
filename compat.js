// Offline ES5 evaluator.  The caller supplies one complete, consistent snapshot.
// No TV probes, filesystem access, settings or activation.
'use strict';
var playback = require('./ua').playback;

function platformStatus(p, blockers) {
    var checks = ['abi', 'serviceScope', 'alsaSymbols', 'plug', 'preload', 'runtime'];
    var i, key;
    for (i = 0; i < checks.length; i++) {
        key = checks[i];
        if (p[key] !== true) {
            blockers.push(key + (p[key] === false ? 'Unsupported' : 'Unknown'));
        }
    }
    if (![p.model, p.firmware, p.webos].every(function (value) {
        return typeof value === 'string' && value.trim() !== '';
    })) { blockers.push('platformUnknown'); }
    if (blockers.length) { return blockers[0]; }
    // Prior hardware evidence is informational.  Both labels use the same gates.
    if (p.model === 'OLED65C3PUA' && p.firmware === '43.21.96' &&
            p.webos === '11.2.0-3711') {
        return 'prototypeOnly';
    }
    return 'untested';
}

function usbCards(text) {
    var cards = [];
    if (typeof text !== 'string') { return null; }
    text.split('\n').forEach(function (line) {
        var match = /^\s*([0-9]+)\s+\[([^\]]+)\]:\s+USB-Audio\s+-/.exec(line);
        if (match) { cards.push({card: Number(match[1]), id: match[2].trim()}); }
    });
    if ((text.match(/\]:\s*USB-Audio\b/g) || []).length !== cards.length) {
        return null;
    }
    return cards;
}

function deviceStatus(snapshot) {
    if (snapshot.collectionError !== undefined) {
        return snapshot.collectionError === 'snapshotChanged' ? 'snapshotChanged' : 'snapshotUnreadable';
    }
    var cards = usbCards(snapshot.cards), stream;
    if (!cards) { return 'cardsUnknown'; }
    if (!cards.length) {
        return /\]:\s+\S+\s+-|--- no soundcards ---/.test(snapshot.cards) ?
            'noUsbDevice' : 'cardsUnknown';
    }
    if (cards.length !== 1) { return 'multipleUsbCards'; }
    if (!Array.isArray(snapshot.streams) || !snapshot.streams.length) { return 'streamsUnknown'; }
    if (snapshot.streams.length !== 1) { return 'multipleStreams'; }
    stream = snapshot.streams[0];
    if (!stream || !cards[0].id || stream.card !== cards[0].card || stream.id !== cards[0].id) {
        return 'identityMismatch';
    }
    if (stream.device !== 0) { return 'deviceUnsupported'; }
    if (typeof stream.text !== 'string') { return 'capabilitiesUnknown'; }
    return playback(stream.text);
}

module.exports = function detect(snapshot) {
    snapshot = snapshot || {};
    var blockers = [];
    var platform = platformStatus(snapshot.platform || {}, blockers);
    var device = deviceStatus(snapshot);
    if (device !== 'conversionCandidate') { blockers.push(device); }
    if (snapshot.library !== 'verified') {
        blockers.push(snapshot.library === 'missing' ? 'libraryMissing' :
            snapshot.library === 'invalid' ? 'libraryInvalid' : 'libraryUnknown');
    }
    return {
        platform: platform,
        device: device,
        // Compare with the C3 baseline, without claiming to know LG's request.
        recommended: device === 'conversionCandidate',
        eligible: blockers.length === 0,
        trial: blockers.length ? null : 'experimental',
        reason: blockers[0] || null,
        blockers: blockers,
        enabled: false,
        active: null,
        redirected: null
    };
};

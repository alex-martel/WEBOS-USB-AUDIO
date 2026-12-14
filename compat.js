// Offline ES5 evaluator.  The caller supplies one complete, consistent snapshot.
// No TV probes, filesystem access, settings or activation.
'use strict';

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

// Only discrete rates are understood.  Never infer support across altsets.
function playback(text) {
    var lines = text.split(/\r?\n/), active = false, seen = false;
    var iface = null, altCount = 0, settings = {};
    var alt, count = 0, s16 = false, native = false, convert = false, invalid = false;

    function finish() {
        if (!alt) { return; }
        // Upstream excludes any S16_LE playback.  Validate the full tuple separately.
        if (alt.format === 'S16_LE') { s16 = true; }
        if (!/^(S16_LE|S24_3LE|S32_LE|DSD_U32_BE)$/.test(alt.format) ||
                !/^[1-9][0-9]*$/.test(alt.channels) ||
                !/^[1-9][0-9]*(,\s*[1-9][0-9]*)*$/.test(alt.rates)) {
            invalid = true;
        } else if (alt.channels === '2' && alt.rates.split(/,\s*/).indexOf('48000') !== -1) {
            if (alt.format === 'S16_LE') { native = true; }
            if (alt.format === 'S24_3LE' || alt.format === 'S32_LE') { convert = true; }
        }
        alt = null;
    }

    lines.forEach(function (raw) {
        var line = raw.trim(), field, key;
        if (line === 'Playback:' || line === 'Capture:') {
            finish();
            if (iface && !altCount) { invalid = true; }
            iface = null;
            active = line === 'Playback:';
            if (active && seen) { invalid = true; }
            if (active) { seen = true; }
        } else if (active) {
            if (/^Interface [0-9]+$/.test(line)) {
                finish();
                if (iface && !altCount) { invalid = true; }
                iface = line;
                altCount = 0;
            } else if (/^Altset [0-9]+$/.test(line)) {
                finish();
                if (!iface || settings[iface + line]) { invalid = true; }
                settings[iface + line] = true;
                altCount++;
                alt = {};
                count++;
            } else if (/^(Altset|Interface)\b/.test(line) && !/^(Altset|Interface) = [0-9]+$/.test(line)) {
                invalid = true;
            } else if (/^(Format|Channels|Rates)\b/.test(line)) {
                field = /^(Format|Channels|Rates):\s*(.+)$/.exec(line);
                if (!alt || !field) { invalid = true; return; }
                key = field[1].toLowerCase();
                if (alt[key] !== undefined) { invalid = true; }
                alt[key] = field[2];
            }
        }
    });
    finish();
    if (invalid || (iface && !altCount)) { return 'capabilitiesUnknown'; }
    if (native) { return 'nativeSupported'; }
    if (s16) { return 's16Advertised'; }
    if (convert) { return 'conversionCandidate'; }
    if (!seen && lines.some(function (line) { return line.trim() === 'Capture:'; })) {
        return 'noPlayback';
    }
    return count ? 'noSupportedTuple' : 'capabilitiesUnknown';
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

module.exports.usbCards = usbCards;

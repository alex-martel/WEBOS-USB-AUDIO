// Offline only.  Read a trusted fake TV tree, never default to the host root.
'use strict';
var fs = require('fs');
var path = require('path');
var usbCards = require('./compat').usbCards;

// For static captures only.  Resolve directory links as well as leaf links.
function capture(root) {
    var base = fs.realpathSync(root);
    if (base === '/' || !fs.statSync(base).isDirectory()) {
        throw new Error('A capture directory is required');
    }
    function resolve(name, directory) {
        var file = fs.realpathSync(name);
        if (file.indexOf(base + path.sep) !== 0 ||
                !(directory ? fs.statSync(file).isDirectory() : fs.statSync(file).isFile())) {
            throw new Error('Invalid capture path');
        }
        return file;
    }
    return {
        file: resolve,
        readFileSync: function (name) { return fs.readFileSync(resolve(name), 'utf8'); },
        readdirSync: function (name) { return fs.readdirSync(resolve(name, true)); }
    };
}

function sample(io, asound) {
    var cards = io.readFileSync(asound + '/cards', 'utf8');
    var usb = usbCards(cards);
    var result = {cards: cards, streams: []};
    if (!usb || usb.length !== 1) { return result; }

    var card = usb[0].card;
    var dir = asound + '/card' + card;
    var id = io.readFileSync(dir + '/id', 'utf8').trim();
    var names = io.readdirSync(dir).filter(function (name) {
        return /^stream[0-9]+$/.test(name);
    }).sort();
    result.streams = names.map(function (name) {
        var device = Number(name.slice(6));
        return {
            card: card, id: id, device: device,
            text: names.length === 1 && device === 0 && id === usb[0].id ?
                io.readFileSync(dir + '/' + name, 'utf8') : null
        };
    });
    return result;
}

module.exports = function collect(root, systemInfo, io) {
    if (typeof root !== 'string' || !root || path.resolve(root) === '/') {
        throw new Error('A fake TV root is required');
    }
    io = io || capture(root);
    var asound = root + '/proc/asound';
    var osInfo = root + '/var/run/nyx/os_info.json';
    var platform = {}, info, first, second;
    if (systemInfo && systemInfo.returnValue === true && typeof systemInfo.modelName === 'string') {
        platform.model = systemInfo.modelName;
    }
    try {
        info = JSON.parse(io.readFileSync(osInfo, 'utf8'));
        // The C3 reports the full release and build together in core_os_release.
        if (typeof info.core_os_release === 'string' && info.core_os_release.trim()) {
            platform.webos = info.core_os_release;
        } else if (typeof info.webos_release === 'string') {
            platform.webos = info.webos_release;
        }
        if (typeof info.webos_manufacturing_version === 'string') {
            platform.firmware = info.webos_manufacturing_version;
        }
    } catch (ignore) { /* Missing version evidence stays unknown. */ }

    // A changed listing, ID or stream can indicate unplug or renumbering.
    // Discard both samples on any inconsistency.  No retries or cached data.
    try {
        first = sample(io, asound);
        second = sample(io, asound);
        if (JSON.stringify(first) === JSON.stringify(second)) {
            first.platform = platform;
            return first;
        }
    } catch (ignore) {
        return {platform: platform, collectionError: 'snapshotUnreadable'};
    }
    return {platform: platform, collectionError: 'snapshotChanged'};
};

module.exports.capture = capture;

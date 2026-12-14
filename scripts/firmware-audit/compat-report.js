// Development host only.  One trusted, offline capture per directory.
'use strict';
var collect = require('../../compat-snapshot');
var detect = require('../../compat');
var elf = require('./audio-elf');

function report(root) {
    var info = {};
    var io = collect.capture(root);
    function inspect(name, executable) {
        try { return elf.inspect(io.file(name), executable); }
        catch (ignore) { return {error: 'fileUnreadable'}; }
    }
    try {
        info = JSON.parse(io.readFileSync(root + '/system-info.json', 'utf8'));
    } catch (ignore) { /* Missing model information remains unknown. */ }

    var snapshot = collect(root, info, io);
    var files = elf.assess(
        inspect(root + '/usr/sbin/audiooutputd', true),
        inspect(root + '/usr/lib/libumi.so.1.0.0', false),
        inspect(root + '/usr/lib/libasound.so.2.0.0', false)
    );
    return combine(snapshot, files);
}

function combine(snapshot, files) {
    var identity = snapshot.platform;
    // Only transfer evidence the inspector actually establishes.  The
    // dependency chain and plug symbol cannot prove how LG uses ALSA.
    var platform = {
        model: identity.model, webos: identity.webos, firmware: identity.firmware
    };
    if (files.arm32SoftFloatHeaders === true) {
        platform.abi = true;
        // Only the open symbol is relevant to the proposed hook.
        platform.alsaSymbols = files.openSymbols;
    } else if (Object.keys(files.errors).some(function (key) {
        return files.errors[key] === 'abiMismatch';
    })) {
        platform.abi = false;
    }
    var detection = detect({
        platform: platform, cards: snapshot.cards, streams: snapshot.streams,
        collectionError: snapshot.collectionError
    });
    return {identity: identity, elf: files, detection: detection};
}

module.exports = report;
module.exports.combine = combine;

if (require.main === module) {
    if (process.argv.length !== 3) {
        console.error('Usage: node compat-report.js CAPTURE_DIRECTORY');
        process.exitCode = 2;
    } else {
        try {
            console.log(JSON.stringify(report(process.argv[2]), null, 2));
        } catch (err) {
            console.error(err.message);
            process.exitCode = 2;
        }
    }
}

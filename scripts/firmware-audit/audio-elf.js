// Development host only.  Inspect local files with objdump, never ldd or dlopen.
'use strict';
var fs = require('fs');
var path = require('path');
var execFileSync = require('child_process').execFileSync;

function header(bytes, executable) {
    if (!Buffer.isBuffer(bytes) || bytes.length < 52 || bytes.readUInt32LE(0) !== 0x464c457f) {
        return 'invalidHeader';
    }
    if (bytes[4] !== 1 || bytes[5] !== 1 || bytes.readUInt16LE(18) !== 40 ||
            bytes.readUInt32LE(36) !== 0x05000200) { return 'abiMismatch'; }
    // Limit this profile to ELF32 ARM EABI5 soft-float PIE and shared objects.
    var start = bytes.readUInt32LE(28), count = bytes.readUInt16LE(44);
    if (bytes[6] !== 1 || bytes.readUInt32LE(20) !== 1 || bytes.readUInt16LE(16) !== 3 ||
            bytes.readUInt16LE(40) !== 52 || bytes.readUInt16LE(42) !== 32 ||
            start < 52 || !count || start + 32 * count > bytes.length) { return 'invalidHeader'; }
    var load = false, dynamic = false, interp = false;
    for (var i = 0; i < count; i++) {
        var pos = start + 32 * i;
        var type = bytes.readUInt32LE(pos), offset = bytes.readUInt32LE(pos + 4);
        var size = bytes.readUInt32LE(pos + 16);
        if (offset + size > bytes.length) { return 'truncatedSegment'; }
        if (type === 1 && size && (bytes.readUInt32LE(pos + 24) & 1)) { load = true; }
        if (type === 2 && size) { dynamic = true; }
        if (type === 3) {
            if (!executable || interp || bytes.toString('latin1', offset, offset + size) !== '/usr/lib/ld-linux.so.3\0') {
                return 'interpreterMismatch';
            }
            interp = true;
        }
    }
    if (executable && !interp) { return 'interpreterMissing'; }
    return load && dynamic ? null : 'missingSegments';
}

function inspect(file, executable) {
    try {
        var filename = path.resolve(file);
        var error = header(fs.readFileSync(filename), executable);
        if (error) { return {error: error}; }
        var dump = execFileSync('objdump', ['-p', '-T', filename], {
            encoding: 'utf8', maxBuffer: 8 * 1024 * 1024, stdio: ['ignore', 'pipe', 'pipe']
        });
        if (!/DYNAMIC SYMBOL TABLE:/.test(dump)) { return {error: 'symbolsUnreadable'}; }
        return {dump: dump};
    } catch (err) {
        return {error: err.syscall === 'open' ? 'fileUnreadable' : 'inspectionFailed'};
    }
}

function hasFunction(dump, name, imported) {
    return dump.split('DYNAMIC SYMBOL TABLE:').pop().split('\n').some(function (line) {
        var f = line.trim().split(/\s+/);
        if (f.pop() !== name || f.pop() !== (imported ? '(ALSA_0.9)' : 'ALSA_0.9')) { return false; }
        if (!/^[0-9a-f]+$/i.test(f.pop())) { return false; } // symbol size
        var section = f.pop();
        if (f.pop() !== 'DF') { return false; }
        return imported ? section === '*UND*' && f.length === 1 :
            section === '.text' && f.length === 2 && f[1] === 'g';
    });
}

function assess(output, umi, alsa) {
    var errors = {};
    if (output.error) { errors.audiooutputd = output.error; }
    if (umi.error) { errors.libumi = umi.error; }
    if (alsa.error) { errors.libasound = alsa.error; }
    if (Object.keys(errors).length) { return {errors: errors, staticMatch: false}; }

    var chain = /^\s*NEEDED\s+libumi\.so\.1\s*$/m.test(output.dump) &&
        /^\s*SONAME\s+libumi\.so\.1\s*$/m.test(umi.dump) &&
        /^\s*NEEDED\s+libasound\.so\.2\s*$/m.test(umi.dump) &&
        /^\s*SONAME\s+libasound\.so\.2\s*$/m.test(alsa.dump);
    var missing = [];
    ['snd_pcm_open', 'snd_pcm_hw_params_set_format'].forEach(function (name) {
        if (!hasFunction(umi.dump, name, true)) { missing.push('libumi import ' + name); }
        if (!hasFunction(alsa.dump, name, false)) { missing.push('libasound export ' + name); }
    });
    var plug = hasFunction(alsa.dump, '_snd_pcm_plug_open', false);
    return {
        arm32SoftFloatHeaders: true,
        dependencyChain: chain,
        openSymbols: hasFunction(umi.dump, 'snd_pcm_open', true) &&
            hasFunction(alsa.dump, 'snd_pcm_open', false),
        missingAlsa09: missing,
        plugEntryPoint: plug,
        staticMatch: chain && !missing.length && plug
    };
}

module.exports = {header: header, assess: assess, inspect: inspect};

if (require.main === module) {
    if (process.argv.length !== 5) {
        console.error('Usage: node audio-elf.js AUDIOOUTPUTD LIBUMI LIBASOUND');
        process.exitCode = 2;
    } else {
        var report = assess(inspect(process.argv[2], true), inspect(process.argv[3], false),
            inspect(process.argv[4], false));
        console.log(JSON.stringify(report, null, 2));
        if (!report.staticMatch) { process.exitCode = 1; }
    }
}

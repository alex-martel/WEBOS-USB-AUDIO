// Synthetic ELF headers and objdump records only.  No firmware required.
'use strict';
var assert = require('assert');
var audit = require('../scripts/firmware-audit/audio-elf');
var count = 0;

function equal(actual, expected) {
    assert.deepStrictEqual(actual, expected);
    count++;
}

function image(executable) {
    var b = Buffer.alloc(180);
    b.writeUInt32LE(0x464c457f, 0);
    b[4] = b[5] = b[6] = 1;
    b.writeUInt16LE(3, 16);
    b.writeUInt16LE(40, 18);
    b.writeUInt32LE(1, 20);
    b.writeUInt32LE(52, 28);
    b.writeUInt32LE(0x05000200, 36);
    b.writeUInt16LE(52, 40);
    b.writeUInt16LE(32, 42);
    b.writeUInt16LE(executable ? 3 : 2, 44);
    b.writeUInt32LE(1, 52);
    b.writeUInt32LE(180, 68);
    b.writeUInt32LE(5, 76);
    b.writeUInt32LE(2, 84);
    b.writeUInt32LE(16, 100);
    if (executable) {
        b.writeUInt32LE(3, 116);
        b.writeUInt32LE(148, 120);
        b.writeUInt32LE(23, 132);
        b.write('/usr/lib/ld-linux.so.3', 148);
    }
    return b;
}

equal(audit.header(image(true), true), null);
equal(audit.header(image(false), false), null);
equal(audit.header(image(false), true), 'interpreterMissing');
equal(audit.header(image(true), false), 'interpreterMismatch');
equal(audit.header(Buffer.alloc(10), true), 'invalidHeader');
equal(audit.header(image(true).slice(0, 160), true), 'truncatedSegment');
[[0, 0, 'invalidHeader'], [4, 2, 'abiMismatch'], [5, 2, 'abiMismatch'],
    [18, 62, 'abiMismatch'], [37, 4, 'abiMismatch'], [39, 4, 'abiMismatch'],
    [42, 0, 'invalidHeader'], [44, 255, 'invalidHeader'], [84, 0, 'missingSegments'],
    [148, 0, 'interpreterMismatch']].forEach(function (test) {
    var b = image(true);
    b[test[0]] = test[1];
    equal(audit.header(b, true), test[2]);
});
equal(audit.inspect(__filename, false).error, 'invalidHeader');
equal(audit.inspect(__filename + '.absent', true).error, 'fileUnreadable');

var output = '  NEEDED   libumi.so.1\nDYNAMIC SYMBOL TABLE:\n';
var umi = ' SONAME libumi.so.1\n NEEDED libasound.so.2\nDYNAMIC SYMBOL TABLE:\n';
var alsa = ' SONAME libasound.so.2\nDYNAMIC SYMBOL TABLE:\n';
['snd_pcm_open', 'snd_pcm_hw_params_set_format'].forEach(function (name) {
    umi += '00000000      DF *UND* 00000000 (ALSA_0.9) ' + name + '\n';
    alsa += '00000010 g DF .text 00000008 ALSA_0.9 ' + name + '\n';
});
alsa += '00000020 g DF .text 00000008 ALSA_0.9 _snd_pcm_plug_open\n';
function match(a, b, c) {
    return audit.assess({dump: a}, {dump: b}, {dump: c});
}
equal(match(output, umi, alsa).staticMatch, true);
equal(match(output, umi.replace('snd_pcm_open', 'other'), alsa).openSymbols, false);
equal(match(output, umi.replace('snd_pcm_hw_params_set_format', 'other'), alsa).openSymbols, true);
equal(match(output.replace('.1', '.10'), umi, alsa).staticMatch, false);
equal(match(output, umi.replace('NEEDED', 'SONAME'), alsa).dependencyChain, false);
equal(match(output, umi, alsa.replace('libasound.so.2', 'libasound.so.3')).staticMatch, false);
equal(match(output, umi.replace('ALSA_0.9', 'ALSA_1.0'), alsa).missingAlsa09, ['libumi import snd_pcm_open']);
equal(match(output, umi, alsa.replace('ALSA_0.9', '(ALSA_0.9)')).missingAlsa09, ['libasound export snd_pcm_open']);
equal(match(output, umi, alsa.replace('g DF', 'g DO')).staticMatch, false);
equal(match(output, umi.replace('*UND*', '.text'), alsa).staticMatch, false);
equal(match(output, umi, alsa.replace('snd_pcm_open', 'snd_pcm_open_extra')).staticMatch, false);
equal(match(output, umi, alsa.replace('_snd_pcm_plug_open', 'snd_pcm_plug_open')).staticMatch, false);
equal(audit.assess({error: 'fileUnreadable'}, {dump: umi}, {dump: alsa}).staticMatch, false);
console.log(count + ' offline ELF checks passed');

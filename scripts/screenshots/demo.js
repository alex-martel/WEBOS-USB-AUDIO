// The TV app's demo: fake TVs for screenshots.  Pick one with ?tv=NAME.
(function () {
var now = Math.round(Date.now() / 1000);
function tv(o) {
    var base = { version: '1.0.0', state: 'on', supported: true, fails: [], flagLive: true, flagStock: false,
        owners: ['org.ohmybahgosh.usbaudio'], added: true, hook: true, override: 'none', kernel: 'ready',
        soundOutput: 'tv_speaker_external_arc', usbOutput: false, prevOutput: 'tv_speaker_external_arc',
        device: { present: false, card: '', name: '', channels: '', rates: '', playing: false },
        lastApply: { time: now - 7400, result: 'on (saved copy: cleaned)' }, webos: '10.3.1', firmware: '33.31.68',
        output: 'lg', outputChoice: '', lgSupported: true,
        copy: { supported: true, fails: [], running: false, state: '', feed: '0,13', feedFound: false, feeds: ['0,13 o22 Capture 13', '0,10 o22 Capture 10'],
            engine: 'auto', format: 'S16_LE', delay: 100, volume: null, volumeControl: false, volumeCap: 100 } };
    for (var k in o) { base[k] = o[k]; }
    return base;
}
var headset = { present: true, card: '2', name: 'USB Audio Device', channels: '2', rates: '48000', playing: true };
var TVS = {
    off: tv({ state: 'off', flagLive: false, owners: [], added: false, hook: false, lastApply: { time: 0, result: '' } }),
    on: tv({}),
    playing: tv({ soundOutput: 'usb_speaker', usbOutput: true, device: headset }),
    plugged: tv({ device: { present: true, card: '2', name: 'Schiit Modi+', channels: '2', rates: '44100, 48000, 96000, 192000', playing: false } }),
    shared: tv({ owners: ['org.ohmybahgosh.usbaudio', 'app.tivibro.tv'], soundOutput: 'usb_speaker', usbOutput: true, device: headset }),
    flex: tv({ state: 'lg', flagStock: true, owners: [], added: false, hook: false, lastApply: { time: 0, result: '' } }),
    // A G4 on webOS 26: LG's own USB audio module, not loaded until "on"
    module: tv({ state: 'off', flagLive: false, owners: [], added: false, hook: false, kernel: 'module', lastApply: { time: 0, result: '' }, webos: '11.0.1', firmware: '03.10.05' }),
    // A webOS 6 TV: no LG USB output, speakers + USB copying to a DAC
    copy: tv({ output: 'copy', lgSupported: false, owners: ['org.ohmybahgosh.usbaudio'], added: false, soundOutput: 'tv_speaker', prevOutput: '',
        device: { present: true, card: '2', name: 'Schiit Modi+', channels: '2', rates: '44100, 48000, 96000, 192000', playing: true },
        lastApply: { time: now - 7400, result: 'on (speakers + USB)' }, webos: '6.5.3', firmware: '03.53.45',
        copy: { supported: true, fails: [], running: true, state: 'playing card=2 feed=0,12 engine=uacopy format=S16_LE delay=100', feed: '0,12', feedFound: true,
            feeds: ['0,13 MARS CAPTURE_TEST'], engine: 'auto', format: 'S16_LE', delay: 100, volume: 30, volumeControl: true, volumeCap: 100,
            volumeKind: 'hardware', channels: 'stereo', follow: false, followStep: 2, healed: 0,
            boost: 0, balance: 0, eq: 'voice', night: false, bands: '', safeVolume: 10, copier: true,
            quality: { in: 'hw:0,12 S32_LE 48000', out: 'hw:2,0 S16_LE 48000', ppm: -11.8, queueMs: 60.1, peakIn: -6.2, peakOut: -7.0, limiter: 0, clips: 0, xruns: 0 } } }),
    copyoff: tv({ state: 'off', output: 'copy', lgSupported: false, flagLive: false, owners: [], added: false, hook: false, soundOutput: 'tv_speaker',
        lastApply: { time: 0, result: '' }, webos: '6.5.3', firmware: '03.53.45' }),
    unavailable: tv({ state: 'unavailable', supported: false, fails: ['audiod'], flagLive: false, owners: [], hook: false, lastApply: { time: 0, result: '' }, webos: '6.4.0', lgSupported: false, copy: { supported: false, fails: ['feed'], feeds: [], feed: '', delay: 100, volumeCap: 100 } })
};
var REPORT = 'USB Audio 1.0.0 report, 2026-11-28 17:02:11\nModel: OLED65C2PUA\nwebOS: 10.3.1  firmware: 33.31.68  chip: o22  kernel: 5.4.268-329.ptl4tv.5\nnode: v16.20.2\n\nUSB sound: On\nTurned on by: org.ohmybahgosh.usbaudio\nUSB device: USB Audio Device (card 2, 2 channels, 48000 Hz, playing)\nSound Out: usb_speaker\nLast start: Sat Nov 28 15:01:02 2026: on (saved copy: cleaned)\n';
var m = /[?&]tv=(\w+)/.exec(window.location.search);
var s = TVS[(m && m[1]) || 'playing'] || TVS.playing;
// ?updated=VERSION: opened again by the Homebrew Channel after an update
var up = /[?&]updated=([0-9.]+)/.exec(window.location.search);
if (up) { window.UA_DEMO_LAUNCH = { updated: up[1] }; }
window.UA_DEMO = function (args, cb) {
    var a = args.split(' ')[0];
    setTimeout(function () {
        if (a === 'status') { cb(true, JSON.stringify(s), ''); }
        else if (a === 'report') { cb(true, REPORT, ''); }
        else if (a === 'test') { cb(true, 'Played a 3 second tone (both) through usb_speaker.\n', ''); }
        else if (a === 'on') { s.state = 'on'; s.hook = true; s.owners = ['org.ohmybahgosh.usbaudio']; cb(true, 'USB sound is on.  Plug in a USB headset, speaker or DAC, or pick it in Settings > Sound > Sound Out > Use Wired Speaker > USB Device.\n', ''); }
        else if (a === 'off') { s.state = 'off'; s.hook = false; s.owners = []; s.usbOutput = false; s.soundOutput = s.prevOutput; cb(true, 'USB sound is off, and the TV is as LG ships it.\n', ''); }
        else if (a === 'output') { s.output = args.split(' ')[1]; cb(true, 'Switched.\n', ''); }
        else if (a === 'volume') { s.copy.volume = +args.split(' ')[1]; cb(true, 'Volume for this USB device: ' + s.copy.volume + '%.\n', ''); }
        else if (a === 'set') {
            var kv = args.split(' ');
            if (kv[1] === 'delay') { s.copy.delay = +kv[2]; }
            if (kv[1] === 'channels') { s.copy.channels = kv[2]; }
            if (kv[1] === 'follow') { s.copy.follow = kv[2] === 'on'; }
            if (kv[1] === 'eq') { s.copy.eq = kv[2]; }
            if (kv[1] === 'boost') { s.copy.boost = +kv[2]; }
            if (kv[1] === 'balance') { s.copy.balance = +kv[2]; }
            if (kv[1] === 'night') { s.copy.night = kv[2] === 'on'; }
            if (kv[1] === 'followstep') { s.copy.followStep = +kv[2]; }
            if (kv[1] === 'volcap') { s.copy.volumeCap = +kv[2]; }
            if (kv[1] === 'bands') { s.copy.bands = kv[2]; s.copy.eq = 'custom'; }
            cb(true, 'Saved: ' + kv[1] + ' ' + kv[2] + '.\n', '');
        }
        else if (a === 'find-feed') { s.copy.feedFound = true; cb(true, 'The TV\'s sound is on feed hw:0,13.  Speakers + USB copies that one.\n', ''); }
        else if (a === 'use') { s.usbOutput = true; s.soundOutput = 'usb_speaker'; cb(true, 'The sound now goes to ' + s.device.name + '.\n', ''); }
        else if (a === 'update-check') {
            // ?upd=1: a newer signed release waiting
            if (/[?&]upd=1/.test(window.location.search)) {
                setTimeout(function () { cb(true, JSON.stringify({ current: '1.0.0', latest: '1.1.0', newer: true, ipkUrl: 'x', sha256: 'x', published: '2026-12-05T12:00:00Z',
                    // ?upd=1&long=1: the real 1.2.0 notes, taller than the box
                    notes: /[?&]long=1/.test(window.location.search) ? "### Added\n\n- **USB only.**  Speakers + USB without the speakers: while the USB device is plugged in, the TV's volume goes to 0, so its speakers or soundbar go quiet, and the USB device keeps playing at its own level (the copy is taken before the TV's volume).  The volume comes back when the device is unplugged, USB only is turned off, or USB sound is.  It doesn't mute (LG keeps the mute icon on screen) and doesn't change Sound Out (a soundbar on HDMI(ARC) takes it back).  A toggle on the Sound tab, or `set usbonly on`.\n\n### Fixed\n\n- **The copier runs on the TV.**  In 1.1.x it was built with the 64-bit time that newer compilers default to.  That changes the size of its sound calls, and LG's kernels refuse them, so Speakers + USB fell back to `alsaloop`, which could play too slow or too fast.  Now it's built with 32-bit time, as the TV's own programs are, and starts the feed itself.  Checked on an LG C2: in sync, no dropouts, about 6% of one core.\n- **Feeds at the wrong speed are skipped.**  Some of LG's feeds run at double speed when Sound Out isn't USB.  A feed over 1.5 times or under half the right speed is now marked and the next one is used.\n- **The copier's clock.**  The USB delay over-reports on LG TVs, which pinned the clock correction at its limit.  The target is now the delay measured in the first second.\n- **Silent copier on some devices.**  On a device with its own volume control, the copier's own volume stayed muted.\n- **Handing the sound back.**  The mute before switching Sound Out used the wrong field for `master/muteVolume`, so the TV wasn't muted while it switched.\n- **No kernel warnings.**  The copier no longer asks LG's own capture devices which formats they take, which set off their driver's kernel warnings." : '### Added\n\n- **Multichannel USB sound cards.**  A 5.1 or 7.1 USB card gets the TV\'s surround mix, not a stereo fold-down.\n\n### Fixed\n\n- **Quick Settings no longer shows Loading on the Sound Out tile** after plugging a headset in.' }), ''); }, 150);
            } else { cb(true, '{"current":"1.0.0","latest":"1.0.0","newer":false,"ipkUrl":"","sha256":"","notes":"","published":""}', ''); }
        }
        else if (a === 'update-install') { cb(true, '{"state":"starting","version":"1.1.0","error":""}', ''); }
        else if (a === 'update-status') { cb(true, '{"state":"installing","version":"1.1.0","error":""}', ''); }
        else { cb(false, '', 'unknown'); }
    }, 60);
};
}());

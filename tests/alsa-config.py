"""Exercise generated definitions with Linux libasound, without a sound card."""
import ctypes as c
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

SCRIPT = Path(__file__).resolve().parents[1] / "alsa/compat.sh"
ID = "123456789abcdef0123456789abcdef0"
OTHER_ID = "1" * 32
CARD = "TestUSB"
INDEX = "2"
ALSA = c.CDLL("libasound.so.2")
PTR = c.c_void_p
ALSA.snd_config_update.argtypes = []
ALSA.snd_config_update_free_global.argtypes = []
ALSA.snd_config_search_definition.argtypes = [PTR, c.c_char_p, c.c_char_p, c.POINTER(PTR)]
ALSA.snd_config_search.argtypes = [PTR, c.c_char_p, c.POINTER(PTR)]
ALSA.snd_config_get_string.argtypes = [PTR, c.POINTER(c.c_char_p)]
ALSA.snd_config_get_integer.argtypes = [PTR, c.POINTER(c.c_long)]
ALSA.snd_config_delete.argtypes = [PTR]
ALSA.snd_pcm_open.argtypes = [c.POINTER(PTR), c.c_char_p, c.c_int, c.c_int]
ALSA.snd_pcm_close.argtypes = [PTR]
ALSA.snd_pcm_set_params.argtypes = [PTR, c.c_int, c.c_int, c.c_uint, c.c_uint,
                                  c.c_int, c.c_uint]
ALSA.snd_pcm_format_value.argtypes = [c.c_char_p]

# Match the stock defaults used in the trial. No host ALSA hooks or hardware.
DEFAULTS = """defaults.pcm { card Internal device 3 subdevice -1 }
defaults.namehint.extended off
"""


def generate(*args):
    return subprocess.check_output(["sh", SCRIPT, *args], text=True)


class Config(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.auth = Path(directory.name) / "auth.conf"
        config = Path(directory.name) / "alsa.conf"
        config.write_text(DEFAULTS + generate("config", CARD, str(self.auth)))
        old = os.environ.copy()
        # Restore the environment after releasing the process-global config.
        self.addCleanup(lambda: (os.environ.clear(), os.environ.update(old)))
        self.addCleanup(ALSA.snd_config_update_free_global)
        for key in ("INVOCATION_ID", "ALSA_PCM_CARD", "ALSA_CARD", "ALSA_PCM_DEVICE",
                    "TEST_CARD_ID", "TEST_CARD_DRIVER"):
            os.environ.pop(key, None)
        os.environ["ALSA_CONFIG_PATH"] = str(config)

    def publish(self, invocation=ID, playback=None, negotiation="fixed"):
        # Only kernel card-control results and, optionally, the hardware
        # device are modeled. ALSA evaluates the rest of the definition.
        auth = generate("authorize", invocation, CARD, negotiation)
        for func, var in (("card_id", "TEST_CARD_ID"), ("card_driver", "TEST_CARD_DRIVER")):
            lookup = "{ @func " + func + " card $CARD }"
            self.assertIn(lookup, auth)
            auth = auth.replace(lookup, '{ @func getenv vars [ ' + var + ' ] default "Missing" }')
        if playback:
            auth = auth.replace('pcm { type hw card "TestUSB" device 0 subdevice $SUBDEV }', playback, 1)
        self.replace_auth(auth)
        self.card()

    def card(self, kernel_id=CARD, driver="USB-Audio"):
        os.environ.update(TEST_CARD_ID=kernel_id, TEST_CARD_DRIVER=driver)

    def replace_auth(self, contents):
        staged = self.auth.with_suffix(".tmp")
        staged.write_text(contents)
        staged.replace(self.auth)

    def resolve(self, name, fields):
        self.assertGreaterEqual(ALSA.snd_config_update(), 0)
        root = PTR.in_dll(ALSA, "snd_config")
        definition = PTR()
        err = ALSA.snd_config_search_definition(root, b"pcm", name.encode(), c.byref(definition))
        self.assertGreaterEqual(err, 0, name)
        try:
            resolved = []
            for path, kind in fields:
                node = PTR()
                err = ALSA.snd_config_search(definition, path.encode(), c.byref(node))
                self.assertEqual(err, 0, path)
                value = c.c_char_p() if kind == "string" else c.c_long()
                getter = getattr(ALSA, "snd_config_get_" + kind)
                self.assertEqual(getter(node, c.byref(value)), 0, path)
                resolved.append(value.value.decode() if kind == "string" else value.value)
            return tuple(resolved)
        finally:
            ALSA.snd_config_delete(definition)

    def raw(self, name):
        return self.resolve(name, [("type", "string"), ("card", "string"),
                                   ("device", "integer"), ("subdevice", "integer")])

    def mode(self, name):
        return self.resolve(name, [("type", "string")])[0]

    def test_stock_fallback(self):
        self.assertEqual(self.raw("hw"), ("hw", "Internal", 3, -1))
        self.assertEqual(self.raw("hw:CARD=other-card,DEV=4,SUBDEV=1"), ("hw", "other-card", 4, 1))
        os.environ.update(ALSA_PCM_CARD="EnvCard", ALSA_PCM_DEVICE="7")
        self.assertEqual(self.raw("hw"), ("hw", "EnvCard", 7, -1))

    def test_unauthorized_requests_and_other_endpoints(self):
        self.publish()
        self.assertEqual(self.mode("hw:TestUSB,0"), "hw")
        os.environ["INVOCATION_ID"] = OTHER_ID
        self.assertEqual(self.mode("hw:2,0"), "hw")
        os.environ["INVOCATION_ID"] = ID
        self.assertEqual(self.mode("hw:TestUSB,1"), "hw")
        self.assertEqual(self.mode("hw:Internal,0"), "hw")

    def test_authorized_playback_and_raw_capture(self):
        self.publish()
        os.environ["INVOCATION_ID"] = ID
        fields = [("type", "string"), ("playback.pcm.type", "string"),
                  ("playback.pcm.slave.pcm.type", "string"), ("capture.pcm.type", "string"),
                  ("playback.pcm.slave.format", "string"), ("playback.pcm.slave.channels", "integer"),
                  ("playback.pcm.slave.rate", "integer")]
        for name in ("hw:TestUSB,0,3", "hw:CARD=2,DEV=0,SUBDEV=3"):
            self.assertEqual(self.resolve(name, fields), ("asym", "plug", "hw", "hw", "S24_3LE", 2, 48000))
            for path in ("playback.pcm.slave.pcm", "capture.pcm"):
                request = [(path + "." + key, kind) for key, kind in
                           (("card", "string"), ("device", "integer"), ("subdevice", "integer"))]
                self.assertEqual(self.resolve(name, request), (CARD, 0, 3))

    def test_reused_index_with_different_id(self):
        self.publish()
        self.card("DifferentUSB")
        os.environ["INVOCATION_ID"] = ID
        self.assertEqual(self.raw("hw:2,0"), ("hw", "2", 0, -1))

    def test_matching_id_with_wrong_driver_is_raw(self):
        self.publish()
        self.card(driver="Internal")
        os.environ["INVOCATION_ID"] = ID
        self.assertEqual(self.mode("hw:TestUSB,0"), "hw")

    def test_missing_kernel_card_is_raw(self):
        self.replace_auth(generate("authorize", ID, CARD))
        os.environ["INVOCATION_ID"] = ID
        self.assertEqual(self.mode("hw:TestUSB,0"), "hw")

    def test_authorization_is_reread_in_same_process(self):
        os.environ["INVOCATION_ID"] = ID
        self.replace_auth(generate("disarm"))
        self.assertEqual(self.mode("hw:TestUSB,0"), "hw")
        self.publish()
        self.assertEqual(self.mode("hw:TestUSB,0"), "asym")
        self.assertEqual(self.mode("hw:2,0"), "asym")
        self.publish(invocation=OTHER_ID)
        self.assertEqual(self.mode("hw:TestUSB,0"), "hw")
        os.environ["INVOCATION_ID"] = OTHER_ID
        self.assertEqual(self.mode("hw:TestUSB,0"), "asym")
        self.replace_auth(generate("disarm"))
        self.assertEqual(self.mode("hw:TestUSB,0"), "hw")

    def test_bad_file_falls_back_after_successful_authorization(self):
        os.environ["INVOCATION_ID"] = ID
        self.publish()
        self.assertEqual(self.mode("hw:TestUSB,0"), "asym")
        # Even a valid authorization followed by bad syntax must fail raw.
        self.replace_auth(self.auth.read_text() + "broken {")
        self.assertEqual(self.mode("hw:TestUSB,0"), "hw")
        self.auth.unlink()
        self.assertEqual(self.mode("hw:TestUSB,0"), "hw")
        self.publish()
        self.assertEqual(self.mode("hw:TestUSB,0"), "asym")

    def test_first_open_after_replug_uses_same_gate(self):
        os.environ["INVOCATION_ID"] = ID
        self.publish(negotiation="auto")
        original_gate = self.auth.stat().st_ino
        self.assertEqual(self.mode("hw:2,0"), "asym")
        self.card("Missing", "Missing")
        self.assertEqual(self.mode("hw:2,0"), "hw")
        self.card()
        self.assertEqual(self.mode("hw:2,0"), "asym")
        self.card("DifferentUSB")
        self.assertEqual(self.mode("hw:2,0"), "hw")
        self.card()
        self.assertEqual(self.mode("hw:7,0"), "asym")
        self.assertEqual(self.mode("hw:TestUSB,0"), "asym")
        self.assertEqual(self.mode("hw:7,1"), "hw")
        self.assertEqual(self.auth.stat().st_ino, original_gate)

    def playback_result(self, access=3):
        handle = PTR()
        result = ALSA.snd_pcm_open(c.byref(handle), b"hw:2,0", 0, 0)
        self.assertEqual(result, 0)
        try:
            return ALSA.snd_pcm_set_params(handle, ALSA.snd_pcm_format_value(b"S16_LE"),
                                          access, 2, 48000, 0, 100000)
        finally:
            ALSA.snd_pcm_close(handle)

    def test_fixed_format_negotiation(self):
        os.environ["INVOCATION_ID"] = ID
        self.publish(playback="pcm { type null }")
        self.assertEqual(self.playback_result(), 0)
        # A mulaw PCM with a linear slave only accepts MU_LAW input.
        self.publish(playback="pcm { type mulaw slave { format S16_LE pcm { type null } } }")
        self.assertLess(self.playback_result(), 0)

    def test_unconstrained_negotiation_and_capture(self):
        os.environ["INVOCATION_ID"] = ID
        # This stock plugin accepts only MU_LAW from its client.
        playback = "pcm { type mulaw slave { format S16_LE pcm { type null } } }"
        self.publish(negotiation="auto", playback=playback)
        self.assertEqual(self.playback_result(access=0), 0)  # MMAP_INTERLEAVED
        self.assertEqual(self.resolve("hw:7,0", [("capture.pcm.type", "string"),
                                                 ("capture.pcm.device", "integer")]), ("hw", 0))
        self.assertEqual(self.mode("hw:7,1"), "hw")
        self.card(driver="Internal")
        self.assertEqual(self.mode("hw:7,0"), "hw")
        self.card()
        os.environ["INVOCATION_ID"] = OTHER_ID
        self.assertEqual(self.mode("hw:7,0"), "hw")

    def test_config_injection_and_invalid_values(self):
        for args in (("config", 'Bad.Card', str(self.auth)),
                     ("config", CARD, '/tmp/quoted"path'),
                     ("authorize", "0" * 32, CARD),
                     ("authorize", ID.upper(), CARD), ("authorize", "", CARD),
                     ("authorize", ID, "02")):
            result = subprocess.run(["sh", SCRIPT, *args], capture_output=True, check=False)
            self.assertNotEqual(result.returncode, 0, args)
            self.assertEqual(result.stdout, b"", args)


class Probe(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        card = self.root / "proc/asound/card2"
        (card / "pcm0p/sub0").mkdir(parents=True)
        (card / "id").write_text(CARD + "\n")
        self.stream = card / "stream0"
        self.stream.write_text("""Playback:
  Interface 1
  Altset 1
  Format: S24_3LE
  Channels: 2
  Endpoint: 0x05 (5 OUT) (ASYNC)
  Rates: 48000
Capture:
  Format: S16_LE
""")
        sys = self.root / "sys"
        interface = sys / "devices/usb/1-1:1.0"
        interface.mkdir(parents=True)
        (interface / "uevent").write_text("DEVTYPE=usb_interface\n")
        (interface.parent / "idVendor").write_text("1234\n")
        (interface.parent / "idProduct").write_text("5678\n")
        (interface.parent / "busnum").write_text("1\n")
        (interface.parent / "devnum").write_text("3\n")
        self.usb = interface.parent
        (sys / "bus/usb").mkdir(parents=True)
        (interface / "subsystem").symlink_to(sys / "bus/usb")
        (sys / "class/sound/card2").mkdir(parents=True)
        (sys / "class/sound/card2/device").symlink_to(interface)
        random = self.root / "proc/sys/kernel/random"
        random.mkdir(parents=True)
        (random / "uuid").write_text(ID + "\n")
        stock = self.root / "usr/share/alsa"
        stock.mkdir(parents=True)
        (stock / "alsa.conf").write_text(DEFAULTS)
        bin_dir = self.root / "bin"
        bin_dir.mkdir()
        timeout = bin_dir / "timeout"
        timeout.write_text("""#!/bin/sh
test -z "${LD_LIBRARY_PATH:-}${LD_PRELOAD:-}${LD_AUDIT:-}" || exit 1
shift
exec "$@"
""")
        timeout.chmod(0o755)
        player = bin_dir / "aplay"
        player.write_text("""#!/bin/sh
set -eu
test "$1 $2" = "-D hw:TestUSB,0"
test -z "${LD_LIBRARY_PATH:-}${LD_PRELOAD:-}${LD_AUDIT:-}"
test "$(stat -c %a "$HOME")" = 700
test "$(stat -c %a "$ALSA_CONFIG_PATH" "$HOME/auth.conf")" = "$(printf '600\n600')"
grep -Fq "i$INVOCATION_ID {" "$HOME/auth.conf"
if [ "$3" = -M ]; then
    ! grep -Eq '(format|channels|rate) ' "$HOME/auth.conf"
    cat "${0%/*}/setup" >&2
fi
printf '%s\n' "$HOME"
exit "$(cat "${0%/*}/result")"
""")
        player.chmod(0o755)
        self.env = dict(os.environ, UA_ROOT=str(self.root),
                        PATH=str(bin_dir) + os.pathsep + os.environ["PATH"])
        self.env.pop("LD_PRELOAD", None)
        self.env.pop("LD_LIBRARY_PATH", None)
        self.env.pop("LD_AUDIT", None)

    def probe(self, expected_exit=0, loader=None, negotiation="fixed"):
        player = self.root / "bin/aplay"
        player.with_name("result").write_text(str(expected_exit))
        args = ["probe", CARD, INDEX, negotiation]
        if loader:
            args = ["probe-with-loader", CARD, INDEX, loader, player, negotiation]
        return subprocess.run(["sh", SCRIPT, *args], env=self.env,
                              text=True, capture_output=True, check=False)

    def test_private_config_is_removed_even_if_playback_fails(self):
        for status in (0, 7):
            result = self.probe(status)
            self.assertEqual(result.returncode, status, result.stderr)
            path = result.stdout.strip()
            self.assertTrue(path.startswith("/tmp/ua-alsa-probe."), result)
            self.assertFalse(Path(path).exists(), path)

    def test_unsupported_playback_is_rejected_before_launch(self):
        self.stream.write_text(self.stream.read_text().replace("S24_3LE", "S16_LE"))
        result = self.probe()
        self.assertEqual(result.returncode, 1)
        self.assertIn("does not match the trial layout", result.stderr)
        self.assertEqual(result.stdout, "")

    def alternate(self, fmt, channels, rates, index=1):
        return (f"  Interface 1\n    Altset {index}\n    Format: {fmt}\n"
                f"    Channels: {channels}\n    Rates: {rates}\n")

    def playback(self, *alternates):
        self.stream.write_text("Playback:\n" + "".join(alternates) +
                               "Capture:\n" + self.alternate("S16_LE", 2, "48000"))

    def eligibility(self):
        return subprocess.run(["sh", SCRIPT, "endpoint", CARD, INDEX, "auto"],
                              env=self.env, text=True, capture_output=True, check=False)

    def test_native_tuple_must_be_supported_by_the_same_alternate(self):
        self.playback(self.alternate("S16_LE", 2, "44100"),
                      self.alternate("S16_LE", 1, "48000", 2),
                      self.alternate("S32_LE", 2, "48000", 3))
        self.assertTrue(self.eligibility().stdout.startswith("convert\n"))
        self.playback(self.alternate("S16_LE S24_LE", 2, "44100, 48000, 96000"))
        self.assertTrue(self.eligibility().stdout.startswith("native\n"))
        self.playback(self.alternate("S16_LE", 2, "8000 - 96000 (continuous)"))
        self.assertTrue(self.eligibility().stdout.startswith("native\n"))
        self.assertEqual(self.probe(negotiation="auto").stdout, "")

    def test_generic_formats_and_unknown_layouts(self):
        for fmt in ("S24_3LE", "S24_LE", "S32_LE", "FLOAT_LE"):
            with self.subTest(fmt=fmt):
                self.playback(self.alternate(fmt, 2, "48000"))
                self.assertTrue(self.eligibility().stdout.startswith("convert\n"))
        self.playback(self.alternate("S16_LE", 2, "unknown"))
        self.assertNotEqual(self.eligibility().returncode, 0)
        self.playback(self.alternate("S24_LE", 2, "48000"))
        (self.stream.parent / "pcm1p").mkdir()
        self.assertNotEqual(self.eligibility().returncode, 0)

    def test_generic_probe_checks_the_generated_plug_and_parameters(self):
        result_file = self.root / "bin/setup"
        setup = ("Plug PCM: Rate conversion PCM\n  access : MMAP_INTERLEAVED\n"
                 "  format : S16_LE\n  channels : 2\n  rate : 48000\n"
                 "Slave: Hardware PCM\n  format : S24_3LE\n  channels : 2\n  rate : 44100\n")
        for report, expected in ((setup, 0), (setup.replace("Plug PCM:", "Hardware PCM:"), 1),
                                 (setup.replace("rate : 48000", "rate : 47999"), 1)):
            with self.subTest(expected=expected, report=report):
                result_file.write_text(report)
                result = self.probe(negotiation="auto")
                self.assertEqual(result.returncode, expected, result.stderr)
                self.assertFalse(Path(result.stdout.strip()).exists(), result)
        result_file.write_text(setup)
        self.assertEqual(self.probe(expected_exit=7, negotiation="auto").returncode, 7)

    def test_activation_snapshot_detects_a_new_connection(self):
        def endpoint():
            return subprocess.check_output(["sh", SCRIPT, "endpoint", CARD, INDEX],
                                           env=self.env, text=True)

        before = endpoint()
        (self.usb / "serial").write_text("unit123\n")
        self.assertEqual(endpoint(), before)
        (self.usb / "devnum").write_text("4\n")
        self.assertNotEqual(before, endpoint())

    def test_probe_sanitizes_inherited_loader_environment(self):
        self.env["LD_LIBRARY_PATH"] = "/mnt/bsppart/bsp/lib:/mnt/bsppart/bsp/usr/lib:/mnt/license/usr/lib"
        loader = self.root / "lib/ld-linux.so.3"
        loader.parent.mkdir()
        loader.write_text('#!/bin/sh\ntest -z "${LD_LIBRARY_PATH:-}${LD_PRELOAD:-}${LD_AUDIT:-}" || exit 1\nexec "$@"\n')
        loader.chmod(0o755)
        for preload, audit in (("", ""), ("/usr/lib/libsystrim.so.3", ""), ("/unknown.so", "/audit.so")):
            with self.subTest(preload=preload, audit=audit):
                self.env.update(LD_PRELOAD=preload, LD_AUDIT=audit)
                for selected_loader in (None, loader):
                    result = self.probe(loader=selected_loader)
                    self.assertEqual(result.returncode, 0, result.stderr)
        result = self.probe(loader=self.root / "bin/aplay")
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn("Invalid stock loader path", result.stderr)


if __name__ == "__main__":
    ALSA.snd_asoundlib_version.restype = c.c_char_p
    print("libasound", ALSA.snd_asoundlib_version().decode(), flush=True)
    unittest.main()

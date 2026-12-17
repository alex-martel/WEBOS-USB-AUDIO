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
        config.write_text(DEFAULTS + generate("config", CARD, INDEX, str(self.auth)))
        old = os.environ.copy()
        # Restore the environment after releasing the process-global config.
        self.addCleanup(lambda: (os.environ.clear(), os.environ.update(old)))
        self.addCleanup(ALSA.snd_config_update_free_global)
        for key in ("INVOCATION_ID", "ALSA_PCM_CARD", "ALSA_CARD", "ALSA_PCM_DEVICE"):
            os.environ.pop(key, None)
        os.environ["ALSA_CONFIG_PATH"] = str(config)

    def publish(self, kernel_id=CARD, kernel_index=INDEX, invocation=ID, gate_index=INDEX):
        # Model the result of the hardware-only card_id lookup. Every other
        # function, including the optional loading hook, runs in real ALSA.
        auth = generate("authorize", invocation, CARD, gate_index)
        self.assertIn("{ @func card_id card $CARD }", auth)
        auth = auth.replace("{ @func card_id card $CARD }", '"' + kernel_id + '"')
        auth = auth.replace("{ @func card_inum card $CARD }", kernel_index)
        self.replace_auth(auth)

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
                  ("playback.pcm.slave.pcm.type", "string"), ("capture.pcm.type", "string")]
        for name in ("hw:TestUSB,0,3", "hw:CARD=2,DEV=0,SUBDEV=3"):
            self.assertEqual(self.resolve(name, fields), ("asym", "plug", "hw", "hw"))
            for path in ("playback.pcm.slave.pcm", "capture.pcm"):
                request = [(path + "." + key, kind) for key, kind in
                           (("card", "string"), ("device", "integer"), ("subdevice", "integer"))]
                self.assertEqual(self.resolve(name, request), (CARD, 0, 3))

    def test_reused_index_with_different_id(self):
        self.publish("DifferentUSB")
        os.environ["INVOCATION_ID"] = ID
        self.assertEqual(self.raw("hw:2,0"), ("hw", "2", 0, -1))

    def test_moved_named_card_is_raw(self):
        self.publish(kernel_index="4")
        os.environ["INVOCATION_ID"] = ID
        self.assertEqual(self.mode("hw:TestUSB,0"), "hw")

    def test_missing_kernel_card_is_raw(self):
        self.replace_auth(generate("authorize", ID, CARD, INDEX))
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

    def test_replug_moves_cached_numeric_gate(self):
        os.environ["INVOCATION_ID"] = ID
        self.publish()
        self.assertEqual(self.mode("hw:2,0"), "asym")
        self.replace_auth(generate("disarm"))
        self.assertEqual(self.mode("hw:2,0"), "hw")
        self.publish(kernel_index="7", gate_index="7")
        self.assertEqual(self.mode("hw:2,0"), "hw")
        self.assertEqual(self.mode("hw:7,0"), "asym")
        self.assertEqual(self.mode("hw:TestUSB,0"), "asym")
        self.assertEqual(self.mode("hw:7,1"), "hw")

    def test_config_injection_and_invalid_values(self):
        for args in (("config", 'Bad.Card', INDEX, str(self.auth)),
                     ("config", CARD, "02", str(self.auth)),
                     ("config", CARD, INDEX, '/tmp/quoted"path'),
                     ("authorize", "0" * 32, CARD, INDEX),
                     ("authorize", ID.upper(), CARD, INDEX), ("authorize", "", CARD, INDEX),
                     ("authorize", ID, CARD, "02")):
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
        player = bin_dir / "aplay"
        player.write_text("""#!/bin/sh
set -eu
test "$1 $2" = "-D hw:TestUSB,0"
test -z "${LD_LIBRARY_PATH:-}"
test "$(stat -c %a "$HOME")" = 700
test "$(stat -c %a "$ALSA_CONFIG_PATH" "$HOME/auth.conf")" = "$(printf '600\n600')"
grep -Fq "i$INVOCATION_ID." "$HOME/auth.conf"
printf '%s\n' "$HOME"
exit "$(cat "${0%/*}/result")"
""")
        player.chmod(0o755)
        self.env = dict(os.environ, UA_ROOT=str(self.root),
                        PATH=str(bin_dir) + os.pathsep + os.environ["PATH"])
        self.env.pop("LD_PRELOAD", None)
        self.env.pop("LD_LIBRARY_PATH", None)

    def probe(self, expected_exit=0, loader=None):
        player = self.root / "bin/aplay"
        player.with_name("result").write_text(str(expected_exit))
        args = ["probe", CARD, INDEX]
        if loader:
            args = ["probe-with-loader", CARD, INDEX, loader, player]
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

    def test_endpoint_identity_and_connection_snapshot(self):
        def endpoint():
            return subprocess.check_output(["sh", SCRIPT, "endpoint", CARD, INDEX],
                                           env=self.env, text=True)

        serial_less = endpoint().splitlines()[0]
        self.assertEqual(serial_less, "1234:5678::1:1:0x05 (5 OUT) (ASYNC)")
        (self.usb / "serial").write_text("00000000\n")
        self.assertEqual(endpoint().splitlines()[0], serial_less)
        (self.usb / "serial").write_text("unit123\n")
        before = endpoint()
        self.assertEqual(before.splitlines()[0], "1234:5678:unit123:1:1:0x05 (5 OUT) (ASYNC)")
        (self.usb / "devnum").write_text("4\n")
        after = endpoint()
        self.assertNotEqual(before, after)
        self.assertEqual(before.splitlines()[0], after.splitlines()[0])
        (self.usb / "serial").write_text("unit456\n")
        self.assertEqual(endpoint().splitlines()[0], "1234:5678:unit456:1:1:0x05 (5 OUT) (ASYNC)")
        self.stream.write_text(self.stream.read_text().replace("Altset 1", "Altset 2"))
        self.assertEqual(endpoint().splitlines()[0], "1234:5678:unit456:1:2:0x05 (5 OUT) (ASYNC)")

    def test_probe_sanitizes_stock_ssh_path(self):
        self.env["LD_LIBRARY_PATH"] = "/mnt/bsppart/bsp/lib:/mnt/bsppart/bsp/usr/lib:/mnt/license/usr/lib"
        self.assertEqual(self.probe().returncode, 0)
        loader = self.root / "lib/ld-linux.so.3"
        loader.parent.mkdir()
        loader.write_text('#!/bin/sh\ntest -z "${LD_LIBRARY_PATH:-}" || exit 1\nexec "$@"\n')
        loader.chmod(0o755)
        self.assertEqual(self.probe(loader=loader).returncode, 0)
        result = self.probe(loader=self.root / "bin/aplay")
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn("Invalid stock loader path", result.stderr)


if __name__ == "__main__":
    ALSA.snd_asoundlib_version.restype = c.c_char_p
    print("libasound", ALSA.snd_asoundlib_version().decode(), flush=True)
    unittest.main()

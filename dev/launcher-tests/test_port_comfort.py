"""Port as a part of the kit (2026-12-26): shipped in addons-src, loaded at PLAY while RULES > Comforts "Port travel window"
is on, and an installed FFXIPort (the separate download until v0.5.8) taken over. Temporary folders only.
Run:  python dev/launcher-tests/test_port_comfort.py"""
import json
import os
import sys
import tempfile
import unittest
from unittest import mock

KIT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
sys.path.insert(0, KIT)
import launcher_core as core
import launcher_port as port
import launcher_setup as setup
import launcher_thirdparty as tp

BOOT = "phoenixsolo.ini"


class PortComfort(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.kit, self.ash = os.path.join(self.tmp.name, "kit"), os.path.join(self.tmp.name, "Ashita")
        for folder in (self.kit, os.path.join(self.ash, "config", "boot"), os.path.join(self.ash, "scripts"),
                       os.path.join(self.ash, "addons")):
            os.makedirs(folder)
        self.put(os.path.join(self.ash, "config", "boot", BOOT), "[ashita.boot]\nscript = xiforever.txt\n")
        self.script("/load addons\n/addon load servermenu\n/addon load XITrove\n")
        self.said = []

    def put(self, path, text):
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w", encoding="utf-8") as handle:
            handle.write(text)

    def script(self, text, name="xiforever.txt"):
        self.put(os.path.join(self.ash, "scripts", name), text)

    def lines(self, name="xiforever.txt"):
        with open(os.path.join(self.ash, "scripts", name), encoding="utf-8") as handle:
            return handle.read().split("\n")

    def ship(self):
        self.assertIn("Port", setup.OWN_ADDONS)
        with mock.patch.object(setup, "OWN_ADDONS", ("Port", "servermenu")), mock.patch.object(setup, "install_free_games"):
            setup.install_own_addons(KIT, self.ash)

    def play(self, on):
        return port.sync(self.kit, self.ash, BOOT, on, log=self.said.append)

    def old_install(self, line="/addon load FFXIPort"):
        self.put(os.path.join(self.ash, "addons", "FFXIPort", "FFXIPort.lua"), "old")
        self.put(os.path.join(self.ash, "config", "addons", "FFXIPort", "Me_1", "ffxiport_independent.lua"), "mine")
        self.script("/load addons\n/addon load servermenu\n" + line + "\n")
        self.put(tp.state_path(self.kit), json.dumps({"ffxiport": {"version": "v1.3.0", "files": []}, "chains": {"version": "1"}}))

    def test_shipped_and_off_by_default(self):
        self.assertFalse(core.RATE_DEFAULTS["port_window"])
        self.assertIn("port", core.OWN_ADDONS)
        self.ship()
        for name in ("Port.lua", "NOTICE.md", os.path.join("icons", "bar_port.png"), os.path.join("port", "map_data.lua")):
            self.assertTrue(os.path.isfile(os.path.join(self.ash, "addons", "Port", name)), name)
        self.assertTrue(os.path.isfile(os.path.join(self.ash, "addons", "servermenu", "icons", "bar_port.png")))
        before = self.lines()
        self.assertFalse(self.play(False))
        self.assertEqual(self.lines(), before, "off: the start script is left alone")
        self.assertEqual(self.said, [])

    def test_on_and_off_again(self):
        self.ship()
        self.assertTrue(self.play(True))
        self.assertTrue(self.play(True))
        self.assertEqual(self.lines().count("/addon load Port"), 1)
        self.assertFalse(self.play(False))
        self.assertEqual(self.lines(), ["/load addons", "/addon load servermenu", "/addon load XITrove", ""])

    def test_on_without_the_addon_adds_no_line(self):
        self.play(True)
        self.assertNotIn("/addon load Port", self.lines())

    def test_an_installed_ffxiport_in_use_is_taken_over_and_stays_on(self):
        self.old_install("/addon load ffxiport")
        self.script("/addon load FFXIPort\n", "dualbox.txt")
        self.ship()
        self.assertTrue(self.play(False), "in use before: the switch goes on")
        self.assertEqual(self.lines().count("/addon load Port"), 1)
        self.assertFalse(any("ffxiport" in line.lower() for line in self.lines()))
        self.assertEqual(self.lines("dualbox.txt")[0], "/addon load Port")
        self.assertFalse(os.path.exists(os.path.join(self.ash, "addons", "FFXIPort")))
        kept = os.listdir(os.path.join(self.kit, "backups", "port"))
        self.assertEqual(len(kept), 1)
        self.assertTrue(os.path.isfile(os.path.join(self.kit, "backups", "port", kept[0], "FFXIPort.lua")))
        self.assertTrue(os.path.isfile(os.path.join(self.ash, "config", "addons", "FFXIPort", "Me_1", "ffxiport_independent.lua")),
                        "settings and favorites stay for Port to copy")
        self.assertEqual(list(tp.load_state(self.kit)), ["chains"])
        self.assertFalse(self.play(False), "once: switched off later, it stays off")

    def test_an_installed_ffxiport_not_in_use_stays_off(self):
        self.old_install("# /addon load FFXIPort")
        self.ship()
        self.assertFalse(self.play(False))
        self.assertNotIn("/addon load Port", self.lines())
        self.assertFalse(os.path.exists(os.path.join(self.ash, "addons", "FFXIPort")))

    def test_somebodys_own_checkout_is_left_alone(self):
        self.old_install()
        os.makedirs(os.path.join(self.ash, "addons", "FFXIPort", ".git"))
        self.ship()
        self.assertTrue(self.play(False))
        self.assertTrue(os.path.isfile(os.path.join(self.ash, "addons", "FFXIPort", "FFXIPort.lua")))
        self.assertFalse(any("ffxiport" in line.lower() for line in self.lines()))

    def test_a_folder_that_cannot_be_moved_keeps_port_on(self):
        self.old_install()
        self.ship()
        real = port.shutil.move

        def refuse(*_):
            raise PermissionError("in use")
        port.shutil.move = refuse
        try:
            self.assertTrue(self.play(False))
        finally:
            port.shutil.move = real
        self.assertIn("/addon load Port", self.lines())

    def test_the_switch_is_saved_but_never_shared(self):
        rates = dict(core.RATE_DEFAULTS, port_window=True)
        core.save_rates(self.kit, rates)
        self.assertIs(core.load_rates(self.kit)["port_window"], True)
        self.assertIn("port_window", core.PROFILE_SKIP)
        self.assertIs(core.apply_preset(rates, "Era default")["port_window"], True, "a preset keeps this PC's choice")

    def test_it_is_no_longer_a_download(self):
        self.assertNotIn("ffxiport", {item["id"] for item in tp.load_manifest(KIT)})
        with open(os.path.join(KIT, "launcher_gui.pyw"), encoding="utf-8") as handle:
            gui = handle.read()
        self.assertNotIn('"ffxiport"', gui)
        self.assertLess(gui.index("launcher_setup.install_own_addons("), gui.index("launcher_port.sync("))


if __name__ == "__main__":
    unittest.main(verbosity=1)

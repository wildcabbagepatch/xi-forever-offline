"""The four optional jobs in the game's own merit menu (optional_merit_menu.py, launcher_core.optional_merit_menu).

Made-up text files in a temp folder; nothing outside it is written. With XIFO_KIT set to an installed kit (one with
dat-backup and Era-DATs), its real ROM/169/75.DAT files are copied to the temp folder and checked too (the kit itself
is only read).

    python dev/launcher-tests/test_optional_merit_menu.py
"""
import json
import os
import shutil
import struct
import sys
import tempfile
import unittest

KIT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, KIT)
import optional_merit_menu as omm                                   # noqa: E402
import launcher_core as core                                        # noqa: E402

SCH_DNC, GEO_RUN = "main.ENABLE_SCH_DNC", "main.ENABLE_GEO_RUN"
ALL = [index for ranges in omm.LINES.values() for first, last in ranges for index in range(first, last)]


def raw(path):
    with open(path, "rb") as handle:
        return handle.read()


def made(texts, toc_pad=16):
    """A text file with omm.COUNT lines: `texts` {line: text}, every other line a placeholder."""
    lines = [omm.entry(texts.get(index, "line %d" % index)) for index in range(omm.COUNT)]
    header = bytearray(omm.HEAD)
    header[:8] = omm.MAGIC
    struct.pack_into("<4H", header, 8, 1, 1, 3, 0)
    struct.pack_into("<I", header, 0x10, 3)
    struct.pack_into("<6I", header, 0x14, 0, omm.HEAD, omm.COUNT * 8 + toc_pad, 0, 0, omm.COUNT)
    struct.pack_into("<I", header, 0x2C, 1)
    return omm.write(bytes(header), lines, omm.COUNT * 8 + toc_pad)


def era_texts():
    out = {}
    for index in ALL:
        group2 = index >= 0x0C80
        out[index] = "" if group2 else ("Meripo %d help text." % (index // 2) if index % 2 else "MeripoName%d" % (index // 2))
    out[13] = "Adjust various warrior abilities."
    return out


def original_texts():
    out = {index: ("help for %d" % index if index % 2 else "Name %d" % index) for index in ALL}
    out[49] = "Adjust various abilities for DNC lv.75 or above.\nGroup 2 max. total ability increases: 10"
    out[0x06C8], out[0x06C9] = "MeripoName868", "Meripo 868 help text."    # the original has no line here either
    out[13] = "Adjust various abilities for WAR lv.75 or above."
    return out


class Made(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.mkdtemp(prefix="xifo-merit-menu-")
        self.game, self.kit = os.path.join(self.tmp, "game"), os.path.join(self.tmp, "kit")
        for root, texts in ((self.game, era_texts()), (os.path.join(self.kit, "dat-backup"), original_texts())):
            os.makedirs(os.path.join(root, "ROM", "169"))
            with open(os.path.join(root, "ROM", "169", "75.DAT"), "wb") as handle:
                handle.write(made(texts))
        self.path = os.path.join(self.game, "ROM", "169", "75.DAT")
        self.era = raw(self.path)

    def tearDown(self):
        shutil.rmtree(self.tmp, ignore_errors=True)

    def lines(self):
        return [omm.text_of(line) for line in omm.read(raw(self.path))[1]]

    def follow(self, sch_dnc, geo_run):
        return omm.follow(self.game, os.path.join(self.kit, "dat-backup"), {SCH_DNC: sch_dnc, GEO_RUN: geo_run})

    def test_the_file_reads_and_writes_back_the_same(self):
        header, lines = omm.read(self.era)
        self.assertEqual(omm.write(header, lines, omm.COUNT * 8 + 16), self.era)
        self.assertEqual(struct.unpack_from("<I", self.era, 0x14)[0], len(self.era))

    def test_one_pair_on_shows_its_lines_only(self):
        written, restored = self.follow(True, False)
        got = self.lines()
        self.assertEqual((written, restored), (sum(last - first for first, last in omm.LINES[SCH_DNC]), 0))
        self.assertEqual(got[48], "Name 48")
        self.assertEqual(got[49], omm.HELP % "dancer")              # this world's limits, not the original's "10"
        self.assertEqual(got[51], omm.HELP % "scholar")
        self.assertEqual(got[0x0600], "Name %d" % 0x0600)
        self.assertEqual(got[0x0CCB], "help for %d" % 0x0CCB)
        self.assertEqual(got[54], "MeripoName27")                   # Geomancer: off
        self.assertEqual(got[0x0D40], "")
        self.assertEqual(got[13], "Adjust various warrior abilities.")   # every other line is the era's
        self.assertEqual(got[52], "line 52")                        # Weapon Skills: never ours

    def test_both_on_then_off_gives_the_era_file_back_byte_for_byte(self):
        self.follow(True, True)
        got = self.lines()
        # (2027-01-02, seen in the game) a job's help text stands where the menu reads it: Weapon Skills is not listed,
        # so Geomancer is the 26th category (line 53) and Rune Fencer the 27th (line 55)
        self.assertEqual((got[49], got[51]), (omm.HELP % "dancer", omm.HELP % "scholar"))
        self.assertEqual((got[53], got[55], got[57]), (omm.HELP % "geomancer", omm.HELP % "rune fencer", omm.HELP % "rune fencer"))
        self.assertEqual(got[52], "line 52")                        # the Weapon Skills name: never ours
        self.assertEqual(got[0x0D86], "Name %d" % 0x0D86)
        self.assertEqual(got[0x06C8], "MeripoName868")              # no line in the original: left as the era has it
        self.assertTrue(os.path.isfile(os.path.join(self.game, omm.STATE)))
        self.assertEqual(self.follow(True, True), (0, 0))           # a second PLAY: nothing to do
        written, restored = self.follow(False, False)
        self.assertEqual(written, 0)
        self.assertEqual(restored, len(ALL) - 2)
        self.assertEqual(raw(self.path), self.era)
        self.assertEqual(json.loads(raw(os.path.join(self.game, omm.STATE))), {})

    def test_one_pair_off_keeps_the_other(self):
        self.follow(True, True)
        self.follow(True, False)
        got = self.lines()
        self.assertEqual(got[48], "Name 48")
        self.assertEqual(got[54], "MeripoName27")
        self.assertEqual(got[0x0D40], "")
        self.assertEqual((got[49], got[51], got[53], got[55]), (omm.HELP % "dancer", omm.HELP % "scholar", "Meripo 26 help text.", "Meripo 27 help text."))

    def test_geomancer_and_rune_fencer_alone_have_their_help_text_at_both_places(self):
        self.follow(False, True)
        got = self.lines()
        self.assertEqual((got[49], got[51]), (omm.HELP % "geomancer", omm.HELP % "rune fencer"))   # the 24th and 25th category then
        self.assertEqual((got[53], got[55]), (omm.HELP % "geomancer", omm.HELP % "rune fencer"))
        self.assertEqual((got[48], got[50], got[54]), ("MeripoName24", "MeripoName25", "Name 54"))
        self.follow(True, True)
        self.assertEqual((self.lines()[49], self.lines()[51]), (omm.HELP % "dancer", omm.HELP % "scholar"))
        self.follow(False, False)
        self.assertEqual(raw(self.path), self.era)

    def test_a_replaced_file_is_written_again_and_its_lines_are_what_goes_back(self):
        self.follow(True, True)
        texts = era_texts()
        texts[48] = "MeripoName24 (new)"                            # the era pack changed, or the game was updated
        with open(self.path, "wb") as handle:
            handle.write(made(texts))
        newer = raw(self.path)
        self.assertEqual(self.follow(True, True)[0], len(ALL) - 2)
        self.assertEqual(self.lines()[48], "Name 48")
        self.follow(False, False)
        self.assertEqual(raw(self.path), newer)

    def test_a_line_somebody_changed_since_is_left_alone(self):
        self.follow(True, True)
        header, lines = omm.read(raw(self.path))
        lines[48] = omm.entry("Another mod's Dancer")
        with open(self.path, "wb") as handle:
            handle.write(omm.write(header, lines, omm.COUNT * 8 + 16))
        self.follow(False, False)
        got = self.lines()
        self.assertEqual(got[48], "Another mod's Dancer")
        self.assertEqual(got[50], "MeripoName25")

    def test_nothing_without_the_original_or_with_an_unknown_file(self):
        shutil.rmtree(os.path.join(self.kit, "dat-backup"))
        self.assertEqual(self.follow(True, True), (0, 0))
        self.assertEqual(raw(self.path), self.era)
        with open(self.path, "wb") as handle:
            handle.write(b"not the text file")
        self.assertEqual(self.follow(True, True), (0, 0))
        self.assertEqual(raw(self.path), b"not the text file")

    def test_the_launcher_step_follows_the_session(self):
        server = os.path.join(self.kit, "server")
        os.makedirs(server)
        with open(os.path.join(self.kit, "config.json"), "w", encoding="utf-8") as handle:
            json.dump({"ffxi_client_dir": self.game, "server_dir": server}, handle)
        note = core.optional_merit_menu(server, {SCH_DNC: 1, GEO_RUN: 0}, kit=self.kit)
        self.assertIn("merit menu shows", note)
        self.assertEqual(self.lines()[48], "Name 48")
        self.assertIsNone(core.optional_merit_menu(server, {SCH_DNC: 1, GEO_RUN: 0}, kit=self.kit))
        note = core.optional_merit_menu(server, {SCH_DNC: 0, GEO_RUN: 0}, kit=self.kit)       # an Era session
        self.assertIn("the era's again", note)
        self.assertEqual(raw(self.path), self.era)
        other = os.path.join(self.tmp, "other-server")
        os.makedirs(other)
        self.assertIsNone(core.optional_merit_menu(other, {SCH_DNC: 1, GEO_RUN: 1}, kit=self.kit))   # another world: no game file
        self.assertEqual(raw(self.path), self.era)


@unittest.skipUnless(os.environ.get("XIFO_KIT"), "set XIFO_KIT to an installed kit to check its real files")
class Real(unittest.TestCase):
    def test_the_real_files(self):
        kit = os.environ["XIFO_KIT"]
        tmp = tempfile.mkdtemp(prefix="xifo-merit-menu-real-")
        try:
            game = os.path.join(tmp, "game")
            os.makedirs(os.path.join(game, "ROM", "169"))
            path = os.path.join(game, "ROM", "169", "75.DAT")
            shutil.copyfile(os.path.join(kit, "Era-DATs", "ROM", "169", "75.DAT"), path)
            era = raw(path)
            header, lines = omm.read(era)
            self.assertEqual(omm.write(header, lines, struct.unpack_from("<I", era, 0x1C)[0]), era)
            written, _ = omm.follow(game, os.path.join(kit, "dat-backup"), {SCH_DNC: True, GEO_RUN: True})
            self.assertEqual(written, len(ALL))
            got = [omm.text_of(line) for line in omm.read(raw(path))[1]]
            self.assertEqual((got[48], got[50], got[54], got[56]), ("Dancer", "Scholar", "Geomancer", "Rune Fencer"))
            self.assertEqual((got[53], got[55]), (omm.HELP % "geomancer", omm.HELP % "rune fencer"))
            self.assertEqual((got[0x0600], got[0x0CC8], got[0x0D40], got[0x0D82]), ("Step Accuracy", "Enlightenment", "Mending Halation", "Rayke"))
            self.assertEqual(got[52], "MeripoName26")               # Weapon Skills stay hidden
            self.assertEqual(got[12], "Warrior")
            omm.follow(game, os.path.join(kit, "dat-backup"), {SCH_DNC: False, GEO_RUN: False})
            self.assertEqual(raw(path), era)
        finally:
            shutil.rmtree(tmp, ignore_errors=True)


if __name__ == "__main__":
    unittest.main()

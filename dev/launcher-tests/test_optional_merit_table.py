"""(2027-01-02) The game's table of merit categories (ROM/169/83.DAT) and its table of merits (ROM/147/118.DAT) follow
the optional jobs' switches.
Made-up files in a temp folder; nothing outside it is written. With XIFO_KIT set to an installed kit (one with
dat-backup and Era-DATs) its real tables are read and a copy is changed.
   python dev/launcher-tests/test_optional_merit_table.py"""
import os, shutil, struct, sys, tempfile, unittest
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
import optional_merit_menu as menu

BOTH = {"main.ENABLE_SCH_DNC": True, "main.ENABLE_GEO_RUN": True}
NONE = {"main.ENABLE_SCH_DNC": False, "main.ENABLE_GEO_RUN": False}


def era_table():
    """As the era set has it: five common categories for jobs 1-18, group 1 (6-23) and group 2 (32-49) of those jobs."""
    out = []
    limits = {1: 8, 2: 5, 3: 20, 4: 16, 5: 8}
    for n in range(64):
        limit, jobs = 0, 0
        if n in limits:
            limit, jobs = limits[n], 0x0007FFFE
        elif 6 <= n <= 23:
            limit, jobs = 10, 1 << (n - 5)
        elif 32 <= n <= 49:
            limit, jobs = 6, 1 << (n - 31)
        out.append(bytes((n, 0, 0, n)) + struct.pack("<II", limit, jobs))
    return b"".join(out)


class Table(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.mkdtemp()
        self.path = os.path.join(self.dir, "ROM", "169", "83.DAT")
        os.makedirs(os.path.dirname(self.path))
        with open(self.path, "wb") as f: f.write(era_table())

    def tearDown(self):
        shutil.rmtree(self.dir, ignore_errors=True)

    def record(self, n):
        with open(self.path, "rb") as f: raw = f.read()
        return struct.unpack_from("<II", raw, n * 12 + 4)

    def test_both_on_opens_the_eight_groups_and_names_the_jobs(self):
        self.assertEqual(menu.follow_table(self.dir, BOTH), (13, 0))
        self.assertEqual([self.record(n) for n in (0x18, 0x19, 0x1B, 0x1C)], [(10, 1 << 19), (10, 1 << 20), (10, 1 << 21), (10, 1 << 22)])
        self.assertEqual([self.record(n) for n in (0x32, 0x33, 0x35, 0x36)], [(6, 1 << 19), (6, 1 << 20), (6, 1 << 21), (6, 1 << 22)])
        self.assertEqual([self.record(n) for n in (1, 5)], [(8, 0x007FFFFE), (8, 0x007FFFFE)])
        self.assertEqual([self.record(n) for n in (6, 0x17, 0x1A, 0x34, 0x20)], [(10, 2), (10, 1 << 18), (0, 0), (0, 0), (6, 2)])
        self.assertEqual(menu.follow_table(self.dir, BOTH), (0, 0))      # a second PLAY does nothing

    def test_off_gives_the_era_table_back_byte_for_byte(self):
        menu.follow_table(self.dir, BOTH)
        self.assertEqual(menu.follow_table(self.dir, NONE), (0, 13))
        with open(self.path, "rb") as f: self.assertEqual(f.read(), era_table())
        self.assertEqual(menu._records_state(menu.Path(self.dir), menu.TABLE_STATE, 64)[0], {})      # nothing is remembered any more

    def test_one_pair_on_then_the_other_then_the_first_off(self):
        menu.follow_table(self.dir, {"main.ENABLE_SCH_DNC": True, "main.ENABLE_GEO_RUN": False})
        self.assertEqual([self.record(n) for n in (0x18, 0x1B, 1)], [(10, 1 << 19), (0, 0), (8, 0x001FFFFE)])
        menu.follow_table(self.dir, BOTH)
        self.assertEqual(self.record(1), (8, 0x007FFFFE))
        menu.follow_table(self.dir, {"main.ENABLE_SCH_DNC": False, "main.ENABLE_GEO_RUN": True})
        self.assertEqual([self.record(n) for n in (0x18, 0x32, 0x1B, 0x36, 1, 3)], [(0, 0), (0, 0), (10, 1 << 21), (6, 1 << 22), (8, 0x0067FFFE), (20, 0x0067FFFE)])
        menu.follow_table(self.dir, NONE)
        with open(self.path, "rb") as f: self.assertEqual(f.read(), era_table())

    def test_a_record_somebody_changed_since_is_left_alone(self):
        menu.follow_table(self.dir, BOTH)
        with open(self.path, "rb") as f: raw = bytearray(f.read())
        struct.pack_into("<I", raw, 0x18 * 12 + 4, 15)
        with open(self.path, "wb") as f: f.write(raw)
        menu.follow_table(self.dir, NONE)
        self.assertEqual([self.record(n) for n in (0x18, 0x19, 1)], [(15, 1 << 19), (0, 0), (8, 0x0007FFFE)])

    def test_another_table_is_left_alone(self):
        with open(self.path, "wb") as f: f.write(era_table() + b"\0" * 384)      # the game's own size
        self.assertEqual(menu.follow_table(self.dir, BOTH), (0, 0))
        with open(self.path, "rb") as f: self.assertEqual(len(f.read()), 1152)

    @unittest.skipUnless(os.environ.get("XIFO_KIT"), "set XIFO_KIT to an installed kit to check its real files")
    def test_the_real_tables(self):
        kit = os.environ["XIFO_KIT"]
        with open(os.path.join(kit, "Era-DATs", "ROM", "169", "83.DAT"), "rb") as f: era = f.read()
        with open(os.path.join(kit, "dat-backup", "ROM", "169", "83.DAT"), "rb") as f: game = f.read()
        self.assertIsNotNone(menu.table_records(era), "the era table is the one this step knows")
        own = {game[at]: struct.unpack_from("<II", game, at + 4) for at in range(0, len(game), 12)}
        with open(self.path, "wb") as f: f.write(era)
        menu.follow_table(self.dir, BOTH)
        for n in (0x18, 0x19, 0x1B, 0x1C, 0x32, 0x33, 0x35, 0x36):
            self.assertEqual(self.record(n)[1], own[n][1], "category %d is for the job the game's own table names" % n)
            self.assertTrue(own[n][0] >= self.record(n)[0] > 0)
        for n in (1, 2, 3, 4, 5):
            self.assertEqual(self.record(n)[1], own[n][1], "category %d names the jobs the game's own table names" % n)
        menu.follow_table(self.dir, NONE)
        with open(self.path, "rb") as f: self.assertEqual(f.read(), era)


def era_items():
    """As the era set has it: 2048 records; here only the Puppetmaster's two groups are filled."""
    out = []
    for n in range(2048):
        category, place = n // 32, n % 32
        if category == 0x17 and place < 5:
            body = struct.pack("<BB4BI", category, place, 5, 1, 1, 5, 1 << 18)
        elif category == 0x31 and place < 4:
            body = struct.pack("<BB4BI", category, place, 3, 3, 1, 5, 1 << 18)
        else:
            body = struct.pack("<BB4BI", 0, place, 0, 0, 0, 0, 0)
        out.append(struct.pack("<H", n) + body)
    return b"".join(out)


class Items(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.mkdtemp()
        self.path = os.path.join(self.dir, "ROM", "147", "118.DAT")
        os.makedirs(os.path.dirname(self.path))
        with open(self.path, "wb") as f: f.write(era_items())

    def tearDown(self):
        shutil.rmtree(self.dir, ignore_errors=True)

    def record(self, n):
        with open(self.path, "rb") as f: raw = f.read()
        return struct.unpack_from("<HBB4BI", raw, n * 12)

    def test_both_on_gives_each_merit_of_the_four_jobs_a_record(self):
        self.assertEqual(menu.follow_items(self.dir, BOTH), (36, 0))
        self.assertEqual(self.record(0x18 * 32), (0x300, 0x18, 0, 5, 1, 1, 5, 1 << 19))          # Dancer, group 1, the first
        self.assertEqual(self.record(0x19 * 32 + 3), (0x323, 0x19, 3, 5, 1, 1, 5, 1 << 20))      # Scholar, group 1, the last
        self.assertEqual(self.record(0x1B * 32 + 4), (0x364, 0x1B, 4, 5, 1, 1, 5, 1 << 21))      # Geomancer has five
        self.assertEqual(self.record(0x33 * 32 + 5), (0x665, 0x33, 5, 3, 3, 1, 5, 1 << 20))      # Scholar, group 2, has six
        self.assertEqual(self.record(0x36 * 32 + 3), (0x6C3, 0x36, 3, 3, 3, 1, 5, 1 << 22))      # Rune Fencer, group 2
        self.assertEqual(self.record(0x18 * 32 + 4)[1:], (0, 4, 0, 0, 0, 0, 0))                   # Dancer has four: no fifth
        self.assertEqual(self.record(0x1A * 32)[1:], (0, 0, 0, 0, 0, 0, 0))                       # Weapon Skills: not ours
        self.assertEqual(self.record(0x17 * 32), (0x2E0, 0x17, 0, 5, 1, 1, 5, 1 << 18))          # Puppetmaster: as it was
        self.assertEqual(menu.follow_items(self.dir, BOTH), (0, 0))

    def test_one_pair_and_then_off_gives_the_era_table_back_byte_for_byte(self):
        self.assertEqual(menu.follow_items(self.dir, {"main.ENABLE_SCH_DNC": False, "main.ENABLE_GEO_RUN": True}), (18, 0))
        self.assertEqual(self.record(0x18 * 32)[1:], (0, 0, 0, 0, 0, 0, 0))
        self.assertEqual(menu.follow_items(self.dir, NONE), (0, 18))
        with open(self.path, "rb") as f: self.assertEqual(f.read(), era_items())

    def test_another_table_is_left_alone(self):
        with open(self.path, "wb") as f: f.write(era_items() + b"\0" * 12288)     # the game's own size
        self.assertEqual(menu.follow_items(self.dir, BOTH), (0, 0))

    @unittest.skipUnless(os.environ.get("XIFO_KIT"), "set XIFO_KIT to an installed kit to check its real files")
    def test_the_real_tables(self):
        kit = os.environ["XIFO_KIT"]
        with open(os.path.join(kit, "Era-DATs", "ROM", "147", "118.DAT"), "rb") as f: era = f.read()
        with open(os.path.join(kit, "dat-backup", "ROM", "147", "118.DAT"), "rb") as f: game = f.read()
        self.assertIsNotNone(menu.item_records(era), "the era table is the one this step knows")
        with open(self.path, "wb") as f: f.write(era)
        self.assertEqual(menu.follow_items(self.dir, BOTH), (36, 0))
        with open(self.path, "rb") as f: now = f.read()
        ours = 0
        for n in range(2048):
            mine, own = now[n * 12:n * 12 + 12], game[n * 12:n * 12 + 12]
            if mine == era[n * 12:n * 12 + 12]:
                continue
            ours += 1
            self.assertEqual((mine[:4], mine[8:]), (own[:4], own[8:]), "record %d: the category, place and job of the game's own table" % n)
            self.assertNotEqual(own[4], 0, "record %d is a merit in the game's own table" % n)
            if n // 32 < 0x20 and n // 32 in (0x18, 0x19):
                self.assertEqual(mine, own)                          # group 1 of Dancer and Scholar: the very record
        self.assertEqual(ours, 36)
        # and nothing the game's own table has for these eight categories is missing
        for category in (0x18, 0x19, 0x1B, 0x1C, 0x32, 0x33, 0x35, 0x36):
            for place in range(32):
                n = category * 32 + place
                self.assertEqual(bool(game[n * 12 + 4]), bool(now[n * 12 + 4]), "record %d" % n)
        menu.follow_items(self.dir, NONE)
        with open(self.path, "rb") as f: self.assertEqual(f.read(), era)


if __name__ == "__main__":
    unittest.main(verbosity=1)
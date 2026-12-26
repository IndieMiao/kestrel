"""Tests for tools/ui_icons.py (KES-C-79 procedural UI icons).

Run: python3 tools/test_ui_icons.py   (stdlib only; no network, no provider calls)
"""
import hashlib
import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import pngio  # noqa: E402
import ui_icons  # noqa: E402

EXPECTED = {
    'icon_scrap', 'icon_talent_point', 'icon_shard', 'icon_attack', 'icon_cooldown', 'icon_speed',
    'icon_radius', 'icon_wave', 'icon_stage', 'icon_retry', 'icon_armor', 'icon_badge', 'icon_hero',
    'icon_team', 'icon_codex', 'icon_settings', 'icon_back', 'icon_crown', 'icon_fort', 'icon_check',
    # KES-C-100 new gear: slot icons, market and bag
    'icon_helm', 'icon_pauldron', 'icon_boot', 'icon_necklace', 'icon_ring', 'icon_market', 'icon_bag',
}


class BuildTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.icons = ui_icons.build()

    def test_named_icons(self):
        self.assertEqual(set(self.icons), EXPECTED)
        self.assertEqual(len(self.icons), 27)

    def test_size_24(self):
        for name, (w, h, rgba) in self.icons.items():
            self.assertEqual((w, h, len(rgba)), (24, 24, 24 * 24 * 4), name)

    def test_palette_only_and_binary_alpha(self):
        for name, (w, h, rgba) in self.icons.items():
            self.assertEqual(ui_icons.palette_problems(w, h, rgba), [], name)

    def test_outlined_with_margin(self):
        for name, (w, h, rgba) in self.icons.items():
            self.assertEqual(ui_icons.outline_problems(w, h, rgba), 0, name)
            dark = sum(1 for i in range(0, len(rgba), 4)
                       if rgba[i + 3] and tuple(rgba[i:i + 3]) == (0x14, 0x0c, 0x1c))
            self.assertGreater(dark, 20, name)

    def test_icons_distinct(self):
        blobs = [rgba for _w, _h, rgba in self.icons.values()]
        self.assertEqual(len(set(blobs)), len(blobs))

    def test_crown_is_badge_sized(self):
        box = ui_icons.draw('icon_crown').bbox()
        self.assertLessEqual(box[2] - box[0] + 1, 19)
        self.assertLessEqual(box[3] - box[1] + 1, 13)

    def test_deterministic(self):
        self.assertEqual(ui_icons.outputs(), ui_icons.outputs())

    def test_png_roundtrip(self):
        for name, (w, h, rgba) in self.icons.items():
            with tempfile.TemporaryDirectory() as d:
                p = Path(d) / 'x.png'
                p.write_bytes(ui_icons.encode(rgba))
                self.assertEqual(pngio.read_rgba(str(p)), (w, h, bytearray(rgba)), name)


class DiskTest(unittest.TestCase):
    def test_pack_matches_files(self):
        pack = json.loads((ui_icons.OUT_DIR / ui_icons.PACK).read_text(encoding='utf-8'))
        self.assertEqual(pack['schema'], 1)
        self.assertEqual(pack['kind'], 'kestrel.pixel_pack')
        self.assertEqual(pack['group'], 'icons')
        self.assertEqual(pack['card'], 'KES-C-79')
        self.assertEqual(pack['display_scale'], 3)
        self.assertEqual(set(pack['items']), EXPECTED)
        self.assertEqual(list(pack['items']), sorted(pack['items']))
        for name, item in pack['items'].items():
            path = ui_icons.OUT_DIR / item['file']
            self.assertTrue(path.exists(), name)
            self.assertEqual(item['size'], [24, 24])
            self.assertEqual(item['frames'], 1)
            self.assertEqual(item['sha256'], hashlib.sha256(path.read_bytes()).hexdigest(), name)
            w, h, _ = pngio.read_rgba(str(path))
            self.assertEqual((w, h), (24, 24))

    def test_check_passes(self):
        report = ui_icons.check()
        self.assertTrue(report['ok'], report)
        self.assertEqual(report['icons'], 27)
        self.assertEqual(report['provider_requests'], 0)
        self.assertEqual(report['mismatched'], [])

    def test_check_cli_and_mismatch_detection(self):
        r = subprocess.run([sys.executable, str(HERE / 'ui_icons.py'), 'check'], capture_output=True, text=True)
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertTrue(json.loads(r.stdout)['ok'])
        with tempfile.TemporaryDirectory() as d:
            ui_icons.write(d)
            self.assertTrue(ui_icons.check(d)['ok'])
            (Path(d) / 'icon_back.png').write_bytes(b'not a png')
            (Path(d) / 'icon_check.png').unlink()
            rep = ui_icons.check(d)
            self.assertFalse(rep['ok'])
            self.assertEqual(rep['mismatched'], ['icon_back.png'])
            self.assertEqual(rep['missing'], ['icon_check.png'])

    def test_sheet(self):
        with tempfile.TemporaryDirectory() as d:
            out = Path(d) / 'sheet.png'
            names = ui_icons.sheet(out)
            w, h, _ = pngio.read_rgba(str(out))
            self.assertEqual(len(names), 27)
            rows = (27 + 4) // 5
            self.assertEqual((w, h), (5 * 96 + 6 * 8, rows * 96 + (rows + 1) * 8))


if __name__ == '__main__':
    unittest.main()

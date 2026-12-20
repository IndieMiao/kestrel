"""Offline tests for tools/assets.py validate / pack / synth and tools/pngio.py.

Run: python tools/test_assets.py   (stdlib only, no network, no credentials)
"""
import copy
import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import assets  # noqa: E402
import pngio  # noqa: E402

IDLE, RUN, ATTACK, HIT, DOWN = range(5)


def codes(report):
    return [(e['code'], e['field'], Path(e['file']).name) for e in report.errors]


class PngIO(unittest.TestCase):
    def test_roundtrip_all_filters(self):
        w, h = 7, 5
        px = bytearray((x * 37 + y * 11 + c * 53) & 255 for y in range(h) for x in range(w) for c in range(4))
        with tempfile.TemporaryDirectory() as d:
            for f in range(5):
                path = Path(d) / f'f{f}.png'
                pngio.write_rgba(path, w, h, px, filter_type=f)
                self.assertEqual(pngio.read_rgba(path), (w, h, px), f'filter {f}')

    def test_rejects_rgb_and_corrupt(self):
        with tempfile.TemporaryDirectory() as d:
            rgb = Path(d) / 'rgb.png'
            rgb.write_bytes(pngio.encode_rgba(2, 2, bytes(16), color_type=2))
            with self.assertRaises(pngio.PngError) as e:
                pngio.read_rgba(rgb)
            self.assertEqual(e.exception.code, 'png_not_rgba')
            bad = Path(d) / 'bad.png'
            data = bytearray(pngio.encode_rgba(2, 2, bytes(16)))
            data[40] ^= 0xFF
            bad.write_bytes(data)
            with self.assertRaises(pngio.PngError) as e:
                pngio.read_rgba(bad)
            self.assertEqual(e.exception.code, 'png_corrupt')
            cut = Path(d) / 'cut.png'
            cut.write_bytes(pngio.encode_rgba(2, 2, bytes(16))[:-6])
            with self.assertRaises(pngio.PngError) as e:
                pngio.read_rgba(cut)
            self.assertEqual(e.exception.code, 'png_corrupt')


class Contract(unittest.TestCase):
    def test_frame_budget(self):
        c = assets.CONTRACT
        self.assertEqual(c['directions'], ['S', 'SW', 'W', 'NW', 'N', 'NE', 'E', 'SE'])
        self.assertEqual(sum(a['frames'] for a in c['actions'].values()) * len(c['directions']), 272)
        self.assertEqual(c['anchor'], [0.5, 0.82])
        self.assertEqual(c['actions']['attack']['contact_frame'], 4)
        self.assertLessEqual(c['actions']['attack']['contact_frame'], c['actions']['attack']['frames'])
        self.assertEqual([c['actions'][a]['loop'] for a in ('idle', 'run', 'attack', 'hit', 'down')],
                         [True, True, False, False, False])


class Pipeline(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.base = Path(tempfile.mkdtemp(prefix='kes-assets-'))
        info = assets.run_synth(cls.base / 'golden', 'bruno', 'pixel')
        assert info['frames'] == 272 and info['provider_requests'] == 0

    @classmethod
    def tearDownClass(cls):
        shutil.rmtree(cls.base, ignore_errors=True)

    def setUp(self):
        self.dir = self.base / self.id().rsplit('.', 1)[-1]
        shutil.copytree(self.base / 'golden', self.dir)
        self.path = self.dir / 'manifest.json'
        self.m = json.loads(self.path.read_text())

    def frame(self, name):
        return self.dir / 'frames' / name

    def validate(self):
        self.path.write_text(json.dumps(self.m))
        return assets.run_validate(self.path)[0]

    def assertOnly(self, rep, code, field, filename):
        self.assertIn((code, field, filename), codes(rep), codes(rep))
        self.assertTrue(all(e['code'] == code for e in rep.errors), codes(rep))

    # -- validate -------------------------------------------------------
    def test_synth_is_valid(self):
        rep = self.validate()
        self.assertEqual((rep.errors, rep.warnings, rep.frames_checked), ([], [], 272))
        self.assertEqual(rep.as_dict('validate')['provider_requests'], 0)

    def test_size_mismatch(self):
        pngio.write_rgba(self.frame('idle_S_01.png'), 95, 96, bytes([9, 9, 9, 255]) * 95 * 96)
        self.assertOnly(self.validate(), 'frame_size', 'assets[0].rows[0].frames[0]', 'idle_S_01.png')

    def test_render_size_contract(self):
        self.m['content_px'] = [192, 192]
        self.assertIn(('size_contract', 'content_px', 'manifest.json'), codes(self.validate()))

    def test_transparent_frame(self):
        pngio.write_rgba(self.frame('run_W_03.png'), 96, 96, bytes(96 * 96 * 4))
        self.assertOnly(self.validate(), 'transparent_frame', 'assets[1].rows[2].frames[2]', 'run_W_03.png')

    def test_missing_frame_in_row(self):
        self.m['assets'][RUN]['rows'][1]['frames'].pop()
        rep = self.validate()
        self.assertOnly(rep, 'missing_frame', 'assets[1].rows[1].frames', 'manifest.json')
        self.assertIn('[8]', rep.errors[0]['message'])

    def test_missing_frame_file(self):
        self.frame('hit_NE_02.png').unlink()
        self.assertOnly(self.validate(), 'missing_frame', 'assets[3].rows[5].frames[1]', 'hit_NE_02.png')

    def test_missing_row_and_action(self):
        del self.m['assets'][HIT]['rows'][7]
        del self.m['assets'][DOWN]
        rep = self.validate()
        self.assertIn(('missing_row', 'assets[3].rows', 'manifest.json'), codes(rep))
        self.assertIn(('missing_action', 'assets', 'manifest.json'), codes(rep))

    def test_asset_id_errors(self):
        self.m['assets'][IDLE]['asset_id'] = 'hero.bruno.run.pixel.v001'
        self.m['assets'][HIT]['asset_id'] = 'bruno-hit'
        rep = self.validate()
        self.assertIn(('asset_id', 'assets[0].asset_id', 'manifest.json'), codes(rep))
        self.assertIn(('asset_id_duplicate', 'assets[1].asset_id', 'manifest.json'), codes(rep))
        self.assertIn(('asset_id', 'assets[3].asset_id', 'manifest.json'), codes(rep))

    def test_direction_row_order(self):
        rows = self.m['assets'][ATTACK]['rows']
        rows[0], rows[1] = rows[1], rows[0]
        rep = self.validate()
        self.assertOnly(rep, 'direction_order', 'assets[2].rows[0].dir', 'manifest.json')
        self.assertIn(('direction_order', 'assets[2].rows[1].dir', 'manifest.json'), codes(rep))

    def test_manifest_direction_order(self):
        d = self.m['directions']
        d[6], d[2] = d[2], d[6]
        self.assertOnly(self.validate(), 'direction_order', 'directions[2]', 'manifest.json')

    def test_frame_order_in_row(self):
        f = self.m['assets'][RUN]['rows'][4]['frames']
        f[2], f[3] = f[3], f[2]
        rep = self.validate()
        self.assertOnly(rep, 'frame_order', 'assets[1].rows[4].frames[2]', 'run_N_04.png')
        self.assertIn(('frame_order', 'assets[1].rows[4].frames[3]', 'run_N_03.png'), codes(rep))

    def test_duplicate_file_entry(self):
        f = self.m['assets'][IDLE]['rows'][0]['frames']
        f[1] = f[0]
        rep = self.validate()
        self.assertIn(('duplicate_file', 'assets[0].rows[0].frames[1]', 'idle_S_01.png'), codes(rep))

    def test_duplicate_frame_content(self):
        shutil.copyfile(self.frame('attack_E_02.png'), self.frame('attack_E_05.png'))
        rep = self.validate()
        self.assertOnly(rep, 'duplicate_frame', 'assets[2].rows[6].frames[4]', 'attack_E_05.png')
        self.assertIn('assets[2].rows[6].frames[1]', rep.errors[0]['message'])

    def test_edge_pixels(self):
        w, h, px = pngio.read_rgba(self.frame('down_SE_08.png'))
        px[(h - 1) * w * 4 + 40 * 4:(h - 1) * w * 4 + 41 * 4] = bytes((1, 2, 3, 255))
        pngio.write_rgba(self.frame('down_SE_08.png'), w, h, px)
        self.assertOnly(self.validate(), 'edge_pixels', 'assets[4].rows[7].frames[7]', 'down_SE_08.png')

    def test_contract_fields(self):
        self.m['assets'][ATTACK]['fps'] = 12
        self.m['assets'][ATTACK]['contact_frame'] = 3
        self.m['assets'][IDLE]['loop'] = False
        self.m['anchor'] = [0.5, 0.8]
        rep = self.validate()
        for item in [('fps_contract', 'assets[2].fps'), ('contact_frame', 'assets[2].contact_frame'),
                     ('loop_contract', 'assets[0].loop'), ('anchor_contract', 'anchor')]:
            self.assertIn(item + ('manifest.json',), codes(rep))

    def test_not_rgba_frame(self):
        self.frame('idle_N_06.png').write_bytes(pngio.encode_rgba(96, 96, bytes(96 * 96 * 4), color_type=2))
        self.assertOnly(self.validate(), 'png_not_rgba', 'assets[0].rows[4].frames[5]', 'idle_N_06.png')

    def test_bad_types_reported_not_crash(self):
        self.m['content_px'] = None
        self.m['assets'][RUN]['rows'][2] = 'oops'
        rep = self.validate()
        self.assertIn(('size_contract', 'content_px', 'manifest.json'), codes(rep))
        self.assertIn(('direction_unknown', 'assets[1].rows[2].dir', 'manifest.json'), codes(rep))
        self.m['frames_root'] = 7
        self.assertIn(('frames_root', 'frames_root', 'manifest.json'), codes(self.validate()))

    def test_bad_json(self):
        self.path.write_text('{"schema": 1,\n "assets": [}')
        rep = assets.run_validate(self.path)[0]
        self.assertEqual(rep.errors[0]['code'], 'manifest_json')
        self.assertTrue(rep.errors[0]['field'].startswith('line 2'))

    # -- pack -----------------------------------------------------------
    def test_pack_outputs(self):
        out = self.dir / 'pack'
        result = assets.run_pack(self.path, out)
        self.assertTrue(result['ok'], result['errors'])
        self.assertEqual(result['provider_requests'], 0)
        meta = json.loads((out / 'bruno.pixel.anim.json').read_text())
        self.assertEqual(meta['directions'], assets.CONTRACT['directions'])
        self.assertEqual((meta['cell_px'], meta['anchor'], meta['pivot_px']), ([100, 100], [0.5, 0.82], [50.0, 80.72]))
        self.assertEqual(meta['review'], 'pending')
        att = meta['animations']['attack']
        self.assertEqual((att['frames'], att['fps'], att['loop'], att['contact_frame'], att['contact_time_s']),
                         (8, 16, False, 4, 0.1875))
        self.assertEqual(att['rows'], {d: i for i, d in enumerate(meta['directions'])})
        for action, spec in assets.CONTRACT['actions'].items():
            a = meta['animations'][action]
            self.assertEqual((a['frames'], a['fps'], a['loop']), (spec['frames'], spec['fps'], spec['loop']))
            if action != 'attack':
                self.assertIsNone(a['contact_frame'])
        # atlas cell (row SW, column 4) holds attack_SW_04 exactly; padding is transparent
        w, h, atlas = pngio.read_rgba(out / att['atlas'])
        self.assertEqual([w, h], att['atlas_px'])
        self.assertEqual((w, h), (800, 800))
        fw, fh, src = pngio.read_rgba(self.frame('attack_SW_04.png'))
        r, k, cell, pad = 1, 3, 100, 2
        for y in range(fh):
            o = ((r * cell + pad + y) * w + k * cell + pad) * 4
            self.assertEqual(atlas[o:o + fw * 4], src[y * fw * 4:(y + 1) * fw * 4])
        for y in range(h):
            for x in range(w):
                if x % cell in (0, 1, 98, 99) or y % cell in (0, 1, 98, 99):
                    self.assertEqual(atlas[(y * w + x) * 4 + 3], 0)

    def test_pack_refuses_invalid(self):
        self.frame('run_S_01.png').unlink()
        out = self.dir / 'pack'
        result = assets.run_pack(self.path, out)
        self.assertFalse(result['ok'])
        self.assertEqual(result['outputs'], [])
        self.assertFalse(out.exists())


class Cli(unittest.TestCase):
    def run_cli(self, *args):
        env = {k: v for k, v in os.environ.items() if not k.endswith(('_KEY', '_TOKEN', '_SECRET'))}
        return subprocess.run([sys.executable, str(HERE / 'assets.py'), *args], capture_output=True, text=True, env=env)

    def test_generate_defaults_to_dry_run(self):
        cp = self.run_cli('generate', '--route', 'pixel')
        self.assertEqual(cp.returncode, 0, cp.stderr)
        plan = json.loads(cp.stdout)
        self.assertEqual((plan['provider_requests'], plan['frames'], len(plan['tasks'])), (0, 272, 5))

    def test_live_refused(self):
        cp = self.run_cli('generate', '--live')
        self.assertEqual(cp.returncode, 2)
        self.assertIn('live generation is disabled', cp.stderr)

    def test_validate_exit_codes(self):
        with tempfile.TemporaryDirectory() as d:
            self.assertEqual(self.run_cli('synth', '--out', d).returncode, 0)
            ok = self.run_cli('validate', '--manifest', str(Path(d) / 'manifest.json'))
            self.assertEqual(ok.returncode, 0, ok.stdout)
            (Path(d) / 'frames' / 'idle_S_01.png').unlink()
            bad = self.run_cli('validate', '--manifest', str(Path(d) / 'manifest.json'))
            self.assertEqual(bad.returncode, 1)
            report = json.loads(bad.stdout)
            self.assertEqual(report['provider_requests'], 0)
            self.assertEqual(report['errors'][0]['field'], 'assets[0].rows[0].frames[0]')


if __name__ == '__main__':
    assert sys.flags.optimize == 0, 'Run without -O'
    unittest.main(verbosity=2)

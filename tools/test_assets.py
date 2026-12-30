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
from unittest import mock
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

    def test_probe_and_pose_checks(self):
        c = assets.CONTRACT
        self.assertFalse(set(c['probe_actions']) & set(c['actions']), 'probe actions stay out of the 272-frame set')
        self.assertEqual(c['probe_actions']['block'], {'frames': 4, 'fps': 12, 'loop': False})
        foot, shield = c['checks']['foot'], c['checks']['shield']
        known = set(c['actions']) | set(c['probe_actions'])
        self.assertEqual((foot['tolerance_px'], foot['band_px']), (2, 12))
        self.assertTrue(set(foot['actions']) <= known and set(shield['actions']) <= known)
        self.assertNotIn('down', foot['actions'] + shield['actions'])
        self.assertEqual(shield['hand'], 'left')
        self.assertTrue(set(shield['heroes']) <= set(assets.HEROES))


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

    # -- pose: foot point and shield hand ---------------------------------
    def shift(self, name, dx, dy):
        w, h, px = pngio.read_rgba(self.frame(name))
        out = bytearray(len(px))
        for y in range(h):
            for x in range(w):
                sx, sy = x - dx, y - dy
                if 0 <= sx < w and 0 <= sy < h:
                    out[(y * w + x) * 4:(y * w + x) * 4 + 4] = px[(sy * w + sx) * 4:(sy * w + sx) * 4 + 4]
        pngio.write_rgba(self.frame(name), w, h, out)

    def mirror(self, name):
        w, h, px = pngio.read_rgba(self.frame(name))
        out = bytearray(len(px))
        for y in range(h):
            for x in range(w):
                o, s = (y * w + x) * 4, (y * w + w - 1 - x) * 4
                out[o:o + 4] = px[s:s + 4]
        pngio.write_rgba(self.frame(name), w, h, out)

    def test_hand_side(self):
        self.assertEqual([assets.hand_side(d) for d in assets.CONTRACT['directions']], [1, 1, 0, -1, -1, -1, 0, 1])
        self.assertEqual(assets.hand_side('S', 'right'), -1)

    def test_foot_drift(self):
        self.shift('run_SW_05.png', 0, 3)
        self.assertOnly(self.validate(), 'foot_drift', 'assets[1].rows[1].frames[4]', 'run_SW_05.png')

    def test_foot_anchor(self):
        for k in range(1, 9):
            self.shift(f'run_N_{k:02d}.png', 4, 0)
        rep = self.validate()
        self.assertOnly(rep, 'foot_anchor', 'assets[1].rows[4]', 'manifest.json')
        self.assertIn('+4.', rep.errors[0]['message'])

    def test_foot_not_checked_for_attack_and_down(self):
        self.shift('attack_S_04.png', 0, 3)
        self.shift('down_E_02.png', 3, 0)
        self.assertEqual(self.validate().errors, [])

    def test_shield_swapped_hand(self):
        """The pixel shield rule is a warning (contract checks.shield.level): a hint for the look-over."""
        self.assertEqual(assets.CONTRACT['checks']['shield']['level'], 'warning')
        self.mirror('run_S_03.png')
        self.mirror('idle_SW_02.png')
        rep = self.validate()
        self.assertEqual(rep.errors, [])
        warn = [(w['code'], w['field'], Path(w['file']).name) for w in rep.warnings]
        self.assertEqual(sorted(warn), sorted([('shield_side', 'assets[1].rows[0].frames[2]', 'run_S_03.png'),
                                               ('shield_side', 'assets[0].rows[1].frames[1]', 'idle_SW_02.png')]))
        self.assertIn('confirm by looking', rep.warnings[0]['message'])
        with mock.patch.dict(assets.CONTRACT['checks']['shield'], level='error'):
            rep = self.validate()
        self.assertOnly(rep, 'shield_side', 'assets[1].rows[0].frames[2]', 'run_S_03.png')
        self.assertEqual(len(rep.errors), 2)

    def test_shield_side_views_not_judged(self):
        self.mirror('run_W_03.png')
        self.mirror('hit_E_02.png')
        self.assertEqual(self.validate().errors, [])

    def test_shield_missing_and_unchecked(self):
        self.m['shield']['colors'] = [[1, 2, 3]]
        rep = self.validate()
        self.assertEqual(rep.errors, [])
        self.assertTrue(rep.warnings and all(w['code'] == 'shield_missing' for w in rep.warnings))
        del self.m['shield']
        rep = self.validate()
        self.assertEqual(rep.errors, [])
        self.assertEqual({w['code'] for w in rep.warnings}, {'shield_unchecked'})

    def test_m0_subset(self):
        """S, SW, N rows of run plus the probe action block validate on their own."""
        dirs = ['S', 'SW', 'N']
        run = self.m['assets'][RUN]
        run['rows'] = [r for r in run['rows'] if r['dir'] in dirs]
        block = dict(copy.deepcopy(self.m['assets'][HIT]), action='block', asset_id='hero.bruno.block.pixel.v001')
        block['rows'] = []
        for d in dirs:
            names = []
            for k in range(1, 5):
                shutil.copyfile(self.frame(f'hit_{d}_{k:02d}.png'), self.frame(f'block_{d}_{k:02d}.png'))
                names.append(f'block_{d}_{k:02d}.png')
            block['rows'].append({'dir': d, 'frames': names})
        self.m['assets'] = [run, block]
        self.m['directions'] = dirs
        self.path.write_text(json.dumps(self.m))
        rep = assets.run_validate(self.path, directions=dirs, actions=['run', 'block'])[0]
        self.assertEqual((rep.errors, rep.warnings, rep.frames_checked), ([], [], 36))
        self.assertEqual(rep.as_dict('validate')['scope'], {'directions': dirs, 'actions': ['run', 'block']})
        self.assertEqual(len(rep.as_dict('validate')['measurements']), 6)
        # the same manifest fails the full contract, and a wrong block frame count is caught
        full = codes(assets.run_validate(self.path)[0])
        self.assertIn(('direction_missing', 'directions', 'manifest.json'), full)
        self.assertIn(('missing_action', 'assets', 'manifest.json'), full)
        block['frame_count_per_view'] = 6
        self.path.write_text(json.dumps(self.m))
        rep = assets.run_validate(self.path, directions=dirs, actions=['run', 'block'])[0]
        self.assertIn(('frame_count_per_view_contract', 'assets[1].frame_count_per_view', 'manifest.json'), codes(rep))
        for bad in (dict(directions=['N', 'S']), dict(directions=['Q']), dict(actions=['jump']), dict(actions=[])):
            with self.assertRaises(ValueError):
                assets.run_validate(self.path, **bad)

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

    def test_pack_accept_waiver(self):
        w, h, px = pngio.read_rgba(self.frame('run_SW_01.png'))
        px[40 * 4 + 3] = 255                                  # one opaque pixel on the top row
        pngio.write_rgba(self.frame('run_SW_01.png'), w, h, px)
        field = 'assets[1].rows[1].frames[0]'
        out = self.dir / 'pack'
        self.assertFalse(assets.run_pack(self.path, out)['ok'])
        waiver = {'field': field, 'code': 'edge_pixels', 'reason': 'reviewed'}
        result = assets.run_pack(self.path, out, [waiver], 'human: test review')
        self.assertTrue(result['ok'], result['errors'])
        self.assertEqual([(x['code'], x['field'], x['accepted']) for x in result['warnings'] if 'accepted' in x],
                         [('edge_pixels', field, 'reviewed')])
        meta = json.loads((out / 'bruno.pixel.anim.json').read_text())
        self.assertEqual(meta['review'], 'human: test review')
        self.assertEqual([(a['field'], a['code']) for a in meta['accepted']], [(field, 'edge_pixels')])
        # a waiver must match exactly: another code on the same frame, or a stale field, fails the pack
        for bad in ({'field': field, 'code': 'frame_size'}, {'field': 'assets[1].rows[1].frames[1]', 'code': 'edge_pixels'}):
            stale = assets.run_pack(self.path, self.dir / 'pack2', [waiver, bad] if bad['code'] == 'frame_size' else [bad])
            self.assertFalse(stale['ok'])
            self.assertIn('accept_unused', [e['code'] for e in stale['errors']])
            self.assertFalse((self.dir / 'pack2').exists())

    def test_install_compare(self):
        inst, fresh = self.dir / 'installed', self.dir / 'fresh'
        assets.run_pack(self.path, inst, (), 'human: test')
        assets.run_pack(self.path, fresh, (), 'human: test')
        for png in inst.glob('*.png'):
            (inst / (png.name + '.import')).write_text(assets.GODOT_KEEP, encoding='utf-8')
        self.assertEqual(assets._compare_install(fresh, inst), [])
        (inst / 'bruno.pixel.idle.png.import').unlink()
        w, h, px = pngio.read_rgba(inst / 'bruno.pixel.run.png')
        px[(150 * w + 150) * 4:(150 * w + 151) * 4] = bytes((9, 9, 9, 255))
        pngio.write_rgba(inst / 'bruno.pixel.run.png', w, h, px)
        meta = json.loads((inst / 'bruno.pixel.anim.json').read_text())
        meta['animations']['hit']['fps'] = 10
        (inst / 'bruno.pixel.anim.json').write_text(json.dumps(meta))
        diff = '\n'.join(assets._compare_install(fresh, inst))
        for want in ('idle.png.import missing', 'run.png pixels differ', 'run: atlas_sha256 does not match',
                     'anim.json differs'):
            self.assertIn(want, diff)
        (inst / 'bruno.pixel.hit.png').unlink()
        self.assertIn('files', assets._compare_install(fresh, inst)[0])

    def test_pack_refuses_invalid(self):
        self.frame('run_S_01.png').unlink()
        out = self.dir / 'pack'
        result = assets.run_pack(self.path, out)
        self.assertFalse(result['ok'])
        self.assertEqual(result['outputs'], [])
        self.assertFalse(out.exists())


GREEN, INK = (0x5a, 0xa8, 0x3c), (0x14, 0x0c, 0x1c)
PALETTE = ['#5aa83c', '#140c1c', '#f2ece4']


def pixel_frame(n, k, ground):
    """n x n palette figure: body x n/2-4 .. n/2+3, feet on row ground-1, one ink marker that moves with k."""
    px = bytearray(n * n * 4)
    for y in range(ground - 20, ground):
        for x in range(n // 2 - 4, n // 2 + 4):
            px[(y * n + x) * 4:(y * n + x) * 4 + 4] = bytes(GREEN + (255,))
    x, y = n // 2 - 3 + k % 6, ground - 18 + k // 6
    px[(y * n + x) * 4:(y * n + x) * 4 + 4] = bytes(INK + (255,))
    return px


class PixelRoutes(unittest.TestCase):
    """KES-C-36: pixel32 / pixel64 routes with their own anchor, mob and boss subjects, palette checks, props."""

    def setUp(self):
        self.dir = Path(tempfile.mkdtemp(prefix='kes-pixel-'))

    def tearDown(self):
        shutil.rmtree(self.dir, ignore_errors=True)

    def mob(self, sid='goblin', route='pixel32', kind='mob'):
        n = assets.CONTRACT['routes'][route]['content_px'][0]
        ground = round(assets.route_anchor(route)[1] * n)
        (self.dir / 'frames').mkdir(exist_ok=True)
        acts, k0 = [], 0
        for action in ('idle', 'attack', 'hit', 'down'):
            spec = assets.action_spec(action)
            names = []
            for k in range(spec['frames']):
                name = f'{action}_W_{k + 1:02d}.png'
                pngio.write_rgba(self.dir / 'frames' / name, n, n, pixel_frame(n, k0 + k, ground))
                names.append(name)
            k0 += spec['frames']
            acts.append({'asset_id': f'{kind}.{sid}.{action}.{route}.v001', 'action': action,
                         'frame_count_per_view': spec['frames'], 'fps': spec['fps'], 'loop': spec['loop'],
                         'contact_frame': spec.get('contact_frame'), 'rows': [{'dir': 'W', 'frames': names}]})
        m = {'schema': 1, 'hero': sid, 'route': route, 'directions': ['W'], 'content_px': [n, n],
             'padding_px': assets.CONTRACT['padding_px'], 'anchor': assets.route_anchor(route), 'frames_root': 'frames',
             'palette': {'name': 't', 'colors': PALETTE, 'alpha_cut': 128}, 'assets': acts}
        path = self.dir / 'manifest.json'
        path.write_text(json.dumps(m))
        return path, m

    def check(self, path):
        return assets.run_validate(path, directions=['W'], actions=['idle', 'attack', 'hit', 'down'])[0]

    def test_routes(self):
        r = assets.CONTRACT['routes']
        self.assertEqual((r['pixel32']['content_px'], r['pixel64']['content_px']), ([32, 32], [64, 64]))
        self.assertEqual(assets.route_anchor('pixel32'), [0.5, 0.94])
        self.assertEqual(assets.route_anchor('pixel'), assets.CONTRACT['anchor'])
        self.assertEqual(assets.action_spec('cast'), {'frames': 8, 'fps': 12, 'loop': False})
        self.assertTrue({'goblin', 'guard', 'archer', 'runner', 'ogre'} <= set(assets.MOBS))

    def test_mob_subset_is_valid(self):
        path, _ = self.mob()
        rep = self.check(path)
        self.assertEqual(rep.errors, [], codes(rep))
        self.assertEqual(rep.frames_checked, 26)

    def test_boss_route(self):
        path, _ = self.mob('ogre', 'pixel64', 'boss')
        self.assertEqual(self.check(path).errors, [])

    def test_global_anchor_rejected_on_pixel32(self):
        path, m = self.mob()
        m['anchor'] = assets.CONTRACT['anchor']
        path.write_text(json.dumps(m))
        self.assertIn('anchor_contract', [c for c, _, _ in codes(self.check(path))])

    def test_unknown_subject_and_kind_prefix(self):
        path, m = self.mob()
        m['hero'] = 'dragon'
        m['assets'][0]['asset_id'] = 'npc.dragon.idle.pixel32.v001'
        path.write_text(json.dumps(m))
        got = [c for c, _, _ in codes(self.check(path))]
        self.assertIn('hero_unknown', got)
        self.assertIn('asset_id', got)

    def test_palette_and_alpha(self):
        path, _ = self.mob()
        f = self.dir / 'frames' / 'idle_W_02.png'
        w, h, px = pngio.read_rgba(f)
        o = (24 * w + 15) * 4
        px[o:o + 4] = bytes((1, 2, 3, 255))
        o = (24 * w + 16) * 4
        px[o + 3] = 100
        pngio.write_rgba(f, w, h, px)
        got = {(c, fld) for c, fld, _ in codes(self.check(path))}
        self.assertEqual(got, {('off_palette', 'assets[0].rows[0].frames[1]'),
                               ('alpha_not_binary', 'assets[0].rows[0].frames[1]')})

    def props(self, items):
        m = {'schema': 1, 'kind': 'kestrel.pixel_props', 'palette': {'colors': PALETTE}, 'items': items}
        path = self.dir / 'props.json'
        path.write_text(json.dumps(m))
        return assets.run_validate_props(path)

    def test_props(self):
        opaque = bytes(GREEN + (255,)) * (8 * 6)
        pngio.write_rgba(self.dir / 'bg.png', 8, 6, opaque)
        pngio.write_rgba(self.dir / 'icon.png', 8, 8, bytes(GREEN + (255,)) * 64)
        holed = bytearray(opaque)
        holed[3] = 0
        pngio.write_rgba(self.dir / 'hole.png', 8, 6, holed)
        for k in range(3):
            pngio.write_rgba(self.dir / f'fx_{k}.png', 32, 32, pixel_frame(32, k % 2, 28))
        r = self.props([{'id': 'bg', 'file': 'bg.png', 'size': [8, 6], 'opaque': True},
                        {'id': 'icon', 'file': 'icon.png', 'size': [8, 8]},
                        {'id': 'fx', 'frames': ['fx_0.png', 'fx_1.png', 'fx_2.png'], 'size': [32, 32]}])
        self.assertTrue(r['ok'], r['errors'])
        self.assertEqual((r['items_checked'], r['frames_checked'], r['provider_requests']), (3, 5, 0))
        self.assertEqual(sorted({w['code'] for w in r['warnings']}), ['duplicate_frame', 'edge_pixels'])
        r = self.props([{'id': 'bg', 'file': 'hole.png', 'size': [8, 6], 'opaque': True},
                        {'id': 'icon', 'file': 'icon.png', 'size': [16, 16]},
                        {'id': 'gone', 'file': 'nope.png'}])
        self.assertEqual(sorted(e['code'] for e in r['errors']), ['background_hole', 'frame_size', 'missing_frame'])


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
        self.assertIn('needs --provider pixellab', cp.stderr)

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
            bad = self.run_cli('validate', '--manifest', str(Path(d) / 'manifest.json'), '--directions', 'N,S')
            self.assertEqual(bad.returncode, 2)
            self.assertIn('in order', bad.stderr)


class Install37(unittest.TestCase):
    """KES-C-37: mob / boss sets pack on their own rows and actions; prop groups pack to strips with
    metadata; the committed game/assets copies match a fresh install."""
    ROOT = HERE.parent

    def setUp(self):
        self.dir = Path(tempfile.mkdtemp(prefix='kes-test37-'))

    def tearDown(self):
        shutil.rmtree(self.dir, ignore_errors=True)

    def test_mob_scope_and_pack(self):
        goblin = self.ROOT / 'art/source/pixelart/full/mobs/goblin/manifest.json'
        ogre = self.ROOT / 'art/source/pixelart/full/boss/ogre/manifest.json'
        self.assertEqual(assets.pack_scope(goblin), (['W'], ['idle', 'attack', 'hit', 'down']))
        self.assertEqual(assets.pack_scope(ogre), (['W'], ['idle', 'attack', 'hit', 'down', 'cast']))
        self.assertEqual(assets.pack_scope(self.ROOT / 'art/source/pixelart/full/heroes/bruno/manifest.json'), (None, None))
        r = assets.run_pack(ogre, self.dir / 'ogre', (), 'human: test')
        self.assertTrue(r['ok'], r['errors'])
        meta = json.loads((self.dir / 'ogre' / 'ogre.pixel64.anim.json').read_text(encoding='utf-8'))
        self.assertEqual((meta['directions'], meta['cell_px'], meta['anchor']), (['W'], [68, 68], [0.5, 0.94]))
        self.assertEqual(list(meta['animations']), ['idle', 'attack', 'hit', 'down', 'cast'])
        cast = meta['animations']['cast']
        self.assertEqual((cast['frames'], cast['atlas_px'], cast['rows']), (8, [8 * 68, 68], {'W': 0}))

    def test_props_pack(self):
        fx = self.ROOT / 'art/source/pixelart/full/fx/manifest.json'
        r = assets.pack_props(fx, self.dir / 'fx', 'fx')
        self.assertTrue(r['ok'], r['errors'])
        meta = json.loads((self.dir / 'fx' / 'fx.pixel.json').read_text(encoding='utf-8'))
        self.assertEqual((meta['kind'], meta['group'], meta['display_scale']), ('kestrel.pixel_pack', 'fx', 3))
        burn = meta['items']['burn']
        self.assertEqual((burn['size'], burn['frames'], burn['fps'], burn['loop'], burn['anchor']), ([32, 32], 8, 10, True, [16, 30]))
        w, h, px = pngio.read_rgba(self.dir / 'fx' / 'burn.png')
        self.assertEqual((w, h), (32 * 8, 32))
        # frame k of the strip is frame k of the source, byte for byte
        src = json.loads(fx.read_text(encoding='utf-8'))
        item = next(i for i in src['items'] if i['id'] == 'burn')
        fw, fh, fpx = pngio.read_rgba(fx.parent / item['frames'][3])
        row = lambda y: px[(y * w + 3 * 32) * 4:(y * w + 4 * 32) * 4]  # noqa: E731
        self.assertEqual(b''.join(row(y) for y in range(32)), bytes(fpx))
        ui = assets.pack_props(self.ROOT / 'art/source/pixelart/full/ui/manifest.json', self.dir / 'ui', 'ui')
        meta = json.loads((self.dir / 'ui' / 'ui.pixel.json').read_text(encoding='utf-8'))
        self.assertTrue(ui['ok'])
        self.assertEqual((meta['items']['panel']['frames'], 'fps' in meta['items']['panel']), (1, False))

    def test_installed_matches(self):
        r = assets.run_install(check=True)
        self.assertTrue(r['ok'], json.dumps(r, indent=1)[:2000])
        self.assertEqual((len(r['heroes']), len(r['mobs']), sorted(r['props'])), (4, 9, ['bg', 'fx', 'proj', 'ui']))   # KES-C-131: + spider, skeleton
        self.assertTrue(r['font']['ok'])
        penny = r['heroes']['penny']['accepted']
        self.assertEqual([(w['field'], w['code']) for w in penny], [('assets[0].rows[4].frames[3]', 'edge_pixels')])
        spider = r['mobs']['spider']['accepted']
        self.assertEqual([(w['field'], w['code']) for w in spider], [('assets[1].rows[0].frames[%d]' % k, 'edge_pixels') for k in (3, 4, 5)])


if __name__ == '__main__':
    assert sys.flags.optimize == 0, 'Run without -O'
    unittest.main(verbosity=2)

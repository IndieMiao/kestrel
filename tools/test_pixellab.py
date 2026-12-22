"""Offline tests for tools/pixellab.py (KES-C-22) against a fake PixelLab transport, plus pngio.decode_any
and the committed cache under art/source/pixellab.

Run: python tools/test_pixellab.py   (stdlib only; no network, no credentials, no provider calls)
"""
import base64
import contextlib
import copy
import io
import json
import struct
import subprocess
import sys
import tempfile
import threading
import unittest
import zlib
from pathlib import Path
from urllib.parse import urlsplit

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import assets  # noqa: E402
import pixellab  # noqa: E402
import pngio  # noqa: E402

KEY = 'pl-test-SENTINEL-7f3a9c'
GOLD = [222, 180, 70]
ROT = ['S', 'SE', 'E', 'NE', 'N', 'NW', 'W', 'SW']
NAME_DIR = {v: k for k, v in pixellab.DIR_NAMES.items()}
JOINTS = ['NOSE', 'NECK', 'RIGHT SHOULDER', 'RIGHT ELBOW', 'RIGHT ARM', 'LEFT SHOULDER', 'LEFT ELBOW', 'LEFT ARM',
          'RIGHT HIP', 'RIGHT KNEE', 'RIGHT LEG', 'LEFT HIP', 'LEFT KNEE', 'LEFT LEG', 'RIGHT EYE', 'LEFT EYE',
          'RIGHT EAR', 'LEFT EAR']


def profile(**over):
    p = copy.deepcopy(pixellab.load_profile())
    p['heroes']['bruno']['shield'] = {'colors': [GOLD], 'tolerance': 0}
    p['animator'] = {'default': 'text'}         # text path by default; skeleton tests opt in
    p['http']['retry_wait_s'] = 0
    p['poll']['interval_s'] = 0
    p['run_card'] = 'KES-C-76'                  # main sets it from --card
    p.update(over)
    return p


def frame_png(action, d, k, dx=0, dy=0, mirror=False, blank=False):
    w, h, px = assets.draw_frame('bruno', 'pixel', action, d, k)
    out = bytearray(len(px))
    if not blank:
        for y in range(h):
            for x in range(w):
                sx = w - 1 - x if mirror else x
                tx, ty = x + dx, y + dy
                if 0 <= tx < w and 0 <= ty < h:
                    out[(ty * w + tx) * 4:(ty * w + tx) * 4 + 4] = px[(y * w + sx) * 4:(y * w + sx) * 4 + 4]
    return pngio.encode_rgba(w, h, out)


def b64(png):
    return {'type': 'base64', 'base64': base64.b64encode(png).decode(), 'format': 'png'}


def skeleton(dx=0.0, dy=0.0):
    return [{'label': n, 'x': round(0.3 + 0.02 * i + dx, 4), 'y': round(0.2 + 0.03 * i + dy, 4), 'z_index': 0}
            for i, n in enumerate(JOINTS)]


class FakePixelLab:
    """Enough of /v2: pixen, 8 rotations, animate-with-text-v3, estimate-skeleton, animate-with-skeleton-v3,
    background jobs, balance. Text animations come back offset by `offset` with the reference frame first.
    Skeleton written motion drifts the whole body by k px per frame; sent keypoints move the body by their
    ankle offset from the first frame, so pinned keypoints come back without drift."""

    def __init__(self, p, offset=(5, -3), fail=None, job_fail_once=(), blank_once=(), jitter=(), usage_gen=3, spec=None,
                 credit=4.76):
        self.spec = spec
        self.credit = credit                  # GET /balance credits.usd (constant: the session counts its own spending)
        self.log = []
        self.lock = threading.RLock()
        self.jobs = {}
        self.by_hash = {}
        self.offset = offset
        self.fail = dict(fail or {})          # path -> remaining 503 responses
        self.job_fail_once = set(job_fail_once)
        self.blank_once = set(blank_once)     # {(action, dir)}: one transparent frame, once
        self.jitter = set(jitter)             # {(action, dir)}: per-frame foot jitter on every take
        self.usage_gen = usage_gen
        self.prompts = {pixellab.action_prompt(p, h, a, d): (a, d)
                        for h in p['heroes'] for a in p['actions'] for d in p['directions']}
        self.labels = {v: k for k, v in p['skeleton']['labels'].items()}

    def __call__(self, method, url, headers, body, timeout):
        u = urlsplit(url)
        with self.lock:
            self.log.append((method, u.hostname, u.path, dict(headers)))
        if u.hostname != 'api.pixellab.ai':
            return 404, b''
        if u.path == '/v2/openapi.json':
            return (200, self.spec) if self.spec else (503, b'')
        if headers.get('Authorization') != 'Bearer ' + KEY:
            return 401, json.dumps({'detail': 'bad token ' + headers.get('Authorization', '')}).encode()
        path = u.path[len('/v2'):]
        with self.lock:
            if self.fail.get(path):
                self.fail[path] -= 1
                return 503, ('upstream busy; echo Bearer ' + KEY).encode()
        req = json.loads(body) if body else {}
        if path == '/balance':
            return 200, json.dumps({'credits': {'usd': self.credit}, 'subscription': {'status': 'none', 'generations': 0}}).encode()
        if path == '/create-image-pixen':
            png = frame_png('idle', 'S', 0)
            self.by_hash[pixellab.sha(png)] = 'S'
            return 200, json.dumps({'image': b64(png), 'usage': {'type': 'usd', 'usd': 0.01}}).encode()
        if path == '/generate-8-rotations-v3':
            imgs = []
            for d in ROT:
                png = frame_png('idle', d, 0)
                self.by_hash.setdefault(pixellab.sha(png), d)
                imgs.append(b64(png))
            return self._job({'images': imgs})
        if path == '/estimate-skeleton':
            self.by_hash[pixellab.sha(base64.b64decode(req['image']['base64']))]
            return 200, json.dumps({'keypoints': skeleton(), 'usage': {'type': 'usd', 'usd': 0.0008}}).encode()
        if path == '/animate-with-text-v3':
            d = self.by_hash[pixellab.sha(base64.b64decode(req['first_frame']['base64']))]
            action, d2 = self.prompts[req['action']]
            assert d2 == d, (d, d2)
            return self._anim(action, d, req['frame_count'], ref=True)
        if path == '/animate-with-skeleton-v3':
            d = NAME_DIR[req['direction']]
            assert self.by_hash[pixellab.sha(base64.b64decode(req['first_frame']['base64']))] == d
            action = self.labels[req['action']]
            if req.get('keypoints'):
                ref = {k['label']: k for k in req['first_frame_keypoints']}
                shifts = [round((k0['x'] - ref['LEFT LEG']['x']) * 80) for k0 in
                          [{x['label']: x for x in kp}['LEFT LEG'] for kp in req['keypoints']]]
                return self._anim(action, d, len(req['keypoints']), shifts=shifts)
            n = req['write_motion_frames']
            kps = [skeleton(dx=0.025 * k) for k in range(n)]
            return self._anim(action, d, n, shifts=[round(0.025 * k * 80) for k in range(n)],
                              extra={'keypoints': kps, 'motion_label': req['action']})
        if path.startswith('/background-jobs/'):
            with self.lock:
                job = self.jobs[path.rsplit('/', 1)[1]]
                job['polls'] += 1
                polls = job['polls']
            if polls == 1:
                return 200, json.dumps({'id': job['id'], 'status': 'processing', 'created_at': 't',
                                        'last_response': {'queue_position': 1}}).encode()
            st = 'failed' if job['failed'] else 'completed'
            last = {'detail': 'model error, Bearer ' + KEY} if job['failed'] else job['result']
            return 200, json.dumps({'id': job['id'], 'status': st, 'created_at': 't', 'last_response': last,
                                    'usage': {'type': 'generations', 'generations': self.usage_gen}}).encode()
        return 404, b'{}'

    def _anim(self, action, d, n, ref=False, shifts=None, extra=None):
        with self.lock:
            if (action, d) in self.job_fail_once:
                self.job_fail_once.discard((action, d))
                return self._job(None, failed=True)
            blank = (action, d) in self.blank_once
            self.blank_once.discard((action, d))
        jit = (action, d) in self.jitter
        frames = [b64(frame_png('idle', d, 0))] if ref else []
        for k in range(n):
            dx = self.offset[0] + (shifts[k] if shifts else 0) + ((k % 3) * 2 if jit else 0)
            frames.append(b64(frame_png(action, d, k, dx, self.offset[1], blank=blank and k == 1)))
        return self._job(dict({'images': frames}, **(extra or {})))

    def _job(self, result, failed=False):
        with self.lock:
            jid = f'job-{len(self.jobs) + 1}'
            self.jobs[jid] = {'id': jid, 'result': result, 'failed': failed, 'polls': 0}
        return 200, json.dumps({'background_job_id': jid, 'status': 'processing', 'usage': None}).encode()


class Clock:
    def __init__(self):
        self.t = 0.0
        self.lock = threading.Lock()

    def __call__(self):
        with self.lock:
            self.t += 0.5
            return self.t


def files_contain(root, needle):
    return [str(f) for f in Path(root).rglob('*') if f.is_file() and needle.encode() in f.read_bytes()]


class DecodeAny(unittest.TestCase):
    def test_rgba_and_rgb(self):
        w, h = 5, 3
        px = bytearray((x * 41 + y * 7 + c * 13) & 255 for y in range(h) for x in range(w) for c in range(4))
        for f in range(5):
            self.assertEqual(pngio.decode_any(pngio.encode_rgba(w, h, px, filter_type=f)), (w, h, px))
        rgb = pngio.decode_any(pngio.encode_rgba(w, h, px, color_type=2))[2]
        self.assertEqual(rgb[3::4], bytes([255]) * w * h)
        self.assertEqual(rgb[0::4], px[0::4])

    def test_indexed_with_trns_and_gray_alpha(self):
        def chunk(kind, body):
            return struct.pack('>I', len(body)) + kind + body + struct.pack('>I', zlib.crc32(kind + body))

        def png(w, h, ctype, rows, extra=b''):
            raw = b''.join(b'\x00' + r for r in rows)
            return (pngio.SIGNATURE + chunk(b'IHDR', struct.pack('>IIBBBBB', w, h, 8, ctype, 0, 0, 0)) + extra
                    + chunk(b'IDAT', zlib.compress(raw)) + chunk(b'IEND', b''))
        extra = chunk(b'PLTE', bytes([10, 20, 30, 200, 100, 50])) + chunk(b'tRNS', bytes([0]))
        self.assertEqual(pngio.decode_any(png(2, 1, 3, [bytes([0, 1])], extra))[2],
                         bytearray([10, 20, 30, 0, 200, 100, 50, 255]))
        self.assertEqual(pngio.decode_any(png(2, 1, 4, [bytes([9, 128, 77, 255])]))[2],
                         bytearray([9, 9, 9, 128, 77, 77, 77, 255]))
        with self.assertRaises(pngio.PngError):
            pngio.decode_any(b'nope')


class Profile(unittest.TestCase):
    def test_profile_matches_contract_and_rules(self):
        p = pixellab.load_profile()
        self.assertEqual(p['directions'], assets.CONTRACT['directions'])
        self.assertEqual(list(p['actions']), list(assets.CONTRACT['actions']))
        self.assertEqual(sorted(p['rotation_order']), sorted(p['directions']))
        self.assertEqual(set(p['direction_words']), set(p['directions']))
        self.assertEqual(sorted(p['heroes']), sorted(assets.HEROES))
        self.assertEqual(p['image_size'], [80, 80])                 # memory rule 2: 80 generated, padded to 96
        for gone in ('budget_usd', 'owner_cap_usd'):                 # KES-C-76: the account is the limit
            self.assertNotIn(gone, p)
        self.assertTrue(0 < p['stop_margin_usd'] < 1)
        self.assertNotIn('key_env', p)                               # memory rule 5: no plain env var
        self.assertEqual(set(p['typical_usd']), set(p['ceiling_generations']))
        self.assertTrue(set(p['frame_align']['actions']) <= set(assets.CONTRACT['checks']['foot']['actions']))
        self.assertNotIn('shield_side', p['retry_codes'])            # shield rule is a hint, not a retry reason
        self.assertEqual(p['animator']['idle'], 'skeleton')          # KES-C-22 trial decision
        for kind in [v for k, v in p['animator'].items() if k != 'note']:
            self.assertIn(kind, ('text', 'skeleton', 'skeleton_pinned'))
        self.assertEqual(set(p['skeleton']['labels']), set(p['actions']))
        self.assertTrue(set(p['skeleton']['trial_rows']) <= set(pixellab.action_keys(p)))
        seeds = [h['seed'] for h in p['heroes'].values()]
        self.assertEqual(len(set(seeds)), len(seeds))
        for hero, h in p['heroes'].items():
            for field in ('base', 'look', 'hold', 'attack', 'weapon_hand'):
                self.assertTrue(h.get(field), (hero, field))
            self.assertIn('RIGHT hand', h['base'])                   # held item named explicitly in the base
            for a in p['actions']:
                for d in p['directions']:
                    self.assertNotIn('{', pixellab.action_prompt(p, hero, a, d))
        prompts = {pixellab.action_prompt(p, h, a, d) for h in p['heroes'] for a in p['actions'] for d in p['directions']}
        self.assertEqual(len(prompts), len(p['heroes']) * 40)

    def test_plan_is_offline_keyless_and_fits(self):
        out = Path(tempfile.mkdtemp(prefix='kes-pl-'))

        def boom(*a):
            raise AssertionError('no request in dry-run')
        with contextlib.redirect_stdout(io.StringIO()) as buf:
            code = pixellab.main(['--out', str(out / 'w'), '--cache', str(out / 'c'), 'plan'], transport=boom, environ={})
        self.assertEqual(code, 0)
        plan = json.loads(buf.getvalue())
        self.assertEqual((plan['provider_requests'], plan['first_pass_calls']), (0, 4 * (42 + 8)))   # idle: estimate + skeleton per direction
        self.assertNotIn('fits_budget', plan)                       # no card cap; the balance is read at --live
        self.assertEqual(plan['spend_limit'], pixellab.SPEND_LIMIT)
        self.assertEqual([c['step'] for c in plan['calls'][:4]], ['base', 'rotations', 'skeleton_estimate', 'animate'])
        self.assertEqual((plan['calls'][3]['action'], plan['calls'][3]['dir'], plan['calls'][3]['seed'],
                          plan['calls'][3]['model']), ('idle', 'S', 1103, 'animate-with-skeleton-v3'))
        self.assertEqual(sum(c['model'] == 'animate-with-text-v3' for c in plan['calls']), 4 * 32)
        self.assertFalse(out.exists() and any(out.iterdir()))
        with contextlib.redirect_stdout(io.StringIO()):          # run / trial without --live are the same dry-run
            for cmd in (['run', '--hero', 'penny'], ['trial', '--hero', 'bruno']):
                self.assertEqual(pixellab.main(['--out', str(out / 'w'), '--cache', str(out / 'c')] + cmd,
                                               transport=boom, environ={}), 0)

    def test_skeleton_plan_counts(self):
        p = profile()
        p['animator'].update(idle='skeleton', run='skeleton_pinned')
        calls = pixellab.plan(p, ['bruno'])['calls']
        models = [c['model'] for c in calls]
        self.assertEqual(models.count('estimate-skeleton'), 16)
        self.assertEqual(models.count('animate-with-skeleton-v3'), 8 + 16)
        self.assertEqual(models.count('animate-with-text-v3'), 24)

    def test_apicheck_real_shape(self):
        def body(props, required):
            return {'requestBody': {'content': {'application/json': {'schema': {'properties': props, 'required': required}}}}}
        p = profile()
        sent = pixellab.sample_bodies(p)
        paths = {}
        for path, bodies in sent.items():
            props = {k: {} for b in bodies for k in b}
            if 'view' in props:
                props['view'] = {'anyOf': [{'$ref': '#/components/schemas/View'}, {'type': 'null'}]}
            if 'direction' in props and path == '/animate-with-skeleton-v3':
                props['direction'] = {'enum': list(pixellab.DIR_NAMES.values())}
            paths[path] = {'post': body(props, [next(iter(bodies[0]))])}
        paths.update({'/background-jobs/{job_id}': {'get': {}}, '/balance': {'get': {}}})
        spec = {'info': {'version': 't'}, 'components': {'schemas': {'View': {'enum': ['side', 'low top-down', 'high top-down']}}},
                'paths': paths}
        res = pixellab.apicheck(p, json.dumps(spec).encode())
        self.assertEqual((res['ok'], res['problems'], res['provider_requests']), (True, [], 0))
        del spec['paths']['/balance']
        del spec['paths']['/estimate-skeleton']['post']['requestBody']['content']['application/json']['schema']['properties']['image']
        spec['paths']['/animate-with-skeleton-v3']['post']['requestBody']['content']['application/json']['schema']['required'].append('rig')
        res = pixellab.apicheck(profile(view='top'), json.dumps(spec).encode())
        self.assertEqual(sorted(res['problems']), sorted([
            'GET /balance missing', "/estimate-skeleton: field 'image' not in spec",
            "/animate-with-skeleton-v3: required field 'rig' not sent",
            "/animate-with-skeleton-v3: view='top' not in ['high top-down', 'low top-down', 'side']",
            "/create-image-pixen: view='top' not in ['high top-down', 'low top-down', 'side']"]))

    def test_pin_feet(self):
        first = skeleton()
        frames = [skeleton(dx=0.05, dy=-0.02), skeleton(dx=-0.1)]
        frames[1][10]['y'] += 0.04           # RIGHT LEG lower than the left: lowest ankle sets the ground
        pinned, shifts = pixellab.pin_feet(first, frames)
        ank = lambda kps: [k for k in kps if k['label'] in pixellab.ANKLES]  # noqa: E731
        tx, ty = sum(k['x'] for k in ank(first)) / 2, max(k['y'] for k in ank(first))
        for kps in pinned:
            a = ank(kps)
            self.assertAlmostEqual(sum(k['x'] for k in a) / 2, tx, places=3)
            self.assertAlmostEqual(max(k['y'] for k in a), ty, places=3)
            self.assertEqual(len(kps), 18)
            self.assertTrue(all(0 <= k['x'] <= 1 and 0 <= k['y'] <= 1 and isinstance(k['z_index'], int) for k in kps))
        self.assertEqual(shifts[0], [-0.05, 0.02])
        with self.assertRaises(ValueError):
            pixellab.pin_feet(first, [skeleton()[:5]])

    def test_strip_shadow(self):
        cfg = pixellab.load_profile()['strip_shadow']
        w = h = 40
        px = bytearray(w * h * 4)

        def box(x0, x1, y0, y1, rgb):
            for y in range(y0, y1):
                for x in range(x0, x1):
                    px[(y * w + x) * 4:(y * w + x) * 4 + 4] = bytes(rgb + [255])
        box(10, 30, 2, 36, [0, 0, 0])
        box(12, 28, 4, 34, [93, 94, 93])
        box(12, 28, 4, 12, [40, 60, 160])
        box(4, 36, 34, 39, [93, 94, 93])
        box(16, 24, 30, 38, [98, 60, 23])
        f, n, c = pixellab.strip_shadow((w, h, px), cfg)
        self.assertEqual(c, [93, 94, 93])
        self.assertEqual(f[2][(37 * w + 5) * 4 + 3], 0)
        self.assertEqual(f[2][(14 * w + 13) * 4:(14 * w + 13) * 4 + 3], bytes([93, 94, 93]))
        self.assertGreater(n, 100)

    def test_source_edge(self):
        w = h = 10
        px = bytearray(w * h * 4)
        self.assertEqual(pixellab.source_edge((w, h, px)), 0)
        px[(0 * w + 4) * 4 + 3] = 255            # top row: the generator cut the sprite here
        px[(5 * w + 9) * 4 + 3] = 255            # right column
        px[(5 * w + 5) * 4 + 3] = 255            # inside: not counted
        self.assertEqual(pixellab.source_edge((w, h, px)), 2)

    def test_row_anchor_measured_on_the_contract_canvas(self):
        """An 80 px source is anchored by the 96 px foot band, so validate sees the row on the anchor."""
        w96, h96, px = assets.draw_frame('bruno', 'pixel', 'idle', 'SW', 0)
        src = (80, 80, bytearray(px[(y * w96 + x) * 4 + c] for y in range(8, 88) for x in range(8, 88) for c in range(4)))
        # widen the lowest 2 rows to one side: the 10-row and 12-row band means now differ
        for y in range(80):
            if max(src[2][(y * 80 + x) * 4 + 3] for x in range(80)):
                low = y
        for y in (low - 1, low):
            for x in range(52, 62):
                src[2][(y * 80 + x) * 4:(y * 80 + x) * 4 + 4] = bytes([90, 60, 40, 255])
        pxs, info = pixellab.normalize_row([src] * 6, 96, 96, assets.CONTRACT['anchor'])
        fx, fg = pixellab._foot(96, 96, pxs[0])
        self.assertLessEqual(abs(fx - 48), 0.5)
        self.assertLessEqual(abs(fg - 78.72), 0.5)

    def test_normalize_row_frame_align(self):
        frames = [pngio.decode_any(frame_png('run', 'S', k, (k % 3) * 2, 0)) for k in range(8)]
        _, row = pixellab.normalize_row(frames, 96, 96, assets.CONTRACT['anchor'])
        self.assertEqual(row['align'], 'row')
        self.assertGreater(max(row['drift_row_px']), 2)
        self.assertEqual(row['drift_row_px'], row['drift_final_px'])
        pxs, fa = pixellab.normalize_row(frames, 96, 96, assets.CONTRACT['anchor'], frame_align=True)
        self.assertEqual((fa['align'], len(fa['frame_shift_px'])), ('frame', 8))
        self.assertEqual(fa['drift_row_px'], row['drift_row_px'])
        self.assertLessEqual(max(fa['drift_final_px']), 1)
        # a row already inside tolerance is never touched frame by frame
        calm = [pngio.decode_any(frame_png('run', 'S', k)) for k in range(8)]
        self.assertEqual(pixellab.normalize_row(calm, 96, 96, assets.CONTRACT['anchor'], frame_align=True)[1]['align'], 'row')

    def test_key_sources(self):
        p = profile()
        home = Path(tempfile.mkdtemp(prefix='kes-home-'))
        self.assertEqual(pixellab.resolve_key(p, {'PIXELLAB_API_KEY': KEY}, home),
                         (None, 'default file ~/.config/kestrel/pixellab-api-key not found'))   # env var ignored
        f = home / '.config/kestrel/pixellab-api-key'
        f.parent.mkdir(parents=True)
        f.write_text('  \n')
        self.assertEqual(pixellab.resolve_key(p, {}, home), (None, 'default file ~/.config/kestrel/pixellab-api-key is empty'))
        f.write_text(KEY + '\n')
        self.assertEqual(pixellab.resolve_key(p, {}, home), (KEY, 'default file ~/.config/kestrel/pixellab-api-key'))
        other = home / 'k2'
        other.write_text(' other-token ')
        self.assertEqual(pixellab.resolve_key(p, {'PIXELLAB_API_KEY_FILE': str(other)}, home),
                         ('other-token', 'file from PIXELLAB_API_KEY_FILE'))
        other.write_bytes(b'\xff\xfe')
        self.assertEqual(pixellab.resolve_key(p, {'PIXELLAB_API_KEY_FILE': str(other)}, home),
                         (None, 'file from PIXELLAB_API_KEY_FILE unreadable (UnicodeDecodeError)'))


class Live(unittest.TestCase):
    ROWS = {'idle.S', 'run.SW', 'attack.N', 'hit.E', 'down.NW'}

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix='kes-pixellab-')
        self.out = Path(self.tmp.name) / 'work'
        self.led = Path(self.tmp.name) / 'cache' / 'ledger.json'

    def tearDown(self):
        self.tmp.cleanup()

    def live(self, fake, p=None, hero='bruno', only=ROWS):
        with contextlib.redirect_stdout(io.StringIO()) as buf:
            res = pixellab.run_live(p or profile(), hero, self.out, KEY, fake, sleep=lambda s: None, clock=Clock(),
                                    only=only, ledger_path=self.led)
            print(json.dumps(res))
        self.assertNotIn(KEY, buf.getvalue())
        return res

    def ledger(self):
        return json.loads(self.led.read_text())

    def posts(self, fake, path=None):
        return [x for x in fake.log if x[0] == 'POST' and (path is None or x[2] == '/v2' + path)]

    def test_full_hero_end_to_end(self):
        """All 40 rows of one hero: ledger, frames, full-contract validate, cache, verify, pack-ready."""
        p = profile()
        fake = FakePixelLab(p, jitter={('run', 'N'), ('attack', 'S')})
        res = self.live(fake, p, only=None)
        self.assertEqual((res['status'], res['validate_ok'], res['errors'], res['content_retries']), ('done', True, 0, {}))
        self.assertEqual((res['balance_before']['credits_usd'], res['account_usd']), (4.76, 4.76))
        ok = [e for e in self.ledger()['entries'] if e['status'] == 'ok']
        self.assertEqual(len(ok), 42)
        self.assertEqual([e['model'] for e in ok[:2]], ['create-image-pixen', 'generate-8-rotations-v3'])
        self.assertNotIn('card', self.ledger())                         # a new ledger: every entry names its card
        self.assertEqual({e['card'] for e in self.ledger()['entries']}, {'KES-C-76'})
        self.assertEqual(self.ledger()['spent_by_card'], {'KES-C-76': self.ledger()['spent_usd']})
        self.assertAlmostEqual(res['spent_usd_run'], self.ledger()['spent_usd'], places=6)
        for e in ok:
            self.assertIsInstance(e['seed'], int)
            self.assertEqual(len(e['request_sha256']), 64)
            self.assertTrue(e['output_sha256'] and all(len(h) == 64 for h in e['output_sha256']))
            self.assertGreater(e['cost_usd'], 0)
            self.assertEqual(e['api_spec_sha256'], p['api_doc_sha256'])
            if e['step'] == 'animate':
                self.assertIn(e['request']['action'], fake.prompts)
                self.assertEqual(e['input_sha256'], [e['request']['first_frame']['base64_sha256']])
        self.assertEqual(len({e['id'] for e in ok}), 42)
        self.assertEqual(files_contain(self.out, KEY) + files_contain(self.led.parent, KEY), [])
        self.assertTrue(all(h.get('Authorization') == 'Bearer ' + KEY for _, host, path, h in fake.log
                            if path != '/v2/openapi.json'))
        m = json.loads((self.out / 'bruno' / 'manifest.json').read_text())
        self.assertEqual((m['directions'], [a['action'] for a in m['assets']]),
                         (assets.CONTRACT['directions'], list(assets.CONTRACT['actions'])))
        self.assertEqual(m['normalize']['run.S']['returned'], 9)
        self.assertEqual((m['normalize']['run.S']['source_edge_frames'], m['normalize']['run.S']['source_edge_px']), ([], 0))
        self.assertEqual(m['normalize']['run.S']['shift_px'], [-5, 3])
        # a jittering run row is aligned frame by frame, the before value kept; attack is never frame-aligned
        jit = m['normalize']['run.N']
        self.assertEqual(jit['align'], 'frame')
        self.assertGreater(max(jit['drift_row_px']), 2)
        self.assertLessEqual(max(jit['drift_final_px']), 1)
        self.assertEqual(m['normalize']['attack.S']['align'], 'row')
        self.assertGreater(max(m['normalize']['attack.S']['drift_final_px']), 2)
        v = json.loads((self.out / 'bruno' / 'validate.json').read_text())
        self.assertEqual((v['ok'], v['frames_checked'], 'scope' in v), (True, 272, False))
        self.assertEqual(sorted(f.name for f in (self.out / 'bruno' / 'sheets').iterdir()),
                         sorted(f'bruno.{a}.png' for a in assets.CONTRACT['actions']))
        # cache + verify, then pack straight from the cache
        cache_root = self.led.parent
        with contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(pixellab.main(['--out', str(self.out), '--cache', str(cache_root), 'cache', '--hero', 'bruno']), 0)
        hashes = json.loads((cache_root / 'bruno' / 'hashes.json').read_text())['files']
        self.assertEqual(sum(k.startswith('frames/') for k in hashes), 272)
        self.assertEqual(sum(k.startswith('raw/') and k.endswith('.png') for k in hashes), 1 + 8 + 40 * 1 + sum(
            assets.CONTRACT['actions'][a]['frames'] * 8 for a in assets.CONTRACT['actions']))
        self.assertFalse(any(k.startswith('sheets/') for k in hashes))
        ver = pixellab.verify(['bruno'], cache_root)
        self.assertEqual((ver['ok'], ver['problems']), (True, []))
        rep, _, _ = assets.run_validate(cache_root / 'bruno' / 'manifest.json')
        self.assertEqual(rep.errors, [])
        # tampering and an unledgered original are both caught
        f = cache_root / 'bruno' / 'frames' / 'idle_S_01.png'
        f.write_bytes(f.read_bytes() + b'x')
        stray = cache_root / 'bruno' / 'raw' / 'base' / 'frame_02.png'
        stray.write_bytes(frame_png('idle', 'S', 3))
        probs = pixellab.verify(['bruno'], cache_root)['problems']
        self.assertIn('bruno: frames/idle_S_01.png hash mismatch', probs)
        self.assertIn('bruno: raw/base/frame_02.png not in hashes.json', probs)
        self.assertIn('bruno: raw/base/frame_02.png not returned by any ok ledger call', probs)
        r = pixellab.report(p, self.out, self.led)['heroes']['bruno']
        self.assertEqual((r['calls_ok'], r['transport_retries'], r['content_retries'], r['validate_ok']), (42, 0, 0, True))

    def test_resume_skips_done_rows(self):
        p = profile()
        fake = FakePixelLab(p)
        self.live(fake, p)
        n = len(self.posts(fake))
        res = self.live(fake, p)
        self.assertEqual((res['status'], res['resumed_rows'], res['steps']), ('done', 5, {'base': 'reused', 'rotations': 'reused'}))
        self.assertEqual(len(self.posts(fake)), n)
        res = self.live(fake, p, only=self.ROWS | {'idle.N'})
        self.assertEqual(len(self.posts(fake)), n + 1)
        self.assertEqual(res['resumed_rows'], 5)

    def test_transport_and_job_retries(self):
        p = profile()
        fake = FakePixelLab(p, fail={'/create-image-pixen': 1}, job_fail_once={('hit', 'E')})
        res = self.live(fake, p)
        self.assertEqual(res['status'], 'done')
        e = self.ledger()['entries']
        self.assertEqual([(x['model'], x['attempt'], x['status']) for x in e[:2]],
                         [('create-image-pixen', 1, 'failed'), ('create-image-pixen', 2, 'ok')])
        self.assertEqual((e[0]['cost_usd'], e[0]['cost_basis'], e[0]['http_status']), (0, 'not_submitted', 503))
        self.assertIn('***', e[0]['error'])
        failed_job = [x for x in e if x['status'] == 'failed' and x['model'] == 'animate-with-text-v3']
        self.assertEqual(len(failed_job), 1)
        self.assertEqual(failed_job[0]['cost_basis'], 'usage.generations*usd_per_generation')
        self.assertEqual(files_contain(self.led.parent, KEY), [])
        self.assertEqual(pixellab.report(p, self.out, self.led)['heroes']['bruno']['transport_retries'], 2)

    def test_content_retry_replaces_bad_row(self):
        p = profile()
        fake = FakePixelLab(p, blank_once={('idle', 'S')})
        res = self.live(fake, p)
        self.assertEqual((res['status'], res['picked_rows_ok']), ('done', True))
        self.assertEqual(res['content_retries'], {'idle.S': [{'attempt': 1, 'kept': True}]})
        picks = json.loads((self.out / 'bruno' / 'picks.json').read_text())
        self.assertEqual((picks['idle.S']['dir'], len(picks['idle.S']['ledger_ids'])), ('idle_S_a1', 2))
        retry = [x for x in self.ledger()['entries'] if x.get('content_retry')]
        self.assertEqual([(x['action'], x['dir'], x['seed']) for x in retry], [('idle', 'S', 1101 + 2 + 100)])
        self.assertIn('transparent_frame', retry[0]['retry_reason'])
        # a resumed run that retries the same row again takes the next seed, not the one already bought
        picks['idle.S'] = {'dir': 'idle_S_a0', 'ledger_ids': picks['idle.S']['ledger_ids'][:1], 'animator': 'text'}
        (self.out / 'bruno' / 'picks.json').write_text(json.dumps(picks))
        fake.blank_once.add(('idle', 'S'))
        save = pixellab.save_raw(self.out / 'bruno', 'idle_S_a0', [frame_png('idle', 'S', 0, blank=True)] +
                                 [frame_png('idle', 'S', k, 5, -3, blank=(k == 1)) for k in range(6)])
        self.assertTrue(save.is_dir())
        self.live(fake, p)
        retry = [x for x in self.ledger()['entries'] if x.get('content_retry')]
        self.assertEqual([(x['content_retry'], x['seed']) for x in retry], [(1, 1203), (2, 1303)])

    def test_visual_redo(self):
        p = profile()
        fake = FakePixelLab(p)
        self.live(fake, p)
        n = len(self.posts(fake))
        with contextlib.redirect_stdout(io.StringIO()):
            res = pixellab.run_live(p, 'bruno', self.out, KEY, fake, sleep=lambda s: None, clock=Clock(),
                                    only=self.ROWS, ledger_path=self.led, redo={'hit.E'})
        self.assertEqual(res['content_retries'], {'hit.E': [{'attempt': 1, 'kept': True}]})
        self.assertEqual(len(self.posts(fake)), n + 1)
        retry = [x for x in self.ledger()['entries'] if x.get('content_retry')]
        self.assertEqual([(x['action'], x['dir'], x['retry_reason'], x['seed']) for x in retry],
                         [('hit', 'E', ['visual_review'], 1101 + pixellab.slot(p, 'hit.E') + 100)])
        picks = json.loads((self.out / 'bruno' / 'picks.json').read_text())
        self.assertEqual((picks['hit.E']['dir'], len(picks['hit.E']['ledger_ids'])), ('hit_E_a1', 2))

    def test_shield_hand_is_a_warning_not_a_retry(self):
        p = profile()
        fake = FakePixelLab(p)
        orig = fake._anim

        def mirrored(action, d, n, ref=False, shifts=None, extra=None):
            if (action, d) != ('idle', 'S'):
                return orig(action, d, n, ref, shifts, extra)
            frames = [b64(frame_png('idle', d, 0))] + [b64(frame_png(action, d, k, 5, -3, mirror=True)) for k in range(n)]
            return fake._job({'images': frames})
        fake._anim = mirrored
        res = self.live(fake, p)
        self.assertEqual((res['status'], res['picked_rows_ok'], res['content_retries']), ('done', True, {}))
        v = json.loads((self.out / 'bruno' / 'validate.json').read_text())
        self.assertTrue(v['warnings'] and {w['code'] for w in v['warnings']} == {'shield_side'})
        self.assertFalse(v['ok'])                     # a partial run is not the full contract

    def test_low_credit_stops_before_the_call(self):
        p = profile(stop_margin_usd=0.03, concurrency=1)     # 0.1 on the account: stops when spent+ceiling > 0.07
        fake = FakePixelLab(p, credit=0.1)
        res = self.live(fake, p)
        self.assertEqual(res['status'], 'budget_stop')
        e = self.ledger()['entries']
        self.assertEqual([x['status'] for x in e], ['ok', 'ok', 'budget_stop'])
        self.assertEqual((e[-1]['card'], e[-1]['cost_usd']), ('KES-C-76', 0))
        for text in (e[-1]['error'], res['error']):         # pixen 0.01 + rotations 0.024 spent; text-v3 ceiling 0.048
            self.assertIn('额度不足', text)
            self.assertIn('PixelLab 剩余 $0.0360', text)
            self.assertIn('本次所需 $0.0480（animate-with-text-v3 上限）', text)
            self.assertIn('不充值、不改订阅', text)
        self.assertEqual(len(self.posts(fake)), 2)
        self.assertEqual(pixellab.report(p, self.out, self.led)['heroes']['bruno']['budget_stops'], 1)

    def test_parallel_reservations_hold_the_account(self):
        p = profile(stop_margin_usd=0)
        credit = 0.01 + 0.024 + 2 * p['ceiling_generations']['animate-with-text-v3'] * p['usd_per_generation']
        res = self.live(FakePixelLab(p, credit=credit), p)
        self.assertEqual(res['status'], 'budget_stop')
        ok = [x for x in self.ledger()['entries'] if x['status'] == 'ok' and x['step'] == 'animate']
        self.assertLessEqual(len(ok), 2)
        self.assertLessEqual(self.ledger()['spent_usd'], credit)

    def test_unreadable_balance_spends_nothing(self):
        fake = FakePixelLab(profile(), fail={'/balance': 99})
        res = self.live(fake)
        self.assertEqual((res['status'], res['account_usd'], self.posts(fake)), ('budget_stop', None, []))
        self.assertIn('额度不足', res['error'])
        self.assertIn('读不到', res['error'])

    def test_old_ledger_kept_and_reported_by_card(self):
        p = profile()
        self.led.parent.mkdir(parents=True)
        old = {'schema': 2, 'provider': 'pixellab', 'card': 'KES-C-22', 'budget_usd': 4.76, 'owner_cap_usd': 10,
               'stop_margin_usd': 0.25, 'entries': [{'id': 'bruno-0001', 'hero': 'bruno', 'status': 'ok', 'model': 'x',
                                                     'cost_usd': 1.25}]}
        self.led.write_text(json.dumps(old))
        self.live(FakePixelLab(p), p, only={'idle.S'})
        led = self.ledger()
        self.assertEqual(led['entries'][0], old['entries'][0])
        self.assertEqual((led['card'], led['owner_cap_usd']), ('KES-C-22', 10), 'the old round header stays')
        new = round(led['spent_usd'] - 1.25, 6)
        self.assertGreater(new, 0)
        self.assertEqual(led['spent_by_card'], {'KES-C-22': 1.25, 'KES-C-76': new})
        self.assertEqual(pixellab.report(p, self.out, self.led)['spent_by_card'], led['spent_by_card'])

    def test_api_drift_stops_before_spending(self):
        spec = {'info': {}, 'components': {'schemas': {}}, 'paths': {}}
        fake = FakePixelLab(profile(), spec=json.dumps(spec).encode())
        res = self.live(fake)
        self.assertEqual((res['status'], res['provider_requests'], res['spent_usd_total']), ('api_drift', 1, 0))   # the free balance read only
        self.assertIn('POST /create-image-pixen missing', res['apicheck']['problems'])
        self.assertEqual([x[2] for x in fake.log], ['/v2/openapi.json', '/v2/balance'])
        self.assertNotIn('Authorization', fake.log[0][3])

    def test_unlisted_host_and_redact(self):
        p = profile()
        api = pixellab.Api(p, pixellab.Ledger(self.led, p), KEY, FakePixelLab(p))
        with self.assertRaises(pixellab.CallFailed):
            api._http('GET', 'https://evil.example/x.png')
        status, _ = api._http('GET', 'https://supabase.pixellab.ai/x.png')
        self.assertEqual(status, 404)
        self.assertNotIn('Authorization', api.transport.log[-1][3])
        self.assertEqual(api.redact(f'x {KEY} y Bearer abc.def-1'), 'x *** y Bearer ***')

    def test_cli_live_refused_without_key_file(self):
        fake = FakePixelLab(profile())
        with contextlib.redirect_stderr(io.StringIO()) as err, self.assertRaises(SystemExit) as e:
            pixellab.main(['--out', str(self.out), '--cache', str(self.led.parent), '--card', 'KES-C-76', 'run', '--hero',
                           'bruno', '--live'], transport=fake, environ={'PIXELLAB_API_KEY': KEY},
                          home=Path(self.tmp.name) / 'empty')
        self.assertEqual(e.exception.code, 2)
        self.assertIn('缺密钥', err.getvalue())
        self.assertEqual(fake.log, [])

    def test_cli_live_needs_a_card(self):
        fake = FakePixelLab(profile())
        for extra in ([], ['--card', 'C-76']):
            with contextlib.redirect_stderr(io.StringIO()) as err, self.assertRaises(SystemExit) as e:
                pixellab.main(['--out', str(self.out), '--cache', str(self.led.parent)] + extra +
                              ['run', '--hero', 'bruno', '--live'], transport=fake, environ={})
            self.assertEqual(e.exception.code, 2)
            self.assertIn('--card KES-C-<n>', err.getvalue())
        self.assertEqual(fake.log, [])

    def test_skeleton_animator_rows(self):
        p = profile()
        p['animator'].update(idle='skeleton', run='skeleton_pinned')
        fake = FakePixelLab(p, offset=(0, 0))
        res = self.live(fake, p, only={'idle.S', 'run.SW', 'run.N'})
        self.assertEqual(res['status'], 'done')
        self.assertEqual(len(self.posts(fake, '/estimate-skeleton')), 3)
        self.assertEqual(len(self.posts(fake, '/animate-with-skeleton-v3')), 1 + 2 * 2)
        picks = json.loads((self.out / 'bruno' / 'picks.json').read_text())
        self.assertEqual((picks['idle.S']['animator'], picks['idle.S']['dir']), ('skeleton', 'idle_S_s0w'))
        self.assertEqual((picks['run.SW']['animator'], picks['run.SW']['dir']), ('skeleton_pinned', 'run_SW_s0p'))
        self.assertEqual(len(picks['run.SW']['ledger_ids']), 3)          # estimate, written, pinned
        m = json.loads((self.out / 'bruno' / 'manifest.json').read_text())
        self.assertEqual(m['normalize']['run.SW']['align'], 'row')       # pinned feet: nothing to hide
        self.assertEqual(m['normalize']['idle.S']['align'], 'frame')     # written motion drifted
        self.assertEqual(m['normalize']['run.SW']['returned'], 8)        # no reference frame on skeleton output
        kp = json.loads((self.out / 'bruno' / 'raw' / 'run_SW_s0p' / 'keypoints.json').read_text())
        self.assertEqual(len(kp['keypoints']), 8)
        est = [x for x in self.ledger()['entries'] if x['model'] == 'estimate-skeleton']
        self.assertTrue(all(x['status'] == 'ok' and x['output_keypoints_sha256'] for x in est))
        pinned = [x for x in self.ledger()['entries'] if x.get('variant') == 'pinned']
        self.assertTrue(all('keypoints' in x['request'] and 'write_motion_frames' not in x['request'] for x in pinned))

    def test_trial(self):
        p = profile()
        fake = FakePixelLab(p, offset=(0, 0))
        self.live(fake, p, only={'run.S'})
        with contextlib.redirect_stdout(io.StringIO()):
            res = pixellab.run_trial(p, 'bruno', self.out, KEY, ['run.S', 'idle.N'], fake, sleep=lambda s: None,
                                     clock=Clock(), ledger_path=self.led)
        self.assertEqual(res['status'], 'done')
        t = json.loads((self.out / 'bruno' / 'trial.json').read_text())
        self.assertEqual(sorted(t['rows']), ['idle.N', 'run.S'])
        self.assertNotIn('ledger_ids', t['rows']['run.S']['text'])        # reused from the run
        self.assertEqual(len(t['rows']['idle.N']['text']['ledger_ids']), 1)
        for k in ('run.S', 'idle.N'):
            self.assertFalse(t['rows'][k]['written']['pass_without_align'])
            self.assertTrue(t['rows'][k]['pinned']['pass_without_align'])
            self.assertGreater(max(t['rows'][k]['written']['drift_row_px']), 2)
        s = t['summary']
        self.assertEqual((s['written']['rows_pass_2px'], s['pinned']['rows_pass_2px'], s['text']['rows']), (0, 2, 2))
        self.assertGreater(s['pinned']['cost_usd'], 0)
        trial_calls = [x for x in self.ledger()['entries'] if x.get('trial')]
        self.assertEqual(len(trial_calls), 2 * 3)                         # estimate, written, pinned per row
        picks = json.loads((self.out / 'bruno' / 'picks.json').read_text())
        self.assertEqual(sorted(picks), ['idle.N', 'run.S'])              # the text row made here is kept
        # the trial originals are cached too
        with contextlib.redirect_stdout(io.StringIO()):
            pixellab.cache(p, 'bruno', self.out, self.led.parent)
        self.assertTrue((self.led.parent / 'bruno' / 'raw' / 'idle_N_s0p' / 'keypoints.json').is_file())
        self.assertTrue(pixellab.verify(['bruno'], self.led.parent)['ok'])

    def test_trial_rows_adopted_when_the_animator_changes(self):
        p = profile()
        fake = FakePixelLab(p, offset=(0, 0))
        with contextlib.redirect_stdout(io.StringIO()):
            pixellab.run_trial(p, 'bruno', self.out, KEY, ['idle.S', 'run.S'], fake, sleep=lambda s: None,
                               clock=Clock(), ledger_path=self.led)
        n = len(self.posts(fake))
        p['animator'].update(idle='skeleton')           # the trial's decision: idle by skeleton, run by text
        res = self.live(fake, p, only={'idle.S', 'run.S', 'idle.N'})
        self.assertEqual(res['adopted_from_trial'], ['idle.S'])
        picks = json.loads((self.out / 'bruno' / 'picks.json').read_text())
        self.assertEqual((picks['idle.S']['dir'], picks['idle.S']['animator'], picks['idle.S']['from_trial']),
                         ('idle_S_s0w', 'skeleton', True))
        self.assertEqual(picks['run.S']['animator'], 'text')
        # only idle.N is new: one estimate for N and one skeleton animation, nothing else re-bought
        self.assertEqual([x[2] for x in self.posts(fake)[n:]], ['/v2/estimate-skeleton', '/v2/animate-with-skeleton-v3'])
        # with no trial variant to adopt, a pick made by another animator is redone
        p['animator'].update(idle='text')
        n = len(self.posts(fake))
        res = self.live(fake, p, only={'idle.S', 'idle.N'})
        self.assertEqual(res['adopted_from_trial'], ['idle.S'])          # the trial's text take, already paid
        picks = json.loads((self.out / 'bruno' / 'picks.json').read_text())
        self.assertEqual((picks['idle.S']['animator'], picks['idle.N']['animator']), ('text', 'text'))
        self.assertEqual([x[2] for x in self.posts(fake)[n:]], ['/v2/animate-with-text-v3'])   # idle.N redone

    def test_assets_generate_hands_over(self):
        def run(*args):
            return subprocess.run([sys.executable, str(HERE / 'assets.py')] + list(args), capture_output=True, text=True,
                                  cwd=HERE.parent, timeout=60)
        cp = run('generate', '--provider', 'pixellab', '--route', 'pixel', '--hero', 'nick')
        self.assertEqual(cp.returncode, 0, cp.stderr)
        plan = json.loads(cp.stdout)
        self.assertEqual((plan['mode'], plan['provider_requests'], plan['heroes']), ('dry_run', 0, ['nick']))
        cp = run('generate', '--provider', 'pixellab', '--hero', 'nick')
        self.assertEqual(cp.returncode, 2)
        self.assertIn('--route pixel', cp.stderr)


class Committed(unittest.TestCase):
    """The cache in the repository: hashes, ledger provenance, no key material, and the full contract."""
    ROOT = pixellab.CACHE_ROOT

    def heroes(self):
        return sorted(d.name for d in self.ROOT.iterdir() if (d / 'hashes.json').is_file()) if self.ROOT.is_dir() else []

    def test_cache_hashes_and_ledger(self):
        heroes = self.heroes()
        if not heroes:
            self.skipTest('no cached heroes yet')
        res = pixellab.verify(heroes)
        self.assertEqual(res['problems'], [])
        led = json.loads((self.ROOT / 'ledger.json').read_text())
        self.assertLessEqual(led['spent_usd'], led['owner_cap_usd'])     # the KES-C-22 round's C-15#3 cap, kept
        self.assertAlmostEqual(led['spent_usd'], sum(e.get('cost_usd') or 0 for e in led['entries']), places=6)
        for e in led['entries']:
            self.assertNotIn('Authorization', json.dumps(e))
            self.assertNotRegex(json.dumps(e), r'(?i)bearer\s+(?!\*\*\*)[A-Za-z0-9]')

    def test_cached_manifests_validate(self):
        for hero in self.heroes():
            v = json.loads((self.ROOT / hero / 'validate.json').read_text())
            rep = assets.run_validate(self.ROOT / hero / 'manifest.json')[0].as_dict('validate')
            self.assertEqual((rep['ok'], len(rep['errors'])), (v['ok'], len(v['errors'])), hero)


if __name__ == '__main__':
    assert sys.flags.optimize == 0, 'Run without -O'
    unittest.main(verbosity=2)

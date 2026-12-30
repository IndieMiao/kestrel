"""Offline tests for tools/pixelart.py (KES-C-36) against a fake PixelLab transport, plus the committed grain
sample under art/source/pixelart when present.

Run: python tools/test_pixelart.py   (stdlib only; no network, no credentials, no provider calls)
"""
import base64
import contextlib
import copy
import io
import json
import shutil
import subprocess
import sys
import tempfile
import threading
import unittest
from collections import Counter
from pathlib import Path
from urllib.parse import urlsplit

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import pixelart  # noqa: E402
import pngio  # noqa: E402

KEY = 'pl-test-SENTINEL-36c0de'


def profile(**over):
    p = copy.deepcopy(pixelart.load_profile())
    p['http']['retry_wait_s'] = 0
    p['poll']['interval_s'] = 0
    p['run_card'] = 'KES-C-76'                  # main sets it from --card
    p.update(over)
    return p


def figure(n, dx=0, dy=0, soft=False):
    """A little figure: head, body with a colour ramp, two legs; feet on row n-2. soft adds half-alpha edges."""
    px = bytearray(n * n * 4)

    def put(x, y, rgba):
        x, y = x + dx, y + dy
        if 0 <= x < n and 0 <= y < n:
            px[(y * n + x) * 4:(y * n + x) * 4 + 4] = bytes(rgba)
    c = n // 2
    for y in range(n // 4, n - 2):
        for x in range(c - n // 6, c + n // 6):
            put(x, y, (40 + 5 * y, 80 + 3 * x, 200 - 4 * y, 255))
    for y in range(n - 6, n - 2):
        put(c - 3, y, (20, 12, 28, 255))
        put(c + 2, y, (20, 12, 28, 255))
    if soft:
        put(c - n // 6 - 1, n // 2, (250, 250, 250, 90))
    return pngio.encode_rgba(n, n, px)


def b64(png):
    return {'type': 'base64', 'base64': base64.b64encode(png).decode(), 'format': 'png'}


class Fake:
    """/v2 subset: openapi.json, balance, create-image-pixen, animate-with-text-v3 (job), background-jobs.
    refuse_below: animate refuses (HTTP 422) frames smaller than this; the reference frame comes back first."""

    def __init__(self, spec, credit=2.0, refuse_below=0, usd=0.01):
        self.spec, self.credit, self.refuse_below, self.usd = spec, credit, refuse_below, usd
        self.log, self.jobs, self.lock = [], {}, threading.Lock()

    def __call__(self, method, url, headers, body, timeout):
        u = urlsplit(url)
        with self.lock:
            self.log.append((method, u.path, dict(headers)))
        if u.path == '/v2/openapi.json':
            return 200, self.spec
        if headers.get('Authorization') != 'Bearer ' + KEY:
            return 401, b'{"detail":"no"}'
        path = u.path[len('/v2'):]
        req = json.loads(body) if body else {}
        if path == '/balance':
            return 200, json.dumps({'credits': {'usd': self.credit}, 'subscription': {}}).encode()
        if path == '/create-image-pixen':
            n = req['image_size']['width']
            return 200, json.dumps({'image': b64(figure(n, soft=True)), 'usage': {'type': 'usd', 'usd': self.usd}}).encode()
        if path == '/animate-with-text-v3':
            w, h, _ = pngio.decode_any(base64.b64decode(req['first_frame']['base64']))
            if w < self.refuse_below:
                return 422, json.dumps({'detail': f'image too small, echo Bearer {KEY}'}).encode()
            frames = [b64(figure(w))] + [b64(figure(w, dx=k % 2, dy=-(k % 3))) for k in range(req['frame_count'])]
            with self.lock:
                jid = f'job-{len(self.jobs) + 1}'
                self.jobs[jid] = {'images': frames}
            return 200, json.dumps({'background_job_id': jid, 'usage': None}).encode()
        if path.startswith('/background-jobs/'):
            res = self.jobs[path.rsplit('/', 1)[1]]
            return 200, json.dumps({'status': 'completed', 'last_response': res,
                                    'usage': {'type': 'usd', 'usd': self.usd}}).encode()
        return 404, b'{}'


def spec_bytes():
    """Minimal spec with the two endpoints and their real field names/enums."""
    def body(props, required):
        return {'requestBody': {'content': {'application/json': {'schema': {'properties': props, 'required': required}}}}}
    pixen = {k: {} for k in ('description', 'image_size', 'no_background', 'seed')}
    pixen['view'] = {'anyOf': [{'enum': ['side', 'low top-down', 'high top-down']}, {'type': 'null'}]}
    pixen['direction'] = {'anyOf': [{'enum': ['south', 'west', 'east', 'north']}, {'type': 'null'}]}
    pixen['outline'] = {'anyOf': [{'enum': ['single color black outline', 'lineless']}, {'type': 'null'}]}
    pixen['detail'] = {'anyOf': [{'enum': ['low detail', 'medium detail', 'highly detailed']}, {'type': 'null'}]}
    anim = {k: {} for k in ('first_frame', 'action', 'frame_count', 'no_background', 'seed')}
    return json.dumps({'paths': {'/create-image-pixen': {'post': body(pixen, ['description', 'image_size'])},
                                 '/animate-with-text-v3': {'post': body(anim, ['first_frame', 'action'])}}}).encode()


def files_contain(root, needle):
    return [str(f) for f in Path(root).rglob('*') if f.is_file() and needle.encode() in f.read_bytes()]


def gif_decode(data):
    """Reference GIF reader (global table, full frames, LZW) -> (w, h, palette, [index bytes])."""
    assert data[:6] == b'GIF89a'
    w, h, packed = int.from_bytes(data[6:8], 'little'), int.from_bytes(data[8:10], 'little'), data[10]
    n = 2 << (packed & 7)
    pal = [tuple(data[13 + 3 * i:16 + 3 * i]) for i in range(n)]
    pos, frames = 13 + 3 * n, []
    while data[pos] != 0x3B:
        if data[pos] == 0x21:
            pos += 2
            while data[pos]:
                pos += data[pos] + 1
            pos += 1
            continue
        assert data[pos] == 0x2C
        pos += 10
        mcs = data[pos]
        pos += 1
        blob = bytearray()
        while data[pos]:
            blob += data[pos + 1:pos + 1 + data[pos]]
            pos += data[pos] + 1
        pos += 1
        clear, eoi = 1 << mcs, (1 << mcs) + 1
        size, table, out, prev = mcs + 1, None, bytearray(), None
        acc, nacc = 0, 0
        it = iter(blob)
        while True:
            while nacc < size:
                acc |= next(it) << nacc
                nacc += 8
            code = acc & ((1 << size) - 1)
            acc >>= size
            nacc -= size
            if code == clear:
                table = [bytes([i]) for i in range(clear)] + [b'', b'']
                size, prev = mcs + 1, None
                continue
            if code == eoi:
                break
            if code < len(table):
                entry = table[code]
                if prev is not None:
                    table.append(prev + entry[:1])
            else:
                entry = prev + prev[:1]
                table.append(entry)
            out += entry
            prev = entry
            if len(table) == (1 << size) and size < 12:
                size += 1
        assert len(out) == w * h, (len(out), w * h)
        frames.append(bytes(out))
    return w, h, pal, frames


class Plan(unittest.TestCase):
    def test_dry_run_counts(self):
        p = profile()
        r = pixelart.plan(p)
        self.assertEqual(r['provider_requests'], 0)
        self.assertEqual(len(r['samples']), 10)               # 5 subjects x 2 grains
        self.assertEqual(r['first_pass_calls'], 24)           # 10 bases + heroes 2x2x2 + mobs 3x2x1 animations
        for gone in ('fits_phase_cap', 'phase_cap_usd', 'owner_cap_usd'):    # KES-C-76: the account is the limit
            self.assertNotIn(gone, r)
        self.assertEqual(r['spend_limit'], pixelart.pixellab.SPEND_LIMIT)
        sizes = {c['sample'].split('.')[1] for c in r['calls']}
        self.assertEqual(sizes, {'32', '24'})

    def test_bodies_follow_profile(self):
        p = profile()
        b = pixelart.base_body(p, 'goblin', 24)
        self.assertEqual(b['image_size'], {'width': 24, 'height': 24})
        self.assertEqual(b['direction'], 'west')
        self.assertIn('facing left', b['description'])
        self.assertEqual(pixelart.base_body(p, 'bruno', 32)['direction'], 'south')
        a = pixelart.anim_body(p, 'penny', 32, 'run', figure(32))
        self.assertEqual(a['frame_count'], 8)
        self.assertIn('bomb stays in the right hand', a['action'])
        seeds = {pixelart.subject_seed(p, s, n, k) for s in p['subjects'] for n in p['sizes'] for k in range(3)}
        self.assertEqual(len(seeds), len(p['subjects']) * len(p['sizes']) * 3)

    def test_palette_is_32_distinct(self):
        p = profile()
        cols = [pixelart.hex_rgb(c) for c in p['palette']['colors']]
        self.assertEqual(len(cols), 32)
        self.assertEqual(len(set(cols)), 32)

    def test_apicheck(self):
        p = profile()
        self.assertTrue(pixelart.apicheck(p, spec_bytes())['ok'])
        bad = json.loads(spec_bytes())
        del bad['paths']['/create-image-pixen']['post']['requestBody']['content']['application/json']['schema']['properties']['detail']
        r = pixelart.apicheck(p, json.dumps(bad).encode())
        self.assertFalse(r['ok'])
        self.assertIn("field 'detail' not in spec", ' '.join(r['problems']))


class Live(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp(prefix='pixelart-'))
        self.out = self.tmp / 'source' / 'sample'

    def tearDown(self):
        shutil.rmtree(self.tmp)

    def run_live(self, fake, p=None, only=None):
        return pixelart.sample_live(p or profile(), KEY, self.out, self.tmp / 'source' / 'ledger.json', only, fake,
                                    sleep=lambda s: None, key_source='test file')

    def test_full_sample_then_process_sheet_verify(self):
        fake = Fake(spec_bytes(), refuse_below=32)
        r = self.run_live(fake)
        self.assertEqual(r['status'], 'done', r)
        ledger = json.loads((self.tmp / 'source/ledger.json').read_text())
        ok = [e for e in ledger['entries'] if e['status'] == 'ok']
        self.assertEqual(len(ok), 24)
        refused = [e for e in ledger['entries'] if e['status'] == 'http_error']
        self.assertEqual(len(refused), 7)                     # every 24 px animation refused once, then padded
        self.assertTrue(all(e['cost_usd'] == 0 for e in refused))
        self.assertTrue(all(e['phase'] == 'sample' and e['request'] for e in ok))
        self.assertNotIn('cap_decision', ledger)
        self.assertEqual({e['card'] for e in ledger['entries']}, {'KES-C-76'})
        self.assertEqual(ledger['spent_by_card'], {'KES-C-76': ledger['spent_usd']})
        picks = json.loads((self.out / 'bruno_24/picks.json').read_text())
        self.assertEqual(picks['run.S']['padded_to'], 32)
        self.assertIsNone(json.loads((self.out / 'bruno_32/picks.json').read_text())['run.S']['padded_to'])
        self.assertEqual(files_contain(self.tmp, KEY), [])     # token never written (redacted echo included)
        res = pixelart.process(profile(), self.out, self.tmp / 'source/ledger.json')
        self.assertEqual(len(res['samples']), 10)
        p = profile()
        pal = {pixelart.hex_rgb(c) for c in p['palette']['colors']}
        for k, v in res['samples'].items():
            sid, n = k.split('.')
            m = json.loads((self.out / f'{sid}_{n}/manifest.json').read_text())
            self.assertEqual(m['display_scale'] * int(n), 96)
            for row in m['rows'].values():
                self.assertEqual(len(row['frames']), p['frames'][row['frames'][0].split('_')[0]])
                for name in row['frames']:
                    w, h, px = pngio.read_rgba(self.out / f'{sid}_{n}/frames/{name}')
                    self.assertEqual((w, h), (int(n), int(n)))
                    self.assertTrue(set(px[3::4]) <= {0, 255})
                    rgb = {tuple(px[i:i + 3]) for i in range(0, len(px), 4) if px[i + 3]}
                    self.assertTrue(rgb <= pal, rgb - pal)
                self.assertLessEqual(max(row['foot_drift_px']), 1.0)
        sh = pixelart.sheet(p, self.out, self.tmp / 'review')
        self.assertEqual(sh['missing'], [])
        w, h, pal_g, frames = gif_decode((self.tmp / 'review/sample_anim.gif').read_bytes())
        self.assertEqual((w, h), tuple(sh['size']))
        self.assertEqual(len(frames), 24)
        sw, shh, spx = pngio.read_rgba(self.tmp / 'review/sample_sheet.png')
        self.assertEqual((sw, shh), (w, h))
        # frame 0 of the GIF equals the still sheet outside the animated cells; check the title row
        for i in range(0, w * 60):
            self.assertEqual(pal_g[frames[0][i]], tuple(spx[i * 4:i * 4 + 3]))
        self.assertNotEqual(frames[0], frames[1])            # the loops move
        sips = shutil.which('sips')
        if sips:                                             # an independent decoder agrees on frame 0
            png = self.tmp / 'sips.png'
            subprocess.run([sips, '-s', 'format', 'png', str(self.tmp / 'review/sample_anim.gif'), '--out', str(png)],
                           check=True, capture_output=True)
            ww, hh, px = pngio.decode_any(png.read_bytes())
            self.assertEqual((ww, hh), (w, h))
            self.assertEqual([tuple(px[i * 4:i * 4 + 3]) for i in range(0, w * h, 997)],
                             [pal_g[frames[0][i]] for i in range(0, w * h, 997)])
        self.assertEqual(pixelart.write_hashes(self.out)['provider_requests'], 0)
        self.assertTrue(pixelart.verify(self.out, self.tmp / 'source/ledger.json')['ok'])
        raw = next(self.out.glob('goblin_32/raw/idle_*/frame_02.png'))
        raw.write_bytes(figure(32, dx=3))
        v = pixelart.verify(self.out, self.tmp / 'source/ledger.json')
        self.assertFalse(v['ok'])
        self.assertTrue(any('hash mismatch' in x for x in v['problems']))
        self.assertTrue(any('not returned by any ok ledger call' in x for x in v['problems']))

    def test_resume_does_not_rebuy(self):
        fake = Fake(spec_bytes())
        self.run_live(fake, only={'goblin.32'})
        n = len([x for x in fake.log if x[1].endswith(('pixen', 'text-v3'))])
        self.assertEqual(n, 2)
        self.run_live(fake, only={'goblin.32'})
        self.assertEqual(len([x for x in fake.log if x[1].endswith(('pixen', 'text-v3'))]), 2)

    def test_redo_keeps_the_rejected_take(self):
        fake = Fake(spec_bytes())
        self.run_live(fake, only={'guard.32'})
        first = json.loads((self.out / 'guard_32/picks.json').read_text())
        r = pixelart.sample_live(profile(), KEY, self.out, self.tmp / 'source/ledger.json', None, fake,
                                 sleep=lambda s: None, redo={'guard.32': 'faces right'})
        self.assertEqual(r['samples'], pixelart.keys(profile()))
        self.assertEqual(r['done'], ['guard.32'])
        picks = json.loads((self.out / 'guard_32/picks.json').read_text())
        self.assertEqual((picks['attempt'], picks['redo_reason']), (1, 'faces right'))
        self.assertEqual(picks['history'][0]['base'], first['base'])
        self.assertEqual(picks['base']['dir'], 'base_a1')
        self.assertTrue((self.out / 'guard_32/raw/base').is_dir())
        ledger = json.loads((self.tmp / 'source/ledger.json').read_text())['entries']
        seeds = [e['request']['seed'] for e in ledger if e['model'] == 'create-image-pixen']
        self.assertEqual(len(set(seeds)), 2)
        pixelart.process(profile(), self.out, self.tmp / 'source/ledger.json')
        m = json.loads((self.out / 'guard_32/manifest.json').read_text())
        self.assertEqual(m['take'], 1)
        self.assertEqual(sorted(m['rejected_ledger_ids']), sorted(first['base']['ledger_ids'] + first['idle.W']['ledger_ids']))
        self.assertAlmostEqual(m['cost_usd'], 0.04)            # both takes are paid for: 4 calls x 0.01

    def test_account_runs_out_mid_run(self):
        # The balance covers the estimate + margin, but the calls cost more than estimated: each call's ceiling
        # is checked against what is left and the run stops before the account would go under the margin.
        p = profile()
        credit = round(pixelart.plan(p)['expected_usd_with_retries'] + p['stop_margin_usd'] + 0.001, 4)
        fake = Fake(spec_bytes(), credit=credit, usd=0.04)
        r = self.run_live(fake, p)
        self.assertEqual(r['status'], 'budget_stop', r)
        self.assertIn('额度不足', r['error'])
        self.assertIn('PixelLab 剩余', r['error'])
        ledger = json.loads((self.tmp / 'source/ledger.json').read_text())
        self.assertLessEqual(sum(e['cost_usd'] for e in ledger['entries']), credit - p['stop_margin_usd'])
        self.assertTrue(any(e['status'] == 'ok' for e in ledger['entries']))
        self.assertTrue(any(e['status'] == 'budget_stop' for e in ledger['entries']))

    def test_low_credit_spends_nothing(self):
        fake = Fake(spec_bytes(), credit=0.05)
        r = self.run_live(fake)
        self.assertEqual(r['status'], 'low_credit')
        self.assertIn('额度不足 / low credit: PixelLab 剩余 $0.0500', r['error'])
        self.assertIn('不充值、不改订阅', r['error'])
        self.assertFalse([x for x in fake.log if x[1].endswith(('pixen', 'text-v3'))])

    def test_api_drift_spends_nothing(self):
        bad = json.loads(spec_bytes())
        del bad['paths']['/animate-with-text-v3']
        fake = Fake(json.dumps(bad).encode())
        r = self.run_live(fake)
        self.assertEqual(r['status'], 'api_drift')
        self.assertFalse([x for x in fake.log if x[1].endswith(('pixen', 'text-v3', 'balance'))])

    def test_cli_live_needs_key_file_and_card(self):
        fake = Fake(spec_bytes())
        for card, why in ((['--card', 'KES-C-76'], '缺密钥'), ([], '--card KES-C-<n>')):
            with contextlib.redirect_stderr(io.StringIO()) as err, self.assertRaises(SystemExit):
                pixelart.main(['--out', str(self.out)] + card + ['sample', '--live'], transport=fake,
                              environ={'PIXELLAB_API_KEY_FILE': str(self.tmp / 'absent')})
            self.assertIn(why, err.getvalue())
        self.assertEqual(fake.log, [])


PAL = [tuple(int(c[i:i + 2], 16) for i in (1, 3, 5)) for c in pixelart.load_profile()['palette']['colors']]


def figure_k(n, k, salt=0):
    """figure(n) moved a little per frame k, plus a dark marker pixel whose place depends on k and two palette
    colour pixels from salt (one per fake call): unique frames across the whole set."""
    m = min(n, 40)                       # figure() colours overflow past ~48 px: bigger canvases get a 40 px one
    w, h, px = pngio.decode_any(figure(m, dx=(k % 3) - 1, dy=-(k % 2)))
    px = pixelart.pixellab.to_canvas((w, h, px), (n - m) // 2, n - m, n, n)[0]
    c = n // 2
    x, y = c - n // 6 + k % 4, n // 4 + 1 + k // 4
    px[(y * n + x) * 4:(y * n + x) * 4 + 4] = bytes((20, 12, 28, 255))
    for j, col in enumerate((PAL[salt % 32], PAL[(salt // 32) % 32])):
        o = ((n - 8) * n + c - 1 + j) * 4
        px[o:o + 4] = bytes(col + (255,))
    return pngio.encode_rgba(n, n, px)


def opaque(w, h):
    px = bytearray()
    for y in range(h):
        for x in range(w):
            px += bytes((90 + (x * 7) % 60, 120 + (y * 3) % 50, 60, 255))
    return pngio.encode_rgba(w, h, px)


class FullFake(Fake):
    """Adds generate-8-rotations-v3, /vfx (202 + job with spritesheet links on the download host) and those
    downloads; animate frames are unique per frame so validate has no duplicate rows."""

    def __init__(self, spec, **kw):
        super().__init__(spec, **kw)
        self.files = {}

    def __call__(self, method, url, headers, body, timeout):
        u = urlsplit(url)
        if u.hostname == 'supabase.pixellab.ai':
            with self.lock:
                self.log.append((method, u.path, dict(headers)))
            if 'Authorization' in headers:
                return 403, b'{}'
            return (200, self.files[u.path]) if u.path in self.files else (404, b'')
        path = urlsplit(url).path[len('/v2'):]
        req = json.loads(body) if body else {}
        if path == '/create-image-pixen' and headers.get('Authorization') == 'Bearer ' + KEY:
            with self.lock:
                self.log.append((method, u.path, dict(headers)))
            w, h = req['image_size']['width'], req['image_size']['height']
            if req.get('no_background'):     # a figure of at most 32 px centred on any canvas
                n = min(w, h, 32)
                fw, fh, fp = pngio.decode_any(figure(n, soft=True))
                img = pngio.encode_rgba(w, h, pixelart.pixellab.to_canvas((fw, fh, fp), (w - n) // 2, (h - n) // 2, w, h)[0])
            else:
                img = opaque(w, h)
            return 200, json.dumps({'image': b64(img), 'usage': {'type': 'usd', 'usd': self.usd}}).encode()
        if path == '/animate-with-text-v3' and headers.get('Authorization') == 'Bearer ' + KEY:
            with self.lock:
                self.log.append((method, u.path, dict(headers)))
            w, h, _ = pngio.decode_any(base64.b64decode(req['first_frame']['base64']))
            with self.lock:
                jid = f'job-{len(self.jobs) + 1}'
                frames = [b64(figure_k(w, k, len(self.jobs))) for k in range(req['frame_count'])]
                self.jobs[jid] = {'images': frames}
            return 200, json.dumps({'background_job_id': jid}).encode()
        if path == '/generate-8-rotations-v3' and headers.get('Authorization') == 'Bearer ' + KEY:
            with self.lock:
                self.log.append((method, u.path, dict(headers)))
            w, h, _ = pngio.decode_any(base64.b64decode(req['first_frame']['base64']))
            with self.lock:
                jid = f'job-{len(self.jobs) + 1}'
                self.jobs[jid] = {'images': [b64(figure_k(w, k, len(self.jobs))) for k in range(8)]}
            return 200, json.dumps({'background_job_id': jid}).encode()
        if path == '/vfx' and headers.get('Authorization') == 'Bearer ' + KEY:
            with self.lock:
                self.log.append((method, u.path, dict(headers)))
                jid = f'job-{len(self.jobs) + 1}'
                name = req['name']
                cells = [figure_k(24, k) for k in range(6)]
                sheet = bytearray(24 * 6 * 24 * 4)
                for k, c in enumerate(cells):
                    _, _, cp = pngio.decode_any(c)
                    for y in range(24):
                        o = (y * 24 * 6 + 24 * k) * 4
                        sheet[o:o + 96] = cp[y * 96:(y + 1) * 96]
                self.files[f'/fx/{name}.png'] = pngio.encode_rgba(24 * 6, 24, sheet)
                self.files[f'/fx/{name}.json'] = json.dumps({'frames': [
                    {'frame': {'x': 24 * k, 'y': 0, 'w': 24, 'h': 24}, 'duration': 83} for k in range(6)]}).encode()
                base_url = 'https://supabase.pixellab.ai/fx/' + name
                self.jobs[jid] = {'files': {name + '.gif': base_url + '.gif', name + '.png': base_url + '.png',
                                            name + '.json': base_url + '.json'},
                                  'effect_id': 'e-' + jid, 'fps': 12, 'loop': False, 'conversation': 'secret-ish'}
            return 202, json.dumps({'background_job_id': jid, 'quoted_generations': 1}).encode()
        return super().__call__(method, url, headers, body, timeout)


def full_spec_bytes():
    spec = json.loads(spec_bytes())

    def body(props, required):
        return {'requestBody': {'content': {'application/json': {'schema': {'properties': props, 'required': required}}}}}
    rot = {k: {} for k in ('first_frame', 'first_frame_direction', 'description', 'no_background', 'seed')}
    vfx = {k: {} for k in ('description', 'name')}
    vfx['artist'] = {'enum': ['lite', 'pro']}
    spec['paths']['/generate-8-rotations-v3'] = {'post': body(rot, ['first_frame'])}
    spec['paths']['/vfx'] = {'post': body(vfx, ['description'])}
    return json.dumps(spec).encode()


def small_full(p):
    """One hero, one mob, the boss and two items of each prop group: a quick full run."""
    f = p['full']
    f['subjects'] = {k: v for k, v in f['subjects'].items() if k in ('bruno', 'goblin', 'ogre')}
    for g in ('backgrounds', 'ui', 'projectiles', 'fx'):
        f[g]['items'] = dict(list(f[g]['items'].items())[:2])
    return p


class Full(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp(prefix='pixelart-full-'))
        self.out = self.tmp / 'source' / 'full'
        self.ledger = self.tmp / 'source' / 'ledger.json'

    def tearDown(self):
        shutil.rmtree(self.tmp)

    def live(self, fake, p=None, only=None, redo=None):
        return pixelart.full_live(p or small_full(profile()), KEY, self.out, self.ledger, only, redo, fake,
                                  sleep=lambda s: None, key_source='test file')

    def test_plan_counts(self):
        r = pixelart.full_plan(profile())
        self.assertEqual(r['provider_requests'], 0)
        self.assertEqual(r['by_model']['generate-8-rotations-v3'], 4)          # heroes only
        self.assertEqual(r['by_model']['animate-with-text-v3'], 4 * 40 + 8 * 4 + 5)      # KES-C-131: eight mobs
        self.assertNotIn('fits_budget', r)

    def test_char_profile_routes(self):
        p = profile()
        h = pixelart.char_profile(p, 'bruno')
        self.assertEqual((h['route'], h['image_size'], h['base_canvas'], len(h['directions'])),
                         ('pixel32', [28, 28], [32, 32], 8))
        m = pixelart.char_profile(p, 'guard')
        self.assertEqual((m['directions'], m['base_dir'], m['asset_kind']), (['W'], 'W', 'mob'))
        self.assertEqual(pixellab_base_dir(m), 'west')
        b = pixelart.char_profile(p, 'ogre', take=2)
        self.assertEqual((b['route'], b['image_size'], list(b['actions'])),
                         ('pixel64', [56, 56], ['idle', 'attack', 'cast', 'hit', 'down']))
        self.assertEqual(b['heroes']['ogre']['seed'], p['full']['subjects']['ogre']['seed'] + 400000)
        # KES-C-131: a subject's own wording of an action (the skeleton's pile of bones); the others keep the shared one.
        sk = pixelart.char_profile(p, 'skeleton')
        self.assertIn('heap of white bones', sk['actions']['down']['prompt'])
        self.assertEqual(sk['actions']['idle']['prompt'], p['full']['actions']['idle'])
        self.assertEqual(m['actions']['down']['prompt'], p['full']['actions']['down'])
        self.assertTrue(pixelart.apicheck(p, full_spec_bytes(), pixelart.full_apicheck_bodies(p))['ok'])

    def test_full_run_process_validate_verify(self):
        fake = FullFake(full_spec_bytes())
        r = self.live(fake)
        self.assertEqual(r['status'], 'done', r)
        self.assertEqual(sorted(r['characters']), ['bruno', 'goblin', 'ogre'])
        self.assertTrue(all(v['validate_ok'] for v in r['characters'].values()), r['characters'])
        posts = Counter(x[1].rsplit('/', 1)[1] for x in fake.log if x[0] == 'POST')
        self.assertEqual(posts['generate-8-rotations-v3'], 1)                  # mobs and boss: no rotations
        self.assertEqual(posts['animate-with-text-v3'], 40 + 4 + 5)
        self.assertEqual(posts['vfx'], 2)
        self.assertEqual(files_contain(self.tmp, KEY), [])
        self.assertEqual(files_contain(self.tmp, 'secret-ish'), [])             # the artist conversation is dropped
        downloads = [x for x in fake.log if x[1].startswith('/fx/')]
        self.assertTrue(downloads and all('Authorization' not in x[2] for x in downloads))
        ledger = json.loads(self.ledger.read_text())['entries']
        self.assertTrue(all(e.get('phase') == 'full' for e in ledger))
        vfx = [e for e in ledger if e['model'] == 'vfx']
        self.assertTrue(all(len(e['output_sha256']) == 2 for e in vfx))
        res = pixelart.full_process(small_full(profile()), self.out, self.ledger)
        self.assertTrue(all(v['ok'] for v in res['characters'].values()), res)
        self.assertTrue(all(v['ok'] for v in res['props'].values()), res)
        m = json.loads((self.out / 'mobs/goblin/manifest.json').read_text())
        self.assertEqual((m['route'], m['directions'], m['anchor']), ('pixel32', ['W'], [0.5, 0.94]))
        self.assertEqual(m['assets'][0]['asset_id'], 'mob.goblin.idle.pixel32.v001')
        b = json.loads((self.out / 'boss/ogre/manifest.json').read_text())
        self.assertEqual((b['content_px'], [a['action'] for a in b['assets']]),
                         ([64, 64], ['idle', 'attack', 'cast', 'hit', 'down']))
        bg = json.loads((self.out / 'bg/manifest.json').read_text())
        self.assertEqual(bg['items'][0]['size'], [240, 427])
        fx = json.loads((self.out / 'fx/manifest.json').read_text())
        self.assertEqual(len(fx['items'][0]['frames']), 6)
        sh = pixelart.full_sheet(small_full(profile()), self.out, self.tmp / 'review')
        self.assertIn('full_characters.gif', ' '.join(sh['written']))
        pixelart.write_hashes(self.out)
        v = pixelart.verify(self.out, self.ledger)
        self.assertTrue(v['ok'], v['problems'])
        # resume: a second run buys nothing
        n = len([x for x in fake.log if x[0] == 'POST'])
        self.assertEqual(self.live(fake)['status'], 'done')
        self.assertEqual(len([x for x in fake.log if x[0] == 'POST']), n)

    def test_redo_takes(self):
        fake = FullFake(full_spec_bytes())
        p = small_full(profile())
        self.live(fake, p, only={'goblin', 'ui'})
        r = self.live(fake, p, redo={'goblin': 'faces right', 'ui.panel': 'too busy'})
        self.assertEqual(r['status'], 'done', r)
        d = self.out / 'mobs/goblin'
        self.assertEqual(json.loads((d / 'take.json').read_text())['take'], 1)
        self.assertTrue((d / 'rejected/take0/raw/base/frame_01.png').is_file())
        picks = json.loads((self.out / 'ui/panel/picks.json').read_text())
        self.assertEqual((picks['attempt'], picks['raw'], picks['redo_reason']), (1, 'a1', 'too busy'))
        seeds = [e['request']['seed'] for e in json.loads(self.ledger.read_text())['entries']
                 if e.get('hero') == 'goblin' and e['step'] == 'base']
        self.assertEqual(len(set(seeds)), 2)
        pixelart.full_process(p, self.out, self.ledger)
        pixelart.write_hashes(self.out)
        self.assertTrue(pixelart.verify(self.out, self.ledger)['ok'])

    def test_low_credit_counts_subscription_and_spends_nothing(self):
        p = small_full(profile())
        self.assertEqual(pixelart.available_usd(p, {'credits_usd': 1.0, 'subscription': {'generations': 100}}), 1.8)
        fake = FullFake(full_spec_bytes(), credit=0.05)
        r = self.live(fake, p)
        self.assertEqual(r['status'], 'low_credit')
        self.assertFalse([x for x in fake.log if x[0] == 'POST'])


def pixellab_base_dir(prof):
    return pixelart.pixellab.base_body(prof, next(iter(prof['heroes'])))['direction']


class Lzw(unittest.TestCase):
    def test_round_trip_long_and_table_resets(self):
        import random
        rnd = random.Random(7)
        data = bytes(rnd.randrange(37) for _ in range(60000)) + bytes(30000)
        pal = [(i, i, i) for i in range(37)]
        tmp = Path(tempfile.mkdtemp(prefix='gif-'))
        try:
            pixelart.gif(tmp / 'x.gif', 300, 300, pal, [data], [10])
            w, h, _, frames = gif_decode((tmp / 'x.gif').read_bytes())
            self.assertEqual(frames[0], data)
        finally:
            shutil.rmtree(tmp)


class AppIcon(unittest.TestCase):
    """KES-C-55 app icon: three pixen candidates on their own ledger and cap (Q-60), layers on whole cells,
    nearest-neighbour install into game/."""

    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp(prefix='pixelart-icon-'))
        self.out = self.tmp / 'icon'

    def tearDown(self):
        shutil.rmtree(self.tmp)

    def live(self, fake, p=None, only=None, redo=None):
        return pixelart.icon_live(p or profile(), KEY, self.out, None, only, redo, fake, sleep=lambda s: None,
                                  key_source='test file')

    def test_plan_and_cap(self):
        p = profile()
        r = pixelart.icon_plan(p)
        self.assertEqual((r['provider_requests'], r['first_pass_calls'], r['card']), (0, 3, 'KES-C-55'))
        for gone in ('owner_cap_usd', 'stop_at_usd', 'fits_budget'):
            self.assertNotIn(gone, r)
        b = pixelart.icon_body(p, 'shield', attempt=1)
        self.assertEqual((b['image_size'], b['no_background'], b['seed']),
                         ({'width': 28, 'height': 28}, True, p['icon']['candidates']['shield']['seed'] + 1000))
        self.assertTrue(pixelart.apicheck(p, spec_bytes(), {'/create-image-pixen': b})['ok'])

    def test_run_process_sheet_install_verify(self):
        fake = Fake(spec_bytes())
        r = self.live(fake)
        self.assertEqual(r['status'], 'done', r)
        self.assertEqual(sorted(r['done']), ['flight', 'perch', 'shield'])
        led = json.loads((self.out / 'ledger.json').read_text())
        for gone in ('card', 'cap_decision', 'owner_cap_usd'):
            self.assertNotIn(gone, led)
        self.assertEqual({e['card'] for e in led['entries']}, {'KES-C-76'})
        self.assertTrue(all(e['phase'] == 'icon' and e['status'] == 'ok' for e in led['entries']))
        self.assertEqual(len(led['entries']), 3)
        self.assertEqual(files_contain(self.tmp, KEY), [])
        # resume buys nothing; a redo keeps the paid take and its ledger id in history
        n = len([x for x in fake.log if x[0] == 'POST'])
        self.assertEqual(self.live(fake)['status'], 'done')
        self.assertEqual(len([x for x in fake.log if x[0] == 'POST']), n)
        r = self.live(fake, redo={'perch': 'bird too small'})
        self.assertEqual((r['status'], r['candidates']), ('done', ['perch']))
        picks = json.loads((self.out / 'perch/picks.json').read_text())
        self.assertEqual((picks['attempt'], picks['raw'], picks['redo_reason']), (1, 'a1', 'bird too small'))
        self.assertTrue((self.out / 'perch/raw/a0/frame_01.png').is_file())
        res = pixelart.icon_process(profile(), self.out)
        self.assertTrue(res['ok'], res)
        m = json.loads((self.out / 'manifest.json').read_text())
        self.assertEqual(m['candidates']['perch']['rejected_ledger_ids'], picks['history'][0]['ledger_ids'])
        sizes = {x: pngio.decode_any((self.out / 'shield' / f'{x}.png').read_bytes())[:2]
                 for x in ('subject',) + pixelart.ICON_LAYERS}
        self.assertEqual(sizes, {'subject': (32, 32), 'legacy': (48, 48), 'foreground': (54, 54),
                                 'background': (54, 54), 'monochrome': (54, 54)})
        sh = pixelart.icon_sheet(profile(), self.out, self.tmp / 'review')
        self.assertTrue(all(Path(f).is_file() for f in sh['files']))
        p = profile()
        p['icon']['pick'] = 'shield'
        root = self.tmp / 'root'
        r = pixelart.icon_install(p, self.out, root=root)
        self.assertTrue(r['ok'], r)
        self.assertEqual(r['files']['game/icon.png']['size'], [768, 768])
        self.assertEqual(r['files']['game/assets/icon/android_foreground.png']['size'], [432, 432])
        self.assertIn('importer="keep"', (root / 'game/assets/icon/android_main.png.import').read_text())
        self.assertFalse((root / 'game/icon.png.import').exists())              # texture import: Godot's own
        (root / 'game/icon.png.import').write_text('[remap]\n\nimporter="texture"\n')
        self.assertTrue(pixelart.icon_install(p, self.out, check=True, root=root)['ok'])
        # the 768 px icon is the 48 px legacy layer, 16 x 16 pixels per cell
        big = pngio.decode_any((root / 'game/icon.png').read_bytes())
        small = pngio.decode_any((self.out / 'shield/legacy.png').read_bytes())
        self.assertEqual(bytes(pixelart.enlarge(small, 16)[2]), bytes(big[2]))
        pngio.write_rgba(root / 'game/assets/icon/android_main.png', *pixelart.enlarge(small, 4)[:2],
                         bytes(192 * 192 * 4))
        bad = pixelart.icon_install(p, self.out, check=True, root=root)
        self.assertEqual(bad['problems'], ['game/assets/icon/android_main.png differs from shield/legacy.png x4'])
        pixelart.write_hashes(self.out)
        self.assertTrue(pixelart.verify(self.out, self.out / 'ledger.json')['ok'])
        raw = self.out / 'shield/raw/a0/frame_01.png'
        raw.write_bytes(raw.read_bytes() + b'x')
        self.assertFalse(pixelart.verify(self.out, self.out / 'ledger.json')['ok'])

    def test_low_credit_spends_nothing(self):
        fake = Fake(spec_bytes(), credit=0.05)
        r = self.live(fake)
        self.assertEqual(r['status'], 'low_credit')
        self.assertFalse([x for x in fake.log if x[0] == 'POST'])

    def test_masks_and_safe_zone(self):
        p = profile()
        n = 32
        full = (n, n, bytearray(b'\x40\x40\xa0\xff' * n * n))              # fills the canvas: corners stick out
        layers, rep = pixelart.icon_layers(p, full)
        self.assertFalse(rep['ok'])
        self.assertGreater(rep['outside_safe_zone'], rep['outside_circle_mask'])
        self.assertGreater(rep['outside_circle_mask'], 0)
        disc = bytearray(n * n * 4)
        for y in range(n):
            for x in range(n):
                if (x + 0.5 - 16) ** 2 + (y + 0.5 - 16) ** 2 <= 14 ** 2:
                    disc[(y * n + x) * 4:(y * n + x) * 4 + 4] = b'\x40\x40\xa0\xff'
        layers, rep = pixelart.icon_layers(p, (n, n, disc))
        self.assertTrue(rep['ok'], rep)
        mono = layers['monochrome'][2]
        self.assertEqual({bytes(mono[o:o + 4]) for o in range(0, len(mono), 4) if mono[o + 3]}, {b'\xf2\xec\xe4\xff'})
        self.assertTrue(all(layers['background'][2][o + 3] == 255 for o in range(0, 54 * 54 * 4, 4)))
        prev = pixelart.launcher_preview(p, layers, 'circle')
        self.assertEqual(prev[:2], (48, 48))
        self.assertEqual(prev[2][3], 0)                                         # corner outside the circle

    def test_enlarge_and_area_resize(self):
        f = (2, 1, bytearray(b'\xff\x00\x00\xff\x00\x00\xff\xff'))
        w, h, px = pixelart.enlarge(f, 3)
        self.assertEqual((w, h), (6, 3))
        self.assertEqual(bytes(px[:12]), b'\xff\x00\x00\xff' * 3)
        w, h, px = pixelart.area_resize(f, 1, 1)
        self.assertEqual(bytes(px), bytes((128, 0, 128, 255)))


class Committed(unittest.TestCase):
    """The committed grain sample (once generated) still matches its hashes and the ledger."""

    def test_sample_cache(self):
        root = pixelart.SAMPLE_ROOT
        if not (root / 'hashes.json').is_file():
            self.skipTest('no committed sample yet')
        r = pixelart.verify(root)
        self.assertTrue(r['ok'], r['problems'])
        self.assertEqual(files_contain(root.parent, 'Bearer '), [])

    def test_full_cache(self):
        """Q-35 full set: hashes and ledger match, every subject and prop group is there, validate reports
        only the failure written in art/review/pixelart/full.md (penny idle.N edge)."""
        root = pixelart.FULL_ROOT
        if not (root / 'hashes.json').is_file():
            self.skipTest('no committed full set yet')
        r = pixelart.verify(root)
        self.assertTrue(r['ok'], r['problems'])
        p = pixelart.load_profile()
        errors = {}
        for sid, s in p['full']['subjects'].items():
            v = json.loads((root / s['kind'] / sid / 'validate.json').read_text())
            errors.update({f"{sid}:{e['field']}": e['code'] for e in v['errors']})
        # KES-C-131: the spider's attack frames 4-6 (the spat web leaves the canvas), waived in art/install.json.
        self.assertEqual(errors, {'penny:assets[0].rows[4].frames[3]': 'edge_pixels', 'spider:assets[1].rows[0].frames[3]': 'edge_pixels',
                                  'spider:assets[1].rows[0].frames[4]': 'edge_pixels', 'spider:assets[1].rows[0].frames[5]': 'edge_pixels'})
        for g in pixelart.PROP_GROUPS:
            v = json.loads((root / pixelart.PROP_DIRS[g] / 'validate.json').read_text())
            self.assertTrue(v['ok'], (g, v['errors']))
            self.assertEqual(v['items_checked'], len(p['full'][g]['items']))
        ledger = json.loads((root.parent / 'ledger.json').read_text())
        full = sum(e['cost_usd'] for e in ledger['entries'] if e.get('phase') == 'full')
        self.assertLessEqual(full, 10.0, 'the KES-C-36 full phase kept to its 10 USD work limit')
        self.assertLessEqual(ledger['spent_usd'], ledger['owner_cap_usd'], 'old round header (Q-34) kept')

    def test_icon_cache(self):
        """KES-C-55: three candidates, raw originals in the icon ledger, the pick passes every mask check, the
        icon ledger stays under the Q-60 cap and game/ holds the pick enlarged by nearest neighbour."""
        root = pixelart.ICON_ROOT
        if not (root / 'hashes.json').is_file():
            self.skipTest('no committed icon yet')
        r = pixelart.verify(root, root / 'ledger.json')
        self.assertTrue(r['ok'], r['problems'])
        p = pixelart.load_profile()
        m = json.loads((root / 'manifest.json').read_text())
        self.assertEqual(sorted(m['candidates']), sorted(p['icon']['candidates']))
        self.assertEqual(m['pick'], p['icon']['pick'])
        self.assertTrue(m['candidates'][m['pick']]['checks']['ok'], m['candidates'][m['pick']]['checks'])
        ledger = json.loads((root / 'ledger.json').read_text())
        self.assertEqual((ledger['card'], ledger['cap_decision']), ('KES-C-55', 'Q-60'))
        self.assertLessEqual(sum(e['cost_usd'] for e in ledger['entries']), ledger['owner_cap_usd'])
        self.assertTrue(pixelart.icon_install(p, root, check=True)['ok'])
        self.assertEqual(files_contain(root, 'Bearer '), [])


if __name__ == '__main__':
    unittest.main(verbosity=2)

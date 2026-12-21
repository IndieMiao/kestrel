"""Offline tests for tools/pixelart.py (KES-C-36) against a fake PixelLab transport, plus the committed grain
sample under art/source/pixelart when present.

Run: python tools/test_pixelart.py   (stdlib only; no network, no credentials, no provider calls)
"""
import base64
import copy
import json
import shutil
import subprocess
import sys
import tempfile
import threading
import unittest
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
    def test_dry_run_counts_and_cap(self):
        p = profile()
        r = pixelart.plan(p)
        self.assertEqual(r['provider_requests'], 0)
        self.assertEqual(len(r['samples']), 10)               # 5 subjects x 2 grains
        self.assertEqual(r['first_pass_calls'], 24)           # 10 bases + heroes 2x2x2 + mobs 3x2x1 animations
        self.assertTrue(r['fits_phase_cap'])
        self.assertEqual(r['owner_cap_usd'], 30)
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
        self.assertEqual(ledger['cap_decision'], 'Q-34')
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

    def test_phase_cap_stops_before_the_call(self):
        p = profile(phases={'sample': {'cap_usd': 0.1}})
        fake = Fake(spec_bytes())
        r = self.run_live(fake, p)
        self.assertEqual(r['status'], 'budget_stop', r)
        ledger = json.loads((self.tmp / 'source/ledger.json').read_text())
        self.assertLessEqual(sum(e['cost_usd'] for e in ledger['entries']), 0.1)
        self.assertTrue(any(e['status'] == 'budget_stop' for e in ledger['entries']))

    def test_low_credit_spends_nothing(self):
        fake = Fake(spec_bytes(), credit=0.05)
        r = self.run_live(fake)
        self.assertEqual(r['status'], 'low_credit')
        self.assertFalse([x for x in fake.log if x[1].endswith(('pixen', 'text-v3'))])

    def test_api_drift_spends_nothing(self):
        bad = json.loads(spec_bytes())
        del bad['paths']['/animate-with-text-v3']
        fake = Fake(json.dumps(bad).encode())
        r = self.run_live(fake)
        self.assertEqual(r['status'], 'api_drift')
        self.assertFalse([x for x in fake.log if x[1].endswith(('pixen', 'text-v3', 'balance'))])

    def test_cli_live_needs_key_file(self):
        with self.assertRaises(SystemExit):
            pixelart.main(['--out', str(self.out), 'sample', '--live'], transport=Fake(spec_bytes()),
                          environ={'PIXELLAB_API_KEY_FILE': str(self.tmp / 'absent')})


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


class Committed(unittest.TestCase):
    """The committed grain sample (once generated) still matches its hashes and the ledger."""

    def test_sample_cache(self):
        root = pixelart.SAMPLE_ROOT
        if not (root / 'hashes.json').is_file():
            self.skipTest('no committed sample yet')
        r = pixelart.verify(root)
        self.assertTrue(r['ok'], r['problems'])
        self.assertEqual(files_contain(root.parent, 'Bearer '), [])


if __name__ == '__main__':
    unittest.main(verbosity=2)

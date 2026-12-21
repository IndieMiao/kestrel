"""Old-school pixel art: grain sample (KES-C-36; profile art/pixelart.json on top of the provider settings in
art/pixellab.json; rules: project memory art/character-sprites).

Dry-run by default: no network, no credentials, provider_requests 0.
  plan                      calls, estimated USD, phase cap and budget check
  sample [--live]           per subject x canvas size: create-image-pixen base, then animate-with-text-v3 for each
         [--only bruno.32]  action (heroes idle + run facing S, mobs idle facing W); resumable, raw originals kept
  process                   offline: raw -> alpha cut, palette snap (CIE Lab, art/pixelart.json palette), whole-row
                            foot alignment onto the base sprite -> frames/ + manifest.json per sample
  sheet                     offline: side-by-side comparison PNG + animated GIF (same on-screen size for both grains)
  hash | verify             offline: hashes.json for the sample tree; re-hash and match every raw original with the ledger
--live reads the token the same way as tools/pixellab.py (key file only, never printed or stored). Every attempt is
appended to the ledger (default art/source/pixelart/ledger.json). A call is refused when it could pass the phase cap
or the card budget; the account credit (GET /balance, free) must cover the phase estimate before anything is spent.
"""
import argparse
import json
import os
import struct
import sys
import time
from collections import Counter
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import assets  # noqa: E402
import pixellab  # noqa: E402
import pngio  # noqa: E402

ROOT = assets.ROOT
PROFILE_PATH = ROOT / 'art/pixelart.json'
SOURCE_ROOT = ROOT / 'art/source/pixelart'
SAMPLE_ROOT = SOURCE_ROOT / 'sample'
REVIEW_ROOT = ROOT / 'art/work/pixelart'      # comparison sheets: card attachments, not committed (DECISIONS K01b)
PROVIDER_KEYS = ('provider', 'api_base', 'api_hosts', 'download_hosts', 'api_doc', 'api_doc_sha256', 'key_file_env',
                 'key_file_default', 'usd_per_generation', 'ceiling_generations', 'typical_usd', 'http', 'poll',
                 'concurrency', 'expected_retry_share')
USED = ('/create-image-pixen', '/animate-with-text-v3')
BudgetStop, CallFailed = pixellab.BudgetStop, pixellab.CallFailed


def load_profile(path=PROFILE_PATH, provider_path=pixellab.PROFILE_PATH):
    prov = pixellab.load_profile(provider_path)
    p = {k: prov[k] for k in PROVIDER_KEYS}
    p.update(json.loads(Path(path).read_text(encoding='utf-8')))
    return p


def hex_rgb(c):
    c = c.lstrip('#')
    return tuple(int(c[i:i + 2], 16) for i in (0, 2, 4))


# ---------------------------------------------------------------- ledger with a phase cap
class PhaseLedger(pixellab.Ledger):
    """pixellab.Ledger (card budget) plus a per-phase cap: spent in this phase + in flight + this call's
    ceiling may not pass phases.<phase>.cap_usd."""

    def __init__(self, path, profile, phase):
        super().__init__(path, profile)
        self.phase = phase
        self.data.setdefault('phases', profile.get('phases'))
        self.data['cap_decision'] = profile.get('cap_decision')

    def phase_spent(self):
        return round(sum(e.get('cost_usd') or 0 for e in self.entries if e.get('phase') == self.phase), 6)

    def phase_cap(self):
        return self.profile['phases'][self.phase]['cap_usd']

    def reserve(self, model):
        need = super().reserve(model)
        with self.lock:
            if self.phase_spent() + self.reserved > self.phase_cap():
                self.reserved -= need
                raise BudgetStop(f'phase {self.phase}: spent ${self.phase_spent():.4f} + in flight '
                                 f'${self.reserved:.4f} + ceiling ${need:.4f} for {model} would pass the phase cap '
                                 f'${self.phase_cap():.2f}; stopped before the call')
        return need


# ---------------------------------------------------------------- requests
def keys(p, only=None):
    """Sample ids '<subject>.<size>' in profile order."""
    out = [f'{s}.{n}' for s in p['subjects'] for n in p['sizes']]
    return [k for k in out if not only or k in only]


def subject_seed(p, sid, n, slot, attempt=0):
    return p['subjects'][sid]['seed'] + n + 10 * slot + 1000 * attempt


def base_body(p, sid, n):
    s = p['subjects'][sid]
    return {'description': s['base'] + ' ' + p['style'], 'image_size': {'width': n, 'height': n},
            'no_background': True, 'view': p['view'], 'direction': p['pixen_direction'][s['dir']],
            'outline': p['outline'], 'detail': p['detail'], 'seed': subject_seed(p, sid, n, 0)}


def action_prompt(p, sid, action):
    s = p['subjects'][sid]
    return p['actions'][action].format(facing=p['facing'][s['dir']], hold=s['hold'])


def anim_body(p, sid, n, action, first_png, attempt=0):
    slot = 1 + list(p['actions']).index(action)
    return {'first_frame': pixellab.b64img(first_png), 'action': action_prompt(p, sid, action),
            'frame_count': p['frames'][action], 'no_background': True,
            'seed': subject_seed(p, sid, n, slot, attempt)}


def plan(p, only=None, ledger=None):
    calls = []
    for k in keys(p, only):
        sid, n = k.split('.')
        n = int(n)
        calls.append({'sample': k, 'step': 'base', 'model': 'create-image-pixen', 'seed': subject_seed(p, sid, n, 0),
                      'prompt': base_body(p, sid, n)['description']})
        for a in p['subjects'][sid]['actions']:
            calls.append({'sample': k, 'step': 'animate', 'action': a, 'model': 'animate-with-text-v3',
                          'frames': p['frames'][a], 'prompt': action_prompt(p, sid, a)})
    for c in calls:
        c['typical_usd'] = p['typical_usd'][c['model']]
        c['ceiling_usd'] = round(p['ceiling_generations'][c['model']] * p['usd_per_generation'], 4)
    typical = sum(c['typical_usd'] for c in calls)
    anim = sum(c['typical_usd'] for c in calls if c['step'] == 'animate')
    expected = round(typical + p['expected_retry_share'] * anim, 4)
    spent = ledger.phase_spent() if ledger else 0
    cap = p['phases']['sample']['cap_usd']
    return {'mode': 'dry_run', 'provider_requests': 0, 'phase': 'sample', 'samples': keys(p, only),
            'first_pass_calls': len(calls), 'typical_usd_first_pass': round(typical, 4),
            'expected_usd_with_retries': expected, 'phase_spent_usd': spent, 'phase_cap_usd': cap,
            'owner_cap_usd': p['owner_cap_usd'], 'cap_decision': p.get('cap_decision'),
            'fits_phase_cap': spent + expected <= cap, 'calls': calls}


def apicheck(p, spec_bytes):
    """The public spec still has every endpoint and field this tool sends (enums included)."""
    bodies = {'/create-image-pixen': base_body(p, next(iter(p['subjects'])), p['sizes'][0]),
              '/animate-with-text-v3': anim_body(p, next(iter(p['subjects'])), p['sizes'][0], 'idle', b'')}
    spec = json.loads(spec_bytes)
    schemas = spec.get('components', {}).get('schemas', {})

    def resolve(sch):
        while isinstance(sch, dict) and '$ref' in sch:
            sch = schemas.get(sch['$ref'].rsplit('/', 1)[-1], {})
        return sch or {}
    problems = []
    for path in USED:
        op = spec.get('paths', {}).get(path, {}).get('post')
        if op is None:
            problems.append(f'POST {path} missing')
            continue
        body = resolve(next(iter(op['requestBody']['content'].values()))['schema'])
        props = body.get('properties', {})
        sent = bodies[path]
        problems += [f'{path}: field {f!r} not in spec' for f in sorted(set(sent) - set(props))]
        problems += [f'{path}: required field {f!r} not sent' for f in body.get('required', []) if f not in sent]
        for f, v in sent.items():
            prop = resolve(props.get(f, {}))
            allowed = {e for x in prop.get('anyOf', [prop]) for e in (resolve(x).get('enum') or [])}
            if allowed and isinstance(v, str) and v not in allowed:
                problems.append(f'{path}: {f}={v!r} not in {sorted(allowed)}')
    return {'mode': 'public_spec', 'provider_requests': 0, 'spec_sha256': pixellab.sha(spec_bytes),
            'ok': not problems, 'problems': problems}


# ---------------------------------------------------------------- live sample
class Live:
    """api + phase ledger; the attribute names match what pixellab.parallel expects."""

    def __init__(self, p, key, ledger_path, transport, sleep, clock):
        self.p = p
        self.ledger = PhaseLedger(ledger_path, p, 'sample')
        self.api = pixellab.Api(p, self.ledger, key, transport, sleep, clock)
        self.transport = transport


def pad(png, size):
    """Centre an n x n frame on a size x size transparent canvas (animation fallback)."""
    w, h, px = pngio.decode_any(png)
    out, _ = pixellab.to_canvas((w, h, px), (size - w) // 2, (size - h) // 2, size, size)
    return pngio.encode_rgba(size, size, out)


def sample_one(live, k, out, redo=False):
    """One sample: base, then each action row. redo: rejected by looking; a new take of the whole sample with
    the next attempt's seeds. Earlier (paid) takes stay under raw/ and in picks.history."""
    p, api = live.p, live.api
    sid, n = k.split('.')
    n = int(n)
    d = Path(out) / f'{sid}_{n}'
    picks_path = d / 'picks.json'
    picks = json.loads(picks_path.read_text()) if picks_path.is_file() else {}
    if redo and picks:
        attempt = picks.get('attempt', 0) + 1
        picks = {'attempt': attempt, 'redo_reason': redo,
                 'history': picks.pop('history', []) + [{x: v for x, v in picks.items() if x != 'redo_reason'}]}
        pixellab.write_json(picks_path, picks)
    attempt = picks.get('attempt', 0)
    sfx = f'_a{attempt}' if attempt else ''
    meta = {'hero': sid, 'sample': k, 'size': n, 'phase': 'sample', 'take': attempt}
    if 'base' in picks and pixellab.raw_pngs(d, picks['base']['dir']):
        base = pixellab.raw_pngs(d, picks['base']['dir'])
    else:
        body = base_body(p, sid, n)
        body['seed'] = subject_seed(p, sid, n, 0, attempt)
        pngs, _, entry = api.call('create-image-pixen', body, dict(meta, step='base'))
        base = pngs[:1]
        pixellab.save_raw(d, 'base' + sfx, base)
        picks['base'] = {'dir': 'base' + sfx, 'ledger_ids': [entry['id']]}
        pixellab.write_json(picks_path, picks)
    s = p['subjects'][sid]
    for a in s['actions']:
        row = f'{a}.{s["dir"]}'
        if row in picks and (d / 'raw' / picks[row]['dir']).is_dir():
            continue
        m = dict(meta, step='animate', action=a, dir=s['dir'])
        padded = False
        try:
            pngs, _, entry = api.call('animate-with-text-v3', anim_body(p, sid, n, a, base[0], attempt), m)
        except CallFailed as e:
            if not str(e).startswith(('HTTP 400', 'HTTP 422')) or n >= p['anim_pad_px']:
                raise
            padded = True                       # refused, not charged: same pixels on a bigger canvas
            pngs, _, entry = api.call('animate-with-text-v3',
                                      anim_body(p, sid, n, a, pad(base[0], p['anim_pad_px']), attempt),
                                      dict(m, padded_to=p['anim_pad_px']))
        tag = f'{a}_{s["dir"]}_a{attempt}' + (f'_pad{p["anim_pad_px"]}' if padded else '')
        pixellab.save_raw(d, tag, pngs)
        picks[row] = {'dir': tag, 'ledger_ids': [entry['id']], 'padded_to': p['anim_pad_px'] if padded else None}
        pixellab.write_json(picks_path, picks)
    return k


def sample_live(p, key, out=SAMPLE_ROOT, ledger_path=None, only=None, transport=pixellab.urllib_transport,
                sleep=time.sleep, clock=time.monotonic, key_source=None, redo=None):
    """redo: {sample: reason} rejected by looking; only those samples get a new take."""
    out = Path(out)
    live = Live(p, key, ledger_path or out.parent / 'ledger.json', transport, sleep, clock)
    t0 = clock()
    summary = {'mode': 'live', 'phase': 'sample', 'started_at': pixellab.now(), 'key_source': key_source,
               'samples': keys(p, only), 'redo': redo}
    if redo:
        only = set(redo)
    try:
        status, spec = transport('GET', p['api_doc'], {'Accept': 'application/json'}, None, p['http']['timeout_s'])
        check = apicheck(p, spec) if status == 200 else {'ok': None, 'problems': [f'spec HTTP {status}']}
    except (OSError, ValueError) as e:
        check = {'ok': None, 'problems': [live.api.redact(e)]}
    summary['apicheck'] = check
    live.api.spec_sha256 = check.get('spec_sha256') or live.api.spec_sha256
    if check['ok'] is False:
        summary['status'] = 'api_drift'
        return finish(live, summary, t0, clock, out)
    est = plan(p, only, live.ledger)
    summary['estimate_usd'] = est['expected_usd_with_retries']
    summary['balance_before'] = bal = live.api.balance()
    credit = bal.get('credits_usd')
    if not isinstance(credit, (int, float)) or credit < est['expected_usd_with_retries'] + p['stop_margin_usd']:
        summary.update(status='low_credit', error=f'account credit {credit} does not cover the estimate '
                       f'${est["expected_usd_with_retries"]} + margin ${p["stop_margin_usd"]}; nothing generated, '
                       'report to PM (no top-up by the tool)')
        return finish(live, summary, t0, clock, out)
    jobs = [(k, (lambda k=k: sample_one(live, k, out, (redo or {}).get(k)))) for k in keys(p, only)]
    done, errors, stop = pixellab.parallel(live, jobs)
    summary.update(status='budget_stop' if stop else ('incomplete' if errors else 'done'), done=sorted(done),
                   row_errors=errors or None, error=stop)
    summary['balance_after'] = live.api.balance()
    return finish(live, summary, t0, clock, out)


def finish(live, summary, t0, clock, out):
    summary.update(finished_at=pixellab.now(), elapsed_s=round(clock() - t0, 2), provider_requests=live.api.requests,
                   phase_spent_usd=live.ledger.phase_spent(), spent_usd_total=live.ledger.spent())
    path = Path(out) / 'run.json'
    runs = json.loads(path.read_text()).get('runs', []) if path.is_file() else []
    pixellab.write_json(path, {'runs': runs + [summary]})
    return summary


# ---------------------------------------------------------------- palette snap and frames (offline)
def _lin(c):
    c /= 255
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def lab(rgb):
    r, g, b = (_lin(float(v)) for v in rgb)
    x = (0.4124 * r + 0.3576 * g + 0.1805 * b) / 0.95047
    y = 0.2126 * r + 0.7152 * g + 0.0722 * b
    z = (0.0193 * r + 0.1192 * g + 0.9505 * b) / 1.08883

    def f(t):
        return t ** (1 / 3) if t > 216 / 24389 else (24389 / 27 * t + 16) / 116
    fx, fy, fz = f(x), f(y), f(z)
    return 116 * fy - 16, 500 * (fx - fy), 200 * (fy - fz)


class Palette:
    def __init__(self, colors):
        self.rgb = [hex_rgb(c) for c in colors]
        self.lab = [lab(c) for c in self.rgb]
        self.memo = {}

    def nearest(self, rgb):
        i = self.memo.get(rgb)
        if i is None:
            L = lab(rgb)
            i = min(range(len(self.lab)), key=lambda j: sum((a - b) ** 2 for a, b in zip(L, self.lab[j])))
            self.memo[rgb] = i
        return i


def clean(frame, pal, alpha_cut):
    """Alpha to 0/255 at alpha_cut, every opaque pixel snapped to the palette. Returns (frame, used Counter)."""
    w, h, px = frame
    out = bytearray(w * h * 4)
    used = Counter()
    for o in range(0, w * h * 4, 4):
        if px[o + 3] >= alpha_cut:
            i = pal.nearest(tuple(px[o:o + 3]))
            used[i] += 1
            out[o:o + 3] = bytes(pal.rgb[i])
            out[o + 3] = 255
    return (w, h, out), used


def crop(frame, x0, y0, n):
    w, h, px = frame
    out, clipped = pixellab.to_canvas((w, h, px), -x0, -y0, n, n)
    return (n, n, out), clipped


def foot(frame, alpha_cut, band):
    w, h, px = frame
    return assets.foot_point(w, h, px, alpha_cut, band)


def process(p, out=SAMPLE_ROOT, ledger_path=None):
    """raw -> frames/ + manifest.json for every sample present (offline, deterministic)."""
    out = Path(out)
    ledger_path = Path(ledger_path or out.parent / 'ledger.json')
    entries = json.loads(ledger_path.read_text())['entries'] if ledger_path.is_file() else []
    by_id = {e['id']: e for e in entries}
    pal = Palette(p['palette']['colors'])
    cut = p['alpha_cut']
    result = {'mode': 'offline', 'provider_requests': 0, 'samples': {}}
    for k in keys(p):
        sid, n = k.split('.')
        n = int(n)
        d = out / f'{sid}_{n}'
        if not (d / 'picks.json').is_file():
            continue
        picks = json.loads((d / 'picks.json').read_text())
        band = max(1, round(assets.CONTRACT['checks']['foot']['band_px'] * n / 96))
        fdir = d / 'frames'
        fdir.mkdir(parents=True, exist_ok=True)
        for old in fdir.glob('*.png'):
            old.unlink()
        base, used = clean(pngio.decode_any((d / 'raw' / picks['base']['dir'] / 'frame_01.png').read_bytes()), pal, cut)
        pngio.write_rgba(fdir / 'base.png', n, n, base[2])
        anchor = foot(base, cut, band)
        rows, ids = {}, list(picks['base']['ledger_ids'])
        s = p['subjects'][sid]
        for a in s['actions']:
            row = f'{a}.{s["dir"]}'
            if row not in picks:
                continue
            pick = picks[row]
            frames, returned, dropped = pixellab.load_frames(d / 'raw' / pick['dir'], p['frames'][a])
            clipped = 0
            if pick.get('padded_to'):
                off = (pick['padded_to'] - n) // 2
                cropped = [crop(f, off, off, n) for f in frames]
                frames, clipped = [f for f, _ in cropped], sum(c for _, c in cropped)
            frames = [clean(f, pal, cut) for f in frames]
            for _, u in frames:
                used.update(u)
            frames = [f for f, _ in frames]
            pts = [foot(f, cut, band) for f in frames]
            good = [q for q in pts if q]
            shift = [0, 0]
            if good and anchor:
                shift = [round(anchor[0] - assets._median([q[0] for q in good])),
                         round(anchor[1] - assets._median([q[1] for q in good]))]
            names = []
            for i, f in enumerate(frames):
                px, c = pixellab.to_canvas(f, shift[0], shift[1], n, n)
                clipped += c
                name = f'{a}_{s["dir"]}_{i + 1:02d}.png'
                pngio.write_rgba(fdir / name, n, n, px)
                names.append(name)
            after = [foot((n, n, pngio.read_rgba(fdir / x)[2]), cut, band) for x in names]
            rows[row] = {'frames': names, 'raw_dir': pick['dir'], 'returned': returned, 'dropped': dropped,
                         'padded_to': pick.get('padded_to'), 'shift_px': shift, 'clipped_px': clipped,
                         'foot_drift_px': pixellab.drift(after), 'fps': p['fps'][a], 'loop': True}
            ids += pick['ledger_ids']
        rejected = [i for h in picks.get('history', []) for v in h.values() if isinstance(v, dict)
                    for i in v.get('ledger_ids', [])]
        es = [by_id.get(i, {}) for i in ids]
        manifest = {'schema': 1, 'card': p['card'], 'sample': k, 'subject': sid, 'kind': s['kind'], 'size_px': n,
                    'display_scale': p['display_px'] // n, 'palette': p['palette']['name'],
                    'palette_colors_used': len(used), 'alpha_cut': cut, 'base_foot': anchor, 'rows': rows,
                    'take': picks.get('attempt', 0), 'redo_reason': picks.get('redo_reason'), 'ledger_ids': ids,
                    'rejected_ledger_ids': rejected,
                    'cost_usd': round(sum(e.get('cost_usd') or 0
                                          for e in es + [by_id.get(i, {}) for i in rejected]), 6),
                    'seeds': [e.get('request', {}).get('seed') for e in es],
                    'prompts': sorted({e.get('request', {}).get('description') or e.get('request', {}).get('action')
                                       for e in es if e.get('request')} - {None}),
                    'output_sha256': [h for e in es for h in e.get('output_sha256', [])],
                    'rights_record': p['rights_record']}
        pixellab.write_json(d / 'manifest.json', manifest)
        result['samples'][k] = {'rows': {r: {'frames': len(v['frames']), 'foot_drift_px': v['foot_drift_px'],
                                             'clipped_px': v['clipped_px'], 'padded_to': v['padded_to']}
                                         for r, v in rows.items()},
                                'colors': len(used), 'cost_usd': manifest['cost_usd']}
    return result


# ---------------------------------------------------------------- comparison sheet (PNG + GIF, offline)
GLYPHS = {
    'A': '010101111101101', 'B': '110101110101110', 'C': '011100100100011', 'D': '110101101101110',
    'E': '111100110100111', 'F': '111100110100100', 'G': '011100101101011', 'H': '101101111101101',
    'I': '111010010010111', 'J': '001001001101010', 'K': '101101110101101', 'L': '100100100100111',
    'M': '101111111101101', 'N': '110101101101101', 'O': '010101101101010', 'P': '110101110100100',
    'Q': '010101101110011', 'R': '110101110101101', 'S': '011100010001110', 'T': '111010010010010',
    'U': '101101101101111', 'V': '101101101101010', 'W': '101101111111101', 'X': '101101010101101',
    'Y': '101101010010010', 'Z': '111001010100111', '0': '111101101101111', '1': '010110010010111',
    '2': '110001010100111', '3': '110001010001110', '4': '101101111001001', '5': '111100110001110',
    '6': '011100111101111', '7': '111001010010010', '8': '111101111101111', '9': '111101111001110',
    ' ': '000000000000000', '-': '000000111000000', '.': '000000000000010', ':': '000010000010000',
    '/': '001001010100100', '(': '010100100100010', ')': '010001001001010', 'x': '000101010101000',
    '=': '000111000111000', '+': '000010111010000', '$': '011110010011110'}


class Canvas:
    """Indexed image: one byte per pixel into a small colour list (GIF friendly)."""

    def __init__(self, w, h, colors, bg=0):
        self.w, self.h, self.colors = w, h, list(colors)
        self.px = bytearray([bg]) * (w * h)

    def index(self, rgb):
        rgb = tuple(rgb)
        if rgb not in self.colors:
            self.colors.append(rgb)
        return self.colors.index(rgb)

    def rect(self, x, y, w, h, ci):
        for yy in range(max(0, y), min(self.h, y + h)):
            x0, x1 = max(0, x), min(self.w, x + w)
            self.px[yy * self.w + x0:yy * self.w + x1] = bytes([ci]) * (x1 - x0)

    def text(self, x, y, s, ci, scale=2):
        for ch in s:
            g = GLYPHS.get(ch) or GLYPHS.get(ch.upper(), GLYPHS[' '])
            for r in range(5):
                for c in range(3):
                    if g[r * 3 + c] == '1':
                        self.rect(x + c * scale, y + r * scale, scale, scale, ci)
            x += 4 * scale

    def sprite(self, x, y, frame, scale):
        w, h, px = frame
        for yy in range(h):
            for xx in range(w):
                o = (yy * w + xx) * 4
                if px[o + 3] >= 128:
                    self.rect(x + xx * scale, y + yy * scale, scale, scale, self.index(px[o:o + 3]))

    def rgba(self):
        out = bytearray(self.w * self.h * 4)
        for i, ci in enumerate(self.px):
            out[i * 4:i * 4 + 3] = bytes(self.colors[ci])
            out[i * 4 + 3] = 255
        return out


def lzw(indices, min_size):
    """GIF LZW (variable code size, clear at 4095 like giflib), packed LSB first."""
    clear, eoi = 1 << min_size, (1 << min_size) + 1
    out, acc, nacc = bytearray(), 0, 0
    size, nxt, table = min_size + 1, eoi + 1, {}

    def emit(code):
        nonlocal acc, nacc
        acc |= code << nacc
        nacc += size
        while nacc >= 8:
            out.append(acc & 255)
            acc >>= 8
            nacc -= 8
    emit(clear)
    prefix = indices[0]
    for c in indices[1:]:
        k = (prefix << 8) | c
        code = table.get(k)
        if code is not None:
            prefix = code
            continue
        emit(prefix)
        if nxt >= 4095:
            emit(clear)
            table.clear()
            size, nxt = min_size + 1, eoi + 1
        else:
            table[k] = nxt
            nxt += 1
            if nxt > (1 << size) and size < 12:
                size += 1
        prefix = c
    emit(prefix)
    emit(eoi)
    if nacc:
        out.append(acc & 255)
    return bytes(out)


def gif(path, w, h, colors, frames, delays_cs):
    bits = max(2, (len(colors) - 1).bit_length())
    table = b''.join(bytes(c) for c in colors) + b'\0\0\0' * ((1 << bits) - len(colors))
    out = bytearray(b'GIF89a' + struct.pack('<HHBBB', w, h, 0x80 | ((bits - 1) << 4) | (bits - 1), 0, 0) + table)
    out += b'!\xff\x0bNETSCAPE2.0\x03\x01\x00\x00\x00'
    for px, delay in zip(frames, delays_cs):
        out += b'!\xf9\x04\x04' + struct.pack('<H', delay) + b'\x00\x00'
        out += b',' + struct.pack('<HHHHB', 0, 0, w, h, 0) + bytes([bits])
        data = lzw(px, bits)
        for i in range(0, len(data), 255):
            out += bytes([len(data[i:i + 255])]) + data[i:i + 255]
        out += b'\x00'
    out += b';'
    Path(path).parent.mkdir(parents=True, exist_ok=True)
    Path(path).write_bytes(bytes(out))


SHEET_BG, SHEET_INK, SHEET_DIM, SHEET_CELL = (38, 44, 52), (242, 236, 228), (150, 156, 168), (76, 122, 60)


def _frames(d, row):
    return [pngio.read_rgba(d / 'frames' / x) for x in row['frames']]


def sheet(p, out=SAMPLE_ROOT, review=REVIEW_ROOT):
    """Comparison of the two grains at the same on-screen size (display_px): one line per subject; per grain
    the idle loop and (heroes) the run loop. PNG = fixed frames; GIF = the loops (idle shown at 6 fps)."""
    out, review = Path(out), Path(review)
    D, gap, pad = p['display_px'], 8, 16
    subjects = list(p['subjects'])
    sizes = p['sizes']
    loaded = {}
    for k in keys(p):
        sid, n = k.split('.')
        mf = out / f'{sid}_{n}' / 'manifest.json'
        if mf.is_file():
            loaded[k] = json.loads(mf.read_text())
    missing = [k for k in keys(p) if k not in loaded]
    now = {sid: pngio.read_rgba(ROOT / path) for sid, path in p.get('now_reference', {}).items()
           if (ROOT / path).is_file()}
    still_cols = 4                              # idle 1, run 1/3/5 (heroes) or idle 1/3/5 (mobs)
    gw = still_cols * (D + gap)
    head, line_h = 64, D + 40
    W = pad * 2 + (D + gap) + len(sizes) * (gw + 24)
    H = head + len(subjects) * line_h + 40
    still = Canvas(W, H, [SHEET_BG, SHEET_INK, SHEET_DIM, SHEET_CELL])
    still.text(pad, 12, 'KESTREL PIXEL GRAIN SAMPLE  KES-C-36', 1, 3)
    x0 = pad + D + gap + 24
    still.text(pad, 42, 'NOW 80PX', 2, 2)
    for gi, n in enumerate(sizes):
        still.text(x0 + gi * (gw + 24), 42, f'{n}x{n} PX  x{D // n}  = {D}PX ON SCREEN', 1, 2)
    anim_cells = []                             # (x, y, scale, frames, fps)
    for li, sid in enumerate(subjects):
        y = head + li * line_h
        still.text(pad, y, sid.upper(), 1, 2)
        cy = y + 16
        still.rect(pad, cy, D, D, 3)
        if sid in now:
            still.sprite(pad, cy, now[sid], 1)
        for gi, n in enumerate(sizes):
            k = f'{sid}.{n}'
            gx = x0 + gi * (gw + 24)
            for c in range(still_cols):
                still.rect(gx + c * (D + gap), cy, D, D, 3)
            m = loaded.get(k)
            if not m:
                still.text(gx + 4, cy + D // 2 - 5, 'NOT GENERATED', 2, 2)
                continue
            d = out / f'{sid}_{n}'
            scale = D // n
            rows = m['rows']
            idle = next((r for a, r in rows.items() if a.startswith('idle.')), None)
            run = next((r for a, r in rows.items() if a.startswith('run.')), None)
            if run:
                pick = [_frames(d, idle)[0]] if idle else []
                rf = _frames(d, run)
                pick += [rf[i] for i in (0, 2, 4) if i < len(rf)]
            elif idle:
                f = _frames(d, idle)
                pick = [f[i] for i in (0, 2, 4) if i < len(f)]
            else:
                pick = []
            for c, f in enumerate(pick[:still_cols]):
                still.sprite(gx + c * (D + gap), cy, f, scale)
            for c, r in enumerate([x for x in (idle, run) if x]):
                anim_cells.append((gx + c * (D + gap), cy, scale, _frames(d, r), r['fps']))
    still.text(pad, H - 26, 'PALETTE ' + p['palette']['name'].upper() + ' (' + str(len(p['palette']['colors'])) +
               ' COLOURS)  NEAREST NEIGHBOUR  NO SMOOTHING', 2, 2)
    review.mkdir(parents=True, exist_ok=True)
    png_path = review / 'sample_sheet.png'
    pngio.write_rgba(png_path, W, H, still.rgba())
    # GIF: same layout, the animated cells cycle; 24 ticks at 12 fps = 2 s (run 8 frames x3, idle 6 frames x2 at 6 fps)
    ticks = 24
    frames = []
    for t in range(ticks):
        c = Canvas(W, H, [])
        c.colors = still.colors                 # one shared colour table for the whole GIF
        c.px[:] = still.px
        for x, y, scale, fr, fps in anim_cells:
            c.rect(x, y, D, D, 3)
            i = (t if fps >= 12 else t // 2) % len(fr)
            c.sprite(x, y, fr[i], scale)
        frames.append(bytes(c.px))
    if len(still.colors) > 256:
        raise ValueError(f'sheet needs {len(still.colors)} colours, a GIF holds 256')
    gif_path = review / 'sample_anim.gif'
    delays = [8 if t % 3 != 2 else 9 for t in range(ticks)]
    gif(gif_path, W, H, still.colors, frames, delays)
    return {'mode': 'offline', 'provider_requests': 0, 'png': assets.show(png_path), 'gif': assets.show(gif_path),
            'png_sha256': pixellab.sha(png_path.read_bytes()), 'gif_sha256': pixellab.sha(gif_path.read_bytes()),
            'size': [W, H], 'colors': len(still.colors), 'missing': missing}


# ---------------------------------------------------------------- hashes and verification (offline)
def write_hashes(out=SAMPLE_ROOT):
    out = Path(out)
    files = {f.relative_to(out).as_posix(): pixellab.sha(f.read_bytes()) for f in sorted(out.rglob('*'))
             if f.is_file() and f.name != 'hashes.json'}
    pixellab.write_json(out / 'hashes.json', {'schema': 1, 'files': files})
    return {'mode': 'offline', 'provider_requests': 0, 'files': len(files)}


def verify(out=SAMPLE_ROOT, ledger_path=None):
    """Every file matches hashes.json; every raw original was returned by an ok ledger call."""
    out = Path(out)
    ledger_path = Path(ledger_path or out.parent / 'ledger.json')
    entries = json.loads(ledger_path.read_text())['entries'] if ledger_path.is_file() else []
    returned = {h for e in entries if e['status'] == 'ok' for h in e.get('output_sha256', [])}
    problems = []
    if not (out / 'hashes.json').is_file():
        return {'mode': 'offline', 'provider_requests': 0, 'ok': False, 'problems': ['no hashes.json'],
                'files_checked': 0}
    want = json.loads((out / 'hashes.json').read_text())['files']
    have = {f.relative_to(out).as_posix() for f in out.rglob('*') if f.is_file() and f.name != 'hashes.json'}
    problems += [f'{x} not in hashes.json' for x in sorted(have - set(want))]
    problems += [f'{x} missing' for x in sorted(set(want) - have)]
    for rel in sorted(have & set(want)):
        data = (out / rel).read_bytes()
        if pixellab.sha(data) != want[rel]:
            problems.append(f'{rel} hash mismatch')
        if '/raw/' in rel and rel.endswith('.png') and pixellab.sha(data) not in returned:
            problems.append(f'{rel} not returned by any ok ledger call')
    return {'mode': 'offline', 'provider_requests': 0, 'ok': not problems, 'problems': problems,
            'files_checked': len(have)}


# ---------------------------------------------------------------- cli
def main(argv=None, transport=pixellab.urllib_transport, environ=os.environ, home=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--profile', default=str(PROFILE_PATH))
    ap.add_argument('--out', default=str(SAMPLE_ROOT), help='sample tree (default art/source/pixelart/sample, committed)')
    ap.add_argument('--ledger', help='call ledger (default <out>/../ledger.json)')
    ap.add_argument('--review', default=str(REVIEW_ROOT))
    sub = ap.add_subparsers(dest='command', required=True)
    sub.add_parser('plan')
    s = sub.add_parser('sample')
    s.add_argument('--live', action='store_true', help='call PixelLab (needs the key file); default dry-run')
    s.add_argument('--only', help='comma list of <subject>.<size>, e.g. bruno.32,goblin.24')
    s.add_argument('--redo', action='append', metavar='SAMPLE=REASON',
                   help='new take of a sample rejected by looking, e.g. guard.32="faces right"; repeatable')
    for name in ('process', 'sheet', 'hash', 'verify'):
        sub.add_parser(name)
    a = ap.parse_args(argv)
    p = load_profile(a.profile)
    only = set(a.only.split(',')) if getattr(a, 'only', None) else None
    redo = dict(x.split('=', 1) for x in a.redo) if getattr(a, 'redo', None) else None
    for sel in (only, set(redo or ())):
        if sel and not sel <= set(keys(p)):
            ap.error(f'unknown samples {sorted(sel - set(keys(p)))}; have {keys(p)}')
    ledger_path = Path(a.ledger) if a.ledger else Path(a.out).parent / 'ledger.json'
    if a.command == 'plan' or (a.command == 'sample' and not a.live):
        ledger = PhaseLedger(ledger_path, p, 'sample') if ledger_path.is_file() else None
        result = plan(p, set(redo) if redo else only, ledger)
    elif a.command == 'sample':
        key, source = pixellab.resolve_key(p, environ, home)
        if not key:
            ap.error(f'缺密钥 / missing API key: {source}; nothing was sent. Omit --live for the dry-run plan.')
        result = sample_live(p, key, a.out, ledger_path, only, transport, key_source=source, redo=redo)
    elif a.command == 'process':
        result = process(p, a.out, ledger_path)
    elif a.command == 'sheet':
        result = sheet(p, a.out, a.review)
    elif a.command == 'hash':
        result = write_hashes(a.out)
    else:
        result = verify(a.out, ledger_path)
    print(json.dumps(result, indent=2, ensure_ascii=False, default=str))
    if a.command == 'sample' and a.live:
        return {'done': 0, 'budget_stop': 3, 'low_credit': 3}.get(result.get('status'), 1)
    return 0 if result.get('ok', True) else 1


if __name__ == '__main__':
    sys.exit(main())

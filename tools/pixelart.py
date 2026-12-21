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
Step 2, full set after the owner chose grain_32 (Q-35; art/pixelart.json full):
  full-plan [--only ...]    calls, estimate, work budget (ledger shared with the sample)
  full-run [--live]         heroes (pixen base 28 px centred on 32, 8 rotations, 5 actions x 8 directions), mobs and
           [--redo U=WHY]   boss (facing W, 4-5 actions) through tools/pixellab.py run_live with the palette route
                            pixel32 / pixel64; then backgrounds, UI, projectiles (pixen) and effects (/vfx); resumable
  full-process              offline: characters re-normalised + validated, props palette-cut + validate-props
  full-sheet                offline: contact sheets, overview PNGs and a GIF in art/work/pixelart/full
  full-hash | full-verify   offline: hashes.json for art/source/pixelart/full; raw originals matched with the ledger
  font --source <ttf>       cut the OFL Fusion Pixel 12 px zh_hans font (needs fontTools)
App icon (KES-C-55, cap Q-60; art/pixelart.json icon, own ledger art/source/pixelart/icon/ledger.json):
  icon-plan | icon-run [--live] [--redo C=WHY]   three candidate emblems, one create-image-pixen call each
  icon-process              offline: palette cut, layers on whole cells (legacy plate 48, adaptive 54: foreground,
                            background, monochrome), safe-zone and mask checks -> manifest.json
  icon-sheet                offline: candidates at 48 px and mask previews in art/work/pixelart/icon (not committed)
  icon-install [--check]    offline: the picked candidate enlarged by nearest neighbour into game/ (icon.install)
  icon-hash | icon-verify   offline: hashes.json; raw originals matched with the icon ledger
--live reads the token the same way as tools/pixellab.py (key file only, never printed or stored). Every attempt is
appended to the ledger (default art/source/pixelart/ledger.json). A call is refused when it could pass the phase cap
or the card budget; the account credit (GET /balance, free) must cover the phase estimate before anything is spent.
"""
import argparse
import json
import os
import shutil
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
FULL_ROOT = SOURCE_ROOT / 'full'
LEDGER_PATH = SOURCE_ROOT / 'ledger.json'
REVIEW_ROOT = ROOT / 'art/work/pixelart'      # comparison sheets: card attachments, not committed (DECISIONS K01b)
PROVIDER_KEYS = ('provider', 'api_base', 'api_hosts', 'download_hosts', 'api_doc', 'api_doc_sha256', 'key_file_env',
                 'key_file_default', 'usd_per_generation', 'ceiling_generations', 'typical_usd', 'http', 'poll',
                 'concurrency', 'expected_retry_share')
BudgetStop, CallFailed = pixellab.BudgetStop, pixellab.CallFailed


def load_profile(path=PROFILE_PATH, provider_path=pixellab.PROFILE_PATH):
    prov = pixellab.load_profile(provider_path)
    p = {k: prov[k] for k in PROVIDER_KEYS}
    p.update(json.loads(Path(path).read_text(encoding='utf-8')))
    return p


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


def apicheck(p, spec_bytes, bodies=None):
    """The public spec still has every endpoint and field this tool sends (enums included).
    bodies: {path: request body}; default the two sample requests."""
    bodies = bodies or {'/create-image-pixen': base_body(p, next(iter(p['subjects'])), p['sizes'][0]),
                        '/animate-with-text-v3': anim_body(p, next(iter(p['subjects'])), p['sizes'][0], 'idle', b'')}
    spec = json.loads(spec_bytes)
    schemas = spec.get('components', {}).get('schemas', {})

    def resolve(sch):
        while isinstance(sch, dict) and '$ref' in sch:
            sch = schemas.get(sch['$ref'].rsplit('/', 1)[-1], {})
        return sch or {}
    problems = []
    for path in bodies:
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
hex_rgb, lab, Palette, clean = pixellab.hex_rgb, pixellab.lab, pixellab.Palette, pixellab.clean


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


# ---------------------------------------------------------------- full set (step 2, after Q-35)
CHAR_KINDS = ('heroes', 'mobs', 'boss')
PROP_GROUPS = ('backgrounds', 'ui', 'projectiles', 'fx')
PROP_DIRS = {'backgrounds': 'bg', 'ui': 'ui', 'projectiles': 'proj', 'fx': 'fx'}


def full_ids(p, only=None):
    """Work units in order: character subject ids, then '<group>.<item>'. only: ids, kinds or groups."""
    f = p['full']
    out = [sid for k in CHAR_KINDS for sid, s in f['subjects'].items() if s['kind'] == k]
    out += [f'{g}.{i}' for g in PROP_GROUPS for i in f[g]['items']]
    if not only:
        return out
    return [u for u in out if u in only or u.split('.')[0] in only or f['subjects'].get(u, {}).get('kind') in only]


def take_of(char_dir):
    path = Path(char_dir) / 'take.json'
    return json.loads(path.read_text()) if path.is_file() else {'take': 0, 'rejected': []}


def char_profile(p, sid, take=0):
    """pixellab.run_live / normalize profile for one character subject (pixel32 / pixel64 route)."""
    f = p['full']
    s = f['subjects'][sid]
    k = f['kinds'][s['kind']]
    prov = pixellab.load_profile()
    out = {key: p[key] for key in PROVIDER_KEYS}
    out.update(card=p['card'], budget_usd=f['work_budget_usd'], owner_cap_usd=p['owner_cap_usd'],
               stop_margin_usd=p['stop_margin_usd'], typical_usd=f['typical_usd'],
               ceiling_generations=f['ceiling_generations'], expected_retry_share=f['expected_retry_share'],
               concurrency=f['concurrency'], content_retries=f['content_retries'], retry_codes=f['retry_codes'],
               frame_align=f['frame_align'], strip_shadow=None, route=k['route'], version=f['version'],
               rights_record=p['rights_record'], image_size=[k['gen_px'], k['gen_px']],
               base_canvas=[k['size'], k['size']], base_dir=k['base_dir'], view=p['view'], outline=p['outline'],
               detail=p['detail'], directions=k['directions'], rotation_order=prov['rotation_order'],
               direction_words=prov['direction_words'], animator={'default': 'text'},
               actions={a: {'prompt': f['actions'][a]} for a in k['actions']},
               palette=p['palette']['colors'], palette_name=p['palette']['name'], alpha_cut=p['alpha_cut'],
               asset_kind=k['asset_kind'], brief_ref='art/pixelart.json#full.subjects.',
               ledger_tags={'phase': 'full', 'kind': s['kind']})
    h = {x: s[x] for x in ('look', 'hold', 'attack', 'cast', 'shield') if x in s}
    h.update(seed=s['seed'] + 200000 * take, base=s['base'] + ' ' + p['style'], cast=s.get('cast', ''))
    h.setdefault('shield', None)
    out['heroes'] = {sid: h}
    return out


def prop_spec(p, unit):
    g, i = unit.split('.', 1)
    return g, i, p['full'][g]['items'][i]


def prop_body(p, unit, attempt=0):
    f = p['full']
    g, _, spec = prop_spec(p, unit)
    if g == 'fx':
        return {'description': f"{spec['prompt']} About {spec['px']}x{spec['px']} pixels. {f['fx']['style']}",
                'artist': 'lite', 'name': 'kestrel-' + unit.split('.', 1)[1]}
    w, h = f[g].get('gen_px') or spec['size']
    body = {'description': spec['prompt'] + ' ' + f['image_style'], 'image_size': {'width': w, 'height': h},
            'no_background': g != 'backgrounds', 'outline': p['outline'], 'detail': p['detail'],
            'seed': spec['seed'] + 1000 * attempt}
    if g == 'backgrounds':
        body['view'] = p['view']
    return body


def full_plan(p, only=None, ledger=None):
    f = p['full']
    calls = []
    for u in full_ids(p, only):
        if u in f['subjects']:
            s = f['subjects'][u]
            k = f['kinds'][s['kind']]
            calls.append({'unit': u, 'step': 'base', 'model': 'create-image-pixen'})
            if k['directions'] != [k['base_dir']]:
                calls.append({'unit': u, 'step': 'rotations', 'model': 'generate-8-rotations-v3'})
            calls += [{'unit': u, 'step': 'animate', 'row': f'{a}.{d}', 'model': 'animate-with-text-v3'}
                      for a in k['actions'] for d in k['directions']]
        else:
            g = u.split('.')[0]
            calls.append({'unit': u, 'step': 'vfx' if g == 'fx' else 'image',
                          'model': 'vfx' if g == 'fx' else 'create-image-pixen',
                          'big': g == 'backgrounds'})
    for c in calls:                     # a background is priced by area: plan it at the pixen ceiling
        gens = f['ceiling_generations'][c['model']]
        c['typical_usd'] = round(gens * p['usd_per_generation'], 4) if c.pop('big', False) else f['typical_usd'][c['model']]
    typical = sum(c['typical_usd'] for c in calls)
    anim = sum(c['typical_usd'] for c in calls if c['step'] == 'animate')
    expected = round(typical + f['expected_retry_share'] * anim, 4)
    spent = ledger.spent() if ledger else 0
    limit = round(f['work_budget_usd'] - p['stop_margin_usd'], 4)
    return {'mode': 'dry_run', 'provider_requests': 0, 'phase': 'full', 'grain_decision': p.get('grain_decision'),
            'units': full_ids(p, only), 'first_pass_calls': len(calls), 'typical_usd_first_pass': round(typical, 4),
            'expected_usd_with_retries': expected, 'ledger_spent_usd': spent, 'stop_at_usd': limit,
            'phase_cap_usd': p['phases']['full']['cap_usd'], 'owner_cap_usd': p['owner_cap_usd'],
            'cap_decision': p.get('cap_decision'), 'fits_budget': spent + expected <= limit,
            'by_model': dict(Counter(c['model'] for c in calls)), 'calls': calls}


def full_apicheck_bodies(p):
    f = p['full']
    sid = next(iter(f['subjects']))
    cp = char_profile(p, sid)
    hero = next(u for u in f['subjects'] if f['subjects'][u]['kind'] == 'heroes')
    hp = char_profile(p, hero)
    k = next(iter(cp['actions']))
    return {'/create-image-pixen': prop_body(p, next(u for u in full_ids(p) if u.startswith('backgrounds.'))),
            '/generate-8-rotations-v3': pixellab.rotations_body(hp, hero, b''),
            '/animate-with-text-v3': pixellab.text_body(cp, sid, f'{k}.{cp["directions"][0]}', b''),
            '/vfx': prop_body(p, next(u for u in full_ids(p) if u.startswith('fx.')))}


def available_usd(p, bal):
    """Account credit plus subscription generations at usd_per_generation (GET /balance numbers)."""
    credit = bal.get('credits_usd') if isinstance(bal, dict) else None
    sub = (bal or {}).get('subscription') or {}
    gens = sub.get('generations') if isinstance(sub.get('generations'), (int, float)) else 0
    if not isinstance(credit, (int, float)):
        return None
    return round(credit + gens * p['usd_per_generation'], 4)


def _files(result):
    """[(name, url)] from a /vfx result's files (a {name: url} map or a list of {name, url})."""
    files = (result or {}).get('files')
    if isinstance(files, dict):
        return [(n, u if isinstance(u, str) else (u or {}).get('url')) for n, u in files.items()]
    if isinstance(files, list):
        return [(x.get('name') or x.get('filename') or '', x.get('url')) for x in files if isinstance(x, dict)]
    return []


def fx_download(s, d, tag, entry):
    """Spritesheet PNG + JSON of a delivered /vfx job (raw/<tag>/result.json); hashes go into its ledger entry."""
    result = json.loads((d / 'raw' / tag / 'result.json').read_text())
    files = _files(result)
    png = next(((n, u) for n, u in files if n.endswith('.png') and not n.endswith('-normals.png')), None)
    meta = next(((n, u) for n, u in files if n.endswith('.json')), None)
    if not png or not meta:
        raise CallFailed(f'vfx result without spritesheet PNG + JSON: {[n for n, _ in files]}')
    data = {'sheet.png': s.api.download(png[1]), 'sheet.json': s.api.download(meta[1])}
    for name, b in data.items():
        (d / 'raw' / tag / name).write_bytes(b)
    with s.ledger.lock:
        entry['output_sha256'] = [pixellab.sha(data['sheet.png']), pixellab.sha(data['sheet.json'])]
        entry['files'] = [png[0], meta[0]]
        s.ledger.save()


def prop_one(s, p, unit, out, redo=None):
    """One background / UI element / projectile (pixen) or effect (/vfx). redo: a new take after looking;
    earlier (paid) takes stay under raw/ and in picks.history. Resumes a delivered effect's download."""
    g, item, spec = prop_spec(p, unit)
    d = Path(out) / PROP_DIRS[g] / item
    picks_path = d / 'picks.json'
    picks = json.loads(picks_path.read_text()) if picks_path.is_file() else {}
    if redo and picks:
        picks = {'attempt': picks.get('attempt', 0) + 1, 'redo_reason': redo,
                 'history': picks.pop('history', []) + [{x: v for x, v in picks.items() if x != 'redo_reason'}]}
        pixellab.write_json(picks_path, picks)
    attempt = picks.get('attempt', 0)
    tag = f'a{attempt}'
    if picks.get('raw') == tag and not picks.get('pending_download'):
        return unit
    meta = {'hero': item, 'unit': unit, 'step': 'vfx' if g == 'fx' else 'image', 'take': attempt}
    if g == 'fx':
        if not picks.get('pending_download'):
            _, result, entry = s.api.call('vfx', prop_body(p, unit, attempt), meta, want='result')
            keep = {x: result.get(x) for x in ('effect_id', 'name', 'message', 'canvas', 'frames', 'fps', 'loop',
                                               'anchor', 'parts', 'files') if isinstance(result, dict)}
            pixellab.write_json(d / 'raw' / tag / 'result.json', keep)
            picks.update(raw=tag, ledger_ids=[entry['id']], pending_download=True)
            pixellab.write_json(picks_path, picks)
        with s.ledger.lock:
            entry = next(e for e in s.ledger.entries if e['id'] == picks['ledger_ids'][-1])
        fx_download(s, d, tag, entry)
        picks.pop('pending_download')
    else:
        pngs, _, entry = s.api.call('create-image-pixen', prop_body(p, unit, attempt), meta)
        pixellab.save_raw(d, tag, pngs[:1])
        picks.update(raw=tag, ledger_ids=[entry['id']])
    pixellab.write_json(picks_path, picks)
    return unit


def char_one(p, sid, out, key, transport, sleep, clock, key_source, ledger_path, redo=None, spec_checked=None):
    """One character through pixellab.run_live. redo: 'reason' = whole new take (base and every row; the
    old take moves to rejected/take<N>), or {row: reason} = those rows again (kept unless validate is worse)."""
    s = p['full']['subjects'][sid]
    kind_dir = Path(out) / s['kind']
    d = kind_dir / sid
    t = take_of(d)
    if isinstance(redo, str) and d.is_dir():
        dest = d / 'rejected' / f'take{t["take"]}'
        dest.mkdir(parents=True, exist_ok=True)
        for name in ('raw', 'picks.json', 'manifest.json', 'validate.json', 'run.json'):
            if (d / name).exists():
                shutil.move(str(d / name), str(dest / name))
        shutil.rmtree(d / 'frames', ignore_errors=True)
        t = {'take': t['take'] + 1, 'rejected': t['rejected'] + [{'take': t['take'], 'reason': redo}]}
        pixellab.write_json(d / 'take.json', t)
    rows = set(redo) if isinstance(redo, dict) else None
    prof = dict(char_profile(p, sid, t['take']), spec_checked=spec_checked)
    res = pixellab.run_live(prof, sid, kind_dir, key, transport, sleep, clock, key_source, ledger_path=ledger_path,
                            redo=rows)
    shutil.rmtree(d / 'sheets', ignore_errors=True)        # review copies: `full-sheet` writes them to art/work
    if rows:
        res['redo_reasons'] = redo
    return res


def full_live(p, key, out=FULL_ROOT, ledger_path=LEDGER_PATH, only=None, redo=None,
              transport=pixellab.urllib_transport, sleep=time.sleep, clock=time.monotonic, key_source=None):
    """Characters one after another (each runs its rows in parallel), then props in parallel. Stops before
    spending when the API drifted or the account cannot cover the estimate."""
    out, ledger_path = Path(out), Path(ledger_path)
    redo = redo or {}
    units = full_ids(p, only)
    if redo:
        units = [u for u in units if u in redo]
    t0 = clock()
    prof = char_profile(p, next(iter(p['full']['subjects'])))
    sess = pixellab.Session(prof, out, key, transport, sleep, clock, ledger_path, key_source)
    summary = {'mode': 'live', 'phase': 'full', 'started_at': pixellab.now(), 'key_source': key_source,
               'units': units, 'redo': redo or None}
    try:
        status, spec = transport('GET', p['api_doc'], {'Accept': 'application/json'}, None, p['http']['timeout_s'])
        check = apicheck(p, spec, full_apicheck_bodies(p)) if status == 200 else {'ok': None, 'problems': [f'spec HTTP {status}']}
    except (OSError, ValueError) as e:
        check = {'ok': None, 'problems': [sess.api.redact(e)]}
    summary['apicheck'] = check
    if check['ok'] is False:
        summary['status'] = 'api_drift'
        return full_finish(sess, summary, t0, clock, out)
    est = full_plan(p, set(units), sess.ledger)
    summary['estimate_usd'] = est['expected_usd_with_retries']
    summary['balance_before'] = bal = sess.api.balance()
    have = available_usd(p, bal)
    if have is None or have < est['expected_usd_with_retries'] + p['stop_margin_usd']:
        summary.update(status='low_credit', error=f'account credit + subscription ${have} does not cover the estimate '
                       f'${est["expected_usd_with_retries"]} + margin ${p["stop_margin_usd"]}; nothing generated, '
                       'report to PM (no top-up by the tool)')
        return full_finish(sess, summary, t0, clock, out)
    if not est['fits_budget']:
        summary.update(status='budget_stop', error=f'ledger ${est["ledger_spent_usd"]} + estimate '
                       f'${est["expected_usd_with_retries"]} would pass ${est["stop_at_usd"]}; nothing generated')
        return full_finish(sess, summary, t0, clock, out)
    chars = {}
    for u in units:
        if u in p['full']['subjects']:
            r = char_one(p, u, out, key, transport, sleep, clock, key_source, ledger_path, redo.get(u), check)
            chars[u] = {x: r.get(x) for x in ('status', 'validate_ok', 'errors', 'error_codes', 'error', 'row_errors',
                                              'content_retries', 'redo_reasons')}
            if r.get('status') == 'budget_stop':
                summary.update(status='budget_stop', error=r.get('error'), characters=chars)
                return full_finish(sess, summary, t0, clock, out)
    summary['characters'] = chars
    sess.ledger = pixellab.Ledger(ledger_path, prof)    # re-read: the character runs appended to the file
    sess.api.ledger = sess.ledger
    props = [u for u in units if u not in p['full']['subjects']]
    done, errors, stop = pixellab.parallel(sess, [(u, (lambda u=u: prop_one(sess, p, u, out, redo.get(u)))) for u in props])
    bad = [u for u, r in chars.items() if r.get('status') != 'done']
    summary.update(props_done=sorted(done), props_errors=errors or None, error=stop or summary.get('error'),
                   status='budget_stop' if stop else ('incomplete' if errors or bad else 'done'))
    return full_finish(sess, summary, t0, clock, out)


def full_finish(sess, summary, t0, clock, out):
    summary['balance_after'] = sess.api.balance() if summary.get('status') not in ('api_drift',) else None
    ledger = pixellab.Ledger(sess.ledger.path, sess.p)
    summary.update(finished_at=pixellab.now(), elapsed_s=round(clock() - t0, 2),
                   provider_requests=sess.api.requests, spent_usd_total=ledger.spent(),
                   full_spent_usd=round(sum(e.get('cost_usd') or 0 for e in ledger.entries if e.get('phase') == 'full'), 6))
    path = Path(out) / 'run.json'
    runs = json.loads(path.read_text()).get('runs', []) if path.is_file() else []
    pixellab.write_json(path, {'runs': runs + [summary]})
    return summary


# ---------------------------------------------------------------- full set: offline processing
def fx_frames(d, tag):
    """Frames of a /vfx spritesheet: Aseprite-style JSON frames {frame: {x, y, w, h}, duration} when present,
    else equal cells along the longer side (count from 'frames'). Returns ([(w, h, px)], [ms], meta)."""
    sheet = pngio.decode_any((d / 'raw' / tag / 'sheet.png').read_bytes())
    doc = json.loads((d / 'raw' / tag / 'sheet.json').read_text())
    W, H, px = sheet
    fr = doc.get('frames')
    rects, durs = [], []
    if isinstance(fr, dict):
        fr = list(fr.values())
    if isinstance(fr, list) and fr and isinstance(fr[0], dict) and 'frame' in fr[0]:
        for x in fr:
            r = x['frame']
            rects.append((r['x'], r['y'], r['w'], r['h']))
            durs.append(x.get('duration'))
    else:
        n = fr if isinstance(fr, int) else len(fr) if isinstance(fr, list) and fr else 1
        horiz = W >= H
        cw, ch = (W // n, H) if horiz else (W, H // n)
        rects = [((i * cw, 0, cw, ch) if horiz else (0, i * ch, cw, ch)) for i in range(n)]
        durs = [x.get('duration') if isinstance(x, dict) else None for x in (fr if isinstance(fr, list) else [None] * n)]
    frames = []
    for x0, y0, w, h in rects:
        out = bytearray(w * h * 4)
        for y in range(h):
            o = ((y0 + y) * W + x0) * 4
            out[y * w * 4:(y + 1) * w * 4] = px[o:o + w * 4]
        frames.append((w, h, out))
    return frames, durs, doc


def process_props(p, group, out=FULL_ROOT, ledger_path=LEDGER_PATH):
    """raw take -> palette / alpha cut (backgrounds cropped to size) -> <group>/manifest.json + validate.json."""
    f = p['full']
    gdir = Path(out) / PROP_DIRS[group]
    entries = json.loads(Path(ledger_path).read_text())['entries'] if Path(ledger_path).is_file() else []
    by_id = {e['id']: e for e in entries}
    pal = Palette(p['palette']['colors'])
    items = []
    for item, spec in f[group]['items'].items():
        d = gdir / item
        if not (d / 'picks.json').is_file():
            continue
        picks = json.loads((d / 'picks.json').read_text())
        if 'raw' not in picks or picks.get('pending_download'):
            continue
        tag = picks['raw']
        rejected = [i for h in picks.get('history', []) for i in h.get('ledger_ids', [])]
        es = [by_id.get(i, {}) for i in picks['ledger_ids']]
        rec = {'id': item, 'take': picks.get('attempt', 0), 'redo_reason': picks.get('redo_reason'),
               'raw_dir': f'{item}/raw/{tag}', 'ledger_ids': picks['ledger_ids'], 'rejected_ledger_ids': rejected,
               'cost_usd': round(sum(e.get('cost_usd') or 0 for e in es + [by_id.get(i, {}) for i in rejected]), 6),
               'prompt': (es[0].get('request') or {}).get('description') if es else None,
               'seed': (es[0].get('request') or {}).get('seed') if es else None,
               'output_sha256': [h for e in es for h in e.get('output_sha256', [])]}
        for old in d.glob('*.png'):
            old.unlink()
        if group == 'fx':
            fdir = d / 'frames'
            fdir.mkdir(exist_ok=True)
            for old in fdir.glob('*.png'):
                old.unlink()
            frames, durs, doc = fx_frames(d, tag)
            dropped = 0                       # a one-shot effect may fade out to an empty last frame: drop it
            while not spec.get('loop') and len(frames) > 1 and max(frames[-1][2][3::4]) < p['alpha_cut']:
                frames, durs, dropped = frames[:-1], durs[:-1], dropped + 1
            names, used = [], Counter()
            for i, fr in enumerate(frames):
                c, u = clean(fr, pal, p['alpha_cut'])
                used.update(u)
                name = f'{item}_{i + 1:02d}.png'
                pngio.write_rgba(fdir / name, c[0], c[1], c[2])
                names.append(f'{item}/frames/{name}')
            res = json.loads((d / 'raw' / tag / 'result.json').read_text())
            ms = [x for x in durs if isinstance(x, (int, float))]
            fps = res.get('fps') or (round(1000 / (sum(ms) / len(ms))) if ms else 12)
            rec.update(frames=names, size=[frames[0][0], frames[0][1]] if frames else None, fps=fps,
                       loop=bool(spec.get('loop', res.get('loop', False))), anchor=res.get('anchor'),
                       durations_ms=durs, dropped_empty_tail=dropped, effect_id=res.get('effect_id'),
                       message=res.get('message'),
                       colors_used=len(used))
        else:
            raw = pngio.decode_any((d / 'raw' / tag / 'frame_01.png').read_bytes())
            c, used = clean(raw, pal, p['alpha_cut'])
            if group == 'backgrounds':
                w, h = f[group]['size']
                if c[0] == w and c[1] >= h:     # pixen sizes are multiples of 4: drop the extra bottom rows
                    c = (w, h, bytes(c[2][:w * h * 4]))
            name = f'{item}.png'
            pngio.write_rgba(d / name, c[0], c[1], c[2])
            rec.update(file=f'{item}/{name}', size=[c[0], c[1]], raw_size=[raw[0], raw[1]], colors_used=len(used),
                       opaque=group == 'backgrounds')
        items.append(rec)
    manifest = {'schema': 1, 'kind': 'kestrel.pixel_props', 'card': p['card'], 'group': group,
                'grain_decision': p.get('grain_decision'), 'palette': {'name': p['palette']['name'],
                                                                       'colors': p['palette']['colors']},
                'alpha_cut': p['alpha_cut'], 'display_scale': 3, 'rights_record': p['rights_record'],
                'note': f[group]['note'], 'items': items}
    mpath = gdir / 'manifest.json'
    pixellab.write_json(mpath, manifest)
    rep = assets.run_validate_props(mpath)
    pixellab.write_json(gdir / 'validate.json', rep)
    return rep


def full_process(p, out=FULL_ROOT, ledger_path=LEDGER_PATH):
    """Offline: every character re-normalised (pixellab.normalize + validate) and every prop group."""
    out = Path(out)
    result = {'mode': 'offline', 'provider_requests': 0, 'characters': {}, 'props': {}}
    for sid, s in p['full']['subjects'].items():
        d = out / s['kind'] / sid
        if not (d / 'picks.json').is_file():
            continue
        r = pixellab.normalize(char_profile(p, sid, take_of(d)['take']), sid, out / s['kind'], ledger_path)
        result['characters'][sid] = {'ok': r['ok'], 'frames': r['frames_checked'], 'errors': len(r['errors']),
                                     'error_codes': dict(Counter(e['code'] for e in r['errors'])),
                                     'warnings': len(r['warnings'])}
    for g in PROP_GROUPS:
        if (out / PROP_DIRS[g]).is_dir():
            r = process_props(p, g, out, ledger_path)
            result['props'][g] = {'ok': r['ok'], 'items': r['items_checked'], 'errors': len(r['errors']),
                                  'error_codes': dict(Counter(e['code'] for e in r['errors'])),
                                  'warnings': len(r['warnings'])}
    return result


# ---------------------------------------------------------------- full set: review sheets (art/work, not committed)
def _char_manifests(p, out):
    for sid, s in p['full']['subjects'].items():
        mf = Path(out) / s['kind'] / sid / 'manifest.json'
        if mf.is_file():
            yield sid, s, json.loads(mf.read_text()), mf.parent


def _row_frames(d, m, action, direction):
    a = next((x for x in m['assets'] if x['action'] == action), None)
    row = next((r for r in (a or {}).get('rows', []) if r['dir'] == direction), None)
    return [pngio.read_rgba(d / 'frames' / x) for x in (row or {}).get('frames', [])]


def full_sheet(p, out=FULL_ROOT, review=REVIEW_ROOT / 'full'):
    """Contact sheet per character (every row, x3), one overview PNG for the characters, one for the props,
    and an animated GIF of the main loops. Same-size cells, nearest neighbour."""
    out, review = Path(out), Path(review)
    review.mkdir(parents=True, exist_ok=True)
    written = []
    chars = list(_char_manifests(p, out))
    for sid, s, m, d in chars:
        path = review / f'{s["kind"]}_{sid}.png'
        pixellab.sheet(m, m['assets'], d / 'frames', path, scale=3)
        written.append(path)
    pad, gap, S = 16, 8, 3
    # characters: heroes = idle frame 1 in the eight directions; mobs / boss = idle, attack contact, hit, down end
    lines = []
    for sid, s, m, d in chars:
        n = m['content_px'][0]
        if s['kind'] == 'heroes':
            cells = [(_row_frames(d, m, 'idle', x) or [None])[0] for x in m['directions']]
            labels = m['directions']
        else:
            acts = [a['action'] for a in m['assets']]
            cells, labels = [], []
            for a in acts:
                fr = _row_frames(d, m, a, 'W')
                pick = {'idle': 0, 'attack': 3, 'cast': 3, 'hit': 1}.get(a, len(fr) - 1)
                cells.append(fr[min(pick, len(fr) - 1)] if fr else None)
                labels.append(a)
        lines.append((sid, n, cells, labels))
    W = pad * 2 + 120 + max([len(c) * (n * S + gap) for _, n, c, _ in lines] + [400])
    H = 56 + sum(n * S + 40 for _, n, _, _ in lines) + 30
    cv = Canvas(W, H, [SHEET_BG, SHEET_INK, SHEET_DIM, SHEET_CELL])
    cv.text(pad, 12, f'KESTREL PIXEL ART KES-C-36  GRAIN 32 X3  BOSS 64 X3', 1, 3)
    y = 56
    anim = []
    for sid, n, cells, labels in lines:
        cv.text(pad, y + 4, sid.upper(), 1, 2)
        for c, (fr, lab_) in enumerate(zip(cells, labels)):
            x = pad + 120 + c * (n * S + gap)
            cv.rect(x, y, n * S, n * S, 3)
            if fr:
                cv.sprite(x, y, fr, S)
            cv.text(x, y + n * S + 4, lab_.upper(), 2, 2)
        y += n * S + 40
    cv.text(pad, H - 22, 'PALETTE ' + p['palette']['name'].upper() + '  NEAREST NEIGHBOUR  NO SMOOTHING', 2, 2)
    path = review / 'full_characters.png'
    pngio.write_rgba(path, W, H, cv.rgba())
    written.append(path)
    # props: backgrounds x1, UI x2, projectiles x3, effects first / middle / last frame x2
    groups = {}
    for g in PROP_GROUPS:
        mf = out / PROP_DIRS[g] / 'manifest.json'
        if mf.is_file():
            groups[g] = (json.loads(mf.read_text()), mf.parent)
    W2, blocks = 1400, []
    for g, (m, d) in groups.items():
        scale = {'backgrounds': 1, 'ui': 2, 'projectiles': 3, 'fx': 2}[g]
        tiles = []
        for it in m['items']:
            if 'frames' in it:
                fr = it['frames']
                for k in sorted({0, len(fr) // 2, len(fr) - 1}):
                    tiles.append((it['id'] if k == 0 else '', pngio.read_rgba(d / fr[k])))
            else:
                tiles.append((it['id'], pngio.read_rgba(d / it['file'])))
        blocks.append((g, scale, tiles))
    placed, y = [], 56
    for g, scale, tiles in blocks:
        placed.append(('title', g.upper(), pad, y))
        y += 22
        x, row_h = pad, 0
        for name, fr in tiles:
            w, h = fr[0] * scale, fr[1] * scale
            if x + w > W2 - pad:
                x, y, row_h = pad, y + row_h + 26, 0
            placed.append(('tile', (name, fr, scale), x, y))
            x += max(w, len(name) * 8) + gap
            row_h = max(row_h, h)
        y += row_h + 40
    cv2 = Canvas(W2, y + 10, [SHEET_BG, SHEET_INK, SHEET_DIM, SHEET_CELL])
    cv2.text(pad, 12, 'KESTREL PIXEL PROPS KES-C-36', 1, 3)
    for kind, v, x, yy in placed:
        if kind == 'title':
            cv2.text(x, yy, v, 1, 2)
        else:
            name, fr, scale = v
            cv2.rect(x, yy, fr[0] * scale, fr[1] * scale, 3)
            cv2.sprite(x, yy, fr, scale)
            cv2.text(x, yy + fr[1] * scale + 4, name.upper(), 2, 2)
    path = review / 'full_props.png'
    pngio.write_rgba(path, cv2.w, cv2.h, cv2.rgba())
    written.append(path)
    # GIF: heroes idle / run / attack facing S, mobs and boss idle / attack facing W
    cells = []
    for sid, s, m, d in chars:
        n = m['content_px'][0]
        dirn = 'S' if s['kind'] == 'heroes' else 'W'
        for a in (('idle', 'run', 'attack') if s['kind'] == 'heroes' else ('idle', 'attack')):
            fr = _row_frames(d, m, a, dirn)
            if fr:
                cells.append((sid, a, n, fr, assets.action_spec(a)['fps']))
    if cells:
        cols, cw = 6, 96 + gap
        rows_ = []
        x = y = 0
        row_h = 0
        for c in cells:
            size = c[2] * S
            if x + size > cols * cw:
                x, y, row_h = 0, y + row_h + 24, 0
            rows_.append((x, y, c))
            x += max(size, cw) + gap
            row_h = max(row_h, size)
        GW, GH = cols * cw + 2 * pad + 120, y + row_h + 24 + 2 * pad
        base = Canvas(GW, GH, [SHEET_BG, SHEET_INK, SHEET_DIM, SHEET_CELL])
        for x, y, (sid, a, n, fr, fps) in rows_:
            base.rect(pad + x, pad + y, n * S, n * S, 3)
            base.text(pad + x, pad + y + n * S + 4, f'{sid} {a}'.upper(), 2, 2)
        frames, ticks = [], 24
        for t in range(ticks):
            c = Canvas(GW, GH, [])
            c.colors = base.colors
            c.px[:] = base.px
            for x, y, (sid, a, n, fr, fps) in rows_:
                c.sprite(pad + x, pad + y, fr[int(t * fps / 12) % len(fr)], S)
            frames.append(bytes(c.px))
        if len(base.colors) > 256:
            raise ValueError(f'GIF needs {len(base.colors)} colours, a GIF holds 256')
        path = review / 'full_characters.gif'
        gif(path, GW, GH, base.colors, frames, [8 if t % 3 != 2 else 9 for t in range(ticks)])
        written.append(path)
    return {'mode': 'offline', 'provider_requests': 0, 'written': [assets.show(x) for x in written],
            'sha256': {assets.show(x): pixellab.sha(x.read_bytes()) for x in written if x.name.startswith('full_')}}


# ---------------------------------------------------------------- pixel font (OFL, not generated)
def font(p, source, out=None):
    """Cut the Fusion Pixel 12 px zh_hans TTF (checked by SHA-256) to the tools/font_subset.py character set.
    Needs fontTools. Writes the subset, OFL.txt (from the source folder) and font.json."""
    spec = p['full']['font']
    src = Path(source)
    if pixellab.sha(src.read_bytes()) != spec['member_sha256']:
        raise ValueError(f'source SHA-256 mismatch; take {spec["member"]} from {spec["zip_url"]}')
    import font_subset                                    # noqa: PLC0415
    from fontTools import subset                          # noqa: PLC0415
    from fontTools.ttLib import TTFont                    # noqa: PLC0415
    chars = font_subset.charset()
    ttf = TTFont(str(src))
    opts = subset.Options()
    opts.layout_features = ['*']
    opts.hinting = False
    opts.name_IDs = ['*']
    opts.name_languages = ['*']
    opts.notdef_outline = True
    sub = subset.Subsetter(opts)
    sub.populate(unicodes=[ord(c) for c in chars])
    sub.subset(ttf)
    dest = Path(out or ROOT / spec['out'])
    dest.parent.mkdir(parents=True, exist_ok=True)
    ttf.recalcTimestamp = False
    ttf.save(str(dest))
    shutil.copyfile(src.parent / 'OFL.txt', dest.parent / 'OFL.txt')
    cmap = TTFont(str(dest)).getBestCmap()
    info = {'schema': 1, 'card': p['card'], 'name': spec['name'], 'release': spec['release'], 'license': spec['license'],
            'zip_url': spec['zip_url'], 'zip_sha256': spec['zip_sha256'], 'member': spec['member'],
            'member_sha256': spec['member_sha256'], 'file': dest.name, 'sha256': pixellab.sha(dest.read_bytes()),
            'bytes': dest.stat().st_size, 'requested': len(chars), 'cmap': len(cmap),
            'missing_in_source': [c for c in chars if ord(c) not in cmap and not c.isspace()],
            'charset': 'ASCII + GB2312 + every non-ASCII character in game/data/*.json and game/src/**/*.gd '
                       '(tools/font_subset.py charset)', 'note': spec['note']}
    pixellab.write_json(dest.parent / 'font.json', info)
    return dict(info, mode='offline', provider_requests=0, missing_in_source=len(info['missing_in_source']))


# ---------------------------------------------------------------- cli
# ---------------------------------------------------------------- app icon (KES-C-55, cap Q-60)
ICON_ROOT = SOURCE_ROOT / 'icon'
ICON_LAYERS = ('legacy', 'foreground', 'background', 'monochrome')


def icon_profile(p):
    """Provider settings with the icon section's own card, cap and prices (a separate ledger)."""
    ic = p['icon']
    out = {k: p[k] for k in PROVIDER_KEYS}
    out.update(card=ic['card'], budget_usd=ic['budget_usd'], owner_cap_usd=ic['owner_cap_usd'],
               stop_margin_usd=ic['stop_margin_usd'], typical_usd=ic['typical_usd'],
               ceiling_generations=ic['ceiling_generations'], expected_retry_share=ic['expected_retry_share'],
               concurrency=ic['concurrency'], ledger_tags={'phase': 'icon'})
    return out


def icon_ledger(p, path):
    led = pixellab.Ledger(path, icon_profile(p))
    led.data['cap_decision'] = p['icon']['cap_decision']
    return led


def icon_ids(p, only=None):
    return [c for c in p['icon']['candidates'] if not only or c in only]


def icon_body(p, cid, attempt=0):
    ic = p['icon']
    c = ic['candidates'][cid]
    n = ic['gen_px']
    body = {'description': c['prompt'] + ' ' + ic['style'], 'image_size': {'width': n, 'height': n},
            'no_background': True, 'view': ic['view'], 'outline': p['outline'], 'detail': ic['detail'],
            'seed': c['seed'] + 1000 * attempt}
    if c.get('direction'):
        body['direction'] = c['direction']
    return body


def icon_plan(p, only=None, ledger=None):
    ic = p['icon']
    calls = [{'candidate': c, 'model': 'create-image-pixen', 'seed': icon_body(p, c)['seed'],
              'typical_usd': ic['typical_usd']['create-image-pixen'],
              'ceiling_usd': round(ic['ceiling_generations']['create-image-pixen'] * p['usd_per_generation'], 4),
              'prompt': icon_body(p, c)['description']} for c in icon_ids(p, only)]
    typical = sum(c['typical_usd'] for c in calls)
    expected = round(typical * (1 + ic['expected_retry_share']), 4)
    spent = ledger.spent() if ledger else 0
    limit = round(ic['budget_usd'] - ic['stop_margin_usd'], 4)
    return {'mode': 'dry_run', 'provider_requests': 0, 'phase': 'icon', 'card': ic['card'],
            'candidates': icon_ids(p, only), 'first_pass_calls': len(calls), 'typical_usd_first_pass': round(typical, 4),
            'expected_usd_with_retries': expected, 'ledger_spent_usd': spent, 'stop_at_usd': limit,
            'owner_cap_usd': ic['owner_cap_usd'], 'cap_decision': ic['cap_decision'],
            'fits_budget': spent + expected <= limit, 'calls': calls}


def icon_one(s, p, cid, out, redo=None):
    """One candidate: a pixen call unless its current take is already there. redo: a new take after looking;
    earlier (paid) takes stay under raw/ and in picks.history."""
    d = Path(out) / cid
    picks_path = d / 'picks.json'
    picks = json.loads(picks_path.read_text()) if picks_path.is_file() else {}
    if redo and picks:
        picks = {'attempt': picks.get('attempt', 0) + 1, 'redo_reason': redo,
                 'history': picks.pop('history', []) + [{x: v for x, v in picks.items() if x != 'redo_reason'}]}
        pixellab.write_json(picks_path, picks)
    attempt = picks.get('attempt', 0)
    tag = f'a{attempt}'
    if picks.get('raw') == tag:
        return cid
    pngs, _, entry = s.api.call('create-image-pixen', icon_body(p, cid, attempt),
                                {'hero': 'icon.' + cid, 'unit': 'icon.' + cid, 'step': 'image', 'take': attempt})
    pixellab.save_raw(d, tag, pngs[:1])
    picks.update(raw=tag, ledger_ids=[entry['id']])
    pixellab.write_json(picks_path, picks)
    return cid


def icon_live(p, key, out=ICON_ROOT, ledger_path=None, only=None, redo=None, transport=pixellab.urllib_transport,
              sleep=time.sleep, clock=time.monotonic, key_source=None):
    """The candidates in parallel. Stops before spending when the API drifted, the account cannot cover the
    estimate or the ledger would pass the cap."""
    out = Path(out)
    ledger_path = Path(ledger_path or out / 'ledger.json')
    redo = redo or {}
    ids = [c for c in icon_ids(p, only) if not redo or c in redo]
    t0 = clock()
    sess = pixellab.Session(icon_profile(p), out, key, transport, sleep, clock, ledger_path, key_source)
    sess.ledger = icon_ledger(p, ledger_path)
    sess.api.ledger = sess.ledger
    summary = {'mode': 'live', 'phase': 'icon', 'card': p['icon']['card'], 'started_at': pixellab.now(),
               'key_source': key_source, 'candidates': ids, 'redo': redo or None}
    try:
        status, spec = transport('GET', p['api_doc'], {'Accept': 'application/json'}, None, p['http']['timeout_s'])
        check = apicheck(p, spec, {'/create-image-pixen': icon_body(p, ids[0])}) if status == 200 else \
            {'ok': None, 'problems': [f'spec HTTP {status}']}
    except (OSError, ValueError) as e:
        check = {'ok': None, 'problems': [sess.api.redact(e)]}
    summary['apicheck'] = check
    sess.api.spec_sha256 = check.get('spec_sha256') or sess.api.spec_sha256
    if check['ok'] is False:
        summary['status'] = 'api_drift'
        return icon_finish(sess, summary, t0, clock, out)
    est = icon_plan(p, set(ids), sess.ledger)
    summary['estimate_usd'] = est['expected_usd_with_retries']
    summary['balance_before'] = bal = sess.api.balance()
    have = available_usd(p, bal)
    if have is None or have < est['expected_usd_with_retries'] + p['icon']['stop_margin_usd']:
        summary.update(status='low_credit', error=f'account credit + subscription ${have} does not cover the estimate '
                       f'${est["expected_usd_with_retries"]} + margin ${p["icon"]["stop_margin_usd"]}; nothing generated, '
                       'report to PM (no top-up by the tool)')
        return icon_finish(sess, summary, t0, clock, out)
    if not est['fits_budget']:
        summary.update(status='budget_stop', error=f'ledger ${est["ledger_spent_usd"]} + estimate '
                       f'${est["expected_usd_with_retries"]} would pass ${est["stop_at_usd"]}; nothing generated')
        return icon_finish(sess, summary, t0, clock, out)
    done, errors, stop = pixellab.parallel(sess, [(c, (lambda c=c: icon_one(sess, p, c, out, redo.get(c)))) for c in ids])
    summary.update(done=sorted(done), errors=errors or None, error=stop,
                   status='budget_stop' if stop else ('incomplete' if errors else 'done'))
    summary['balance_after'] = sess.api.balance()
    return icon_finish(sess, summary, t0, clock, out)


def icon_finish(sess, summary, t0, clock, out):
    summary.update(finished_at=pixellab.now(), elapsed_s=round(clock() - t0, 2), provider_requests=sess.api.requests,
                   spent_usd_total=sess.ledger.spent())
    path = Path(out) / 'run.json'
    runs = json.loads(path.read_text()).get('runs', []) if path.is_file() else []
    pixellab.write_json(path, {'runs': runs + [summary]})
    return summary


# ---------------------------------------------------------------- app icon: layers on whole cells (offline)
def blank(n):
    return (n, n, bytearray(n * n * 4))


def paste(dst, src, dx, dy):
    """Opaque pixels of src onto dst at (dx, dy); returns how many fell outside."""
    w, h, px = dst
    sw, sh, spx = src
    lost = 0
    for y in range(sh):
        for x in range(sw):
            o = (y * sw + x) * 4
            if spx[o + 3]:
                tx, ty = x + dx, y + dy
                if 0 <= tx < w and 0 <= ty < h:
                    px[(ty * w + tx) * 4:(ty * w + tx) * 4 + 4] = spx[o:o + 4]
                else:
                    lost += 1
    return lost


def enlarge(frame, k):
    """Nearest neighbour, k x k pixels per cell (the only way the icon is ever enlarged)."""
    w, h, px = frame
    out = bytearray(w * k * h * k * 4)
    for y in range(h):
        row = b''.join(bytes(px[(y * w + x) * 4:(y * w + x) * 4 + 4]) * k for x in range(w))
        for r in range(k):
            o = ((y * k + r) * w * k) * 4
            out[o:o + len(row)] = row
    return (w * k, h * k, out)


def area_resize(frame, nw, nh):
    """Box-filter resize (each output pixel averages the source area it covers, alpha weighted): what a launcher
    does when it draws the icon at 48 px. Only for the review previews."""
    w, h, px = frame
    out = bytearray(nw * nh * 4)
    sx, sy = w / nw, h / nh

    def spans(i, s, lim):
        a, b = i * s, (i + 1) * s
        j = int(a)
        while j < b and j < lim:
            yield j, min(b, j + 1) - max(a, j)
            j += 1
    for oy in range(nh):
        ys = list(spans(oy, sy, h))
        for ox in range(nw):
            acc = [0.0] * 4
            for x, wx in spans(ox, sx, w):
                for y, wy in ys:
                    o = (y * w + x) * 4
                    a = px[o + 3] / 255 * wx * wy
                    acc[0] += px[o] * a
                    acc[1] += px[o + 1] * a
                    acc[2] += px[o + 2] * a
                    acc[3] += a
            o = (oy * nw + ox) * 4
            area = sx * sy
            if acc[3]:
                out[o:o + 3] = bytes(min(255, round(c / acc[3])) for c in acc[:3])
            out[o + 3] = min(255, round(acc[3] / area * 255))
    return (nw, nh, out)


def in_circle(x, y, c, r):
    """Whole cell (x, y) inside the circle of radius r around (c, c): its farthest corner counts."""
    dx = max(abs(x - c), abs(x + 1 - c))
    dy = max(abs(y - c), abs(y + 1 - c))
    return dx * dx + dy * dy <= r * r


def in_rounded_square(x, y, c, half, corner):
    """Whole cell inside the square of half size `half` around (c, c) with corners rounded at `corner`."""
    inner = half - corner
    for cx, cy in ((x, y), (x + 1, y), (x, y + 1), (x + 1, y + 1)):
        dx, dy = max(abs(cx - c) - inner, 0), max(abs(cy - c) - inner, 0)
        if abs(cx - c) > half or abs(cy - c) > half or dx * dx + dy * dy > corner * corner:
            return False
    return True


def icon_background(p, n, half):
    """Base colour plus concentric discs (radius = share of the visible half size `half`) around the centre."""
    bg = p['icon']['layout']['background']
    out = blank(n)
    px = out[2]
    rings = [(r * half, hex_rgb(col)) for r, col in bg['rings']]
    base = hex_rgb(bg['base'])
    c = n / 2
    for y in range(n):
        for x in range(n):
            rgb = base
            d2 = (x + 0.5 - c) ** 2 + (y + 0.5 - c) ** 2
            for r, col in rings:
                if d2 <= r * r:
                    rgb = col
            px[(y * n + x) * 4:(y * n + x) * 4 + 4] = bytes(rgb) + b'\xff'
    return out


def icon_layers(p, subject):
    """subject (cells x cells, palette-cut) -> {layer: frame} on whole cells, plus the mask report."""
    lay = p['icon']['layout']
    s, L, A = lay['subject_cells'], lay['legacy_cells'], lay['adaptive_cells']
    # legacy / desktop: a rounded plate (outline + background) filling the square, subject centred on it
    plate = icon_background(p, L, L / 2)
    ol = hex_rgb(lay['outline'])
    k = lay['plate_corner_cells']
    lost_plate = 0
    for y in range(L):
        for x in range(L):
            o = (y * L + x) * 4
            if not in_rounded_square(x, y, L / 2, L / 2, k):
                plate[2][o:o + 4] = b'\0\0\0\0'
            elif not in_rounded_square(x, y, L / 2, L / 2 - 1, k - 1):
                plate[2][o:o + 4] = bytes(ol) + b'\xff'
    off = (L - s) // 2
    lost_plate += paste(plate, subject, off, off)
    sw, sh, spx = subject
    for y in range(sh):
        for x in range(sw):
            if spx[(y * sw + x) * 4 + 3] and not in_rounded_square(x + off, y + off, L / 2, L / 2 - 1, k - 1):
                lost_plate += 1
    fg = blank(A)
    off_a = (A - s) // 2
    lost_fg = paste(fg, subject, off_a, off_a)
    mono = blank(A)
    white = bytes(hex_rgb(lay['monochrome'])) + b'\xff'
    for o in range(0, A * A * 4, 4):
        if fg[2][o + 3]:
            mono[2][o:o + 4] = white
    m = lay['masks']
    c = A / 2
    cells = [(x, y) for y in range(A) for x in range(A) if fg[2][(y * A + x) * 4 + 3]]
    report = {'subject_pixels': len(cells), 'lost_on_canvas': lost_fg, 'lost_on_plate': lost_plate,
              'outside_safe_zone': sum(not in_circle(x, y, c, lay['safe_radius_cells']) for x, y in cells),
              'outside_circle_mask': sum(not in_circle(x, y, c, m['circle']['radius_cells']) for x, y in cells),
              'outside_rounded_square_mask': sum(not in_rounded_square(x, y, c, m['rounded_square']['half_cells'],
                                                                       m['rounded_square']['corner_cells'])
                                                 for x, y in cells)}
    report['ok'] = not any(report[x] for x in ('lost_on_canvas', 'lost_on_plate', 'outside_safe_zone',
                                               'outside_circle_mask', 'outside_rounded_square_mask'))
    return {'legacy': plate, 'foreground': fg, 'background': icon_background(p, A, m['circle']['radius_cells']),
            'monochrome': mono}, report


def launcher_preview(p, layers, mask, size=48):
    """What a launcher draws at `size` px: the visible 72 dp of background + foreground, box-filtered down,
    outside the mask transparent. mask: circle | rounded_square | legacy (the plate as is)."""
    if mask == 'legacy':
        return area_resize(layers['legacy'], size, size)
    lay = p['icon']['layout']
    A = lay['adaptive_cells']
    full = (A, A, bytearray(layers['background'][2]))
    paste(full, layers['foreground'], 0, 0)
    vis = lay['masks']['circle']['radius_cells']          # the visible 72 dp = 36 cells around the centre
    k = 8
    big = enlarge(full, k)
    x0 = int((A / 2 - vis) * k)
    w = int(2 * vis * k)
    crop_px = bytearray(w * w * 4)
    for y in range(w):
        o = ((y + x0) * big[0] + x0) * 4
        crop_px[y * w * 4:(y + 1) * w * 4] = big[2][o:o + w * 4]
    c = w / 2
    for y in range(w):
        for x in range(w):
            u, v = (x + 0.5 - c) / k, (y + 0.5 - c) / k
            if mask == 'circle':
                inside = u * u + v * v <= vis * vis
            else:
                rs = lay['masks']['rounded_square']
                inner = rs['half_cells'] - rs['corner_cells']
                du, dv = max(abs(u) - inner, 0), max(abs(v) - inner, 0)
                inside = du * du + dv * dv <= rs['corner_cells'] ** 2
            if not inside:
                crop_px[(y * w + x) * 4 + 3] = 0
    return area_resize((w, w, crop_px), size, size)


def masked_layers(p, layers, mask, k=4):
    """The visible 72 dp of background + foreground enlarged k x by nearest neighbour, outside the mask
    transparent (hard edge): the mask preview without any smoothing."""
    lay = p['icon']['layout']
    A = lay['adaptive_cells']
    full = (A, A, bytearray(layers['background'][2]))
    paste(full, layers['foreground'], 0, 0)
    vis = lay['masks']['circle']['radius_cells']
    rs = lay['masks']['rounded_square']
    big = enlarge(full, k)
    x0, w = int((A / 2 - vis) * k), int(2 * vis * k)
    px = bytearray(w * w * 4)
    for y in range(w):
        o = ((y + x0) * big[0] + x0) * 4
        px[y * w * 4:(y + 1) * w * 4] = big[2][o:o + w * 4]
        for x in range(w):
            u, v = (x + 0.5) / k - vis, (y + 0.5) / k - vis
            if mask == 'circle':
                inside = u * u + v * v <= vis * vis
            else:
                inner = rs['half_cells'] - rs['corner_cells']
                du, dv = max(abs(u) - inner, 0), max(abs(v) - inner, 0)
                inside = du * du + dv * dv <= rs['corner_cells'] ** 2
            if not inside:
                px[(y * w + x) * 4 + 3] = 0
    return (w, w, px)


def edge_contrast(p, layers):
    """Mean CIE Lab distance between subject cells and the background cells next to them (foreground layer):
    how well the silhouette stands off the plate."""
    A = p['icon']['layout']['adaptive_cells']
    fg, bg = layers['foreground'][2], layers['background'][2]
    ds = []
    for y in range(A):
        for x in range(A):
            o = (y * A + x) * 4
            if not fg[o + 3]:
                continue
            for nx, ny in ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)):
                if 0 <= nx < A and 0 <= ny < A and not fg[(ny * A + nx) * 4 + 3]:
                    a, b = lab(tuple(fg[o:o + 3])), lab(tuple(bg[(ny * A + nx) * 4:(ny * A + nx) * 4 + 3]))
                    ds.append(sum((i - j) ** 2 for i, j in zip(a, b)) ** 0.5)
    return round(sum(ds) / len(ds), 2) if ds else 0


def icon_process(p, out=ICON_ROOT, ledger_path=None):
    """raw take -> palette / alpha cut subject -> layers (legacy plate, adaptive foreground, background,
    monochrome) as native cell PNGs per candidate + manifest.json with the mask checks."""
    out = Path(out)
    ledger_path = Path(ledger_path or out / 'ledger.json')
    entries = json.loads(ledger_path.read_text())['entries'] if ledger_path.is_file() else []
    by_id = {e['id']: e for e in entries}
    pal = Palette(p['palette']['colors'])
    n = p['icon']['layout']['subject_cells']
    items = {}
    for cid in icon_ids(p):
        d = out / cid
        if not (d / 'picks.json').is_file():
            continue
        picks = json.loads((d / 'picks.json').read_text())
        if 'raw' not in picks:
            continue
        raw = pngio.decode_any((d / 'raw' / picks['raw'] / 'frame_01.png').read_bytes())
        c, used = clean(raw, pal, p['alpha_cut'])
        subject, clipped = crop(c, (c[0] - n) // 2, (c[1] - n) // 2, n)
        layers, rep = icon_layers(p, subject)
        pngio.write_rgba(d / 'subject.png', *subject)
        for name, fr in layers.items():
            pngio.write_rgba(d / f'{name}.png', *fr)
        es = [by_id.get(i, {}) for i in picks['ledger_ids']]
        rejected = [i for h in picks.get('history', []) for i in h.get('ledger_ids', [])]
        rep.update(clipped_from_raw=clipped)
        rep['ok'] = rep['ok'] and not clipped
        items[cid] = {'take': picks.get('attempt', 0), 'redo_reason': picks.get('redo_reason'),
                      'raw': f'{cid}/raw/{picks["raw"]}/frame_01.png', 'raw_size': [raw[0], raw[1]],
                      'ledger_ids': picks['ledger_ids'], 'rejected_ledger_ids': rejected,
                      'cost_usd': round(sum(e.get('cost_usd') or 0 for e in es + [by_id.get(i, {}) for i in rejected]), 6),
                      'prompt': (es[0].get('request') or {}).get('description') if es else None,
                      'seed': (es[0].get('request') or {}).get('seed') if es else None,
                      'output_sha256': [h for e in es for h in e.get('output_sha256', [])],
                      'colors_used': len(used), 'edge_contrast_lab': edge_contrast(p, layers),
                      'files': {x: f'{cid}/{x}.png' for x in ('subject',) + ICON_LAYERS}, 'checks': rep}
    ic = p['icon']
    manifest = {'schema': 1, 'kind': 'kestrel.app_icon', 'card': ic['card'], 'cap_decision': ic['cap_decision'],
                'palette': {'name': p['palette']['name'], 'colors': p['palette']['colors']}, 'alpha_cut': p['alpha_cut'],
                'layout': ic['layout'], 'pick': ic.get('pick'), 'pick_reason': ic.get('pick_reason'),
                'rights_record': p['rights_record'], 'note': ic['note'], 'candidates': items}
    pixellab.write_json(out / 'manifest.json', manifest)
    pick = ic.get('pick')        # a candidate that fails the mask checks can be looked at, not picked
    return {'mode': 'offline', 'provider_requests': 0, 'pick': pick,
            'ok': bool(items) and (not pick or (pick in items and items[pick]['checks']['ok'])),
            'candidates': {k: dict(v['checks'], edge_contrast_lab=v['edge_contrast_lab']) for k, v in items.items()}}


def icon_frames(out, cid):
    d = Path(out) / cid
    return {x: pngio.decode_any((d / f'{x}.png').read_bytes()) for x in ('subject',) + ICON_LAYERS}


class Sheet:
    """RGBA review canvas (any number of colours) with the 3x5 label font."""

    def __init__(self, w, h, rgb=(52, 48, 58)):
        self.w, self.h = w, h
        self.px = bytearray(bytes(rgb) + b'\xff') * (w * h)

    def put(self, x, y, frame, k=1):
        fw, fh, px = enlarge(frame, k) if k > 1 else frame
        for yy in range(fh):
            for xx in range(fw):
                o = (yy * fw + xx) * 4
                a = px[o + 3]
                if a and 0 <= x + xx < self.w and 0 <= y + yy < self.h:
                    t = ((y + yy) * self.w + x + xx) * 4
                    for i in range(3):
                        self.px[t + i] = (px[o + i] * a + self.px[t + i] * (255 - a)) // 255

    def text(self, x, y, s, rgb=(242, 236, 228), scale=2):
        for ch in s:
            g = GLYPHS.get(ch) or GLYPHS.get(ch.upper(), GLYPHS[' '])
            for r in range(5):
                for c in range(3):
                    if g[r * 3 + c] == '1':
                        for yy in range(scale):
                            o = ((y + r * scale + yy) * self.w + x + c * scale) * 4
                            self.px[o:o + 4 * scale] = (bytes(rgb) + b'\xff') * scale
            x += 4 * scale

    def outline(self, x0, y0, size, inside, rgb):
        """Pixels on the edge of the region inside(x, y) (local pixel coordinates) in the size x size box."""
        for y in range(size):
            for x in range(size):
                if inside(x, y) and not all(inside(a, b) for a, b in ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1))):
                    o = ((y0 + y) * self.w + x0 + x) * 4
                    self.px[o:o + 4] = bytes(rgb) + b'\xff'

    def save(self, path):
        pngio.write_rgba(path, self.w, self.h, self.px)


def icon_sheet(p, out=ICON_ROOT, review=REVIEW_ROOT / 'icon'):
    """Review images in art/work/pixelart/icon (card attachments, not committed):
    candidates.png  per candidate: subject x4 | legacy plate at 48 px and x4 | launcher at 48 px under the circle
                    and rounded-square masks (box filtered like a launcher), each also x4
    masks.png       per candidate: adaptive background + foreground x4 with the safe zone (66 dp, green) and the
                    two masks (72 dp, white); then the circle and rounded-square results x4 (hard mask edge,
                    nearest neighbour). A PREVIEW, not a device screenshot."""
    review = Path(review)
    review.mkdir(parents=True, exist_ok=True)
    lay = p['icon']['layout']
    A = lay['adaptive_cells']
    ids = [c for c in icon_ids(p) if (Path(out) / c / 'legacy.png').is_file()]
    if not ids:
        return {'mode': 'offline', 'provider_requests': 0, 'ok': False, 'problems': ['no processed candidates']}
    pad, row = 16, 230
    sh = Sheet(pad + 6 * (192 + pad), 40 + row * len(ids))
    sh.text(pad, 12, 'APP ICON CANDIDATES - 48 PX = LAUNCHER SIZE (BOX FILTER), X4 = NEAREST')
    for i, cid in enumerate(ids):
        fr = icon_frames(out, cid)
        y = 40 + i * row
        sh.text(pad, y, f'{i + 1} {cid.upper()}' + ('  (PICK)' if cid == p['icon'].get('pick') else ''))
        y += 20
        sh.put(pad, y, fr['subject'], 4)
        x = pad + 128 + pad
        for mask in ('legacy', 'circle', 'rounded_square'):
            small = launcher_preview(p, fr, mask)
            sh.put(x, y, small)
            sh.put(x + 48 + 8, y, small, 4)
            x += 48 + 8 + 192 + pad
    sh.save(review / 'candidates.png')
    k = 4
    big = A * k
    mk = Sheet(pad + 3 * (big + pad), 60 + (big + 40) * len(ids))
    mk.text(pad, 12, 'ADAPTIVE ICON MASK PREVIEW - NOT A DEVICE SCREENSHOT')
    mk.text(pad, 30, 'GREEN = 66 DP SAFE ZONE  WHITE = 72 DP CIRCLE AND ROUNDED SQUARE MASKS')
    for i, cid in enumerate(ids):
        fr = icon_frames(out, cid)
        y = 60 + i * (big + 40)
        mk.text(pad, y, f'{i + 1} {cid.upper()}')
        y += 20
        full = (A, A, bytearray(fr['background'][2]))
        paste(full, fr['foreground'], 0, 0)
        mk.put(pad, y, full, k)
        c, rs = A / 2, lay['masks']['rounded_square']

        def cell(x, y):
            return (x + 0.5) / k - c, (y + 0.5) / k - c

        def circle(r):
            return lambda x, y: sum(t * t for t in cell(x, y)) <= r * r

        def rounded(x, y):
            u, v = cell(x, y)
            inner = rs['half_cells'] - rs['corner_cells']
            du, dv = max(abs(u) - inner, 0), max(abs(v) - inner, 0)
            return abs(u) <= rs['half_cells'] and abs(v) <= rs['half_cells'] and du * du + dv * dv <= rs['corner_cells'] ** 2
        mk.outline(pad, y, big, circle(lay['safe_radius_cells']), (90, 224, 120))
        mk.outline(pad, y, big, circle(lay['masks']['circle']['radius_cells']), (255, 255, 255))
        mk.outline(pad, y, big, rounded, (255, 255, 255))
        for j, mask in enumerate(('circle', 'rounded_square')):
            m = masked_layers(p, fr, mask, k)
            mk.put(pad + (j + 1) * (big + pad), y + (big - m[1]) // 2, m)
    mk.save(review / 'masks.png')
    return {'mode': 'offline', 'provider_requests': 0, 'ok': True, 'candidates': ids,
            'files': [str(review / 'candidates.png'), str(review / 'masks.png')]}


def icon_install(p, out=ICON_ROOT, check=False, root=ROOT):
    """The picked candidate's layers, enlarged by nearest neighbour, into game/ (art/pixelart.json icon.install);
    check: compare pixels with what is there instead of writing."""
    ic = p['icon']
    pick = ic.get('pick')
    if not pick:
        return {'mode': 'offline', 'provider_requests': 0, 'ok': False, 'problems': ['icon.pick not set']}
    fr = icon_frames(out, pick)
    problems, files = [], {}
    for rel, spec in ic['install'].items():
        want = enlarge(fr[spec['layer']], spec['scale'])
        path = Path(root) / rel
        files[rel] = {'layer': spec['layer'], 'size': [want[0], want[1]]}
        if check:
            have = pngio.decode_any(path.read_bytes()) if path.is_file() else None
            if have is None or (have[0], have[1]) != want[:2] or bytes(have[2]) != bytes(want[2]):
                problems.append(f'{rel} differs from {pick}/{spec["layer"]}.png x{spec["scale"]}')
            imp = path.with_name(path.name + '.import')
            if not imp.is_file() or f'importer="{spec["importer"]}"' not in imp.read_text():
                problems.append(f'{rel}.import must use importer="{spec["importer"]}"')
            continue
        path.parent.mkdir(parents=True, exist_ok=True)
        pngio.write_rgba(path, *want)
        if spec['importer'] == 'keep':       # a texture .import is Godot's own (godot --headless --import)
            path.with_name(path.name + '.import').write_text('[remap]\n\nimporter="keep"\n', encoding='utf-8')
    return {'mode': 'offline', 'provider_requests': 0, 'ok': not problems, 'problems': problems, 'pick': pick,
            'files': files}


def parse_full_redo(p, items):
    """'bruno=why' (new take of the whole character), 'bruno:attack.N=why' (rows), 'ui.panel=why' (prop)."""
    out = {}
    for x in items or ():
        unit, reason = x.split('=', 1)
        if ':' in unit:
            sid, row = unit.split(':', 1)
            if sid not in p['full']['subjects']:
                raise ValueError(f'unknown character {sid!r}')
            out.setdefault(sid, {})[row] = reason
        elif unit in full_ids(p):
            out[unit] = reason
        else:
            raise ValueError(f'unknown unit {unit!r}')
    return out


def main(argv=None, transport=pixellab.urllib_transport, environ=os.environ, home=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--profile', default=str(PROFILE_PATH))
    ap.add_argument('--out', default=str(SAMPLE_ROOT), help='sample tree (default art/source/pixelart/sample, committed)')
    ap.add_argument('--full-out', default=str(FULL_ROOT), help='full set tree (default art/source/pixelart/full, committed)')
    ap.add_argument('--ledger', help='call ledger (default <out>/../ledger.json, shared by sample and full)')
    ap.add_argument('--review', default=str(REVIEW_ROOT))
    ap.add_argument('--icon-out', default=str(ICON_ROOT), help='app icon tree (default art/source/pixelart/icon, committed; '
                    'its own ledger.json unless --ledger)')
    sub = ap.add_subparsers(dest='command', required=True)
    sub.add_parser('plan')
    s = sub.add_parser('sample')
    s.add_argument('--live', action='store_true', help='call PixelLab (needs the key file); default dry-run')
    s.add_argument('--only', help='comma list of <subject>.<size>, e.g. bruno.32,goblin.24')
    s.add_argument('--redo', action='append', metavar='SAMPLE=REASON',
                   help='new take of a sample rejected by looking, e.g. guard.32="faces right"; repeatable')
    for name in ('process', 'sheet', 'hash', 'verify', 'full-process', 'full-sheet', 'full-hash', 'full-verify'):
        sub.add_parser(name)
    for name in ('full-plan', 'full-run'):
        s = sub.add_parser(name)
        s.add_argument('--only', help='comma list of subjects, kinds or groups, e.g. bruno,mobs,ui.panel,fx')
        if name == 'full-run':
            s.add_argument('--live', action='store_true', help='call PixelLab (needs the key file); default dry-run')
            s.add_argument('--redo', action='append', metavar='UNIT=REASON',
                           help='after looking: bruno=why (new take), bruno:attack.N=why (row), fx.burn=why; repeatable')
    s = sub.add_parser('font')
    s.add_argument('--source', required=True, help=' the zh_hans TTF from the Fusion Pixel 12px proportional zip')
    for name in ('icon-plan', 'icon-run'):
        s = sub.add_parser(name)
        s.add_argument('--only', help='comma list of candidates, e.g. perch,shield')
        if name == 'icon-run':
            s.add_argument('--live', action='store_true', help='call PixelLab (needs the key file); default dry-run')
            s.add_argument('--redo', action='append', metavar='CANDIDATE=REASON',
                           help='new take of a candidate rejected by looking; repeatable')
    for name in ('icon-process', 'icon-sheet', 'icon-hash', 'icon-verify'):
        sub.add_parser(name)
    s = sub.add_parser('icon-install')
    s.add_argument('--check', action='store_true', help='compare game/ with the picked candidate, write nothing')
    a = ap.parse_args(argv)
    p = load_profile(a.profile)
    if a.command.startswith('icon-'):
        return icon_main(ap, a, p, transport, environ, home)
    only = set(a.only.split(',')) if getattr(a, 'only', None) else None
    full_cmd = a.command.startswith('full-')
    if full_cmd:
        try:
            redo = parse_full_redo(p, getattr(a, 'redo', None))
        except ValueError as e:
            ap.error(str(e))
        if only and not full_ids(p, only):
            ap.error(f'--only {sorted(only)} matches nothing; have {full_ids(p)}')
    else:
        redo = dict(x.split('=', 1) for x in a.redo) if getattr(a, 'redo', None) else None
        for sel in (only, set(redo or ())):
            if sel and not sel <= set(keys(p)):
                ap.error(f'unknown samples {sorted(sel - set(keys(p)))}; have {keys(p)}')
    ledger_path = Path(a.ledger) if a.ledger else Path(a.out).parent / 'ledger.json'
    if a.command == 'plan' or (a.command == 'sample' and not a.live):
        ledger = PhaseLedger(ledger_path, p, 'sample') if ledger_path.is_file() else None
        result = plan(p, set(redo) if redo else only, ledger)
    elif a.command == 'full-plan' or (a.command == 'full-run' and not a.live):
        ledger = pixellab.Ledger(ledger_path, char_profile(p, next(iter(p['full']['subjects'])))) \
            if ledger_path.is_file() else None
        result = full_plan(p, set(redo) if redo else only, ledger)
    elif a.command in ('sample', 'full-run'):
        key, source = pixellab.resolve_key(p, environ, home)
        if not key:
            ap.error(f'缺密钥 / missing API key: {source}; nothing was sent. Omit --live for the dry-run plan.')
        if a.command == 'sample':
            result = sample_live(p, key, a.out, ledger_path, only, transport, key_source=source, redo=redo)
        else:
            result = full_live(p, key, a.full_out, ledger_path, only, redo, transport, key_source=source)
    elif a.command == 'process':
        result = process(p, a.out, ledger_path)
    elif a.command == 'sheet':
        result = sheet(p, a.out, a.review)
    elif a.command == 'hash':
        result = write_hashes(a.out)
    elif a.command == 'verify':
        result = verify(a.out, ledger_path)
    elif a.command == 'full-process':
        result = full_process(p, a.full_out, ledger_path)
    elif a.command == 'full-sheet':
        result = full_sheet(p, a.full_out, Path(a.review) / 'full')
    elif a.command == 'full-hash':
        result = write_hashes(a.full_out)
    elif a.command == 'full-verify':
        result = verify(a.full_out, ledger_path)
    else:
        try:
            result = font(p, a.source)
        except ValueError as e:
            ap.error(str(e))
    print(json.dumps(result, indent=2, ensure_ascii=False, default=str))
    if a.command in ('sample', 'full-run') and getattr(a, 'live', False):
        return {'done': 0, 'budget_stop': 3, 'low_credit': 3}.get(result.get('status'), 1)
    if a.command == 'full-process':
        return 0 if all(v['ok'] for g in ('characters', 'props') for v in result[g].values()) else 1
    return 0 if result.get('ok', True) else 1


def icon_main(ap, a, p, transport, environ, home):
    only = set(a.only.split(',')) if getattr(a, 'only', None) else None
    redo = dict(x.split('=', 1) for x in a.redo) if getattr(a, 'redo', None) else None
    for sel in (only, set(redo or ())):
        if sel and not sel <= set(icon_ids(p)):
            ap.error(f'unknown candidates {sorted(sel - set(icon_ids(p)))}; have {icon_ids(p)}')
    out = Path(a.icon_out)
    ledger_path = Path(a.ledger) if a.ledger else out / 'ledger.json'
    if a.command == 'icon-plan' or (a.command == 'icon-run' and not a.live):
        result = icon_plan(p, set(redo) if redo else only, icon_ledger(p, ledger_path) if ledger_path.is_file() else None)
    elif a.command == 'icon-run':
        key, source = pixellab.resolve_key(p, environ, home)
        if not key:
            ap.error(f'缺密钥 / missing API key: {source}; nothing was sent. Omit --live for the dry-run plan.')
        result = icon_live(p, key, out, ledger_path, only, redo, transport, key_source=source)
    elif a.command == 'icon-process':
        result = icon_process(p, out, ledger_path)
    elif a.command == 'icon-sheet':
        result = icon_sheet(p, out, Path(a.review) / 'icon')
    elif a.command == 'icon-install':
        result = icon_install(p, out, a.check)
    elif a.command == 'icon-hash':
        result = write_hashes(out)
    else:
        result = verify(out, ledger_path)
    print(json.dumps(result, indent=2, ensure_ascii=False, default=str))
    if a.command == 'icon-run' and a.live:
        return {'done': 0, 'budget_stop': 3, 'low_credit': 3}.get(result.get('status'), 1)
    return 0 if result.get('ok', True) else 1


if __name__ == '__main__':
    sys.exit(main())

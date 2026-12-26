"""KES-C-111 experiment (not merged): dungeon ground textures and obstacle sprites from PixelLab (profile
art/dungeon_art.json; provider settings art/pixellab.json; spend: project memory budget/ai-generation).

Dry-run by default: no network, no credentials, provider_requests 0.
  plan                      the calls and their estimated USD (offline)
  run [--live] --card KES-C-<n> [--theme dungeon] [--only floor,pillar] [--redo pillar=WHY]
                            textures through POST /create-texture (seamless, kestrel32 target palette), props
                            through POST /create-image-pixen (transparent); raw originals kept under raw_dir;
                            resumable (an item with a raw file is skipped unless --redo)
  process [--theme dungeon] offline: raw -> alpha cut + kestrel32 snap -> out_dir/<theme>/<item>.png + manifest.json
The token is read the same way as tools/pixellab.py (key file only, never printed or stored). Every attempt is a
ledger entry with the card it is booked to; the account balance (GET /balance) must cover each call's ceiling.
"""
import argparse
import hashlib
import json
import os
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import pixellab  # noqa: E402
import pngio  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
PROFILE = ROOT / 'art/dungeon_art.json'
PIXELART = ROOT / 'art/pixelart.json'
CEILING = {'create-texture': 15, 'create-image-pixen': 2}
TYPICAL = {'create-texture': 10, 'create-image-pixen': 1}


def load(path=PROFILE):
    return json.loads(Path(path).read_text(encoding='utf-8'))


def items(d, theme, only=None):
    t = d['themes'][theme]
    out = [('texture', k, v) for k, v in t['textures'].items()] + [('prop', k, v) for k, v in t['props'].items()]
    return [x for x in out if not only or x[1] in only]


def body(d, kind, spec, palette, attempt=0):
    if kind == 'texture':
        return {'description': spec['prompt'], 'size': spec['size'],
                'target_palette': {'colors': palette, 'name': 'kestrel32'}}
    w, h = spec['size']
    return {'description': f"{spec['prompt']} {_style(d, spec)} {d['image_style']}",
            'image_size': {'width': w, 'height': h}, 'no_background': True, 'outline': 'single color black outline',
            'detail': spec.get('detail', 'low detail'), 'view': spec.get('view', 'high top-down'),
            'seed': spec['seed'] + 1000 * attempt}


def _style(d, spec):
    st = spec.get('style', '@prop')
    return d[st[1:] + '_style'] if st.startswith('@') else st


def model_of(kind):
    return 'create-texture' if kind == 'texture' else 'create-image-pixen'


def plan(d, provider, theme, only=None):
    rows = []
    for kind, k, spec in items(d, theme, only):
        m = model_of(kind)
        rows.append({'item': k, 'model': m, 'typical_usd': round(TYPICAL[m] * provider['usd_per_generation'], 4),
                     'ceiling_usd': round(CEILING[m] * provider['usd_per_generation'], 4)})
    return {'theme': theme, 'calls': rows, 'typical_usd': round(sum(r['typical_usd'] for r in rows), 4),
            'ceiling_usd': round(sum(r['ceiling_usd'] for r in rows), 4)}


def spec_check(spec_bytes, bodies):
    spec = json.loads(spec_bytes)
    problems = []
    for model, b in bodies:
        op = (spec['paths'].get('/' + model) or {}).get('post')
        if not op:
            problems.append(f'no POST /{model}')
            continue
        sch = list(op['requestBody']['content'].values())[0]['schema']
        name = sch['$ref'].split('/')[-1] if '$ref' in sch else None
        props = spec['components']['schemas'][name]['properties'] if name else sch.get('properties', {})
        for f in b:
            if f not in props:
                problems.append(f'POST /{model} has no field {f}')
    return {'ok': not problems, 'problems': problems, 'spec_sha256': hashlib.sha256(spec_bytes).hexdigest()}


def run(d, theme, card, key, only=None, redo=None, transport=pixellab.urllib_transport):
    provider = pixellab.load_profile()
    provider = dict(provider, run_card=card, ceiling_generations=dict(provider['ceiling_generations'], **CEILING),
                    ledger_tags={'theme': theme})
    palette = json.loads(PIXELART.read_text())['palette']['colors']
    raw = ROOT / d['raw_dir'] / theme
    ledger = pixellab.Ledger(ROOT / d['ledger'], provider)
    api = pixellab.Api(provider, ledger, key, transport)
    todo = items(d, theme, only)
    status, spec_bytes = transport('GET', provider['api_doc'], {'Accept': 'application/json'}, None, 120)
    check = spec_check(spec_bytes, [(model_of(k), body(d, k, s, palette)) for k, _, s in todo]) if status == 200 else {
        'ok': False, 'problems': [f'spec HTTP {status}']}
    summary = {'card': card, 'theme': theme, 'apicheck': check, 'started_at': pixellab.now(), 'items': {}}
    if not check['ok']:
        return summary
    api.spec_sha256 = check['spec_sha256']
    summary['balance_before'] = api.balance()
    ledger.open_account(summary['balance_before'])
    redo = redo or {}
    for kind, k, spec in todo:
        picks_path = raw / k / 'picks.json'
        picks = json.loads(picks_path.read_text()) if picks_path.is_file() else {}
        if k in redo and picks:
            picks = {'attempt': picks.get('attempt', 0) + 1, 'redo_reason': redo[k],
                     'history': picks.pop('history', []) + [{x: v for x, v in picks.items() if x != 'redo_reason'}]}
        attempt = picks.get('attempt', 0)
        if picks.get('raw') == f'a{attempt}':
            summary['items'][k] = 'kept'
            continue
        m = model_of(kind)
        pngs, _, entry = api.call(m, body(d, kind, spec, palette, attempt), {'hero': k, 'unit': f'{theme}.{k}',
                                                                              'step': m, 'take': attempt})
        out = raw / k / f'a{attempt}.png'
        out.parent.mkdir(parents=True, exist_ok=True)
        out.write_bytes(pngs[0])
        picks.update(raw=f'a{attempt}', ledger_ids=picks.get('ledger_ids', []) + [entry['id']],
                     sha256=pixellab.sha(pngs[0]))
        pixellab.write_json(picks_path, picks)
        summary['items'][k] = entry['id']
    summary['balance_after'] = api.balance()
    summary.update(finished_at=pixellab.now(), provider_requests=api.requests, spent_usd_run=ledger.session_spent,
                   spent_usd_total=ledger.spent())
    pixellab.write_json(raw / 'run.json', summary)
    return summary


def process(d, theme):
    pa = json.loads(PIXELART.read_text())
    pal = pixellab.Palette(pa['palette']['colors'])
    raw = ROOT / d['raw_dir'] / theme
    out = ROOT / d['out_dir'] / theme
    out.mkdir(parents=True, exist_ok=True)
    manifest = {'schema': 1, 'kind': 'kestrel.dungeon_art', 'card': d['card'], 'theme': theme, 'items': {}}
    for kind, k, spec in items(d, theme):
        picks_path = raw / k / 'picks.json'
        if not picks_path.is_file():
            continue
        picks = json.loads(picks_path.read_text())
        frame = pngio.read_rgba(raw / k / f"{picks['raw']}.png")
        frame, used = pixellab.clean(frame, pal, 1 if kind == 'texture' else pa['alpha_cut'])
        w, h, px = frame
        if kind == 'prop':
            frame = _trim(frame)
            w, h, px = frame
        data = pngio.encode_rgba(w, h, bytes(px))
        (out / f'{k}.png').write_bytes(data)
        manifest['items'][k] = {'file': f'{k}.png', 'kind': kind, 'size': [w, h], 'colors': len(used),
                                'raw': f"{d['raw_dir']}/{theme}/{k}/{picks['raw']}.png", 'raw_sha256': picks['sha256'],
                                'sha256': hashlib.sha256(data).hexdigest(), 'ledger_ids': picks['ledger_ids']}
    pixellab.write_json(out / 'manifest.json', manifest)
    return manifest


def _trim(frame):
    """Crop to the opaque pixels' bounding box (props are placed by their bottom centre)."""
    w, h, px = frame
    xs = [x for y in range(h) for x in range(w) if px[(y * w + x) * 4 + 3]]
    ys = [y for y in range(h) for x in range(w) if px[(y * w + x) * 4 + 3]]
    if not xs:
        return frame
    x0, x1, y0, y1 = min(xs), max(xs) + 1, min(ys), max(ys) + 1
    nw, nh = x1 - x0, y1 - y0
    out = bytearray(nw * nh * 4)
    for y in range(nh):
        s = ((y + y0) * w + x0) * 4
        out[y * nw * 4:(y + 1) * nw * 4] = px[s:s + nw * 4]
    return nw, nh, out


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('cmd', choices=['plan', 'run', 'process'])
    ap.add_argument('--theme', default='dungeon')
    ap.add_argument('--only', default='')
    ap.add_argument('--redo', action='append', default=[])
    ap.add_argument('--live', action='store_true')
    ap.add_argument('--card', default='')
    a = ap.parse_args(argv)
    d = load()
    only = [x for x in a.only.split(',') if x]
    if a.cmd == 'plan' or (a.cmd == 'run' and not a.live):
        print(json.dumps(plan(d, pixellab.load_profile(), a.theme, only), indent=1, ensure_ascii=False))
        return 0
    if a.cmd == 'process':
        m = process(d, a.theme)
        print(json.dumps({k: v['size'] for k, v in m['items'].items()}, ensure_ascii=False))
        return 0
    pixellab.check_card(ap, a.card)
    key, src = pixellab.resolve_key(pixellab.load_profile(), os.environ)
    if not key:
        print('no PixelLab key: ' + src, file=sys.stderr)
        return 2
    redo = dict(x.split('=', 1) for x in a.redo)
    t0 = time.monotonic()
    s = run(d, a.theme, a.card, key, only, redo)
    s['elapsed_s'] = round(time.monotonic() - t0, 1)
    print(json.dumps({k: v for k, v in s.items() if k not in ('balance_before', 'balance_after')}, indent=1,
                     ensure_ascii=False))
    return 0 if s['apicheck']['ok'] else 1


if __name__ == '__main__':
    sys.exit(main())

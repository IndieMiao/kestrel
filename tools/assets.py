"""Offline asset pipeline. No credentials, no network, no provider calls.

Subcommands (docs/06 M0 交付与脚本接口):
  plan / generate   work orders only; generate is dry-run by default, --live is refused
  validate          check a frame manifest against art/contract.json
  pack              validate, then write per-action atlases + animation metadata
  synth             write a procedural placeholder frame set + manifest (test atlas)
Every report carries provider_requests=0.
"""
import argparse
import hashlib
import json
import math
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import pngio  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
NON_HERO_BRIEFS = {'shared', 'pixel', 'render', 'avoid'}


def load_json(rel):
    return json.loads((ROOT / rel).read_text(encoding='utf-8'))


CONTRACT = load_json('art/contract.json')
BRIEFS = load_json('art/briefs.json')
HEROES = [k for k in BRIEFS if k not in NON_HERO_BRIEFS]
ID_RE = re.compile(r'^hero\.([a-z0-9_]+)\.([a-z]+)\.([a-z]+)\.(v\d{3})$')


def show(path):
    path = Path(path)
    try:
        return path.resolve().relative_to(ROOT).as_posix()
    except ValueError:
        return path.resolve().as_posix()


# ---------------------------------------------------------------- plan
def plan(hero, route):
    example = load_json('art/manifest.example.json')
    directions = CONTRACT['directions']
    tasks = []
    for r in ['pixel', 'render'] if route == 'both' else [route]:
        side = CONTRACT['routes'][r]['content_px']
        for action, spec in CONTRACT['actions'].items():
            tasks.append(dict(
                example, asset_id=f'hero.{hero}.{action}.{r}.v001', route=r,
                source_brief='art/briefs.json#' + hero, frame_count_per_view=spec['frames'], fps=spec['fps'],
                content_px=list(side), padding_px=CONTRACT['padding_px'], anchor=list(CONTRACT['anchor']),
                loop=spec['loop'], directions=list(directions),
                prompt=' '.join([BRIEFS['shared'], BRIEFS[hero], BRIEFS[r], action + '.',
                                 'Avoid ' + ', '.join(BRIEFS['avoid']) + '.'])))
    return {'mode': 'offline_preflight', 'provider_requests': 0,
            'frames': sum(t['frame_count_per_view'] * len(directions) for t in tasks), 'tasks': tasks}


# ---------------------------------------------------------------- validate
class Report:
    def __init__(self, manifest):
        self.manifest = show(manifest)
        self.errors = []
        self.warnings = []
        self.frames_checked = 0

    def add(self, file, field, code, message, level='error'):
        (self.errors if level == 'error' else self.warnings).append(
            {'file': file, 'field': field, 'code': code, 'message': message})

    def as_dict(self, command):
        return {'mode': 'offline', 'command': command, 'provider_requests': 0, 'manifest': self.manifest,
                'ok': not self.errors, 'frames_checked': self.frames_checked,
                'errors': self.errors, 'warnings': self.warnings}


def _edge_alpha(w, h, px):
    stride = w * 4
    top = px[3:stride:4]
    bottom = px[(h - 1) * stride + 3:h * stride:4]
    left = px[3::stride]
    right = px[stride - 1::stride]
    return max(max(top), max(bottom), max(left), max(right))


def _check_header(rep, m, mfile):
    def need(field, ok, code, msg):
        if not ok:
            rep.add(mfile, field, code, msg)
        return ok

    need('schema', m.get('schema') == 1, 'schema', f"expected schema 1, got {m.get('schema')!r}")
    need('hero', m.get('hero') in HEROES, 'hero_unknown', f"hero {m.get('hero')!r} not in art/briefs.json {HEROES}")
    route_ok = need('route', m.get('route') in CONTRACT['routes'], 'route_unknown',
                    f"route {m.get('route')!r} not in {sorted(CONTRACT['routes'])}")
    want_dirs = CONTRACT['directions']
    dirs = m.get('directions')
    if not isinstance(dirs, list):
        rep.add(mfile, 'directions', 'direction_missing', 'directions must be a list ' + ','.join(want_dirs))
    elif dirs != want_dirs:
        if sorted(map(str, dirs)) == sorted(want_dirs):
            first = next(i for i, (a, b) in enumerate(zip(dirs, want_dirs)) if a != b)
            rep.add(mfile, f'directions[{first}]', 'direction_order',
                    f'got {dirs[first]!r}, expected {want_dirs[first]!r}; order must be ' + ','.join(want_dirs))
        else:
            missing = [d for d in want_dirs if d not in dirs]
            extra = [d for d in dirs if d not in want_dirs]
            rep.add(mfile, 'directions', 'direction_missing',
                    f'missing {missing} unknown {extra}; expected ' + ','.join(want_dirs))
    if route_ok:
        want_px = CONTRACT['routes'][m['route']]['content_px']
        need('content_px', m.get('content_px') == want_px, 'size_contract',
             f"content_px {m.get('content_px')!r} != contract {want_px} for route {m['route']}")
    need('padding_px', m.get('padding_px') == CONTRACT['padding_px'], 'padding_contract',
         f"padding_px {m.get('padding_px')!r} != contract {CONTRACT['padding_px']}")
    need('anchor', m.get('anchor') == CONTRACT['anchor'], 'anchor_contract',
         f"anchor {m.get('anchor')!r} != contract {CONTRACT['anchor']}")
    return route_ok


def _check_asset(rep, m, mfile, i, a, seen_ids, seen_actions):
    p = f'assets[{i}]'
    action = a.get('action')
    spec = CONTRACT['actions'].get(action)
    if spec is None:
        rep.add(mfile, p + '.action', 'action_unknown', f'action {action!r} not in {list(CONTRACT["actions"])}')
    elif action in seen_actions:
        rep.add(mfile, p + '.action', 'action_duplicate', f'action {action!r} already defined at {seen_actions[action]}')
    else:
        seen_actions[action] = p
    aid = a.get('asset_id')
    mt = ID_RE.match(aid) if isinstance(aid, str) else None
    if not mt:
        rep.add(mfile, p + '.asset_id', 'asset_id', f'{aid!r} does not match hero.<hero>.<action>.<route>.v###')
    else:
        for part, want in zip(mt.groups()[:3], (m.get('hero'), action, m.get('route'))):
            if part != want:
                rep.add(mfile, p + '.asset_id', 'asset_id', f'{aid!r} contains {part!r}, expected {want!r}')
                break
        if aid in seen_ids:
            rep.add(mfile, p + '.asset_id', 'asset_id_duplicate', f'{aid!r} already used at {seen_ids[aid]}')
        else:
            seen_ids[aid] = p
    if spec is None:
        return None
    for field, key in (('frame_count_per_view', 'frames'), ('fps', 'fps'), ('loop', 'loop')):
        if a.get(field) != spec[key]:
            rep.add(mfile, f'{p}.{field}', field + '_contract', f'{a.get(field)!r} != contract {spec[key]!r} for {action}')
    want_contact = spec.get('contact_frame')
    if a.get('contact_frame') != want_contact:
        rep.add(mfile, p + '.contact_frame', 'contact_frame',
                f"{a.get('contact_frame')!r} != contract {want_contact!r} for {action} (1-based)")
    return spec


def _check_rows(rep, m, mfile, i, a, spec, root, seen_paths, seen_pixels, pixels):
    p = f'assets[{i}]'
    action = a['action']
    want_dirs = CONTRACT['directions']
    rows = a.get('rows')
    if not isinstance(rows, list):
        rep.add(mfile, p + '.rows', 'missing_row', 'rows must be a list of {dir, frames} in order ' + ','.join(want_dirs))
        return
    seen_dirs = {}
    for j, row in enumerate(rows):
        rp = f'{p}.rows[{j}]'
        d = row.get('dir') if isinstance(row, dict) else None
        if d not in want_dirs:
            rep.add(mfile, rp + '.dir', 'direction_unknown', f'{d!r} not in ' + ','.join(want_dirs))
            continue
        if d in seen_dirs:
            rep.add(mfile, rp + '.dir', 'direction_duplicate', f'{d} already used at {seen_dirs[d]}')
            continue
        seen_dirs[d] = rp
        if j >= len(want_dirs) or want_dirs[j] != d:
            want = want_dirs[j] if j < len(want_dirs) else None
            rep.add(mfile, rp + '.dir', 'direction_order', f'row {j} is {d}, expected {want}; order ' + ','.join(want_dirs))
        frames = row.get('frames')
        if not isinstance(frames, list):
            rep.add(mfile, rp + '.frames', 'missing_frame', 'frames must be a list of PNG paths')
            continue
        n = spec['frames']
        if len(frames) < n:
            rep.add(mfile, rp + '.frames', 'missing_frame',
                    f'{len(frames)} frames, contract needs {n}; missing frame numbers {list(range(len(frames) + 1, n + 1))}')
        elif len(frames) > n:
            rep.add(mfile, rp + '.frames', 'extra_frame', f'{len(frames)} frames, contract needs {n}')
        for k, rel in enumerate(frames):
            _check_frame(rep, m, mfile, f'{rp}.frames[{k}]', action, d, k, rel, root, seen_paths, seen_pixels, pixels)
    missing = [d for d in want_dirs if d not in seen_dirs]
    if missing:
        rep.add(mfile, p + '.rows', 'missing_row', f'missing direction rows {missing}')


def _check_frame(rep, m, mfile, fp, action, d, k, rel, root, seen_paths, seen_pixels, pixels):
    if not isinstance(rel, str) or not rel:
        rep.add(mfile, fp, 'missing_frame', f'frame path must be a non-empty string, got {rel!r}')
        return
    path = (root / rel).resolve()
    file = show(path)
    want_name = CONTRACT['frame_name'].format(action=action, dir=d, n=k + 1)
    if path.name != want_name:
        rep.add(file, fp, 'frame_order', f'file name {path.name!r}, expected {want_name!r} at this slot')
    if path in seen_paths:
        rep.add(file, fp, 'duplicate_file', f'same file already listed at {seen_paths[path]}')
        return
    seen_paths[path] = fp
    if not path.is_file():
        rep.add(file, fp, 'missing_frame', 'file does not exist')
        return
    try:
        w, h, px = pngio.read_rgba(path)
    except pngio.PngError as e:
        rep.add(file, fp, e.code, str(e))
        return
    rep.frames_checked += 1
    want_w, want_h = CONTRACT['routes'][m['route']]['content_px']
    if (w, h) != (want_w, want_h):
        rep.add(file, fp, 'frame_size', f'{w}x{h}, contract {want_w}x{want_h}')
        return
    if max(px[3::4]) == 0:
        rep.add(file, fp, 'transparent_frame', 'every pixel has alpha 0')
        return
    if _edge_alpha(w, h, px):
        rep.add(file, fp, 'edge_pixels', 'opaque pixels touch the frame border (possible clipping)',
                CONTRACT['checks']['edge_pixels'])
    digest = hashlib.sha256(px).hexdigest()
    if digest in seen_pixels:
        rep.add(file, fp, 'duplicate_frame', f'pixels identical to {seen_pixels[digest]}',
                CONTRACT['checks']['duplicate_frames'])
    else:
        seen_pixels[digest] = f'{fp} ({file})'
    pixels[fp] = (px, digest)


def run_validate(manifest, keep_pixels=False):
    manifest = Path(manifest)
    rep = Report(manifest)
    mfile = rep.manifest
    try:
        m = json.loads(manifest.read_text(encoding='utf-8'))
    except FileNotFoundError:
        rep.add(mfile, '', 'manifest_missing', 'manifest file not found')
        return rep, None, {}
    except json.JSONDecodeError as e:
        rep.add(mfile, f'line {e.lineno} col {e.colno}', 'manifest_json', e.msg)
        return rep, None, {}
    if not isinstance(m, dict):
        rep.add(mfile, '', 'manifest_json', 'top level must be an object')
        return rep, None, {}
    route_ok = _check_header(rep, m, mfile)
    assets = m.get('assets')
    if not isinstance(assets, list) or not assets:
        rep.add(mfile, 'assets', 'missing_action', 'assets must be a non-empty list')
        return rep, m, {}
    frames_root = m.get('frames_root', '.')
    if not isinstance(frames_root, str):
        rep.add(mfile, 'frames_root', 'frames_root', f'frames_root must be a path string, got {frames_root!r}')
        return rep, m, {}
    root = manifest.resolve().parent / frames_root
    seen_ids, seen_actions, seen_paths, seen_pixels, pixels = {}, {}, {}, {}, {}
    for i, a in enumerate(assets):
        if not isinstance(a, dict):
            rep.add(mfile, f'assets[{i}]', 'asset_id', 'asset entry must be an object')
            continue
        spec = _check_asset(rep, m, mfile, i, a, seen_ids, seen_actions)
        if spec is not None and route_ok:
            _check_rows(rep, m, mfile, i, a, spec, root, seen_paths, seen_pixels, pixels)
    missing = [x for x in CONTRACT['actions'] if x not in seen_actions]
    if missing:
        rep.add(mfile, 'assets', 'missing_action', f'missing actions {missing}')
    return rep, m, pixels if keep_pixels else {}


# ---------------------------------------------------------------- pack
def run_pack(manifest, out=None):
    rep, m, pixels = run_validate(manifest, keep_pixels=True)
    result = rep.as_dict('pack')
    if rep.errors:
        result['outputs'] = []
        return result
    out = Path(out) if out else ROOT / 'art/work/pack' / f"{m['hero']}.{m['route']}"
    out.mkdir(parents=True, exist_ok=True)
    w, h = m['content_px']
    pad = m['padding_px']
    cw, ch = w + 2 * pad, h + 2 * pad
    dirs = CONTRACT['directions']
    anchor = m['anchor']
    meta = {'schema': 1, 'kind': 'kestrel.sprite_anim', 'hero': m['hero'], 'route': m['route'],
            'review': 'pending', 'source_manifest': rep.manifest, 'directions': dirs,
            'content_px': [w, h], 'padding_px': pad, 'cell_px': [cw, ch], 'anchor': anchor,
            'pivot_px': [round(pad + anchor[0] * w, 3), round(pad + anchor[1] * h, 3)],
            'animations': {}}
    outputs = []
    by_action = {a['action']: (i, a) for i, a in enumerate(m['assets'])}
    for action, spec in CONTRACT['actions'].items():
        i, a = by_action[action]
        n = spec['frames']
        atlas = bytearray(n * cw * len(dirs) * ch * 4)
        stride = n * cw * 4
        src_hash = hashlib.sha256()
        for r, row in enumerate(a['rows']):
            for k in range(n):
                px, digest = pixels[f'assets[{i}].rows[{r}].frames[{k}]']
                src_hash.update(digest.encode())
                x0, y0 = k * cw + pad, r * ch + pad
                for y in range(h):
                    o = (y0 + y) * stride + x0 * 4
                    atlas[o:o + w * 4] = px[y * w * 4:(y + 1) * w * 4]
        name = f"{m['hero']}.{m['route']}.{action}.png"
        data = pngio.encode_rgba(n * cw, len(dirs) * ch, atlas)
        (out / name).write_bytes(data)
        outputs.append(show(out / name))
        entry = {'asset_id': a['asset_id'], 'atlas': name, 'atlas_px': [n * cw, len(dirs) * ch],
                 'atlas_sha256': hashlib.sha256(data).hexdigest(), 'source_sha256': src_hash.hexdigest(),
                 'frames': n, 'fps': spec['fps'], 'loop': spec['loop'], 'duration_s': round(n / spec['fps'], 6),
                 'rows': {d: r for r, d in enumerate(dirs)}, 'contact_frame': spec.get('contact_frame')}
        if entry['contact_frame']:
            entry['contact_time_s'] = round((entry['contact_frame'] - 1) / spec['fps'], 6)
        meta['animations'][action] = entry
    meta_name = f"{m['hero']}.{m['route']}.anim.json"
    (out / meta_name).write_text(json.dumps(meta, indent=1, ensure_ascii=False) + '\n', encoding='utf-8')
    outputs.append(show(out / meta_name))
    result['outputs'] = outputs
    result['metadata'] = show(out / meta_name)
    return result


# ---------------------------------------------------------------- synth (procedural test atlas)
FACING = {'S': (0, 1), 'SW': (-1, 1), 'W': (-1, 0), 'NW': (-1, -1),
          'N': (0, -1), 'NE': (1, -1), 'E': (1, 0), 'SE': (1, 1)}
HERO_COLOR = {'bruno': (46, 86, 196), 'penny': (214, 112, 40), 'nick': (26, 120, 128), 'astra': (120, 70, 40)}
ACTION_PIP = {'idle': (230, 230, 230), 'run': (90, 200, 90), 'attack': (240, 70, 70),
              'hit': (240, 180, 40), 'down': (150, 110, 220)}
GOLD, STEEL, FLASH, SKIN = (222, 180, 70), (170, 176, 186), (255, 246, 120), (236, 196, 160)


class Canvas:
    def __init__(self, w, h):
        self.w, self.h = w, h
        self.px = bytearray(w * h * 4)

    def ellipse(self, cx, cy, rx, ry, rgb):
        rx, ry = max(rx, 0.5), max(ry, 0.5)
        for y in range(max(0, int(cy - ry)), min(self.h, int(cy + ry) + 1)):
            for x in range(max(0, int(cx - rx)), min(self.w, int(cx + rx) + 1)):
                if ((x + 0.5 - cx) / rx) ** 2 + ((y + 0.5 - cy) / ry) ** 2 <= 1:
                    o = (y * self.w + x) * 4
                    self.px[o:o + 4] = bytes((*rgb, 255))


def draw_frame(hero, route, action, d, k):
    w, h = CONTRACT['routes'][route]['content_px']
    s = w / 96
    spec = CONTRACT['actions'][action]
    n = spec['frames']
    fx, fy = FACING[d]
    norm = math.hypot(fx, fy)
    fx, fy = fx / norm, fy / norm
    lx, ly = fy, -fx                       # anatomical left of the facing direction (screen y down)
    t = k / n
    body = HERO_COLOR.get(hero, (128, 128, 128))
    bob = lunge = 0
    lean = 0.0
    legs = 0.0
    if action == 'idle':
        bob = round(2 * math.sin(2 * math.pi * t))
    elif action == 'run':
        bob = -round(2 * abs(math.sin(2 * math.pi * t)))
        legs = 4 * math.sin(2 * math.pi * t)
    elif action == 'attack':
        lunge = [0, 2, 5, 9, 7, 4, 2, 0][k * 8 // n]
    elif action == 'hit':
        lunge = -[3, 5, 3, 1][k * 4 // n]
        body = tuple((c + 230) // 2 if j == 0 else c // 2 for j, c in enumerate(body))
    lie = k / (n - 1) if action == 'down' else 0.0
    c = Canvas(w, h)
    for i in range(k + 1):                 # frame pips: count = frame number, colour = action
        c.ellipse((5 + 4 * i) * s, 5 * s, 1.2 * s, 1.2 * s, ACTION_PIP[action])
    foot_y = CONTRACT['anchor'][1] * 96
    bx = 48 + fx * lunge * 0.5 + lx * 4 * lie
    by = 56 + bob + fy * lunge * 0.5 + 16 * lie
    if lie < 0.6:
        for side in (-1, 1):
            c.ellipse((48 + side * 5 + fx * legs * side) * s, (foot_y - 4 + fy * legs * side) * s, 3 * s, 4 * s, (70, 50, 40))
    c.ellipse(bx * s, by * s, (16 + 8 * lie) * s, (16 - 8 * lie) * s, body)
    hx = bx + lx * 22 * lie
    hy = by - 26 * (1 - lie) + 2 * lie
    c.ellipse(hx * s, hy * s, 11 * s, 11 * s, SKIN)
    c.ellipse((hx + fx * 7) * s, (hy + fy * 7) * s, 3 * s, 3 * s, GOLD)       # facing marker
    shx, shy = bx + lx * 15, by + ly * 15 * (1 - lie)
    c.ellipse(shx * s, shy * s, 9 * s, 9 * s, GOLD)                          # shield on anatomical left
    c.ellipse(shx * s, shy * s, 7 * s, 7 * s, body)
    contact = spec.get('contact_frame') and k == spec['contact_frame'] - 1
    wx, wy = bx + fx * (14 + lunge) - lx * 10, by + fy * (14 + lunge) - ly * 10
    c.ellipse(wx * s, wy * s, (6 if contact else 4) * s, (6 if contact else 4) * s, FLASH if contact else STEEL)
    return w, h, c.px


def run_synth(out=None, hero='bruno', route='pixel', version='v001'):
    out = Path(out) if out else ROOT / 'art/work/synth' / f'{hero}.{route}'
    frames_dir = out / 'frames'
    frames_dir.mkdir(parents=True, exist_ok=True)
    example = load_json('art/manifest.example.json')
    assets = []
    for action, spec in CONTRACT['actions'].items():
        rows = []
        for d in CONTRACT['directions']:
            names = []
            for k in range(spec['frames']):
                name = CONTRACT['frame_name'].format(action=action, dir=d, n=k + 1)
                pngio.write_rgba(frames_dir / name, *draw_frame(hero, route, action, d, k))
                names.append(name)
            rows.append({'dir': d, 'frames': names})
        asset = {key: example[key] for key in ('source_brief', 'reference', 'input_hash', 'attempts', 'output_hash', 'review')}
        asset.update(asset_id=f'hero.{hero}.{action}.{route}.{version}', action=action, stage='placeholder',
                     source_brief='art/briefs.json#' + hero, frame_count_per_view=spec['frames'], fps=spec['fps'],
                     loop=spec['loop'], contact_frame=spec.get('contact_frame'),
                     generator='tools/assets.py synth (procedural placeholder)', version='synth-1', seed=None,
                     prompt=None, rights_record='procedural, generated locally; no third-party or AI source',
                     actual_cost=0, rows=rows)
        assets.append(asset)
    manifest = {'schema': 1, 'hero': hero, 'route': route, 'directions': CONTRACT['directions'],
                'content_px': CONTRACT['routes'][route]['content_px'], 'padding_px': CONTRACT['padding_px'],
                'anchor': CONTRACT['anchor'], 'frames_root': 'frames', 'assets': assets}
    path = out / 'manifest.json'
    path.write_text(json.dumps(manifest, indent=1) + '\n', encoding='utf-8')
    total = sum(len(r['frames']) for a in assets for r in a['rows'])
    return {'mode': 'offline', 'command': 'synth', 'provider_requests': 0, 'manifest': show(path), 'frames': total}


# ---------------------------------------------------------------- cli
def main(argv=None):
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = p.add_subparsers(dest='command', required=True)
    for name in ('plan', 'generate'):
        s = sub.add_parser(name)
        s.add_argument('--hero', default='bruno', choices=HEROES)
        s.add_argument('--route', choices=['pixel', 'render', 'both'], default='both')
        if name == 'generate':
            s.add_argument('--dry-run', action='store_true', help='default; kept for compatibility')
            s.add_argument('--live', action='store_true', help='call a provider (refused: none configured)')
    s = sub.add_parser('validate')
    s.add_argument('--manifest', required=True)
    s = sub.add_parser('pack')
    s.add_argument('--manifest', required=True)
    s.add_argument('--out', help='output directory (default art/work/pack/<hero>.<route>)')
    s = sub.add_parser('synth')
    s.add_argument('--out', help='output directory (default art/work/synth/<hero>.<route>)')
    s.add_argument('--hero', default='bruno', choices=HEROES)
    s.add_argument('--route', choices=sorted(CONTRACT['routes']), default='pixel')
    a = p.parse_args(argv)
    if a.command == 'generate' and a.live:
        p.error('No vendor or credentials configured; live generation is disabled. Omit --live for the dry-run plan.')
    if a.command in ('plan', 'generate'):
        result = plan(a.hero, a.route)
    elif a.command == 'validate':
        result = run_validate(a.manifest)[0].as_dict('validate')
    elif a.command == 'pack':
        result = run_pack(a.manifest, a.out)
    else:
        result = run_synth(a.out, a.hero, a.route)
    print(json.dumps(result, indent=2, ensure_ascii=True))
    return 0 if result.get('ok', True) else 1


if __name__ == '__main__':
    sys.exit(main())

"""Offline asset pipeline. No credentials, no network, no provider calls.

Subcommands (docs/06 M0 交付与脚本接口):
  plan / generate   work orders only; generate is dry-run by default. --provider pixellab hands the
                    hero to tools/pixellab.py (dry-run plan, or with --live the real run: key file only,
                    --card, account-credit gate, ledger, art/source cache); --live without a provider is refused
  validate          check a frame manifest against art/contract.json
                    (--directions / --actions check an M0 subset, e.g. S,SW,N run,block); a manifest with a
                    palette (KES-C-36) also needs 0/255 alpha and palette-only colours
  validate-props    check a KES-C-36 prop manifest (backgrounds, UI, projectiles, effects)
  pack              validate, then write per-action atlases + animation metadata
  install           pack the reviewed sets listed in art/install.json into game/assets/sprites (heroes,
                    KES-C-37 mobs and boss), prop groups into game/assets/pixel and the pixel font
                    (--check: pack to a scratch dir and compare with the installed copy)
  synth             write a procedural placeholder frame set + manifest (test atlas)
Every report except generate --provider pixellab --live carries provider_requests=0.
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
MOBS = CONTRACT.get('mobs', [])
ID_RE = re.compile(r'^(?:hero|mob|boss)\.([a-z0-9_]+)\.([a-z]+)\.([a-z0-9]+)\.(v\d{3})$')
PROBE_ACTIONS = CONTRACT.get('probe_actions', {})


def action_spec(action):
    """Contract action, or an M0 probe action (e.g. block) that is not part of the 272-frame set."""
    return CONTRACT['actions'].get(action) or PROBE_ACTIONS.get(action)


def route_anchor(route):
    """Foot anchor of a route: its own (pixel32 / pixel64, KES-C-36) or the contract-wide one."""
    return CONTRACT['routes'].get(route, {}).get('anchor', CONTRACT['anchor'])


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
    def __init__(self, manifest, directions=None, actions=None):
        self.manifest = show(manifest)
        self.errors = []
        self.warnings = []
        self.frames_checked = 0
        self.directions = list(directions or CONTRACT['directions'])
        self.actions = list(actions or CONTRACT['actions'])
        self.subset = self.directions != CONTRACT['directions'] or self.actions != list(CONTRACT['actions'])
        self.measurements = []

    def add(self, file, field, code, message, level='error'):
        (self.errors if level == 'error' else self.warnings).append(
            {'file': file, 'field': field, 'code': code, 'message': message})

    def as_dict(self, command):
        out = {'mode': 'offline', 'command': command, 'provider_requests': 0, 'manifest': self.manifest,
               'ok': not self.errors, 'frames_checked': self.frames_checked,
               'errors': self.errors, 'warnings': self.warnings}
        if self.subset:
            out['scope'] = {'directions': self.directions, 'actions': self.actions}
        if self.measurements:
            out['measurements'] = self.measurements
        return out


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
    need('hero', m.get('hero') in HEROES + MOBS, 'hero_unknown',
         f"hero {m.get('hero')!r} not in art/briefs.json {HEROES} or contract mobs {MOBS}")
    route_ok = need('route', m.get('route') in CONTRACT['routes'], 'route_unknown',
                    f"route {m.get('route')!r} not in {sorted(CONTRACT['routes'])}")
    want_dirs = rep.directions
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
    want_anchor = route_anchor(m.get('route'))
    need('anchor', m.get('anchor') == want_anchor, 'anchor_contract',
         f"anchor {m.get('anchor')!r} != contract {want_anchor}")
    return route_ok


def _check_asset(rep, m, mfile, i, a, seen_ids, seen_actions):
    p = f'assets[{i}]'
    action = a.get('action')
    spec = action_spec(action)
    if spec is None:
        rep.add(mfile, p + '.action', 'action_unknown',
                f'action {action!r} not in {list(CONTRACT["actions"]) + list(PROBE_ACTIONS)}')
    elif action in seen_actions:
        rep.add(mfile, p + '.action', 'action_duplicate', f'action {action!r} already defined at {seen_actions[action]}')
    else:
        seen_actions[action] = p
    aid = a.get('asset_id')
    mt = ID_RE.match(aid) if isinstance(aid, str) else None
    if not mt:
        rep.add(mfile, p + '.asset_id', 'asset_id', f'{aid!r} does not match hero|mob|boss.<id>.<action>.<route>.v###')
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
    want_dirs = rep.directions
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
        geo = []
        for k, rel in enumerate(frames):
            g = _check_frame(rep, m, mfile, f'{rp}.frames[{k}]', action, d, k, rel, root, seen_paths, seen_pixels, pixels)
            if g:
                geo.append(g)
        _check_pose(rep, m, mfile, rp, action, d, geo)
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
    if isinstance(m.get('palette'), dict):
        _check_palette(rep, file, fp, px, m['palette'].get('colors') or [])
    digest = hashlib.sha256(px).hexdigest()
    if digest in seen_pixels:
        rep.add(file, fp, 'duplicate_frame', f'pixels identical to {seen_pixels[digest]}',
                CONTRACT['checks']['duplicate_frames'])
    else:
        seen_pixels[digest] = f'{fp} ({file})'
    pixels[fp] = (px, digest)
    return fp, file, w, h, px


def _hex_set(colors):
    return {tuple(int(c.lstrip('#')[i:i + 2], 16) for i in (0, 2, 4)) for c in colors}


def _check_palette(rep, file, field, px, colors):
    """KES-C-36 fixed palette: alpha only 0 or 255, every opaque pixel one of the palette colours."""
    pal = _hex_set(colors)
    soft = sum(1 for a in px[3::4] if 0 < a < 255)
    off = {tuple(px[o:o + 3]) for o in range(0, len(px), 4) if px[o + 3] and tuple(px[o:o + 3]) not in pal}
    if soft:
        rep.add(file, field, 'alpha_not_binary', f'{soft} pixels with partial alpha; the palette route cuts to 0/255')
    if off:
        rep.add(file, field, 'off_palette', f'{len(off)} colours not in the palette, e.g. {sorted(off)[:3]}')


# ---------------------------------------------------------------- props (backgrounds, UI, projectiles, effects)
def run_validate_props(manifest):
    """KES-C-36 prop manifest (kind kestrel.pixel_props): files exist and decode at the declared size, alpha
    0/255, colours on the palette, nothing blank; backgrounds fully opaque; effects list their frames.
    Edge contact and repeated effect frames are warnings (a UI frame touches its border by design)."""
    manifest = Path(manifest)
    rep = Report(manifest)
    mfile = rep.manifest
    try:
        m = json.loads(manifest.read_text(encoding='utf-8'))
    except (FileNotFoundError, json.JSONDecodeError) as e:
        rep.add(mfile, '', 'manifest_missing' if isinstance(e, FileNotFoundError) else 'manifest_json', str(e))
        return dict(rep.as_dict('validate-props'), items_checked=0)
    if m.get('schema') != 1 or m.get('kind') != 'kestrel.pixel_props':
        rep.add(mfile, 'kind', 'schema', f"expected schema 1 kind kestrel.pixel_props, got {m.get('schema')!r} {m.get('kind')!r}")
    colors = (m.get('palette') or {}).get('colors') or []
    if not colors:
        rep.add(mfile, 'palette', 'palette_missing', 'palette.colors is required')
    items = m.get('items')
    if not isinstance(items, list) or not items:
        rep.add(mfile, 'items', 'missing_item', 'items must be a non-empty list')
        return dict(rep.as_dict('validate-props'), items_checked=0)
    root = manifest.resolve().parent
    seen = set()
    for i, it in enumerate(items):
        f = f'items[{i}]'
        if it.get('id') in seen:
            rep.add(mfile, f + '.id', 'item_duplicate', f"{it.get('id')!r} listed twice")
        seen.add(it.get('id'))
        files = it.get('frames') if 'frames' in it else [it.get('file')]
        if not files or not all(isinstance(x, str) and x for x in files):
            rep.add(mfile, f, 'missing_frame', 'file / frames must name PNG files')
            continue
        digests = {}
        for k, rel in enumerate(files):
            fp = f'{f}.frames[{k}]' if 'frames' in it else f + '.file'
            path = root / rel
            file = show(path)
            if not path.is_file():
                rep.add(file, fp, 'missing_frame', 'file does not exist')
                continue
            try:
                w, h, px = pngio.read_rgba(path)
            except pngio.PngError as e:
                rep.add(file, fp, e.code, str(e))
                continue
            rep.frames_checked += 1
            if it.get('size') and [w, h] != list(it['size']):
                rep.add(file, fp, 'frame_size', f"{w}x{h}, manifest {it['size']}")
            if max(px[3::4]) == 0:
                rep.add(file, fp, 'transparent_frame', 'every pixel has alpha 0')
                continue
            if it.get('opaque') and min(px[3::4]) < 255:
                rep.add(file, fp, 'background_hole', 'a background must be fully opaque')
            if not it.get('opaque') and _edge_alpha(w, h, px):
                rep.add(file, fp, 'edge_pixels', 'opaque pixels touch the border (check by looking)', 'warning')
            _check_palette(rep, file, fp, px, colors)
            dg = hashlib.sha256(px).hexdigest()
            if dg in digests:
                rep.add(file, fp, 'duplicate_frame', f'same pixels as frame {digests[dg] + 1}', 'warning')
            digests.setdefault(dg, k)
    return dict(rep.as_dict('validate-props'), items_checked=len(items))


# ---------------------------------------------------------------- pose checks (foot point, shield hand)
def _opaque_rows(w, h, px, alpha_min):
    return [y for y in range(h) if max(px[y * w * 4 + 3:(y + 1) * w * 4:4]) >= alpha_min]


def foot_point(w, h, px, alpha_min, band):
    """(x, ground): ground is the bottom edge of the lowest opaque row; x is the mean pixel centre of
    the opaque pixels in the lowest `band` rows (both legs, so a lifted foot still counts).
    None when nothing reaches alpha_min."""
    rows = _opaque_rows(w, h, px, alpha_min)
    if not rows:
        return None
    ground = rows[-1] + 1
    xs = [x + 0.5 for y in range(max(0, ground - band), ground) for x in range(w)
          if px[(y * w + x) * 4 + 3] >= alpha_min]
    return sum(xs) / len(xs), ground


def key_centroid(w, h, px, colors, tolerance, alpha_min):
    """(n, x, body_x): count and mean x of opaque pixels within `tolerance` (per channel) of any key
    colour, and mean x of the other opaque pixels (the body the key colour is judged against)."""
    n = sx = nb = sb = 0
    for o in range(0, w * h * 4, 4):
        if px[o + 3] >= alpha_min:
            r, g, b = px[o], px[o + 1], px[o + 2]
            x = (o // 4) % w + 0.5
            if any(abs(r - c[0]) <= tolerance and abs(g - c[1]) <= tolerance and abs(b - c[2]) <= tolerance
                   for c in colors):
                n += 1
                sx += x
            else:
                nb += 1
                sb += x
    return n, (sx / n if n else None), (sb / nb if nb else None)


def hand_side(d, hand='left'):
    """+1 when the given hand shows on screen right for facing d, -1 for left, 0 when undecidable
    (side views W/E put the hand in front of or behind the body, not beside it)."""
    fx, fy = FACING[d]
    lx = fy / math.hypot(fx, fy)          # anatomical left, screen x (y down)
    if abs(lx) < 0.5:
        return 0
    side = 1 if lx > 0 else -1
    return side if hand == 'left' else -side


def _median(v):
    v = sorted(v)
    n = len(v)
    return v[n // 2] if n % 2 else (v[n // 2 - 1] + v[n // 2]) / 2


def _check_pose(rep, m, mfile, rp, action, d, geo):
    if not geo:
        return
    w, h = geo[0][2], geo[0][3]
    scale = w / 96
    foot = CONTRACT['checks']['foot']
    tol = foot['tolerance_px'] * scale
    band = max(1, round(foot['band_px'] * scale))
    points = [(g, foot_point(g[2], g[3], g[4], foot['alpha_min'], band)) for g in geo]
    points = [(g, fp) for g, fp in points if fp]
    if not points:
        return
    meas = {'row': rp, 'action': action, 'dir': d}
    xs = [fp[0] for _, fp in points]
    gs = [fp[1] for _, fp in points]
    mx, mg = _median(xs), _median(gs)
    meas.update(foot_x_median=round(mx, 2), ground_median=mg,
                foot_dx_max=round(max(abs(x - mx) for x in xs), 2), ground_dy_max=max(abs(g - mg) for g in gs))
    if action in foot['actions']:
        worst = max(points, key=lambda t: max(abs(t[1][0] - mx), abs(t[1][1] - mg)))
        dx, dy = worst[1][0] - mx, worst[1][1] - mg
        if max(abs(dx), abs(dy)) > tol:
            rep.add(worst[0][1], worst[0][0], 'foot_drift',
                    f'foot point drifts {dx:+.1f},{dy:+.0f} px from the row median ({mx:.1f},{mg}); '
                    f'contract <= {tol:g} px')
        ax, ay = m['anchor'][0] * w, m['anchor'][1] * h
        if abs(mx - ax) > tol or abs(mg - ay) > tol:
            rep.add(mfile, rp, 'foot_anchor',
                    f'row foot point ({mx:.1f},{mg}) is {mx - ax:+.1f},{mg - ay:+.1f} px from anchor '
                    f'({ax:g},{ay:g}); contract <= {tol:g} px')
    sh = CONTRACT['checks']['shield']
    key = m.get('shield')
    side = hand_side(d, sh['hand'])
    if action not in sh['actions'] or not side:
        rep.measurements.append(meas)
        return
    if not isinstance(key, dict):
        if m.get('hero') in sh['heroes']:
            rep.add(mfile, rp, 'shield_unchecked',
                    'manifest has no shield {colors, tolerance}; shield hand not checked', 'warning')
        rep.measurements.append(meas)
        return
    level = sh.get('level', 'error')       # warning: a hint only, the held hand is confirmed by looking
    offsets = []                           # against the rest of the sprite: the weapon hand sits on the
    for g, _ in points:                    # other side, so a swing only widens the reading
        n, cx, bx = key_centroid(g[2], g[3], g[4], key.get('colors', []), key.get('tolerance', 0), sh['alpha_min'])
        if n < sh['min_pixels'] * scale * scale or bx is None:
            rep.add(g[1], g[0], 'shield_missing', f'{n} shield-colour pixels, need {sh["min_pixels"]}', level)
            offsets.append(None)
            continue
        off = cx - bx
        offsets.append(round(off, 2))
        if off * side < sh['min_offset_px'] * scale:
            want = 'right' if side > 0 else 'left'
            rep.add(g[1], g[0], 'shield_side',
                    f'shield centre {off:+.1f} px from the body centre; {sh["hand"]} hand must show on screen '
                    f'{want} for {d} (>= {sh["min_offset_px"] * scale:g} px); pixel rule, confirm by looking', level)
    meas['shield_offsets'] = offsets
    rep.measurements.append(meas)


def run_validate(manifest, keep_pixels=False, directions=None, actions=None):
    """Validate a frame manifest. directions / actions narrow the check to an M0 subset; directions
    must keep contract order. pack always validates the full contract."""
    manifest = Path(manifest)
    if directions is not None:
        bad = [d for d in directions if d not in CONTRACT['directions']]
        order = [d for d in CONTRACT['directions'] if d in directions]
        if bad or order != list(directions) or not directions:
            raise ValueError(f'directions {directions} must be a non-empty subset of {CONTRACT["directions"]} in order')
    if actions is not None:
        bad = [a for a in actions if action_spec(a) is None]
        if bad or not actions:
            raise ValueError(f'unknown actions {bad}; known {list(CONTRACT["actions"]) + list(PROBE_ACTIONS)}')
    rep = Report(manifest, directions, actions)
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
    missing = [x for x in rep.actions if x not in seen_actions]
    if missing:
        rep.add(mfile, 'assets', 'missing_action', f'missing actions {missing}')
    return rep, m, pixels if keep_pixels else {}


# ---------------------------------------------------------------- pack
def _apply_accept(rep, accept):
    """Moves validate errors that a reviewed waiver names (exact field + code) to warnings. A waiver
    that matches nothing is itself an error, so stale waivers surface after a frame is redone."""
    accepted = []
    for w in accept:
        hit = [e for e in rep.errors if e['field'] == w.get('field') and e['code'] == w.get('code')]
        if not hit:
            rep.add(rep.manifest, w.get('field', ''), 'accept_unused',
                    f"waiver for {w.get('code')!r} matches no validate error: {w.get('reason', '')}")
            continue
        for e in hit:
            rep.errors.remove(e)
            rep.warnings.append(dict(e, accepted=w.get('reason', '')))
            accepted.append({'field': e['field'], 'code': e['code'], 'file': e['file'], 'reason': w.get('reason', '')})
    return accepted


def pack_scope(manifest):
    """Directions and actions a manifest is packed with: the full contract for heroes; a mob or boss
    (KES-C-37) packs the directions its manifest lists (in contract order) and the actions it has,
    in contract order with probe actions such as cast after them. None, None = full contract."""
    try:
        m = json.loads(Path(manifest).read_text(encoding='utf-8'))
    except (OSError, json.JSONDecodeError):
        return None, None
    if not isinstance(m, dict) or m.get('hero') not in MOBS:
        return None, None
    dirs = [d for d in CONTRACT['directions'] if d in (m.get('directions') or [])]
    have = [a.get('action') for a in m.get('assets') or [] if isinstance(a, dict)]
    acts = [a for a in list(CONTRACT['actions']) + list(PROBE_ACTIONS) if a in have]
    return (dirs or None), (acts or None)


def run_pack(manifest, out=None, accept=(), review=None):
    """accept: reviewed waivers [{field, code, reason}] for single validate errors; review: text
    recorded in the metadata instead of 'pending' (install passes the review record)."""
    scope_dirs, scope_actions = pack_scope(manifest)
    rep, m, pixels = run_validate(manifest, keep_pixels=True, directions=scope_dirs, actions=scope_actions)
    accepted = _apply_accept(rep, accept) if m is not None else []
    result = rep.as_dict('pack')
    if rep.errors:
        result['outputs'] = []
        return result
    out = Path(out) if out else ROOT / 'art/work/pack' / f"{m['hero']}.{m['route']}"
    out.mkdir(parents=True, exist_ok=True)
    w, h = m['content_px']
    pad = m['padding_px']
    cw, ch = w + 2 * pad, h + 2 * pad
    dirs = scope_dirs or CONTRACT['directions']
    anchor = m['anchor']
    meta = {'schema': 1, 'kind': 'kestrel.sprite_anim', 'hero': m['hero'], 'route': m['route'],
            'review': review or 'pending', 'source_manifest': rep.manifest, 'directions': dirs,
            'content_px': [w, h], 'padding_px': pad, 'cell_px': [cw, ch], 'anchor': anchor,
            'pivot_px': [round(pad + anchor[0] * w, 3), round(pad + anchor[1] * h, 3)],
            'animations': {}}
    if accepted:
        meta['accepted'] = accepted
    outputs = []
    by_action = {a['action']: (i, a) for i, a in enumerate(m['assets'])}
    for action in scope_actions or CONTRACT['actions']:
        spec = action_spec(action)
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


# ---------------------------------------------------------------- install (reviewed sets -> game/assets)
INSTALL = 'art/install.json'
GODOT_KEEP = '[remap]\n\nimporter="keep"\n'


def _compare_install(new, dest):
    """Differences between a fresh pack (new) and the installed copy (dest). PNG bytes may differ
    with the zlib build, so atlases compare decoded pixels; the metadata compares field by field
    except atlas_sha256, which must instead match the installed file."""
    diff = []
    want = sorted(p.name for p in new.iterdir())
    have = sorted(p.name for p in dest.iterdir() if p.suffix != '.import') if dest.is_dir() else []
    if want != have:
        return [f'files {have} != {want}']
    for name in want:
        if name.endswith('.png'):
            imp = dest / (name + '.import')
            if not imp.is_file() or imp.read_text(encoding='utf-8') != GODOT_KEEP:
                diff.append(f'{name}.import missing or not importer="keep"')
            if pngio.read_rgba(new / name) != pngio.read_rgba(dest / name):
                diff.append(f'{name} pixels differ from a fresh pack')
    metas = [n for n in want if n.endswith('.anim.json')]
    for name in metas:
        m_new = json.loads((new / name).read_text(encoding='utf-8'))
        m_have = json.loads((dest / name).read_text(encoding='utf-8'))
        for action, a in m_have.get('animations', {}).items():
            if hashlib.sha256((dest / a['atlas']).read_bytes()).hexdigest() != a.get('atlas_sha256'):
                diff.append(f'{name} {action}: atlas_sha256 does not match {a["atlas"]}')
        for m in (m_new, m_have):
            for a in m.get('animations', {}).values():
                a.pop('atlas_sha256', None)
        if m_new != m_have:
            diff.append(f'{name} differs from a fresh pack')
    return diff


def _install_dir(work, dest, check):
    """Copy a fresh pack into dest (with importer="keep" files), or with check only compare."""
    import shutil       # noqa: PLC0415
    if check:
        diff = _compare_install(work, dest)
        return {'diff': diff, 'ok': not diff}
    shutil.rmtree(dest, ignore_errors=True)
    shutil.copytree(work, dest)
    dest.chmod(0o755)
    for f in sorted(dest.iterdir()):
        if f.suffix in ('.png', '.ttf'):
            (dest / (f.name + '.import')).write_text(GODOT_KEEP, encoding='utf-8')
    return {'ok': True, 'outputs': sorted(show(p) for p in dest.iterdir())}


def pack_props(manifest, out, group=None):
    """KES-C-37: one reviewed prop group (kestrel.pixel_props: backgrounds, UI, projectiles, effects)
    -> <out>/<id>.png plus <out>/<group>.pixel.json (group: the install name, default the manifest's). An effect's frames become one horizontal strip;
    the metadata keeps size, frame count, fps, loop and the effect's origin (anchor) in source pixels."""
    rep = run_validate_props(manifest)
    if not rep['ok']:
        return dict(rep, outputs=[])
    m = json.loads(Path(manifest).read_text(encoding='utf-8'))
    root = Path(manifest).resolve().parent
    out.mkdir(parents=True, exist_ok=True)
    group = group or m['group']
    meta = {'schema': 1, 'kind': 'kestrel.pixel_pack', 'group': group, 'card': m.get('card'),
            'source_manifest': show(manifest), 'display_scale': m.get('display_scale', 3), 'items': {}}
    for it in m['items']:
        files = it['frames'] if 'frames' in it else [it['file']]
        w, h = it['size']
        strip = bytearray(len(files) * w * h * 4)
        stride = len(files) * w * 4
        for k, rel in enumerate(files):
            fw, fh, px = pngio.read_rgba(root / rel)
            for y in range(h):
                o = y * stride + k * w * 4
                strip[o:o + w * 4] = px[y * w * 4:(y + 1) * w * 4]
        data = pngio.encode_rgba(len(files) * w, h, strip)
        name = f"{it['id']}.png"
        (out / name).write_bytes(data)
        entry = {'file': name, 'size': [w, h], 'frames': len(files), 'sha256': hashlib.sha256(data).hexdigest()}
        if 'frames' in it:
            anc = it.get('anchor') or {}
            entry.update(fps=it.get('fps', 12), loop=bool(it.get('loop', False)),
                         anchor=[anc.get('x', w // 2), anc.get('y', h // 2)])
        meta['items'][it['id']] = entry
    name = f"{group}.pixel.json"
    (out / name).write_text(json.dumps(meta, indent=1, ensure_ascii=False) + '\n', encoding='utf-8')
    return dict(rep, outputs=sorted(show(p) for p in out.iterdir()), metadata=show(out / name))


def _compare_props(new, dest):
    diff = []
    want = sorted(p.name for p in new.iterdir())
    have = sorted(p.name for p in dest.iterdir() if p.suffix != '.import') if dest.is_dir() else []
    if want != have:
        return [f'files {have} != {want}']
    for name in want:
        if name.endswith('.png') or name.endswith('.ttf'):
            imp = dest / (name + '.import')
            if not imp.is_file() or imp.read_text(encoding='utf-8') != GODOT_KEEP:
                diff.append(f'{name}.import missing or not importer="keep"')
        if name.endswith('.png'):
            if pngio.read_rgba(new / name) != pngio.read_rgba(dest / name):
                diff.append(f'{name} pixels differ from a fresh pack')
        elif name.endswith('.pixel.json'):
            m_new = json.loads((new / name).read_text(encoding='utf-8'))
            m_have = json.loads((dest / name).read_text(encoding='utf-8'))
            for k, e in m_have.get('items', {}).items():
                if hashlib.sha256((dest / e['file']).read_bytes()).hexdigest() != e.get('sha256'):
                    diff.append(f'{name} {k}: sha256 does not match {e["file"]}')
            for m in (m_new, m_have):
                for e in m.get('items', {}).values():
                    e.pop('sha256', None)
            if m_new != m_have:
                diff.append(f'{name} differs from a fresh pack')
        elif (new / name).read_bytes() != (dest / name).read_bytes():
            diff.append(f'{name} differs from its source')
    return diff


def run_install(heroes=None, check=False):
    """Packs each reviewed set listed in art/install.json into game/assets: heroes and (KES-C-37) mobs
    and the boss into <dest>/<id>/ with the waivers and review record from that file; prop groups
    (backgrounds, UI, projectiles, effects) into props.dest/<group>/; the pixel font files into
    font.dest. Writes importer="keep" .import files so PNG and TTF files ship untouched in exports.
    heroes: only these hero / mob ids (props and font are then skipped).
    check=True packs to a scratch dir and only compares."""
    import shutil       # noqa: PLC0415
    import tempfile     # noqa: PLC0415
    cfg = load_json(INSTALL)
    sets = dict(cfg['heroes'], **cfg.get('mobs', {}))
    names = heroes or list(sets)
    unknown = [h for h in names if h not in sets]
    if unknown:
        raise ValueError(f'heroes {unknown} not in {INSTALL}; known {list(sets)}')
    result = {'mode': 'offline', 'command': 'install', 'provider_requests': 0, 'check': check, 'ok': True,
              'heroes': {}, 'mobs': {}, 'props': {}, 'font': None}
    for hero in names:
        entry = sets[hero]
        dest = ROOT / cfg['dest'] / hero
        work = Path(tempfile.mkdtemp(prefix='kes-install-'))
        try:
            rep = run_pack(ROOT / entry['manifest'], work, entry.get('accept', []), entry['review'])
            info = {'ok': rep['ok'], 'errors': rep['errors'],
                    'accepted': [w for w in rep['warnings'] if 'accepted' in w], 'dest': show(dest)}
            if rep['ok']:
                info.update(_install_dir(work, dest, check))
        finally:
            shutil.rmtree(work, ignore_errors=True)
        result['heroes' if hero in cfg['heroes'] else 'mobs'][hero] = info
        result['ok'] = result['ok'] and info['ok']
    if heroes:
        return result
    props = cfg.get('props', {})
    for group, entry in props.get('groups', {}).items():
        dest = ROOT / props['dest'] / group
        work = Path(tempfile.mkdtemp(prefix='kes-install-'))
        try:
            rep = pack_props(ROOT / entry['manifest'], work, group)
            info = {'ok': rep['ok'], 'errors': rep['errors'], 'warnings': len(rep['warnings']), 'dest': show(dest)}
            if rep['ok'] and check:
                info['diff'] = _compare_props(work, dest)
                info['ok'] = not info['diff']
            elif rep['ok']:
                info.update(_install_dir(work, dest, False))
        finally:
            shutil.rmtree(work, ignore_errors=True)
        result['props'][group] = info
        result['ok'] = result['ok'] and info['ok']
    font = cfg.get('font')
    if font:
        dest = ROOT / font['dest']
        work = Path(tempfile.mkdtemp(prefix='kes-install-'))
        try:
            src = ROOT / font['source']
            meta = json.loads((src / 'font.json').read_text(encoding='utf-8'))
            ttf = src / meta['file']
            info = {'ok': hashlib.sha256(ttf.read_bytes()).hexdigest() == meta['sha256'], 'dest': show(dest)}
            if not info['ok']:
                info['errors'] = [f"{show(ttf)} sha256 does not match font.json"]
            else:
                for f in font['files']:
                    shutil.copy(src / f, work / f)
                if check:
                    info['diff'] = _compare_props(work, dest)
                    info['ok'] = not info['diff']
                else:
                    info.update(_install_dir(work, dest, False))
        finally:
            shutil.rmtree(work, ignore_errors=True)
        result['font'] = info
        result['ok'] = result['ok'] and info['ok']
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
        for side in (-1, 1):               # the planted leg keeps the foot point; the other one lifts
            lift = max(0.0, legs * side)
            c.ellipse((48 + side * 5 + fx * legs * side) * s, (foot_y - 4 - lift) * s, 3 * s, 4 * s, (70, 50, 40))
    c.ellipse(bx * s, by * s, (16 + 8 * lie) * s, (16 - 8 * lie) * s, body)
    hx = bx + lx * 22 * lie
    hy = by - 26 * (1 - lie) + 2 * lie
    c.ellipse(hx * s, hy * s, 11 * s, 11 * s, SKIN)
    c.ellipse((hx + fx * 7) * s, (hy + fy * 7) * s, 3 * s, 3 * s, GOLD)       # facing marker
    shx, shy = bx + lx * 15, by + ly * 6 * (1 - lie)                       # forearm height; depth foreshortened
    c.ellipse(shx * s, shy * s, 9 * s, 9 * s, GOLD)                          # shield on anatomical left
    c.ellipse(shx * s, shy * s, 7 * s, 7 * s, body)
    contact = spec.get('contact_frame') and k == spec['contact_frame'] - 1
    wx, wy = bx + fx * (14 + lunge) - lx * 10, by + (fy * (14 + lunge) - ly * 10) * 0.4   # depth foreshortened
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
    if hero in CONTRACT['checks']['shield']['heroes']:
        manifest['shield'] = {'colors': [list(GOLD)], 'tolerance': 0, 'note': 'synth shield rim colour'}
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
            s.add_argument('--provider', choices=['pixellab'], help='generator; only pixellab (pixel route) is wired')
            s.add_argument('--live', action='store_true', help='call the provider (refused without --provider)')
            s.add_argument('--only', help='pixellab: comma list of action.dir rows (default all 40)')
            s.add_argument('--card', help='pixellab --live: card the calls are booked to, e.g. KES-C-76')
    s = sub.add_parser('validate')
    s.add_argument('--manifest', required=True)
    s.add_argument('--directions', help='comma list, contract order, e.g. S,SW,N (default all eight)')
    s.add_argument('--actions', help='comma list, e.g. run,block (default the five contract actions)')
    s = sub.add_parser('pack')
    s.add_argument('--manifest', required=True)
    s.add_argument('--out', help='output directory (default art/work/pack/<hero>.<route>)')
    s = sub.add_parser('install')
    s.add_argument('--hero', help='comma list of hero / mob ids (default every set, prop group and the font in art/install.json)')
    s.add_argument('--check', action='store_true', help='compare a fresh pack with game/assets, write nothing')
    s = sub.add_parser('synth')
    s.add_argument('--out', help='output directory (default art/work/synth/<hero>.<route>)')
    s.add_argument('--hero', default='bruno', choices=HEROES)
    s.add_argument('--route', choices=['pixel', 'render'], default='pixel')
    s = sub.add_parser('validate-props')
    s.add_argument('--manifest', required=True)
    a = p.parse_args(argv)
    if a.command == 'generate' and a.provider:
        if a.route != 'pixel':
            p.error('--provider pixellab generates the pixel route only; pass --route pixel')
        import pixellab                    # noqa: PLC0415  (stdlib-only module next to this one)
        argv2 = (['--card', a.card] if a.card else []) + ['run', '--hero', a.hero] + (['--live'] if a.live else []) + \
            (['--only', a.only] if a.only else [])
        return pixellab.main(argv2)
    if a.command == 'generate' and a.live:
        p.error('No vendor configured; live generation needs --provider pixellab. Omit --live for the dry-run plan.')
    if a.command in ('plan', 'generate'):
        result = plan(a.hero, a.route)
    elif a.command == 'validate':
        split = lambda v: v.split(',') if v else None  # noqa: E731
        try:
            rep = run_validate(a.manifest, directions=split(a.directions), actions=split(a.actions))[0]
        except ValueError as e:
            p.error(str(e))
        result = rep.as_dict('validate')
    elif a.command == 'validate-props':
        result = run_validate_props(a.manifest)
    elif a.command == 'pack':
        result = run_pack(a.manifest, a.out)
    elif a.command == 'install':
        try:
            result = run_install(a.hero.split(',') if a.hero else None, a.check)
        except ValueError as e:
            p.error(str(e))
    else:
        result = run_synth(a.out, a.hero, a.route)
    print(json.dumps(result, indent=2, ensure_ascii=True))
    return 0 if result.get('ok', True) else 1


if __name__ == '__main__':
    sys.exit(main())

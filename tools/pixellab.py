"""PixelLab character sprite generator (KES-C-22; profile art/pixellab.json; rules: project memory
art/character-sprites, docs/06). Called directly or through `tools/assets.py generate --provider pixellab`.

Dry-run by default: no network, no credentials, provider_requests 0.
  plan    [--hero <id>|all]            call list and estimated USD (offline; the spend limit is read at --live)
  run     --hero <id> [--live]         base sprite -> 8 rotations -> 5 actions x 8 directions; normalise
                                       (strip shadow, whole-row anchor, per-frame foot alignment where the
                                       row drifts), validate the full contract, content retries; resumable
  trial   --hero <id> --rows run.S,... skeleton-animation experiment: estimate-skeleton + animate-with-
          [--live]                     skeleton-v3 (written motion, then the same motion with the feet pinned)
                                       on the hero's rotations; foot drift compared with the text rows
  normalize --hero <id>                rebuild frames / manifest / validate from raw output (offline)
  cache   --hero <id>                  copy the accepted originals, frames and reports into art/source/pixellab
                                       with hashes.json (offline)
  verify  [--hero <id>|all]            re-hash the cache and match every raw original with the ledger (offline)
  report                               calls, retries, cost and time per hero from the ledger (offline)
  apicheck                             fetch the public OpenAPI spec (no token, nothing generated) and confirm
                                       every endpoint and request field this tool sends exists
--live reads the token only from the file named by PIXELLAB_API_KEY_FILE, else ~/.config/kestrel/pixellab-api-key
(profile key_file_env / key_file_default). Never from a plain environment variable (memory art/character-sprites
rule 5). The token goes only into the Authorization header of requests to api_hosts; it is never written,
printed or put in the ledger, and error text is redacted before it is stored. Only the source kind is recorded.
--live also needs --card KES-C-<n>: the card the calls are booked to (no owner-approved cap is registered).
Every attempt (failures and credit stops too) is appended to the ledger (default art/source/pixellab/ledger.json)
with card, prompt, seed, endpoint, spec hash, request / input / output hashes, usage and cost. The spend limit is
the account (KES-C-76): GET /balance (credit + subscription generations) when the session opens, minus
stop_margin_usd. A call is refused with 额度不足 / low credit when this session's spending + in-flight ceilings +
its own ceiling would pass it. The tool never tops up or changes the subscription.
"""
import argparse
import base64
import hashlib
import json
import os
import re
import shutil
import sys
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timezone
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import assets  # noqa: E402
import pngio  # noqa: E402

ROOT = assets.ROOT
PROFILE_PATH = ROOT / 'art/pixellab.json'
DEFAULT_OUT = ROOT / 'art/work/pixellab'
CACHE_ROOT = ROOT / 'art/source/pixellab'
DIR_NAMES = {'S': 'south', 'SW': 'south-west', 'W': 'west', 'NW': 'north-west',
             'N': 'north', 'NE': 'north-east', 'E': 'east', 'SE': 'south-east'}
ANKLES = ('LEFT LEG', 'RIGHT LEG')       # PixelLab's 18-joint names: *_ARM is the wrist, *_LEG the ankle


class BudgetStop(RuntimeError):
    pass


class CallFailed(RuntimeError):
    def __init__(self, message, usage=None):
        super().__init__(message)
        self.usage = usage


def load_profile(path=PROFILE_PATH):
    return json.loads(Path(path).read_text(encoding='utf-8'))


def now():
    return datetime.now(timezone.utc).strftime('%Y-%m-%dT%H:%M:%SZ')


def sha(data):
    return hashlib.sha256(data).hexdigest()


def canonical(obj):
    return json.dumps(obj, sort_keys=True, separators=(',', ':'), ensure_ascii=True).encode()


def strip_images(obj):
    """Request body for the ledger: image payloads replaced by their hash."""
    if isinstance(obj, dict):
        if 'base64' in obj and isinstance(obj['base64'], str):
            return {'base64_sha256': sha(base64.b64decode(obj['base64'])), 'type': obj.get('type', 'base64')}
        return {k: strip_images(v) for k, v in obj.items()}
    if isinstance(obj, list):
        return [strip_images(v) for v in obj]
    return obj


def b64img(png):
    return {'type': 'base64', 'base64': base64.b64encode(png).decode(), 'format': 'png'}


def write_json(path, obj):
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(obj, indent=1, ensure_ascii=False) + '\n', encoding='utf-8')


# ---------------------------------------------------------------- ledger + account limit
def available_usd(p, bal):
    """Account credit plus subscription generations at usd_per_generation (GET /balance numbers); None unread."""
    credit = bal.get('credits_usd') if isinstance(bal, dict) else None
    sub = (bal or {}).get('subscription') or {}
    gens = sub.get('generations') if isinstance(sub.get('generations'), (int, float)) else 0
    if not isinstance(credit, (int, float)):
        return None
    return round(credit + gens * p['usd_per_generation'], 4)


def low_credit(left, need, detail='', what=''):
    """The 额度不足 stop text: service, what is left and what is needed; nothing is topped up."""
    have = '读不到 / unknown' if left is None else f'${left:.4f}'
    return (f'额度不足 / low credit: PixelLab 剩余 {have}{detail}，本次所需 ${need:.4f}{what}；已在调用前停下，'
            '不充值、不改订阅，请报 PM 转所有者')


def card_of(entry, doc):
    """The card an attempt was booked to; entries from before KES-C-76 carry none and belong to the ledger's card."""
    return entry.get('card') or doc.get('card')


def spent_by_card(doc):
    out = {}
    for e in doc.get('entries', []):
        c = card_of(e, doc)
        out[c] = round(out.get(c, 0) + (e.get('cost_usd') or 0), 6)
    return dict(sorted(out.items(), key=lambda kv: str(kv[0])))


class Ledger:
    """Append-only call log, entries tagged with the card that paid for them. Thread-safe; in-flight calls
    reserve their ceiling so parallel calls cannot jointly pass what the account has left (KES-C-76)."""

    def __init__(self, path, profile):
        self.path = Path(path)
        self.profile = profile
        self.lock = threading.RLock()
        self.reserved = 0.0
        self.account = None          # USD on the account when the session opened (GET /balance); None = not read
        self.session_spent = 0.0     # booked since then, so not yet out of that balance
        self.data = json.loads(self.path.read_text()) if self.path.is_file() else {
            'schema': 2, 'provider': profile['provider'], 'stop_margin_usd': profile['stop_margin_usd'], 'entries': []}

    @property
    def entries(self):
        return self.data['entries']

    def spent(self):
        return round(sum(e.get('cost_usd') or 0 for e in self.entries), 6)

    def open_account(self, bal):
        """Spend limit for this session from a GET /balance answer. Returns the available USD (None unread)."""
        with self.lock:
            self.account = available_usd(self.profile, bal)
            self.session_spent = 0.0
        return self.account

    def left(self):
        """USD this session may still commit: account - spent since it opened - stop_margin_usd; None unread."""
        if self.account is None:
            return None
        return round(self.account - self.session_spent - self.profile['stop_margin_usd'], 6)

    def ceiling_usd(self, model):
        return self.profile['ceiling_generations'][model] * self.profile['usd_per_generation']

    def reserve(self, model):
        need = self.ceiling_usd(model)
        with self.lock:
            left = self.left()
            if left is None or self.reserved + need > left:
                detail = '（账户余额读不到 / GET /balance unread）' if left is None else (
                    f'（账户 ${self.account:.4f} − 本次运行已花 ${self.session_spent:.4f} − 进行中 ${self.reserved:.4f}'
                    f' − 留底 ${self.profile["stop_margin_usd"]}）')
                raise BudgetStop(low_credit(None if left is None else left - self.reserved, need, detail,
                                            f'（{model} 上限）'))
            self.reserved += need
        return need

    def release(self, need):
        with self.lock:
            self.reserved = max(0.0, self.reserved - need)

    def cost(self, usage, model):
        """USD for one attempt from the provider's usage object; ceiling estimate when it is missing."""
        if isinstance(usage, dict):
            if usage.get('type') == 'usd' and isinstance(usage.get('usd'), (int, float)):
                return round(usage['usd'], 6), 'usage.usd'
            if isinstance(usage.get('generations'), (int, float)):
                return round(usage['generations'] * self.profile['usd_per_generation'], 6), 'usage.generations*usd_per_generation'
        return round(self.ceiling_usd(model), 6), 'ceiling_estimate'

    def add(self, entry):
        """Append one attempt; its id (<hero>-<n>) is assigned here, under the lock."""
        with self.lock:
            entry['id'] = f"{entry['hero']}-{len(self.entries) + 1:04d}"
            self.entries.append(entry)
            self.session_spent = round(self.session_spent + (entry.get('cost_usd') or 0), 6)
            self.save()

    def save(self):
        with self.lock:
            self.path.parent.mkdir(parents=True, exist_ok=True)
            self.data['spent_usd'] = self.spent()
            self.data['spent_by_card'] = spent_by_card(self.data)
            tmp = self.path.with_suffix('.tmp')
            tmp.write_text(json.dumps(self.data, indent=1, ensure_ascii=False) + '\n', encoding='utf-8')
            tmp.replace(self.path)


# ---------------------------------------------------------------- http
def urllib_transport(method, url, headers, body, timeout):
    req = urllib.request.Request(url, data=body, method=method, headers=headers)
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:
            return r.status, r.read()
    except urllib.error.HTTPError as e:
        return e.code, e.read()


class Api:
    """Thin PixelLab v2 client. The token lives only in this object and in request headers."""

    def __init__(self, profile, ledger, key, transport=urllib_transport, sleep=time.sleep, clock=time.monotonic):
        self.p = profile
        self.ledger = ledger
        self._key = key
        self.transport = transport
        self.sleep = sleep
        self.clock = clock
        self.requests = 0
        self.lock = threading.Lock()
        self.spec_sha256 = profile.get('api_doc_sha256')   # replaced by the live spec hash before spending

    def redact(self, text):
        text = str(text)
        if self._key:
            text = text.replace(self._key, '***')
        return re.sub(r'(?i)bearer\s+[A-Za-z0-9._\-]+', 'Bearer ***', text)[:500]

    def _http(self, method, path_or_url, body=None):
        url = path_or_url if path_or_url.startswith('https://') else self.p['api_base'] + path_or_url
        host = urllib.parse.urlsplit(url).hostname
        headers = {'Accept': 'application/json', 'User-Agent': 'kestrel-sprites/2'}
        if host in self.p['api_hosts']:
            headers['Authorization'] = 'Bearer ' + self._key
        elif host not in self.p['download_hosts']:
            raise CallFailed(f'refusing request to unlisted host {host}')
        data = None
        if body is not None:
            data = json.dumps(body).encode()
            headers['Content-Type'] = 'application/json'
        with self.lock:
            self.requests += 1
        try:
            return self.transport(method, url, headers, data, self.p['http']['timeout_s'])
        except OSError as e:                # URLError, timeouts, resets
            return None, self.redact(e).encode()

    def _json(self, method, path, body=None):
        status, raw = self._http(method, path, body)
        try:
            doc = json.loads(raw) if raw else None
        except ValueError:
            doc = None
        return status, doc, raw

    def download(self, url):
        status, raw = self._http('GET', url)
        if status != 200:
            raise CallFailed(f'download {urllib.parse.urlsplit(url).hostname} HTTP {status}')
        return raw

    def images(self, obj):
        """PNG bytes from base64 image objects or download URLs anywhere under obj['images'] / obj['image']."""
        out = []
        if isinstance(obj, dict):
            if isinstance(obj.get('base64'), str):
                return [base64.b64decode(obj['base64'])]
            if isinstance(obj.get('url'), str):
                return [self.download(obj['url'])]
            for k in ('image', 'images'):
                if k in obj:
                    out += self.images(obj[k])
        elif isinstance(obj, list):
            for v in obj:
                out += self.images(v)
        elif isinstance(obj, str) and obj.startswith('https://'):
            out.append(self.download(obj))
        return out

    def call(self, model, body, meta, want='images'):
        """POST /<model>; poll the background job when one is returned; retry transport, 429/5xx and
        failed jobs up to http.max_attempts. Every attempt is a ledger entry (profile ledger_tags added).
        Returns (pngs, result, entry); want='keypoints' accepts a result without images; want='result'
        returns the job result as is (the caller downloads files and records their hashes)."""
        input_hashes = list(_find_hashes(strip_images(body)))
        req_hash = sha(canonical(strip_images(body)))
        last_err = None
        for attempt in range(1, self.p['http']['max_attempts'] + 1):
            entry = dict(self.p.get('ledger_tags') or {}, **meta)
            entry.update(id=None, card=self.p.get('run_card'), attempt=attempt, endpoint='POST /v2/' + model, model=model,
                         api_spec_sha256=self.spec_sha256, request=strip_images(body), request_sha256=req_hash,
                         input_sha256=input_hashes, started_at=now(), status='started', output_sha256=[],
                         usage=None, cost_usd=0, cost_basis=None, http_status=None, job_id=None)
            try:
                need = self.ledger.reserve(model)
            except BudgetStop as e:
                entry.update(status='budget_stop', error=str(e))
                self.ledger.add(entry)
                raise
            t0 = self.clock()
            usage = None
            submitted = False
            try:
                status, doc, raw = self._json('POST', '/' + model, body)
                entry['http_status'] = status
                if status is None or status == 429 or status >= 500:
                    raise CallFailed(f'HTTP {status}: {self.redact(raw[:300])}')
                if not 200 <= status < 300 or not isinstance(doc, dict):      # /vfx answers 202
                    entry.update(status='http_error', error=f'HTTP {status}: {self.redact(raw[:300])}')
                    entry['cost_usd'], entry['cost_basis'] = 0, 'not_charged_4xx'
                    entry['elapsed_s'] = round(self.clock() - t0, 2)
                    self.ledger.add(entry)
                    raise CallFailed(entry['error'])
                submitted = True
                usage = doc.get('usage')
                result = doc
                if doc.get('background_job_id'):
                    entry['job_id'] = doc['background_job_id']
                    result, job_usage, waited = self._poll(doc['background_job_id'])
                    usage = job_usage or usage
                    entry['wait_s'] = waited
                pngs = self.images(result) if want == 'images' else []
                if want == 'images' and not pngs:
                    raise CallFailed('completed without images: keys ' + ','.join(sorted(result or {})))
                if want == 'keypoints' and not (isinstance(result, dict) and result.get('keypoints')):
                    raise CallFailed('completed without keypoints: keys ' + ','.join(sorted(result or {})))
                entry['output_sha256'] = [sha(b) for b in pngs]
                if isinstance(result, dict) and result.get('keypoints') is not None:
                    entry['output_keypoints_sha256'] = sha(canonical(result['keypoints']))
                entry['status'] = 'ok'
                entry['usage'] = usage
                entry['cost_usd'], entry['cost_basis'] = self.ledger.cost(usage, model)
                entry['elapsed_s'] = round(self.clock() - t0, 2)
                entry['response_keys'] = sorted(result) if isinstance(result, dict) else None
                self.ledger.add(entry)
                return pngs, result, entry
            except CallFailed as e:
                if entry['status'] == 'http_error':
                    raise
                last_err = self.redact(e)
                usage = e.usage or usage
                entry.update(status='failed', error=last_err, usage=usage, elapsed_s=round(self.clock() - t0, 2))
                # nothing was accepted on 429/5xx/transport errors; an accepted job that fails may still be
                # charged, so count its usage if reported, else the ceiling
                if not submitted:
                    entry['cost_usd'], entry['cost_basis'] = 0, 'not_submitted'
                elif usage:
                    entry['cost_usd'], entry['cost_basis'] = self.ledger.cost(usage, model)
                else:
                    entry['cost_usd'], entry['cost_basis'] = round(self.ledger.ceiling_usd(model), 6), 'ceiling_estimate_failed'
                self.ledger.add(entry)
                if attempt < self.p['http']['max_attempts']:
                    self.sleep(self.p['http']['retry_wait_s'])
            finally:
                self.ledger.release(need)
        raise CallFailed(f'{model} failed after {self.p["http"]["max_attempts"]} attempts: {last_err}')

    def _poll(self, job_id):
        t0 = self.clock()
        while True:
            status, doc, raw = self._json('GET', '/background-jobs/' + job_id)
            if status == 200 and isinstance(doc, dict):
                st = doc.get('status')
                if st == 'completed':
                    return doc.get('last_response') or {}, doc.get('usage'), round(self.clock() - t0, 2)
                if st == 'failed':
                    detail = (doc.get('last_response') or {}).get('detail') if isinstance(doc.get('last_response'), dict) else None
                    raise CallFailed(f'job {job_id} failed: {self.redact(detail)}', doc.get('usage'))
            elif status is not None and status not in (429,) and status < 500:
                raise CallFailed(f'job {job_id} poll HTTP {status}: {self.redact(raw[:300])}')
            if self.clock() - t0 > self.p['poll']['timeout_s']:
                self._json('DELETE', '/background-jobs/' + job_id)
                raise CallFailed(f'job {job_id} timed out after {self.p["poll"]["timeout_s"]} s (cancel sent)')
            self.sleep(self.p['poll']['interval_s'])

    def balance(self):
        """GET /balance (free). Returned numbers only; failures are recorded, not fatal."""
        status, doc, _ = self._json('GET', '/balance')
        if status == 200 and isinstance(doc, dict):
            return {'credits_usd': (doc.get('credits') or {}).get('usd'),
                    'subscription': {k: (doc.get('subscription') or {}).get(k)
                                     for k in ('status', 'plan', 'generations', 'total')}}
        return {'error': f'HTTP {status}'}


def _find_hashes(obj):
    if isinstance(obj, dict):
        if 'base64_sha256' in obj:
            yield obj['base64_sha256']
        for v in obj.values():
            yield from _find_hashes(v)
    elif isinstance(obj, list):
        for v in obj:
            yield from _find_hashes(v)


# ---------------------------------------------------------------- requests
def action_prompt(p, hero, action, d):
    h = p['heroes'][hero]
    return p['actions'][action]['prompt'].format(facing=p['direction_words'][d], hold=h['hold'],
                                                 attack=h.get('attack', ''), guard=h.get('guard', ''),
                                                 cast=h.get('cast', ''))


def action_keys(p):
    return [f'{a}.{d}' for a in p['actions'] for d in p['directions']]


def slot(p, key):
    """Stable seed slot of one animation row: 2 + its index in actions x directions order."""
    return 2 + action_keys(p).index(key)


def seed_for(p, hero, n, attempt=0):
    return p['heroes'][hero]['seed'] + n + 100 * attempt


def frame_count(p, action):
    return assets.action_spec(action)['frames']


def animator(p, action):
    return p['animator'].get(action, p['animator']['default'])


def base_body(p, hero):
    w, h = p['image_size']
    return {'description': p['heroes'][hero]['base'], 'image_size': {'width': w, 'height': h},
            'no_background': True, 'view': p['view'], 'direction': DIR_NAMES[p.get('base_dir', 'S')],
            'outline': p['outline'], 'detail': p['detail'], 'seed': seed_for(p, hero, 0)}


def rotations_body(p, hero, base_png):
    return {'first_frame': b64img(base_png), 'first_frame_direction': 'south',
            'description': p['heroes'][hero]['base'], 'no_background': True, 'seed': seed_for(p, hero, 1)}


def text_body(p, hero, key, first_png, attempt=0):
    action, d = key.split('.')
    return {'first_frame': b64img(first_png), 'action': action_prompt(p, hero, action, d),
            'frame_count': frame_count(p, action), 'no_background': True,
            'seed': seed_for(p, hero, slot(p, key), attempt)}


def estimate_body(first_png):
    return {'image': b64img(first_png)}


def skeleton_body(p, hero, key, first_png, first_kp, attempt=0, keypoints=None):
    action, d = key.split('.')
    body = {'description': p['heroes'][hero]['look'], 'action': p['skeleton']['labels'].get(action, action),
            'direction': DIR_NAMES[d], 'view': p['view'], 'first_frame': b64img(first_png),
            'first_frame_keypoints': first_kp, 'template_id': p['skeleton']['template_id'],
            'seed': seed_for(p, hero, slot(p, key), attempt) + p['skeleton']['seed_offset'], 'no_background': True}
    if keypoints is None:
        body['write_motion_frames'] = frame_count(p, action)
    else:
        body['keypoints'] = keypoints
    return body


def clean_keypoints(kps):
    """Keypoint-Output -> Keypoint-Input: x/y clamped to 0-1, integer z_index, no extra fields."""
    out = []
    for k in kps:
        out.append({'label': k['label'], 'x': round(min(1.0, max(0.0, float(k['x']))), 4),
                    'y': round(min(1.0, max(0.0, float(k['y']))), 4), 'z_index': int(round(k.get('z_index') or 0))})
    return out


def pin_feet(first_kp, frames_kp):
    """Translate every skeleton so its ankles keep the first frame's ground point: lowest ankle y and mean
    ankle x. Limb motion is unchanged; only whole-skeleton drift is removed. Returns (skeletons, shifts)."""
    def ankles(kps):
        return [k for k in kps if k['label'] in ANKLES]
    ref = ankles(first_kp)
    if len(ref) != 2:
        raise ValueError('first frame skeleton has no two ankles')
    tx, ty = sum(k['x'] for k in ref) / 2, max(k['y'] for k in ref)
    out, shifts = [], []
    for kps in frames_kp:
        a = ankles(kps)
        if len(a) != 2:
            raise ValueError('frame skeleton has no two ankles')
        dx, dy = tx - sum(k['x'] for k in a) / 2, ty - max(k['y'] for k in a)
        shifts.append([round(dx, 4), round(dy, 4)])
        out.append(clean_keypoints([dict(k, x=k['x'] + dx, y=k['y'] + dy) for k in kps]))
    return out, shifts


SPEND_LIMIT = ('account balance read at --live (GET /balance: credit + subscription generations) minus stop_margin_usd; '
               'no per-card cap (KES-C-76)')


def plan(p, heroes, ledger=None):
    calls = []
    for hero in heroes:
        calls.append({'hero': hero, 'step': 'base', 'model': 'create-image-pixen', 'prompt': p['heroes'][hero]['base'],
                      'seed': seed_for(p, hero, 0)})
        calls.append({'hero': hero, 'step': 'rotations', 'model': 'generate-8-rotations-v3', 'seed': seed_for(p, hero, 1)})
        for key in action_keys(p):
            action, d = key.split('.')
            kind = animator(p, action)
            if kind == 'text':
                calls.append({'hero': hero, 'step': 'animate', 'action': action, 'dir': d, 'model': 'animate-with-text-v3',
                              'prompt': action_prompt(p, hero, action, d), 'seed': seed_for(p, hero, slot(p, key))})
            else:
                calls.append({'hero': hero, 'step': 'skeleton_estimate', 'action': action, 'dir': d, 'model': 'estimate-skeleton'})
                for v in ['written'] + (['pinned'] if kind == 'skeleton_pinned' else []):
                    calls.append({'hero': hero, 'step': 'animate', 'variant': v, 'action': action, 'dir': d,
                                  'model': 'animate-with-skeleton-v3', 'seed': seed_for(p, hero, slot(p, key))})
    for c in calls:
        c['typical_usd'] = p['typical_usd'][c['model']]
        c['ceiling_usd'] = round(p['ceiling_generations'][c['model']] * p['usd_per_generation'], 4)
    typical = sum(c['typical_usd'] for c in calls)
    anim = sum(c['typical_usd'] for c in calls if c['step'] == 'animate')
    expected = typical + p['expected_retry_share'] * anim
    return {'mode': 'dry_run', 'provider_requests': 0, 'heroes': heroes, 'first_pass_calls': len(calls),
            'typical_usd_first_pass': round(typical, 4), 'expected_usd_with_retries': round(expected, 4),
            'spent_usd': ledger.spent() if ledger else 0, 'spend_limit': SPEND_LIMIT,
            'stop_margin_usd': p['stop_margin_usd'], 'calls': calls}


# ---------------------------------------------------------------- fixed palette (KES-C-36 old-school pixel art)
def hex_rgb(c):
    c = c.lstrip('#')
    return tuple(int(c[i:i + 2], 16) for i in (0, 2, 4))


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


# ---------------------------------------------------------------- normalise to the asset contract
def to_canvas(src, dx, dy, w, h):
    sw, sh, px = src
    out = bytearray(w * h * 4)
    clipped = 0
    for y in range(sh):
        for x in range(sw):
            o = (y * sw + x) * 4
            if not px[o + 3]:
                continue
            tx, ty = x + dx, y + dy
            if 0 <= tx < w and 0 <= ty < h:
                t = (ty * w + tx) * 4
                out[t:t + 4] = px[o:o + 4]
            else:
                clipped += 1
    return out, clipped


def _foot(w, h, px):
    foot = assets.CONTRACT['checks']['foot']
    return assets.foot_point(w, h, px, foot['alpha_min'], max(1, round(foot['band_px'] * w / 96)))


def drift(points):
    """(dx_max, dy_max) of foot points from their median, as validate measures it."""
    points = [q for q in points if q]
    if not points:
        return None
    mx, mg = assets._median([q[0] for q in points]), assets._median([q[1] for q in points])
    return [round(max(abs(q[0] - mx) for q in points), 2), round(max(abs(q[1] - mg) for q in points), 2)]


def normalize_row(frames, w, h, anchor, frame_align=False):
    """Shift a whole direction row so its median foot point lands on the contract anchor (no scaling).
    With frame_align each frame is then shifted on its own onto the anchor (memory rule 2: 逐帧对齐),
    which hides foot drift rather than fixing the motion; both drifts are returned for the report."""
    tol = assets.CONTRACT['checks']['foot']['tolerance_px'] * w / 96
    # measure on the contract canvas (centred first), as validate does: the foot band scales with size
    cx, cy = (w - frames[0][0]) // 2 if frames else 0, (h - frames[0][1]) // 2 if frames else 0
    good = [q for q in (_foot(w, h, to_canvas(f, cx, cy, w, h)[0]) for f in frames) if q]
    if good:
        mx = assets._median([q[0] for q in good])
        mg = assets._median([q[1] for q in good])
        dx, dy = cx + round(anchor[0] * w - mx), cy + round(anchor[1] * h - mg)
    else:
        dx = dy = 0
    rows = [to_canvas(f, int(dx), int(dy), w, h) for f in frames]
    out = [px for px, _ in rows]
    row_pts = [_foot(w, h, px) for px in out]
    before = drift(row_pts)
    info = {'shift_px': [int(dx), int(dy)], 'source_px': sorted({(f[0], f[1]) for f in frames}),
            'drift_row_px': before, 'align': 'row'}
    clipped = sum(c for _, c in rows)
    if frame_align and before and max(before) > tol:
        shifts, aligned, clipped = [], [], 0
        for f, q in zip(frames, row_pts):     # measured on the contract canvas, as validate does
            fx, fy = (0, 0) if q is None else (round(anchor[0] * w - q[0]), round(anchor[1] * h - q[1]))
            px, c = to_canvas(f, int(dx + fx), int(dy + fy), w, h)
            aligned.append(px)
            shifts.append([int(dx + fx), int(dy + fy)])
            clipped += c
        out = aligned
        info.update(align='frame', frame_shift_px=shifts)
    info['drift_final_px'] = drift([_foot(w, h, px) for px in out])
    info['clipped_px'] = clipped
    return out, info


def auto_shield_colors(p, hero, base_png):
    cfg = p['heroes'][hero]['shield']
    a = cfg['auto']
    w, h, px = pngio.decode_any(base_png)
    sh = assets.CONTRACT['checks']['shield']
    side = assets.hand_side('S', sh['hand'])
    n, cx, bx = assets.key_centroid(w, h, px, [], 0, sh['alpha_min'])
    far, total = Counter(), Counter()
    for o in range(0, w * h * 4, 4):
        if px[o + 3] < sh['alpha_min'] or max(px[o:o + 3]) < a['ignore_dark_below']:
            continue
        c = tuple(px[o:o + 3])
        total[c] += 1
        if ((o // 4) % w + 0.5 - bx) * side >= a['min_dx_px'] * w / 96:
            far[c] += 1
    # a colour that also covers the body (cloak, outline) would pull the key towards the centre
    keep = [c for c, n in far.most_common() if n / total[c] >= a['min_share']]
    return [list(c) for c in keep[:a['top_colors']]]


def strip_shadow(frame, cfg):
    """Remove a baked flat ground shadow: the dominant low-saturation colour of the lowest rows, only in
    the lower part of the sprite. Returns (frame, removed_px, colour or None)."""
    w, h, px = frame
    rows = assets._opaque_rows(w, h, px, 1)
    if not cfg or not rows:
        return frame, 0, None
    band = Counter()
    for y in rows[-cfg['band_rows']:]:
        for x in range(w):
            o = (y * w + x) * 4
            if px[o + 3] and max(px[o:o + 3]) >= cfg['min_value']:     # skip outline and dark boots
                band[tuple(px[o:o + 3])] += 1
    if not band:
        return frame, 0, None
    color, n = band.most_common(1)[0]
    if max(color) - min(color) > cfg['max_spread'] or n < cfg['min_share'] * sum(band.values()):
        return frame, 0, None
    top = rows[0] + (rows[-1] - rows[0]) * (1 - cfg['lower_fraction'])
    out = bytearray(px)
    removed = 0
    for y in range(int(top), h):
        for x in range(w):
            o = (y * w + x) * 4
            if out[o + 3] and tuple(out[o:o + 3]) == color:
                out[o:o + 4] = b'\0\0\0\0'
                removed += 1
    return (w, h, out), removed, list(color)


def load_frames(raw_dir, want):
    """Decoded frames of one raw attempt; a returned leading reference frame (want + 1) is dropped."""
    files = sorted(Path(raw_dir).glob('frame_*.png'))
    frames = [pngio.decode_any(f.read_bytes()) for f in files]
    dropped = None
    if len(frames) == want + 1:
        dropped, frames = 'first (reference frame returned with the animation)', frames[1:]
    return frames, len(files), dropped


def source_edge(frame):
    """Opaque pixels on the border of a raw provider frame: the generator itself may have cut the sprite
    there (validate only sees the normalised frame, where such a frame need not touch the border)."""
    w, h, px = frame
    return sum(1 for y in range(h) for x in range(w)
               if (x in (0, w - 1) or y in (0, h - 1)) and px[(y * w + x) * 4 + 3])


def prepare_row(p, frames, action):
    w, h = assets.CONTRACT['routes'][p['route']]['content_px']
    edges = [source_edge(f) for f in frames]
    if p.get('palette'):                     # KES-C-36: alpha cut to 0/255, every pixel on the fixed palette
        pal = Palette(p['palette'])
        frames = [clean(f, pal, p['alpha_cut'])[0] for f in frames]
    shadow = [strip_shadow(f, p.get('strip_shadow')) for f in frames]
    frames = [f for f, _, _ in shadow]
    fa = p['frame_align']
    pxs, info = normalize_row(frames, w, h, assets.route_anchor(p['route']),
                              frame_align=fa['enabled'] and action in fa['actions'])
    info.update(source_edge_frames=[i + 1 for i, e in enumerate(edges) if e], source_edge_px=sum(edges),
                shadow_removed_px=sum(n for _, n, _ in shadow),
                shadow_colors=sorted({tuple(c) for _, _, c in shadow if c}))
    return pxs, info


def normalize(p, hero, out, ledger_path, shield_colors=None, sheets=False):
    """raw/ (chosen attempt per row in picks.json) -> frames/ + manifest.json + validate.json (+ sheets/)."""
    hero_dir = Path(out) / hero
    raw = hero_dir / 'raw'
    picks = json.loads((hero_dir / 'picks.json').read_text())
    w, h = assets.CONTRACT['routes'][p['route']]['content_px']
    anchor = assets.route_anchor(p['route'])
    frames_dir = hero_dir / 'frames'
    frames_dir.mkdir(parents=True, exist_ok=True)
    for old in frames_dir.glob('*.png'):
        old.unlink()
    ledger = json.loads(Path(ledger_path).read_text())['entries'] if Path(ledger_path).is_file() else []
    by_id = {e['id']: e for e in ledger}
    example = assets.load_json('art/manifest.example.json')
    directions = [d for d in p['directions'] if any(f'{a}.{d}' in picks for a in p['actions'])]
    actions = [a for a in p['actions'] if any(f'{a}.{d}' in picks for d in p['directions'])]
    assets_out, norm_log = [], {}
    for action in actions:
        spec = assets.action_spec(action)
        rows = []
        attempts, cost, prompts, seeds, ins, outs, specs, gens = [], 0.0, set(), [], [], [], set(), set()
        for d in directions:
            pick = picks.get(f'{action}.{d}')
            names = []
            if pick:
                frames, returned, dropped = load_frames(raw / pick['dir'], spec['frames'])
                pxs, info = prepare_row(p, frames, action)
                info.update(returned=returned, dropped=dropped, attempt_dir=pick['dir'], animator=pick.get('animator', 'text'))
                norm_log[f'{action}.{d}'] = info
                for k, px in enumerate(pxs):
                    name = assets.CONTRACT['frame_name'].format(action=action, dir=d, n=k + 1)
                    pngio.write_rgba(frames_dir / name, w, h, px)
                    names.append(name)
                for eid in pick['ledger_ids']:
                    e = by_id.get(eid, {})
                    attempts.append(eid)
                    cost += e.get('cost_usd') or 0
                    if e.get('status') == 'ok':
                        req = e['request']
                        prompts.add(req.get('action'))
                        seeds.append(req.get('seed'))
                        ins += e.get('input_sha256', [])
                        specs.add(e.get('api_spec_sha256'))
                        outs += e.get('output_sha256', [])
                        gens.add('pixellab /v2/' + e['model'])
            rows.append({'dir': d, 'frames': names})
        asset = {k: example[k] for k in ('reference', 'review')}
        asset.update(asset_id=f'{p.get("asset_kind", "hero")}.{hero}.{action}.{p["route"]}.{p["version"]}',
                     action=action, stage='generated',
                     source_brief=p.get('brief_ref', 'art/pixellab.json#heroes.') + hero, frame_count_per_view=spec['frames'],
                     fps=spec['fps'], loop=spec['loop'], contact_frame=spec.get('contact_frame'),
                     generator=sorted(gens) or None,
                     version='openapi sha256 ' + ','.join(sorted(x for x in specs if x)) if specs else None,
                     seed=seeds, prompt=sorted(x for x in prompts if x), input_hash=ins, output_hash=outs,
                     attempts=attempts, actual_cost=round(cost, 6),
                     rights_record=p['rights_record'], rows=rows)
        assets_out.append(asset)
    manifest = {'schema': 1, 'hero': hero, 'route': p['route'], 'directions': directions,
                'generated_px': p['image_size'], 'content_px': [w, h], 'padding_px': assets.CONTRACT['padding_px'],
                'anchor': anchor, 'frames_root': 'frames', 'normalize': norm_log, 'assets': assets_out}
    if p.get('palette'):                     # validate then checks every pixel against it
        manifest['palette'] = {'name': p.get('palette_name'), 'colors': p['palette'], 'alpha_cut': p['alpha_cut']}
    sh = p['heroes'][hero].get('shield')
    if sh and shield_colors:
        manifest['shield'] = {'colors': shield_colors, 'tolerance': sh['tolerance'], 'picked': 'command line (manual)'}
    elif sh:
        colors = sh['colors']
        if colors == 'auto' and (raw / 'base' / 'frame_01.png').is_file():
            colors = auto_shield_colors(p, hero, (raw / 'base' / 'frame_01.png').read_bytes())
            manifest['shield'] = {'colors': colors, 'tolerance': sh['tolerance'], 'picked': 'auto from base S sprite'}
        elif isinstance(colors, list):
            manifest['shield'] = {'colors': colors, 'tolerance': sh['tolerance'], 'picked': 'profile (manual)'}
    mpath = hero_dir / 'manifest.json'
    write_json(mpath, manifest)
    full = directions == assets.CONTRACT['directions'] and actions == list(assets.CONTRACT['actions'])
    rep = assets.run_validate(mpath, directions=None if full else directions or None,
                              actions=None if full else actions or None)[0]
    result = rep.as_dict('validate')
    write_json(hero_dir / 'validate.json', result)
    if sheets:
        write_sheets(manifest, hero_dir)
    return result


def write_sheets(manifest, hero_dir):
    """One contact sheet per action under <hero>/sheets/ (review copies; not cached)."""
    for a in manifest['assets']:
        sheet(manifest, [a], Path(hero_dir) / 'frames', Path(hero_dir) / 'sheets' / f'{manifest["hero"]}.{a["action"]}.png')


def row_errors(result, manifest, codes=None):
    """{'action.dir': [codes]} from a validate report, limited to `codes` when given."""
    out = {}
    for e in result['errors']:
        if codes is not None and e['code'] not in codes:
            continue
        mt = re.match(r'^assets\[(\d+)\]\.rows\[(\d+)\]', e['field'])
        if mt:
            a = manifest['assets'][int(mt.group(1))]
            key = f"{a['action']}.{a['rows'][int(mt.group(2))]['dir']}"
            out.setdefault(key, []).append(e['code'])
    return out


def sheet(manifest, assets_, frames_dir, path, scale=3):
    """Contact sheet: one line per action x direction, frames left to right, grey cell, red anchor dot."""
    w, h = manifest['content_px']
    lines = [(a, r) for a in assets_ for r in a['rows']]
    cols = max([len(r['frames']) for _, r in lines] + [1])
    cw, ch = (w + 4) * scale, (h + 4) * scale
    W, H = cols * cw, max(1, len(lines)) * ch
    out = bytearray(b'\xd8\xd8\xd8\xff' * (W * H))
    ax, ay = round(manifest['anchor'][0] * w), round(manifest['anchor'][1] * h)
    for li, (_, row) in enumerate(lines):
        for k, name in enumerate(row['frames']):
            fw, fh, px = pngio.read_rgba(Path(frames_dir) / name)
            ox, oy = k * cw + 2 * scale, li * ch + 2 * scale
            for y in range(fh):
                line = bytearray()
                for x in range(fw):
                    o = (y * fw + x) * 4
                    a = px[o + 3]
                    if x == ax and y == ay:
                        c = b'\xff\x20\x20\xff'
                    elif a:
                        c = bytes(px[o + c_] * a // 255 + 0xd8 * (255 - a) // 255 for c_ in range(3)) + b'\xff'
                    else:
                        c = b'\xf0\xf0\xf0\xff' if ((x // 8 + y // 8) % 2) else b'\xe4\xe4\xe4\xff'
                    line += c * scale
                for sy in range(scale):
                    t = ((oy + y * scale + sy) * W + ox) * 4
                    out[t:t + len(line)] = line
    Path(path).parent.mkdir(parents=True, exist_ok=True)
    pngio.write_rgba(path, W, H, out)


# ---------------------------------------------------------------- live run
def save_raw(hero_dir, tag, pngs):
    d = Path(hero_dir) / 'raw' / tag
    d.mkdir(parents=True, exist_ok=True)
    for old in d.glob('frame_*.png'):
        old.unlink()
    for i, b in enumerate(pngs):
        (d / f'frame_{i + 1:02d}.png').write_bytes(b)
    return d


def raw_pngs(hero_dir, tag):
    return [f.read_bytes() for f in sorted((Path(hero_dir) / 'raw' / tag).glob('frame_*.png'))]


class Session:
    """One live session: api + ledger + spec check + balance, shared by run and trial."""

    def __init__(self, p, out, key, transport, sleep, clock, ledger_path, key_source):
        self.p = p
        self.out = Path(out)
        self.ledger = Ledger(ledger_path, p)
        self.api = Api(p, self.ledger, key, transport, sleep, clock)
        self.transport = transport
        self.clock = clock
        self.key_source = key_source

    def preflight(self, summary):
        check = self.p.get('spec_checked')   # a caller (tools/pixelart.py full-run) checked its own requests
        if check is None:
            try:                             # free, unauthenticated: stop before spending if the API drifted
                status, spec = self.transport('GET', self.p['api_doc'], {'Accept': 'application/json'}, None,
                                              self.p['http']['timeout_s'])
                check = apicheck(self.p, spec) if status == 200 else {'ok': None, 'problems': [f'spec HTTP {status}']}
            except (OSError, ValueError) as e:
                check = {'ok': None, 'problems': [self.api.redact(e)]}
        summary['apicheck'] = check
        self.api.spec_sha256 = check.get('spec_sha256') or self.api.spec_sha256
        if check['ok'] is False:
            summary['balance_before'] = None
            return False
        summary['balance_before'] = bal = self.api.balance()
        summary['account_usd'] = self.ledger.open_account(bal)
        return True

    def finish(self, summary, t_start, path):
        summary['balance_after'] = self.api.balance()
        summary.update(finished_at=now(), elapsed_s=round(self.clock() - t_start, 2), provider_requests=self.api.requests,
                       spent_usd_run=self.ledger.session_spent, spent_usd_total=self.ledger.spent())
        write_json(path, summary)
        return summary


def ensure_base(s, hero, hero_dir, take_note):
    """Base sprite and rotations, reused from raw/ when present (resume)."""
    p, imgs = s.p, {}
    base = raw_pngs(hero_dir, 'base')
    if base:
        take_note('base', 'reused')
    else:
        pngs, _, entry = s.api.call('create-image-pixen', base_body(p, hero),
                                    {'step': 'base', 'dir': 'S', 'hero': hero, 'seed': seed_for(p, hero, 0)})
        base = pngs[:1]
        save_raw(hero_dir, 'base', base)
        take_note('base', entry['id'])
    imgs['base'] = base[0]
    if p.get('base_canvas'):                 # KES-C-36: generated a little smaller, centred on the content
        w, h, px = pngio.decode_any(base[0])  # canvas so animation has room; raw/ keeps the original
        cw, ch = p['base_canvas']
        foot = assets.foot_point(w, h, px, 1, 1)
        dy = round(assets.route_anchor(p['route'])[1] * ch) - (foot[1] if foot else h)
        imgs['base'] = pngio.encode_rgba(cw, ch, to_canvas((w, h, px), (cw - w) // 2, dy, cw, ch)[0])
    base_dir = p.get('base_dir', 'S')
    if p['directions'] == [base_dir]:         # mobs and boss: one generated facing, no rotations
        imgs['rot_' + base_dir] = imgs['base']
        return imgs
    rots = raw_pngs(hero_dir, 'rotations')
    order = p['rotation_order']
    if len(rots) == len(order):
        take_note('rotations', 'reused')
    else:
        pngs, _, entry = s.api.call('generate-8-rotations-v3', rotations_body(p, hero, imgs['base']),
                                    {'step': 'rotations', 'dir': 'S', 'hero': hero, 'seed': seed_for(p, hero, 1)})
        save_raw(hero_dir, 'rotations', pngs)
        take_note('rotations', entry['id'])
        if len(pngs) != len(order):
            raise CallFailed(f'rotations returned {len(pngs)} images, expected {len(order)}')
        rots = pngs
    for d in p['directions']:
        imgs['rot_' + d] = imgs['base'] if d == 'S' else rots[order.index(d)]
    return imgs


def skeleton_of(s, hero, hero_dir, d, first_png, extra_meta=None):
    """estimate-skeleton for one direction's rotation frame, cached in raw/skeleton_<dir>.json."""
    path = Path(hero_dir) / 'raw' / f'skeleton_{d}.json'
    if path.is_file():
        doc = json.loads(path.read_text())
        if doc.get('input_sha256') == sha(first_png):
            return doc['keypoints'], doc['ledger_id']
    _, result, entry = s.api.call('estimate-skeleton', estimate_body(first_png),
                                  dict({'step': 'skeleton_estimate', 'dir': d, 'hero': hero}, **(extra_meta or {})),
                                  want='keypoints')
    kps = clean_keypoints(result['keypoints'])
    write_json(path, {'dir': d, 'input_sha256': sha(first_png), 'ledger_id': entry['id'], 'keypoints': kps})
    return kps, entry['id']


def animate_row(s, hero, hero_dir, key, imgs, kind, attempt=0, extra_meta=None):
    """One animation row with the given animator. Returns (tag, ledger_ids, info)."""
    p = s.p
    action, d = key.split('.')
    meta = dict({'step': 'animate', 'action': action, 'dir': d, 'hero': hero,
                 'seed': seed_for(p, hero, slot(p, key), attempt), 'animator': kind}, **(extra_meta or {}))
    first = imgs['rot_' + d]
    if kind == 'text':
        pngs, _, entry = s.api.call('animate-with-text-v3', text_body(p, hero, key, first, attempt), meta)
        tag = f'{action}_{d}_a{attempt}'
        save_raw(hero_dir, tag, pngs)
        return tag, [entry['id']], {}
    kp0, est_id = skeleton_of(s, hero, hero_dir, d, first, extra_meta)
    body = skeleton_body(p, hero, key, first, kp0, attempt)
    pngs, result, entry = s.api.call('animate-with-skeleton-v3', body, dict(meta, variant='written', seed=body['seed']))
    ids = [est_id, entry['id']]
    tag = f'{action}_{d}_s{attempt}w'
    save_raw(hero_dir, tag, pngs)
    written = result.get('keypoints') if isinstance(result, dict) else None
    info = {'written_dir': tag, 'motion_label': result.get('motion_label') if isinstance(result, dict) else None}
    if written:
        write_json(Path(hero_dir) / 'raw' / tag / 'keypoints.json', {'first_frame_keypoints': kp0, 'keypoints': written})
    if kind != 'skeleton_pinned':
        return tag, ids, info
    if not written:
        info['pinned_error'] = 'written motion returned no keypoints'
        return tag, ids, info
    try:
        pinned, shifts = pin_feet(kp0, written)
    except ValueError as e:
        info['pinned_error'] = str(e)
        return tag, ids, info
    body2 = skeleton_body(p, hero, key, first, kp0, attempt, keypoints=pinned)
    pngs2, _, entry2 = s.api.call('animate-with-skeleton-v3', body2, dict(meta, variant='pinned', seed=body2['seed']))
    ids.append(entry2['id'])
    tag2 = f'{action}_{d}_s{attempt}p'
    save_raw(hero_dir, tag2, pngs2)
    write_json(Path(hero_dir) / 'raw' / tag2 / 'keypoints.json',
               {'first_frame_keypoints': kp0, 'keypoints': pinned, 'pin_shift': shifts})
    info.update(pinned_dir=tag2, pin_shift_max=[round(max(abs(x) for x, _ in shifts), 4), round(max(abs(y) for _, y in shifts), 4)])
    return tag2, ids, info


def adopt_trial(p, hero_dir, picks, keys):
    """Rows whose configured animator differs from the pick: take the matching, already paid trial variant
    (skeleton -> written, skeleton_pinned -> pinned) instead of calling again; otherwise drop the pick so the
    row is redone with the configured animator. Returns the adopted keys."""
    tpath = Path(hero_dir) / 'trial.json'
    trial = json.loads(tpath.read_text())['rows'] if tpath.is_file() else {}
    adopted = []
    for k in keys:
        kind = animator(p, k.split('.')[0])
        if k not in picks or picks[k].get('animator', 'text') == kind:
            continue
        variant = {'skeleton': 'written', 'skeleton_pinned': 'pinned', 'text': 'text'}[kind]
        rec = trial.get(k, {}).get(variant)
        if isinstance(rec, dict) and rec.get('dir') and rec.get('ledger_ids') and (Path(hero_dir) / 'raw' / rec['dir']).is_dir():
            picks[k] = {'dir': rec['dir'], 'ledger_ids': list(rec['ledger_ids']), 'animator': kind, 'from_trial': True}
            adopted.append(k)
        else:
            del picks[k]
    return adopted


def parallel(s, jobs):
    """Run (key, fn) jobs on profile concurrency; BudgetStop stops scheduling new ones.
    Returns ({key: result}, {key: error string}, budget_stop message or None)."""
    results, errors, stop = {}, {}, []
    lock = threading.Lock()

    def one(key, fn):
        if stop:
            return
        try:
            r = fn()
            with lock:
                results[key] = r
        except BudgetStop as e:
            stop.append(str(e))
        except CallFailed as e:
            with lock:
                errors[key] = s.api.redact(e)
    with ThreadPoolExecutor(max_workers=max(1, s.p['concurrency'])) as ex:
        for f in [ex.submit(one, k, fn) for k, fn in jobs]:
            f.result()
    return results, errors, (stop[0] if stop else None)


def run_live(p, hero, out, key, transport=urllib_transport, sleep=time.sleep, clock=time.monotonic, key_source=None,
             only=None, ledger_path=None, redo=None):
    """redo: rows rejected by looking (e.g. identity drift) that validate passes; each gets one new take,
    kept unless it has more validate errors than the old one. Counts as a content retry."""
    out = Path(out)
    hero_dir = out / hero
    hero_dir.mkdir(parents=True, exist_ok=True)
    ledger_path = Path(ledger_path or out / 'ledger.json')
    s = Session(p, out, key, transport, sleep, clock, ledger_path, key_source)
    t_start = clock()
    summary = {'mode': 'live', 'hero': hero, 'started_at': now(), 'key_source': key_source,
               'settings': {'image_size': p['image_size'], 'content_retries': p['content_retries'],
                            'concurrency': p['concurrency'], 'animator': p['animator'],
                            'frame_align': p['frame_align'], 'only': sorted(only) if only else None}}
    if not s.preflight(summary):
        summary['status'] = 'api_drift'
        return s.finish(summary, t_start, hero_dir / 'run.json')
    picks_path = hero_dir / 'picks.json'
    picks = json.loads(picks_path.read_text()) if picks_path.is_file() else {}
    steps_log = {}
    lock = threading.Lock()

    def save_pick(k, tag, ids, kind, info):
        with lock:
            picks[k] = dict({'dir': tag, 'ledger_ids': ids, 'animator': kind}, **({'skeleton': info} if info else {}))
            write_json(picks_path, picks)
    try:
        imgs = ensure_base(s, hero, hero_dir, steps_log.__setitem__)
        keys = [k for k in action_keys(p) if (not only or k in only)]
        summary['adopted_from_trial'] = adopt_trial(p, hero_dir, picks, keys)
        write_json(picks_path, picks)
        todo = [k for k in keys if not (k in picks and (hero_dir / 'raw' / picks[k]['dir']).is_dir())]
        summary['resumed_rows'] = len(keys) - len(todo)

        def job(k):
            kind = animator(p, k.split('.')[0])
            tag, ids, info = animate_row(s, hero, hero_dir, k, imgs, kind)
            save_pick(k, tag, ids, kind, info)
        _, errors, stop = parallel(s, [(k, (lambda k=k: job(k))) for k in todo])
        if errors:
            summary['row_errors'] = errors
        if stop:
            raise BudgetStop(stop)
        result = normalize(p, hero, out, ledger_path)
        manifest = json.loads((hero_dir / 'manifest.json').read_text())
        retries = {}
        for attempt in range(1, p['content_retries'] + 1 + (1 if redo else 0)):
            bad = {k: v for k, v in row_errors(result, manifest, p.get('retry_codes')).items() if k in picks}
            if redo and attempt == 1:            # a visual redo pass replaces the automatic one
                base_err = row_errors(result, manifest)
                bad = {k: ['visual_review'] for k in sorted(redo) if k in picks}
            if not bad:
                break

            def retry(k, attempt=attempt, bad=bad):
                kind = picks[k].get('animator', 'text')
                # numbering continues across resumed runs, so a seed is never bought twice
                with s.ledger.lock:
                    before = sum(1 for e in s.ledger.entries if e.get('hero') == hero and e.get('content_retry')
                                 and e.get('status') == 'ok' and f"{e.get('action')}.{e.get('dir')}" == k)
                n = before + 1
                tag, ids, info = animate_row(s, hero, hero_dir, k, imgs, kind, n,
                                             {'content_retry': n, 'retry_reason': bad[k]})
                return k, tag, ids, kind, info
            done, errs, stop = parallel(s, [(k, (lambda k=k: retry(k))) for k in sorted(bad)])
            for k in sorted(done):
                _, tag, ids, kind, info = done[k]
                prev = picks[k]
                trial = dict(picks, **{k: dict(prev, dir=tag, ledger_ids=prev['ledger_ids'] + ids)})
                write_json(picks_path, trial)
                res2 = normalize(p, hero, out, ledger_path)
                m2 = json.loads((hero_dir / 'manifest.json').read_text())
                if bad[k] == ['visual_review']:
                    kept = len(row_errors(res2, m2).get(k, [])) <= len(base_err.get(k, []))
                else:
                    kept = len(row_errors(res2, m2, p.get('retry_codes')).get(k, [])) < len(bad[k])
                if kept:
                    picks, result, manifest = trial, res2, m2
                else:                       # keep the earlier take but still account for this attempt
                    picks[k] = dict(prev, ledger_ids=prev['ledger_ids'] + ids)
                write_json(picks_path, picks)
                retries.setdefault(k, []).append({'attempt': attempt, 'kept': kept})
            for k, e in errs.items():
                retries.setdefault(k, []).append({'attempt': attempt, 'kept': False, 'error': e})
            result = normalize(p, hero, out, ledger_path)
            manifest = json.loads((hero_dir / 'manifest.json').read_text())
            if stop:
                raise BudgetStop(stop)
        write_sheets(manifest, hero_dir)
        summary['picked_rows_ok'] = not {k for k in row_errors(result, manifest) if k in picks}
        summary.update(status='done' if not errors else 'incomplete', validate_ok=result['ok'],
                       errors=len(result['errors']), error_codes=dict(Counter(e['code'] for e in result['errors'])),
                       content_retries=retries)
    except BudgetStop as e:
        summary.update(status='budget_stop', error=str(e))
    except CallFailed as e:
        summary.update(status='failed', error=s.api.redact(e))
    summary['steps'] = steps_log
    return s.finish(summary, t_start, hero_dir / 'run.json')


# ---------------------------------------------------------------- skeleton trial
def measure(p, raw_dir, action):
    """Foot drift of one raw attempt after the whole-row shift and after per-frame alignment."""
    frames, returned, _ = load_frames(raw_dir, frame_count(p, action))
    w, h = assets.CONTRACT['routes'][p['route']]['content_px']
    frames = [strip_shadow(f, p.get('strip_shadow'))[0] for f in frames]
    _, row = normalize_row(frames, w, h, assets.CONTRACT['anchor'])
    _, fa = normalize_row(frames, w, h, assets.CONTRACT['anchor'], frame_align=True)
    tol = assets.CONTRACT['checks']['foot']['tolerance_px'] * w / 96
    d = row['drift_row_px']
    return {'dir': Path(raw_dir).name, 'frames': len(frames), 'returned': returned,
            'drift_row_px': d, 'drift_after_frame_align_px': fa['drift_final_px'],
            'pass_without_align': bool(d) and max(d) <= tol, 'clipped_after_frame_align_px': fa['clipped_px']}


def run_trial(p, hero, out, key, rows, transport=urllib_transport, sleep=time.sleep, clock=time.monotonic,
              key_source=None, ledger_path=None):
    """Skeleton experiment on `rows` ('action.dir'): text-v3 row (from the run, or made here), skeleton
    written motion, skeleton with pinned feet. Writes <hero>/trial.json; raw under raw/trial_*."""
    out = Path(out)
    hero_dir = out / hero
    hero_dir.mkdir(parents=True, exist_ok=True)
    ledger_path = Path(ledger_path or out / 'ledger.json')
    s = Session(p, out, key, transport, sleep, clock, ledger_path, key_source)
    t_start = clock()
    summary = {'mode': 'live', 'kind': 'skeleton_trial', 'hero': hero, 'rows': rows, 'started_at': now(),
               'key_source': key_source, 'template_id': p['skeleton']['template_id']}
    if not s.preflight(summary):
        summary['status'] = 'api_drift'
        return s.finish(summary, t_start, hero_dir / 'trial_run.json')
    picks_path = hero_dir / 'picks.json'
    trial_path = hero_dir / 'trial.json'
    trial = json.loads(trial_path.read_text()) if trial_path.is_file() else {'rows': {}}
    lock = threading.Lock()
    try:
        imgs = ensure_base(s, hero, hero_dir, lambda *a: None)

        def job(k):
            action, d = k.split('.')
            rec = dict(trial['rows'].get(k, {}))
            picks = json.loads(picks_path.read_text()) if picks_path.is_file() else {}
            if picks.get(k, {}).get('animator', 'text') == 'text' and k in picks:
                rec['text'] = measure(p, hero_dir / 'raw' / picks[k]['dir'], action)
            elif 'text' not in rec:          # a production row: kept in picks so the run does not redo it
                tag, ids, _ = animate_row(s, hero, hero_dir, k, imgs, 'text')
                with lock:
                    picks = json.loads(picks_path.read_text()) if picks_path.is_file() else {}
                    picks[k] = {'dir': tag, 'ledger_ids': ids, 'animator': 'text'}
                    write_json(picks_path, picks)
                rec['text'] = dict(measure(p, hero_dir / 'raw' / tag, action), ledger_ids=ids)
            if 'pinned' not in rec:
                tag, ids, info = animate_row(s, hero, hero_dir, k, imgs, 'skeleton_pinned', extra_meta={'trial': True})
                rec['written'] = dict(measure(p, hero_dir / 'raw' / info['written_dir'], action), ledger_ids=ids[:2],
                                      motion_label=info.get('motion_label'))
                if info.get('pinned_dir'):
                    rec['pinned'] = dict(measure(p, hero_dir / 'raw' / info['pinned_dir'], action), ledger_ids=ids[2:],
                                         pin_shift_max=info.get('pin_shift_max'))
                else:
                    rec['pinned'] = {'error': info.get('pinned_error')}
            with lock:
                trial['rows'][k] = rec
                write_json(trial_path, trial)
        _, errors, stop = parallel(s, [(k, (lambda k=k: job(k))) for k in rows])
        trial['summary'] = trial_summary(p, trial['rows'], json.loads(ledger_path.read_text())['entries'])
        write_json(trial_path, trial)
        summary.update(status='budget_stop' if stop else ('incomplete' if errors else 'done'),
                       error=stop, row_errors=errors or None, result=trial['summary'])
    except BudgetStop as e:
        summary.update(status='budget_stop', error=str(e))
    except CallFailed as e:
        summary.update(status='failed', error=s.api.redact(e))
    return s.finish(summary, t_start, hero_dir / 'trial_run.json')


def remeasure_trial(p, hero, out, ledger_path, sheet_path=None):
    """Offline: re-measure every trial variant from raw/ (after a measuring change) and, with sheet_path,
    draw one contact sheet line per row x variant (text, written, pinned; whole-row anchor only)."""
    hero_dir = Path(out) / hero
    trial = json.loads((hero_dir / 'trial.json').read_text())
    w, h = assets.CONTRACT['routes'][p['route']]['content_px']
    lines, tmp = [], hero_dir / 'trial_frames'
    if tmp.exists():
        shutil.rmtree(tmp)
    tmp.mkdir(parents=True)
    for k, rec in sorted(trial['rows'].items()):
        action = k.split('.')[0]
        for v in ('text', 'written', 'pinned'):
            r = rec.get(v)
            if not isinstance(r, dict) or not r.get('dir'):
                continue
            rec[v] = dict(r, **measure(p, hero_dir / 'raw' / r['dir'], action))
            frames, _, _ = load_frames(hero_dir / 'raw' / r['dir'], frame_count(p, action))
            frames = [strip_shadow(f, p.get('strip_shadow'))[0] for f in frames]
            pxs, _ = normalize_row(frames, w, h, assets.CONTRACT['anchor'])
            names = []
            for i, px in enumerate(pxs):
                name = f'{k}.{v}.{i + 1:02d}.png'
                pngio.write_rgba(tmp / name, w, h, px)
                names.append(name)
            lines.append({'dir': f'{k}.{v}', 'frames': names})
    trial['summary'] = trial_summary(p, trial['rows'], json.loads(Path(ledger_path).read_text())['entries'])
    write_json(hero_dir / 'trial.json', trial)
    if sheet_path:
        sheet({'content_px': [w, h], 'anchor': assets.CONTRACT['anchor']}, [{'rows': lines}], tmp, sheet_path)
    shutil.rmtree(tmp)
    return {'mode': 'offline', 'provider_requests': 0, 'hero': hero, 'lines': [x['dir'] for x in lines],
            'summary': trial['summary']}


def trial_summary(p, rows, entries):
    by_id = {e['id']: e for e in entries}
    out = {}
    for v in ('text', 'written', 'pinned'):
        recs = [r[v] for r in rows.values() if isinstance(r.get(v), dict) and r[v].get('drift_row_px')]
        if not recs:
            continue
        worst = [max(r['drift_row_px']) for r in recs]
        cost = sum(by_id.get(i, {}).get('cost_usd') or 0 for r in recs for i in r.get('ledger_ids', []))
        out[v] = {'rows': len(recs), 'rows_pass_2px': sum(r['pass_without_align'] for r in recs),
                  'worst_drift_px_median': assets._median(worst), 'worst_drift_px_max': max(worst),
                  'cost_usd': round(cost, 6)}
    return out


# ---------------------------------------------------------------- cache (art/source) and verification
def cache(p, hero, out, cache_root=CACHE_ROOT):
    """Copy one hero's accepted originals (base, rotations, skeletons, picked rows, trial rows), normalised
    frames, manifest, picks, validate, run and trial reports into the cache, plus hashes.json."""
    src, dst = Path(out) / hero, Path(cache_root) / hero
    picks = json.loads((src / 'picks.json').read_text())
    keep = {'base', 'rotations'} | {v['dir'] for v in picks.values()}
    trial = json.loads((src / 'trial.json').read_text()) if (src / 'trial.json').is_file() else None
    for rec in (trial or {}).get('rows', {}).values():
        keep |= {r['dir'] for r in rec.values() if isinstance(r, dict) and r.get('dir')}
    if dst.exists():
        shutil.rmtree(dst)
    (dst / 'raw').mkdir(parents=True)
    for name in sorted(keep):
        if (src / 'raw' / name).is_dir():
            shutil.copytree(src / 'raw' / name, dst / 'raw' / name)
    for f in (src / 'raw').glob('skeleton_*.json'):
        shutil.copy2(f, dst / 'raw' / f.name)
    shutil.copytree(src / 'frames', dst / 'frames')
    for name in ('manifest.json', 'picks.json', 'validate.json', 'run.json', 'trial.json', 'trial_run.json'):
        if (src / name).is_file():
            shutil.copy2(src / name, dst / name)
    hashes = {f.relative_to(dst).as_posix(): sha(f.read_bytes()) for f in sorted(dst.rglob('*'))
              if f.is_file() and f.name != 'hashes.json'}
    write_json(dst / 'hashes.json', {'schema': 1, 'hero': hero, 'files': hashes})
    return {'mode': 'offline', 'provider_requests': 0, 'hero': hero, 'cache': assets.show(dst), 'files': len(hashes),
            'rows': len(picks)}


def verify(heroes, cache_root=CACHE_ROOT, ledger_path=None):
    """Every cached file matches hashes.json; every raw original was returned by an ok ledger call."""
    cache_root = Path(cache_root)
    ledger_path = Path(ledger_path or cache_root / 'ledger.json')
    entries = json.loads(ledger_path.read_text())['entries'] if ledger_path.is_file() else []
    returned = {h for e in entries if e['status'] == 'ok' for h in e.get('output_sha256', [])}
    problems, files = [], 0
    for hero in heroes:
        d = cache_root / hero
        if not (d / 'hashes.json').is_file():
            problems.append(f'{hero}: no hashes.json')
            continue
        want = json.loads((d / 'hashes.json').read_text())['files']
        have = {f.relative_to(d).as_posix() for f in d.rglob('*') if f.is_file() and f.name != 'hashes.json'}
        problems += [f'{hero}: {x} not in hashes.json' for x in sorted(have - set(want))]
        problems += [f'{hero}: {x} missing' for x in sorted(set(want) - have)]
        for rel in sorted(have):
            files += 1
            data = (d / rel).read_bytes()
            if rel in want and sha(data) != want[rel]:
                problems.append(f'{hero}: {rel} hash mismatch')
            if rel.startswith('raw/') and rel.endswith('.png') and sha(data) not in returned:
                problems.append(f'{hero}: {rel} not returned by any ok ledger call')
    return {'mode': 'offline', 'provider_requests': 0, 'heroes': heroes, 'files_checked': files,
            'ok': not problems, 'problems': problems}


# ---------------------------------------------------------------- api drift check (public spec, no token)
USED = {'/create-image-pixen': 'post', '/generate-8-rotations-v3': 'post', '/animate-with-text-v3': 'post',
        '/estimate-skeleton': 'post', '/animate-with-skeleton-v3': 'post',
        '/background-jobs/{job_id}': 'get', '/balance': 'get'}


def sample_bodies(p):
    hero = next(iter(p['heroes']))
    kp = [{'label': n, 'x': 0.5, 'y': 0.5, 'z_index': 0} for n in ANKLES]
    key = action_keys(p)[0]
    return {'/create-image-pixen': [base_body(p, hero)], '/generate-8-rotations-v3': [rotations_body(p, hero, b'')],
            '/animate-with-text-v3': [text_body(p, hero, key, b'')], '/estimate-skeleton': [estimate_body(b'')],
            '/animate-with-skeleton-v3': [skeleton_body(p, hero, key, b'', kp),
                                          skeleton_body(p, hero, key, b'', kp, keypoints=[kp] * 3)]}


def apicheck(p, spec_bytes):
    spec = json.loads(spec_bytes)
    schemas = spec.get('components', {}).get('schemas', {})

    def resolve(sch):
        while isinstance(sch, dict) and '$ref' in sch:
            sch = schemas.get(sch['$ref'].rsplit('/', 1)[-1], {})
        return sch or {}
    problems = []
    sent = {}
    for path, bodies in sample_bodies(p).items():
        for body in bodies:
            for k, v in body.items():
                sent.setdefault(path, {}).setdefault(k, set()).add(v if isinstance(v, (str, int, bool)) else None)
    for path, method in USED.items():
        op = spec.get('paths', {}).get(path, {}).get(method)
        if op is None:
            problems.append(f'{method.upper()} {path} missing')
            continue
        if path in sent:
            body = resolve(next(iter(op['requestBody']['content'].values()))['schema'])
            props = body.get('properties', {})
            problems += [f'{path}: field {f!r} not in spec' for f in sorted(set(sent[path]) - set(props))]
            problems += [f'{path}: required field {f!r} not sent' for f in body.get('required', []) if f not in sent[path]]
            for f, values in sent[path].items():
                prop = resolve(props.get(f, {}))
                enums = [resolve(x).get('enum') for x in prop.get('anyOf', [prop])]
                allowed = {e for en in enums if en for e in en}
                bad = sorted(str(v) for v in values if allowed and isinstance(v, str) and v not in allowed)
                problems += [f'{path}: {f}={v!r} not in {sorted(allowed)}' for v in bad]
    return {'mode': 'public_spec', 'provider_requests': 0, 'spec_sha256': sha(spec_bytes),
            'spec_version': spec.get('info', {}).get('version'), 'ok': not problems, 'problems': problems}


# ---------------------------------------------------------------- report
def report(p, out, ledger_path):
    out = Path(out)
    led = json.loads(Path(ledger_path).read_text()) if Path(ledger_path).is_file() else {'entries': []}
    entries = led['entries']
    heroes = {}
    for e in entries:
        s = heroes.setdefault(e['hero'], {'calls_ok': 0, 'attempts': 0, 'transport_retries': 0, 'content_retries': 0,
                                          'trial_calls': 0, 'failed': 0, 'budget_stops': 0, 'cost_usd': 0.0,
                                          'call_seconds': 0.0, 'by_model': Counter()})
        if e['status'] == 'budget_stop':
            s['budget_stops'] += 1
            continue
        s['attempts'] += 1
        s['by_model'][e['model']] += 1
        s['cost_usd'] = round(s['cost_usd'] + (e.get('cost_usd') or 0), 6)
        s['call_seconds'] = round(s['call_seconds'] + (e.get('elapsed_s') or 0), 2)
        s['calls_ok'] += e['status'] == 'ok'
        s['failed'] += e['status'] != 'ok'
        s['transport_retries'] += e.get('attempt', 1) > 1
        s['content_retries'] += bool(e.get('content_retry')) and e['status'] == 'ok'
        s['trial_calls'] += bool(e.get('trial')) and e['status'] == 'ok'
    for hero, s in heroes.items():
        s['by_model'] = dict(s['by_model'])
        mf = out / hero / 'manifest.json'
        if mf.is_file():                    # foot drift per row, before / after alignment
            norm = json.loads(mf.read_text()).get('normalize', {})
            s['rows_frame_aligned'] = sorted(k for k, v in norm.items() if v.get('align') == 'frame')
            s['drift_row_px_max'] = {k: max(v['drift_row_px']) for k, v in norm.items() if v.get('drift_row_px')}
            s['drift_final_px_max'] = {k: max(v['drift_final_px']) for k, v in norm.items() if v.get('drift_final_px')}
            s['source_edge_frames'] = {k: v['source_edge_frames'] for k, v in norm.items() if v.get('source_edge_frames')}
        for name, field in (('run.json', 'run'), ('validate.json', 'validate')):
            f = out / hero / name
            if f.is_file():
                doc = json.loads(f.read_text())
                if field == 'run':
                    s.update(wall_seconds=doc.get('elapsed_s'), status=doc.get('status'))
                else:
                    s.update(validate_ok=doc['ok'], errors=dict(Counter(x['code'] for x in doc['errors'])),
                             warnings=dict(Counter(x['code'] for x in doc['warnings'])))
    spent = round(sum(e.get('cost_usd') or 0 for e in entries), 6)
    return {'mode': 'offline', 'provider_requests': 0, 'ledger': assets.show(ledger_path), 'spent_usd': spent,
            'spent_by_card': spent_by_card(led), 'spend_limit': SPEND_LIMIT, 'heroes': heroes}


# ---------------------------------------------------------------- credentials
def resolve_key(p, environ, home=None):
    """(token, source) or (None, reason). Only a file: the one named by key_file_env, else key_file_default.
    Never returns or logs any part of a file it could not use."""
    named = environ.get(p['key_file_env'], '').strip()
    path = Path(named).expanduser() if named else (
        Path(home) / p['key_file_default'].removeprefix('~/') if home else Path(p['key_file_default']).expanduser())
    label = ('file from ' + p['key_file_env']) if named else 'default file ' + p['key_file_default']
    try:
        key = path.read_text(encoding='utf-8').strip()
    except FileNotFoundError:
        return None, f'{label} not found'
    except (OSError, UnicodeDecodeError) as e:
        return None, f'{label} unreadable ({type(e).__name__})'
    return (key, label) if key else (None, f'{label} is empty')


# ---------------------------------------------------------------- cli
CARD_RE = re.compile(r'^KES-C-\d+$')


def check_card(ap, card):
    """--live books every call to a card; nothing is sent without one."""
    if not card or not CARD_RE.match(card):
        ap.error(f'--live needs --card KES-C-<n> (the card the calls are booked to), got {card!r}; nothing was sent')
    return card


def main(argv=None, transport=urllib_transport, environ=os.environ, home=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--profile', default=str(PROFILE_PATH))
    ap.add_argument('--out', default=str(DEFAULT_OUT), help='work dir (default art/work/pixellab, not committed)')
    ap.add_argument('--ledger', help='call ledger (default art/source/pixellab/ledger.json, committed)')
    ap.add_argument('--cache', default=str(CACHE_ROOT), help='accepted-original cache (default art/source/pixellab)')
    ap.add_argument('--card', help='--live: card the calls are booked to, e.g. KES-C-76 (ledger entries, report by card)')
    sub = ap.add_subparsers(dest='command', required=True)
    s = sub.add_parser('plan')
    s.add_argument('--hero', default='all')
    for name in ('run', 'trial'):
        s = sub.add_parser(name)
        s.add_argument('--hero', required=True)
        s.add_argument('--live', action='store_true', help='call PixelLab (needs the key file); default dry-run')
        if name == 'run':
            s.add_argument('--only', help='comma list of action.dir rows, e.g. run.S,idle.N (default all 40)')
            s.add_argument('--content-retries', type=int, help='override profile content_retries')
            s.add_argument('--redo', help='comma list of rows rejected by looking; one new take each (kept unless worse)')
        else:
            s.add_argument('--rows', help='comma list of action.dir rows (default profile skeleton.trial_rows)')
            s.add_argument('--remeasure', action='store_true', help='offline: re-measure raw trial output, write a sheet')
    for name in ('normalize', 'cache'):
        s = sub.add_parser(name)
        s.add_argument('--hero', required=True)
        if name == 'normalize':
            s.add_argument('--shield-colors', help='hand-picked shield key, e.g. "#2b4fa0,#d4a83a" (manual intervention)')
    s = sub.add_parser('verify')
    s.add_argument('--hero', default='all')
    sub.add_parser('report')
    s = sub.add_parser('apicheck')
    s.add_argument('--spec', help='local copy of openapi.json instead of downloading it')
    a = ap.parse_args(argv)
    p = load_profile(a.profile)
    if getattr(a, 'content_retries', None) is not None:
        p['content_retries'] = a.content_retries
    heroes = list(p['heroes']) if getattr(a, 'hero', None) in (None, 'all') else [a.hero]
    for hero in heroes:
        if hero not in p['heroes']:
            ap.error(f'unknown hero {hero!r}; profile has {list(p["heroes"])}')
    ledger_path = Path(a.ledger) if a.ledger else Path(a.cache) / 'ledger.json'
    rows = None
    if a.command == 'trial':
        rows = a.rows.split(',') if a.rows else list(p['skeleton']['trial_rows'])
        bad = [r for r in rows if r not in action_keys(p)]
        if bad:
            ap.error(f'unknown rows {bad}')
    if getattr(a, 'only', None):
        bad = [r for r in a.only.split(',') if r not in action_keys(p)]
        if bad:
            ap.error(f'unknown rows {bad}')
    live = getattr(a, 'live', False)
    if a.command == 'trial' and a.remeasure:
        result = remeasure_trial(p, heroes[0], a.out, ledger_path, Path(a.out) / heroes[0] / 'sheets' / f'{heroes[0]}.trial.png')
    elif a.command == 'plan' or (a.command in ('run', 'trial') and not live):
        result = plan(p, heroes, Ledger(ledger_path, p) if ledger_path.is_file() else None)
    elif a.command in ('run', 'trial'):
        p['run_card'] = check_card(ap, a.card)
        key, source = resolve_key(p, environ, home)
        if not key:
            ap.error(f'缺密钥 / missing API key: {source}; nothing was sent. Omit --live for the dry-run plan.')
        if a.command == 'run':
            only = set(a.only.split(',')) if a.only else None
            redo = set(a.redo.split(',')) if a.redo else None
            if redo and not redo <= set(action_keys(p)):
                ap.error(f'unknown rows {sorted(redo - set(action_keys(p)))}')
            result = run_live(p, heroes[0], a.out, key, transport, key_source=source, only=only, ledger_path=ledger_path,
                              redo=redo)
        else:
            result = run_trial(p, heroes[0], a.out, key, rows, transport, key_source=source, ledger_path=ledger_path)
    elif a.command == 'normalize':
        cols = None
        if a.shield_colors:
            cols = [[int(c.strip().lstrip('#')[i:i + 2], 16) for i in (0, 2, 4)] for c in a.shield_colors.split(',')]
        result = normalize(p, heroes[0], a.out, ledger_path, shield_colors=cols, sheets=True)
    elif a.command == 'cache':
        result = cache(p, heroes[0], a.out, a.cache)
    elif a.command == 'verify':
        result = verify(heroes, a.cache, ledger_path)
    elif a.command == 'apicheck':
        if a.spec:
            data = Path(a.spec).read_bytes()
        else:
            status, data = transport('GET', p['api_doc'], {'Accept': 'application/json'}, None, p['http']['timeout_s'])
            if status != 200:
                ap.error(f'could not fetch {p["api_doc"]}: HTTP {status}')
        result = apicheck(p, data)
    else:
        result = report(p, a.out, ledger_path)
    print(json.dumps(result, indent=2, ensure_ascii=False, default=str))
    if a.command in ('run', 'trial') and live:
        return {'done': 0, 'budget_stop': 3}.get(result.get('status'), 1)
    return 0 if result.get('ok', True) else 1


if __name__ == '__main__':
    sys.exit(main())

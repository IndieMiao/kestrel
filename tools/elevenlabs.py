"""ElevenLabs sound effects (KES-C-38, approval Q-34) and music loops (KES-C-49, approval Q-59); profile art/elevenlabs.json.

Dry-run by default: no network, no credentials, provider_requests 0.
  plan                         call list, credit ceilings and USD estimate (offline)
  run [--cue <id>|all] [--live] [--takes N]   (--live needs --card KES-C-<n>)
                               generate every cue that has no accepted original yet: up to N takes each,
                               the first take that passes the acceptance check is accepted into
                               art/source/elevenlabs/<cue>.mp3; resumable (accepted cues are skipped)
  adjust --cue <id> --credits <n> --note <text>   (needs --card)
                               append a signed correction to a cue's booked credits (offline)
  accept --cue <id> --take <n> (needs --card) replace a cue's accepted original with another kept take (offline, e.g. after
                               the owner listened); the ledger records the switch
  loop [--cue <id>|all]        cut a seamless loop from each accepted music original (offline; needs ffmpeg or
                               macOS afconvert, and GODOT_BIN): game/assets/audio/music/<cue>.res plus
                               art/source/elevenlabs/loops.json
  ambient [--cue <id>|all]     KES-C-120: turn each accepted ambient original (cues with ambient: <theme>) into the
                               seamless game loop game/assets/audio/ambient/<theme>.wav plus art/source/elevenlabs/ambient.json
                               (offline; needs ffmpeg or macOS afconvert)
  install [--check]            copy the accepted originals to game/assets/audio/ (importer "keep"), point music at
                               its loop, ship the layered WAVs of tools/sfx_mix.py (KES-C-69) in place of the
                               originals they replace, and write game/data/audio_clips.json; --check only compares
  verify                       re-hash the cache and match each accepted original with its ledger entry (offline)
  report                       calls, takes, credits and USD per cue from the ledger (offline)
  apicheck                     fetch the public OpenAPI spec (no key, nothing generated) and confirm every
                               endpoint, query parameter and body field this tool sends exists
--live reads the key only from the file named by ELEVENLABS_API_KEY_FILE, else ~/.config/kestrel/elevenlabs-api-key
(profile key_file_env / key_file_default), never from a plain environment variable. The key goes only into the
xi-api-key header of requests to api_hosts; it is never written or printed, and error text is redacted before it is
stored. Every attempt (failures and credit stops too) is appended to the ledger art/source/elevenlabs/ledger.json
with prompt, model, request / output hashes, credits, USD and the card given by --card; report sums them per card.
No per-card cap (KES-C-76): a call is refused with 额度不足 / low credit when its credit ceiling would pass what the
plan has left (GET /v1/user/subscription: character_limit - character_count) minus account_reserve_credits, the part
left for the other project sharing the account. The tool never tops up or changes the subscription. Old rounds with
their owner-approved caps stay in profile rounds; verify still holds those cards to them.
"""
import argparse
import hashlib
import json
import math
import os
import re
import shutil
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
import wave
from array import array
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PROFILE_PATH = ROOT / 'art/elevenlabs.json'
CACHE = ROOT / 'art/source/elevenlabs'
WORK = ROOT / 'art/work/elevenlabs'
GAME_AUDIO = ROOT / 'game/assets/audio'
# KES-C-114: game/assets/audio folders that are not ElevenLabs output, so install leaves them out of its check.
# KES-C-120: none any more; ambient/ held the procedural loops of tools/ambient_gen.py until the third version of
# this card, now the ElevenLabs ambient loops of `ambient` (ambient.json).
NOT_ELEVENLABS = {}
AMBIENT_JSON = CACHE / 'ambient.json'
CLIPS_JSON = ROOT / 'game/data/audio_clips.json'
LOOP_GD = ROOT / 'tools/music_loop.gd'
MIXES_JSON = ROOT / 'art/source/sfx_mix/mixes.json'
MIX_PROFILE = ROOT / 'art/sfx_mix.json'
SFX_PATH = '/v1/sound-generation'
MUSIC_PATH = '/v1/music'
SUB_PATH = '/v1/user/subscription'


class BudgetStop(RuntimeError):
    pass


class CallFailed(RuntimeError):
    def __init__(self, message, network=False):
        super().__init__(message)
        self.network = network      # no HTTP answer (timeout, reset): the server may still have done the work


def load_profile(path=PROFILE_PATH):
    return json.loads(Path(path).read_text(encoding='utf-8'))


def now():
    return datetime.now(timezone.utc).strftime('%Y-%m-%dT%H:%M:%SZ')


def sha(data):
    return hashlib.sha256(data).hexdigest()


def canonical(obj):
    return json.dumps(obj, sort_keys=True, separators=(',', ':'), ensure_ascii=True).encode()


def write_json(path, obj):
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(obj, indent=1, ensure_ascii=False) + '\n', encoding='utf-8')


# ---------------------------------------------------------------- calls
def jobs(p, only='all'):
    """One job per cue: kind sfx (sound generation) or music, with its request body and query."""
    out = []
    for cid, c in p['cues'].items():
        style = p.get('layer_style', p['style']) if c.get('layer') else p['style']     # KES-C-69 layers
        style = c.get('style', style)        # KES-C-120: the ambient loops have a style of their own (no 16-bit)
        body = {'text': f"{c['text']}; {style}", 'duration_seconds': float(c['sec']),
                'prompt_influence': float(c.get('prompt_influence', p['prompt_influence'])),
                'model_id': p['sfx_model'], 'loop': bool(c.get('loop', False))}
        out.append({'cue': cid, 'kind': 'sfx', 'path': SFX_PATH, 'sec': float(c['sec']), 'loop': body['loop'],
                    'ambient': c.get('ambient'), 'body': body})
    for cid, c in p.get('music', {}).items():
        body = {'prompt': c['text'], 'music_length_ms': int(c['sec'] * 1000), 'model_id': p['music_model'],
                'force_instrumental': True}
        out.append({'cue': cid, 'kind': 'music', 'path': MUSIC_PATH, 'sec': float(c['sec']),
                    'loop': bool(c.get('loop', False)), 'body': body})
    if only != 'all':
        out = [j for j in out if j['cue'] == only]
        if not out:
            raise SystemExit(f'unknown cue {only}')
    return out


def ceiling_credits(p, job):
    c = p['ceiling']
    if job['kind'] == 'music':
        return math.ceil(c['music_credits_per_minute'] * job['sec'] / 60)
    return max(c['sfx_min_credits'], math.ceil(c['sfx_credits_per_second'] * job['sec']))


def usd_per_credit(p):
    plan = p.get('plan') or {}
    if plan.get('usd_per_month') is None or not plan.get('credits_per_month'):
        return None
    return plan['usd_per_month'] / plan['credits_per_month']


SPEND_LIMIT = ('plan credits left at --live (GET /v1/user/subscription: character_limit - character_count) minus '
               'account_reserve_credits; no per-card cap (KES-C-76)')


def plan(p, only='all', ledger=None):
    rate = usd_per_credit(p)
    js = jobs(p, only)
    takes = int(p['takes'])
    credits = sum(ceiling_credits(p, j) for j in js)
    rows = [{'cue': j['cue'], 'kind': j['kind'], 'sec': j['sec'], 'ceiling_credits': ceiling_credits(p, j)} for j in js]
    out = {'provider': 'elevenlabs', 'provider_requests': 0, 'cues': len(js), 'calls_min': len(js),
           'calls_max': len(js) * takes, 'ceiling_credits_min': credits, 'ceiling_credits_max': credits * takes,
           'usd_per_credit': rate, 'spend_limit': SPEND_LIMIT, 'account_reserve_credits': p['account_reserve_credits'],
           'spent_usd': ledger.spent() if ledger else 0.0, 'jobs': rows}
    if rate is None:
        out['estimate_usd_max'] = None
        out['note'] = 'plan price unknown (profile plan.usd_per_month / credits_per_month): --live refuses until set'
    else:
        out['estimate_usd_max'] = round(credits * takes * rate, 4)
    return out


# ---------------------------------------------------------------- ledger + budget
class Ledger:
    def __init__(self, path, profile):
        self.path = Path(path)
        self.profile = profile
        self.data = json.loads(self.path.read_text(encoding='utf-8')) if self.path.is_file() else {
            'schema': 1, 'provider': 'elevenlabs', 'entries': []}

    @property
    def entries(self):
        return self.data['entries']

    def card_of(self, e):
        """The card an entry was booked for; entries from before KES-C-49 carry none and are legacy_card."""
        return e.get('card') or self.profile.get('legacy_card')

    def mine(self, card):
        return [e for e in self.entries if card is None or self.card_of(e) == card]

    def spent(self, card=None):
        """USD booked, all rounds or one card's."""
        return round(sum(e.get('cost_usd') or 0 for e in self.mine(card)), 6)

    def credits(self, card=None):
        return sum(e.get('credits') or 0 for e in self.mine(card))

    def by_card(self):
        return {c: self.spent(c) for c in sorted({self.card_of(e) for e in self.entries}, key=str)}

    def add(self, entry):
        self.entries.append(entry)
        self.save()

    def save(self):
        # KES-C-76: no current round any more; the old rounds' caps stay under rounds, the limit is the account.
        for k in ('card', 'budget_usd', 'stop_margin_usd'):
            self.data.pop(k, None)
        self.data['spend_limit'] = SPEND_LIMIT
        if self.profile.get('rounds'):
            self.data['rounds'] = self.profile['rounds']
        self.data['spent_usd'] = self.spent()
        self.data['spent_by_card'] = self.by_card()
        write_json(self.path, self.data)


# ---------------------------------------------------------------- key + http
def key_path(p, env=os.environ):
    return Path(os.path.expanduser(env.get(p['key_file_env']) or p['key_file_default']))


def read_key(p, env=os.environ):
    path = key_path(p, env)
    if not path.is_file():
        raise SystemExit(f'no key file at {path} ({p["key_file_env"]} or {p["key_file_default"]}); see KES-C-38 H-15')
    key = path.read_text(encoding='utf-8').strip()
    if not key or '\n' in key:
        raise SystemExit(f'key file {path} must hold exactly one line')
    return key


def urllib_transport(method, url, headers, body, timeout):
    req = urllib.request.Request(url, data=body, headers=headers, method=method)
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:
            return r.status, {k.lower(): v for k, v in r.headers.items()}, r.read()
    except urllib.error.HTTPError as e:
        return e.code, {k.lower(): v for k, v in (e.headers or {}).items()}, e.read()


class Api:
    def __init__(self, profile, key, transport=urllib_transport, sleep=time.sleep):
        self.p = profile
        self.key = key
        self.transport = transport
        self.sleep = sleep
        self.requests = 0

    def redact(self, text):
        s = str(text)
        return s.replace(self.key, '<redacted>') if self.key else s

    def http(self, method, path, query=None, body=None, retry_network=True):
        """Response headers and body. Retries 429 / 5xx answers; network errors only when retry_network (a paid
        generation request that timed out may already have been charged, so run_live does not resend it).
        self.attempts is the number of requests this call sent."""
        url = self.p['api_base'] + path + ('?' + urllib.parse.urlencode(query) if query else '')
        if urllib.parse.urlparse(url).hostname not in self.p['api_hosts']:
            raise CallFailed(f'host not allowed: {url}')
        headers = {'xi-api-key': self.key, 'accept': '*/*'}
        data = None
        if body is not None:
            headers['content-type'] = 'application/json'
            data = json.dumps(body).encode()
        h = self.p['http']
        last, network = None, False
        self.attempts = 0
        for attempt in range(int(h['max_attempts'])):
            self.requests += 1
            self.attempts += 1
            try:
                status, hdrs, raw = self.transport(method, url, headers, data, h['timeout_s'])
            except Exception as e:
                last, network = f'{type(e).__name__}: {self.redact(e)}'[:300], True
                if not retry_network:
                    break
            else:
                if status == 200:
                    return hdrs, raw
                # Redact the whole body first, then shorten: a key straddling the cut cannot survive.
                last, network = f'HTTP {status}: {self.redact(raw.decode("utf-8", "replace"))[:300]}', False
                if status not in (429, 500, 502, 503, 504):
                    break
            if attempt + 1 < int(h['max_attempts']):
                self.sleep(h['retry_wait_s'])
        raise CallFailed(last, network)

    def try_subscription(self):
        """subscription(), or None when it cannot be read: a paid call is still booked (at its ceiling)."""
        try:
            return self.subscription()
        except (CallFailed, ValueError):
            return None

    def subscription(self):
        _, raw = self.http('GET', SUB_PATH)
        doc = json.loads(raw)
        return {k: doc.get(k) for k in ('tier', 'character_count', 'character_limit', 'can_extend_character_limit',
                                        'allowed_to_extend_character_limit', 'status', 'currency')}


# ---------------------------------------------------------------- mp3 + acceptance
BITRATES = {  # (mpeg version 1 or 2/2.5) -> layer III kbps by index
    1: [0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320],
    2: [0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160]}
RATES = {3: [44100, 48000, 32000], 2: [22050, 24000, 16000], 0: [11025, 12000, 8000]}


def mp3_info(data):
    """Walk MPEG layer III frames (after an optional ID3v2 tag): frames, seconds, sample rate. Raises on junk."""
    i = 0
    if data[:3] == b'ID3' and len(data) >= 10:
        i = 10 + ((data[6] & 0x7F) << 21 | (data[7] & 0x7F) << 14 | (data[8] & 0x7F) << 7 | (data[9] & 0x7F))
    frames, samples, rate, channels = 0, 0, None, None
    while i + 4 <= len(data):
        b1, b2, b3 = data[i + 1], data[i + 2], data[i + 3]
        if data[i] != 0xFF or (b1 & 0xE0) != 0xE0:
            if data[i:i + 3] == b'TAG' and len(data) - i == 128:
                break
            raise ValueError(f'no frame sync at byte {i}')
        ver, layer, br, sr = (b1 >> 3) & 3, (b1 >> 1) & 3, b2 >> 4, (b2 >> 2) & 3
        if ver == 1 or layer != 1 or br in (0, 15) or sr == 3:
            raise ValueError(f'not an MPEG layer III frame at byte {i}')
        hz = RATES[ver][sr]
        kbps = BITRATES[1 if ver == 3 else 2][br]
        per = 1152 if ver == 3 else 576
        size = (144 if ver == 3 else 72) * kbps * 1000 // hz + ((b2 >> 1) & 1)
        if rate is None:
            rate, channels = hz, 1 if (b3 >> 6) == 3 else 2
        elif hz != rate:
            raise ValueError('sample rate changes between frames')
        frames += 1
        samples += per
        i += size
    if not frames:
        raise ValueError('no MPEG frames')
    return {'frames': frames, 'sec': round(samples / rate, 3), 'rate': rate, 'channels': channels}


def decode_pcm(path, rate=22050, channels=1):
    """Interleaved 16-bit PCM and the decoder's name via ffmpeg, else macOS afconvert (KES-C-49: mac workers have no
    ffmpeg); None when neither is installed."""
    exe = shutil.which('ffmpeg')
    if exe:
        cp = subprocess.run([exe, '-v', 'error', '-i', str(path), '-f', 's16le', '-ac', str(channels), '-ar', str(rate),
                             '-'], stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=120)
        if cp.returncode:
            raise ValueError('ffmpeg cannot decode: ' + cp.stderr.decode('utf-8', 'replace')[:200])
        raw = cp.stdout
        name = 'ffmpeg'
    elif shutil.which('afconvert'):
        import tempfile
        with tempfile.TemporaryDirectory(prefix='kestrel-el-') as tmp:
            out = Path(tmp) / 'pcm.wav'
            cp = subprocess.run(['afconvert', '-f', 'WAVE', '-d', f'LEI16@{rate}', '-c', str(channels), str(path),
                                 str(out)], stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=120)
            if cp.returncode:
                raise ValueError('afconvert cannot decode: ' + cp.stderr.decode('utf-8', 'replace')[:200])
            with wave.open(str(out), 'rb') as w:
                if (w.getnchannels(), w.getsampwidth(), w.getframerate()) != (channels, 2, rate):
                    raise ValueError('afconvert gave an unexpected format')
                raw = w.readframes(w.getnframes())
        name = 'afconvert'
    else:
        return None
    a = array('h')
    a.frombytes(raw[:len(raw) // 2 * 2])
    return a, name


def mono_pcm(path, rate=22050):
    """Mono 16-bit PCM for the acceptance check, or None without a decoder."""
    out = decode_pcm(path, rate, 1)
    return None if out is None else (out[0], rate)


def level(pcm, rate):
    """Peak dBFS and leading silence (seconds below -40 dBFS)."""
    if not pcm:
        return {'peak_dbfs': None, 'lead_silence_sec': None}
    peak = max(abs(v) for v in pcm) or 1
    gate = 32767 * 10 ** (-40 / 20)
    lead = next((n for n, v in enumerate(pcm) if abs(v) > gate), len(pcm))
    return {'peak_dbfs': round(20 * math.log10(peak / 32767), 2), 'lead_silence_sec': round(lead / rate, 3)}


def accept_check(p, job, data, path=None, decoder=mono_pcm):
    """Problems list (empty = accepted) and measurements for one take."""
    a = p['accept']
    probs = []
    try:
        info = mp3_info(data)
    except ValueError as e:
        return [f'not mp3: {e}'], {}
    lo = job['sec'] * a['min_sec_ratio']
    hi = job['sec'] + a['extra_sec'] if job['kind'] == 'sfx' else job['sec'] * 1.25
    if not lo <= info['sec'] <= hi:
        probs.append(f'duration {info["sec"]} s outside {lo:.2f}..{hi:.2f}')
    if len(data) > a['max_bytes'] and job['kind'] == 'sfx':
        probs.append(f'{len(data)} bytes > {a["max_bytes"]}')
    dec = decoder(path) if path is not None else None
    if dec is None:
        info.update(peak_dbfs=None, lead_silence_sec=None, decoded=False)
    else:
        info.update(level(*dec), decoded=True)
        # KES-C-120: an ambient bed comes out soft and is evened out afterwards (ambient), so its floor is lower.
        floor = a.get('ambient_min_peak_dbfs', a['min_peak_dbfs']) if job.get('ambient') else a['min_peak_dbfs']
        if info['peak_dbfs'] is None or info['peak_dbfs'] < floor:
            probs.append(f'too quiet: peak {info["peak_dbfs"]} dBFS < {floor}')
        elif job['kind'] == 'sfx' and not job.get('ambient') and info['lead_silence_sec'] > a['max_lead_silence_sec']:
            probs.append(f'{info["lead_silence_sec"]} s of silence before the sound')
    return probs, info


# ---------------------------------------------------------------- run
def accepted(ledger):
    """cue -> ledger entry of its accepted take (the last accept wins)."""
    out = {}
    for e in ledger.entries:
        if e.get('accepted'):
            out[e['cue']] = e
        if e.get('status') == 'switch':
            out[e['cue']] = next(x for x in ledger.entries if x.get('output_sha256') == e['output_sha256'] and
                                 x.get('status') == 'ok')
    return out


def low_credit(left, need, detail='', what=''):
    """The 额度不足 stop text: service, what is left and what the call needs; nothing is topped up."""
    have = '读不到 / unknown' if left is None else f'{left} 额度'
    return (f'额度不足 / low credit: ElevenLabs 剩余 {have}{detail}，本次所需 {need} 额度{what}；已在调用前停下，'
            '不充值、不改订阅，请报 PM 转所有者')


def account_check(p, start, sub, booked, need, what=''):
    """Raise BudgetStop unless a call with this credit ceiling fits the plan: character_limit - used -
    account_reserve_credits. used is the latest counter, or the counter at the start of the run plus what this run
    booked since when the counter lags (it can trail a call by seconds)."""
    reserve = int(p['account_reserve_credits'])
    if not sub or not start or None in (sub.get('character_limit'), sub.get('character_count'), start.get('character_count')):
        raise BudgetStop(low_credit(None, need, '（套餐额度读不到 / subscription unread）', what))
    used = max(sub['character_count'], start['character_count'] + booked)
    left = sub['character_limit'] - used - reserve
    if need > left:
        raise BudgetStop(low_credit(left, need, f'（套餐 {sub["character_limit"]} − 已用 {used} − 给共用账户留 {reserve}）',
                                    what))


def counter_delta(before, after):
    """Account credits used between two subscription reads, or None when either is missing."""
    if not before or not after or before.get('character_count') is None or after.get('character_count') is None:
        return None
    return after['character_count'] - before['character_count']


def run_live(p, only='all', takes=None, key=None, transport=urllib_transport, sleep=time.sleep, cache=CACHE,
             work=WORK, decoder=mono_pcm, env=os.environ):
    rate = usd_per_credit(p)
    if rate is None:
        raise SystemExit('plan price unknown: set plan.usd_per_month and plan.credits_per_month in art/elevenlabs.json '
                         'from the owner\'s reply (KES-C-38 H-15) before --live')
    card = check_card(p.get('run_card'))
    key = key or read_key(p, env)
    ledger = Ledger(Path(cache) / 'ledger.json', p)
    api = Api(p, key, transport, sleep)
    takes = int(takes or p['takes'])
    done = accepted(ledger)
    summary = {'provider': 'elevenlabs', 'key_source': 'file', 'card': card, 'started': now(), 'cues': {},
               'stopped': None, 'account_reserve_credits': p['account_reserve_credits']}
    sub = start = api.try_subscription()
    booked = 0                          # credits this run booked, for a counter that lags
    summary['subscription_before'] = sub
    for job in jobs(p, only):
        cid = job['cue']
        if cid in done:
            summary['cues'][cid] = 'already accepted'
            continue
        result = 'rejected'
        for take in range(1, takes + 1):
            need = ceiling_credits(p, job)
            entry = {'time': now(), 'card': card, 'cue': cid, 'take': take, 'kind': job['kind'],
                     'endpoint': job['path'],
                     'model': job['body']['model_id'], 'prompt': job['body'].get('text') or job['body'].get('prompt'),
                     'request': job['body'], 'request_sha256': sha(canonical(job['body'])),
                     'output_format': p['output_format'], 'ceiling_credits': need}
            try:
                account_check(p, start, sub, booked, need, f'（{cid} 第 {take} 次的上限）')
            except BudgetStop as e:
                entry.update(status='budget_stop', error=str(e), cost_usd=0)
                ledger.add(entry)
                summary['stopped'] = str(e)
                summary['cues'][cid] = 'budget_stop'
                break
            t0 = time.monotonic()
            try:
                hdrs, data = api.http('POST', job['path'], {'output_format': p['output_format']}, job['body'],
                                      retry_network=False)
            except CallFailed as e:
                # An error answer should cost nothing; the account counter says whether it did. Without any answer
                # (timeout) the work may have been done and charged while the counter lags: book the ceiling.
                after = api.try_subscription()
                delta = counter_delta(sub, after)
                sub = after or sub
                if delta:
                    credits, basis = delta, 'subscription delta'
                elif e.network:
                    credits, basis = need, 'ceiling (no answer, may have been charged)'
                else:
                    credits, basis = 0, 'error answer, account counter unchanged'
                entry.update(status='http_error', error=api.redact(e), http_attempts=api.attempts, credits=credits,
                             credits_delta=delta, cost_usd=round(credits * rate, 6), cost_basis=basis,
                             sec_elapsed=round(time.monotonic() - t0, 2))
                booked += credits
                ledger.add(entry)
                continue
            attempts = api.attempts
            after = api.try_subscription()
            header = hdrs.get('character-cost')
            delta = counter_delta(sub, after)
            # KES-C-49: music has no cost header and the counter lags it; re-read a few times before booking.
            waits = list(p.get('music_counter_wait_s', [])) if header in (None, '') else []
            while waits and not delta:
                sleep(waits.pop(0))
                again = api.try_subscription()
                after = again or after
                delta = counter_delta(sub, after)
            # The account counter can lag the call (seen 2026-12-21: delta 0 right after a 5-credit sound), so a
            # call without the header and without a positive delta is booked at its ceiling, never as free.
            if header not in (None, ''):
                credits, basis = int(header), 'character-cost header'
            elif delta:
                credits, basis = delta, 'subscription delta'
            else:
                credits, basis = need, 'ceiling (no header, account counter unchanged or unreadable)'
            sub = after or sub
            raw = Path(work) / cid / f'take-{take}.mp3'
            raw.parent.mkdir(parents=True, exist_ok=True)
            raw.write_bytes(data)
            probs, info = accept_check(p, job, data, raw, decoder)
            entry.update(status='ok', sec_elapsed=round(time.monotonic() - t0, 2), http_attempts=attempts,
                         subscription_read=after is not None, output_sha256=sha(data),
                         output_bytes=len(data), credits=credits, credits_header=header, credits_delta=delta,
                         cost_usd=round(credits * rate, 6), cost_basis=basis,
                         measured=info, problems=probs, accepted=not probs)
            booked += credits
            if not probs:
                dst = Path(cache) / f'{cid}.mp3'
                dst.parent.mkdir(parents=True, exist_ok=True)
                dst.write_bytes(data)
                entry['file'] = dst.name
                result = 'accepted'
            ledger.add(entry)
            if not probs:
                break
        summary['cues'].setdefault(cid, result)
        if summary['stopped']:
            break
    summary.update(finished=now(), provider_requests=api.requests, credits_run=booked, spent_usd_run=round(booked * rate, 6),
                   spent_usd=ledger.spent(), spent_by_card=ledger.by_card(), subscription_after=sub)
    write_hashes(cache)
    if accepted(ledger):
        write_license(p, cache, summary['subscription_before'])
    return summary


LICENSE_TEXT = '''# ElevenLabs 音效与音乐原件 · 授权说明（KES-C-38、KES-C-49、KES-C-69）

- 来源：本目录的 .mp3 由 tools/elevenlabs.py 调用 ElevenLabs 接口生成（音效 {sfx_path}，模型 {sfx_model}；
  音乐 {music_path}，模型 {music_model}）。每个文件的提示词、模型、请求与输出哈希、花费见 ledger.json，哈希见 hashes.json。
- 账号：项目所有者本人开通的 ElevenLabs 账号（拍板 KES-Q-34；KES-C-49 一轮按 KES-Q-59；KES-C-69 一轮按 KES-Q-92），首次生成时套餐 {tier}，记录于 {date}。
- 授权依据：ElevenLabs 服务条款规定付费套餐的生成内容可以商用；免费套餐只可非商用并须署名。本项目要求使用付费套餐
  （KES-C-38 H-15）。条款原文未存档于仓库，以 ElevenLabs 当时的条款为准；如套餐降为免费，这些原件不得用于对外发布的版本。
- 未使用第三方游戏的原始音频，也没有上传任何私有素材作为输入；提示词只描述声音。
- 游戏内用的是 game/assets/audio/ 下的逐字节副本（tools/elevenlabs.py install），不依赖重新生成。音乐另用
  tools/elevenlabs.py loop 从原件剪出可无缝循环的一段（loops.json 记来源哈希、剪切点与产物哈希），属于对原件的剪辑。
  KES-C-69 起音效改由 tools/sfx_mix.py 把原件（标 layer 的打击层和原有音效）与程序合成的 8-bit 层混成 WAV、统一响度后放进
  游戏（art/source/sfx_mix/mixes.json 记来源哈希与产物哈希），也属于对原件的剪辑。
'''


def write_license(p, cache, sub):
    f = Path(cache) / 'LICENSE.md'
    if f.is_file():
        return
    f.write_text(LICENSE_TEXT.format(sfx_path=SFX_PATH, sfx_model=p['sfx_model'], music_path=MUSIC_PATH,
                                     music_model=p['music_model'], tier=(sub or {}).get('tier') or '未知',
                                     date=now()), encoding='utf-8')


def switch(p, cue, take, cache=CACHE, work=WORK):
    card = check_card(p.get('run_card'))
    ledger = Ledger(Path(cache) / 'ledger.json', p)
    src = Path(work) / cue / f'take-{take}.mp3'
    if not src.is_file():
        raise SystemExit(f'no kept take {src}')
    data = src.read_bytes()
    hit = [e for e in ledger.entries if e.get('cue') == cue and e.get('status') == 'ok' and e.get('output_sha256') == sha(data)]
    if not hit:
        raise SystemExit(f'{src} is not a ledgered take of {cue}')
    (Path(cache) / f'{cue}.mp3').write_bytes(data)
    ledger.add({'time': now(), 'card': card, 'cue': cue, 'take': take, 'status': 'switch',
                'output_sha256': sha(data), 'cost_usd': 0,
                'file': f'{cue}.mp3'})
    write_hashes(cache)
    return {'cue': cue, 'take': take, 'output_sha256': sha(data)}


def adjust(p, cue, credits, note, cache=CACHE):
    """Append a correction to a cue's booked credits (e.g. a call booked at its ceiling, once the account counter
    shows the real charge). The original entry stays; report and spent_usd add the correction."""
    rate = usd_per_credit(p)
    if rate is None:
        raise SystemExit('plan price unknown')
    card = check_card(p.get('run_card'))
    ledger = Ledger(Path(cache) / 'ledger.json', p)
    if not any(e.get('cue') == cue and e.get('status') == 'ok' for e in ledger.entries):
        raise SystemExit(f'no ledgered call for {cue}')
    entry = {'time': now(), 'card': card, 'cue': cue, 'take': None, 'status': 'adjust', 'credits': int(credits),
             'cost_usd': round(int(credits) * rate, 6), 'cost_basis': 'correction', 'note': note}
    ledger.add(entry)
    return {'cue': cue, 'credits': int(credits), 'cost_usd': entry['cost_usd'], 'spent_usd': ledger.spent()}


def write_hashes(cache=CACHE):
    cache = Path(cache)
    files = sorted(f for f in cache.glob('*.mp3'))
    write_json(cache / 'hashes.json', {f.name: {'sha256': sha(f.read_bytes()), 'bytes': f.stat().st_size} for f in files})


def verify(p, cache=CACHE):
    cache = Path(cache)
    ledger = Ledger(cache / 'ledger.json', p)
    hashes = json.loads((cache / 'hashes.json').read_text()) if (cache / 'hashes.json').is_file() else {}
    acc = accepted(ledger)
    problems = []
    for f in sorted(cache.glob('*.mp3')):
        h = sha(f.read_bytes())
        if hashes.get(f.name, {}).get('sha256') != h:
            problems.append(f'{f.name}: hash differs from hashes.json')
        cue = f.stem
        if cue not in acc or acc[cue].get('output_sha256') != h:
            problems.append(f'{f.name}: not the accepted take in the ledger')
    for name in hashes:
        if not (cache / name).is_file():
            problems.append(f'{name}: listed in hashes.json but missing')
    for cue in acc:
        if not (cache / f'{cue}.mp3').is_file():
            problems.append(f'{cue}: accepted in the ledger but no original')
    rounds = p.get('rounds') or {}      # old owner-approved caps (before KES-C-76); later cards have none
    for card, spent in ledger.by_card().items():
        if card is None:
            problems.append('ledger entries without a card')
        elif card in rounds and spent > rounds[card]['budget_usd']:
            problems.append(f'{card} spent ${spent} > its budget ${rounds[card]["budget_usd"]}')
    for cue, lp in load_loops(cache).items():
        if cue not in acc or acc[cue].get('output_sha256') != lp.get('source_sha256'):
            problems.append(f'loops.json {cue}: cut from {str(lp.get("source_sha256"))[:12]}, not the accepted original')
    for e in ledger.entries:
        if any(k in e for k in ('key', 'api_key', 'xi-api-key')):
            problems.append('ledger entry carries a key field')
    if (cache / 'ledger.json').is_file() and acc and not (cache / 'LICENSE.md').is_file():
        problems.append('accepted originals without LICENSE.md')
    return {'ok': not problems, 'problems': problems, 'originals': len(hashes), 'spent_usd': ledger.spent(),
            'spent_by_card': ledger.by_card(), 'loops': sorted(load_loops(cache)), 'provider_requests': 0}


def report(p, cache=CACHE):
    ledger = Ledger(Path(cache) / 'ledger.json', p)
    rows = {}
    for e in ledger.entries:
        r = rows.setdefault(e['cue'], {'card': ledger.card_of(e), 'calls': 0, 'failed': 0, 'rejected': 0, 'credits': 0,
                                       'usd': 0.0, 'accepted': None})
        if e.get('status') == 'switch':
            r['accepted'] = f'take {e["take"]} (switched)'
            continue
        if e.get('status') == 'adjust':
            r['credits'] += e['credits']
            r['usd'] = round(r['usd'] + e['cost_usd'], 6)
            continue
        r['calls'] += e.get('status') in ('ok', 'http_error')
        r['failed'] += e.get('status') == 'http_error'
        r['rejected'] += bool(e.get('problems'))
        r['credits'] += e.get('credits') or 0
        r['usd'] = round(r['usd'] + (e.get('cost_usd') or 0), 6)
        if e.get('accepted'):
            r['accepted'] = f'take {e["take"]}'
    missing = [j['cue'] for j in jobs(p) if not (rows.get(j['cue']) or {}).get('accepted')]
    return {'cues': rows, 'missing': missing, 'spent_usd': ledger.spent(), 'spent_by_card': ledger.by_card(),
            'credits_by_card': {c: ledger.credits(c) for c in ledger.by_card()}, 'spend_limit': SPEND_LIMIT,
            'retired': sorted(p.get('retired', {})), 'provider_requests': 0}


# ---------------------------------------------------------------- music loops (KES-C-49)
def load_loops(cache=CACHE):
    f = Path(cache) / 'loops.json'
    return json.loads(f.read_text(encoding='utf-8')).get('loops', {}) if f.is_file() else {}


def db(x):
    return round(20 * math.log10(max(x, 1e-9) / 32767), 2)


def rms(a, lo=0, hi=None):
    hi = len(a) if hi is None else hi
    n = max(1, hi - lo)
    return math.sqrt(sum(v * v for v in a[lo:hi]) / n)


def envelope(mono, hop):
    """Per-hop level (dBFS, floor -80) and onset strength (rise of that level) of a mono signal."""
    lv = []
    for i in range(len(mono) // hop):
        seg = mono[i * hop:(i + 1) * hop]
        lv.append(max(-80.0, db(math.sqrt(sum(v * v for v in seg) / hop))))
    on = [0.0] + [max(0.0, lv[i] - lv[i - 1]) for i in range(1, len(lv))]
    return lv, on


def _znorm(xs):
    m = sum(xs) / len(xs)
    d = [x - m for x in xs]
    sd = math.sqrt(sum(x * x for x in d) / len(d)) or 1.0
    return [x / sd for x in d], m


def tempo(on, hop_sec, lo_bpm=60, hi_bpm=200, span=32):
    """Beat period (seconds) of an onset envelope: the lag between 60 / hi_bpm and 60 / lo_bpm with the strongest
    autocorrelation, then sharpened at about `span` beats (the strongest lag there, parabola-refined, / span)."""
    z, _ = _znorm(on)

    def ac(k):
        return sum(map(float.__mul__, z[:-k], z[k:])) / (len(z) - k)

    def peak(lo, hi):
        vals = {k: ac(k) for k in range(max(1, lo - 1), hi + 2)}
        k = max(range(max(1, lo), hi + 1), key=lambda j: vals[j])
        den = vals[k - 1] - 2 * vals[k] + vals[k + 1]
        return k + (0.5 * (vals[k - 1] - vals[k + 1]) / den if den else 0.0), vals[k]

    k0, c0 = peak(max(1, round(60 / hi_bpm / hop_sec)), round(60 / lo_bpm / hop_sec))
    m = min(span, max(1, int(len(z) * 0.4 / k0)))
    km, _ = peak(round(m * k0) - 3, round(m * k0) + 3)
    return km / m * hop_sec, round(c0, 4)


def find_loop(mono, rate, cfg):
    """Start a and end b (frames) where the music around b sounds most like the music around a, so a jump from b back to
    a keeps the beat: level and onset envelopes correlated over window_sec, searched coarse (coarse_hops) then per hop,
    then the waveform cross-correlated sample by sample within refine_ms. Bodies a whole number of phrases long
    (phrase_beats at the measured tempo) are preferred (phrase_weight per half phrase off), longer ones slightly
    (length_bonus per second)."""
    hop = max(1, round(cfg['hop_sec'] * rate))
    lv, on = envelope(mono, hop)
    n = len(lv)
    beat, beat_corr = tempo(on, cfg['hop_sec'])
    phrase = beat * float(cfg.get('phrase_beats', 0)) / cfg['hop_sec']     # in hops
    half = max(2, round(cfg['window_sec'] / cfg['hop_sec'] / 2))
    lo_a = max(half, round(max(cfg['start_min_sec'], cfg['crossfade_sec'] + 0.05) / cfg['hop_sec']))
    hi_a = min(n - half - 1, round(cfg['start_max_sec'] / cfg['hop_sec']))
    hi_b = min(n - half - 1, n - round(cfg['tail_guard_sec'] / cfg['hop_sec']))
    min_body = round(cfg['min_body_sec'] / cfg['hop_sec'])
    if hi_a < lo_a or hi_b < lo_a + min_body:
        raise ValueError(f'track too short for a {cfg["min_body_sec"]} s loop')
    cache = {}

    def win(i, step):
        k = (i, step)
        if k not in cache:
            zl, ml = _znorm(lv[i - half:i + half:step])
            zo, _ = _znorm(on[i - half:i + half:step])
            cache[k] = (zl, zo, ml)
        return cache[k]

    def score(a, b, step):
        za, oa, ma = win(a, step)
        zb, ob, mb = win(b, step)
        m = len(za)
        c = (sum(map(float.__mul__, za, zb)) + sum(map(float.__mul__, oa, ob))) / (2 * m)
        c -= abs(ma - mb) / 20       # 1 per 20 dB of level difference
        if phrase > 0:
            x = (b - a) / phrase
            c -= 2 * abs(x - round(x)) * float(cfg.get('phrase_weight', 0))
        return c + (b - a) * cfg['hop_sec'] * float(cfg.get('length_bonus', 0))

    step = max(1, int(cfg['coarse_hops']))
    best = max(((score(a, b, 2), a, b) for a in range(lo_a, hi_a + 1, step)
                for b in range(a + min_body, hi_b + 1, step)), default=None)
    _, a0, b0 = best
    best = max((score(a, b, 1), a, b) for a in range(max(lo_a, a0 - step), min(hi_a, a0 + step) + 1)
               for b in range(max(a0 + min_body, b0 - step), min(hi_b, b0 + step) + 1))
    env_score, a, b = best
    a, b = a * hop, b * hop
    # Sample-level: slide b so its waveform lines up with the waveform at a.
    r, w = round(cfg['refine_ms'] / 1000 * rate), min(2048, a)
    ref = [float(v) for v in mono[a - w:a + w]]
    rn = math.sqrt(sum(v * v for v in ref)) or 1.0
    top = (-2.0, b)
    for off in range(-r, r + 1):
        lo = b + off - w
        if lo < 0 or b + off + w > len(mono):
            continue
        seg = mono[lo:b + off + w]
        sn = math.sqrt(sum(v * v for v in seg)) or 1.0
        c = sum(map(float.__mul__, ref, map(float, seg))) / (rn * sn)
        if c > top[0]:
            top = (c, b + off)
    beats = (top[1] - a) / rate / beat
    return {'start': a, 'end': top[1], 'env_score': round(env_score, 4), 'wave_corr': round(top[0], 4),
            'bpm': round(60 / beat, 2), 'beat_corr': beat_corr, 'body_beats': round(beats, 3)}


def cut_loop(pcm, channels, rate, start, end, xfade_sec):
    """Frames [start, end) of interleaved PCM whose last xfade frames fade (sin^2 / cos^2, constant gain) from the
    material before `end` into the material before `start`, so playing the body on repeat has no seam."""
    x = min(round(xfade_sec * rate), start, end - start)
    body = pcm[start * channels:end * channels]
    base = (end - start - x) * channels
    for i in range(x):
        fi = math.sin(math.pi / 2 * (i + 0.5) / x) ** 2
        for c in range(channels):
            tail = pcm[(end - x + i) * channels + c]
            pre = pcm[(start - x + i) * channels + c]
            body[base + i * channels + c] = max(-32768, min(32767, round(tail * (1 - fi) + pre * fi)))
    return body, x


def seam(body, channels, rate):
    """How the end of a loop body meets its start: level on each side (20 ms), the sample step at the wrap against the
    usual step nearby, and the quietest 20 ms window within 200 ms of the wrap (a gap would show here)."""
    mono = [sum(body[i * channels:(i + 1) * channels]) / channels for i in range(len(body) // channels)]
    n, w = len(mono), max(1, round(0.02 * rate))
    wrap = mono[-round(0.2 * rate):] + mono[:round(0.2 * rate)]
    mid = len(wrap) // 2
    steps = sorted(abs(wrap[i] - wrap[i - 1]) for i in range(1, len(wrap)) if i != mid)
    usual = steps[len(steps) // 2] or 1.0
    quiet = min(rms(wrap, i, i + w) for i in range(0, len(wrap) - w, w))
    return {'before_dbfs': db(rms(mono, n - w, n)), 'after_dbfs': db(rms(mono, 0, w)),
            'step_ratio': round(abs(mono[0] - mono[-1]) / usual, 2), 'min_dbfs_near_wrap': db(quiet),
            'body_dbfs': db(rms(mono))}


def godot_bin(env=os.environ):
    exe = env.get('GODOT_BIN') or shutil.which('godot')
    if not exe:
        raise SystemExit('loop needs Godot: set GODOT_BIN')
    return exe


def godot_qoa(wav, dst, frames, godot):
    """Godot saves the WAV as a QOA AudioStreamWAV resource looping forward over all `frames` (tools/music_loop.gd)."""
    import tempfile
    with tempfile.TemporaryDirectory(prefix='kestrel-loop-') as tmp:
        (Path(tmp) / 'project.godot').write_text('config_version=5\n')
        shutil.copy(LOOP_GD, Path(tmp) / 'music_loop.gd')
        cp = subprocess.run([godot, '--headless', '--path', tmp, '--script', 'res://music_loop.gd', '--', str(wav),
                             str(dst), str(frames)], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=300)
    line = next((x for x in cp.stdout.decode('utf-8', 'replace').splitlines() if x.startswith('MUSIC_LOOP ')), None)
    if cp.returncode or line is None:
        raise SystemExit('Godot could not save the loop: ' + cp.stdout.decode('utf-8', 'replace')[-400:])
    return json.loads(line[len('MUSIC_LOOP '):])


def make_loops(p, only='all', cache=CACHE, work=WORK, game_audio=GAME_AUDIO, decoder=decode_pcm, saver=None,
               env=os.environ):
    """Cut and install a loop for every accepted music original with loop true (offline)."""
    cache, cfg = Path(cache), p['loop']
    ledger = Ledger(cache / 'ledger.json', p)
    acc = accepted(ledger)
    doc = {'schema': 1, 'note': 'Written by tools/elevenlabs.py loop (KES-C-49): each music loop is frames [start, end) '
           'of its accepted original, the last crossfade_sec crossfaded into the frames before start; see '
           'art/elevenlabs.json loop_note.', 'loops': load_loops(cache)}
    saver = saver or (lambda wav, dst, frames: godot_qoa(wav, dst, frames, godot_bin(env)))
    out = {}
    for cid, c in p.get('music', {}).items():
        if (only != 'all' and cid != only) or not c.get('loop'):
            continue
        src = cache / f'{cid}.mp3'
        if cid not in acc or not src.is_file():
            out[cid] = 'no accepted original'
            continue
        rate = int(cfg.get('rate', 44100))
        dec = decoder(src, rate, 2)
        if dec is None:
            raise SystemExit('loop needs ffmpeg or afconvert to decode the original')
        pcm, name = dec
        mono = [pcm[2 * i] + pcm[2 * i + 1] for i in range(len(pcm) // 2)]
        pt = find_loop(mono, rate, cfg)
        body, x = cut_loop(pcm, 2, rate, pt['start'], pt['end'], cfg['crossfade_sec'])
        frames = len(body) // 2
        wav = Path(work) / cid / 'loop.wav'
        wav.parent.mkdir(parents=True, exist_ok=True)
        with wave.open(str(wav), 'wb') as w:
            w.setnchannels(2)
            w.setsampwidth(2)
            w.setframerate(rate)
            w.writeframes(body.tobytes())
        m = seam(body, 2, rate)
        # The same numbers on the uncut original across the start point: what "no seam" looks like there.
        k = round(0.2 * rate) * 2
        ref = seam(pcm[pt['start'] * 2:pt['start'] * 2 + k] + pcm[pt['start'] * 2 - k:pt['start'] * 2], 2, rate)
        ref.pop('body_dbfs')
        lo, hi = cfg['gain_db_range']
        dst = Path(game_audio) / 'music' / f'{cid}.res'
        dst.parent.mkdir(parents=True, exist_ok=True)
        info = saver(wav, dst, frames)
        data = dst.read_bytes()
        doc['loops'][cid] = {
            'source': src.name, 'source_sha256': sha(src.read_bytes()), 'decoder': name, 'rate': rate, 'channels': 2,
            'start_frame': pt['start'], 'end_frame': pt['end'], 'start_sec': round(pt['start'] / rate, 3),
            'end_sec': round(pt['end'] / rate, 3), 'frames': frames, 'sec': round(frames / rate, 3),
            'crossfade_frames': x, 'env_score': pt['env_score'], 'wave_corr': pt['wave_corr'], 'bpm': pt['bpm'],
            'beat_corr': pt['beat_corr'], 'body_beats': pt['body_beats'], 'seam': m, 'seam_reference': ref,
            'gain_db': round(max(lo, min(hi, cfg['target_rms_dbfs'] - m['body_dbfs'])), 1),
            'wav_sha256': sha(wav.read_bytes()), 'file': f'res://assets/audio/music/{dst.name}', 'sha256': sha(data),
            'bytes': len(data), 'format': info.get('format'), 'godot': info.get('godot')}
        out[cid] = doc['loops'][cid]
    write_json(cache / 'loops.json', doc)
    return {'loops': out, 'provider_requests': 0}


# ---------------------------------------------------------------- ambient loops (KES-C-120)
def load_ambient(cache=CACHE):
    f = Path(cache) / 'ambient.json'
    return json.loads(f.read_text(encoding='utf-8')).get('loops', {}) if f.is_file() else {}


def ambient_loop(pcm, channels, rate, trim_sec, xfade_sec, start_sec=None):
    """A seamless loop from a whole take: drop trim_sec at both ends (encoder padding, any fade; start_sec instead at
    the start when given), keep frames [a, b) and crossfade the material right after b into the first xfade frames
    (constant gain), so the end of the body runs on into its start. Returns (body, a, b, xfade frames)."""
    n = len(pcm) // channels
    x = round(xfade_sec * rate)
    a = round((trim_sec if start_sec is None else start_sec) * rate)
    b = n - round(trim_sec * rate) - x
    if b - a < 2 * x:
        raise ValueError('take too short for the crossfade')
    body = pcm[a * channels:b * channels]
    for i in range(x):
        fi = math.sin(math.pi / 2 * (i + 0.5) / x) ** 2        # 0 -> 1: from the material after b into the body
        for c in range(channels):
            k = i * channels + c
            tail = pcm[(b + i) * channels + c]
            body[k] = max(-32768, min(32767, round(tail * (1 - fi) + body[k] * fi)))
    return body, a, b, x


def lowpass(pcm, channels, rate, hz, passes=1):
    """RBJ biquad low-pass (Q 0.707) on interleaved 16-bit PCM, in place; passes in series (12 dB/octave each)."""
    w0 = 2 * math.pi * hz / rate
    alpha = math.sin(w0) / (2 * 0.7071)
    cw = math.cos(w0)
    a0 = 1 + alpha
    b0, b1, b2 = (1 - cw) / 2 / a0, (1 - cw) / a0, (1 - cw) / 2 / a0
    a1, a2 = -2 * cw / a0, (1 - alpha) / a0
    n = len(pcm) // channels
    for c in range(channels):
        xs = [float(pcm[i * channels + c]) for i in range(n)]
        for _ in range(passes):
            x1 = x2 = y1 = y2 = 0.0
            out = []
            for x in xs:
                y = b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
                x2, x1, y2, y1 = x1, x, y1, y
                out.append(y)
            xs = out
        for i in range(n):
            pcm[i * channels + c] = max(-32768, min(32767, round(xs[i])))
    return pcm


def make_ambient(p, only='all', cache=CACHE, game_audio=GAME_AUDIO, decoder=decode_pcm):
    """Write the game's ambient loop for every accepted ambient original (profile ambient) and ambient.json."""
    cache, cfg = Path(cache), p['ambient']
    acc = accepted(Ledger(cache / 'ledger.json', p))
    loops = load_ambient(cache)
    out = {}
    rate, ch = int(cfg['rate']), int(cfg['channels'])
    for cid, c in p['cues'].items():
        theme = c.get('ambient')
        if not theme or (only != 'all' and cid != only):
            continue
        src = cache / f'{cid}.mp3'
        if cid not in acc or not src.is_file():
            out[cid] = 'no accepted original'
            continue
        dec = decoder(src, rate, ch)
        if dec is None:
            raise SystemExit('ambient needs ffmpeg or afconvert to decode the original')
        pcm, name = dec
        if c.get('ambient_lowpass_hz'):          # before the cut, so the crossfade joins filtered material
            lowpass(pcm, ch, rate, float(c['ambient_lowpass_hz']), int(c.get('ambient_lowpass_passes', 1)))
        body, a, b, x = ambient_loop(pcm, ch, rate, cfg['trim_sec'], cfg['crossfade_sec'], c.get('ambient_start_sec'))
        lo, hi = cfg['gain_db_range']
        before = db(rms(body))
        gain = round(max(lo, min(hi, float(c.get('ambient_target_rms_dbfs', cfg['target_rms_dbfs'])) - before)), 1)
        g = 10 ** (gain / 20)
        for i in range(len(body)):
            body[i] = max(-32768, min(32767, round(body[i] * g)))
        m = seam(body, ch, rate)
        dst = Path(game_audio) / 'ambient' / f'{theme}.wav'
        dst.parent.mkdir(parents=True, exist_ok=True)
        with wave.open(str(dst), 'wb') as w:
            w.setnchannels(ch)
            w.setsampwidth(2)
            w.setframerate(rate)
            w.writeframes(body.tobytes())
        dst.with_name(dst.name + '.import').write_text('[remap]\n\nimporter="keep"\n', encoding='utf-8')
        data = dst.read_bytes()
        loops[cid] = {'theme': theme, 'source': src.name, 'source_sha256': sha(src.read_bytes()), 'decoder': name,
                      'rate': rate, 'channels': ch, 'lowpass_hz': c.get('ambient_lowpass_hz'),
                      'lowpass_passes': int(c.get('ambient_lowpass_passes', 1)) if c.get('ambient_lowpass_hz') else 0,
                      'start_frame': a, 'end_frame': b, 'crossfade_frames': x,
                      'frames': len(body) // ch, 'sec': round(len(body) / ch / rate, 3), 'source_rms_dbfs': before,
                      'gain_db': gain, 'seam': m, 'peak_dbfs': db(max(abs(v) for v in body) or 1),
                      'file': f'res://assets/audio/ambient/{dst.name}', 'sha256': sha(data), 'bytes': len(data)}
        out[cid] = loops[cid]
    write_json(cache / 'ambient.json', {'schema': 1, 'note': 'Written by tools/elevenlabs.py ambient (KES-C-120): each '
               'ambient loop is frames [start, end) of its accepted original with the frames after end crossfaded into '
               'its start, evened out by gain_db; see art/elevenlabs.json ambient_note.', 'loops': loops})
    return {'ambient': out, 'provider_requests': 0}


# ---------------------------------------------------------------- install into the game
def load_mixes(mixes_json=MIXES_JSON, mix_profile=None):
    """KES-C-69 layered WAVs from tools/sfx_mix.py (mixes.json rows) and the originals they retire."""
    rows = json.loads(Path(mixes_json).read_text(encoding='utf-8')).get('cues', {}) if Path(mixes_json).is_file() else {}
    prof = json.loads(Path(mix_profile).read_text(encoding='utf-8')) if mix_profile and Path(mix_profile).is_file() else {}
    return rows, set(prof.get('retired', []))


def install(p, check=False, cache=CACHE, game_audio=GAME_AUDIO, clips_json=CLIPS_JSON, mixes_json=None, mix_profile=None):
    """Sound effects ship as byte copies of their originals; music ships as its loop (loops.json) when it has one.
    Retired cues (profile retired) stay in art/source but are not installed. KES-C-69: a sound effect with a layered
    WAV (art/source/sfx_mix/mixes.json) ships that WAV instead of its original, and originals the mix profile retires
    (art/sfx_mix.json retired) are not installed; the originals stay in art/source as layer sources."""
    cache, game_audio = Path(cache), Path(game_audio)
    music = set(p.get('music', {}))
    retired = set(p.get('retired', {}))
    loops = load_loops(cache)
    clips = {}
    problems = []
    if mixes_json is None and Path(cache) == CACHE:      # the repository's own cache: its mixes too
        mixes_json, mix_profile = MIXES_JSON, MIX_PROFILE
    mixes, mix_retired = load_mixes(mixes_json, mix_profile) if mixes_json else ({}, set())
    for cue, m in sorted(mixes.items()):
        f = game_audio / m['file'].removeprefix('res://assets/audio/')
        clips[cue] = {'file': m['file'], 'sha256': m['sha256'], 'bytes': m['bytes'], 'sec': m['sec'], 'loop': False}
        if not f.is_file() or sha(f.read_bytes()) != m['sha256']:
            problems.append(f'{f.name} missing or differs from mixes.json; run tools/sfx_mix.py build')
    for f in sorted(cache.glob('*.mp3')):
        if f.stem in retired or (f.stem not in music and (f.stem in mixes or f.stem in mix_retired
                                                          or p['cues'].get(f.stem, {}).get('layer')
                                                          or p['cues'].get(f.stem, {}).get('ambient'))):
            continue        # KES-C-69: layers and mixed cues ship as the WAVs above; KES-C-120: ambient as its loop
        data = f.read_bytes()
        info = mp3_info(data)
        sub = 'music' if f.stem in music else 'sfx'
        lp = loops.get(f.stem) if f.stem in music else None
        if lp is not None:
            dst = game_audio / 'music' / f'{f.stem}.res'
            clips[f.stem] = {'file': lp['file'], 'sha256': lp['sha256'], 'bytes': lp['bytes'], 'sec': lp['sec'],
                             'loop': True, 'gain_db': lp['gain_db']}
            if lp['source_sha256'] != sha(data):
                problems.append(f'{f.stem}: loops.json was cut from another take; run loop again')
            if not dst.is_file() or sha(dst.read_bytes()) != lp['sha256']:
                problems.append(f'{dst.name} missing or differs from loops.json; run loop again')
            continue
        dst = game_audio / sub / f.name
        loop = bool(p['music'][f.stem].get('loop')) if f.stem in music else bool(p['cues'].get(f.stem, {}).get('loop'))
        clips[f.stem] = {'file': f'res://assets/audio/{sub}/{f.name}', 'sha256': sha(data), 'bytes': len(data),
                         'sec': info['sec'], 'loop': loop}
        imp = dst.with_name(dst.name + '.import')
        if check:
            if not dst.is_file() or sha(dst.read_bytes()) != sha(data):
                problems.append(f'{dst.relative_to(ROOT) if dst.is_relative_to(ROOT) else dst} differs from art/source')
            if not imp.is_file() or 'importer="keep"' not in imp.read_text():
                problems.append(f'{imp.name} missing or not importer="keep"')
        else:
            dst.parent.mkdir(parents=True, exist_ok=True)
            dst.write_bytes(data)
            imp.write_text('[remap]\n\nimporter="keep"\n')
    doc = {'schema': 1, 'provider': 'elevenlabs', 'note': 'Written by tools/elevenlabs.py install from art/source/elevenlabs '
           '(KES-C-38; music loops KES-C-49) and the layered WAVs of tools/sfx_mix.py (KES-C-69). Cues not listed fall '
           'back to the synthesized tones in sfx.json.',
           'clips': clips}
    shipped = {c['file'].removeprefix('res://assets/audio/') for c in clips.values()}
    # KES-C-120: the ambient loops (ambient.json) are not clips (dungeon.json names them) but ship from here too.
    for cid, lp in load_ambient(cache).items():
        if cid not in p['cues'] or not p['cues'][cid].get('ambient'):
            continue        # retired loops (their records stay in ambient.json) are not shipped
        srcs = [(cid, lp['source_sha256'])]
        rel = lp['file'].removeprefix('res://assets/audio/')
        shipped.add(rel)
        f = game_audio / rel
        for scid, ssha in srcs:
            src = cache / f'{scid}.mp3'
            if not src.is_file() or ssha != sha(src.read_bytes()):
                problems.append(f'{cid}: ambient.json was made from another take of {scid}; run ambient again')
        if not f.is_file() or sha(f.read_bytes()) != lp['sha256']:
            problems.append(f'{f.name} missing or differs from ambient.json; run ambient again')
    extra = [f for f in ([g for ext in ('mp3', 'res', 'wav') for g in game_audio.glob(f'*/*.{ext}')] if game_audio.is_dir() else [])
             if f'{f.parent.name}/{f.name}' not in shipped and f.parent.name not in NOT_ELEVENLABS]
    if check:
        have = json.loads(Path(clips_json).read_text(encoding='utf-8')) if Path(clips_json).is_file() else None
        if have != doc:
            problems.append(f'{Path(clips_json).name} does not match art/source/elevenlabs')
        for f in extra:
            problems.append(f'{f.name} in game/assets/audio has no accepted original')
    else:
        for f in extra:
            f.unlink()
            f.with_name(f.name + '.import').unlink(missing_ok=True)
        write_json(clips_json, doc)
    return {'ok': not problems, 'problems': problems, 'clips': sorted(clips), 'provider_requests': 0}


# ---------------------------------------------------------------- apicheck
def apicheck(p, fetch=None):
    """Every endpoint / field this tool sends must exist in the public spec. Public, no key, nothing generated."""
    raw = fetch() if fetch else urllib.request.urlopen(p['api_doc'], timeout=60).read()
    spec = json.loads(raw)
    S = spec['components']['schemas']

    def res(s):
        return S[s['$ref'].split('/')[-1]] if '$ref' in s else s

    problems = []
    for job_kind, path in (('sfx', SFX_PATH), ('music', MUSIC_PATH)):
        op = spec['paths'].get(path, {}).get('post')
        if not op:
            problems.append(f'no POST {path}')
            continue
        params = {x['name'] for x in op.get('parameters', [])}
        for q in ('output_format', 'xi-api-key'):
            if q not in params:
                problems.append(f'{path}: no parameter {q}')
        props = res(op['requestBody']['content']['application/json']['schema']).get('properties', {})
        sample = next((j['body'] for j in jobs(p) if j['kind'] == job_kind), {})
        for k in sample:
            if k not in props:
                problems.append(f'{path}: no body field {k}')
        model = sample.get('model_id')
        enum = res(props.get('model_id', {})).get('enum', [])
        if model and enum and model not in enum:
            problems.append(f'{path}: model {model} not in {enum}')
    if 'get' not in spec['paths'].get(SUB_PATH, {}):
        problems.append(f'no GET {SUB_PATH}')
    hdrs = spec['paths'].get(SFX_PATH, {}).get('post', {}).get('responses', {}).get('200', {}).get('headers', {})
    if 'character-cost' not in hdrs:
        problems.append('sound generation no longer documents the character-cost header')
    return {'ok': not problems, 'problems': problems, 'spec_sha256': sha(raw), 'profile_spec_sha256': p['api_doc_sha256'],
            'provider_requests': 0}


CARD_RE = re.compile(r'^KES-C-\d+$')


def check_card(card):
    """Every ledger entry is booked to a card; nothing is sent or written without one."""
    if not card or not CARD_RE.match(card):
        raise SystemExit(f'needs --card KES-C-<n> (the card the calls are booked to), got {card!r}; nothing was sent')
    return card


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    ap.add_argument('--card', help='run --live / accept / adjust: card the ledger entries are booked to, e.g. KES-C-76')
    sp = ap.add_subparsers(dest='cmd', required=True)
    sp.add_parser('plan').add_argument('--cue', default='all')
    r = sp.add_parser('run')
    r.add_argument('--cue', default='all')
    r.add_argument('--live', action='store_true')
    r.add_argument('--takes', type=int)
    a = sp.add_parser('accept')
    a.add_argument('--cue', required=True)
    a.add_argument('--take', type=int, required=True)
    d = sp.add_parser('adjust')
    d.add_argument('--cue', required=True)
    d.add_argument('--credits', type=int, required=True, help='signed correction, e.g. -7250')
    d.add_argument('--note', required=True)
    sp.add_parser('loop').add_argument('--cue', default='all')
    sp.add_parser('ambient').add_argument('--cue', default='all')
    sp.add_parser('install').add_argument('--check', action='store_true')
    sp.add_parser('verify')
    sp.add_parser('report')
    sp.add_parser('apicheck')
    args = ap.parse_args(argv)
    p = load_profile()
    p['run_card'] = args.card
    ledger = Ledger(CACHE / 'ledger.json', p)
    if args.cmd == 'plan' or (args.cmd == 'run' and not args.live):
        out = plan(p, args.cue, ledger)
    elif args.cmd == 'run':
        out = run_live(p, args.cue, args.takes)
    elif args.cmd == 'accept':
        out = switch(p, args.cue, args.take)
    elif args.cmd == 'adjust':
        out = adjust(p, args.cue, args.credits, args.note)
    elif args.cmd == 'loop':
        out = make_loops(p, args.cue)
    elif args.cmd == 'ambient':
        out = make_ambient(p, args.cue)
    elif args.cmd == 'install':
        out = install(p, args.check)
    elif args.cmd == 'verify':
        out = verify(p)
    elif args.cmd == 'report':
        out = report(p)
    else:
        out = apicheck(p)
    print(json.dumps(out, indent=1, ensure_ascii=False))
    return 0 if out.get('ok', True) is not False else 1


if __name__ == '__main__':
    sys.exit(main())

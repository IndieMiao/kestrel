"""ElevenLabs sound effects and battle music (KES-C-38; profile art/elevenlabs.json; approval Q-34).

Dry-run by default: no network, no credentials, provider_requests 0.
  plan                         call list, credit ceilings, USD estimate and budget check (offline)
  run [--cue <id>|all] [--live] [--takes N]
                               generate every cue that has no accepted original yet: up to N takes each,
                               the first take that passes the acceptance check is accepted into
                               art/source/elevenlabs/<cue>.mp3; resumable (accepted cues are skipped)
  adjust --cue <id> --credits <n> --note <text>
                               append a signed correction to a cue's booked credits (offline)
  accept --cue <id> --take <n> replace a cue's accepted original with another kept take (offline, e.g. after
                               the owner listened); the ledger records the switch
  install [--check]            copy the accepted originals to game/assets/audio/ (importer "keep") and write
                               game/data/audio_clips.json; --check only compares (offline)
  verify                       re-hash the cache and match each accepted original with its ledger entry (offline)
  report                       calls, takes, credits and USD per cue from the ledger (offline)
  apicheck                     fetch the public OpenAPI spec (no key, nothing generated) and confirm every
                               endpoint, query parameter and body field this tool sends exists
--live reads the key only from the file named by ELEVENLABS_API_KEY_FILE, else ~/.config/kestrel/elevenlabs-api-key
(profile key_file_env / key_file_default), never from a plain environment variable. The key goes only into the
xi-api-key header of requests to api_hosts; it is never written or printed, and error text is redacted before it is
stored. Every attempt (failures and budget stops too) is appended to the ledger art/source/elevenlabs/ledger.json
with prompt, model, request / output hashes, credits and USD.
"""
import argparse
import hashlib
import json
import math
import os
import shutil
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from array import array
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PROFILE_PATH = ROOT / 'art/elevenlabs.json'
CACHE = ROOT / 'art/source/elevenlabs'
WORK = ROOT / 'art/work/elevenlabs'
GAME_AUDIO = ROOT / 'game/assets/audio'
CLIPS_JSON = ROOT / 'game/data/audio_clips.json'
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
        body = {'text': f"{c['text']}; {p['style']}", 'duration_seconds': float(c['sec']),
                'prompt_influence': float(c.get('prompt_influence', p['prompt_influence'])),
                'model_id': p['sfx_model'], 'loop': bool(c.get('loop', False))}
        out.append({'cue': cid, 'kind': 'sfx', 'path': SFX_PATH, 'sec': float(c['sec']), 'loop': body['loop'],
                    'body': body})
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


def plan(p, only='all', ledger=None):
    rate = usd_per_credit(p)
    js = jobs(p, only)
    takes = int(p['takes'])
    credits = sum(ceiling_credits(p, j) for j in js)
    spent = ledger.spent() if ledger else 0.0
    rows = [{'cue': j['cue'], 'kind': j['kind'], 'sec': j['sec'], 'ceiling_credits': ceiling_credits(p, j)} for j in js]
    out = {'provider': 'elevenlabs', 'provider_requests': 0, 'cues': len(js), 'calls_min': len(js),
           'calls_max': len(js) * takes, 'ceiling_credits_min': credits, 'ceiling_credits_max': credits * takes,
           'usd_per_credit': rate, 'budget_usd': p['budget_usd'], 'stop_margin_usd': p['stop_margin_usd'],
           'spent_usd': spent, 'jobs': rows}
    if rate is None:
        out['estimate_usd_max'] = None
        out['budget_ok'] = None
        out['note'] = 'plan price unknown (profile plan.usd_per_month / credits_per_month): --live refuses until set'
    else:
        out['estimate_usd_max'] = round(credits * takes * rate, 4)
        out['budget_ok'] = spent + credits * takes * rate <= p['budget_usd'] - p['stop_margin_usd']
    return out


# ---------------------------------------------------------------- ledger + budget
class Ledger:
    def __init__(self, path, profile):
        self.path = Path(path)
        self.profile = profile
        self.data = json.loads(self.path.read_text(encoding='utf-8')) if self.path.is_file() else {
            'schema': 1, 'provider': 'elevenlabs', 'card': profile.get('card'), 'budget_usd': profile['budget_usd'],
            'stop_margin_usd': profile['stop_margin_usd'], 'entries': []}

    @property
    def entries(self):
        return self.data['entries']

    def spent(self):
        return round(sum(e.get('cost_usd') or 0 for e in self.entries), 6)

    def credits(self):
        return sum(e.get('credits') or 0 for e in self.entries)

    def limit(self):
        return round(self.profile['budget_usd'] - self.profile['stop_margin_usd'], 6)

    def check(self, need_usd):
        if self.spent() + need_usd > self.limit():
            raise BudgetStop(f'spent ${self.spent():.4f} + ceiling ${need_usd:.4f} would pass ${self.limit():.2f} '
                             f'(budget ${self.profile["budget_usd"]} - margin ${self.profile["stop_margin_usd"]}); '
                             'stopped before the call')

    def add(self, entry):
        self.entries.append(entry)
        self.save()

    def save(self):
        self.data['spent_usd'] = self.spent()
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


def ffmpeg_pcm(path, rate=22050):
    """Mono 16-bit PCM via ffmpeg, or None when ffmpeg is missing."""
    exe = shutil.which('ffmpeg')
    if not exe:
        return None
    cp = subprocess.run([exe, '-v', 'error', '-i', str(path), '-f', 's16le', '-ac', '1', '-ar', str(rate), '-'],
                        stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=60)
    if cp.returncode:
        raise ValueError('ffmpeg cannot decode: ' + cp.stderr.decode('utf-8', 'replace')[:200])
    a = array('h')
    a.frombytes(cp.stdout[:len(cp.stdout) // 2 * 2])
    return a, rate


def level(pcm, rate):
    """Peak dBFS and leading silence (seconds below -40 dBFS)."""
    if not pcm:
        return {'peak_dbfs': None, 'lead_silence_sec': None}
    peak = max(abs(v) for v in pcm) or 1
    gate = 32767 * 10 ** (-40 / 20)
    lead = next((n for n, v in enumerate(pcm) if abs(v) > gate), len(pcm))
    return {'peak_dbfs': round(20 * math.log10(peak / 32767), 2), 'lead_silence_sec': round(lead / rate, 3)}


def accept_check(p, job, data, path=None, decoder=ffmpeg_pcm):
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
        if info['peak_dbfs'] is None or info['peak_dbfs'] < a['min_peak_dbfs']:
            probs.append(f'too quiet: peak {info["peak_dbfs"]} dBFS < {a["min_peak_dbfs"]}')
        elif job['kind'] == 'sfx' and info['lead_silence_sec'] > a['max_lead_silence_sec']:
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


def counter_delta(before, after):
    """Account credits used between two subscription reads, or None when either is missing."""
    if not before or not after or before.get('character_count') is None or after.get('character_count') is None:
        return None
    return after['character_count'] - before['character_count']


def run_live(p, only='all', takes=None, key=None, transport=urllib_transport, sleep=time.sleep, cache=CACHE,
             work=WORK, decoder=ffmpeg_pcm, env=os.environ):
    rate = usd_per_credit(p)
    if rate is None:
        raise SystemExit('plan price unknown: set plan.usd_per_month and plan.credits_per_month in art/elevenlabs.json '
                         'from the owner\'s reply (KES-C-38 H-15) before --live')
    key = key or read_key(p, env)
    ledger = Ledger(Path(cache) / 'ledger.json', p)
    api = Api(p, key, transport, sleep)
    takes = int(takes or p['takes'])
    done = accepted(ledger)
    summary = {'provider': 'elevenlabs', 'key_source': 'file', 'started': now(), 'cues': {}, 'stopped': None}
    sub = api.subscription()
    summary['subscription_before'] = sub
    for job in jobs(p, only):
        cid = job['cue']
        if cid in done:
            summary['cues'][cid] = 'already accepted'
            continue
        result = 'rejected'
        for take in range(1, takes + 1):
            need = ceiling_credits(p, job)
            entry = {'time': now(), 'cue': cid, 'take': take, 'kind': job['kind'], 'endpoint': job['path'],
                     'model': job['body']['model_id'], 'prompt': job['body'].get('text') or job['body'].get('prompt'),
                     'request': job['body'], 'request_sha256': sha(canonical(job['body'])),
                     'output_format': p['output_format'], 'ceiling_credits': need}
            try:
                ledger.check(need * rate)
                used = ledger.credits()
                if p.get('max_credits') is not None and used + need > p['max_credits']:
                    raise BudgetStop(f'this card used {used} credits + ceiling {need} would pass max_credits '
                                     f'{p["max_credits"]} (account shared with sensen); stopped before the call')
                if sub['character_limit'] is not None and sub['character_count'] + need > sub['character_limit']:
                    raise BudgetStop(f'account credits {sub["character_count"]}/{sub["character_limit"]} + ceiling '
                                     f'{need} would pass the plan limit (no overage); stopped before the call')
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
                ledger.add(entry)
                continue
            attempts = api.attempts
            after = api.try_subscription()
            header = hdrs.get('character-cost')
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
    summary.update(finished=now(), provider_requests=api.requests, spent_usd=ledger.spent(), subscription_after=sub)
    write_hashes(cache)
    if accepted(ledger):
        write_license(p, cache, summary['subscription_before'])
    return summary


LICENSE_TEXT = '''# ElevenLabs 音效与音乐原件 · 授权说明（KES-C-38）

- 来源：本目录的 .mp3 由 tools/elevenlabs.py 调用 ElevenLabs 接口生成（音效 {sfx_path}，模型 {sfx_model}；
  音乐 {music_path}，模型 {music_model}）。每个文件的提示词、模型、请求与输出哈希、花费见 ledger.json，哈希见 hashes.json。
- 账号：项目所有者本人开通的 ElevenLabs 账号（拍板 KES-Q-34），首次生成时套餐 {tier}，记录于 {date}。
- 授权依据：ElevenLabs 服务条款规定付费套餐的生成内容可以商用；免费套餐只可非商用并须署名。本项目要求使用付费套餐
  （KES-C-38 H-15）。条款原文未存档于仓库，以 ElevenLabs 当时的条款为准；如套餐降为免费，这些原件不得用于对外发布的版本。
- 未使用第三方游戏的原始音频，也没有上传任何私有素材作为输入；提示词只描述声音。
- 游戏内用的是 game/assets/audio/ 下的逐字节副本（tools/elevenlabs.py install），不依赖重新生成。
'''


def write_license(p, cache, sub):
    f = Path(cache) / 'LICENSE.md'
    if f.is_file():
        return
    f.write_text(LICENSE_TEXT.format(sfx_path=SFX_PATH, sfx_model=p['sfx_model'], music_path=MUSIC_PATH,
                                     music_model=p['music_model'], tier=(sub or {}).get('tier') or '未知',
                                     date=now()), encoding='utf-8')


def switch(p, cue, take, cache=CACHE, work=WORK):
    ledger = Ledger(Path(cache) / 'ledger.json', p)
    src = Path(work) / cue / f'take-{take}.mp3'
    if not src.is_file():
        raise SystemExit(f'no kept take {src}')
    data = src.read_bytes()
    hit = [e for e in ledger.entries if e.get('cue') == cue and e.get('status') == 'ok' and e.get('output_sha256') == sha(data)]
    if not hit:
        raise SystemExit(f'{src} is not a ledgered take of {cue}')
    (Path(cache) / f'{cue}.mp3').write_bytes(data)
    ledger.add({'time': now(), 'cue': cue, 'take': take, 'status': 'switch', 'output_sha256': sha(data), 'cost_usd': 0,
                'file': f'{cue}.mp3'})
    write_hashes(cache)
    return {'cue': cue, 'take': take, 'output_sha256': sha(data)}


def adjust(p, cue, credits, note, cache=CACHE):
    """Append a correction to a cue's booked credits (e.g. a call booked at its ceiling, once the account counter
    shows the real charge). The original entry stays; report and spent_usd add the correction."""
    rate = usd_per_credit(p)
    if rate is None:
        raise SystemExit('plan price unknown')
    ledger = Ledger(Path(cache) / 'ledger.json', p)
    if not any(e.get('cue') == cue and e.get('status') == 'ok' for e in ledger.entries):
        raise SystemExit(f'no ledgered call for {cue}')
    entry = {'time': now(), 'cue': cue, 'take': None, 'status': 'adjust', 'credits': int(credits),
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
    if ledger.spent() > p['budget_usd']:
        problems.append(f'spent ${ledger.spent()} > budget ${p["budget_usd"]}')
    for e in ledger.entries:
        if any(k in e for k in ('key', 'api_key', 'xi-api-key')):
            problems.append('ledger entry carries a key field')
    if (cache / 'ledger.json').is_file() and acc and not (cache / 'LICENSE.md').is_file():
        problems.append('accepted originals without LICENSE.md')
    return {'ok': not problems, 'problems': problems, 'originals': len(hashes), 'spent_usd': ledger.spent(),
            'provider_requests': 0}


def report(p, cache=CACHE):
    ledger = Ledger(Path(cache) / 'ledger.json', p)
    rows = {}
    for e in ledger.entries:
        r = rows.setdefault(e['cue'], {'calls': 0, 'failed': 0, 'rejected': 0, 'credits': 0, 'usd': 0.0, 'accepted': None})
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
    return {'cues': rows, 'missing': missing, 'spent_usd': ledger.spent(), 'budget_usd': p['budget_usd'],
            'provider_requests': 0}


# ---------------------------------------------------------------- install into the game
def install(p, check=False, cache=CACHE, game_audio=GAME_AUDIO, clips_json=CLIPS_JSON):
    cache, game_audio = Path(cache), Path(game_audio)
    music = set(p.get('music', {}))
    clips = {}
    problems = []
    for f in sorted(cache.glob('*.mp3')):
        data = f.read_bytes()
        info = mp3_info(data)
        sub = 'music' if f.stem in music else 'sfx'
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
           '(KES-C-38). Cues not listed fall back to the synthesized tones in sfx.json.', 'clips': clips}
    if check:
        have = json.loads(Path(clips_json).read_text(encoding='utf-8')) if Path(clips_json).is_file() else None
        if have != doc:
            problems.append(f'{Path(clips_json).name} does not match art/source/elevenlabs')
        for f in game_audio.glob('*/*.mp3') if game_audio.is_dir() else []:
            if f.stem not in clips:
                problems.append(f'{f.name} in game/assets/audio has no accepted original')
    else:
        for f in game_audio.glob('*/*.mp3') if game_audio.is_dir() else []:
            if f.stem not in clips:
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


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split('\n')[0])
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
    sp.add_parser('install').add_argument('--check', action='store_true')
    sp.add_parser('verify')
    sp.add_parser('report')
    sp.add_parser('apicheck')
    args = ap.parse_args(argv)
    p = load_profile()
    ledger = Ledger(CACHE / 'ledger.json', p)
    if args.cmd == 'plan' or (args.cmd == 'run' and not args.live):
        out = plan(p, args.cue, ledger)
    elif args.cmd == 'run':
        out = run_live(p, args.cue, args.takes)
    elif args.cmd == 'accept':
        out = switch(p, args.cue, args.take)
    elif args.cmd == 'adjust':
        out = adjust(p, args.cue, args.credits, args.note)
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

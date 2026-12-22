"""Layered sound effects and loudness (KES-C-69); profile art/sfx_mix.json.

Every sound effect the game plays is a mono 16-bit WAV built here from layers: band-limited chip oscillators
(square / pulse / triangle / sine / saw with pitch sweeps, arpeggio notes, bit crush), white or NES-style LFSR noise,
and samples (an accepted ElevenLabs original, decoded with ffmpeg or macOS afconvert). The layers are summed, filtered,
lightly saturated, given an optional short room, then levelled: the loudest 100 ms (K-weighted, BS.1770 filters) is
brought to the cue's target_db and a look-ahead limiter keeps every sample under peak_db. Offline, no network.

  build [--cue <id>|all]   render cues into game/assets/audio/sfx/<cue>.wav (importer "keep") and record hashes and
                           measurements in art/source/sfx_mix/mixes.json; tools/elevenlabs.py install ships them
  check                    rebuild every cue in memory and compare with the committed WAVs and mixes.json
                           (sample tolerance: decoders differ by machine); cues whose samples cannot be decoded here
                           are only hash-checked
  measure <file>...        print the measurements of audio files (any format ffmpeg / afconvert decodes)
  compare --out <dir> [--before-ref <git ref>]
                           audition pack: before / after / A-B WAV per cue as heard in game (runtime gains applied),
                           and report.md with the measurements
  burst --timeline <json> [--out <wav>] [--clips <audio_clips.json>]
                           mix a cue timeline (game/tests/c69_sound.gd --out) at the voices' own volume and pitch;
                           prints the peak before any bus limiter (absolute clip paths allowed, for a before state)
"""
import argparse
import hashlib
import json
import math
import shutil
import struct
import subprocess
import sys
import tempfile
import wave
from array import array
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PROFILE_PATH = ROOT / 'art/sfx_mix.json'
MIXES = ROOT / 'art/source/sfx_mix/mixes.json'
WAVES = ('square', 'pulse25', 'pulse12', 'triangle', 'sine', 'saw')
LAYER_KEYS = {'kind', 'at', 'sec', 'gain_db', 'wave', 'f0', 'f1', 'sweep_sec', 'curve', 'notes', 'mode', 'src',
              'offset', 'speed', 'attack', 'hold', 'decay', 'fade', 'lp', 'hp', 'lp_to', 'crush', 'drive', 'vibrato', 'norm'}
POST_KEYS = {'hp', 'lp', 'drive', 'room'}


def sha(data):
    return hashlib.sha256(data).hexdigest()


def canonical(obj):
    return json.dumps(obj, sort_keys=True, ensure_ascii=False, separators=(',', ':'))


def load_profile(path=PROFILE_PATH):
    return json.loads(Path(path).read_text(encoding='utf-8'))


def write_json(path, obj):
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(obj, indent=1, ensure_ascii=False, sort_keys=True) + '\n', encoding='utf-8')


def db_to_lin(d):
    return 10.0 ** (d / 20.0)


def lin_to_db(x):
    return 20.0 * math.log10(max(x, 1e-12))


# ---------------------------------------------------------------- decoding
def _riff_float(data):
    """Mono float samples from a RIFF WAV (16-bit PCM or 32-bit float)."""
    if data[:4] != b'RIFF' or data[8:12] != b'WAVE':
        raise ValueError('not a RIFF WAVE file')
    i, fmt, body = 12, None, None
    while i + 8 <= len(data):
        cid, size = data[i:i + 4], struct.unpack('<I', data[i + 4:i + 8])[0]
        chunk = data[i + 8:i + 8 + size]
        if cid == b'fmt ':
            tag, ch, rate, _, _, bits = struct.unpack('<HHIIHH', chunk[:16])
            if tag == 0xFFFE and len(chunk) >= 26:
                tag = struct.unpack('<H', chunk[24:26])[0]
            fmt = (tag, ch, rate, bits)
        elif cid == b'data':
            body = chunk
        i += 8 + size + (size & 1)
    if fmt is None or body is None:
        raise ValueError('WAV without fmt or data')
    tag, ch, rate, bits = fmt
    if tag == 1 and bits == 16:
        a = array('h')
        a.frombytes(body[:len(body) // 2 * 2])
        vals = [v / 32768.0 for v in a]
    elif tag == 3 and bits == 32:
        a = array('f')
        a.frombytes(body[:len(body) // 4 * 4])
        vals = list(a)
    else:
        raise ValueError(f'unsupported WAV format tag {tag} / {bits} bit')
    if ch > 1:
        vals = [sum(vals[k:k + ch]) / ch for k in range(0, len(vals) - ch + 1, ch)]
    return vals, rate


def decoder_name():
    return 'ffmpeg' if shutil.which('ffmpeg') else ('afconvert' if shutil.which('afconvert') else None)


def decode(path, rate):
    """Mono float samples of any audio file at rate (overs above full scale kept), or None without a decoder."""
    path = Path(path)
    data = path.read_bytes()
    if data[:4] == b'RIFF':
        vals, r = _riff_float(data)
        if r == rate:
            return vals
    exe = shutil.which('ffmpeg')
    if exe:
        cp = subprocess.run([exe, '-v', 'error', '-i', str(path), '-f', 'f32le', '-ac', '1', '-ar', str(rate), '-'],
                            stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=120)
        if cp.returncode:
            raise ValueError('ffmpeg cannot decode: ' + cp.stderr.decode('utf-8', 'replace')[:200])
        a = array('f')
        a.frombytes(cp.stdout[:len(cp.stdout) // 4 * 4])
        return list(a)
    if shutil.which('afconvert'):
        with tempfile.TemporaryDirectory(prefix='kestrel-mix-') as tmp:
            out = Path(tmp) / 'pcm.wav'
            cp = subprocess.run(['afconvert', '-f', 'WAVE', '-d', f'LEF32@{rate}', '-c', '1', str(path), str(out)],
                                stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=120)
            if cp.returncode:
                raise ValueError('afconvert cannot decode: ' + cp.stderr.decode('utf-8', 'replace')[:200])
            vals, r = _riff_float(out.read_bytes())
            if r != rate:
                raise ValueError('afconvert gave another rate')
            return vals
    return None


def write_wav(path, samples, rate):
    """16-bit mono PCM; returns the file bytes."""
    a = array('h', (max(-32767, min(32767, int(round(v * 32767.0)))) for v in samples))
    if sys.byteorder != 'little':
        a.byteswap()
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    with wave.open(str(path), 'wb') as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(rate)
        w.writeframes(a.tobytes())
    return path.read_bytes()


def quantize(samples):
    """What write_wav stores, as floats (for in-memory comparison)."""
    return [max(-32767, min(32767, int(round(v * 32767.0)))) / 32767.0 for v in samples]


# ---------------------------------------------------------------- filters
def biquad_coefs(kind, f, q, rate, gain_db=0.0):
    f = min(max(f, 10.0), rate * 0.45)
    w0 = 2 * math.pi * f / rate
    cw, sw = math.cos(w0), math.sin(w0)
    alpha = sw / (2 * q)
    if kind == 'lowpass':
        b = ((1 - cw) / 2, 1 - cw, (1 - cw) / 2)
        a = (1 + alpha, -2 * cw, 1 - alpha)
    elif kind == 'highpass':
        b = ((1 + cw) / 2, -(1 + cw), (1 + cw) / 2)
        a = (1 + alpha, -2 * cw, 1 - alpha)
    elif kind == 'bandpass':    # constant 0 dB peak gain
        b = (alpha, 0.0, -alpha)
        a = (1 + alpha, -2 * cw, 1 - alpha)
    else:
        raise ValueError(kind)
    return (b[0] / a[0], b[1] / a[0], b[2] / a[0], a[1] / a[0], a[2] / a[0])


def biquad(x, coefs):
    b0, b1, b2, a1, a2 = coefs
    y = [0.0] * len(x)
    x1 = x2 = y1 = y2 = 0.0
    for i, v in enumerate(x):
        o = b0 * v + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
        x2, x1, y2, y1 = x1, v, y1, o
        y[i] = o
    return y


def lowpass(x, f, rate, q=0.7071):
    return biquad(x, biquad_coefs('lowpass', f, q, rate))


def highpass(x, f, rate, q=0.7071):
    return biquad(x, biquad_coefs('highpass', f, q, rate))


def lowpass_sweep(x, f0, f1, rate, q=0.7071, block=32):
    """Low-pass whose cutoff glides exponentially from f0 to f1 over the buffer."""
    n = len(x)
    y = [0.0] * n
    x1 = x2 = y1 = y2 = 0.0
    ratio = f1 / f0
    for s in range(0, n, block):
        b0, b1, b2, a1, a2 = biquad_coefs('lowpass', f0 * ratio ** (s / max(1, n)), q, rate)
        for i in range(s, min(n, s + block)):
            v = x[i]
            o = b0 * v + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
            x2, x1, y2, y1 = x1, v, y1, o
            y[i] = o
    return y


# ---------------------------------------------------------------- measuring
def k_weight(x, rate):
    """BS.1770 K-weighting at any rate (libebur128's derivation; at 48 kHz it gives the standard's coefficients)."""
    f0, g, q = 1681.974450955533, 3.999843853973347, 0.7071752369554196
    k = math.tan(math.pi * f0 / rate)
    vh = 10 ** (g / 20)
    vb = vh ** 0.4996667741545416
    a0 = 1 + k / q + k * k
    shelf = ((vh + vb * k / q + k * k) / a0, 2 * (k * k - vh) / a0, (vh - vb * k / q + k * k) / a0,
             2 * (k * k - 1) / a0, (1 - k / q + k * k) / a0)
    f0, q = 38.13547087602444, 0.5003270373238773
    k = math.tan(math.pi * f0 / rate)
    a0 = 1 + k / q + k * k
    hp = (1.0, -2.0, 1.0, 2 * (k * k - 1) / a0, (1 - k / q + k * k) / a0)
    return biquad(biquad(x, shelf), hp)


def measure(x, rate):
    """sec, sample peak (dBFS), loud_db (loudest 100 ms window, K-weighted, LUFS scale), full_db (whole clip, ungated),
    harsh_pct (share of the energy in 2-5 kHz, where a clang or a buzz sits), tail_pct (energy after the first
    150 ms) and lead_ms (time to first sample above -40 dBFS)."""
    n = len(x)
    if n == 0:
        return {'sec': 0.0, 'peak_db': None, 'loud_db': None, 'full_db': None, 'harsh_pct': 0.0, 'tail_pct': 0.0,
                'lead_ms': None}
    peak = max(abs(v) for v in x)
    k = k_weight(x, rate)
    sq = [v * v for v in k]
    win, hop = int(0.1 * rate), int(0.01 * rate)
    pre = [0.0]
    for v in sq:
        pre.append(pre[-1] + v)
    best = 0.0
    for s in range(0, max(1, n - win + 1), hop):
        e = min(n, s + win)
        best = max(best, (pre[e] - pre[s]) / win)
    if n < win:
        best = pre[n] / win
    total = sum(v * v for v in x) or 1e-30
    band = lowpass(lowpass(highpass(highpass(x, 2000, rate), 2000, rate), 5000, rate), 5000, rate)   # 24 dB/oct edges
    harsh = sum(v * v for v in band) / total
    t150 = int(0.15 * rate)
    tail = sum(v * v for v in x[t150:]) / total
    gate = db_to_lin(-40)
    lead = next((i for i, v in enumerate(x) if abs(v) > gate), n)
    return {'sec': round(n / rate, 3), 'peak_db': round(lin_to_db(peak), 2),
            'loud_db': round(-0.691 + 10 * math.log10(max(best, 1e-30)), 2),
            'full_db': round(-0.691 + 10 * math.log10(max(pre[n] / n, 1e-30)), 2),
            'harsh_pct': round(100 * harsh, 1), 'tail_pct': round(100 * tail, 1), 'lead_ms': round(1000 * lead / rate, 1)}


# ---------------------------------------------------------------- synthesis
class Rng:
    """Deterministic LCG: the same recipe gives the same samples everywhere."""

    def __init__(self, seed):
        self.s = seed & 0x7FFFFFFF or 1

    def next(self):
        self.s = (self.s * 1103515245 + 12345) & 0x7FFFFFFF
        return self.s / 0x3FFFFFFF - 1.0


def seed_of(*parts):
    return int(sha('/'.join(str(p) for p in parts).encode())[:8], 16)


def _blep(t, dt):
    if t < dt:
        t /= dt
        return t + t - t * t - 1.0
    if t > 1.0 - dt:
        t = (t - 1.0) / dt
        return t * t + t + t + 1.0
    return 0.0


def osc(wave_name, freqs, rate):
    """Band-limited (polyBLEP) oscillator over a per-sample frequency list."""
    duty = {'square': 0.5, 'pulse25': 0.25, 'pulse12': 0.125}.get(wave_name)
    out = [0.0] * len(freqs)
    ph = 0.0
    for i, f in enumerate(freqs):
        dt = min(f / rate, 0.45)
        if wave_name == 'sine':
            v = math.sin(2 * math.pi * ph)
        elif wave_name == 'saw':
            v = 2 * ph - 1 - _blep(ph, dt)
        elif duty is not None:
            v = (1.0 if ph < duty else -1.0) + _blep(ph, dt) - _blep((ph - duty) % 1.0, dt)
        elif wave_name == 'triangle':   # harmonics fall as 1/n^2: aliasing stays low without band-limiting
            v = 4.0 * abs(ph - 0.5) - 1.0
        else:
            raise ValueError(wave_name)
        out[i] = v
        ph += dt
        if ph >= 1.0:
            ph -= 1.0
    return out


def sweep(f0, f1, n, sweep_n, curve=1.0):
    f0 = max(1.0, f0)
    ratio = max(1.0, f1) / f0
    out = [0.0] * n
    for i in range(n):
        u = min(1.0, i / max(1, sweep_n)) ** curve
        out[i] = f0 * ratio ** u
    return out


def envelope(n, rate, attack=0.002, hold=0.0, decay=None, fade=0.004):
    """Linear attack, hold, then an exponential fall reaching -60 dB after decay seconds (none: flat), and a short
    linear fade at the very end so a layer never stops on a step."""
    a = max(1, int(attack * rate))
    h = int(hold * rate)
    f = max(1, int(fade * rate))
    k = (math.log(1000.0) / (decay * rate)) if decay else 0.0
    out = [0.0] * n
    for i in range(n):
        if i < a:
            g = i / a
        elif i < a + h or not k:
            g = 1.0
        else:
            g = math.exp(-k * (i - a - h))
        if i >= n - f:
            g *= (n - i) / f
        out[i] = g
    return out


def noise(mode, freqs, rate, rng):
    """White noise, or the NES 15-bit LFSR (long mode) clocked at freqs: the classic 8-bit crunch / explosion."""
    n = len(freqs)
    out = [0.0] * n
    if mode == 'white':
        for i in range(n):
            out[i] = rng.next()
        return out
    reg = 1
    acc = 0.0
    v = 1.0
    for i in range(n):
        acc += freqs[i] / rate
        while acc >= 1.0:
            acc -= 1.0
            bit = (reg ^ (reg >> 1)) & 1
            reg = (reg >> 1) | (bit << 14)
            v = 1.0 if reg & 1 else -1.0
        out[i] = v
    return out


def crush(x, bits, hold):
    """Bit depth and sample-and-hold: the 8-bit grain."""
    q = 2 ** (bits - 1) if bits else 0
    out = [0.0] * len(x)
    cur = 0.0
    for i, v in enumerate(x):
        if hold <= 1 or i % hold == 0:
            cur = round(v * q) / q if q else v
        out[i] = cur
    return out


def drive(x, amount):
    if amount <= 0:
        return x
    k = 1.0 + amount
    norm = math.tanh(k)
    return [math.tanh(k * v) / norm for v in x]


def resample(x, speed):
    if speed == 1.0:
        return list(x)
    n = int(len(x) / speed)
    out = [0.0] * n
    for i in range(n):
        p = i * speed
        j = int(p)
        fr = p - j
        a = x[j] if j < len(x) else 0.0
        b = x[j + 1] if j + 1 < len(x) else 0.0
        out[i] = a + (b - a) * fr
    return out


def room(x, rate, mix, sec):
    """Small Schroeder room (four combs, two all-passes) for a tail; sec is the comb decay to -60 dB."""
    combs = [int(d * rate / 44100) for d in (1116, 1188, 1277, 1356)]
    aps = [int(d * rate / 44100) for d in (556, 441)]
    tail = int(sec * rate * 0.6)
    n = len(x) + tail
    src = list(x) + [0.0] * tail
    wet = [0.0] * n
    for d in combs:
        g = 10 ** (-3 * d / (sec * rate))
        buf = [0.0] * d
        lp = 0.0
        for i in range(n):
            o = buf[i % d]
            lp = o * 0.6 + lp * 0.4
            buf[i % d] = src[i] + lp * g
            wet[i] += o * 0.25
    for d in aps:
        buf = [0.0] * d
        for i in range(n):
            b = buf[i % d]
            v = wet[i]
            buf[i % d] = v + b * 0.5
            wet[i] = b - v * 0.5
    return [src[i] + mix * wet[i] for i in range(n)]


def limit(x, ceiling, rate, look_ms=1.5, release_ms=60.0):
    """Look-ahead peak limiter: gain falls before a peak arrives and recovers exponentially; no sample above ceiling."""
    n = len(x)
    la = max(1, int(look_ms * rate / 1000))
    need = [min(1.0, ceiling / abs(v)) if abs(v) > ceiling else 1.0 for v in x]
    # running minimum over [i, i + la]
    from collections import deque
    win = [1.0] * n
    dq = deque()
    for i in range(n + la):
        if i < n:
            while dq and need[dq[-1]] >= need[i]:
                dq.pop()
            dq.append(i)
        j = i - la
        if j >= 0:
            while dq and dq[0] < j:
                dq.popleft()
            win[j] = need[dq[0]] if dq else 1.0
    rel = 1.0 - math.exp(-1.0 / (release_ms * rate / 1000))
    g = 1.0
    out = [0.0] * n
    for i in range(n):
        target = win[i]
        g = target if target < g else g + (target - g) * rel
        out[i] = max(-ceiling, min(ceiling, x[i] * g))
    return out


def render_layer(cue, k, L, rate, sources):
    at = int(float(L.get('at', 0)) * rate)
    kind = L['kind']
    if kind == 'sample':
        src = sources.get(L['src'])
        if src is None:
            return at, None
        # leading silence (below -40 dBFS) is cut so the sound starts on its event, then the offset applies
        gate = db_to_lin(-40)
        lead = next((i for i, v in enumerate(src) if abs(v) > gate), 0)
        off = max(0, lead - int(0.002 * rate)) + int(float(L.get('offset', 0)) * rate)
        body = resample(src[off:], float(L.get('speed', 1.0)))
        n = min(len(body), int(float(L['sec']) * rate)) if 'sec' in L else len(body)
        x = body[:n]
        if L.get('norm') and x:     # peak to full scale first, so gain_db sets the layer against the synth layers
            pk = max(abs(v) for v in x) or 1.0
            x = [v / pk for v in x]
    else:
        n = int(float(L['sec']) * rate)
        if kind == 'tone':
            if L.get('notes'):
                x = [0.0] * n
                for step, (semi, n_at, n_sec) in enumerate(L['notes']):
                    f = float(L['f0']) * 2 ** (float(semi) / 12)
                    s, m = int(float(n_at) * rate), int(float(n_sec) * rate)
                    freqs = sweep(f, f * float(L.get('f1', L['f0'])) / float(L['f0']), m,
                                  int(float(L.get('sweep_sec', n_sec)) * rate), float(L.get('curve', 1.0)))
                    if L.get('vibrato'):
                        vr, vd = L['vibrato']
                        freqs = [fq * 2 ** (vd / 1200 * math.sin(2 * math.pi * vr * i / rate)) for i, fq in enumerate(freqs)]
                    body = osc(L['wave'], freqs, rate)
                    env = envelope(m, rate, float(L.get('attack', 0.002)), float(L.get('hold', 0)), L.get('decay'),
                                   float(L.get('fade', 0.004)))
                    for i in range(m):
                        if s + i < n:
                            x[s + i] += body[i] * env[i]
                env = None
            else:
                freqs = sweep(float(L['f0']), float(L.get('f1', L['f0'])), n,
                              int(float(L.get('sweep_sec', L['sec'])) * rate), float(L.get('curve', 1.0)))
                if L.get('vibrato'):
                    vr, vd = L['vibrato']
                    freqs = [fq * 2 ** (vd / 1200 * math.sin(2 * math.pi * vr * i / rate)) for i, fq in enumerate(freqs)]
                x = osc(L['wave'], freqs, rate)
        elif kind == 'noise':
            freqs = sweep(float(L.get('f0', 8000)), float(L.get('f1', L.get('f0', 8000))), n,
                          int(float(L.get('sweep_sec', L['sec'])) * rate), float(L.get('curve', 1.0)))
            x = noise(L.get('mode', 'white'), freqs, rate, Rng(seed_of(cue, k)))
        else:
            raise ValueError(f'{cue}: layer kind {kind}')
    if L.get('crush'):
        x = crush(x, int(L['crush'][0]), int(L['crush'][1]))
    if L.get('hp'):
        x = highpass(x, float(L['hp']), rate)
    if L.get('lp_to'):
        x = lowpass_sweep(x, float(L['lp']), float(L['lp_to']), rate)
    elif L.get('lp'):
        x = lowpass(x, float(L['lp']), rate)
    if L.get('drive'):
        x = drive(x, float(L['drive']))
    if not (kind == 'tone' and L.get('notes')):
        env = envelope(len(x), rate, float(L.get('attack', 0.002 if kind != 'sample' else 0.0005)), float(L.get('hold', 0)),
                       L.get('decay'), float(L.get('fade', 0.004)))
        x = [a * b for a, b in zip(x, env)]
    g = db_to_lin(float(L.get('gain_db', 0)))
    return at, [v * g for v in x]


def render(cue, recipe, rate, peak_db, sources):
    """(samples, info): layers summed, post chain, levelled to target_db, limited under peak_db."""
    parts, missing = [], []
    for k, L in enumerate(recipe['layers']):
        at, x = render_layer(cue, k, L, rate, sources)
        if x is None:
            missing.append(L['src'])
            continue
        parts.append((at, x))
    if not parts:
        return None, {'missing': missing}
    n = max(at + len(x) for at, x in parts)
    mix = [0.0] * n
    for at, x in parts:
        for i, v in enumerate(x):
            mix[at + i] += v
    post = recipe.get('post', {})
    if post.get('hp'):
        mix = highpass(mix, float(post['hp']), rate)
    if post.get('lp'):
        mix = lowpass(mix, float(post['lp']), rate)
    if post.get('drive'):
        pk = max(abs(v) for v in mix) or 1.0
        mix = [v / pk for v in mix]
        mix = drive(mix, float(post['drive']))
    if post.get('room'):
        mix = room(mix, rate, float(post['room'][0]), float(post['room'][1]))
    # trim the tail below -66 dB of the peak, then fade the last 8 ms
    pk = max(abs(v) for v in mix) or 1.0
    gate = pk * db_to_lin(-66)
    end = n = len(mix)
    while end > 1 and abs(mix[end - 1]) < gate:
        end -= 1
    mix = mix[:min(n, end + int(0.01 * rate))]
    f = min(len(mix), int(0.008 * rate))
    for i in range(f):
        mix[len(mix) - 1 - i] *= i / f
    m0 = measure(mix, rate)
    gain = float(recipe['target_db']) - m0['loud_db']
    g = db_to_lin(gain)
    mix = [v * g for v in mix]
    mix = limit(mix, db_to_lin(float(recipe.get('peak_db', peak_db))), rate)
    mix = quantize(mix)
    return mix, {'missing': missing, 'level_gain_db': round(gain, 2)}


def check_recipe(cue, r, sources_known):
    problems = []
    if not isinstance(r.get('layers'), list) or not r['layers']:
        problems.append(f'{cue}: no layers')
        return problems
    if not -30 <= float(r.get('target_db', 0)) <= -8:
        problems.append(f'{cue}: target_db outside -30..-8')
    if 'peak_db' in r and not -12 <= float(r['peak_db']) <= -1:
        problems.append(f'{cue}: peak_db outside -12..-1')
    if set(r) - {'target_db', 'peak_db', 'layers', 'post', 'note', 'group'}:
        problems.append(f'{cue}: unknown keys {sorted(set(r) - {"target_db", "peak_db", "layers", "post", "note", "group"})}')
    if set(r.get('post', {})) - POST_KEYS:
        problems.append(f'{cue}: unknown post keys')
    end = 0.0
    for L in r['layers']:
        if set(L) - LAYER_KEYS:
            problems.append(f'{cue}: unknown layer keys {sorted(set(L) - LAYER_KEYS)}')
        kind = L.get('kind')
        if kind == 'tone':
            if L.get('wave') not in WAVES:
                problems.append(f'{cue}: wave {L.get("wave")}')
            for key in ('f0', 'f1'):
                if key in L and not 20 <= float(L[key]) <= 12000:
                    problems.append(f'{cue}: {key} outside 20..12000 Hz')
        elif kind == 'noise':
            if L.get('mode', 'white') not in ('white', 'lfsr'):
                problems.append(f'{cue}: noise mode')
        elif kind == 'sample':
            if L.get('src') not in sources_known:
                problems.append(f'{cue}: unknown sample source {L.get("src")}')
        else:
            problems.append(f'{cue}: layer kind {kind}')
        if kind != 'sample' and not 0 < float(L.get('sec', 0)) <= 4:
            problems.append(f'{cue}: layer sec outside 0..4')
        end = max(end, float(L.get('at', 0)) + float(L.get('sec', 0)))
    if end > 4.5:
        problems.append(f'{cue}: longer than 4.5 s')
    return problems


# ---------------------------------------------------------------- profile helpers
def source_paths(p):
    """Sample source name -> file: "el:<cue>" is the accepted ElevenLabs original art/source/elevenlabs/<cue>.mp3."""
    out = {}
    el = ROOT / p['sources']['el']
    for f in sorted(el.glob('*.mp3')):
        out['el:' + f.stem] = f
    return out


def needed_sources(p, cues):
    want = set()
    for c in cues:
        for L in p['cues'][c]['layers']:
            if L['kind'] == 'sample':
                want.add(L['src'])
    return sorted(want)


def load_sources(p, names, paths):
    out, hashes = {}, {}
    for nm in names:
        f = paths.get(nm)
        if f is None or not f.is_file():
            continue
        x = decode(f, int(p['rate']))
        if x is None:
            continue
        out[nm] = x
        hashes[nm] = sha(f.read_bytes())
    return out, hashes


def recipe_sha(p, cue):
    return sha(canonical({'rate': p['rate'], 'peak_db': p['peak_db'], 'recipe': p['cues'][cue]}).encode())


def select(p, only):
    if only == 'all':
        return sorted(p['cues'])
    if only not in p['cues']:
        raise SystemExit(f'unknown cue {only}')
    return [only]


# ---------------------------------------------------------------- commands
def build(p, only='all', out_dir=None, mixes_path=MIXES):
    out_dir = Path(out_dir) if out_dir else ROOT / p['out_dir']
    rate = int(p['rate'])
    cues = select(p, only)
    paths = source_paths(p)
    problems = []
    for c in cues:
        problems += check_recipe(c, p['cues'][c], paths)
    if problems:
        return {'ok': False, 'problems': problems}
    names = needed_sources(p, cues)
    sources, hashes = load_sources(p, names, paths)
    missing_dec = [nm for nm in names if nm in {k for k in paths} and nm not in sources]
    if missing_dec:
        return {'ok': False, 'problems': [f'cannot decode {nm} here (needs ffmpeg or afconvert)' for nm in missing_dec]}
    mixes = json.loads(Path(mixes_path).read_text(encoding='utf-8')) if Path(mixes_path).is_file() else {}
    rows = dict(mixes.get('cues', {}))
    for c in cues:
        x, info = render(c, p['cues'][c], rate, float(p['peak_db']), sources)
        if x is None:
            problems.append(f'{c}: every layer is missing')
            continue
        f = out_dir / f'{c}.wav'
        data = write_wav(f, x, rate)
        f.with_name(f.name + '.import').write_text('[remap]\n\nimporter="keep"\n')
        r = p['cues'][c]
        rows[c] = {'file': f'res://assets/audio/sfx/{c}.wav', 'sha256': sha(data), 'bytes': len(data),
                   'sec': round(len(x) / rate, 3), 'recipe_sha256': recipe_sha(p, c),
                   'sources': {nm: hashes[nm] for nm in needed_sources(p, [c]) if nm in hashes},
                   'missing_sources': info['missing'], 'level_gain_db': info['level_gain_db'],
                   'target_db': r['target_db'], 'group': r.get('group', ''), 'measure': measure(x, rate)}
    for c in list(rows):
        if c not in p['cues']:
            del rows[c]
    doc = {'schema': 1, 'card': p['card'], 'rate': rate, 'peak_db': p['peak_db'],
           'note': 'Written by tools/sfx_mix.py build from art/sfx_mix.json. measure: loud_db is the loudest 100 ms '
                   '(K-weighted, LUFS scale), harsh_pct the share of energy in 2-5 kHz, tail_pct the energy after 150 ms.',
           'decoder': decoder_name(), 'cues': rows}
    write_json(mixes_path, doc)
    return {'ok': not problems, 'problems': problems, 'built': cues}


def check(p, mixes_path=MIXES, out_dir=None, tol=0.004):
    """Every cue rebuilt in memory equals its committed WAV within tol (decoders differ by machine), and mixes.json
    matches the files and recipes."""
    out_dir = Path(out_dir) if out_dir else ROOT / p['out_dir']
    rate = int(p['rate'])
    problems, skipped = [], []
    if not Path(mixes_path).is_file():
        return {'ok': False, 'problems': ['no mixes.json; run build']}
    mixes = json.loads(Path(mixes_path).read_text(encoding='utf-8'))
    paths = source_paths(p)
    for c in sorted(p['cues']):
        problems += check_recipe(c, p['cues'][c], paths)
    if set(mixes['cues']) != set(p['cues']):
        problems.append(f'mixes.json cues differ from the profile: {sorted(set(mixes["cues"]) ^ set(p["cues"]))}')
    names = needed_sources(p, list(p['cues']))
    sources, hashes = load_sources(p, names, paths)
    for c in sorted(set(mixes['cues']) & set(p['cues'])):
        row = mixes['cues'][c]
        f = out_dir / f'{c}.wav'
        if not f.is_file() or sha(f.read_bytes()) != row['sha256']:
            problems.append(f'{c}.wav missing or differs from mixes.json')
            continue
        imp = f.with_name(f.name + '.import')
        if not imp.is_file() or 'importer="keep"' not in imp.read_text():
            problems.append(f'{c}.wav.import missing or not importer="keep"')
        if row['recipe_sha256'] != recipe_sha(p, c):
            problems.append(f'{c}: recipe changed since the last build')
            continue
        want = needed_sources(p, [c])
        for nm in want:
            if nm in hashes and row['sources'].get(nm) not in (None, hashes[nm]):
                problems.append(f'{c}: source {nm} changed since the last build')
        if any(nm not in sources for nm in want if nm in paths):
            skipped.append(c)
            continue
        x, _ = render(c, p['cues'][c], rate, float(p['peak_db']), sources)
        have = _riff_float(f.read_bytes())[0]
        if x is None or len(x) != len(have):
            problems.append(f'{c}: rebuild length {0 if x is None else len(x)} != {len(have)}')
            continue
        d = max(abs(a - b) for a, b in zip(x, have))
        if d > tol:
            problems.append(f'{c}: rebuild differs by {d:.4f}')
    return {'ok': not problems, 'problems': problems, 'skipped_no_decoder': skipped, 'cues': len(mixes['cues'])}


def runtime_gain_db(cue, clips, sfx):
    """The gain the game puts on a cue's voice (src/ui/sfx.gd voice): volume_db plus the clip gain_db, or for an old
    MP3 without one clip_volume_db."""
    c = clips.get(cue, {})
    g = float(sfx.get('volume_db', 0))
    if 'gain_db' in c:
        return g + float(c['gain_db'])
    if str(c.get('file', '')).endswith('.mp3'):
        return g + float(sfx.get('clip_volume_db', 0))
    return g


def clip_file(c, game=ROOT / 'game'):
    f = str(c['file'])
    return game / f.removeprefix('res://') if f.startswith('res://') else Path(f)


def clip_samples(cue, clips, sfx, rate, game=ROOT / 'game'):
    c = clips.get(cue)
    if not c:
        return None
    f = clip_file(c, game)
    if not f.is_file():
        return None
    return decode(f, rate)


def burst(timeline, clips, rate=44100, game=ROOT / 'game'):
    """Sum a cue timeline [[sec, cue, clip, pitch, volume_db], ...] (game/tests/c69_sound.gd: what battle_view hands
    its voices) from the clips' files; (samples, peak dBFS before any bus limiter, clips that had no file)."""
    cache, events, silent = {}, [], set()
    for t, cue, clip, pitch, vol in timeline:
        if clip not in cache:
            cache[clip] = clip_samples(clip, clips, None, rate, game)
        if cache[clip] is None:
            silent.add(clip)
            continue
        events.append((float(t), clip, float(pitch), float(vol)))
    if not events:
        return [], None, sorted(silent)
    end = max(t + len(cache[c]) / rate / p for t, c, p, _ in events)
    out = [0.0] * (int(end * rate) + 1)
    for t, c, p, vol in events:
        x = resample(cache[c], p) if p != 1.0 else cache[c]
        g = db_to_lin(vol)
        s = int(t * rate)
        for i, v in enumerate(x):
            if s + i < len(out):
                out[s + i] += v * g
    peak = max(abs(v) for v in out) if out else 0.0
    return out, round(lin_to_db(peak), 2), sorted(silent)


def git_show(ref, rel):
    cp = subprocess.run(['git', 'show', f'{ref}:{rel}'], cwd=ROOT, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    return cp.stdout if cp.returncode == 0 else None


def compare(p, out, before_ref='HEAD', after_clips=None):
    """Before / after audition files per cue as heard in game (the runtime gain applied, so loudness compares) and a
    report. Before: the clip the game played at before_ref for the same event (silence when it had none)."""
    out = Path(out)
    out.mkdir(parents=True, exist_ok=True)
    rate = int(p['rate'])
    sfx_now = json.loads((ROOT / 'game/data/sfx.json').read_text(encoding='utf-8'))
    clips_now = after_clips or json.loads((ROOT / 'game/data/audio_clips.json').read_text(encoding='utf-8'))['clips']
    old_clips_raw = git_show(before_ref, 'game/data/audio_clips.json')
    old_sfx_raw = git_show(before_ref, 'game/data/sfx.json')
    if old_clips_raw is None or old_sfx_raw is None:
        return {'ok': False, 'problems': [f'cannot read the before state at {before_ref}']}
    old_clips = json.loads(old_clips_raw)['clips']
    old_sfx = json.loads(old_sfx_raw)
    rows = []
    with tempfile.TemporaryDirectory(prefix='kestrel-cmp-') as tmp:
        for cue in sorted(p['cues']):
            before_cue = p.get('before_of', {}).get(cue, cue)
            bx = None
            if before_cue in old_clips:
                raw = git_show(before_ref, 'game/' + old_clips[before_cue]['file'].removeprefix('res://'))
                if raw is not None:
                    f = Path(tmp) / Path(old_clips[before_cue]['file']).name
                    f.write_bytes(raw)
                    bx = decode(f, rate)
            bgain = runtime_gain_db(before_cue, old_clips, old_sfx) if bx is not None else None
            ax = clip_samples(cue, clips_now, sfx_now, rate)
            again = runtime_gain_db(cue, clips_now, sfx_now)
            if ax is None:
                continue
            bh = [v * db_to_lin(bgain) for v in bx] if bx is not None else []
            ah = [v * db_to_lin(again) for v in ax]
            write_wav(out / f'{cue}.before.wav', bh or [0.0] * int(0.3 * rate), rate)
            write_wav(out / f'{cue}.after.wav', ah, rate)
            write_wav(out / f'{cue}.ab.wav', (bh or [0.0] * int(0.3 * rate)) + [0.0] * int(0.6 * rate) + ah, rate)
            rows.append({'cue': cue, 'before': before_cue if bx is not None else None,
                         'before_m': measure(bh, rate) if bh else None, 'after_m': measure(ah, rate)})
    bursts = compare_bursts(p, out, before_ref, old_clips, old_sfx_raw) if godot_bin() else None
    lines = ['# KES-C-69 音效改前改后对照', '',
             '每个音效三份：`<cue>.before.wav`（改前游戏里这个事件放的音，按当时的游戏音量；没有就是静音）、'
             '`<cue>.after.wav`（改后）、`<cue>.ab.wav`（先改前、停 0.6 秒、再改后）。数值按游戏里的实际音量算：'
             '峰值为样本峰值 dBFS，响度为最响 100 ms 的 K 加权响度（LUFS 刻度），2–5 kHz 为这一段（刺耳、打铁声所在）'
             '的能量占比，150 ms 后为拖尾能量占比。', '',
             '| 音效 | 改前用的 | 改前 时长 / 峰值 / 响度 / 2–5 kHz / 150 ms 后 | 改后 时长 / 峰值 / 响度 / 2–5 kHz / 150 ms 后 |',
             '|---|---|---|---|']

    def fmt(m):
        if not m:
            return '（无声）'
        return f"{m['sec']:.2f} s / {m['peak_db']:+.1f} / {m['loud_db']:.1f} / {m['harsh_pct']:.0f}% / {m['tail_pct']:.0f}%"
    for r in rows:
        lines.append(f"| {r['cue']} | {r['before'] or '—'} | {fmt(r['before_m'])} | {fmt(r['after_m'])} |")
    if bursts:
        lines += ['', '## 整局混音（同一场脚本对局，改前改后各放一遍）', '',
                  '`<run>.before.wav`、`<run>.after.wav`：game/tests/c69_sound.gd 的脚本对局，按游戏的选音规则和音量把'
                  '每个音效叠起来（不含音乐，未经总线限幅）。峰值是叠加后、限幅器之前的样本峰值。', '',
                  '| 对局 | 改前 音效数 / 峰值 / 整段响度 | 改后 音效数 / 峰值 / 整段响度 | 改后各音效次数 |', '|---|---|---|---|']
        for b in bursts:
            lines.append(f"| {b['run']} | {b['before_n']} / {b['before_peak']:+.1f} dBFS / {b['before_full']:.1f} | "
                         f"{b['after_n']} / {b['after_peak']:+.1f} dBFS / {b['after_full']:.1f} | {b['after_per']} |")
    (out / 'report.md').write_text('\n'.join(lines) + '\n', encoding='utf-8')
    return {'ok': True, 'out': str(out), 'cues': len(rows), 'rows': rows, 'bursts': bursts}


def godot_bin():
    import os
    return os.environ.get('GODOT_BIN') or shutil.which('godot')


def run_sound_tool(out_dir, sfx_cfg=None):
    args = [godot_bin(), '--headless', '--path', str(ROOT / 'game'), '--script', 'res://tests/c69_sound.gd', '--',
            '--out', str(out_dir)]
    if sfx_cfg:
        args += ['--sfx', str(sfx_cfg)]
    cp = subprocess.run(args, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=600)
    if cp.returncode:
        raise SystemExit('c69_sound.gd failed: ' + cp.stdout.decode('utf-8', 'replace')[-400:])
    return {f.stem: json.loads(f.read_text(encoding='utf-8'))['cues'] for f in sorted(Path(out_dir).glob('*.json'))}


def compare_bursts(p, out, before_ref, old_clips, old_sfx_raw):
    """The c69_sound.gd battles heard before (the sfx.json and clips at before_ref) and after, mixed offline."""
    rate = int(p['rate'])
    rows = []
    with tempfile.TemporaryDirectory(prefix='kestrel-burst-') as tmp:
        tmp = Path(tmp)
        clips = {}
        for cue, c in old_clips.items():
            if c['file'].startswith('res://assets/audio/sfx/'):
                raw = git_show(before_ref, 'game/' + c['file'].removeprefix('res://'))
                if raw is not None:
                    f = tmp / 'old' / Path(c['file']).name
                    f.parent.mkdir(parents=True, exist_ok=True)
                    f.write_bytes(raw)
                    clips[cue] = dict(c, file=str(f))
        cfg = json.loads(old_sfx_raw)
        cfg['clips'] = clips
        (tmp / 'before_sfx.json').write_text(json.dumps(cfg), encoding='utf-8')
        before = run_sound_tool(tmp / 'before', tmp / 'before_sfx.json')
        after = run_sound_tool(tmp / 'after')
        now_clips = json.loads((ROOT / 'game/data/audio_clips.json').read_text(encoding='utf-8'))['clips']
        for run in sorted(after):
            bx, bpk, _ = burst(before.get(run, []), clips, rate)
            ax, apk, _ = burst(after[run], now_clips, rate)
            write_wav(out / f'{run}.before.wav', [max(-1.0, min(1.0, v)) for v in bx], rate)
            write_wav(out / f'{run}.after.wav', [max(-1.0, min(1.0, v)) for v in ax], rate)
            per = {}
            for c in after[run]:
                per[c[1]] = per.get(c[1], 0) + 1
            rows.append({'run': run, 'before_n': len(before.get(run, [])), 'before_peak': bpk or -99.0,
                         'before_full': measure(bx, rate)['full_db'] or -99.0, 'after_n': len(after[run]),
                         'after_peak': apk or -99.0, 'after_full': measure(ax, rate)['full_db'] or -99.0,
                         'after_per': '、'.join(f'{k} {v}' for k, v in sorted(per.items(), key=lambda kv: -kv[1]))})
    return rows


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    sp = ap.add_subparsers(dest='cmd', required=True)
    sp.add_parser('build').add_argument('--cue', default='all')
    sp.add_parser('check')
    m = sp.add_parser('measure')
    m.add_argument('files', nargs='+')
    c = sp.add_parser('compare')
    c.add_argument('--out', required=True)
    c.add_argument('--before-ref', default='HEAD')
    b = sp.add_parser('burst')
    b.add_argument('--timeline', required=True)
    b.add_argument('--out')
    b.add_argument('--clips', default=str(ROOT / 'game/data/audio_clips.json'))
    args = ap.parse_args(argv)
    p = load_profile()
    if args.cmd == 'build':
        res = build(p, args.cue)
    elif args.cmd == 'check':
        res = check(p)
    elif args.cmd == 'measure':
        res = {f: measure(decode(f, int(p['rate'])) or [], int(p['rate'])) for f in args.files}
    elif args.cmd == 'compare':
        res = compare(p, args.out, args.before_ref)
        res.pop('rows', None)
    else:
        tl = json.loads(Path(args.timeline).read_text(encoding='utf-8'))
        clips = json.loads(Path(args.clips).read_text(encoding='utf-8'))['clips']
        x, peak, silent = burst(tl['cues'] if isinstance(tl, dict) else tl, clips, int(p['rate']))
        if args.out:
            write_wav(args.out, [max(-1.0, min(1.0, v)) for v in x], int(p['rate']))
        res = {'ok': True, 'peak_db': peak, 'sec': round(len(x) / int(p['rate']), 2), 'no_file': silent}
    print(json.dumps(res, indent=1, ensure_ascii=False))
    return 0 if res.get('ok', True) else 1


if __name__ == '__main__':
    sys.exit(main())

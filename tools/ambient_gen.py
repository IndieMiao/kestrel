"""KES-C-113 experiment: procedural ambient loops for the dungeon experiment (no paid generator).

    python3 tools/ambient_gen.py            # -> game/assets/audio/ambient/{jungle,dungeon}.wav

Pure Python (no numpy), seeded, so the same file comes out every time. 22050 Hz mono 16-bit, LEN
seconds, made seamless by rendering a little longer and cross-fading the tail into the head.
  jungle   crickets (pulsed 4.3 / 5.1 kHz trains), bird calls (short warbled sweeps), leaf rustle
           (band-limited noise breathing slowly)
  dungeon  far wind (low-passed brown noise, slow swells), water drips (plinks with a falling pitch
           and a quieter echo), a low cave hum
Peaks are normalised to PEAK dBFS. The game loops the file (AudioStreamWAV.LOOP_FORWARD).
"""
import argparse, math, random, struct, wave
from pathlib import Path

RATE = 22050
LEN = 16.0
XF = 1.0          # cross-fade seconds
PEAK = -6.0       # dBFS
OUT = Path(__file__).resolve().parent.parent / 'game' / 'assets' / 'audio' / 'ambient'


def onepole(xs, a):
    y = 0.0
    out = []
    for x in xs:
        y += a * (x - y)
        out.append(y)
    return out


def add(buf, at, sig):
    n = len(buf)
    for i, s in enumerate(sig):
        buf[(at + i) % n] += s


def env(n, att, rel):
    a = max(1, int(att * RATE))
    r = max(1, int(rel * RATE))
    return [min(1.0, i / a) * min(1.0, (n - i) / r) for i in range(n)]


def jungle(rng, n):
    buf = [0.0] * n
    # leaf rustle: noise, band-limited, breathing
    noise = [rng.uniform(-1, 1) for _ in range(n)]
    lo = onepole(noise, 0.25)
    lo2 = onepole(lo, 0.25)
    for i in range(n):
        b = lo[i] - lo2[i]
        breathe = 0.45 + 0.35 * math.sin(2 * math.pi * i / n * 3) + 0.2 * math.sin(2 * math.pi * i / n * 7 + 1)
        buf[i] += b * 0.22 * breathe
    # crickets: trains of pulses
    for f0, rate, gain in ((4300, 14.0, 0.09), (5100, 17.0, 0.06), (3900, 11.0, 0.05)):
        t = rng.uniform(0, 1.0)
        while t < n / RATE:
            train = rng.uniform(0.6, 1.6)
            k = 0
            while k / rate < train:
                at = int((t + k / rate) * RATE)
                m = int(0.035 * RATE)
                e = env(m, 0.004, 0.02)
                add(buf, at, [gain * e[j] * math.sin(2 * math.pi * f0 * j / RATE) for j in range(m)])
                k += 1
            t += train + rng.uniform(0.3, 1.4)
    # birds: warbled sweeps
    t = rng.uniform(0.2, 1.0)
    while t < n / RATE:
        calls = rng.randint(2, 5)
        base = rng.uniform(1800, 3200)
        for c in range(calls):
            m = int(rng.uniform(0.07, 0.16) * RATE)
            e = env(m, 0.01, 0.05)
            up = rng.choice((1, -1))
            ph = 0.0
            sig = []
            for j in range(m):
                x = j / m
                f = base * (1 + up * 0.35 * x) * (1 + 0.04 * math.sin(2 * math.pi * 38 * j / RATE))
                ph += 2 * math.pi * f / RATE
                sig.append(0.10 * e[j] * math.sin(ph))
            add(buf, int(t * RATE), sig)
            t += m / RATE + rng.uniform(0.04, 0.12)
        t += rng.uniform(1.4, 4.0)
    return buf


def dungeon(rng, n):
    buf = [0.0] * n
    # far wind: brown noise, low-passed, slow swells
    w = 0.0
    brown = []
    for _ in range(n):
        w = max(-1.0, min(1.0, w + rng.uniform(-0.02, 0.02)))
        brown.append(w)
    lo = onepole(onepole(brown, 0.05), 0.05)
    for i in range(n):
        swell = 0.5 + 0.3 * math.sin(2 * math.pi * i / n * 2 + 0.5) + 0.2 * math.sin(2 * math.pi * i / n * 5)
        buf[i] += lo[i] * 1.6 * swell
    # cave hum
    for i in range(n):
        buf[i] += 0.025 * math.sin(2 * math.pi * 55 * i / RATE) + 0.012 * math.sin(2 * math.pi * 110.5 * i / RATE)
    # drips: plinks with a falling pitch and an echo
    t = rng.uniform(0.1, 0.8)
    while t < n / RATE:
        f0 = rng.uniform(1100, 2100)
        m = int(0.12 * RATE)
        ph = 0.0
        sig = []
        for j in range(m):
            x = j / m
            f = f0 * (1.0 - 0.45 * x)
            ph += 2 * math.pi * f / RATE
            sig.append(0.28 * math.exp(-x * 7.0) * math.sin(ph))
        at = int(t * RATE)
        add(buf, at, sig)
        add(buf, at + int(0.13 * RATE), [s * 0.35 for s in sig])
        add(buf, at + int(0.29 * RATE), [s * 0.15 for s in sig])
        t += rng.uniform(0.6, 2.6)
    return buf


def render(fn, seed):
    rng = random.Random(seed)
    n = int(LEN * RATE)
    x = int(XF * RATE)
    buf = fn(rng, n + x)
    # the tail past n cross-fades into the head: the loop point has no click
    out = buf[:n]
    for i in range(x):
        k = i / x
        out[i] = out[i] * k + buf[n + i] * (1 - k)
    peak = max(abs(s) for s in out) or 1.0
    g = 10 ** (PEAK / 20) / peak
    return [max(-1.0, min(1.0, s * g)) for s in out]


def write(path, xs):
    path.parent.mkdir(parents=True, exist_ok=True)
    with wave.open(str(path), 'wb') as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(b''.join(struct.pack('<h', int(round(s * 32767))) for s in xs))


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    ap.add_argument('--out', type=Path, default=OUT)
    a = ap.parse_args(argv)
    for name, fn, seed in (('jungle', jungle, 1131), ('dungeon', dungeon, 1132)):
        xs = render(fn, seed)
        p = a.out / (name + '.wav')
        write(p, xs)
        imp = p.with_suffix('.wav.import')
        imp.write_text('[remap]\n\nimporter="keep"\n', encoding='utf-8')
        print(p, '%.1f s' % (len(xs) / RATE), 'peak %.1f dBFS' % (20 * math.log10(max(abs(s) for s in xs))))


if __name__ == '__main__':
    main()

"""Tests for tools/sfx_mix.py (KES-C-69 layered sound effects and loudness) and its hand-off to
tools/elevenlabs.py install, plus the committed profile, WAVs and mixes.json.
  python3 tools/test_sfx_mix.py"""
import copy
import json
import math
import shutil
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import elevenlabs as el  # noqa: E402
import sfx_mix as m  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
RATE = 44100


def sine(f, sec, amp=1.0, rate=RATE):
    return [amp * math.sin(2 * math.pi * f * i / rate) for i in range(int(sec * rate))]


class Dsp(unittest.TestCase):
    def test_loudness_of_a_full_scale_sine(self):
        # BS.1770: a 997 Hz sine at full scale reads -3.01 LUFS.
        r = m.measure(sine(997, 1.0), RATE)
        self.assertAlmostEqual(r['loud_db'], -3.01, delta=0.15)
        self.assertAlmostEqual(r['full_db'], -3.01, delta=0.15)
        self.assertAlmostEqual(r['peak_db'], 0.0, delta=0.01)
        self.assertLess(r['harsh_pct'], 1)
        hi = m.measure(sine(3200, 1.0), RATE)
        self.assertGreater(hi['harsh_pct'], 50, 'a 3.2 kHz tone sits in the harsh band (-6 dB band edges)')

    def test_loudest_window(self):
        x = sine(500, 1.0, 0.05) + sine(500, 0.1, 0.5) + sine(500, 0.5, 0.05)
        r = m.measure(x, RATE)
        self.assertAlmostEqual(r['loud_db'], m.measure(sine(500, 1.0, 0.5), RATE)['loud_db'], delta=0.5)
        self.assertLess(r['full_db'], r['loud_db'] - 6)
        self.assertGreater(r['tail_pct'], 10)

    def test_limiter_never_passes_its_ceiling(self):
        x = [v * (1 + 2 * (i % 997 < 30)) for i, v in enumerate(sine(220, 0.5, 0.6))]
        ceil = m.db_to_lin(-3)
        y = m.limit(x, ceil, RATE)
        self.assertLessEqual(max(abs(v) for v in y), ceil + 1e-12)
        self.assertEqual(len(y), len(x))
        quiet = sine(220, 0.2, 0.1)
        self.assertEqual(m.limit(quiet, ceil, RATE), quiet, 'under the ceiling: untouched')

    def test_lfsr_and_envelope(self):
        n = m.noise('lfsr', [4000.0] * 4410, RATE, m.Rng(1))
        self.assertEqual(set(n), {1.0, -1.0})
        self.assertGreater(sum(a != b for a, b in zip(n, n[1:])), 100)
        env = m.envelope(4410, RATE, attack=0.002, decay=0.05)
        self.assertEqual(env[0], 0.0)
        self.assertAlmostEqual(max(env), 1.0, delta=0.01)
        self.assertLess(env[int(0.052 * RATE)], 0.0015, 'reaches -60 dB after decay seconds')
        self.assertLess(env[-1], 0.01)

    def test_osc_is_bounded_and_band_limited(self):
        for w in m.WAVES:
            x = m.osc(w, [440.0] * 4410, RATE)
            self.assertLessEqual(max(abs(v) for v in x), 1.3, w)
        sq = m.osc('square', [3000.0] * RATE, RATE)
        naive = [1.0 if (3000 * i / RATE) % 1 < 0.5 else -1.0 for i in range(RATE)]
        # polyBLEP: less energy far above the fundamental's harmonics than the naive square
        hp = lambda x: sum(v * v for v in m.highpass(x, 15000, RATE))
        self.assertLess(hp(sq), hp(naive))


def recipe(**over):
    r = {'target_db': -20, 'layers': [{'kind': 'tone', 'wave': 'square', 'f0': 220, 'f1': 70, 'sec': 0.12, 'decay': 0.1},
                                      {'kind': 'noise', 'mode': 'lfsr', 'f0': 4000, 'sec': 0.08, 'decay': 0.07}],
         'post': {'hp': 45, 'drive': 0.6}}
    r.update(over)
    return r


class Render(unittest.TestCase):
    def test_levels_to_target_and_is_deterministic(self):
        a, info = m.render('t', recipe(), RATE, -3.0, {})
        b, _ = m.render('t', recipe(), RATE, -3.0, {})
        self.assertEqual(a, b)
        r = m.measure(a, RATE)
        self.assertAlmostEqual(r['loud_db'], -20, delta=0.3)
        self.assertLessEqual(r['peak_db'], -3.0 + 0.01)
        self.assertLess(abs(a[0]), 0.01)
        self.assertLess(abs(a[-1]), 0.001)
        self.assertEqual(info['missing'], [])

    def test_peak_ceiling_wins_over_target(self):
        a, _ = m.render('t', recipe(target_db=-8), RATE, -6.0, {})
        r = m.measure(a, RATE)
        self.assertLessEqual(r['peak_db'], -6.0 + 0.01)
        self.assertLess(r['loud_db'], -8, 'limited: quieter than asked rather than over the ceiling')

    def test_sample_layers(self):
        src = [0.0] * 2000 + sine(150, 0.3, 0.2)      # 45 ms of silence first
        rc = recipe(layers=[{'kind': 'sample', 'src': 'el:x', 'norm': True, 'sec': 0.1, 'gain_db': -6}])
        a, info = m.render('t', rc, RATE, -3.0, {'el:x': src})
        self.assertEqual(info['missing'], [])
        lead = next(i for i, v in enumerate(a) if abs(v) > 0.001)
        self.assertLess(lead, int(0.005 * RATE), 'leading silence trimmed')
        none, info = m.render('t', rc, RATE, -3.0, {})
        self.assertIsNone(none)
        self.assertEqual(info['missing'], ['el:x'])
        both = copy.deepcopy(rc)
        both['layers'].append(recipe()['layers'][0])
        x, info = m.render('t', both, RATE, -3.0, {})
        self.assertIsNotNone(x)
        self.assertEqual(info['missing'], ['el:x'], 'a missing sample layer drops out, the synth stays')

    def test_recipe_checks(self):
        known = {'el:x': Path('x')}
        self.assertEqual(m.check_recipe('t', recipe(), known), [])
        bad = recipe(layers=[{'kind': 'tone', 'wave': 'organ', 'f0': 50000, 'sec': 9, 'colour': 1},
                             {'kind': 'sample', 'src': 'el:none'}, {'kind': 'pad', 'sec': 1}], target_db=0, extra=1)
        probs = ' | '.join(m.check_recipe('t', bad, known))
        for want in ('wave organ', 'f0 outside', 'layer sec outside', 'unknown layer keys', 'unknown sample source',
                     'layer kind pad', 'target_db outside', 'unknown keys'):
            self.assertIn(want, probs)

    def test_burst_sums_voices(self):
        tmp = Path(tempfile.mkdtemp(prefix='kestrel-mix-'))
        try:
            m.write_wav(tmp / 'a.wav', sine(300, 0.2, 0.25), RATE)
            clips = {'a': {'file': str(tmp / 'a.wav')}}
            one, p1, _ = m.burst([[0.0, 'a', 'a', 1.0, 0.0]], clips, RATE)
            two, p2, silent = m.burst([[0.0, 'a', 'a', 1.0, 0.0], [0.0, 'a', 'a', 1.0, 0.0], [0.1, 'x', 'gone', 1.0, 0]], clips, RATE)
            self.assertAlmostEqual(p2 - p1, 6.02, delta=0.05)
            self.assertEqual(silent, ['gone'])
            _, p3, _ = m.burst([[0.0, 'a', 'a', 1.0, -6.0]], clips, RATE)
            self.assertAlmostEqual(p1 - p3, 6.0, delta=0.05)
        finally:
            shutil.rmtree(tmp)


class Install(unittest.TestCase):
    """tools/elevenlabs.py install ships the layered WAVs instead of the originals they replace, never ships layer
    originals or retired ones, and removes stale WAVs."""

    def test_install_with_mixes(self):
        tmp = Path(tempfile.mkdtemp(prefix='kestrel-mixinst-'))
        try:
            cache, game = tmp / 'cache', tmp / 'game_audio'
            cache.mkdir()
            mp3 = (ROOT / 'game/tests/fixtures/tone.mp3').read_bytes()
            for stem in ('hit', 'hurt', 'coin', 'hit_body_a'):
                (cache / f'{stem}.mp3').write_bytes(mp3)
            data = m.write_wav(game / 'sfx/hurt.wav', sine(200, 0.1, 0.3), RATE)
            (game / 'sfx/stale.wav').write_bytes(data)
            mixes = tmp / 'mixes.json'
            m.write_json(mixes, {'cues': {'hurt': {'file': 'res://assets/audio/sfx/hurt.wav', 'sha256': m.sha(data),
                                                    'bytes': len(data), 'sec': 0.1}}})
            prof = tmp / 'sfx_mix.json'
            m.write_json(prof, {'retired': ['hit']})
            p = el.load_profile()
            clips = tmp / 'audio_clips.json'
            out = el.install(p, False, cache, game, clips, mixes, prof)
            self.assertTrue(out['ok'], out)
            self.assertEqual(out['clips'], ['coin', 'hurt'])
            doc = json.loads(clips.read_text())
            self.assertEqual(doc['clips']['hurt']['file'], 'res://assets/audio/sfx/hurt.wav')
            self.assertFalse((game / 'sfx/hurt.mp3').exists(), 'the mixed cue does not ship its original')
            self.assertFalse((game / 'sfx/hit.mp3').exists(), 'retired original not shipped')
            self.assertFalse((game / 'sfx/hit_body_a.mp3').exists(), 'layer original not shipped')
            self.assertFalse((game / 'sfx/stale.wav').exists(), 'stale WAV removed')
            self.assertTrue(el.install(p, True, cache, game, clips, mixes, prof)['ok'])
            (game / 'sfx/hurt.wav').write_bytes(b'RIFF')
            self.assertTrue(any('hurt.wav' in x for x in el.install(p, True, cache, game, clips, mixes, prof)['problems']))
        finally:
            shutil.rmtree(tmp)


class Committed(unittest.TestCase):
    """The repository's profile, WAVs, mixes.json, installed clips and ElevenLabs round agree."""

    @classmethod
    def setUpClass(cls):
        cls.p = m.load_profile()
        cls.mixes = json.loads(m.MIXES.read_text(encoding='utf-8'))
        cls.sfx = json.loads((ROOT / 'game/data/sfx.json').read_text(encoding='utf-8'))
        cls.clips = json.loads((ROOT / 'game/data/audio_clips.json').read_text(encoding='utf-8'))['clips']
        cls.el = el.load_profile()

    def test_check(self):
        out = m.check(self.p)
        self.assertTrue(out['ok'], out)
        if m.decoder_name() is None:
            print('test_sfx_mix: no ffmpeg / afconvert here, sample cues only hash-checked:', out['skipped_no_decoder'])

    def test_every_sound_effect_is_levelled(self):
        rows = self.mixes['cues']
        self.assertEqual(set(rows), set(self.p['cues']))
        for cue, r in rows.items():
            me = r['measure']
            self.assertLessEqual(me['peak_db'], self.p['peak_db'] + 0.01, cue)
            # levelled to its target, or held under the peak ceiling (then quieter, never louder)
            self.assertLessEqual(me['loud_db'], r['target_db'] + 0.3, cue)
            self.assertGreaterEqual(me['loud_db'], r['target_db'] - 4.5, cue)
            self.assertEqual(r['missing_sources'], [], cue)
            self.assertEqual(self.clips[cue]['file'], r['file'], cue)
        # every sound effect the game plays is a mixed WAV; music stays the KES-C-49 loops
        for cue, c in self.clips.items():
            self.assertTrue(c['file'].endswith('.wav') or cue in self.el['music'], cue)

    def test_game_cues_have_mixes(self):
        named = set()
        for v in self.sfx['events'].values():
            named |= set(v['map'].values()) | set(v.get('flag', {}).values()) | {v.get('else', '')} if isinstance(v, dict) else {v}
        for per in self.sfx['unit_events'].values():
            named |= set(per.values())
        named |= set(self.sfx['results'].values()) | set(self.sfx['ui'].values())
        named.discard('')
        for cue, vs in self.sfx['variants'].items():
            named.discard(cue)
            named |= set(vs)
        self.assertEqual(named - set(self.mixes['cues']), set())
        for cue in list(self.sfx['limits']) + list(self.sfx['pitch']) + self.sfx['priority']:
            self.assertTrue(cue in named or cue in self.sfx['variants'], cue)

    def test_layers_are_used_and_the_round_is_within_q92(self):
        layers = {c for c, v in self.el['cues'].items() if v.get('layer')}
        used = {L['src'][3:] for r in self.p['cues'].values() for L in r['layers'] if L['kind'] == 'sample'}
        self.assertEqual(layers - used, set(), 'every generated layer is mixed somewhere')
        self.assertEqual(self.el['rounds']['KES-C-69'], {'budget_usd': 3, 'approval': 'Q-92'})
        ledger = el.Ledger(el.CACHE / 'ledger.json', self.el)
        self.assertLessEqual(ledger.spent('KES-C-69'), 3)
        self.assertLessEqual(ledger.credits('KES-C-69'), 8000)
        self.assertLessEqual(self.el['max_credits'], 8000, 'Q-92: at most 8,000 credits of the shared account')
        for cue in self.p['retired']:
            self.assertNotIn(cue, self.clips)

    def test_mix_headroom(self):
        b = self.sfx['buses']
        self.assertLessEqual(b['sfx_limit_db'], b['master_limit_db'])
        self.assertLessEqual(b['master_limit_db'], -0.5)
        self.assertLessEqual(self.p['peak_db'] + self.sfx['volume_db'], -6, 'one voice leaves room for overlaps')
        self.assertLessEqual(self.sfx['voices'], 12, 'docs/05: at most 12 voices')


if __name__ == '__main__':
    unittest.main()

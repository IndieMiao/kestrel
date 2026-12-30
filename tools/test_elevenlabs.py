"""Offline tests for tools/elevenlabs.py (KES-C-38; music loops KES-C-49; account limit instead of per-card caps
KES-C-76). Fake transport, decoder and Godot saver: no network, no key, no cost.
  python3 tools/test_elevenlabs.py
"""
import contextlib
import copy
import io
import json
import math
import re
import shutil
import sys
import tempfile
import unittest
import wave
from array import array
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import elevenlabs as el  # noqa: E402

ROOT = el.ROOT
KEY = 'sk_test_0123456789abcdef'


def fake_mp3(sec, rate=44100):
    """Valid MPEG-1 layer III frame headers (128 kbps, mono) with empty payloads."""
    n = max(1, round(sec * rate / 1152))
    size = 144 * 128000 // rate
    frame = bytes([0xFF, 0xFB, 0x90, 0xC4]) + bytes(size - 4)
    return frame * n


def loud(_path):
    return array('h', [0] * 100 + [20000, -20000] * 2000), 22050


def quiet(_path):
    return array('h', [10] * 4000), 22050


class Fake:
    """ElevenLabs stand-in: subscription counter, sound generation with character-cost, music without it."""

    def __init__(self, count=1000, limit=30000, cost=24, music_cost=900, fail=None, sub_down_after=None, timeout=()):
        self.count, self.limit, self.cost, self.music_cost = count, limit, cost, music_cost
        self.calls = []
        self.fail = fail or {}
        self.sub_down_after = sub_down_after    # subscription reads after this many POSTs fail (network)
        self.timeout = set(timeout)             # POST numbers (1-based) that time out after doing the work

    def __call__(self, method, url, headers, body, timeout):
        assert headers['xi-api-key'] == KEY
        self.calls.append((method, url, json.loads(body) if body else None))
        posts = len([c for c in self.calls if c[0] == 'POST'])
        if url.endswith(el.SUB_PATH):
            if self.sub_down_after is not None and posts >= self.sub_down_after:
                raise TimeoutError('subscription read timed out')
            return 200, {}, json.dumps({'tier': 'starter', 'character_count': self.count, 'character_limit': self.limit,
                                        'status': 'active'}).encode()
        doc = json.loads(body)
        if url.split('?')[0].endswith(el.MUSIC_PATH):
            self.count += self.music_cost
            return 200, {'song-id': 'x'}, fake_mp3(doc['music_length_ms'] / 1000)
        n = len([c for c in self.calls if el.SFX_PATH in c[1]])
        if n in self.timeout:
            self.count += self.cost     # charged, but the answer never arrives
            raise TimeoutError('read timed out')
        if n in self.fail:
            return self.fail[n], {}, f'{{"detail":"bad key {KEY}"}}'.encode()
        self.count += self.cost
        return 200, {'character-cost': str(self.cost)}, fake_mp3(doc['duration_seconds'])


def profile(**over):
    p = el.load_profile()
    p = copy.deepcopy(p)
    p['plan'] = {'tier': 'starter', 'usd_per_month': 5, 'credits_per_month': 30000}
    p['cues'] = {k: p['cues'][k] for k in ('hit', 'victory')}
    p['music'] = {'battle_bgm': {'sec': 10, 'loop': True, 'text': 'test loop'}}
    p['retired'] = {}
    p['takes'] = 2
    p['run_card'] = 'KES-C-76'
    p.update(over)
    return p


class Base(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp(prefix='kestrel-el-'))
        self.cache, self.work = self.tmp / 'cache', self.tmp / 'work'
        self.keyfile = self.tmp / 'key'
        self.keyfile.write_text(KEY + '\n')
        self.env = {'ELEVENLABS_API_KEY_FILE': str(self.keyfile)}

    def tearDown(self):
        shutil.rmtree(self.tmp)

    def run_live(self, p, fake, decoder=loud, **kw):
        return el.run_live(p, transport=fake, sleep=lambda s: None, cache=self.cache, work=self.work, decoder=decoder,
                           env=self.env, **kw)

    def ledger(self):
        return json.loads((self.cache / 'ledger.json').read_text())

    def no_key_anywhere(self, *extra):
        for f in list(self.cache.rglob('*')) + list(self.work.rglob('*')):
            if f.is_file():
                self.assertNotIn(KEY.encode(), f.read_bytes(), f)
        for x in extra:
            self.assertNotIn(KEY, json.dumps(x))


class Offline(Base):
    def test_plan_is_offline_and_prices_unknown_until_set(self):
        p = el.load_profile()
        out = el.plan(p)
        self.assertEqual(out['provider_requests'], 0)
        self.assertEqual(out['cues'], len(p['cues']) + len(p['music']))
        self.assertNotIn('budget_ok', out)            # KES-C-76: no card cap; the limit is the account at --live
        self.assertIn('account_reserve_credits', out['spend_limit'])
        self.assertEqual(len([c for c, v in p['cues'].items() if v.get('layer')]), 10)   # KES-C-69 impact layers
        out = el.plan(profile())
        self.assertAlmostEqual(out['usd_per_credit'], 5 / 30000)
        self.assertEqual(out['ceiling_credits_min'], 50 + 120 + 500)   # hit (min 50), victory (3 s x 40), 10 s music (3000/min)

    def test_live_refuses_without_a_price(self):
        p = profile(plan={'tier': None, 'usd_per_month': None, 'credits_per_month': None})
        fake = Fake()
        with self.assertRaises(SystemExit):
            self.run_live(p, fake)
        self.assertEqual(fake.calls, [])

    def test_live_and_ledger_writes_need_a_card(self):
        fake = Fake()
        for card in (None, 'C-76', 'KES-Q-1'):
            with self.assertRaises(SystemExit) as cm:
                self.run_live(profile(run_card=card), fake)
            self.assertIn('--card', str(cm.exception))
        self.assertEqual(fake.calls, [])
        for write in (lambda: el.adjust(profile(run_card=None), 'hit', 5, 'x', self.cache),
                      lambda: el.switch(profile(run_card=None), 'hit', 1, self.cache, self.work)):
            with self.assertRaises(SystemExit) as cm:
                write()
            self.assertIn('--card', str(cm.exception))
        self.assertFalse((self.cache / 'ledger.json').exists())

    def test_key_only_from_the_file(self):
        p = profile()
        self.assertEqual(el.read_key(p, self.env), KEY)
        with self.assertRaises(SystemExit):
            el.read_key(p, {'ELEVENLABS_API_KEY_FILE': str(self.tmp / 'none'), 'ELEVENLABS_API_KEY': KEY})
        self.keyfile.write_text('a\nb\n')
        with self.assertRaises(SystemExit):
            el.read_key(p, self.env)

    def test_mp3_info(self):
        info = el.mp3_info((ROOT / 'game/tests/fixtures/tone.mp3').read_bytes())
        self.assertEqual((info['rate'], info['channels']), (22050, 1))
        self.assertTrue(0.25 < info['sec'] < 0.45)
        self.assertAlmostEqual(el.mp3_info(fake_mp3(1.0))['sec'], 1.0, delta=0.03)
        for junk in (b'', b'{"a":1}', b'\xff\xfb' + bytes(10)):
            with self.assertRaises(ValueError):
                el.mp3_info(junk)

    def test_accept_check(self):
        p = profile()
        job = el.jobs(p, 'hit')[0]
        self.assertEqual(el.accept_check(p, job, fake_mp3(0.5), Path('x'), loud)[0], [])
        self.assertTrue(any('quiet' in x for x in el.accept_check(p, job, fake_mp3(0.5), Path('x'), quiet)[0]))
        self.assertTrue(any('duration' in x for x in el.accept_check(p, job, fake_mp3(4), Path('x'), loud)[0]))
        self.assertTrue(any('not mp3' in x for x in el.accept_check(p, job, b'junk', Path('x'), loud)[0]))
        late = lambda _p: (array('h', [0] * 11025 + [20000] * 100), 22050)   # 0.5 s of silence first
        self.assertTrue(any('silence' in x for x in el.accept_check(p, job, fake_mp3(0.5), Path('x'), late)[0]))
        probs, info = el.accept_check(p, job, fake_mp3(0.5), None)
        self.assertEqual((probs, info['decoded']), ([], False))

    def test_requests_match_the_profile(self):
        p = el.load_profile()
        for j in el.jobs(p):
            if j['kind'] == 'sfx':
                self.assertTrue(0.5 <= j['body']['duration_seconds'] <= 30, j['cue'])
                c = p['cues'][j['cue']]
                self.assertIn(c.get('style', p['layer_style'] if c.get('layer') else p['style']), j['body']['text'])
                self.assertEqual(j['body']['model_id'], p['sfx_model'])
            else:
                self.assertTrue(3000 <= j['body']['music_length_ms'] <= 600000)
                self.assertTrue(j['body']['force_instrumental'])

    def test_apicheck(self):
        p = el.load_profile()
        props = lambda keys: {'properties': {k: {} for k in keys}}
        spec = {'components': {'schemas': {}}, 'paths': {
            el.SFX_PATH: {'post': {'parameters': [{'name': 'output_format'}, {'name': 'xi-api-key'}],
                                   'requestBody': {'content': {'application/json': {'schema': props(
                                       ['text', 'duration_seconds', 'prompt_influence', 'model_id', 'loop'])}}},
                                   'responses': {'200': {'headers': {'character-cost': {}}}}}},
            el.MUSIC_PATH: {'post': {'parameters': [{'name': 'output_format'}, {'name': 'xi-api-key'}],
                                     'requestBody': {'content': {'application/json': {'schema': props(
                                         ['prompt', 'music_length_ms', 'model_id', 'force_instrumental'])}}}}},
            el.SUB_PATH: {'get': {}}}}
        out = el.apicheck(p, fetch=lambda: json.dumps(spec).encode())
        self.assertTrue(out['ok'], out)
        del spec['paths'][el.SFX_PATH]['post']['requestBody']['content']['application/json']['schema']['properties']['loop']
        out = el.apicheck(p, fetch=lambda: json.dumps(spec).encode())
        self.assertIn(f'{el.SFX_PATH}: no body field loop', out['problems'])


class Live(Base):
    def test_run_accepts_ledgers_and_resumes(self):
        p = profile()
        fake = Fake()
        out = self.run_live(p, fake)
        self.assertEqual(out['cues'], {'hit': 'accepted', 'victory': 'accepted', 'battle_bgm': 'accepted'})
        led = self.ledger()
        self.assertEqual(len(led['entries']), 3)
        self.assertEqual({e['card'] for e in led['entries']}, {'KES-C-76'})
        self.assertEqual((out['card'], out['credits_run']), ('KES-C-76', 24 + 24 + 900))
        sfx, music = led['entries'][0], led['entries'][2]
        for e in led['entries']:
            for k in ('prompt', 'model', 'request_sha256', 'output_sha256', 'credits', 'cost_usd'):
                self.assertIn(k, e)
            self.assertTrue(e['accepted'])
            self.assertEqual((self.cache / f"{e['cue']}.mp3").read_bytes(), (self.work / e['cue'] / 'take-1.mp3').read_bytes())
        self.assertEqual((sfx['credits'], sfx['cost_basis']), (24, 'character-cost header'))
        self.assertEqual((music['credits'], music['cost_basis']), (900, 'subscription delta'))
        self.assertAlmostEqual(led['spent_usd'], (24 + 24 + 900) * 5 / 30000, places=6)
        posts = [c for c in fake.calls if c[0] == 'POST']
        self.assertEqual(len(posts), 3)
        self.assertTrue(all('output_format=mp3_44100_128' in c[1] for c in posts))
        self.no_key_anywhere(out)
        lic = (self.cache / 'LICENSE.md').read_text()
        self.assertIn('starter', lic)
        self.assertIn('商用', lic)
        self.assertTrue(el.verify(p, self.cache)['ok'])
        (self.cache / 'LICENSE.md').unlink()
        self.assertEqual(el.verify(p, self.cache)['problems'], ['accepted originals without LICENSE.md'])
        el.write_license(p, self.cache, {'tier': 'starter'})
        again = self.run_live(p, Fake())
        self.assertEqual(set(again['cues'].values()), {'already accepted'})
        self.assertEqual(len(self.ledger()['entries']), 3)

    def test_rejected_take_then_retry(self):
        p = profile(cues={'hit': profile()['cues']['hit']}, music={})
        calls = []

        def decoder(path):
            calls.append(path)
            return quiet(path) if len(calls) == 1 else loud(path)

        out = self.run_live(p, Fake(), decoder)
        led = self.ledger()['entries']
        self.assertEqual(out['cues'], {'hit': 'accepted'})
        self.assertEqual([(e['take'], e['accepted']) for e in led], [(1, False), (2, True)])
        self.assertTrue(led[0]['problems'])
        self.assertEqual(self.ledger()['spent_usd'], round(2 * 24 * 5 / 30000, 6))
        out = self.run_live(profile(cues={'hit': p['cues']['hit']}, music={}, takes=1), Fake(), quiet)
        self.assertEqual(out['cues'], {'hit': 'already accepted'})

    def test_low_credit_stop_before_the_call(self):
        # 40 credits left above the shared-account reserve: the hit's 50-credit ceiling does not fit.
        p = profile(account_reserve_credits=10000)
        fake = Fake(count=1000, limit=1000 + 10000 + 40)
        out = self.run_live(p, fake)
        self.assertEqual([c for c in fake.calls if c[0] == 'POST'], [])
        e = self.ledger()['entries'][0]
        self.assertEqual((e['status'], e['card'], e['cost_usd']), ('budget_stop', 'KES-C-76', 0))
        for text in (out['stopped'], e['error']):
            self.assertIn('额度不足', text)
            self.assertIn('ElevenLabs 剩余 40 额度', text)
            self.assertIn('给共用账户留 10000', text)
            self.assertIn('本次所需 50 额度', text)
            self.assertIn('不充值、不改订阅', text)
        self.assertEqual(out['cues'], {'hit': 'budget_stop'})
        self.assertEqual(el.report(p, self.cache)['spent_by_card'], {'KES-C-76': 0})

    def test_lagging_counter_counts_what_this_run_booked(self):
        # 130 credits left: the hit (ceiling 50, header 24) fits; the account counter does not move, so the run adds
        # its own 24 and stops before the victory sound (ceiling 120 > 106) rather than trusting the stale 130.
        p = profile(account_reserve_credits=10000)
        fake = Fake(count=1000, limit=1000 + 10000 + 130)

        def frozen(*a, **k):
            try:
                return fake(*a, **k)
            finally:
                fake.count = 1000
        out = self.run_live(p, frozen)
        self.assertEqual([e['status'] for e in self.ledger()['entries']], ['ok', 'budget_stop'])
        self.assertIn('剩余 106 额度', out['stopped'])
        self.assertIn('本次所需 120 额度', out['stopped'])
        self.assertEqual(len([c for c in fake.calls if c[0] == 'POST']), 1)

    def test_unreadable_subscription_stops_before_the_call(self):
        fake = Fake(sub_down_after=0)
        out = self.run_live(profile(), fake)
        self.assertIn('额度不足', out['stopped'])
        self.assertIn('读不到', out['stopped'])
        self.assertEqual([c for c in fake.calls if c[0] == 'POST'], [])

    def test_music_with_lagging_counter_booked_at_ceiling(self):
        p = profile(cues={})
        out = self.run_live(p, Fake(music_cost=0))
        e = self.ledger()['entries'][0]
        self.assertEqual((e['credits'], e['cost_basis']), (500, 'ceiling (no header, account counter unchanged or unreadable)'))
        self.assertEqual(out['cues'], {'battle_bgm': 'accepted'})

    def test_plan_limit_stop_no_overage(self):
        fake = Fake(count=29980, limit=30000)
        out = self.run_live(profile(account_reserve_credits=0), fake)
        self.assertIn('额度不足', out['stopped'])
        self.assertEqual([c for c in fake.calls if c[0] == 'POST'], [])

    def test_http_error_redacted_and_retried_take(self):
        p = profile(cues={'hit': profile()['cues']['hit']}, music={})
        fake = Fake(fail={1: 401})
        out = self.run_live(p, fake)
        led = self.ledger()['entries']
        self.assertEqual([e['status'] for e in led], ['http_error', 'ok'])
        self.assertIn('<redacted>', led[0]['error'])
        self.assertEqual(led[0]['cost_usd'], 0)
        self.assertEqual(out['cues'], {'hit': 'accepted'})
        self.no_key_anywhere(out)

    def test_subscription_down_after_paid_call_still_books_and_keeps_audio(self):
        p = profile(cues={'hit': profile()['cues']['hit']}, music={'battle_bgm': profile()['music']['battle_bgm']})
        out = self.run_live(p, Fake(sub_down_after=1))
        led = self.ledger()['entries']
        self.assertEqual(out['cues'], {'hit': 'accepted', 'battle_bgm': 'accepted'})
        self.assertEqual([(e['status'], e['subscription_read']) for e in led], [('ok', False), ('ok', False)])
        self.assertEqual(led[0]['cost_basis'], 'character-cost header')
        self.assertEqual((led[1]['credits'], led[1]['cost_basis']), (500, 'ceiling (no header, account counter unchanged or unreadable)'))
        self.assertTrue((self.cache / 'battle_bgm.mp3').is_file())

    def test_generation_timeout_not_resent_and_booked_at_ceiling(self):
        p = profile(cues={'hit': profile()['cues']['hit']}, music={})
        fake = Fake(timeout={1}, count=1000)
        out = self.run_live(p, fake)
        led = self.ledger()['entries']
        self.assertEqual([(e['status'], e['http_attempts']) for e in led], [('http_error', 1), ('ok', 1)])
        # The fake account counter moved by the charged-but-lost call, so the delta books it.
        self.assertEqual((led[0]['credits'], led[0]['cost_basis']), (24, 'subscription delta'))
        self.assertEqual(out['cues'], {'hit': 'accepted'})
        lagging = Fake(timeout={1}, cost=24)
        lagging_count = lagging.count
        def frozen(*a, **k):    # counter never moves: the lost call is booked at its ceiling
            try:
                return lagging(*a, **k)
            finally:
                lagging.count = lagging_count
        shutil.rmtree(self.cache)
        self.run_live(p, frozen)
        e = self.ledger()['entries'][0]
        self.assertEqual((e['credits'], e['cost_basis']), (50, 'ceiling (no answer, may have been charged)'))

    def test_adjust_corrects_a_ceiling_booking(self):
        p = profile(cues={}, music={'battle_bgm': profile()['music']['battle_bgm']})
        self.run_live(p, Fake(music_cost=0))
        out = el.adjust(p, 'battle_bgm', -166, 'counter shows 334', self.cache)
        self.assertEqual(out['credits'], -166)
        self.assertEqual(el.report(p, self.cache)['cues']['battle_bgm']['credits'], 334)
        self.assertAlmostEqual(self.ledger()['spent_usd'], 334 * 5 / 30000, places=5)
        self.assertEqual(el.accepted(el.Ledger(self.cache / 'ledger.json', p))['battle_bgm']['status'], 'ok')
        with self.assertRaises(SystemExit):
            el.adjust(p, 'hit', 5, 'never called', self.cache)

    def test_redact_before_truncate(self):
        api = el.Api(profile(), KEY, lambda *a: (401, {}, (b'x' * 290) + KEY.encode() + b' tail'), sleep=lambda s: None)
        with self.assertRaises(el.CallFailed) as cm:
            api.http('GET', el.SUB_PATH)
        self.assertNotIn(KEY[:10], str(cm.exception))

    def test_server_error_retries_then_fails(self):
        p = profile(cues={'hit': profile()['cues']['hit']}, music={}, takes=1)
        fake = Fake(fail={1: 503, 2: 503, 3: 503})
        out = self.run_live(p, fake)
        self.assertEqual(len([c for c in fake.calls if c[0] == 'POST']), 3)
        self.assertEqual(out['cues'], {'hit': 'rejected'})

    def test_host_must_be_allowed(self):
        p = profile(api_base='https://example.com')
        api = el.Api(p, KEY, Fake())
        with self.assertRaises(el.CallFailed):
            api.http('GET', el.SUB_PATH)

    def test_switch_install_check(self):
        p = profile(cues={'hit': profile()['cues']['hit']})
        self.run_live(p, Fake(), lambda path: quiet(path) if path.name == 'take-1.mp3' and 'hit' in str(path) else loud(path))
        (self.work / 'hit' / 'take-1.mp3').write_bytes(fake_mp3(0.6))   # not the ledgered take any more
        with self.assertRaises(SystemExit):
            el.switch(p, 'hit', 1, self.cache, self.work)
        (self.work / 'hit' / 'take-1.mp3').write_bytes(fake_mp3(0.5))   # the owner prefers the first take after all
        self.assertEqual(el.switch(p, 'hit', 1, self.cache, self.work)['take'], 1)
        self.assertEqual((self.cache / 'hit.mp3').read_bytes(), fake_mp3(0.5))
        self.assertTrue(el.verify(p, self.cache)['ok'], el.verify(p, self.cache))
        self.assertEqual(el.accepted(el.Ledger(self.cache / 'ledger.json', p))['hit']['take'], 1)
        game, clips = self.tmp / 'game_audio', self.tmp / 'audio_clips.json'
        out = el.install(p, False, self.cache, game, clips)
        self.assertEqual(out['clips'], ['battle_bgm', 'hit'])
        self.assertTrue((game / 'sfx/hit.mp3').is_file() and (game / 'music/battle_bgm.mp3').is_file())
        self.assertIn('importer="keep"', (game / 'sfx/hit.mp3.import').read_text())
        doc = json.loads(clips.read_text())
        self.assertEqual(doc['clips']['hit']['file'], 'res://assets/audio/sfx/hit.mp3')
        self.assertTrue(doc['clips']['battle_bgm']['loop'])
        self.assertTrue(el.install(p, True, self.cache, game, clips)['ok'])
        (game / 'sfx/hit.mp3').write_bytes(b'x')
        self.assertFalse(el.install(p, True, self.cache, game, clips)['ok'])
        (self.cache / 'hit.mp3').write_bytes(fake_mp3(0.5) + b'\0')
        self.assertTrue(any('hashes.json' in x for x in el.verify(p, self.cache)['problems']))
        rep = el.report(p, self.cache)
        self.assertEqual(rep['cues']['hit']['calls'], 2)
        self.assertEqual(rep['missing'], [])


class Committed(unittest.TestCase):
    """The repository's own cache and installed clips agree with each other and the ledger."""

    def test_cache_and_install(self):
        p = el.load_profile()
        out = el.verify(p)
        self.assertTrue(out['ok'], out)
        for card, r in p['rounds'].items():
            self.assertLessEqual(out['spent_by_card'].get(card, 0), r['budget_usd'], card)
        out = el.install(p, check=True)
        self.assertTrue(out['ok'], out)

    def test_ambient_loops(self):
        """KES-C-120 third version (owner, Q-174: not 8-bit): game/assets/audio/ambient holds the ElevenLabs ambient
        loops written by `ambient` (ambient.json), one per art theme of dungeon.json; no birds (Q-171)."""
        p = el.load_profile()
        self.assertEqual(el.NOT_ELEVENLABS, {})
        amb = {cid: c for cid, c in p['cues'].items() if c.get('ambient')}
        dun = json.loads((el.ROOT / 'game/data/dungeon.json').read_text(encoding='utf-8'))
        sound = dun['ambience']['fx']['sound']
        # KES-C-135 (owner Q-181, PM): the dungeon keeps its loop; the jungle plays none.
        self.assertEqual(sorted(c['ambient'] for c in amb.values()), ['dungeon'])
        self.assertEqual({k for k in sound if k not in ('db', 'bus')}, {'dungeon'})
        self.assertNotIn('ambient_mix', p)
        loops = el.load_ambient()
        self.assertEqual(set(loops) - set(p['retired']), set(amb))
        acc = el.accepted(el.Ledger(el.CACHE / 'ledger.json', p))
        shipped = el.GAME_AUDIO / 'ambient'
        names = []
        for cid, c in amb.items():
            text = (c['text'] + ' ' + c['style']).lower()
            for bad in ('8-bit', '16-bit', 'chiptune', 'retro', 'bird'):
                self.assertNotIn(bad, text, cid)
            self.assertTrue(c['loop'] and 'field recording' in text, cid)
            lp = loops[cid]
            self.assertEqual(lp['source_sha256'], acc[cid]['output_sha256'], cid)
            self.assertEqual(sound[c['ambient']], lp['file'], cid)
            f = shipped / Path(lp['file']).name
            self.assertEqual(el.sha(f.read_bytes()), lp['sha256'], cid)
            with wave.open(str(f)) as w:
                self.assertEqual((w.getnchannels(), w.getsampwidth(), w.getframerate()),
                                 (p['ambient']['channels'], 2, p['ambient']['rate']), cid)
                self.assertGreaterEqual(w.getnframes() / w.getframerate(), 20, cid)
            self.assertLess(lp['seam']['step_ratio'], 5, f'{cid}: no click at the wrap')
            self.assertGreater(lp['seam']['min_dbfs_near_wrap'], -50, f'{cid}: no gap at the wrap')
            self.assertAlmostEqual(lp['seam']['body_dbfs'], c.get('ambient_target_rms_dbfs', p['ambient']['target_rms_dbfs']),
                                   delta=3, msg=cid)
            names += [f.name, f.name + '.import']
        self.assertEqual(sorted(x.name for x in shipped.iterdir()), sorted(names))
        # Fourth version (owner, Q-177): the breeze-only jungle loop, at least 6 dB under the third; both retired since
        # the fifth (owner, Q-179: still like waves, like noise), and so are the far gusts of B (KES-C-135).
        self.assertEqual(p['retired']['ambient_jungle']['replaced_by'], 'ambient_jungle_wind')
        for cue in ('ambient_jungle_wind', 'ambient_gust_a', 'ambient_gust_b'):
            self.assertIsNone(p['retired'][cue]['replaced_by'], cue)
        self.assertLessEqual(loops['ambient_jungle_wind']['seam']['body_dbfs'], loops['ambient_jungle']['seam']['body_dbfs'] - 6)

    def test_ambient_loop_cut(self):
        """The cut: the body's last frame runs straight into its first (the crossfade starts on the frame after b)."""
        rate, ch = 1000, 2
        pcm = array('h', [((i // ch) * 7) % 2000 - 1000 for i in range(5000 * ch)])
        body, a, b, x = el.ambient_loop(pcm, ch, rate, 0.1, 0.5, 0.3)
        self.assertEqual((a, b, x), (300, 5000 - 100 - 500, 500))
        self.assertEqual(len(body), (b - a) * ch)
        self.assertEqual(list(body[:ch]), list(pcm[b * ch:(b + 1) * ch]), 'the loop starts on the frame after its end')
        self.assertEqual(list(body[-ch:]), list(pcm[(b - 1) * ch:b * ch]))
        self.assertEqual(list(body[x * ch:(x + 1) * ch]), list(pcm[(a + x) * ch:(a + x + 1) * ch]), 'after the crossfade')

    def test_profile(self):
        p = el.load_profile()
        # KES-C-76: no current round, card cap or per-card credit cap; the old rounds stay as the record.
        for gone in ('card', 'budget_usd', 'stop_margin_usd', 'max_credits'):
            self.assertNotIn(gone, p)
        self.assertEqual(p['rounds']['KES-C-38'], {'budget_usd': 15, 'approval': 'Q-34'})
        self.assertEqual(p['rounds']['KES-C-49'], {'budget_usd': 10, 'approval': 'Q-59'})
        self.assertEqual(p['rounds']['KES-C-69'], {'budget_usd': 3, 'approval': 'Q-92'})   # generated before KES-C-76
        self.assertIsInstance(p['account_reserve_credits'], int)
        self.assertTrue(0 < p['account_reserve_credits'] < p['plan']['credits_per_month'],
                        'leave the shared account room for sensen-godot')
        self.assertEqual(p['api_hosts'], ['api.elevenlabs.io'])
        self.assertEqual(p['key_file_default'], '~/.config/kestrel/elevenlabs-api-key')
        self.assertTrue(set(p['cues']).isdisjoint(p['music']))


def click_track(rate=4000, sec=66.0, bpm=120.0, phrase=16):
    """Stereo PCM: a drum hit on every beat (accented each bar) and a melody whose notes repeat every `phrase` beats,
    after a quiet 1 s and before a 3 s fade: what a loopable track should look like."""
    beat = 60.0 / bpm
    notes = [440, 494, 523, 587, 659, 587, 523, 494, 440, 392, 440, 523, 659, 784, 659, 523][:phrase]
    out = array('h')
    for i in range(int(sec * rate)):
        t = i / rate
        k = int(t / beat)
        u = t - k * beat
        hit = math.exp(-u * 40) * (0.6 if k % 4 == 0 else 0.35) * math.sin(2 * math.pi * 90 * u)
        mel = 0.25 * math.sin(2 * math.pi * notes[k % phrase] * t)
        g = min(1.0, t / 1.0) * min(1.0, max(0.0, (sec - t) / 3.0))
        v = round(max(-1, min(1, (hit + mel) * g)) * 30000)
        out.extend((v, v))
    return out


class Loops(Base):
    def cfg(self, **over):
        return dict(el.load_profile()['loop'], **over)

    def test_tempo_and_loop_on_a_click_track(self):
        rate = 4000
        pcm = click_track(rate)
        mono = [pcm[2 * i] + pcm[2 * i + 1] for i in range(len(pcm) // 2)]
        pt = el.find_loop(mono, rate, self.cfg())
        self.assertAlmostEqual(pt['bpm'], 120, delta=0.5)
        self.assertGreaterEqual((pt['end'] - pt['start']) / rate, 40)
        self.assertLessEqual(pt['end'] / rate, 63.0)
        self.assertTrue(2.0 <= pt['start'] / rate <= 10.0)
        # Whole phrases (16 beats = 8 s here) so the melody and the bar line carry on across the loop.
        self.assertAlmostEqual(pt['body_beats'] / 16, round(pt['body_beats'] / 16), delta=0.02)
        self.assertGreater(pt['env_score'], 0.8)

    def test_cut_loop_runs_the_end_into_the_start(self):
        rate, start, end = 8000, 4000, 4000 + 8000 * 5    # lined up: find_loop's sample-level step does this
        pcm = array('h')
        for i in range(60000):
            v = round(20000 * math.sin(2 * math.pi * 100 * i / rate))
            pcm.extend((v, v // 2))
        body, x = el.cut_loop(pcm, 2, rate, start, end, 0.25)
        self.assertEqual((len(body), x), ((end - start) * 2, 2000))
        self.assertEqual(body[:2].tolist(), pcm[start * 2:start * 2 + 2].tolist())
        # The last frame is (almost) the frame before start: playing on from body[0] is continuous.
        self.assertLess(abs(body[-2] - pcm[(start - 1) * 2]), 40)
        m = el.seam(body, 2, rate)
        k = round(0.2 * rate) * 2
        ref = el.seam(pcm[start * 2:start * 2 + k] + pcm[start * 2 - k:start * 2], 2, rate)   # the uncut signal
        self.assertLess(m['step_ratio'], ref['step_ratio'] * 1.1 + 0.05)
        self.assertLess(abs(m['before_dbfs'] - m['after_dbfs']), 1.0)
        self.assertGreater(m['min_dbfs_near_wrap'], -10)
        # A cut that is not lined up, without the crossfade, jumps.
        raw = pcm[start * 2:(end + 37) * 2]
        self.assertGreater(el.seam(raw, 2, rate)['step_ratio'], 5)

    def test_no_decoder(self):
        real = el.shutil.which
        try:
            el.shutil.which = lambda _name: None
            self.assertIsNone(el.decode_pcm(Path('x.mp3')))
            self.assertIsNone(el.mono_pcm(Path('x.mp3')))
        finally:
            el.shutil.which = real

    def loop_setup(self):
        p = profile(cues={'hit': profile()['cues']['hit']}, loop=dict(profile()['loop'], rate=4000),
                    music={'battle_bgm': profile()['music']['battle_bgm'], 'stage_bgm': {'sec': 66, 'loop': True, 'text': 'stage'}})
        self.run_live(p, Fake())
        # battle_bgm retires: its ledgered original stays in the cache.
        p['retired'] = {'battle_bgm': dict(p['music'].pop('battle_bgm'), kind='music')}
        self.assertTrue((self.cache / 'battle_bgm.mp3').is_file())
        game, clips = self.tmp / 'game_audio', self.tmp / 'audio_clips.json'
        (game / 'music').mkdir(parents=True)
        (game / 'music/battle_bgm.mp3').write_bytes(b'old')
        saved = []

        def saver(wav, dst, frames):
            saved.append((wav, frames))
            dst.write_bytes(b'RSRC' + wav.read_bytes()[:64])
            return {'format': 'qoa', 'godot': 'fake'}

        return p, game, clips, saved, saver

    def test_make_loops_and_install(self):
        p, game, clips, saved, saver = self.loop_setup()
        out = el.make_loops(p, cache=self.cache, work=self.work, game_audio=game,
                            decoder=lambda path, rate, ch: (click_track(rate=4000), 'fake'), saver=saver)
        lp = out['loops']['stage_bgm']
        self.assertEqual(lp['source_sha256'], el.sha((self.cache / 'stage_bgm.mp3').read_bytes()))
        self.assertEqual(lp['frames'], saved[0][1])
        self.assertEqual(lp['sha256'], el.sha((game / 'music/stage_bgm.res').read_bytes()))
        self.assertTrue(-12 <= lp['gain_db'] <= 6)
        self.assertEqual(set(lp['seam']), {'before_dbfs', 'after_dbfs', 'step_ratio', 'min_dbfs_near_wrap', 'body_dbfs'})
        self.assertIn('seam_reference', lp)
        self.assertNotIn('hit', out['loops'])
        self.assertTrue(el.verify(p, self.cache)['ok'], el.verify(p, self.cache))
        res = el.install(p, False, self.cache, game, clips)
        self.assertEqual(res['clips'], ['hit', 'stage_bgm'])      # the retired battle_bgm is not installed
        doc = json.loads(clips.read_text())
        self.assertEqual(doc['clips']['stage_bgm'], {'file': 'res://assets/audio/music/stage_bgm.res',
                                                     'sha256': lp['sha256'], 'bytes': lp['bytes'], 'sec': lp['sec'],
                                                     'loop': True, 'gain_db': lp['gain_db']})
        self.assertFalse((game / 'music/stage_bgm.mp3').exists(), 'music ships as its loop, not the raw take')
        self.assertFalse((game / 'music/battle_bgm.mp3').exists(), 'retired track removed from the game')
        self.assertTrue((game / 'music/stage_bgm.res').is_file())
        self.assertTrue(el.install(p, True, self.cache, game, clips)['ok'])
        (game / 'music/stage_bgm.res').write_bytes(b'x')
        self.assertTrue(any('stage_bgm.res' in x for x in el.install(p, True, self.cache, game, clips)['problems']))

    def test_loop_from_another_take_is_stale(self):
        p, game, clips, saved, saver = self.loop_setup()
        el.make_loops(p, cache=self.cache, work=self.work, game_audio=game,
                      decoder=lambda path, rate, ch: (click_track(rate=4000), 'fake'), saver=saver)
        doc = json.loads((self.cache / 'loops.json').read_text())
        doc['loops']['stage_bgm']['source_sha256'] = '0' * 64
        (self.cache / 'loops.json').write_text(json.dumps(doc))
        self.assertTrue(any('not the accepted original' in x for x in el.verify(p, self.cache)['problems']))
        self.assertTrue(any('another take' in x for x in el.install(p, True, self.cache, game, clips)['problems']))


class Rounds(Base):
    def test_spending_by_card_and_old_rounds_kept(self):
        p = profile(cues={'hit': profile()['cues']['hit']}, music={}, legacy_card='KES-C-38',
                    rounds={'KES-C-38': {'budget_usd': 15}, 'KES-C-49': {'budget_usd': 10}})
        self.cache.mkdir(parents=True)
        # Old rounds: KES-C-38 entries carry no card, KES-C-49 ones do; the header still names the last round's cap.
        (self.cache / 'ledger.json').write_text(json.dumps({'schema': 1, 'card': 'KES-C-49', 'budget_usd': 10,
                                                            'stop_margin_usd': 0.5, 'entries': [
            {'cue': 'old', 'status': 'ok', 'credits': 9000, 'cost_usd': 1.5},
            {'cue': 'old', 'card': 'KES-C-49', 'status': 'ok', 'credits': 600, 'cost_usd': 0.1}]}))
        out = self.run_live(p, Fake())
        self.assertEqual(out['cues'], {'hit': 'accepted'})
        led = self.ledger()
        self.assertEqual(len(led['entries']), 3, 'old entries kept')
        self.assertEqual(led['entries'][-1]['card'], 'KES-C-76')
        self.assertEqual(led['rounds'], p['rounds'])
        for gone in ('card', 'budget_usd', 'stop_margin_usd'):
            self.assertNotIn(gone, led, 'no current round in the header any more')
        self.assertEqual(led['spend_limit'], el.SPEND_LIMIT)
        self.assertEqual(set(led['spent_by_card']), {'KES-C-38', 'KES-C-49', 'KES-C-76'})
        self.assertAlmostEqual(led['spent_by_card']['KES-C-76'], 24 * 5 / 30000, places=6)
        self.assertAlmostEqual(led['spent_usd'], 1.6 + 24 * 5 / 30000, places=6)
        rep = el.report(p, self.cache)
        self.assertEqual(rep['spent_by_card'], led['spent_by_card'])
        self.assertEqual(rep['credits_by_card'], {'KES-C-38': 9000, 'KES-C-49': 600, 'KES-C-76': 24})
        self.assertEqual(rep['cues']['old']['card'], 'KES-C-38')
        # verify holds the old rounds to their caps; a card without a round (KES-C-76) is fine.
        self.assertTrue(el.verify(p, self.cache)['ok'], el.verify(p, self.cache))
        tight = dict(p, rounds={'KES-C-38': {'budget_usd': 1}, 'KES-C-49': {'budget_usd': 10}})
        self.assertTrue(any('KES-C-38 spent' in x for x in el.verify(tight, self.cache)['problems']))

    def test_music_counter_read_again_until_it_moves(self):
        p = profile(cues={}, music_counter_wait_s=[5, 15, 30])
        fake = Fake(music_cost=0)
        waits = []
        reads = []
        real = fake.__call__

        def lagging(method, url, headers, body, timeout):
            out = real(method, url, headers, body, timeout)
            if url.endswith(el.SUB_PATH) and any(c[0] == 'POST' for c in fake.calls):
                reads.append(1)
                if len(reads) == 2:        # the counter catches up on the first re-read
                    fake.count += 777
                    out = real(method, url, headers, body, timeout)
            return out

        out = el.run_live(p, transport=lagging, sleep=waits.append, cache=self.cache, work=self.work, decoder=loud,
                          env=self.env)
        e = self.ledger()['entries'][0]
        self.assertEqual((e['credits'], e['cost_basis']), (777, 'subscription delta'))
        self.assertEqual(waits, [5])
        self.assertEqual(out['cues'], {'battle_bgm': 'accepted'})


class CommittedMusic(unittest.TestCase):
    """KES-C-49: the committed loops, their prompts and this round's spending. KES-C-120: the jungle, dungeon and
    new boss tracks (softer, not 8-bit) and the KES-C-49 boss track retired."""

    KES_C49 = {'stage_bgm', 'home_bgm'}
    KES_C120 = {'jungle_dark_bgm', 'dungeon_bgm', 'dungeon_boss_bgm'}
    # jungle_bgm: owner, Q-179: too cute; jungle_dark2_bgm: the fifth version's second candidate (KES-C-135, after Q-181)
    KES_C120_RETIRED = {'jungle_bgm', 'jungle_dark2_bgm'}

    def test_tracks_prompts_and_spend(self):
        p = el.load_profile()
        self.assertEqual(set(p['music']), self.KES_C49 | self.KES_C120)
        self.assertEqual(p['retired']['boss_bgm']['replaced_by'], 'dungeon_boss_bgm')
        self.assertEqual(p['retired']['jungle_bgm']['replaced_by'], 'jungle_dark_bgm')
        self.assertEqual(p['retired']['jungle_dark2_bgm']['replaced_by'], 'jungle_dark_bgm')
        for cue in ('jungle_dark_bgm',):     # Q-179: a loot-hunting action RPG, not cute
            t = p['music'][cue]['text'].lower()
            self.assertTrue('dark' in t and 'action rpg' in t and 'not cute' in t or 'rather than cute' in t, cue)
            self.assertIn('no mallet percussion', t, cue)
        for cue, c in p['music'].items():
            t = c['text'].lower()
            self.assertIn('melody', t, cue)
            self.assertIn('loop', t, cue)
            self.assertTrue(c['loop'], cue)
            if cue in self.KES_C49:
                self.assertIn('8-bit', t, cue)
            else:      # owner (KES-C-118 item 6): not limited to 8-bit, softer than before
                self.assertNotIn('8-bit', t, cue)
                for k in ('no chiptune', 'no harsh', 'smooth'):
                    self.assertTrue(k in t or k.replace('harsh', 'shrill') in t, f'{cue}: {k}')
                self.assertEqual(c['sec'], 90, cue)
        led = el.Ledger(el.CACHE / 'ledger.json', p)
        mine = [e for e in led.entries if e.get('card') == 'KES-C-49']
        calls = [e for e in mine if e.get('status') in ('ok', 'http_error')]
        self.assertTrue(calls)
        for e in calls:
            text = p['music'][e['cue']]['text'] if e['cue'] in p['music'] else None
            if text is not None:
                self.assertEqual(e['prompt'], text, 'the ledger records the prompt sent')
        self.assertLessEqual(led.spent('KES-C-49'), p['rounds']['KES-C-49']['budget_usd'])
        self.assertLessEqual(led.credits('KES-C-49'), 15000, 'the KES-C-49 round kept to its credit share')
        self.assertEqual(led.data['rounds'], p['rounds'], 'the committed ledger keeps the old rounds')
        new = [e for e in led.entries if e.get('card') == 'KES-C-120']
        calls = [e for e in new if e.get('status') == 'ok' and e.get('kind') == 'music']
        self.assertEqual({e['cue'] for e in calls}, self.KES_C120 | self.KES_C120_RETIRED, 'one call a track')
        self.assertEqual(len(calls), len(self.KES_C120 | self.KES_C120_RETIRED))
        for e in calls:
            if e['cue'] in p['music']:
                self.assertEqual(e['prompt'], p['music'][e['cue']]['text'])
            self.assertTrue(e['accepted'])
        # The first three were booked at the ceiling while the counter lagged, then adjusted to the counter's move
        # (16,392 -> 19,767); the two fifth-version tracks read the counter right away: 1,125 each, 750 a minute.
        self.assertEqual(sum(e.get('credits') or 0 for e in new if e.get('kind') == 'music' or e.get('status') == 'adjust'), 5625)
        # Third version (Q-174): one 30 s ambient take each, 300 credits by the cost header, accepted by hand
        # (accept) because the soft beds fell under the general peak floor of the time.
        amb = [e for e in new if e.get('status') == 'ok' and e.get('kind') == 'sfx']
        self.assertEqual(sorted({e['cue'] for e in amb}), ['ambient_dungeon', 'ambient_gust_a', 'ambient_gust_b',
                                                            'ambient_jungle', 'ambient_jungle_wind'])
        # fourth version (Q-177): one more jungle take; fifth (C-120#160 B): two takes of each gust, 60 / 50 credits
        self.assertEqual(sum(e['credits'] for e in amb), 900 + 220)
        self.assertEqual(led.credits('KES-C-120'), 6745)

    def test_loops_line_up(self):
        p = el.load_profile()
        loops = el.load_loops()
        self.assertEqual(set(loops) - set(p['retired']), set(p['music']))
        acc = el.accepted(el.Ledger(el.CACHE / 'ledger.json', p))
        for cue, lp in loops.items():
            self.assertEqual(lp['source_sha256'], acc[cue]['output_sha256'], cue)
            self.assertGreaterEqual(lp['sec'], 30, cue)
            # Whole phrases at the measured tempo. KES-C-120: tracks with a weak beat (beat_corr under 0.15) measure a
            # tempo that is off (dungeon_bgm 167.4 BPM for the 84 asked), so they are held to whole bars at the tempo
            # their prompt asks for (dungeon_bgm 57.14 s = 80.0 beats at 84 BPM).
            if lp['beat_corr'] < 0.15:
                text = (p['music'].get(cue) or {}).get('text', '')
                bpm = re.search(r'(\d+) BPM', text)
                if bpm:
                    bars = lp['sec'] * int(bpm.group(1)) / 60 / 4
                    self.assertAlmostEqual(bars, round(bars), delta=0.1, msg=f'{cue}: whole bars at {bpm.group(1)} BPM')
            else:
                beats = lp['body_beats'] / p['loop']['phrase_beats']
                self.assertAlmostEqual(beats, round(beats), delta=0.02, msg=f'{cue}: whole phrases')
            # Across the loop point the levels are those of the uncut original at the start point.
            for k in ('before_dbfs', 'after_dbfs'):
                self.assertAlmostEqual(lp['seam'][k], lp['seam_reference'][k], delta=1.0, msg=f'{cue} {k}')
            self.assertGreater(lp['seam']['min_dbfs_near_wrap'], -40, cue)
            self.assertEqual(lp['format'], 'qoa')
        self.assertEqual(len({lp['sha256'] for lp in loops.values()}), len(loops))
        for cue in self.KES_C120:
            self.assertGreaterEqual(loops[cue]['sec'], 40, cue)


if __name__ == '__main__':
    unittest.main(verbosity=1)

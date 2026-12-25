extends RefCounted
# KES-C-69 test helper: a scripted battle heard through the game's cue policy (src/ui/sfx.gd
# cues() then voice(), as battle_view plays them), and an offline mixdown of what the Sfx bus
# receives before its limiter: every voice's 16-bit samples at its volume_db and pitch, summed.
const BattleSim = preload("res://src/battle/battle_sim.gd")
const Sfx = preload("res://src/ui/sfx.gd")
const Finger = preload("res://tests/lib/scripted_finger.gd")
const LevelUp = preload("res://tests/lib/levelup.gd")
const HeroPath = preload("res://tests/lib/hero_path.gd")
const Heroes = preload("res://src/meta/heroes.gd")
const RATE := 44100
# Scripted battles that between them raise every battle cue: lightning and fire skills, the
# boss kit, a guard's shield, frost (c69_sfx.gd, c69_sound.gd).
# KES-C-101: the heroes are at LEVEL (tests/lib/hero_path.gd points) with the skill slots given
# in each run, every slotted skill learned at least at 1 (a fixture, not a reachable spend), so
# the four runs cast all 12 class skills between them (sfx.json "skill" by skill) and still last.
const RUNS := {
    "storm_1_2": {"stage": "pine_02", "team": {"lead": "nick", "aids": ["penny", "astra"]},
        "prefs": ["chain", "meteor", "burn", "blast", "frost", "crit", "nova"],
        "slots": {"nick": ["arcane_missiles", "fireball", "frost_nova"], "penny": ["thorns", "heal", "blessing"], "astra": ["meteor", "fireball", "frost_nova"]}},
    "guard_1_3": {"stage": "pine_03", "team": {"lead": "bruno", "aids": ["penny", "nick"]},
        "prefs": ["crit", "ricochet", "blast", "pulse", "chain", "nova"],
        "slots": {"bruno": ["shield_wall", "war_cry", "whirlwind"], "penny": ["healing_ring", "heal", "thorns"], "nick": ["frost_nova", "fireball", "meteor"]}},
    "frost_1_4": {"stage": "pine_04", "team": {"lead": "penny", "aids": ["nick", "astra"]},
        "prefs": ["frost", "crit", "meteor", "pierce", "ricochet"],
        "slots": {"penny": ["thorns", "blessing", "heal"], "nick": ["frost_nova", "arcane_missiles", "fireball"], "astra": ["meteor", "frost_nova", "fireball"]}},
    "hammer_1_5": {"stage": "pine_05", "team": {"lead": "astra", "aids": ["penny", "bruno"]},
        "prefs": ["chain", "meteor", "burn", "crit", "frost", "nova", "blast"],
        "slots": {"astra": ["meteor", "arcane_missiles", "fireball"], "penny": ["heal", "thorns", "healing_ring"], "bruno": ["charge", "war_cry", "whirlwind"]}},
}
const LEVEL := 5

# BattleSim options.heroes for a run: every hero of team at LEVEL with the slots given.
static func heroes(team: Dictionary, slots: Dictionary) -> Dictionary:
    var d: Dictionary = HeroPath.data()
    var out := {}
    for id in [team.lead] + Array(team.aids):
        if id == null:
            continue
        var lo: Dictionary = HeroPath.loadout(d, str(id), LEVEL)
        if slots.has(id):
            lo.slots = slots[id].duplicate()
            for sk in lo.slots:
                var n: String = Heroes.skill_node(d, str(id), str(sk))
                lo.nodes[n] = maxi(1, int(lo.nodes.get(n, 0)))
        out[str(id)] = lo
    return out

# {cues: [[sec, cue, clip, pitch, volume_db]], outcome, sec, events: {type: count}}
static func run(stage: String, team: Dictionary, prefs: Array, seed := 1, max_ticks := 7200, sfx = null, slots: Dictionary = {}) -> Dictionary:
    var s = BattleSim.new({}, stage, {"seed": seed, "team": team, "heroes": heroes(team, slots)})
    if sfx == null:
        sfx = Sfx.new({}, s.hz)
    var out: Array = []
    var seen := {}
    while s.outcome == "" and s.tick_count < max_ticks:
        LevelUp.sim(s, prefs)
        Finger.active(s, false, 0)
        s.step()
        var ev: Array = s.drain_events()
        for e in ev:
            var k := str(e.type)
            if k == "damage":
                k += ":" + str(e.get("tag", ""))
            elif k in ["blast", "chain", "up_fx", "skill"]:
                k += ":" + str(e.get("kind", e.get("tag", e.get("fx", e.get("hero", "")))))
            seen[k] = int(seen.get(k, 0)) + 1
        for id in sfx.cues(ev):
            var v: Dictionary = sfx.voice(id)
            out.append([float(s.tick_count) / s.hz, id, v.clip, v.pitch, v.volume_db])
    return {"cues": out, "outcome": s.outcome, "sec": float(s.tick_count) / s.hz, "events": seen}

# Mono floats of a 16-bit AudioStreamWAV at RATE (its own mix rate resampled linearly).
static func pcm(w: AudioStreamWAV) -> PackedFloat32Array:
    var out := PackedFloat32Array()
    if w == null or w.format != AudioStreamWAV.FORMAT_16_BITS:
        return out
    var d: PackedByteArray = w.data
    var ch := 2 if w.stereo else 1
    var n := d.size() / (2 * ch)
    var raw := PackedFloat32Array()
    raw.resize(n)
    for i in range(n):
        raw[i] = d.decode_s16(i * 2 * ch) / 32768.0
    if w.mix_rate == RATE:
        return raw
    return stretch(raw, float(w.mix_rate) / RATE)

# Linear resampling by speed (pitch_scale 1.04 plays 4 % faster and shorter).
static func stretch(x: PackedFloat32Array, speed: float) -> PackedFloat32Array:
    if is_equal_approx(speed, 1.0):
        return x
    var n := int(x.size() / speed)
    var out := PackedFloat32Array()
    out.resize(n)
    for i in range(n):
        var p := i * speed
        var j := int(p)
        var a: float = x[j] if j < x.size() else 0.0
        var b: float = x[j + 1] if j + 1 < x.size() else 0.0
        out[i] = a + (b - a) * (p - j)
    return out

# {peak_db, peak_sec, sec, max_voices}: the sum of every cued voice (sfx.stream(clip), volume_db,
# pitch) before any bus limiter. Voices without 16-bit PCM (an MP3) are listed in skipped.
static func mixdown(cues: Array, sfx) -> Dictionary:
    var cache := {}
    var end := 0.0
    var skipped := {}
    for c in cues:
        var key := "%s@%.3f" % [c[2], c[3]]
        if not cache.has(key):
            var w = sfx.stream(str(c[2]))
            cache[key] = stretch(pcm(w), float(c[3])) if w is AudioStreamWAV else PackedFloat32Array()
            if not (w is AudioStreamWAV):
                skipped[str(c[2])] = true
        end = maxf(end, float(c[0]) + float(cache[key].size()) / RATE)
    var buf := PackedFloat32Array()
    buf.resize(int(end * RATE) + 1)
    buf.fill(0.0)
    var count := PackedInt32Array()
    count.resize(int(end * 100) + 1)
    count.fill(0)
    for c in cues:
        var x: PackedFloat32Array = cache["%s@%.3f" % [c[2], c[3]]]
        var g := db_to_linear(float(c[4]))
        var s := int(float(c[0]) * RATE)
        for i in range(x.size()):
            buf[s + i] += x[i] * g
        for k in range(int(float(c[0]) * 100), mini(count.size(), int((float(c[0]) + float(x.size()) / RATE) * 100) + 1)):
            count[k] += 1
    var peak := 0.0
    var at := 0
    for i in range(buf.size()):
        var a := absf(buf[i])
        if a > peak:
            peak = a
            at = i
    var most := 0
    for v in count:
        most = maxi(most, v)
    return {"peak_db": linear_to_db(maxf(peak, 1e-9)), "peak_sec": float(at) / RATE, "sec": end, "max_voices": most,
        "skipped": skipped.keys()}

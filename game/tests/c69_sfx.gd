extends SceneTree
# KES-C-69 headless tests for the sound redo: events map to the new cues (normal hit, crit,
# lightning and fire skills, frost, meteors, hero down / revive, guard shield) through the
# sfx.json {by, map, else, flag} entries; a batch keeps at most max_per_batch cues by priority,
# replaced cues drop out, each cue waits gap_sec and holds at most max_live voices; hit voices
# rotate over three clips and small pitch steps; the Sfx and Music buses carry hard limiters;
# every installed layered WAV loads as 44.1 kHz mono 16-bit under the peak ceiling; four
# scripted battles raise every battle cue and their summed voices stay under the master
# ceiling before any limiter.
#   godot --headless --path game --script res://tests/c69_sfx.gd
const Sfx = preload("res://src/ui/sfx.gd")
const Run = preload("res://tests/lib/sound_run.gd")
const Finger = preload("res://tests/lib/scripted_finger.gd")
const PEAK_DB := -3.0          # art/sfx_mix.json peak_db
var failures := 0

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    run.call_deferred()

func run():
    test_resolve()
    test_limits()
    test_priority()
    test_variants()
    test_buses()
    test_installed_wavs()
    test_battles()
    await test_view()
    print("C69_SFX failures=", failures)
    quit(1 if failures else 0)

func e(type: String, tick: int, extra := {}) -> Dictionary:
    var d := {"type": type, "tick": tick}
    d.merge(extra)
    return d

func test_resolve():
    var s = Sfx.new()
    var want := [
        [e("damage", 0, {"tag": "normal"}), "hit"], [e("damage", 0, {"tag": "normal", "crit": true}), "hit_crit"],
        [e("damage", 0, {"tag": "shield_out"}), "hit"], [e("damage", 0, {"tag": "arc"}), ""],
        [e("damage", 0, {"tag": "up_burn"}), "burn"], [e("damage", 0, {"tag": "up_meteor"}), ""],
        [e("chain", 0, {"tag": "arc"}), "zap"], [e("chain", 0, {"tag": "hammer"}), "thunder"],
        [e("blast", 0, {"kind": "bounce_bomb"}), "fire_blast"], [e("blast", 0, {"kind": "barrel"}), "fire_blast"],
        [e("blast", 0, {"kind": "bomb"}), "fire_pop"], [e("blast", 0, {"kind": "overkill"}), "fire_pop"],
        [e("skill", 0, {"hero": "bruno", "skill": "whirlwind"}), "whoosh"], [e("skill", 0, {"hero": "penny", "skill": "thorns"}), "bomb_toss"],
        [e("skill", 0, {"hero": "nick"}), ""], [e("spark", 0), "zap_small"], [e("aftershock", 0), "zap_small"],
        [e("up_fx", 0, {"fx": "chain"}), "zap_small"], [e("up_fx", 0, {"fx": "meteor_mark"}), "meteor_fall"],
        [e("up_fx", 0, {"fx": "meteor"}), "meteor"], [e("up_fx", 0, {"fx": "nova"}), "nova"],
        [e("up_fx", 0, {"fx": "bounce"}), ""], [e("freeze", 0), "freeze"], [e("guard_shield", 0), "shield_up"],
        [e("team_damage", 0), "hurt"], [e("hero_down", 0), "hero_down"], [e("hero_revive", 0), "revive"],
        [e("warn", 0, {"unit": "ogre"}), "boss_windup"], [e("sunder", 0), "shield_break"]]
    for w in want:
        check(s.event_cue(w[0]) == w[1], "%s -> %s (got %s)" % [w[0], w[1], s.event_cue(w[0])])
    check(Sfx.resolve("hit", {}) == "hit" and Sfx.resolve({"by": "x", "map": {}, "else": "y"}, {}) == "y", "resolve: string and else")
    for id in Sfx.named(s.cfg):
        check(s.has_sound(id), "named cue %s has a sound" % id)

func test_limits():
    var s = Sfx.new()
    var hz: int = s.hz
    check(s.cues([e("damage", 0, {"tag": "normal"})]) == ["hit"], "first hit plays")
    check(s.cues([e("damage", 4, {"tag": "normal"})]).is_empty(), "hit 4 ticks later merges (80 ms)")
    check(s.cues([e("damage", 5, {"tag": "normal"})]) == ["hit"], "hit 5 ticks later plays")
    # Four heroes hit by one slam: one hurt sound; the next hit 0.12 s on may add a second voice, not a third.
    var team := [e("team_damage", 100), e("team_damage", 100), e("team_damage", 100), e("team_damage", 100)]
    check(s.cues(team) == ["hurt"], "one hurt for four heroes hit at once")
    var hw: int = s.merge_ticks("hurt")
    check(hw > 3 and s.cues([e("team_damage", 100 + hw - 1)]).is_empty(), "hurt waits its gap (%d ticks)" % hw)
    check(s.cues([e("team_damage", 100 + hw)]) == ["hurt"], "second hurt after the gap")
    # max_live: with no gap, a third voice of the cue waits until one of the two has ended.
    var c: Dictionary = Sfx.load_cfg()
    c.limits["hurt"] = {"gap_sec": 0.0, "max_live": 2}
    var m = Sfx.new(c)
    var len_ticks := ceili(m.stream("hurt").get_length() * hz)
    check(m.cues([e("team_damage", 100)]) == ["hurt"] and m.cues([e("team_damage", 101)]) == ["hurt"], "two hurt voices")
    check(m.cues([e("team_damage", 102)]).is_empty(), "no third hurt voice while two sound")
    check(m.cues([e("team_damage", 100 + len_ticks)]) == ["hurt"], "a voice ended: hurt plays again")
    # Burn ticks every 0.5 s per patch, several patches at once: at most one crackle, 0.3 s apart.
    check(s.cues([e("damage", 300, {"tag": "up_burn"}), e("damage", 300, {"tag": "up_burn"})]) == ["burn"], "one burn per batch")
    check(s.cues([e("damage", 310, {"tag": "up_burn"})]).is_empty(), "burn holds 0.3 s")
    check(s.cues([e("damage", 318, {"tag": "up_burn"})]) == ["burn"], "burn after 0.3 s")
    # Replacements: a shield break eats the batch's hit and crit, a crit eats the plain hit, a fall eats the hurt.
    check(s.cues([e("damage", 400, {"tag": "normal"}), e("damage", 400, {"tag": "normal", "crit": true})]) == ["hit_crit"], "crit replaces hit")
    check(s.cues([e("damage", 410, {"tag": "normal", "crit": true}), e("sunder", 410)]) == ["shield_break"], "shield break replaces crit")
    check(s.cues([e("team_damage", 500), e("hero_down", 500)]) == ["hero_down"], "hero down replaces hurt")
    s.enabled = false
    check(s.cues([e("damage", 600, {"tag": "normal"})]).is_empty(), "disabled: nothing")
    s.enabled = true
    s.clear()
    check(s.cues([e("team_damage", 1)]) == ["hurt"] and s.cues([e("team_damage", 2)]).is_empty(), "clear resets limits")

func test_priority():
    var s = Sfx.new()
    var batch := [e("damage", 10, {"tag": "normal"}), e("damage", 10, {"tag": "up_burn"}), e("up_fx", 10, {"fx": "chain"}),
        e("skill", 10, {"hero": "bruno", "skill": "whirlwind"}), e("blast", 10, {"kind": "bomb"}), e("chain", 10, {"tag": "hammer"}),
        e("warn", 10, {"unit": "ogre"})]
    var got: Array = s.cues(batch)
    check(got.size() == int(s.cfg.max_per_batch), "batch capped at max_per_batch (%s)" % [got])
    check(got[0] == "boss_windup" and got[1] == "thunder", "boss warning first, then the lightning (%s)" % [got])
    check(not got.has("hit") and not got.has("burn"), "hits and burn yield to skills in a full batch (%s)" % [got])

func test_variants():
    var s = Sfx.new()
    var vs: Array = s.cfg.variants.hit
    var steps: Array = s.cfg.pitch.hit
    var clips: Array = []
    var pitches: Array = []
    for i in range(6):
        var v: Dictionary = s.voice("hit")
        clips.append(v.clip)
        pitches.append(v.pitch)
        check(v.stream is AudioStreamWAV and is_equal_approx(v.volume_db, float(s.cfg.volume_db)), "hit voice is a levelled WAV at volume_db")
    check(clips == [vs[0], vs[1], vs[2], vs[0], vs[1], vs[2]], "hit rotates over its three clips: %s" % [clips])
    check(pitches == [steps[0], steps[1], steps[2], steps[3], steps[4], steps[0]], "pitch steps cycle: %s" % [pitches])
    check(s.voice("thunder").pitch == 1.0 and s.voice("thunder").clip == "thunder", "cue without variants or steps: itself at pitch 1")
    check(s.source("hit") == "clip", "hit resolves to a clip")
    var legacy = Sfx.new(_with({"boss_slam": {"file": "res://tests/fixtures/tone.mp3"}}))
    var lv: Dictionary = legacy.voice("boss_slam")
    check(lv.stream is AudioStreamMP3 and is_equal_approx(lv.volume_db, float(legacy.cfg.volume_db) + float(legacy.cfg.clip_volume_db)),
        "an old MP3 without gain_db keeps clip_volume_db")
    var tones = Sfx.new(_with({}))
    check(tones.source("hit") == "synth" and tones.voice("hit").stream is AudioStreamWAV, "no clips: hit falls back to the K03d tone")

func _with(clips: Dictionary) -> Dictionary:
    var c: Dictionary = Sfx.load_cfg()
    c["clips"] = clips
    return c

func _limiter(bus: int):
    for k in range(AudioServer.get_bus_effect_count(bus)):
        var fx := AudioServer.get_bus_effect(bus, k)
        if fx is AudioEffectHardLimiter:
            return fx
    return null

func test_buses():
    var cfg: Dictionary = Sfx.load_cfg()
    var names: Dictionary = Sfx.setup_buses(cfg)
    Sfx.setup_buses(cfg)
    var sb := AudioServer.get_bus_index(names.sfx)
    var mb := AudioServer.get_bus_index(names.music)
    check(names.sfx == "Sfx" and names.music == "Music" and sb > 0 and mb > 0, "Sfx and Music buses exist")
    check(AudioServer.get_bus_send(sb) == "Master" and AudioServer.get_bus_send(mb) == "Master", "both feed Master")
    var a = _limiter(sb)
    var m = _limiter(0)
    check(a != null and is_equal_approx(a.ceiling_db, float(cfg.buses.sfx_limit_db)), "Sfx hard limiter at sfx_limit_db")
    check(m != null and is_equal_approx(m.ceiling_db, float(cfg.buses.master_limit_db)), "Master hard limiter at master_limit_db")
    check(AudioServer.get_bus_effect_count(sb) == 1 and AudioServer.get_bus_effect_count(0) == 1, "setting up twice adds no second limiter")
    check(float(cfg.buses.master_limit_db) <= -0.5 and float(cfg.buses.sfx_limit_db) <= float(cfg.buses.master_limit_db), "ceilings under full scale")

func test_installed_wavs():
    var s = Sfx.new()
    var n := 0
    for id in s.clips:
        var c: Dictionary = s.clips[id]
        if not str(c.file).ends_with(".wav"):
            continue
        n += 1
        var w = s.stream(id)
        check(w is AudioStreamWAV and w.format == AudioStreamWAV.FORMAT_16_BITS and w.mix_rate == 44100 and not w.stereo,
            "%s: 44.1 kHz mono 16-bit" % id)
        var x: PackedFloat32Array = Run.pcm(w)
        var peak := 0.0
        for v in x:
            peak = maxf(peak, absf(v))
        check(peak <= db_to_linear(PEAK_DB) + 0.0002 and peak > db_to_linear(-30.0), "%s: peak %.2f dBFS under %.1f" % [id, linear_to_db(peak), PEAK_DB])
        check(absf(x[x.size() - 1]) < 0.002, "%s: ends on silence" % id)
        check(absf(w.get_length() - float(c.sec)) < 0.01, "%s: length matches audio_clips.json" % id)
    check(n >= 30, "every sound effect ships as a layered WAV (%d)" % n)
    check(s.problems.is_empty(), "no clip problems: %s" % [s.problems])

func test_battles():
    var s0 = Sfx.new()
    var ceiling := float(s0.cfg.buses.master_limit_db)
    var seen := {}
    for name in Run.RUNS:
        var r: Dictionary = Run.RUNS[name]
        var sfx = Sfx.new({}, 60)
        var res: Dictionary = Run.run(r.stage, r.team, r.prefs, 1, 7200, sfx, r.get("slots", {}))
        for c in res.cues:
            seen[c[1]] = true
        var mix: Dictionary = Run.mixdown(res.cues, sfx)
        check(mix.skipped.is_empty(), "%s: every voice mixed (%s)" % [name, mix.skipped])
        check(mix.peak_db <= ceiling, "%s: summed voices peak %.2f dBFS at %.2f s, under %.1f before any limiter" % [name, mix.peak_db, mix.peak_sec, ceiling])
        check(mix.max_voices <= int(sfx.cfg.voices), "%s: at most %d voices at once (%d)" % [name, int(sfx.cfg.voices), mix.max_voices])
        var hits: Array = res.cues.filter(func(c): return c[1] == "hit")
        var gap := 1e9
        for i in range(1, hits.size()):
            gap = minf(gap, float(hits[i][0]) - float(hits[i - 1][0]))
        check(hits.size() > 10 and gap >= 0.08 - 0.001, "%s: hits at least 80 ms apart (%.3f s)" % [name, gap])
        print("C69_SFX run %s %s %.1f s cues=%d peak=%.2f dBFS voices=%d" % [name, res.outcome, res.sec, res.cues.size(), mix.peak_db, mix.max_voices])
    for c in ["hit", "hit_crit", "hurt", "shield_break", "whoosh", "bomb_toss", "shield_up", "zap", "zap_small", "thunder",
            "fire_blast", "fire_pop", "meteor_fall", "meteor", "burn", "freeze", "nova", "boss_windup", "boss_slam"]:
        check(seen.has(c), "scripted battles raise " + c)

func test_view():
    var view = load("res://scenes/battle.tscn").instantiate()
    view.save_dir = ""   # in-memory profile, never the player's save
    view.manual = true
    view.home_at_start = false
    view.settings_path = "user://c69_settings.cfg"
    DirAccess.remove_absolute(view.settings_path)
    root.add_child(view)
    await process_frame
    check(view.voices.size() == int(view.sfx.cfg.voices) and view.voices.size() <= 12, "voice pool of %d (docs/05: at most 12)" % view.voices.size())
    check(view.voices.all(func(v): return v.bus == "Sfx") and view.music_player.bus == "Music" and view.music_out.bus == "Music",
        "the view plays voices on Sfx and music on Music")
    var steps: Array = view.sfx.cfg.pitch.hit
    var hit_streams: Array = view.sfx.cfg.variants.hit.map(func(id): return view.sfx.stream(id))
    var hit_voice = null
    for i in range(3600):
        if view.flow.overlay == "levelup":
            var r: Array = view.flow.ui.layout.levelup_cards[0]
            view.press(Vector2(r[0] + r[2] * 0.5, r[1] + r[3] * 0.5), 1)
        Finger.active(view.flow.sim)
        view.tick(1.0 / 60.0)
        for v in view.voices:
            if v.stream != null and v.stream in hit_streams:
                hit_voice = v
        if hit_voice != null:
            break
    check(hit_voice != null and steps.any(func(p): return is_equal_approx(p, hit_voice.pitch_scale)), "a hit voice got a pitch step")
    check(hit_voice != null and is_equal_approx(hit_voice.volume_db, float(view.sfx.cfg.volume_db)), "levelled WAV plays at volume_db")
    view.free()
    DirAccess.remove_absolute("user://c69_settings.cfg")

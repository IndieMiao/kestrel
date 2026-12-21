extends SceneTree
# K03d headless tests for the synthesized cue sounds and the persisted sound toggle: every
# cue synthesizes deterministic, non-silent 16-bit PCM; sim events map to hit / hurt /
# shield_break / wave_start and the result panel to victory / defeat; hits merge inside
# 80 ms; the pause panel toggle silences cues, stops playing voices, and a new flow or a
# new battle scene reading the same settings file starts with sound still off.
#   godot --headless --path game --script res://tests/k03d_av.gd
const Finger = preload("res://tests/lib/scripted_finger.gd")
const WaveContent = preload("res://tests/lib/wave_content.gd")  # KES-C-30: old timed-wave stages
const BattleFlow = preload("res://src/ui/battle_flow.gd")
const Sfx = preload("res://src/ui/sfx.gd")
const SETTINGS := "user://k03d_settings.cfg"
const CUES := ["hit", "hurt", "shield_break", "wave_start", "victory", "defeat"]
var failures := 0

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    run.call_deferred()

func run():
    test_synth()
    test_mapping()
    test_cues()
    test_cues_in_battle()
    test_settings()
    await test_view_audio()
    DirAccess.remove_absolute(SETTINGS)
    print("K03D_AV failures=", failures)
    quit(1 if failures else 0)

func center(a: Array) -> Vector2:
    return Vector2(a[0] + a[2] * 0.5, a[1] + a[3] * 0.5)

func ev(type: String, tick: int) -> Dictionary:
    return {"type": type, "tick": tick}

# ---- tests ----

func test_synth():
    var s = Sfx.new()
    var rate: int = s.cfg.mix_rate
    for id in s.ids():
        var segs: Array = s.cfg.sounds[id]
        var end := 0.0
        for g in segs:
            check(g.wave in Sfx.WAVES, "%s uses a known wave" % id)
            end = maxf(end, float(g.at) + float(g.sec))
        var a: PackedFloat32Array = Sfx.synth(segs, rate, float(s.cfg.attack_sec))
        var peak := 0.0
        for v in a:
            peak = maxf(peak, absf(v))
        check(a.size() == ceili(end * rate), "%s length follows its segments" % id)
        check(peak > 0.05 and peak <= 1.0, "%s is audible and not clipped past 1 (peak %.3f)" % [id, peak])
        check(absf(a[0]) < 0.01 and absf(a[a.size() - 1]) < 0.01, "%s starts and ends near silence (no click)" % id)
        var b: PackedByteArray = Sfx.pcm16(a)
        check(b.size() == a.size() * 2 and b == Sfx.pcm16(Sfx.synth(segs, rate, float(s.cfg.attack_sec))), "%s PCM is deterministic" % id)
        var w: AudioStreamWAV = s.stream(id)
        check(w.format == AudioStreamWAV.FORMAT_16_BITS and w.mix_rate == rate and not w.stereo, "%s stream format" % id)
        check(w.data == b and w.get_length() > 0.02 and w.get_length() < 1.5, "%s stream holds the PCM (%.2f s)" % [id, w.get_length()])
        check(s.stream(id) == w, "%s stream cached" % id)
    check(Sfx.pcm16(PackedFloat32Array([1.0, -1.0, 0.0])) == PackedByteArray([0xFF, 0x7F, 0x01, 0x80, 0, 0]), "pcm16 little-endian full scale")

func test_mapping():
    var s = Sfx.new()
    var mapped: Array = s.cfg.events.values() + s.cfg.results.values()
    for c in CUES:
        check(c in mapped and s.cfg.sounds.has(c), "cue %s is mapped and has a sound" % c)
    for id in mapped:
        check(s.cfg.sounds.has(id), "mapped cue %s exists" % id)

func test_cues():
    var s = Sfx.new()
    check(s.cues([ev("damage", 10)]) == ["hit"], "damage -> hit")
    check(s.cues([ev("damage", 12)]).is_empty(), "hit 2 ticks later merges")
    check(s.cues([ev("damage", 15)]) == ["hit"], "hit 5 ticks (83 ms) later plays again")
    check(s.cues([ev("damage", 30), ev("damage", 30)]) == ["hit"], "one hit per batch")
    check(s.cues([ev("damage", 60), ev("sunder", 60)]) == ["shield_break"], "a shield break replaces that batch's hit")
    check(s.cues([ev("team_damage", 61)]) == ["hurt"], "team damage -> hurt")
    check(s.cues([ev("wave_start", 62), ev("spawn", 62)]) == ["wave_start"], "wave start; other events silent")
    check(s.result_cue("victory", 70) == "victory" and s.result_cue("defeat", 71) == "defeat", "result cues")
    check(s.result_cue("", 72) == "", "no cue without an outcome")
    check(s.played.map(func(p): return p[1]) == ["hit", "hit", "hit", "shield_break", "hurt", "wave_start", "victory", "defeat"], "played log")
    s.enabled = false
    check(s.cues([ev("damage", 200), ev("team_damage", 200), ev("sunder", 200), ev("wave_start", 200)]).is_empty(), "disabled: no cues")
    check(s.result_cue("victory", 201) == "", "disabled: no result cue")
    s.enabled = true
    s.clear()
    check(s.played.is_empty() and s.cues([ev("damage", 1)]) == ["hit"], "clear resets the merge window")

# The standing 1-1 run (K03a: wins in 66 s, 3 sunders, 7 team hits) raises every battle cue.
func test_cues_in_battle():
    var f = BattleFlow.new(WaveContent.load_all(), {}, SETTINGS)
    var s = Sfx.new({}, f.sim.hz)
    var seen := {}
    for i in range(6000):
        for c in s.cues(f.step()):
            seen[c] = true
        if f.overlay == "choice":
            f.press(center(f.ui.layout.choice_cards.regroup), 0)
        if f.overlay == "result":
            break
    check(f.overlay == "result" and f.result_model().outcome == "victory", "standing run wins")
    for c in ["hit", "hurt", "shield_break", "wave_start"]:
        check(seen.has(c), "battle raised " + c)
    check(s.result_cue(f.result_model().outcome, f.sim.tick_count) == "victory", "victory cue")
    var hits: Array = s.played.filter(func(p): return p[1] == "hit")
    var gap := 100000
    for i in range(1, hits.size()):
        gap = mini(gap, int(hits[i][0]) - int(hits[i - 1][0]))
    check(hits.size() > 5 and gap >= 5, "hits at least 80 ms apart (min gap %d ticks)" % gap)
    f.retry()
    f.pause()
    f.press(center(f.ui.layout.panel_buttons.quit), 0)
    f.press(center(f.ui.layout.confirm_buttons.yes), 0)
    check(f.overlay == "result" and s.result_cue(f.result_model().outcome, f.sim.tick_count) == "defeat", "quit -> defeat cue")

func test_settings():
    DirAccess.remove_absolute(SETTINGS)
    var f = BattleFlow.new(WaveContent.load_all(), {}, SETTINGS)
    check(f.sfx_on == bool(f.ui.sfx_default) and f.sfx_on, "sound on by default, no settings file")
    check(f.press(center(f.ui.layout.panel_buttons.sfx), 0) == "rally", "sound button only acts on the pause panel")
    f.release(0)
    f.press(center(f.ui.layout.pause), 0)
    check(f.press(center(f.ui.layout.panel_buttons.sfx), 0) == "sfx" and not f.sfx_on, "pause panel turns sound off")
    check(f.overlay == "pause", "toggle keeps the panel open")
    check(FileAccess.file_exists(SETTINGS), "setting saved")
    var g = BattleFlow.new(WaveContent.load_all(), {}, SETTINGS)
    check(not g.sfx_on, "restart: sound still off")
    g.retry()
    check(not g.sfx_on, "retry keeps sound off")
    g.set_sfx(true)
    check(BattleFlow.new(WaveContent.load_all(), {}, SETTINGS).sfx_on, "turned back on, restart: on")
    # Other sections in the file survive a save.
    var c := ConfigFile.new()
    c.load(SETTINGS)
    c.set_value("other", "keep", 7)
    c.save(SETTINGS)
    g.set_sfx(false)
    c = ConfigFile.new()
    c.load(SETTINGS)
    check(c.get_value("other", "keep", 0) == 7 and c.get_value("audio", "sfx_on", true) == false, "save keeps other settings")

func make_view():
    var view = load("res://scenes/battle.tscn").instantiate()
    view.save_dir = ""   # K06a: in-memory profile, never the player's save
    view.manual = true
    view.settings_path = SETTINGS
    root.add_child(view)
    return view

func tick_until(view, cond: Callable, max_ticks := 6000) -> bool:
    for i in range(max_ticks):
        if cond.call():
            return true
        Finger.active(view.flow.sim)    # KES-C-30: enemies stay put, walk the squad to them
        view.tick(1.0 / 60.0)
    return cond.call()

func test_view_audio():
    DirAccess.remove_absolute(SETTINGS)
    var view = make_view()
    var f = view.flow
    check(view.voices.size() == int(view.sfx.cfg.voices) and view.voices.all(func(v): return v is AudioStreamPlayer), "voice pool")
    check(tick_until(view, func(): return view.sfx.played.any(func(p): return p[1] == "hit")), "view plays hit cues")
    check(view.sfx.played[0][1] == "wave_start", "first cue is the wave start")
    check(view.voices.any(func(v): return v.stream is AudioStreamWAV), "a voice got a synthesized stream")
    # Pause, sound off: voices stop, nothing more is cued.
    view.press(center(f.ui.layout.pause), 1)
    check(view.press(center(f.ui.layout.panel_buttons.sfx), 1) == "sfx" and not f.sfx_on, "view toggles sound off")
    check(view.voices.all(func(v): return not v.playing), "turning sound off stops playing voices")
    await process_frame
    view.press(center(f.ui.layout.panel_buttons.resume), 1)
    var n: int = view.sfx.played.size()
    for i in range(600):
        view.tick(1.0 / 60.0)
    check(view.sfx.played.size() == n, "sound off: no cues during 10 s of battle")
    view.press(center(f.ui.layout.pause), 1)
    view.press(center(f.ui.layout.panel_buttons.quit), 1)
    view.press(center(f.ui.layout.confirm_buttons.yes), 1)
    check(f.overlay == "result" and view.sfx.played.size() == n, "sound off: no defeat cue")
    view.free()
    # A new scene (as after restarting the game) reads the saved setting.
    view = make_view()
    f = view.flow
    check(not f.sfx_on, "new battle scene: sound still off")
    view.press(center(f.ui.layout.pause), 1)
    await process_frame
    view.press(center(f.ui.layout.panel_buttons.sfx), 1)
    check(f.sfx_on, "turned back on")
    view.press(center(f.ui.layout.panel_buttons.quit), 1)
    view.press(center(f.ui.layout.confirm_buttons.yes), 1)
    check(view.sfx.played.size() > 0 and view.sfx.played[-1][1] == "defeat", "quit plays the defeat cue once sound is on")
    var d: int = view.sfx.played.size()
    view.tick(1.0 / 60.0)
    view.press(Vector2(10, 10), 1)
    check(view.sfx.played.size() == d, "result cue plays once")
    view.press(center(f.ui.layout.result_retry), 1)
    check(f.overlay == "" and view.sfx.played.is_empty(), "retry clears the cue log")
    view.free()

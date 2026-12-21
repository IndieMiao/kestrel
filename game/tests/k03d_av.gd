extends SceneTree
# K03d headless tests for the synthesized cue sounds and the persisted sound toggle: every
# cue synthesizes deterministic, non-silent 16-bit PCM; sim events map to hit / hurt /
# shield_break / wave_start and the result panel to victory / defeat; hits merge inside
# 80 ms; the pause panel toggle silences cues, stops playing voices, and a new flow or a
# new battle scene reading the same settings file starts with sound still off.
# KES-C-38: a cue listed in data/audio_clips.json plays its recorded MP3 (fixture here), a
# listed clip that is missing, altered or not MP3 falls back to the tone; boss events map by
# unit; UI presses raise click / choice / draw cues and the result its gold cue; the battle
# track follows the sound switch; every installed clip loads and matches its hash.
#   godot --headless --path game --script res://tests/k03d_av.gd
const Finger = preload("res://tests/lib/scripted_finger.gd")
const WaveContent = preload("res://tests/lib/wave_content.gd")  # KES-C-30: old timed-wave stages
const BattleFlow = preload("res://src/ui/battle_flow.gd")
const Sfx = preload("res://src/ui/sfx.gd")
const BattleView = preload("res://src/ui/battle_view.gd")
const SETTINGS := "user://k03d_settings.cfg"
const CUES := ["hit", "hurt", "shield_break", "wave_start", "victory", "defeat"]
const TONE := "res://tests/fixtures/tone.mp3"
const TONE_SHA := "1eefa10ef1043bd3b442818fecec81f263fae03faca17a2cdfead822a76c0557"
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
    test_clips()
    test_unit_events()
    test_installed_clips()
    await test_view_audio()
    await test_view_ui_and_music()
    test_rare_draw()
    DirAccess.remove_absolute(SETTINGS)
    print("K03D_AV failures=", failures)
    quit(1 if failures else 0)

func center(a: Array) -> Vector2:
    return Vector2(a[0] + a[2] * 0.5, a[1] + a[3] * 0.5)

func ev(type: String, tick: int) -> Dictionary:
    return {"type": type, "tick": tick}

# ---- tests ----

# Config with no recorded clips: the tone tests hold whatever clips are installed.
func tones_cfg() -> Dictionary:
    var c: Dictionary = Sfx.load_cfg()
    c["clips"] = {}
    return c

func with_clips(clips: Dictionary) -> Dictionary:
    var c: Dictionary = Sfx.load_cfg()
    c["clips"] = clips
    return c

func test_synth():
    var s = Sfx.new(tones_cfg())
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
    for id in s.cfg.results.values():
        check(s.cfg.sounds.has(id), "result cue %s has a tone fallback" % id)

func test_cues():
    var s = Sfx.new(tones_cfg())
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
    var s = Sfx.new(tones_cfg(), f.sim.hz)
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

func cue_names(view) -> Array:
    return view.sfx.played.map(func(p): return p[1])

func make_view(home := false):
    var view = load("res://scenes/battle.tscn").instantiate()
    view.save_dir = ""   # K06a: in-memory profile, never the player's save
    view.manual = true
    view.home_at_start = home   # KES-C-48: straight into 1-1 unless home is asked for
    view.settings_path = SETTINGS
    root.add_child(view)
    return view

# KES-C-32: unless pick is false, a level-up panel is answered by tapping its first card.
func tick_until(view, cond: Callable, max_ticks := 6000, pick := true) -> bool:
    for i in range(max_ticks):
        if cond.call():
            return true
        if pick and view.flow.overlay == "levelup":
            view.press(center(view.flow.ui.layout.levelup_cards[0]), 1)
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
    check(view.voices.any(func(v): return v.stream is AudioStreamMP3 if view.sfx.source("hit") == "clip" else v.stream is AudioStreamWAV),
        "a voice got the hit stream (recorded clip when installed, else the tone)")
    # Pause, sound off: voices stop, nothing more is cued.
    if f.overlay == "levelup":
        view.press(center(f.ui.layout.levelup_cards[0]), 1)
    view.press(center(f.ui.layout.pause), 1)
    check(view.press(center(f.ui.layout.panel_buttons.sfx), 1) == "sfx" and not f.sfx_on, "view toggles sound off")
    check(view.voices.all(func(v): return not v.playing), "turning sound off stops playing voices")
    await process_frame
    view.press(center(f.ui.layout.panel_buttons.resume), 1)
    var n: int = view.sfx.played.size()
    for i in range(600):
        if f.overlay == "levelup":
            view.press(center(f.ui.layout.levelup_cards[0]), 1)
        view.tick(1.0 / 60.0)
    check(view.sfx.played.size() == n, "sound off: no cues during 10 s of battle")
    if f.overlay == "levelup":
        view.press(center(f.ui.layout.levelup_cards[0]), 1)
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
    check(f.overlay == "result" and cue_names(view).has("defeat"), "quit plays the defeat cue once sound is on")
    var d: int = cue_names(view).count("defeat")
    view.tick(1.0 / 60.0)
    view.press(Vector2(10, 10), 1)
    check(cue_names(view).count("defeat") == d, "result cue plays once")
    view.press(center(f.ui.layout.result_retry), 1)
    check(f.overlay == "" and cue_names(view).all(func(c): return c == "ui_click"), "retry clears the cue log")
    view.free()

# ---- KES-C-38 recorded clips ----

func test_clips():
    var s = Sfx.new(with_clips({"hit": {"file": TONE, "sha256": TONE_SHA}, "boss_windup": {"file": TONE, "sha256": TONE_SHA},
        "battle_bgm": {"file": TONE, "sha256": TONE_SHA, "loop": true}}))
    check(s.source("hit") == "clip" and s.stream("hit") is AudioStreamMP3, "listed clip plays the MP3")
    var sec: float = s.stream("hit").get_length()
    check(sec > 0.25 and sec < 0.5, "fixture clip decodes to about 0.3 s (%.3f)" % sec)
    check(s.source("hurt") == "synth" and s.stream("hurt") is AudioStreamWAV, "unlisted cue keeps its tone")
    check(s.source("boss_windup") == "clip", "clip-only cue plays its clip")
    check(s.source("boss_slam") == "" and s.stream("boss_slam") == null, "cue with neither clip nor tone is silent")
    check(s.cues([{"type": "boss_slam", "tick": 1}]).is_empty(), "silent cue is not cued")
    check(s.music("battle") is AudioStreamMP3 and s.music("battle").loop, "battle track loops")
    check(Sfx.new(tones_cfg()).music("battle") == null, "no recorded battle track: no music")
    check(s.problems.is_empty(), "no clip problems: " + str(s.problems))
    # Unusable clips fall back to the tone and say why.
    var bad = Sfx.new(with_clips({"hit": {"file": TONE, "sha256": "00"}, "hurt": {"file": "res://tests/fixtures/none.mp3"},
        "wave_start": {"file": "res://tests/fixtures/rec_reference.json"}}))
    for id in ["hit", "hurt", "wave_start"]:
        check(bad.source(id) == "synth" and bad.stream(id) is AudioStreamWAV, id + ": unusable clip falls back to the tone")
    check(bad.problems.size() == 3, "three clip problems reported: " + str(bad.problems))
    check(bad.cues([ev("damage", 1)]) == ["hit"], "fallback tone is cued")

func test_unit_events():
    var s = Sfx.new(with_clips({"boss_windup": {"file": TONE}, "boss_death": {"file": TONE}, "boss_phase": {"file": TONE}}))
    check(s.event_cue({"type": "warn", "unit": "ogre"}) == "boss_windup", "ogre warn -> boss wind-up")
    check(s.event_cue({"type": "warn", "unit": "archer"}) == "", "archer warn has no cue")
    check(s.event_cue({"type": "kill", "unit": "ogre"}) == "boss_death", "ogre kill -> boss death")
    check(s.event_cue({"type": "kill", "unit": "goblin"}) == "", "goblin kill has no cue")
    check(s.event_cue({"type": "trial_start", "unit": "ogre"}) == "boss_phase", "rivet trial -> boss phase")
    check(s.event_cue({"type": "damage", "unit": "ogre"}) == "hit", "other ogre events use the event map")
    check(s.cues([{"type": "warn", "unit": "ogre", "tick": 5}, {"type": "kill", "unit": "ogre", "tick": 5}]) == ["boss_windup", "boss_death"],
        "boss cues in one batch")
    check(s.ui_cue("click", 6) == "" and s.ui_cue("gold", 6) == "", "UI cues silent without a clip or tone")
    var u = Sfx.new(with_clips({"ui_click": {"file": TONE}, "coin": {"file": TONE}}))
    check(u.ui_cue("click", 7) == "ui_click" and u.ui_cue("gold", 7) == "coin", "UI cues with clips")
    u.enabled = false
    check(u.ui_cue("click", 8) == "", "UI cue silent while sound is off")
    var BV = load("res://src/ui/battle_view.gd")
    check(BV.ui_action("pause") == "click" and BV.ui_action("next") == "click" and BV.ui_action("stage:1-2") == "click", "buttons click")
    check(BV.ui_action("choice:rush") == "choice" and BV.ui_action("tavern:single") == "draw" and BV.ui_action("tavern:multi") == "draw",
        "choice and draw presses")
    check(BV.ui_action("rally") == "" and BV.ui_action("none") == "" and BV.ui_action("blocked") == "", "field presses are silent")

func test_rare_draw():
    var view = make_view()
    check(not view.draw_is_rare(null), "no tavern: not rare")
    check(not view.draw_is_rare({"order": {"items": [{"tier": "SR"}, {"tier": "SR"}]}}), "SR pull is not rare")
    check(view.draw_is_rare({"order": {"items": [{"tier": "SR"}, {"tier": "SSR"}]}}), "SSR in a pull is rare")
    check(view.draw_is_rare({"order": {"items": [{"tier": "UR"}]}}), "UR pull is rare")
    view.free()

# Whatever tools/elevenlabs.py install put in data/audio_clips.json must load as clips.
func test_installed_clips():
    var s = Sfx.new()
    check(FileAccess.file_exists(str(s.cfg.clips_path)), "clips file present")
    var n := 0
    for id in s.clips.keys():
        check(s.source(id) == "clip", "installed clip %s loads" % id)
        n += 1
    check(s.problems.is_empty(), "installed clips have no problems: " + str(s.problems))
    var silent: Array = []
    var named: Array = s.cfg.events.values() + s.cfg.results.values() + s.cfg.ui.values() + s.cfg.music.values()
    for per in s.cfg.unit_events.values():
        named += per.values()
    for id in named:
        if not s.has_sound(id) and not silent.has(id):
            silent.append(id)
    print("K03D_AV clips=", n, " silent=", ",".join(silent))

func test_view_ui_and_music():
    DirAccess.remove_absolute(SETTINGS)
    var view = make_view()
    var f = view.flow
    view.sfx = Sfx.new(with_clips({"ui_click": {"file": TONE}, "coin": {"file": TONE}, "levelup_pick": {"file": TONE},
        "battle_bgm": {"file": TONE, "loop": true}}), f.sim.hz)
    view.music_player.stream = view.sfx.music("battle")
    check(view.music_player.stream is AudioStreamMP3, "view has the battle track")
    view.tick(1.0 / 60.0)
    check(view.music_wanted, "battle track wanted while the battle runs")
    view.press(center(f.ui.layout.pause), 1)
    check(cue_names(view).has("ui_click"), "pause button clicks")
    var clip_voice = view.voices.filter(func(v): return v.stream is AudioStreamMP3)
    check(clip_voice.size() > 0 and is_equal_approx(clip_voice[0].volume_db, float(view.sfx.cfg.volume_db) + float(view.sfx.cfg.clip_volume_db)),
        "recorded clips play at volume_db + clip_volume_db")
    check(view.music_wanted, "battle track keeps going on the pause panel")
    view.press(center(f.ui.layout.panel_buttons.sfx), 1)
    check(not f.sfx_on and not view.music_wanted, "sound off stops the battle track")
    var n: int = view.sfx.played.size()
    view.press(center(f.ui.layout.panel_buttons.resume), 1)
    check(view.sfx.played.size() == n, "sound off: buttons are silent")
    await process_frame
    view.press(center(f.ui.layout.pause), 1)
    view.press(center(f.ui.layout.panel_buttons.sfx), 1)
    check(f.sfx_on and view.music_wanted, "sound back on: track wanted again")
    view.press(center(f.ui.layout.panel_buttons.resume), 1)
    check(tick_until(view, func(): return f.overlay == "levelup", 6000, false), "battle reaches a level-up (KES-C-32)")
    view.press(center(f.ui.layout.levelup_cards[0]), 1)
    check(cue_names(view).has("levelup_pick"), "upgrade card raises the pick cue")
    check(tick_until(view, func(): return f.overlay == "result"), "battle reaches the result")
    check(f.result_model().gold > 0 and cue_names(view).has("coin"), "result with gold raises the coin cue")
    check(not view.music_wanted, "result panel: no battle track")
    view.free()
    await test_view_home_music()

# KES-C-48: home and the menus play the home track (sfx.json music.home; none recorded yet, so
# here a fixture), the battle its own; each screen's track starts over when it comes back.
func test_view_home_music():
    check(Sfx.new().music("home") == null and BattleView.music_for("home") == "home" and BattleView.music_for("map") == "home"
        and BattleView.music_for("pause") == "battle" and BattleView.music_for("result") == "", "music per screen; no home track shipped yet")
    var view = make_view(true)
    var f = view.flow
    view.tick(1.0 / 60.0)
    check(f.overlay == "home" and view.music_scene == "home" and view.music_player.stream == null and not view.music_wanted,
        "home without a home track: silent")
    var c := with_clips({"battle_bgm": {"file": TONE, "loop": true}, "home_bgm": {"file": TONE, "loop": true}})
    c.music = {"battle": "battle_bgm", "home": "home_bgm"}
    view.sfx = Sfx.new(c, f.sim.hz)
    view.music_scene = ""
    view.tick(1.0 / 60.0)
    var home_track = view.music_player.stream
    check(view.music_scene == "home" and home_track is AudioStreamMP3 and view.music_wanted, "home track wanted on home")
    view.press(center(f.ui.layout.home_map), 1)
    check(f.overlay == "map" and view.music_player.stream == home_track and view.music_wanted, "home track goes on over the map")
    view.press(center(f.ui.layout.map_back), 1)
    view.press(center(f.ui.layout.home_settings), 1)
    view.press(center(f.ui.layout.settings_buttons.sfx), 1)
    check(not f.sfx_on and not view.music_wanted, "设置 sound off stops the home track")
    view.press(center(f.ui.layout.settings_buttons.sfx), 1)
    view.press(center(f.ui.layout.settings_buttons.back), 1)
    check(f.sfx_on and view.music_wanted, "sound back on")
    view.press(center(f.ui.layout.home_go), 1)
    view.tick(1.0 / 60.0)
    check(view.music_scene == "battle" and view.music_player.stream != home_track and view.music_player.stream is AudioStreamMP3
        and view.music_wanted, "出战 switches to the battle track")
    f.pause()
    f.quit()
    view.tick(1.0 / 60.0)
    check(not view.music_wanted, "result: no music")
    view.press(center(f.ui.layout.result_home), 1)
    check(view.music_scene == "home" and view.music_player.stream is AudioStreamMP3 and view.music_wanted, "回主页 brings the home track back")
    view.free()

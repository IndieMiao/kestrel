extends SceneTree
# KES-C-135 (redone on main from the KES-C-120 experiment, owner Q-181): music per scene and the
# 设置 volumes. The game view (scenes/battle.tscn) on the chapter's dungeon stages: a jungle run
# plays the jungle track (fifth-version candidate 1) and no ambience, a dungeon run the dungeon
# track and its ambient loop (on the Sfx bus), the boss track once the boss wakes, the home theme
# on the menus; 设置 has a music and a sound volume (-, + and a tap on the bar), saved in
# settings.cfg and put on the Music / Sfx buses. An install over 0.6.0 (its real profile.sav
# fixture and a settings.cfg as 0.6.0 writes it, without volume keys) keeps the save and every
# old switch and starts on the default volumes. Headless.
#   godot --headless --path game --script res://tests/c135_audio.gd
const BattleFlow = preload("res://src/ui/battle_flow.gd")
const Sfx = preload("res://src/ui/sfx.gd")
const Unlocks = preload("res://src/meta/unlocks.gd")
const Profile = preload("res://src/meta/profile.gd")
const CFG := "user://c135_audio.cfg"
const DIR := "user://c135_audio_060"
var failures := 0

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    Unlocks.all_open = true
    run.call_deferred()

func run():
    DirAccess.remove_absolute(CFG)
    await stage_music()
    await volumes()
    await over_060()
    layout()
    DirAccess.remove_absolute(CFG)
    await create_timer(0.1).timeout     # the audio thread drops the last playbacks before the quit
    print("C135_AUDIO failures=", failures)
    quit(1 if failures > 0 else 0)

func make_view():
    var v = load("res://scenes/battle.tscn").instantiate()
    v.save_dir = ""
    v.settings_path = CFG
    v.manual = true
    v.home_at_start = true
    root.add_child(v)
    return v

func ticks(v, n := 3):
    for k in n:
        v.tick(1.0 / 60.0)
        await process_frame

func center(r: Array) -> Vector2:
    return BattleFlow.rect(r).get_center()

func stage_music():
    var v = make_view()
    var f = v.flow
    var s = v.sfx
    await ticks(v)
    check(v.music_scene == "home" and v.music_player.stream == s.music("home"), "home: the home theme (%s)" % v.music_scene)
    var themes := {}
    for id in ["pine_01", "pine_02", "pine_03", "pine_04", "pine_05"]:
        themes[f.theme_for(id)] = true
    check(themes.has("jungle") and themes.has("dungeon"), "the chapter has jungle and dungeon stages %s" % [themes.keys()])
    var ids := {}
    for scene in ["home", "stage_jungle", "stage_dungeon", "boss"]:
        var m = s.music(scene)
        check(m is AudioStreamWAV and m.loop_mode == AudioStreamWAV.LOOP_FORWARD and m.get_length() >= 40.0,
            "%s: an installed loop of at least 40 s" % scene)
        ids[str(s.cfg.music[scene])] = true
    check(ids.size() == 4, "home, jungle, dungeon and boss are four different tracks %s" % [ids.keys()])
    check(str(s.cfg.music.stage_jungle) == "jungle_dark_bgm" and str(s.cfg.music.stage_dungeon) == "dungeon_bgm"
        and str(s.cfg.music.boss) == "dungeon_boss_bgm" and str(s.cfg.music.home) == "home_bgm",
        "the tracks of the fifth experiment version, the jungle on candidate 1 %s" % [s.cfg.music])
    for gone in ["stage_jungle_2", "boss_jungle", "boss_dungeon"]:
        check(not s.cfg.music.has(gone), "no music scene %s" % gone)
    for id in ["jungle_bgm", "jungle_dark2_bgm", "boss_bgm"]:
        check(not s.clips.has(id) and not ResourceLoader.exists("res://assets/audio/music/%s.res" % id), "%s is not shipped" % id)
    # A jungle run, then a dungeon run with a boss: each its own track, the boss track once it wakes.
    f.new_run("pine_01")
    await ticks(v, 70)
    check(f.dungeon_sim() and f.theme == "jungle", "1-1 is a jungle dungeon run")
    check(v.music_scene == "stage_jungle" and v.music_player.stream == s.music("stage_jungle") and v.music_wanted,
        "1-1 plays the jungle track (%s)" % v.music_scene)
    check(f.amb_on("sound") and f.sfx_on and not v.amb_playing, "jungle: no ambient loop with the sound on")
    for it in f.data.dungeon.ambience.items:
        check(not (str(it.id) in ["jungle_music", "jungle_amb"]), "no experiment pick %s in the 氛围 panel" % it.id)
    f.new_run("pine_03")
    await ticks(v, 3)
    check(f.dungeon_sim() and f.theme == "dungeon" and f.sim.boss_id >= 0 and not f.sim.boss_fight(), "1-3: a dungeon run, the boss asleep")
    check(v.music_scene == "stage_dungeon" and v.music_player.stream == s.music("stage_dungeon") and v.music_out.stream == s.music("stage_jungle"),
        "1-3 crossfades from the jungle track to the dungeon track (%s)" % v.music_scene)
    check(v.amb_playing and v._amb_player.bus == "Sfx" and str(v._amb_stream_theme) == "dungeon",
        "dungeon: its ambient loop on the Sfx bus (%s)" % (v._amb_player.bus if v._amb_player != null else "none"))
    f.toggle_theme()
    await ticks(v, 3)
    check(f.theme == "jungle" and v.music_scene == "stage_jungle", "the theme button swaps the track with the ground (%s)" % v.music_scene)
    check(not v.amb_playing, "the jungle ground: the ambient loop stops")
    f.toggle_theme()
    f.sim.boss_woke = f.sim.tick_count        # as when a hero walks into its arena
    await ticks(v, 3)
    check(f.sim.boss_fight() and v.music_scene == "boss" and v.music_player.stream == s.music("boss"), "the boss wakes: the boss track (%s)" % v.music_scene)
    f.pause()
    await ticks(v, 2)
    check(v.music_scene == "boss", "the boss track keeps going on the pause panel")
    f.quit()
    await ticks(v, 2)
    check(f.overlay == "result" and v.music_scene == "", "result: the track fades out under the jingle")
    check(f.open_home(), "back home")
    await ticks(v, 2)
    check(v.music_scene == "home", "home theme again")
    v.queue_free()
    await ticks_free()

func ticks_free():
    for k in 3:
        await process_frame

func bus_db(name: String) -> float:
    return AudioServer.get_bus_volume_db(AudioServer.get_bus_index(name))

func bus_mute(name: String) -> bool:
    return AudioServer.is_bus_mute(AudioServer.get_bus_index(name))

func volumes():
    DirAccess.remove_absolute(CFG)
    var v = make_view()
    var f = v.flow
    var c: Dictionary = v.sfx.cfg
    var top := int(f.ui.volume_max)
    check(c.volume_levels_db.size() == top + 1 and float(c.volume_levels_db[top]) == 0.0, "a dB step for every level, the top one 0 dB")
    check(f.music_level == int(f.ui.music_level_default) and f.sfx_level == int(f.ui.sfx_level_default), "no settings file: the default levels %d / %d" % [f.music_level, f.sfx_level])
    await ticks(v, 2)
    check(is_equal_approx(bus_db("Music"), Sfx.level_db(c, f.music_level)) and is_equal_approx(bus_db("Sfx"), 0.0) and not bus_mute("Music"),
        "the default levels on the buses (Music %.1f dB, Sfx %.1f dB)" % [bus_db("Music"), bus_db("Sfx")])
    var b: Dictionary = f.ui.layout.settings_buttons
    var bars: Dictionary = f.ui.layout.settings_volume
    check(v.press(center(f.ui.layout.home_settings), 1) == "settings" and f.overlay == "settings", "设置 opens")
    var start: int = f.music_level
    check(v.press(center(b.music_down), 1) == "music_volume" and f.music_level == start - 1, "- turns the music down a step")
    check(v.press(center(b.music_up), 1) == "music_volume" and v.press(center(b.music_up), 1) == "music_volume" and f.music_level == start + 1, "+ turns it up")
    await ticks(v, 1)
    check(is_equal_approx(bus_db("Music"), Sfx.level_db(c, start + 1)), "the Music bus follows (%.1f dB)" % bus_db("Music"))
    var r := BattleFlow.rect(bars.music)
    check(v.press(Vector2(r.position.x + 2, r.get_center().y), 1) == "music_volume" and f.music_level == 0, "a tap at the left end of the bar: music off")
    await ticks(v, 1)
    check(bus_mute("Music") and not bus_mute("Sfx"), "music level 0 mutes the Music bus only")
    check(v.music_wanted, "the track still runs (muted), so turning it up again needs no restart")
    check(v.press(Vector2(r.end.x - 2, r.get_center().y), 1) == "music_volume" and f.music_level == top, "the right end: full")
    for k in 3:
        v.press(center(b.sfx_up), 1)
    check(f.sfx_level == top, "sound + stops at the top")
    for k in 4:
        v.press(center(b.sfx_down), 1)
    check(f.sfx_level == top - 4 and f.music_level == top, "sound - changes only the sound")
    await ticks(v, 1)
    check(is_equal_approx(bus_db("Sfx"), Sfx.level_db(c, top - 4)) and is_equal_approx(bus_db("Music"), 0.0), "the Sfx bus follows the sound level")
    var played: int = v.sfx.played.size()
    v.press(center(b.sfx_down), 1)
    check(v.sfx.played.size() > played, "a volume press clicks, at the new level")
    var cfg := ConfigFile.new()
    check(cfg.load(CFG) == OK and int(cfg.get_value("audio", "music_level", -1)) == top and int(cfg.get_value("audio", "sfx_level", -1)) == top - 5,
        "both levels in settings.cfg [audio]")
    check(v.press(center(b.sfx), 1) == "sfx" and not f.sfx_on, "the sound switch still silences everything")
    check(f.music_level == top and f.sfx_level == top - 5, "the switch leaves the levels alone")
    v.press(center(b.sfx), 1)
    v.queue_free()
    await ticks_free()
    # Restart: the levels come back from settings.cfg.
    var g := BattleFlow.new({}, {}, CFG)
    check(g.music_level == top and g.sfx_level == top - 5 and g.sfx_on, "restart: music %d, sound %d kept" % [g.music_level, g.sfx_level])
    cfg.set_value("audio", "music_level", 99)
    cfg.set_value("audio", "sfx_level", "x")
    cfg.save(CFG)
    g = BattleFlow.new({}, {}, CFG)
    check(g.music_level == top and g.sfx_level == top, "a bad level in the file is clamped or falls back to the top")
    var v2 = make_view()
    await ticks(v2, 2)
    check(is_equal_approx(bus_db("Music"), 0.0) and is_equal_approx(bus_db("Sfx"), 0.0), "a new view puts the saved levels on the buses")
    v2.queue_free()
    await ticks_free()

# ---- an install over 0.6.0: the save as it was, the old settings kept, the volumes at their defaults ----

func wipe(d: String):
    if not DirAccess.dir_exists_absolute(d):
        return
    for n in DirAccess.get_files_at(d):
        DirAccess.remove_absolute(d.path_join(n))
    DirAccess.remove_absolute(d)

func over_060():
    wipe(DIR)
    DirAccess.make_dir_recursive_absolute(DIR)
    var raw := FileAccess.get_file_as_bytes("res://tests/fixtures/c122_profile_060.sav")
    check(raw.size() > 1000, "the 0.6.0 profile fixture is there")
    var w := FileAccess.open(DIR.path_join("profile.sav"), FileAccess.WRITE)
    w.store_buffer(raw)
    w.close()
    var txt := raw.get_string_from_utf8()
    var want: Dictionary = Profile.normalize(JSON.parse_string(txt.substr(txt.find("\n") + 1)))
    # settings.cfg as 0.6.0 leaves it: the switches it had, no [audio] music_level / sfx_level.
    DirAccess.remove_absolute(CFG)
    var old := ConfigFile.new()
    old.set_value("audio", "sfx_on", true)
    old.set_value("video", "low_fx", true)
    old.set_value("input", "control", "finger")
    old.set_value("input", "huddle_side", "left")
    old.set_value("guide", "huddle", true)
    old.set_value("ambience", "sound", true)
    old.save(CFG)
    var v = load("res://scenes/battle.tscn").instantiate()
    v.save_dir = DIR
    v.settings_path = CFG
    v.manual = true
    v.home_at_start = true
    root.add_child(v)
    var f = v.flow
    await ticks(v, 2)
    check(f.save_notice == "", "0.6.0 save: opens without a notice (%s)" % f.save_notice)
    for k in ["profile_id", "heroes", "wallet", "stages", "tavern", "team", "team_slots", "gear", "kit", "ledger"]:
        check(f.profile.get(k) == want.get(k), "0.6.0 save: %s as 0.6.0 left it" % k)
    check(int(f.profile.schema) == int(want.schema) and Profile.check(f.profile) == "", "0.6.0 save: same schema, the check passes")
    check(f.music_level == int(f.ui.music_level_default) and f.sfx_level == int(f.ui.sfx_level_default),
        "0.6.0 settings: the default volumes %d / %d" % [f.music_level, f.sfx_level])
    check(f.sfx_on and f.low_fx and f.control == "finger" and f.huddle_side == "left" and f.huddle_seen,
        "0.6.0 settings: the old switches kept")
    check(is_equal_approx(bus_db("Music"), Sfx.level_db(v.sfx.cfg, f.music_level)) and is_equal_approx(bus_db("Sfx"), Sfx.level_db(v.sfx.cfg, f.sfx_level)),
        "0.6.0 settings: the default volumes on the buses")
    v.queue_free()
    await ticks_free()
    var cfg := ConfigFile.new()
    check(cfg.load(CFG) == OK and not cfg.has_section_key("audio", "music_level") and bool(cfg.get_value("video", "low_fx", false)),
        "0.6.0 settings: opening rewrites nothing until a volume is changed")
    wipe(DIR)
    DirAccess.remove_absolute(CFG)

func layout():
    var ui: Dictionary = BattleFlow.load_ui()
    var pn := BattleFlow.rect(ui.layout.settings_panel)
    var rs: Array = []
    for k in ui.layout.settings_buttons:
        rs.append(BattleFlow.rect(ui.layout.settings_buttons[k]))
    for k in ui.layout.settings_volume:
        rs.append(BattleFlow.rect(ui.layout.settings_volume[k]))
    for i in rs.size():
        check(pn.encloses(rs[i]), "设置 target %s inside the panel" % rs[i])
        for j in range(i + 1, rs.size()):
            check(not rs[i].intersects(rs[j]), "设置 targets %s and %s apart" % [rs[i], rs[j]])
    check(ui.text.volume_music != "" and ui.text.volume_sfx != "", "volume row names")

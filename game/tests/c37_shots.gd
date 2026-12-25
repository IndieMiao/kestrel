extends SceneTree
# KES-C-37 evidence tool (not in check.py): screenshots of every screen with the pixel art, on
# a (virtual) display. Not a physical screen: Xvfb + Mesa llvmpipe software GL.
#   xvfb-run -a -s "-screen 0 720x1280x24" godot --path game --resolution 720x1280 \
#     --script res://tests/c37_shots.gd -- <out dir> [--missing]
# Writes battle_1-1, battle_1-3_boss, late_full / late_low (the same late-game frame with every
# upgrade evolved, full and low effects, an enemy warning on screen), pause, levelup, result,
# map, prepare, grow, workshop, tree, tavern (PNG, 720x1280). --missing loads
# tests/fixtures/pixel_art_missing.json (the background pack, one icon and the goblin set
# point nowhere) and writes missing_battle / missing_map: the game runs and prints the warnings.
const Unlocks = preload("res://src/meta/unlocks.gd")
const Finger = preload("res://tests/lib/scripted_finger.gd")
const LevelUp = preload("res://tests/lib/levelup.gd")
const Upgrades = preload("res://src/battle/upgrades.gd")
const HZ := 60.0
var out := ""
var view
var f
var failures := 0

func _initialize():
    Unlocks.all_open = true      # KES-C-80: every feature open, no intros (c80_shots.gd shows the opening)
    run.call_deferred()

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func shot(name: String):
    await process_frame
    await process_frame
    var img: Image = root.get_texture().get_image()
    check(img.get_size() == Vector2i(720, 1280), "%s is 720x1280 (got %s; pass --resolution 720x1280)" % [name, img.get_size()])
    img.save_png(out.path_join(name + ".png"))
    print("C37_SHOTS ", name, " overlay=", f.overlay, " fx_drawn=", view.fx_drawn, " fx_dimmed=", view.fx_dimmed)

func play(ticks: int, pick := true):
    for i in range(ticks):
        if pick:
            LevelUp.flow(f)
        Finger.active(f.sim)
        view.tick(1.0 / HZ)

# Run until an enemy warning (not a spawn marker) is on screen, at most `limit` ticks.
func until_warning(limit: int):
    for i in range(limit):
        if f.sim.warnings().any(func(w): return w.shape != "spawn"):
            return
        play(1)

func run():
    var args := OS.get_cmdline_user_args()
    if args.is_empty() or DisplayServer.get_name() == "headless":
        printerr("usage (needs a display): -- <out dir> [--missing]")
        quit(2)
        return
    out = args[0]
    var missing := args.has("--missing")
    DirAccess.make_dir_recursive_absolute(out)
    view = load("res://scenes/battle.tscn").instantiate()
    view.manual = true
    view.home_at_start = false   # KES-C-48: straight into 1-1
    view.save_dir = ""
    view.settings_path = "user://c37_shots_settings.cfg"
    if missing:
        view.pixel_art_path = "res://tests/fixtures/pixel_art_missing.json"
    root.add_child(view)
    f = view.flow
    f.set_low_fx(false)
    if missing:
        play(360)
        await shot("missing_battle")
        for w in view.art.warnings:
            print("C37_SHOTS warning ", w.id, ": ", w.reason)
        check(view.art.warnings.size() >= 4, "missing pieces are reported")
        f.quit()
        f.open_map()
        await shot("missing_map")
        print("C37_SHOTS failures=", failures)
        quit(1 if failures else 0)
        return
    play(420)
    until_warning(240)
    await shot("battle_1-1")
    f.pause()
    await shot("pause")
    f.resume()
    # Level-up panel: leave the next offer open.
    for i in range(3600):
        if f.overlay == "levelup":
            break
        play(1, false)
    await shot("levelup")
    LevelUp.flow(f)
    # 1-3 with the boss.
    f.new_run("pine_03")
    play(600)
    until_warning(300)
    await shot("battle_1-3_boss")
    # Late game: 1-2 with every upgrade evolved and a full field (as c32_perf).
    f.new_run("pine_02")
    var s = f.sim
    s.field.cap = 26
    s.field.initial = 26
    s.field.respawn_sec = 0.2
    for uid in s.bcfg.units:
        s.bcfg.units[uid].hp = float(s.bcfg.units[uid].hp) * 12.0
    s.goal_cfg.kills = 1000000
    s.up.xp = -1000000000
    for id in Upgrades.defs(s):
        Upgrades.grant(s, id, Upgrades.max_level(s))
    s.max_hp = 1000000
    s.team_hp = s.max_hp
    play(600)
    until_warning(600)
    await shot("late_full")
    f.set_low_fx(true)
    await shot("late_low")
    f.set_low_fx(false)
    # Result, map, prepare, growth, workshop, talents, tavern.
    f.new_run("pine_01")
    f.sim.goal_cfg.kills = 3
    for i in range(7200):
        if f.overlay == "result":
            break
        play(1)
    await shot("result")
    # KES-C-79: every page opens from 据点; the growth screen became the hero page.
    f.open_home()
    f.open_map()
    await shot("map")
    f.overlay = "home"
    f.open_prepare()
    await shot("prepare")
    f.overlay = "home"
    f.open_hero("bruno")
    await shot("grow")
    f.open_workshop()
    await shot("workshop")
    f.overlay = "home"
    f.open_tree()
    await shot("tree")
    f.overlay = "home"
    f.open_tavern()
    await shot("tavern")
    check(view.art.warnings.is_empty() and view.sprites.warnings.is_empty(), "every piece of art loaded")
    print("C37_SHOTS failures=", failures)
    quit(1 if failures else 0)

extends SceneTree
# KES-C-89 evidence tool (not in check.py): battle screenshots of the layout change on a
# (virtual) display. Not a physical screen: Xvfb + Mesa llvmpipe software GL.
#   xvfb-run -a -s "-screen 0 720x1280x24" godot --path game --resolution 720x1280 \
#     --script res://tests/c89_shots.gd -- <out dir> [--dry]
# --dry plays the same steps and prints the same lines without a display (no PNG). The script
# only uses what the game had before KES-C-89 too: copy it into an older checkout's game/tests
# for the "before" shots of the same scenes.
#   battle_1-1     a new profile in 1-1 (the lead alone, two locked slots) after 8 s
#   battle_1-3     the 1-3 boss stage after 10 s (Bruno + Penny, the team on first reaching it)
#   battle_1-5     the 1-5 boss stage after 10 s, three heroes (two borrowed: 试用)
#   edge_left, edge_right, edge_top, edge_bottom
#                  1-1, three heroes, no enemies: the rally point driven into each edge and held
#   stick_bottom   the stick pressed where the bottom bar was and pushed up (before KES-C-89 the
#                  press did nothing there)
#   chip_down      1-3 with Bruno down and still revivable (the chip says so)
# Each shot prints C89_SHOTS <name> centre=<rally point> feet=<hero feet on screen>.
const Unlocks = preload("res://src/meta/unlocks.gd")
const Finger = preload("res://tests/lib/scripted_finger.gd")
const Ground = preload("res://src/battle/ground.gd")
var out := ""
var dry := false
var view
var f
var failures := 0

func _initialize():
    Unlocks.all_open = true
    run.call_deferred()

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func shot(name: String):
    view.queue_redraw()
    await process_frame
    await process_frame
    var feet: Array = f.sim.heroes.map(func(h): return Ground.to_screen(f.sim.cfg, h.p).round())
    print("C89_SHOTS ", name, " centre=", f.sim.center.round(), " feet=", feet, " stick=", not f.input.stick_model().is_empty())
    if dry:
        return
    var img: Image = root.get_texture().get_image()
    check(img.get_size() == Vector2i(720, 1280), "%s is 720x1280 (got %s; pass --resolution 720x1280)" % [name, img.get_size()])
    img.save_png(out.path_join(name + ".png"))

func play(ticks: int, finger := true):
    for i in range(ticks):
        if f.overlay == "levelup":
            f.sim.up.on = false
            f.overlay = ""
        if finger:
            Finger.active(f.sim)
        view.tick(1.0 / 60)

# A new run with the loot / pick seed and the boss-stage rocks pinned (as tests/tour_record.gd
# pin_seed, KES-C-85): the same scene on either side of KES-C-89.
func start(stage: String):
    f.new_run(stage)
    f.sim.up.on = false
    f.sim.opts.seed = 3
    f.sim._cover_rng.seed = hash("%d/%s/cover" % [3, stage])

func team(lead: String, aids: Array):
    f.roster.open_slots = 3
    f.roster.set_team({"lead": lead, "aids": aids})

func run():
    var args := OS.get_cmdline_user_args()
    dry = "--dry" in args
    for a in args:
        if not a.begins_with("--"):
            out = a
    if out == "" and not dry:
        printerr("usage: -- <out dir> [--dry]")
        quit(2)
        return
    if not dry:
        DirAccess.make_dir_recursive_absolute(out)
    view = load("res://scenes/battle.tscn").instantiate()
    view.manual = true
    view.home_at_start = false
    view.save_dir = ""
    view.settings_path = "user://c89_shots_settings.cfg"
    root.add_child(view)
    f = view.flow
    f.set_control("stick")
    start("pine_01")
    play(480)
    await shot("battle_1-1")
    team("bruno", ["penny", null])
    start("pine_03")
    play(600)
    await shot("battle_1-3")
    team("bruno", ["penny", "astra"])
    start("pine_05")
    play(600)
    await shot("battle_1-5")
    var dirs := {"edge_left": Vector2(-2000, 0), "edge_right": Vector2(2000, 0), "edge_top": Vector2(0, -3000), "edge_bottom": Vector2(0, 3000)}
    for k in dirs:
        team("bruno", ["penny", "astra"])
        start("pine_01")
        var s = f.sim
        s.field.initial = 0
        s.field.cap = 0
        s.mobs.clear()
        s.barrels = []
        s.set_goal(Vector2(360, 900) + dirs[k])
        play(360, false)
        await shot(k)
    team("bruno", ["penny", "astra"])
    start("pine_01")
    play(120)
    var p := Vector2(360, 1200)
    f.press(p, 0)
    f.move(0, p + Vector2(0, -110))
    play(20, false)
    await shot("stick_bottom")
    f.release(0)
    team("bruno", ["penny", null])
    start("pine_03")
    play(300)
    var b = f.sim.heroes.filter(func(h): return h.stats.id == "bruno")[0]
    f.sim._strike(f.sim._make_enemy("goblin", Vector2(360, 260), -1), {"attack_id": "c89:down", "damage": 99999}, [b])
    play(2, false)
    await shot("chip_down")
    root.remove_child(view)
    view.free()
    print("C89_SHOTS failures=", failures)
    quit(1 if failures else 0)

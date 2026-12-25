extends SceneTree
# KES-C-52 evidence tool (not in check.py): screenshots of a team wipe and of the result,
# growth and workshop screens, on a (virtual) display. Not a physical screen: Xvfb + Mesa
# llvmpipe software GL.
#   xvfb-run -a -s "-screen 0 720x1280x24" godot --path game --resolution 720x1280 \
#     --script res://tests/c52_shots.gd -- <out dir>
# Writes wipe_0.00 / wipe_0.33 / wipe_0.67 / wipe_1.10 (real seconds after the team fell),
# wipe_result (the first frame with the result panel), result_defeat, result_victory (with
# long first clear, ticket and drop lines), grow, grow_focus (a three-line description),
# workshop (stock in every cell, one selected). Uses only the public flow, so it also runs on
# the build before KES-C-52 for the "before" shots.
const Unlocks = preload("res://src/meta/unlocks.gd")
const Finger = preload("res://tests/lib/scripted_finger.gd")
const LevelUp = preload("res://tests/lib/levelup.gd")
const Progression = preload("res://src/meta/progression.gd")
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
    view.queue_redraw()
    await process_frame
    await process_frame
    var img: Image = root.get_texture().get_image()
    check(img.get_size() == Vector2i(720, 1280), "%s is 720x1280 (got %s; pass --resolution 720x1280)" % [name, img.get_size()])
    img.save_png(out.path_join(name + ".png"))
    print("C52_SHOTS ", name, " overlay=", f.overlay)

func play(ticks: int):
    for i in range(ticks):
        LevelUp.flow(f)
        Finger.active(f.sim)
        view.tick(1.0 / HZ)

func run():
    var args := OS.get_cmdline_user_args()
    if args.is_empty() or DisplayServer.get_name() == "headless":
        printerr("usage (needs a display): -- <out dir>")
        quit(2)
        return
    out = args[0]
    DirAccess.make_dir_recursive_absolute(out)
    view = load("res://scenes/battle.tscn").instantiate()
    view.manual = true
    view.home_at_start = false   # KES-C-48: straight into 1-1
    view.save_dir = ""
    view.settings_path = "user://c52_shots_settings.cfg"
    root.add_child(view)
    f = view.flow
    # A wipe on 1-1: low HP, no early clear, the finger walks the team into the mobs.
    f.sim.team_hp = 1
    f.sim.up.xp = -1000000000          # no level-up shields: the first hit ends it
    f.sim.goal_cfg.kills = 1000000
    for i in range(12000):
        if f.sim.outcome != "":
            break
        play(1)
    check(f.sim.outcome == "defeat" and str(f.sim.end_reason) == "hp", "the team fell")
    var t := 0.0
    for at in [0.0, 0.33, 0.67, 1.10]:
        while t < at - 1e-6:
            view.tick(1.0 / HZ)
            t += 1.0 / HZ
        await shot("wipe_%.2f" % at)
    for i in range(600):
        if f.overlay == "result":
            break
        view.tick(1.0 / HZ)
    await shot("wipe_result")
    await shot("result_defeat")
    # Victory with long reward lines.
    f.new_run("pine_01")
    f.sim.goal_cfg.kills = 2
    for i in range(12000):
        if f.overlay == "result":
            break
        play(1)
    var m: Dictionary = f.result_model()
    m.coins_total = 123456
    m.first_clear_name = "双翼徽记"
    m.tickets = 17
    m.drops_line = f.text("drops") % "、".join([f.text("drop_new") % "疾行靴·紫", f.text("drop_scrap") % ["发条·白", 4]])
    await shot("result_victory")
    # Growth and workshop with a richer profile.
    f.profile.wallet.coins = 12345
    f.profile.xp = 4321
    f.profile.wallet.scrap = 480
    for c in f.ws_cells():
        Progression._add(f.profile, str(c.id), int(c.q), 3 if int(c.q) < 2 else 1, f.data)
    f.open_home()                       # KES-C-79: the hero page has the growth screen's spends
    f.open_hero("bruno")
    await shot("grow")
    f.hero_pick("twin")
    await shot("grow_focus")
    f.open_workshop()
    var cells: Array = f.ws_cells()
    f.ws_select(str(cells[15].id), int(cells[15].q))
    await shot("workshop")
    print("C52_SHOTS failures=", failures)
    quit(1 if failures else 0)

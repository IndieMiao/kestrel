extends SceneTree
# KES-C-129 evidence tool (not in check.py; needs a display): 1-1 through scenes/battle.tscn with a new
# profile (布鲁诺 alone, level 1), dungeon seed 1, the autopilot; one screenshot a moment after the
# kills take 布鲁诺 to level 2 (the line under the top band, no panel, no run XP bar) and one of the
# result. The C-116 tools' set-up (tests/c116_shots.gd battle). KES-C-133: three more of the line, 4, 75 and
# 140 ticks after it shows (fading in, held, fading out).
#   godot --path game --resolution 720x1280 --script res://tests/c129_shots.gd -- <out dir>
const Unlocks = preload("res://src/meta/unlocks.gd")
const Pilot = preload("res://tests/lib/dungeon_pilot.gd")
var out := ""
var view
var f
var failures := 0

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    Unlocks.all_open = true
    run.call_deferred()

func run():
    var args := OS.get_cmdline_user_args()
    out = args[0] if args.size() > 0 else OS.get_user_data_dir()
    DirAccess.make_dir_recursive_absolute(out)
    view = load("res://scenes/battle.tscn").instantiate()
    view.manual = true
    view.save_dir = ""
    view.settings_path = "user://c129_shots.cfg"
    view.home_at_start = false
    root.add_child(view)
    await process_frame
    f = view.flow
    f.next_seed = 1
    f.new_run("pine_01")
    f.sim.opts["seed"] = 1
    f.sim.reset()
    var seen := -1
    var n := 0
    while f.sim.outcome == "" and n < 60 * 240:
        Pilot.steer(f.sim, Pilot.goal_boss(f))
        view.tick(1.0 / 60.0)
        n += 1
        if seen < 0 and not f.hud().hero_toasts.is_empty():
            seen = n
        if seen >= 0 and n == seen + 20:
            await shot("c129-hero-level-pine_01")
        # KES-C-133 (PM, C-133#3): the same line fading in, held and fading out (2.5 s = 150 ticks).
        for k in [4, 75, 140]:
            if seen >= 0 and n == seen + k:
                await shot("c129-hero-level-pine_01-t%03d" % k)
        if n % 120 == 0:
            view.queue_redraw()
            await process_frame
    for i in range(10):
        view.tick(1.0 / 60.0)
    check(seen >= 0 and f.overlay == "result", "a level line, then the result (%d, %s)" % [seen, f.overlay])
    await shot("c129-result-pine_01")
    print("C129_SHOTS failures=", failures)
    quit(1 if failures else 0)

func shot(name: String):
    view.queue_redraw()
    await process_frame
    await process_frame
    var img: Image = root.get_texture().get_image()
    img.save_png(out.path_join(name + ".png"))
    print("C129_SHOTS ", name, " overlay=", f.overlay, " toasts=", f.hud().hero_toasts.map(func(t): return t.text), " level_on=", f.hud().level_on)

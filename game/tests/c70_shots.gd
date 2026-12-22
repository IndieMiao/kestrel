extends SceneTree
# KES-C-70 evidence tool (not in check.py): the four pixel transitions part way through, on a
# (virtual) display. On Linux: Xvfb + Mesa llvmpipe software GL, not a physical screen.
#   xvfb-run -a -s "-screen 0 720x1280x24" godot --path game --resolution 720x1280 \
#     --script res://tests/c70_shots.gd -- <out dir>
# For each kind writes <kind>_cover.png (40% into the cover, over the old screen),
# <kind>_hold.png (fully covered) and <kind>_reveal.png (half way through the reveal, over the
# new screen), PNG 720x1280. The profile lives in memory only. With `-- --dry` (no display)
# it runs the same steps without saving.
const Unlocks = preload("res://src/meta/unlocks.gd")
const Finger = preload("res://tests/lib/scripted_finger.gd")
const LevelUp = preload("res://tests/lib/levelup.gd")
const HZ := 60.0
var out := ""
var dry := false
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
    print("C70_SHOTS ", name, " kind=", view.trans.kind, " phase=", view.trans.phase(), " coverage=%.2f" % view.trans.coverage(), " overlay=", f.overlay)
    if dry:
        return
    var img: Image = root.get_texture().get_image()
    check(img.get_size() == Vector2i(720, 1280), "%s is 720x1280 (got %s; pass --resolution 720x1280)" % [name, img.get_size()])
    img.save_png(out.path_join(name + ".png"))

func tap(key: String) -> String:
    return view.press(f.layout(key).get_center(), 1)

func play(limit: int):
    for i in range(limit):
        if f.overlay == "result":
            return
        LevelUp.flow(f)
        Finger.active(f.sim)
        view.tick(1.0 / HZ)

# The transition just started: cover, hold and reveal shots, then its end.
func shots(kind: String):
    check(view.trans.kind == kind, "%s started (got '%s')" % [kind, view.trans.kind])
    while view.trans.phase() == "cover" and view.trans.coverage() < 0.4:
        view.tick(1.0 / HZ)
    await shot(kind + "_cover")
    while view.trans.phase() == "cover":
        view.tick(1.0 / HZ)
    await shot(kind + "_hold")
    while view.trans.phase() != "reveal":
        view.tick(1.0 / HZ)
    while view.trans.active() and view.trans.coverage() > 0.5:
        view.tick(1.0 / HZ)
    await shot(kind + "_reveal")
    while view.trans.active():
        view.tick(1.0 / HZ)

func run():
    var args := OS.get_cmdline_user_args()
    dry = args.has("--dry")
    if not dry and (args.is_empty() or DisplayServer.get_name() == "headless"):
        printerr("usage (needs a display): -- <out dir>   or   -- --dry")
        quit(2)
        return
    if not dry:
        out = args[0]
        DirAccess.make_dir_recursive_absolute(out)
    view = load("res://scenes/battle.tscn").instantiate()
    view.manual = true
    view.save_dir = ""
    view.settings_path = "user://c70_shots_settings.cfg"
    root.add_child(view)
    f = view.flow
    f.set_low_fx(false)
    view.transitions_on = true
    await process_frame
    await process_frame
    tap("home_go")
    await shots("battle_in")
    f.sim.goal_cfg.kills = 3
    play(7200)
    await shots("result_in")
    view.press(f.result_buttons().retry.get_center(), 1)
    await shots("stage_start")
    f.sim.goal_cfg.kills = 3
    play(7200)
    while view.trans.active():
        view.tick(1.0 / HZ)
    await process_frame       # the game draws every frame: the result panel is the last frame
    await process_frame
    view.press(f.result_buttons().home.get_center(), 1)       # KES-C-79: 回据点
    await shots("home_in")
    print("C70_SHOTS failures=", failures)
    view.free()
    quit(1 if failures else 0)

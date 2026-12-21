extends SceneTree
# KES-C-45 evidence tool (not in check.py): screenshots of the drag guide, the last-seconds
# countdown, the time-out and team-down result headlines and the confirm note during the
# boss death show, on a (virtual) display. Not a physical screen: Xvfb + Mesa llvmpipe.
#   xvfb-run -a -s "-screen 0 720x1280x24" godot --path game --resolution 720x1280 \
#     --script res://tests/c45_shots.gd -- <out dir>
const HZ := 60.0
var out := ""
var view
var f
var failures := 0

func _initialize():
    run.call_deferred()

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func shot(name: String):
    await process_frame
    await process_frame
    var img: Image = root.get_texture().get_image()
    check(img.get_size() == Vector2i(720, 1280), "%s is 720x1280 (got %s)" % [name, img.get_size()])
    img.save_png(out.path_join(name + ".png"))
    print("C45_SHOTS ", name, " overlay=", f.overlay)

func ticks(n: int):
    for i in range(n):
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
    view.save_dir = ""
    view.settings_path = "user://c45_shots_settings.cfg"
    root.add_child(view)
    f = view.flow
    f.new_run("pine_01")
    f.sim.up.on = false
    ticks(40)
    check(not f.hud().guide.is_empty(), "guide on")
    await shot("guide_1-1")
    # Last seconds: the squad parked, 7 s left.
    f.sim.tick_count = f.sim.limit_ticks - 7 * 60 - 20
    ticks(10)
    check(f.hud().countdown > 0, "countdown on")
    await shot("countdown")
    ticks(7 * 60 + 20)
    check(f.overlay == "result" and f.result_model().reason == "time", "time out")
    await shot("result_time")
    f.new_run("pine_01")
    f.sim.up.on = false
    ticks(5)
    f.sim.team_hp = 0
    f.sim._finish("defeat", "hp")
    ticks(int(ceil(float(f.ui.get("wipe_result_delay_sec", 0.0)) * HZ)) + 2)   # KES-C-52: the down animation first
    await shot("result_hp")
    f.new_run("pine_03")
    f.sim.up.on = false
    ticks(5)
    var b = f.sim.find_mob(f.sim.boss_id)
    b.hp = 0
    ticks(2)
    f.pause()
    f.overlay = "confirm"
    f.confirm_action = "quit"
    await shot("confirm_boss_death")
    print("C45_SHOTS failures=", failures)
    quit(1 if failures else 0)

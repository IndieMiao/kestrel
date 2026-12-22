extends SceneTree
# KES-C-45 evidence tool (not in check.py): screenshots of the drag guide, the team-down
# result headline and the confirm note during the boss death show (KES-C-66: the
# last-seconds countdown and the time-out are gone; the timer counts up, shown at 1:05),
# on a (virtual) display. Not a physical screen: Xvfb + Mesa llvmpipe.
#   xvfb-run -a -s "-screen 0 720x1280x24" godot --path game --resolution 720x1280 \
#     --script res://tests/c45_shots.gd -- <out dir>
const Unlocks = preload("res://src/meta/unlocks.gd")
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
    # KES-C-66: the timer counted up past the time star (dimmed), the battle still running.
    f.sim.tick_count = 65 * 60 - 10
    ticks(10)
    check(f.hud().timer == "1:05" and not f.hud().star_ok and f.overlay == "", "timer 1:05, no time-out")
    await shot("timer_up")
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

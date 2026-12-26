extends SceneTree
# KES-C-107 evidence tool (not in check.py): screenshots of the dungeon experiment on a (virtual)
# display. Not a physical screen: Xvfb + Mesa llvmpipe. Each shot: a fresh run of the stage on the
# seed, played by the autopilot for the given seconds of battle time, then the frame is saved.
#   xvfb-run -a -s "-screen 0 720x1280x24" godot --path game --resolution 720x1280 \
#     --script res://tests/c107_shots.gd -- <out dir>
const Unlocks = preload("res://src/meta/unlocks.gd")
const Pilot = preload("res://tests/lib/dungeon_pilot.gd")
const HZ := 60
var out := ""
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
    await process_frame
    await process_frame
    var img: Image = root.get_texture().get_image()
    img.save_png(out.path_join(name + ".png"))
    print("C107_SHOTS ", name, " overlay=", f.overlay, " left=", f.sim.mobs_left() if f.dungeon_sim() else -1)

func play(sec: float):
    for k in range(roundi(sec * HZ)):
        Pilot.drive(f)
        view.tick(1.0 / HZ)
        Pilot.pick(f)
        if k % 2 == 0:
            await process_frame

func start(stage: String, seed: int):
    f.next_seed = seed
    f.new_run(stage)
    view.tick(1.0 / HZ)

func run():
    var args := OS.get_cmdline_user_args()
    out = args[0] if args.size() > 0 else OS.get_user_data_dir()
    DirAccess.make_dir_recursive_absolute(out)
    view = load("res://scenes/dungeon.tscn").instantiate()
    view.save_dir = ""
    view.settings_path = "user://c107_shots_settings.cfg"
    DirAccess.remove_absolute(view.settings_path)
    view.manual = true
    view.home_at_start = false
    root.add_child(view)
    f = view.flow
    start("dungeon_01", 1)
    await shot("c107_start_seed1")
    await play(6.0)
    await shot("c107_fight_seed1")
    await play(14.0)
    await shot("c107_explore_seed1")
    start("dungeon_02", 2)
    await play(1.0)
    await shot("c107_start_boss_seed2")
    # Quit from the pause panel, then home and the map with the 地下城 chapter.
    for r in [f.layout("pause"), R(f.ui.layout.panel_buttons.quit), R(f.ui.layout.confirm_buttons.yes)]:
        view.press(r.get_center(), -1)
        view.tick(1.0 / HZ)
    if f.overlay == "result":
        await shot("c107_result_trial")
        view.press(f.result_buttons().home.get_center(), -1)
    check(f.overlay == "home", "home (%s)" % f.overlay)
    await shot("c107_home")
    check(f.open_map(), "map")
    await shot("c107_map")
    DirAccess.remove_absolute(view.settings_path)
    print("C107_SHOTS failures=", failures)
    quit(1 if failures else 0)

func R(a: Array) -> Rect2:
    return Rect2(a[0], a[1], a[2], a[3])

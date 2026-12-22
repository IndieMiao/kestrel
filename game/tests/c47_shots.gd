extends SceneTree
# KES-C-47 evidence tool (not in check.py): screenshots of a new profile's 1-1 (Bruno alone,
# both aid slots locked in the bottom row), the prepare screen with the locked slots, the 1-2
# result that opens the second slot (Penny joins, 换队 lit) and the prepare screen it opens
# (new slot picked, right slot still locked), on a (virtual) display. Not a physical screen.
#   xvfb-run -a -s "-screen 0 720x1280x24" godot --path game --resolution 720x1280 \
#     --script res://tests/c47_shots.gd -- <out dir>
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
    print("C47_SHOTS ", name, " overlay=", f.overlay)

func ticks(n: int):
    for i in range(n):
        view.tick(1.0 / HZ)

func win():
    f.sim.team_hp = f.sim.max_hp
    f.sim._finish("victory", "clear")
    ticks(1)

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
    view.settings_path = "user://c47_shots_settings.cfg"
    root.add_child(view)
    f = view.flow
    f.sim.up.on = false
    ticks(90)
    check(f.sim.heroes.size() == 1, "Bruno alone")
    await shot("1-1_solo")
    win()
    f.open_prepare()
    await shot("prepare_locked")
    f.press(Vector2(135, 280), 1)        # the locked left slot: says how it opens
    await shot("prepare_locked_tap")
    f.overlay = "result"
    f.new_run("pine_02")
    f.sim.up.on = false
    win()
    check(f.result_model().slot_line != "", "1-2 opens a slot")
    await shot("result_slot_open")
    f.press(f.result_buttons().home.get_center(), 1)       # KES-C-79: 编队 is on 据点
    f.press(f.layout("home_team").get_center(), 1)
    await shot("prepare_new_slot")
    print("C47_SHOTS failures=", failures)
    quit(1 if failures else 0)

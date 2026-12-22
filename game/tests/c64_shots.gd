extends SceneTree
# KES-C-64 evidence tool (not in check.py): floating stick screenshots on a (virtual) display,
# not a physical screen. New in-memory profile, 1-1, scripted with the stick only:
#   stick_hold    1-1 after a few seconds: the thumb held at the lower left, far from the
#                 squad, knob pushed up-right; the circle walking up-right
#   stick_lifted  the same moment one second after lifting: no stick, the circle stands
#   pause_panel   the pause panel with 操控：轮盘 above the lift switch
#   settings      主页 设置 with 操控 switched to 手指跟随
#   xvfb-run -a -s "-screen 0 720x1280x24" godot --path game --resolution 720x1280 \
#     --script res://tests/c64_shots.gd -- <out dir>
# Without a display, "-- --dry" walks the same steps headless and saves nothing.
const Unlocks = preload("res://src/meta/unlocks.gd")
const BattleFlow = preload("res://src/ui/battle_flow.gd")
const SETTINGS := "user://c64_shots_settings.cfg"
const THUMB := Vector2(170, 980)
var out := ""
var view
var f
var failures := 0
var dry := false

func _initialize():
    Unlocks.all_open = true      # KES-C-80: every feature open, no intros (c80_shots.gd shows the opening)
    run.call_deferred()

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func touch(id: int, down: bool, p: Vector2):
    var e := InputEventScreenTouch.new()
    e.index = id
    e.pressed = down
    e.position = p
    view._input(e)

func drag(id: int, p: Vector2):
    var e := InputEventScreenDrag.new()
    e.index = id
    e.position = p
    view._input(e)

func tap(r: Array) -> String:
    var p: Vector2 = BattleFlow.rect(r).get_center()
    var what: String = view.press(p, 1)
    touch(1, false, p)
    return what

func ticks(n: int):
    for i in range(n):
        view.tick(1.0 / 60.0)

func shot(name: String):
    view.queue_redraw()
    await process_frame
    await process_frame
    var m: Dictionary = f.input.stick_model()
    print("C64_SHOTS %s%s overlay=%s control=%s stick=%s center=%s" % [name, " (dry)" if dry else "", f.overlay, f.control,
        "none" if m.is_empty() else "%s->%s" % [m.origin, m.knob], f.sim.center.round()])
    if not dry:
        var img: Image = root.get_texture().get_image()
        check(img.get_size() == Vector2i(720, 1280), "%s is 720x1280 (got %s)" % [name, img.get_size()])
        img.save_png(out.path_join(name + ".png"))

func run():
    var args := OS.get_cmdline_user_args()
    dry = args.has("--dry")
    if not dry and (args.is_empty() or DisplayServer.get_name() == "headless"):
        printerr("usage (needs a display): -- <out dir>")
        quit(2)
        return
    if not dry:
        out = args[0]
        DirAccess.make_dir_recursive_absolute(out)
    DirAccess.remove_absolute(SETTINGS)
    view = load("res://scenes/battle.tscn").instantiate()
    view.manual = true
    view.save_dir = ""
    view.settings_path = SETTINGS
    root.add_child(view)
    f = view.flow
    check(tap(f.ui.layout.home_go) == "go", "出战 starts 1-1")
    f.sim.up.on = false
    ticks(60)
    check(view.press(THUMB, 0) == "rally", "thumb down far from the squad")
    var start: Vector2 = f.sim.center
    drag(0, THUMB + Vector2(70, -70))
    ticks(50)
    check(f.sim.center.x > start.x and f.sim.center.y < start.y, "the circle walks up-right")
    await shot("stick_hold")
    touch(0, false, THUMB + Vector2(70, -70))
    var stop: Vector2 = f.sim.center
    ticks(60)
    check(f.sim.center == stop and f.input.stick_model().is_empty(), "lifted: no stick, the circle stands")
    await shot("stick_lifted")
    check(tap(f.ui.layout.pause) == "pause", "pause")
    await shot("pause_panel")
    tap(f.ui.layout.panel_buttons.quit)
    tap(f.ui.layout.confirm_buttons.yes)
    check(f.overlay == "result" and view.press(f.result_buttons().home.get_center(), 1) == "home", "quit, then 回主页")
    check(tap(f.ui.layout.home_settings) == "settings", "设置")
    check(tap(f.ui.layout.settings_buttons.control) == "control" and f.control == "finger", "操控 to 手指跟随")
    await shot("settings")
    view.free()
    DirAccess.remove_absolute(SETTINGS)
    print("C64_SHOTS failures=", failures)
    quit(1 if failures else 0)

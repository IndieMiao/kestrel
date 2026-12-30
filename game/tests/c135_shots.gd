extends SceneTree
# KES-C-120 evidence tool (not in check.py): 设置 with the music and sound volume rows, at the
# default levels and after turning the music down, and the pause panel's sound switch. Needs a
# display (on Linux Xvfb, on macOS a logged-in session), 720x1280:
#   godot --path game --resolution 720x1280 --script res://tests/c135_shots.gd -- <out dir>
# Writes c135_settings_default.png, c135_settings_changed.png, c135_pause.png. Settings and the
# profile stay in a throwaway file / memory.
const Unlocks = preload("res://src/meta/unlocks.gd")
const CFG := "user://c135_shots.cfg"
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
    view.tick(1.0 / 60.0)
    await process_frame
    await process_frame
    var img: Image = root.get_texture().get_image()
    check(img.get_size() == Vector2i(720, 1280), "%s is 720x1280 (got %s)" % [name, img.get_size()])
    img.save_png(out.path_join(name + ".png"))
    print("C135_SHOTS ", name, " overlay=", f.overlay, " music=", f.music_level, " sfx=", f.sfx_level)

func at(r: Array) -> Vector2:
    return f.rect(r).get_center()

func run():
    var args := OS.get_cmdline_user_args()
    if args.is_empty() or DisplayServer.get_name() == "headless":
        printerr("usage (needs a display): -- <out dir>")
        quit(2)
        return
    out = args[0]
    DirAccess.make_dir_recursive_absolute(out)
    DirAccess.remove_absolute(CFG)
    view = load("res://scenes/battle.tscn").instantiate()
    view.manual = true
    view.save_dir = ""
    view.settings_path = CFG
    view.home_at_start = true
    root.add_child(view)
    f = view.flow
    view.press(f.layout("home_settings").get_center(), 1)
    await shot("c135_settings_default")
    var b: Dictionary = f.ui.layout.settings_buttons
    for k in 3:
        view.press(at(b.music_down), 1)
    view.press(at(b.sfx_down), 1)
    await shot("c135_settings_changed")
    view.press(at(b.back), 1)
    f.new_run("pine_01")
    view.tick(1.0 / 60.0)
    f.pause()
    await shot("c135_pause")
    DirAccess.remove_absolute(CFG)
    print("C135_SHOTS failures=", failures)
    quit(1 if failures > 0 else 0)

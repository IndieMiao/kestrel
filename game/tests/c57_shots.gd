extends SceneTree
# KES-C-57 desktop evidence (not in check.py, needs a display): the same screens as the device
# harness tests/c57_device.gd, saved from the viewport. Not a physical screen when run on Xvfb.
#   xvfb-run -a -s "-screen 0 720x1280x24" godot --path game --resolution 720x1280 \
#     --script res://tests/c57_shots.gd -- <out dir>
const Device = preload("res://tests/c57_device.gd")
var failures := 0

func _initialize():
    run.call_deferred()

func run():
    var args := OS.get_cmdline_user_args()
    if args.is_empty() or DisplayServer.get_name() == "headless":
        printerr("usage (needs a display): -- <out dir>")
        quit(2)
        return
    var out: String = args[0]
    DirAccess.make_dir_recursive_absolute(out)
    var h = Device.new()
    h.manual_steps = true
    root.add_child(h)
    for name in h.names:
        await process_frame
        await process_frame
        var img: Image = root.get_texture().get_image()
        if img.get_size() != Vector2i(720, 1280):
            failures += 1
            printerr("FAIL %s is %s; pass --resolution 720x1280" % [name, img.get_size()])
        img.save_png(out.path_join(name + ".png"))
        print("C57_SHOTS ", name)
        h.step()
    print("C57_SHOTS failures=", failures)
    quit(1 if failures else 0)

extends SceneTree
# KES-C-71 evidence tool (not in check.py): screenshots of the bestiary on a (virtual) display.
# On Linux: Xvfb + Mesa llvmpipe software GL, not a physical screen.
#   xvfb-run -a -s "-screen 0 720x1280x24" godot --path game --resolution 720x1280 \
#     --script res://tests/c71_shots.gd -- <out dir>
# Writes home (据点, the 图鉴 tab), bestiary_new (a new profile: every tile a silhouette), bestiary_1-1
# (after a short 1-1 left from the pause panel: what it met), bestiary_all_goblin,
# bestiary_all_archer and bestiary_all_ogre (everything met, one entry shown each) as
# 720x1280 PNG. The profile lives in memory only.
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
    view.tick(1.0 / HZ)
    await process_frame
    await process_frame
    var img: Image = root.get_texture().get_image()
    check(img.get_size() == Vector2i(720, 1280), "%s is 720x1280 (got %s; pass --resolution 720x1280)" % [name, img.get_size()])
    img.save_png(out.path_join(name + ".png"))
    print("C71_SHOTS ", name, " overlay=", f.overlay)

func tap(key: String) -> String:
    return view.press(f.layout(key).get_center(), 1)

func run():
    var args := OS.get_cmdline_user_args()
    if args.is_empty() or DisplayServer.get_name() == "headless":
        printerr("usage (needs a display): -- <out dir>")
        quit(2)
        return
    out = args[0]
    DirAccess.make_dir_recursive_absolute(out)
    preload("res://src/meta/unlocks.gd").all_open = true   # KES-C-80: every tab open on the in-memory profile
    view = load("res://scenes/battle.tscn").instantiate()
    view.manual = true
    view.save_dir = ""
    view.settings_path = "user://c71_shots_settings.cfg"
    root.add_child(view)
    f = view.flow
    check(f.overlay == "home", "the game opens on home")
    await shot("home")
    check(view.press(BattleFlow_rect(f.ui.layout.home_tabs.codex).get_center(), 1) == "codex", "图鉴")
    await shot("bestiary_new")
    check(tap("page_back") == "back", "返回")
    check(tap("home_go") == "go", "出战")
    for i in range(30):
        view.tick(1.0 / HZ)
    f.pause()
    f.quit()
    check(view.press(f.result_buttons().home.get_center(), 1) == "home", "回据点")
    view.press(BattleFlow_rect(f.ui.layout.home_tabs.codex).get_center(), 1)
    await shot("bestiary_1-1")
    for u in f.Bestiary.ids(f.data):
        f.profile.bestiary[u] = 1
    for u in ["goblin", "archer", "ogre"]:
        var i: int = f.Bestiary.ids(f.data).find(u)
        check(view.press(BattleFlow_rect(f.ui.layout.bestiary_tiles[i]).get_center(), 1) == "beast:" + u, "tap " + u)
        await shot("bestiary_all_" + u)
    print("C71_SHOTS failures=%d" % failures)
    quit(1 if failures else 0)

func BattleFlow_rect(a: Array) -> Rect2:
    return Rect2(a[0], a[1], a[2], a[3])

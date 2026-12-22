extends SceneTree
# KES-C-77 evidence tool (not in check.py): talent tree screenshots on a (virtual) display, not
# a physical screen. Three profiles, each opened from 据点 (KES-C-79):
#   tree_new    新档: team level 1, nothing lit, 已投 0 / 1 点, 锋利 selected (点亮 -1)
#   tree_full   满点数: level 20, the 铁卫反震 build of KES-C-73 (20 / 20), 行军 1/3 selected
#               (lit, too few points for the next rank: 差 1 点)
#   tree_pair   大天赋互斥: level 20, the 殉爆清场 build to 13 points, 斩首 selected (locked by 殉爆:
#               与「殉爆」二选一，已选殉爆, 已锁定)
#   xvfb-run -a -s "-screen 0 720x1280x24" godot --path game --resolution 720x1280 \
#     --script res://tests/c77_shots.gd -- <out dir>
# Without a display, "-- --dry" walks the same steps headless and saves nothing.
const Unlocks = preload("res://src/meta/unlocks.gd")
const Profile = preload("res://src/meta/profile.gd")
const Progression = preload("res://src/meta/progression.gd")
const SaveStore = preload("res://src/meta/save_store.gd")
const SHOTS := [
    ["tree_new", 1, [], "strike"],
    ["tree_full", 20, ["vigor", "vigor", "vigor", "tough", "tough", "ward", "thorns", "bulwark", "bulwark", "bash", "strike",
        "strike", "strike", "rescue", "march"], "march"],
    ["tree_pair", 20, ["strike", "strike", "strike", "cast", "cast", "relay", "overkill", "chase", "march"], "execute"],
]
const EXPECT := {
    "tree_new": ["已投 0 / 1 点", "点亮 -1", "点满：普攻伤害 +12%"],
    "tree_full": ["已投 20 / 20 点", "差 1 点", "点满：移速与集结点速度 +12%"],
    "tree_pair": ["已投 13 / 20 点", "已锁定", "与「殉爆」二选一，已选殉爆"],
}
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

func shot(name: String):
    view.tick(1.0 / 60.0)
    view.queue_redraw()
    await process_frame
    await process_frame
    var m: Dictionary = f.tree_model()
    var d: Dictionary = m.detail
    var states := {}
    for n in m.nodes:
        states[n.state] = int(states.get(n.state, 0)) + 1
    print("C77_SHOTS %s%s points=%s free=%s wings=[%s] focus=%s button=%s extra=%s states=%s" % [name, " (dry)" if dry else "",
        m.points_line, m.free_line, " ".join(m.wings.map(func(w): return w.text)), d.name, d.button, d.extra, states])
    var e: Array = EXPECT[name]
    check(m.points_line == e[0] and d.button == e[1] and d.extra == e[2], "%s: %s / %s / %s" % [name, m.points_line, d.button, d.extra])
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
    view = load("res://scenes/battle.tscn").instantiate()
    view.manual = true
    view.save_dir = ""
    view.settings_path = "user://c77_shots_settings.cfg"
    root.add_child(view)
    f = view.flow
    var data: Dictionary = f.data
    for s in SHOTS:
        var b := Profile.fresh(data, SaveStore.load_config(), "p-shots")
        b.level = s[1]
        b.wallet.coins = 300
        for id in s[2]:
            var r := Progression.unlock(b, "s-%d" % b.ops.size(), id, data)
            check(r.ok, "%s: light %s (%s)" % [s[0], id, r.code])
            b = r.body
        f.profile = Profile.normalize(b)
        f.overlay = ""
        f.quit()
        f.open_home()                 # KES-C-79: the tree opens from 据点's 天赋 tab
        check(f.open_tree() == "tree", "%s: tree open" % s[0])
        f.tree_tap(s[3])
        await shot(s[0])
    print("C77_SHOTS failures=", failures)
    quit(1 if failures else 0)

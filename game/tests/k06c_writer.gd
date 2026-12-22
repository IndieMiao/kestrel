extends SceneTree
# C-33 helper for the merge kill test (k06c_merge.gd test_kill): in the given folder, over
# and over, makes a new sub-folder, commits a profile holding three white 锋刃 (one worn by
# Bruno, KES-C-60) and 3 scrap (rev 1), then merges them into one green 锋刃 for the 3 scrap
# (Bruno then wears it) and commits it (rev 2),
# with no pause, so a kill often lands inside a commit. Stops by itself after max_sec.
#   godot --headless --path game --script res://tests/k06c_writer.gd -- <dir> [max_sec]
const Content = preload("res://src/battle/battle_content.gd")
const Progression = preload("res://src/meta/progression.gd")
const SaveStore = preload("res://src/meta/save_store.gd")

func _initialize():
    var args := OS.get_cmdline_user_args()
    var dir: String = args[0]
    var max_ms := int(float(args[1]) * 1000) if args.size() > 1 else 20000
    var data := Content.load_all()
    var start := Time.get_ticks_msec()
    var n := 0
    while Time.get_ticks_msec() - start < max_ms:
        var sub := dir.path_join("%04d" % n)
        n += 1
        DirAccess.make_dir_recursive_absolute(sub)
        var store = SaveStore.new(sub)
        var body: Dictionary = store.open_profile(data, func(): return "p-writer").body
        body.gear.stock = {"edge": [3, 0, 0, 0, 0]}
        body.gear.worn = {"bruno": {"weapon": {"id": "edge", "q": 0}}}
        body.wallet.scrap = 3
        var w: Dictionary = store.commit(body)
        if not w.ok:
            continue
        var r: Dictionary = Progression.merge(w.body, "req-%d" % n, "edge", 0, data)
        if r.ok:
            store.commit(r.body)
    quit()

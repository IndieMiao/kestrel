extends SceneTree
# KES-C-34 helper for the talent tree kill test (talent_tree.gd test_kill): in the given
# folder, over and over, makes a new sub-folder, commits a level 3 profile with 60 coins
# (rev 1), lights 锋利 for 1 talent point (rev 2), then resets the tree for 60 coins
# (rev 3), with no pause, so a kill often lands inside a commit. Stops after max_sec.
#   godot --headless --path game --script res://tests/talent_writer.gd -- <dir> [max_sec]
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
        body.level = 3
        body.wallet.coins = 60
        var w: Dictionary = store.commit(body)
        if not w.ok:
            continue
        var r: Dictionary = Progression.unlock(w.body, "lit-%d" % n, "strike", data)
        if not r.ok:
            continue
        w = store.commit(r.body)
        if not w.ok:
            continue
        r = Progression.reset_talents(w.body, "reset-%d" % n, data)
        if r.ok:
            store.commit(r.body)
    quit()

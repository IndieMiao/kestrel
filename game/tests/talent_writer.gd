extends SceneTree
# KES-C-101 helper for the skill tree kill test (talent_tree.gd test_kill): in the given folder,
# over and over, makes a new sub-folder, commits a profile with Bruno at level 3 (rev 1), puts
# 1 point into 冲锋 (rev 2), then resets his tree (rev 3), with no pause, so a kill often lands
# inside a commit. Stops after max_sec.
#   godot --headless --path game --script res://tests/talent_writer.gd -- <dir> [max_sec]
const Content = preload("res://src/battle/battle_content.gd")
const Heroes = preload("res://src/meta/heroes.gd")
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
        body.heroes.owned.bruno.level = 3
        var w: Dictionary = store.commit(body)
        if not w.ok:
            continue
        var r: Dictionary = Heroes.invest(w.body, "lit-%d" % n, "bruno", "w_charge", data)
        if not r.ok:
            continue
        w = store.commit(r.body)
        if not w.ok:
            continue
        r = Heroes.reset(w.body, "reset-%d" % n, "bruno", data)
        if r.ok:
            store.commit(r.body)
    quit()

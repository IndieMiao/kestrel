extends SceneTree
# K06b helper for the SAVE-01 forge kill test (k06b_growth.gd test_kill): in the given
# folder, over and over, makes a new sub-folder, commits a profile that has cleared 1-1
# with 24 scrap (rev 1), then forges 锋刃 for those 24 scrap and commits it (rev 2), with
# no pause, so a kill often lands inside a commit. Stops by itself after max_sec.
#   godot --headless --path game --script res://tests/k06b_writer.gd -- <dir> [max_sec]
const Content = preload("res://src/battle/battle_content.gd")
const Profile = preload("res://src/meta/profile.gd")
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
        body.stages["pine_01"] = {"stars": {"clear": true, "hp": false, "time": false}, "first": true}
        body.gear.stock = {"twin": [1, 0, 0, 0, 0]}
        body.wallet.scrap = 24
        var w: Dictionary = store.commit(body)
        if not w.ok:
            continue
        var r: Dictionary = Progression.craft(w.body, "req-%d" % n, "edge", data)
        if r.ok:
            store.commit(r.body)
    quit()

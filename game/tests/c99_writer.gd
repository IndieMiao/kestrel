extends SceneTree
# KES-C-99 helper for the chest kill test (c99_gear.gd test_kill): in the given folder, over and
# over, makes a new sub-folder, opens a new profile (rev 1, committed at once), then books a 1-1
# victory with the new gear switched on (50 coins and its chest) and commits it (rev 2), with no pause, so a kill often lands
# inside a commit. Stops by itself after max_sec.
#   godot --headless --path game --script res://tests/c99_writer.gd -- <dir> [max_sec]
const Content = preload("res://src/battle/battle_content.gd")
const Profile = preload("res://src/meta/profile.gd")
const SaveStore = preload("res://src/meta/save_store.gd")

func _initialize():
    var args := OS.get_cmdline_user_args()
    var dir: String = args[0]
    var max_ms := int(float(args[1]) * 1000) if args.size() > 1 else 20000
    var data := Content.load_all()
    data.gear.enabled = true     # the new gear switched on (gear.json ships it off)
    var start := Time.get_ticks_msec()
    var n := 0
    while Time.get_ticks_msec() - start < max_ms:
        var sub := dir.path_join("%04d" % n)
        n += 1
        DirAccess.make_dir_recursive_absolute(sub)
        var store = SaveStore.new(sub)
        var body: Dictionary = store.open_profile(data, func(): return "p-writer").body
        var w: Dictionary = store.commit(body)
        if not w.ok:
            continue
        var run := {"stage": "pine_01", "outcome": "victory", "gold": 50, "xp": 0, "stars": {"clear": true},
            "team": {"lead": "bruno", "aids": [null, null]}}
        var s := Profile.settle(w.body, "run-%d" % n, run, "", store.cfg, data)
        store.commit(s.body)
    quit()

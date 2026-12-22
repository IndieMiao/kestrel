extends SceneTree
# KES-C-60 helper for the migration kill test (c60_gear.gd test_kill): in the given folder,
# over and over, makes a new sub-folder, puts a schema 6 profile file there (written beside it
# and renamed, so the old file itself is whole) and opens it the way the game does, which
# keeps the old file as profile.schema6 and commits the schema 7 body. No pause, so a kill
# often lands inside the migration. Stops by itself after max_sec.
#   godot --headless --path game --script res://tests/c60_writer.gd -- <dir> [max_sec]
const Content = preload("res://src/battle/battle_content.gd")
const SaveStore = preload("res://src/meta/save_store.gd")
const V6 = preload("res://tests/lib/c60_v6.gd")

func _initialize():
    var args := OS.get_cmdline_user_args()
    var dir: String = args[0]
    var max_ms := int(float(args[1]) * 1000) if args.size() > 1 else 20000
    var data := Content.load_all()
    var raw: String = SaveStore.new("").encode(V6.body(data, SaveStore.load_config(), V6.copies(), V6.full_set(), V6.team3()))
    var start := Time.get_ticks_msec()
    var n := 0
    while Time.get_ticks_msec() - start < max_ms:
        var sub := dir.path_join("%04d" % n)
        n += 1
        DirAccess.make_dir_recursive_absolute(sub)
        var w := FileAccess.open(sub.path_join("old.part"), FileAccess.WRITE)
        w.store_string(raw)
        w.close()
        DirAccess.rename_absolute(sub.path_join("old.part"), sub.path_join("profile.sav"))
        SaveStore.new(sub).open_profile(data, func(): return "p-writer")
    quit()

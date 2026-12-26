extends SceneTree
# K06a helper for the SAVE-01 kill test (k06a_save.gd test_kill): opens the profile in the
# given folder (recovering it as the game would), replays the last booked run (it must be
# a duplicate), then books 1-1 victories back to back (no pause, so a kill often lands
# inside a commit) until it is killed. Stops by
# itself after max_sec so a lost parent leaves nothing running.
#   godot --headless --path game --script res://tests/k06a_writer.gd -- <save dir> [max_sec]
const Content = preload("res://src/battle/battle_content.gd")
const Profile = preload("res://src/meta/profile.gd")
const SaveStore = preload("res://src/meta/save_store.gd")
const BattleFlow = preload("res://src/ui/battle_flow.gd")

# KES-C-100: gear.json ships the new gear on; this test checks the old three-slot gear, workshop and
# first clear badges (still there behind the switch), so it runs with the switch off (Gear.test_off).
const GearSwitch = preload("res://src/meta/gear.gd")

func _initialize():
    GearSwitch.test_off = true
    var args := OS.get_cmdline_user_args()
    var dir: String = args[0]
    var max_ms := int(float(args[1]) * 1000) if args.size() > 1 else 20000
    var data := Content.load_all()
    var store = SaveStore.new(dir)
    var body: Dictionary = store.open_profile(data, BattleFlow.new_id.bind("p")).body
    if not body.ledger.is_empty():
        var last: Dictionary = body.ledger[-1]
        var again: Dictionary = Profile.settle(body, last.run, run_result(), "twin", store.cfg)
        if not again.duplicate:
            printerr("FAIL replayed run booked twice")
    var start := Time.get_ticks_msec()
    while Time.get_ticks_msec() - start < max_ms:
        var s: Dictionary = Profile.settle(body, BattleFlow.new_id("run"), run_result(), "twin", store.cfg)
        var w: Dictionary = store.commit(s.body)
        if w.ok:
            body = w.body
    quit()

static func run_result() -> Dictionary:
    return {"stage": "pine_01", "outcome": "victory", "gold": 164, "xp": 20,
        "stars": {"clear": true, "hp": true, "time": true}}

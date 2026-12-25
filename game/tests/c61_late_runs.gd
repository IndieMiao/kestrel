extends SceneTree
# KES-C-61 stars on 1-4 and 1-5 (split out of tests/c61_stars.gd by KES-C-101 for the 90 s engine
# test limit): the 走位 finger, fresh profile at 1 star vs every hero at 5 stars, plus the C-39
# grown profile on 1-5; one seed, three reaction delays. Runs: tests/lib/c61_rows.gd.
#   godot --headless --path game --script res://tests/c61_late_runs.gd
const Content = preload("res://src/battle/battle_content.gd")
const Unlocks = preload("res://src/meta/unlocks.gd")
const Rows = preload("res://tests/lib/c61_rows.gd")
var failures := 0

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    Unlocks.all_open = true
    for r in Rows.runs(Content.load_all(), ["pine_04", "pine_05"], [1], [0, 9, 18], [1, 2, 3, 4, 5, 6], [0, 9, 18]):
        check(r[0], r[1])
    print("C61_LATE_RUNS failures=", failures)
    quit(1 if failures else 0)

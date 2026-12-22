extends SceneTree
# KES-C-68 before / after level-up runs, split out of tests/c68_levelup.gd by KES-C-83:
# 1-5 played by the active hand (走位) on the grown reference profile (level 8, blue edge and
# plate, coil, 6 talents), seeds 1-6, with the old XP numbers and the current upgrades.json.
# Fewer level-ups, the first offer not before first_sec, every run clears. Runs, C68_ROW lines
# and judgements: tests/lib/c68_rows.gd. Scripted fingers do not stand for a real hand.
#   godot --headless --path game --script res://tests/c68_grown.gd
const Content = preload("res://src/battle/battle_content.gd")
const Rows = preload("res://tests/lib/c68_rows.gd")
var failures := 0

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    var data: Dictionary = Content.load_all()
    for r in Rows.compare(data, Rows.old_content(data), "pine_05", "active", true):
        check(r[0], r[1])
    print("C68_GROWN failures=", failures)
    quit(1 if failures else 0)

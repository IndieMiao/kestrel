extends SceneTree
# KES-C-39 the same stage with other upgrade builds (1-2, 1-4) and other gear (1-4, 1-3),
# played by 走位 at 0.15 s reaction on a fresh profile, split out of tests/c39_balance.gd by
# KES-C-84: time and HP left differ, and no upgrades never beats taking them. Runs,
# C39_BUILD / C39_GEAR lines and judgements: tests/lib/c39_rows.gd. Scripted fingers do not
# stand for a real hand (docs/plans/C-39.md).
#   godot --headless --path game --script res://tests/c39_builds.gd
const Rows = preload("res://tests/lib/c39_rows.gd")
var failures := 0

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    var results: Array = []
    for id in ["pine_02", "pine_04"]:
        results += Rows.builds(id)
    for id in ["pine_04", "pine_03"]:
        results += Rows.gear(id)
    for r in results:
        check(r[0], r[1])
    print("C39_BUILDS failures=", failures)
    quit(1 if failures else 0)

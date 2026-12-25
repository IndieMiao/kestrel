extends SceneTree
# KES-C-67 acceptance, standing in the open (split out of tests/c67_cover.gd by KES-C-83):
# the same 18 scripted 1-3 runs (KES-C-101: 6 seeds, was 8) as tests/c67_hide.gd, but the finger ignores whole-field
# warnings and stays under the boss during barrages and trial time-outs: barrages hit at least
# one hero each on average. Runs and numbers: tests/lib/c67_runs.gd (C67_RUN / C67_RATE open).
#   godot --headless --path game --script res://tests/c67_open.gd
const Runs = preload("res://tests/lib/c67_runs.gd")
var failures := 0

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    var r := Runs.rate(false)
    var each := float(r.hits) / maxf(1.0, r.barrages)
    check(each >= 1.0, "standing in the open, a barrage hits the squad (%.2f hero hits each)" % each)
    print("C67_OPEN failures=", failures)
    quit(1 if failures else 0)

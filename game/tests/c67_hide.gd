extends SceneTree
# KES-C-67 acceptance, 1-3 by walking and hiding (split out of tests/c67_cover.gd by KES-C-83):
# 24 scripted runs (8 seeds x reaction delay 0 / 0.15 / 0.30 s) of a new profile's team
# without level-ups, gear or team levels, dodging with tests/lib/boss_finger.gd, which hides
# behind the rocks during barrages. All but at most one run are won, and barrages hit at most
# 0.2 heroes each. Runs and numbers: tests/lib/c67_runs.gd (C67_RUN / C67_RATE hide lines).
#   godot --headless --path game --script res://tests/c67_hide.gd
const Runs = preload("res://tests/lib/c67_runs.gd")
var failures := 0

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    var r := Runs.rate(true)
    var each := float(r.hits) / maxf(1.0, r.barrages)
    check(r.wins >= r.runs - 1, "1-3 without level-ups or gear: walking and hiding wins (%d/%d)" % [r.wins, r.runs])
    check(each <= 0.2, "hiding behind rocks dodges barrages (%.2f hero hits each)" % each)
    print("C67_HIDE failures=", failures)
    quit(1 if failures else 0)

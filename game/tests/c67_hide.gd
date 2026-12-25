extends SceneTree
# KES-C-67 acceptance, 1-3 by walking and hiding (split out of tests/c67_cover.gd by KES-C-83):
# 18 scripted runs (6 seeds x reaction delay 0 / 0.15 / 0.30 s; KES-C-101: 8 -> 6 seeds) of a new profile's team
# without level-ups, gear or team levels, dodging with tests/lib/boss_finger.gd, which hides
# behind the rocks during barrages. Runs and numbers: tests/lib/c67_runs.gd (C67_RUN / C67_RATE
# hide lines). KES-C-90: the "all but one won, at most 0.2 hits a barrage" bar is held with the
# enemies' normal attacks off (hide_nobasic, KES-C-101: tests/c67_hide_nobasic.gd); with them on
# (the game, here) the same team still wins at least BASIC_WINS of the runs.
#   godot --headless --path game --script res://tests/c67_hide.gd
const Runs = preload("res://tests/lib/c67_runs.gd")
const BASIC_WINS := 14     # of 18 (was 18 of 24): docs/plans/C-90.md (the no-upgrade team ends 1-3 close to the edge)
var failures := 0

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    # KES-C-101: the normal-attacks-off half is tests/c67_hide_nobasic.gd (90 s engine test limit).
    var b := Runs.rate(true)
    var each := float(b.hits) / maxf(1.0, b.barrages)
    check(b.wins >= BASIC_WINS, "1-3 with enemy normal attacks, no level-ups or gear: walking and hiding wins (%d/%d)" % [b.wins, b.runs])
    check(each <= 0.2, "with normal attacks hiding still dodges barrages (%.2f hero hits each)" % each)
    print("C67_HIDE failures=", failures)
    quit(1 if failures else 0)

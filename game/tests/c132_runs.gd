extends SceneTree
# KES-C-132 scripted runs with props, 1-1, 1-2 and 1-4 (tests/lib/c132_rows.gd; the boss stages are in c132_boss_runs (1-3) and
# c132_throne_runs (1-5) for the 90 s engine test limit): with the looting autopilot the stages are still
# cleared at least two runs in three, a run picks up items (0.75..5 on average; the design's estimate
# is 1.5..2.5) and coins, every map has props. Prints C132_RUN / C132_ROW lines for docs/plans/C-132.md;
# SEEDS=a,b,c (environment) runs other seeds (the report's ten: SEEDS=1,2,3,4,5,6,7,8,9,10).
#   godot --headless --path game --script res://tests/c132_runs.gd
const Content = preload("res://src/battle/battle_content.gd")
const Unlocks = preload("res://src/meta/unlocks.gd")
const Rows = preload("res://tests/lib/c132_rows.gd")
var failures := 0

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    Unlocks.all_open = true
    var seeds: Array = [1, 2]
    if OS.get_environment("SEEDS") != "":
        seeds = Array(OS.get_environment("SEEDS").split(",")).map(func(x): return int(x))
    for r in Rows.runs(Content.load_all(), ["pine_01", "pine_02", "pine_04"], seeds):
        check(r[0], r[1])
    print("C132_RUNS failures=", failures)
    quit(1 if failures else 0)

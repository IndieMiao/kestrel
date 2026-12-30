extends SceneTree
# KES-C-130 scripted runs with the elites, 1-3 and 1-5 (the boss stages) (tests/lib/c130_rows.gd; split for the 90 s
# engine test limit on the remote check): every elite on the map, 1-1 always won, a won run kills them all, each
# kill drops one item and pays 15 gold, every affix seen on two or more elites triggered. Prints
# C130_RUN / C130_ROW / C130_KILL / C130_AFFIX lines for docs/plans/C-130.md. SEEDS=a,b,c
# (environment) runs other seeds (the report's ten: SEEDS=1,2,3,4,5,6,7,8,9,10).
#   godot --headless --path game --script res://tests/c130_boss_runs.gd
const Content = preload("res://src/battle/battle_content.gd")
const Unlocks = preload("res://src/meta/unlocks.gd")
const Rows = preload("res://tests/lib/c130_rows.gd")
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
    for r in Rows.runs(Content.load_all(), ["pine_03", "pine_05"], seeds):
        check(r[0], r[1])
    print("C130_BOSS_RUNS failures=", failures)
    quit(1 if failures else 0)

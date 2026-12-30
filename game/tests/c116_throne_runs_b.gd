extends SceneTree
# KES-C-116 scripted runs of the chapter's dungeon stages, 1-5 (tests/lib/c116_rows.gd; one or two
# stages a file for the 90 s engine test limit on the remote check): with the team and levels a
# player has on first reaching the stage, the dungeon autopilot clears at least two runs in three;
# a win pays within 20 % of what the stage paid on 0.5.0's field (the same stage without its
# dungeon block, the 走位 finger); the pilot's mean win time is inside the stage's time star; later
# stages have more enemies on their maps; a boss stage's won runs all saw the arena moves. Prints
# C116_RUN / C116_ROW lines for docs/plans/C-116.md. SEEDS=a,b,c (environment) runs other seeds
# (the report's ten: SEEDS=1,2,3,4,5,6,7,8,9,10).
#   godot --headless --path game --script res://tests/c116_throne_runs_b.gd
# KES-C-133: 1-5's bigger packs made the four seeds run past the 90 s engine test limit on the remote check
# (about 3x this machine's time with the other tests alongside); seeds 3, 4 here, 1, 2 in c116_throne_runs.
const Content = preload("res://src/battle/battle_content.gd")
const Unlocks = preload("res://src/meta/unlocks.gd")
const Rows = preload("res://tests/lib/c116_rows.gd")
var failures := 0

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    Unlocks.all_open = true
    var seeds: Array = [3, 4]
    if OS.get_environment("SEEDS") != "":
        seeds = Array(OS.get_environment("SEEDS").split(",")).map(func(x): return int(x))
    for r in Rows.runs(Content.load_all(), ["pine_05"], seeds):
        check(r[0], r[1])
    print("C116_THRONE_RUNS_B failures=", failures)
    quit(1 if failures else 0)

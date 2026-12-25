extends SceneTree
# KES-C-68 before / after level-up runs, split out of tests/c68_levelup.gd by KES-C-101 (the runs
# got longer with the class heroes; 90 s engine test limit): 1-3 with the casual (普通走位) and
# active (走位) hands and 1-5 casual, new profile, seeds 1-6, with the old XP numbers and the
# current upgrades.json. Runs, C68_ROW lines and judgements: tests/lib/c68_rows.gd. Scripted
# fingers do not stand for a real hand.
#   godot --headless --path game --script res://tests/c68_fort.gd
const Content = preload("res://src/battle/battle_content.gd")
const Rows = preload("res://tests/lib/c68_rows.gd")
const CASES := [["pine_03", "casual"], ["pine_03", "active"], ["pine_05", "casual"]]   # 1-4 casual: c68_levelup, 1-4 active: c68_grown
var failures := 0

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    var data: Dictionary = Content.load_all()
    var old: Dictionary = Rows.old_content(data)
    for c in CASES:
        for r in Rows.compare(data, old, c[0], c[1], false):
            check(r[0], r[1])
    print("C68_FORT failures=", failures)
    quit(1 if failures else 0)

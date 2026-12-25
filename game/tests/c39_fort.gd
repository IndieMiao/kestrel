extends SceneTree
# KES-C-39 1-3 (the first boss) on a fresh profile, split out of tests/c39_balance.gd by KES-C-101
# (the runs got longer with the class heroes; 90 s engine test limit), as tests/c39_boss.gd for 1-5: 原地不动, 站桩 and 乱划 against 走位 (reaction 0 / 0.15 / 0.3 s), then the growth
# reference against the same 走位 rows: the boss presses a fresh profile, the grown one clears
# it, more and faster. Runs, C39_STYLE / C39_GROWTH lines and judgements: tests/lib/c39_rows.gd.
# Scripted fingers do not stand for a real hand (docs/plans/C-39.md).
#   godot --headless --path game --script res://tests/c39_fort.gd
const Content = preload("res://src/battle/battle_content.gd")
const Rows = preload("res://tests/lib/c39_rows.gd")
var failures := 0

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    var data: Dictionary = Content.load_all()
    var st: Dictionary = Rows.styles("pine_03")
    for r in st.checks + Rows.growth(data, "pine_03", st.active):
        check(r[0], r[1])
    print("C39_FORT failures=", failures)
    quit(1 if failures else 0)

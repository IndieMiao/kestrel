extends SceneTree
# engine-tests: skip report tool: before / after table of hero HP lost for docs/plans/C-90.md (long)
# KES-C-90 enemy normal attacks: 1-1 to 1-5 on a fresh profile (the team a player has on
# reaching each stage, team level 1, no gear), each stage played with enemy normal attacks off
# (改前) and on (改后) by the same scripted fingers and seeds: 走位 (active, reaction 0 / 0.15 /
# 0.3 s, seeds 1-2) and 普通走位 (casual, seeds 1-6), level-ups taken in card order. Prints one
# C90_ROW line per stage, style and side: wins, average HP lost (share of the team's max), of it
# by normal attacks, downs. Scripted fingers do not stand for a real hand.
#   "$GODOT_BIN" --headless --path game --script res://tests/c90_report.gd
const Unlocks = preload("res://src/meta/unlocks.gd")
const Play = preload("res://tests/lib/c39_play.gd")
const STAGES := ["pine_01", "pine_02", "pine_03", "pine_04", "pine_05"]
const NAMES := {"pine_01": "1-1", "pine_02": "1-2", "pine_03": "1-3", "pine_04": "1-4", "pine_05": "1-5"}

func _initialize():
    Unlocks.all_open = true
    for id in STAGES:
        for style in ["active", "casual"]:
            for on in [false, true]:
                var rows: Array = []
                var seeds := [1, 2] if style == "active" else [1, 2, 3, 4, 5, 6]
                var delays := [0, 9, 18] if style == "active" else [0]
                for sd in seeds:
                    for d in delays:
                        rows.append(Play.play(id, {"style": style, "seed": sd, "seen": d, "opts": {"basic": on}, "cap_sec": 0}))
                row(id, style, on, rows)
    print("C90_REPORT done")
    quit(0)

func row(id: String, style: String, on: bool, rows: Array):
    var wins := rows.filter(func(r): return r.outcome == "victory").size()
    var lost := 0.0
    var basic := 0.0
    var taken := 0.0
    var downs := 0
    var time := 0.0
    for r in rows:
        lost += float(int(r.max_hp) - int(r.hp)) / float(r.max_hp)
        taken += float(r.taken)
        basic += float(r.taken_basic)
        downs += int(r.downs)
        time += float(r.time)
    var n := float(rows.size())
    print("C90_ROW %s %s %s wins=%d/%d hp_lost=%.0f%% taken=%.0f basic=%.0f downs=%.2f time=%.1fs team=%d" % [NAMES[id], style,
        "after" if on else "before", wins, rows.size(), lost / n * 100.0, taken / n, basic / n, downs / n, time / n,
        int(rows[0].max_hp)])

extends SceneTree
# KES-C-47 scripted runs, later stages (split out of tests/c47_slots.gd by KES-C-101 for the 90 s
# engine test limit; no hand stands for a real player): the pair on 1-3 / 1-4 and the three on
# 1-5 as players reach them can clear them with 走位. Bruno alone on 1-1 / 1-2: tests/c47_runs.gd.
#   godot --headless --path game --script res://tests/c47_team_runs.gd
const Content = preload("res://src/battle/battle_content.gd")
const Play = preload("res://tests/lib/c39_play.gd")
const SEEDS := [1, 2, 3, 4, 5, 6]
const DELAYS := [0, 9, 18]
var failures := 0
var data: Dictionary

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    data = Content.load_all()
    test_runs()
    print("C47_TEAM_RUNS failures=", failures)
    quit(1 if failures else 0)

# ---- 5. scripted runs ----

func rate(rows: Array) -> float:
    return float(rows.filter(func(r): return r.outcome == "victory").size()) / maxf(1.0, rows.size())

func mean(rows: Array, key: String) -> float:
    var xs := rows.filter(func(r): return r.outcome == "victory")
    var t := 0.0
    for r in xs:
        t += float(r[key]) if key != "hp" else float(r.hp) / float(r.max_hp)
    return t / maxf(1.0, xs.size())

func runs(stage: String, style: String, seeds: Array, delays: Array = [0], t: Dictionary = {}) -> Array:
    var out: Array = []
    for sd in seeds:
        for d in delays:
            var o := {"style": style, "seed": sd, "seen": d}
            if not t.is_empty():
                o["opts"] = {"team": t}
            out.append(Play.play(stage, o))
    return out

func line(stage: String, n: int, style: String, rows: Array):
    var lost := {}
    for r in rows:
        if r.outcome != "victory":
            lost[r.reason] = int(lost.get(r.reason, 0)) + 1
    print("C47_RUN %s heroes=%d %s wins=%d/%d avg_win_time=%.1fs avg_win_hp=%.0f%% avg_kills=%.1f losses=%s" % [stage, n, style,
        rows.filter(func(r): return r.outcome == "victory").size(), rows.size(), mean(rows, "time"), mean(rows, "hp") * 100,
        rows.reduce(func(a, r): return a + float(r.kills), 0.0) / maxf(1.0, rows.size()), lost])

func test_runs():
    # Later stages with the team a player has on reaching them (pair on 1-3 / 1-4, three on 1-5).
    for id in ["pine_03", "pine_04", "pine_05"]:
        var t: Dictionary = Play.stage_team(id, data)
        var act := runs(id, "active", [1, 2], DELAYS)
        line(id, Play.team_size(t), "active", act)
        check(Play.team_size(t) == (3 if id == "pine_05" else 2), "%s is reached with %d heroes" % [id, Play.team_size(t)])
        check(rate(act) >= 0.5, "%s: the team a player has can clear it (%.2f)" % [id, rate(act)])

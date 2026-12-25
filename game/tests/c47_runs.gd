extends SceneTree
# KES-C-47 scripted runs (split out of tests/c47_slots.gd by KES-C-101 for the 90 s engine test
# limit; no hand stands for a real player): Bruno alone clears 1-1 and 1-2 with 走位 and 普通走位,
# standing still and parking never do, random swiping no better than plain walking; the pair on
# 1-3 / 1-4 and the three on 1-5 as players reach them are tests/c47_team_runs.gd. Prints C47_*
# lines for docs/plans/C-47.md.
#   godot --headless --path game --script res://tests/c47_runs.gd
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
    print("C47_RUNS failures=", failures)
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
    for id in ["pine_01", "pine_02"]:
        var st: Dictionary = Content.find_stage(data.battle, id)
        check(Play.team_size(Play.stage_team(id, data)) == 1, "%s is reached with Bruno alone" % id)
        var still := runs(id, "still", [1])
        var park := runs(id, "park", [1])
        var rnd := runs(id, "random", SEEDS)
        var cas := runs(id, "casual", SEEDS)
        var act := runs(id, "active", [1, 2], DELAYS)
        for k in [["still", still], ["park", park], ["random", rnd], ["casual", cas], ["active", act]]:
            line(id, 1, k[0], k[1])
        check(rate(still) == 0.0 and rate(park) == 0.0, "%s alone: standing still and parking never clear" % id)
        check(rate(act) == 1.0, "%s alone: walking the squad clears it every time (%.2f)" % [id, rate(act)])
        check(rate(cas) >= 0.83, "%s alone: plain walking clears it (%.2f)" % [id, rate(cas)])
        # KES-C-101: inside the longer judging windows random swiping may get there too; never
        # more often, and later, than plain walking.
        var rw := rnd.filter(func(r): return r.outcome == "victory")
        var cw := cas.filter(func(r): return r.outcome == "victory")
        check(rate(rnd) <= rate(cas) and (rw.is_empty() or mean(rw, "time") > mean(cw, "time")),
            "%s alone: random swiping no better than plain walking (%.2f, %.1f s vs %.1f s)" % [id, rate(rnd), mean(rw, "time") if not rw.is_empty() else 0.0, mean(cw, "time")])
        check(mean(act, "time") < float(Play.JUDGE_SEC[id]) * 0.8, "%s alone: walking has time to spare (%.1f of %d s)" % [id, mean(act, "time"), int(Play.JUDGE_SEC[id])])
        # The same stage replayed with the full team once the slots are open: easier, as growth should be.
        var full := runs(id, "active", [1, 2], DELAYS, data.follow.team)
        line(id, 3, "active", full)
        check(mean(full, "time") < mean(act, "time"), "%s: three heroes clear it faster than one" % id)

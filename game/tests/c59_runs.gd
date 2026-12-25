extends SceneTree
# KES-C-59 1-1 to 1-3 (of the five stages) with the scripted fingers on a fresh profile (KES-C-47 teams: 1-1 and 1-2
# Bruno alone; KES-C-101: the hero levels of reaching each stage, tests/lib/hero_path.gd),
# split out of tests/c59_heroes.gd by KES-C-101 for the 90 s engine test limit: standing still
# never wins (KES-C-66: no time-out), walking clears; downs and revives are printed as C59_RUN
# lines for docs/plans/C-59.md. Scripted fingers do not stand for a real hand.
#   godot --headless --path game --script res://tests/c59_runs.gd
const Play = preload("res://tests/lib/c39_play.gd")
const STAGES := ["pine_01", "pine_02", "pine_03"]     # 1-4 and 1-5: tests/c59_late_runs.gd (90 s limit)
var failures := 0

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    test_runs()
    print("C59_RUNS failures=", failures)
    quit(1 if failures else 0)

# ---- 8. five stages ----

func test_runs():
    check(Play.team_size(Play.stage_team("pine_01")) == 1 and Play.team_size(Play.stage_team("pine_02")) == 1,
        "1-1 and 1-2 are played by Bruno alone (KES-C-47)")
    var revives := 0
    var downs_all := 0
    for id in STAGES:
        var still := Play.play(id, {"style": "still", "seed": 1})
        var rows: Array = []
        for sd in [1, 2]:
            for d in [0, 9, 18]:
                rows.append(Play.play(id, {"style": "active", "seed": sd, "seen": d}))
        var wins := rows.filter(func(x): return x.outcome == "victory")
        var downs := 0
        var rv := 0
        for x in rows:
            downs += int(x.downs)
            for h in x.heroes:
                rv += int(h.revives)
        revives += rv
        downs_all += downs
        var t := 0.0
        var hp := 0.0
        for x in wins:
            t += float(x.time)
            hp += float(x.hp) / float(x.max_hp)
        print("C59_RUN %s team=%d still=%s/%s active wins=%d/%d avg_time=%.1fs avg_hp=%.0f%% downs=%d revives=%d no_down_wins=%d" % [
            id, Play.team_size(Play.stage_team(id)), still.outcome, still.reason, wins.size(), rows.size(),
            t / maxf(1, wins.size()), 100.0 * hp / maxf(1, wins.size()), downs, rv,
            wins.filter(func(x): return int(x.downs) == 0).size()])
        # KES-C-66: no time-out; inside Play's judging window standing still never wins.
        check(still.outcome != "victory" and still.reason != "time", "%s: standing still never wins (%s %s)" % [id, still.outcome, still.reason])
        check(wins.size() >= 5, "%s: walking the squad clears (%d/6)" % [id, wins.size()])
    check(revives > 0 or downs_all == 0, "the walking finger revives downed heroes on the hard stages (%d revives, %d downs)" % [revives, downs_all])

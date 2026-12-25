extends RefCounted
# KES-C-67 scripted 1-3 runs of a new profile's team without level-ups or gear (Bruno + Penny;
# KES-C-101: at the hero levels of reaching 1-3), moved out of tests/c67_cover.gd by KES-C-83 so each half is its own engine
# test: tests/c67_hide.gd (hide behind rocks) and tests/c67_open.gd (stand in the open during
# barrages). Same seeds, delays and printed lines as before the split. KES-C-90: basic false
# turns the enemies' normal attacks off (the KES-C-67 numbers), the mode then prints as hide_nobasic.
const BattleSim = preload("res://src/battle/battle_sim.gd")
const BossFinger = preload("res://tests/lib/boss_finger.gd")
const Play = preload("res://tests/lib/c39_play.gd")
const HeroPath = preload("res://tests/lib/hero_path.gd")
const RUN_SEEDS := 6     # KES-C-101: 8 -> 6 (runs are longer at hero levels; the 90 s engine test limit)
const DELAYS := [0, 9, 18]

# One run. hide: dodge with tests/lib/boss_finger.gd (hide behind rocks); open: the same finger
# that ignores whole-field warnings (stays in the open during barrages and trial time-outs).
static func play(seed: int, seen: int, hide: bool, basic := true) -> Dictionary:
    # KES-C-101: the heroes at the levels and points a player has on first reaching 1-3
    # (tests/lib/hero_path.gd: Bruno 4, Penny 1), not all at level 1.
    var s = BattleSim.new({}, "pine_03", {"seed": seed, "upgrades": false, "basic": basic, "team": Play.stage_team("pine_03"),
        "heroes": HeroPath.stage_heroes("pine_03")})
    var st := {"barrages": 0, "barrage_hits": 0, "spared": 0}
    var queue: Array = []
    while s.outcome == "" and s.tick_count < 9000:
        var g
        if hide:
            g = BossFinger.dodge(s, seen)
        else:
            var b = s.find_mob(s.boss_id)
            var field: bool = b != null and b.tell != null and b.tell.shape == "field"
            g = BossFinger.stand(s) if field else BossFinger.dodge(s, seen)
        queue.append(g)
        if queue.size() > seen:
            var q = queue.pop_front()
            if q == null:
                s.release()
            else:
                s.set_goal(q)
        s.step()
        for e in s.drain_events():
            if e.type == "warn" and e.get("skill", "") == "barrage":
                st.barrages += 1
            if e.type == "team_damage" and e.get("skill", "") == "barrage":
                st.barrage_hits += 1
    var r: Dictionary = s.result()
    r.merge(st)
    r["max_hp"] = s.max_hp
    r["heroes"] = s.heroes.size()
    return r

# Every seed at every delay in one mode; prints C67_RUN per run and the C67_RATE line.
# Returns {runs, wins, barrages, hits}.
static func rate(hide: bool, basic := true) -> Dictionary:
    var team := Play.stage_team("pine_03")
    var mode := ("hide" if hide else "open") + ("" if basic else "_nobasic")
    var rows: Array = []
    for seen in DELAYS:
        for seed in range(1, RUN_SEEDS + 1):
            var r := play(seed, seen, hide, basic)
            rows.append(r)
            print("C67_RUN %s delay=%.2fs seed=%d outcome=%s reason=%s time=%.2fs hp=%d/%d barrages=%d barrage_hits=%d" % [
                mode, seen / 60.0, seed, r.outcome, r.reason, r.time, r.hp, r.max_hp, r.barrages, r.barrage_hits])
    var wins := rows.filter(func(x): return x.outcome == "victory")
    var casts := 0
    var hits := 0
    for x in rows:
        casts += int(x.barrages)
        hits += int(x.barrage_hits)
    var tm := 0.0
    var hp := 0.0
    for x in wins:
        tm += float(x.time)
        hp += float(x.hp) / float(x.max_hp)
    var n := maxi(1, wins.size())
    print("C67_RATE %s team=%s level=path gear=none upgrades=off clears=%d/%d avg_win_time=%.1fs avg_win_hp=%.0f%% barrages=%d hero_hits=%d hits_per_barrage=%.2f" % [
        mode, "+".join(Play.TeamRules.slots(team).filter(func(x): return x != null)), wins.size(), rows.size(),
        tm / n, 100.0 * hp / n, casts, hits, float(hits) / maxf(1.0, casts)])
    return {"runs": rows.size(), "wins": wins.size(), "barrages": casts, "hits": hits}

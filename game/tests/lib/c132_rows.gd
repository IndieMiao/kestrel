extends RefCounted
# KES-C-132 scripted runs (tests/c132_runs.gd 1-1, 1-2, 1-4; c132_boss_runs 1-3, 1-5): each stage with the
# team and levels a player has on first reaching it (tests/lib/c39_play.gd stage_team,
# tests/lib/hero_path.gd), twice per seed on the same map: with props, the looting autopilot
# (tests/lib/loot_pilot.gd: what lies within 14 tiles of walking first, then the next pack), and
# without (options.props false), the dungeon autopilot of KES-C-116. The first level-up card. Prints
# C132_RUN / C132_ROW lines for docs/plans/C-132.md (SEEDS=1,...,10 for the report). Scripted hands
# stand for no real player. KES-C-129: a stage in c116_rows A5_RETUNE (1-2: not cleared two runs in three
# without the 三选一 until A5 retunes it) checks that props do not make it harder instead.
const DungeonSim = preload("res://src/battle/dungeon_sim.gd")
const Play = preload("res://tests/lib/c39_play.gd")
const HeroPath = preload("res://tests/lib/hero_path.gd")
const LevelUp = preload("res://tests/lib/levelup.gd")
const Pilot = preload("res://tests/lib/dungeon_pilot.gd")
const Loot = preload("res://tests/lib/loot_pilot.gd")
const C116Rows = preload("res://tests/lib/c116_rows.gd")
const CAP_SEC := 600

static func one(data: Dictionary, stage: String, seed: int, props: bool) -> Dictionary:
    var s := DungeonSim.new(data, stage, {"dungeon_seed": seed, "team": Play.stage_team(stage, data),
        "heroes": HeroPath.stage_heroes(stage, data), "seed": seed, "props": props})
    while s.outcome == "" and s.tick_count < 60 * CAP_SEC:
        LevelUp.sim(s, [])
        Pilot.steer(s, Loot.goal_of(s, 9) if props else Pilot.boss_goal_of(s, 9))
        s.step()
        s.drain_events()
    var r: Dictionary = s.result()
    r["mobs"] = s.total_mobs
    r["props"] = s.props.size()
    return r

static func mean(rows: Array, f: Callable) -> float:
    if rows.is_empty():
        return 0.0
    var t := 0.0
    for r in rows:
        t += float(f.call(r))
    return t / rows.size()

static func runs(data: Dictionary, stages: Array, seeds: Array) -> Array:
    var out: Array = []
    for id in stages:
        var a: Array = []
        var b: Array = []
        for sd in seeds:
            a.append(one(data, id, sd, true))
            b.append(one(data, id, sd, false))
        var aw := a.filter(func(r): return r.outcome == "victory")
        var bw := b.filter(func(r): return r.outcome == "victory")
        var items := mean(a, func(r): return r.haul.items.size())
        var pick_gold := mean(a, func(r): return r.haul.gold)
        var extra_gold := mean(aw, func(r): return r.gold) - mean(bw, func(r): return r.gold)
        var opened := mean(a, func(r): return r.haul.opened.values().reduce(func(x, y): return x + y, 0))
        print("C132_RUN %s props wins=%d/%d items=%.2f pick_gold=%.1f wealth_bonus=%.1f coins=%.1f time=%.1fs opened=%.1f/%.1f herbs=%.2f shrines=%.2f spawned=%.2f | no props wins=%d/%d coins=%.1f time=%.1fs | extra coins a win=%+.1f" % [
            id, aw.size(), a.size(), items, pick_gold, mean(a, func(r): return r.haul.get("bonus", 0)), mean(aw, func(r): return r.gold), mean(aw, func(r): return r.time),
            opened, mean(a, func(r): return r.props), mean(a, func(r): return r.haul.herbs), mean(a, func(r): return r.haul.shrines.size()),
            mean(a, func(r): return r.haul.spawned), bw.size(), b.size(), mean(bw, func(r): return r.gold), mean(bw, func(r): return r.time), extra_gold])
        for k in range(a.size()):
            var q := {}
            for it in a[k].haul.items:
                q[int(it.q)] = int(q.get(int(it.q), 0)) + 1
            print("C132_ROW %s seed=%d props %s t=%.0f coins=%d items=%d q=%s pick_gold=%d opened=%s shrines=%s | no props %s t=%.0f coins=%d" % [id, seeds[k],
                a[k].outcome, a[k].time, a[k].gold, a[k].haul.items.size(), var_to_str(q).replace("\n", ""), a[k].haul.gold,
                var_to_str(a[k].haul.opened).replace("\n", ""), a[k].haul.shrines, b[k].outcome, b[k].time, b[k].gold])
        if C116Rows.A5_RETUNE.has(id):
            # KES-C-129: without the 三选一 the pilot does not clear this stage two runs in three until A5
            # (KES-C-133) retunes it; here the props must not make it harder than the same maps without them.
            out.append([aw.size() >= bw.size(), "%s (A5 retunes it): with props the pilot wins at least as often as without (%d/%d vs %d/%d)" % [id,
                aw.size(), a.size(), bw.size(), b.size()]])
        else:
            out.append([aw.size() * 3 >= a.size() * 2, "%s with props: the looting pilot still clears at least two runs in three (%d/%d)" % [id, aw.size(), a.size()]])
        out.append([items >= 0.75 and items <= 5.0, "%s: a run picks up 0.75..5 items on average (%.2f)" % [id, items]])
        out.append([pick_gold > 0.0, "%s: coins are picked up (%.1f)" % [id, pick_gold]])
        out.append([a.all(func(r): return r.props > 0), "%s: every map has props" % id])
    return out

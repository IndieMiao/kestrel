extends RefCounted
# KES-C-130 scripted runs with the elites (tests/c130_runs.gd 1-1, 1-2, 1-4; c130_boss_runs.gd 1-3,
# 1-5): the KES-C-116 runs' team, heroes and dungeon autopilot (tests/lib/c116_rows.gd), counting
# each affix's triggers and the heroes it hit (BattleSim.elite_log) and each elite's kill time (from
# when it first chased or was hurt). 1-1 is always won; the other win rates are printed only.
# Prints C130_RUN / C130_AFFIX / C130_KILL lines for
# docs/plans/C-130.md. Scripted hands stand for no real player.
const Rows = preload("res://tests/lib/c116_rows.gd")
const IDS := ["frenzy", "armored", "fire", "frost", "summon", "guardian"]

static func runs(data: Dictionary, stages: Array, seeds: Array) -> Array:
    var out: Array = []
    var tot := {}
    for id in IDS:
        tot[id] = {"elites": 0, "triggers": 0, "hits": 0}
    for st in stages:
        var plan: Array = data.elites.stages[st].affixes
        var rows: Array = []
        for sd in seeds:
            rows.append(Rows.dungeon(data, st, sd, true))
        var wins: Array = Rows.wins(rows)
        var secs: Array = []
        for r in rows:
            var e: Dictionary = r.elites
            for id in IDS:
                for k in ["elites", "triggers", "hits"]:
                    tot[id][k] = int(tot[id][k]) + int(e.affixes[id][k])
            for k in e.kills:
                secs.append(float(k.sec))
                print("C130_KILL %s %s %s %.1fs" % [st, k.unit, "+".join(k.affixes), float(k.sec)])
            out.append([e.elites.size() == plan.size(), "%s: %d elites on the map (%d)" % [st, plan.size(), e.elites.size()]])
            if r.outcome == "victory":
                out.append([e.kills.size() == e.elites.size(), "%s: a won run killed every elite (%d/%d)" % [st, e.kills.size(), e.elites.size()]])
            out.append([r.elite_drops.size() == e.kills.size() and int(r.elite_gold) == 15 * e.kills.size(),
                "%s: each elite killed dropped one item and 15 gold (%d drops, %d gold, %d kills)" % [st, r.elite_drops.size(), r.elite_gold, e.kills.size()]])
        # 1-1, the tutorial, is always won. The other stages' win rates are reported, not checked:
        # the chapter's difficulty with the elites is KES-C-133's (A5) to tune, and the 0.6.0
        # dungeon's own rates stay checked by tests/lib/c116_rows.gd (elites off).
        if st == "pine_01":
            out.append([wins.size() == rows.size(), "1-1: the pilot wins every run with its elite (%d/%d)" % [wins.size(), rows.size()]])
        var mean := 0.0
        for x in secs:
            mean += x
        mean = mean / maxf(1.0, secs.size())
        print("C130_RUN %s wins=%d/%d time=%.1fs elites=%d killed=%d kill_time=%.1fs (%s) elite_gold=%.1f" % [st, wins.size(), rows.size(),
            Rows.mean(wins, "time"), rows.reduce(func(a, r): return a + r.elites.elites.size(), 0), secs.size(), mean,
            "..".join(["%.1f" % secs.min(), "%.1f" % secs.max()]) if not secs.is_empty() else "-", Rows.mean(rows, "elite_gold")])
        for k in range(rows.size()):
            var r: Dictionary = rows[k]
            var parts: Array = []
            for id in IDS:
                var a: Dictionary = r.elites.affixes[id]
                if int(a.elites) > 0:
                    parts.append("%s=%d/%d" % [id, int(a.triggers), int(a.hits)])
            print("C130_ROW %s seed=%d %s t=%.0f kills=%d coins=%d elites=%s %s" % [st, seeds[k], r.outcome, r.time, r.kills, r.gold,
                ",".join(r.elites.elites.map(func(x): return "%s[%s]" % [x.unit, "+".join(x.affixes)])), " ".join(parts)])
    for id in IDS:
        print("C130_AFFIX %s elites=%d triggers=%d hits=%d" % [id, tot[id].elites, tot[id].triggers, tot[id].hits])
        if int(tot[id].elites) >= 2:
            out.append([int(tot[id].triggers) > 0, "%s: triggered in the runs (%d elites, %d triggers)" % [id, tot[id].elites, tot[id].triggers]])
    return out

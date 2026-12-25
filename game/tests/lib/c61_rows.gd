extends RefCounted
# KES-C-61 five stages, 走位 finger, fresh profile at 1 star vs every hero at 5 stars, plus the
# C-39 grown profile at 1 and 3 stars: C61_RUN lines (moved out of tests/c61_stars.gd by KES-C-101
# so 1-4 and 1-5 run in tests/c61_late_runs.gd, inside the 90 s engine test limit). Stars never
# make standing still clear. Scripted fingers do not stand for a real hand.
const Play = preload("res://tests/lib/c39_play.gd")
const HeroPath = preload("res://tests/lib/hero_path.gd")
const TeamRules = preload("res://src/meta/team_rules.gd")
const Progression = preload("res://src/meta/progression.gd")


static func mean(rows: Array, key: String) -> float:
    var xs := rows.filter(func(r): return r.outcome == "victory")
    if xs.is_empty():
        return 0.0
    var t := 0.0
    for r in xs:
        t += float(r[key]) if key != "hp_ratio" else float(r.hp) / float(r.max_hp)
    return t / xs.size()

static func wins(rows: Array) -> int:
    return rows.filter(func(r): return r.outcome == "victory").size()

# KES-C-101: opts.stars puts every fielded hero at that star on top of the levels and points a
# player has on reaching the stage (tests/lib/hero_path.gd; a star above the first is a talent
# point more too). opts.level: every hero at that level instead.
static func play(data: Dictionary, stage: String, style: String, opts: Dictionary, seeds: Array, delays: Array) -> Array:
    var o: Dictionary = opts.duplicate(true)
    if o.has("stars") and not o.has("heroes"):
        var lv: Dictionary = HeroPath.levels(data)[stage]
        if o.has("level"):
            for id in TeamRules.slots(o.get("team", Play.stage_team(stage))):
                if id != null:
                    lv[id] = int(o.level)
        var hs := {}
        for id in lv:
            hs[id] = HeroPath.loadout(data, str(id), int(lv[id]), int(o.stars.get(id, 1)))
        o["heroes"] = hs
    var out: Array = []
    for sd in seeds:
        for d in delays:
            out.append(Play.play(stage, {"style": style, "seed": sd, "seen": d, "opts": o}))
    return out

static func line(stage: String, what: String, rows: Array):
    var downs := 0
    for r in rows:
        downs += int(r.get("downs", 0))
    print("C61_RUN %s %s wins=%d/%d avg_win_time=%.1fs avg_win_hp=%.0f%% max_hp=%d downs=%d" % [stage, what, wins(rows), rows.size(),
        mean(rows, "time"), mean(rows, "hp_ratio") * 100, int(rows[0].max_hp), downs])

static func all_stars(n: int) -> Dictionary:
    var out := {}
    for id in ["bruno", "penny", "nick", "astra"]:
        out[id] = n
    return out

# The C-39 grown reference (KES-C-101: every fielded hero at level 8 with its points, Bruno in
# blue 锋刃, blue 重甲 and 线圈) at stars.
static func grown(data: Dictionary, stars: int) -> Dictionary:
    var b := {"gear": {"stock": {"edge": [0, 0, 1, 0, 0], "plate": [0, 0, 1, 0, 0], "coil": [1, 0, 0, 0, 0]},
            "worn": {"bruno": {"weapon": {"id": "edge", "q": 2}, "armor": {"id": "plate", "q": 2}, "badge": {"id": "coil", "q": 0}}}},
        "heroes": {"owned": {}}}
    var lo: Dictionary = Progression.loadout(b, data)
    lo["stars"] = all_stars(stars)
    lo["level"] = 8
    lo.erase("heroes")
    return lo

# The scripted stage runs of stages; returns [[ok, what], ...] for the caller's check().
static func runs(data: Dictionary, stages: Array, SEEDS: Array, DELAYS: Array, WIDE_SEEDS: Array, FULL_DELAYS: Array) -> Array:
    var out: Array = []
    for id in stages:
        var one := play(data, id, "active", {}, SEEDS, DELAYS)
        var five := play(data, id, "active", {"stars": all_stars(5)}, SEEDS, DELAYS)
        line(id, "fresh_1star", one)
        line(id, "fresh_5star", five)
        var still := play(data, id, "still", {"stars": all_stars(5)}, [1], [0])
        line(id, "still_5star", still)
        out.append([wins(still) == 0, "%s: 5 stars never make standing still clear" % id])
        out.append([wins(five) >= wins(one), "%s: 5 stars clear at least as often (%d vs %d)" % [id, wins(five), wins(one)]])
        out.append([int(five[0].max_hp) > int(one[0].max_hp), "%s: 5 stars bring more max HP" % id])
        if wins(one) > 0 and wins(five) > 0:
            var t1 := mean(one, "time")
            var t5 := mean(five, "time")
            if t5 > t1 + 0.5:
                # KES-C-68: a single scripted run is noisy; since the 20 s opening wait the
                # level-up picks land at other moments for a stronger team (1-5, seed 1, 0.15 s:
                # 1★ 95.0 s, 5★ 100.9 s). Decide on the wide sample (18 runs: 1-5 1★ 94.5 s,
                # 5★ 88.1 s).
                var one_w := play(data, id, "active", {}, WIDE_SEEDS, FULL_DELAYS)
                var five_w := play(data, id, "active", {"stars": all_stars(5)}, WIDE_SEEDS, FULL_DELAYS)
                line(id, "fresh_1star_wide", one_w)
                line(id, "fresh_5star_wide", five_w)
                t1 = mean(one_w, "time")
                t5 = mean(five_w, "time")
            out.append([t5 <= t1 + 0.5, "%s: 5 stars are not slower (%.1f vs %.1f)" % [id, t5, t1]])
        if id in ["pine_03", "pine_05"]:
            line(id, "grown_1star", play(data, id, "active", grown(data, 1), SEEDS, DELAYS))
            line(id, "grown_3star", play(data, id, "active", grown(data, 3), SEEDS, DELAYS))
    return out

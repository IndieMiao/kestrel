extends RefCounted
# KES-C-39 scripted comparisons on a fresh profile, moved out of tests/c39_balance.gd by KES-C-84
# so the runs are spread over three engine tests, each well inside the 90 s limit:
#   tests/c39_balance.gd  stages and flow, styles 1-1 to 1-4, growth 1-3
#   tests/c39_boss.gd     styles 1-5, growth 1-5
#   tests/c39_builds.gd   upgrade builds (1-2, 1-4) and gear (1-4, 1-3)
# Same seeds, delays, opts, printed C39_* lines and judgements as before the split. Each check
# function prints its lines and returns [[ok, what], ...] for the calling test.
const Progression = preload("res://src/meta/progression.gd")
const Gear = preload("res://src/meta/gear.gd")
const LevelUp = preload("res://tests/lib/levelup.gd")
const Play = preload("res://tests/lib/c39_play.gd")
const SEEDS := [1, 2]
const RANDOM_SEEDS := [1, 2, 3, 4, 5, 6]
const DELAYS := [0, 9, 18]          # ticks: 0, 0.15, 0.3 s
const SLOWER := 1.2                 # KES-C-101: random swiping this much slower than 走位 counts as rare
const PRESSED := 0.2                # KES-C-101: the fresh team takes at least this share of its HP in total

# ---- growth reference ----

# 成长后 reference profile (docs/plans/C-39.md). KES-C-101: the team level and the KES-C-77
# talents are gone; every fielded hero is at level 8 with the plain point path of
# tests/lib/hero_path.gd (grown_opts gives level, Play builds them). KES-C-99: the old blue 锋刃,
# 重甲 and 感应线圈 became three blue level-6 items on Bruno (1-3's cap is 6): a sword (攻击力),
# a mail (生命) and a ring (攻击速度), mid-range rolls (docs/plans/C-99.md).
static func item(t: String, level: int, q: int, base: Dictionary, affixes: Array, uid: String) -> Dictionary:
    return {"uid": uid, "type": t, "slot": "", "level": level, "q": q, "lean": "phys", "base": base, "affixes": affixes, "fixed": [],
        "name": t, "lock": false, "new": false}

static func grown_body() -> Dictionary:
    var g := Gear.fresh_gear()
    var its := [item("sword", 6, 1, {"atk": 11}, [["atk", 4]], "g1"), item("mail", 6, 1, {"armor": 11, "hp": 18}, [["hp", 12]], "g2"),
        item("ring", 6, 1, {"crit": 0.02}, [["atk_speed", 0.05]], "g3")]
    var slots := {"g1": "main", "g2": "chest", "g3": "ring"}
    g.worn = {"bruno": {}}
    for it in its:
        it.slot = slots[it.uid]
        g.items[it.uid] = it
        g.worn.bruno[it.slot] = it.uid
    g.next = 4
    var b := {"level": 8, "wallet": {"coins": 0}, "gear": g, "heroes": {"owned": {}}}
    return b

static func grown_opts(data: Dictionary) -> Dictionary:
    var lo: Dictionary = Progression.loadout(grown_body(), data)
    lo.erase("heroes")
    lo["level"] = int(grown_body().level)
    return lo

# ---- rows ----

static func rate(rows: Array) -> float:
    return float(rows.filter(func(r): return r.outcome == "victory").size()) / maxf(1.0, rows.size())

static func mean(rows: Array, key: String, wins_only := true) -> float:
    var xs := rows.filter(func(r): return not wins_only or r.outcome == "victory")
    if xs.is_empty():
        return 0.0
    var t := 0.0
    for r in xs:
        t += float(r[key]) if key != "hp_ratio" else float(r.hp) / float(r.max_hp)
    return t / xs.size()

static func runs(stage: String, style: String, opts: Dictionary, seeds: Array, delays: Array = [0], build: Array = []) -> Array:
    var out: Array = []
    for sd in seeds:
        for d in delays:
            out.append(Play.play(stage, {"style": style, "seed": sd, "seen": d, "opts": opts, "build": build}))
    return out

static func line(tag: String, stage: String, what: String, rows: Array):
    print("C39_%s %s %s wins=%d/%d avg_win_time=%.1fs avg_win_hp=%.0f%% avg_kills=%.1f boss_left=%.0f%%" % [tag, stage, what,
        rows.filter(func(r): return r.outcome == "victory").size(), rows.size(), mean(rows, "time"), mean(rows, "hp_ratio") * 100,
        mean(rows, "kills", false), mean(rows, "boss_left", false) * 100])

# Spread of a comparison: max - min of the average win time and of the average HP ratio left.
static func spread(table: Dictionary) -> Dictionary:
    var ts: Array = []
    var hs: Array = []
    for k in table:
        ts.append(mean(table[k], "time"))
        hs.append(mean(table[k], "hp_ratio"))
    return {"time": ts.max() - ts.min(), "hp": hs.max() - hs.min()}

# ---- 2. styles ----

# 原地不动 (still), 站桩 (park), 乱划 (random) and 走位 (active, reaction 0 / 0.15 / 0.3 s) on a
# fresh profile: the first three clearly below 走位. {"active": 走位 rows, "checks": [...]}.
static func styles(id: String) -> Dictionary:
    var still := runs(id, "still", {}, [1])
    var park := runs(id, "park", {}, [1])
    var rnd := runs(id, "random", {}, RANDOM_SEEDS)
    var act := runs(id, "active", {}, SEEDS, DELAYS)
    line("STYLE", id, "still", still)
    line("STYLE", id, "park", park)
    line("STYLE", id, "random", rnd)
    line("STYLE", id, "active", act)
    # KES-C-101: on 1-1 and 1-2 Bruno fights alone with his 1.2 s class swing, so the judging
    # window is 90 / 100 s (c39_play.gd JUDGE_SEC) and random swiping gets there too, much later:
    # there it counts as rare when it clears seldom or takes at least SLOWER x the walking hand's
    # time (1-1 73 vs 57 s, 1-2 83 vs 53 s, docs/plans/C-101.md).
    var slow := mean(rnd, "time") >= SLOWER * mean(act, "time") and rate(act) >= rate(rnd)
    return {"active": act, "checks": [
        [rate(still) == 0.0 and rate(park) == 0.0, "%s: standing still and parking never clear" % id],
        [rate(rnd) <= 0.34 or slow, "%s: random swiping rarely clears (%.2f, %.1f s vs %.1f s)" % [id, rate(rnd), mean(rnd, "time"), mean(act, "time")]],
        [rate(act) >= (0.5 if id == "pine_05" else 0.8), "%s: walking the squad clears (%.2f)" % [id, rate(act)]],
        [rate(act) >= rate(rnd) + 0.4 or slow, "%s: walking clearly beats random swiping (%.2f vs %.2f)" % [id, rate(act), rate(rnd)]],
    ]}

# ---- 3. builds and gear ----

static func builds(id: String) -> Array:
    var table := {}
    for name in ["first", "offense", "defense", "summon", "control"]:
        table[name] = runs(id, "active", {}, SEEDS, [9], LevelUp.BUILDS[name])
        line("BUILD", id, name, table[name])
    table["none"] = runs(id, "active", {"upgrades": false}, SEEDS, [9])
    line("BUILD", id, "none", table["none"])
    var sp := spread(table)
    return [
        [sp.time >= 4.0 or sp.hp >= 0.15, "%s: builds change time or HP (%.1f s, %.0f%%)" % [id, sp.time, sp.hp * 100]],
        [rate(table["none"]) <= rate(table["first"]), "%s: no upgrades never beats taking them" % id],
    ]

# KES-C-99: the old three-slot sets became new items on Bruno at the stage's cap level (8 for 1-4,
# 6 for 1-3): an attack set (yellow two-handed hammer and a crit ring), a guard set (mail, shield
# and helm with 生命 / 护甲) and the legend 断崖 with a ring.
static func gear_sets() -> Dictionary:
    var atk := [item("hammer", 8, 2, {"atk": 24}, [["atk", 9], ["dmg", 0.08], ["aoe", 0.12]], "a1"),
        item("ring", 8, 1, {"crit": 0.024}, [["crit", 0.03]], "a2")]
    var guard := [item("mail", 8, 1, {"armor": 14, "hp": 23}, [["hp", 14]], "d1"), item("shield", 8, 1, {"armor": 14, "hp": 18}, [["armor", 6]], "d2"),
        item("helm", 8, 1, {"armor": 9, "hp": 14}, [["hp", 14]], "d3")]
    var cliff := [item("hammer", 8, 4, {"atk": 28}, [["atk", 10], ["crit", 0.03]], "c1"), item("ring", 8, 1, {"crit": 0.024}, [["atk_speed", 0.06]], "c2")]
    cliff[0]["legend"] = "cliff"
    cliff[0]["fixed"] = [["aoe", 0.08]]
    var slots := {"hammer": "main", "ring": "ring", "mail": "chest", "shield": "off", "helm": "head"}
    for set in [atk, guard, cliff]:
        for it in set:
            it.slot = slots[it.type]
    return {"none": {}, "attack": {"gear": {"bruno": atk}}, "guard": {"gear": {"bruno": guard}}, "cliff": {"gear": {"bruno": cliff}}}

static func gear(id: String) -> Array:
    var table := {}
    var sets := gear_sets()
    for name in sets:
        table[name] = runs(id, "active", sets[name], SEEDS, [9])
        line("GEAR", id, name, table[name])
    var sp := spread(table)
    return [[sp.time >= 4.0 or sp.hp >= 0.15, "%s: gear changes time or HP (%.1f s, %.0f%%)" % [id, sp.time, sp.hp * 100]]]

# ---- 4. boss pressure and growth ----

# fresh: the 走位 rows of styles(id) on a fresh profile, played in the same test.
static func growth(data: Dictionary, id: String, fresh: Array) -> Array:
    var grown := runs(id, "active", grown_opts(data), SEEDS, DELAYS)
    line("GROWTH", id, "fresh", fresh)
    line("GROWTH", id, "grown", grown)
    var hp_f := mean(fresh, "hp_ratio")
    # KES-C-67: rocks near the fight replace the far safe circles, so the zero-delay finger no
    # longer bleeds on its way across the field during barrages: 1-3 ends at about 75% HP
    # (was 59%). Pressure is now "loses a fifth of its HP or more" (was 40%).
    # KES-C-66: a fresh profile reacting in 0.5 s is checked in tests/c66_no_limit.gd as well.
    # KES-C-101: Penny the priest heals, so the HP left at the end no longer shows the pressure
    # (1-3 fresh ends at 84% after taking 45% in total); the damage taken in total counts too.
    var taken_f := mean(fresh.map(func(r): return {"x": float(r.taken) / float(r.max_hp)}), "x", false)
    return [
        [rate(fresh) < 1.0 or hp_f <= 0.8 or taken_f >= PRESSED, "%s: the boss presses a fresh profile (wins %.2f, HP %.0f%%, taken %.0f%%)" % [id, rate(fresh), hp_f * 100, taken_f * 100]],
        [rate(grown) >= 0.83, "%s: the grown profile clears it (%.2f)" % [id, rate(grown)]],
        [rate(grown) >= rate(fresh) and mean(grown, "time") < mean(fresh, "time"), "%s: growth clears more and faster" % id],
    ]

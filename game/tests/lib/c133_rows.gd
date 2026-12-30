extends RefCounted
# KES-C-133 (A5) scripted runs of the chapter as shipped: elites, the new enemies, props and shrines, no
# 三选一; the team and heroes a player has on first reaching each stage (tests/lib/c39_play.gd
# stage_team, tests/lib/hero_path.gd). Two fingers, same walk (tests/lib/loot_pilot.gd: what lies on
# the way first, then the nearest pack, the arena last):
#   active 走位: the looting pilot as it is: once a red warning is 9 ticks old (reaction) and covers a
#          hero's foot, it drags the rally point well past the leash away from it, so the hero comes
#          back out of the red (tests/lib/dungeon_pilot.gd evade, KES-C-133); the boss fight:
#          tests/lib/boss_finger.gd, reaction 9 ticks.
#   still  原地: never steps out of a red warning; it walks to the next pack or prop only when nothing is in
#          the fight and stands while it fights (the boss: walks under it and stands).
# Per run: outcome, time, the team's HP left, the first red warning that covered a hero (seconds,
# enemy), the damage taken from red warnings and from normal attacks. Scripted hands stand for no real player.
const DungeonSim = preload("res://src/battle/dungeon_sim.gd")
const DungeonGen = preload("res://src/battle/dungeon_gen.gd")
const Play = preload("res://tests/lib/c39_play.gd")
const HeroPath = preload("res://tests/lib/hero_path.gd")
const LevelUp = preload("res://tests/lib/levelup.gd")
const Pilot = preload("res://tests/lib/dungeon_pilot.gd")
const Loot = preload("res://tests/lib/loot_pilot.gd")
const BattleSim = preload("res://src/battle/battle_sim.gd")
const SEEN := 9
const EARLY_SEC := 15.0
const PINE := ["pine_01", "pine_02", "pine_03", "pine_04", "pine_05"]
const FINGERS := ["active", "still"]
const CAP_SEC := 600

static func sim_of(data: Dictionary, stage: String, seed: int):
    return DungeonSim.new(data, stage, {"dungeon_seed": seed, "team": Play.stage_team(stage, data),
        "heroes": HeroPath.stage_heroes(stage, data), "seed": seed})

static func goal(s, finger: String):
    return Loot.goal_of(s, SEEN, Loot.REACH_TILES, finger != "still")

# The units whose red warning covers a living hero's foot this tick.
static func danger(s) -> Array:
    var out: Array = []
    for w in s.warnings():
        if str(w.get("shape", "")) == "spawn":
            continue
        for h in s.living():
            if BattleSim.in_danger(w, h.p) and not out.has(str(w.get("unit", ""))):
                out.append(str(w.get("unit", "")))
    return out

static func one(data: Dictionary, stage: String, seed: int, finger: String) -> Dictionary:
    var s = sim_of(data, stage, seed)
    var first := -1.0
    var first_unit := ""
    var first_by := {}
    var tell_dmg := 0
    var basic_dmg := 0
    var by_unit := {}
    var lit := -1.0
    var low := 1.0
    while s.outcome == "" and s.tick_count < 60 * CAP_SEC:
        LevelUp.sim(s, [])
        Pilot.steer(s, goal(s, finger))
        s.step()
        low = minf(low, float(s.team_hp) / maxf(1.0, float(s.max_hp)))
        if lit < 0.0 and s.warnings().any(func(w): return str(w.get("unit", "")) == "bomber"):
            lit = float(s.fight_ticks()) / s.hz
        for u in danger(s):
            if not first_by.has(u):
                first_by[u] = snappedf(float(s.fight_ticks()) / s.hz, 0.1)
                if first < 0.0:
                    first = float(first_by[u])
                    first_unit = u
        for e in s.drain_events():
            if e.type != "team_damage":
                continue
            var n := int(e.damage) + int(e.absorbed)
            if e.has("basic"):
                basic_dmg += n
            else:
                tell_dmg += n
                by_unit[str(e.unit)] = int(by_unit.get(str(e.unit), 0)) + n
    var r: Dictionary = s.result()
    r["mobs"] = s.total_mobs
    r["finger"] = finger
    r["seed"] = seed
    r["hp_pct"] = float(r.hp) / maxf(1.0, float(r.max_hp))
    r["first_danger"] = first
    r["first_unit"] = first_unit
    r["tell_dmg"] = tell_dmg
    r["basic_dmg"] = basic_dmg
    r["tell_by_unit"] = by_unit
    r["first_by"] = first_by
    r["bomber_at"] = float(first_by.get("bomber", -1.0))
    r["bomber_lit"] = lit
    r["low"] = low
    r["tell_pm"] = float(tell_dmg) / maxf(1.0, float(r.max_hp)) / maxf(1.0 / 60.0, float(r.time) / 60.0)
    r["first_room"] = first_room(s.map)
    return r

# The units of the pack room nearest the start (by walk), sorted.
static func first_room(m: Dictionary) -> Array:
    var best := 1 << 30
    var room := -1
    for p in m.packs:
        var t := DungeonGen.tile_of(m, p.center)
        var d: int = m.walk[t.y * m.cols + t.x]
        if d >= 0 and d < best:
            best = d
            room = int(p.room)
    var out: Array = []
    for p in m.packs:
        if int(p.room) == room:
            for u in p.units:
                out.append(str(u[0]))
    out.sort()
    return out

static func wins(rows: Array) -> Array:
    return rows.filter(func(r): return r.outcome == "victory")

static func mean(rows: Array, key: String) -> float:
    if rows.is_empty():
        return 0.0
    var t := 0.0
    for r in rows:
        t += float(r[key])
    return t / rows.size()

# {stage: {finger: rows}} for stages x seeds x fingers; prints C133_ROW / C133_RUN lines.
static func runs(data: Dictionary, stages: Array, seeds: Array, fingers: Array = FINGERS) -> Dictionary:
    var out := {}
    for st in stages:
        out[st] = {}
        for f in fingers:
            var rows: Array = []
            for sd in seeds:
                var r := one(data, st, sd, f)
                rows.append(r)
                print("C133_ROW %s %s seed=%d %s t=%.0f hp=%d/%d (%.0f%%) low=%.0f%% kills=%d/%d downs=%d first_danger=%s(%s) bomber=%s lit=%s tell_dmg=%d basic_dmg=%d by=%s room1=%s" % [st, f, sd,
                    r.outcome, r.time, r.hp, r.max_hp, r.hp_pct * 100.0, r.low * 100.0, r.kills, r.mobs, r.downs,
                    ("%.1fs" % r.first_danger) if r.first_danger >= 0.0 else "-", r.first_unit,
                    ("%.1fs" % r.bomber_at) if r.bomber_at >= 0.0 else "-", ("%.1fs" % r.bomber_lit) if r.bomber_lit >= 0.0 else "-", r.tell_dmg, r.basic_dmg,
                    var_to_str(r.tell_by_unit).replace("\n", "").replace(" ", ""), ",".join(r.first_room)])
            var w := wins(rows)
            var fd := rows.filter(func(r): return r.first_danger >= 0.0)
            var early := rows.filter(func(r): return r.bomber_at >= 0.0 and r.bomber_at <= EARLY_SEC).size()
            print("C133_RUN %s %s wins=%d/%d hp_left=%.1f%% low=%.0f%% tell/min=%.0f%% time=%.1fs first_danger=%.1fs (in %d runs) bomber_on_hero<=15s=%d/%d tell_dmg=%.0f basic_dmg=%.0f" % [st, f, w.size(), rows.size(),
                mean(w, "hp_pct") * 100.0, mean(w, "low") * 100.0, mean(rows, "tell_pm") * 100.0, mean(w, "time"), mean(fd, "first_danger"), fd.size(), early, rows.size(), mean(rows, "tell_dmg"), mean(rows, "basic_dmg")])
            out[st][f] = rows
    return out

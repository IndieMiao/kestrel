extends RefCounted
# KES-C-142 (B6 噩梦) scripted runs on a real profile body, for the difficulty table of
# docs/plans/C-142.md (design KES-C-134 v2 section 8 难度目标): the 走位 finger of KES-C-133
# (tests/lib/c133_rows.gd "active": the looting autopilot that steps out of red warnings 9 ticks after
# they show, tests/lib/boss_finger.gd in the boss fight; no 三选一 on the chapter stages) plays
# every run as the game would book it: Profile.settle with the run's result (coins, hero XP with the
# catch-up, the chest, the elites' and the ground's items, gifts and slots), then after every run the
# player's routine: the free talent points spent along tests/lib/hero_path.gd PATH and 全队换装
# (GearScore.team_equip, KES-C-137) on the team.
#   chapter(): a new profile plays 1-1 .. 1-5 until each is won (a loss is booked too and the next
#              seed tried), so it holds what a player has on reaching 噩梦 (the opening).
#   farm():    from a body, n runs of the given stages in turn (噩梦 1-1, 1-2), each booked.
#   trial():   seeds x one stage from a body, nothing booked (the table's runs).
# Scripted hands stand for no real player (they step out of red circles better than people do).
const DungeonSim = preload("res://src/battle/dungeon_sim.gd")
const Profile = preload("res://src/meta/profile.gd")
const Progression = preload("res://src/meta/progression.gd")
const Heroes = preload("res://src/meta/heroes.gd")
const GearScore = preload("res://src/meta/gear_score.gd")
const TeamRules = preload("res://src/meta/team_rules.gd")
const SaveStore = preload("res://src/meta/save_store.gd")
const HeroPath = preload("res://tests/lib/hero_path.gd")
const LevelUp = preload("res://tests/lib/levelup.gd")
const Pilot = preload("res://tests/lib/dungeon_pilot.gd")
const Loot = preload("res://tests/lib/loot_pilot.gd")
const PINE := ["pine_01", "pine_02", "pine_03", "pine_04", "pine_05"]
const NM := ["pine_01_nm", "pine_02_nm", "pine_03_nm", "pine_04_nm", "pine_05_nm"]
const FARM := ["pine_01_nm", "pine_02_nm"]
const SEEN := 9
const CAP_SEC := 600
const MAX_TRIES := 8

static var _cfg := {}
static var _req := 0

static func save_cfg() -> Dictionary:
    if _cfg.is_empty():
        _cfg = SaveStore.load_config()
    return _cfg

# The sim of one run of stage from body b (its team, loadout, talents and gear) on map seed.
static func sim_of(data: Dictionary, b: Dictionary, stage: String, seed: int):
    var opts: Dictionary = Progression.loadout(b, data)
    opts.merge({"dungeon_seed": seed, "team": b.team, "seed": seed, "first_clear": not Profile.first_done(b, stage),
        "hero_xp": true}, true)
    return DungeonSim.new(data, stage, opts)

# Plays one run with the 走位 finger to its end (or CAP_SEC); returns the sim.
# The damage the team took, by unit ("ogre" the boss; normal attacks under "<unit>:basic"), is kept on
# the sim's meta "c142_dmg".
static func play(s):
    var dmg := {}
    while s.outcome == "" and s.tick_count < 60 * CAP_SEC:
        LevelUp.sim(s, [])
        Pilot.steer(s, Loot.goal_of(s, SEEN, Loot.REACH_TILES, true))
        s.step()
        for e in s.drain_events():
            if e.type == "team_damage":
                var k := str(e.get("unit", "?")) + (":basic" if e.has("basic") else "")
                dmg[k] = int(dmg.get(k, 0)) + int(e.damage) + int(e.absorbed)
    if s.outcome == "":
        s.quit_battle()
    s.set_meta("c142_dmg", dmg)
    return s

# The routine after a booked run: every owned hero's free points along PATH, then 全队换装.
static func tend(data: Dictionary, b: Dictionary) -> Dictionary:
    for id in b.heroes.owned:
        var hero := str(id)
        if not HeroPath.PATH.has(Heroes.class_id(data, hero)):
            continue
        for node in HeroPath.PATH[Heroes.class_id(data, hero)]:
            if Heroes.points_free(Heroes.entry(b, hero, data), data, hero) <= 0:
                break
            _req += 1
            var r := Heroes.invest(b, "c142:%d" % _req, hero, str(node), data)
            if r.ok:
                b = r.body
    var t := GearScore.team_equip(b, TeamRules.slots(b.team).filter(func(x): return x != null), data)
    return t.body if t.ok else b

# Books one run of stage on seed into b; returns {body, row}.
static func book(data: Dictionary, b: Dictionary, stage: String, seed: int) -> Dictionary:
    var s = play(sim_of(data, b, stage, seed))
    var r: Dictionary = s.result()
    var c := str(s.stage.get("reward", ""))
    _req += 1
    var st := Profile.settle(b, "c142-run-%d" % _req, r, c, save_cfg(), data)
    var n: Dictionary = tend(data, st.body)
    return {"body": n, "row": row_of(s, r, stage, seed, st.receipt)}

static func row_of(s, r: Dictionary, stage: String, seed: int, receipt := {}) -> Dictionary:
    var items: Array = receipt.get("drops", []) + receipt.get("finds", [])
    return {"stage": stage, "seed": seed, "outcome": str(r.outcome), "time": float(r.time), "hp": int(r.hp),
        "max_hp": int(r.max_hp), "hp_pct": float(r.hp) / maxf(1.0, float(r.max_hp)), "kills": int(r.kills),
        "mobs": int(s.total_mobs), "downs": int(r.get("downs", 0)), "elites": s.elite_log.elites.size(),
        "coins": int(receipt.get("coins", 0)), "items": items.size(), "dmg": s.get_meta("c142_dmg", {}),
        "quals": items.map(func(x): return int(x.get("item", x).get("q", x.get("q", -1))))}

# A new profile through the normal chapter: each stage until won (at most MAX_TRIES runs), seeds from seed0.
# profile_id seeds every chest and drop roll of the profile (Gear: profile_id and run_id): another one is another
# player's luck with the same fights.
static func chapter(data: Dictionary, seed0 := 1, log_rows := true, profile_id := "p-c142") -> Dictionary:
    var b := Profile.fresh(data, save_cfg(), profile_id)
    b = tend(data, b)
    var rows: Array = []
    var sd := seed0
    for st in PINE:
        for k in range(MAX_TRIES):
            var x := book(data, b, st, sd)
            sd += 1
            b = x.body
            rows.append(x.row)
            if log_rows:
                print_row("C142_PATH", x.row, b, data)
            if x.row.outcome == "victory":
                break
    return {"body": b, "rows": rows, "next_seed": sd}

# n runs of stages in turn from b, each booked; returns {body, rows}.
static func farm(data: Dictionary, b: Dictionary, n: int, stages: Array = FARM, seed0 := 1001, log_rows := true) -> Dictionary:
    var rows: Array = []
    for i in range(n):
        var st := str(stages[i % stages.size()])
        var x := book(data, b, st, seed0 + i)
        b = x.body
        rows.append(x.row)
        if log_rows:
            print_row("C142_FARM", x.row, b, data)
    return {"body": b, "rows": rows}

# Seeds x stage from b, nothing booked.
static func trial(data: Dictionary, b: Dictionary, stage: String, seeds: Array, tag := "C142_ROW") -> Array:
    var rows: Array = []
    for sd in seeds:
        var s = play(sim_of(data, b, stage, int(sd)))
        var r := row_of(s, s.result(), stage, int(sd))
        rows.append(r)
        if tag != "":
            print_row(tag, r, b, data)
    var w := rows.filter(func(x): return x.outcome == "victory")
    if tag != "":
        print("%s_SUM %s wins=%d/%d hp_left=%.0f%% time=%.0fs kills=%.0f mobs=%.0f" % [tag, stage, w.size(), rows.size(),
            mean(w, "hp_pct") * 100.0, mean(w, "time"), mean(rows, "kills"), mean(rows, "mobs")])
    return rows

static func mean(rows: Array, key: String) -> float:
    if rows.is_empty():
        return 0.0
    var t := 0.0
    for r in rows:
        t += float(r[key])
    return t / rows.size()

# The team as a short text: "bruno 9 (score) ...", for the logs.
static func team_text(b: Dictionary, data: Dictionary) -> String:
    var parts: Array = []
    for id in TeamRules.slots(b.team):
        if id == null:
            continue
        var worn: Dictionary = GearScore.worn_map(b, str(id))
        parts.append("%s L%d g%d" % [str(id), Heroes.level(b, str(id), data), worn.size()])
    return ",".join(parts)

static func print_row(tag: String, r: Dictionary, b: Dictionary, data: Dictionary):
    print("%s %s seed=%d %s t=%.0f hp=%d/%d (%.0f%%) kills=%d/%d downs=%d elites=%d coins=%d items=%d q=%s team=%s dmg=%s" % [tag,
        r.stage, r.seed, r.outcome, r.time, r.hp, r.max_hp, r.hp_pct * 100.0, r.kills, r.mobs, r.downs, r.elites,
        r.coins, r.items, str(r.quals).replace(" ", ""), team_text(b, data), JSON.stringify(r.dmg)])

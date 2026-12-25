extends RefCounted
# KES-C-39 scripted players for the five-stage balance runs (tests/c39_balance.gd). Each
# style decides from the visible state once per tick; none of them stands for a real hand.
#   still   原地不动: no input at all (the squad stays at the start).
#   park    站桩: walk to the middle of the field once, then lift the finger for good.
#   random  乱划: a new random spot on the field every 0.4-0.9 s (seeded), no dodging.
#   active  走位: tests/lib/scripted_finger.gd (dodge red telegraphs after `seen` ticks,
#           walk at the nearest enemy; against a boss kit tests/lib/boss_finger.gd).
#   casual  普通走位 (KES-C-45): every 0.6-1.2 s (seeded) drag to the enemy nearest the rally
#           point, never dodging; a slow, plain hand that has learned "go to the enemies".
# Level-up offers are taken with tests/lib/levelup.gd and a build's preference list.
# KES-C-101: without opts.heroes each fielded hero has the level and skills a player has there
# (tests/lib/hero_path.gd), opts.level puts them all at that level.
# KES-C-47: without opts.team a run fields the team a player has on reaching the stage
# (stage_team): the slots the stages before it open (team.json slot_unlock), filled from
# follow.json's team in order. 1-1 and 1-2 are played by Bruno alone.
const BattleSim = preload("res://src/battle/battle_sim.gd")
const Content = preload("res://src/battle/battle_content.gd")
const TeamRules = preload("res://src/meta/team_rules.gd")
const Finger = preload("res://tests/lib/scripted_finger.gd")
const LevelUp = preload("res://tests/lib/levelup.gd")
const HeroPath = preload("res://tests/lib/hero_path.gd")
const MAX_TICKS := 9000
# KES-C-66: the game has no time limit any more. For the balance judgements a scripted run
# still gets a window: the time limit each stage had before KES-C-66. A run not done inside
# it ends unfinished (outcome ""), which the balance tests count as not cleared. o.cap_sec
# overrides it (0: up to MAX_TICKS).
# KES-C-101: 1-1 gets 90 s and 1-2 100 s: Bruno alone swings his class attack every 1.2 s (design
# KES-C-94), so 30 / 40 kills take a scripted hand about a minute or more (docs/plans/C-101.md).
const JUDGE_SEC := {"pine_01": 90, "pine_02": 100, "pine_03": 110, "pine_04": 80, "pine_05": 125}
const PARK := Vector2(360, 690)

# Plays one run to its end. o: {style, seed (finger and sim), seen (ticks), build (prefs),
# opts (BattleSim options: gear, gear_q, talents, level, upgrades...), cap_sec (judging window),
# setup (Callable run on the new sim), content (optional Content.load_all() dictionary, e.g.
# with other upgrades.json numbers)}.
# KES-C-68: the result also carries first_up_tick / first_up_kills (-1 when no level-up
# opened) and levelups (offers opened).
static func play(stage: String, o: Dictionary) -> Dictionary:
    var opts: Dictionary = o.get("opts", {}).duplicate(true)
    opts["seed"] = int(o.get("seed", 1))
    if not opts.has("team"):
        opts["team"] = stage_team(stage)
    if not opts.has("heroes"):
        # KES-C-101: the heroes a player has on first reaching the stage (tests/lib/hero_path.gd:
        # each one's level from first clears, the plain point path); with opts.level every fielded
        # hero at that level instead (the old "grown profile" reference runs).
        var d: Dictionary = o.get("content", {}) if not o.get("content", {}).is_empty() else HeroPath.data()
        if opts.has("level"):
            var hs := {}
            for id in TeamRules.slots(opts.team):
                if id != null:
                    hs[id] = HeroPath.loadout(d, str(id), int(opts.level))
            opts["heroes"] = hs
        else:
            opts["heroes"] = HeroPath.stage_heroes(stage, d)
    var s = BattleSim.new(o.get("content", {}), stage, opts)
    if o.has("setup"):
        o.setup.call(s)    # test hook on the fresh sim (e.g. KES-C-66 haste off for a comparison)
    var rng := RandomNumberGenerator.new()
    rng.seed = hash("c39:%s:%d" % [stage, int(o.get("seed", 1))])
    var style := str(o.get("style", "active"))
    var prefs: Array = o.get("build", [])
    var seen := int(o.get("seen", 0))
    var next_swipe := 0
    var hits := 0
    var taken := 0
    var taken_basic := 0
    var first_up := -1
    var first_kills := -1
    var levelups := 0
    var cap_sec := float(o.get("cap_sec", JUDGE_SEC.get(stage, 0)))
    var cap := mini(MAX_TICKS, roundi(cap_sec * 60)) if cap_sec > 0 else MAX_TICKS
    while s.outcome == "" and s.tick_count < cap:
        LevelUp.sim(s, prefs)
        match style:
            "active":
                Finger.active(s, false, seen)
            "park":
                if s.tick_count == 0:
                    s.set_goal(PARK)
                elif s.center.distance_to(PARK) < 2.0:
                    s.release()
            "casual":
                if s.tick_count >= next_swipe:
                    var best = null
                    var bd := INF
                    for m in s.mobs:
                        if m.hp > 0 and m.p.distance_to(s.center) < bd:
                            best = m
                            bd = m.p.distance_to(s.center)
                    if best != null:
                        s.set_goal(best.p + (s.center - best.p).normalized() * 60)
                    next_swipe = s.tick_count + rng.randi_range(36, 72)
            "random":
                if s.tick_count >= next_swipe:
                    s.set_goal(Vector2(rng.randf_range(130, 590), rng.randf_range(250, 1250)))
                    next_swipe = s.tick_count + rng.randi_range(24, 54)
        s.step()
        for e in s.drain_events():
            if e.type == "level_up":
                levelups += 1
                if first_up < 0:
                    first_up = s.tick_count
                    first_kills = s.kills
            if e.type == "team_damage":
                hits += 1
                taken += int(e.damage) + int(e.get("absorbed", 0))
                if e.has("basic"):
                    taken_basic += int(e.damage) + int(e.get("absorbed", 0))    # KES-C-90 enemy normal attacks
    var r: Dictionary = s.result()
    r["max_hp"] = s.max_hp
    r["hits"] = hits
    r["taken"] = taken
    r["taken_basic"] = taken_basic
    r["first_up_tick"] = first_up
    r["first_up_kills"] = first_kills
    r["levelups"] = levelups
    r["boss_left"] = 0.0
    if s.boss_id >= 0:
        var b = s.find_mob(s.boss_id)
        r["boss_left"] = 0.0 if b == null or s.boss_dead else float(b.hp) / float(b.max_hp)
    return r

static var _data := {}

# The team on first reaching stage: slots opened by the stages before it in battle.json order.
static func stage_team(stage: String, data: Dictionary = {}) -> Dictionary:
    if data.is_empty():
        if _data.is_empty():
            _data = Content.load_all()
        data = _data
    var order: Array = data.battle.stages.map(func(x): return str(x.id))
    var at := order.find(stage)
    var n := TeamRules.open_count(data, func(id): return order.find(id) >= 0 and order.find(id) < at)
    return TeamRules.fit(data.follow.team, n)

static func team_size(team: Dictionary) -> int:
    return TeamRules.slots(team).filter(func(x): return x != null).size()

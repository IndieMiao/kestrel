extends SceneTree
# KES-C-141 the second batch of legends, the priest set and each stage's preferred legends (design KES-C-134
# v2 section 7, L-A; the owner picked A in Q-193; values in docs/plans/C-141.md):
#   - the table: nine legends (the first three as before), the six new ones on their slots with their
#     fixed stats and their rule; three sets (林泉圣咏 the third, its 2 and 4 piece bonus); every stage
#     prefers two legends, all nine somewhere; the six new ones drop from the chests and the props;
#   - one battle test per new rule on a real BattleSim / DungeonSim: 裂地战靴 (a whirlwind of 50 % where a
#     real charge ends), 陨星法杖 (3 s of burning ground after a real meteor, a fire hit every 0.5 s that
#     burns again), 寒渊指环 (a frost nova on an elite or the boss halves what is left of its cooldown, on
#     a common enemy not), 荆棘冠冕 (thorns bounce once more at 60 %, after the skill's own bounces),
#     寻宝者之戒 (a prop drops once more with its chance on its own stream, the first drop unchanged,
#     nothing climbs out of it; the coins picked up +40 % on top of 拾取金币's cap), 神龛行者 (a shrine's
#     boon 30 -> 45 s, the team healed 20 % of max HP when it is used);
#   - 林泉圣咏: 2 pieces 治疗效果 +15 %, 4 pieces a heal crit's overflow becomes a shield (at most 15 % of
#     the target's max HP, 4 s, one per target that tops up), no crit / no overflow / 2 pieces none;
#   - preferred legends: an orange of a stage is one of its two preferred ones 6 / 13 of the time (x3,
#     else 2 / 9); the qualities rolled (so the orange rate) are the same with or without the lists;
#   - 装备分 (KES-C-137): each new rule is worth 0.08 to a hero with a skill of its school (the two
#     harvest legends 0), against a hero without one;
#   - the item detail shows each new legend's text and the set's bonuses, drawn by the game's view with
#     no text under 24 px;
#   - a real 0.6.0 save (tests/fixtures/c122_profile_060.sav) opens without a notice, the new legends and
#     set pieces are booked on it and are there after a restart; the old ones untouched.
#   godot --headless --path game --script res://tests/c141_legends.gd
const Showcase = preload("res://src/meta/showcase.gd")
const Content = preload("res://src/battle/battle_content.gd")
const BattleSim = preload("res://src/battle/battle_sim.gd")
const DungeonSim = preload("res://src/battle/dungeon_sim.gd")
const DungeonLoot = preload("res://src/battle/dungeon_loot.gd")
const HeroSkills = preload("res://src/battle/hero_skills.gd")
const Combat = preload("res://src/battle/combat.gd")
const Gear = preload("res://src/meta/gear.gd")
const GearScore = preload("res://src/meta/gear_score.gd")
const Heroes = preload("res://src/meta/heroes.gd")
const Profile = preload("res://src/meta/profile.gd")
const SaveStore = preload("res://src/meta/save_store.gd")
const BattleFlow = preload("res://src/ui/battle_flow.gd")
const Unlocks = preload("res://src/meta/unlocks.gd")
const HeroPath = preload("res://tests/lib/hero_path.gd")
const Slots = preload("res://tests/lib/slots.gd")
const UiProbe = preload("res://tests/lib/ui_probe.gd")
const WaveContent = preload("res://tests/lib/wave_content.gd")
const EnemyRows = preload("res://tests/lib/enemy_rows.gd")
const ROOT := "user://c141"
const SETTINGS := "user://c141/settings.cfg"
const TEAM := {"lead": "bruno", "aids": ["nick", "penny"]}
const OLD := ["ember_heart", "cliff", "dawn_beads"]
const NEW := ["rift_boots", "meteor_staff", "abyss_ring", "thorn_crown", "seeker_ring", "shrine_walker"]
const NEVER := 1 << 30
const BIG := 100000
var failures := 0
var checks := 0
var data: Dictionary

func check(ok: bool, what: String):
    checks += 1
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    Showcase.off = true
    run.call_deferred()

func run():
    Unlocks.all_open = true
    data = Content.load_all()
    wipe(ROOT)
    DirAccess.make_dir_recursive_absolute(ROOT)
    test_table()
    test_drops()
    test_rift()
    test_meteor_staff()
    test_abyss()
    test_thorn_crown()
    test_grove()
    test_seeker()
    test_shrine_walker()
    test_prefer()
    test_score()
    test_detail()
    await test_screen()
    test_save_060()
    Unlocks.all_open = false
    wipe(ROOT)
    print("C141_LEGENDS failures=%d checks=%d" % [failures, checks])
    quit(1 if failures > 0 else 0)

func wipe(dir: String):
    var d := DirAccess.open(dir)
    if d == null:
        return
    for sub in d.get_directories():
        wipe(dir.path_join(sub))
    for fn in d.get_files():
        d.remove(fn)
    DirAccess.remove_absolute(dir)

func near(a: float, b: float, eps := 0.0001) -> bool:
    return absf(a - b) <= eps

func rng_of(seed: int) -> RandomNumberGenerator:
    var r := RandomNumberGenerator.new()
    r.seed = seed
    return r

# A hand-made legend (no random affixes) and set piece, as c99_gear makes them.
func legend(lid: String, c: Dictionary = {}) -> Dictionary:
    var g: Dictionary = (c if not c.is_empty() else data).gear
    var lg: Dictionary = g.legends[lid]
    var td: Dictionary = g.types[str(lg.type)]
    return {"type": str(lg.type), "slot": str(td.slot), "level": 10, "q": Gear.ORANGE, "lean": str(lg.lean) if str(lg.lean) != "" else "phys",
        "base": {}, "affixes": [], "fixed": [], "name": str(lg.name), "lock": false, "new": true, "legend": lid}

func set_piece(sid: String, part: int) -> Dictionary:
    var pt: Dictionary = data.gear.sets[sid].parts[part]
    var td: Dictionary = data.gear.types[str(pt.type)]
    return {"type": str(pt.type), "slot": str(td.slot), "level": 10, "q": Gear.GREEN, "lean": "spell", "base": {}, "affixes": [],
        "fixed": [[str(pt.fixed), 0.0]], "name": str(pt.name), "lock": false, "new": true, "set": sid, "part": part}

# ---- a bare wave sim (c99_gear's): enemies stand still and never attack ----

func test_content() -> Dictionary:
    var c: Dictionary = WaveContent.load_all().duplicate(true)
    for id in c.battle.units:
        c.battle.units[id].speed = 0
        EnemyRows.set_cd(c, id, 999)
    return c

func team(a, b = null, d = null) -> Dictionary:
    return {"lead": a, "aids": [b, d]}

func lo(c: Dictionary, hero: String, lvl: int, skills: Dictionary, slots: Array) -> Dictionary:
    var nodes := {}
    for sk in skills:
        nodes[Heroes.skill_node(c, hero, sk)] = int(skills[sk])
    var s := slots.duplicate()
    while s.size() < 3:
        s.append(null)
    return {"level": lvl, "stars": 1, "nodes": nodes, "slots": s}

func bare(c: Dictionary, t: Dictionary, heroes := {}, gear := {}):
    var s = BattleSim.new(c, "pine_01", {"team": t, "heroes": heroes, "seed": 7, "kit": gear})
    for w in s.waves:
        w.spawned = true
        w.cleared = true
    s.waves.append({"index": s.waves.size(), "at_tick": 0, "units": {}, "pattern": "lanes", "spawned": true,
        "alive": 0, "cleared": false, "has_guard": false})
    s.barrels = []
    s.choice = "test"
    return s

func add(s, uid: String, p: Vector2, hp := BIG) -> Dictionary:
    var m: Dictionary = s._make_enemy(uid, p, s.waves.size() - 1)
    m.hp = hp
    m.max_hp = hp
    m.cd = NEVER
    m.bcd = NEVER
    s.mobs.append(m)
    s.waves[-1].alive += 1
    return m

func steps(s, n: int) -> Array:
    var out: Array = []
    for i in range(n):
        s.step()
        out.append_array(s.drain_events())
    return out

func of(events: Array, type: String, key := "", value = null) -> Array:
    return events.filter(func(e): return e.type == type and (key == "" or e.get(key) == value))

func quiet(s):
    for h in s.heroes:
        h.stats.range = 9999.0
        h.cd = NEVER
        h.combat.stats.crit = 0.0

func place(s, at: Vector2):
    s.center = at
    s.goal = at
    for h in s.heroes:
        h.p = at
        h.stats.offset = [0, 0]

# ---- a dungeon run (c138_affixes'): tick 1 done, the packs stand, the elites are promoted ----

func dsim(stage: String, seed := 1, opts := {}, c: Dictionary = {}) -> DungeonSim:
    var cc: Dictionary = c if not c.is_empty() else data
    var o := {"dungeon_seed": seed, "team": TEAM, "heroes": HeroPath.stage_heroes(stage, cc), "seed": seed}
    o.merge(opts, true)
    var s := DungeonSim.new(cc, stage, o)
    s.step()
    return s

# ---- the table ----

func test_table():
    var g: Dictionary = data.gear
    check(Array(g.legends.keys()) == OLD + NEW, "nine legends, the six new ones after the first three: %s" % [g.legends.keys()])
    var want := {"rift_boots": ["裂地战靴", "feet", "phys", "hp", "rift"], "meteor_staff": ["陨星法杖", "main", "spell", "spell_fire", "meteor_ground"],
        "abyss_ring": ["寒渊指环", "ring", "spell", "spell_frost", "abyss"], "thorn_crown": ["荆棘冠冕", "head", "spell", "spell_nature", "thorn_crown"],
        "seeker_ring": ["寻宝者之戒", "ring", "", "crit", "seeker"], "shrine_walker": ["神龛行者", "neck", "", "hp", "shrine_walker"]}
    for lid in NEW:
        var lg: Dictionary = g.legends[lid]
        var got := [str(lg.name), str(g.types[str(lg.type)].slot), str(lg.lean), str(lg.fixed[0].affix), str(lg.rules.keys()[0])]
        check(got == want[lid] and str(lg.text) != "", "%s: %s" % [lid, got])
    check(Gear.two_hand(data, {"type": g.legends.meteor_staff.type}), "陨星法杖 is two-handed (a staff)")
    # The class coverage the design asks for: warrior 1, mage 2, priest 1, two for anyone.
    check(g.legends.thorn_crown.type == "hood" and g.legends.rift_boots.lean == "phys", "荆棘冠冕 a hood (priest), 裂地战靴 physical")
    check(Array(g.sets.keys()) == ["frost_rite", "pine_watch", "grove_chant"], "three sets: %s" % [g.sets.keys()])
    var gc: Dictionary = g.sets.grove_chant
    check(gc.name == "林泉圣咏" and gc.lean == "spell" and gc.parts.map(func(p): return str(p.type)) == ["hood", "mantle", "robe", "focus"],
        "林泉圣咏: hood, mantle, robe, focus")
    check(gc.bonus["2"].stats == {"heal_bonus": 0.15} and gc.bonus["4"].rules == {"grove": {"cap": 0.15, "sec": 4.0}}, "林泉圣咏 2 / 4 pieces")
    var all := {}
    for st in g.stages:
        var L := Gear.stage_legends(data, st)
        check(L.size() == 2 and L.all(func(x): return g.legends.has(x)), "%s prefers two known legends: %s" % [st, L])
        for x in L:
            all[x] = true
    check(all.size() == 9, "every legend is preferred somewhere: %s" % [all.keys()])
    check(Gear.stage_legends(data, "pine_03") == ["cliff", "rift_boots"], "1-3 (a boss stage) prefers 断崖 and 裂地战靴")
    check(Gear.stage_legends(data, "nowhere") == [], "an unknown stage prefers none")
    # hero_bonus carries each new rule (and the old legends' rules are as they were).
    for lid in NEW:
        var b := Gear.hero_bonus(data, [legend(lid)])
        check(b.legends == [lid] and b.rules.has(str(g.legends[lid].rules.keys()[0])), "%s in hero_bonus: %s" % [lid, b.rules])
    var em: Dictionary = Gear.hero_bonus(data, [legend("ember_heart")]).rules
    check(em.keys() == ["ember"] and near(float(em.ember.burn_add), 0.2) and int(em.ember.burn_stacks) == 2, "余烬之心 as before: %s" % [em])

# Each new legend drops: rolled oranges (any slot), the chests of the five stages and the props' gear.
func test_drops():
    var r := rng_of(141)
    var seen := {}
    var leans := {}
    for i in range(900):
        var it := Gear.roll_item(r, data, {"level": 10, "q": Gear.ORANGE}, ["warrior", "mage", "priest"])
        seen[str(it.legend)] = int(seen.get(str(it.legend), 0)) + 1
        if str(it.legend) in ["seeker_ring", "shrine_walker"]:
            leans[str(it.lean)] = true
        var lg: Dictionary = data.gear.legends[it.legend]
        if str(it.type) != str(lg.type) or str(it.name) != str(lg.name) or it.fixed.size() != lg.fixed.size() or it.affixes.size() != 2:
            check(false, "a legend: its type, name, fixed stats and 2 affixes: %s" % [it])
            break
    check(seen.size() == 9 and NEW.all(func(x): return int(seen.get(x, 0)) > 60), "900 oranges: all nine, each new one ~100 (%s)" % [seen])
    check(leans.keys().all(func(x): return x in ["phys", "spell"]) and leans.size() == 2, "寻宝者之戒 / 神龛行者 take a lean like any ring or amulet: %s" % [leans.keys()])
    var lv := Gear.roll_item(r, data, {"level": 1, "q": Gear.ORANGE, "legend": "rift_boots"})
    check(int(lv.fixed[0][1]) >= 5 and int(lv.fixed[0][1]) <= 8, "裂地战靴 Lv1: 生命 5~8 (%s)" % [lv.fixed])
    # Through the real chests: a copy whose every chest item is orange.
    var c: Dictionary = data.duplicate(true)
    for k in ["normal", "replay", "nightmare"]:     # KES-C-142: the nightmare stages' own row too
        c.gear.chests[k].odds = [0, 0, 0, 0, 1.0]
    c.gear.chests.boss.floor = [0, 0, 0, 0, 1.0]
    var got := {}
    for st in c.gear.stages:
        var b: Dictionary = Profile.fresh(c, SaveStore.load_config(), "p-c141")
        for i in range(60):
            var res := Gear.book_chest(b, "run-%d" % i, st, true, i == 0, ["bruno", "nick", "penny"], c)
            for x in res.items:
                var it := Gear.item(b, str(x.uid))
                if not it.is_empty():
                    got[str(it.legend)] = true
            b.kit.bag.clear()
            b.kit.stash.clear()
            b.kit.items.clear()
    check(NEW.all(func(x): return got.has(x)), "the six new legends come out of the stages' chests: %s" % [got.keys()])
    # And off a prop (the dungeon's gear roll).
    var s := dsim("pine_02", 3, {}, c)
    var kd: Dictionary = s.pcfg.kinds["chest"]
    var pr := {}
    for i in range(300):
        var it: Dictionary = DungeonLoot._gear(s, kd, rng_of(9000 + i)).item
        pr[str(it.get("legend", ""))] = true
    check(NEW.all(func(x): return pr.has(x)), "and off the props: %s" % [pr.keys()])

# ---- 裂地战靴 ----

func test_rift():
    var c := test_content()
    var bl := {"bruno": lo(c, "bruno", 3, {"charge": 1, "whirlwind": 1}, ["charge"])}
    var res := {}
    for k in ["none", "boots"]:
        var s = bare(c, team("bruno"), bl, {} if k == "none" else {"bruno": [legend("rift_boots")]})
        quiet(s)
        place(s, Vector2(360, 700))
        var h: Dictionary = HeroSkills.hero(s, "bruno")
        var far := add(s, "goblin", Vector2(360, 560))
        add(s, "goblin", Vector2(400, 545))
        add(s, "goblin", Vector2(320, 545))
        add(s, "goblin", Vector2(360, 760))      # behind the hero: never near where the charge ends
        var ev := steps(s, 60)
        var ch := of(ev, "skill", "skill", "charge")
        var rift := of(ev, "damage", "tag", "rift")
        var proc := of(ev, "gear_proc", "gear", "rift")
        res[k] = {"charge": ch.size(), "rift": rift.size(), "proc": proc, "at": h.p, "targets": rift.map(func(e): return int(e.target)), "far": int(far.id)}
        if k == "boots":
            # The whirlwind's own hit at the end of the charge, x 0.5 (the same row, crit off).
            var w := Heroes.skill_row(c, "bruno", "whirlwind", h.lo)
            var hits: Array = []
            HeroSkills._rift(s, h, hits)
            var full := float(HeroSkills.out(s, h, w)[0].value)
            check(not hits.is_empty() and hits.all(func(x): return near(float(x.base), full * 0.5, 0.01) and str(x.tag) == "rift"),
                "the rift hit is half the whirlwind's: %s vs %.2f" % [hits.map(func(x): return x.base), full])
    check(res.none.charge == 1 and res.none.rift == 0, "without the boots a charge is only a charge: %s" % [res.none])
    check(res.boots.charge == 1 and res.boots.rift == 3 and res.boots.proc.size() == 1 and int(res.boots.proc[0].hits) == 3,
        "裂地战靴: the charge ends in a whirlwind that hits the three around its target: %s" % [res.boots])
    check(res.boots.targets.has(res.boots.far), "the charge's own target is in it")

# ---- 陨星法杖 ----

func test_meteor_staff():
    var c := test_content()
    var nl := {"nick": lo(c, "nick", 1, {"meteor": 1}, ["meteor"])}
    var res := {}
    for k in ["none", "staff"]:
        var s = bare(c, team("nick"), nl, {} if k == "none" else {"nick": [legend("meteor_staff")]})
        quiet(s)
        place(s, Vector2(360, 700))
        var ms := [add(s, "goblin", Vector2(360, 640)), add(s, "goblin", Vector2(385, 650)), add(s, "goblin", Vector2(335, 650))]
        var ev := steps(s, 15 + 60 + 10)
        var met := of(ev, "damage", "tag", "meteor")
        var ev2 := steps(s, 200)
        var burn := of(ev2, "damage", "tag", "meteor_burn")
        var on_first := burn.filter(func(e): return int(e.target) == int(ms[0].id))
        res[k] = {"meteor": met.size(), "burn": burn.size(), "first": on_first.size(), "ground": of(ev + ev2, "hero_ground").size(),
            "burning": not Combat.buff(ms[0].combat, "burn").is_empty()}
        if k == "staff" and not met.is_empty() and not on_first.is_empty():
            var m0 := met.filter(func(e): return int(e.target) == int(ms[0].id))
            var a := float(m0[0].amount) if not m0.is_empty() else 0.0
            check(absf(float(on_first[0].amount) - a * 0.1) <= 1.0, "each tick is 10%% of the meteor's hit: %d of %d" % [int(on_first[0].amount), int(a)])
            check(of(ev2, "damage", "tag", "meteor_burn").all(func(e): return str(e.get("school", "")) == "fire"), "the burning ground hits as fire")
        if k == "staff":
            check(s.hero_fx.filter(func(x): return str(x.type) == "fire").is_empty(), "the ground is gone after 3 s")
    check(res.none.meteor == 3 and res.none.burn == 0 and res.none.ground == 0, "a level 1 meteor without the staff leaves no ground: %s" % [res.none])
    check(res.staff.meteor == 3 and res.staff.first == 6 and res.staff.burn == 18 and res.staff.ground == 1,
        "陨星法杖: 3 s of burning ground, each of the three in it hit every 0.5 s (6 times): %s" % [res.staff])
    check(res.staff.burning, "and it burns")

# ---- 寒渊指环 ----

func cast_nova(s, h: Dictionary, at: Vector2) -> Dictionary:
    h.p = at
    var ab := Heroes.skill_row(data, "nick", "frost_nova", h.lo)
    h.combat.ready["frost_nova"] = s.tick_count + 480       # as Combat.think leaves it: 8 s
    var hits: Array = []
    s.drain_events()
    HeroSkills.cast(s, h, ab, {"pos": h.p}, hits)
    var ev: Array = s.drain_events()
    return {"left": int(h.combat.ready.frost_nova) - s.tick_count, "hits": hits.size(), "proc": of(ev, "gear_proc", "gear", "abyss")}

func test_abyss():
    var kit := {"nick": [legend("abyss_ring")]}
    var s := dsim("pine_02", 2, {"kit": kit})
    var h := HeroSkills.hero(s, "nick")
    var el: Array = s.mobs.filter(func(m): return m.has("elite"))
    check(not el.is_empty(), "1-2 has an elite")
    if el.is_empty():
        return
    var r := cast_nova(s, h, el[0].p + Vector2(20, 0))
    check(r.hits >= 1 and r.left == 240 and r.proc.size() == 1 and near(float(r.proc[0].sec), 4.0), "a nova on the elite: 8 s left -> 4 s (%s)" % [r])
    # A common enemy with no elite or boss within the nova's reach.
    var lone = null
    for m in s.mobs:
        if m.has("elite") or s.is_boss(m):
            continue
        if not s.mobs.any(func(x): return (x.has("elite") or s.is_boss(x)) and x.p.distance_to(m.p) < 300.0):
            lone = m
            break
    check(lone != null, "a common enemy far from the elites")
    if lone != null:
        var r2 := cast_nova(s, h, lone.p + Vector2(20, 0))
        check(r2.hits >= 1 and r2.left == 480 and r2.proc.is_empty(), "a nova on common enemies only: 8 s stays (%s)" % [r2])
    var p := dsim("pine_02", 2)
    var r3 := cast_nova(p, HeroSkills.hero(p, "nick"), el[0].p + Vector2(20, 0))
    check(r3.hits >= 1 and r3.left == 480, "without the ring: 8 s stays (%s)" % [r3])
    # The boss (1-3's).
    var s3 := dsim("pine_03", 1, {"kit": kit})
    var boss = s3.find_mob(s3.boss_id)
    check(boss != null, "1-3 has its boss")
    if boss != null:
        var r4 := cast_nova(s3, HeroSkills.hero(s3, "nick"), boss.p + Vector2(30, 0))
        check(r4.hits >= 1 and r4.left == 240, "a nova on the boss: halved (%s)" % [r4])

# ---- 荆棘冠冕 ----

func test_thorn_crown():
    var c := test_content()
    var res := {}
    for k in ["l1", "l1_crown", "l3_crown"]:
        var pl := {"penny": lo(c, "penny", 3, {"thorns": 3 if k == "l3_crown" else 1}, ["thorns"])}
        var s = bare(c, team("penny"), pl, {"penny": [legend("thorn_crown")]} if k.ends_with("crown") else {})
        quiet(s)
        place(s, Vector2(360, 700))
        add(s, "goblin", Vector2(360, 620))
        add(s, "goblin", Vector2(360, 540))
        add(s, "goblin", Vector2(360, 460))
        add(s, "goblin", Vector2(360, 380))
        var ev := steps(s, 70)
        var th := of(ev, "damage", "tag", "thorns")
        var cr := of(ev, "damage", "tag", "thorn_crown")
        res[k] = {"thorns": th.map(func(e): return int(e.amount)), "crown": cr.map(func(e): return int(e.amount)),
            "chain": of(ev, "chain", "tag", "thorns").size()}
    check(res.l1.thorns.size() == 1 and res.l1.crown.is_empty(), "level 1 thorns, no crown: one target (%s)" % [res.l1])
    var a: Array = res.l1_crown.thorns
    var b: Array = res.l1_crown.crown
    check(a.size() == 1 and b.size() == 1 and absf(float(b[0]) - float(a[0]) * 0.6) <= 1.0 and res.l1_crown.chain == 1,
        "荆棘冠冕: one more enemy at 60%% (%s)" % [res.l1_crown])
    var a3: Array = res.l3_crown.thorns
    var b3: Array = res.l3_crown.crown
    check(a3.size() == 2 and a3[0] == a3[1] and b3.size() == 1 and absf(float(b3[0]) - float(a3[0]) * 0.6) <= 1.0,
        "level 3 (its own bounce) and the crown: full, full, then 60%% (%s)" % [res.l3_crown])

# ---- 林泉圣咏 ----

func test_grove():
    var c := test_content()
    var four := [set_piece("grove_chant", 0), set_piece("grove_chant", 1), set_piece("grove_chant", 2), set_piece("grove_chant", 3)]
    var hb := {}
    for k in ["none", "two", "four"]:
        var g := {} if k == "none" else {"penny": four.slice(0, 2) if k == "two" else four}
        var s0 = bare(c, team("penny", "bruno"), {}, g)
        hb[k] = Combat.stat(c, HeroSkills.hero(s0, "penny").combat, "heal_bonus")
    check(near(hb.two - hb.none, 0.15) and near(hb.four - hb.none, 0.15), "林泉圣咏 2 件: 治疗效果 +15%% (%s)" % [hb])
    var s1 = bare(c, team("penny", "bruno"), {}, {"penny": four.slice(0, 2)})
    var b1: Dictionary = HeroSkills.hero(s1, "bruno")
    b1.hp = int(b1.max_hp) - 10
    var ab := Heroes.skill_row(c, "penny", "heal", HeroSkills.hero(s1, "penny").lo)
    HeroSkills.heal_target(s1, HeroSkills.hero(s1, "penny"), ab, b1, 60.0, true)
    check(int(b1.shield) == 0, "2 pieces: a heal crit's overflow is lost")
    # 4 pieces.
    var s = bare(c, team("penny", "bruno"), {}, {"penny": four})
    add(s, "goblin", Vector2(360, 200))      # someone left, so the run goes on
    var p: Dictionary = HeroSkills.hero(s, "penny")
    var b: Dictionary = HeroSkills.hero(s, "bruno")
    var cap := roundi(float(b.max_hp) * 0.15)
    var sp := 1.0 + Combat.stat(c, p.combat, "shield_pct")
    var want := func(amt: float) -> int: return int(Combat.incoming(c, amt, "heal", b.combat).heal)
    b.hp = int(b.max_hp) - 10
    s.drain_events()
    HeroSkills.heal_target(s, p, ab, b, 20.0, false)
    check(int(b.shield) == 0 and int(b.hp) == int(b.max_hp), "no crit: no shield")
    b.hp = int(b.max_hp) - 10
    HeroSkills.heal_target(s, p, ab, b, 8.0, true)
    check(int(b.shield) == 0, "a crit with nothing over: no shield")
    var o1: int = want.call(20.0) - 2
    HeroSkills.heal_target(s, p, ab, b, 20.0, true)        # 2 missing after the 8
    var first := roundi(o1 * sp)
    var ev := s.drain_events().filter(func(e): return e.type == "guard_shield" and e.get("gear", "") == "grove")
    check(ev.size() == 1 and int(b.shield) == mini(cap, first), "4 pieces: the overflow %d becomes a shield (%d, cap %d)" % [o1, int(b.shield), cap])
    HeroSkills.heal_target(s, p, ab, b, 5.0, true)
    check(int(b.shield) == mini(cap, first + roundi(want.call(5.0) * sp)), "a second overflow tops it up: %d" % int(b.shield))
    HeroSkills.heal_target(s, p, ab, b, 500.0, true)
    check(int(b.shield) == cap and b.timed.size() == 1, "at most 15%% of max HP (%d), one shield: %d (%d parts)" % [cap, int(b.shield), b.timed.size()])
    steps(s, 4 * 60 + 2)
    check(int(b.shield) == 0, "gone after 4 s")
    # Through the real heal: Penny's healing ring on a full team crits (heal_crit 100 %) and shields both.
    var s2 = bare(c, team("penny", "bruno"), {"penny": lo(c, "penny", 3, {"heal": 1, "healing_ring": 1}, ["healing_ring"])}, {"penny": four})
    quiet(s2)
    place(s2, Vector2(360, 700))
    var p2: Dictionary = HeroSkills.hero(s2, "penny")
    p2.combat.stats["heal_crit"] = 1.0
    add(s2, "goblin", Vector2(360, 640))
    var hr := Heroes.skill_row(c, "penny", "healing_ring", p2.lo)
    var t := {}
    HeroSkills.cast(s2, p2, hr, t, [])
    var ev2 := steps(s2, 30)
    var gs := ev2.filter(func(e): return e.type == "guard_shield" and e.get("gear", "") == "grove")
    check(gs.size() >= 2 and HeroSkills.hero(s2, "bruno").shield > 0, "a real healing ring over full HP: grove shields (%d)" % gs.size())

# ---- 寻宝者之戒 ----

func open_all(s) -> Dictionary:
    s.drain_events()
    for pr in s.props.duplicate():
        DungeonLoot.open_prop(s, pr)
    var ev: Array = s.drain_events()
    return {"ground": s.ground.map(func(g): return [int(g.prop), str(g.kind), g.get("amount", 0), g.get("item", {}).get("name", "")]),
        "procs": of(ev, "gear_proc", "gear", "seeker").size(), "spawned": int(s.picked.spawned), "props": s.props.size()}

func test_seeker():
    var lead := {"bruno": [legend("seeker_ring")]}
    var c: Dictionary = data.duplicate(true)
    c.gear.legends.seeker_ring.rules.seeker.extra = 1.0
    var plain := open_all(dsim("pine_02", 4))
    var lucky := open_all(dsim("pine_02", 4, {"kit": lead}, c))
    check(plain.props > 0 and lucky.props == plain.props, "1-2 has props: %d" % plain.props)
    # Every prop one more drop; the first ones exactly as without the ring; nothing more climbs out.
    var firsts: Array = []
    var by := {}
    for g in lucky.ground:
        if not by.has(g[0]):
            by[g[0]] = 0
        by[g[0]] += 1
    var seen := {}
    for g in lucky.ground:
        if not seen.has(g[0]):
            seen[g[0]] = true
            firsts.append(g)
    var plain_by := {}
    for g in plain.ground:
        plain_by[g[0]] = int(plain_by.get(g[0], 0)) + 1
    check(lucky.procs == plain.props and lucky.spawned == plain.spawned, "100%%: every prop drops once more, no extra spawn (%d of %d, spawned %d)" % [lucky.procs, plain.props, lucky.spawned])
    check(plain.ground.all(func(g): return lucky.ground.has(g)), "the first drops are the same as without the ring")
    check(lucky.ground.size() == plain.ground.size() + plain.props, "%d drops -> %d" % [plain.ground.size(), lucky.ground.size()])
    check(not lucky.ground.any(func(g): return str(g[1]) == "spawn"), "no enemy out of the extra drop")
    # The real 30 %: over several maps.
    var n := 0
    var extra := 0
    for seed in range(1, 25):
        var r := open_all(dsim("pine_02", seed, {"kit": lead}))
        n += r.props
        extra += r.procs
    check(n > 100 and absf(float(extra) / n - 0.3) < 0.09, "30%%: %d of %d props dropped once more" % [extra, n])
    print("C141 seeker extra drops: %d of %d props" % [extra, n])
    # Coins: +40 %, on top of 拾取金币's 50 % cap.
    var got := []
    for kit in [lead, {"bruno": [legend("seeker_ring")], "nick": [{"type": "boots", "slot": "feet", "level": 10, "q": 1, "lean": "phys", "base": {},
            "affixes": [["gold_find", 0.6]], "fixed": [], "name": "贪婪的靴子", "lock": false, "new": true}]}]:
        var s := dsim("pine_02", 1, {"kit": kit})
        var g0 := int(s.gold())
        for i in range(5):
            var gd := {"id": 900 + i, "kind": "gold", "amount": 2, "p": s.center, "from": s.center, "ready": 0}
            s.ground.append(gd)
            DungeonLoot.pick(s, gd, "center")
        got.append(int(s.gold()) - g0)
    check(got == [14, 19], "5 x 2 coins: x1.4 = 14 with the ring, x1.9 = 19 with 金币 capped at 50%% too (%s)" % [got])

# ---- 神龛行者 ----

func test_shrine_walker():
    var kit := {"penny": [legend("shrine_walker")]}
    var res := {}
    for k in ["none", "walker"]:
        var s: DungeonSim = null
        for seed in range(1, 40):
            s = dsim("pine_02", seed, {"kit": kit} if k == "walker" else {})
            if not s.shrines.is_empty():
                break
        check(not s.shrines.is_empty(), "a 1-2 map with a shrine")
        if s.shrines.is_empty():
            return
        var sh: Dictionary = s.shrines[0]
        for h in s.heroes:
            h.hp = int(h.max_hp) / 2
        var before: Array = s.heroes.map(func(h): return int(h.hp))
        s.center = sh.p
        s.drain_events()
        DungeonLoot._shrines(s)
        var ev: Array = s.drain_events()
        res[k] = {"boon": int(s.boons[sh.kind]) - s.tick_count, "full": DungeonLoot.boons_view(s)[0].full,
            "healed": range(s.heroes.size()).map(func(i): return int(s.heroes[i].hp) - int(before[i])),
            "want": s.heroes.map(func(h): return roundi(float(h.max_hp) * 0.2)), "heals": of(ev, "heal", "tag", "shrine_walker").size()}
    check(res.none.boon == 30 * 60 and near(res.none.full, 30.0) and res.none.heals == 0 and res.none.healed.all(func(x): return x == 0),
        "without: 30 s, no heal (%s)" % [res.none])
    check(res.walker.boon == 45 * 60 and near(res.walker.full, 45.0), "神龛行者: the boon lasts 45 s (%s)" % [res.walker])
    check(res.walker.healed == res.walker.want and res.walker.heals == 3, "and the team heals 20%% of max HP: %s" % [res.walker.healed])

# ---- each stage's preferred legends ----

func test_prefer():
    var g: Dictionary = data.gear
    var pref := Gear.stage_legends(data, "pine_03")
    var r := rng_of(77)
    var n := 13000
    var cnt := {}
    for i in range(n):
        var it := Gear.roll_item(r, data, {"level": 6, "q": Gear.ORANGE, "prefer": pref}, ["bruno"])
        cnt[str(it.legend)] = int(cnt.get(str(it.legend), 0)) + 1
    for lid in g.legends:
        var w := 3.0 / 13.0 if pref.has(lid) else 1.0 / 13.0
        check(absf(float(cnt.get(lid, 0)) / n - w) < 0.012, "%s: %.3f of the oranges (want %.3f)" % [lid, float(cnt.get(lid, 0)) / n, w])
    print("C141 1-3 orange split: ", cnt)
    # The qualities rolled are the same with or without the lists: the orange rate does not move.
    var none: Dictionary = data.duplicate(true)
    for st in none.gear.stages:
        none.gear.stages[st].erase("legends")
    for st in ["pine_01", "pine_03"]:
        var qa := []
        var qb := []
        var ba: Dictionary = Profile.fresh(data, SaveStore.load_config(), "p-c141")
        var bb: Dictionary = Profile.fresh(none, SaveStore.load_config(), "p-c141")
        for i in range(6000):
            qa.append(int(Gear.book_chest(ba, "r%d" % i, st, true, false, ["bruno"], data).items[0].q))
            qb.append(int(Gear.book_chest(bb, "r%d" % i, st, true, false, ["bruno"], none).items[0].q))
            for b in [ba, bb]:
                b.kit.bag.clear()
                b.kit.stash.clear()
                b.kit.items.clear()
        check(qa == qb and qa.has(Gear.ORANGE), "%s: 6000 chests roll the same qualities with and without the preference (%d oranges)" % [st, qa.count(Gear.ORANGE)])
        print("C141 %s 6000 chests: oranges %d (same with and without)" % [st, qa.count(Gear.ORANGE)])
        var drops := []
        for i in range(400):
            drops.append({"key": "elite:%d" % i, "kind": "elite", "unit": "goblin", "odds": "normal", "up": 1})
        var da: Array = Gear.book_drops(ba, "run", st, drops, ["bruno"], data).map(func(x): return int(x.q))
        var db: Array = Gear.book_drops(bb, "run", st, drops, ["bruno"], none).map(func(x): return int(x.q))
        check(da == db, "%s: the elites' drops too" % st)
    # Through the real paths with every item orange: the stage's two come up 6 / 13 of the time, 2 / 9 without.
    var c: Dictionary = data.duplicate(true)
    c.gear.chests.normal.odds = [0, 0, 0, 0, 1.0]
    var cn: Dictionary = c.duplicate(true)
    for st in cn.gear.stages:
        cn.gear.stages[st].erase("legends")
    for k in ["prefer", "flat"]:
        var cc: Dictionary = c if k == "prefer" else cn
        var b: Dictionary = Profile.fresh(cc, SaveStore.load_config(), "p-c141")
        var hit := 0
        for i in range(2600):
            var res := Gear.book_chest(b, "x%d" % i, "pine_01", true, false, ["bruno"], cc)
            var it := Gear.item(b, str(res.items[0].uid))
            if Gear.stage_legends(data, "pine_01").has(str(it.legend)):
                hit += 1
            b.kit.bag.clear()
            b.kit.stash.clear()
            b.kit.items.clear()
        var want := 6.0 / 13.0 if k == "prefer" else 2.0 / 9.0
        check(absf(hit / 2600.0 - want) < 0.03, "1-1 chests (%s): 荆棘冠冕 + 寻宝者之戒 %.3f of the oranges (want %.3f)" % [k, hit / 2600.0, want])
        print("C141 1-1 chests (%s): preferred %d of 2600" % [k, hit])
        var s := dsim("pine_04", 2, {}, cc)
        var kd: Dictionary = s.pcfg.kinds["chest"]
        var ph := 0
        for i in range(1300):
            if Gear.stage_legends(data, "pine_04").has(str(DungeonLoot._gear(s, kd, rng_of(20000 + i)).item.get("legend", ""))):
                ph += 1
        check(absf(ph / 1300.0 - want) < 0.04, "1-4 props (%s): 陨星法杖 + 余烬之心 %.3f (want %.3f)" % [k, ph / 1300.0, want])
        print("C141 1-4 props (%s): preferred %d of 1300" % [k, ph])

# ---- 装备分 (KES-C-137, section 2.1 of the design: a rule counts +8 %) ----

func test_score():
    var b: Dictionary = Profile.fresh(data, SaveStore.load_config(), "p-c141")
    var who := {}
    for h in ["bruno", "nick", "penny"]:
        who[h] = GearScore.who(b, data, h)
    var rule_of := func(h: String, it: Dictionary) -> Dictionary:
        var bn := Gear.hero_bonus(data, [it])
        bn.stats = {}       # the rule alone (the fixed stats are scored like any other)
        return GearScore.value(data, who[h], bn)
    var want := {"rift_boots": ["bruno", "dps"], "meteor_staff": ["nick", "dps"], "abyss_ring": ["nick", "dps"], "thorn_crown": ["penny", "dps"]}
    for lid in want:
        var v: Dictionary = rule_of.call(want[lid][0], legend(lid))
        check(near(float(v[want[lid][1]]), 0.08), "%s on %s: its rule +8%% %s (%s)" % [lid, want[lid][0], want[lid][1], v])
    check(float(rule_of.call("bruno", legend("meteor_staff")).dps) < 0.0, "陨星法杖 on Bruno (no fire skill): counts against")
    for lid in ["seeker_ring", "shrine_walker"]:
        var v2: Dictionary = rule_of.call("penny", legend(lid))
        check(near(float(v2.total), 0.0), "%s: its rule only helps the haul, 0 (%s)" % [lid, v2])
    var four := [set_piece("grove_chant", 0), set_piece("grove_chant", 1), set_piece("grove_chant", 2), set_piece("grove_chant", 3)]
    var gb := Gear.hero_bonus(data, four)
    check(gb.rules.has("grove") and float(GearScore.value(data, who.penny, {"rules": gb.rules}).heal) > 0.07, "林泉圣咏 4 件 on Penny: +8%% heal")

# ---- the item detail ----

func flow(dir := ""):
    var f = BattleFlow.new(Content.load_all(), {}, SETTINGS, dir)
    f.quit()
    f.open_home()
    return f

func grow(f):
    Slots.open_all(f, {"lead": "penny", "aids": ["bruno", "nick"]})
    for s in ["pine_01", "pine_02", "pine_03", "pine_04", "pine_05"]:
        f.profile.stages[s] = {"stars": {"clear": true, "hp": true, "time": false}, "first": true}
    f.profile.wallet.coins = 5000

func give(f, it: Dictionary) -> String:
    return str(Gear.give(f.profile, it, f.data).uid)

# The six new legends rolled at Lv 10 and a 林泉圣咏 robe, in the bag.
func stock(f) -> Dictionary:
    var r := rng_of(5)
    var u := {}
    for lid in NEW:
        u[lid] = give(f, Gear.roll_item(r, f.data, {"level": 10, "q": Gear.ORANGE, "legend": lid}, ["priest"]))
    u["grove"] = give(f, Gear.roll_item(r, f.data, {"level": 10, "q": Gear.GREEN, "set": "grove_chant", "slot": "chest"}))
    return u

func test_detail():
    var f = flow()
    grow(f)
    f.save()
    f.open_home()
    f.open_hero("penny")
    f.hero_segment("gear")
    var u := stock(f)
    for lid in NEW:
        f.kit.open_item(u[lid], "bag")
        var v: Dictionary = f.kit.item_model()
        check(v.name == str(f.data.gear.legends[lid].name) and v.legend == str(f.data.gear.legends[lid].text) and v.legend != "",
            "%s detail: %s / %s" % [lid, v.name, v.legend])
        f.kit.close()
    f.kit.open_item(u.grove, "bag")
    var vg: Dictionary = f.kit.item_model()
    check(vg.name == "林泉法袍" and vg.set.name == "林泉圣咏" and vg.set.bonus.map(func(b): return b.text) == ["治疗效果 +15%", str(f.data.gear.sets.grove_chant.bonus["4"].text)],
        "林泉法袍 detail: the set and its two bonuses (%s)" % [vg.set])
    f.kit.close()

func new_view():
    var view = load("res://scenes/battle.tscn").instantiate()
    view.manual = true
    view.save_dir = ""
    view.settings_path = SETTINGS
    root.add_child(view)
    view.ui_probe = true
    return view

func test_screen():
    var view = new_view()
    var f = view.flow
    grow(f)
    f.intro_id = ""
    f.profile.intros = []
    f.open_home()
    f.open_hero("penny")
    f.hero_segment("gear")
    var u := stock(f)
    for k in NEW + ["grove"]:
        f.kit.open_item(u[k], "bag")
        view.queue_redraw()
        await process_frame
        await process_frame
        for bad in UiProbe.inside(view, 24, view.ui_popup_from, 4):
            check(false, "%s detail: %s" % [k, bad])
        var texts: Array = view.ui_boxes.slice(view.ui_popup_from).filter(func(b): return b.kind == "text").map(func(b): return str(b.get("s", "")))
        var joined := "".join(texts)
        var want := str(f.data.gear.legends[k].text) if k != "grove" else "治疗效果 +15%"
        # The text may wrap over lines: every piece of it is drawn, in order.
        check(joined.replace(" ", "").contains(want.replace(" ", "").substr(0, 8)), "%s: its effect drawn (%s)" % [k, want])
        f.kit.close()
    # Penny wearing all four 林泉 pieces: the set line on her gear page fits too.
    var r := rng_of(8)
    for slot in ["head", "shoulder", "chest", "off"]:
        var uid := give(f, Gear.roll_item(r, f.data, {"level": 10, "q": Gear.GREEN, "set": "grove_chant", "slot": slot}))
        var w := Gear.equip(f.profile, "penny", uid, f.data)
        check(w.ok, "Penny wears %s" % slot)
        f.profile = w.body
    f.hero_segment("gear")
    view.queue_redraw()
    await process_frame
    await process_frame
    var sl: Dictionary = f.kit.doll_model().set
    check(sl.name == "林泉圣咏" and int(sl.have) == 4 and bool(sl.on), "the doll's set line: 林泉圣咏 4/4 (%s)" % [sl])
    for bad in UiProbe.inside(view, 24):
        check(false, "Penny's gear page with 林泉圣咏: %s" % bad)
    view.queue_free()

# ---- a 0.6.0 save ----

func test_save_060():
    var dir := ROOT.path_join("save060")
    DirAccess.make_dir_recursive_absolute(dir)
    var raw := FileAccess.get_file_as_bytes("res://tests/fixtures/c122_profile_060.sav")
    var w := FileAccess.open(dir.path_join("profile.sav"), FileAccess.WRITE)
    w.store_buffer(raw)
    w.close()
    var txt := raw.get_string_from_utf8()
    var want: Dictionary = Profile.normalize(JSON.parse_string(txt.substr(txt.find("\n") + 1)))
    var f := BattleFlow.new({}, {}, ROOT.path_join("settings.cfg"), dir)
    check(f.save_notice == "" and int(f.profile.schema) == Profile.SCHEMA, "0.6.0's save opens without a notice (%s)" % f.save_notice)
    for k in ["heroes", "wallet", "stages", "team", "kit", "ledger", "tavern"]:
        check(f.profile.get(k) == want.get(k), "%s as 0.6.0 left it" % k)
    var old_items: Dictionary = Gear.g(f.profile).items.duplicate(true)
    f.new_run("pine_02")
    var r := rng_of(60)
    f.sim.picked.items = [Gear.roll_item(r, f.data, {"level": 4, "q": Gear.ORANGE, "legend": "seeker_ring"}, ["warrior"]),
        Gear.roll_item(r, f.data, {"level": 4, "q": Gear.ORANGE, "legend": "rift_boots"}),
        Gear.roll_item(r, f.data, {"level": 4, "q": Gear.GREEN, "set": "grove_chant"})]
    f.sim.tick_count = 1200
    f.sim._finish("victory", "clear")
    f.step()
    check(f.receipt.finds.size() == 3, "the two legends and the set piece booked on the 0.6.0 profile")
    var g := BattleFlow.new({}, {}, ROOT.path_join("settings.cfg"), dir)
    check(g.save_notice == "" and Profile.check(g.profile) == "", "after a restart: no notice, the check passes")
    var items: Dictionary = Gear.g(g.profile).items
    var mine: Array = items.values().filter(func(it): return str(it.get("legend", "")) in NEW or str(it.get("set", "")) == "grove_chant")
    check(mine.size() == 3, "the new legends and the set piece are there after a restart (%d)" % mine.size())
    var kept := true
    for uid in old_items:
        kept = kept and items.get(uid) == old_items[uid]
    check(kept, "every item the 0.6.0 save had is as it was")

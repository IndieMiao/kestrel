extends SceneTree
# KES-C-101 hero skills (design KES-C-94 v2.1 sections 1, 2; K04's lead skills and assists are
# gone): the three classes' stats and normal attacks, the 12 skills cast in battle by slot order
# under mana plan A, each skill's damage / heal and effect, the level milestones, and that no
# hero has a lead skill or an assist any more. Every number is read from game/data and compared
# with the design's own table.
#   godot --headless --path game --script res://tests/k04_skills.gd
const WaveContent = preload("res://tests/lib/wave_content.gd")  # KES-C-30: old timed-wave stages
const BattleSim = preload("res://src/battle/battle_sim.gd")
const Combat = preload("res://src/battle/combat.gd")
const Heroes = preload("res://src/meta/heroes.gd")
const HeroSkills = preload("res://src/battle/hero_skills.gd")
const EnemyRows = preload("res://tests/lib/enemy_rows.gd")
const NEVER := 1000000
const BIG := 99999.0
var failures := 0
var checks := 0
var K := 1.0    # classes.json damage_scale
var HK := 1.0   # heal_scale

func check(ok: bool, what: String):
    checks += 1
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func near(a: float, b: float, eps := 0.01) -> bool:
    return absf(a - b) <= eps

func _initialize():
    var c := content()
    K = float(c.classes.damage_scale)
    HK = float(c.classes.heal_scale)
    test_classes(c)
    test_rows(c)
    test_mana_schedule(c)
    test_no_lead_skill()
    test_normal_attacks()
    test_priority()
    test_whirlwind()
    test_charge()
    test_war_cry()
    test_shield_wall()
    test_fireball()
    test_frost_nova()
    test_missiles()
    test_meteor()
    test_heal()
    test_thorns()
    test_blessing()
    test_ring()
    test_milestones()
    print("K04_SKILLS failures=%d checks=%d" % [failures, checks])
    quit(1 if failures else 0)

# ---- helpers ----

func content() -> Dictionary:
    var c: Dictionary = WaveContent.load_all().duplicate(true)
    for id in c.battle.units:
        c.battle.units[id].speed = 0
        EnemyRows.set_cd(c, id, 999)   # enemies never attack unless a test wants it (KES-C-97: their rows)
    return c

func team(a, b = null, d = null) -> Dictionary:
    return {"lead": a, "aids": [b, d]}

# A loadout: level, every listed skill learned at its level ({skill: level}), slots in order.
func lo(hero: String, lvl: int, skills: Dictionary, slots: Array, extra := {}) -> Dictionary:
    var c := content()
    var nodes := {}
    for sk in skills:
        nodes[Heroes.skill_node(c, hero, sk)] = int(skills[sk])
    nodes.merge(extra, true)
    var s := slots.duplicate()
    while s.size() < 3:
        s.append(null)
    return {"level": lvl, "stars": 1, "nodes": nodes, "slots": s}

func bare(t: Dictionary, heroes := {}, c: Dictionary = {}):
    var s = BattleSim.new(c if not c.is_empty() else content(), "pine_01", {"team": t, "heroes": heroes, "seed": 7})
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

func hero(s, id: String) -> Dictionary:
    for h in s.heroes:
        if h.stats.id == id:
            return h
    return {}

func run(s, n: int) -> Array:
    var out: Array = []
    for i in range(n):
        s.step()
        out.append_array(s.drain_events())
    return out

func of(events: Array, type: String, key := "", value = null) -> Array:
    return events.filter(func(e): return e.type == type and (key == "" or e.get(key) == value))

# Normal attacks off: every target counts as in reach (no chasing) and the attack never comes round.
func no_normals(s):
    for h in s.heroes:
        h.stats.range = 9999.0
        h.cd = NEVER

func no_crit(s):
    for h in s.heroes:
        h.combat.stats.crit = 0.0

# The rally circle and every hero on one spot, so positions are known.
func place(s, at: Vector2):
    s.center = at
    s.goal = at
    for h in s.heroes:
        h.p = at
        h.stats.offset = [0, 0]     # every slot on the rally point, so distances are known

# ---- tables ----

func test_classes(c: Dictionary):
    var cl: Dictionary = c.classes.classes
    check(same(cl.warrior.stats, {"atk": 10, "spell": 0, "armor": 20, "crit": 0.05}) and same(cl.warrior.per_level, {"atk": 1, "armor": 2}),
        "warrior: attack 10 (+1), armor 20 (+2), crit 5%")
    check(same(cl.mage.stats, {"atk": 0, "spell": 10, "armor": 0, "crit": 0.05}) and same(cl.mage.per_level, {"spell": 1}),
        "mage: spell power 10 (+1), armor 0")
    check(same(cl.priest.stats, {"atk": 0, "spell": 10, "armor": 5, "crit": 0.05}) and same(cl.priest.per_level, {"spell": 1, "armor": 1}),
        "priest: spell power 10 (+1), armor 5 (+1)")
    check(cl.warrior.skills == ["whirlwind", "charge", "war_cry", "shield_wall"] and cl.mage.skills == ["fireball", "frost_nova",
        "arcane_missiles", "meteor"] and cl.priest.skills == ["heal", "thorns", "blessing", "healing_ring"], "4 skills a class, 12 in all")
    check(cl.warrior.starter == "whirlwind" and cl.mage.starter == "fireball" and cl.priest.starter == "heal", "starter skills")
    check(c.classes.heroes.bruno == {"class": "warrior", "rarity": "SR", "exclusive": ""}
        and c.classes.heroes.penny.class == "priest" and c.classes.heroes.penny.rarity == "SSR"
        and c.classes.heroes.nick.class == "mage" and c.classes.heroes.nick.rarity == "SSR"
        and c.classes.heroes.astra.class == "mage" and c.classes.heroes.astra.rarity == "UR", "design section 7: hero classes and rarities")
    check(int(c.classes.slots) == 3 and near(float(c.classes.hp_per_level), 0.04), "3 skill slots, HP +4% a level")
    # Stats at a level: Bruno 12 (SR, 1 star): attack 21, armor 42, HP 160 x 1.44.
    var st := Heroes.stats(c, "bruno", {"level": 12, "stars": 1, "nodes": {}, "slots": []})
    check(near(float(st.atk), 21.0) and near(float(st.armor), 42.0) and near(float(st.hp_base), 160 * 1.44), "Bruno Lv12: atk 21, armor 42, HP 230.4")
    # SSR / UR: main stat and HP +5% (design 7.1, the draft's default).
    var sn := Heroes.stats(c, "nick", {"level": 1, "stars": 1, "nodes": {}, "slots": []})
    check(near(float(sn.spell), 10.5) and near(float(sn.hp_base), 95 * 1.05), "Nick (SSR): spell power 10.5, HP 99.75")
    check(near(float(sn.mana_max), 100) and near(float(sn.crit), 0.05) and near(float(sn.crit_mult), 1.5), "mana 100, crit 5% x1.5")

func same(a: Dictionary, b: Dictionary) -> bool:
    return a.size() == b.size() and b.keys().all(func(k): return a.has(k) and near(float(a[k]), float(b[k]), 0.0001))

func row(c: Dictionary, id: String, lv := 1) -> Dictionary:
    return Combat.ability(c, id, lv)

func test_rows(c: Dictionary):
    # design section 2: base, cost, cooldown, windup and the cast conditions.
    var want := {"whirlwind": [18, 20, 6, 0], "charge": [16, 15, 10, 0], "war_cry": [0, 30, 18, 0], "shield_wall": [0, 20, 15, 0],
        "fireball": [30, 15, 4, 0], "frost_nova": [10, 25, 8, 0], "arcane_missiles": [36, 20, 6, 0], "meteor": [40, 35, 18, 1.0],
        "heal": [25, 20, 5, 0], "thorns": [16, 15, 6, 0], "blessing": [0, 25, 16, 0], "healing_ring": [40, 30, 14, 0]}
    for id in want:
        var r := row(c, id)
        var w: Array = want[id]
        check(near(float(r.get("base", 0)), w[0]) and near(float(r.mana_cost), w[1]) and near(float(r.cooldown), w[2])
            and near(float(r.get("windup", 0)), w[3]), "%s base %s cost %s cd %s windup %s" % [id, w[0], w[1], w[2], w[3]])
        check(float(r.mana_cost) >= 10 and float(r.mana_cost) <= 35 and float(r.cooldown) >= 4 and float(r.cooldown) <= 20,
            "%s inside plan A: cost 10-35, cd 4-20" % id)
    check(row(c, "whirlwind").cast_if.enemies_in.min == 2 and near(float(row(c, "whirlwind").radius), 90), "旋风斩: 2+ enemies within 90")
    check(near(float(row(c, "charge").range_min), 120) and near(float(row(c, "charge").range), 260) and near(float(row(c, "charge").stun_sec), 1.0),
        "冲锋: farthest 120-260, stun 1 s")
    check(near(float(row(c, "war_cry").buff_add), 0.15) and near(float(row(c, "war_cry").buff_sec), 8) and near(float(row(c, "war_cry").cast_if.enemy_within), 200),
        "战吼: +15% 8 s when an enemy is within 200")
    check(near(float(row(c, "shield_wall").buff_add), -0.4) and near(float(row(c, "shield_wall").buff_sec), 5)
        and near(float(row(c, "shield_wall").cast_if.self_below), 0.6) and bool(row(c, "shield_wall").cast_if.or_warned), "盾墙: -40% 5 s under 60% or warned")
    check(row(c, "fireball").school == "fire" and near(float(row(c, "fireball").speed), 600) and near(float(row(c, "fireball").range), 240), "火球: fire, 600/s, 240")
    check(row(c, "frost_nova").school == "frost" and near(float(row(c, "frost_nova").radius), 110) and row(c, "frost_nova").cast_if.enemies_in.min == 2,
        "冰霜新星: frost r110, 2+ enemies")
    check(int(row(c, "arcane_missiles").hits) == 3 and row(c, "arcane_missiles").target == "lowest_hp" and near(float(row(c, "arcane_missiles").speed), 900),
        "奥术飞弹: 3 parts at the lowest HP enemy, 900/s")
    check(row(c, "meteor").target == "densest" and row(c, "meteor").cast_if.enemies_in.min == 3 and bool(row(c, "meteor").cast_if.or_boss),
        "陨石: densest, 3+ enemies or a boss")
    check(row(c, "heal").school == "heal" and near(float(row(c, "heal").cast_if.ally_below), 0.7) and near(float(row(c, "heal").range), 300), "治疗术: ally under 70%, 300")
    check(row(c, "thorns").school == "nature" and near(float(row(c, "thorns").speed), 500), "荆棘: nature, 500/s")
    check(near(float(row(c, "blessing").buff_add), 0.2) and near(float(row(c, "blessing").buff_sec), 8), "祝福: attack speed +20% 8 s")
    check(near(float(row(c, "healing_ring").channel), 4.0) and Combat.parts(c, row(c, "healing_ring")) == 8, "愈合之环: 4 s, 8 ticks")
    # Growth: base x (1 + 15% x (level - 1)), 5 级 1.6.
    check(near(float(row(c, "fireball", 5).lm), 1.6) and near(float(row(c, "fireball", 2).lm), 1.15), "level multiplier 1.15 / 1.6")
    check(near(float(row(c, "war_cry", 3).buff_add), 0.21) and near(float(row(c, "war_cry", 3).buff_sec), 9.0), "战吼 3 级: +21%, 9 s")
    check(near(float(row(c, "shield_wall", 5).buff_add), -0.56), "盾墙 5 级: -56%")
    check(near(float(row(c, "blessing", 5).buff_add), 0.32) and near(float(row(c, "blessing", 5).buff_sec), 10), "祝福 5 级: +32%, 10 s")
    var b := row(c, "warrior_basic")
    check(b.school == "physical" and near(float(b.base), 6) and near(float(b.cooldown), 1.2) and near(float(b.range), 95), "劈砍: 6 + atk, 1.2 s, 95")
    var mb := row(c, "mage_basic")
    check(mb.school == "arcane" and near(float(mb.base), 3) and near(float(mb.cooldown), 1.5) and near(float(mb.range), 240) and near(float(mb.speed), 500),
        "法杖弹: arcane 3 + spell, 1.5 s, 240, 500/s")
    check(near(float(row(c, "priest_basic").base), 2), "光弹: 2 + spell")

# Design 2.1: the default three slots cast with their conditions always true for 20 s under plan A;
# the warrior's normal attack lands every 1.2 s from the start, after that tick's cast, and gives 6
# mana each time.
func test_mana_schedule(c: Dictionary):
    var cases := {
        "warrior": ["bruno", ["shield_wall", "charge", "whirlwind"], [0, 0.5, 1, 7, 10.5, 13, 15, 19], 56],
        "warrior_cry": ["bruno", ["war_cry", "charge", "whirlwind"], [0, 0.5, 1, 7, 10.5, 13, 18, 19], 46],
        "mage": ["nick", ["meteor", "frost_nova", "fireball"], [0, 1, 1.5, 5.5, 9, 9.5, 13.5, 17, 17.5, 18], 35],
        "mage_missiles": ["nick", ["meteor", "arcane_missiles", "fireball"], [0, 1, 1.5, 5.5, 7, 9.5, 13, 13.5, 17.5, 18, 19], 45],
        "priest": ["penny", ["heal", "healing_ring", "blessing"], [0, 0.5, 1, 5, 10, 14.5, 15, 17], 35],
        "priest_thorns": ["penny", ["heal", "thorns", "blessing"], [0, 0.5, 1, 5, 6.5, 10, 12.5, 15, 17, 18.5], 50],
    }
    for k in cases:
        var cs: Array = cases[k]
        var h: String = cs[0]
        var skills := {}
        for sk in cs[1]:
            skills[sk] = 1
        var l := lo(h, 1, skills, cs[1])
        var st := Heroes.stats(c, h, l)
        var cast := Combat.caster(c, st, [], str(Heroes.cls(c, h).role), "hero", 60)
        cast.slots = Heroes.slot_rows(c, h, l)
        var times: Array = []
        var low := 100.0
        for t in range(20 * 60):
            var r := Combat.think(c, cast, t, func(_a): return true)
            if not r.is_empty():
                times.append(snappedf(t / 60.0, 0.01))
            low = minf(low, float(cast.mana))
            if cast.role == "warrior" and t % 72 == 0:
                Combat.on_basic_hit(cast)       # the hit lands after the tick's cast (BattleSim order)
        var want: Array = cs[2].map(func(x): return float(x))
        check(times == want, "%s: casts at %s (design %s)" % [k, times, want])
        check(roundi(low) == int(cs[3]), "%s: lowest mana %d (design %d)" % [k, roundi(low), int(cs[3])])

func test_no_lead_skill():
    var s = bare(team("bruno", "penny", "nick"))
    check(not ("lead_skill" in s) and not ("assists" in s), "no lead skill and no assists on the battle")
    for h in s.heroes:
        check(h.combat.has("slots") and h.combat.slots.size() == 1, "%s fights with its starter skill only: %s" % [h.stats.id, h.combat.slots.map(func(a): return a.id)])
    check(hero(s, "bruno").combat.slots[0].id == "whirlwind" and hero(s, "penny").combat.slots[0].id == "heal"
        and hero(s, "nick").combat.slots[0].id == "fireball", "starters: 旋风斩, 治疗术, 火球")
    check(hero(s, "bruno").combat.role == "warrior" and hero(s, "nick").combat.role == "caster", "warrior and caster mana rules")

func test_normal_attacks():
    var s = bare(team("bruno", "nick"))
    no_crit(s)
    place(s, Vector2(360, 700))
    var m := add(s, "goblin", Vector2(360, 640))
    var ev := run(s, 120)
    var d := of(ev, "damage", "source_id", "bruno").filter(func(e): return e.tag == "normal")
    check(not d.is_empty() and int(d[0].amount) == roundi((6 + 10) * K), "劈砍 hits 16 x scale: %s" % [d.map(func(e): return e.amount)])
    var n := of(ev, "damage", "source_id", "nick").filter(func(e): return e.tag == "normal")
    check(not n.is_empty() and int(n[0].amount) == roundi((3 + 10.5) * K), "法杖弹 13.5 x scale: %s" % [n.map(func(e): return e.amount)])
    check(not of(ev, "hero_bolt", "hero", "nick").is_empty(), "the mage's normal attack flies")
    var bt := of(ev, "attack_start", "hero", "bruno")
    check(bt.size() >= 2 and int(bt[1].tick) - int(bt[0].tick) == 72, "warrior normal attack every 1.2 s: %s" % [bt.map(func(e): return e.tick)])
    var b := hero(s, "bruno")
    check(float(b.combat.mana) >= 99.0, "a warrior's normal hits add mana back (6 each)")
    m.hp = BIG

# The first slot that fits is cast first; a slot whose target or condition is missing is skipped.
func test_priority():
    var s = bare(team("bruno"), {"bruno": lo("bruno", 3, {"whirlwind": 1, "charge": 1, "shield_wall": 1}, ["shield_wall", "charge", "whirlwind"])})
    no_normals(s)
    place(s, Vector2(360, 700))
    add(s, "goblin", Vector2(330, 700))
    add(s, "goblin", Vector2(390, 700))
    add(s, "goblin", Vector2(360, 850))       # 150 away (inside the circle): a charge target
    var ev := run(s, 90)
    var casts := of(ev, "skill").map(func(e): return e.skill)
    check(not casts.is_empty() and casts[0] == "charge" and not casts.has("shield_wall"),
        "盾墙 first in the slots but full HP and no warning: skipped; 冲锋 next: %s" % [casts])
    var h := hero(s, "bruno")
    h.hp = roundi(h.max_hp * 0.5)
    ev = run(s, 30)
    check(of(ev, "skill").map(func(e): return e.skill).has("shield_wall"), "under 60% HP 盾墙 goes first")

func test_whirlwind():
    var s = bare(team("bruno"))
    no_normals(s)
    no_crit(s)
    place(s, Vector2(360, 700))
    var a := add(s, "goblin", Vector2(300, 700))
    var ev := run(s, 60)
    check(of(ev, "skill", "skill", "whirlwind").is_empty(), "旋风斩 waits for 2 enemies within 90")
    var b := add(s, "goblin", Vector2(420, 700))
    ev = run(s, 30)
    var w := of(ev, "skill", "skill", "whirlwind")
    check(w.size() == 1, "two enemies within 90: 旋风斩")
    var d := of(ev, "damage").filter(func(e): return e.tag == "whirlwind")
    check(d.size() == 2 and int(d[0].amount) == roundi((18 + 10) * K), "both take (18 + attack 10) x scale = %d: %s" % [roundi(28 * K), d.map(func(e): return e.amount)])
    var h := hero(s, "bruno")
    check(float(h.combat.mana) > 80.0 and float(h.combat.mana) < 82.6, "cost 20 mana (regen 5/s since): %.2f" % float(h.combat.mana))
    var t0 := int(w[0].tick) if not w.is_empty() else 0
    ev = run(s, 400)
    var again := of(ev, "skill", "skill", "whirlwind")
    check(not again.is_empty() and int(again[0].tick) - t0 == 360, "again after the 6 s cooldown: %s" % [again.map(func(e): return int(e.tick) - t0)])
    a.hp = BIG
    b.hp = BIG

func test_charge():
    var s = bare(team("bruno"), {"bruno": lo("bruno", 2, {"whirlwind": 1, "charge": 1}, ["charge"])})
    no_normals(s)
    no_crit(s)
    place(s, Vector2(360, 700))
    var near_m := add(s, "goblin", Vector2(360, 600))     # 100: too close
    var ev := run(s, 30)
    check(of(ev, "skill", "skill", "charge").is_empty(), "冲锋 needs a target 120 or more away")
    s.cfg.radius = 260.0                                   # the circle wide enough for a 200 target
    var far := add(s, "goblin", Vector2(360, 900))        # 200 away
    ev = run(s, 60)
    var c := of(ev, "skill", "skill", "charge")
    check(c.size() == 1 and int(c[0].target) == int(far.id), "冲锋 the farthest enemy in reach")
    var d := of(ev, "damage").filter(func(e): return e.tag == "charge")
    check(d.size() == 1 and int(d[0].amount) == roundi((16 + 11) * K), "(16 + attack 11) x scale: %s" % [d.map(func(e): return e.amount)])
    check(not of(ev, "stun", "target", far.id).is_empty() and far.stun > 0, "the target is stunned")
    check(hero(s, "bruno").p.distance_to(far.p) < 40, "the warrior ran to it")
    near_m.hp = BIG

func test_war_cry():
    var s = bare(team("bruno", "nick"), {"bruno": lo("bruno", 3, {"whirlwind": 1, "war_cry": 1}, ["war_cry"])})
    no_normals(s)
    place(s, Vector2(360, 700))
    add(s, "goblin", Vector2(360, 1200))      # far away: the battle goes on
    var ev := run(s, 30)
    check(of(ev, "skill", "skill", "war_cry").is_empty(), "战吼 waits for an enemy within 200")
    add(s, "goblin", Vector2(360, 560))
    ev = run(s, 30)
    check(of(ev, "skill", "skill", "war_cry").size() == 1, "an enemy within 200: 战吼")
    var n := hero(s, "nick")
    var bf := Combat.buff(n.combat, "war_cry")
    check(not bf.is_empty() and near(Combat.stat(s.data, n.combat, "dmg_bonus"), 0.15) and int(bf.full) == 480,
        "the whole team +15% damage for 8 s")

func test_shield_wall():
    var s = bare(team("bruno"), {"bruno": lo("bruno", 3, {"whirlwind": 1, "shield_wall": 1}, ["shield_wall"])})
    no_normals(s)
    place(s, Vector2(360, 700))
    add(s, "goblin", Vector2(360, 1200))
    var ev := run(s, 30)
    check(of(ev, "skill", "skill", "shield_wall").is_empty(), "full HP: no 盾墙")
    var h := hero(s, "bruno")
    h.hp = roundi(h.max_hp * 0.55)
    ev = run(s, 20)
    check(of(ev, "skill", "skill", "shield_wall").size() == 1, "under 60%: 盾墙")
    check(near(Combat.stat(s.data, h.combat, "dmg_taken"), -0.4) and int(Combat.buff(h.combat, "shield_wall").full) == 300, "-40% damage taken for 5 s")
    # Enemy hits go through armor and the wall: a 100 physical hit on armor 24 (Lv3) x 0.6.
    var t := {"raw": 100.0, "school": "physical", "damage": 100}
    var got: int = s._land(h, t)
    check(got == roundi(100 * (1 - 24.0 / 124.0) * 0.6), "armor 24 and the wall: 100 -> %d" % got)

func test_fireball():
    var s = bare(team("nick"))
    no_normals(s)
    no_crit(s)
    place(s, Vector2(360, 700))
    var m := add(s, "goblin", Vector2(360, 550))      # 150 away
    var ev := run(s, 30)
    var c := of(ev, "skill", "skill", "fireball")
    check(c.size() == 1, "火球 at the nearest enemy")
    var cast_t := int(c[0].tick) if not c.is_empty() else 0
    var d := of(ev, "damage").filter(func(e): return e.tag == "fireball")
    check(d.size() == 1 and int(d[0].tick) - cast_t == roundi(150.0 / 600.0 * 60), "flies 600/s: lands 15 ticks later")
    check(not d.is_empty() and int(d[0].amount) == roundi((30 + 10.5) * K), "(30 + spell 10.5) x scale: %s" % [d.map(func(e): return e.amount)])
    var bn := Combat.buff(m.combat, "burn")
    check(not bn.is_empty() and near(float(bn.per_tick) * 3, (30 + 10.5) * K * 0.3, 0.01), "burn: 30% of the hit over 3 s")

func test_frost_nova():
    var s = bare(team("nick"), {"nick": lo("nick", 2, {"fireball": 1, "frost_nova": 1}, ["frost_nova"])})
    no_normals(s)
    no_crit(s)
    place(s, Vector2(360, 700))
    var a := add(s, "goblin", Vector2(300, 700))
    var b := add(s, "goblin", Vector2(440, 700))
    var ev := run(s, 30)
    var d := of(ev, "damage").filter(func(e): return e.tag == "frost_nova")
    check(d.size() == 2 and int(d[0].amount) == roundi((10 + 11.5) * K), "冰霜新星 both within 110, (10 + spell 11.5) x scale")
    var ch := Combat.buff(a.combat, "chill")
    check(not ch.is_empty() and near(float(ch.over.move), -0.2) and int(ch.full) == 120 and near(Combat.move_factor(b.combat), 0.8), "chill -20% for 2 s")

func test_missiles():
    var s = bare(team("nick"), {"nick": lo("nick", 2, {"fireball": 1, "arcane_missiles": 1}, ["arcane_missiles"])})
    no_normals(s)
    no_crit(s)
    place(s, Vector2(360, 700))
    add(s, "goblin", Vector2(300, 600), 500.0)
    var low := add(s, "goblin", Vector2(420, 600), 300.0)
    var ev := run(s, 60)
    var d := of(ev, "damage").filter(func(e): return e.tag == "arcane_missiles")
    check(d.size() == 3 and d.all(func(e): return int(e.target) == int(low.id)), "奥术飞弹: 3 parts at the lowest HP enemy")
    check(d.size() == 3 and int(d[0].amount) == roundi((36 + 11.5) / 3.0 * K), "each part a third of (36 + spell 11.5) x scale")
    check(d.size() == 3 and int(d[1].tick) - int(d[0].tick) == 9, "parts 0.15 s apart")

func test_meteor():
    var s = bare(team("nick"), {"nick": lo("nick", 8, {"fireball": 1, "meteor": 1}, ["meteor"])})
    no_normals(s)
    no_crit(s)
    place(s, Vector2(360, 700))
    add(s, "goblin", Vector2(360, 560))
    add(s, "goblin", Vector2(330, 560))
    var ev := run(s, 30)
    check(of(ev, "skill", "skill", "meteor").is_empty(), "陨石 waits for 3 enemies (or a boss)")
    add(s, "goblin", Vector2(390, 560))
    ev = run(s, 20)
    var c := of(ev, "skill", "skill", "meteor")
    var tell := of(ev, "hero_tell", "skill", "meteor")
    check(c.size() == 1 and tell.size() == 1 and int(tell[0].end_tick) - int(tell[0].start_tick) == 60, "the hint shows for the 1.0 s windup")
    ev.append_array(run(s, 70))
    var d := of(ev, "damage").filter(func(e): return e.tag == "meteor")
    check(d.size() == 3 and int(d[0].amount) == roundi((40 + 17 * 1.05) * K), "3 enemies in r90 take (40 + spell 17.85) x scale")

func test_heal():
    var s = bare(team("penny", "bruno"))
    no_normals(s)
    no_crit(s)
    place(s, Vector2(360, 700))
    var b := hero(s, "bruno")
    add(s, "goblin", Vector2(360, 1200))
    var ev := run(s, 30)
    check(of(ev, "skill", "skill", "heal").is_empty(), "治疗术 waits for an ally under 70%")
    b.hp = 60
    ev = run(s, 20)
    var hl := of(ev, "heal").filter(func(e): return e.tag == "heal")
    check(of(ev, "skill", "skill", "heal").size() == 1 and hl.size() == 1 and int(hl[0].amount) == roundi((25 + 10.5) * HK), "heals (25 + spell 10.5) x heal scale")
    check(b.hp == 60 + roundi((25 + 10.5) * HK), "Bruno back up")

func test_thorns():
    var s = bare(team("penny"), {"penny": lo("penny", 2, {"heal": 1, "thorns": 1}, ["thorns"])})
    no_normals(s)
    no_crit(s)
    place(s, Vector2(360, 700))
    var m := add(s, "goblin", Vector2(360, 550))
    var ev := run(s, 40)
    var d := of(ev, "damage").filter(func(e): return e.tag == "thorns")
    check(d.size() == 1 and int(d[0].amount) == roundi((16 + 11.5) * K), "荆棘 (16 + spell 11.5) x scale")
    check(Combat.stacks(m.combat, "poison") == 1, "and its poison")

func test_blessing():
    var s = bare(team("penny", "bruno"), {"penny": lo("penny", 3, {"heal": 1, "blessing": 1}, ["blessing"])})
    no_normals(s)
    place(s, Vector2(360, 700))
    add(s, "goblin", Vector2(360, 560))
    var ev := run(s, 30)
    var b := hero(s, "bruno")
    check(of(ev, "skill", "skill", "blessing").size() == 1 and near(Combat.stat(s.data, b.combat, "atk_speed"), 1.2)
        and near(Combat.stat(s.data, b.combat, "move_pct"), 0.1), "祝福: the team +20% attack speed, +10% move speed")
    check(s.normal_cd(b) == roundi(72 / 1.2), "the warrior swings every 1.0 s while blessed")

func test_ring():
    var s = bare(team("penny", "bruno"), {"penny": lo("penny", 4, {"heal": 1, "healing_ring": 1}, ["healing_ring"])})
    no_normals(s)
    no_crit(s)
    place(s, Vector2(360, 700))
    var b := hero(s, "bruno")
    var p := hero(s, "penny")
    add(s, "goblin", Vector2(360, 1200))
    b.hp = 40
    p.hp = 40
    var ev := run(s, 300)
    var hl := of(ev, "heal").filter(func(e): return e.tag == "healing_ring" and e.target == "bruno")
    check(of(ev, "skill", "skill", "healing_ring").size() == 1 and hl.size() == 8, "愈合之环: 8 ticks on each hero")
    var one := roundi((40 + 13.0) / 8.0 * HK)
    check(not hl.is_empty() and int(hl[0].amount) == one and int(hl[1].tick) - int(hl[0].tick) == 30, "each tick an eighth of (40 + spell 13) x heal scale, 0.5 s apart")

func test_milestones():
    var c := content()
    check(near(float(row(c, "whirlwind", 3).mana_per_hit), 2) and near(float(row(c, "whirlwind", 5).radius), 110), "旋风斩 3 级 mana per hit, 5 级 r110")
    check(near(float(row(c, "charge", 3).stun_sec), 1.5) and near(float(row(c, "charge", 5).path_ratio), 0.5), "冲锋 3 级 stun 1.5, 5 级 path 50%")
    check(bool(row(c, "war_cry", 3).cleanse_self) and near(float(row(c, "war_cry", 5).team_mana), 10), "战吼 3 级 cleanse, 5 级 +10 mana")
    check(near(float(row(c, "shield_wall", 3).taunt_radius), 150) and near(float(row(c, "shield_wall", 5).buff_sec), 6), "盾墙 3 级 taunt 150, 5 级 6 s")
    check(near(float(row(c, "fireball", 3).school_buff_ratio), 0.45) and near(float(row(c, "fireball", 5).splash_radius), 60), "火球 3 级 burn 45%, 5 级 splash 60")
    check(near(float(row(c, "frost_nova", 3).chill_move), -0.35) and near(float(row(c, "frost_nova", 3).chill_sec), 3) and near(float(row(c, "frost_nova", 5).radius), 140),
        "冰霜新星 3 级 -35% 3 s, 5 级 r140")
    check(int(row(c, "arcane_missiles", 3).hits) == 4 and bool(row(c, "arcane_missiles", 5).retarget), "奥术飞弹 3 级 4 parts, 5 级 retarget")
    check(near(float(row(c, "meteor", 3).fire_ground_sec), 2) and near(float(row(c, "meteor", 5).radius), 110), "陨石 3 级 fire ground 2 s, 5 级 r110")
    check(near(float(row(c, "heal", 3).second_ratio), 0.5) and near(float(row(c, "heal", 5).low_bonus), 0.5), "治疗术 3 级 second ally 50%, 5 级 +50% under 30%")
    check(int(row(c, "thorns", 3).bounces) == 1 and int(row(c, "thorns", 5).bounces) == 2, "荆棘 3 级 1 bounce, 5 级 2")
    check(near(float(row(c, "blessing", 3).team_regen), 3) and near(float(row(c, "blessing", 5).buff_sec), 10), "祝福 3 级 +3 mana/s, 5 级 +2 s")
    check(near(float(row(c, "healing_ring", 3).ring_guard), -0.1) and Combat.parts(c, row(c, "healing_ring", 5)) == 12, "愈合之环 3 级 -10%, 5 级 6 s 12 ticks")
    # In battle: the 3 级 thorns bounces on, the 5 级 whirlwind reaches 110.
    var s = bare(team("penny"), {"penny": lo("penny", 4, {"heal": 1, "thorns": 3}, ["thorns"])})
    no_normals(s)
    place(s, Vector2(360, 700))
    add(s, "goblin", Vector2(360, 560))
    add(s, "goblin", Vector2(420, 540))
    var ev := run(s, 40)
    check(of(ev, "damage").filter(func(e): return e.tag == "thorns").size() == 2, "荆棘 3 级 bounces to a second enemy")
    var w = bare(team("bruno"), {"bruno": lo("bruno", 5, {"whirlwind": 5}, ["whirlwind"])})
    no_normals(w)
    place(w, Vector2(360, 700))
    add(w, "goblin", Vector2(260, 700))
    add(w, "goblin", Vector2(460, 700))
    ev = run(w, 30)
    check(of(ev, "damage").filter(func(e): return e.tag == "whirlwind").size() == 2, "旋风斩 5 级 reaches 100 away (r110)")

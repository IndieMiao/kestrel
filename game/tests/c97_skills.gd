extends SceneTree
# KES-C-97 general skill and buff system (src/battle/combat.gd; data/combat.json, abilities.json,
# buffs.json), design KES-C-93 v3.1 with the owner's plan A (Q-144) and formula (C-93#41):
#   1. data: every unit, kit and row refers to rows and buffs that exist; six open schools, two
#      placeholders; mobs and bosses have no attack or spell power; plan A is the live mana plan
#   2. section 6.1: a level 3 fireball on a fire resist 25 target is 102, its burn 15 a tick, 45
#      in all; the 3.1 levels; physical and heal on the same structure; one shared crit factor;
#      multi-hit splits; shields never crit
#   3. section 7.1: a plan A mage over 20 s casts 9 times at the design's times, mana low 35;
#      the same mage under plan B (only combat.json and the rows change) its 9 casts
#   4. buffs: slow, burn, poison, shield, stun, knockback and taunt with their durations and
#      stacking; bosses: control halved, tenacity after a stun, immune to knockback and taunt,
#      the trial's down buff bypasses all of it; damage taken and bonus sums floored at -90 %,
#      every hit at least 1; the resist table
#   5. battle: enemy warnings carry their row and its numbers (a row changed in data changes the
#      hit), the boss's 越战越急 stacks, the rivet trial's buffs, the archer's arcane bolt
#   "$GODOT_BIN" --headless --path game --script res://tests/c97_skills.gd
const Combat = preload("res://src/battle/combat.gd")
const Content = preload("res://src/battle/battle_content.gd")
const BattleSim = preload("res://src/battle/battle_sim.gd")
const WaveContent = preload("res://tests/lib/wave_content.gd")
const HZ := 60
var failures := 0
var data: Dictionary

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    data = examples(Content.load_all())
    test_data()
    test_formula()
    test_physical_heal()
    test_mage_plan_a()
    test_mage_plan_b()
    test_slow()
    test_dots()
    test_shield()
    test_stun_and_boss()
    test_knockback_taunt()
    test_floors()
    test_battle()
    print("C97_SKILLS failures=", failures)
    quit(1 if failures else 0)

# Content with the design's worked examples (tests/fixtures/c97_examples.json) added.
func examples(c: Dictionary) -> Dictionary:
    var f = JSON.parse_string(FileAccess.get_file_as_string("res://tests/fixtures/c97_examples.json"))
    c.abilities.abilities.merge(f.abilities)
    c.buffs.buffs.merge(f.buffs)
    return c

func unit(side: String, st := {}) -> Dictionary:
    return {"stats": Combat.stats(data, side, st), "buffs": [], "side": side}

func near(a: float, b: float, eps := 0.0001) -> bool:
    return absf(a - b) <= eps

# ---- 1. data ----

func test_data():
    var rows: Dictionary = data.abilities.abilities
    var bufs: Dictionary = data.buffs.buffs
    var sch: Dictionary = data.combat.schools
    var open := sch.keys().filter(func(k): return not sch[k].get("placeholder", false))
    check(open == ["physical", "frost", "fire", "arcane", "nature", "heal"], "six open schools (%s)" % [open])
    check(sch.shadow.placeholder and sch.holy.placeholder, "shadow and holy only hold a place")
    check(sch.frost.buff == "chill" and sch.fire.buff == "burn" and sch.nature.buff == "poison" and sch.physical.buff == "" and sch.arcane.buff == "",
        "frost chills, fire burns, nature poisons")
    for side in ["mob", "boss"]:
        var st := Combat.stats(data, side)
        check(float(st.atk) == 0 and float(st.spell) == 0 and float(st.mana_max) == 0 and float(st.crit) == 0, "%s: no attack or spell power, no mana" % side)
    check(float(Combat.stats(data, "boss").cc_resist) == 0.5 and float(Combat.stats(data, "hero").mana_max) == 100, "boss control relief 50 %, heroes 100 mana")
    check(str(data.combat.mana.plan) == "A", "plan A (冷却为主) is live (Q-144)")
    var refs: Array = []
    for uid in data.battle.units:
        var u: Dictionary = data.battle.units[uid]
        for r in u.get("slots", []):
            refs.append([uid, r])
        for k in ["basic", "trial"]:
            if u.has(k):
                refs.append([uid, u[k]])
        if u.has("aftershock"):
            refs.append([uid, u.aftershock.ability])
        check(not u.has("hit") and not u.has("tell") and not u.has("cd") and not u.has("volley"), "%s: no attack numbers left on the unit" % uid)
    for kid in data.battle.boss_kits:
        var k: Dictionary = data.battle.boss_kits[kid]
        for sid in k.skills:
            refs.append([kid, k.skills[sid]])
        refs.append([kid, k.on_phase])
        for r in k.passives:
            refs.append([kid, r])
        check(not k.has("haste") and not k.has("roar_sec"), "%s: haste and roar are rows now" % kid)
    for x in refs:
        check(rows.has(Combat.ref_id(x[1])), "%s refers to row %s" % [x[0], x[1]])
    for id in rows:
        var a: Dictionary = rows[id]
        if a.has("school"):
            check(sch.has(a.school) and not sch[a.school].get("placeholder", false), "%s: an open school (%s)" % [id, a.school])
        for key in ["applies", "on_break"]:
            for x in a.get(key, []):
                check(bufs.has(str(x.buff)), "%s %s: buff %s exists" % [id, key, x.buff])
        if a.has("on_timeout"):
            check(rows.has(str(a.on_timeout)), "%s: on_timeout row exists" % id)
    for id in sch:
        if str(sch[id].buff) != "":
            check(bufs.has(str(sch[id].buff)), "school %s: buff exists" % id)
    check(bufs.has(str(data.combat.rules.boss.tenacity)), "tenacity buff exists")

# ---- 2. formula ----

func fireball_caster() -> Dictionary:
    # 通用法强 20 + 火系法强 10, two gear pieces +3 % and +5 % damage, 战吼 +15 % on top.
    var c := unit("hero", {"spell": 20, "spell_fire": 10, "dmg_bonus": 0.08})
    Combat.apply_buff(data, c, "ex_war_cry", {"hz": HZ})
    return c

func test_formula():
    var fb := Combat.ability(data, "ex_fireball", 3)
    check(near(float(fb.lm), 1.3) and near(float(fb.school_buff_ratio), 0.45), "level 3: x1.30, the burn milestone 45 %")
    var c := fireball_caster()
    var target := unit("mob", {"res_fire": 25})
    var out := Combat.outgoing(data, fb, c, {"crit": true})
    check(out.size() == 1 and near(float(out[0].value), 127.305) and out[0].crit, "steps 1-3: 69 x 1.23 x 1.5 = 127.305 (%s)" % [out])
    var noc := Combat.outgoing(data, fb, c, {"crit": false})
    check(near(float(noc[0].value), 84.87), "no crit: 84.87")
    var r := Combat.incoming(data, float(out[0].value), "fire", target)
    check(r.total == 102 and r.loss == 102, "6.1: fire resist 25 (x0.8) and round: 102 (%s)" % [r])
    check(near(Combat.resist_factor(data, 25), 0.8), "resist 25: 20 % less")
    Combat.after_hit(data, fb, target, float(out[0].value), {"hz": HZ})
    var burn := Combat.buff(target, "burn")
    check(not burn.is_empty() and near(float(burn.per_tick), 127.305 * 0.45 / 3.0), "burn: 45 % of 127.305 over 3 ticks")
    var ticks: Array = []
    for t in range(4 * HZ):
        for d in Combat.tick_buffs(data, target, HZ).dots:
            ticks.append(Combat.incoming(data, float(d.value), str(d.school), target).total)
    check(ticks == [15, 15, 15], "burn: 15 a tick, 45 in all (%s)" % [ticks])
    check(Combat.buff(target, "burn").is_empty(), "burn gone after 3 s")
    # Section 3.1: 60 / 65 / 69 / 74 / 78 with no bonus and no crit.
    var plain := unit("hero", {"spell": 20, "spell_fire": 10})
    var lv: Array = []
    for k in range(1, 6):
        lv.append(Combat.hit(data, Combat.ability(data, "ex_fireball", k), plain, unit("mob"), {"crit": false}).total)
    check(lv == [60, 65, 69, 74, 78], "3.1 fireball levels 1-5 (%s)" % [lv])
    check(Combat.ability(data, "ex_fireball", 5).has("splash") and not Combat.ability(data, "ex_fireball", 4).has("splash"), "level 5 milestone")
    # Power is never multiplied by the level.
    var p1 := float(Combat.outgoing(data, Combat.ability(data, "ex_fireball", 1), plain, {})[0].value)
    var p5 := float(Combat.outgoing(data, Combat.ability(data, "ex_fireball", 5), plain, {})[0].value)
    check(near(p5 - p1, 30 * 0.6), "level adds only to the base (+18 at level 5)")

func test_physical_heal():
    var w := unit("hero", {"atk": 20, "dmg_bonus": 0.1, "spell": 50})
    var armored := unit("mob", {"armor": 50})
    var ww := Combat.ability(data, "ex_whirlwind", 1)
    var r := Combat.hit(data, ww, w, armored, {"crit": false})
    check(r.total == 19, "physical: (6 + atk 20) x 1.1 x (1 - 50/150) = 19.07 -> 19 (%d)" % r.total)
    check(Combat.hit(data, Combat.ability(data, "ex_whirlwind", 3), w, armored, {"crit": false}).total == 20, "physical level 3: (7.8 + 20) x 1.1 x 2/3 -> 20")
    check(Combat.hit(data, ww, w, armored, {"crit": true}).total == 29, "physical crit x1.5 (28.6 x 1.5 x 2/3 = 28.6) -> 29")
    var pr := unit("hero", {"spell": 10, "spell_heal": 5, "heal_bonus": 0.2, "atk": 99, "spell_fire": 99})
    var hl := Combat.ability(data, "ex_heal", 2)
    var tough := unit("hero", {"armor": 300, "res_fire": 300, "dmg_taken": 0.5})
    var h := Combat.hit(data, hl, pr, tough, {"crit": true})
    check(h.heal == 68 and h.loss == 0, "heal: (20 x 1.15 + 10 + 5) x 1.2 x 1.5 = 68.4 -> 68, no resist or damage taken (%s)" % [h])
    var half := unit("hero", {"heal_taken": 0.5})
    check(Combat.hit(data, hl, pr, half, {"crit": true}).heal == 34, "heal taken 0.5 -> 34")
    # One crit factor for physical, spells and heals; talents up to 2.0, never past it.
    var big := unit("hero", {"atk": 20, "crit_mult": 2.0, "spell_heal": 0})
    check(near(float(Combat.outgoing(data, ww, big, {"crit": true})[0].value), 26 * 2.0), "crit 2.0 (talents) on physical")
    check(near(float(Combat.outgoing(data, hl, big, {"crit": true})[0].value), 23 * 2.0), "the same 2.0 on a heal")
    var over := unit("hero", {"atk": 20, "crit_mult": 2.5})
    check(near(float(Combat.outgoing(data, ww, over, {"crit": true})[0].value), 26 * 2.0), "crit never past 2.0")
    # Multi-hit: base and power split evenly, each part its own crit.
    var mage := unit("hero", {"spell": 30, "crit": 0.5})
    var rng := RandomNumberGenerator.new()
    rng.seed = 7
    var parts := Combat.outgoing(data, Combat.ability(data, "ex_missiles", 1), mage, {"rng": rng})
    check(parts.size() == 3 and parts.all(func(p): return near(float(p.value), 20.0) or near(float(p.value), 30.0)), "3 hits of (30 + 30) / 3, crits x1.5 (%s)" % [parts])
    # A shield works like a heal and never crits.
    var sh := Combat.ability(data, "ex_ward", 1)
    var t := unit("hero")
    Combat.apply_buff(data, t, "shield", {"hz": HZ, "ability": sh, "caster": pr})
    check(int(Combat.buff(t, "shield").absorb) == 42, "shield: (20 + 10 + 5) x 1.2 = 42, no crit (%s)" % [Combat.buff(t, "shield").get("absorb")])
    var o := Combat.outgoing(data, sh, pr, {"crit": true})
    check(not o[0].crit, "a shield row never crits")
    # Mobs and bosses: no power, no crit, the hit is the base (x the stage scale).
    var g := Combat.ability(data, "goblin_strike", 1)
    var mob := unit("mob")
    check(near(float(Combat.outgoing(data, g, mob, {"scale": 1.2, "crit": true})[0].value), 7 * 1.2), "goblin strike: 7 x stage 1.2, never crits")

# ---- 3. mana, cooldown, priority ----

func run_mage(slots: Array, sec := 20.0) -> Dictionary:
    var c := Combat.caster(data, Combat.stats(data, "hero"), slots, "caster", "hero", HZ)
    var casts: Array = []
    for t in range(roundi(sec * HZ) + 1):
        var r := Combat.think(data, c, t, func(_a): return true)
        if not r.is_empty():
            casts.append([str(r.ability.id), float(t) / HZ])
    return {"casts": casts, "low": float(c.mana_low), "caster": c}

func test_mage_plan_a():
    var r := run_mage(["ex_meteor", "ex_frost_nova", "ex_fireball"])
    var want := [["ex_meteor", 0.0], ["ex_frost_nova", 0.5], ["ex_fireball", 1.0], ["ex_fireball", 5.0], ["ex_fireball", 9.0],
        ["ex_frost_nova", 10.5], ["ex_fireball", 13.0], ["ex_fireball", 17.0], ["ex_meteor", 18.0]]
    print("C97_PLAN_A ", r.casts, " low=", r.low)
    check(r.casts == want, "7.1 plan A: 9 casts at 0 / 0.5 / 1 / 5 / 9 / 10.5 / 13 / 17 / 18 s (%s)" % [r.casts])
    check(near(r.low, 35.0, 0.01), "mana low about 35 (%.2f)" % r.low)
    var plan: Dictionary = Combat.mana_plan(data)
    for id in ["ex_meteor", "ex_frost_nova", "ex_fireball"]:
        var a: Dictionary = data.abilities.abilities[id]
        check(float(a.mana_cost) >= float(plan.cost[0]) and float(a.mana_cost) <= float(plan.cost[1])
            and float(a.cooldown) >= float(plan.cooldown[0]) and float(a.cooldown) <= float(plan.cooldown[1]), "%s inside plan A's cost and cooldown range" % id)
    # Gap: never two casts within 0.5 s; a stunned caster casts nothing, its mana still comes back.
    var stunned := Combat.caster(data, Combat.stats(data, "hero"), ["ex_fireball"], "caster", "hero", HZ)
    Combat.apply_buff(data, stunned, "stun", {"hz": HZ, "duration": 2.0})
    stunned.mana = 50.0
    var n := 0
    for t in range(HZ):
        Combat.tick_buffs(data, stunned, HZ)
        n += 0 if Combat.think(data, stunned, t, func(_a): return true).is_empty() else 1
    check(n == 0 and near(float(stunned.mana), 50.0 + 2.5 * 3, 0.01), "stunned: no cast, mana still comes back every 0.25 s (%.1f)" % float(stunned.mana))
    # No target in range: the slot is skipped, the next one goes.
    var c := Combat.caster(data, Combat.stats(data, "hero"), ["ex_meteor", "ex_fireball"], "caster", "hero", HZ)
    var got := Combat.think(data, c, 0, func(a): return a.id != "ex_meteor")
    check(not got.is_empty() and got.ability.id == "ex_fireball" and float(c.mana) == 85.0, "no fit target for the first: the next slot")
    # A downed hero neither casts nor regenerates.
    var down := Combat.caster(data, Combat.stats(data, "hero"), ["ex_fireball"], "caster", "hero", HZ)
    down.mana = 10.0
    for t in range(HZ):
        Combat.think(data, down, t, func(_a): return true, false)
    check(float(down.mana) == 10.0, "downed: mana kept as it was")
    # Warrior: 5 a second plus 6 a normal hit (plan A).
    var w := Combat.caster(data, Combat.stats(data, "hero"), ["ex_whirlwind"], "warrior", "hero", HZ)
    check(float(w.regen) == 5.0 and float(w.on_hit) == 6.0, "warrior regen 5/s and 6 a hit")
    w.mana = 0.0
    Combat.on_basic_hit(w)
    check(float(w.mana) == 6.0, "a normal hit gives the warrior 6 mana")

func test_mage_plan_b():
    var keep: String = data.combat.mana.plan
    data.combat.mana.plan = "B"
    var r := run_mage(["ex_meteor_b", "ex_frost_nova_b", "ex_fireball_b"])
    data.combat.mana.plan = keep
    var want := [["ex_meteor_b", 0.0], ["ex_frost_nova_b", 0.5], ["ex_fireball_b", 1.0], ["ex_fireball_b", 3.5], ["ex_frost_nova_b", 5.0],
        ["ex_meteor_b", 9.0], ["ex_frost_nova_b", 12.0], ["ex_meteor_b", 16.0], ["ex_frost_nova_b", 19.0]]
    print("C97_PLAN_B ", r.casts, " low=", r.low)
    check(r.casts == want, "7.1 plan B (tuned): the same system, 9 casts (%s)" % [r.casts])

# ---- 4. buffs ----

func test_slow():
    var m := unit("mob")
    Combat.after_hit(data, Combat.ability(data, "ex_frost_nova", 1), m, 20.0, {"hz": HZ})
    check(near(Combat.move_factor(m), 0.8) and int(Combat.buff(m, "chill").left) == 2 * HZ, "frost chills: -20 % for 2 s")
    for t in range(HZ):
        Combat.tick_buffs(data, m, HZ)
    Combat.after_hit(data, Combat.ability(data, "ex_frost_nova", 1), m, 20.0, {"hz": HZ})
    check(int(Combat.buff(m, "chill").left) == 2 * HZ and near(Combat.move_factor(m), 0.8), "refresh: time full again, no stronger")
    for t in range(2 * HZ):
        Combat.tick_buffs(data, m, HZ)
    check(Combat.buff(m, "chill").is_empty() and Combat.move_factor(m) == 1.0, "gone after 2 s")
    var b := unit("boss")
    Combat.apply_buff(data, b, "chill", {"hz": HZ})
    check(near(Combat.move_factor(b), 0.9) and int(Combat.buff(b, "chill").left) == 2 * HZ, "a boss is slowed half as much (-10 %), as long")

func test_dots():
    # Burn: refresh, a stronger value replaces the old one.
    var m := unit("mob")
    Combat.apply_buff(data, m, "burn", {"hz": HZ, "value": 100.0})
    check(near(float(Combat.buff(m, "burn").per_tick), 10.0), "burn 30 % of 100 over 3 ticks")
    for t in range(HZ):
        Combat.tick_buffs(data, m, HZ)
    Combat.apply_buff(data, m, "burn", {"hz": HZ, "value": 50.0})
    var bn := Combat.buff(m, "burn")
    check(near(float(bn.per_tick), 10.0) and int(bn.left) == 3 * HZ and m.buffs.size() == 1, "weaker burn: the old value stays, the time refreshes")
    Combat.apply_buff(data, m, "burn", {"hz": HZ, "value": 200.0})
    check(near(float(Combat.buff(m, "burn").per_tick), 20.0), "stronger burn replaces it")
    var fire := unit("mob")
    Combat.after_hit(data, Combat.ability(data, "ex_fireball", 1), fire, 60.0, {"hz": HZ, "dot": true})
    check(Combat.buff(fire, "burn").is_empty(), "damage over time puts no burn of its own")
    # Poison: stacks to 5, each stack adds a share.
    var p := unit("mob")
    for k in range(7):
        Combat.apply_buff(data, p, "poison", {"hz": HZ, "value": 40.0})
    var ps := Combat.buff(p, "poison")
    check(int(ps.stacks) == 5 and int(ps.left) == 4 * HZ, "poison: at most 5 stacks, time refreshed")
    var dots: Array = []
    for t in range(5 * HZ):
        for d in Combat.tick_buffs(data, p, HZ).dots:
            dots.append(Combat.incoming(data, float(d.value), str(d.school), p).total)
    check(dots == [10, 10, 10, 10], "poison: 20 %% of 40 over 4 ticks x 5 stacks = 10 a tick (%s)" % [dots])
    var res := unit("mob", {"res_nature": 100})
    Combat.apply_buff(data, res, "poison", {"hz": HZ, "value": 40.0})
    var one: Array = []
    for t in range(5 * HZ):
        for d in Combat.tick_buffs(data, res, HZ).dots:
            one.append(Combat.incoming(data, float(d.value), str(d.school), res).total)
    check(one == [1, 1, 1, 1], "each tick through the target's resist (x0.5) and at least 1 (%s)" % [one])

func test_shield():
    var t := unit("hero")
    Combat.apply_buff(data, t, "shield", {"hz": HZ, "amount": 30})
    var a := Combat.incoming(data, 20.0, "physical", t)
    check(a.total == 20 and a.absorbed == 20 and a.loss == 0, "shield 30 soaks a 20")
    var b := Combat.incoming(data, 20.0, "physical", t)
    check(b.absorbed == 10 and b.loss == 10 and Combat.buff(t, "shield").is_empty(), "then 10 more and it is gone")
    var f := unit("hero")
    Combat.apply_buff(data, f, "shield", {"hz": HZ, "amount": 30, "only": ["fire"]})
    check(Combat.incoming(data, 20.0, "physical", f).absorbed == 0 and Combat.incoming(data, 20.0, "fire", f).absorbed == 20, "a fire-only shield lets physical through")
    var g := unit("hero")
    Combat.apply_buff(data, g, "shield", {"hz": HZ, "amount": 30})
    for k in range(6 * HZ):
        Combat.tick_buffs(data, g, HZ)
    check(Combat.buff(g, "shield").is_empty(), "a shield lasts 6 s")

func test_stun_and_boss():
    var m := unit("mob")
    Combat.apply_buff(data, m, "stun", {"hz": HZ})
    check(Combat.effect_left(m, "stun") == HZ, "stun 1 s on a mob")
    var b := unit("boss")
    Combat.apply_buff(data, b, "stun", {"hz": HZ, "duration": 2.0})
    check(Combat.effect_left(b, "stun") == HZ, "a boss: stun 2 s halved to 1 s")
    Combat.apply_buff(data, b, "root", {"hz": HZ})
    check(Combat.effect_left(b, "root") == HZ, "root halved too")
    for t in range(HZ):
        Combat.tick_buffs(data, b, HZ)
    check(not Combat.has_effect(b, "stun") and not Combat.buff(b, "tenacity").is_empty(), "after the stun: 6 s of tenacity")
    var r := Combat.apply_buff(data, b, "stun", {"hz": HZ})
    check(not r.ok and r.reason == "tenacity" and not Combat.has_effect(b, "stun"), "tenacity: no stun")
    check(not Combat.apply_buff(data, b, "root", {"hz": HZ}).ok, "tenacity: no root either")
    var down := Combat.apply_buff(data, b, "ogre_down", {"hz": HZ})
    check(down.ok and Combat.effect_left(b, "stun") == 3 * HZ, "the trial's down (不减免) takes in full despite tenacity")
    for t in range(6 * HZ):
        Combat.tick_buffs(data, b, HZ)
    check(Combat.buff(b, "tenacity").is_empty(), "tenacity runs out")
    check(Combat.buff(b, "ogre_down").is_empty() and Combat.buff(b, "tenacity").is_empty(), "the down leaves no tenacity")
    check(Combat.apply_buff(data, b, "stun", {"hz": HZ}).ok, "after tenacity a stun takes again")

func test_knockback_taunt():
    var smash := Combat.ability(data, "ex_smash", 1)
    var mob := unit("mob")
    var kb := Combat.displace(data, smash, Vector2(100, 100), mob, Vector2(100, 160), HZ)
    check(not kb.immune and kb.offset.is_equal_approx(Vector2(0, 80)) and int(kb.ticks) == 12, "knockback: 80 away from the caster in 0.2 s")
    var hero := unit("hero")
    check(not Combat.displace(data, smash, Vector2.ZERO, hero, Vector2(30, 40), HZ).immune, "heroes can be knocked back")
    var boss := unit("boss")
    var kb2 := Combat.displace(data, smash, Vector2(100, 100), boss, Vector2(100, 160), HZ)
    check(kb2.immune and kb2.offset == Vector2.ZERO, "bosses are immune to knockback")
    check(Combat.apply_buff(data, mob, "taunt", {"hz": HZ}).ok and not Combat.apply_buff(data, boss, "taunt", {"hz": HZ}).ok, "taunt: mobs yes, bosses immune")

func test_floors():
    # Damage taken: summed, at least -90 %.
    var t := unit("mob", {"dmg_taken": -0.7})
    Combat.apply_buff(data, t, "shield_wall", {"hz": HZ})
    check(near(Combat.taken_factor(data, t), 0.1), "-70 % and 盾墙 -40 % add up past -90 %: floored at x0.1")
    check(Combat.incoming(data, 50.0, "physical", t).total == 5, "50 x 0.1 = 5")
    check(Combat.incoming(data, 3.0, "physical", t).total == 1, "3 x 0.1 rounds to 0: at least 1")
    var e := unit("mob")
    Combat.apply_buff(data, e, "expose", {"hz": HZ})
    Combat.apply_buff(data, e, "shield_wall", {"hz": HZ})
    check(near(Combat.taken_factor(data, e), 0.8) and Combat.incoming(data, 100.0, "physical", e).total == 80, "盾墙 -40 % and 易伤 +20 %: x0.8")
    # Damage bonus: summed once (3 % + 5 % + 15 % = x1.23), at least -90 %.
    check(near(float(Combat.outgoing(data, Combat.ability(data, "ex_fireball", 1), fireball_caster(), {})[0].value), 60 * 1.23), "bonuses add, then multiply once")
    var weak := unit("hero", {"spell": 30, "dmg_bonus": -1.5})
    check(near(float(Combat.outgoing(data, Combat.ability(data, "ex_fireball", 1), weak, {})[0].value), 6.0), "bonus floored at -90 %: x0.1")
    # Resist table (design 6): -50 x1.5, 0 x1, 25 x0.8, 50 x2/3, 100 x0.5, 200 x1/3, 300 and up x0.25.
    var want := {-50: 150, 0: 100, 25: 80, 50: 67, 100: 50, 200: 33, 300: 25, 1000: 25, -80: 150}
    for r in want:
        check(roundi(100.0 * Combat.resist_factor(data, float(r))) == int(want[r]), "resist %d: 100 -> %d" % [r, want[r]])
    var wall := unit("mob", {"armor": 1000})
    check(Combat.incoming(data, 1.0, "physical", wall).total == 1, "a hit is always at least 1")

# ---- 5. battle ----

func first(s, type: String, cond := func(_e): return true, max_ticks := 3000) -> Dictionary:
    for i in range(max_ticks):
        s.step()
        for e in s.drain_events():
            if e.type == type and cond.call(e):
                return e
    return {}

# Steps s with the squad kept dist below the first living uid until an event of type matching cond.
func near_unit(s, uid: String, dist: float, type: String, cond := func(_e): return true, max_ticks := 600) -> Dictionary:
    for i in range(max_ticks):
        var m = null
        for x in s.mobs:
            if x.unit == uid and x.hp > 0:
                m = x
                break
        if m != null:
            var p: Vector2 = m.p + Vector2(0, dist)
            s.center = p
            s.goal = p
            for h in s.heroes:
                h.p = p
        s.step()
        for e in s.drain_events():
            if e.type == type and cond.call(e):
                return e
    return {}

func test_battle():
    # A goblin's warning comes from its row: 7 x the stage's 1.2 = 8; the same row at 70 hits 84.
    var s = BattleSim.new({}, "pine_01", {"seed": 1, "upgrades": false})
    var w := near_unit(s, "goblin", 30, "warn", func(e): return str(e.get("ability", "")) == "goblin_strike")
    check(not w.is_empty() and int(w.damage) == 8 and str(w.school) == "physical", "goblin strike from its row: 8 (%s)" % [w.get("damage")])
    var c := Content.load_all()
    c.abilities.abilities.goblin_strike.base = 70
    var s2 = BattleSim.new(c, "pine_01", {"seed": 1, "upgrades": false})
    var w2 := near_unit(s2, "goblin", 30, "warn", func(e): return str(e.get("ability", "")) == "goblin_strike")
    check(not w2.is_empty() and int(w2.damage) == 84, "the row changed in data: 70 x 1.2 = 84 (%s)" % [w2.get("damage")])
    # The archer's normal attack is an arcane bolt; the hero takes it through Combat.incoming.
    var a = BattleSim.new({}, "pine_02", {"seed": 2, "upgrades": false})
    var bolt := near_unit(a, "archer", 200, "mob_bolt")
    check(not bolt.is_empty(), "an archer looses a bolt on 1-2")
    var arch = a.find_mob(int(bolt.get("target", -1)))
    check(arch != null and a.basic_of(a.unit(arch)).school == "arcane" and a.bolts.size() == 1 and str(a.bolts[0].school) == "arcane",
        "the bolt is arcane (the old 法术)")
    # The boss's 越战越急: one boss_haste stack at 30 s, one more every 10 s, at most 7.
    var b = BattleSim.new({}, "pine_05", {"seed": 1, "upgrades": false})
    b.step()
    var boss = b.find_mob(b.boss_id)
    check(boss.combat.side == "boss" and Combat.stacks(boss.combat, "boss_haste") == 0, "no haste at the start")
    b.tick_count = 30 * HZ - 1
    b.step()
    check(Combat.stacks(boss.combat, "boss_haste") == 1 and near(b.haste_mult(), 0.92), "30 s: one stack, x0.92")
    b.tick_count = 200 * HZ
    b._passives(boss)
    check(Combat.stacks(boss.combat, "boss_haste") == 7 and near(b.haste_mult(), 0.45), "level 2 timer: 7 stacks, floor 0.45 on 1-5")
    # The rivet trial: damage taken -70 % while it runs; both rivets broken: stunned 3 s at +50 %.
    var t = BattleSim.new(WaveContent.load_all(), "pine_03", {"seed": 1, "upgrades": false})
    for w0 in t.waves:
        w0.spawned = true
        w0.cleared = true
    t.waves.append({"index": t.waves.size(), "at_tick": 0, "units": {}, "pattern": "boss", "spawned": true, "alive": 1, "cleared": false, "has_guard": false})
    var o: Dictionary = t._make_enemy("ogre", Vector2(360, 950), t.waves.size() - 1)
    t.mobs.append(o)
    t._start_trial(o, t.ab(t.unit(o).trial))
    check(not Combat.buff(o.combat, "ogre_trial_guard").is_empty() and near(t._defense(o, Vector2(360, 900), false, false)[0], 0.3), "trial: x0.3 from its buff")
    for r in o.trial.rivets:
        r.hold = int(o.trial.hold)
        r.broken = true
    t._advance_trial(o)
    check(o.trial == null and Combat.buff(o.combat, "ogre_trial_guard").is_empty() and o.stun == 180
        and near(t._defense(o, Vector2(360, 900), false, false)[0], 1.5), "broken: the guard comes off, ogre_down stuns 3 s at x1.5")
    for k in range(180):
        t._move_mobs()
    check(o.stun == 0 and Combat.buff(o.combat, "tenacity").is_empty() and near(t._defense(o, Vector2(360, 900), false, false)[0], 1.0),
        "after the down: x1 again, no tenacity (不减免)")

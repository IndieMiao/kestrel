extends SceneTree
# KES-C-138 the second batch of gear affixes (design KES-C-134 v2 section 6, P-A; the owner picked A in
# Q-193; values in docs/plans/C-138.md):
#   - the table: 38 affixes, the first 28 as before; each new one rolls on its slots (and only there) at
#     Lv1 and Lv10 inside its range, with its blue-name prefix; each slot's old affixes come up less often
#     by their weight share;
#   - the six data-only ones on a hero in a real dungeon run (DungeonSim + HeroSkills.setup): 暴击伤害
#     raises crit_mult and stops at combat.json's 2.0, 治疗效果 / 治疗暴击 / 灼烧 / 护盾 add to their stats,
#     冰冷减速 stops at 0.5; a forced crit and a heal take them;
#   - 对精英和首领伤害: a hero's hit on an elite and on the boss carries it (joined to step 2's sum), on a
#     common enemy and from a hero without it not; over a whole run the hero lands more on elites;
#   - 击杀回血: the hero whose hit felled an enemy heals that much ("heal", tag kill_heal); a kill nobody
#     landed and a hero without it heal nobody; a down hero is not raised;
#   - 寻宝: one quality more with the team's chance (summed over the fielded heroes, at most 30 %), on the
#     props' gear and on the elites' drops (their row carries the chance, the settlement rolls it); no
#     chance, no roll (the random stream as before);
#   - 拾取金币: the coins picked up x (1 + the team's share, at most 50 %), the part of a coin left over
#     carried to the next pickup; the run's coins and haul hold it;
#   - the hero page: the new affixes' names and numbers in the item detail and the comparison (percentages
#     with %, 击杀回血 whole), short names that fit a comparison chip at 24 px, the school-bound ones grey
#     for a hero with no skill of that school; drawn by the game's view with no text under 24 px;
#   - a real 0.6.0 save (tests/fixtures/c122_profile_060.sav) opens without a notice, items with the new
#     affixes are booked on it, and after a restart they are there with the rest as it was.
#   godot --headless --path game --script res://tests/c138_affixes.gd
const Showcase = preload("res://src/meta/showcase.gd")
const Content = preload("res://src/battle/battle_content.gd")
const DungeonSim = preload("res://src/battle/dungeon_sim.gd")
const DungeonLoot = preload("res://src/battle/dungeon_loot.gd")
const HeroSkills = preload("res://src/battle/hero_skills.gd")
const Combat = preload("res://src/battle/combat.gd")
const Gear = preload("res://src/meta/gear.gd")
const Profile = preload("res://src/meta/profile.gd")
const SaveStore = preload("res://src/meta/save_store.gd")
const BattleFlow = preload("res://src/ui/battle_flow.gd")
const Unlocks = preload("res://src/meta/unlocks.gd")
const HeroPath = preload("res://tests/lib/hero_path.gd")
const Slots = preload("res://tests/lib/slots.gd")
const UiProbe = preload("res://tests/lib/ui_probe.gd")
const ROOT := "user://c138"
const SETTINGS := "user://c138/settings.cfg"
const TEAM := {"lead": "bruno", "aids": ["nick", "penny"]}     # three fielded heroes on every stage here
const NEW := ["crit_dmg", "heal_bonus", "heal_crit", "burn", "chill", "shield", "elite_dmg", "kill_heal", "find", "gold_find"]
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
    test_data_only()
    test_elite()
    test_elite_run()
    test_kill_heal()
    test_find()
    test_find_drops()
    test_gold_find()
    test_detail()
    await test_screen()
    test_save_060()
    Unlocks.all_open = false
    wipe(ROOT)
    print("C138_AFFIXES failures=%d checks=%d" % [failures, checks])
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

# A hand-made item of type t at level with affixes [[id, v]].
func make(t: String, level: int, q: int, affixes: Array, extra := {}) -> Dictionary:
    var td: Dictionary = Gear.type_def(data, t)
    var it := {"type": t, "slot": str(td.slot), "level": level, "q": q, "lean": str(td.get("lean", "phys")), "base": {},
        "affixes": affixes, "fixed": [], "name": str(td.name), "lock": false, "new": true}
    it.merge(extra, true)
    return it

# A dungeon run on stage (tick 1 done: the packs stand, the elites are promoted).
func sim(stage: String, seed := 1, opts := {}) -> DungeonSim:
    var o := {"dungeon_seed": seed, "team": TEAM, "heroes": HeroPath.stage_heroes(stage, data), "seed": seed}
    o.merge(opts, true)
    var s := DungeonSim.new(data, stage, o)
    s.step()
    return s

func ids_of(_stage: String) -> Array:
    return [TEAM.lead] + TEAM.aids

# ---- the table ----

func test_table():
    var c := Gear.cfg(data)
    check(c.affixes.size() == 38 and Array(c.affixes.keys()).slice(28) == NEW, "38 affixes, the ten new ones last: %s" % [Array(c.affixes.keys()).slice(28)])
    var want := {"crit_dmg": ["main", "neck", "ring"], "heal_bonus": ["main", "off", "neck"], "heal_crit": ["head", "neck", "ring"],
        "burn": ["main", "off", "neck", "ring"], "chill": ["shoulder", "off", "ring"], "shield": ["chest", "off", "shoulder"],
        "elite_dmg": ["main", "neck", "ring"], "kill_heal": ["main", "ring", "chest"], "find": ["head", "neck", "ring"],
        "gold_find": ["feet", "neck", "ring"]}
    var rng := RandomNumberGenerator.new()
    rng.seed = 138
    var seen := {}          # affix -> {slot: n}
    var bad: Array = []
    for level in [1, 10]:
        for slot in c.slots:
            for i in range(700):
                var it := Gear.roll_item(rng, data, {"level": level, "q": Gear.YELLOW, "slot": slot}, ["warrior", "mage", "priest"])
                for row in it.affixes:
                    var id := str(row[0])
                    if not NEW.has(id):
                        continue
                    if not seen.has(id):
                        seen[id] = {}
                    seen[id][slot] = int(seen[id].get(slot, 0)) + 1
                    var r: Array = Gear.range_at(c.affixes[id], level)
                    if float(row[1]) < float(r[0]) - 0.0006 or float(row[1]) > float(r[1]) + 0.0006:
                        bad.append([id, level, row[1], r])
    for id in NEW:
        var got: Array = seen.get(id, {}).keys()
        got.sort()
        var w: Array = want[id].duplicate()
        w.sort()
        check(got == w, "%s rolls on %s (got %s)" % [id, w, got])
    check(bad.is_empty(), "every rolled value inside its Lv1 / Lv10 range: %s" % [bad.slice(0, 4)])
    # A blue item named by its first affix: the new prefixes are used.
    var names := {}
    for i in range(3000):
        var it := Gear.roll_item(rng, data, {"level": 5, "q": Gear.BLUE, "slot": "ring"}, ["mage"])
        if NEW.has(str(it.affixes[0][0])):
            names[str(it.affixes[0][0])] = str(it.name)
    check(str(names.get("find", "")).begins_with("寻宝者的") and str(names.get("gold_find", "")).begins_with("贪婪的") and str(names.get("crit_dmg", "")).begins_with("残暴的"),
        "blue names with the new prefixes: %s" % [names])
    # Each slot's old affixes: their weight share of the pool (no lean) is what the design's ~20 % drop means.
    var old_n := 28
    var shares := []
    for slot in c.slots:
        var pool := Gear.affix_pool(data, slot, "", [])
        var tot := 0.0
        var old := 0.0
        for p in pool:
            tot += float(p[1])
            if Array(c.affixes.keys()).find(p[0]) < old_n:
                old += float(p[1])
        shares.append([slot, snappedf(old / tot, 0.001)])
        check(old / tot >= 0.65 and old / tot < 1.0, "%s: the old affixes keep %.0f%% of the pool" % [slot, old / tot * 100.0])
    var mean := 0.0
    for x in shares:
        mean += float(x[1]) / shares.size()
    check(absf(mean - 0.8) < 0.03, "over the eight slots the old affixes come up about 20%% less: they keep %.1f%%" % (mean * 100.0))
    print("C138 old affix share by slot: ", shares, " mean ", snappedf(mean, 0.001))

# ---- the six data-only ones ----

func test_data_only():
    var kit := {"nick": [make("wand", 10, 2, [["crit_dmg", 0.15], ["burn", 0.25], ["heal_bonus", 0.09]]),
            make("ring", 10, 2, [["crit_dmg", 0.14], ["chill", 0.05], ["heal_crit", 0.04]]),
            make("shield", 10, 1, [["shield", 0.12], ["chill", 0.05]], {"lean": "spell"}),
            make("necklace", 10, 1, [["crit_dmg", 0.15]]), make("ring", 10, 1, [["crit_dmg", 0.15]])]}
    var s := sim("pine_01", 3, {"team": {"lead": "nick", "aids": ["bruno", "penny"]}, "kit": kit})
    var h := HeroSkills.hero(s, "nick")
    var plain := sim("pine_01", 3, {"team": {"lead": "nick", "aids": ["bruno", "penny"]}})
    var p := HeroSkills.hero(plain, "nick")
    var st := func(x, k): return Combat.stat(data, x.combat, k)
    check(near(st.call(h, "crit_mult"), 2.0) and near(st.call(p, "crit_mult"), 1.5), "暴击伤害 +59%% on 1.5 stops at combat.json's 2.0: %.3f (without %.3f)" % [st.call(h, "crit_mult"), st.call(p, "crit_mult")])
    check(near(st.call(h, "burn_pct") - st.call(p, "burn_pct"), 0.25), "灼烧伤害 +25%%: %.3f" % st.call(h, "burn_pct"))
    check(near(st.call(h, "heal_crit") - st.call(p, "heal_crit"), 0.04), "治疗暴击 +4%%")
    check(near(st.call(h, "shield_pct") - st.call(p, "shield_pct"), 0.12), "护盾强度 +12%%")
    check(near(float(h.combat.stats.heal_bonus) - float(p.combat.stats.heal_bonus), 0.09), "治疗效果 +9%%")
    check(near(st.call(h, "chill_pct"), minf(0.5, st.call(p, "chill_pct") + 0.10)), "冰冷减速 +10%%, at most 0.5: %.3f" % st.call(h, "chill_pct"))
    # 冰冷减速's cap: 12 pieces' worth stops at 0.5.
    var many: Array = []
    for i in range(12):
        many.append(make("ring", 10, 1, [["chill", 0.05]]))
    var s2 := sim("pine_01", 3, {"team": {"lead": "nick", "aids": ["bruno", "penny"]}, "kit": {"nick": many}})
    check(near(Combat.stat(data, HeroSkills.hero(s2, "nick").combat, "chill_pct"), 0.5), "冰冷减速 stops at combat.json's 0.5")
    # A forced crit takes the higher multiplier; a heal takes 治疗效果.
    var fb := Combat.ability(data, "fireball")
    var a: float = float(Combat.outgoing(data, fb, h.combat, {"crit": true})[0].value) / float(Combat.outgoing(data, fb, h.combat, {"crit": false})[0].value)
    check(near(a, 2.0, 0.001), "a crit with 暴击伤害 x2.0: %.3f" % a)
    var hl := Combat.ability(data, "heal")
    var h1: float = float(Combat.outgoing(data, hl, h.combat, {"crit": false})[0].value)
    var h0: float = float(Combat.outgoing(data, hl, p.combat, {"crit": false})[0].value)
    var bh := 1.0 + float(p.combat.stats.heal_bonus)
    check(h1 > h0 and near(h1 / h0, (bh + 0.09) / bh, 0.002), "a heal with 治疗效果 +9%%: %.1f -> %.1f" % [h0, h1])

# ---- 对精英和首领伤害 ----

func test_elite():
    var kit := {}
    var ids := ids_of("pine_02")
    kit[ids[0]] = [make("sword", 10, 1, [["elite_dmg", 0.12]])]
    var s := sim("pine_02", 2, {"kit": kit})
    var h := HeroSkills.hero(s, ids[0])
    var other := HeroSkills.hero(s, ids[1])
    var el: Array = s.mobs.filter(func(m): return m.has("elite"))
    var common: Array = s.mobs.filter(func(m): return not m.has("elite") and not s.is_boss(m))
    check(not el.is_empty() and not common.is_empty(), "1-2 has elites and common enemies")
    if el.is_empty() or common.is_empty():
        return
    var bf := 1.0 + maxf(float(data.combat.rules.bonus_floor), Combat.stat(data, h.combat, "dmg_bonus"))
    var on_e: float = float(HeroSkills.hit(s, h, el[0], "normal", 100.0, "normal", {"normal": true}).base)
    var on_c: float = float(HeroSkills.hit(s, h, common[0], "normal", 100.0, "normal", {"normal": true}).base)
    var by_o: float = float(HeroSkills.hit(s, other, el[0], "normal", 100.0, "normal", {"normal": true}).base)
    check(near(on_e, 100.0 * (bf + 0.12) / bf, 0.001), "on an elite: 100 -> %.2f (step 2 sum %.3f + 0.12)" % [on_e, bf - 1.0])
    check(near(on_c, 100.0) and near(by_o, 100.0), "a common enemy, and a hero without it: 100 (%.2f, %.2f)" % [on_c, by_o])
    var on_x: float = float(HeroSkills.hit(s, h, el[0], "whirlwind", 100.0, "skill", {"school": "physical", "extra": 0.2}).base)
    check(near(on_x, 100.0 * (bf + 0.2 + 0.12) / (bf + 0.2), 0.001), "a skill with its own +20%% share: the sum is B + 0.2 + 0.12 (%.2f)" % on_x)
    # The boss (1-3's).
    var k3 := {}
    var i3 := ids_of("pine_03")
    k3[i3[0]] = [make("ring", 10, 1, [["elite_dmg", 0.10]])]
    var s3 := sim("pine_03", 1, {"kit": k3})
    var boss = s3.find_mob(s3.boss_id)
    check(boss != null, "1-3 has its boss")
    if boss != null:
        var h3 := HeroSkills.hero(s3, i3[0])
        var b3 := 1.0 + maxf(float(data.combat.rules.bonus_floor), Combat.stat(data, h3.combat, "dmg_bonus"))
        check(near(float(HeroSkills.hit(s3, h3, boss, "normal", 100.0, "skill", {}).base), 100.0 * (b3 + 0.10) / b3, 0.001), "on the boss: +10%% joined to step 2")

# Through the sim's own damage step (BattleSim._apply: armour, the hero's level, rounding): the same
# normal attack of the lead on the same elite, with and without 对精英 +12%; the HP it takes.
func test_elite_run():
    var ids := ids_of("pine_02")
    var kit := {}
    kit[ids[0]] = [make("sword", 10, 1, [["elite_dmg", 0.12]])]
    var got := []
    for k in range(2):
        var s := sim("pine_02", 5, {"kit": kit} if k == 1 else {})
        var h := HeroSkills.hero(s, ids[0])
        var m: Dictionary = s.mobs.filter(func(x): return x.has("elite"))[0]
        m.hp = 100000
        var hp0 := int(m.hp)
        var r := HeroSkills.hit(s, h, m, "normal", 300.0, "normal", {"normal": true, "crit": false})
        s._apply([r])
        got.append(hp0 - int(m.hp))
    check(got[0] > 0 and got[1] > got[0] and absf(float(got[1]) / float(got[0]) - 1.12) < 0.03, "the elite loses %d -> %d HP to the same hit" % got)

# ---- 击杀回血 ----

func test_kill_heal():
    var ids := ids_of("pine_01")
    var kit := {}
    kit[ids[0]] = [make("ring", 10, 1, [["kill_heal", 5]])]
    var s := sim("pine_01", 4, {"kit": kit})
    var h := HeroSkills.hero(s, ids[0])
    var o := HeroSkills.hero(s, ids[1])
    check(int(h.kill_heal) == 5 and int(o.get("kill_heal", 0)) == 0, "setup: the lead carries 击杀回血 5")
    s.drain_events()
    var kill := func(src: String):
        var m: Dictionary = s.mobs.filter(func(x): return x.hp > 0 and not s.is_boss(x))[0]
        m.hp = 0
        m["last_src"] = src
        s._cleanup()
        return s.drain_events().filter(func(e): return e.type == "heal" and str(e.get("tag", "")) == "kill_heal")
    h.hp = int(h.max_hp) - 20
    var hp0 := int(h.hp)
    var ev: Array = kill.call(ids[0])
    check(int(h.hp) == hp0 + 5 and ev.size() == 1 and int(ev[0].amount) == 5 and str(ev[0].target) == ids[0], "the lead's kill: +5 HP, one heal event (%s)" % [ev])
    h.hp = int(h.max_hp) - 2
    kill.call(ids[0])
    check(int(h.hp) == int(h.max_hp), "never above max HP")
    o.hp = int(o.max_hp) - 20
    var o0 := int(o.hp)
    h.hp = int(h.max_hp) - 20
    var h0 := int(h.hp)
    check(kill.call(ids[1]).is_empty() and int(o.hp) == o0 and int(h.hp) == h0, "a kill by a hero without it heals nobody")
    check(kill.call("barrel").is_empty() and int(h.hp) == h0, "a kill nobody landed heals nobody")
    h.down = true
    h.hp = 0
    check(kill.call(ids[0]).is_empty() and int(h.hp) == 0, "a down hero is not raised")
    h.down = false

# ---- 寻宝 ----

func test_find():
    # No chance: no roll, the stream as before.
    var a := RandomNumberGenerator.new()
    a.seed = 9
    var st := a.state
    check(Gear.find_up(a, Gear.BLUE, 0.0) == Gear.BLUE and a.state == st, "no 寻宝: no roll")
    check(Gear.find_up(a, Gear.ORANGE, 1.0) == Gear.ORANGE, "orange stays orange")
    var up := 0
    for i in range(20000):
        if Gear.find_up(a, Gear.WHITE, 0.3) == Gear.BLUE:
            up += 1
    check(absf(up / 20000.0 - 0.3) < 0.012, "30%%: %.3f one quality up" % (up / 20000.0))
    # The team's sum, capped at 30 % (gold at 50 %); only fielded heroes count.
    var ids := ids_of("pine_02")
    var kit := {}
    for id in ids:
        kit[id] = [make("ring", 10, 1, [["find", 0.08], ["gold_find", 0.15]]), make("necklace", 10, 1, [["find", 0.08], ["gold_find", 0.15]])]
    var s := sim("pine_02", 1, {"kit": kit})
    check(near(s.team_gear("find"), 0.3) and near(s.team_gear("gold_find"), 0.5), "3 heroes x 16%% 寻宝 -> 30%%, x 30%% 金币 -> 50%%: %.3f / %.3f" % [s.team_gear("find"), s.team_gear("gold_find")])
    var one := {}
    one[ids[1]] = [make("ring", 10, 1, [["find", 0.07]])]
    var s1 := sim("pine_02", 1, {"kit": one})
    check(near(s1.team_gear("find"), 0.07) and near(s1.team_gear("gold_find"), 0.0), "one aid's 7%%: the team's 7%%")
    var bench := {"astra": [make("ring", 10, 1, [["find", 0.08]])]}
    if not ids.has("astra"):
        check(near(sim("pine_02", 1, {"kit": bench}).team_gear("find"), 0.0), "a hero not fielded counts nothing")
    # The props' gear: the same prop's roll with and without the team's 寻宝 (the quality one up when it hits).
    var plain := sim("pine_02", 1)
    var kd: Dictionary = plain.pcfg.kinds["trash"]
    var full := {}
    for id in ids:
        full[id] = [make("ring", 10, 1, [["find", 0.3]])]
    var lucky := sim("pine_02", 1, {"kit": full})
    var raised := 0
    var same := 0
    for i in range(400):
        var r0 := RandomNumberGenerator.new()
        r0.seed = 5000 + i
        var r1 := RandomNumberGenerator.new()
        r1.seed = 5000 + i
        var q0 := int(DungeonLoot._gear(plain, kd, r0).item.q)
        var q1 := int(DungeonLoot._gear(lucky, kd, r1).item.q)
        if q1 == q0 + 1:
            raised += 1
        elif q1 == q0:
            same += 1
    check(raised + same == 400 and absf(raised / 400.0 - 0.3) < 0.07, "props: %d of 400 one quality up, the rest the same" % raised)

# The elites' drops: the row carries the team's chance, the settlement rolls it with the item.
func test_find_drops():
    var ids := ids_of("pine_02")
    var kit := {}
    kit[ids[0]] = [make("ring", 10, 1, [["find", 0.08]])]
    var s := sim("pine_02", 2, {"kit": kit})
    var el: Dictionary = s.mobs.filter(func(m): return m.has("elite"))[0]
    el.hp = 0
    s._cleanup()
    check(s.elite_drops.size() == 1 and near(float(s.elite_drops[0].get("find", 0.0)), 0.08), "an elite's drop carries 寻宝 8%%: %s" % [s.elite_drops])
    var p := sim("pine_02", 2)
    var e2: Dictionary = p.mobs.filter(func(m): return m.has("elite"))[0]
    e2.hp = 0
    p._cleanup()
    check(p.elite_drops.size() == 1 and not p.elite_drops[0].has("find"), "without it the row is as before: %s" % [p.elite_drops])
    # Booked: find 1.0 is one quality up on the same key (the level and the quality roll come first).
    var raised := 0
    var n := 0
    for i in range(60):
        var b0: Dictionary = Profile.fresh(data, SaveStore.load_config(), "p-c138")
        b0["kit"] = Gear.fresh_gear()
        var b1: Dictionary = b0.duplicate(true)
        var d := {"key": "elite:%d" % i, "kind": "elite", "unit": "goblin", "odds": "normal", "up": 1}
        var d1 := d.duplicate()
        d1["find"] = 1.0
        var r0: Array = Gear.book_drops(b0, "run-%d" % i, "pine_02", [d], ids, data)
        var r1: Array = Gear.book_drops(b1, "run-%d" % i, "pine_02", [d1], ids, data)
        var q0 := int(Gear.item(b0, str(r0[0].uid)).q) if r0[0].has("uid") and not Gear.item(b0, str(r0[0].uid)).is_empty() else -1
        var q1 := int(Gear.item(b1, str(r1[0].uid)).q) if r1[0].has("uid") and not Gear.item(b1, str(r1[0].uid)).is_empty() else -1
        if q0 < 0 or q1 < 0:
            continue
        n += 1
        if q1 == mini(Gear.ORANGE, q0 + 1):
            raised += 1
    check(n > 50 and raised == n, "book_drops: 寻宝 100%% is one quality up every time (%d / %d)" % [raised, n])

# ---- 拾取金币 ----

func test_gold_find():
    var ids := ids_of("pine_02")
    var kit := {}
    for id in ids:
        kit[id] = [make("boots", 10, 1, [["gold_find", 0.3]])]
    var s := sim("pine_02", 1, {"kit": kit})
    var p := sim("pine_02", 1)
    check(s.props_on and near(s.team_gear("gold_find"), 0.5), "1-2 has props; the team's 拾取金币 at its 50%% cap")
    var got := []
    for x in [s, p]:
        var g0 := int(x.gold())
        for i in range(4):
            var g := {"id": 900 + i, "kind": "gold", "amount": 3, "p": x.center, "from": x.center, "ready": 0}
            x.ground.append(g)
            DungeonLoot.pick(x, g, "center")
        got.append([int(x.gold()) - g0, int(x.picked.gold)])
    check(got[1] == [12, 12], "without it: 4 x 3 coins = 12 (%s)" % [got[1]])
    check(got[0] == [18, 18], "with 50%%: 4 x 4.5 = 18, the half coins carried (%s)" % [got[0]])
    check(near(float(s.gold_carry), 0.0), "nothing left over after an even total")
    # The result's haul says it and the settlement books it.
    var r: Dictionary = s.result()
    check(int(r.get("haul", {}).get("gold", 0)) == 18, "the result's haul: 18 coins picked up")

# ---- the hero page ----

func flow(dir := ""):
    var f = BattleFlow.new(Content.load_all(), {}, SETTINGS, dir)
    f.quit()
    f.open_home()
    return f

func grown():
    var f = flow()
    Slots.open_all(f, {"lead": "nick", "aids": ["bruno", "penny"]})
    for s in ["pine_01", "pine_02", "pine_03", "pine_04", "pine_05"]:
        f.profile.stages[s] = {"stars": {"clear": true, "hp": true, "time": false}, "first": true}
    f.profile.wallet.coins = 5000
    f.save()
    f.open_home()
    return f

func give(f, it: Dictionary) -> String:
    return str(Gear.give(f.profile, it, f.data).uid)

func wear(f, hero: String, uid: String):
    var r := Gear.equip(f.profile, hero, uid, f.data)
    check(r.ok, "wear %s on %s" % [uid, hero])
    if r.ok:
        f.profile = r.body

# The items the detail test and the screens show: a ring and a wand with the new affixes against worn ones.
func dress(f) -> Dictionary:
    var worn_ring := give(f, make("ring", 9, 1, [["crit_dmg", 0.06]], {"name": "残暴的戒指"}))
    wear(f, "nick", worn_ring)
    var ring := give(f, make("ring", 10, 2, [["elite_dmg", 0.103], ["gold_find", 0.139], ["kill_heal", 4], ["heal_crit", 0.025]], {"name": "星羽 · 戒指"}))
    var worn_wand := give(f, make("wand", 9, 1, [["spell", 5]], {"name": "秘法的魔杖", "lean": "spell"}))
    wear(f, "nick", worn_wand)
    var wand := give(f, make("wand", 10, 2, [["burn", 0.214], ["crit_dmg", 0.127], ["heal_bonus", 0.072], ["find", 0.061]], {"name": "灼心 · 魔杖", "lean": "spell"}))
    var cloak := give(f, make("mantle", 10, 1, [["chill", 0.042], ["shield", 0.105]], {"name": "凛冽的披风", "lean": "spell"}))
    return {"ring": ring, "wand": wand, "cloak": cloak}

func test_detail():
    var f = grown()
    f.open_hero("nick")
    f.hero_segment("gear")
    var u := dress(f)
    f.kit.open_item(u.ring, "doll")
    var v: Dictionary = f.kit.item_model()
    var rows: Array = v.affixes.map(func(r): return "%s %s" % [r.label, r.value])
    check(rows == ["对精英和首领伤害 +10.3%", "拾取金币 +13.9%", "击杀回血 +4", "治疗暴击 +2.5%"], "ring detail rows: %s" % [rows])
    var cm := {}
    for r in v.compare.rows:
        cm[r.label] = r
    check(cm.has("精英") and cm["精英"].value == "+10.3%" and cm["精英"].better and cm["金币"].value == "+13.9%" and cm["击杀回血"].value == "+4" \
        and cm["治暴"].value == "+2.5%" and cm["暴伤"].value == "-6%" and not cm["暴伤"].better, "ring comparison: %s" % [v.compare.rows])
    check(cm["治暴"].grey and not cm["精英"].grey, "尼克 has no heal skill: 治暴 grey, 精英 not")
    f.kit.close()
    f.kit.open_item(u.wand, "doll")
    v = f.kit.item_model()
    rows = v.affixes.map(func(r): return "%s %s" % [r.label, r.value])
    check(rows == ["灼烧伤害 +21.4%", "暴击伤害 +12.7%", "治疗效果 +7.2%", "寻宝 +6.1%"], "wand detail rows: %s" % [rows])
    var grey: Array = v.affixes.filter(func(r): return r.grey).map(func(r): return r.label)
    check(grey == ["治疗效果"], "a mage: 治疗效果 grey (no heal skill), 灼烧 not (fireball): %s" % [grey])
    var why: Dictionary = f.kit.detail_rows(f.kit.item_view(u.wand, "nick")).filter(func(x): return x.row.label == "治疗效果")[0]
    check(f.press(why.rect.get_center(), 0) == "why" and f.kit.hint == "尼克没有治疗技能", "the grey row says why: %s" % f.kit.hint)
    f.kit.close()
    # Bruno (warrior): the spell-leaning ones say he is a physical hero.
    f.kit.open_item(u.cloak, "bag")
    var vb: Dictionary = f.kit.item_view(u.cloak, "bruno")
    var gb: Array = vb.affixes.filter(func(r): return r.grey).map(func(r): return [r.label, r.why])
    check(gb == [["冰冷减速", "布鲁诺是物理英雄，用不上"]] and vb.affixes.map(func(r): return r.value) == ["+4.2%", "+10.5%"], "cloak for Bruno: %s" % [vb.affixes])
    f.kit.close()

func new_view():
    var view = load("res://scenes/battle.tscn").instantiate()
    view.manual = true
    view.save_dir = ""
    view.settings_path = SETTINGS
    root.add_child(view)
    view.ui_probe = true
    return view

func screen(view, what: String):
    view.queue_redraw()
    await process_frame
    await process_frame
    for bad in UiProbe.inside(view, 24, view.ui_popup_from, 4):
        check(false, "%s: %s" % [what, bad])

# The game's view draws the two details (and the comparison chips) with no text under 24 px.
func test_screen():
    var view = new_view()
    var f = view.flow
    Slots.open_all(f, {"lead": "nick", "aids": ["bruno", "penny"]})
    for s in ["pine_01", "pine_02", "pine_03", "pine_04", "pine_05"]:
        f.profile.stages[s] = {"stars": {"clear": true, "hp": true, "time": false}, "first": true}
    f.intro_id = ""
    f.profile.intros = []
    f.open_home()
    f.open_hero("nick")
    f.hero_segment("gear")
    var u := dress(f)
    for k in ["ring", "wand"]:
        f.kit.open_item(u[k], "doll")
        await screen(view, "item detail %s" % k)
        var texts: Array = view.ui_boxes.slice(view.ui_popup_from).filter(func(b): return b.kind == "text").map(func(b): return str(b.get("s", "")))
        var want: Array = ["精英 +10.3%", "金币 +13.9%", "击杀回血 +4"] if k == "ring" else ["灼烧 +21.4%", "暴伤 +12.7%", "寻宝 +6.1%"]
        check(want.all(func(w): return texts.has(w)), "%s: the chips drawn %s (in %s)" % [k, want, texts.filter(func(x): return x.contains("%"))])
        f.kit.close()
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
    var bag0: int = Gear.g(f.profile).bag.size()
    f.new_run("pine_02")
    f.sim.picked.items = [make("ring", 4, 2, [["find", 0.031], ["gold_find", 0.07], ["elite_dmg", 0.05]], {"name": "星羽 · 戒指"}),
        make("sword", 4, 1, [["kill_heal", 2]], {"name": "嗜血的长剑"})]
    f.sim.tick_count = 1200
    f.sim._finish("victory", "clear")
    f.step()
    check(f.receipt.finds.size() == 2, "the two items booked on the 0.6.0 profile")
    var g := BattleFlow.new({}, {}, ROOT.path_join("settings.cfg"), dir)
    check(g.save_notice == "" and Profile.check(g.profile) == "", "after a restart: no notice, the check passes")
    # KES-C-133: the two items put on the run, found by name; the victory's chest (its roll follows the run's random
    # id) can add a third item with a new affix, which made `== 2` fail now and then (2 / 12 runs on main c471283).
    var mine: Array = Gear.g(g.profile).bag.map(func(x): return Gear.item(g.profile, str(x))).filter(func(it): return it.get("affixes", []).any(func(r): return NEW.has(str(r[0]))))
    var named: Array = mine.filter(func(it): return ["星羽 · 戒指", "嗜血的长剑"].has(str(it.get("name", ""))))
    check(named.size() == 2 and Gear.g(g.profile).bag.size() >= bag0 + 2, "the items with the new affixes are in the bag after a restart (%d of %d)" % [named.size(), mine.size()])
    check(g.profile.heroes == f.profile.heroes and g.profile.stages.size() == want.stages.size() and g.profile.tavern == want.tavern, "heroes, stages and tavern kept")

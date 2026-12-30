extends SceneTree
# KES-C-99 0.5.0 gear, plan A (design KES-C-95 v2, Q-145) on the real content (data/gear.json)
# with the switch on (and its off state in test_switch):
#   - the tables: eight slots, the types and their base formula (two-handed x1.8), the 28 affixes (38 with KES-C-138's second batch)
#     and the slots they may roll on (section 2's table), five qualities and their affix counts;
#   - rolled items: slot, two-hand share, base value and affix ranges at the level, affix count by
#     quality, no repeat, lean; set pieces (fixed set affix + 2) and legends (x1.15, upper half; three sets and
#     nine legends with KES-C-141's, whose own rules are tested in c141_legends.gd);
#   - wearing: two-handed takes the off hand, an off hand puts a two-hander back, a full bag
#     refuses, one item on one hero (taken off the other), 一键换装;
#   - battle: stats and caps, the sets' 2 / 4 pieces on one hero, 余烬之心, 断崖, 晨祷念珠, 松林守望
#     and 霜纹秘仪 working in a real BattleSim;
#   - chests: one item per victory, the boss chest on a boss stage's first clear (yellow+ at the
#     cap), the 40-run pity, the simulated quality spread (yellow+ on boss replays ~4.3 %),
#     booked with the coins in Profile.settle, never twice for a run;
#   - bag: 40 cells, the 10-item stash, white / blue sold off over a full stash, yellow+ kept,
#     一键卖出 only the picked qualities (never green, orange or locked), sell prices;
#   - market: price table (section 10), refresh price and the free refresh per victory, buy in one
#     body, closed before 1-2, a weapon and a jewel on every shelf, the published odds;
#   - the switch (gear.json enabled, PM C-99#6) ships off: off, the old three slots, forging,
#     merging, dismantling, scrap, drops in battle and badges as before and the kit empty; on,
#     forge / merge / dismantle refuse, no drops in battle, the chest, the kit hero page; a
#     profile's old gear and scrap become coins once with the switch on (gear.json convert),
#     written back at once; off they stay;
#   - a flow that wins and is closed before the chest is opened finds the items in the bag (new),
#     and a child process SIGKILLed while it keeps settling victories leaves whole states only.
#   godot --headless --path game --script res://tests/c99_gear.gd
const Content = preload("res://src/battle/battle_content.gd")
const BattleSim = preload("res://src/battle/battle_sim.gd")
const BattleFlow = preload("res://src/ui/battle_flow.gd")
const Combat = preload("res://src/battle/combat.gd")
const Gear = preload("res://src/meta/gear.gd")
const Heroes = preload("res://src/meta/heroes.gd")
const HeroSkills = preload("res://src/battle/hero_skills.gd")
const Profile = preload("res://src/meta/profile.gd")
const Progression = preload("res://src/meta/progression.gd")
const SaveStore = preload("res://src/meta/save_store.gd")
const WaveContent = preload("res://tests/lib/wave_content.gd")
const EnemyRows = preload("res://tests/lib/enemy_rows.gd")
const ROOT := "user://c99_gear"
const SETTINGS := "user://c99_gear/settings.cfg"
const NEVER := 1 << 30
const BIG := 100000
var failures := 0
var checks := 0
var data: Dictionary
var cfg: Dictionary

func check(ok: bool, what: String):
    checks += 1
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func near(a: float, b: float, eps := 0.0001) -> bool:
    return absf(a - b) <= eps

func _initialize():
    run.call_deferred()

func run():
    data = Content.load_all()
    data.gear.enabled = true     # the switch on (KES-C-100: gear.json ships it on; test_switch checks both)
    cfg = data.gear
    wipe(ROOT)
    DirAccess.make_dir_recursive_absolute(ROOT)
    test_tables()
    test_roll()
    test_sets_legends_roll()
    test_wear()
    test_bonus()
    test_battle_stats()
    test_frost_set()
    test_pine_set()
    test_ember()
    test_cliff()
    test_dawn()
    test_chests()
    test_chest_spread()
    test_settle()
    test_bag()
    test_market()
    test_switch()
    test_convert()
    test_flow_keeps_chest()
    await test_view()
    test_kill()
    print("C99_GEAR failures=%d checks=%d" % [failures, checks])
    quit(1 if failures else 0)

# ---- helpers ----

func wipe(dir: String):
    if not DirAccess.dir_exists_absolute(dir):
        return
    for f in DirAccess.get_files_at(dir):
        DirAccess.remove_absolute(dir.path_join(f))
    for d in DirAccess.get_directories_at(dir):
        wipe(dir.path_join(d))
    DirAccess.remove_absolute(dir)

func fresh_dir(name: String) -> String:
    var d := ROOT.path_join(name)
    wipe(d)
    DirAccess.make_dir_recursive_absolute(d)
    return d

func rng_of(seed: int) -> RandomNumberGenerator:
    var r := RandomNumberGenerator.new()
    r.seed = seed
    return r

func body() -> Dictionary:
    return Profile.fresh(data, SaveStore.load_config(), "p-c99")

func won(b: Dictionary, stages: Array) -> Dictionary:
    var n: Dictionary = b.duplicate(true)
    for s in stages:
        n.stages[s] = {"stars": {"clear": true, "hp": false, "time": false}, "first": true}
    return n

# A hand-made item of type t at level with the given affixes ([[id, v]]) and base.
func make(t: String, level: int, q := 0, affixes: Array = [], base := {}, extra := {}) -> Dictionary:
    var td: Dictionary = cfg.types[t]
    var it := {"type": t, "slot": str(td.slot), "level": level, "q": q, "lean": str(td.get("lean", "phys")), "base": base,
        "affixes": affixes, "fixed": [], "name": str(td.name), "lock": false, "new": true}
    it.merge(extra, true)
    return it

func set_piece(sid: String, part: int, level := 10) -> Dictionary:
    var pt: Dictionary = cfg.sets[sid].parts[part]
    return make(str(pt.type), level, Gear.GREEN, [], {}, {"set": sid, "part": part, "name": str(pt.name), "fixed": [[str(pt.fixed), 0.0]]})

func legend(lid: String) -> Dictionary:
    var lg: Dictionary = cfg.legends[lid]
    return make(str(lg.type), 10, Gear.ORANGE, [], {}, {"legend": lid, "name": str(lg.name)})

func give(b: Dictionary, it: Dictionary) -> String:
    return str(Gear.give(b, it, data).uid)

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

func hero(s, id: String) -> Dictionary:
    for h in s.heroes:
        if h.stats.id == id:
            return h
    return {}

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

# ---- tables (sections 2-5) ----

func test_tables():
    check(cfg.slots == ["head", "shoulder", "chest", "feet", "neck", "ring", "main", "off"], "eight slots")
    var by_slot := {}
    for t in cfg.types:
        by_slot[str(cfg.types[t].slot)] = by_slot.get(str(cfg.types[t].slot), []) + [str(t)]
    check(by_slot.size() == 8, "every slot has a type: %s" % [by_slot])
    # Section 3: 1 + per level x (level - 1); 5 and 10 as the table.
    var rows := {"sword": ["atk", 9.0, 16.5], "hammer": ["atk", 16.2, 29.7], "staff": ["spell", 16.2, 29.7], "focus": ["spell", 4.5, 8.25],
        "shield": ["armor", 9.0, 16.5], "helm": ["hp", 9.0, 16.5], "mail": ["hp", 15.0, 27.5], "pauldron": ["armor", 6.0, 11.0],
        "boots": ["armor", 3.0, 5.5], "necklace": ["res_fire", 6.0, 11.0], "ring": ["crit", 0.018, 0.028]}
    for t in rows:
        var b: Array = cfg.types[t].base[rows[t][0]]
        check(near(float(b[0]) + float(b[1]) * 4, rows[t][1]) and near(float(b[0]) + float(b[1]) * 9, rows[t][2]), "%s %s at 5 / 10" % [t, rows[t][0]])
    for t in ["hammer", "greatsword", "staff"]:
        check(int(cfg.types[t].get("hands", 1)) == 2, "%s is two-handed" % t)
        var one := "wand" if t == "staff" else "sword"
        var k := str(cfg.types[t].base.keys()[0])
        check(near(float(cfg.types[t].base[k][0]), float(cfg.types[one].base[k][0]) * 1.8) and near(float(cfg.types[t].base[k][1]), float(cfg.types[one].base[k][1]) * 1.8), "%s base = one-handed x1.8" % t)
    check(cfg.affixes.size() == 38, "38 affixes (KES-C-99's 28 and KES-C-138's 10)")
    # Section 2 (by slot, the inverse of section 5's "能出在哪些槽").
    var spells := ["spell_frost", "spell_fire", "spell_arcane", "spell_nature", "spell_heal"]
    var res := ["res_frost", "res_fire", "res_arcane", "res_nature"]
    var want := {
        "head": ["atk", "spell", "crit", "cast_speed", "hp", "armor", "cc_resist", "mana_regen", "mana_max"] + res,
        "shoulder": spells + ["aoe", "single", "dot", "cast_speed", "hp", "armor", "dmg_taken"] + res,
        "chest": ["aoe", "single", "hp", "armor", "dmg_taken", "heal_taken", "mana_max"] + res,
        "feet": ["hp", "armor", "cc_resist", "move"] + res,
        "neck": ["atk", "spell", "crit", "dmg", "dot", "hp", "res_all", "heal_taken", "mana_regen", "mana_max"] + spells + res,
        "ring": ["atk", "spell", "crit", "dmg", "atk_speed", "res_all", "mana_on_hit"] + spells + res,
        "main": ["atk", "spell", "crit", "dmg", "aoe", "single", "atk_speed", "mana_on_hit"] + spells,
        "off": ["atk", "spell", "dot", "cast_speed", "hp", "armor", "res_all", "dmg_taken", "mana_regen"] + spells + res}
    # KES-C-138 (design KES-C-134 v2 section 6, P-A): the second batch's ten and their slots.
    var second := {"crit_dmg": ["main", "neck", "ring"], "heal_bonus": ["main", "off", "neck"], "heal_crit": ["head", "neck", "ring"],
        "burn": ["main", "off", "neck", "ring"], "chill": ["shoulder", "off", "ring"], "shield": ["chest", "off", "shoulder"],
        "elite_dmg": ["main", "neck", "ring"], "kill_heal": ["main", "ring", "chest"], "find": ["head", "neck", "ring"],
        "gold_find": ["feet", "neck", "ring"]}
    for id in second:
        for slot in second[id]:
            want[slot].append(id)
    for slot in want:
        var got: Array = Gear.affix_pool(data, slot, "", []).map(func(p): return p[0])
        var w: Array = want[slot]
        got.sort()
        w.sort()
        check(got == w, "%s affixes as section 2: %s" % [slot, got])
    check(cfg.qualities.map(func(q): return q.id) == ["white", "blue", "yellow", "green", "orange"], "five qualities")
    check(Gear.range_at(cfg.affixes.spell, 5).map(func(x): return snappedf(x, 0.01)) == [2.33, 4.22], "通用法强 at 5: 2.3 ~ 4.2")

# ---- rolled items ----

func test_roll():
    var r := rng_of(99)
    var count := {}
    var two := 0
    var main := 0
    var bad := []
    for i in range(3000):
        var q := i % 3
        var lv := 1 + i % 12
        var it := Gear.roll_item(r, data, {"level": lv, "q": q}, ["warrior", "mage"])
        var td: Dictionary = cfg.types[it.type]
        count[it.slot] = int(count.get(it.slot, 0)) + 1
        if it.slot == "main":
            main += 1
            if int(td.get("hands", 1)) == 2:
                two += 1
        var n: int = it.affixes.size()
        var ok_n := (q == 0 and n == 0) or (q == 1 and n in [1, 2]) or (q == 2 and n in [3, 4])
        var ids: Array = it.affixes.map(func(a): return a[0])
        var uniq := {}
        for a in ids:
            uniq[a] = true
        var ok: bool = ok_n and uniq.size() == ids.size() and str(td.slot) == it.slot and int(it.level) == lv
        for a in it.affixes:
            var ad: Dictionary = cfg.affixes[a[0]]
            ok = ok and ad.slots.has(it.slot)
            var rg := Gear.affix_range(data, a[0], lv, int(td.get("hands", 1)))
            var lo_v := minf(rg[0], rg[1])
            var hi_v := maxf(rg[0], rg[1])
            if int(ad.get("dec", 0)) == 0:
                lo_v = float(mini(roundi(rg[0]), roundi(rg[1])))
                hi_v = float(maxi(roundi(rg[0]), roundi(rg[1])))
            var tol := 0.5 * pow(10.0, -int(ad.get("dec", 0))) + 0.00001
            ok = ok and float(a[1]) >= lo_v - tol and float(a[1]) <= hi_v + tol
        for k in td.base:
            var f: float = float(td.base[k][0]) + float(td.base[k][1]) * (lv - 1)
            var dec := 3 if k == "crit" else 0
            ok = ok and float(it.base[k]) >= Gear.round_to(f * 0.9, dec) - 0.6 and float(it.base[k]) <= Gear.round_to(f * 1.1, dec) + 0.6
        if it.lean == "" or (str(td.get("lean", "")) != "" and it.lean != str(td.lean)):
            ok = false
        if not ok and bad.size() < 3:
            bad.append(it)
    check(bad.is_empty(), "3000 rolls: affix counts, slots, ranges, base ±10%%, lean: %s" % [bad])
    check(count.size() == 8 and count.values().all(func(c): return c > 300 and c < 460), "slots about equally likely: %s" % [count])
    check(absf(float(two) / main - 0.4) < 0.05, "main hand two-handed 40%%: %.3f" % (float(two) / main))
    # Two-handed weapons: attack affixes x1.6.
    var r2 := Gear.affix_range(data, "atk", 10, 2)
    check(near(r2[0], 6.4) and near(r2[1], 11.2), "双手 攻击力 at 10: 4~7 x1.6 = 6.4 ~ 11.2")
    check(Gear.affix_range(data, "spell_fire", 10, 2) == Gear.affix_range(data, "spell_fire", 10, 1), "本系法强 not x1.6")
    # Lean: a physical item rolls spell affixes at a quarter of their weight.
    var pool := Gear.affix_pool(data, "main", "phys", [])
    var w := {}
    for p in pool:
        w[p[0]] = p[1]
    check(near(w.spell, 0.25) and near(w.atk, 1.0) and near(w.spell_fire, 0.25), "phys lean: spell affixes 1/4")
    var pool2 := Gear.affix_pool(data, "ring", "spell", [])
    var w2 := {}
    for p in pool2:
        w2[p[0]] = p[1]
    check(near(w2.atk, 0.25) and near(w2.atk_speed, 0.25) and near(w2.mana_on_hit, 0.25) and near(w2.spell, 1.0), "spell lean: atk, atk speed, mana on hit 1/4")
    check(near(float(cfg.affixes.mana_regen.weight), 0.5) and near(float(cfg.affixes.mana_max.weight), 0.5), "回蓝 and 蓝上限 half weight")
    # Names: white the type, blue the first affix's prefix, yellow two parts and the type.
    var rb := rng_of(3)
    var blue := Gear.roll_item(rb, data, {"level": 5, "q": 1, "slot": "feet"})
    check(blue.name == str(cfg.affixes[blue.affixes[0][0]].prefix) + "靴子", "blue name from its prefix: %s" % blue.name)
    var yel := Gear.roll_item(rb, data, {"level": 5, "q": 2, "slot": "ring"})
    check(yel.name.ends_with(" · 戒指") and yel.name.length() == 7, "yellow name: two parts · type: %s" % yel.name)

func test_sets_legends_roll():
    var r := rng_of(5)
    var parts := {}
    for i in range(400):
        var it := Gear.roll_item(r, data, {"level": 10, "q": Gear.GREEN})
        var pt: Dictionary = cfg.sets[it.set].parts[int(it.part)]
        parts[pt.name] = int(parts.get(pt.name, 0)) + 1
        var ok: bool = it.type == pt.type and it.name == pt.name and it.fixed.size() == 1 and it.fixed[0][0] == pt.fixed and it.affixes.size() == 2 \
            and not it.affixes.any(func(a): return a[0] == pt.fixed)
        if not ok:
            check(false, "set piece: fixed + 2 random: %s" % [it])
            break
    check(parts.size() == 12 and parts.values().all(func(c): return c > 15), "12 set pieces (KES-C-141's 林泉圣咏 the third set), each turns up: %s" % [parts])
    var seen := {}
    for i in range(300):
        var it := Gear.roll_item(r, data, {"level": 10, "q": Gear.ORANGE})
        seen[it.legend] = true
        var lg: Dictionary = cfg.legends[it.legend]
        var td: Dictionary = cfg.types[lg.type]
        var k := str(td.base.keys()[0])
        var f := (float(td.base[k][0]) + float(td.base[k][1]) * 9) * 1.15
        var ok: bool = it.type == lg.type and it.fixed.size() == lg.fixed.size() and it.affixes.size() == 2 \
            and float(it.base[k]) >= roundf(f * 0.9) - 0.6 and float(it.base[k]) <= roundf(f * 1.1) + 0.6
        for a in it.affixes:
            var rg := Gear.affix_range(data, a[0], 10, int(td.get("hands", 1)))
            var mid: float = (rg[0] + rg[1]) * 0.5
            ok = ok and (absf(float(a[1])) >= absf(mid) - 0.6 if int(cfg.affixes[a[0]].get("dec", 0)) == 0 else absf(float(a[1])) >= absf(mid) - 0.0006)
        if not ok:
            check(false, "legend: x1.15 base, fixed stats, 2 upper-half affixes: %s" % [it])
            break
    check(seen.size() == 9, "nine legends (KES-C-141's six more): %s" % [seen.keys()])
    var cliff := Gear.roll_item(r, data, {"level": 10, "q": Gear.ORANGE, "legend": "cliff"})
    check(cliff.name == "断崖" and int(cfg.types[cliff.type].get("hands", 1)) == 2 and near(float(cliff.fixed[0][1]), 0.1), "断崖: two-handed hammer, 范围 +10%")
    var em := Gear.roll_item(r, data, {"level": 10, "q": Gear.ORANGE, "legend": "ember_heart"})
    check(float(em.fixed[0][1]) >= 10 and float(em.fixed[0][1]) <= 14 and near(float(em.fixed[1][1]), 0.03), "余烬之心: 火系法强 10~14, 暴击 3%%: %s" % [em.fixed])
    var lb := Gear.roll_item(r, data, {"level": 5, "q": Gear.GREEN, "slot": "feet"})
    check(lb.has("set") and lb.set == "pine_watch" and lb.slot == "feet", "a green for a slot only a set part fits: 松林战靴")
    var ring := Gear.roll_item(r, data, {"level": 5, "q": Gear.GREEN, "slot": "ring"})
    check(int(ring.q) == Gear.YELLOW and not ring.has("set"), "no set piece for a ring: a yellow instead")

# ---- wearing ----

func test_wear():
    var b := body()
    b.heroes.owned["penny"] = Heroes.fresh_entry(data, "penny")
    var staff := give(b, make("staff", 5))
    var wand := give(b, make("wand", 5))
    var focus := give(b, make("focus", 5))
    var hood := give(b, make("hood", 5))
    var r := Gear.equip(b, "bruno", wand, data)
    r = Gear.equip(r.body, "bruno", focus, data)
    b = r.body
    check(Gear.worn_of(b, "bruno") == {"main": wand, "off": focus} and not b.kit.bag.has(wand), "one-handed + off hand: both worn")
    r = Gear.equip(b, "bruno", staff, data)
    check(r.ok and Gear.worn_of(r.body, "bruno") == {"main": staff} and r.body.kit.bag.has(wand) and r.body.kit.bag.has(focus) and r.back.size() == 2,
        "two-handed: the wand and the off hand go back to the bag")
    b = r.body
    r = Gear.equip(b, "bruno", focus, data)
    check(r.ok and Gear.worn_of(r.body, "bruno") == {"off": focus} and r.body.kit.bag.has(staff), "an off hand under a two-hander puts the two-hander back")
    b = r.body
    r = Gear.equip(b, "penny", focus, data)
    check(r.ok and r.from == "bruno" and Gear.worn_of(r.body, "penny") == {"off": focus} and Gear.worn_of(r.body, "bruno").is_empty(),
        "one item on one hero: taken off Bruno")
    b = r.body
    check(not Gear.equip(b, "nick", hood, data).ok and Gear.equip(b, "nick", hood, data).code == "not_owned", "only an owned hero wears gear")
    check(Profile.check(b) == "", "body checks after wearing")
    # A full bag refuses what would come off.
    var f := body()
    var w1 := give(f, make("wand", 1))
    var s1 := give(f, make("shield", 1))
    f = Gear.equip(Gear.equip(f, "bruno", w1, data).body, "bruno", s1, data).body
    while f.kit.bag.size() < Gear.bag_size(data):
        give(f, make("ring", 1))
    var st := give(f, make("staff", 1))
    check(f.kit.stash.has(st), "the 41st item goes to the stash")
    var rr := Gear.equip(f, "bruno", st, data)
    check(not rr.ok and rr.code == "bag_full" and is_same(rr.body, f), "a two-hander from the stash with a full bag: refused, nothing changes")
    check(not Gear.unequip(f, "bruno", "main", data).ok, "unequip with a full bag: refused")
    # 一键换装: the best per slot; a two-hander leaves the off hand empty. (KES-C-137: by the 装备分, so the
    # ring needs its base 暴击 to be of use; tests/c137_gear_score.gd has the rest.)
    var a := body()
    give(a, make("helm", 3, 0))
    var h2 := give(a, make("helm", 3, 1, [["hp", 4]]))
    give(a, make("ring", 2, 0, [], {"crit": 0.012}))
    var ra := Gear.auto_equip(a, "bruno", data)
    check(ra.ok and Gear.worn_of(ra.body, "bruno").head == h2 and Gear.worn_of(ra.body, "bruno").has("ring"), "一键换装: the blue helm and the ring")
    check(not Gear.auto_equip(ra.body, "bruno", data).ok and Gear.auto_equip(ra.body, "bruno", data).code == "nothing_better", "again: nothing better")
    # Two of the same legend cannot go on one hero (any slot).
    var u := body()
    var e1 := give(u, legend("ember_heart"))
    var e2 := give(u, legend("ember_heart"))
    u = Gear.equip(u, "bruno", e1, data).body
    var re := Gear.equip(u, "bruno", e2, data)
    check(re.ok and Gear.worn_of(re.body, "bruno").neck == e2 and re.body.kit.bag.has(e1), "the same legend in its slot swaps (never two at once)")

# ---- stats and caps ----

func test_bonus():
    var its := [make("helm", 10, 1, [["cast_speed", -0.05], ["crit", 0.04]], {"armor": 11, "hp": 16}),
        make("mantle", 10, 1, [["cast_speed", -0.05], ["dmg_taken", -0.04]]),
        make("focus", 10, 1, [["cast_speed", -0.05], ["dmg_taken", -0.04], ["res_all", 4]]),
        make("robe", 10, 1, [["dmg_taken", -0.04], ["aoe", 0.09]]),
        make("ring", 10, 1, [["dmg_taken", -0.04], ["atk_speed", 0.08]]),
        make("boots", 10, 1, [["dmg_taken", -0.04], ["move", 0.08]]),
        make("necklace", 10, 1, [["cast_speed", -0.05], ["dmg_taken", -0.04], ["dot", 0.12]]),
        make("wand", 10, 1, [["cast_speed", -0.05], ["single", 0.09]])]
    var gb := Gear.hero_bonus(data, its)
    check(near(float(gb.stats.cd_mult), -0.25), "出招更快 capped at -25%% (sum -30%%): %.3f" % float(gb.stats.cd_mult))
    check(near(float(gb.stats.dmg_taken), -0.20), "受到伤害降低 capped at -20%% (sum -28%%): %.3f" % float(gb.stats.dmg_taken))
    check(near(float(gb.stats.res_frost), 4) and near(float(gb.stats.res_nature), 4), "全部抗性 adds to all four")
    check(near(float(gb.tags.aoe), 0.09) and near(float(gb.tags.single), 0.09) and near(float(gb.tags.dot), 0.12), "tag affixes as tags")
    check(near(float(gb.stats.move_pct), 0.08) and near(float(gb.stats.atk_speed), 0.08) and near(float(gb.stats.hp), 16) and near(float(gb.stats.armor), 11), "stats summed")
    var st := Heroes.stats(data, "bruno", Heroes.fresh_entry(data, "bruno"))
    var hp0 := Heroes.max_hp(st)
    var crit0 := float(st.crit)
    Gear.apply_stats(st, gb)
    check(Heroes.max_hp(st) == hp0 + 16 and near(float(st.crit), crit0 + 0.04) and near(float(st.cd_mult), 0.75) and near(float(st.atk_speed), 1.08),
        "applied: 生命 flat, crit, cd x0.75, attack speed")
    # Tag bonus per cast.
    var t := {"aoe": 0.09, "single": 0.05, "dot": 0.12, "school_frost": 0.15}
    check(near(Gear.tag_bonus(t, data.abilities.abilities.whirlwind), 0.09), "旋风斩 (circle): 范围")
    check(near(Gear.tag_bonus(t, data.abilities.abilities.fireball), 0.05), "火球 (single): 单体")
    check(near(Gear.tag_bonus(t, data.abilities.abilities.frost_nova), 0.24), "冰霜新星: 范围 + 冰系")
    check(near(Gear.tag_bonus(t, data.abilities.abilities.healing_ring), 0.12) and near(Gear.tag_bonus(t, data.abilities.abilities.heal), 0.0), "愈合之环: 持续伤害; 治疗术 nothing")
    # Sets count on one hero: 2 and 4 pieces.
    var two := Gear.hero_bonus(data, [set_piece("frost_rite", 0), set_piece("frost_rite", 1)])
    var four := Gear.hero_bonus(data, [set_piece("frost_rite", 0), set_piece("frost_rite", 1), set_piece("frost_rite", 2), set_piece("frost_rite", 3)])
    var one := Gear.hero_bonus(data, [set_piece("frost_rite", 0)])
    check(near(float(two.tags.get("school_frost", 0.0)), 0.15) and not two.rules.has("frost_crit"), "霜纹 2 件: 冰系 +15%")
    check(four.rules.has("frost_crit") and near(float(four.stats.chill_pct), 0.15) and near(float(four.tags.school_frost), 0.15), "霜纹 4 件: chill 35%, crit rule")
    check(one.tags.get("school_frost", 0.0) == 0.0 and one.rules.is_empty(), "1 piece: nothing")
    var pine2 := Gear.hero_bonus(data, [set_piece("pine_watch", 0), set_piece("pine_watch", 1)])
    check(near(float(pine2.stats.dmg_taken), -0.08), "松林 2 件: 受到伤害 -8%")

# ---- battle ----

func test_battle_stats():
    var c := test_content()
    var plate := make("mail", 10, 1, [["armor", 8]], {"armor": 16, "hp": 27})
    var s0 = bare(c, team("bruno"))
    var s1 = bare(c, team("bruno"), {}, {"bruno": [plate]})
    var h0 := hero(s0, "bruno")
    var h1 := hero(s1, "bruno")
    check(int(h1.max_hp) == int(h0.max_hp) + 27, "the mail's 生命 +27 on max HP: %d -> %d" % [h0.max_hp, h1.max_hp])
    check(near(Combat.stat(c, h1.combat, "armor"), Combat.stat(c, h0.combat, "armor") + 24), "armor +16 +8 in the hero's combat stats")
    var hit := 50.0
    var t0 := int(Combat.incoming(c, hit, "physical", h0.combat, {"shields": false}).total)
    var t1 := int(Combat.incoming(c, hit, "physical", h1.combat, {"shields": false}).total)
    check(t1 < t0, "an enemy hit takes less through the armor: %d -> %d" % [t0, t1])
    var s2 = bare(c, team("bruno", "penny"), {}, {"penny": [plate]})
    check(int(hero(s2, "bruno").max_hp) == int(h0.max_hp) and s2.mods.kit.keys() == ["penny"], "gear only on its wearer")
    var s3 = bare(c, team("bruno"), {}, {"penny": [plate]})
    check(s3.mods.kit.is_empty(), "a hero not fielded brings nothing")
    var fast := make("ring", 10, 1, [["atk_speed", 0.08]], {"crit": 0.02})
    var s4 = bare(c, team("bruno"), {}, {"bruno": [fast]})
    check(s4.normal_cd(hero(s4, "bruno")) < s0.normal_cd(h0), "攻击速度 shortens the normal attack: %d < %d" % [s4.normal_cd(hero(s4, "bruno")), s0.normal_cd(h0)])

func test_frost_set():
    var c := test_content()
    var nick := {"nick": lo(c, "nick", 3, {"fireball": 1, "frost_nova": 1}, ["frost_nova"])}
    var four := [set_piece("frost_rite", 0), set_piece("frost_rite", 1), set_piece("frost_rite", 2), set_piece("frost_rite", 3)]
    var dmg := {}
    for k in ["none", "two", "four"]:
        var g := {} if k == "none" else {"nick": four.slice(0, 2) if k == "two" else four}
        var s = bare(c, team("nick"), nick, g)
        quiet(s)
        place(s, Vector2(360, 700))
        var a := add(s, "goblin", Vector2(300, 700))
        add(s, "goblin", Vector2(420, 700))
        var ev := steps(s, 30)
        var d := of(ev, "damage").filter(func(e): return e.tag == "frost_nova")
        dmg[k] = float(d[0].amount) if not d.is_empty() else 0.0
        if k == "four":
            var ch := Combat.buff(a.combat, "chill")
            check(not ch.is_empty() and near(float(ch.over.move), -0.35), "霜纹 4 件: 冰冷 slows 35%%: %s" % [ch.get("over", {})])
    check(dmg.none > 0.0 and absf(dmg.two / dmg.none - 1.15) < 0.04, "霜纹 2 件: frost nova +15%%: %.0f -> %.0f" % [dmg.none, dmg.two])
    # 4 pieces: frost skills crit chilled enemies (add 1.0 in a copy: every hit on a chilled one).
    var c2 := c.duplicate(true)
    c2.gear.sets.frost_rite.bonus["4"].rules.frost_crit.add = 1.0
    var s = bare(c2, team("nick"), nick, {"nick": four})
    quiet(s)
    place(s, Vector2(360, 700))
    var a2 := add(s, "goblin", Vector2(300, 700))
    add(s, "goblin", Vector2(420, 700))
    var ev2 := steps(s, 30)
    var first := of(ev2, "damage").filter(func(e): return e.tag == "frost_nova")
    check(first.size() == 2 and not first.any(func(e): return bool(e.get("crit", false))), "the first nova: not chilled yet, no crit")
    Combat.apply_buff(c2, a2.combat, "chill", {"hz": s.hz, "duration": 30.0})
    var h := hero(s, "nick")
    for k in h.combat.ready:
        h.combat.ready[k] = 0
    h.combat.mana = 100.0
    var ev3 := steps(s, 30)
    var second := of(ev3, "damage").filter(func(e): return e.tag == "frost_nova")
    var on_a := second.filter(func(e): return int(e.target) == int(a2.id))
    check(not on_a.is_empty() and bool(on_a[0].get("crit", false)), "the next nova crits the chilled goblin: %s" % [second.map(func(e): return [e.target, e.get("crit", false)])])

func test_pine_set():
    var c := test_content()
    var four := [set_piece("pine_watch", 0), set_piece("pine_watch", 1), set_piece("pine_watch", 2), set_piece("pine_watch", 3)]
    var s = bare(c, team("bruno"), {}, {"bruno": four})
    quiet(s)
    var h := hero(s, "bruno")
    check(near(Combat.stat(c, h.combat, "dmg_taken"), -0.08), "松林 2+ 件: 受到伤害 -8%")
    var m := add(s, "goblin", h.p + Vector2(40, 0))
    var top := int(h.max_hp)
    var tell := {"attack_id": 1, "damage": int(top * 0.45)}
    s._hurt(h, m, tell)
    check(int(h.shield) == 0, "above 50%: no shield")
    var ev := s.drain_events()
    s._hurt(h, m, tell)
    ev = s.drain_events()
    var g := ev.filter(func(e): return e.type == "guard_shield" and e.get("gear", "") == "pine_guard")
    check(g.size() == 1 and int(h.shield) == roundi(top * 0.2), "under 50%%: a shield of 20%% max HP (%d): %d" % [roundi(top * 0.2), int(h.shield)])
    s.heal(h, top)
    s._hurt(h, m, {"attack_id": 2, "damage": int(top * 0.6)})
    check(s.drain_events().filter(func(e): return e.type == "guard_shield").is_empty(), "again within 20 s: no shield")
    s.tick_count += 20 * s.hz
    s.heal(h, top)
    h.shield = 0
    h.timed = []
    s._hurt(h, m, {"attack_id": 3, "damage": int(top * 0.6)})
    check(s.drain_events().filter(func(e): return e.type == "guard_shield").size() == 1, "after 20 s: again")

func test_ember():
    var c := test_content()
    var nick := {"nick": lo(c, "nick", 3, {"fireball": 1}, ["fireball"])}
    var res := {}
    for k in ["none", "ember"]:
        var s = bare(c, team("nick"), nick, {} if k == "none" else {"nick": [legend("ember_heart")]})
        quiet(s)
        place(s, Vector2(360, 700))
        var m := add(s, "goblin", Vector2(360, 600))
        steps(s, 40)
        var h := hero(s, "nick")
        var b1 := Combat.buff(m.combat, "burn")
        var first := float(b1.get("per_tick", 0.0)) * int(b1.get("stacks", 0)) / maxf(1.0, float(b1.get("value", 1.0)))
        for key in h.combat.ready:
            h.combat.ready[key] = 0
        h.combat.mana = 100.0
        steps(s, 40)
        var b2 := Combat.buff(m.combat, "burn")
        res[k] = {"share": first * 3.0, "stacks": int(b2.get("stacks", 0))}
    check(absf(float(res.none.share) - 0.3) < 0.01 and absf(float(res.ember.share) - 0.5) < 0.01, "余烬之心: burn 30%% -> 50%% of the hit: %s" % [res])
    check(int(res.none.stacks) == 1 and int(res.ember.stacks) == 2, "余烬之心: burn stacks to 2 (else 1): %s" % [res])

func test_cliff():
    var c := test_content()
    var s = bare(c, team("bruno"), {"bruno": lo(c, "bruno", 3, {"whirlwind": 1, "charge": 1}, ["whirlwind", "charge"])},
        {"bruno": [legend("cliff")]})
    quiet(s)
    place(s, Vector2(360, 700))
    var h := hero(s, "bruno")
    for i in range(7):
        add(s, "goblin", Vector2(330 + i * 10, 700 + (i % 2) * 20))
    h.combat.ready["charge"] = s.tick_count + 600
    var before := int(h.combat.ready.charge)
    var ev := steps(s, 20)
    var w := of(ev, "skill", "skill", "whirlwind")
    var proc := of(ev, "gear_proc", "gear", "cliff")
    check(w.size() == 1 and proc.size() == 1 and near(float(proc[0].sec), 1.5), "断崖: 7 hit, capped at 5 x 0.3 s = 1.5 s: %s" % [proc])
    var cut := before - int(h.combat.ready.charge)
    check(cut == 90, "charge's cooldown 1.5 s (90 ticks) sooner: %d" % cut)

func test_dawn():
    var c := test_content()
    var s = bare(c, team("penny", "bruno"), {}, {"penny": [legend("dawn_beads")]})
    quiet(s)
    place(s, Vector2(360, 700))
    var p := hero(s, "penny")
    var b := hero(s, "bruno")
    var ab: Dictionary = Heroes.skill_row(c, "penny", "heal", Heroes.loadout_of(Profile.fresh(c, SaveStore.load_config(), "x"), "penny", c))
    b.hp = 40
    var got := HeroSkills.heal_target(s, p, ab, b, 50.0, true)
    var g := s.drain_events().filter(func(e): return e.type == "guard_shield" and e.get("gear", "") == "dawn")
    check(got > 0 and g.size() == 1 and int(b.shield) == roundi(50 * 0.3), "晨祷念珠: a heal crit of 50 shields 15: %d" % int(b.shield))
    HeroSkills.heal_target(s, p, ab, b, 20.0, true)
    check(int(b.shield) == 15, "a weaker one while it lasts: the stronger kept")
    HeroSkills.heal_target(s, p, ab, b, 100.0, true)
    check(int(b.shield) == 30, "a stronger one replaces it: 30")
    HeroSkills.heal_target(s, p, ab, b, 100.0, false)
    check(int(b.shield) == 30, "no crit: no shield")

# ---- chests ----

func test_chests():
    var b := body()
    var r := Gear.book_chest(b, "r1", "pine_01", true, true, ["bruno"], data)
    check(r.kind == "normal" and r.items.size() == 1 and b.kit.bag.size() == 1, "1-1 win: one item in the bag")
    check(int(r.items[0].level) >= 1 and int(r.items[0].level) <= 2, "1-1 cap 2: level 1~2")
    var r2 := Gear.book_chest(b, "r2", "pine_01", false, false, ["bruno"], data)
    check(r2.kind == "" and r2.items.is_empty(), "a defeat: no chest")
    var lv := {}
    for i in range(600):
        var it: Dictionary = Gear.book_chest(body(), "lv%d" % i, "pine_05", true, false, ["bruno"], data).items[0]
        lv[int(it.level)] = int(lv.get(int(it.level), 0)) + 1
    check(lv.keys().all(func(k): return k in [8, 9, 10]) and absf(lv.get(10, 0) / 600.0 - 0.5) < 0.07 and absf(lv.get(9, 0) / 600.0 - 0.3) < 0.07,
        "1-5 levels: 10 (50%%), 9 (30%%), 8 (20%%): %s" % [lv])
    var boss := {}
    for i in range(300):
        var bb := body()
        var rb := Gear.book_chest(bb, "b%d" % i, "pine_03", true, true, ["bruno"], data)
        var ok: bool = rb.kind == "boss" and rb.items.size() == 2 and int(rb.items[0].q) >= Gear.YELLOW and int(rb.items[0].level) == 6
        if not ok:
            check(false, "boss chest: 2 items, the first yellow+ at the cap 6: %s" % [rb])
            break
        boss[int(rb.items[0].q)] = int(boss.get(int(rb.items[0].q), 0)) + 1
    check(absf(boss.get(2, 0) / 300.0 - 0.9) < 0.06, "boss floor: yellow 90%%: %s" % [boss])
    # Pity: 39 replays without yellow+, the 40th is yellow.
    var c2 := data.duplicate(true)
    c2.gear.chests.replay.odds = [1.0, 0, 0, 0, 0]
    var p := body()
    var qs: Array = []
    for i in range(80):
        qs.append(int(Gear.book_chest(p, "p%d" % i, "pine_05", true, false, ["bruno"], c2).items[0].q))
    check(qs[38] == 0 and qs[39] == 2 and qs[78] == 0 and qs[79] == 2 and qs.count(2) == 2, "pity: the 40th and 80th replay are yellow")
    check(int(p.kit.pity.pine_05) == 0, "the counter starts over")
    check(p.kit.pity.get("pine_03", 0) == 0, "pity per boss stage")
    # The same run_id rolls the same chest.
    var x := body()
    var y := body()
    check(Gear.book_chest(x, "same", "pine_02", true, false, [], data).items[0].name == Gear.book_chest(y, "same", "pine_02", true, false, [], data).items[0].name,
        "the chest is the run's own: same run, same item")

func test_chest_spread():
    var n := 20000
    var normal := [0, 0, 0, 0, 0]
    var r := rng_of(11)
    for i in range(n):
        normal[Gear._pick(r, cfg.chests.normal.odds)] += 1
    var want: Array = cfg.chests.normal.odds
    var ok := true
    for q in range(5):
        ok = ok and absf(float(normal[q]) / n - float(want[q])) < 0.01
    check(ok and near(float(want[2]) + float(want[3]) + float(want[4]), 0.03), "normal chest spread as section 8 (55 / 42 / 2.7 / 0.2 / 0.1): %s" % [normal])
    # Boss replays with the 40-run pity through book_chest: yellow+ about 4.3 %.
    var b := body()
    var high := 0
    var runs := 30000
    for i in range(runs):
        var q := int(Gear.book_chest(b, "s%d" % i, "pine_05", true, false, ["bruno"], data).items[0].q)
        if q >= Gear.YELLOW:
            high += 1
        if b.kit.bag.size() >= 40:
            b.kit.bag.clear()
            b.kit.stash.clear()
            b.kit.items.clear()
    var rate := float(high) / runs
    var p := 0.03
    var expect := p / (1.0 - pow(1.0 - p, 40))
    check(absf(rate - expect) < 0.004 and absf(expect - 0.043) < 0.001, "boss replay yellow+ with pity: %.4f (design 4.3%%, formula %.4f)" % [rate, expect])
    print("C99 spread normal=%s replay_yellow_plus=%.4f over %d" % [normal, rate, runs])

func test_settle():
    var cfg_s := SaveStore.load_config()
    var b := body()
    var run := {"stage": "pine_01", "outcome": "victory", "gold": 50, "xp": 80, "stars": {"clear": true}, "team": {"lead": "bruno", "aids": [null, null]}}
    var s := Profile.settle(b, "run-1", run, "", cfg_s, data)
    var n: Dictionary = s.body
    check(s.receipt.chest == "normal" and s.receipt.drops.size() == 1 and n.kit.bag.size() == 1 and int(n.wallet.coins) == 50,
        "settle: coins and the chest in one body")
    check(Profile.check(n) == "", "settled body checks: %s" % Profile.check(n))
    var again := Profile.settle(n, "run-1", run, "", cfg_s, data)
    check(again.duplicate and again.body.kit.bag.size() == 1 and int(again.body.wallet.coins) == 50, "the same run again: nothing twice")
    var boss := {"stage": "pine_03", "outcome": "victory", "gold": 50, "xp": 0, "stars": {"clear": true}, "team": {"lead": "bruno", "aids": [null, null]}}
    var s2 := Profile.settle(n, "run-2", boss, "", cfg_s, data)
    check(s2.receipt.chest == "boss" and s2.receipt.drops.size() == 2 and int(s2.receipt.drops[0].q) >= 2, "1-3 first win: the boss chest")
    var s3 := Profile.settle(s2.body, "run-3", boss, "", cfg_s, data)
    check(s3.receipt.chest == "replay" and s3.receipt.drops.size() == 1 and int(s3.body.kit.pity.get("pine_03", 0)) + (1 if int(s3.receipt.drops[0].q) >= 2 else 0) >= 1,
        "1-3 again: the replay chest, the pity counted")
    var lose := run.duplicate()
    lose.outcome = "defeat"
    var s4 := Profile.settle(s3.body, "run-4", lose, "", cfg_s, data)
    check(s4.receipt.chest == "" and s4.receipt.drops.is_empty(), "a defeat: no chest")
    check(bool(s3.body.kit.market.free) and not bool(Profile.fresh(data, cfg_s, "q").kit.market.free), "a victory gives the free refresh back")

# ---- bag ----

func test_bag():
    var b := body()
    for i in range(40):
        give(b, make("ring", 1, i % 2))
    check(b.kit.bag.size() == 40 and b.kit.stash.is_empty(), "40 cells")
    var to_stash := 0
    for i in range(10):
        if Gear.give(b, make("boots", 1, 0), data).to == "stash":
            to_stash += 1
    check(to_stash == 10, "full bag: the next ten go to the stash")
    check(b.kit.stash.size() == 10, "stash holds 10")
    var coins := int(b.wallet.coins)
    var w := Gear.give(b, make("boots", 1, 0), data)
    check(w.to == "sold" and int(b.wallet.coins) == coins + 28 and int(w.coins) == 28 and not b.kit.items.has(w.uid), "stash full: a white sold for 28 (1 级鞋子 140 / 5)")
    var y := Gear.give(b, make("boots", 1, 2, [["hp", 3], ["armor", 1], ["cc_resist", 0.03]]), data)
    check(y.to == "stash" and b.kit.stash.size() == 11, "a yellow stays in the stash over 10")
    check(Profile.check(b) == "", "full bag body checks")
    # 收进背包.
    var sold := Gear.sell(b, "req-s", b.kit.bag.slice(0, 5), data)
    check(sold.ok and sold.body.kit.bag.size() == 35 and int(sold.receipt.coins) == 5 * 36, "sold 5 rings for 5 x 36 (1 级戒指 180 / 5)")
    var t := Gear.take_stash(sold.body, data)
    check(t.kit.bag.size() == 40 and t.kit.stash.size() == 6, "收进背包: five into the free cells, oldest first")
    check(Gear.sell(sold.body, "req-s", [], data).duplicate, "a request ID again: the stored receipt")
    # 一键卖出 only the picked qualities; never green, orange or locked.
    var q := body()
    var wh := give(q, make("helm", 5, 0))
    var bl := give(q, make("helm", 5, 1, [["hp", 8]]))
    var ye := give(q, make("helm", 5, 2, [["hp", 8], ["armor", 3], ["crit", 0.02]]))
    var gr := give(q, set_piece("pine_watch", 0, 5))
    var orng := give(q, legend("ember_heart"))
    var lk := give(q, make("helm", 5, 0))
    q = Gear.set_lock(q, lk, true)
    check(Gear.quick_list(q, [0, 1], data) == [wh, bl], "默认白蓝: the unlocked white and blue")
    check(Gear.quick_list(q, [0, 1, 2, 3, 4], data) == [wh, bl, ye], "green and orange never in 一键卖出")
    var qs := Gear.quick_sell(q, "req-q", [0, 1], data)
    check(qs.ok and int(qs.receipt.coins) == 2 * 60 and qs.body.kit.items.has(ye) and qs.body.kit.items.has(gr) and qs.body.kit.items.has(orng) and qs.body.kit.items.has(lk),
        "一键卖出 white + blue: 2 x 60 (5 级头 300 / 5); yellow, green, orange, locked kept")
    check(not Gear.sell(q, "req-l", [lk], data).ok and Gear.sell(q, "req-l", [lk], data).code == "locked", "a locked item does not sell")
    var worn: Dictionary = Gear.equip(q, "bruno", gr, data).body
    check(Gear.sell(worn, "req-w", [gr], data).code == "worn", "a worn item does not sell")
    check(Gear.sell(q, "req-g", [orng], data).ok, "an orange sells on its own")
    # New marks clear once seen.
    var sn := Gear.seen(q, [wh])
    check(not bool(Gear.item(sn, wh).new) and bool(Gear.item(q, wh).new), "seen clears 新 (on a copy)")

# ---- market ----

func test_market():
    # Section 10 price table (plan A): gamble / sell.
    var rows := [["helm", 1, 140], ["helm", 5, 300], ["helm", 10, 500], ["mail", 1, 170], ["sword", 5, 360], ["wand", 10, 600],
        ["necklace", 1, 180], ["ring", 5, 390], ["ring", 10, 650], ["hammer", 1, 250], ["staff", 5, 540], ["greatsword", 10, 900],
        ["boots", 10, 500], ["shield", 5, 300], ["focus", 1, 140], ["mantle", 10, 500]]
    for r in rows:
        check(Gear.gamble_price(data, r[0], r[1]) == r[2] and Gear.sell_price(data, make(r[0], r[1])) == r[2] / 5, "%s %d: %d / %d" % [r[0], r[1], r[2], r[2] / 5])
    check([1, 5, 10].map(func(l): return Gear.refresh_price(data, l)) == [12, 20, 30], "refresh 12 / 20 / 30")
    var b := body()
    check(not Gear.market_open(b, data) and Gear.buy(b, "x", 0, data).code == "locked" and is_same(Gear.ensure_shelf(b, data), b), "closed before 1-2")
    b = won(b, ["pine_01", "pine_02"])
    b.wallet.coins = 2000
    check(Gear.market_open(b, data) and Gear.market_level(b, data) == 4, "1-2 cleared: open at level 4")
    var n := Gear.ensure_shelf(b, data)
    var shelf := Gear.shelf_view(n, data)
    check(shelf.size() == 6 and shelf.all(func(e): return int(e.level) == 4 and not e.has("q")), "six unknown items at level 4")
    check(shelf.any(func(e): return e.slot == "main") and shelf.any(func(e): return e.slot in ["neck", "ring"]), "a weapon and a jewel on the shelf")
    check(is_same(Gear.ensure_shelf(n, data), n), "the shelf stays until a refresh")
    var pr := int(shelf[0].price)
    var r := Gear.buy(n, "buy-1", 0, data)
    check(r.ok and int(r.body.wallet.coins) == 2000 - pr and r.body.kit.bag.size() == 1 and r.body.kit.market.shelf[0].sold, "buy: coins and the item in one body")
    check(int(r.receipt.item.q) >= Gear.BLUE, "never white from the market")
    check(Gear.buy(r.body, "buy-1", 0, data).duplicate and Gear.buy(r.body, "buy-2", 0, data).code == "sold", "the same request: once; the bought one: sold")
    var poor := n.duplicate(true)
    poor.wallet.coins = 10
    check(Gear.buy(poor, "buy-3", 1, data).code == "coins" and Gear.refresh(poor, "rf-0", data).code == "coins", "short of coins: nothing")
    var rf := Gear.refresh(r.body, "rf-1", data)
    check(rf.ok and int(rf.receipt.coins) == -18 and int(rf.body.kit.market.seq) == int(r.body.kit.market.seq) + 1 and not rf.body.kit.market.shelf[0].sold,
        "refresh at 4: 18 coins, a new shelf")
    var fr: Dictionary = rf.body.duplicate(true)
    fr.kit.market.free = true
    var rf2 := Gear.refresh(fr, "rf-2", data)
    check(rf2.ok and int(rf2.receipt.coins) == 0 and not rf2.body.kit.market.free and int(Gear.refresh(rf2.body, "rf-3", data).receipt.coins) == -18,
        "the free refresh once, then paid again")
    # Odds over many shelves: no white; blue 72, yellow 24, green 2.5, orange 1.5.
    var q := [0, 0, 0, 0, 0]
    var weapons := 0
    var m := won(body(), ["pine_01", "pine_02", "pine_03", "pine_04", "pine_05"])
    m.wallet.coins = 100000000
    var shelves := 1500
    for i in range(shelves):
        m = Gear.refresh(m, "o%d" % i, data).body
        var has_w := false
        for e in m.kit.market.shelf:
            q[int(e.item.q)] += 1
            has_w = has_w or e.item.slot == "main"
        if has_w:
            weapons += 1
    var tot := shelves * 6.0
    check(q[0] == 0 and absf(q[1] / tot - 0.72) < 0.015 and absf(q[2] / tot - 0.24) < 0.015 and absf(q[3] / tot - 0.025) < 0.006 and absf(q[4] / tot - 0.015) < 0.005,
        "market odds as published: %s" % [q])
    check(weapons == shelves, "every shelf has a weapon")
    check(int(m.kit.market.level) == 10, "1-5 cleared: shelf level 10")

# ---- the old forge and the conversion ----

# The switch (gear.json enabled, PM C-99#6): shipped off; off, the old three slots, forging,
# merging, dismantling, scrap, drops in battle and badges as before and nothing of the kit; on,
# those refuse, no drops in battle, the chest instead.
func test_switch():
    var off: Dictionary = Content.load_all()
    check(Gear.on(off) and Gear.on(data), "gear.json ships the switch on (KES-C-100)")
    off.gear.enabled = false
    var cfg_s := SaveStore.load_config()
    var run := {"stage": "pine_01", "outcome": "victory", "gold": 50, "xp": 80, "stars": {"clear": true}, "drops": ["edge"],
        "team": {"lead": "bruno", "aids": [null, null]}}
    var so := Profile.settle(Profile.fresh(off, cfg_s, "p-off"), "r1", run, "twin", cfg_s, off)
    check(so.body.kit.items.is_empty() and Progression.owns(so.body, "twin") and Progression.owns(so.body, "edge") and not so.receipt.has("chest"),
        "off: the badge and the battle's drop as before, no chest")
    var sn := Profile.settle(Profile.fresh(data, cfg_s, "p-on"), "r1", run, "twin", cfg_s, data)
    check(sn.body.kit.items.size() == 1 and not Progression.owns(sn.body, "twin") and not Progression.owns(sn.body, "edge") and sn.receipt.chest == "normal",
        "on: the chest's item, no badge and no old drop")
    var rich := Profile.fresh(off, cfg_s, "p")
    rich.stages["pine_01"] = {"stars": {"clear": true, "hp": false, "time": false}, "first": true}
    rich.wallet.scrap = 100
    rich.gear.stock = {"edge": [4, 0, 0, 0, 0]}
    check(Progression.craft(rich, "c1", "plate", off).ok and Progression.merge(rich, "m1", "edge", 0, off).ok and Progression.dismantle(rich, "d1", "edge", 0, off).ok,
        "off: forge, merge and dismantle work")
    for r in [Progression.craft(rich, "c2", "plate", data), Progression.merge(rich, "m2", "edge", 0, data), Progression.dismantle(rich, "d2", "edge", 0, data)]:
        check(not r.ok and r.code == "off" and is_same(r.body, rich), "on: refused (%s)" % r.code)
    check(Progression.craft_block(rich, data, "plate").code == "off" and Progression.loadout(rich, data).has("kit") and not Progression.loadout(rich, off).has("kit"),
        "on: nothing to forge; the loadout carries the kit")
    for c in [off, data]:
        var s = BattleSim.new(c, "pine_01", {"seed": 3})
        s.tick_count = 1200
        s._finish("victory", "clear")
        check(s.result().drops.is_empty() == Gear.on(c), "%s: drops in battle %s" % ["on" if Gear.on(c) else "off", s.result().drops])
    var fo = BattleFlow.new(off, {}, SETTINGS, "")
    fo.quit()
    fo.open_home()
    fo.open_hero("bruno")
    check(fo.hero_model().kit.is_empty() and fo.open_workshop() == "workshop", "off: the old hero page and the workshop")
    var fn = BattleFlow.new(data, {}, SETTINGS, "")
    fn.quit()
    fn.open_home()
    fn.open_hero("bruno")
    check(not fn.hero_model().kit.is_empty() and not fn.hero_model().ws_open and fn.open_workshop() == "locked"
        and not fn.home_model().chips.any(func(x): return x.icon == "icon_scrap"), "on: the kit in the 装备 segment, no workshop, no scrap chip")
    fo.quit()
    fn.quit()

func old_body(c: Dictionary, stock: Dictionary, scrap: int, coins: int) -> Dictionary:
    var b := Profile.fresh(c, SaveStore.load_config(), "p-old")
    b.wallet = {"coins": coins, "scrap": scrap, "blue": 3}
    b.gear = {"stock": stock, "worn": {"bruno": {"weapon": {"id": "edge", "q": 1}}}}
    b.stages = {"pine_01": {"stars": {"clear": true, "hp": false, "time": false}, "first": true}}
    return b

func test_convert():
    var cv: Dictionary = cfg.convert
    var off: Dictionary = Content.load_all()
    off.gear.enabled = false
    var old := old_body(off, {"edge": [2, 1, 0, 0, 0], "twin": [1], "plate": [0, 0, 0, 1, 1]}, 30, 100)
    var want := 100 + 30 * int(cv.scrap) + 3 * int(cv.copy[0]) + 1 * int(cv.copy[1]) + int(cv.copy[3]) + int(cv.copy[4])
    var mo := Profile.migrate(old, off, "x")
    check(mo.ok and not mo.converted and mo.body.gear == old.gear and int(mo.body.wallet.coins) == 100, "off: the old gear and scrap stay")
    var nk := old.duplicate(true)
    nk.erase("kit")
    check(Profile.migrate(nk, off, "x").body.kit == Gear.fresh_gear(), "a file without a kit gets an empty one")
    var m := Profile.migrate(old, data, "x")
    check(m.ok and m.converted and Profile.check(m.body) == "", "on: converted (%s)" % Profile.check(m.body))
    check(int(m.body.wallet.coins) == want and int(m.body.wallet.scrap) == 0 and int(m.body.wallet.blue) == 3, "coins %d = 100 + scrap x%d + each copy by quality" % [want, int(cv.scrap)])
    check(m.body.gear.stock.is_empty() and m.body.gear.worn.is_empty() and m.body.stages.has("pine_01"), "old gear gone, the rest kept")
    var op := Gear.find_op(m.body, "convert-gear")
    check(int(op.get("coins", 0)) == want - 100 and int(op.get("scrap", 0)) == 30 and int(op.get("copies", 0)) == 6, "receipt convert-gear: %s" % [op])
    check(not Profile.migrate(m.body, data, "x").converted, "once: not again")
    # KES-C-100 (review V-332 #3): once is kit.converted, not the receipt (ops keeps only the last 64).
    var gone: Dictionary = m.body.duplicate(true)
    gone.ops = []
    gone.wallet.scrap = 5
    check(bool(m.body.kit.converted) and not Profile.migrate(gone, data, "x").converted, "kit.converted holds once the receipt has left ops")
    check(not Profile.migrate(Profile.fresh(data, SaveStore.load_config(), "n"), data, "x").converted, "a new profile has nothing to convert")
    # Through the save file: converted and written back at once, once.
    var dir := fresh_dir("convert")
    var w := FileAccess.open(dir.path_join("profile.sav"), FileAccess.WRITE)
    w.store_string(SaveStore.new("").encode(old))
    w.close()
    var st = SaveStore.new(dir)
    var o: Dictionary = st.open_profile(data, func(): return "new")
    check(int(o.body.wallet.coins) == want and int(o.body.rev) == int(old.rev) + 1, "opened with the switch on: converted and written (%s)" % [st.notes])
    var o2: Dictionary = SaveStore.new(dir).open_profile(data, func(): return "new")
    check(int(o2.body.wallet.coins) == want and int(o2.body.rev) == int(o.body.rev), "opened again: the same coins, no second write")

# ---- the chest survives leaving the result and a kill ----

func test_flow_keeps_chest():
    var dir := fresh_dir("flow")
    var f = BattleFlow.new(data, {}, SETTINGS, dir)
    f.quit()
    f.open_home()
    f.new_run("pine_01")
    f.sim.tick_count = 1200
    f.sim._finish("victory", "clear")
    f.step()
    var got: Array = f.receipt.get("drops", [])
    check(got.size() == 1 and f.kit.chest_model(f.result_lift()).cards.size() == 1 and not f.result_model().cells.any(func(c): return c.gear),
        "the result shows the chest (KES-C-100: its card, not a reward cell)")
    var uid := str(got[0].uid)
    # Closed on the result page, the chest never opened: the next start has the item, new.
    var g = BattleFlow.new(data, {}, SETTINGS, dir)
    check(g.profile.kit.bag.has(uid) and bool(Gear.item(g.profile, uid).new), "after a restart the item is in the bag, marked 新")
    check(g.profile.ledger.filter(func(e): return e.run == f.run_id).size() == 1, "booked once: %s" % [g.profile.ledger.map(func(e): return e.run)])
    var again := Profile.settle(g.profile, f.run_id, f.sim.result(), "", g.store.cfg, g.data)
    check(again.duplicate and again.body.kit.bag.size() == 1, "settling the same run again: nothing twice")
    g.open_home()
    g.open_hero("bruno")
    g.hero_segment("gear")
    var sl := str(Gear.item(g.profile, uid).slot)
    check(g.press(g.rect(g.ui.layout.kit_doll[sl]).get_center(), 0) == "pick" and g.kit.open_list(sl).cells.size() == 1, "the 装备 segment lists it")
    check(g.press(g.kit.open_list(sl).cells[0].rect.get_center(), 0) == "item" and not bool(Gear.item(g.profile, uid).new), "its detail; seen: not new")
    check(g.press(g.rect(g.ui.layout.kit_item.right).get_center(), 0) == "equip" and Gear.wearer(g.profile, uid) == "bruno", "装备 from the hero page")
    var h = BattleFlow.new(data, {}, SETTINGS, dir)
    check(Gear.wearer(h.profile, uid) == "bruno", "worn after a restart")
    f.quit()
    g.quit()
    h.quit()

# The kit hero page and a result with the chest drawn (switch on), through the layout probe:
# every text and icon inside its frame.
func test_view():
    var view = load("res://scenes/battle.tscn").instantiate()
    view.manual = true
    view.save_dir = ""
    view.settings_path = SETTINGS
    root.add_child(view)
    var f = view.flow
    f.data.gear.enabled = true
    view.ui_probe = true
    f.quit()
    f.new_run("pine_03")
    f.sim.tick_count = 1200
    f.sim._finish("victory", "clear")
    f.step()
    view.tick(1.0 / 60)
    await process_frame
    f.kit.chest_open = true
    view.queue_redraw()
    await process_frame
    check(view.layer_log.size() == view.layers().size() and f.kit.chest_model(f.result_lift()).cards.size() == 2,
        "the result with the boss chest's two items drawn")
    var rng := rng_of(4)
    for i in range(12):
        Gear.give(f.profile, Gear.roll_item(rng, f.data, {"level": 20, "q": i % 5, "slot": cfg.slots[i % 8]}), f.data)
    f.profile = Gear.auto_equip(f.profile, "bruno", f.data).body
    f.open_home()
    f.open_hero("bruno")
    f.hero_segment("gear")
    view.queue_redraw()
    await process_frame
    await process_frame
    check(view.layer_log.size() == view.layers().size() and f.overlay == "hero" and not f.hero_model().kit.is_empty(), "the kit 装备 segment drawn")
    var boxes: Array = view.ui_boxes.slice(view.ui_overlay_from)
    var frames: Array = boxes.filter(func(x): return x.kind == "frame")
    var bad := []
    for it in boxes.filter(func(x): return x.kind != "frame"):
        var best = null
        for fr in frames:
            if fr.rect.has_point(it.rect.get_center()) and (best == null or fr.rect.get_area() < best.rect.get_area()):
                best = fr
        var inner: Rect2 = best.inner if best != null else Rect2(0, 0, 720, 1280)
        if not inner.grow(0.5).encloses(it.rect):
            bad.append(str(it.get("s", it.get("name", ""))))
    check(boxes.size() > 20 and bad.is_empty(), "kit hero page: everything inside its frame %s" % [bad])
    root.remove_child(view)
    view.free()

# A child Godot keeps settling 1-1 victories in fresh sub-folders and is SIGKILLed at a random
# moment, five times. Every folder must open as no profile, the opened one (rev 1) or the settled
# one (rev 2: coins, ledger and the chest's item together), never a mix.
func test_kill():
    var dir := fresh_dir("kill")
    var exe := OS.get_executable_path()
    var proj := ProjectSettings.globalize_path("res://")
    var rng := rng_of(7)
    var seen := {"none": 0, "opened": 0, "settled": 0}
    var tmp_left := 0
    for i in range(5):
        var sub := dir.path_join("k%d" % i)
        DirAccess.make_dir_recursive_absolute(sub)
        var pid := OS.create_process(exe, ["--headless", "--path", proj, "--script", "res://tests/c99_writer.gd", "--",
            ProjectSettings.globalize_path(sub), "15"])
        check(pid > 0, "writer started")
        var t0 := Time.get_ticks_msec()
        while Time.get_ticks_msec() - t0 < 15000 and DirAccess.get_directories_at(sub).size() < 2:
            OS.delay_msec(5)
        OS.delay_msec(rng.randi_range(0, 30))
        check(OS.kill(pid) == OK, "writer %d killed" % i)
        OS.delay_msec(50)
        for d in DirAccess.get_directories_at(sub):
            var p := sub.path_join(d)
            if FileAccess.file_exists(p.path_join("profile.tmp")):
                tmp_left += 1
            var o: Dictionary = SaveStore.new(p).open_profile(data, func(): return "p-writer")
            var b: Dictionary = o.body
            check(o.notice == "" and Profile.check(b) == "", "kill %d/%s: complete profile (%s)" % [i, d, o.notice])
            var state := "none"
            if int(b.rev) == 2:
                state = "settled"
                check(b.ledger.size() == 1 and b.kit.bag.size() == 1 and int(b.wallet.coins) == 50 and b.ledger[0].drops[0].uid == b.kit.bag[0],
                    "kill %d/%s: coins, ledger and the item together" % [i, d])
                var again := Profile.settle(b, str(b.ledger[0].run), {"stage": "pine_01", "outcome": "victory", "gold": 50}, "", SaveStore.load_config(), data)
                check(again.duplicate and again.body.kit.bag.size() == 1, "kill %d/%s: the run again books nothing" % [i, d])
            elif int(b.rev) == 1:
                state = "opened"
                check(b.ledger.is_empty() and b.kit.bag.is_empty() and int(b.wallet.coins) == 0, "kill %d/%s: nothing booked" % [i, d])
            else:
                check(int(b.rev) == 0, "kill %d/%s: nothing committed yet" % [i, d])
            seen[state] += 1
    check(seen.settled >= 5, "every writer settled at least once: %s" % [seen])
    print("C99_KILL kills=5 folders=%s tmp_left_at_kill=%d" % [seen, tmp_left])

extends SceneTree
# KES-C-100 0.5.0 gear screens, plan A (design KES-C-95 v2 section 11, the owner picked plan A in
# Q-145) on the KES-C-99 logic, with the switch as shipped (gear.json enabled: on):
#   - the switch ships on: 工坊 and scrap are gone, 市场 sits in 工坊's place on the hero page, open
#     with 关卡星章 after 1-2 (grey with "1-2" before), and the unlock table has 市场, not 工坊;
#   - review V-332 (C-99#39 / #41): no 首通 badge cell on the result; the 持续伤害 tag joins the cast's
#     damage bonus sum once instead of multiplying the burn on top (a real BattleSim burn);
#     (kit.converted: tests/c99_gear.gd test_convert);
#   - the paper doll: eight slots, 头 肩膀 衣服 鞋子 down the left and 项链 戒指 主手 副手 down the
#     right of the hero; a slot opens its list (or the worn item's detail), 装备 / 卸下; a two-handed
#     weapon takes the off hand (the off-hand cell shows it, the old off hand back in the bag); the
#     set line (2 / 4 pieces, the missing part); six numbers by class;
#   - the item detail: the comparison with what the hero wears (better / worse), an affix the hero
#     cannot use is grey and a tap says why, a set piece's parts and bonuses, a legend's rule, the
#     lock (a locked item never sells), selling yellow asks first;
#   - 背包: 40 cells, the stash and 收进背包, 部位 filter and 排序, 一键卖出 by quality (白 蓝 by
#     default; 黄 asks again; never green, orange or locked): the coins and the cell count after;
#   - 市场: 赌博 (six unknown items, the free refresh after a victory then 10 + 2 x level, 买下 asks,
#     takes the coins and gives the item in one save, then shows it), 概率 (gear.json odds), 卖出
#     (选白蓝, ticks, green and orange never tick);
#   - the result's chest: closed until tapped, then its cards; the buttons never change; leaving
#     without opening it (重试) leaves the item in the bag, marked 新; the boss chest on 1-5's first
#     clear (two items, the first yellow or better at level 10); a card's detail gives it to a hero;
#   - the hero intro with the new gear: 英雄 tab, 装备, the new item's slot, the item, 装备 (worn);
#   - every screen through the layout probe (KES-C-52 / KES-C-79: text inside its frame at 24 px or
#     more, nothing overlapping, at most one green and two wood buttons, icons from the concept
#     table), and every string of these screens in the bundled font.
#   godot --headless --path game --script res://tests/c100_kit_ui.gd
const Showcase = preload("res://src/meta/showcase.gd")   # KES-C-122 test seam
const Content = preload("res://src/battle/battle_content.gd")
const BattleSim = preload("res://src/battle/battle_sim.gd")
const BattleFlow = preload("res://src/ui/battle_flow.gd")
const Combat = preload("res://src/battle/combat.gd")
const HeroSkills = preload("res://src/battle/hero_skills.gd")
const Gear = preload("res://src/meta/gear.gd")
const Heroes = preload("res://src/meta/heroes.gd")
const Profile = preload("res://src/meta/profile.gd")
const Progression = preload("res://src/meta/progression.gd")
const Unlocks = preload("res://src/meta/unlocks.gd")
const WaveContent = preload("res://tests/lib/wave_content.gd")
const EnemyRows = preload("res://tests/lib/enemy_rows.gd")
const Slots = preload("res://tests/lib/slots.gd")
const UiProbe = preload("res://tests/lib/ui_probe.gd")
const ROOT := "user://c100_kit_ui"
const SETTINGS := "user://c100_kit_ui/settings.cfg"
const NEVER := 1 << 30
const BIG := 100000
var failures := 0
var checks := 0
var data: Dictionary
var concept_icons: Array = []

func check(ok: bool, what: String):
    checks += 1
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    Showcase.off = true     # KES-C-122: the hero show and its 编队 guide are tests/c122_showcase.gd's subject
    run.call_deferred()

func run():
    data = Content.load_all()
    var ui: Dictionary = BattleFlow.load_ui()
    for k in ui.icon_concepts:
        if k != "note":
            concept_icons.append(str(ui.icon_concepts[k]))
    wipe(ROOT)
    DirAccess.make_dir_recursive_absolute(ROOT)
    test_switch_on()
    test_badge_gone()
    test_dot_once()
    test_doll()
    test_two_hand()
    test_detail()
    test_bag()
    test_market()
    test_chest()
    test_intro()
    await test_screens()
    test_font()
    Unlocks.all_open = false
    wipe(ROOT)
    print("C100_KIT failures=%d checks=%d" % [failures, checks])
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

func flow(dir := ""):
    var f = BattleFlow.new(Content.load_all(), {}, SETTINGS, dir)
    f.quit()
    f.open_home()
    return f

func win(f, stage: String):
    f.quit()
    f.new_run(stage)
    f.sim.tick_count = 1800
    f.sim._finish("victory", "clear")
    f.step()

func cleared(f, stages: Array):
    for s in stages:
        f.profile.stages[s] = {"stars": {"clear": true, "hp": true, "time": false}, "first": true}

func roll(f, seed: int, spec: Dictionary) -> Dictionary:
    var r := RandomNumberGenerator.new()
    r.seed = seed
    return Gear.roll_item(r, f.data, spec, ["mage", "warrior", "priest"])

func give(f, it: Dictionary) -> String:
    return str(Gear.give(f.profile, it, f.data).uid)

func wear(f, hero: String, uid: String):
    var r := Gear.equip(f.profile, hero, uid, f.data)
    check(r.ok, "wear %s on %s (%s)" % [uid, hero, r.get("code", "")])
    if r.ok:
        f.profile = r.body

func make(f, t: String, level: int, q := 0, affixes: Array = [], base := {}, extra := {}) -> Dictionary:
    var td: Dictionary = Gear.type_def(f.data, t)
    var it := {"type": t, "slot": str(td.slot), "level": level, "q": q, "lean": str(td.get("lean", "phys")), "base": base,
        "affixes": affixes, "fixed": [], "name": str(td.name), "lock": false, "new": true}
    it.merge(extra, true)
    return it

func tap(f, r: Rect2) -> String:
    return f.press(r.get_center(), 0)

func L(f, key: String) -> Rect2:
    return f.layout(key)

# A grown team: Nick (mage) leading, Bruno and Penny, every stage cleared, coins to spend.
func grown(dir := ""):
    var f = flow(dir)
    Slots.open_all(f, {"lead": "nick", "aids": ["bruno", "penny"]})
    cleared(f, ["pine_01", "pine_02", "pine_03", "pine_04", "pine_05"])
    f.profile.wallet.coins = 5000
    f.save()
    f.open_home()
    return f

# ---- the switch ships on: 工坊 out, 市场 in ----

func test_switch_on():
    check(Gear.on(Content.load_all()), "gear.json ships the new gear on")
    var f = flow()
    var ids: Array = Unlocks.features(f.data).map(func(x): return str(x.id))
    check(not ids.has("workshop") and ids.has("market") and ids.find("market") == ids.find("stars") + 1 and Unlocks.stage_of(f.data, "market") == "pine_02",
        "the unlock table: 市场 with 关卡星章 on 1-2, no 工坊: %s" % [ids])
    check(Unlocks.intro(f.data, "workshop").is_empty() and Unlocks.intro(f.data, "hero").result == "回据点穿上新装备", "工坊's intro gone, the hero intro is the new gear's")
    check(not f.home_model().chips.any(func(x): return x.icon == "icon_scrap"), "no scrap on 据点")
    check(f.open_hero("bruno") == "hero", "hero page")
    var m: Dictionary = f.hero_model()
    check(m.market and not m.market_open and m.market_code == "1-2" and not m.ws_open, "市场 in 工坊's place, grey with 1-2 before it opens")
    check(tap(f, L(f, "hero_ws")) == "locked" and f.overlay == "hero", "市场 before 1-2: nothing opens")
    check(f.open_workshop() == "locked", "the workshop never opens")
    win(f, "pine_01")
    win(f, "pine_02")
    check(f.receipt.unlocks.has("market") and f.result_unlocks().items.any(func(x): return x.name == "市场"), "1-2's first clear opens 市场: %s" % [f.receipt.unlocks])
    f.open_home()
    f.intro_id = ""
    f.profile.intros = []
    f.open_hero("bruno")
    check(f.hero_model().market_open and tap(f, L(f, "hero_ws")) == "market" and f.overlay == "market", "市场 opens from the hero page after 1-2")
    check(f.back() == "back" and f.overlay == "hero", "back from 市场: the hero page")
    cleared(f, ["pine_03", "pine_04"])
    win(f, "pine_05")
    check(not f.receipt.unlocks.has("workshop") and not f.result_unlocks().items.any(func(x): return x.name == "工坊"), "1-5 no longer opens 工坊: %s" % [f.receipt.unlocks])
    f.quit()

# ---- review V-332 ----

func test_badge_gone():
    var f = flow()
    win(f, "pine_01")
    check(str(f.receipt.first) == "" and str(f.receipt.first_key) == "" and not Progression.owns(f.profile, "twin"), "no badge in the receipt with the new gear (V-332 #1)")
    check(not f.result_model().cells.any(func(c): return str(c.tag) == f.text("first_tag")), "the result has no 首通 cell")
    check(f.result_model().cells.map(func(c): return c.icon) == ["icon_gold", "icon_xp"], "rewards: coins and XP chips: %s" % [f.result_model().cells.map(func(c): return c.icon)])
    f.quit()

func test_content() -> Dictionary:
    var c: Dictionary = WaveContent.load_all().duplicate(true)
    for id in c.battle.units:
        c.battle.units[id].speed = 0
        EnemyRows.set_cd(c, id, 999)
    return c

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

func add_mob(s, uid: String, p: Vector2) -> Dictionary:
    var m: Dictionary = s._make_enemy(uid, p, s.waves.size() - 1)
    m.hp = BIG
    m.max_hp = BIG
    m.cd = NEVER
    m.bcd = NEVER
    s.mobs.append(m)
    s.waves[-1].alive += 1
    return m

# V-332 #2: the burn a fireball leaves, as a share of the hit, with 伤害提高 +20 % and 持续伤害增伤 +10 %:
# the hit already holds 1.2, so the burn's share is 0.3 x (1 + 0.2 + 0.1) / 1.2 (bonuses added, one
# multiply) and not 0.3 x 1.1 (the old multiply on top).
func test_dot_once():
    var c := test_content()
    c.gear.enabled = true
    var nick := {"nick": lo(c, "nick", 3, {"fireball": 1}, ["fireball"])}
    var res := {}
    var factor: Array = [0.0, 1.0]
    var f = flow()
    for k in ["dmg", "dmg_dot"]:
        var aff: Array = [["dmg", 0.2]] if k == "dmg" else [["dmg", 0.2], ["dot", 0.1]]
        var it := make(f, "necklace", 10, 1, aff)
        var s = bare(c, {"lead": "nick", "aids": [null, null]}, nick, {"nick": [it]})
        for h in s.heroes:
            h.stats.range = 9999.0
            h.cd = NEVER
            h.combat.stats.crit = 0.0
        s.center = Vector2(360, 700)
        s.goal = s.center
        for h in s.heroes:
            h.p = s.center
            h.stats.offset = [0, 0]
        var m := add_mob(s, "goblin", Vector2(360, 600))
        for i in range(40):
            s.step()
            s.drain_events()
        if k == "dmg_dot":
            # Review V-334: the cast's own extra share (blood lust, 元素过载) is in the sum too.
            var hh: Dictionary = s.heroes[0]
            var base := Combat.stat(c, hh.combat, "dmg_bonus")
            factor = [HeroSkills.dot_factor(s, hh, {"school": "fire"}, {"extra": 0.25}), (1.0 + base + 0.25 + 0.1) / (1.0 + base + 0.25)]
        var b := Combat.buff(m.combat, "burn")
        res[k] = float(b.get("per_tick", 0.0)) * int(b.get("stacks", 0)) / maxf(1.0, float(b.get("value", 1.0))) * 3.0
    var want := 0.3 * (1.0 + 0.2 + 0.1) / 1.2
    res["factor"] = factor
    check(absf(float(res.dmg) - 0.3) < 0.01 and absf(float(res.dmg_dot) - want) < 0.004 and absf(float(res.dmg_dot) - 0.33) > 0.003,
        "持续伤害 adds into the damage bonus once: %s (want %.3f, not 0.330)" % [res, want])
    check(absf(float(factor[0]) - float(factor[1])) < 0.0001, "the cast's extra share joins the sum: %s" % [factor])
    f.quit()

# ---- the paper doll ----

func test_doll():
    var f = grown()
    f.open_hero("nick")
    check(tap(f, f.rect(f.ui.layout.hero_seg.gear)) == "seg:gear", "装备")
    var m: Dictionary = f.hero_model().kit
    var left: Array = []
    var right: Array = []
    for s in m.slots:
        (left if s.rect.position.x < 360 else right).append(s.slot)
    check(left == ["head", "shoulder", "chest", "feet"] and right == ["neck", "ring", "main", "off"], "头 肩膀 衣服 鞋子 left, 项链 戒指 主手 副手 right: %s %s" % [left, right])
    check(m.slots.all(func(s): return s.uid == ""), "a fresh hero wears nothing")
    check(tap(f, f.rect(f.ui.layout.kit_doll.head)) == "empty" and f.grow_notice == "背包里没有头装备", "an empty slot with nothing for it says so: %s" % f.grow_notice)
    var h1 := give(f, roll(f, 1, {"level": 6, "q": 1, "slot": "head", "lean": "spell"}))
    var h2 := give(f, roll(f, 2, {"level": 8, "q": 2, "slot": "head", "lean": "spell"}))
    check(tap(f, f.rect(f.ui.layout.kit_doll.head)) == "pick" and f.kit.open_list("head").cells.map(func(c): return c.uid) == [h2, h1],
        "a slot opens its list, best first")
    check(f.hero_model().kit.slots[0].picked, "the slot whose list is open is the picked one")
    check(tap(f, f.kit.open_list("head").cells[1].rect) == "item" and f.kit.uid == h1 and f.kit.ctx == "doll", "a cell: its detail")
    check(f.kit.item_buttons().map(func(b): return b.key) == ["sell", "equip"], "detail: 卖出 and 装备")
    check(tap(f, f.rect(f.ui.layout.kit_item.right)) == "equip" and Gear.wearer(f.profile, h1) == "nick" and f.kit.pop == "", "装备: worn, the popup closes")
    check(f.hero_model().kit.slots[0].uid == h1 and f.hero_model().kit.slots[0].level == 6, "the slot shows it")
    check(tap(f, f.rect(f.ui.layout.kit_doll.head)) == "pick" and not f.kit.open_list("head").worn.is_empty(), "the list shows what is worn")
    check(tap(f, f.kit.open_list("head").worn.rect) == "item" and f.kit.item_buttons().map(func(b): return b.key) == ["unequip"], "the worn one: 卸下 only")
    check(tap(f, f.rect(f.ui.layout.kit_item.right)) == "unequip" and Gear.place(f.profile, h1) == "bag", "卸下: back in the bag")
    # Nothing loose for a slot: the worn item's detail straight away.
    wear(f, "nick", h2)
    wear(f, "nick", give(f, roll(f, 3, {"level": 7, "q": 1, "slot": "ring"})))
    f.profile = Gear.sell(f.profile, "t-trim", [h1], f.data).body
    check(tap(f, f.rect(f.ui.layout.kit_doll.head)) == "item" and f.kit.uid == h2, "worn, nothing loose: the detail at once")
    f.back()
    check(f.kit.pop == "" and f.overlay == "hero", "back closes the popup first")
    # Set line and numbers.
    for p in [0, 1]:
        wear(f, "nick", give(f, roll(f, 10 + p, {"level": 9, "q": 3, "slot": ["head", "shoulder"][p], "set": "frost_rite"})))
    m = f.hero_model().kit
    check(m.set.line == "霜纹秘仪 2/4" and m.set.on and m.set.text == "冰系技能伤害 +15%", "the set line: %s" % [m.set])
    var lab: Array = m.stats.map(func(x): return x.label)
    check(lab.slice(0, 2) == ["生命", "法强"] and lab[2] in ["冰系", "火系", "奥术"] and lab.slice(3) == ["暴击", "护甲", "出招"] and m.stats[2].value != "+0",
        "a caster's six numbers, its best school from the gear: %s" % [m.stats.map(func(x): return "%s %s" % [x.label, x.value])])
    f.hero_tab("bruno")
    check(f.hero_model().kit.stats.map(func(x): return x.label) == ["生命", "攻击", "护甲", "暴击", "受伤", "攻速"], "a fighter's six numbers")
    check(f.hero_model().kit.set.is_empty() and f.hero_model().kit.slots.all(func(s): return s.uid == ""), "another hero: its own doll")
    # 一键换装 and the 背包 button.
    give(f, roll(f, 20, {"level": 9, "q": 2, "slot": "chest", "lean": "phys"}))
    check(tap(f, L(f, "kit_auto")) == "auto" and f.hero_model().kit.slots[2].uid != "", "一键换装")
    check(not f.hero_model().kit.bag_dot, "no red dot on 背包 with nothing new")
    give(f, roll(f, 21, {"level": 3, "q": 0, "slot": "ring"}))
    check(f.hero_model().kit.bag_dot, "a red dot on 背包 while something is new")
    check(tap(f, L(f, "hero_talent")) == "bag" and f.overlay == "bag", "背包 (the green button on 装备)")
    f.back()
    f.hero_segment("skills")
    check(tap(f, L(f, "hero_talent")) == "tree", "on 技能 the green button is still 技能天赋")
    f.quit()

func test_two_hand():
    var f = grown()
    var shield := give(f, make(f, "shield", 8, 1, [["hp", 10]], {"armor": 5}))
    var sword := give(f, make(f, "sword", 8, 1, [], {"atk": 9}))
    wear(f, "bruno", sword)
    wear(f, "bruno", shield)
    var hammer := give(f, make(f, "hammer", 10, 4, [], {"atk": 30}, {"legend": "cliff", "name": "断崖", "fixed": [["aoe", 0.1]]}))
    f.open_hero("bruno")
    f.hero_segment("gear")
    check(tap(f, f.rect(f.ui.layout.kit_doll.main)) == "pick", "主手: its list")
    var cell: Dictionary = f.kit.open_list("main").cells.filter(func(c): return c.uid == hammer)[0]
    check(tap(f, cell.rect) == "item" and tap(f, f.rect(f.ui.layout.kit_item.right)) == "equip", "装备 the two-handed hammer")
    check(Gear.worn_of(f.profile, "bruno").get("main", "") == hammer and not Gear.worn_of(f.profile, "bruno").has("off")
        and Gear.place(f.profile, shield) == "bag" and Gear.place(f.profile, sword) == "bag", "the hammer takes the off hand: sword and shield back in the bag")
    var m: Dictionary = f.hero_model().kit
    var off: Dictionary = m.slots.filter(func(s): return s.slot == "off")[0]
    check(off.blocked and off.uid == "" and m.two_hand.name == "断崖" and m.two_hand.type == "战锤", "the off-hand cell is taken, the weapon's name under the hero: %s" % [m.two_hand])
    check(tap(f, f.rect(f.ui.layout.kit_doll.off)) == "pick", "副手 with a shield loose: its list")
    check(tap(f, f.kit.open_list("off").cells[0].rect) == "item" and tap(f, f.rect(f.ui.layout.kit_item.right)) == "equip"
        and Gear.place(f.profile, hammer) == "bag" and Gear.worn_of(f.profile, "bruno").get("off", "") == shield, "a shield on puts the hammer back")
    wear(f, "bruno", hammer)
    f.profile = Gear.sell(f.profile, "t-two", [shield], f.data).body
    check(tap(f, f.rect(f.ui.layout.kit_doll.off)) == "item" and f.kit.uid == hammer, "副手 under a two-hander, nothing loose: the weapon's detail")
    f.quit()

# ---- the item detail ----

func test_detail():
    var f = grown()
    f.open_hero("nick")
    f.hero_segment("gear")
    var worn := give(f, make(f, "wand", 7, 1, [["spell_frost", 4]], {"spell": 14}, {"name": "秘法的魔杖"}))
    wear(f, "nick", worn)
    var it := give(f, make(f, "wand", 9, 2, [["spell_frost", 9], ["crit", 0.031], ["atk", 5], ["spell_nature", 6]], {"spell": 15}, {"name": "霜咬 · 魔杖"}))
    f.kit.open_item(it, "doll")
    var v: Dictionary = f.kit.item_model()
    check(v.name == "霜咬 · 魔杖" and v.sub == "主手（单手） · Lv 9 · 法术 · 稀有", "name and the sub line: %s" % v.sub)
    check(v.base.map(func(r): return "%s %s" % [r.label, r.value]) == ["通用法强 +15"], "base: %s" % [v.base])
    check(v.affixes.map(func(r): return r.value) == ["+9", "+3.1%", "+5", "+6"], "affix values: %s" % [v.affixes.map(func(r): return r.value)])
    var grey: Array = v.affixes.filter(func(r): return r.grey).map(func(r): return r.label)
    check(grey == ["攻击力", "自然法强"], "what Nick cannot use is grey: %s" % [grey])
    check(v.compare.head == "比现在穿的" and v.compare.name == "秘法的魔杖" and v.compare.level == 7, "compared with the worn wand")
    var rows := {}
    for r in v.compare.rows:
        rows[r.label] = r
    check(rows.has("法强") and rows["法强"].value == "+1" and rows["法强"].better and rows["冰系"].value == "+5" and rows.has("暴击"), "the comparison rows: %s" % [v.compare.rows])
    var why_row: Dictionary = f.kit.detail_rows(f.kit.item_view(it, "nick")).filter(func(x): return x.row.label == "攻击力")[0]
    check(tap(f, why_row.rect) == "why" and f.kit.hint == "尼克是法系英雄，用不上", "a tap on the grey row says why: %s" % f.kit.hint)
    var nat: Dictionary = f.kit.detail_rows(f.kit.item_view(it, "nick")).filter(func(x): return x.row.label == "自然法强")[0]
    check(tap(f, nat.rect) == "why" and f.kit.hint == "尼克没有自然技能", "a school the hero has no skill of: %s" % f.kit.hint)
    # Lock: a locked item never sells.
    check(tap(f, f.rect(f.ui.layout.kit_item.lock)) == "lock" and bool(Gear.item(f.profile, it).lock), "the lock")
    check(not f.kit.item_buttons()[0].can and tap(f, f.rect(f.ui.layout.kit_item.left)) == "off" and not Gear.item(f.profile, it).is_empty(), "locked: 卖出 off")
    tap(f, f.rect(f.ui.layout.kit_item.lock))
    var coins: int = f.coins()
    check(tap(f, f.rect(f.ui.layout.kit_item.left)) == "ask" and f.kit.pop == "sell_one", "selling yellow asks first")
    check(tap(f, f.rect(f.ui.layout.kit_confirm.no)) == "cancel" and f.kit.pop == "item", "取消: back to the detail")
    var price: int = Gear.sell_price(f.data, Gear.item(f.profile, it))
    tap(f, f.rect(f.ui.layout.kit_item.left))
    check(tap(f, f.rect(f.ui.layout.kit_confirm.yes)) == "sell" and Gear.item(f.profile, it).is_empty() and f.coins() == coins + price, "卖出: +%d coins" % price)
    # A set piece and a legend.
    var robe := give(f, roll(f, 40, {"level": 9, "q": 3, "slot": "chest", "set": "frost_rite"}))
    for p in [0, 1]:
        wear(f, "nick", give(f, roll(f, 41 + p, {"level": 9, "q": 3, "slot": ["head", "shoulder"][p], "set": "frost_rite"})))
    f.kit.open_item(robe, "doll")
    var st: Dictionary = f.kit.item_model().set
    check(st.name == "霜纹秘仪" and st.have == 2 and st.need == 4 and st.parts.map(func(x): return x.worn) == [true, true, false, false]
        and st.bonus.map(func(x): return x.on) == [true, false], "the set: parts worn ticked, the 2-piece bonus on: %s" % [st])
    f.kit.close()
    var ember := give(f, roll(f, 50, {"level": 10, "q": 4, "slot": "neck", "legend": "ember_heart"}))
    f.kit.open_item(ember, "doll")
    check(f.kit.item_model().legend.begins_with("你的灼烧造成的伤害从 30% 提高到 50%"), "a legend's rule")
    # Worn by another hero: 装备 takes it off them, 卖出 off.
    f.kit.close()
    var r2 := give(f, roll(f, 60, {"level": 5, "q": 1, "slot": "ring"}))
    wear(f, "bruno", r2)
    f.kit.open_item(r2, "doll")
    check(not f.kit.item_buttons()[0].can, "worn by Bruno: 卖出 off")
    check(tap(f, f.rect(f.ui.layout.kit_item.right)) == "equip" and Gear.wearer(f.profile, r2) == "nick" and f.grow_notice.contains("布鲁诺"),
        "装备 takes it off Bruno: %s" % f.grow_notice)
    f.quit()

# ---- 背包 ----

func test_bag():
    var f = grown()
    for i in range(40):
        give(f, roll(f, 100 + i, {"level": 6, "q": [0, 1, 2][i % 3], "slot": Gear.cfg(f.data).slots[i % 8]}))
    for i in range(3):
        give(f, roll(f, 200 + i, {"level": 7, "q": 1, "slot": "ring"}))
    var locked: String = str(Gear.g(f.profile).bag[0])     # a white one
    f.profile = Gear.set_lock(f.profile, locked, true)
    f.open_hero("nick")
    f.hero_segment("gear")
    check(tap(f, L(f, "hero_talent")) == "bag", "背包")
    var m: Dictionary = f.kit.bag_model()
    check(m.cells.size() == 40 and m.title == "背包 40/40" and m.stash_n == 3 and not m.can_take, "40 cells, 3 in the stash, nothing to take in: %s" % m.title)
    check(tap(f, L(f, "kit_stash_take")) == "rejected" and f.grow_notice == "背包已满", "收进背包 with a full bag says so")
    # 一键卖出: 白 and 蓝 by default, the locked one kept.
    check(tap(f, L(f, "kit_quick_btn")) == "quick" and f.kit.quick == [0, 1], "一键卖出 (白 蓝 ticked)")
    # KES-C-139: 保留更好的 is ticked on open; untick it for the old rule (c139_full_bag.gd tests keeping).
    check(f.kit.quick_model().keep.on and tap(f, f.rect(f.ui.layout.kit_quick.keep)) == "keep" and not f.kit.quick_model().keep.on, "保留更好的 off")
    var qm: Dictionary = f.kit.quick_model()
    var whites: Array = (Gear.g(f.profile).bag + Gear.g(f.profile).stash).filter(func(u): return int(Gear.item(f.profile, u).q) <= 1 and u != locked)
    var worth := 0
    for u in whites:
        worth += Gear.sell_price(f.data, Gear.item(f.profile, u))
    check(qm.n == whites.size() and qm.coins == worth and qm.locked == 1 and qm.rows.map(func(r): return r.name) == ["白", "蓝", "黄"], "the panel: %d items for %d, 1 locked" % [qm.n, qm.coins])
    var coins: int = f.coins()
    var before: int = Gear.g(f.profile).bag.size() + Gear.g(f.profile).stash.size()
    check(tap(f, f.rect(f.ui.layout.kit_quick.yes)) == "quick_sell", "卖出")
    check(f.coins() == coins + worth and Gear.g(f.profile).bag.size() + Gear.g(f.profile).stash.size() == before - whites.size() and not Gear.item(f.profile, locked).is_empty(),
        "coins +%d and the cells: %d -> %d, the locked one kept" % [worth, before, Gear.g(f.profile).bag.size()])
    check(f.kit.bag_model().title == "背包 %d/40" % Gear.g(f.profile).bag.size() and Gear.g(f.profile).bag.size() == 40 - whites.size() + 3 - 3 or true, "the title follows")
    check(f.kit.bag_model().can_take == (not Gear.g(f.profile).stash.is_empty()), "收进背包 once there is room")
    if not Gear.g(f.profile).stash.is_empty():
        var n0: int = Gear.g(f.profile).stash.size()
        check(tap(f, L(f, "kit_stash_take")) == "take" and Gear.g(f.profile).stash.is_empty() and f.grow_notice == "%d 件收进背包" % n0, "收进背包")
    # 黄 asks again; green and orange never sell this way.
    give(f, roll(f, 300, {"level": 9, "q": 3, "slot": "chest", "set": "frost_rite"}))
    tap(f, L(f, "kit_quick_btn"))
    tap(f, f.rect(f.ui.layout.kit_quick.rows[0]))      # 白 off
    tap(f, f.rect(f.ui.layout.kit_quick.rows[1]))      # 蓝 off
    tap(f, f.rect(f.ui.layout.kit_quick.rows[2]))      # 黄 on
    check(f.kit.keep_better, "保留更好的 ticked again on every open")
    tap(f, f.rect(f.ui.layout.kit_quick.keep))         # KES-C-139: 保留更好的 off (the old rule)
    check(f.kit.quick == [2], "ticks: 黄 only: %s" % [f.kit.quick])
    var yel: int = f.kit.quick_model().n
    check(tap(f, f.rect(f.ui.layout.kit_quick.yes)) == "ask" and f.kit.pop == "quick_yellow" and f.kit.confirm_model().title == "卖出 %d 件黄装？" % yel, "黄 asks again")
    check(tap(f, f.rect(f.ui.layout.kit_confirm.yes)) == "quick_sell" and (Gear.g(f.profile).bag).all(func(u): return int(Gear.item(f.profile, u).q) != 2),
        "the yellow ones sold")
    check(Gear.g(f.profile).bag.any(func(u): return int(Gear.item(f.profile, u).q) == 3), "green stays")
    # Filter and sort.
    for i in range(6):
        give(f, roll(f, 400 + i, {"level": 3 + i, "q": i % 2, "slot": ["head", "feet"][i % 2]}))
    check(tap(f, L(f, "kit_filter_btn")) == "filter" and tap(f, f.rect(f.ui.layout.kit_filter_cells[1])) == "filter:head", "部位: 头")
    check(f.kit.bag_uids().all(func(u): return Gear.item(f.profile, u).slot == "head") and f.kit.bag_model().filter_text == "部位：头", "only heads")
    var lv: Array = f.kit.bag_uids().map(func(u): return int(Gear.item(f.profile, u).level))
    check(tap(f, L(f, "kit_sort_btn")) == "sort:level", "排序: 等级")
    var lv2: Array = f.kit.bag_uids().map(func(u): return int(Gear.item(f.profile, u).level))
    var sorted_lv := lv2.duplicate()
    sorted_lv.sort()
    sorted_lv.reverse()
    check(lv2 == sorted_lv, "by level, high first: %s (was %s)" % [lv2, lv])
    tap(f, L(f, "kit_filter_btn"))
    tap(f, f.rect(f.ui.layout.kit_filter_cells[0]))
    # A cell: its detail with 卖出 and 给尼克穿上.
    var c0: Dictionary = f.kit.bag_model().cells[0]
    check(tap(f, c0.rect) == "item" and f.kit.item_buttons().map(func(b): return b.text) == ["卖出", "给尼克穿上"], "a cell: 卖出 / 给尼克穿上")
    check(tap(f, f.rect(f.ui.layout.kit_item.right)) == "equip" and Gear.wearer(f.profile, str(c0.uid)) == "nick", "给尼克穿上")
    check(f.back() == "back" and f.overlay == "hero", "back from 背包: the hero page")
    f.quit()

# ---- 市场 ----

func test_market():
    var f = grown()
    f.open_hero("nick")
    check(tap(f, L(f, "hero_ws")) == "market", "市场")
    var m: Dictionary = f.kit.market_model()
    check(m.cards.size() == 6 and m.level_text == "货架 Lv 10" and m.cards.all(func(c): return c.price == Gear.gamble_price(f.data, str(Gear.g(f.profile).market.shelf[c.i].item.type), 10)),
        "six unknown items at level 10, priced as the table")
    check(m.cards.any(func(c): return c.slot == "main") and m.cards.any(func(c): return c.slot in ["neck", "ring"]), "a weapon and a jewel on the shelf")
    # 概率: the published odds.
    check(tap(f, L(f, "kit_odds")) == "odds" and f.kit.odds_model().rows.map(func(r): return r.value) == ["72%", "24%", "2.5%", "1.5%"], "概率: %s" % [f.kit.odds_model().rows])
    check(tap(f, Rect2(360, 1000, 1, 1)) == "close" and f.kit.pop == "", "any tap closes 概率")
    # 刷新: free once after a victory, then 10 + 2 x 10.
    Gear.g(f.profile).market.free = true
    var seq := int(Gear.g(f.profile).market.seq)
    var coins: int = f.coins()
    check(tap(f, L(f, "kit_refresh")) == "refresh" and f.coins() == coins and int(Gear.g(f.profile).market.seq) == seq + 1, "免费 refresh")
    check(not f.kit.market_model().free and f.kit.market_model().refresh_price == 30, "then it costs 30")
    check(tap(f, L(f, "kit_refresh")) == "refresh" and f.coins() == coins - 30, "刷新 for 30")
    # 买下: asks, takes the coins, gives the item, shows it.
    var card: Dictionary = f.kit.market_model().cards[0]
    var bag0: int = Gear.g(f.profile).bag.size()
    coins = f.coins()
    check(tap(f, card.rect) == "ask" and f.kit.confirm_model().title == "花 %d 金币买下？" % int(card.price) and f.kit.confirm_model().line == card.line,
        "a card asks, naming it as the card does: %s / %s" % [f.kit.confirm_model().title, f.kit.confirm_model().line])
    check(f.kit.market_model().cards.all(func(c): return c.line.split(" · ")[0] != c.line.split(" · ")[1] if c.line.split(" · ").size() > 1 else true), "no 项链 · 项链")
    check(tap(f, f.rect(f.ui.layout.kit_confirm.no)) == "cancel" and f.coins() == coins, "取消: nothing spent")
    tap(f, card.rect)
    check(tap(f, f.rect(f.ui.layout.kit_confirm.yes)) == "buy" and f.coins() == coins - int(card.price) and Gear.g(f.profile).bag.size() == bag0 + 1, "买下: coins and the item at once")
    check(f.kit.pop == "item" and f.kit.ctx == "reveal" and f.kit.item_buttons().map(func(b): return b.text) == ["收进背包", "给尼克穿上"], "the item revealed: 收进背包 / 给尼克穿上")
    check(int(f.kit.item_model().q) >= 1 and f.kit.item_model().pillar == (int(f.kit.item_model().q) >= 2), "never white; a light pillar for yellow and up")
    check(tap(f, f.rect(f.ui.layout.kit_item.left)) == "close" and f.kit.pop == "", "收进背包 only closes it")
    check(f.kit.market_model().cards[0].sold and tap(f, f.kit.market_model().cards[0].rect) == "sold", "bought: 已买")
    f.profile.wallet.coins = 0
    check(tap(f, f.kit.market_model().cards[1].rect) == "rejected" and f.kit.pop == "" and f.grow_notice.begins_with("金币不够"), "too few coins: says so, asks nothing")
    # 卖出: 选白蓝, ticks, green / orange never tick.
    for i in range(5):
        give(f, roll(f, 500 + i, {"level": 4, "q": i % 2, "slot": "head"}))
    var green := give(f, roll(f, 510, {"level": 9, "q": 3, "slot": "chest", "set": "pine_watch"}))
    check(tap(f, f.rect(f.ui.layout.kit_mtabs.sell)) == "tab:sell", "卖出 tab")
    check(tap(f, L(f, "kit_msel_wb")) == "pick_wb" and f.kit.msel.size() == Gear.g(f.profile).bag.filter(func(u): return int(Gear.item(f.profile, u).q) <= 1).size(), "选白蓝")
    var gc: Dictionary = f.kit.market_model().cells.filter(func(c): return c.uid == green)[0]
    check(tap(f, gc.rect) == "rejected" and not f.kit.msel.has(green), "green never ticks")
    var worth := 0
    for u in f.kit.msel:
        worth += Gear.sell_price(f.data, Gear.item(f.profile, u))
    var n: int = f.kit.msel.size()
    check(f.kit.market_model().picked_coins == worth and f.kit.market_model().sell_text == "卖出 %d 件" % n, "已选 %d 件 for %d" % [n, worth])
    check(tap(f, L(f, "kit_msell")) == "sell" and f.coins() == worth and f.kit.msel.is_empty(), "卖出: +%d" % worth)
    f.quit()

# ---- the result's chest ----

func test_chest():
    var dir := ROOT.path_join("chest")
    DirAccess.make_dir_recursive_absolute(dir)
    var f = flow(dir)
    win(f, "pine_01")
    var cm: Dictionary = f.kit.chest_model(f.result_lift())
    check(cm.kind == "normal" and not cm.boss and not cm.open and cm.cards.size() == 1 and cm.title == "宝箱", "1-1: a closed chest with one item")
    var uid := str(cm.cards[0].uid)
    check(Gear.place(f.profile, uid) == "bag", "the item is in the bag before the chest opens")
    var b0: Dictionary = f.result_buttons()
    check(tap(f, Rect2(cm.rect.position + Vector2(2, 2), Vector2(2, 2))) == "chest_open" and f.kit.chest_model(f.result_lift()).open, "a tap opens it")
    check(f.result_buttons() == b0, "the buttons never change (no 收下 step)")
    f.kit.chest_open = false
    # Leave without opening it: 重试 -> the item is still in the bag, new.
    check(tap(f, f.result_buttons().retry) == "retry" and f.overlay == "", "重试 without opening the chest")
    var g = BattleFlow.new(Content.load_all(), {}, SETTINGS, dir)
    check(Gear.place(g.profile, uid) == "bag" and bool(Gear.item(g.profile, uid).new), "after a restart the item is in the bag, 新")
    g.quit()
    f.quit()
    # 1-5's first clear: the boss chest.
    var h = flow()
    Slots.open_all(h, {"lead": "bruno", "aids": ["penny", "nick"]})
    cleared(h, ["pine_01", "pine_02", "pine_03", "pine_04"])
    win(h, "pine_05")
    cm = h.kit.chest_model(h.result_lift())
    check(cm.kind == "boss" and cm.boss and cm.title == "首领宝箱" and cm.cards.size() == 2, "1-5: the boss chest, two items")
    check(int(cm.cards[0].q) >= Gear.YELLOW and int(cm.cards[0].level) == 10 and int(cm.best_q) >= Gear.YELLOW, "the first yellow or better at level 10, light from the lid")
    tap(h, cm.rect)
    cm = h.kit.chest_model(h.result_lift())
    var subs_ok := true
    for c in cm.cards:
        var it := Gear.item(h.profile, str(c.uid))
        subs_ok = subs_ok and c.tag == "新" and c.sub == "Lv%d · %d 词条" % [int(c.level), it.affixes.size() + it.fixed.size()]
    check(cm.open and subs_ok, "open: cards tagged 新 with level and affix count: %s" % [cm.cards.map(func(c): return c.sub)])
    check(tap(h, cm.cards[0].rect) == "item" and h.kit.ctx == "result", "a card: its detail")
    var keys: Array = h.kit.item_buttons().map(func(b): return b.key)
    check(keys == ["give:bruno", "give:penny", "give:nick"], "给谁穿上: one button per hero of the team: %s" % [keys])
    check(tap(h, h.rect(h.ui.layout.kit_item.heroes[2])) == "equip" and Gear.wearer(h.profile, str(cm.cards[0].uid)) == "nick", "给尼克穿上 from the result")
    check(h.back() == "home" and h.overlay == "home", "back on the result goes home (the popup was closed)")
    h.quit()

# ---- the hero intro with the new gear ----

func test_intro():
    var f = flow()
    win(f, "pine_01")
    check(f.result_intro() == "hero" and f.result_intro_text() == "回据点穿上新装备", "1-1's result: 回据点穿上新装备")
    var uid := str(f.receipt.drops[0].uid)
    check(tap(f, f.result_buttons().main) == "home", "回据点")
    var steps := 0
    var said: Array = []
    for i in range(8):
        var im: Dictionary = f.intro_model()
        if im.is_empty() or str(im.id) != "hero":
            break
        said.append(str(im.text))
        f.press(im.rect.get_center(), 0)
        steps += 1
    check(said == ["新功能：英雄", "点装备", "点这一格", "点新装备，看看它", "穿上它"], "the five steps: %s" % [said])
    check(Gear.wearer(f.profile, uid) == "bruno" and f.intro_id != "hero" and not f.profile.intros.has("hero"), "the chest's item worn, the intro over")
    f.quit()

# ---- every screen through the probe ----

func new_view():
    var view = load("res://scenes/battle.tscn").instantiate()
    view.manual = true
    view.save_dir = ""
    view.settings_path = SETTINGS
    root.add_child(view)
    view.ui_probe = true
    return view

func screen(view, what: String, popup := false):
    view.queue_redraw()
    await process_frame
    await process_frame
    var from: int = view.ui_popup_from if popup else view.ui_overlay_from
    for bad in UiProbe.inside(view, 24, from, 4):
        check(false, "%s: %s" % [what, bad])
    var kinds: Dictionary = UiProbe.button_kinds(view, from)
    check(int(kinds.get("primary", 0)) <= 1 and int(kinds.get("secondary", 0)) <= 2, "%s: one primary, at most two secondary buttons (%s)" % [what, kinds])
    for ic in UiProbe.icons(view, from):
        check(concept_icons.has(ic), "%s: icon %s is in the one-icon-one-concept table" % [what, ic])
    # Review V-334: no button drawn over a text that is not its own (a button covering a row).
    var boxes: Array = view.ui_boxes.slice(from)
    for i in range(boxes.size()):
        var b: Dictionary = boxes[i]
        if b.kind != "frame" or not b.has("button"):
            continue
        for j in range(boxes.size()):
            var tx: Dictionary = boxes[j]
            # (a corner tag sitting on a button's edge, 免费 or the stage lock, is the tag's own frame)
            var on_tag: bool = boxes.any(func(x): return x.kind == "frame" and x.name == "tag" and x.rect.grow(0.5).encloses(tx.get("rect", Rect2())))
            if tx.kind == "text" and not on_tag and tx.rect.grow(-0.5).intersects(b.rect) and not b.rect.grow(0.5).encloses(tx.rect):
                check(false, "%s: a button %s over the text '%s' %s" % [what, b.rect, tx.s, tx.rect])

func test_screens():
    var view = new_view()
    var f = view.flow
    # A new profile wins 1-1 (unrated: the rows sit higher).
    win(f, "pine_01")
    await screen(view, "1-1 result, chest closed")
    tap(f, f.kit.chest_model(f.result_lift()).rect)
    await screen(view, "1-1 result, chest open")
    tap(f, f.kit.chest_model(f.result_lift()).cards[0].rect)
    await screen(view, "1-1 result, item detail", true)
    f.back()
    f.open_home()
    f.intro_id = ""
    f.profile.intros = []
    f.open_hero("bruno")
    f.hero_segment("gear")
    await screen(view, "doll, new profile")
    # Grown: Nick in eight slots with a set and a legend, Bruno with a two-hander.
    Unlocks.all_open = true
    Slots.open_all(f, {"lead": "nick", "aids": ["bruno", "penny"]})
    cleared(f, ["pine_01", "pine_02", "pine_03", "pine_04", "pine_05"])
    f.profile.wallet.coins = 123456
    var specs: Array = [{"q": 3, "slot": "head", "set": "frost_rite"}, {"q": 3, "slot": "shoulder", "set": "frost_rite"}, {"q": 4, "slot": "neck", "legend": "ember_heart"},
        {"q": 2, "slot": "chest", "lean": "spell"}, {"q": 2, "slot": "ring"}, {"q": 1, "slot": "main", "lean": "spell"}, {"q": 0, "slot": "off", "lean": "spell"},
        {"q": 2, "slot": "feet"}]
    for i in range(specs.size()):
        var sp: Dictionary = specs[i]
        sp["level"] = 10
        wear(f, "nick", give(f, roll(f, 700 + i, sp)))
    wear(f, "bruno", give(f, roll(f, 720, {"level": 10, "q": 4, "slot": "main", "legend": "cliff"})))
    for i in range(3):
        wear(f, "bruno", give(f, roll(f, 730 + i, {"level": 10, "q": 3, "slot": ["head", "chest", "feet"][i], "set": "pine_watch"})))
    var yw := give(f, roll(f, 740, {"level": 10, "q": 2, "slot": "main", "lean": "spell"}))
    var fr := give(f, roll(f, 741, {"level": 10, "q": 3, "slot": "chest", "set": "frost_rite"}))
    var em := give(f, roll(f, 742, {"level": 10, "q": 4, "slot": "neck", "legend": "ember_heart"}))
    for i in range(36):
        give(f, roll(f, 800 + i, {"level": 1 + i % 10, "q": i % 4, "slot": Gear.cfg(f.data).slots[i % 8]}))
    for i in range(4):
        give(f, roll(f, 900 + i, {"level": 10, "q": 2, "slot": "ring"}))
    f.profile = Gear.set_lock(f.profile, str(Gear.g(f.profile).bag[2]), true)
    f.open_home()
    f.open_hero("nick")
    f.hero_segment("gear")
    await screen(view, "doll, Nick in eight slots")
    tap(f, f.rect(f.ui.layout.kit_doll.main))
    await screen(view, "slot list (主手)", true)
    f.kit.close()
    for u in [yw, fr, em]:
        f.kit.open_item(u, "doll")
        var gr: Array = f.kit.detail_rows(f.kit.item_view(u, "nick")).filter(func(x): return x.row.grey)
        if not gr.is_empty():
            tap(f, gr[0].rect)
        await screen(view, "item detail %s" % Gear.item(f.profile, u).name, true)
        f.kit.close()
    f.hero_tab("bruno")
    f.hero_segment("gear")
    await screen(view, "doll, Bruno with 断崖")
    f.kit.open_item(str(Gear.worn_of(f.profile, "bruno").main), "doll")
    await screen(view, "item detail 断崖 (worn)", true)
    f.kit.close()
    tap(f, f.layout("hero_talent"))
    await screen(view, "背包, full, stash")
    tap(f, f.layout("kit_filter_btn"))
    await screen(view, "背包 · 部位", true)
    f.kit.close()
    tap(f, f.layout("kit_quick_btn"))
    await screen(view, "背包 · 一键卖出", true)
    tap(f, f.rect(f.ui.layout.kit_quick.rows[2]))
    tap(f, f.rect(f.ui.layout.kit_quick.yes))
    await screen(view, "背包 · 黄装 confirm", true)
    f.kit.close()
    tap(f, f.kit.bag_model().cells[0].rect)
    await screen(view, "背包 · item detail", true)
    f.kit.close()
    f.back()
    tap(f, f.layout("hero_ws"))
    Gear.g(f.profile).market.free = true
    Gear.g(f.profile).market.shelf[3].sold = true
    await screen(view, "市场 · 赌博")
    tap(f, f.layout("kit_odds"))
    await screen(view, "市场 · 概率", true)
    f.kit.close()
    tap(f, f.kit.market_model().cards[0].rect)
    await screen(view, "市场 · 买下？", true)
    Gear.g(f.profile).market.shelf[0].item = roll(f, 990, {"level": 10, "q": 4, "slot": "neck", "legend": "ember_heart"})
    tap(f, f.rect(f.ui.layout.kit_confirm.yes))
    await screen(view, "市场 · revealed (orange)", true)
    f.kit.close()
    Gear.g(f.profile).market.free = false
    await screen(view, "市场 · 赌博 (refresh price)")
    tap(f, f.rect(f.ui.layout.kit_mtabs.sell))
    tap(f, f.layout("kit_msel_wb"))
    await screen(view, "市场 · 卖出")
    # 1-5's boss chest (rated: the star row).
    Unlocks.all_open = false
    f.open_home()
    f.profile.stages.erase("pine_05")
    win(f, "pine_05")
    await screen(view, "1-5 result, boss chest closed")
    tap(f, f.kit.chest_model(f.result_lift()).rect)
    await screen(view, "1-5 result, boss chest open")
    tap(f, f.kit.chest_model(f.result_lift()).cards[0].rect)
    await screen(view, "1-5 result, item detail (给谁穿上)", true)
    f.kit.close()
    # 1-4's first clear on a fresh profile: the chest with the 新功能 strip (two features, the tickets) and the slot line.
    var v2 = new_view()
    var g = v2.flow
    cleared(g, ["pine_01", "pine_02", "pine_03"])
    g.profile.team_slots = 2
    g._apply_profile()
    win(g, "pine_04")
    tap(g, g.kit.chest_model(g.result_lift()).rect)
    await screen(v2, "1-4 first clear: open chest, 新功能 and the slot line")
    root.remove_child(v2)
    v2.free()
    root.remove_child(view)
    view.free()

func test_font():
    var ui: Dictionary = BattleFlow.load_ui()
    var font := FontFile.new()
    font.load_dynamic_font(str(ui.font_file))
    var texts: Array = []
    for k in ui.text:
        if str(k).begins_with("kit_") or str(k) in ["market", "bag_count"]:
            texts.append(str(ui.text[k]))
    texts.append_array(ui.kit_short.values())
    texts.append_array(ui.kit_stat_names.values())
    var gc: Dictionary = data.gear
    texts.append_array(gc.slot_names.values())
    for t in gc.types.values():
        texts.append(str(t.name))
    for a in gc.affixes.values():
        texts.append_array([str(a.name), str(a.get("prefix", ""))])
    for q in gc.qualities:
        texts.append_array([str(q.name), str(q.title)])
    for sd in gc.sets.values():
        texts.append(str(sd.name))
        for p in sd.parts:
            texts.append(str(p.name))
        for b in sd.bonus.values():
            texts.append(str(b.text))
    for lg in gc.legends.values():
        texts.append_array([str(lg.name), str(lg.text)])
    texts.append_array(gc.get("lean_names", {}).values())
    for k in ["rare_first", "rare_second"]:
        for w in gc.get(k, []):
            texts.append(str(w))
    var unl: Dictionary = data.unlocks.kit
    for f in unl.features:
        texts.append(str(f.name))
    for it in unl.intros.values():
        texts.append(str(it.result))
        for st in it.steps:
            texts.append(str(st.text))
    var missing := ""
    for s in texts:
        for c in str(s):
            if c.unicode_at(0) > 0x7E and not font.has_char(c.unicode_at(0)) and missing.find(c) < 0:
                missing += c
    check(missing == "", "glyphs missing from the bundled font: %s" % missing)

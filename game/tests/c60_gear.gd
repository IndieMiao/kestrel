extends SceneTree
# KES-C-60 headless tests: each hero's own three gear slots (docs/design/heroes-growth-gear.html
# sections 5 and 8, plan A).
#  - AC1 only the wearer: on the real 1-1 field with three heroes, every gear's effect goes to
#    the hero wearing it (normal and skill damage, attack interval, its own skill cooldown as
#    lead or aid, max HP, speed, the rally point from the lead's boots only, badges by the
#    wearer's own skill, the purple plate's milestone heal); gear of a hero outside the team
#    stays on it and comes back with it.
#  - AC2 hero page: tabs, putting on (a free copy, else taken off another hero), taking off,
#    一键换装 before and after (free copies and heroes outside the team only, never a teammate),
#    home's slots under each hero and the growth screen's hero cards, the next battle; every
#    target inside the screen, 48 dp and apart; every text inside its frame (KES-C-52 probe).
#  - AC3 schema 6 -> 7: a new save with Bruno alone, a full save with four heroes and the whole
#    set, several copies of the set's templates, damaged fields; heroes, stock, talents, coins,
#    tickets kept, the set on the lead and spare copies on the aids; the game opens the old
#    file and keeps it once; a migration commit stopped at each step and a real child process
#    SIGKILLed while it opens old files (c60_writer.gd) always open as the old or the migrated
#    profile, never lost.
#   godot --headless --path game --script res://tests/c60_gear.gd
const Unlocks = preload("res://src/meta/unlocks.gd")
const BattleSim = preload("res://src/battle/battle_sim.gd")
const BattleFlow = preload("res://src/ui/battle_flow.gd")
const Content = preload("res://src/battle/battle_content.gd")
const Profile = preload("res://src/meta/profile.gd")
const Progression = preload("res://src/meta/progression.gd")
const SaveStore = preload("res://src/meta/save_store.gd")
const Slots = preload("res://tests/lib/slots.gd")
const ROOT := "user://c60_test"
const SCREEN := Rect2(0, 0, 720, 1280)
var failures := 0
var data: Dictionary
var cfg: Dictionary

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

# KES-C-100: gear.json ships the new gear on; this test checks the old three-slot gear, workshop and
# first clear badges (still there behind the switch), so it runs with the switch off (Gear.test_off).
const GearSwitch = preload("res://src/meta/gear.gd")

func _initialize():
    GearSwitch.test_off = true
    Unlocks.all_open = true      # KES-C-80: every feature open, no intros (tests/c80_unlocks.gd checks the opening)
    run.call_deferred()

func run():
    data = Content.load_all()
    cfg = SaveStore.load_config()
    test_wearer_only()
    test_bench_keeps_gear()
    test_rules()
    test_hero_page()
    test_layout()
    await test_probe()
    test_damaged()
    wipe(ROOT)
    print("C60_GEAR failures=%d" % failures)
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

func open(dir: String, repair := true) -> Dictionary:
    return SaveStore.new(dir).open_profile(data, BattleFlow.new_id.bind("p"), repair)

func team(lead, left = null, right = null) -> Dictionary:
    return {"lead": lead, "aids": [left, right]}

# The real 1-1 field, three heroes, no run upgrades.
func sim(gear, t := team("bruno", "penny", "nick")):
    return BattleSim.new(data, "pine_01", {"gear": gear, "team": t, "upgrades": false})

func hero(s, id: String) -> Dictionary:
    for h in s.heroes:
        if h.stats.id == id:
            return h
    return {}

func hit(source: String, kind := "normal", lead := false) -> Dictionary:
    return {"kind": kind, "source": source, "lead": lead}

func w(id: String, q: int) -> Dictionary:
    return {"id": id, "q": q}

func center(a: Array) -> Vector2:
    return BattleFlow.rect(a).get_center()

# ---- AC1: only the wearer ----

func test_wearer_only():
    var base = sim({})
    # 锋刃 on Penny: her normal attack +15%, nobody else's.
    var s = sim({"penny": {"edge": 0}})
    check(is_equal_approx(s._mod_mult(hit("penny")), 1.15) and is_equal_approx(s._mod_mult(hit("bruno")), 1.0)
        and is_equal_approx(s._mod_mult(hit("nick")), 1.0), "锋刃 on Penny: her normal x1.15 only")
    # Purple 锋刃: the wearer's interval x0.92 too.
    s = sim({"nick": {"edge": 3}})
    check(s.normal_cd(hero(s, "nick")) == s.ticks(float(hero(s, "nick").stats.cd) * 0.92)
        and s.normal_cd(hero(s, "bruno")) == base.normal_cd(hero(base, "bruno")), "锋刃·紫 on Nick: his interval x0.92 only")
    # 发条: the wearer's own skill cooldowns x0.85 (KES-C-101: every hero has its own skills).
    s = sim({"penny": {"spring": 0}})
    check(is_equal_approx(float(hero(s, "penny").combat.stats.cd_mult), 0.85) and is_equal_approx(float(hero(s, "bruno").combat.stats.cd_mult), 1.0),
        "发条 on Penny: her skill cooldowns x0.85, Bruno's as they were")
    # Purple 发条: the wearer's skill hits +10%.
    s = sim({"penny": {"spring": 3}})
    check(is_equal_approx(s._mod_mult(hit("penny", "skill")), 1.10) and is_equal_approx(s._mod_mult(hit("bruno", "skill")), 1.0),
        "发条·紫 on Penny: her skills +10% only")
    # 重甲 on Nick: his max HP +30% (100 -> 130; KES-C-101 SSR 99.75), the others as they were.
    s = sim({"nick": {"plate": 0}})
    check([hero(s, "bruno").max_hp, hero(s, "penny").max_hp, hero(s, "nick").max_hp] == [160, 105, 130] and s.team_hp == 395,
        "重甲 on Nick: 160 / 105 / 130")
    # 重甲·紫: the wearer heals 5% of its own bar after a milestone, the others nothing.
    s = sim({"nick": {"plate": 3}})
    for h in s.heroes:
        h.hp = h.max_hp / 2
    var before: Array = s.heroes.map(func(h): return h.hp)
    s._clear_wave(s.waves[0])
    var nick := hero(s, "nick")
    check(hero(s, "bruno").hp == before[0] and hero(s, "penny").hp == before[1] and nick.hp == before[2] + roundi(nick.max_hp * 0.05),
        "重甲·紫 on Nick: only Nick heals 5%% after a milestone (%s -> %s)" % [before, s.heroes.map(func(h): return h.hp)])
    # 疾行靴: the wearer's speed; the rally point only from the lead's.
    s = sim({"penny": {"boots": 3}})
    check(is_equal_approx(float(hero(s, "penny").stats.speed), 370 * (1 + 0.1 * 2.3)) and is_equal_approx(float(hero(s, "bruno").stats.speed), 410)
        and is_equal_approx(float(s.cfg.anchor_speed), float(base.cfg.anchor_speed)) and is_equal_approx(float(s.cfg.radius), float(base.cfg.radius)),
        "疾行靴·紫 on Penny the aid: her speed, not the rally point")
    s = sim({"bruno": {"boots": 3}})
    check(is_equal_approx(float(s.cfg.anchor_speed), float(base.cfg.anchor_speed) * 1.23) and is_equal_approx(float(s.cfg.radius), float(base.cfg.radius) + 6)
        and is_equal_approx(float(hero(s, "penny").stats.speed), 370), "疾行靴·紫 on the lead: the rally point faster and wider")
    # KES-C-101: the badges are general now (the lead skills they hooked are gone): 双翼 the wearer's
    # skill reach +15%, 引信 its skill damage +10%, 线圈 its normal attack x0.92.
    s = sim({"bruno": {"twin": 0}})
    check(is_equal_approx(float(hero(s, "bruno").combat.slots[0].radius), 90 * 1.15) and is_equal_approx(float(hero(s, "penny").combat.slots[0].range), 300),
        "双翼 on Bruno: 旋风斩 radius 90 -> 103.5, Penny's 治疗术 reach as it was")
    s = sim({"nick": {"fuse": 0}})
    check(is_equal_approx(s._mod_mult(hit("nick", "skill")), 1.10) and is_equal_approx(s._mod_mult(hit("penny", "skill")), 1.0), "引信 on Nick: his own skills +10%")
    s = sim({"nick": {"coil": 0}})
    check(is_equal_approx(float(s.hmod("nick", "interval_mult", 1.0)), 0.92) and s.normal_cd(hero(s, "bruno")) == base.normal_cd(hero(base, "bruno")),
        "线圈 on Nick: his interval x0.92 only")

# AC1: gear stays on a hero who leaves the team, and is back when it returns.
func test_bench_keeps_gear():
    var b := Profile.fresh(data, cfg, "p-bench")
    b.team_slots = 3
    b.team = team("bruno", "penny", "nick")
    b.gear.stock = {"edge": [1, 0, 0, 0, 0], "plate": [0, 1, 0, 0, 0]}
    b = Progression.equip(b, "penny", "edge", 0, data).body
    b = Progression.equip(b, "penny", "plate", 1, data).body
    var benched := Profile.with_team(b, team("bruno", "nick"))
    check(Progression.hero_gear(benched, "penny", data) == {"edge": 0, "plate": 1}, "Penny out of the team keeps 锋刃·白 and 重甲·绿")
    var lo := Progression.loadout(benched, data)
    var s = BattleSim.new(data, "pine_01", {"gear": lo.gear, "team": benched.team})
    check(lo.gear.has("penny") and not s.gear.has("penny") and s.mods.heroes.keys() == ["bruno", "nick"], "the battle without Penny ignores her gear")
    var back := Profile.with_team(benched, team("bruno", "penny"))
    s = BattleSim.new(data, "pine_01", {"gear": Progression.loadout(back, data).gear, "team": back.team})
    check(s.gear == {"penny": {"edge": 0, "plate": 1}} and hero(s, "penny").max_hp == roundi(105 * 1.42), "Penny back: her gear with her (%d HP)" % hero(s, "penny").max_hp)
    # Benched gear is not free: it cannot be dismantled or merged away from under her.
    benched.gear.stock.edge = [3, 0, 0, 0, 0]
    benched.wallet.scrap = 99
    check(Progression.free_count(benched, "edge", 0) == 2 and Progression.dismantle_block(benched, data, "edge", 0).code == "", "two spare 锋刃 free")
    benched.gear.stock.edge = [1, 0, 0, 0, 0]
    check(Progression.dismantle_block(benched, data, "edge", 0).code == "equipped", "the 锋刃 Penny wears on the bench is kept")

# ---- equip / unequip / 一键换装 rules ----

func rules_body() -> Dictionary:
    var b := Profile.fresh(data, cfg, "p-rules")
    b.team_slots = 3
    b.team = team("bruno", "penny", "nick")
    b.gear.stock = {"edge": [2, 0, 1, 0, 0], "spring": [1, 0, 0, 0, 0], "plate": [1, 0, 0, 0, 0], "boots": [1, 0, 0, 0, 0],
        "twin": [1, 0, 0, 0, 0], "fuse": [1, 0, 0, 0, 0], "coil": [1, 0, 0, 0, 0]}
    return b

func test_rules():
    var b := rules_body()
    # Put on: a free copy; a second hero gets the next free one; with none free it comes off another hero.
    var r := Progression.equip(b, "bruno", "edge", 2, data)
    check(r.ok and r.receipt.from == "" and r.body.gear.worn.bruno.weapon == w("edge", 2), "锋刃·蓝 on Bruno from the stock")
    check(Progression.equip(r.body, "bruno", "edge", 2, data).body == r.body, "the same again changes nothing")
    var r2 := Progression.equip(r.body, "penny", "edge", 2, data)
    check(r2.ok and r2.receipt.from == "bruno" and r2.body.gear.worn.penny.weapon == w("edge", 2) and not r2.body.gear.worn.has("bruno"),
        "the only blue 锋刃 moves from Bruno to Penny")
    check(Progression.pick_quality(r.body, "penny", "edge", data) == 0 and Progression.pick_quality(r.body, "bruno", "edge", data) == 0,
        "a tap gives the best free copy first (white), Bruno's blue only when none is free")
    var full: Dictionary = Progression.equip(Progression.equip(r.body, "penny", "edge", 0, data).body, "nick", "edge", 0, data).body
    check(Progression.free_count(full, "edge", 0) == 0 and Progression.pick_quality(full, "astra", "edge", data) == 2,
        "no free copy: the best worn one")
    var taken := Progression.equip(full, "astra", "edge", 0, data)
    check(taken.ok and taken.receipt.from == "nick", "the white 锋刃 comes off a teammate when nobody is benched (%s)" % taken.receipt.from)
    var benched := Progression.equip(Profile.with_team(full, team("bruno", "nick")), "astra", "edge", 0, data)
    check(benched.receipt.from == "penny", "a benched wearer gives it up first (Penny out of the team)")
    check(Profile.check(taken.body) == "" and Profile.check(benched.body) == "", "bodies stay valid")
    # Refusals.
    check(Progression.equip(b, "bruno", "edge", 4, data).code == "not_owned" and Progression.equip(b, "bruno", "nope", 0, data).code == "unknown"
        and Progression.equip(b, "ghost", "edge", 0, data).code == "unknown", "no such copy / template / hero")
    var off := Progression.unequip(r.body, "bruno", "weapon", data)
    check(off.ok and off.receipt.off == w("edge", 2) and not off.body.gear.worn.has("bruno"), "taken off: the copy is free again")
    check(Progression.unequip(b, "bruno", "weapon", data).body == b and Progression.unequip(b, "bruno", "ring", data).code == "unknown", "empty slot / no such slot")
    # 一键换装: the best free copy per slot (KES-C-101: no badge suits a skill any more; free copies
    # first, then the table order).
    var a := Progression.auto_equip(b, "bruno", data)
    check(a.ok and a.body.gear.worn.bruno == {"weapon": w("edge", 2), "armor": w("plate", 0), "badge": w("twin", 0)}, "Bruno: blue 锋刃, 重甲, 双翼 (%s)" % [a.body.gear.worn.get("bruno")])
    check(Progression.auto_equip(a.body, "bruno", data).code == "nothing_better", "again: nothing better")
    var p := Progression.auto_equip(a.body, "penny", data)
    check(p.ok and p.body.gear.worn.penny == {"weapon": w("edge", 0), "armor": w("boots", 0), "badge": w("fuse", 0)}, "Penny: white 锋刃, 疾行靴, 引信 (the first free badge)")
    var n := Progression.auto_equip(p.body, "nick", data)
    check(n.ok and n.body.gear.worn.nick == {"weapon": w("edge", 0), "badge": w("coil", 0)} and n.body.gear.worn.bruno.armor == w("plate", 0),
        "Nick: the last white 锋刃 and 线圈; no armor left, teammates keep theirs")
    # A higher copy freed later replaces a lower one; the lower one goes back to the stock.
    var up: Dictionary = n.body.duplicate(true)
    up.gear.stock.edge = [2, 1, 1, 0, 0]
    var u := Progression.auto_equip(up, "nick", data)
    check(u.ok and u.body.gear.worn.nick.weapon == w("edge", 1) and Progression.free_count(u.body, "edge", 0) == 1, "a green 锋刃 replaces Nick's white")
    # Out of the team, a hero's gear is there for one-tap gear of another.
    var swap := Profile.with_team(n.body, team("bruno", "astra", "nick"))
    var x := Progression.auto_equip(swap, "astra", data)
    check(x.ok and x.body.gear.worn.astra == {"weapon": w("spring", 0), "armor": w("boots", 0), "badge": w("fuse", 0)}
        and x.body.gear.worn.penny == {"weapon": w("edge", 0)} and x.receipt.changes.map(func(c): return c.from) == ["", "penny", "penny"],
        "Astra in for Penny: the free 发条, Penny's 疾行靴 and 引信 (no free ones); Penny keeps 锋刃 (%s)" % [x.receipt.changes])
    check(Profile.check(x.body) == "", "valid after one-tap gear")
    # Forging: another copy of an owned template; a badge once its stage is won.
    var c := rules_body()
    c.wallet.scrap = 200
    c.stages["pine_01"] = {"stars": {"clear": true, "hp": false, "time": false}, "first": true}
    check(Progression.craft(c, "f1", "edge", data).ok and Progression.count(Progression.craft(c, "f1", "edge", data).body, "edge", 0) == 3, "forge a third white 锋刃")
    var t := Progression.craft(c, "f2", "twin", data)
    check(t.ok and t.receipt.scrap == 60 and Progression.count(t.body, "twin", 0) == 2, "forge a second 双翼 for 60 after 1-1")
    check(Progression.craft(c, "f3", "fuse", data).code == "badge", "引信 not before 1-2 is won")

# ---- AC2: the hero page ----

func setup_flow():
    var f = BattleFlow.new(data)
    Slots.open_all(f)
    Profile.Heroes.grant(f.profile, "astra", data)     # KES-C-101: no trial loans; Astra owned for her tab
    f.profile.gear.stock = rules_body().gear.stock
    f.quit()
    f.open_home()
    return f

func test_hero_page():
    var f = setup_flow()
    var L: Dictionary = f.ui.layout
    check(f.hero_ids() == ["bruno", "penny", "nick", "astra"], "tabs: the four heroes the profile can field (%s)" % [f.hero_ids()])
    check(f.press(center(L.home_heroes.lead), 0) == "hero" and f.overlay == "hero" and f.hero_sel == "bruno", "home: the lead's card opens Bruno's page")
    check(f.press(center(L.hero_seg.gear), 0) == "seg:gear" and f.hero_seg == "gear", "KES-C-102: the gear is on 装备")
    var m: Dictionary = f.hero_model()
    check(m.tabs.size() == 4 and m.tabs[0].selected and m.tabs[0].role == "主将" and m.tabs[1].role == "左援" and m.tabs[3].role == "",
        "tabs with the slot each fights in (%s)" % [m.tabs])
    check(m.slots.all(func(x): return x.name == "空") and m.cards[0].line == "空闲 白2 蓝1" and m.cards[0].name == "锋刃·蓝", "empty slots; cards offer the best copy")
    check(m.stats == "生命 160 · 普攻 +0% · 技能 +0% · 技能冷却 ×1.00 · 移速 +0%", "Bruno's numbers: %s" % m.stats)
    # 一键换装 before / after.
    check(f.press(center(L.hero_auto), 0) == "auto" and f.grow_notice == "布鲁诺换上了锋刃·蓝、重甲·白、双翼徽记，下一局生效", "一键换装: %s" % f.grow_notice)
    m = f.hero_model()
    check(m.slots.map(func(x): return x.name) == ["锋刃·蓝", "重甲·白", "双翼徽记"] and m.stats.begins_with("生命 208 · 普攻 +27%"), "after: %s / %s" % [m.slots.map(func(x): return x.name), m.stats])
    check(f.press(center(L.hero_auto), 0) == "rejected" and f.grow_notice == "没有更好的装备可换", "again: nothing better")
    check(f.press(center(L.hero_tabs[1]), 0) == "tab:penny" and f.hero_sel == "penny", "Penny's tab")
    check(f.press(center(L.hero_auto), 0) == "auto" and f.hero_slots("penny").map(func(x): return x.name) == ["锋刃·白", "疾行靴·白", "延时引信"], "Penny: one tap")
    f.press(center(L.hero_tabs[2]), 0)
    f.press(center(L.hero_auto), 0)
    check(f.hero_slots("nick").map(func(x): return x.name) == ["锋刃·白", "空", "感应线圈"], "Nick: no armor left")
    # A card worn by a teammate: tap takes it off them and says so.
    m = f.hero_model()
    check(m.cards[2].state == "others" and m.cards[2].line == "布鲁诺穿着", "重甲 card: Bruno wears it")
    # KES-C-79: a bag cell picks the template; the detail area's button does its one action.
    # No free 重甲 (Bruno wears the only one): the action is 锻造 when it can be forged (KES-C-79
    # review V-263), otherwise 穿上 takes it off Bruno; the flow call takes it off him either way.
    var can_forge: bool = Progression.craft_block(f.profile, data, "plate").code in ["", "scrap"]
    check(f.press(center(L.hero_bag[2]), 0) == "focus" and f.hero_model().act.kind == ("craft" if can_forge else "equip"),
        "no free copy: %s (got %s)" % ["锻造" if can_forge else "穿上", f.hero_model().act.kind])
    check(f.hero_gear_tap("plate") == "equip" and f.grow_notice == "尼克装上了重甲·白（从布鲁诺身上取下），下一局生效"
        and f.hero_slots("bruno")[1].name == "空", "Nick takes 重甲 from Bruno (%s)" % f.grow_notice)
    check(f.press(center(L.hero_slots.armor), 0) == "focus" and f.press(center(L.hero_act), 0) == "unequip" and f.hero_slots("nick")[1].name == "空",
        "the slot, then 卸下: off again")
    check(f.press(center(L.hero_slots.armor), 0) == "empty" and f.grow_notice == "护甲槽是空的", "an empty slot says so")
    check(f.press(center(L.hero_bag[0]), 0) == "focus" and f.press(center(L.hero_act), 0) == "unequip" and f.hero_slots("nick")[0].name == "空",
        "the card Nick wears, then 卸下: off")
    # Home shows each hero's own on its card; a card opens its hero page.
    check(f.back() == "back" and f.overlay == "home", "device back: home")
    var hm: Dictionary = f.home_model()
    check(hm.team.map(func(g): return g.hero) == ["penny", "bruno", "nick"] and hm.team[1].slots.map(func(x): return x.name) == ["锋刃·蓝", "空", "双翼徽记"]
        and hm.team[0].slots.map(func(x): return x.name) == ["锋刃·白", "疾行靴·白", "延时引信"], "home: each hero's own gear")
    check(f.press(center(L.home_heroes.right), 0) == "hero" and f.hero_sel == "nick" and f.press(center(L.page_back), 0) == "back" and f.overlay == "home",
        "home: Nick's card opens his page, 返回 comes home")
    # The next battle carries it.
    f.home_go()
    check(f.sim.gear.penny == {"edge": 0, "boots": 0, "fuse": 0} and f.sim.gear.bruno == {"edge": 2, "twin": 0} and f.sim.gear.nick == {"coil": 0}
        and hero(f.sim, "bruno").max_hp == 160, "next battle: each hero's own gear")

func test_layout():
    var L: Dictionary = BattleFlow.load_ui().layout
    var taps: Array = []
    for a in L.hero_tabs:
        taps.append(BattleFlow.rect(a))
    for k in L.hero_slots:
        taps.append(BattleFlow.rect(L.hero_slots[k]))
    for a in L.hero_bag:
        taps.append(BattleFlow.rect(a))
    for k in ["page_back", "hero_act", "hero_ws", "hero_auto", "hero_talent"]:
        taps.append(BattleFlow.rect(L[k]))
    check(L.hero_tabs.size() >= data.team.selectable.size() and L.hero_bag.size() == data.progression.gear.size(), "a tab per hero, a bag cell per template")
    for i in range(taps.size()):
        check(SCREEN.encloses(taps[i]) and taps[i].size.x >= 96 and taps[i].size.y >= 96, "hero page target %s inside, 48 dp" % taps[i])
        for j in range(i + 1, taps.size()):
            check(not taps[i].intersects(taps[j]), "hero page targets apart: %s %s" % [taps[i], taps[j]])
    # KES-C-102: the 概览 / 技能 / 装备 switch is a row of tabs at the chip height (as the map's chapter tabs).
    for k in L.hero_seg:
        var sg := BattleFlow.rect(L.hero_seg[k])
        check(SCREEN.encloses(sg) and sg.size.x >= 96 and sg.size.y >= float(L.page_chip.h) and taps.all(func(r): return not r.intersects(sg)),
            "switch tab %s inside, chip height, clear of the targets" % k)
    # KES-C-102: the overview is 概览's, the notice 装备's (the targets above are 装备's and the shared ones).
    for k in ["hero_notice"]:
        check(SCREEN.encloses(BattleFlow.rect(L[k])) and taps.all(func(r): return not r.intersects(BattleFlow.rect(L[k]))), k + " clear of the targets")

# Every text and icon inside the frame it sits in (as c52_ui.gd), worst-case names; only
# what lies inside area (the whole screen by default).
func check_inside(view, what: String, min_k := 24, area := SCREEN):
    var boxes: Array = view.ui_boxes.slice(view.ui_overlay_from).filter(func(b): return area.has_point(b.rect.get_center()))
    var frames: Array = boxes.filter(func(b): return b.kind == "frame")
    var items: Array = boxes.filter(func(b): return b.kind != "frame")
    check(items.size() > 5, "%s: the probe saw the screen (%d items)" % [what, items.size()])
    for it in items:
        var r: Rect2 = it.rect
        var best = null
        for fr in frames:
            if fr.rect.has_point(r.get_center()) and (best == null or fr.rect.get_area() < best.rect.get_area()):
                best = fr
        var inner: Rect2 = best.inner if best != null else SCREEN
        check(inner.grow(0.5).encloses(r), "%s: %s '%s' %s inside %s %s" % [what, it.kind, it.get("s", it.get("name", "")), r,
            best.name if best != null else "screen", inner])
        if it.kind == "text" and best != null and best.name in ["button", "box", "panel"]:
            check(int(it.k) >= min_k, "%s: '%s' in a %s keeps %d px (got %d)" % [what, it.s, best.name, min_k, int(it.k)])
    for i in range(items.size()):
        if items[i].kind != "text":
            continue
        for j in range(items.size()):
            if j == i or (items[j].kind == "text" and j < i):
                continue
            if items[i].rect.grow(-0.5).intersects(items[j].rect.grow(-0.5)):
                check(false, "%s: text '%s' %s overlaps %s '%s' %s" % [what, items[i].s, items[i].rect, items[j].kind,
                    items[j].get("s", items[j].get("name", "")), items[j].rect])

func frame(view):
    view.queue_redraw()
    await process_frame
    await process_frame

func test_probe():
    var view = load("res://scenes/battle.tscn").instantiate()
    view.manual = true
    view.save_dir = ""
    view.settings_path = "user://c60_settings.cfg"
    root.add_child(view)
    var f = view.flow
    view.ui_probe = true
    Slots.open_all(f, team("bruno", "astra", "penny"))
    Profile.Heroes.grant(f.profile, "nick", data)      # KES-C-101: no trial loans; Nick owned for his page
    f.quit()
    # Worst case: gold copies of the longest names on everyone, other copies worn by others.
    var stock := {}
    for id in Progression.gear_ids(data):
        stock[id] = [3, 3, 3, 3, 3] if Progression.normal_pool(data).has(id) else [3, 0, 0, 0, 0]
    stock.twin = [1, 0, 0, 0, 0]
    f.profile.gear.stock = stock
    f.profile.gear.worn = {"bruno": {"weapon": w("spring", 4), "armor": w("boots", 4), "badge": w("twin", 0)},
        "astra": {"weapon": w("spring", 4), "armor": w("boots", 4), "badge": w("coil", 0)},
        "penny": {"weapon": w("spring", 4), "armor": w("boots", 3), "badge": w("fuse", 0)},
        "nick": {"weapon": w("edge", 4), "armor": w("plate", 4), "badge": w("coil", 0)}}
    f.open_home()
    await frame(view)
    check(view.layer_log.size() == view.layers().size() and f.overlay == "home", "home drawn")
    var L: Dictionary = f.ui.layout
    var band := BattleFlow.rect(L.home_heroes.left).merge(BattleFlow.rect(L.home_heroes.right))
    check_inside(view, "home hero cards (gold gear on everyone)", 24, band)
    for id in f.hero_ids():
        f.open_hero(id)
        f.hero_segment("gear")
        await frame(view)
        check_inside(view, "hero page %s" % id)
        f.back()
    f.open_hero("nick")
    f.hero_segment("gear")
    f.hero_gear_tap("twin")        # taken off Bruno: the long notice
    check(f.grow_notice.find("从布鲁诺身上取下") > 0, "the notice names who gave it up: %s" % f.grow_notice)
    await frame(view)
    check_inside(view, "hero page (notice)")
    f.hero_focus = "twin"
    await frame(view)
    check_inside(view, "hero page (badge detail)")
    f.back()
    root.remove_child(view)
    view.free()

# ---- AC3: the worn table is checked ----
# KES-C-101: saves before schema 11 are wiped (kept aside, not read; k06a_save.gd), so the KES-C-60
# schema 6 -> 7 migration and its kill test are gone. A worn table that does not fit the stock is
# still a damaged save.

func test_damaged():
    var b := Profile.fresh(data, cfg, "p-gear")
    for id in ["penny", "nick"]:
        Profile.Heroes.grant(b, id, data)
    b.gear.stock = {"edge": [1, 0, 0, 0, 0], "plate": [1, 0, 0, 0, 0], "twin": [1, 0, 0, 0, 0]}
    b.gear.worn = {"bruno": {"weapon": w("edge", 0), "armor": w("plate", 0), "badge": w("twin", 0)}}
    check(Profile.check(b) == "", "valid: the set on Bruno (%s)" % Profile.check(b))
    # A worn copy the stock does not hold, or a bad worn field, is a damaged save.
    var bad: Dictionary = b.duplicate(true)
    bad.gear.worn.penny = {"weapon": w("edge", 0)}
    check(Profile.check(bad).begins_with("gear.worn.") and Profile.check(bad).ends_with(".weapon"), "two heroes wearing the one 锋刃: damaged (%s)" % Profile.check(bad))
    bad = b.duplicate(true)
    bad.gear.worn.bruno.weapon = {"id": "edge", "q": 9}
    check(Profile.check(bad) == "gear.worn.bruno.weapon", "quality out of range: damaged")
    bad = b.duplicate(true)
    bad.gear.erase("worn")
    check(Profile.check(bad) == "gear.worn", "no worn table: damaged")

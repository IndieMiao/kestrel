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
const V6 = preload("res://tests/lib/c60_v6.gd")
const ROOT := "user://c60_test"
const SCREEN := Rect2(0, 0, 720, 1280)
var failures := 0
var data: Dictionary
var cfg: Dictionary
var kills_mid_commit := 0

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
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
    test_migration()
    test_on_disk()
    test_faults()
    test_kill()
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
    var sk: Dictionary = data.skills.skills
    # 锋刃 on Penny: her normal attack +15%, nobody else's.
    var s = sim({"penny": {"edge": 0}})
    check(is_equal_approx(s._mod_mult(hit("penny")), 1.15) and is_equal_approx(s._mod_mult(hit("bruno")), 1.0)
        and is_equal_approx(s._mod_mult(hit("nick")), 1.0), "锋刃 on Penny: her normal x1.15 only")
    # Purple 锋刃: the wearer's interval x0.92 too.
    s = sim({"nick": {"edge": 3}})
    check(s.normal_cd(hero(s, "nick")) == s.ticks(float(hero(s, "nick").stats.cd) * 0.92 * s.pace_of("hero_cd"))
        and s.normal_cd(hero(s, "bruno")) == base.normal_cd(hero(base, "bruno")), "锋刃·紫 on Nick: his interval x0.92 only")
    # 发条 on an aid: its own assist cooldown, not the lead skill; on the lead: the lead skill.
    s = sim({"penny": {"spring": 0}})
    check(s.assist_cd_full(sk.penny_stick_bomb) == s.ticks(float(sk.penny_stick_bomb.cd) * 0.85 * s.pace_of("assist_cd"))
        and s.lead_cd_full() == base.lead_cd_full() and s.assist_cd_full(sk.nick_sunder_spark) == base.assist_cd_full(sk.nick_sunder_spark),
        "发条 on Penny the aid: her 挂弹 x0.85, the lead skill and Nick's assist as they were")
    s = sim({"bruno": {"spring": 0}})
    check(s.lead_cd_full() == s.ticks(float(data.battle.leader_cd) * 0.85 * s.pace_of("lead_cd"))
        and s.assist_cd_full(sk.penny_stick_bomb) == base.assist_cd_full(sk.penny_stick_bomb), "发条 on the lead: the lead skill x0.85 only")
    # Purple 发条: the wearer's skill hits +10%.
    s = sim({"penny": {"spring": 3}})
    check(is_equal_approx(s._mod_mult(hit("penny", "bomb")), 1.10) and is_equal_approx(s._mod_mult(hit("bruno", "skill", true)), 1.0),
        "发条·紫 on Penny: her skills +10% only")
    # 重甲 on Nick: his max HP +30% (95 -> 124), the others as they were.
    s = sim({"nick": {"plate": 0}})
    check([hero(s, "bruno").max_hp, hero(s, "penny").max_hp, hero(s, "nick").max_hp] == [160, 100, 124] and s.team_hp == 384,
        "重甲 on Nick: 160 / 100 / 124")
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
    # Badges work on the wearer's own skill.
    s = sim({"penny": {"twin": 0}})
    check(not s.hmod("penny", "twin", false) and is_equal_approx(float(s.hmod("penny", "range_add", 0.0)), 0.15)
        and is_equal_approx(s.jump_mult, base.jump_mult) and not s.hmod("bruno", "twin", false), "双翼 on Penny the aid: her own range, no twin return")
    s = sim({"bruno": {"twin": 0}}, team("penny", "bruno"))
    check(not s.hmod("bruno", "twin", false) and is_equal_approx(float(s.hmod("penny", "range_add", 0.0)), 0.0), "双翼 on Bruno the aid: no boomerang, nothing for Penny")
    s = sim({"penny": {"fuse": 0}})
    check(not s.hmod("penny", "fuse", {}).is_empty() and s.hmod("bruno", "fuse", {}).is_empty(), "引信 on Penny the aid: her stick bombs blast again")
    s = sim({"nick": {"fuse": 0}})
    check(s.hmod("nick", "fuse", {}).is_empty() and is_equal_approx(s._mod_mult(hit("nick", "spark")), 1.10)
        and is_equal_approx(s._mod_mult(hit("penny", "bomb")), 1.0), "引信 on Nick: his own skill +10%, not Penny's bombs")
    s = sim({"nick": {"coil": 0}}, team("nick", "bruno", "penny"))
    check(not s.hmod("nick", "coil", {}).is_empty() and is_equal_approx(float(s.hmod("nick", "interval_mult", 1.0)), 1.0), "线圈 on Nick leading: one more jump")
    s = sim({"nick": {"coil": 0}})
    check(s.hmod("nick", "coil", {}).is_empty() and is_equal_approx(float(s.hmod("nick", "interval_mult", 1.0)), 0.92)
        and s.normal_cd(hero(s, "bruno")) == base.normal_cd(hero(base, "bruno")), "线圈 on Nick the aid: his interval x0.92 only")
    # A stick bomb of Penny with 双翼 is wider on the field (the real assist path).
    s = sim({"penny": {"twin": 0}})
    s.assists.stick_bomb.count = int(sk.penny_stick_bomb.hits) - 1
    var m: Dictionary = s._make_enemy("goblin", hero(s, "bruno").p + Vector2(0, -40), 0)
    s.mobs.append(m)
    s._dispatch_assists([{"lead": true, "kind": "normal", "impact": m.p, "target": m.id, "broke": false, "blast": false, "root": 1}])
    var bombs: Array = s.drain_events().filter(func(e): return e.type == "bomb_set")
    check(bombs.size() == 1 and is_equal_approx(float(bombs[0].radius), 90 * 1.15), "双翼 on Penny: 挂弹 radius 90 -> 103.5")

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
    check(s.gear == {"penny": {"edge": 0, "plate": 1}} and hero(s, "penny").max_hp == roundi(100 * 1.42), "Penny back: her gear with her (%d HP)" % hero(s, "penny").max_hp)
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
    # 一键换装: the best free copy per slot, badges that suit the hero first.
    var a := Progression.auto_equip(b, "bruno", data)
    check(a.ok and a.body.gear.worn.bruno == {"weapon": w("edge", 2), "armor": w("plate", 0), "badge": w("twin", 0)}, "Bruno: blue 锋刃, 重甲, 双翼 (%s)" % [a.body.gear.worn.get("bruno")])
    check(Progression.auto_equip(a.body, "bruno", data).code == "nothing_better", "again: nothing better")
    var p := Progression.auto_equip(a.body, "penny", data)
    check(p.ok and p.body.gear.worn.penny == {"weapon": w("edge", 0), "armor": w("boots", 0), "badge": w("fuse", 0)}, "Penny: white 锋刃, 疾行靴, 引信 (suits her bombs)")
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
    # A badge suits the skill the hero brings: Bruno's boomerang only as the lead.
    check(Progression.suits("bruno", "twin", data, b) and not Progression.suits("bruno", "twin", data, Profile.with_team(b, team("penny", "bruno")))
        and Progression.suits("bruno", "twin", data, Profile.with_team(b, team("penny"))) and Progression.suits("penny", "fuse", data, b)
        and not Progression.suits("nick", "coil", data, b), "suits: lead skill as the lead, assist as an aid, either on the bench")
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
    f.profile.gear.stock = rules_body().gear.stock
    f.quit()
    f.open_home()
    return f

func test_hero_page():
    var f = setup_flow()
    var L: Dictionary = f.ui.layout
    check(f.hero_ids() == ["bruno", "penny", "nick", "astra"], "tabs: the four heroes the profile can field")
    check(f.press(center(L.home_heroes.lead), 0) == "hero" and f.overlay == "hero" and f.hero_sel == "bruno", "home: the lead's card opens Bruno's page")
    var m: Dictionary = f.hero_model()
    check(m.tabs.size() == 4 and m.tabs[0].selected and m.tabs[0].role == "主将" and m.tabs[1].role == "左援" and m.tabs[3].role == "",
        "tabs with the slot each fights in")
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
    for k in ["page_back", "hero_act", "hero_ws", "hero_auto"]:
        taps.append(BattleFlow.rect(L[k]))
    check(L.hero_tabs.size() >= data.team.selectable.size() and L.hero_bag.size() == data.progression.gear.size(), "a tab per hero, a bag cell per template")
    for i in range(taps.size()):
        check(SCREEN.encloses(taps[i]) and taps[i].size.x >= 96 and taps[i].size.y >= 96, "hero page target %s inside, 48 dp" % taps[i])
        for j in range(i + 1, taps.size()):
            check(not taps[i].intersects(taps[j]), "hero page targets apart: %s %s" % [taps[i], taps[j]])
    for k in ["hero_overview", "hero_notice"]:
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
    check(view.layer_log.size() == view.LAYERS.size() and f.overlay == "home", "home drawn")
    var L: Dictionary = f.ui.layout
    var band := BattleFlow.rect(L.home_heroes.left).merge(BattleFlow.rect(L.home_heroes.right))
    check_inside(view, "home hero cards (gold gear on everyone)", 24, band)
    for id in f.hero_ids():
        f.open_hero(id)
        await frame(view)
        check_inside(view, "hero page %s" % id)
        f.back()
    f.open_hero("nick")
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

# ---- AC3: schema 6 -> 7 ----

func test_migration():
    # A new save: Bruno alone, nothing equipped.
    var v := Profile.fresh(data, cfg, "p-new6")
    v.schema = 6
    v.gear = {"stock": {}, "equipped": Progression.empty_slots(data)}
    var m := Profile.migrate(v, data, "p")
    check(m.ok and m.from == 6 and m.body.schema == Profile.SCHEMA and m.body.gear == {"stock": {}, "worn": {}} and m.body.team == v.team
        and Profile.check(m.body) == "", "6 -> 8 new save: nothing worn, Bruno alone")
    # Four heroes, the whole set, one copy each: the set on the lead.
    var stock := {"edge": [1, 0, 0, 0, 0], "plate": [1, 0, 0, 0, 0], "twin": [1, 0, 0, 0, 0], "fuse": [1, 0, 0, 0, 0], "coil": [1, 0, 0, 0, 0]}
    var full := V6.body(data, cfg, stock, V6.full_set(), V6.team3())
    var b: Dictionary = Profile.migrate(full, data, "p").body
    check(b.gear.worn == {"bruno": {"weapon": w("edge", 0), "armor": w("plate", 0), "badge": w("twin", 0)}} and b.gear.stock == stock
        and b.gear.equipped_v6 == V6.full_set(), "full save: the set on Bruno, the stock as it was")
    # KES-C-77 (schema 8): the KES-C-34 tree is kept aside (talents_v7), its refund points stay.
    check(b.heroes == full.heroes and b.wallet == full.wallet and b.talents_v7 == full.talents and b.talent_refund == full.talent_refund
        and b.level == 6 and b.xp == 55 and b.stages == full.stages and b.team == full.team and b.team_slots == 3 and b.rev == 9,
        "heroes (stars too), coins, scrap, tickets, talents, level, stages and team kept")
    check(Profile.check(b) == "", "valid")
    # Several copies: the lead the best, the aids in order the best still free.
    var c: Dictionary = Profile.migrate(V6.body(data, cfg, V6.copies(), V6.full_set(), V6.team3()), data, "p").body
    check(c.gear.worn == V6.copies_worn() and c.gear.stock == V6.copies() and Profile.check(c) == "", "copies: %s" % [c.gear.worn])
    var one_aid: Dictionary = Profile.migrate(V6.body(data, cfg, V6.copies(), V6.full_set(), team("bruno", null, "nick")), data, "p").body
    check(one_aid.gear.worn.keys() == ["bruno", "nick"] and one_aid.gear.worn.nick == V6.copies_worn().penny, "a right aid alone gets the spare copies")
    # Damaged or odd fields: nothing invented, nothing lost, no crash.
    var odd := [
        ["equipped not a table", "junk", V6.team3(), {}],
        ["a template in the wrong slot", {"weapon": "plate", "armor": "", "badge": ""}, V6.team3(), {}],
        ["an unknown template", {"weapon": "ghost", "armor": "plate", "badge": 7}, V6.team3(), {"bruno": {"armor": w("plate", 0)}}],
        ["not in stock", {"weapon": "spring", "armor": "", "badge": ""}, V6.team3(), {}],
        ["no lead", V6.full_set(), {"lead": 5, "aids": []}, {}],
    ]
    for o in odd:
        var body := V6.body(data, cfg, {"edge": [1, 0, 0, 0, 0], "plate": [1, 0, 0, 0, 0]}, o[1], o[2])
        var r := Profile.migrate(body, data, "p")
        check(r.ok and r.body.gear.worn == o[3] and r.body.gear.stock == body.gear.stock and Profile.check(r.body) == "",
            "%s: worn %s, stock kept" % [o[0], r.body.gear.get("worn")])
    check(Profile.migrate(V6.body(data, cfg, {}, "junk", V6.team3()), data, "p").body.gear.equipped_v6 == "junk", "the odd old field kept aside")
    # A worn copy the stock does not hold, or a bad worn field, is a damaged schema 7 save.
    var bad: Dictionary = b.duplicate(true)
    bad.gear.worn.penny = {"weapon": w("edge", 0)}
    check(Profile.check(bad).begins_with("gear.worn.") and Profile.check(bad).ends_with(".weapon"), "two heroes wearing the one 锋刃: damaged (%s)" % Profile.check(bad))
    bad = b.duplicate(true)
    bad.gear.worn.bruno.weapon = {"id": "edge", "q": 9}
    check(Profile.check(bad) == "gear.worn.bruno.weapon", "quality out of range: damaged")
    bad = b.duplicate(true)
    bad.gear.erase("worn")
    check(Profile.check(bad) == "gear.worn", "no worn table: damaged")

func write_raw(dir: String, raw: String):
    var f := FileAccess.open(dir.path_join("profile.sav"), FileAccess.WRITE)
    f.store_string(raw)
    f.close()

func migrated_ok(b: Dictionary, what: String):
    var v6 := V6.body(data, cfg, V6.copies(), V6.full_set(), V6.team3())
    check(b.schema == Profile.SCHEMA and b.gear.worn == V6.copies_worn() and b.gear.stock == v6.gear.stock and b.heroes == v6.heroes
        and b.wallet == v6.wallet and b.talents_v7 == v6.talents and b.level == v6.level and b.stages == v6.stages and b.team == v6.team,
        "%s: migrated, nothing lost (schema %s, rev %s)" % [what, b.get("schema"), b.get("rev")])

func test_on_disk():
    var dir := fresh_dir("disk")
    var raw := SaveStore.new("").encode(V6.body(data, cfg, V6.copies(), V6.full_set(), V6.team3()))
    write_raw(dir, raw)
    var f = BattleFlow.new(data, {}, ROOT.path_join("settings.cfg"), dir)
    check(f.save_notice == "" and f.profile.rev == 10, "the game opens the schema 6 file (rev 10)")
    migrated_ok(f.profile, "on disk")
    check(FileAccess.get_file_as_string(dir.path_join("profile.schema6")) == raw and not FileAccess.file_exists(dir.path_join("profile.schema6.part")),
        "the old file kept once as profile.schema6")
    check(f.sim.gear == {"bruno": {"edge": 2, "plate": 1, "twin": 0}, "penny": {"edge": 0, "plate": 1}, "nick": {"edge": 0, "plate": 1}}
        and hero(f.sim, "bruno").max_hp == roundi(160 * Progression.level_hp(data, 6) * (1 + 0.42)), "the first battle: each hero's gear (Bruno %d HP: level 6 +15%% KES-C-61, 重甲·绿 +42%%; KES-C-77: the old 强健 is dark)" % hero(f.sim, "bruno").max_hp)
    var g = BattleFlow.new(data, {}, ROOT.path_join("settings.cfg"), dir)
    check(g.profile == f.profile and g.save_notice == "", "second open: no migration, the same profile")

# A migration commit stopped at each step (as a killed process would): the next start opens
# the old file again or the migrated one, either way migrated with nothing lost.
func test_faults():
    var raw := SaveStore.new("").encode(V6.body(data, cfg, V6.copies(), V6.full_set(), V6.team3()))
    for fault in ["tmp_partial", "tmp_written", "backup_copied"]:
        var dir := fresh_dir("fault_" + fault)
        write_raw(dir, raw)
        var store := SaveStore.new(dir)
        store.fault = fault
        store.open_profile(data, func(): return "p")
        var o := open(dir)
        check(o.notice == "" and int(o.body.rev) == 10, "%s: opens without a damage notice (rev %d)" % [fault, int(o.body.rev)])
        migrated_ok(o.body, fault)
        check(FileAccess.get_file_as_string(dir.path_join("profile.schema6")) == raw, fault + ": the old file kept")
        check(open(dir, false).body == o.body, fault + ": written as opened")

# A child Godot keeps putting a schema 6 file in a fresh sub-folder and opening it (migration
# and commit) and is SIGKILLed at a random moment, six times. Every folder must open as no
# profile (killed before the old file was in place) or migrated with nothing lost, the old
# file kept whole.
func test_kill():
    var dir := fresh_dir("kill")
    var exe := OS.get_executable_path()
    var proj := ProjectSettings.globalize_path("res://")
    var raw := SaveStore.new("").encode(V6.body(data, cfg, V6.copies(), V6.full_set(), V6.team3()))
    var rng := RandomNumberGenerator.new()
    rng.seed = 60
    var seen := {"none": 0, "old": 0, "migrated": 0}
    for i in range(6):
        var sub := dir.path_join("k%d" % i)
        DirAccess.make_dir_recursive_absolute(sub)
        var pid := OS.create_process(exe, ["--headless", "--path", proj, "--script", "res://tests/c60_writer.gd", "--",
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
                kills_mid_commit += 1
            var state := "none"
            if FileAccess.file_exists(p.path_join("profile.sav")):
                var head := FileAccess.get_file_as_string(p.path_join("profile.sav"))
                state = "old" if head == raw else "migrated"
            var o := open(p)
            check(o.notice == "", "kill %d/%s: no damage notice (%s)" % [i, d, o.notice])
            if state == "none":
                check(int(o.body.rev) <= 1 and o.body.gear.stock.is_empty(), "kill %d/%s: nothing was there yet" % [i, d])
            else:
                migrated_ok(o.body, "kill %d/%s (%s)" % [i, d, state])
                check(FileAccess.get_file_as_string(p.path_join("profile.schema6")) == raw, "kill %d/%s: the old file kept whole" % [i, d])
            seen[state] += 1
    check(seen.migrated >= 6, "every writer migrated at least once: %s" % [seen])
    print("C60_KILL kills=6 folders=%s tmp_left_at_kill=%d" % [seen, kills_mid_commit])

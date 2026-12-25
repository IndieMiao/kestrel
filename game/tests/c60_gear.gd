extends SceneTree
# KES-C-60 headless tests: each hero's own gear (docs/design/heroes-growth-gear.html sections 5
# and 8, plan A). KES-C-99: the three slots (weapon, armor, badge) and their copies per template
# became the eight slots of design KES-C-95 v2 (one item per slot, items in a shared bag); the
# guarantees of KES-C-60 are checked on the new gear:
#  - AC1 only the wearer: on the real 1-1 field with three heroes, what a hero wears changes only
#    that hero (max HP, armor, attack and attack interval); gear of a hero outside the team stays
#    on it and comes back with it;
#  - AC2 hero page: tabs, putting on (from the bag, else taken off another hero), taking off,
#    一键换装 for the shown hero only, the next battle; every target inside the screen, 48 dp and
#    apart; every text inside its frame (KES-C-52 probe);
#  - damaged gear fields are refused by the profile check.
# (The KES-C-60 schema 6 -> 7 migration went with KES-C-101's 清档; the gear rules themselves,
# chests, bag and market are tests/c99_gear.gd.)
#   godot --headless --path game --script res://tests/c60_gear.gd
const Unlocks = preload("res://src/meta/unlocks.gd")
const BattleSim = preload("res://src/battle/battle_sim.gd")
const BattleFlow = preload("res://src/ui/battle_flow.gd")
const Content = preload("res://src/battle/battle_content.gd")
const Combat = preload("res://src/battle/combat.gd")
const Gear = preload("res://src/meta/gear.gd")
const Profile = preload("res://src/meta/profile.gd")
const Progression = preload("res://src/meta/progression.gd")
const SaveStore = preload("res://src/meta/save_store.gd")
const Slots = preload("res://tests/lib/slots.gd")
const SCREEN := Rect2(0, 0, 720, 1280)
var failures := 0
var data: Dictionary
var cfg: Dictionary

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
    test_hero_page()
    test_layout()
    await test_probe()
    test_damaged()
    print("C60_GEAR failures=%d" % failures)
    quit(1 if failures else 0)

# ---- helpers ----

func team(lead, a = null, b = null) -> Dictionary:
    return {"lead": lead, "aids": [a, b]}

func hero(s, id: String) -> Dictionary:
    for h in s.heroes:
        if h.stats.id == id:
            return h
    return {}

func item(t: String, level: int, q: int, base: Dictionary, affixes: Array = []) -> Dictionary:
    var td: Dictionary = data.gear.types[t]
    return {"type": t, "slot": str(td.slot), "level": level, "q": q, "lean": "phys", "base": base, "affixes": affixes, "fixed": [],
        "name": str(td.name), "lock": false, "new": true}

func body3() -> Dictionary:
    var b := Profile.fresh(data, cfg, "p-c60")
    b.team_slots = 3
    b.team = team("bruno", "penny", "nick")
    for id in ["penny", "nick", "astra"]:
        b.heroes.owned[id] = {"stars": 1, "shards": 0}
    return b

func wear(b: Dictionary, hero_id: String, it: Dictionary) -> Dictionary:
    var uid := str(Gear.give(b, it, data).uid)
    var r := Gear.equip(b, hero_id, uid, data)
    check(r.ok, "%s puts on %s" % [hero_id, it.name])
    return r.body

# ---- AC1 only the wearer ----

func test_wearer_only():
    var b := body3()
    var plain = BattleSim.new(data, "pine_01", Progression.loadout(b, data).merged({"team": b.team}, true))
    b = wear(b, "penny", item("mail", 6, 1, {"armor": 11, "hp": 18}, [["hp", 12]]))
    b = wear(b, "nick", item("ring", 6, 1, {"crit": 0.02}, [["atk_speed", 0.08]]))
    b = wear(b, "bruno", item("sword", 6, 1, {"atk": 11}, [["atk", 4]]))
    var s = BattleSim.new(data, "pine_01", Progression.loadout(b, data).merged({"team": b.team}, true))
    check(int(hero(s, "penny").max_hp) == int(hero(plain, "penny").max_hp) + 30 and int(hero(s, "bruno").max_hp) == int(hero(plain, "bruno").max_hp)
        and int(hero(s, "nick").max_hp) == int(hero(plain, "nick").max_hp), "the mail's 生命 +30 only on Penny")
    check(is_equal_approx(Combat.stat(data, hero(s, "penny").combat, "armor"), Combat.stat(data, hero(plain, "penny").combat, "armor") + 11)
        and is_equal_approx(Combat.stat(data, hero(s, "bruno").combat, "armor"), Combat.stat(data, hero(plain, "bruno").combat, "armor")), "armor only on Penny")
    check(is_equal_approx(Combat.stat(data, hero(s, "bruno").combat, "atk"), Combat.stat(data, hero(plain, "bruno").combat, "atk") + 15)
        and is_equal_approx(Combat.stat(data, hero(s, "nick").combat, "atk"), Combat.stat(data, hero(plain, "nick").combat, "atk")), "the sword's 攻击力 only on Bruno")
    check(s.normal_cd(hero(s, "nick")) < plain.normal_cd(hero(plain, "nick")) and s.normal_cd(hero(s, "bruno")) == plain.normal_cd(hero(plain, "bruno")),
        "the ring's 攻击速度 only on Nick")
    check(s.gear.keys().size() == 3 and s.mods.heroes.keys().size() == 3, "three wearers in the battle")

func test_bench_keeps_gear():
    var b := body3()
    b = wear(b, "penny", item("mail", 6, 1, {"armor": 11, "hp": 18}))
    var benched := Profile.with_team(b, team("bruno", "nick"))
    check(Gear.worn_of(benched, "penny").has("chest"), "Penny out of the team keeps her mail")
    var lo := Progression.loadout(benched, data)
    var s = BattleSim.new(data, "pine_01", {"gear": lo.gear, "team": benched.team})
    check(lo.gear.has("penny") and not s.gear.has("penny") and not s.mods.heroes.has("penny"), "the battle without Penny ignores her gear")
    var back := Profile.with_team(benched, team("bruno", "penny"))
    s = BattleSim.new(data, "pine_01", {"gear": Progression.loadout(back, data).gear, "team": back.team})
    check(s.gear.keys() == ["penny"] and int(hero(s, "penny").max_hp) == 105 + 18, "Penny back: her gear with her (%d HP)" % hero(s, "penny").max_hp)
    var uid := str(Gear.worn_of(benched, "penny").chest)
    check(Gear.sell(benched, "s", [uid], data).code == "worn", "the mail she wears on the bench is not sold")

# ---- AC2 hero page ----

func test_hero_page():
    var f = BattleFlow.new(data)
    Slots.open_all(f)
    for id in ["penny", "nick", "astra"]:
        f.profile.heroes.owned[id] = {"stars": 1, "shards": 0}
    f.quit()
    f.open_home()
    var helm := str(Gear.give(f.profile, item("helm", 4, 1, {"armor": 5, "hp": 7}, [["hp", 6]]), data).uid)
    var shield := str(Gear.give(f.profile, item("shield", 4, 0, {"armor": 7, "hp": 10}), data).uid)
    check(f.open_hero("bruno") == "hero" and f.hero_model().tabs.size() == f.hero_ids().size(), "a tab per hero the profile can field")
    check(f.hero_gear_tap(helm) == "equip" and Gear.worn_of(f.profile, "bruno").head == helm and f.grow_notice.find("布鲁诺") >= 0, "Bruno puts the helm on: %s" % f.grow_notice)
    f.hero_tab("penny")
    check(f.hero_gear_tap(helm) == "equip" and Gear.wearer(f.profile, helm) == "penny" and f.grow_notice.find("从布鲁诺身上取下") >= 0,
        "Penny takes it off Bruno: %s" % f.grow_notice)
    check(f.hero_unequip("head") == "unequip" and f.profile.gear.bag.has(helm), "卸下: back in the bag")
    check(f.hero_unequip("head") == "empty", "an empty slot: nothing to take off")
    check(f.hero_auto() == "auto" and Gear.worn_of(f.profile, "penny").keys().size() == 2 and Gear.worn_of(f.profile, "bruno").is_empty(),
        "一键换装 on Penny's page dresses Penny only")
    check(f.hero_auto() == "rejected" and f.grow_notice == f.text("grow_err_nothing_better"), "again: nothing better")
    f.back()
    f.home_go()
    check(f.sim.gear.has("penny") and f.sim.gear.penny.size() == 2, "the next battle has what Penny wears")
    check(Profile.check(f.profile) == "", "the profile checks")
    var _s = shield

func test_layout():
    var L: Dictionary = BattleFlow.load_ui().layout
    var taps: Array = []
    for a in L.hero_tabs:
        taps.append(BattleFlow.rect(a))
    for k in L.hero_slots:
        taps.append(BattleFlow.rect(L.hero_slots[k]))
    for a in L.hero_bag:
        taps.append(BattleFlow.rect(a))
    taps.append(BattleFlow.rect(L.hero_act))
    taps.append(BattleFlow.rect(L.hero_auto))
    check(L.hero_slots.keys().size() == 8 and L.hero_bag.size() == 8, "eight slots, eight bag cells")
    for i in range(taps.size()):
        check(SCREEN.encloses(taps[i]) and taps[i].size.x >= 96 and taps[i].size.y >= 96, "target %d inside, 48 dp: %s" % [i, taps[i]])
        for j in range(i + 1, taps.size()):
            check(not taps[i].intersects(taps[j]), "targets %d and %d apart" % [i, j])

# ---- AC2 probe ----

func check_inside(view, what: String):
    var boxes: Array = view.ui_boxes.slice(view.ui_overlay_from)
    var frames: Array = boxes.filter(func(b): return b.kind == "frame")
    var items: Array = boxes.filter(func(b): return b.kind != "frame")
    check(items.size() > 5, "%s: the probe saw the screen" % what)
    for it in items:
        var r: Rect2 = it.rect
        var best = null
        for fr in frames:
            if fr.rect.has_point(r.get_center()) and (best == null or fr.rect.get_area() < best.rect.get_area()):
                best = fr
        var inner: Rect2 = best.inner if best != null else SCREEN
        check(inner.grow(0.5).encloses(r), "%s: %s '%s' %s inside %s" % [what, it.kind, it.get("s", it.get("name", "")), r, inner])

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
    Slots.open_all(f)
    f.quit()
    var rng := RandomNumberGenerator.new()
    rng.seed = 60
    for i in range(20):
        Gear.give(f.profile, Gear.roll_item(rng, data, {"level": 1 + i, "q": i % 5, "slot": data.gear.slots[i % 8]}), data)
    f.profile = Gear.auto_equip(f.profile, "bruno", data).body
    f.open_home()
    f.open_hero("bruno")
    await frame(view)
    check_inside(view, "hero page")
    f.hero_pick(str(f.hero_bag()[0]))
    await frame(view)
    check_inside(view, "hero page, an item picked")
    f.hero_slot_pick("main")
    await frame(view)
    check_inside(view, "hero page, the main hand picked")
    root.remove_child(view)
    view.free()

func test_damaged():
    var d := Profile.fresh(data, cfg, "p-d")
    d.gear.worn = {"bruno": {"head": "g1"}}
    check(Profile.check(d) == "gear.worn.bruno.head", "worn but not owned: damaged")
    d = Profile.fresh(data, cfg, "p-d")
    var uid := str(Gear.give(d, item("helm", 1, 0, {"armor": 2}), data).uid)
    d.gear.items[uid].slot = "feet"
    d.gear.bag.erase(uid)
    d.gear.worn = {"bruno": {"head": uid}}
    check(Profile.check(d) == "gear.worn.bruno.head", "a helm in the feet slot record: damaged")
    d = Profile.fresh(data, cfg, "p-d")
    uid = str(Gear.give(d, item("helm", 1, 0, {"armor": 2}), data).uid)
    d.gear.items[uid].q = 9
    check(Profile.check(d).begins_with("gear.items." + uid), "quality 9: damaged (%s)" % Profile.check(d))
    d = Profile.fresh(data, cfg, "p-d")
    d.gear.bag.append("g7")
    check(Profile.check(d).begins_with("gear.bag"), "a bag cell with no item: damaged")

extends SceneTree
# K06b headless tests: the growth bookkeeping (docs/03). KES-C-101: the team level, the shared XP
# and the KES-C-77 talents are gone (each hero's level and tree: tests/talent_tree.gd,
# k04_skills.gd); the ledger checks here book each hero's XP instead. KES-C-99: loot in battle,
# forging, merging, dismantling, scrap and the three gear slots are gone (gear is chests, the bag
# and the market: tests/c99_gear.gd checks those rules, their battle effects and the kill test);
# what is left here:
#  - a damaged body (an item worn and in the bag, a hero level 0) is refused;
#  - AC5: twenty retries of 1-1 in a row on a real save folder, mixing wins, retries from the
#    pause panel and spending (一键换装 from the hero page, 一键卖出, a tree point): every receipt
#    booked once, the wallet, every item and each hero's level and XP always match the receipts
#    (chests, sales), the file always equals the live profile;
#  - the result with a chest, the hero page and the tree drawn; every gear name and text in the
#    bundled font.
#   godot --headless --path game --script res://tests/k06b_growth.gd
const Unlocks = preload("res://src/meta/unlocks.gd")
const WaveContent = preload("res://tests/lib/wave_content.gd")  # KES-C-30: old timed-wave stages
const BattleSim = preload("res://src/battle/battle_sim.gd")
const BattleFlow = preload("res://src/ui/battle_flow.gd")
const Content = preload("res://src/battle/battle_content.gd")
const EnemyRows = preload("res://tests/lib/enemy_rows.gd")
const Profile = preload("res://src/meta/profile.gd")
const Progression = preload("res://src/meta/progression.gd")
const Gear = preload("res://src/meta/gear.gd")
const SaveStore = preload("res://src/meta/save_store.gd")
const UiFont = preload("res://src/ui/ui_font.gd")
const Heroes = preload("res://src/meta/heroes.gd")
const NoSkills = preload("res://tests/lib/no_skills.gd")
const ROOT := "user://k06b_test"
const NEVER := 1000000
const BIG := 99999.0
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
    data = WaveContent.load_all()
    cfg = SaveStore.load_config()
    test_damaged()
    test_twenty_retries()
    await test_view()
    test_font()
    wipe(ROOT)
    print("K06B_GROWTH failures=%d" % failures)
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

func fresh() -> Dictionary:
    return Profile.fresh(data, cfg, "p-test")

# A body that has cleared 1-1 with the given coins.
func rich(coins := 0) -> Dictionary:
    var b := fresh()
    b.stages["pine_01"] = {"stars": {"clear": true, "hp": false, "time": false}, "first": true}
    b.wallet.coins = coins
    return b

func content() -> Dictionary:
    var c: Dictionary = WaveContent.load_all().duplicate(true)
    for id in c.battle.units:
        c.battle.units[id].speed = 0
        EnemyRows.set_cd(c, id, 999)     # KES-C-97: the units' skill rows
    return c

func team(lead, left = null, right = null) -> Dictionary:
    return {"lead": lead, "aids": [left, right]}

# A sim with every stage wave already done and an empty test wave to fill by hand.
func bare(opts: Dictionary, c: Dictionary = {}):
    var s = BattleSim.new(c if not c.is_empty() else content(), "pine_01", opts)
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
    m.cd = NEVER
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

func play(f, max_ticks := 99999) -> Dictionary:
    var rush: Rect2 = BattleFlow.rect(f.ui.layout.choice_cards.rush)
    # KES-C-66: no time limit; a cap for the test only.
    for i in range(mini(20000, max_ticks)):
        if f.overlay == "choice":
            f.press(rush.get_center(), 0)
        f.step()
        if f.overlay == "result":
            break
    return f.result_model()

# Wallet and gear agree with the receipts and spending ops a fresh profile started from (a profile
# is never half applied). KES-C-99: every item came from one chest (ledger drops not sold off) or
# one market buy, and is gone only through one sale; coins are the settlements, the chest items
# sold off over a full stash and the sales. KES-C-101: each owned hero's level and XP are what its
# booked heroes_xp give from level 1.
func ledger_consistent(b: Dictionary, what: String, start_coins := 0):
    var coins := start_coins
    var have := {}
    var hx := {}
    for e in b.ledger:
        coins += int(e.coins)
        for d in e.get("drops", []):
            if str(d.to) == "sold":
                coins += int(d.coins)
            else:
                have[str(d.uid)] = true
        for id in e.get("heroes_xp", {}):
            hx[id] = int(hx.get(id, 0)) + int(e.heroes_xp[id].xp)
    for o in b.ops:
        match str(o.op):
            "sell", "quick_sell":
                coins += int(o.coins)
                for u in o.get("items", []):
                    have.erase(str(u))
            "buy":
                coins += int(o.coins)
                have[str(o.item.uid)] = true
            "refresh":
                coins += int(o.coins)
    check(int(b.wallet.coins) == coins, "%s: coins %d match the receipts %d" % [what, b.wallet.coins, coins])
    var items: Array = b.gear.items.keys()
    var want: Array = have.keys()
    items.sort()
    want.sort()
    check(items == want, "%s: every item came from one receipt (%s vs %s)" % [what, items, want])
    for id in b.heroes.owned:
        var e := Heroes.entry(b, str(id), data)
        var w := Heroes.fresh_entry(data, str(id))
        Heroes.add_xp(w, int(hx.get(id, 0)), data)
        check(int(e.level) == int(w.level) and int(e.xp) == int(w.xp),
            "%s: %s level %d XP %d from %d booked XP (want %d / %d)" % [what, id, e.level, e.xp, int(hx.get(id, 0)), w.level, w.xp])
    check(Profile.check(b) == "", "%s: shape check (%s)" % [what, Profile.check(b)])

func test_damaged():
    var d := fresh()
    var uid := str(Gear.give(d, {"type": "helm", "slot": "head", "level": 1, "q": 0, "lean": "phys", "base": {"armor": 2}, "affixes": [],
        "fixed": [], "name": "铁盔", "lock": false, "new": true}, data).uid)
    d.gear.worn = {"bruno": {"head": uid}}
    check(Profile.check(d) == "gear.worn.bruno.head", "worn and in the bag: damaged (%s)" % Profile.check(d))
    d = fresh()
    d.gear.worn = {"bruno": {"head": "g9"}}
    check(Profile.check(d) == "gear.worn.bruno.head", "worn but not owned: damaged")
    d = fresh()
    d.heroes.owned.bruno.level = 0
    check(Profile.check(d).begins_with("heroes.owned.bruno"), "hero level 0: damaged (%s)" % Profile.check(d))

func test_twenty_retries():
    var dir := fresh_dir("retries")
    var f = BattleFlow.new(WaveContent.load_all(), {}, ROOT.path_join("settings.cfg"), dir)
    var rev: int = f.profile.rev
    var wins := 0
    var quits := 0
    for i in range(20):
        var run_id: String = f.run_id
        var m: Dictionary
        if i % 5 == 4:
            # Retry from the pause panel 20 s in: settles as a defeat keeping kill and wave gold.
            for t in range(60 * 20):
                if f.overlay == "choice":
                    f.press(BattleFlow.rect(f.ui.layout.choice_cards.rush).get_center(), 0)
                f.step()
            f.pause()
            f.press(BattleFlow.rect(f.ui.layout.panel_buttons.retry).get_center(), 0)
            f.press(BattleFlow.rect(f.ui.layout.confirm_buttons.yes).get_center(), 0)
            quits += 1
            m = Profile.receipt(f.profile, run_id)
            # KES-C-101: a defeat gives each hero up to 30% of the stage XP by its progress.
            check(m.outcome == "defeat" and int(m.xp) <= roundi(Heroes.stage_xp(data, "pine_01", true, true) * 0.3), "retry %d: from pause, a defeat (%d XP)" % [i, m.xp])
        else:
            var r := play(f)
            check(r.outcome == "victory", "retry %d: 1-1 won (%s)" % [i, r.reason])
            wins += 1
            m = f.receipt
            var waves := int(f.sim.result().waves_cleared)
            check(m.coins == f.sim.kills * 2 + waves * 15 + 50, "retry %d: coins %d = kills, waves, win" % [i, m.coins])
            # Opening the result again, home or the map does not book twice.
            f._open_result()
            f.open_home()
            f.open_map()
            f.back()
        rev += 1
        check(f.profile.rev == rev, "retry %d: one commit for the settlement (rev %d)" % [i, f.profile.rev])
        check(f.profile.ledger.filter(func(e): return e.run == run_id).size() == 1, "retry %d: booked once" % i)
        # KES-C-99: a won run's chest is in the bag (1-1: one item), marked new; a retried one has none.
        var in_bag := true
        for d in m.drops:
            if str(d.to) == "bag" and not bool(Gear.item(f.profile, str(d.uid)).get("new", false)):
                in_bag = false
        check(m.drops.size() == (0 if i % 5 == 4 else 1) and in_bag, "retry %d: the chest booked with the run (%d items, new)" % [i, m.drops.size()])
        if i % 5 == 4:
            # Retried from the pause panel: already in the next run.
            ledger_consistent(f.profile, "retry %d" % i)
            check(open(dir, false).body == f.profile, "retry %d: the file equals the live profile" % i)
            continue
        # Spend between runs like a player would (KES-C-79: from home; KES-C-99: 一键换装 on the
        # lead, then the white left over sold).
        f.open_home()
        var lead := str(f.roster.team.lead)
        check(f.open_hero(lead) == "hero", "retry %d: hero page" % i)
        if f.hero_auto() == "auto":
            rev += 1
        for u in f.profile.gear.bag:
            if bool(Gear.item(f.profile, str(u)).get("new", false)):
                f.hero_pick(str(u))
                rev += 1
        f.back()
        var qs := Gear.quick_sell(f.profile, "qs-%d" % i, [Gear.WHITE], data)
        if qs.ok:
            f.profile = qs.body
            f.save()
            rev += 1
        # KES-C-101: a free point of Bruno's into the first node of his tree that takes one.
        for id in Heroes.tree_ids(data, "bruno"):
            if Heroes.block(Heroes.entry(f.profile, "bruno", data), data, "bruno", str(id)).code == "":
                check(f.open_tree("bruno") == "tree" and f.tree_light(str(id)) == "unlock", "retry %d: point into %s" % [i, id])
                f.overlay = "home"
                rev += 1
                break
        ledger_consistent(f.profile, "retry %d" % i)
        check(open(dir, false).body == f.profile, "retry %d: the file equals the live profile" % i)
        f.back()
        f.retry()
    check(wins == 16 and quits == 4, "16 wins, 4 retries from pause")
    check(f.profile.ledger.size() == 20 and f.profile.settled.size() == 20, "20 receipts")
    var g = BattleFlow.new(WaveContent.load_all(), {}, ROOT.path_join("settings.cfg"), dir)
    check(g.profile == f.profile and g.save_notice == "", "restart: the same profile")
    check(not Gear.worn_of(g.profile, "bruno").is_empty(), "Bruno wears what the chests gave")
    print("K06B_RETRIES runs=20 wins=%d coins=%d bruno_level=%d bag=%d worn=%s rev=%d" % [wins, g.coins(),
        Heroes.level(g.profile, "bruno", data), g.profile.gear.bag.size(), Gear.worn_of(g.profile, "bruno"), g.profile.rev])

# ---- view and font ----

func test_view():
    var view = load("res://scenes/battle.tscn").instantiate()
    view.manual = true
    view.save_dir = ""
    root.add_child(view)
    var f = view.flow
    f.profile = Profile.normalize(rich(300))
    f.new_run("pine_01")
    f.sim.tick_count = 1200
    f.sim._finish("victory", "clear")
    f.step()
    view.tick(1.0 / 60)
    await process_frame
    check(view.layer_log.size() == view.LAYERS.size() and f.result_model().get("cells", []).any(func(c): return c.gear), "result with the chest drawn (%s)" % f.overlay)
    f.open_home()
    f.open_hero("bruno")
    f.hero_pick(str(f.profile.gear.bag[0]))
    f.hero_act()
    view.tick(1.0 / 60)
    await process_frame
    check(view.layer_log.size() == view.LAYERS.size() and f.overlay == "hero", "hero page drawn")
    f.back()
    f.open_tree("bruno")
    f.tree_tap("w_charge")
    view.tick(1.0 / 60)
    await process_frame
    check(view.layer_log.size() == view.LAYERS.size() and f.overlay == "tree", "talent tree drawn")
    root.remove_child(view)
    view.free()

func test_font():
    # Every UI string the K06b screens use is in the bundled font.
    var ui: Dictionary = BattleFlow.load_ui()
    var font := FontFile.new()
    font.load_dynamic_font(str(ui.font_file))
    var missing := ""
    var texts: Array = ui.text.values()
    # KES-C-99: every name and text the gear can show.
    var gc: Dictionary = Content.read("gear")
    texts.append_array(gc.slot_names.values() + gc.lean_names.values())
    for t in gc.types.values():
        texts.append(str(t.name))
    for a in gc.affixes.values():
        texts.append_array([str(a.name), str(a.prefix)])
    texts.append_array(gc.rare_first + gc.rare_second + gc.qualities.map(func(q): return str(q.name) + str(q.title)))
    for st in gc.sets.values():
        texts.append(str(st.name))
        for pt in st.parts:
            texts.append(str(pt.name))
        for b in st.bonus.values():
            texts.append(str(b.text))
    for lg in gc.legends.values():
        texts.append_array([str(lg.name), str(lg.text)])
    for id in Heroes.nodes(data):
        texts.append_array([str(Heroes.node(data, id).get("name", "")), str(Heroes.node(data, id).get("desc", ""))])
    for s in texts:
        for c in str(s):
            if c.unicode_at(0) > 0x7E and not font.has_char(c.unicode_at(0)) and missing.find(c) < 0:
                missing += c
    check(missing == "", "glyphs missing from the bundled font: %s" % missing)

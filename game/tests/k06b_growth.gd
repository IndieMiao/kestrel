extends SceneTree
# K06b headless tests: loot, forging and the gear slots (docs/03). KES-C-101: the team level,
# the shared XP and the KES-C-77 talents are gone (each hero's level and tree: tests/talent_tree.gd,
# k04_skills.gd); the ledger checks here book each hero's XP instead.
#  - AC1 loot: waves drop a normal template with gear_drop_per_wave, a victory adds
#    win_random_gear; drops are booked into the profile at settlement (C-33: every drop is
#    kept as a white copy, repeats too); putting it on a hero changes the next battle
#    (KES-C-60: each hero's own slots, on the hero page; per-hero rules in c60_gear.gd).
#  - AC2 ECO-02: forging and levelling take their cost; without the balance
#    (or a badge before its stage is won, locked, maxed) they are refused with the reason
#    and the profile is exactly as before, nothing is written.
#  - AC3: the seven gear are all obtainable and each changes the battle as
#    progression.json says (gear_fx), checked on the real BattleSim.
#  - AC4 SAVE-01: a forge commit stopped at each step opens as before or after, never paid
#    without the item; replaying the request never forges twice; a real child process
#    SIGKILLed while it keeps forging (k06b_writer.gd) leaves only whole states.
#  - AC5: twenty retries of 1-1 in a row on a real save folder, mixing wins, retries from
#    the pause panel and growth spending: every receipt booked once, wallet, scrap, gear
#    and each hero's level and XP always match the receipts, the file always equals the live profile.
#   godot --headless --path game --script res://tests/k06b_growth.gd
const Unlocks = preload("res://src/meta/unlocks.gd")
const WaveContent = preload("res://tests/lib/wave_content.gd")  # KES-C-30: old timed-wave stages
const BattleSim = preload("res://src/battle/battle_sim.gd")
const BattleFlow = preload("res://src/ui/battle_flow.gd")
const Content = preload("res://src/battle/battle_content.gd")
const EnemyRows = preload("res://tests/lib/enemy_rows.gd")
const Profile = preload("res://src/meta/profile.gd")
const Progression = preload("res://src/meta/progression.gd")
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
var kills_mid_commit := 0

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
    data = WaveContent.load_all()
    cfg = SaveStore.load_config()
    test_data()
    test_loot_stream()
    test_loot_booking()
    test_equip_changes_battle()
    test_gear_effects()
    test_eco02()
    test_obtain_all()
    test_grow_screen()
    test_damaged()
    test_craft_faults()
    test_twenty_retries()
    await test_view()
    test_font()
    test_kill()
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

# A body that has cleared 1-1 (forging unlocked) with the given balances.
func rich(coins := 0, scrap := 0) -> Dictionary:
    var b := fresh()
    b.stages["pine_01"] = {"stars": {"clear": true, "hp": false, "time": false}, "first": true}
    b.gear.stock = {"twin": [1, 0, 0, 0, 0]}
    b.wallet.coins = coins
    b.wallet.scrap = scrap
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

# First full-damage (coef 1) hit with this tag from this hero, on a plain goblin (KES-C-101: the
# legacy follow.json normal attack, skills off: tests/lib/no_skills.gd).
func first_hit(opts: Dictionary, src: String, tag: String) -> int:
    var s = bare(opts)
    NoSkills.legacy(s)
    add(s, "goblin", s.center + Vector2(0, -150))
    var ev := steps(s, 600)
    for e in of(ev, "damage"):
        if e.source_id == src and e.tag == tag and is_equal_approx(float(e.coef), 1.0):
            return int(e.amount)
    return -1

# Plays the current stage standing still (always picks 急速) until the result opens.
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

# Wallet, scrap and gear agree with the receipts and spending ops a fresh profile started from
# (a profile is never half applied). C-33: the gear stock is counted copy by copy (badge and drops
# add, craft adds a white one, merge takes three and adds one higher, dismantle takes one);
# owned_start are white copies the start body already had. KES-C-101: each owned hero's level and
# XP are what its booked heroes_xp give from level 1.
func ledger_consistent(b: Dictionary, what: String, start := {"coins": 0, "scrap": 0}, owned_start := []):
    var coins := int(start.coins)
    var scrap := int(start.scrap)
    var got := {}
    var hx := {}
    var put := func(id: String, q: int, k: int):
        if not got.has(id):
            got[id] = [0, 0, 0, 0, 0]
        got[id][q] += k
    for id in owned_start:
        put.call(id, 0, 1)
    for e in b.ledger:
        coins += int(e.coins)
        scrap += int(e.get("scrap", 0))
        if e.first != "":
            put.call(e.first, 0, 1)
        for d in e.get("drops", []):
            put.call(d.gear, int(d.q), 1)
        for id in e.get("heroes_xp", {}):
            hx[id] = int(hx.get(id, 0)) + int(e.heroes_xp[id].xp)
    for o in b.ops:
        match str(o.op):
            "craft":
                scrap -= int(o.scrap)
                put.call(o.gear, 0, 1)
            "merge":
                scrap -= int(o.scrap)
                put.call(o.gear, int(o.from), -int(o.used))
                put.call(o.gear, int(o.to), 1)
            "dismantle":
                scrap += int(o.gain)
                put.call(o.gear, int(o.q), -1)
    check(int(b.wallet.coins) == coins and int(b.wallet.scrap) == scrap,
        "%s: coins %d / scrap %d match the receipts %d / %d" % [what, b.wallet.coins, b.wallet.scrap, coins, scrap])
    var stock := {}
    for id in b.gear.stock:
        stock[id] = Progression.stock_of(b, id, data)
    for id in got.keys():
        if not stock.has(id) and got[id] == [0, 0, 0, 0, 0]:
            got.erase(id)
    check(stock == got, "%s: every copy came from one receipt (%s vs %s)" % [what, stock, got])
    for id in b.heroes.owned:
        var e := Heroes.entry(b, str(id), data)
        var want := Heroes.fresh_entry(data, str(id))
        Heroes.add_xp(want, int(hx.get(id, 0)), data)
        check(int(e.level) == int(want.level) and int(e.xp) == int(want.xp),
            "%s: %s level %d XP %d from %d booked XP (want %d / %d)" % [what, id, e.level, e.xp, int(hx.get(id, 0)), want.level, want.xp])
    check(Profile.check(b) == "", "%s: shape check (%s)" % [what, Profile.check(b)])

# ---- data ----

func test_data():
    var p: Dictionary = data.progression
    var gt := Progression.gear_table(data)
    check(gt.size() == 7, "7 gear")
    check(Progression.gear_ids(data) == ["edge", "spring", "plate", "boots", "twin", "fuse", "coil"], "gear order as docs/03")
    check(Progression.normal_pool(data) == ["edge", "spring", "plate", "boots"], "the four normal templates drop and forge")
    check(Progression.badge_stage(data, "twin") == "pine_01" and Progression.badge_stage(data, "fuse") == "pine_02"
        and Progression.badge_stage(data, "coil") == "pine_03", "badges from the three first clears")
    check(p.gear_fx.keys().size() == 7 and gt.keys().all(func(id): return p.gear_fx.has(id)), "one gear_fx per gear")
    check(int(p.craft_cost) == 24 and int(p.badge_craft_cost) == 60 and int(p.salvage) == 6, "costs as docs/03 (KES-C-60 badge forge 60)")
    check(not p.has("talents") and not p.has("xp_per_level") and not p.has("level_coins"), "KES-C-101: no team level, no KES-C-77 talents")
    var f := fresh()
    check(not f.has("level") and not f.has("xp") and not f.has("talents") and f.wallet.scrap == 0 and f.gear == {"stock": {}, "worn": {}}
        and f.ops.is_empty() and Heroes.level(f, "bruno", data) == 1 and Profile.check(f) == "", "fresh schema 11 profile: Bruno at level 1")

# ---- AC1: loot ----

func test_loot_stream():
    var s = BattleSim.new(data, "pine_01", {})
    var counts := {}
    var drops := 0
    var n := 4000
    for k in range(n):
        s.opts.seed = k
        s.loot = {}
        s._roll_loot("wave:0")
        if s.loot.has("wave:0"):
            drops += 1
            counts[s.loot["wave:0"]] = int(counts.get(s.loot["wave:0"], 0)) + 1
    var rate := float(drops) / n
    check(rate > 0.22 and rate < 0.28, "wave drop rate %.3f ~ 0.25 (KES-C-74, was 0.45)" % rate)
    check(counts.keys().all(func(id): return Progression.normal_pool(data).has(id)) and counts.size() == 4, "only normal templates drop: %s" % [counts])
    for id in counts:
        var share := float(counts[id]) / drops
        check(share > 0.21 and share < 0.29, "%s share %.3f ~ 0.25" % [id, share])
    for k in range(50):
        s.opts.seed = k
        s.loot = {}
        s._roll_loot("win:0")
        check(s.loot.has("win:0"), "a victory always drops (seed %d)" % k)
    # Same seed, same drops; each key rolls once.
    s.opts.seed = 77
    s.loot = {}
    s._roll_loot("wave:1")
    var first: Dictionary = s.loot.duplicate()
    s._roll_loot("wave:1")
    check(s.loot == first, "a key rolls once")
    # A real 1-1 standing still: loot events, result().drops, the fight unchanged by the seed.
    # KES-C-101: the heroes' crits roll on the run seed too, so the fight is compared without them.
    var a := play_sim({"seed": 1}, true)
    var b := play_sim({"seed": 2}, true)
    check(a.result.outcome == "victory" and a.loot == a.result.drops and a.result.drops.size() >= 1, "1-1 won, loot events = drops %s" % [a.loot])
    check(a.hits == b.hits and a.result.gold == b.result.gold, "the loot rolls never change the fight")

# KES-C-101: crit_off takes the heroes' crit chance away (their crits roll on the run seed).
func play_sim(opts: Dictionary, crit_off := false) -> Dictionary:
    var s = BattleSim.new(data, "pine_01", opts)
    if crit_off:
        for h in s.heroes:
            h.combat.stats.crit = 0.0
    var loot: Array = []
    var hits: Array = []
    while s.outcome == "" and s.tick_count < 6000:
        if s.choice_pending:
            s.choose("rush")
        s.step()
        for e in s.drain_events():
            if e.type == "loot":
                loot.append(e.gear)
            elif e.type == "damage":
                hits.append([e.tick, e.source_id, e.target, e.amount])
    return {"result": s.result(), "loot": loot, "hits": hits}

func test_loot_booking():
    var b := rich()
    var run := {"stage": "pine_01", "outcome": "victory", "gold": 164, "xp": 20, "stars": {}, "drops": ["edge", "plate", "edge", "plate"]}
    var s := Profile.settle(b, "run-a", run, "twin", cfg, data)
    var r: Dictionary = s.receipt
    check(r.drops == [{"gear": "edge", "q": 0, "new": true, "scrap": 0}, {"gear": "plate", "q": 0, "new": true, "scrap": 0},
        {"gear": "edge", "q": 0, "new": false, "scrap": 0}, {"gear": "plate", "q": 0, "new": false, "scrap": 0}], "C-33: repeats kept as copies: %s" % [r.drops])
    check(r.scrap == 0 and s.body.wallet.scrap == 0 and Progression.owned_ids(s.body, data) == ["edge", "plate", "twin"]
        and Progression.stock_of(s.body, "edge", data) == [2, 0, 0, 0, 0] and Progression.stock_of(s.body, "plate", data) == [2, 0, 0, 0, 0],
        "no scrap, two white copies each")
    var again := Profile.settle(s.body, "run-a", run, "twin", cfg, data)
    check(again.duplicate and again.body == s.body, "same run_id: drops not booked twice")
    # Defeat keeps the drops of cleared waves (like their gold); nothing is dismantled.
    var c: Dictionary = s.body.duplicate(true)
    var d := Profile.settle(c, "run-b", {"stage": "pine_01", "outcome": "defeat", "gold": 30, "xp": 0, "stars": {}, "drops": ["edge"]}, "twin", cfg, data)
    check(d.receipt.scrap == 0 and d.body.wallet.scrap == 0 and Progression.count(d.body, "edge", 0) == 3, "defeat: a third white 锋刃, no scrap")
    check(Progression.salvage_value(d.body, data, 0) == 6, "dismantling a white copy gives 6 (KES-C-77: no 精炼 node)")
    # The flow books what the run dropped and shows it.
    var f = BattleFlow.new(WaveContent.load_all())
    var m := play(f)
    check(m.outcome == "victory" and m.drops.size() == f.sim.drops().size() and m.drops.size() >= 1, "flow: result lists the drops")
    check(m.drops_line.begins_with("掉落：") and m.drops_line.find(Progression.gear_table(data)[m.drops[0].gear].name) > 0, "result drop line: %s" % m.drops_line)
    ledger_consistent(f.profile, "flow loot")

# AC1: put a dropped template on Bruno (KES-C-60 hero page); the next battle is visibly stronger.
func test_equip_changes_battle():
    var f = BattleFlow.new(WaveContent.load_all())
    var run := {"stage": "pine_01", "outcome": "victory", "gold": 0, "xp": 0, "stars": {"clear": true}, "drops": ["plate", "edge"]}
    f.profile = Profile.settle(f.profile, "run-x", run, "twin", cfg, data).body
    f.retry()
    check(f.sim.max_hp == 365, "nothing worn: 365 HP (KES-C-59: 160 + 100 + 95; KES-C-101 SSR Penny 105, Nick 100)")
    f.quit()
    f.open_home()
    check(f.overlay == "home" and f.open_hero("bruno") == "hero" and f.overlay == "hero", "据点 -> Bruno's hero page")
    f.hero_segment("gear")     # KES-C-102: the slots, bag and their action are on 装备
    check(f.hero_gear_tap("plate") == "equip" and f.profile.gear.worn.bruno.armor == {"id": "plate", "q": 0}, "重甲 on Bruno")
    check(f.hero_gear_tap("edge") == "equip" and f.profile.gear.worn.bruno.weapon == {"id": "edge", "q": 0}, "锋刃 on Bruno")
    check(f.hero_gear_tap("twin") == "equip" and f.profile.gear.worn.bruno.badge == {"id": "twin", "q": 0}, "双翼徽记 on Bruno")
    check(f.hero_model().stats.begins_with("生命 208 · 普攻 +15%"), "hero page shows Bruno's change: %s" % f.hero_model().stats)
    check(f.back() == "back" and f.overlay == "home" and f.home_model().team[1].slots.all(func(x): return x.gear != ""), "home: Bruno's three slots filled")
    f.retry()
    check(f.sim.max_hp == 413 and f.sim.team_hp == 413 and f.hud().max_hp == 413 and hero(f.sim, "bruno").max_hp == 208,
        "next battle: 413 HP, full, Bruno 160 x 1.3 = 208")
    check(f.sim.opts.gear == {"bruno": {"edge": 0, "plate": 0, "twin": 0}} and is_equal_approx(float(f.sim.hmod("bruno", "range_add", 0.0)), 0.15),
        "next battle carries Bruno's gear")
    # Taking it off again restores the plain battle.
    f.quit()
    f.open_home()
    f.open_hero("bruno")
    check(f.hero_unequip("armor") == "unequip" and not f.profile.gear.worn.bruno.has("armor"), "take off 重甲")
    f.back()
    f.retry()
    check(f.sim.max_hp == 365, "without 重甲 back to 365")

# ---- AC3: every gear changes the battle as progression.json says ----

# The first whirlwind of Bruno with two goblins at his side: [tick cast, tick ready again].
func whirl_cd(opts: Dictionary) -> Array:
    var s = bare(opts)
    var h := hero(s, "bruno")
    add(s, "goblin", h.p + Vector2(-30, -30))
    add(s, "goblin", h.p + Vector2(30, -30))
    for i in range(240):
        s.step()
        if int(h.casts) > 0:
            return [s.tick_count, int(h.combat.ready.get("whirlwind", -1))]
    return [-1, -1]

func test_gear_effects():
    var gfx: Dictionary = data.progression.gear_fx
    # 锋刃: normal attack base +15% (Bruno 24 -> 27.6 -> 28). KES-C-101: on the legacy normal
    # attack (tests/lib/no_skills.gd), so the follow.json numbers stay exact.
    check(first_hit({}, "bruno", "normal") == 24 and first_hit({"gear": ["edge"]}, "bruno", "normal") == roundi(24 * (1 + float(gfx.edge.normal_add))),
        "锋刃: Bruno normal 24 -> 28")
    # KES-C-60: only the wearer: the lead Bruno's 锋刃 leaves Penny's 15 as it is.
    check(first_hit({"gear": ["edge"]}, "penny", "normal") == 15 and first_hit({"gear": {"penny": {"edge": 0}}}, "penny", "normal") == roundi(15 * 1.15)
        and first_hit({"gear": {"penny": {"edge": 0}}}, "bruno", "normal") == 24, "锋刃 only on its wearer")
    # 发条 (KES-C-101): the wearer's skill cooldowns x0.85, on a real cast.
    var plain := whirl_cd({})
    var spring := whirl_cd({"gear": ["spring"]})
    check(plain[0] > 0 and spring[0] > 0 and absi((spring[1] - spring[0]) - roundi((plain[1] - plain[0]) * 0.85)) <= 1,
        "发条: 旋风斩 back in %d ticks, %d without" % [spring[1] - spring[0], plain[1] - plain[0]])
    # 重甲 (KES-C-60): the wearer's max HP +30%, full at the start (KES-C-101: SSR Penny 105, Nick 100).
    var s = BattleSim.new(data, "pine_01", {"gear": ["plate"]})
    check(s.max_hp == 413 and s.team_hp == 413, "重甲 on Bruno: 413 / 413")
    check([hero(s, "bruno").max_hp, hero(s, "penny").max_hp, hero(s, "nick").max_hp] == [208, 105, 100], "重甲: Bruno 208, the others as they were")
    # 疾行靴: the wearer's speed +10%, the rally point's too when the lead wears it; the shared
    # content is not changed.
    s = BattleSim.new(data, "pine_01", {"gear": ["boots"]})
    check(is_equal_approx(float(s.cfg.anchor_speed), 525 * 1.1) and is_equal_approx(float(hero(s, "bruno").stats.speed), 410 * 1.1)
        and is_equal_approx(float(hero(s, "penny").stats.speed), 370),
        "疾行靴: anchor %.1f, Bruno %.1f, Penny %.1f" % [s.cfg.anchor_speed, hero(s, "bruno").stats.speed, hero(s, "penny").stats.speed])
    check(float(data.follow.anchor_speed) == 525 and float(data.follow.heroes.bruno.speed) == 410, "content left as loaded")
    # KES-C-101: the badges are general (the lead and assist skills they hooked are gone).
    # 双翼徽记: the wearer's skill reach +15% (旋风斩 radius 90 -> 103.5).
    s = BattleSim.new(data, "pine_01", {"gear": ["twin"]})
    check(is_equal_approx(float(hero(s, "bruno").combat.slots[0].radius), 90 * (1 + float(gfx.twin.range_add)))
        and is_equal_approx(float(hero(s, "penny").combat.slots[0].range), 300), "双翼: Bruno's 旋风斩 103.5, Penny's 治疗术 as it was")
    # 延时引信: the wearer's skill damage +10%.
    s = BattleSim.new(data, "pine_01", {"gear": ["fuse"]})
    check(is_equal_approx(s._mod_mult({"kind": "skill", "source": "bruno"}), 1.0 + float(gfx.fuse.skill_add))
        and is_equal_approx(s._mod_mult({"kind": "skill", "source": "penny"}), 1.0), "引信: Bruno's skills +10%, Penny's not")
    # 感应线圈: the wearer's normal attack interval x0.92.
    s = bare({"gear": ["coil"]})
    NoSkills.legacy(s)
    add(s, "goblin", hero(s, "bruno").p + Vector2(0, -40))
    steps(s, 2)
    check(int(hero(s, "bruno").cd) == s.ticks(0.55 * 0.92) - 1 or int(hero(s, "bruno").cd) == s.ticks(0.55 * 0.92),
        "线圈: Bruno interval %d ticks" % hero(s, "bruno").cd)
    var cs = BattleSim.new(data, "pine_01", {"gear": ["coil"]})
    check(is_equal_approx(float(cs.hmod("bruno", "interval_mult", 1.0)), 0.92) and is_equal_approx(float(cs.hmod("penny", "interval_mult", 1.0)), 1.0),
        "线圈: Bruno's interval x0.92, Penny's not")

# Kills every enemy wave by wave (no fighting); returns the heal events.
func kill_waves(s) -> Array:
    var heals: Array = []
    for w in s.waves:
        w.at_tick = 0
    for i in range(400):
        for m in s.mobs:
            m.hp = 0
        s.step()
        heals.append_array(of(s.drain_events(), "heal"))
        if s.outcome != "":
            break
    return heals

# ---- AC2: ECO-02 ----

func rejected(r: Dictionary, before: Dictionary, code: String, what: String):
    check(not r.ok and r.code == code, "%s: refused with %s (got %s)" % [what, code, r.code])
    check(r.body == before, what + ": profile unchanged")

func test_eco02():
    var b := rich(59, 23)
    var snap: Dictionary = b.duplicate(true)
    rejected(Progression.craft(b, "r1", "edge", data), snap, "scrap", "forge with 23 scrap")
    rejected(Progression.craft(b, "r4", "twin", data), snap, "scrap", "forge a second 双翼徽记 (1-1 won) with 23 scrap")
    rejected(Progression.craft(b, "r5", "fuse", data), snap, "badge", "forge a badge before its stage is won")
    rejected(Progression.craft(fresh_scrap(40), "r6", "edge", data), fresh_scrap(40), "locked", "forge before 1-1 is cleared")
    rejected(Progression.equip(b, "bruno", "edge", 0, data), snap, "not_owned", "equip an unowned template")
    rejected(Progression.equip(b, "ghost", "twin", 0, data), snap, "unknown", "equip on an unknown hero")
    check(b == snap and b.ops.is_empty(), "refusals leave no receipt")
    # With the balance: exact costs, one receipt each, a replay changes nothing.
    var c := rich(480, 24 + 24)
    var r := Progression.craft(c, "q1", "edge", data)
    check(r.ok and r.body.wallet.scrap == 24 and Progression.owns(r.body, "edge") and r.receipt.scrap == 24, "forge: -24 scrap, 锋刃 owned")
    var again := Progression.craft(r.body, "q1", "edge", data)
    check(again.ok and again.duplicate and again.body == r.body and again.receipt == r.receipt, "same request: same receipt, not twice")
    # KES-C-60: an owned template can be forged again (more slots to fill).
    r = Progression.craft(r.body, "q2", "edge", data)
    check(r.ok and r.body.wallet.scrap == 0 and Progression.count(r.body, "edge", 0) == 2, "forge 锋刃 again: a second white copy")
    rejected(Progression.craft(r.body, "q3", "edge", data), r.body, "scrap", "a third with no scrap left")
    c = r.body
    check(c.wallet.coins == 480, "forging costs no coins")
    ledger_consistent(c, "ECO-02 spending", {"coins": 480, "scrap": 48}, ["twin"])
    # Through the growth screen: the reason is shown, nothing is written.
    var dir := fresh_dir("eco02")
    var f = BattleFlow.new(WaveContent.load_all(), {}, ROOT.path_join("settings.cfg"), dir)
    f.profile = Profile.normalize(rich(10, 5))
    f.save()
    f.quit()
    var rev: int = f.profile.rev
    var before: Dictionary = f.profile.duplicate(true)
    f.open_home()
    var L: Dictionary = f.ui.layout
    f.open_hero("bruno")
    f.hero_segment("gear")
    check(f.press(BattleFlow.rect(L.hero_bag[0]).get_center(), 0) == "focus" and f.hero_focus == "edge" and f.hero_model().detail.begins_with("锋刃"),
        "a bag cell: its effect")
    check(f.hero_model().act.kind == "craft" and not f.hero_model().act.can, "short of scrap: 锻造 offered but greyed")
    check(f.press(f.layout("hero_act").get_center(), 0) == "rejected" and f.grow_notice == "锻材不足：需要 24，现有 5", "forge refused: %s" % f.grow_notice)
    f.back()
    check(f.grow_craft("fuse") == "rejected" and f.grow_notice == "延时引信 需先首通 1-2 突破盾墙 才能锻造", "badge refused: %s" % f.grow_notice)
    check(not f.grow_notice_ok and f.profile == before and f.profile.rev == rev and open(dir).body == before, "refusals: profile and file unchanged")
    var g = BattleFlow.new(WaveContent.load_all())
    g.profile = Profile.normalize(fresh_scrap(30))
    g.quit()
    g.open_home()
    check(g.grow_craft("edge") == "rejected" and g.grow_notice == "锋刃 需先通关 1-1 冲出营道 才能锻造", "locked refused: %s" % g.grow_notice)

func fresh_scrap(n: int) -> Dictionary:
    var b := fresh()
    b.wallet.scrap = n
    return b

# ---- AC3: everything obtainable ----

func test_obtain_all():
    var b := Profile.normalize(fresh())
    # Badges: the first clear of each stage.
    var k := 0
    for st in data.battle.stages:
        var s := Profile.settle(b, "run-%d" % k, {"stage": st.id, "outcome": "victory", "gold": 160, "xp": 20, "stars": {"clear": true}, "drops": []},
            str(st.reward), cfg, data)
        b = s.body
        k += 1
    check(Progression.owned_ids(b, data) == ["twin", "fuse", "coil"], "three badges from three first clears")
    # Normal templates: thirteen 疾行靴 drops kept, twelve dismantled for scrap, three forged.
    b = Profile.settle(b, "run-d", {"stage": "pine_01", "outcome": "victory", "gold": 0, "xp": 0, "stars": {}, "drops": boots13()},
        "twin", cfg, data).body
    check(Progression.count(b, "boots", 0) == 13 and int(b.wallet.scrap) == 0, "13 疾行靴 kept, no scrap")
    for j in range(12):
        var r := Progression.dismantle(b, "dz-%d" % j, "boots", 0, data)
        check(r.ok, "dismantle 疾行靴 %d" % j)
        b = r.body
    check(Progression.count(b, "boots", 0) == 1 and int(b.wallet.scrap) == 72, "12 dismantled -> 72 scrap")
    for id in ["edge", "spring", "plate"]:
        var r := Progression.craft(b, "c-" + id, id, data)
        check(r.ok, "forge " + id)
        b = r.body
    var all_ids: Array = Progression.owned_ids(b, data)
    all_ids.sort()
    var want := Progression.gear_ids(data)
    want.sort()
    check(all_ids == want and int(b.wallet.scrap) == 0, "all seven owned")
    # Every slot takes its own gear only.
    for id in Progression.gear_ids(data):
        var r := Progression.equip(b, "bruno", id, 0, data)
        check(r.ok and r.body.gear.worn.bruno[Progression.gear_table(data)[id].slot] == {"id": id, "q": 0}, "equip " + id)
    # The gear snapshot of the whole set on Bruno (KES-C-101: gear only, the trees are each hero's).
    var m := Progression.battle_mods(["edge", "plate", "twin"], team("bruno", "penny", "nick"), data)
    var hb: Dictionary = m.heroes.bruno
    check(is_equal_approx(hb.normal_add, 0.15) and is_equal_approx(hb.hp_pct, 0.30) and is_equal_approx(hb.range_add, 0.15)
        and m.heroes.penny.gear_q.is_empty() and is_equal_approx(m.heroes.penny.hp_pct, 0.0) and m.gear == {"bruno": {"edge": 0, "plate": 0, "twin": 0}},
        "full snapshot adds up: %s" % [m])

func boots13() -> Array:
    var a: Array = []
    for i in range(13):
        a.append("boots")
    return a

# ---- the hero page and the level popup (KES-C-79: the growth screen's spends) ----

func test_grow_screen():
    var f = BattleFlow.new(WaveContent.load_all())
    f.profile = Profile.normalize(rich(500, 30))
    var lv0 := Heroes.level(f.profile, "bruno", data)
    var m := play(f)
    check(f.press(f.result_buttons().home.get_center(), 0) == "home" and f.overlay == "home", "result: 回据点")
    var L: Dictionary = f.ui.layout
    var before_scrap: int = f.scrap()
    # A normal template this run did not drop (the run's loot is random).
    var pick := ""
    for id in Progression.normal_pool(data):
        if pick == "" and not Progression.owns(f.profile, id):
            pick = id
    var gt := Progression.gear_table(data)
    check(f.press(BattleFlow.rect(L.home_heroes.lead).get_center(), 0) == "hero" and f.hero_sel == str(f.roster.team.lead), "lead card: hero page")
    f.hero_segment("gear")
    if pick != "":   # "" only if the run dropped all four (rare); the forge taps are then skipped
        var gi: int = gt[pick].index
        var slot: String = gt[pick].slot
        check(f.press(BattleFlow.rect(L.hero_bag[gi]).get_center(), 0) == "focus" and f.hero_model().act.kind == "craft"
            and f.hero_model().act.price == 24, "tap %s: picked, none to put on: 锻造 24" % pick)
        check(f.press(f.layout("hero_act").get_center(), 0) == "craft" and Progression.owns(f.profile, pick) and f.scrap() == before_scrap - 24,
            "锻造: forged (%s)" % f.grow_notice)
        check(f.grow_notice == "已锻造%s，锻材 -24" % gt[pick].name and f.grow_notice_ok, "forge notice")
        check(f.hero_model().act.kind == "equip" and f.press(f.layout("hero_act").get_center(), 0) == "equip"
            and f.profile.gear.worn[f.hero_sel][slot] == {"id": pick, "q": 0}, "穿上: put on")
        check(f.hero_model().act.kind == "unequip" and f.hero_model().cards[gi].mine, "worn: the cell ticked, the action is 卸下")
        check(f.press(BattleFlow.rect(L.hero_slots[slot]).get_center(), 0) == "focus" and f.hero_focus == pick, "tap the slot: picks what it wears")
        check(f.press(f.layout("hero_act").get_center(), 0) == "unequip" and not f.profile.gear.worn.has(f.hero_sel), "卸下: taken off")
    var hm: Dictionary = f.hero_model()
    check(hm.cards.size() == 7 and hm.cards[5].locked and hm.cards[5].lock_code == "1-2" and hm.chips.size() == 5, "bag: 7 cells, 延时引信 locked until 1-2, five numbers")
    check(f.press(f.layout("page_back").get_center(), 0) == "back" and f.overlay == "home", "hero page 返回: home")
    # KES-C-101: the run's XP went to Bruno himself (no team level, no 升级 button).
    var lv1 := Heroes.level(f.profile, "bruno", data)
    check(m.outcome == "victory" and lv1 >= lv0 and int(f.receipt.heroes_xp.bruno.xp) > 0, "the win's XP on Bruno (level %d -> %d)" % [lv0, lv1])
    ledger_consistent(f.profile, "hero page", {"coins": 500, "scrap": 30}, ["twin"])
    f.retry()
    check(f.sim.opts.heroes.bruno.level == lv1, "next battle at Bruno's level %d" % lv1)

# KES-C-101: older schemas are not converted (k06a_save.gd: kept aside, a new profile); a
# damaged current-schema field is still a damaged save.
func test_damaged():
    var d := fresh()
    d.gear.worn = {"bruno": {"weapon": {"id": "edge", "q": 0}}}
    check(Profile.check(d) == "gear.worn.bruno.weapon", "worn but not owned: damaged")
    d = fresh()
    d.heroes.owned.bruno.level = 0
    check(Profile.check(d).begins_with("heroes.owned.bruno"), "hero level 0: damaged (%s)" % Profile.check(d))

# ---- AC4: SAVE-01 for forging ----

func test_craft_faults():
    for fault in ["tmp_partial", "tmp_written", "backup_copied"]:
        var dir := fresh_dir("craft_" + fault)
        var f = BattleFlow.new(WaveContent.load_all(), {}, ROOT.path_join("settings.cfg"), dir)
        f.profile = Profile.normalize(rich(0, 30))
        f.save()
        var before: Dictionary = f.profile.duplicate(true)
        var req: String = "req-" + fault
        var r := Progression.craft(f.profile, req, "edge", data)
        f.store.fault = fault
        var w: Dictionary = f.store.commit(r.body)
        check(not w.ok, fault + ": commit interrupted")
        var after: Dictionary = r.body.duplicate(true)
        after.rev = before.rev + 1
        var o := open(dir)
        var b: Dictionary = o.body
        var expect := before if fault == "tmp_partial" else Profile.normalize(after)
        check(b == expect, "%s: opens as the state %s the forge" % [fault, "before" if fault == "tmp_partial" else "after"])
        check(o.notice == "", fault + ": not a damaged save")
        var paid := int(b.wallet.scrap) == 6
        check(paid == Progression.owns(b, "edge"), "%s: scrap taken exactly when 锋刃 is owned (scrap %d, stock %s)" % [fault, b.wallet.scrap, b.gear.stock])
        # The game restarts and the same request is sent again.
        var again := Progression.craft(b, req, "edge", data)
        check(again.ok and (again.duplicate == (fault != "tmp_partial")), "%s: replay is %s" % [fault, "a duplicate" if fault != "tmp_partial" else "the forge"])
        check(int(again.body.wallet.scrap) == 6 and Progression.total(again.body, "edge") == 1, "%s: after replay forged once, paid once" % fault)
        # A new tap (new request) is a new forge, refused only for the scrap (KES-C-60 repeat forging).
        check(Progression.craft(again.body, "req-new", "edge", data).code == "scrap", fault + ": second tap needs its own scrap")

# ---- AC5: twenty retries in a row ----

func test_twenty_retries():
    var dir := fresh_dir("retries")
    var f = BattleFlow.new(WaveContent.load_all(), {}, ROOT.path_join("settings.cfg"), dir)
    var rev: int = f.profile.rev
    var wins := 0
    var quits := 0
    for i in range(20):
        var run_id: String = f.run_id
        var owned_before: Array = Progression.owned_ids(f.profile, data)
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
        for d in m.drops:
            check(d.new == (not owned_before.has(d.gear) and m.drops.filter(func(x): return x.gear == d.gear).find(d) == 0),
                "retry %d: a drop is new exactly when it is the first copy" % i)
        if i % 5 == 4:
            # Retried from the pause panel: already in the next run.
            ledger_consistent(f.profile, "retry %d" % i)
            check(open(dir, false).body == f.profile, "retry %d: the file equals the live profile" % i)
            continue
        # Spend between runs like a player would (KES-C-79: from home).
        f.open_home()
        if Progression.craft_block(f.profile, data, "plate").code == "":
            check(f.grow_craft("plate") == "craft", "retry %d: forge 重甲" % i)
            rev += 1
        var lead := str(f.roster.team.lead)
        if Progression.owns(f.profile, "edge") and Progression.slot_item(f.profile, lead, "weapon", data).get("id", "") != "edge":
            check(f.open_hero(lead) == "hero" and f.hero_gear_tap("edge") == "equip", "retry %d: 锋刃 on the lead" % i)
            f.back()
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
    print("K06B_RETRIES runs=20 wins=%d coins=%d scrap=%d bruno_level=%d stock=%s rev=%d" % [wins, g.coins(), g.scrap(),
        Heroes.level(g.profile, "bruno", data), g.profile.gear.stock, g.profile.rev])

# ---- view and font ----

func test_view():
    var view = load("res://scenes/battle.tscn").instantiate()
    view.manual = true
    view.save_dir = ""
    root.add_child(view)
    var f = view.flow
    f.profile = Profile.normalize(rich(300, 30))
    play(f)
    view.tick(1.0 / 60)
    await process_frame
    check(view.layer_log.size() == view.layers().size(), "result with drops drawn")
    f.open_home()
    f.open_hero("bruno")
    f.hero_pick("edge")
    f.grow_craft("edge")
    view.tick(1.0 / 60)
    await process_frame
    check(view.layer_log.size() == view.layers().size() and f.overlay == "hero", "hero page drawn")
    f.back()
    f.open_tree("bruno")
    f.tree_tap("w_charge")
    view.tick(1.0 / 60)
    await process_frame
    check(view.layer_log.size() == view.layers().size() and f.overlay == "tree", "talent tree drawn")
    root.remove_child(view)
    view.free()

func test_font():
    # Every UI string the K06b screens use is in the bundled font.
    var ui: Dictionary = BattleFlow.load_ui()
    var font := FontFile.new()
    font.load_dynamic_font(str(ui.font_file))
    var missing := ""
    var texts: Array = ui.text.values()
    for g in data.progression.gear:
        texts.append_array([g[1], g[3]])
    for id in Heroes.nodes(data):
        texts.append_array([str(Heroes.node(data, id).get("name", "")), str(Heroes.node(data, id).get("desc", ""))])
    for s in texts:
        for c in str(s):
            if c.unicode_at(0) > 0x7E and not font.has_char(c.unicode_at(0)) and missing.find(c) < 0:
                missing += c
    check(missing == "", "glyphs missing from the bundled font: %s" % missing)

# ---- AC4: real forced exits while forging ----

# A child Godot keeps forging in fresh sub-folders (seed a profile with 24 scrap, then forge
# 锋刃) and is SIGKILLed at a random moment, six times. Every folder must open as no
# profile, the seeded one or the forged one: never paid without the item, never the item
# with the scrap still there.
func test_kill():
    var dir := fresh_dir("kill")
    var abs_dir := ProjectSettings.globalize_path(dir)
    var exe := OS.get_executable_path()
    var proj := ProjectSettings.globalize_path("res://")
    var rng := RandomNumberGenerator.new()
    rng.seed = 7
    var seen := {"none": 0, "seeded": 0, "forged": 0}
    for i in range(6):
        var sub := dir.path_join("k%d" % i)
        DirAccess.make_dir_recursive_absolute(sub)
        var pid := OS.create_process(exe, ["--headless", "--path", proj, "--script", "res://tests/k06b_writer.gd", "--",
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
            var o := open(p)
            var b: Dictionary = o.body
            check(o.notice == "" and Profile.check(b) == "", "kill %d/%s: complete profile (%s)" % [i, d, o.notice])
            var state := "none"
            if Progression.owns(b, "edge"):
                state = "forged"
                check(int(b.wallet.scrap) == 0 and b.ops.size() == 1 and int(b.rev) == 2, "kill %d/%s: forged and paid once" % [i, d])
            elif int(b.rev) == 1:
                state = "seeded"
                check(int(b.wallet.scrap) == 24 and b.ops.is_empty(), "kill %d/%s: seeded, nothing paid" % [i, d])
            else:
                check(int(b.rev) == 0 and int(b.wallet.scrap) == 0, "kill %d/%s: nothing committed yet" % [i, d])
            seen[state] += 1
    check(seen.forged >= 6, "every writer forged at least once: %s" % [seen])
    print("K06B_KILL kills=6 folders=%s tmp_left_at_kill=%d" % [seen, kills_mid_commit])

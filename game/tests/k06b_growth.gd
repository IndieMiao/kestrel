extends SceneTree
# K06b headless tests: loot, forging, the three gear slots, team level and talents (docs/03).
#  - AC1 loot: waves drop a normal template with gear_drop_per_wave, a victory adds
#    win_random_gear; drops are booked into the profile at settlement (C-33: every drop is
#    kept as a white copy, repeats too); equipping into a slot changes the next battle.
#  - AC2 ECO-02: forging, levelling and talent ranks take their cost; without the balance
#    (or when owned, a badge, locked, maxed) they are refused with the reason and the
#    profile is exactly as before, nothing is written.
#  - AC3: the seven gear and nine talents are all obtainable and each changes the battle as
#    progression.json says (gear_fx / talent_fx), checked on the real BattleSim.
#  - AC4 SAVE-01: a forge commit stopped at each step opens as before or after, never paid
#    without the item; replaying the request never forges twice; a real child process
#    SIGKILLed while it keeps forging (k06b_writer.gd) leaves only whole states.
#  - AC5: twenty retries of 1-1 in a row on a real save folder, mixing wins, retries from
#    the pause panel and growth spending: every receipt booked once, wallet, scrap, gear
#    and level always match the receipts, the file always equals the live profile.
#   godot --headless --path game --script res://tests/k06b_growth.gd
const BattleSim = preload("res://src/battle/battle_sim.gd")
const BattleFlow = preload("res://src/ui/battle_flow.gd")
const Content = preload("res://src/battle/battle_content.gd")
const Profile = preload("res://src/meta/profile.gd")
const Progression = preload("res://src/meta/progression.gd")
const SaveStore = preload("res://src/meta/save_store.gd")
const UiFont = preload("res://src/ui/ui_font.gd")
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

func _initialize():
    run.call_deferred()

func run():
    data = Content.load_all()
    cfg = SaveStore.load_config()
    test_data()
    test_loot_stream()
    test_loot_booking()
    test_equip_changes_battle()
    test_gear_effects()
    test_talent_effects()
    test_eco02()
    test_obtain_all()
    test_grow_screen()
    test_migration_v2()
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
func rich(coins := 0, scrap := 0, xp := 0) -> Dictionary:
    var b := fresh()
    b.stages["pine_01"] = {"stars": {"clear": true, "hp": false, "time": false}, "first": true}
    b.gear.stock = {"twin": [1, 0, 0, 0, 0]}
    b.wallet.coins = coins
    b.wallet.scrap = scrap
    b.xp = xp
    return b

func content() -> Dictionary:
    var c: Dictionary = Content.load_all().duplicate(true)
    for id in c.battle.units:
        c.battle.units[id].speed = 0
        c.battle.units[id].cd = 999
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

# First full-damage (coef 1) hit with this tag from this hero, on a plain goblin.
func first_hit(opts: Dictionary, src: String, tag: String) -> int:
    var s = bare(opts)
    add(s, "goblin", s.center + Vector2(0, -150))
    var ev := steps(s, 600)
    for e in of(ev, "damage"):
        if e.source_id == src and e.tag == tag and is_equal_approx(float(e.coef), 1.0):
            return int(e.amount)
    return -1

# Plays the current stage standing still (always picks 急速) until the result opens.
func play(f, max_ticks := 99999) -> Dictionary:
    var rush: Rect2 = BattleFlow.rect(f.ui.layout.choice_cards.rush)
    for i in range(mini(int(f.sim.limit_ticks) + 10, max_ticks)):
        if f.overlay == "choice":
            f.press(rush.get_center(), 0)
        f.step()
        if f.overlay == "result":
            break
    return f.result_model()

# Wallet, scrap, XP and gear agree with the receipts and spending ops a fresh profile
# started from (a profile is never half applied). C-33: the gear stock is counted copy by
# copy (badge and drops add, craft adds a white one, merge takes three and adds one higher,
# dismantle takes one); owned_start are white copies the start body already had.
func ledger_consistent(b: Dictionary, what: String, start := {"coins": 0, "scrap": 0, "xp": 0}, owned_start := []):
    var coins := int(start.coins)
    var scrap := int(start.scrap)
    var xp := int(start.xp)
    var got := {}
    var put := func(id: String, q: int, k: int):
        if not got.has(id):
            got[id] = [0, 0, 0, 0, 0]
        got[id][q] += k
    for id in owned_start:
        put.call(id, 0, 1)
    for e in b.ledger:
        coins += int(e.coins)
        scrap += int(e.get("scrap", 0))
        xp += int(e.xp)
        if e.first != "":
            put.call(e.first, 0, 1)
        for d in e.get("drops", []):
            put.call(d.gear, int(d.q), 1)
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
            "rank_up":
                coins -= int(o.coins)
            "level_up":
                xp -= int(o.xp)
            "reset_talents":
                coins += int(o.refund)
    check(int(b.wallet.coins) == coins and int(b.wallet.scrap) == scrap and int(b.xp) == xp,
        "%s: coins %d / scrap %d / xp %d match the receipts %d / %d / %d" % [what, b.wallet.coins, b.wallet.scrap, b.xp, coins, scrap, xp])
    var stock := {}
    for id in b.gear.stock:
        stock[id] = Progression.stock_of(b, id, data)
    for id in got.keys():
        if not stock.has(id) and got[id] == [0, 0, 0, 0, 0]:
            got.erase(id)
    check(stock == got, "%s: every copy came from one receipt (%s vs %s)" % [what, stock, got])
    var levels: int = b.ops.filter(func(o): return o.op == "level_up").size()
    check(int(b.level) == 1 + levels, "%s: level %d = 1 + %d level ups" % [what, b.level, levels])
    check(Profile.check(b) == "", "%s: shape check (%s)" % [what, Profile.check(b)])

# ---- data ----

func test_data():
    var p: Dictionary = data.progression
    var gt := Progression.gear_table(data)
    check(gt.size() == 7 and Progression.talent_table(data).size() == 9, "7 gear, 9 talents")
    check(Progression.gear_ids(data) == ["edge", "spring", "plate", "boots", "twin", "fuse", "coil"], "gear order as docs/03")
    check(Progression.normal_pool(data) == ["edge", "spring", "plate", "boots"], "the four normal templates drop and forge")
    check(Progression.badge_stage(data, "twin") == "pine_01" and Progression.badge_stage(data, "fuse") == "pine_02"
        and Progression.badge_stage(data, "coil") == "pine_03", "badges from the three first clears")
    check(p.gear_fx.keys().size() == 7 and gt.keys().all(func(id): return p.gear_fx.has(id)), "one gear_fx per gear")
    check(Progression.talent_ids(data).all(func(id): return p.talent_fx.has(id)) and p.talent_fx.size() == 9, "one talent_fx per talent")
    check(Progression.max_rank(data) == 3 and p.cost_per_rank.map(func(x): return int(x)) == [60, 120, 240], "three ranks at 60 / 120 / 240")
    check(int(p.craft_cost) == 24 and int(p.salvage) == 6 and int(p.xp_per_level) == 100 and int(p.max_level) == 20, "costs as docs/03")
    var f := fresh()
    check(f.level == 1 and f.wallet.scrap == 0 and f.gear.equipped == {"weapon": "", "armor": "", "badge": ""}
        and f.talents.is_empty() and f.ops.is_empty() and Profile.check(f) == "", "fresh schema 4 profile")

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
    check(rate > 0.27 and rate < 0.33, "wave drop rate %.3f ~ 0.30" % rate)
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
    var a := play_sim({"seed": 1})
    var b := play_sim({"seed": 2})
    check(a.result.outcome == "victory" and a.loot == a.result.drops and a.result.drops.size() >= 1, "1-1 won, loot events = drops %s" % [a.loot])
    check(a.hits == b.hits and a.result.gold == b.result.gold, "the loot seed never changes the fight")

func play_sim(opts: Dictionary) -> Dictionary:
    var s = BattleSim.new(data, "pine_01", opts)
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
    c.talents = {"forge": 2}
    var d := Profile.settle(c, "run-b", {"stage": "pine_01", "outcome": "defeat", "gold": 30, "xp": 0, "stars": {}, "drops": ["edge"]}, "twin", cfg, data)
    check(d.receipt.scrap == 0 and d.body.wallet.scrap == 0 and Progression.count(d.body, "edge", 0) == 3, "defeat: a third white 锋刃, no scrap")
    check(Progression.salvage_value(d.body, data, 0) == 8, "精炼 2: dismantling a white copy gives 6 + 2")
    # The flow books what the run dropped and shows it.
    var f = BattleFlow.new()
    var m := play(f)
    check(m.outcome == "victory" and m.drops.size() == f.sim.drops().size() and m.drops.size() >= 1, "flow: result lists the drops")
    check(m.drops_line.begins_with("掉落：") and m.drops_line.find(Progression.gear_table(data)[m.drops[0].gear].name) > 0, "result drop line: %s" % m.drops_line)
    ledger_consistent(f.profile, "flow loot")

# AC1: equip a dropped template into its slot; the next battle is visibly stronger.
func test_equip_changes_battle():
    var f = BattleFlow.new()
    var run := {"stage": "pine_01", "outcome": "victory", "gold": 0, "xp": 0, "stars": {"clear": true}, "drops": ["plate", "edge"]}
    f.profile = Profile.settle(f.profile, "run-x", run, "twin", cfg, data).body
    f.retry()
    check(f.sim.max_hp == 300, "nothing equipped: 300 HP")
    f.quit()
    f.open_grow()
    check(f.overlay == "grow", "成长 opens the growth screen")
    check(f.grow_gear("plate") == "equip" and f.profile.gear.equipped.armor == "plate", "重甲 into the armor slot")
    check(f.grow_gear("edge") == "equip" and f.profile.gear.equipped.weapon == "edge", "锋刃 into the weapon slot")
    check(f.grow_gear("twin") == "equip" and f.profile.gear.equipped.badge == "twin", "双翼徽记 into the badge slot")
    var gm: Dictionary = f.grow_model()
    check(gm.stats.begins_with("生命 360 · 普攻 +15%"), "growth screen shows the change: %s" % gm.stats)
    f.back()
    f.retry()
    check(f.sim.max_hp == 360 and f.sim.team_hp == 360 and f.hud().max_hp == 360, "next battle: 360 HP, full")
    check(f.sim.opts.gear == ["edge", "plate", "twin"] and f.sim.mods.twin, "next battle carries the loadout")
    # Taking it off again restores the plain battle.
    f.quit()
    f.open_grow()
    check(f.grow_unequip("armor") == "unequip" and f.profile.gear.equipped.armor == "", "take off 重甲")
    f.back()
    f.retry()
    check(f.sim.max_hp == 300, "without 重甲 back to 300")

# ---- AC3: every gear changes the battle as progression.json says ----

func test_gear_effects():
    var gfx: Dictionary = data.progression.gear_fx
    # 锋刃: normal attack base +15% (Bruno 24 -> 27.6 -> 28).
    check(first_hit({}, "bruno", "normal") == 24 and first_hit({"gear": ["edge"]}, "bruno", "normal") == roundi(24 * (1 + float(gfx.edge.normal_add))),
        "锋刃: Bruno normal 24 -> 28")
    # 发条: lead skill cooldown x0.85.
    var s = bare({"gear": ["spring"]})
    add(s, "goblin", s.center + Vector2(0, -150))
    var ev := steps(s, 3)
    check(of(ev, "skill").size() == 1 and s.lead_cd == s.ticks(float(data.battle.leader_cd) * 0.85) - 2, "发条: lead cd %d ticks" % s.lead_cd)
    check(BattleSim.new(data, "pine_01", {}).lead_cd_full() == s.ticks(float(data.battle.leader_cd)), "without 发条 the table cd")
    # 重甲: max HP +60, full at the start.
    s = BattleSim.new(data, "pine_01", {"gear": ["plate"]})
    check(s.max_hp == 360 and s.team_hp == 360, "重甲: 360 / 360")
    # 疾行靴: rally point and hero speed +10%; the shared content is not changed.
    s = BattleSim.new(data, "pine_01", {"gear": ["boots"]})
    check(is_equal_approx(float(s.cfg.anchor_speed), 525 * 1.1) and is_equal_approx(float(hero(s, "bruno").stats.speed), 410 * 1.1),
        "疾行靴: anchor %.1f, Bruno %.1f" % [s.cfg.anchor_speed, hero(s, "bruno").stats.speed])
    check(float(data.follow.anchor_speed) == 525 and float(data.follow.heroes.bruno.speed) == 410, "content left as loaded")
    # 双翼徽记: Bruno lead twin return; other leads +15% range / jump.
    check(BattleSim.new(data, "pine_01", {"gear": ["twin"]}).mods.twin, "双翼: Bruno lead gets the twin return")
    s = bare({"gear": ["twin"], "team": team("penny", "bruno")})
    add(s, "goblin", s.center + Vector2(0, -150))
    ev = steps(s, 3)
    var sk: Array = of(ev, "skill")
    check(sk.size() == 1 and is_equal_approx(float(sk[0].radius), 105 * 1.15), "双翼: Penny bomb radius %s" % [sk[0].radius if sk.size() else -1])
    check(is_equal_approx(BattleSim.new(data, "pine_01", {"gear": ["twin"], "team": team("nick", "bruno")}).jump_mult, 1.15), "双翼: Nick jump x1.15")
    check(is_equal_approx(BattleSim.new(data, "pine_01", {"gear": ["twin"], "team": team("nick", "astra")}).jump_mult, 1.35),
        "双翼 + storm pair: 1 + 0.20 + 0.15")
    # 延时引信 with a bomb (Penny lead): the same spot blasts again 0.6 s later at 50%.
    s = bare({"gear": ["fuse"], "team": team("penny", "bruno")})
    var g := add(s, "goblin", s.center + Vector2(0, -150))
    ev = steps(s, 120)
    var blasts: Array = of(ev, "blast")
    var bomb: Array = blasts.filter(func(e): return e.kind == "bounce_bomb")
    var fz: Array = blasts.filter(func(e): return e.kind == "fuse")
    check(bomb.size() >= 1 and fz.size() >= 1 and fz[0].tick - bomb[0].tick == s.ticks(0.6) and fz[0].pos == bomb[0].pos,
        "引信: second blast 36 ticks later on the same spot")
    var fuse_hits: Array = of(ev, "damage", "tag", "fuse")
    check(fuse_hits.size() >= 1 and fuse_hits[0].amount == 24 and fuse_hits[0].target == g.id, "引信: 48 x 50% = 24")
    check(blasts.filter(func(e): return e.kind == "fuse").size() == bomb.size(), "引信 blasts are never fused again")
    # Stick bombs (Penny assist) are friendly bombs too.
    check(not BattleSim.new(data, "pine_01", {"gear": ["fuse"]}).mods.fuse.is_empty(), "引信: Penny aid counts as a bomb")
    # Without a bomb: lead skill damage +10% (Bruno boomerang 28 -> 30.8 -> 31).
    var nb := {"gear": ["fuse"], "team": team("bruno", "nick")}
    check(BattleSim.new(data, "pine_01", nb).mods.fuse.is_empty() and first_hit(nb, "bruno", "shield_out") == 31
        and first_hit({"team": team("bruno", "nick")}, "bruno", "shield_out") == 28, "引信 without bombs: boomerang 28 -> 31")
    # 感应线圈 on a chain lead: one more jump, the extra one decays 25% more.
    s = bare({"gear": ["coil"], "team": team("nick", "bruno")})
    for k in range(5):
        add(s, "goblin", s.center + Vector2(k * 100, -150))
    ev = steps(s, 3)
    var ch: Array = of(ev, "chain")
    var arcs: Array = of(ev, "damage", "tag", "arc")
    check(ch.size() == 1 and ch[0].targets.size() == 4, "线圈: Nick arc hits 4 (2 + 1 jumps + first)")
    check(arcs.map(func(e): return e.amount) == [42, roundi(42 * 0.8), roundi(42 * 0.64), roundi(42 * 0.512 * 0.75)],
        "线圈: 42 / 34 / 27 / 16, got %s" % [arcs.map(func(e): return e.amount)])
    s = bare({"team": team("nick", "bruno")})
    for k in range(5):
        add(s, "goblin", s.center + Vector2(k * 100, -150))
    ev = steps(s, 3)
    check(of(ev, "chain")[0].targets.size() == 3, "without 线圈: 3 targets")
    # Without lightning (Bruno lead): normal attack interval x0.92.
    s = bare({"gear": ["coil"]})
    add(s, "goblin", hero(s, "bruno").p + Vector2(0, -40))
    ev = steps(s, 2)
    check(int(hero(s, "bruno").cd) == s.ticks(0.55 * 0.92) - 1 or int(hero(s, "bruno").cd) == s.ticks(0.55 * 0.92),
        "线圈 without lightning: Bruno interval %d ticks" % hero(s, "bruno").cd)
    check(is_equal_approx(float(BattleSim.new(data, "pine_01", {"gear": ["coil"]}).mods.interval_mult), 0.92), "线圈: interval x0.92")

func test_talent_effects():
    var t3 := func(id: String) -> Dictionary: return {"talents": {id: 3}}
    # 锋利: normal +5% a rank, adding up with 锋刃 before multiplying.
    check(first_hit(t3.call("strike"), "bruno", "normal") == roundi(24 * 1.15), "锋利 3: 24 -> 28")
    check(first_hit({"talents": {"strike": 3}, "gear": ["edge"]}, "bruno", "normal") == roundi(24 * 1.30), "锋利 3 + 锋刃: 24 x 1.30 = 31")
    # 强攻: skills +5% a rank (boomerang 28 -> 32.2 -> 32).
    check(first_hit(t3.call("cast"), "bruno", "shield_out") == roundi(28 * 1.15), "强攻 3: boomerang 28 -> 32")
    # 破盾: break time +0.4 s a rank.
    var base := BattleSim.new(data, "pine_01", {"team": team("bruno", "nick")})
    var s = BattleSim.new(data, "pine_01", {"team": team("bruno", "nick"), "talents": {"sunder": 2}})
    check(s.break_ticks - base.break_ticks == s.ticks(0.8), "破盾 2: break +0.8 s")
    # 强健: max HP +15 a rank.
    s = BattleSim.new(data, "pine_01", t3.call("vigor"))
    check(s.max_hp == 345 and s.team_hp == 345, "强健 3: 345 HP")
    # 行军: hero speed +4% a rank (with 疾行靴 +10%: 1 + 0.10 + 0.12).
    s = BattleSim.new(data, "pine_01", {"talents": {"march": 3}, "gear": ["boots"]})
    check(is_equal_approx(float(hero(s, "penny").stats.speed), 370 * 1.22), "行军 3 + 疾行靴: Penny %.1f" % hero(s, "penny").stats.speed)
    # 救援: each cleared wave but the last heals 6 a rank.
    s = BattleSim.new(content(), "pine_01", {"talents": {"rescue": 2}})
    s.team_hp = 200
    var heals := kill_waves(s)
    check(heals.size() == s.waves.size() - 1 and heals.all(func(e): return e.amount == 12), "救援 2: +12 after waves 1-3, not after the last (%s)" % [heals.map(func(e): return e.wave)])
    # 赏金: each wave +3 coins a rank.
    s = BattleSim.new(content(), "pine_01", {"talents": {"purse": 3}})
    kill_waves(s)
    check(s.ledger.get("wave:0", 0) == 24 and s.ledger.get("wave:3", 0) == 24, "赏金 3: 15 + 9 a wave")
    # 精炼: dismantling +1 scrap a rank.
    var b := rich()
    b.talents = {"forge": 3}
    b.gear.stock = {"twin": [1, 0, 0, 0, 0], "edge": [2, 0, 0, 0, 0]}
    var dz := Progression.dismantle(b, "dz", "edge", 0, data)
    check(dz.ok and dz.receipt.gain == 9 and int(dz.body.wallet.scrap) == int(b.wallet.scrap) + 9, "精炼 3: dismantle gives 6 + 3 scrap")
    # 探路: rally radius +6 a rank, the shared content untouched.
    s = BattleSim.new(data, "pine_01", t3.call("scout"))
    check(float(s.cfg.radius) == 178 and float(data.follow.radius) == 160, "探路 3: radius 178")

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
    var b := rich(59, 23, 99)
    var snap: Dictionary = b.duplicate(true)
    rejected(Progression.craft(b, "r1", "edge", data), snap, "scrap", "forge with 23 scrap")
    rejected(Progression.rank_up(b, "r2", "strike", data), snap, "coins", "rank with 59 coins")
    rejected(Progression.level_up(b, "r3", data), snap, "xp", "level up with 99 XP")
    rejected(Progression.craft(b, "r4", "twin", data), snap, "owned", "forge an owned badge")
    rejected(Progression.craft(b, "r5", "fuse", data), snap, "badge", "forge a badge")
    rejected(Progression.craft(fresh_scrap(40), "r6", "edge", data), fresh_scrap(40), "locked", "forge before 1-1 is cleared")
    rejected(Progression.reset_talents(b, "r7", data), snap, "nothing", "reset with no talents")
    rejected(Progression.equip(b, "edge", data), snap, "not_owned", "equip an unowned template")
    check(b == snap and b.ops.is_empty(), "refusals leave no receipt")
    # With the balance: exact costs, one receipt each, a replay changes nothing.
    var c := rich(60 + 120 + 240 + 60, 24 + 24, 100 * 19 + 50)
    var r := Progression.craft(c, "q1", "edge", data)
    check(r.ok and r.body.wallet.scrap == 24 and Progression.owns(r.body, "edge") and r.receipt.scrap == 24, "forge: -24 scrap, 锋刃 owned")
    var again := Progression.craft(r.body, "q1", "edge", data)
    check(again.ok and again.duplicate and again.body == r.body and again.receipt == r.receipt, "same request: same receipt, not twice")
    rejected(Progression.craft(r.body, "q2", "edge", data), r.body, "owned", "forge 锋刃 again")
    c = r.body
    for k in range(3):
        r = Progression.rank_up(c, "t%d" % k, "purse", data)
        check(r.ok and int(r.receipt.coins) == [60, 120, 240][k] and Progression.rank(r.body, "purse") == k + 1, "赏金 rank %d costs %d" % [k + 1, [60, 120, 240][k]])
        c = r.body
    check(c.wallet.coins == 60, "420 coins spent on three ranks")
    rejected(Progression.rank_up(c, "t9", "purse", data), c, "max_rank", "赏金 past rank 3")
    for k in range(19):
        r = Progression.level_up(c, "l%d" % k, data)
        check(r.ok, "level up %d" % (k + 2))
        c = r.body
    check(c.level == 20 and c.xp == 50, "19 level ups: level 20, 50 XP left")
    rejected(Progression.level_up(c, "l99", data), c, "max_level", "level past 20")
    r = Progression.reset_talents(c, "z1", data)
    check(r.ok and r.body.wallet.coins == 480 and r.body.talents.is_empty() and r.receipt.refund == 420, "reset: all 420 back")
    ledger_consistent(r.body, "ECO-02 spending", {"coins": 480, "scrap": 48, "xp": 1950}, ["twin"])
    # The level reaches the battle: damage x(1 + 0.02 x 19).
    check(Progression.loadout(r.body, data).level == 20 and first_hit({"level": 20}, "bruno", "normal") == roundi(24 * 1.38), "level 20: 24 -> 33")
    # Through the growth screen: the reason is shown, nothing is written.
    var dir := fresh_dir("eco02")
    var f = BattleFlow.new({}, {}, ROOT.path_join("settings.cfg"), dir)
    f.profile = Profile.normalize(rich(10, 5, 30))
    f.save()
    f.quit()
    var rev: int = f.profile.rev
    var before: Dictionary = f.profile.duplicate(true)
    f.open_grow()
    var L: Dictionary = f.ui.layout
    check(f.press(BattleFlow.rect(L.grow_gear[0]).get_center(), 0) == "rejected" and f.grow_notice == "锻材不足：需要 24，现有 5", "forge refused: %s" % f.grow_notice)
    check(f.press(BattleFlow.rect(L.grow_talents[0]).get_center(), 0) == "rejected" and f.grow_notice == "金币不足：需要 60，现有 10", "rank refused: %s" % f.grow_notice)
    check(f.press(BattleFlow.rect(L.grow_level).get_center(), 0) == "rejected" and f.grow_notice == "经验不足：需要 100，现有 30", "level refused: %s" % f.grow_notice)
    check(f.press(BattleFlow.rect(L.grow_gear[5]).get_center(), 0) == "rejected" and f.grow_notice == "延时引信 只能由 1-2 突破盾墙 首通获得", "badge refused: %s" % f.grow_notice)
    check(f.press(BattleFlow.rect(L.grow_reset).get_center(), 0) == "rejected" and f.grow_notice == "还没有点过天赋", "reset refused: %s" % f.grow_notice)
    check(not f.grow_notice_ok and f.profile == before and f.profile.rev == rev and open(dir).body == before, "refusals: profile and file unchanged")
    var g = BattleFlow.new()
    g.profile = Profile.normalize(fresh_scrap(30))
    g.quit()
    g.open_grow()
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
        var r := Progression.equip(b, id, data)
        check(r.ok and r.body.gear.equipped[Progression.gear_table(data)[id].slot] == id, "equip " + id)
    # Every talent to rank 3.
    b.wallet.coins = 9 * 420
    for id in Progression.talent_ids(data):
        for n in range(3):
            var r := Progression.rank_up(b, "%s-%d" % [id, n], id, data)
            check(r.ok, "rank %s %d" % [id, n + 1])
            b = r.body
    check(b.wallet.coins == 0 and Progression.talent_ranks(b, data).size() == 9 and Progression.talent_ranks(b, data).values().all(func(r): return r == 3), "nine talents at rank 3")
    var m := Progression.battle_mods(["edge", "plate", "twin"], Progression.talent_ranks(b, data), "bruno_boomerang", ["penny_stick_bomb", "nick_sunder_spark"], data)
    check(is_equal_approx(m.normal_add, 0.30) and is_equal_approx(m.skill_add, 0.15) and m.hp_add == 105 and is_equal_approx(m.speed_add, 0.12)
        and m.wave_heal == 18 and m.wave_gold == 9 and is_equal_approx(m.radius_add, 18) and is_equal_approx(m.break_sec, 1.2) and m.twin,
        "full snapshot adds up: %s" % [m])

func boots13() -> Array:
    var a: Array = []
    for i in range(13):
        a.append("boots")
    return a

# ---- the growth screen ----

func test_grow_screen():
    var f = BattleFlow.new()
    f.profile = Profile.normalize(rich(500, 30, 250))
    var m := play(f)
    check(f.press(f.layout("result_grow").get_center(), 0) == "grow" and f.overlay == "grow", "result: 成长 button")
    var L: Dictionary = f.ui.layout
    var before_scrap: int = f.scrap()
    # A normal template this run did not drop (the run's loot is random).
    var pick := ""
    for id in Progression.normal_pool(data):
        if pick == "" and not Progression.owns(f.profile, id):
            pick = id
    var gt := Progression.gear_table(data)
    if pick != "":   # "" only if the run dropped all four (rare); the forge taps are then skipped
        var gi: int = gt[pick].index
        var slot: String = gt[pick].slot
        check(f.press(BattleFlow.rect(L.grow_gear[gi]).get_center(), 0) == "craft" and Progression.owns(f.profile, pick) and f.scrap() == before_scrap - 24,
            "tap %s: forged (%s)" % [pick, f.grow_notice])
        check(f.grow_notice == "已锻造%s，锻材 -24" % gt[pick].name and f.grow_notice_ok, "forge notice")
        check(f.press(BattleFlow.rect(L.grow_gear[gi]).get_center(), 0) == "equip" and f.profile.gear.equipped[slot] == pick, "tap again: equipped")
        check(f.press(BattleFlow.rect(L.grow_slots[slot]).get_center(), 0) == "unequip" and f.profile.gear.equipped[slot] == "", "tap the slot: taken off")
    var coins: int = f.coins()
    check(f.press(BattleFlow.rect(L.grow_talents[6]).get_center(), 0) == "rank" and Progression.rank(f.profile, "purse") == 1 and f.coins() == coins - 60, "tap 赏金: rank 1")
    check(f.press(BattleFlow.rect(L.grow_level).get_center(), 0) == "level" and f.profile.level == 2, "升级: level 2")
    var gm: Dictionary = f.grow_model()
    check(gm.gear.size() == 7 and gm.talents.size() == 9 and gm.slots.size() == 3 and gm.detail.begins_with("赏金："), "model: 7 gear, 9 talents, 3 slots, detail")
    check(gm.gear[5].action == "1-2 突破盾墙 首通获得" and gm.talents[6].cost_text == "120 金币", "badge source and next rank cost shown")
    check(f.press(BattleFlow.rect(L.grow_reset).get_center(), 0) == "reset" and f.coins() == coins, "reset: 60 back")
    check(f.press(Vector2(700, 1270), 0) == "blocked", "a miss on the panel is swallowed")
    check(f.back() == "back" and f.overlay == "result", "back returns to the result")
    ledger_consistent(f.profile, "growth screen", {"coins": 500, "scrap": 30, "xp": 250}, ["twin"])
    f.retry()
    check(f.sim.opts.level == 2, "next battle at level 2")

func test_migration_v2():
    # A K06a schema 2 body: XP total becomes the unspent balance, nothing topped up.
    var v2 := {"schema": 2, "rev": 5, "content": "1.0.0", "profile_id": "p-old", "team": {"lead": "bruno", "aids": ["penny", "nick"]},
        "xp": 140, "wallet": {"coins": 328}, "heroes": {"owned": {"bruno": {"stars": 1}}, "loans": {}}, "gear": {"owned": ["twin"]},
        "stages": {"pine_01": {"stars": {"clear": true, "hp": true, "time": false}, "first": true}}, "settled": ["run-1"], "ledger": [], "extra": 1}
    var m := Profile.migrate(v2, data, "p-new")
    var b: Dictionary = m.body
    check(m.ok and m.from == 2 and b.schema == 4 and b.level == 1 and b.xp == 140 and b.wallet == {"coins": 328, "scrap": 0}, "2 -> 4: level 1, XP and coins as they were, no scrap")
    check(b.gear == {"stock": {"twin": [1, 0, 0, 0, 0]}, "equipped": {"weapon": "", "armor": "", "badge": ""}} and b.talents.is_empty() and b.ops.is_empty() and b.extra == 1,
        "2 -> 4: nothing equipped, no talents, unknown fields kept")
    check(Profile.check(b) == "", "migrated body passes the check")
    # A schema 1 level and talents table carry over when valid.
    var v1 := {"schema": 1, "team": {"lead": "bruno", "aids": [], "level": 4, "xp": 30}, "wallet": {"coins": 5}, "talents": {"strike": 2}}
    var b1: Dictionary = Profile.migrate(v1, data, "p").body
    check(b1.level == 4 and b1.xp == 30 and b1.talents == {"strike": 2} and Profile.check(b1) == "", "1 -> 3: level 4, 锋利 2 kept")
    var bad: Dictionary = Profile.migrate({"schema": 1, "talents": {"strike": 9}}, data, "p").body
    check(bad.talents.is_empty() and bad.talents_v1 == {"strike": 9}, "an invalid old talents table is kept aside, not used")
    # A damaged current-schema field is a damaged save.
    var d := fresh()
    d.gear.equipped.weapon = "edge"
    check(Profile.check(d) == "gear.equipped.weapon", "equipped but not owned: damaged")
    d = fresh()
    d.level = 0
    check(Profile.check(d) == "level", "level 0: damaged")

# ---- AC4: SAVE-01 for forging ----

func test_craft_faults():
    for fault in ["tmp_partial", "tmp_written", "backup_copied"]:
        var dir := fresh_dir("craft_" + fault)
        var f = BattleFlow.new({}, {}, ROOT.path_join("settings.cfg"), dir)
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
        # A new tap (new request) cannot forge it twice either.
        check(Progression.craft(again.body, "req-new", "edge", data).code == "owned", fault + ": second tap refused")

# ---- AC5: twenty retries in a row ----

func test_twenty_retries():
    var dir := fresh_dir("retries")
    var f = BattleFlow.new({}, {}, ROOT.path_join("settings.cfg"), dir)
    var rev: int = f.profile.rev
    var wins := 0
    var quits := 0
    for i in range(20):
        var purse := Progression.rank(f.profile, "purse")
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
            check(m.outcome == "defeat" and m.xp == 0, "retry %d: from pause, a defeat" % i)
        else:
            var r := play(f)
            check(r.outcome == "victory", "retry %d: 1-1 won (%s)" % [i, r.reason])
            wins += 1
            m = f.receipt
            var waves := int(f.sim.result().waves_cleared)
            check(m.coins == f.sim.kills * 2 + waves * (15 + 3 * purse) + 50, "retry %d: coins %d = kills, waves at 赏金 %d, win" % [i, m.coins, purse])
            # Opening the result again or the map does not book twice.
            f._open_result()
            f.open_map()
            f.back()
        rev += 1
        check(f.profile.rev == rev, "retry %d: one commit for the settlement (rev %d)" % [i, f.profile.rev])
        check(f.profile.ledger.filter(func(e): return e.run == run_id).size() == 1, "retry %d: booked once" % i)
        for d in m.drops:
            check(d.new == (not owned_before.has(d.gear) and m.drops.filter(func(x): return x.gear == d.gear).find(d) == 0),
                "retry %d: a drop is new exactly when it is the first copy" % i)
        if f.overlay != "result":
            # Retried from the pause panel: already in the next run.
            ledger_consistent(f.profile, "retry %d" % i)
            check(open(dir, false).body == f.profile, "retry %d: the file equals the live profile" % i)
            continue
        # Spend between runs like a player would.
        f.open_grow()
        if Progression.craft_block(f.profile, data, "plate").code == "":
            check(f.grow_craft("plate") == "craft", "retry %d: forge 重甲" % i)
            rev += 1
        if Progression.owns(f.profile, "edge") and f.profile.gear.equipped.weapon != "edge":
            f.grow_gear("edge")
            rev += 1
        if f.coins() >= Progression.talent_cost(f.profile, data, "purse") and Progression.talent_cost(f.profile, data, "purse") > 0:
            check(f.grow_rank("purse") == "rank", "retry %d: 赏金 rank" % i)
            rev += 1
        if f.xp_total() >= 100:
            check(f.grow_level_up() == "level", "retry %d: level up" % i)
            rev += 1
        ledger_consistent(f.profile, "retry %d" % i)
        check(open(dir, false).body == f.profile, "retry %d: the file equals the live profile" % i)
        f.back()
        f.retry()
    check(wins == 16 and quits == 4, "16 wins, 4 retries from pause")
    check(f.profile.ledger.size() == 20 and f.profile.settled.size() == 20, "20 receipts")
    var g = BattleFlow.new({}, {}, ROOT.path_join("settings.cfg"), dir)
    check(g.profile == f.profile and g.save_notice == "", "restart: the same profile")
    print("K06B_RETRIES runs=20 wins=%d coins=%d scrap=%d level=%d stock=%s purse=%d rev=%d" % [wins, g.coins(), g.scrap(),
        g.profile.level, g.profile.gear.stock, Progression.rank(g.profile, "purse"), g.profile.rev])

# ---- view and font ----

func test_view():
    var view = load("res://scenes/battle.tscn").instantiate()
    view.manual = true
    view.save_dir = ""
    root.add_child(view)
    var f = view.flow
    f.profile = Profile.normalize(rich(300, 30, 120))
    play(f)
    view.tick(1.0 / 60)
    await process_frame
    check(view.layer_log.size() == view.LAYERS.size(), "result with drops and 成长 drawn")
    f.open_grow()
    f.grow_craft("edge")
    view.tick(1.0 / 60)
    await process_frame
    check(view.layer_log.size() == view.LAYERS.size() and f.overlay == "grow", "growth screen drawn")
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
    for t in data.progression.talents:
        texts.append_array([t[1], t[2]])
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

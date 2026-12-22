extends SceneTree
# KES-C-34 headless tests: the talent tree (progression.json talent_tree, docs/03).
#  - AC1: three branches of six nodes (18), each node behind the one before it in its
#    branch; the tree screen shows them with their links, a dark node behind a dark node
#    cannot be lit (refused with the reason).
#  - AC2: lighting a node takes its tier's talent points; every node changes the real
#    BattleSim as talent_fx says; the three capstones each change how the squad fights
#    (scripted 1-1 runs on the KES-C-30 field gameplay, numbers printed for STATUS.md).
#  - AC3: too few points is refused with the reason and changes nothing; the reset takes
#    reset_coins and gives every point back; a commit stopped at each step, or a real child
#    process SIGKILLed while it keeps lighting and resetting (talent_writer.gd), opens as a
#    whole state before or after, never points or coins taken without the change.
#  - AC4: a schema 3 save (nine ranked talents bought with coins) migrates to the tree: no
#    node lit, every old rank back as a talent point, coins and the rest untouched, once
#    only (also when the migration commit itself is interrupted); the game opens and plays.
#   godot --headless --path game --script res://tests/talent_tree.gd
const BattleSim = preload("res://src/battle/battle_sim.gd")
const BattleFlow = preload("res://src/ui/battle_flow.gd")
const Content = preload("res://src/battle/battle_content.gd")
const Profile = preload("res://src/meta/profile.gd")
const Progression = preload("res://src/meta/progression.gd")
const SaveStore = preload("res://src/meta/save_store.gd")
const Finger = preload("res://tests/lib/scripted_finger.gd")
const LevelUp = preload("res://tests/lib/levelup.gd")
# One folder per run, so two runs on the same machine never share files.
var ROOT := "user://talent_test_%d" % OS.get_process_id()
const NEVER := 1000000
const BIG := 99999.0
const OLD := ["strike", "cast", "sunder", "vigor", "march", "rescue", "purse", "forge", "scout"]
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
    test_points()
    test_rules()
    test_reset()
    test_screen()
    test_node_effects()
    test_capstones()
    test_playstyles()
    test_migration()
    test_migration_file()
    test_faults()
    await test_view()
    test_kill()
    wipe(ROOT)
    print("TALENT_TREE failures=%d" % failures)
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

func body(level := 1, coins := 0) -> Dictionary:
    var b := Profile.fresh(data, cfg, "p-test")
    b.level = level
    b.wallet.coins = coins
    return b

func content() -> Dictionary:
    var c: Dictionary = Content.load_all().duplicate(true)
    for id in c.battle.units:
        c.battle.units[id].speed = 0
        c.battle.units[id].cd = 999
    return c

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
    s.up.on = false    # KES-C-32: talent mechanics only, no level-up pauses
    if not s.field.is_empty():
        # KES-C-30 field stages refill themselves; here only the enemies a test adds fight.
        s.field.initial = 0
        s.field.cap = 0
        s.field.erase("boss")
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

func lit(ids: Array) -> Dictionary:
    var out := {}
    for id in ids:
        out[id] = 1
    return out

# First full-damage (coef 1) hit with this tag from this hero, on a plain goblin.
func first_hit(opts: Dictionary, src: String, tag: String) -> int:
    var s = bare(opts)
    add(s, "goblin", s.center + Vector2(0, -150))
    for e in of(steps(s, 600), "damage"):
        if e.source_id == src and e.tag == tag and is_equal_approx(float(e.coef), 1.0):
            return int(e.amount)
    return -1

func rejected(r: Dictionary, before: Dictionary, code: String, what: String):
    check(not r.ok and r.code == code, "%s: refused with %s (got %s)" % [what, code, r.code])
    check(r.body == before, what + ": profile unchanged")

# Lights the given nodes in order on b (each must succeed).
func light(b: Dictionary, ids: Array) -> Dictionary:
    for id in ids:
        var r := Progression.unlock(b, "l-%s-%d" % [id, b.ops.size()], id, data)
        check(r.ok, "light %s (%s)" % [id, r.code])
        b = r.body
    return b

# ---- AC1: the tree ----

func test_data():
    var p: Dictionary = data.progression
    var brs := Progression.branches(data)
    check(brs.map(func(b): return b.id) == ["offense", "defense", "craft"] and brs.map(func(b): return b.name) == ["进攻", "守备", "技艺"],
        "three branches 进攻 / 守备 / 技艺")
    var all: Array = []
    for b in brs:
        check(b.nodes.size() == 6, "%s has six nodes" % b.id)
        all.append_array(b.nodes)
    var uniq := {}
    for id in all:
        uniq[id] = true
    check(all.size() == 18 and uniq.size() == 18 and Progression.talent_ids(data).size() == 18, "18 distinct nodes, each in one branch")
    check(Progression.talent_ids(data).all(func(id): return uniq.has(id) and p.talent_fx.has(id)), "every talent is a node with its effect")
    check(OLD.all(func(id): return uniq.has(id)), "the nine K06b talents are all in the tree")
    var t := Progression.talent_table(data)
    check(brs.map(func(b): return b.nodes[5]) == ["overkill", "thorns", "skirmish"] and t.overkill.capstone and t.thorns.capstone
        and t.skirmish.capstone and t.values().filter(func(x): return x.capstone).size() == 3, "the sixth node of each branch is its capstone")
    check(p.talent_tree.costs.map(func(x): return int(x)) == [1, 1, 1, 2, 2, 3] and t.strike.cost == 1 and t.haste.cost == 2
        and t.thorns.cost == 3, "tier costs 1 1 1 2 2 3")
    check(t.strike.prev == "" and t.cast.prev == "strike" and t.overkill.prev == "focus" and t.march.prev == "" and t.skirmish.prev == "swift",
        "each node needs the one before it in its branch")

func test_points():
    check(Progression.points_total(body(), data) == 1 and Progression.points_free(body(), data) == 1, "level 1: one point")
    check(Progression.points_total(body(5), data) == 5, "level 5: five points")
    check(Progression.points_total(body(20), data) == 20, "level 20: twenty points, the tree costs 30")
    var b := body(3)
    b.talent_refund = 4
    check(Progression.points_total(b, data) == 7, "migration refund adds to the level points")
    b = light(b, ["strike", "cast", "sunder", "haste"])
    check(Progression.points_spent(b, data) == 5 and Progression.points_free(b, data) == 2, "1 + 1 + 1 + 2 spent, 2 free")
    # A content update that made lit nodes dearer never shows negative points.
    var dear: Dictionary = data.duplicate(true)
    dear.progression.talent_tree.costs = [9, 9, 9, 9, 9, 9]
    check(Progression.points_free(b, dear) == 0, "never below zero")

func test_rules():
    var b := body(2)
    var snap: Dictionary = b.duplicate(true)
    rejected(Progression.unlock(b, "r1", "cast", data), snap, "prereq", "强攻 before 锋利")
    check(Progression.unlock(b, "r1", "cast", data).args == ["锋利"], "the reason names the node before it")
    rejected(Progression.unlock(b, "r2", "overkill", data), snap, "prereq", "a capstone straight away")
    rejected(Progression.unlock(b, "r3", "nope", data), snap, "unknown", "an unknown node")
    check(b.ops.is_empty(), "refusals leave no receipt")
    var r := Progression.unlock(b, "u1", "strike", data)
    check(r.ok and Progression.lit(r.body, "strike") and r.receipt.points == 1 and r.receipt.op == "unlock" and r.receipt.coins == 0
        and int(r.body.wallet.coins) == 0 and Progression.points_free(r.body, data) == 1, "锋利: one point, no coins")
    var again := Progression.unlock(r.body, "u1", "strike", data)
    check(again.ok and again.duplicate and again.body == r.body, "same request: the same receipt, nothing twice")
    rejected(Progression.unlock(r.body, "u2", "strike", data), r.body, "lit", "锋利 again")
    b = light(r.body, ["cast"])
    # AC3: 破盾 costs 1 with 0 free; 急袭 costs 2.
    rejected(Progression.unlock(b, "u3", "sunder", data), b, "points", "破盾 with no points")
    check(Progression.unlock(b, "u3", "sunder", data).args == [1, 0], "points reason: need 1, have 0")
    b.level = 4
    b = light(b, ["sunder"])
    rejected(Progression.unlock(b, "u4", "haste", data), b, "points", "急袭 with one point")
    check(Progression.unlock(b, "u4", "haste", data).args == [2, 1], "points reason: need 2, have 1")
    # Branches are independent: the first node of another branch is open.
    b = light(b, ["vigor"])
    check(Progression.talent_ranks(b, data) == {"strike": 1, "cast": 1, "sunder": 1, "vigor": 1} and Profile.check(b) == "", "four nodes lit, body valid")
    check(Progression.loadout(b, data).talents == {"strike": 1, "cast": 1, "sunder": 1, "vigor": 1}, "the next battle gets the lit nodes")

func test_reset():
    var b := body(4, 100)
    rejected(Progression.reset_talents(b, "z0", data), b, "nothing", "reset with nothing lit")
    b = light(b, ["strike", "cast", "vigor", "march"])
    var poor: Dictionary = b.duplicate(true)
    poor.wallet.coins = 59
    rejected(Progression.reset_talents(poor, "z1", data), poor, "coins", "reset with 59 coins")
    check(Progression.reset_talents(poor, "z1", data).args == [60, 59], "coins reason: need 60, have 59")
    var r := Progression.reset_talents(b, "z2", data)
    check(r.ok and r.body.talents.is_empty() and int(r.body.wallet.coins) == 40 and r.receipt.refund == 4 and r.receipt.coins == 60
        and Progression.points_free(r.body, data) == 4, "reset: 60 coins, all four points back")
    var again := Progression.reset_talents(r.body, "z2", data)
    check(again.ok and again.duplicate and int(again.body.wallet.coins) == 40, "same reset request: not charged twice")
    check(Progression.unlock(r.body, "z3", "strike", data).ok, "points spendable again after the reset")

# ---- AC1 / AC3 through the screens ----

func test_screen():
    var f = BattleFlow.new()
    f.profile = Profile.normalize(body(3, 10))
    f.quit()
    var L: Dictionary = f.ui.layout
    # KES-C-79: 回据点, the 天赋 tab (red dot: points to spend).
    check(f.overlay == "result" and f.press(f.result_buttons().home.get_center(), 0) == "home", "result: 回据点")
    check(f.home_model().tabs[1].key == "talent" and f.home_model().tabs[1].dot, "天赋 tab has the red dot (3 free points)")
    check(f.press(BattleFlow.rect(L.home_tabs.talent).get_center(), 0) == "tree" and f.overlay == "tree" and f.tree_focus == "",
        "tap 天赋: the tree opens")
    var m: Dictionary = f.tree_model()
    check(m.nodes.size() == 18 and m.heads.map(func(h): return h.name) == ["进攻", "守备", "技艺"] and m.free == 3 and m.info == "天赋点 3/3 · 等级 3 · 金币 10",
        "tree model: 18 nodes, 3 heads, free points")
    check(m.nodes[0].state == "open" and m.nodes[1].state == "locked" and m.nodes[1].status == "需先点亮上一格" and not m.nodes[1].prev_lit
        and m.nodes[5].capstone and m.nodes[0].status == "1 点", "node states: first open, the rest behind it, capstone marked")
    check(f.tree_ids() == Progression.branches(data)[0].nodes + Progression.branches(data)[1].nodes + Progression.branches(data)[2].nodes,
        "layout order: branch by branch")
    check(not m.can_light and f.press(f.layout("tree_light").get_center(), 0) == "blocked", "点亮 with nothing picked does nothing")
    var rev: int = f.profile.rev
    var before: Dictionary = f.profile.duplicate(true)
    # A tap picks a node (its description and price); 点亮 lights it if the rules allow.
    check(f.press(BattleFlow.rect(L.tree_nodes[1]).get_center(), 0) == "focus" and f.tree_focus == "cast" and not f.tree_model().can_light,
        "tap 强攻: picked, not lightable yet")
    check(f.press(f.layout("tree_light").get_center(), 0) == "rejected" and f.grow_notice == "需先点亮锋利" and not f.grow_notice_ok,
        "点亮 强攻 first: %s" % f.grow_notice)
    check(f.profile == before and f.profile.rev == rev, "refusal: nothing written")
    check(f.press(BattleFlow.rect(L.tree_nodes[0]).get_center(), 0) == "focus" and f.tree_model().can_light and f.tree_model().light_cost == 1
        and f.tree_model().detail == "锋利：普攻伤害 +10%", "tap 锋利: picked, 点亮 1")
    check(f.press(f.layout("tree_light").get_center(), 0) == "unlock" and Progression.lit(f.profile, "strike")
        and f.grow_notice == "已点亮锋利，天赋点 -1，下一局生效", "点亮 锋利: lit (%s)" % f.grow_notice)
    check(f.tree_tap("cast") == "unlock", "then 强攻")
    check(f.tree_tap("sunder") == "unlock" and Progression.points_free(f.profile, data) == 0, "then 破盾: no points left")
    f.press(BattleFlow.rect(L.tree_nodes[6]).get_center(), 0)
    check(f.press(f.layout("tree_light").get_center(), 0) == "rejected" and f.grow_notice == "天赋点不足：需要 1，现有 0",
        "强健 with no points: %s" % f.grow_notice)
    check(f.press(BattleFlow.rect(L.tree_nodes[0]).get_center(), 0) == "focus" and f.grow_notice == "" and not f.tree_model().can_light,
        "tap a lit node: only its description")
    m = f.tree_model()
    check(m.nodes[2].lit and m.nodes[3].state == "short" and m.heads[0].lit == 3 and not m.can_reset, "lit nodes, 急袭 short of points, reset needs coins")
    # 重置 is red: it asks first (L3), 取消 keeps everything.
    check(f.press(f.layout("page_side").get_center(), 0) == "ask_reset" and f.overlay == "tree_reset", "重置 asks first")
    check(f.tree_model().reset_note == "返还 3 天赋点，花 60 金币", "the popup says what it gives back and costs: %s" % f.tree_model().reset_note)
    check(f.press(BattleFlow.rect(L.confirm_buttons.no).get_center(), 0) == "cancel" and f.overlay == "tree" and Progression.lit(f.profile, "strike"), "取消")
    f.press(f.layout("page_side").get_center(), 0)
    check(f.press(BattleFlow.rect(L.confirm_buttons.yes).get_center(), 0) == "rejected" and f.overlay == "tree"
        and f.grow_notice == "金币不足：需要 60，现有 10", "reset refused: %s" % f.grow_notice)
    f.profile.wallet.coins = 70
    f.press(f.layout("page_side").get_center(), 0)
    check(f.back() == "cancel" and f.overlay == "tree", "device back closes the popup")
    f.press(f.layout("page_side").get_center(), 0)
    check(f.press(BattleFlow.rect(L.confirm_buttons.yes).get_center(), 0) == "reset" and f.profile.talents.is_empty() and f.coins() == 10
        and f.grow_notice == "天赋已重置，返还 3 天赋点，金币 -60", "reset: %s" % f.grow_notice)
    check(f.press(Vector2(700, 1270), 0) == "blocked", "a miss on the tree is swallowed")
    check(f.press(f.layout("page_back").get_center(), 0) == "back" and f.overlay == "home", "返回: home")
    f.open_tree()
    check(f.back() == "back" and f.overlay == "home", "device back goes up one layer")
    f.open_tree()
    f.tree_tap("vigor")
    f.back()
    f.retry()
    # KES-C-61: level 3 adds 2 x 3% max HP first: 160 x 1.06 x 1.10 = 186.6.
    check(f.sim.opts.level == 3 and f.sim.max_hp == 187 and f.sim.mods.talents == {"vigor": 1},
        "the next battle has 强健 lit (Bruno alone, level 3: 160 x 1.06 +10%%) %d" % f.sim.max_hp)

# ---- AC2: each node in a real battle ----

func test_node_effects():
    var t := func(id: String) -> Dictionary: return {"talents": {id: 1}}
    var base := BattleSim.new(data, "pine_01", {"team": {"lead": "bruno", "aids": ["nick", null]}})
    check(first_hit({}, "bruno", "normal") == 24 and first_hit(t.call("strike"), "bruno", "normal") == 26, "锋利: Bruno 24 -> 26")
    check(first_hit({"talents": {"strike": 1}, "gear": ["edge"]}, "bruno", "normal") == 30, "锋利 + 锋刃: 24 x 1.25 = 30")
    check(first_hit(t.call("cast"), "bruno", "shield_out") == 31, "强攻: boomerang 28 -> 31")
    var s = BattleSim.new(data, "pine_01", {"team": {"lead": "bruno", "aids": ["nick", null]}, "talents": {"sunder": 1}})
    check(s.break_ticks - base.break_ticks == s.ticks(0.8), "破盾: break +0.8 s")
    s = BattleSim.new(data, "pine_01", t.call("haste"))
    check(is_equal_approx(float(s.mods.interval_mult), 0.9), "急袭: interval x0.9")
    s = BattleSim.new(data, "pine_01", {"talents": {"haste": 1}, "gear": ["coil"]})
    check(is_equal_approx(float(s.mods.interval_mult) * float(s.hmod("bruno", "interval_mult", 1.0)), 0.9 * 0.92),
        "急袭 and 线圈 multiply (KES-C-60: 线圈 on the lead Bruno, who casts no chain)")
    var hs = bare(t.call("haste"))
    add(hs, "goblin", hs.center + Vector2(0, -150))
    var cd := -1
    for i in range(300):
        hs.step()
        if not of(hs.drain_events(), "attack_start", "hero", "bruno").is_empty():
            cd = int(hero(hs, "bruno").cd)
            break
    check(cd == hs.ticks(0.55 * 0.9 * hs.pace_of("hero_cd")), "急袭: Bruno's attack cooldown %d ticks" % cd)
    s = BattleSim.new(data, "pine_01", t.call("focus"))
    check(s.lead_cd_full() == s.ticks(float(data.battle.leader_cd) * 0.88 * s.pace_of("lead_cd")), "凝神: lead cooldown x0.88")
    s = BattleSim.new(data, "pine_01", t.call("vigor"))
    # KES-C-59: HP talents are a share of each hero's own bar (160 / 100 / 95).
    check([hero(s, "bruno").max_hp, hero(s, "penny").max_hp, hero(s, "nick").max_hp] == [176, 110, 105] and s.team_hp == 391,
        "强健: each hero +10% (176 / 110 / 105)")
    s = BattleSim.new(data, "pine_01", {"talents": {"vigor": 1, "hardy": 1}})
    check([hero(s, "bruno").max_hp, hero(s, "penny").max_hp, hero(s, "nick").max_hp] == [200, 125, 119], "强健 + 坚韧: each hero +25%")
    s = BattleSim.new(content(), "pine_01", t.call("rescue"))
    for h in s.heroes:
        h.hp = 50
    var heals := kill_waves(s)
    check(heals.size() == s.waves.size() - 1 and heals.all(func(e): return e.amount == 10 + 6 + 6),
        "救援: 6% of each hero's max (10 + 6 + 6) after every wave but the last")
    s = bare(t.call("bulwark"))
    check(s.heroes.all(func(h): return h.shield == 12), "坚盾: 12 shield on each hero at the start")
    var g := add(s, "goblin", s.center + Vector2(0, -60))
    var br := hero(s, "bruno")
    s._strike(g, {"attack_id": "a1", "damage": 20}, [br])
    check(br.shield == 0 and br.hp == 160 - 8 and hero(s, "penny").shield == 12, "坚盾 soaks the first 12 of the hero hit")
    s = bare(t.call("tough"))
    g = add(s, "goblin", s.center + Vector2(0, -60))
    br = hero(s, "bruno")
    s._strike(g, {"attack_id": "a1", "damage": 20}, [br])
    check(br.hp == 160 - 18, "硬朗: 20 -> 18")
    s = BattleSim.new(data, "pine_01", t.call("march"))
    check(is_equal_approx(float(hero(s, "penny").stats.speed), 370 * 1.08), "行军: Penny speed x1.08")
    s = BattleSim.new(data, "pine_01", t.call("scout"))
    check(float(s.cfg.radius) == 172 and float(data.follow.radius) == 160, "探路: radius 172, shared content untouched")
    s = BattleSim.new(content(), "pine_01", t.call("purse"))
    kill_waves(s)
    check(s.ledger.get("wave:0", 0) == 21, "赏金: 15 + 6 a wave")
    var b := body()
    b.talents = {"forge": 1}
    b.gear.stock = {"edge": [2, 0, 0, 0, 0]}
    check(Progression.salvage_value(b, data, 0) == 8 and Progression.dismantle(b, "f1", "edge", 0, data).receipt.gain == 8,
        "精炼: dismantling a white copy gives 6 + 2 scrap (KES-C-33: no automatic dismantling)")
    s = BattleSim.new(data, "pine_01", t.call("swift"))
    check(is_equal_approx(float(s.cfg.anchor_speed), float(data.follow.anchor_speed) * 1.12), "疾驰: rally point speed x1.12")

func kill_waves(s) -> Array:
    var heals: Array = []
    s.up.on = false    # KES-C-32: no level-ups (their heals would mix into the rescue check)
    for w in s.waves:
        w.at_tick = 0
    # KES-C-30 field stages: the waves are kill milestones and the field refills every
    # respawn_sec, so it takes a while to fell enough enemies.
    for i in range(20000):
        for m in s.mobs:
            m.hp = 0
        s.step()
        heals.append_array(of(s.drain_events(), "heal"))
        if s.outcome != "":
            break
    return heals

func test_capstones():
    # 殉爆: a fallen enemy blasts 24 within 150 next tick; what that fells blasts in turn.
    for on in [false, true]:
        var s = bare({"talents": {"overkill": 1}} if on else {})
        var p: Vector2 = s.center + Vector2(0, -600)
        var a := add(s, "goblin", p, 0)
        var b := add(s, "goblin", p + Vector2(70, 0), 20)
        var c := add(s, "goblin", p + Vector2(140, 0), 20)
        var d := add(s, "goblin", p + Vector2(320, 0), 20)
        var ev := steps(s, 6)
        var blasts := of(ev, "blast", "kind", "overkill")
        if on:
            check(s.find_mob(b.id) == null and s.find_mob(c.id) == null and s.find_mob(d.id) != null and d.hp == 20,
                "殉爆: the blast chain fells the two in reach, not the far one")
            check(blasts.size() == 3 and of(ev, "damage", "tag", "overkill").all(func(e): return e.amount == 24), "殉爆: three blasts of 24")
        else:
            check(blasts.is_empty() and s.find_mob(b.id) != null and b.hp == 20, "without 殉爆 nothing blasts")
    # 反震: the attacker takes 3x the hit, applied with the tick's hits, once per attack.
    var s = bare({"talents": {"thorns": 1}})
    var g := add(s, "goblin", s.center + Vector2(0, -60))
    var br := hero(s, "bruno")
    s._strike(g, {"attack_id": "t1", "damage": 10}, [br])
    s._strike(g, {"attack_id": "t1", "damage": 10}, [br])
    var ev := steps(s, 1)
    var back := of(ev, "damage", "tag", "thorns")
    check(br.hp == 150 and back.size() == 1 and back[0].amount == 30 and back[0].target == g.id and of(ev, "thorns").size() == 1,
        "反震: hit 10, the goblin takes 30 once")
    # KES-C-59: one attack on two heroes: each hero hit sends its own 3x back.
    g.hp = 99999.0
    s._strike(g, {"attack_id": "t4", "damage": 10}, [br, hero(s, "penny")])
    check(of(steps(s, 1), "damage", "tag", "thorns").size() == 2, "反震: two heroes hit, two hits back")
    s = bare({"talents": {"thorns": 1, "tough": 1}})
    g = add(s, "goblin", s.center + Vector2(0, -60))
    br = hero(s, "bruno")
    s._resolve(g, {"attack_id": "t2", "damage": 10}, [])
    s._strike(g, {"attack_id": "t3", "damage": 20}, [br])
    back = of(steps(s, 1), "damage", "tag", "thorns")
    check(back.size() == 1 and back[0].amount == 54 and br.hp == 160 - 18, "反震 after 硬朗: 18 taken, 54 back; a dodged attack sends nothing")
    # 游击: attack interval x0.7 while the rally point travels, x1.2 while it stands.
    for on in [false, true]:
        s = bare({"talents": {"skirmish": 1}} if on else {})
        add(s, "goblin", s.center + Vector2(0, -600))    # keeps the battle running
        check(s.skirmish_mult() == (1.2 if on else 1.0), "游击 %s: standing x%.1f" % [on, s.skirmish_mult()])
        s.set_goal(s.center + Vector2(200, 0))
        s.step()
        check(s.rally_moving() and is_equal_approx(s.skirmish_mult(), 0.7 if on else 1.0), "游击 %s: travelling" % on)
        s.release()
        s.step()
        check(not s.rally_moving(), "released: standing")
        # A slow drag keeps the point on the finger; it still counts as travelling.
        for i in range(5):
            s.set_goal(s.center + Vector2(3, 0))
            s.step()
            check(s.rally_moving() and s.center == s.goal, "slow drag %d: travelling" % i)
    var pc: float = s.pace_of("hero_cd")   # KES-C-45 field pace on the normal attack
    check(attack_cd({"talents": {"skirmish": 1}}, true) == s.ticks(0.55 * 0.7 * pc) and attack_cd({"talents": {"skirmish": 1}}, false) == s.ticks(0.55 * 1.2 * pc)
        and attack_cd({}, true) == s.ticks(0.55 * pc), "游击: Bruno's cooldown 23 moving, 40 standing, 33 without")

# Bruno's cooldown at his first attack on a goblin in the middle of the squad, the finger
# either swinging the rally point left and right or never touching.
func attack_cd(opts: Dictionary, moving: bool) -> int:
    var s = bare(opts)
    var c: Vector2 = s.center
    add(s, "goblin", c + Vector2(0, -40))
    for i in range(300):
        if moving:
            s.set_goal(c + Vector2(60 if (i / 10) % 2 == 0 else -60, 0))
        s.step()
        if not of(s.drain_events(), "attack_start", "hero", "bruno").is_empty():
            return int(hero(s, "bruno").cd)
    return -1

# Scripted 1-1 (KES-C-30 field: static enemies, the circle is the attack range) at level 20
# with one full branch (10 points). "hunt" is tests/lib/scripted_finger.gd: dodge red
# telegraphs, walk at the nearest enemy; "park" walks there the same way but holds the
# rally point still for 1.5 s out of every 2 s, so the squad fights mostly standing.
# KES-C-45: the kill goal is lifted and every run lasts WINDOW ticks, so the attack rate is
# measured over the same time (1-1's 30-kill goal ends a run in under 20 s).
const WINDOW := 2400
func scripted(talents: Dictionary, finger: String) -> Dictionary:
    var c: Dictionary = data.duplicate(true)
    var st: Dictionary = Content.find_stage(c.battle, "pine_01")
    st.goal.kills = 100000
    st.limit = 100000
    st.field.get("scale", {}).erase("hp")   # KES-C-47's lighter 1-1 enemies are for Bruno alone; this measures the full team
    var s = BattleSim.new(c, "pine_01", {"talents": talents, "level": 20, "upgrades": false})   # KES-C-32: talents alone
    var out := {"normal": 0, "overkill": 0, "thorns": 0, "blasts": 0}
    while s.outcome == "" and s.tick_count < WINDOW:
        if s.choice_pending:
            s.choose("rush")
        if finger == "hunt" or s.tick_count % 120 < 30:
            Finger.active(s)
        else:
            s.release()
        s.step()
        for e in s.drain_events():
            if e.type == "attack_start":
                out.normal += 1
            elif e.type == "damage" and (e.tag == "overkill" or e.tag == "thorns"):
                out[e.tag] += int(e.amount)
            elif e.type == "blast" and e.kind == "overkill":
                out.blasts += 1
    var r: Dictionary = s.result()
    out.merge({"outcome": r.outcome, "time": snappedf(r.time, 0.01), "hp": r.hp, "kills": r.kills})
    return out

func test_playstyles():
    var brs := Progression.branches(data)
    var line := ""
    var res := {}
    for finger in ["hunt", "park"]:
        res[finger] = {"none": scripted({}, finger), "skirmish": scripted({"skirmish": 1}, finger)}
        for b in brs:
            res[finger][b.id] = scripted(lit(b.nodes), finger)
        for k in res[finger]:
            line += " %s/%s=%s" % [k, finger, res[finger][k]]
    print("TALENT_PLAYSTYLE" + line)
    check(res.hunt.offense.blasts > 0 and res.hunt.offense.overkill > 0, "进攻 capstone: fallen enemies blast (%d blasts, %d damage)" % [res.hunt.offense.blasts, res.hunt.offense.overkill])
    check(res.hunt.defense.thorns > 0, "守备 capstone: the enemies that hit the squad take damage back (%d)" % res.hunt.defense.thorns)
    # 游击 alone (no other node): attacks a second against no talent, moving vs parked.
    var rate := func(r: Dictionary) -> float: return float(r.normal) / maxf(0.01, float(r.time))
    var gain_hunt: float = rate.call(res.hunt.skirmish) / rate.call(res.hunt.none)
    var gain_park: float = rate.call(res.park.skirmish) / rate.call(res.park.none)
    check(gain_hunt > 1.0 and gain_hunt > gain_park, "技艺 capstone pays on the move: attack rate x%.2f moving, x%.2f parked" % [gain_hunt, gain_park])
    print("TALENT_SKIRMISH rate_gain hunt=%.2f park=%.2f" % [gain_hunt, gain_park])
    check(res.hunt.none.overkill == 0 and res.hunt.none.thorns == 0, "no capstone, no capstone damage")

# ---- AC4: migrating a schema 3 save ----

func v3_body(talents) -> Dictionary:
    return {"schema": 3, "rev": 7, "content": "1.0.0", "profile_id": "p-v3", "team": {"lead": "bruno", "aids": ["penny", "nick"]},
        "level": 4, "xp": 40, "wallet": {"coins": 123, "scrap": 6}, "heroes": {"owned": {"bruno": {"stars": 1}, "penny": {"stars": 1}, "nick": {"stars": 1}}, "loans": {}},
        "gear": {"owned": ["twin"], "equipped": {"weapon": "", "armor": "", "badge": "twin"}}, "talents": talents,
        "stages": {"pine_01": {"stars": {"clear": true, "hp": false, "time": false}, "first": true}}, "settled": ["run-1"],
        "ledger": [], "ops": [{"req": "old-1", "op": "rank_up", "talent": "strike", "rank": 1, "coins": 60, "scrap": 0, "xp": 0}]}

func test_migration():
    var m := Profile.migrate(v3_body({"strike": 3, "purse": 2, "forge": 1}), data, "p-new")
    var b: Dictionary = m.body
    check(m.ok and m.from == 3 and b.schema == Profile.SCHEMA and b.schema == 7, "3 -> 4 -> 5 -> 6 -> 7 (KES-C-33 gear stock after the tree, KES-C-47 slots, KES-C-60 worn gear)")
    check(b.talents.is_empty() and b.talent_refund == 6 and b.talents_v3 == {"strike": 3, "purse": 2, "forge": 1}, "six ranks back as six points, no node lit")
    check(b.wallet == {"coins": 123, "scrap": 6} and b.level == 4 and b.xp == 40 and b.gear.worn.bruno.badge == {"id": "twin", "q": 0} and b.ops.size() == 1
        and b.rev == 7, "coins, level, gear and receipts as they were")
    check(Profile.check(b) == "" and Progression.points_total(b, data) == 4 + 6, "valid; level 4 gives 4 points, plus 6")
    var odd: Dictionary = Profile.migrate(v3_body({"strike": 2, "ghost": 3, "cast": 7, "march": "x", "scout": 1.5}), data, "p").body
    check(odd.talent_refund == 2 and odd.talents.is_empty() and odd.talents_v3.has("ghost") and Profile.check(odd) == "",
        "only whole ranks of known talents come back: 2")
    # K07b fields (recruitment tickets in the wallet, the tavern section) ride along untouched.
    var v3t := v3_body({"strike": 1})
    v3t.wallet.blue = 17
    v3t.tavern = {"pity": {}, "universal": {}, "orders": [], "placed": []}
    var bt: Dictionary = Profile.migrate(v3t, data, "p").body
    check(bt.wallet.blue == 17 and bt.tavern == v3t.tavern and bt.talent_refund == 1, "3 -> 4 keeps the tickets and the tavern section")
    var none: Dictionary = Profile.migrate(v3_body({}), data, "p").body
    check(none.talent_refund == 0 and not none.has("talents_v3"), "nothing lit: nothing back")
    # A lit node on schema 4 is 0 or 1; a rank 3 left on a schema 4 body is damage.
    var d := Profile.fresh(data, cfg, "p")
    d.talents = {"strike": 3}
    check(Profile.check(d) == "talents.strike", "schema 4 node above 1: damaged")
    d = Profile.fresh(data, cfg, "p")
    d.talent_refund = -1
    check(Profile.check(d) == "talent_refund", "negative refund: damaged")

func write_v3(dir: String, talents: Dictionary):
    var store = SaveStore.new(dir)
    var f := FileAccess.open(store.main_path(), FileAccess.WRITE)
    f.store_string(store.encode(v3_body(talents)))
    f.close()

func test_migration_file():
    var dir := fresh_dir("v3")
    write_v3(dir, {"strike": 3, "cast": 3, "vigor": 3, "purse": 3})
    var f = BattleFlow.new({}, {}, ROOT.path_join("settings.cfg"), dir)
    check(f.save_notice == "" and f.profile.schema == Profile.SCHEMA and f.profile.talent_refund == 12 and f.profile.talents.is_empty() and f.coins() == 123,
        "a schema 3 file opens migrated: 12 points back, coins kept")
    check(FileAccess.file_exists(dir.path_join("profile.schema3")), "the old file is kept once")
    check(Progression.points_free(f.profile, data) == 16, "level 4 + 12 = 16 free points")
    var g = BattleFlow.new({}, {}, ROOT.path_join("settings.cfg"), dir)
    check(g.profile.talent_refund == 12 and g.profile == f.profile, "reopened: refunded once, not twice")
    # The game plays on: light a branch, win 1-1, the profile saved.
    g.quit()
    g.open_home()
    g.open_tree()
    for id in Progression.branches(data)[0].nodes:
        check(g.tree_tap(id) == "unlock", "migrated profile: light " + id)
    check(Progression.points_free(g.profile, data) == 6 and open(dir, false).body == g.profile, "10 points spent and saved")
    g.back()
    g.retry()
    for i in range(int(g.sim.limit_ticks) + 10):
        LevelUp.flow(g)    # KES-C-32: take a card on each level-up
        Finger.active(g.sim)
        g.step()
        if g.overlay == "result":
            break
    check(g.overlay == "result" and g.result_model().outcome == "victory" and not g.sim.mods.kill_blast.is_empty(), "1-1 played and won with 殉爆 lit")
    # The migration commit itself stopped half way: opening again still refunds once.
    for fault in ["tmp_partial", "tmp_written", "backup_copied"]:
        var d2 := fresh_dir("v3_" + fault)
        write_v3(d2, {"strike": 2})
        var st := SaveStore.new(d2)
        st.fault = fault
        st.open_profile(data, BattleFlow.new_id.bind("p"))
        var o := open(d2)
        check(o.notice == "" and o.body.schema == Profile.SCHEMA and o.body.talent_refund == 2 and o.body.talents.is_empty(),
            "%s during the migration: opens migrated once (%s, refund %s)" % [fault, o.notice, o.body.get("talent_refund")])
        check(open(d2).body.talent_refund == 2, fault + ": and again")

# ---- AC3: interrupted commits ----

func test_faults():
    for op in ["unlock", "reset"]:
        for fault in ["tmp_partial", "tmp_written", "backup_copied"]:
            var dir := fresh_dir("%s_%s" % [op, fault])
            var f = BattleFlow.new({}, {}, ROOT.path_join("settings.cfg"), dir)
            var start := body(3, 80)
            if op == "reset":
                start = light(start, ["strike", "cast"])
            f.profile = Profile.normalize(start)
            f.save()
            var before: Dictionary = f.profile.duplicate(true)
            var req: String = "req-%s-%s" % [op, fault]
            var r := Progression.unlock(f.profile, req, "vigor", data) if op == "unlock" else Progression.reset_talents(f.profile, req, data)
            check(r.ok, "%s/%s: accepted" % [op, fault])
            f.store.fault = fault
            check(not f.store.commit(r.body).ok, "%s/%s: commit interrupted" % [op, fault])
            var after: Dictionary = r.body.duplicate(true)
            after.rev = before.rev + 1
            var o := open(dir)
            var b: Dictionary = o.body
            check(o.notice == "" and b == (before if fault == "tmp_partial" else Profile.normalize(after)),
                "%s/%s: opens as the state %s" % [op, fault, "before" if fault == "tmp_partial" else "after"])
            var spent := Progression.points_spent(b, data)
            check(spent + Progression.points_free(b, data) == 3, "%s/%s: points add up (%d spent)" % [op, fault, spent])
            if op == "reset":
                check((int(b.wallet.coins) == 20) == b.talents.is_empty(), "%s/%s: 60 coins taken exactly when the tree is dark" % [op, fault])
            # Restart and send the same request again: applied once.
            var again := Progression.unlock(b, req, "vigor", data) if op == "unlock" else Progression.reset_talents(b, req, data)
            check(again.ok and again.duplicate == (fault != "tmp_partial"), "%s/%s: replay" % [op, fault])
            var e: Dictionary = again.body
            if op == "unlock":
                check(Progression.lit(e, "vigor") and Progression.points_free(e, data) == 2 and e.ops.size() == 1, "%s/%s: lit once" % [op, fault])
            else:
                check(e.talents.is_empty() and int(e.wallet.coins) == 20 and Progression.points_free(e, data) == 3, "%s/%s: reset once" % [op, fault])

# ---- view ----

func test_view():
    var view = load("res://scenes/battle.tscn").instantiate()
    view.manual = true
    view.save_dir = ""
    root.add_child(view)
    var f = view.flow
    f.profile = Profile.normalize(body(20, 300))
    f.quit()
    f.open_home()
    view.tick(1.0 / 60)
    await process_frame
    check(view.layer_log.size() == view.LAYERS.size() and f.overlay == "home", "home with the talent dot drawn")
    f.open_tree("craft")
    for id in Progression.branches(data)[2].nodes:
        f.tree_tap(id)
    f.tree_tap("vigor")
    view.tick(1.0 / 60)
    await process_frame
    check(view.layer_log.size() == view.LAYERS.size() and f.overlay == "tree" and f.tree_model().heads[2].lit == 6, "tree drawn with a full branch")
    f.ask_tree_reset()
    view.tick(1.0 / 60)
    await process_frame
    check(view.layer_log.size() == view.LAYERS.size() and f.overlay == "tree_reset", "reset popup drawn")
    f.back()
    # Skirmish in battle: the outer ring follows the rally point state.
    f.back()
    f.retry()
    f.sim.set_goal(f.sim.center + Vector2(0, -200))
    view.tick(1.0 / 60)
    await process_frame
    check(view.layer_log.size() == view.LAYERS.size() and f.sim.rally_moving() and not f.sim.mods.moving.is_empty(), "battle drawn with 游击 on the move")
    root.remove_child(view)
    view.free()

# ---- AC3: real forced exits ----

# A child Godot keeps lighting and resetting in fresh sub-folders and is SIGKILLed at a
# random moment, six times. Every folder must open as no profile, the seeded one (level 3,
# 60 coins), 锋利 lit (60 coins, 1 point spent) or reset (0 coins, dark, 1 point free).
func test_kill():
    var dir := fresh_dir("kill")
    var exe := OS.get_executable_path()
    var proj := ProjectSettings.globalize_path("res://")
    var rng := RandomNumberGenerator.new()
    rng.seed = 34
    var seen := {"none": 0, "seeded": 0, "lit": 0, "reset": 0}
    for i in range(6):
        var sub := dir.path_join("k%d" % i)
        DirAccess.make_dir_recursive_absolute(sub)
        var pid := OS.create_process(exe, ["--headless", "--path", proj, "--script", "res://tests/talent_writer.gd", "--",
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
            match int(b.rev):
                0:
                    check(int(b.wallet.coins) == 0 and b.talents.is_empty(), "kill %d/%s: nothing committed yet" % [i, d])
                1:
                    state = "seeded"
                    check(int(b.wallet.coins) == 60 and b.talents.is_empty() and b.ops.is_empty(), "kill %d/%s: seeded" % [i, d])
                2:
                    state = "lit"
                    check(int(b.wallet.coins) == 60 and b.talents == {"strike": 1} and b.ops.size() == 1
                        and Progression.points_free(b, data) == 2, "kill %d/%s: 锋利 lit, 1 point paid" % [i, d])
                3:
                    state = "reset"
                    check(int(b.wallet.coins) == 0 and b.talents.is_empty() and b.ops.size() == 2
                        and Progression.points_free(b, data) == 3, "kill %d/%s: reset once, 60 coins paid" % [i, d])
                _:
                    check(false, "kill %d/%s: unexpected rev %d" % [i, d, b.rev])
            seen[state] += 1
    check(seen.reset >= 6, "every writer reset at least once: %s" % [seen])
    print("TALENT_KILL kills=6 folders=%s tmp_left_at_kill=%d" % [seen, kills_mid_commit])

extends SceneTree
# KES-C-77 headless tests: the talent tree, plan A 三翼星盘 (KES-C-73 design, progression.json
# talent_tree, docs/03). Replaces the KES-C-34 three-branch tests.
#  - AC1: 25 cells (the root 远征旗 and 24 nodes in three wings plus three link nodes), a node
#    behind a dark cell cannot be lit, stat nodes take ranks, link nodes join two wings, each
#    wing's capstones are a pair (one lit locks the other until the reset).
#  - AC2: every state of the KES-C-73 state table on the screen model (lit full, lit with a
#    rank to add, lit but short of points for the next rank, open, linked but short, not
#    linked, pair locked), points spent / total; a tap only selects, the button acts.
#  - AC3: every node changes the real BattleSim (the stat nodes per rank, the mechanics, links
#    and capstones each in a scene built for it); the three build examples of the design can be
#    lit in the order written and play the five stages (numbers printed for docs/plans/C-77.md).
#  - AC4: a schema 7 save (the KES-C-34 tree) migrates: nothing lit, every point back, one free
#    reset, coins and the rest untouched, once only (also when the migration commit is
#    interrupted); the redo banner shows once; a commit stopped at each step, or a real child
#    process SIGKILLed while it keeps lighting and resetting (talent_writer.gd), opens whole.
#   godot --headless --path game --script res://tests/talent_tree.gd
const Unlocks = preload("res://src/meta/unlocks.gd")
const BattleSim = preload("res://src/battle/battle_sim.gd")
const BattleFlow = preload("res://src/ui/battle_flow.gd")
const Content = preload("res://src/battle/battle_content.gd")
const EnemyRows = preload("res://tests/lib/enemy_rows.gd")
const Profile = preload("res://src/meta/profile.gd")
const Progression = preload("res://src/meta/progression.gd")
const SaveStore = preload("res://src/meta/save_store.gd")
const Upgrades = preload("res://src/battle/upgrades.gd")
const Finger = preload("res://tests/lib/scripted_finger.gd")
const LevelUp = preload("res://tests/lib/levelup.gd")
const Play = preload("res://tests/lib/c39_play.gd")
# One folder per run, so two runs on the same machine never share files.
var ROOT := "user://talent_test_%d" % OS.get_process_id()
const NEVER := 1000000
const BIG := 99999.0
const STAGES := ["pine_01", "pine_02", "pine_03", "pine_04", "pine_05"]
# The three build examples of KES-C-73 section 6, in the order written (a node twice is two ranks).
const BUILDS := {
    "overkill": ["strike", "strike", "strike", "cast", "cast", "relay", "overkill", "chase", "march", "march", "march",
        "purse", "scholar", "haste", "haste"],
    "thorns": ["vigor", "vigor", "vigor", "tough", "tough", "ward", "thorns", "bulwark", "bulwark", "bash", "strike",
        "strike", "strike", "rescue", "march"],
    "ambush": ["march", "march", "scout", "scout", "powder", "ambush", "strike", "haste", "haste", "sunder", "execute",
        "rescue", "vigor"],
}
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
    test_data()
    test_points()
    test_rules()
    test_reset()
    test_states()
    test_screen()
    test_stats()
    test_mechanics()
    test_capstones()
    test_builds()
    test_migration()
    test_migration_file()
    test_faults()
    await test_view()
    await test_probe()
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
        EnemyRows.set_cd(c, id, 999)           # KES-C-97: the units' skill rows
        c.battle.units[id].erase("basic")      # KES-C-90: no normal attacks either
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

# Gives the nodes one rank each, in order (a node twice: two ranks); each must succeed.
func light(b: Dictionary, ids: Array) -> Dictionary:
    for id in ids:
        var r := Progression.unlock(b, "l-%s-%d" % [id, b.ops.size()], id, data)
        check(r.ok, "light %s (%s %s)" % [id, r.code, r.args])
        b = r.body
    return b

# A hit request as the sim builds it, applied at once; returns the applied record.
func hit_now(s, src: String, m: Dictionary, tag: String, base: float, from: Vector2, lead: bool, kind: String, root := -1) -> Dictionary:
    var h: Dictionary = s._hit(root if root >= 0 else s._root(), src, m, tag, base, from, lead, kind)
    var out: Array = s._apply([h])
    return out[0] if not out.is_empty() else {}

# ---- AC1: the tree ----

func test_data():
    var p: Dictionary = data.progression
    var t := Progression.talent_table(data)
    var root := Progression.root_id(data)
    check(t.size() == 25 and root == "banner" and t[root].kind == "root" and t[root].name == "远征旗", "25 cells: the root 远征旗 and 24 nodes")
    var kinds := {}
    for id in t:
        kinds[t[id].kind] = int(kinds.get(t[id].kind, 0)) + 1
    check(kinds == {"root": 1, "stat": 9, "mech": 6, "cap": 6, "link": 3}, "9 stat, 6 mechanic, 6 capstone, 3 link nodes: %s" % kinds)
    check(kinds.mech + kinds.cap + kinds.link == 15, "15 of 25 cells change how the squad plays")
    var ws := Progression.wings(data)
    check(ws.map(func(w): return w.id) == ["offense", "defense", "mobility"] and ws.map(func(w): return w.name) == ["进攻", "守备", "机动"]
        and ws.all(func(w): return w.nodes.size() == 7), "three wings of seven nodes: 进攻 / 守备 / 机动")
    var total := 0
    var most := 0
    for id in Progression.talent_ids(data):
        total += int(t[id].ranks) * int(t[id].cost)
        check(p.talent_fx.has(id), "%s has its effect" % id)
    check(total == 57, "the whole tree costs 57 points (%d)" % total)
    check(p.talent_tree.pairs.size() == 3 and p.talent_tree.links.size() == 27, "three pairs, 27 links")
    for pr in p.talent_tree.pairs:
        check(t[pr[0]].kind == "cap" and t[pr[1]].kind == "cap" and t[pr[0]].wing == t[pr[1]].wing and t[pr[0]].pair == pr[1],
            "pair %s / %s: the two capstones of one wing" % pr)
    check(57 - 3 * 3 == 48, "a pair leaves out one capstone: 48 points at most")
    check(t[root].links == ["strike", "vigor", "march"], "the root opens the three wing entries")
    check(t.strike.ranks == 3 and t.haste.ranks == 2 and t.sunder.ranks == 1 and t.execute.cost == 3 and t.relay.cost == 2
        and t.bash.cost == 2 and t.vigor.cost == 1, "ranks and prices: entry 3 ranks, side stats 2, 1 point a rank; mechanics 2, capstones 3, links 2")
    # Every link node joins two wings.
    for id in ["bash", "chase", "rescue"]:
        var wings := {}
        for l in t[id].links:
            wings[t[l].wing] = true
        check(t[id].wing == "" and wings.size() == 2, "%s joins two wings %s" % [id, wings.keys()])
    # Shortest way to a capstone: entry 1 + stat 1 + mechanic 2 + capstone 3 = 7.
    var b := body(7)
    b = light(b, ["strike", "haste", "sunder", "execute"])
    check(Progression.points_spent(b, data) == 7 and Progression.points_free(b, data) == 0, "7 points reach a capstone")
    most = Progression.points_total(body(20), data)
    check(most == 20 and most < 48, "level 20 gives 20 points, less than half of what the tree could take")

func test_points():
    check(Progression.points_total(body(), data) == 1 and Progression.points_free(body(), data) == 1, "level 1: one point")
    check(Progression.points_total(body(5), data) == 5, "level 5: five points")
    var b := body(3)
    b.talent_refund = 4
    check(Progression.points_total(b, data) == 7, "migration refund adds to the level points")
    b = light(b, ["strike", "strike", "haste", "sunder"])
    check(Progression.points_spent(b, data) == 5 and Progression.points_free(b, data) == 2, "1 + 1 + 1 + 2 spent, 2 free")
    check(Progression.talent_ranks(b, data) == {"strike": 2, "haste": 1, "sunder": 1}, "ranks kept per node")
    check(Progression.wing_points(b, data, "offense") == 5 and Progression.wing_points(b, data, "defense") == 0, "wing points")
    # A content update that made lit nodes dearer never shows negative points; one that cut ranks grants nothing more.
    var dear: Dictionary = data.duplicate(true)
    for id in dear.progression.talent_tree.nodes:
        dear.progression.talent_tree.nodes[id][3] = 9
    check(Progression.points_free(b, dear) == 0, "never below zero")
    var cut: Dictionary = data.duplicate(true)
    cut.progression.talent_tree.nodes.strike[2] = 1
    check(Progression.talent_ranks(b, cut).strike == 1, "a rank above the node's ranks counts as its top rank")
    var ghost := body(3)
    ghost.talents = {"ghost": 2, "strike": 1}
    check(Progression.talent_ranks(ghost, data) == {"strike": 1} and Progression.points_spent(ghost, data) == 1, "unknown IDs are ignored")

func test_rules():
    var b := body(2)
    var snap: Dictionary = b.duplicate(true)
    rejected(Progression.unlock(b, "r1", "haste", data), snap, "prereq", "急袭 before anything next to it")
    check(Progression.unlock(b, "r1", "haste", data).args == ["锋利或碎盾或盾击"], "the reason names the linked cells: %s" % [Progression.unlock(b, "r1", "haste", data).args])
    rejected(Progression.unlock(b, "r2", "overkill", data), snap, "prereq", "a capstone straight away")
    rejected(Progression.unlock(b, "r3", "nope", data), snap, "unknown", "an unknown node")
    rejected(Progression.unlock(b, "r4", "banner", data), snap, "unknown", "the root takes no points")
    check(b.ops.is_empty(), "refusals leave no receipt")
    var r := Progression.unlock(b, "u1", "strike", data)
    check(r.ok and Progression.rank(r.body, "strike") == 1 and r.receipt.points == 1 and r.receipt.rank == 1 and r.receipt.coins == 0
        and int(r.body.wallet.coins) == 0 and Progression.points_free(r.body, data) == 1, "锋利 1/3: one point, no coins")
    var again := Progression.unlock(r.body, "u1", "strike", data)
    check(again.ok and again.duplicate and again.body == r.body, "same request: the same receipt, nothing twice")
    r = Progression.unlock(r.body, "u2", "strike", data)
    check(r.ok and Progression.rank(r.body, "strike") == 2 and r.receipt.rank == 2, "锋利 again: 2/3")
    rejected(Progression.unlock(r.body, "u3", "strike", data), r.body, "points", "锋利 3/3 with no points")
    check(Progression.unlock(r.body, "u3", "strike", data).args == [1, 0], "points reason: need 1, have 0")
    b = r.body
    b.level = 20
    b = light(b, ["strike"])
    rejected(Progression.unlock(b, "u4", "strike", data), b, "maxed", "锋利 past 3/3")
    check(Progression.unlock(b, "u4", "strike", data).args == ["锋利"], "maxed names the node")
    # Links cross wings: 盾击 opens from 急袭 (进攻) as from 坚盾 (守备).
    b = light(b, ["haste"])
    check(Progression.talent_block(b, data, "bash").code == "", "盾击 open from 急袭")
    var d := light(body(5), ["vigor", "bulwark"])
    check(Progression.talent_block(d, data, "bash").code == "", "盾击 open from 坚盾")
    d = light(d, ["bash", "haste"])
    check(Progression.rank(d, "haste") == 1 and Progression.talent_block(d, data, "sunder").code != "prereq", "from 守备 through 盾击 into 进攻")
    # The pair: 斩首 locks 殉爆.
    b = light(b, ["sunder", "execute"])
    rejected(Progression.unlock(b, "u5", "overkill", data), b, "pair", "殉爆 after 斩首")
    check(Progression.unlock(b, "u5", "overkill", data).args == ["斩首", "斩首"], "pair names the one taken")
    b = light(b, ["cast", "relay"])
    rejected(Progression.unlock(b, "u6", "overkill", data), b, "pair", "殉爆 locked even with 连携 lit")
    check(Profile.check(b) == "", "ranked body valid")
    check(Progression.loadout(b, data).talents == Progression.talent_ranks(b, data) and Progression.loadout(b, data).talents.strike == 3,
        "the next battle gets each node at its rank")

func test_reset():
    var b := body(4, 100)
    rejected(Progression.reset_talents(b, "z0", data), b, "nothing", "reset with nothing lit")
    b = light(b, ["strike", "strike", "vigor", "march"])
    var poor: Dictionary = b.duplicate(true)
    poor.wallet.coins = 59
    rejected(Progression.reset_talents(poor, "z1", data), poor, "coins", "reset with 59 coins")
    check(Progression.reset_talents(poor, "z1", data).args == [60, 59], "coins reason: need 60, have 59")
    var r := Progression.reset_talents(b, "z2", data)
    check(r.ok and r.body.talents.is_empty() and int(r.body.wallet.coins) == 40 and r.receipt.refund == 4 and r.receipt.coins == 60
        and not r.receipt.free and Progression.points_free(r.body, data) == 4, "reset: 60 coins, all four points back")
    var again := Progression.reset_talents(r.body, "z2", data)
    check(again.ok and again.duplicate and int(again.body.wallet.coins) == 40, "same reset request: not charged twice")
    # A free reset (the migration's) takes no coins once, then 60 again.
    var f := light(body(20, 0), ["strike", "haste", "sunder", "execute"])
    f.talent_free_reset = 1
    check(Progression.reset_price(f, data) == 0, "free reset left: price 0")
    r = Progression.reset_talents(f, "z3", data)
    check(r.ok and r.receipt.free and r.receipt.coins == 0 and int(r.body.wallet.coins) == 0 and r.body.talent_free_reset == 0
        and r.body.talents.is_empty() and Progression.points_free(r.body, data) == 20, "free reset: no coins, all 7 points back")
    check(Progression.unlock(light(r.body, ["strike", "cast", "relay"]), "z4", "overkill", data).ok, "after the reset the other capstone can be taken")
    var g := light(r.body, ["strike"])
    rejected(Progression.reset_talents(g, "z5", data), g, "coins", "the next reset costs 60 again")

# ---- AC2: the state table ----

func flow_at(b: Dictionary):
    var f = BattleFlow.new()
    f.profile = Profile.normalize(b)
    f.quit()
    f.open_home()
    f.open_tree()
    return f

func state_of(f, id: String) -> Dictionary:
    for n in f.tree_model().nodes:
        if n.id == id:
            return n
    return {}

func test_states():
    # Level 8 (8 points): 锋利 3/3, 急袭 1/2, 碎盾, 斩首 = 3 + 1 + 2 + 3 = 9 > 8, so stop at 碎盾 (6 spent).
    var b := light(body(8, 0), ["strike", "strike", "strike", "haste", "sunder", "march"])
    var f = flow_at(b)
    var m: Dictionary = f.tree_model()
    check(m.spent == 7 and m.total == 8 and m.free == 1 and m.points_line == "已投 7 / 8 点" and m.free_line == "剩余 1", "top: 已投 7 / 8 点, 剩余 1")
    check(m.wings.map(func(w): return w.text) == ["进攻 6点", "守备 0点", "机动 1点"], "wing points: %s" % [m.wings.map(func(w): return w.text)])
    var want := {"banner": "root", "strike": "full", "haste": "more", "sunder": "full", "execute": "short", "cast": "open",
        "relay": "dark", "march": "more", "bash": "short", "vigor": "open", "bulwark": "dark", "overkill": "dark", "chase": "dark"}
    for id in want:
        check(state_of(f, id).state == want[id], "%s: %s (got %s)" % [id, want[id], state_of(f, id).state])
    check(state_of(f, "strike").badge == "3/3" and state_of(f, "haste").badge == "1/2" and state_of(f, "execute").badge == "0/1", "rank badges")
    # Spend the last point: 急袭 and 行军 can no longer take a rank -> lit but short.
    f.tree_light("haste")
    check(state_of(f, "march").state == "lit_short" and state_of(f, "haste").state == "full" and state_of(f, "cast").state == "short",
        "no point left: 行军 1/3 lit_short, 强攻 short")
    f.tree_tap("march")
    var d: Dictionary = f.tree_model().detail
    check(d.state == "lit_short" and d.button == "差 1 点" and d.look == "short" and d.meta == "1/3 阶 · 每阶 1 点"
        and d.extra == "点满：移速与集结点速度 +12%", "行军 1/3 short: 差 1 点 (%s)" % d)
    # Pair lock and its line.
    var g = flow_at(light(body(20, 0), ["strike", "cast", "relay", "overkill"]))
    check(state_of(g, "execute").state == "locked" and state_of(g, "overkill").state == "full", "斩首 locked by 殉爆")
    g.tree_tap("execute")
    d = g.tree_model().detail
    check(d.button == "已锁定" and d.extra == "与「殉爆」二选一，已选殉爆" and d.extra_bad and d.tag == "抉择", "locked detail: %s" % d.extra)
    check(g.tree_model().pairs[0].locked and not g.tree_model().pairs[1].locked, "the 进攻 二选一 tag turns red")
    g.tree_tap("thorns")
    check(g.tree_model().detail.extra == "与「不屈」二选一" and not g.tree_model().detail.extra_bad, "open pair line")
    var links: Array = g.tree_model().links
    var link := func(a, c): return links.filter(func(l): return l.a == a and l.b == c)[0].state
    check(link.call("strike", "cast") == "lit" and link.call("strike", "haste") == "open" and link.call("haste", "sunder") == "dark",
        "links: gold between lit, mint to what can be lit, grey otherwise")

func test_screen():
    var f = BattleFlow.new()
    f.profile = Profile.normalize(body(3, 70))
    f.quit()
    var L: Dictionary = f.ui.layout
    # KES-C-79: 回据点, the 天赋 tab (its red dot: 3 free points).
    f.open_home()
    check(f.home_model().tabs[1].dot, "据点: the 天赋 tab has the red dot")
    check(f.press(BattleFlow.rect(L.home_tabs.talent).get_center(), 0) == "tree" and f.overlay == "tree" and f.tree_focus == "strike",
        "the 天赋 tab opens the tree on 锋利")
    check(f.tree_model().wings.map(func(w): return w.points) == [0, 0, 0] and f.tree_model().free == 3, "three wings, nothing spent, 3 free")
    var rev: int = f.profile.rev
    var before: Dictionary = f.profile.duplicate(true)
    # A tap only selects; nothing is spent.
    check(f.press(BattleFlow.rect(L.tree_nodes.haste).get_center(), 0) == "focus" and f.tree_focus == "haste" and f.profile == before,
        "tap 急袭: selected, nothing spent")
    check(f.tree_model().detail.button == "未连通" and f.press(f.layout("tree_act").get_center(), 0) == "rejected"
        and f.grow_notice == "需先点亮锋利或碎盾或盾击" and f.profile.rev == rev, "未连通: refused with the reason (%s)" % f.grow_notice)
    check(f.press(BattleFlow.rect(L.tree_nodes.strike).get_center(), 0) == "focus" and f.tree_model().detail.button == "点亮 -1"
        and f.tree_model().detail.look == "go", "锋利: 点亮 -1")
    check(f.press(f.layout("tree_act").get_center(), 0) == "unlock" and Progression.rank(f.profile, "strike") == 1
        and f.grow_notice == "锋利 已点亮，-1 点，下局生效" and f.profile.rev == rev + 1, "lit and saved: %s" % f.grow_notice)
    check(f.tree_model().detail.button == "加一阶 -1" and f.press(f.layout("tree_act").get_center(), 0) == "unlock"
        and f.grow_notice == "锋利 升到 2/3 阶，-1 点", "加一阶: %s" % f.grow_notice)
    f.tree_tap("vigor")
    check(f.tree_act() == "unlock" and Progression.points_free(f.profile, data) == 0, "强健 lit: no points left")
    f.tree_tap("strike")
    check(f.tree_model().detail.button == "差 1 点" and f.tree_act() == "rejected" and f.grow_notice == "天赋点不足：需要 1，现有 0",
        "差 1 点: %s" % f.grow_notice)
    check(f.tree_tap("banner") == "focus" and f.tree_model().detail.button == "起点" and f.tree_act() == "blocked", "the root only reads")
    var m: Dictionary = f.tree_model()
    check(m.reset_text == "重置 -60 金币" and m.can_reset, "reset 60 coins")
    # Reset asks first; 取消 and back close the box without a change.
    check(f.press(f.layout("page_side").get_center(), 0) == "confirm" and f.tree_model().confirm
        and f.tree_model().confirm_note == "返还 3 点，扣 60 金币", "reset asks: %s" % f.tree_model().confirm_note)
    check(f.press(BattleFlow.rect(L.tree_nodes.strike).get_center(), 0) == "blocked", "the box swallows taps on the tree")
    check(f.press(BattleFlow.rect(L.confirm_buttons.no).get_center(), 0) == "cancel" and not f.tree_confirm and f.coins() == 70, "取消")
    f.press(f.layout("page_side").get_center(), 0)
    check(f.back() == "cancel" and f.overlay == "tree", "device back closes the box first")
    f.press(f.layout("page_side").get_center(), 0)
    check(f.press(BattleFlow.rect(L.confirm_buttons.yes).get_center(), 0) == "reset" and f.profile.talents.is_empty() and f.coins() == 10
        and f.grow_notice == "已重置，返还 3 点，金币 -60", "reset: %s" % f.grow_notice)
    check(f.press(f.layout("page_side").get_center(), 0) == "rejected" and f.grow_notice == "还没有点过天赋", "nothing to reset")
    f.tree_light("strike")
    check(f.press(f.layout("page_side").get_center(), 0) == "rejected" and f.grow_notice == "金币不足：需要 60，现有 10", "reset refused: %s" % f.grow_notice)
    check(f.press(Vector2(700, 1276), 0) == "blocked", "a miss on the tree is swallowed")
    check(f.tree_model().wings[0].points == 1, "the wing's points follow: %d" % f.tree_model().wings[0].points)
    check(f.press(f.layout("page_back").get_center(), 0) == "back" and f.overlay == "home", "返回: 据点 (KES-C-79: one layer up)")
    f.open_tree()
    check(f.back() == "back" and f.overlay == "home", "device back goes up one layer")
    f.open_tree()
    f.tree_light("vigor")
    f.back()
    f.retry()
    # KES-C-61: level 3 adds 2 x 3% max HP first: 160 x 1.06 x 1.05 = 178.1.
    check(f.sim.opts.level == 3 and f.sim.max_hp == 178 and f.sim.mods.talents == {"strike": 1, "vigor": 1},
        "the next battle has 锋利 and 强健 lit (Bruno alone, level 3: 160 x 1.06 +5%%) %d" % f.sim.max_hp)

# ---- AC3: each node in a real battle ----

func test_stats():
    var t := func(id: String, r := 1) -> Dictionary: return {"talents": {id: r}}
    check(first_hit({}, "bruno", "normal") == 24 and first_hit(t.call("strike"), "bruno", "normal") == 25
        and first_hit(t.call("strike", 3), "bruno", "normal") == 27, "锋利: Bruno 24 -> 25 (1/3) -> 27 (3/3)")
    check(first_hit({"talents": {"strike": 3}, "gear": ["edge"]}, "bruno", "normal") == 30, "锋利 3/3 + 锋刃: 24 x 1.27 = 30")
    check(first_hit(t.call("cast"), "bruno", "shield_out") == 29 and first_hit(t.call("cast", 2), "bruno", "shield_out") == 31,
        "强攻: boomerang 28 -> 29 -> 31")
    var s = BattleSim.new(data, "pine_01", t.call("haste", 2))
    check(is_equal_approx(float(s.mods.interval_mult), 0.95 * 0.95), "急袭 2/2: interval x0.9025")
    s = BattleSim.new(data, "pine_01", t.call("vigor", 3))
    # KES-C-59: HP nodes are a share of each hero's own bar (160 / 100 / 95).
    check([hero(s, "bruno").max_hp, hero(s, "penny").max_hp, hero(s, "nick").max_hp] == [184, 115, 109], "强健 3/3: each hero +15%")
    s = bare(t.call("bulwark", 2))
    check(s.heroes.all(func(h): return h.shield == 16), "坚盾 2/2: 16 shield on each hero")
    s = bare(t.call("tough", 2))
    var g := add(s, "goblin", s.center + Vector2(0, -60))
    var br := hero(s, "bruno")
    s._strike(g, {"attack_id": "a1", "damage": 20}, [br])
    check(br.hp == 160 - 18, "硬朗 2/2: 20 -> 18")
    s = BattleSim.new(data, "pine_01", t.call("march", 3))
    check(is_equal_approx(float(hero(s, "penny").stats.speed), 370 * 1.12) and is_equal_approx(float(s.cfg.anchor_speed), float(data.follow.anchor_speed) * 1.12),
        "行军 3/3: hero and rally point speed x1.12")
    s = BattleSim.new(data, "pine_01", t.call("scout", 2))
    check(float(s.cfg.radius) == 172 and float(data.follow.radius) == 160, "探路 2/2: radius 172, shared content untouched")
    s = BattleSim.new(content(), "pine_01", t.call("purse", 2))
    kill_waves(s)
    check(s.ledger.get("wave:0", 0) == s.pay("wave", "wave_gold") + 10, "赏金 2/2: the stage milestone gold + 10 (%s)" % s.ledger.get("wave:0", 0))
    s = BattleSim.new(content(), "pine_01", t.call("rescue"))
    for h in s.heroes:
        h.hp = 50
    var heals := kill_waves(s)
    check(heals.size() == s.waves.size() - 1 and heals.all(func(e): return e.amount == 13 + 8 + 8),
        "救援: 8%% of each hero's max (13 + 8 + 8) after every milestone but the last (%s)" % [heals.map(func(e): return e.amount)])
    check(float(s.revive.radius) == 100 and float(data.battle.revive.radius) == 70, "救援: revive reach 70 -> 100, shared content untouched")
    var b := body()
    b.gear.stock = {"edge": [2, 0, 0, 0, 0]}
    check(Progression.salvage_value(b, data, 0) == 6, "no 精炼 node any more: a white copy gives 6 scrap")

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

func test_mechanics():
    # 碎盾: a lead skill hit on a guard's raised front breaks it, for 1 s longer.
    var plain = bare({})
    check(bare({"talents": {"sunder": 1}}).break_ticks - plain.break_ticks == plain.ticks(1.0), "碎盾: armor break +1 s")
    for on in [false, true]:
        var s = bare({"talents": {"sunder": 1}} if on else {})
        var g := add(s, "guard", s.center + Vector2(0, -300))
        g.facing = Vector2.DOWN
        var front: Vector2 = g.p + Vector2(0, 80)
        var r := hit_now(s, "bruno", g, "shield_out", 28, front, true, "skill")
        check(r.broke == on and int(g.broken) == (s.break_ticks if on else 0),
            "碎盾 %s: lead skill on the raised front breaks %s (broken %d)" % [on, on, g.broken])
        var n := add(s, "guard", s.center + Vector2(200, -300))
        n.facing = Vector2.DOWN
        check(not hit_now(s, "bruno", n, "normal", 24, n.p + Vector2(0, 80), true, "normal").broke, "碎盾 %s: a normal attack on the front never breaks" % on)
    # 连携: each enemy one lead skill cast hits winds both assists 0.3 s, at most 1.2 s a cast.
    for on in [false, true]:
        var s = bare({"talents": {"relay": 1}} if on else {})
        for k in s.assists:
            s.assists[k].cd = 200
        var root: int = s._root()
        var ms: Array = []
        for i in range(5):
            ms.append(add(s, "goblin", s.center + Vector2(-200 + i * 100, -300)))
        var hits: Array = []
        for m in ms.slice(0, 3):
            hits.append(s._hit(root, "bruno", m, "shield_out", 1, m.p, true, "skill"))
        s._relay(s._apply(hits))
        check(s.assists.size() == 2 and s.assists.values().all(func(a): return a.cd == (200 - 3 * 18 if on else 200)),
            "连携 %s: three enemies hit, each assist %d" % [on, s.assists.values()[0].cd])
        hits = []
        for m in ms:
            hits.append(s._hit(root, "bruno", m, "shield_out", 1, m.p, true, "skill"))
        s._relay(s._apply(hits))
        check(s.assists.values().all(func(a): return a.cd == (200 - 72 if on else 200)), "连携 %s: the same cast stops at 1.2 s" % on)
        s._relay(s._apply([s._hit(s._root(), "bruno", ms[0], "normal", 1, ms[0].p, true, "normal")]))
        check(s.assists.values().all(func(a): return a.cd == (200 - 72 if on else 200)), "连携 %s: normal attacks wind nothing" % on)
        s._relay(s._apply([s._hit(s._root(), "bruno", ms[0], "shield_out", 1, ms[0].p, true, "skill")]))
        check(s.assists.values().all(func(a): return a.cd == (200 - 72 - 18 if on else 200)), "连携 %s: the next cast winds again" % on)
    # 斩首: a normal attack leaving a plain enemy under 15% fells it; bosses take +15% and are never felled.
    for on in [false, true]:
        var s = bare({"talents": {"execute": 1}} if on else {})
        var g := add(s, "goblin", s.center + Vector2(0, -300), 160)
        g.max_hp = 1000.0
        var r := hit_now(s, "bruno", g, "normal", 24, g.p, true, "normal")
        check((g.hp <= 0 and r.amount == 160) if on else (g.hp == 136 and r.amount == 24), "斩首 %s: 160 - 24 = 136 (13.6%%) %s" % [on, g.hp])
        var k := add(s, "goblin", s.center + Vector2(100, -300), 160)
        k.max_hp = 1000.0
        check(hit_now(s, "bruno", k, "shield_out", 24, k.p, true, "skill").amount == 24 and k.hp == 136, "斩首 %s: skills do not execute" % on)
        var o := add(s, "ogre", s.center + Vector2(0, -500), 100)
        r = hit_now(s, "bruno", o, "normal", 24, o.p + Vector2(0, -60), true, "normal")
        check(r.amount == (28 if on else 24) and o.hp > 0, "斩首 %s: the boss takes %d, not felled" % [on, r.amount])
    # 急救术: revive in 1 s at 50%, twice a run.
    var s = bare({"talents": {"medic": 1}})
    check(float(s.revive.sec) == 1.0 and float(s.revive.ratio) == 0.5 and int(s.revive.per_hero) == 2 and float(data.battle.revive.sec) == 2.0,
        "急救术: revive 1 s, 50%, twice")
    var pn := hero(s, "penny")
    var gob := add(s, "goblin", s.center + Vector2(0, -600))
    for n in [1, 2]:
        s._fall(pn, gob, {"attack_id": "m%d" % n})
        s.set_goal(s.revive_spot(pn))
        var took := 0
        while pn.down and took < 400:
            s.step()
            s.drain_events()
            took += 1
        check(not pn.down and pn.hp == 50 and int(pn.revives) == n, "急救术: revive %d at 50 HP (%d ticks)" % [n, took])
    s._fall(pn, gob, {"attack_id": "m3"})
    check(not s.can_revive(pn), "急救术: not a third time")
    # 护主: the lead under 35% passes half of a hit to the two aids.
    for on in [false, true]:
        s = bare({"talents": {"ward": 1}} if on else {})
        var g := add(s, "goblin", s.center + Vector2(0, -60))
        var br := hero(s, "bruno")
        br.hp = 50
        s._strike(g, {"attack_id": "w1", "damage": 20}, [br])
        check(br.hp == (40 if on else 30) and hero(s, "penny").hp == (95 if on else 100) and hero(s, "nick").hp == (90 if on else 95),
            "护主 %s: Bruno at 50 hit for 20 -> %d / %d / %d" % [on, br.hp, hero(s, "penny").hp, hero(s, "nick").hp])
        br.hp = 100
        s._strike(g, {"attack_id": "w2", "damage": 20}, [br])
        check(br.hp == 80, "护主 %s: above 35%% Bruno keeps the whole hit" % on)
        br.hp = 50
        s._strike(g, {"attack_id": "w3", "damage": 3}, [br])
        s._strike(g, {"attack_id": "w4", "damage": 1}, [br])
        check(br.hp == (47 if on else 46) and hero(s, "penny").hp == (94 if on else 100) and hero(s, "nick").hp == (90 if on else 95),
            "护主 %s: the share rounds down (3: Bruno 2, Penny 1; 1: Bruno 1): %d" % [on, br.hp])
    # 不屈: the last hero standing of the squad takes x0.5, hits x1.5, regenerates 2% a second.
    for on in [false, true]:
        s = bare({"talents": {"laststand": 1}} if on else {})
        var g := add(s, "goblin", s.center + Vector2(0, -60))
        var br := hero(s, "bruno")
        check(not s.last_stand_on(), "不屈 %s: off while three stand" % on)
        s._fall(hero(s, "penny"), g, {"attack_id": "d1"})
        s._fall(hero(s, "nick"), g, {"attack_id": "d2"})
        check(s.last_stand_on() == on, "不屈 %s: on with one left" % on)
        s._strike(g, {"attack_id": "l1", "damage": 20}, [br])
        check(br.hp == (150 if on else 140), "不屈 %s: hit 20 -> %d" % [on, 160 - br.hp])
        check(hit_now(s, "bruno", g, "normal", 24, g.p, true, "normal").amount == (36 if on else 24), "不屈 %s: Bruno's hit x1.5" % on)
        br.hp = 100
        steps(s, 60)
        check(br.hp == (103 if on else 100), "不屈 %s: one second, +3 HP (2%% of 160) -> %d" % [on, br.hp])
    var solo = bare({"talents": {"laststand": 1}, "team": {"lead": "bruno", "aids": [null, null]}})
    check(not solo.last_stand_on(), "不屈: a squad of one is not a last stand")
    # 爆破手: a hero steps on a barrel: it blasts at once, wider and harder; a skill lights it with the fuse.
    for on in [false, true]:
        s = bare({"talents": {"powder": 1}} if on else {})
        var bp: Vector2 = s.center + Vector2(0, -300)
        s.barrels = [{"id": 0, "p": bp, "lit": false, "blast_tick": -1, "done": false}, {"id": 1, "p": bp + Vector2(300, 0), "lit": false, "blast_tick": -1, "done": false}]
        hero(s, "bruno").p = bp
        s._barrel_proximity()
        var e: Dictionary = s.effects[-1]
        check(e.tick == s.tick_count + (0 if on else s.ticks(float(data.battle.barrel.fuse))) and is_equal_approx(float(e.radius), 165.0 * (1.3 if on else 1.0))
            and is_equal_approx(float(e.damage), 70.0 * (1.5 if on else 1.0)), "爆破手 %s: blast tick +%d, radius %.1f, damage %.1f" % [on, e.tick - s.tick_count, e.radius, e.damage])
        s._ignite(s.barrels[1], "skill")
        check(s.effects[-1].tick == s.tick_count + s.ticks(float(data.battle.barrel.fuse)), "爆破手 %s: a skill still lights the fuse" % on)
    # ... and the blast hits what stands at 200 only with 爆破手 (165 x 1.3 = 214.5).
    for on in [false, true]:
        s = bare({"talents": {"powder": 1}} if on else {})
        var bp: Vector2 = s.center + Vector2(0, -400)
        s.barrels = [{"id": 0, "p": bp, "lit": false, "blast_tick": -1, "done": false}]
        var mob := add(s, "goblin", bp + Vector2(0, -200), 200)
        s._ignite(s.barrels[0], "skill")
        steps(s, 30)
        check((mob.hp < 200) == on, "爆破手 %s: a goblin 200 away %s" % [on, "hit" if on else "untouched"])
    # 博闻: four level-up cards instead of three.
    for on in [false, true]:
        s = BattleSim.new(data, "pine_01", {"talents": {"scholar": 1}} if on else {})
        check(Upgrades.roll(s, 2).size() == (4 if on else 3), "博闻 %s: %d cards" % [on, Upgrades.roll(s, 2).size()])
    # 伏击: 1.5 s standing charges the next lead skill cast: x2 and it breaks; moving resets the count.
    for on in [false, true]:
        s = bare({"talents": {"ambush": 1}} if on else {})
        steps(s, 89)
        check(not s.ambush_ready, "伏击 %s: not charged at 89 ticks" % on)
        s.set_goal(s.center + Vector2(120, 0))
        steps(s, 3)
        s.release()
        steps(s, 89)
        check(not s.ambush_ready, "伏击 %s: moving starts the count over" % on)
        var ev := steps(s, 2)
        check(s.ambush_ready == on and of(ev, "ambush_ready").size() == (1 if on else 0), "伏击 %s: charged after 1.5 s still" % on)
        var g := add(s, "guard", s.center + Vector2(0, -120))
        g.facing = Vector2.DOWN
        ev = []
        for i in range(120):
            ev.append_array(steps(s, 1))
            if not of(ev, "damage", "tag", "shield_out").is_empty():
                break
        var dmg := of(ev, "damage", "tag", "shield_out")
        # Off: the raised front takes guard_factor (28 x 0.3 = 8); on: x2 and the front breaks (56).
        check(not dmg.is_empty() and dmg[0].amount == (56 if on else 8) and bool(dmg[0].broke) == on and not s.ambush_ready,
            "伏击 %s: the boomerang hits a guard's front for %d (broke %s)" % [on, dmg[0].amount if not dmg.is_empty() else -1, dmg[0].broke if not dmg.is_empty() else false])
        check(of(ev, "ambush").size() == (1 if on else 0), "伏击 %s: the cast takes the charge" % on)
    # 盾击: a hero with shield hits +20% with normal attacks.
    check(first_hit({"talents": {"bash": 1}}, "bruno", "normal") == 24 and first_hit({"talents": {"bash": 1, "bulwark": 1}}, "bruno", "normal") == 29
        and first_hit({"talents": {"bulwark": 1}}, "bruno", "normal") == 24, "盾击: 24 -> 29 with a shield on, 24 without")
    # 追击: 2 s after a kill the rally point runs x1.2 and normal attacks come x0.9.
    for on in [false, true]:
        s = bare({"talents": {"chase": 1}} if on else {})
        var g := add(s, "goblin", s.center + Vector2(0, -600), 0)
        steps(s, 1)
        check(s.chase_mult("anchor_mult") == (1.2 if on else 1.0) and s.chase_mult("interval_mult") == (0.9 if on else 1.0), "追击 %s: after the kill" % on)
        var c0: Vector2 = s.center
        s.set_goal(c0 + Vector2(0, 400))
        steps(s, 1)
        check(is_equal_approx(s.center.distance_to(c0), float(s.cfg.anchor_speed) * (1.2 if on else 1.0) / s.hz), "追击 %s: rally point step %.2f" % [on, s.center.distance_to(c0)])
        steps(s, 120)
        check(s.chase_mult("anchor_mult") == 1.0, "追击 %s: over after 2 s" % on)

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
    s = bare({"talents": {"thorns": 1, "tough": 2}})
    g = add(s, "goblin", s.center + Vector2(0, -60))
    br = hero(s, "bruno")
    s._strike(g, {"attack_id": "t3", "damage": 20}, [br])
    back = of(steps(s, 1), "damage", "tag", "thorns")
    check(back.size() == 1 and back[0].amount == 54 and br.hp == 160 - 18, "反震 after 硬朗 2/2: 18 taken, 54 back")
    # 游击: attack interval x0.7 while the rally point travels, x1.2 while it stands.
    for on in [false, true]:
        s = bare({"talents": {"skirmish": 1}} if on else {})
        add(s, "goblin", s.center + Vector2(0, -600))
        check(s.skirmish_mult() == (1.2 if on else 1.0), "游击 %s: standing x%.1f" % [on, s.skirmish_mult()])
        s.set_goal(s.center + Vector2(200, 0))
        s.step()
        check(s.rally_moving() and is_equal_approx(s.skirmish_mult(), 0.7 if on else 1.0), "游击 %s: travelling" % on)

# ---- AC3: the three build examples ----

func test_builds():
    var line := ""
    var won := {}
    for name in BUILDS:
        var b := light(body(20, 0), BUILDS[name])
        check(Progression.points_spent(b, data) == 20 and Progression.points_free(b, data) == 0, "%s: the route spends exactly 20" % name)
        var caps: Array = Progression.talent_ranks(b, data).keys().filter(func(id): return Progression.talent_table(data)[id].kind == "cap")
        for c in caps:
            var other: String = Progression.talent_table(data)[c].pair
            check(Progression.talent_block(b, data, other).code == "pair", "%s: %s locks %s" % [name, c, other])
        var lo := Progression.loadout(b, data)
        won[name] = 0
        for st in STAGES:
            var r := Play.play(st, {"style": "active", "seed": 1, "opts": {"talents": lo.talents, "level": 20,
                "team": {"lead": "bruno", "aids": ["penny", "nick"]}}})
            line += " %s/%s=%s:%.1fs:%d/%d" % [name, st, r.outcome, r.time, r.hp, r.max_hp]
            if r.outcome == "victory":
                won[name] += 1
    print("C77_BUILDS" + line)
    for name in won:
        check(won[name] == STAGES.size(), "%s clears 1-1 to 1-5 at level 20 with the scripted finger (%d/5)" % [name, won[name]])

# ---- AC4: migrating a schema 7 save ----

func v7_body(talents, refund := 0) -> Dictionary:
    var b := Profile.fresh(data, cfg, "p-v7")
    b.erase("talent_free_reset")
    b.schema = 7
    b.rev = 9
    b.level = 8
    b.xp = 40
    b.wallet = {"coins": 123, "scrap": 6, "blue": 4}
    b.talents = talents
    b.talent_refund = refund
    b.gear = {"stock": {"edge": [1, 1, 0, 0, 0]}, "worn": {"bruno": {"weapon": {"id": "edge", "q": 1}}}}
    b.stages = {"pine_01": {"stars": {"clear": true, "hp": false, "time": false}, "first": true}}
    b.ops = [{"req": "old-1", "op": "unlock", "talent": "strike", "points": 1, "coins": 0, "scrap": 0, "xp": 0}]
    return b

func test_migration():
    # The design's example: level 8, 3 points from schema 3, the old 进攻 first five (7) and 强健 (1).
    var old := {"strike": 1, "cast": 1, "sunder": 1, "haste": 1, "focus": 1, "vigor": 1}
    var m := Profile.migrate(v7_body(old, 3), data, "p-new")
    var b: Dictionary = m.body
    check(m.ok and m.from == 7 and b.schema == Profile.SCHEMA and b.schema == 10 and b.intros == [], "7 -> 8 -> 9 -> 10 (KES-C-80: 8 -> 9 adds no intros; KES-C-71 bestiary after)")
    check(b.talents.is_empty() and b.talents_v7 == old and b.talent_refund == 3 and b.talent_free_reset == 1 and b.talent_notice == 8,
        "nothing lit, the old table kept aside, 8 points shown back, one free reset")
    check(Progression.points_free(b, data) == 11 and Progression.points_spent(b, data) == 0, "1 + 7 + 3 = 11 points free (the design's example)")
    check(b.wallet == {"coins": 123, "scrap": 6, "blue": 4} and b.level == 8 and b.xp == 40 and b.gear.worn.bruno.weapon == {"id": "edge", "q": 1}
        and b.ops.size() == 1 and b.rev == 9 and b.stages.pine_01.first, "coins, tickets, level, gear, stages and receipts as they were")
    check(Profile.check(b) == "" and Progression.reset_price(b, data) == 0, "valid; the first reset is free")
    var odd: Dictionary = Profile.migrate(v7_body({"strike": 1, "ghost": 1, "cast": 3, "march": "x"}), data, "p").body
    check(odd.talents.is_empty() and odd.talents_v7.has("ghost") and odd.talent_notice == 1 and Profile.check(odd) == "",
        "unknown IDs and bad ranks: moved aside too, not a damaged save")
    var none: Dictionary = Profile.migrate(v7_body({}), data, "p").body
    check(none.talents.is_empty() and not none.has("talents_v7") and none.talent_notice == 0 and none.talent_free_reset == 1, "nothing lit: nothing kept aside")
    var bad := v7_body({})
    bad.talents = "x"
    var bm: Dictionary = Profile.migrate(bad, data, "p").body
    check(bm.talents.is_empty() and bm.talents_v7 == "x" and Profile.check(bm) == "", "a broken talents field is kept aside, not refused")
    # From schema 3 all the way: the old ranks come back as talent_refund (KES-C-34), then the tree redo.
    var v3 := {"schema": 3, "rev": 7, "content": "1.0.0", "profile_id": "p-v3", "team": {"lead": "bruno", "aids": ["penny", "nick"]},
        "level": 4, "xp": 40, "wallet": {"coins": 123, "scrap": 6}, "heroes": {"owned": {"bruno": {"stars": 1}, "penny": {"stars": 1}, "nick": {"stars": 1}}, "loans": {}},
        "gear": {"owned": ["twin"], "equipped": {"weapon": "", "armor": "", "badge": "twin"}}, "talents": {"strike": 3, "purse": 2},
        "stages": {"pine_01": {"stars": {"clear": true, "hp": false, "time": false}, "first": true}}, "settled": ["run-1"], "ledger": [], "ops": []}
    var c3: Dictionary = Profile.migrate(v3, data, "p").body
    check(c3.schema == Profile.SCHEMA and c3.talent_refund == 5 and c3.talents.is_empty() and c3.talents_v3 == {"strike": 3, "purse": 2}
        and c3.talent_free_reset == 1 and Profile.check(c3) == "" and Progression.points_free(c3, data) == 4 + 5, "3 -> 9: 5 ranks back, 9 points")
    # Damaged schema 8 fields.
    var d := Profile.fresh(data, cfg, "p")
    d.talents = {"strike": 4}
    check(Profile.check(d) == "talents.strike", "rank above 3: damaged")
    d = Profile.fresh(data, cfg, "p")
    d.talent_free_reset = -1
    check(Profile.check(d) == "talent_free_reset", "negative free reset: damaged")
    d = Profile.fresh(data, cfg, "p")
    d.talent_notice = 1.5
    check(Profile.check(d) == "talent_notice", "fractional notice: damaged")

func write_v7(dir: String, talents: Dictionary):
    var store = SaveStore.new(dir)
    var f := FileAccess.open(store.main_path(), FileAccess.WRITE)
    f.store_string(store.encode(v7_body(talents, 3)))
    f.close()

func test_migration_file():
    var dir := fresh_dir("v7")
    write_v7(dir, {"strike": 1, "cast": 1, "sunder": 1, "haste": 1, "focus": 1, "vigor": 1})
    var f = BattleFlow.new({}, {}, ROOT.path_join("settings.cfg"), dir)
    check(f.save_notice == "" and f.profile.schema == Profile.SCHEMA and f.profile.talents.is_empty() and f.coins() == 123
        and Progression.points_free(f.profile, data) == 11, "a schema 7 file opens migrated: 11 points free, coins kept")
    check(FileAccess.file_exists(dir.path_join("profile.schema7")), "the old file is kept once")
    var g = BattleFlow.new({}, {}, ROOT.path_join("settings.cfg"), dir)
    check(g.profile == f.profile and g.profile.talent_free_reset == 1, "reopened: migrated once, not twice")
    # The first time the tree opens: the banner once, then never again.
    g.quit()
    g.open_home()
    g.open_tree()
    check(g.grow_notice == "天赋树已重做，已返还 8 点" and not g.profile.has("talent_notice") and not open(dir, false).body.has("talent_notice"),
        "banner once: %s" % g.grow_notice)
    g.back()
    g.open_tree()
    check(g.grow_notice == "", "no banner the second time")
    # Light the 殉爆清场 start and reset it for free; the game plays on and wins 1-1.
    for id in ["strike", "strike", "strike", "cast", "cast", "relay", "overkill"]:
        check(g.tree_light(id) == "unlock", "migrated profile: light " + id)
    check(g.tree_model().reset_text == "重置 · 本次免费" and g.tree_ask_reset() == "confirm" and g.tree_model().confirm_note == "返还 10 点，本次免费",
        "the free reset says so")
    check(g.tree_reset() == "reset" and g.coins() == 123 and g.grow_notice == "已免费重置，返还 10 点" and g.tree_model().reset_text == "重置 -60 金币",
        "free reset used: %s" % g.grow_notice)
    for id in ["strike", "cast", "relay", "overkill"]:
        g.tree_light(id)
    check(open(dir, false).body == g.profile, "saved")
    g.back()
    g.retry()
    # KES-C-66: no time limit; a cap for the test only.
    for i in range(20000):
        LevelUp.flow(g)    # KES-C-32: take a card on each level-up
        Finger.active(g.sim)
        g.step()
        if g.overlay == "result":
            break
    check(g.overlay == "result" and g.result_model().outcome == "victory" and not g.sim.mods.kill_blast.is_empty(), "1-1 played and won with 殉爆 lit")
    # The migration commit itself stopped half way: opening again still migrates once.
    for fault in ["tmp_partial", "tmp_written", "backup_copied"]:
        var d2 := fresh_dir("v7_" + fault)
        write_v7(d2, {"strike": 1})
        var st := SaveStore.new(d2)
        st.fault = fault
        st.open_profile(data, BattleFlow.new_id.bind("p"))
        var o := open(d2)
        check(o.notice == "" and o.body.schema == Profile.SCHEMA and o.body.talent_free_reset == 1 and o.body.talents.is_empty()
            and o.body.talent_refund == 3, "%s during the migration: opens migrated once (%s)" % [fault, o.notice])
        check(open(d2).body.talent_free_reset == 1, fault + ": and again")

# ---- AC4: interrupted commits ----

func test_faults():
    for op in ["unlock", "reset"]:
        for fault in ["tmp_partial", "tmp_written", "backup_copied"]:
            var dir := fresh_dir("%s_%s" % [op, fault])
            var f = BattleFlow.new({}, {}, ROOT.path_join("settings.cfg"), dir)
            var start := body(3, 80)
            if op == "reset":
                start = light(start, ["strike", "strike"])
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
    f.profile = Profile.normalize(light(body(20, 300), BUILDS.overkill))
    f.quit()
    f.open_home()
    view.tick(1.0 / 60)
    await process_frame
    check(view.layer_log.size() == view.LAYERS.size() and f.overlay == "home", "据点 drawn (the 天赋 tab's dot)")
    f.open_tree("defense")
    for id in ["execute", "march", "purse", "vigor", "banner"]:
        f.tree_tap(id)
        view.tick(1.0 / 60)
        await process_frame
        check(view.layer_log.size() == view.LAYERS.size() and f.overlay == "tree", "tree drawn, %s selected" % id)
    f.tree_ask_reset()
    view.tick(1.0 / 60)
    await process_frame
    check(view.layer_log.size() == view.LAYERS.size() and f.tree_confirm, "tree drawn with the reset box")
    f.back()
    # Skirmish in battle: the outer ring follows the rally point state.
    f.back()
    # 博闻 in battle: a level-up opens four cards on the tall panel; 伏击 charged: the gold circle.
    f.profile = Profile.normalize(light(body(20, 0), ["march", "purse", "scholar", "scout", "powder", "ambush"]))
    f.retry()
    check(f.sim.mods.offer_add == 1 and not f.sim.mods.ambush.is_empty(), "博闻 and 伏击 in the next battle")
    f.sim.up.offer = Upgrades.roll(f.sim, 2)
    f.overlay = "levelup"
    check(f.levelup_model().cards.size() == 4 and f.levelup_rects().size() == 4, "four cards")
    var picked: String = f.sim.up.offer[3]
    view.tick(1.0 / 60)
    await process_frame
    check(view.layer_log.size() == view.LAYERS.size(), "four-card level-up drawn")
    check(f.press(f.levelup_rects()[3].get_center(), 0) == "pick:" + picked, "the fourth card picks %s" % picked)
    f.sim.ambush_ready = true
    view.tick(1.0 / 60)
    await process_frame
    check(view.layer_log.size() == view.LAYERS.size(), "battle drawn with 伏击 charged")
    root.remove_child(view)
    view.free()

# ---- probe: every text on the tree screen inside the screen and its frame, none overlapping ----

const SCREEN := Rect2(0, 0, 720, 1280)

func check_inside(view, what: String, min_k := 24) -> Array:
    var boxes: Array = view.ui_boxes.slice(view.ui_overlay_from)
    var frames: Array = boxes.filter(func(b): return b.kind == "frame")
    var items: Array = boxes.filter(func(b): return b.kind != "frame")
    check(items.size() > 20, "%s: the probe saw the screen (%d items)" % [what, items.size()])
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
    return items

func test_probe():
    var view = load("res://scenes/battle.tscn").instantiate()
    view.manual = true
    view.save_dir = ""
    root.add_child(view)
    view.ui_probe = true
    var f = view.flow
    var cases := [["new", 1, [], "strike"], ["thorns", 20, BUILDS.thorns, "march"], ["overkill13", 20, BUILDS.overkill.slice(0, 9), "execute"],
        ["ambush", 20, BUILDS.ambush, "relay"], ["migrated", 20, [], "laststand"]]
    var probed := 0
    for c in cases:
        f.profile = Profile.normalize(light(body(c[1], 300), c[2]))
        if c[0] == "migrated":
            f.profile.talent_notice = 18
            f.profile.talent_free_reset = 1
        f.overlay = ""
        f.quit()
        f.open_home()
        f.open_tree()
        if c[0] != "migrated":      # a tap clears the notice line; the redo banner stays until then
            f.tree_tap(c[3])
        view.tick(1.0 / 60)
        await process_frame
        var items := check_inside(view, "tree %s" % c[0])
        var texts: Array = items.filter(func(b): return b.kind == "text").map(func(b): return b.s)
        var m: Dictionary = f.tree_model()
        # KES-C-79: free points in the header chip, 重置 the header's side button.
        # KES-C-79: an acting button reads "点亮" + the talent point icon + the price.
        var btn: String = str(m.detail.button).split(" ")[0] if m.detail.look == "go" else str(m.detail.button)
        for s in [m.points_line, str(m.free), m.detail.name, btn, f.text("reset")] + m.wings.map(func(w): return w.text):
            check(texts.has(s), "tree %s: '%s' drawn" % [c[0], s])
        check(m.nodes.all(func(n): return texts.has(n.name)), "tree %s: every cell named" % c[0])
        check(texts.count("二选一") == 3, "tree %s: three pair tags" % c[0])
        if c[0] == "migrated":
            check(f.grow_notice == "天赋树已重做，已返还 18 点" and texts.has(f.grow_notice), "tree migrated: the banner (%s)" % f.grow_notice)
        f.back()
        probed += 1
    # The reset box.
    f.profile = Profile.normalize(light(body(20, 300), BUILDS.ambush))
    f.open_tree()
    f.tree_ask_reset()
    view.tick(1.0 / 60)
    await process_frame
    var texts: Array = view.ui_boxes.filter(func(b): return b.kind == "text").map(func(b): return b.s)
    check(f.tree_confirm and texts.has("重置天赋树？") and texts.has(f.tree_model().confirm_note), "the reset box drawn")
    check(probed == cases.size(), "every case probed (%d)" % probed)
    root.remove_child(view)
    view.free()

# ---- AC4: real forced exits ----

# A child Godot keeps lighting and resetting in fresh sub-folders and is SIGKILLed at a
# random moment, six times. Every folder must open as no profile, the seeded one (level 3,
# 60 coins), 锋利 lit (60 coins, 1 point spent) or reset (0 coins, dark, 3 points free).
func test_kill():
    var dir := fresh_dir("kill")
    var exe := OS.get_executable_path()
    var proj := ProjectSettings.globalize_path("res://")
    var rng := RandomNumberGenerator.new()
    rng.seed = 77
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

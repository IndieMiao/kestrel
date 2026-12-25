extends SceneTree
# C-33 headless tests: gear qualities and merging (docs/03 装备品质与合成).
#  - AC1: in the workshop, three copies of one template and quality merge into one a
#    quality higher (scrap fee); the higher copy is stronger in the real BattleSim
#    (gear_fx x quality_mult, purple and gold add gear_extra); gold cannot be merged again.
#  - AC2: too few copies or too little scrap is refused with the reason and nothing
#    changes (also on disk); a merge commit stopped at each step opens as before or after,
#    a replayed request never merges twice; a real child SIGKILLed while it keeps merging
#    (k06c_writer.gd) leaves only whole states: never the copies gone without the new one.
#  - AC3: drops repeat templates and every copy is booked (no automatic dismantling); real
#    1-1 runs through BattleFlow, the stock always equals the receipts.
#  - AC4: schema 3 (K06b) and schema 4 (KES-C-34 talent tree) files, one copy per template,
#    migrate to 5 and on (KES-C-60: the old slots end up on the lead): gear, scrap, tickets,
#    tavern and talents kept; the game opens them and plays on.
# KES-C-60: copies a hero wears cannot be dismantled; a merge may use one worn copy and its
# wearer gets the merged one. Fees are merge_scrap (3 / 6 / 12 / 24).
# Battles use the old timed-wave stages (tests/lib/wave_content.gd, as k06b does) so the
# numbers stay deterministic after KES-C-30's field mode.
#   godot --headless --path game --script res://tests/k06c_merge.gd
# Screenshots of the growth screen and the workshop (needs a display, e.g. xvfb-run):
#   godot --path game --script res://tests/k06c_merge.gd -- --shots /tmp/k06c
const Unlocks = preload("res://src/meta/unlocks.gd")
const BattleSim = preload("res://src/battle/battle_sim.gd")
const BattleFlow = preload("res://src/ui/battle_flow.gd")
const Content = preload("res://src/battle/battle_content.gd")
const WaveContent = preload("res://tests/lib/wave_content.gd")
const EnemyRows = preload("res://tests/lib/enemy_rows.gd")
const Profile = preload("res://src/meta/profile.gd")
const Progression = preload("res://src/meta/progression.gd")
const SaveStore = preload("res://src/meta/save_store.gd")
const ROOT := "user://k06c_test"
var failures := 0
var data: Dictionary
var cfg: Dictionary
var kills_mid_commit := 0
var shots_dir := ""

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    Unlocks.all_open = true      # KES-C-80: every feature open, no intros (tests/c80_unlocks.gd checks the opening)
    run.call_deferred()

func run():
    var args := OS.get_cmdline_user_args()
    var i := args.find("--shots")
    if i >= 0 and i + 1 < args.size():
        shots_dir = args[i + 1]
        DirAccess.make_dir_recursive_absolute(shots_dir)
    data = WaveContent.load_all()
    cfg = SaveStore.load_config()
    test_data()
    test_merge_rules()
    test_quality_in_battle()
    test_workshop_screen()
    test_refusals_on_disk()
    test_merge_faults()
    test_repeat_drops()
    test_migration_v3()
    await test_view()
    test_kill()
    wipe(ROOT)
    print("K06C_MERGE failures=%d" % failures)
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

# A body that has cleared 1-1 with the badge, the given stock and scrap.
func body(stock: Dictionary, scrap := 0) -> Dictionary:
    var b := Profile.fresh(data, cfg, "p-test")
    b.stages["pine_01"] = {"stars": {"clear": true, "hp": false, "time": false}, "first": true}
    b.gear.stock = {"twin": [1, 0, 0, 0, 0]}
    b.gear.stock.merge(stock.duplicate(true), true)
    b.wallet.scrap = scrap
    return Profile.normalize(b)

func rejected(r: Dictionary, before: Dictionary, code: String, what: String):
    check(not r.ok and r.code == code, "%s: refused with %s (got %s)" % [what, code, r.code])
    check(r.body == before, what + ": profile unchanged")

# First full-damage hit of Bruno's normal attack on a goblin standing in front.
func first_normal(opts: Dictionary) -> int:
    var c: Dictionary = data.duplicate(true)
    for id in c.battle.units:
        c.battle.units[id].speed = 0
        EnemyRows.set_cd(c, id, 999)     # KES-C-97: the units' skill rows
    var s = BattleSim.new(c, "pine_01", opts)
    for w in s.waves:
        w.spawned = true
        w.cleared = true
    s.waves.append({"index": s.waves.size(), "at_tick": 0, "units": {}, "pattern": "lanes", "spawned": true,
        "alive": 0, "cleared": false, "has_guard": false})
    s.barrels = []
    s.choice = "test"
    var m: Dictionary = s._make_enemy("goblin", s.center + Vector2(0, -150), s.waves.size() - 1)
    m.hp = 99999.0
    m.cd = 1000000
    s.mobs.append(m)
    s.waves[-1].alive += 1
    for i in range(600):
        s.step()
        for e in s.drain_events():
            if e.type == "damage" and e.source_id == "bruno" and e.tag == "normal" and is_equal_approx(float(e.coef), 1.0):
                return int(e.amount)
    return -1

# Stock agrees with the receipts (badge, drops, craft, merge, dismantle) and scrap with
# the spending; start is what the test body began with.
func stock_consistent(b: Dictionary, what: String, start_stock: Dictionary, start_scrap: int):
    var got := {}
    for id in start_stock:
        got[id] = Progression.stock_of({"gear": {"stock": start_stock}}, id, data)
    var put := func(id: String, q: int, k: int):
        if not got.has(id):
            got[id] = [0, 0, 0, 0, 0]
        got[id][q] += k
    var scrap := start_scrap
    for e in b.ledger:
        if e.first != "":
            put.call(e.first, 0, 1)
        for d in e.get("drops", []):
            put.call(d.gear, int(d.q), 1)
        scrap += int(e.get("scrap", 0))
    for o in b.ops:
        match str(o.op):
            "craft":
                put.call(o.gear, 0, 1)
                scrap -= int(o.scrap)
            "merge":
                put.call(o.gear, int(o.from), -int(o.used))
                put.call(o.gear, int(o.to), 1)
                scrap -= int(o.scrap)
            "dismantle":
                put.call(o.gear, int(o.q), -1)
                scrap += int(o.gain)
    var stock := {}
    for id in b.gear.stock:
        stock[id] = Progression.stock_of(b, id, data)
    check(stock == got and int(b.wallet.scrap) == scrap, "%s: stock %s / scrap %d match the receipts %s / %d" % [what, stock, b.wallet.scrap, got, scrap])
    check(Profile.check(b) == "", "%s: shape check (%s)" % [what, Profile.check(b)])

# ---- data ----

func test_data():
    var p: Dictionary = data.progression
    check(Progression.quality_count(data) == 5 and p.qualities.map(func(x): return str(x[1])) == ["白", "绿", "蓝", "紫", "金"], "five qualities white..gold")
    var mult: Array = p.quality_mult
    var rising := true
    for q in range(1, mult.size()):
        rising = rising and float(mult[q]) > float(mult[q - 1])
    check(mult.size() == 5 and float(mult[0]) == 1.0 and rising, "quality multipliers rise from 1.0: %s" % [mult])
    check(int(p.merge_count) == 3 and p.merge_scrap.size() == 4 and int(p.extra_from) == 3, "three to merge, four fees, extra from purple")
    for id in Progression.normal_pool(data):
        check(p.gear_extra.has(id), "purple+ extra for " + id)
        check(Progression.gear_fx_at(data, id, 2).extra.is_empty() and not Progression.gear_fx_at(data, id, 3).extra.is_empty(), id + ": extra only from purple")
    check(Progression.item_name(data, "edge", 2) == "锋刃·蓝", "item name")
    # A dismantled merge is always worth less than what went in (no scrap loop).
    for q in range(4):
        var inputs := 3 * Progression.salvage_value(body({}), data, q) + Progression.merge_fee(data, q)
        check(Progression.salvage_value(body({}), data, q + 1) < inputs, "quality %d: merge then dismantle loses scrap" % q)
    check(int(p.craft_cost) > Progression.salvage_value(body({}), data, 0), "forging costs more than a white copy gives back")

# ---- AC1 / AC2 rules ----

func worn(b: Dictionary, hero: String, slot: String, id: String, q: int) -> Dictionary:
    if not b.gear.worn.has(hero):
        b.gear.worn[hero] = {}
    b.gear.worn[hero][slot] = {"id": id, "q": q}
    return b

func test_merge_rules():
    check(Progression.merge_fee(data, 0) == 3 and Progression.merge_fee(data, 1) == 6, "KES-C-60 fees 3 / 6 / 12 / 24")
    var b := body({"edge": [3, 0, 0, 0, 0]}, 3)
    var r := Progression.merge(b, "m1", "edge", 0, data)
    check(r.ok and Progression.stock_of(r.body, "edge", data) == [0, 1, 0, 0, 0] and int(r.body.wallet.scrap) == 0, "3 white 锋刃 + 3 scrap -> 1 green")
    check(r.receipt.op == "merge" and r.receipt.from == 0 and r.receipt.to == 1 and r.receipt.used == 3 and r.receipt.scrap == 3
        and r.receipt.onto == "", "merge receipt %s" % [r.receipt])
    var again := Progression.merge(r.body, "m1", "edge", 0, data)
    check(again.ok and again.duplicate and again.body == r.body, "same request: the stored receipt, not twice")
    var snap: Dictionary = r.body.duplicate(true)
    rejected(Progression.merge(r.body, "m2", "edge", 1, data), snap, "count", "one green copy")
    check(Progression.merge(r.body, "m2", "edge", 1, data).args == [3, "锋刃·绿", 1], "count args: need, item, have")
    rejected(Progression.merge(body({"edge": [2, 0, 0, 0, 0]}, 99), "m3", "edge", 0, data), body({"edge": [2, 0, 0, 0, 0]}, 99), "count", "two white copies")
    rejected(Progression.merge(body({"edge": [3, 0, 0, 0, 0]}, 2), "m4", "edge", 0, data), body({"edge": [3, 0, 0, 0, 0]}, 2), "scrap", "2 scrap for a 3 fee")
    # KES-C-60: one worn copy may go in and its wearer gets the merged one; two worn may not.
    var wb := worn(body({"edge": [3, 0, 0, 0, 0]}, 3), "bruno", "weapon", "edge", 0)
    var wr := Progression.merge(wb, "mw", "edge", 0, data)
    check(wr.ok and wr.receipt.onto == "bruno" and wr.body.gear.worn.bruno.weapon == {"id": "edge", "q": 1} and Profile.check(wr.body) == "",
        "a worn white goes in: Bruno now wears the green")
    var w2 := worn(worn(body({"edge": [3, 0, 0, 0, 0]}, 3), "bruno", "weapon", "edge", 0), "penny", "weapon", "edge", 0)
    rejected(Progression.merge(w2, "m2w", "edge", 0, data), w2.duplicate(true), "worn", "two of the three worn")
    check(Progression.merge(w2, "m2w", "edge", 0, data).args == [3, "锋刃·白", 1], "worn args: need, item, free")
    rejected(Progression.merge(body({"edge": [0, 0, 0, 0, 9]}, 999), "m5", "edge", 4, data), body({"edge": [0, 0, 0, 0, 9]}, 999), "max_quality", "nine gold copies")
    rejected(Progression.merge(body({}, 99), "m6", "twin", 0, data), body({}, 99), "merge_badge", "the badge")
    rejected(Progression.merge(body({}, 99), "m7", "nope", 0, data), body({}, 99), "unknown", "unknown template")
    # White all the way to gold: 81 white copies and the four fees.
    var fees := 0
    for q in range(4):
        fees += Progression.merge_fee(data, q)
    var c := body({"plate": [81, 0, 0, 0, 0]}, fees)
    var n := 0
    for q in range(4):
        while Progression.count(c, "plate", q) >= 3:
            var m := Progression.merge(c, "up-%d" % n, "plate", q, data)
            n += 1
            if not m.ok and m.code == "scrap":
                break
            c = m.body
    check(n >= 4 and Progression.count(c, "plate", 1) + Progression.count(c, "plate", 2) + Progression.count(c, "plate", 3) + Progression.count(c, "plate", 4) > 0,
        "plate climbed by merging (%s, %d merges)" % [Progression.stock_of(c, "plate", data), n])
    stock_consistent(c, "white to gold", {"twin": [1, 0, 0, 0, 0], "plate": [81, 0, 0, 0, 0]}, fees)
    var g := body({"plate": [0, 0, 0, 3, 0]}, 999)
    var gm := Progression.merge(g, "to-gold", "plate", 3, data)
    check(gm.ok and Progression.count(gm.body, "plate", 4) == 1, "3 purple -> 1 gold")
    check(Progression.merge_block(gm.body, data, "plate", 4).code == "max_quality", "gold cannot be merged again")
    # Dismantle: one copy for (6 + 精炼) x (q + 1); a worn copy stays (KES-C-60).
    var d := worn(body({"boots": [1, 2, 0, 0, 0]}, 0), "bruno", "armor", "boots", 1)
    var x := Progression.dismantle(d, "d1", "boots", 1, data)
    check(x.ok and x.receipt.gain == 12 and int(x.body.wallet.scrap) == 12 and Progression.stock_of(x.body, "boots", data) == [1, 1, 0, 0, 0], "green 疾行靴 -> 12 scrap")
    x = Progression.dismantle(x.body, "d2", "boots", 0, data)
    check(x.ok and Progression.stock_of(x.body, "boots", data) == [0, 1, 0, 0, 0], "the spare white 疾行靴 dismantled")
    var keep: Dictionary = x.body
    rejected(Progression.dismantle(keep, "d3", "boots", 1, data), keep, "equipped", "the green 疾行靴 Bruno wears")
    var e := worn(body({"edge": [1, 0, 0, 0, 1]}, 0), "bruno", "weapon", "edge", 4)
    rejected(Progression.dismantle(e, "d6", "edge", 4, data), e, "equipped", "the gold 锋刃 in use")
    check(Progression.dismantle(e, "d7", "edge", 0, data).ok, "a spare white 锋刃 can be dismantled")
    var e2 := worn(body({"edge": [0, 0, 0, 0, 2]}, 0), "bruno", "weapon", "edge", 4)
    check(Progression.dismantle(e2, "d8", "edge", 4, data).ok, "one of two gold 锋刃 can go, the other stays in use")
    rejected(Progression.dismantle(d, "d4", "twin", 0, data), d, "keep_badge", "dismantle the badge")
    rejected(Progression.dismantle(d, "d5", "boots", 4, data), d, "none", "no gold copy")

# ---- AC1: the higher quality is stronger in the battle ----

func test_quality_in_battle():
    # 重甲 (KES-C-60): the wearer's max HP +30% x quality_mult; purple adds the wave heal.
    var hp: Array = []
    for q in range(5):
        var s = BattleSim.new(data, "pine_01", {"gear": ["plate"], "gear_q": {"plate": q}})
        hp.append(int(s.max_hp))
        check(int(s.max_hp) == 195 + roundi(160 * (1.0 + 0.3 * float(data.progression.quality_mult[q]))), "重甲·%s: %d HP" % [Progression.quality_name(data, q), s.max_hp])
        check((float(s.hmod("bruno", "wave_heal_pct", 0.0)) > 0.0) == (q >= 3), "重甲·%s: extra wave heal %s" % [Progression.quality_name(data, q), s.hmod("bruno", "wave_heal_pct", 0.0)])
    check(hp == [403, 422, 441, 465, 499], "重甲 white..gold HP %s (Bruno 208..304 + Penny 100 + Nick 95)" % [hp])
    # 锋刃: Bruno's normal attack grows with quality; purple also attacks faster.
    var hits: Array = []
    for q in range(5):
        hits.append(first_normal({"gear": ["edge"], "gear_q": {"edge": q}}))
    check(hits[0] == 28 and hits[1] < hits[2] and hits[2] < hits[3] and hits[3] < hits[4] and hits[1] > hits[0], "锋刃 white..gold Bruno normal %s" % [hits])
    var purple = BattleSim.new(data, "pine_01", {"gear": ["edge"], "gear_q": {"edge": 3}})
    check(is_equal_approx(float(purple.hmod("bruno", "interval_mult", 1.0)), 0.92), "锋刃·紫: attack interval x0.92")
    # 发条: cooldown multiplier closer to 0 with quality; purple adds skill damage.
    var cds: Array = []
    for q in range(5):
        var m := Progression.battle_mods(["spring"], {}, {"lead": "bruno", "aids": [null, null]}, data, {"spring": q})
        cds.append(snappedf(float(m.heroes.bruno.cd_mult), 0.001))
        check(is_equal_approx(float(m.heroes.bruno.skill_add), 0.10 if q >= 3 else 0.0), "发条·%d skill extra" % q)
    check(cds[0] == 0.85 and cds[4] < cds[3] and cds[3] < cds[2] and cds[2] < cds[1] and cds[1] < cds[0], "发条 cooldown %s" % [cds])
    # 疾行靴 gold: speed +30% and rally radius +6 (extra).
    var base = BattleSim.new(data, "pine_01", {})
    var gold = BattleSim.new(data, "pine_01", {"gear": ["boots"], "gear_q": {"boots": 4}})
    check(is_equal_approx(float(gold.hmod("bruno", "speed_add", 0.0)), 0.30) and is_equal_approx(float(gold.cfg.radius), float(base.cfg.radius) + 6), "疾行靴·金: +30% speed, radius +6")
    # Badges stay as they are whatever the table says.
    var tw := Progression.battle_mods(["twin"], {}, {"lead": "penny", "aids": [null, null]}, data, {"twin": 4})
    check(is_equal_approx(float(tw.heroes.penny.range_add), 0.15), "badges are not scaled")
    # KES-C-60: the loadout is the copy each hero wears, not the best in stock.
    var b := worn(body({"edge": [2, 0, 1, 0, 0]}), "bruno", "weapon", "edge", 0)
    var lo := Progression.loadout(b, data)
    check(lo.gear == {"bruno": {"edge": 0}}, "loadout: the white 锋刃 Bruno wears")

# ---- AC1 / AC2 through the workshop ----

func test_workshop_screen():
    var f = BattleFlow.new(WaveContent.load_all())
    f.profile = worn(body({"edge": [3, 0, 0, 0, 0]}, 10), "bruno", "weapon", "edge", 0)
    f.retry()
    var hit_before := roundi(float(f.sim.hmod("bruno", "normal_add", 0.0)) * 100)
    f.quit()
    var L: Dictionary = f.ui.layout
    # KES-C-79: 回据点, Bruno's card (his hero page), 工坊 (its L2).
    check(f.press(f.result_buttons().home.get_center(), 0) == "home" and f.press(BattleFlow.rect(L.home_heroes.lead).get_center(), 0) == "hero",
        "result: 回据点, the lead's card")
    check(f.hero_model().cards[0].name == "锋刃·白" and f.hero_slots("bruno")[0].name == "锋刃·白", "hero page: white 锋刃, on Bruno")
    check(f.press(f.layout("hero_ws").get_center(), 0) == "workshop" and f.overlay == "workshop", "英雄: 工坊 opens the workshop")
    var m: Dictionary = f.workshop_model()
    check(m.cells.size() == 20 and m.cells[0].name == "锋刃·白" and m.cells[0].count == 3 and m.cells[0].mergeable and m.cells[0].equipped, "grid: 3 white 锋刃, mergeable, equipped")
    check(m.info == "锻材 10" and m.qualities == ["白", "绿", "蓝", "紫", "金"], "workshop info %s" % m.info)
    check(f.press(BattleFlow.rect(L.ws_merge).get_center(), 0) == "rejected" and f.grow_notice == "先选一格装备", "merge with nothing selected")
    check(f.press(BattleFlow.rect(L.ws_cells[0]).get_center(), 0) == "select", "select white 锋刃")
    m = f.workshop_model()
    check(m.detail.begins_with("锋刃·白 ×3：普攻 +15%") and m.detail.find("3 件合成 锋刃·绿：普攻 +21%") > 0 and m.merge_text == "合成 -3 锻材" and m.can_merge,
        "detail shows now and after: %s" % m.detail)
    var rev: int = f.profile.rev
    check(f.press(BattleFlow.rect(L.ws_merge).get_center(), 0) == "merge", "merge")
    check(f.grow_notice == "3 件锋刃·白合成了锋刃·绿，锻材 -3，布鲁诺换上了新的一件" and f.grow_notice_ok, "merge notice: %s" % f.grow_notice)
    check(Progression.stock_of(f.profile, "edge", data) == [0, 1, 0, 0, 0] and f.scrap() == 7 and f.profile.rev == rev + 1
        and f.profile.gear.worn.bruno.weapon == {"id": "edge", "q": 1}, "one commit: 1 green on Bruno, 7 scrap")
    check(f.ws_sel == {"id": "edge", "q": 1}, "selection follows the new copy")
    # Too few copies: the reason, nothing changes.
    var before: Dictionary = f.profile.duplicate(true)
    check(f.press(BattleFlow.rect(L.ws_merge).get_center(), 0) == "rejected" and f.grow_notice == "材料不足：需要 3 件锋刃·绿，现有 1 件" and not f.grow_notice_ok,
        "too few: %s" % f.grow_notice)
    check(f.profile == before, "refused: profile unchanged")
    # Gold: no merge, ever.
    check(f.press(BattleFlow.rect(L.ws_cells[4]).get_center(), 0) == "select" and f.workshop_model().detail.ends_with("已是最高品质"), "gold detail")
    check(f.press(BattleFlow.rect(L.ws_merge).get_center(), 0) == "rejected" and f.grow_notice == "锋刃·金 已是最高品质，不能再合成", "gold refused: %s" % f.grow_notice)
    check(f.press(BattleFlow.rect(L.ws_dismantle).get_center(), 0) == "rejected" and f.grow_notice == "没有锋刃·金", "dismantle none: %s" % f.grow_notice)
    check(f.press(BattleFlow.rect(L.ws_cells[1]).get_center(), 0) == "select" and f.press(BattleFlow.rect(L.ws_dismantle).get_center(), 0) == "rejected"
        and f.grow_notice == "锋刃·绿 都穿在英雄身上，先卸下再拆解", "the worn copy kept: %s" % f.grow_notice)
    check(f.press(Vector2(700, 1270), 0) == "blocked", "a miss is swallowed")
    check(f.press(f.layout("page_back").get_center(), 0) == "back" and f.overlay == "hero" and f.grow_notice == "", "返回 goes to the hero page, the workshop line cleared")
    check(f.hero_slots("bruno")[0].name == "锋刃·绿" and f.hero_model().cards[0].name == "锋刃·绿" and roundi(float(f.hero_stats("bruno").mods.normal_add) * 100) == 21,
        "hero page: green 锋刃 on Bruno, +21%%")
    f.back()
    f.retry()
    check(f.sim.opts.gear == {"bruno": {"edge": 1}} and roundi(float(f.sim.hmod("bruno", "normal_add", 0.0)) * 100) == 21 and hit_before == 15, "next battle uses the green copy")
    stock_consistent(f.profile, "workshop", {"twin": [1, 0, 0, 0, 0], "edge": [3, 0, 0, 0, 0]}, 10)

# AC2 on a real save folder: refusals write nothing; a merge is one commit.
func test_refusals_on_disk():
    var dir := fresh_dir("refuse")
    var f = BattleFlow.new(WaveContent.load_all(), {}, ROOT.path_join("settings.cfg"), dir)
    f.profile = body({"spring": [2, 3, 0, 0, 0]}, 5)
    f.save()
    f.quit()
    f.open_home()
    f.open_hero("bruno")
    f.open_workshop()
    var before: Dictionary = f.profile.duplicate(true)
    var L: Dictionary = f.ui.layout
    f.press(BattleFlow.rect(L.ws_cells[5]).get_center(), 0)      # 发条·白 x2
    check(f.press(BattleFlow.rect(L.ws_merge).get_center(), 0) == "rejected" and f.grow_notice == "材料不足：需要 3 件发条·白，现有 2 件", "2 white: %s" % f.grow_notice)
    f.press(BattleFlow.rect(L.ws_cells[6]).get_center(), 0)      # 发条·绿 x3, fee 6
    check(f.press(BattleFlow.rect(L.ws_merge).get_center(), 0) == "rejected" and f.grow_notice == "锻材不足：需要 6，现有 5", "5 scrap: %s" % f.grow_notice)
    check(f.profile == before and open(dir, false).body == before, "refusals: profile and file unchanged")
    f.press(BattleFlow.rect(L.ws_cells[5]).get_center(), 0)
    check(f.press(BattleFlow.rect(L.ws_dismantle).get_center(), 0) == "dismantle" and f.grow_notice == "已拆解发条·白，锻材 +6" and f.scrap() == 11, "dismantle: +6")
    f.press(BattleFlow.rect(L.ws_cells[6]).get_center(), 0)
    check(f.press(BattleFlow.rect(L.ws_merge).get_center(), 0) == "merge" and Progression.stock_of(f.profile, "spring", data) == [1, 0, 1, 0, 0] and f.scrap() == 5, "3 green -> blue")
    check(open(dir, false).body == f.profile, "the file equals the live profile")
    var g = BattleFlow.new(WaveContent.load_all(), {}, ROOT.path_join("settings.cfg"), dir)
    check(g.profile == f.profile and g.save_notice == "", "restart: the same profile")

# ---- AC2: SAVE-01 for merging ----

func test_merge_faults():
    for fault in ["tmp_partial", "tmp_written", "backup_copied", "write_fail"]:
        var dir := fresh_dir("merge_" + fault)
        var f = BattleFlow.new(WaveContent.load_all(), {}, ROOT.path_join("settings.cfg"), dir)
        f.profile = body({"edge": [3, 0, 0, 0, 0]}, 3)
        f.save()
        var before: Dictionary = f.profile.duplicate(true)
        var req: String = "req-" + fault
        var r := Progression.merge(f.profile, req, "edge", 0, data)
        f.store.fault = fault
        var w: Dictionary = f.store.commit(r.body)
        check(not w.ok, fault + ": commit interrupted")
        var after: Dictionary = r.body.duplicate(true)
        after.rev = before.rev + 1
        var o := open(dir)
        var b: Dictionary = o.body
        var lost: bool = fault in ["tmp_partial", "write_fail"]
        check(b == (before if lost else Profile.normalize(after)), "%s: opens as the state %s the merge" % [fault, "before" if lost else "after"])
        check(o.notice == "", fault + ": not a damaged save")
        var whites := Progression.count(b, "edge", 0)
        var greens := Progression.count(b, "edge", 1)
        check((whites == 3 and greens == 0 and int(b.wallet.scrap) == 3) or (whites == 0 and greens == 1 and int(b.wallet.scrap) == 0),
            "%s: either nothing taken or all taken and the green given (stock %s, scrap %d)" % [fault, b.gear.stock, b.wallet.scrap])
        # The game restarts and the same request is sent again.
        var again := Progression.merge(b, req, "edge", 0, data)
        check(again.ok and again.duplicate == (not lost), "%s: replay is %s" % [fault, "the merge" if lost else "a duplicate"])
        check(Progression.stock_of(again.body, "edge", data) == [0, 1, 0, 0, 0] and int(again.body.wallet.scrap) == 0, "%s: merged once, paid once" % fault)
        check(Progression.merge(again.body, "req-new", "edge", 0, data).code == "count", fault + ": a second tap cannot merge again")

# ---- AC3: repeated drops ----

func test_repeat_drops():
    var b := body({}, 4)
    var s := Profile.settle(b, "run-r", {"stage": "pine_01", "outcome": "victory", "gold": 0, "xp": 0, "stars": {}, "drops": ["boots", "boots", "boots"]}, "twin", cfg, data)
    check(Progression.stock_of(s.body, "boots", data) == [3, 0, 0, 0, 0] and s.receipt.scrap == 0 and int(s.body.wallet.scrap) == 4, "three 疾行靴 drops: three white copies, nothing dismantled")
    check(s.receipt.drops.map(func(d): return d.new) == [true, false, false], "first copy marked new")
    # A first clear: the badge as one white copy, the recruitment tickets beside it (KES-C-35).
    var nb := Profile.fresh(data, cfg, "p-first")
    var fc := Profile.settle(nb, "run-f", {"stage": "pine_01", "outcome": "victory", "gold": 0, "xp": 0, "stars": {}, "drops": []}, "twin", cfg, data)
    check(fc.receipt.first == "twin" and Progression.stock_of(fc.body, "twin", data) == [1, 0, 0, 0, 0] and int(fc.receipt.tickets) > 0
        and Profile.check(fc.body) == "", "first clear: white 双翼徽记 in stock, %d tickets" % int(fc.receipt.tickets))
    check(Progression.merge(s.body, "r-m", "boots", 0, data).code == "", "three dropped copies can be merged")
    # Real 1-1 runs through the flow until some template dropped twice.
    var dir := fresh_dir("drops")
    var f = BattleFlow.new(WaveContent.load_all(), {}, ROOT.path_join("settings.cfg"), dir)
    var dropped := {}
    var runs := 0
    var rush: Rect2 = BattleFlow.rect(f.ui.layout.choice_cards.rush)
    while runs < 12 and (dropped.is_empty() or dropped.values().max() < 2):
        # KES-C-66: no time limit; a cap for the test only.
        for i in range(20000):
            if f.overlay == "choice":
                f.press(rush.get_center(), 0)
            f.step()
            if f.overlay == "result":
                break
        var m: Dictionary = f.result_model()
        for d in f.receipt.drops:
            dropped[d.gear] = int(dropped.get(d.gear, 0)) + 1
        check(m.drops.size() == f.sim.drops().size(), "run %d: every drop booked" % runs)
        runs += 1
        f.retry()
    var twice: Array = dropped.keys().filter(func(id): return dropped[id] >= 2)
    check(not twice.is_empty(), "a template dropped twice within %d runs: %s" % [runs, dropped])
    for id in dropped:
        check(Progression.count(f.profile, id, 0) == int(dropped[id]), "%s: %d drops = %d white copies" % [id, dropped[id], Progression.count(f.profile, id, 0)])
    stock_consistent(f.profile, "real drops", {}, 0)
    check(open(dir, false).body == f.profile, "the file equals the live profile")
    print("K06C_DROPS runs=%d dropped=%s" % [runs, dropped])

# ---- AC4: schema 3 -> 4 -> 5 and 4 -> 5 ----

func test_migration_v3():
    var v3 := Profile.fresh(data, cfg, "p-old")
    v3.erase("talent_refund")
    v3.schema = 3
    v3.rev = 12
    v3.gear = {"owned": ["twin", "edge", "plate", "retired_gear"], "equipped": {"weapon": "edge", "armor": "plate", "badge": "twin"}}
    v3.wallet = {"coins": 333, "scrap": 37}
    v3.level = 3
    v3.xp = 40
    v3.talents = {"forge": 1}
    v3.stages["pine_01"] = {"stars": {"clear": true, "hp": true, "time": false}, "first": true}
    v3.ops = [{"req": "old-1", "op": "craft", "gear": "edge", "scrap": 24, "coins": 0, "xp": 0}]
    var m := Profile.migrate(v3, data, "p-new")
    var b: Dictionary = m.body
    check(m.ok and m.from == 3 and b.schema == Profile.SCHEMA, "3 -> 8")
    check(b.gear.stock == {"twin": [1, 0, 0, 0, 0], "edge": [1, 0, 0, 0, 0], "plate": [1, 0, 0, 0, 0], "retired_gear": [1, 0, 0, 0, 0]}
        and not b.gear.has("owned"), "every owned template one white copy, an unknown one too")
    var lead := str(b.team.lead)
    check(b.gear.worn == {lead: {"weapon": {"id": "edge", "q": 0}, "armor": {"id": "plate", "q": 0}, "badge": {"id": "twin", "q": 0}}}
        and b.gear.equipped_v6 == {"weapon": "edge", "armor": "plate", "badge": "twin"}, "KES-C-60: the old slots on the lead %s" % lead)
    var per := int(data.progression.talent_tree.migrate_points_per_rank)
    check(b.wallet == {"coins": 333, "scrap": 37} and b.level == 3 and b.xp == 40 and b.ops.size() == 1, "scrap, coins, level, receipts as they were")
    check(b.talents.is_empty() and int(b.talent_refund) == per and b.talents_v3 == {"forge": 1}, "the old 精炼 rank comes back as a talent point (KES-C-34 step)")
    check(Profile.check(b) == "", "migrated body passes the check")
    var long := b.duplicate(true)
    long.gear.stock.edge = [0, 0, 0, 0, 0, 1]
    check(Profile.check(long) == "gear.stock.edge", "a stock row longer than five qualities is a damaged save")
    # K07b fields (KES-C-35) ride through untouched: recruitment tickets and the tavern state.
    var k7 := v3.duplicate(true)
    k7.wallet.blue = 17
    k7.tavern = {"pity": {"blue": {"miss_high": 3, "miss_ur": 41}}, "universal": {"SR": 1, "SSR": 0, "UR": 0},
        "orders": [], "placed": []}
    k7.ledger = [{"run": "run-old", "stage": "pine_01", "outcome": "victory", "coins": 164, "xp": 20, "first": "twin",
        "first_key": "p-old/pine_01/first", "drops": [{"gear": "edge", "new": true, "scrap": 0}], "scrap": 0, "tickets": 17}]
    var m7 := Profile.migrate(k7, data, "p")
    check(m7.ok and m7.body.wallet == {"coins": 333, "scrap": 37, "blue": 17} and m7.body.tavern == k7.tavern
        and m7.body.ledger == k7.ledger and Profile.check(m7.body) == "", "3 -> 5 keeps the tickets, the tavern state and old receipts")
    # A KES-C-34 schema 4 body (talent tree lit, refund points) -> 5: talents untouched; KES-C-77
    # (schema 8) then moves the old tree aside, so it ends dark with the refund points kept.
    var v4 := v3.duplicate(true)
    v4.schema = 4
    v4.talents = {"strike": 1, "cast": 1}
    v4.talent_refund = 2
    v4.wallet.blue = 9
    v4.tavern = k7.tavern.duplicate(true)
    var m4 := Profile.migrate(v4, data, "p")
    var b4: Dictionary = m4.body
    check(m4.ok and m4.from == 4 and b4.schema == Profile.SCHEMA and b4.talents_v7 == v4.talents and b4.talents.is_empty() and int(b4.talent_refund) == 2
        and b4.wallet == {"coins": 333, "scrap": 37, "blue": 9} and b4.tavern == v4.tavern, "4 -> 8: refund points, tickets, tavern untouched")
    check(b4.gear.stock == b.gear.stock and b4.gear.worn == b.gear.worn and Profile.check(b4) == "", "4 -> 8: the same white copies and slots")
    var bad := v3.duplicate(true)
    bad.gear.equipped.weapon = "spring"
    check(not Profile.migrate(bad, data, "p").body.gear.worn[lead].has("weapon"), "an equipped template not owned is taken off, not invented")
    # On disk, through the game.
    var dir := fresh_dir("v3")
    var store := SaveStore.new(dir)
    var raw := store.encode(v3)
    var w := FileAccess.open(dir.path_join("profile.sav"), FileAccess.WRITE)
    w.store_string(raw)
    w.close()
    var f = BattleFlow.new(WaveContent.load_all(), {}, ROOT.path_join("settings.cfg"), dir)
    check(f.save_notice == "" and f.profile.schema == Profile.SCHEMA and f.profile.rev == 13 and f.scrap() == 37, "the game opens the old file (rev 13, 37 scrap)")
    check(FileAccess.get_file_as_string(dir.path_join("profile.schema3")) == raw, "original schema 3 file kept once")
    # KES-C-61: level 3 is +6% max HP on each hero (170 + 106 + 101); KES-C-60: 重甲 +30% on the lead (160 x 1.06 x 1.3 = 220).
    check(f.sim.opts.gear == {lead: {"edge": 0, "plate": 0, "twin": 0}} and f.sim.opts.level == 3 and f.sim.max_hp == 427,
        "first battle: the old set on the lead (%d HP)" % f.sim.max_hp)
    f.quit()
    f.open_home()
    check(f.hero_slots(lead)[0].name == "锋刃·白" and f.home_model().team[1].slots[0].name == "锋刃·白", "home shows the migrated gear")
    # A retired template still worn (content rollback): the hero page and putting on another do not crash.
    var r: Dictionary = f.profile.duplicate(true)
    r.gear.stock.retired_gear = [1, 0, 0, 0, 0]
    r.gear.worn[lead].weapon = {"id": "retired_gear", "q": 0}
    f.profile = r
    check(f.hero_slots(lead)[0].gear == "" and f.open_hero(lead) == "hero" and f.hero_gear_tap("edge") == "equip"
        and f.profile.gear.worn[lead].weapon == {"id": "edge", "q": 0}, "unknown worn template: shown empty, replaced")
    f.open_workshop()
    check(f.workshop_model().cells[0].count == 1, "workshop shows the migrated copy")
    var g = BattleFlow.new(WaveContent.load_all(), {}, ROOT.path_join("settings.cfg"), dir)
    check(g.profile == f.profile and g.save_notice == "", "second open: no migration, same profile")
    # A schema 4 file on disk opens the same way and keeps the original once.
    var dir4 := fresh_dir("v4")
    var raw4 := SaveStore.new(dir4).encode(v4)
    var w4 := FileAccess.open(dir4.path_join("profile.sav"), FileAccess.WRITE)
    w4.store_string(raw4)
    w4.close()
    var f4 = BattleFlow.new(WaveContent.load_all(), {}, ROOT.path_join("settings.cfg"), dir4)
    check(f4.save_notice == "" and f4.profile.schema == Profile.SCHEMA and f4.profile.talents_v7 == v4.talents and Progression.count(f4.profile, "edge", 0) == 1
        and FileAccess.get_file_as_string(dir4.path_join("profile.schema4")) == raw4, "the game opens a schema 4 file, original kept")

# ---- view ----

func test_view():
    var view = load("res://scenes/battle.tscn").instantiate()
    view.manual = true
    view.save_dir = ""
    root.add_child(view)
    var f = view.flow
    f.profile = worn(body({"edge": [3, 1, 1, 1, 1], "boots": [0, 0, 0, 0, 2]}, 50), "bruno", "weapon", "edge", 4)
    f.quit()
    f.open_home()
    f.open_hero("bruno")
    view.tick(1.0 / 60)
    await process_frame
    check(view.layer_log.size() == view.LAYERS.size(), "hero page with qualities drawn")
    await shot(view, "hero")
    f.open_workshop()
    f.ws_select("edge", 0)
    view.tick(1.0 / 60)
    await process_frame
    check(view.layer_log.size() == view.LAYERS.size() and f.overlay == "workshop", "workshop drawn")
    await shot(view, "workshop_select")
    f.ws_merge()
    view.tick(1.0 / 60)
    await process_frame
    await shot(view, "workshop_merged")
    f.ws_select("edge", 4)
    f.ws_merge()
    view.tick(1.0 / 60)
    await process_frame
    await shot(view, "workshop_gold_refused")
    f.back()
    view.tick(1.0 / 60)
    await process_frame
    await shot(view, "hero_after")
    root.remove_child(view)
    view.free()

func shot(view, name: String):
    if shots_dir == "" or DisplayServer.get_name() == "headless":
        return
    view.queue_redraw()
    await RenderingServer.frame_post_draw
    var img: Image = root.get_texture().get_image()
    var path := "%s/%s.png" % [shots_dir, name]
    img.save_png(path)
    print("SHOT ", path)

# ---- AC2: real forced exits while merging ----

# A child Godot keeps merging in fresh sub-folders (seed three white 锋刃, one on Bruno, and 3
# scrap, then merge) and is SIGKILLed at a random moment, six times. Every folder must open as
# no profile, the seeded one or the merged one (Bruno then wears the green).
func test_kill():
    var dir := fresh_dir("kill")
    var exe := OS.get_executable_path()
    var proj := ProjectSettings.globalize_path("res://")
    var rng := RandomNumberGenerator.new()
    rng.seed = 33
    var seen := {"none": 0, "seeded": 0, "merged": 0}
    for i in range(6):
        var sub := dir.path_join("k%d" % i)
        DirAccess.make_dir_recursive_absolute(sub)
        var pid := OS.create_process(exe, ["--headless", "--path", proj, "--script", "res://tests/k06c_writer.gd", "--",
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
            var st := Progression.stock_of(b, "edge", data)
            var state := "none"
            if int(b.rev) == 2:
                state = "merged"
                check(st == [0, 1, 0, 0, 0] and int(b.wallet.scrap) == 0 and b.ops.size() == 1 and b.gear.worn.bruno.weapon == {"id": "edge", "q": 1},
                    "kill %d/%s: merged and paid once (%s)" % [i, d, st])
            elif int(b.rev) == 1:
                state = "seeded"
                check(st == [3, 0, 0, 0, 0] and int(b.wallet.scrap) == 3 and b.ops.is_empty() and b.gear.worn.bruno.weapon == {"id": "edge", "q": 0}, "kill %d/%s: seeded, nothing taken (%s)" % [i, d, st])
            else:
                check(int(b.rev) == 0 and Progression.total(b, "edge") == 0, "kill %d/%s: nothing committed yet" % [i, d])
            seen[state] += 1
    check(seen.merged >= 6, "every writer merged at least once: %s" % [seen])
    print("K06C_KILL kills=6 folders=%s tmp_left_at_kill=%d" % [seen, kills_mid_commit])

extends SceneTree
# KES-C-132 props, shrines and loot on the ground of the chapter's dungeons (src/battle/dungeon_loot.gd,
# dungeon.json props):
#   - placing: the jungle stages have leaf piles, camp trash and at most one locked chest; the dungeon
#     stages trash, crates (taken out of the map's crate obstacles: their tiles are floor again) and
#     bone piles; counts inside the table's ranges; one or two shrines of different kinds, none in the
#     start room; nothing in the boss arena; the lab's stages and options.props false have none; the
#     same map seed places the same props;
#   - a hero with no enemy in the circle walks to a prop in it and opens it with its normal attack
#     (trash takes two hits); with an enemy in the circle it fights the enemy and leaves the prop;
#   - drops land on the ground and are picked up by walking over them: coins in the run's coins,
#     herbs heal, an item joins the haul; a locked chest opens only once its room's packs are gone and
#     gives an item at least blue at the stage's drop level; a victory picks up what is still lying;
#   - the trash's goblin climbs out and chases (one more enemy to clear); the bone pile's skeleton
#     gives coins while the game has no skeleton;
#   - shrines: touching one puts its 30 s boon on every living hero (伤害 / 攻速移速 / 受伤 / 金币 ×2),
#     the HUD lists it with the seconds left, the battle never pauses, and it runs out after 30 s;
#   - the result's haul: Profile.settle books the items into the bag (a loss keeps them; with
#     keep_on_defeat off the loss keeps nothing), a full bag and stash sells the white and blue ones for
#     coins and the receipt says how many and for how much; a run booked twice gives nothing twice;
#   - the same run seed gives the same drops;
#   - a real 0.6.0 save (tests/fixtures/c122_profile_060.sav) opens without a notice, a run with a
#     haul is booked on it, and after a restart the items are in its bag and the rest is as it was;
#   - the game's view (scenes/battle.tscn) draws the props, a drop, a shrine and its boon chip (clear of
#     the boss bar, gone under the result) and the result's 本局拾取.
#   godot --headless --path game --script res://tests/c132_loot.gd
const DungeonSim = preload("res://src/battle/dungeon_sim.gd")
const DungeonGen = preload("res://src/battle/dungeon_gen.gd")
const DungeonLoot = preload("res://src/battle/dungeon_loot.gd")
const Content = preload("res://src/battle/battle_content.gd")
const Combat = preload("res://src/battle/combat.gd")
const Profile = preload("res://src/meta/profile.gd")
const Gear = preload("res://src/meta/gear.gd")
const BattleFlow = preload("res://src/ui/battle_flow.gd")
const Unlocks = preload("res://src/meta/unlocks.gd")
const Play = preload("res://tests/lib/c39_play.gd")
const HeroPath = preload("res://tests/lib/hero_path.gd")
const SaveStore = preload("res://src/meta/save_store.gd")
const UiProbe = preload("res://tests/lib/ui_probe.gd")
const ROOT := "user://c132"
var failures := 0
var data: Dictionary

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    Unlocks.all_open = true
    data = Content.load_all()
    test_place()
    test_open()
    test_fight_first()
    test_chest()
    test_spawn()
    test_shrines()
    test_shrine_revive()
    test_sweep_and_seed()
    test_settle()
    test_save_060()
    test_view.call_deferred()

func finish():
    print("C132_LOOT failures=", failures)
    quit(1 if failures else 0)

# ---- the game's view draws it all ----

func test_view():
    var v = load("res://scenes/battle.tscn").instantiate()
    v.manual = true
    v.save_dir = ""
    v.settings_path = ROOT.path_join("view_settings.cfg")
    v.home_at_start = false
    root.add_child(v)
    await process_frame
    var f = v.flow
    f.next_seed = 2
    f.new_run("pine_01")
    var s = f.sim
    v.tick(1.0 / 60.0)
    var lv = s.props.filter(func(x): return x.kind == "leaves")[0]
    put(s, lv.p + Vector2(60, 0))
    quiet(s, lv.p)
    s.ground.append({"kind": "gear", "item": items(1, 2)[0], "id": 970, "p": lv.p + Vector2(0, 160), "from": lv.p, "ready": 1 << 30, "prop": lv.id})
    for i in range(30):
        v.tick(1.0 / 60.0)
    v.queue_redraw()
    await process_frame
    check(v.lprops_drawn > 0 and v.drops_drawn > 0, "the view draws props (%d) and a drop on the ground (%d)" % [v.lprops_drawn, v.drops_drawn])
    var sh = s.shrines[0]
    put(s, sh.p)
    for i in range(30):
        v.tick(1.0 / 60.0)
    v.queue_redraw()
    await process_frame
    check(v.shrines_drawn > 0 and v.boons_drawn == 1, "the shrine is drawn and its boon chip is on the HUD (%d, %d)" % [v.shrines_drawn, v.boons_drawn])
    var bm: Array = f.hud().boons
    check(bm.size() == 1 and str(bm[0].text).contains(str(bm[0].name)) and int(bm[0].left_s) <= 30, "the chip names the boon and its seconds (%s)" % [bm[0].text if not bm.is_empty() else ""])
    check(bm.is_empty() or not Rect2(bm[0].rect).intersects(BattleFlow.rect(f.ui.layout.boss_bar).grow(12)), "the chip stays clear of the boss bar")
    # KES-C-129's level-up lines stack from layout.hero_toast; three of them stay above the chips.
    var ht: Rect2 = BattleFlow.rect(f.ui.layout.hero_toast)
    var three := Rect2(ht.position, Vector2(ht.size.x, ht.size.y * 3 + 12))
    check(bm.is_empty() or not Rect2(bm[0].rect).intersects(three), "the chip stays clear of three level-up lines (%s, %s)" % [bm[0].rect if not bm.is_empty() else "", three])
    f.quit()
    for i in range(10):
        v.tick(1.0 / 60.0)
    v.queue_redraw()
    await process_frame
    check(f.overlay == "result" and v.haul_drawn and not f.result_model().haul.is_empty(), "the result draws 本局拾取")
    check(f.hud().boons.is_empty(), "no boon chip over the result")
    DirAccess.remove_absolute(v.settings_path)
    await test_result_layout()
    finish()

# Fills the flow's bag and stash, so the items this run picks up go over them.
func fill_bag(f):
    var rng := RandomNumberGenerator.new()
    rng.seed = 7
    while Gear.g(f.profile).bag.size() < Gear.bag_size(data) or Gear.g(f.profile).stash.size() < Gear.stash_size(data):
        Gear.give(f.profile, Gear.roll_item(rng, data, {"level": 2, "q": 0}), data)

func probe(v, what: String):
    v.queue_redraw()
    await process_frame
    await process_frame
    for bad in UiProbe.inside(v, 24, v.ui_overlay_from, 4):
        check(false, "%s: %s" % [what, bad])

# Review V-376: the result says how many items a full bag sold and for how many coins, in both forms
# (the strip; the chip when a first clear's 新功能 strip and slot line fill the panel), every text in
# its frame at 24 px or more; a sold item is drawn struck through; a loss adds no explanatory line.
func test_result_layout():
    for first in [false, true]:
        var v = load("res://scenes/battle.tscn").instantiate()
        v.manual = true
        v.save_dir = ""
        v.settings_path = ROOT.path_join("layout_settings.cfg")
        root.add_child(v)
        v.ui_probe = true
        await process_frame
        var f = v.flow
        for st in ["pine_01", "pine_02", "pine_03"] + ([] if first else ["pine_04"]):
            f.profile.stages[st] = {"stars": {"clear": true, "hp": true, "time": false}, "first": true}
        f.profile.team_slots = 2 if first else 3
        f._apply_profile()
        fill_bag(f)
        f.new_run("pine_04")
        f.sim.picked.items = items(3, 0)
        f.sim.picked.gold = 12
        f.sim._grant("pick:1", 12)
        f.sim.tick_count = 1800
        f.sim._finish("victory", "clear")
        f.step()
        if f.showing():
            f.show.skip_all()
        var m: Dictionary = f.result_model().haul
        var what := "1-4 %s, full bag" % ("first clear (新功能, slot line)" if first else "replay")
        var rm: Dictionary = f.result_model()
        check(int(rm.pick_gold) == 12 and int(rm.win_gold) == int(Content.find_stage(data.battle, "pine_04").dungeon.pay.win),
            "%s: the coins picked up are their own part of the coins, not the win's (%d, %d)" % [what, int(rm.pick_gold), int(rm.win_gold)])
        check(int(m.sold) == 3 and int(m.sold_coins) > 0, "%s: three sold (%d for %d)" % [what, int(m.sold), int(m.sold_coins)])
        await probe(v, what)
        var inner: Rect2 = v.frame_inner("panel", BattleFlow.rect(f.ui.layout.result_panel))
        check(inner.grow(0.5).encloses(v._kit_view.chips_rect), "%s: the reward chips stay inside the panel (%s in %s)" % [what, v._kit_view.chips_rect, inner])
        if first:
            check(bool(m.chip) and str(m.chip_text).contains("卖3") and str(m.chip_text).contains(str(m.sold_coins)), "%s: the chip says how many and for how much (%s)" % [what, m.chip_text])
        else:
            check(not bool(m.chip) and v.haul_drawn and v.haul_sold_drawn == 3 and str(m.sold_line).contains("3") and str(m.sold_line).contains(str(m.sold_coins)),
                "%s: the strip, three struck through, the sold line (%s; chip %s, drawn %s, struck %d)" % [what, m.sold_line, m.chip, v.haul_drawn, v.haul_sold_drawn])
        v.queue_free()
    # A loss: the strip lists what was kept, no line explaining it.
    var v2 = load("res://scenes/battle.tscn").instantiate()
    v2.manual = true
    v2.save_dir = ""
    v2.settings_path = ROOT.path_join("layout_settings.cfg")
    root.add_child(v2)
    v2.ui_probe = true
    await process_frame
    var g = v2.flow
    g.new_run("pine_01")
    g.sim.picked.items = items(1, 1)
    g.quit()
    var hm: Dictionary = g.result_model().haul
    check(hm.items.size() == 1 and not hm.has("kept_line"), "a loss: the haul listed, no explanatory line")
    await probe(v2, "1-1 quit")
    for b in v2.ui_boxes:
        if b.kind == "text":
            check(not str(b.get("s", "")).contains("失败也保留"), "no 失败也保留 line on the result")
    v2.queue_free()

func sim(stage: String, seed := 1, opts := {}, content := {}):
    var o := {"dungeon_seed": seed, "team": Play.stage_team(stage, data), "heroes": HeroPath.stage_heroes(stage, data), "seed": seed}
    o.merge(opts, true)
    var s := DungeonSim.new(content if not content.is_empty() else data, stage, o)
    s.step()
    return s

func kinds(s) -> Dictionary:
    var n := {}
    for p in s.props:
        n[p.kind] = int(n.get(p.kind, 0)) + 1
    return n

func in_range(n: int, k: String) -> bool:
    var c: Array = data.dungeon.props.kinds[k].count
    return n >= int(c[0]) and n <= int(c[1])

# The squad (rally point and heroes) put at p.
func put(s, p: Vector2):
    s.center = p
    s.goal = p
    for h in s.heroes:
        h.p = p + Vector2(0, 20)

# Every enemy but one far away taken off the map (the run does not end; the one left stays idle).
func quiet(s, p: Vector2):
    var far = null
    for m in s.mobs:
        if far == null or m.p.distance_to(p) > far.p.distance_to(p):
            far = m
    s.mobs = [far]
    far.ai = "idle"
    far.p = DungeonGen.resolve(s.map, far.p, 20.0)
    far.home = far.p
    check(far.p.distance_to(p) > 900.0, "the one enemy left is far from the squad")

func run_ticks(s, n: int) -> Array:
    var ev: Array = []
    for i in range(n):
        if s.outcome != "":
            break
        s.step()
        ev.append_array(s.drain_events())
    return ev

func count(ev: Array, type: String) -> int:
    return ev.filter(func(e): return e.type == type).size()

# ---- placing ----

func test_place():
    for st in ["pine_01", "pine_02", "pine_04"]:
        for sd in [1, 2, 3]:
            var s = sim(st, sd)
            var n := kinds(s)
            check(in_range(int(n.get("leaves", 0)), "leaves") and in_range(int(n.get("trash", 0)), "trash") and int(n.get("chest", 0)) <= 1,
                "%s/%d jungle: leaves, trash, at most one chest (%s)" % [st, sd, n])
            check(not n.has("crate") and not n.has("bones"), "%s/%d: no crates or bones in the jungle" % [st, sd])
            check(s.shrines.size() >= 1 and s.shrines.size() <= 2, "%s/%d: one or two shrines" % [st, sd])
            var sk: Array = s.shrines.map(func(x): return x.kind)
            check(sk.size() == 1 or sk[0] != sk[1], "%s/%d: no shrine kind twice" % [st, sd])
            check(s.shrines.all(func(x): return int(x.room) != int(s.map.start)), "%s/%d: no shrine in the start room" % [st, sd])
            for p in s.props:
                check(DungeonGen.floor_at(s.map, DungeonGen.tile_of(s.map, p.p)), "%s/%d: prop %d on floor" % [st, sd, p.id])
            for p in s.props.filter(func(x): return x.locked):
                check(s.map.packs.any(func(pk): return int(pk.room) == int(p.room)), "%s/%d: the locked chest stands where packs are" % [st, sd])
    var crate_seen := 0
    for st in ["pine_03", "pine_05"]:
        for sd in [1, 2, 3]:
            var plain := DungeonSim.new(data, st, {"dungeon_seed": sd, "team": Play.stage_team(st, data), "props": false})
            var s = sim(st, sd)
            var n := kinds(s)
            check(in_range(int(n.get("crate", 0)), "crate") and in_range(int(n.get("bones", 0)), "bones") and in_range(int(n.get("trash", 0)), "trash")
                and not n.has("leaves"), "%s/%d dungeon: crates, bones, trash, no leaves (%s)" % [st, sd, n])
            var before: int = plain.map.obstacles.filter(func(o): return o.kind == "crates").size()
            var after: int = s.map.obstacles.filter(func(o): return o.kind == "crates").size()
            var from_obs := mini(before, int(n.get("crate", 0)))
            check(before - after == from_obs, "%s/%d: %d crate obstacles became breakable (%d -> %d)" % [st, sd, from_obs, before, after])
            crate_seen += from_obs
            for p in s.props:
                check(not s.in_arena(p.p), "%s/%d: no prop in the boss arena" % [st, sd])
                check(DungeonGen.floor_at(s.map, DungeonGen.tile_of(s.map, p.p)), "%s/%d: prop %d on floor (crate tiles are floor now)" % [st, sd, p.id])
            check(s.shrines.all(func(x): return not s.in_arena(x.p)), "%s/%d: no shrine in the arena" % [st, sd])
            check(plain.props.is_empty() and plain.shrines.is_empty() and not plain.props_on, "%s/%d: options.props false: none" % [st, sd])
    check(crate_seen > 0, "some crates came out of the map's crate obstacles")
    var a = sim("pine_01", 5)
    var b = sim("pine_01", 5, {"seed": 99})
    check(a.props.map(func(x): return [x.kind, x.p]) == b.props.map(func(x): return [x.kind, x.p]), "the same map seed places the same props")
    var lab := DungeonSim.new(data, "dungeon_01", {"dungeon_seed": 1, "team": data.dungeon.team})
    check(lab.props.is_empty() and not lab.props_on, "the lab's stage has no props")

# ---- a hero opens a prop ----

func test_open():
    var s = sim("pine_01", 2)
    var lv = s.props.filter(func(x): return x.kind == "leaves")[0]
    put(s, lv.p + Vector2(60, 0))
    quiet(s, lv.p)
    var ev := run_ticks(s, 60 * 6)
    check(lv.open, "the leaf pile is open after a few seconds")
    check(count(ev, "prop_swing") >= 1 and count(ev, "prop_hit") == 1, "one swing landed on it (1 hit: %d swings, %d hits)" % [count(ev, "prop_swing"), count(ev, "prop_hit")])
    check(count(ev, "prop_open") == 1, "prop_open once")
    check(ev.any(func(e): return e.type == "prop_swing" and str(e.hero) == str(s.heroes[0].stats.id)), "the hero's swing (for its attack animation)")
    var tr = s.props.filter(func(x): return x.kind == "trash")[0]
    put(s, tr.p + Vector2(60, 0))
    ev = run_ticks(s, 60 * 8)
    check(tr.open and count(ev, "prop_hit") == 2, "camp trash takes two hits (%d)" % count(ev, "prop_hit"))
    check(s.outcome == "", "the battle went on")

func test_fight_first():
    var s = sim("pine_01", 3)
    var lv = s.props.filter(func(x): return x.kind == "leaves")[0]
    put(s, lv.p + Vector2(40, 0))
    quiet(s, lv.p)
    var far = s.mobs[0]
    var near: Dictionary = s._make_enemy("guard", lv.p + Vector2(-60, 30), -1)
    s._ai_init(near, -1)
    near.ai = "chase"
    near.hp = 99999.0
    s.mobs.append(near)
    var ev := run_ticks(s, 60 * 3)
    check(not lv.open and count(ev, "prop_swing") == 0, "with an enemy in the circle the hero fights it, not the prop")
    check(s.heroes.any(func(h): return h.target == near.id), "the hero locks the enemy")
    s.mobs.erase(near)
    for h in s.heroes:
        s._drop_target(h, "dead")
    ev = run_ticks(s, 60 * 5)
    check(lv.open, "the enemy gone, the hero opens the prop")
    check(s.mobs.has(far), "the far enemy is still there")

# ---- the locked chest and the drops ----

func test_chest():
    var s = null
    var ch = null
    for sd in range(1, 20):
        s = sim("pine_02", sd)
        var c: Array = s.props.filter(func(x): return x.locked)
        if not c.is_empty():
            ch = c[0]
            break
    check(ch != null, "a 1-2 map with a locked chest")
    if ch == null:
        return
    put(s, ch.p + Vector2(0, -700))
    var room_mobs: Array = s.mobs.filter(func(m): return int(m.pack) >= 0 and int(s.map.packs[m.pack].room) == int(ch.room))
    var others: Array = s.mobs.filter(func(m): return not room_mobs.has(m))
    check(not room_mobs.is_empty(), "the chest's room has its packs")
    # The squad stands by the chest, the room's enemies frozen far off (still alive): it stays shut.
    for m in room_mobs:
        m.p = DungeonGen.room_centre(s.map, int(s.map.start))
        m.ai = "idle"
        m.home = m.p
    s.mobs = room_mobs + others.slice(0, 1)
    run_ticks(s, 60 * 2)
    check(not ch.open, "the chest stays shut while its room's packs are alive")
    s.mobs = others.slice(0, 1)
    var ev := run_ticks(s, 30)
    check(ch.open and count(ev, "prop_open") == 1, "the room cleared: the chest opens by itself")
    var drop: Array = ev.filter(func(e): return e.type == "loot_drop")
    check(drop.size() == 1 and int(drop[0].q) >= Gear.BLUE, "it drops one item, blue or better (q %s)" % [drop[0].q if not drop.is_empty() else "-"])
    var g = s.ground.filter(func(x): return x.kind == "gear")
    check(g.size() == 1 and int(g[0].item.level) <= Gear.stage_cap(data, "pine_02") and int(g[0].item.level) >= 1, "at the stage's drop level, on the ground")
    # Walk over it: the haul has it.
    var gold0: int = s.gold()
    put(s, g[0].p + Vector2(0, -500))
    run_ticks(s, 30)
    check(s.picked.items.is_empty(), "out of reach: not picked up")
    put(s, g[0].p)
    ev = run_ticks(s, 30)
    check(s.picked.items.size() == 1 and count(ev, "pickup") >= 1, "walked over: picked up")
    check(s.ground.filter(func(x): return x.kind == "gear").is_empty(), "nothing glows there any more")
    # Gold and herbs: force a leaf pile to give each.
    var lv = s.props.filter(func(x): return x.kind == "leaves" and not x.open)[0]
    var gd := {"kind": "gold", "amount": 7, "id": 900, "p": lv.p, "from": lv.p, "ready": 0, "prop": lv.id}
    s.ground.append(gd)
    var h0 = s.heroes[0]
    h0.hp = int(h0.max_hp * 0.5)
    var hb := {"kind": "herb", "heal": 0.15, "id": 901, "p": lv.p + Vector2(10, 0), "from": lv.p, "ready": 0, "prop": lv.id}
    s.ground.append(hb)
    put(s, lv.p + Vector2(0, -400))
    run_ticks(s, 2)
    check(s.ground.has(gd), "out of reach: still lying")
    put(s, lv.p)
    run_ticks(s, 2)
    check(s.gold() == gold0 + 7 and s.picked.gold == 7 and s.ledger.has("pick:900"), "coins picked up join the run's coins (%d -> %d)" % [gold0, s.gold()])
    check(int(s.picked.herbs) == 1 and h0.hp >= int(h0.max_hp * 0.5) + int(h0.max_hp * 0.15) - 1, "the herb heals 15%% (%d/%d)" % [h0.hp, h0.max_hp])

func test_spawn():
    var c := data.duplicate()
    c.dungeon = data.dungeon.duplicate(true)
    c.dungeon.props.kinds.trash.drops = [["spawn", 1.0]]
    c.dungeon.props.kinds.bones.drops = [["spawn", 1.0]]
    var s = sim("pine_03", 1, {}, c)
    var tr = s.props.filter(func(x): return x.kind == "trash")[0]
    var n0: int = s.total_mobs
    var m0: int = s.mobs.size()
    DungeonLoot.open_prop(s, tr)
    var ev: Array = s.drain_events()
    check(s.mobs.size() == m0 + 1 and s.total_mobs == n0 + 1 and str(s.mobs[-1].unit) == "goblin", "a goblin climbed out of the trash")
    check(str(s.mobs[-1].ai) == "chase" and count(ev, "prop_spawn") == 1, "it chases at once")
    var bo = s.props.filter(func(x): return x.kind == "bones")[0]
    DungeonLoot.open_prop(s, bo)
    ev = s.drain_events()
    if data.battle.units.has("skeleton"):
        check(count(ev, "prop_spawn") == 1, "a skeleton stood up")
    else:
        check(count(ev, "prop_spawn") == 0 and s.ground.any(func(g): return g.kind == "gold" and int(g.prop) == int(bo.id)), "no skeleton yet: the bones give coins")

# ---- shrines ----

func test_shrines():
    for kind in ["rage", "wind", "ward", "wealth"]:
        var s = sim("pine_01", 4)
        var sh = s.shrines[0]
        sh.kind = kind
        quiet(s, sh.p)
        var h = s.heroes[0]
        var cd0: int = s.normal_cd(h)
        put(s, sh.p + Vector2(300, 0))
        run_ticks(s, 2)
        check(not sh.used and s.shrine_boons().is_empty(), "%s: not yet touched" % kind)
        put(s, sh.p)
        var ev := run_ticks(s, 2)
        check(sh.used and count(ev, "shrine") == 1, "%s: the rally point touched it" % kind)
        var bv: Array = s.shrine_boons()
        check(bv.size() == 1 and str(bv[0].kind) == kind and absf(float(bv[0].left) - 30.0) < 0.2, "%s: the HUD lists it with 30 s left" % kind)
        var buff := str(data.dungeon.props.shrines.kinds[kind].buff)
        if buff != "":
            check(s.living().all(func(x): return not Combat.buff(x.combat, buff).is_empty()), "%s: every living hero has its boon" % kind)
        match kind:
            "rage":
                check(absf(Combat.stat(s.data, h.combat, "dmg_bonus") - 0.3) < 0.31 and Combat.stat(s.data, h.combat, "dmg_bonus") >= 0.3 - 0.001, "rage: +30%% damage")
            "wind":
                check(s.normal_cd(h) < cd0 and Combat.stat(s.data, h.combat, "move_pct") >= 0.25 - 0.001, "wind: faster attacks (%d -> %d ticks) and moves" % [cd0, s.normal_cd(h)])
            "ward":
                check(Combat.taken_factor(s.data, h.combat) <= 0.7 + 0.001, "ward: 30%% less damage taken (%.2f)" % Combat.taken_factor(s.data, h.combat))
            "wealth":
                check(DungeonLoot.gold_mult(s) == 2, "wealth: coins x2")
                var g0: int = s.gold()
                s._grant("kill:77777", 2)
                check(s.gold() == g0 + 4 and int(s.picked.bonus) == 2, "wealth: a kill pays double")
        var t0: int = s.tick_count
        ev = run_ticks(s, 60 * 15)
        check(s.tick_count - t0 == 60 * 15, "%s: the battle never paused" % kind)
        check(absf(float(s.shrine_boons()[0].left) - 15.0) < 0.2, "%s: 15 s left after 15 s" % kind)
        ev = run_ticks(s, 60 * 15 + 2)
        check(s.shrine_boons().is_empty() and count(ev, "shrine_end") == 1, "%s: over after 30 s" % kind)
        if buff != "":
            check(Combat.buff(h.combat, buff).is_empty(), "%s: the boon is off the hero" % kind)
        put(s, sh.p + Vector2(200, 0))
        run_ticks(s, 2)
        put(s, sh.p)
        ev = run_ticks(s, 2)
        check(count(ev, "shrine") == 0, "%s: a shrine is used once" % kind)

# Review V-376: a hero raised while a boon runs gets it for the time left.
func test_shrine_revive():
    var s = sim("pine_03", 1)
    var sh = s.shrines[0]
    sh.kind = "rage"
    quiet(s, sh.p)
    check(s.heroes.size() >= 2, "1-3 fields two heroes")
    var down = s.heroes[1]
    down.hp = 0
    down.down = true
    put(s, sh.p)
    down.p = sh.p + Vector2(0, 30)
    run_ticks(s, 2)
    check(sh.used and Combat.buff(down.combat, "shrine_rage").is_empty() and not Combat.buff(s.heroes[0].combat, "shrine_rage").is_empty(),
        "the boon on the hero standing, not on the one down")
    run_ticks(s, 60 * 5)
    s.raise_hero(down, 0.3, "test")
    run_ticks(s, 2)
    check(not down.down and not Combat.buff(down.combat, "shrine_rage").is_empty(), "raised while it runs: it gets the boon")
    run_ticks(s, 60 * 26)
    check(s.shrine_boons().is_empty() and Combat.buff(down.combat, "shrine_rage").is_empty(), "it ends for both at 30 s")

# ---- a victory picks up what lies; the same seed, the same drops ----

func test_sweep_and_seed():
    var s = sim("pine_01", 2)
    var lv = s.props.filter(func(x): return x.kind == "leaves")[0]
    put(s, lv.p + Vector2(60, 0))
    quiet(s, lv.p)
    s.ground.append({"kind": "gold", "amount": 5, "id": 950, "p": lv.p + Vector2(0, -600), "from": lv.p, "ready": 0, "prop": lv.id})
    s.mobs = []
    run_ticks(s, 2)
    check(s.outcome == "victory" and s.ground.is_empty() and int(s.picked.swept) >= 1 and s.ledger.has("pick:950"), "the victory picked up what was lying")
    check(s.result().haul.gold >= 5, "result().haul has it")
    var rolls: Array = []
    for k in range(2):
        var t = sim("pine_01", 6, {"seed": 41})
        for p in t.props:
            DungeonLoot.open_prop(t, p)
        rolls.append(t.ground.map(func(g): return [g.kind, g.get("amount", 0), g.get("item", {}).get("name", ""), g.p]))
    check(rolls[0] == rolls[1] and not rolls[0].is_empty(), "the same run seed, the same drops")
    var other = sim("pine_01", 6, {"seed": 42})
    for p in other.props:
        DungeonLoot.open_prop(other, p)
    check(other.ground.map(func(g): return [g.kind, g.get("amount", 0), g.get("item", {}).get("name", ""), g.p]) != rolls[0], "another run seed rolls again")

# ---- booking the haul ----

func items(n: int, q := 0) -> Array:
    var rng := RandomNumberGenerator.new()
    rng.seed = 132 + n + q
    var out: Array = []
    for i in range(n):
        out.append(Gear.roll_item(rng, data, {"level": 2, "q": q}))
    return out

func run_of(outcome: String, haul: Dictionary) -> Dictionary:
    return {"stage": "pine_01", "outcome": outcome, "reason": "clear" if outcome == "victory" else "hp", "gold": 40 + int(haul.get("gold", 0)), "xp": 10,
        "stars": {"clear": outcome == "victory"}, "drops": [], "team": {"lead": "bruno", "aids": [null, null]}, "met": ["goblin"], "haul": haul}

func test_settle():
    var store_cfg := SaveStore.load_config()
    var b := Profile.fresh(data, store_cfg, "p-c132")
    b["kit"] = Gear.fresh_gear()
    var r := Profile.settle(b, "run-1", run_of("defeat", {"gold": 9, "items": items(2)}), "", store_cfg, data)
    var n: Dictionary = r.body
    check(r.receipt.finds.size() == 2 and r.receipt.finds.all(func(x): return x.to == "bag") and int(r.receipt.pick_gold) == 9, "a loss keeps its haul: two items in the bag")
    check(Gear.g(n).bag.size() == 2 and int(n.wallet.coins) == int(b.wallet.coins) + 49, "the bag has them, the coins are booked")
    check(Profile.check(n) == "", "the profile check passes (%s)" % Profile.check(n))
    var again := Profile.settle(n, "run-1", run_of("defeat", {"gold": 9, "items": items(2)}), "", store_cfg, data)
    check(again.duplicate and Gear.g(again.body).bag.size() == 2, "the same run twice: nothing twice")
    check(r.receipt.finds.all(func(x): return str(x.kind) == "ground" and str(x.key).begins_with("find:")), "each find has its key and kind")
    # The elites' drops (KES-C-130's run.elite_drops) go the same way, into the same finds.
    var r3 := Profile.settle(n, "run-3", run_of("defeat", {"gold": 0, "items": items(1)}).merged({"elite_drops": [{"key": "elite:1", "kind": "elite", "odds": "normal", "up": 1}]}), "", store_cfg, data)
    check(r3.receipt.finds.size() == 2 and r3.receipt.finds.filter(func(x): return x.kind == "elite").size() == 1
        and int(r3.receipt.finds.filter(func(x): return x.kind == "elite")[0].q) >= Gear.BLUE, "an elite drop is booked with the ground's, one quality up")
    var r4 := Profile.settle(n, "run-4", run_of("victory", {"gold": 0, "items": []}), "", store_cfg, data)
    check(not r4.receipt.has("finds") and not r4.receipt.has("pick_gold"), "nothing found: no finds in the receipt")
    # A full bag and stash: whites and blues over it are sold, a yellow is kept in the stash.
    var full: Dictionary = n.duplicate(true)
    for it in items(Gear.bag_size(data) + Gear.stash_size(data)):
        Gear.give(full, it, data)
    var c0 := int(full.wallet.coins)
    var picks: Array = items(3, 0) + items(1, 1) + items(1, 2)
    var r2 := Profile.settle(full, "run-2", run_of("victory", {"gold": 0, "items": picks}), "", store_cfg, data)
    var sold: Array = r2.receipt.finds.filter(func(x): return x.to == "sold")
    var price := 0
    for x in sold:
        price += int(x.coins)
    check(sold.size() == 4 and r2.receipt.finds.filter(func(x): return x.to == "stash").size() >= 1, "full bag: 4 white and blue sold, the yellow kept (%s)" % [r2.receipt.finds.map(func(x): return x.to)])
    var chest_coins := 0
    for x in r2.receipt.drops:
        chest_coins += int(x.get("coins", 0))
    check(price > 0 and int(r2.body.wallet.coins) == c0 + 40 + price + chest_coins, "their price is in the coins (%d)" % price)
    # The result says it.
    var f := BattleFlow.new({}, {}, ROOT.path_join("settings.cfg"), "")
    f.new_run("pine_01")
    check(f.dungeon_sim() and f.sim.props_on, "1-1 in the game has props")
    f.profile = r2.body.duplicate(true)
    f.receipt = r2.receipt
    var m: Dictionary = f.haul_model(f.sim.result())
    check(m.items.size() == 5 and int(m.sold) == 4 and int(m.sold_coins) == price and m.sold_line.contains("4") and m.sold_line.contains(str(price)),
        "本局拾取 lists the five and the sold line (%s)" % m.sold_line)
    check(m.title == "本局拾取", "the strip's title")
    # keep_on_defeat off: a loss keeps nothing.
    var c := data.duplicate()
    c.dungeon = data.dungeon.duplicate(true)
    c.dungeon.props.keep_on_defeat = false
    var s = sim("pine_01", 2, {}, c)
    s.ground.append({"kind": "gold", "amount": 5, "id": 960, "p": s.center, "from": s.center, "ready": 0, "prop": 0})
    s.picked.items.append(items(1)[0])
    run_ticks(s, 2)
    check(s.ledger.has("pick:960"), "picked up")
    s.quit_battle()
    check(not s.ledger.has("pick:960") and s.result().haul.items.is_empty(), "keep_on_defeat off: the quit keeps neither coins nor items")
    var s2 = sim("pine_01", 2)
    s2.picked.items.append(items(1)[0])
    s2.quit_battle()
    check(s2.result().haul.items.size() == 1, "by default a quit keeps the haul")

# ---- a 0.6.0 save ----

func wipe(d: String):
    if not DirAccess.dir_exists_absolute(d):
        return
    for x in DirAccess.get_files_at(d):
        DirAccess.remove_absolute(d.path_join(x))

func test_save_060():
    var dir := ROOT.path_join("save060")
    DirAccess.make_dir_recursive_absolute(dir)
    wipe(dir)
    var raw := FileAccess.get_file_as_bytes("res://tests/fixtures/c122_profile_060.sav")
    var w := FileAccess.open(dir.path_join("profile.sav"), FileAccess.WRITE)
    w.store_buffer(raw)
    w.close()
    var txt := raw.get_string_from_utf8()
    var want: Dictionary = Profile.normalize(JSON.parse_string(txt.substr(txt.find("\n") + 1)))
    var f := BattleFlow.new({}, {}, ROOT.path_join("settings.cfg"), dir)
    check(f.save_notice == "" and int(f.profile.schema) == Profile.SCHEMA, "0.6.0's save opens without a notice (%s)" % f.save_notice)
    for k in ["heroes", "wallet", "stages", "team", "kit", "ledger", "tavern"]:
        check(f.profile.get(k) == want.get(k), "%s as 0.6.0 left it" % k)
    var bag0: int = Gear.g(f.profile).bag.size()
    f.new_run("pine_02")
    check(f.sim.props_on, "1-2 has props")
    f.sim.picked.items = items(2, 1)
    f.sim.picked.gold = 6
    f.sim._grant("pick:1", 6)
    f.sim.tick_count = 1200
    f.sim._finish("victory", "clear")
    f.step()
    check(f.receipt.finds.size() == 2 and int(f.receipt.pick_gold) == 6, "the haul is booked on the 0.6.0 profile")
    var g := BattleFlow.new({}, {}, ROOT.path_join("settings.cfg"), dir)
    check(g.save_notice == "" and Profile.check(g.profile) == "", "after a restart: no notice, the check passes")
    check(Gear.g(g.profile).bag.size() >= bag0 + 2, "the items are in the bag (%d -> %d)" % [bag0, Gear.g(g.profile).bag.size()])
    check(g.profile.heroes == f.profile.heroes and g.profile.stages.size() == want.stages.size() and g.profile.tavern == want.tavern, "heroes, stages and tavern kept")

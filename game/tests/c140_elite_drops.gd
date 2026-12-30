extends SceneTree
# KES-C-140 (B3 of the grinder's second batch, design KES-C-134 v2 section 5 plan R-A; the owner picked it
# in Q-193): an elite's item lands on the ground, the float text of an item better for a fielded hero says
# "▲name", the result's "▲ n 件比身上好 · 全部换上":
#   - the elite's item is rolled at its death on the settlement's stream: over the five chapter stages and
#     several runs (寻宝 too) it is the item the settlement rolled before this card (the old formula here),
#     and a settlement with the run's items books the very same kit as one that rolls them (the old way);
#   - it lands near where the elite died (a loot_drop marked elite), is picked up by walking over it (the
#     pickup event carries it; not in the props' items, counted apart) and is booked once, picked up or
#     not (a loss too, as before); without ground loot, with the gear off or with elites.json drop.ground
#     off nothing lands and the settlement rolls it as before;
#   - the float text: an item better for a fielded hero names the most raised one (the event and the fx's
#     green "▲name"), one better for nobody (or only for a benched hero) names nobody; the battle goes on
#     (no overlay) and nobody's numbers change;
#   - 全部换上: the row shows only with something of this run better for the team, counts it, puts on only
#     this run's items (a better item already in the bag stays), what comes off goes to the bag, the save
#     is written at once (a new flow reads it), then the row says what it did; none for a trial;
#   - the screens: the result with the row (a full bag's sold line too, and a first clear's chip) through
#     the layout probe, the row above the buttons where the model says; the float text's tail drawn;
#   - a real 0.6.0 save (tests/fixtures/c122_profile_060.sav): a run with an elite's item picked up is
#     booked on it, nothing lost, it opens again without a notice.
#   godot --headless --path game --script res://tests/c140_elite_drops.gd
const DungeonSim = preload("res://src/battle/dungeon_sim.gd")
const DungeonGen = preload("res://src/battle/dungeon_gen.gd")
const DungeonLoot = preload("res://src/battle/dungeon_loot.gd")
const Content = preload("res://src/battle/battle_content.gd")
const BattleFlow = preload("res://src/ui/battle_flow.gd")
const Gear = preload("res://src/meta/gear.gd")
const Profile = preload("res://src/meta/profile.gd")
const SaveStore = preload("res://src/meta/save_store.gd")
const TeamRules = preload("res://src/meta/team_rules.gd")
const Unlocks = preload("res://src/meta/unlocks.gd")
const Showcase = preload("res://src/meta/showcase.gd")
const Play = preload("res://tests/lib/c39_play.gd")
const HeroPath = preload("res://tests/lib/hero_path.gd")
const Slots = preload("res://tests/lib/slots.gd")
const UiProbe = preload("res://tests/lib/ui_probe.gd")
const PINE := ["pine_01", "pine_02", "pine_03", "pine_04", "pine_05"]
const ROOT := "user://c140"
const SETTINGS := "user://c140/settings.cfg"
const PID := "p-c140"
var failures := 0
var checks := 0
var data: Dictionary

func check(ok: bool, what: String):
    checks += 1
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    Showcase.off = true
    Unlocks.all_open = true
    run.call_deferred()

func run():
    data = Content.load_all()
    wipe(ROOT)
    DirAccess.make_dir_recursive_absolute(ROOT)
    test_same_item()
    test_ground()
    test_off()
    test_hint()
    test_elite_in_flow()
    test_wear()
    await test_screens()
    test_save_060()
    Unlocks.all_open = false
    wipe(ROOT)
    print("C140_DROPS failures=%d checks=%d" % [failures, checks])
    quit(1 if failures > 0 else 0)

func wipe(dir: String):
    var d := DirAccess.open(dir)
    if d == null:
        return
    for sub in d.get_directories():
        wipe(dir.path_join(sub))
    for fn in d.get_files():
        d.remove(fn)
    DirAccess.remove_absolute(dir)

# ---- the sim ----

func sim(stage: String, seed: int, extra := {}, content := {}) -> DungeonSim:
    var o := {"dungeon_seed": seed, "team": Play.stage_team(stage, data), "heroes": HeroPath.stage_heroes(stage, data), "seed": seed,
        "profile_id": PID, "run_id": "run-%s-%d" % [stage, seed]}
    o.merge(extra, true)
    var s := DungeonSim.new(content if not content.is_empty() else data, stage, o)
    s.step()        # tick 1: the packs stand, the elites are promoted
    return s

func elites_of(s) -> Array:
    return s.mobs.filter(func(m): return m.has("elite"))

func kill(s, m: Dictionary):
    m.hp = 0.0
    s._cleanup()

func kill_all(s):
    for m in elites_of(s):
        kill(s, m)

# The settlement's roll of an elite's drop as it was before this card (KES-C-130 / KES-C-138 / KES-C-141 Gear.book_drops).
func old_roll(pid: String, run_id: String, stage: String, d: Dictionary, classes: Array) -> Dictionary:
    var cap := Gear.stage_cap(data, stage)
    var ch: Dictionary = Gear.cfg(data).chests
    var rng := RandomNumberGenerator.new()
    rng.seed = hash("%s/%s/%s/drop" % [pid, run_id, str(d.get("key", ""))])
    var odds := Gear.odds_up(ch.get(str(d.get("odds", "normal")), ch.normal).odds, int(d.get("up", 0)))
    var lv := Gear.drop_level(rng, data, cap)
    var q := Gear.find_up(rng, Gear._pick(rng, odds), float(d.get("find", 0.0)))
    return Gear.roll_item(rng, data, {"level": lv, "q": q, "prefer": Gear.stage_legends(data, stage)}, classes)

func strip(r: Dictionary) -> Dictionary:
    var x: Dictionary = r.duplicate(true)
    for d in x.elite_drops:
        d.erase("item")
    return x

func make(t: String, level: int, q := 0, affixes: Array = [], base := {}, extra := {}) -> Dictionary:
    var td: Dictionary = Gear.type_def(data, t)
    var it := {"type": t, "slot": str(td.slot), "level": level, "q": q, "lean": str(td.get("lean", "phys")), "base": base,
        "affixes": affixes, "fixed": [], "name": str(td.name), "lock": false, "new": true}
    it.merge(extra, true)
    return it

func test_same_item():
    var cfg := SaveStore.load_config()
    var rows := 0
    for stage in PINE:
        for seed in [1, 2, 3]:
            var extra := {}
            if seed == 3:
                # KES-C-138 寻宝 on the team: the row carries the chance, the early roll uses it as the late one did.
                var kit := {}
                kit[str(Play.stage_team(stage, data).lead)] = [make("ring", 10, 1, [["find", 0.25]])]
                extra["kit"] = kit
            var s := sim(stage, seed, extra)
            kill_all(s)
            var classes := Gear.team_classes(data, TeamRules.slots(s.team))
            var same := true
            for d in s.elite_drops:
                rows += 1
                var want := old_roll(PID, str(s.opts.run_id), stage, d, classes)
                if not d.has("item") or d.item != want:
                    same = false
            check(not s.elite_drops.is_empty() and same, "%s seed %d: every elite's item (%d) as the settlement rolled it before" % [stage, seed, s.elite_drops.size()])
            if seed == 3:
                check(s.elite_drops.all(func(d): return float(d.get("find", 0.0)) > 0.0), "%s: 寻宝 on the rows" % stage)
            s._finish("victory", "clear")
            var r := s.result()
            var a := Profile.settle(Profile.fresh(data, cfg, PID), str(s.opts.run_id), r, "", cfg, data)
            var b := Profile.settle(Profile.fresh(data, cfg, PID), str(s.opts.run_id), strip(r), "", cfg, data)
            check(a.body.kit == b.body.kit and a.receipt.get("finds", []) == b.receipt.get("finds", []),
                "%s seed %d: booking the run's items gives the kit rolling them gives" % [stage, seed])
            var el: Array = a.receipt.get("finds", []).filter(func(x): return str(x.kind) == "elite")
            check(el.size() == s.elite_drops.size(), "%s seed %d: every elite's item booked once (%d)" % [stage, seed, el.size()])
    check(rows >= 30, "rows compared: %d" % rows)

func put(s, p: Vector2):
    s.center = p
    s.goal = p
    for h in s.heroes:
        h.p = p + Vector2(0, 20)

func test_ground():
    var s := sim("pine_02", 1)
    var el := elites_of(s)
    var m: Dictionary = el[0]
    var at: Vector2 = m.p
    s.drain_events()
    kill(s, m)
    var ev := s.drain_events()
    var row: Dictionary = s.elite_drops[0]
    var g: Array = s.ground.filter(func(x): return str(x.get("elite", "")) == str(row.key))
    check(g.size() == 1 and g[0].item == row.item and str(g[0].kind) == "gear", "the elite's item lies on the ground, the row's own")
    check(not g.is_empty() and g[0].p.distance_to(at) <= 60.0, "near where it died (%s from %s)" % [g[0].p if not g.is_empty() else null, at])
    check(ev.any(func(e): return str(e.type) == "loot_drop" and bool(e.get("elite", false)) and int(e.q) == int(row.item.q)), "a loot_drop marked elite")
    check(ev.any(func(e): return str(e.type) == "elite_kill"), "and the elite_kill as before")
    # Picked up by walking over it: shown, not among the props' items, counted apart.
    var items0: int = s.picked.items.size()
    g[0].ready = 0
    put(s, g[0].p)
    DungeonLoot.tick(s)
    ev = s.drain_events()
    var pk: Array = ev.filter(func(e): return str(e.type) == "pickup" and str(e.kind) == "gear")
    check(pk.size() == 1 and bool(pk[0].elite) and pk[0].item == row.item and str(pk[0].name) == str(row.item.name), "the pickup carries the item, marked elite")
    check(s.picked.items.size() == items0 and int(s.picked.elites) == 1 and not s.ground.any(func(x): return x.has("elite")), "picked: counted apart, off the ground")
    # A second elite left lying on a loss: booked all the same (as before this card).
    kill(s, el[1])
    s._finish("defeat", "quit")
    var r := s.result()
    check(r.elite_drops.size() == 2 and r.elite_drops.all(func(d): return d.has("item")), "the result carries both rows with their items")
    var cfg := SaveStore.load_config()
    var st := Profile.settle(Profile.fresh(data, cfg, PID), str(s.opts.run_id), r, "", cfg, data)
    var el2: Array = st.receipt.get("finds", []).filter(func(x): return str(x.kind) == "elite")
    check(el2.size() == 2 and el2.map(func(x): return str(x.name)) == r.elite_drops.map(func(d): return str(d.item.name)),
        "a loss: both booked, the one picked up and the one left lying")
    check(st.receipt.get("finds", []).size() == 2, "nothing booked twice")
    # A victory sweeps what is still lying; the elite's item is booked once.
    var v := sim("pine_02", 4)
    kill_all(v)
    v._finish("victory", "clear")
    var rv := v.result()
    var sv := Profile.settle(Profile.fresh(data, cfg, PID), str(v.opts.run_id), rv, "", cfg, data)
    check(sv.receipt.get("finds", []).filter(func(x): return str(x.kind) == "elite").size() == rv.elite_drops.size() and int(rv.haul.elites) == rv.elite_drops.size(),
        "a victory: the sweep picks them up, each booked once")

func test_off():
    var cfg := SaveStore.load_config()
    # Without ground loot (props off): nothing lands, the settlement rolls it as before.
    var s := sim("pine_01", 1, {"props": false})
    kill_all(s)
    check(not s.elite_drops.is_empty() and s.elite_drops.all(func(d): return not d.has("item")) and s.ground.is_empty(), "props off: no item on the row or the ground")
    s._finish("victory", "clear")
    var st := Profile.settle(Profile.fresh(data, cfg, PID), "run-off", s.result(), "", cfg, data)
    var want := old_roll(PID, "run-off", "pine_01", s.elite_drops[0], Gear.team_classes(data, TeamRules.slots(s.team)))
    var got: Array = st.receipt.get("finds", []).filter(func(x): return str(x.kind) == "elite")
    check(got.size() == 1 and str(got[0].name) == str(want.name) and int(got[0].q) == int(want.q) and int(got[0].level) == int(want.level),
        "props off: the settlement rolls it as before")
    # elites.json drop.ground off; the gear off.
    var d2: Dictionary = data.duplicate(true)
    d2.elites.drop.ground = false
    var s2 := sim("pine_01", 1, {}, d2)
    kill_all(s2)
    check(s2.elite_drops.all(func(d): return not d.has("item")) and not s2.ground.any(func(x): return x.has("elite")), "drop.ground off: rolled at the settlement")
    var d3: Dictionary = data.duplicate(true)
    d3.gear.enabled = false
    var s3 := sim("pine_01", 1, {}, d3)
    kill_all(s3)
    check(s3.elite_drops.all(func(d): return not d.has("item")) and not s3.ground.any(func(x): return x.has("elite")), "gear off: nothing rolled in the run")

# ---- the flow: the float text ----

func flow(team: Dictionary, dir := "") -> BattleFlow:
    var f := BattleFlow.new(Content.load_all(), {}, SETTINGS, dir)
    f.quit()
    Slots.open_all(f, team)
    for st in PINE:
        f.profile.stages[st] = {"stars": {"clear": true, "hp": true, "time": false}, "first": true}
    f.save()
    return f

func lay(f, it: Dictionary, id: int):
    var s = f.sim
    s.ground.append({"kind": "gear", "item": it, "id": id, "p": s.center, "from": s.center, "ready": 0})

func numbers(s) -> Array:
    return s.heroes.map(func(h): return [str(h.stats.id), h.max_hp, h.stats.get("atk"), h.stats.get("spell"), h.stats.get("armor"), h.stats.get("crit")])

func pickups(ev: Array) -> Array:
    return ev.filter(func(e): return str(e.type) == "pickup" and str(e.kind) == "gear")

func test_hint():
    var f := flow({"lead": "bruno", "aids": ["penny", "nick"]})
    f.new_run("pine_01")
    f.step()
    var s = f.sim
    var before := numbers(s)
    var mods: Dictionary = s.mods.duplicate(true)
    var t0: int = s.tick_count
    # A helm for Bruno's empty head; a wand for Nick; a white ring of no use to anyone over what they wear.
    lay(f, make("helm", 2, Gear.BLUE, [["hp", 5]], {"armor": 4, "hp": 6}), 901)
    var ev := f.step()
    var pk := pickups(ev)
    check(pk.size() == 1 and str(pk[0].get("better", "")) == "bruno" and str(pk[0].get("better_name", "")) == str(f.hero_names.bruno),
        "a helm for Bruno's empty head: the pickup names him (%s)" % [pk.map(func(e): return e.get("better_name", ""))])
    check(f.overlay == "" and s.tick_count == t0 + 1 and s.outcome == "", "the battle goes on (no panel, the tick ran)")
    check(numbers(s) == before and s.mods == mods, "nobody's numbers change")
    var staff := make("staff", 2, Gear.YELLOW, [["spell", 6], ["spell_heal", 5]], {"spell": 30}, {"lean": "spell"})
    var who: String = f.kit.pick_better(staff)
    check(who in ["penny", "nick"], "a yellow staff: a caster of the team (%s)" % who)
    # A team of Bruno alone: the staff is better for nobody on the field.
    var g := flow({"lead": "bruno", "aids": [null, null]})
    g.new_run("pine_01")
    g.step()
    lay(g, staff, 902)
    var pk2 := pickups(g.step())
    check(pk2.size() == 1 and not pk2[0].has("better"), "Bruno alone: the staff names nobody")
    check(g.kit.pick_better(staff) == "", "(only better for a benched caster)")
    f.quit()
    g.quit()

func test_elite_in_flow():
    var f := flow({"lead": "bruno", "aids": ["penny", "nick"]})
    f.new_run("pine_02")
    f.step()
    var s = f.sim
    check(str(s.opts.get("profile_id", "")) == str(f.profile.profile_id) and str(s.opts.get("run_id", "")) == f.run_id, "the flow gives the sim the profile and the run")
    var el := elites_of(s)
    var m: Dictionary = el[0]
    kill(s, m)
    var row: Dictionary = s.elite_drops[0]
    # The rest of the map out of the way: one idle enemy far off keeps the run going.
    var far = null
    for x in s.mobs:
        if far == null or x.p.distance_to(m.p) > far.p.distance_to(m.p):
            far = x
    s.mobs = [far]
    far.ai = "idle"
    var g: Dictionary = s.ground.filter(func(x): return x.has("elite"))[0]
    put(s, g.p)
    var got := []
    for i in range(60):
        got.append_array(pickups(f.step()))
        if not got.is_empty():
            break
    check(got.size() == 1 and bool(got[0].elite) and got[0].item == row.item, "walked over: the elite's item picked up in the run")
    f.quit()
    var e: Array = f.receipt.get("finds", []).filter(func(x): return str(x.kind) == "elite")
    check(e.size() == 1 and str(e[0].name) == str(row.item.name) and int(e[0].q) == int(row.item.q), "the result books that item (%s)" % [e])
    check(e.size() == 1 and Gear.item(f.profile, str(e[0].uid)).get("affixes") == row.item.affixes, "the very item: its affixes")
    var hm: Dictionary = f.result_model().haul
    check(not hm.is_empty() and hm.items.any(func(x): return str(x.uid) == str(e[0].uid)), "本局拾取 lists it")

# ---- the result: 全部换上 ----

func test_wear():
    var dir := ROOT.path_join("wear")
    DirAccess.make_dir_recursive_absolute(dir)
    var f := flow({"lead": "bruno", "aids": [null, null]}, dir)
    var old_helm := str(Gear.give(f.profile, make("helm", 2, Gear.WHITE, [], {"armor": 3, "hp": 4}), data).uid)
    f.profile = Gear.equip(f.profile, "bruno", old_helm, data).body
    # A ring better for Bruno already in the bag (not this run's): 全部换上 leaves it.
    var ring := str(Gear.give(f.profile, make("ring", 5, Gear.YELLOW, [["atk", 5], ["crit", 0.03]], {"crit": 0.03}), data).uid)
    f.save()
    f.new_run("pine_01")
    f.step()
    var helm := make("helm", 2, Gear.BLUE, [["hp", 8]], {"armor": 6, "hp": 10})
    helm.name = "坚韧的铁盔"
    f.sim.picked.items = [helm, make("wand", 2, Gear.WHITE, [], {"spell": 3}, {"lean": "spell"})]
    f.quit()
    var wm: Dictionary = f.kit.wear_model(f.result_lift())
    check(not wm.is_empty() and int(wm.n) == 1 and str(wm.line) == "▲ 1 件比身上好" and wm.button.size.x > 0, "the row: one of this run's items better (%s)" % [wm.get("line", "")])
    var ids: Array = f.kit.run_items()
    check(ids.size() == 2 and not ids.has(ring), "the pool: this run's two items, not the ring in the bag")
    check(f.press(wm.button.get_center(), 0) == "wear_all", "全部换上 pressed")
    var new_helm := str(Gear.worn_of(f.profile, "bruno").get("head", ""))
    check(new_helm != old_helm and str(Gear.item(f.profile, new_helm).name) == "坚韧的铁盔", "the run's helm on Bruno")
    check(Gear.place(f.profile, old_helm) == "bag", "the helm taken off is in the bag")
    check(Gear.place(f.profile, ring) == "bag", "the ring stays in the bag (not this run's)")
    wm = f.kit.wear_model(f.result_lift())
    check(int(wm.n) == 0 and str(wm.line) == "已换上：布鲁诺 1 件" and wm.button.size.x == 0 and bool(wm.ok), "then the row says what it did (%s)" % [wm.line])
    check(not f.result_model().haul.items.any(func(x): return bool(x.better)), "本局拾取's triangles go")
    check(f.kit.press_result(Rect2(wm.rect).get_center(), f.result_lift()) == "", "the row has no button left")
    var g := BattleFlow.new(Content.load_all(), {}, SETTINGS, dir)
    check(str(Gear.worn_of(g.profile, "bruno").get("head", "")) == new_helm and Gear.place(g.profile, old_helm) == "bag" and g.save_notice == "",
        "saved at once: a new flow reads it")
    # Nothing better: no row. A trial: no row.
    g.quit()
    g.new_run("pine_01")
    g.step()
    g.sim.picked.items = [make("wand", 2, Gear.WHITE, [], {"spell": 3}, {"lean": "spell"})]
    g.quit()
    check(g.kit.wear_model(g.result_lift()).is_empty(), "nothing better: no row")
    g.trial = true
    check(g.kit.wear_model(g.result_lift()).is_empty() and g.kit.run_items().is_empty(), "a trial: no row")
    g.trial = false
    # The chest's items are this run's too.
    g.new_run("pine_01")
    g.sim.tick_count = 1800
    g.sim._finish("victory", "clear")
    g.step()
    var chest: Array = g.receipt.get("drops", []).filter(func(d): return d.has("uid") and str(d.get("to", "")) != "sold").map(func(d): return str(d.uid))
    check(not chest.is_empty() and chest.all(func(u): return g.kit.run_items().has(u)), "the chest's items count as this run's")

# ---- the screens ----

func fill_bag(f):
    var rng := RandomNumberGenerator.new()
    rng.seed = 7
    while Gear.g(f.profile).bag.size() < Gear.bag_size(data) or Gear.g(f.profile).stash.size() < Gear.stash_size(data):
        Gear.give(f.profile, Gear.roll_item(rng, data, {"level": 2, "q": 0, "lean": "spell"}), data)

func probe(v, what: String):
    v.queue_redraw()
    await process_frame
    await process_frame
    for bad in UiProbe.inside(v, 24, v.ui_overlay_from, 4):
        check(false, "%s: %s" % [what, bad])

func view() -> Node:
    var v = load("res://scenes/battle.tscn").instantiate()
    v.manual = true
    v.save_dir = ""
    v.settings_path = ROOT.path_join("view_settings.cfg")
    v.home_at_start = false
    root.add_child(v)
    v.ui_probe = true
    return v

func test_screens():
    # The float text: the tail drawn.
    var v = view()
    await process_frame
    var f = v.flow
    Slots.open_all(f, {"lead": "bruno", "aids": [null, null]})
    f.profile.stages["pine_01"] = {"stars": {"clear": true, "hp": true, "time": false}, "first": true}
    f.new_run("pine_01")
    v.tick(1.0 / 60.0)
    lay(f, make("helm", 2, Gear.BLUE, [["hp", 5]], {"armor": 4, "hp": 6}), 903)
    v.tick(1.0 / 60.0)
    v.queue_redraw()
    await process_frame
    check(v.tails_drawn == 1, "the float text's ▲ tail is drawn (%d)" % v.tails_drawn)
    v.queue_free()
    # The result with the row: a replay of 1-4 over a full bag (the sold line), and 1-4's first clear (the chip).
    for first in [false, true]:
        var w = view()
        await process_frame
        var g = w.flow
        Slots.open_all(g, {"lead": "bruno", "aids": [null, null]})
        for st in ["pine_01", "pine_02", "pine_03"] + ([] if first else ["pine_04"]):
            g.profile.stages[st] = {"stars": {"clear": true, "hp": true, "time": false}, "first": true}
        g.profile.team_slots = 2 if first else 3
        g._apply_profile()
        fill_bag(g)
        g.new_run("pine_04")
        var helm := make("helm", 8, Gear.YELLOW, [["hp", 12], ["armor", 6], ["dmg", 0.03]], {"armor": 12, "hp": 18})
        g.sim.picked.items = [helm, make("boots", 8, 0, [], {"armor": 3}), make("ring", 8, 1, [["res_fire", 4]], {"crit": 0.01})]
        g.sim.tick_count = 1800
        g.sim._finish("victory", "clear")
        g.step()
        if g.showing():
            g.show.skip_all()
        var what := "1-4 %s, full bag" % ("first clear (新功能, slot line)" if first else "replay")
        var wm: Dictionary = g.kit.wear_model(g.result_lift())
        check(not wm.is_empty() and int(wm.n) >= 1, "%s: the row (%s)" % [what, wm.get("line", "")])
        await probe(w, what)
        var main: Rect2 = BattleFlow.rect(g.ui.layout.result_main)
        check(not wm.is_empty() and wm.rect.end.y <= main.position.y and bool(w.wear_drawn.get("button", false)), "%s: above the buttons (%s, %s)" % [what, wm.get("rect", ""), main])
        if first:
            # 新功能 strip and slot line: no room under them, the row stands beside the chest's one card.
            var ch: Dictionary = g.kit.chest_model(g.result_lift())
            g.kit.chest_open = true
            ch = g.kit.chest_model(g.result_lift())
            check(bool(wm.side) and bool(g.result_model().haul.chip) and ch.cards.size() == 1 and not Rect2(ch.cards[0].rect).intersects(wm.rect)
                and BattleFlow.rect(g.ui.layout.result_panel).encloses(wm.rect), "%s: beside the chest's card (%s, card %s)" % [what, wm.rect, ch.cards[0].rect if ch.cards.size() > 0 else null])
            await probe(w, what + ", chest open")
        else:
            check(not bool(wm.side) and absf(float(w.wear_cy) - wm.rect.position.y) < 0.01, "%s: drawn where the model says (%s, view %s)" % [what, wm.rect, w.wear_cy])
            check(str(g.result_model().haul.sold_line) != "", "%s: with the sold line" % what)
        check(g.press(Rect2(wm.button).get_center(), 0) == "wear_all" and str(Gear.item(g.profile, str(Gear.worn_of(g.profile, "bruno").get("head", ""))).get("name", "")) == str(helm.name),
            "%s: 全部换上 puts the helm on over a full bag (nothing comes off)" % what)
        await probe(w, what + " after 全部换上")
        check(str(w.wear_drawn.get("line", "")).begins_with("已换上") and not bool(w.wear_drawn.get("button", true)), "%s: the row says what it did" % what)
        w.queue_free()

# ---- 0.6.0 ----

func test_save_060():
    var dir := ROOT.path_join("save060")
    DirAccess.make_dir_recursive_absolute(dir)
    var raw := FileAccess.get_file_as_bytes("res://tests/fixtures/c122_profile_060.sav")
    check(raw.size() > 1000, "the 0.6.0 fixture is there")
    var w := FileAccess.open(dir.path_join("profile.sav"), FileAccess.WRITE)
    w.store_buffer(raw)
    w.close()
    var txt := raw.get_string_from_utf8()
    var want: Dictionary = Profile.normalize(JSON.parse_string(txt.substr(txt.find("\n") + 1)))
    var f := BattleFlow.new({}, {}, SETTINGS, dir)
    check(f.save_notice == "" and int(f.profile.schema) == Profile.SCHEMA, "0.6.0's save opens without a notice (%s)" % f.save_notice)
    var before: Array = Gear.g(f.profile).bag + Gear.g(f.profile).stash
    f.new_run("pine_02")
    f.step()
    var s = f.sim
    var m: Dictionary = elites_of(s)[0]
    kill(s, m)
    var g: Dictionary = s.ground.filter(func(x): return x.has("elite"))[0]
    g.ready = 0
    put(s, g.p)
    DungeonLoot.tick(s)
    s.tick_count = 1200
    s._finish("victory", "clear")
    f.step()
    var e: Array = f.receipt.get("finds", []).filter(func(x): return str(x.kind) == "elite")
    check(e.size() == 1 and s.elite_drops.size() == 1, "the elite's item booked on the 0.6.0 profile (%d)" % e.size())
    var h := BattleFlow.new({}, {}, SETTINGS, dir)
    check(h.save_notice == "" and Profile.check(h.profile) == "", "after a restart: no notice, the check passes")
    check(before.all(func(u): return Gear.g(h.profile).items.has(u)), "every 0.6.0 item still there")
    check(e.is_empty() or Gear.g(h.profile).items.has(str(e[0].uid)) or str(e[0].to) == "sold", "the elite's item in the kit")
    check(h.profile.stages.size() >= want.stages.size() and h.profile.tavern == want.tavern and h.profile.heroes.owned.keys() == want.heroes.owned.keys(),
        "stages, tavern and heroes kept")

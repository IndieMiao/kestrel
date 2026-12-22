extends SceneTree
# KES-C-71 monster bestiary, headless:
#   1. data: every data/bestiary.json entry is a battle.json unit with a name (ui.json
#      unit_names), a kind and a description; the four mobs and the ogre boss are listed; the
#      units each stage puts on the field (field order, field boss, kit summons);
#   2. battle: BattleSim.result().met lists the enemies that came onto the field (1-1's field,
#      1-3's boss and the goblins it summons);
#   3. save: Profile.settle adds a run's met units to the bestiary (met_new only the first
#      time; a replayed run_id changes nothing; a trial run books nothing); check() refuses a
#      missing or bad table;
#   4. migration: schema 9 -> 10 fills the bestiary from the stages already won (first clear or
#      the clear star), nothing else changes; schema 8, 7 and 6 saves go through KES-C-80's 8 -> 9
#      and KES-C-77's 7 -> 8 first; a schema 9 file on disk opens migrated, keeps profile.schema9
#      and reopens the same;
#   5. flow: the 图鉴 tab opens the codex page (KES-C-79 L1), five tiles, met entries with name, kind, stages,
#      description and tip, the others "？？？"; a tile tap selects it; 返回 and device back go
#      home; a run left from the pause panel and its settlement add what it met;
#   6. probe (view): the page drawn with nothing met and with everything met: every text inside
#      its frame, nothing overlapping or cut, a sprite per tile (silhouettes when not met), the
#      图鉴 tab drawn on 据点.
#   godot --headless --path game --script res://tests/c71_bestiary.gd
const BattleSim = preload("res://src/battle/battle_sim.gd")
const BattleFlow = preload("res://src/ui/battle_flow.gd")
const Content = preload("res://src/battle/battle_content.gd")
const Profile = preload("res://src/meta/profile.gd")
const SaveStore = preload("res://src/meta/save_store.gd")
const Bestiary = preload("res://src/meta/bestiary.gd")
const UiProbe = preload("res://tests/lib/ui_probe.gd")
const Unlocks = preload("res://src/meta/unlocks.gd")
const SCREEN := Rect2(0, 0, 720, 1280)
const ALL := ["goblin", "guard", "archer", "runner", "ogre"]
var failures := 0
var checked := 0
var data: Dictionary
var ui: Dictionary

func check(ok: bool, what: String):
    checked += 1
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    run.call_deferred()

func run():
    data = Content.load_all()
    ui = BattleFlow.load_ui()
    test_data()
    test_battle()
    test_settle()
    test_migrate()
    test_disk()
    test_flow()
    await test_probe()
    print("C71_BESTIARY failures=%d checks=%d" % [failures, checked])
    quit(1 if failures else 0)

func center(a: Array) -> Vector2:
    return BattleFlow.rect(a).get_center()

func stage(id: String) -> Dictionary:
    return Content.find_stage(data.battle, id)

# ---- 1. data ----

func test_data():
    var es: Array = Bestiary.entries(data)
    check(Bestiary.ids(data) == ALL, "the four mobs, then the ogre: %s" % [Bestiary.ids(data)])
    for e in es:
        check(data.battle.units.has(str(e.id)), "%s is a battle unit" % e.id)
        check(ui.unit_names.has(str(e.id)), "%s has a name" % e.id)
        check(str(e.kind) in ["mob", "boss"] and str(e.desc).length() >= 10, "%s kind and description" % e.id)
        check(not Bestiary.stages_of(str(e.id), data).is_empty(), "%s appears in a stage" % e.id)
    check(es.filter(func(e): return e.kind == "boss").map(func(e): return e.id) == ["ogre"], "the ogre is the boss")
    check(es.size() <= ui.layout.bestiary_tiles.size(), "a tile for every entry")
    check(Bestiary.stage_units(stage("pine_01"), data.battle) == ["goblin", "runner", "guard"], "1-1 units: %s" % [Bestiary.stage_units(stage("pine_01"), data.battle)])
    check(Bestiary.stage_units(stage("pine_03"), data.battle) == ["ogre", "goblin", "guard", "archer", "runner"], "1-3: the boss first")
    var u5 := Bestiary.stage_units(stage("pine_05"), data.battle)
    check(u5[0] == "ogre" and u5.has("runner"), "1-5: the boss and what it summons")
    check(Bestiary.stages_of("archer", data) == ["pine_02", "pine_03", "pine_04", "pine_05"], "archers from 1-2 on")
    check(Bestiary.stages_of("ogre", data) == ["pine_03", "pine_05"], "the ogre in 1-3 and 1-5")
    # Timed-wave fixtures (the mechanics tests' stages) count their waves' units too.
    var fx = JSON.parse_string(FileAccess.get_file_as_string("res://tests/fixtures/wave_stages.json"))
    var w1: Dictionary = fx.stages[0]
    check(Bestiary.stage_units(w1, data.battle).has("goblin") and Bestiary.stage_units(w1, data.battle).has("runner"), "wave stage units")

# ---- 2. battle ----

func sim_met(id: String, ticks: int) -> Array:
    var s = BattleSim.new(data, id, {})
    for i in range(ticks):
        s.step()
    var m: Array = s.result().met
    m.sort()
    return m

func test_battle():
    var m1 := sim_met("pine_01", 2)
    check(m1.has("goblin") and not m1.has("ogre") and not m1.has("archer"), "1-1 opening field: %s" % [m1])
    var m3 := sim_met("pine_03", 2)
    check(m3.has("ogre") and m3.has("guard"), "1-3: the boss is met at once: %s" % [m3])
    var s = BattleSim.new(data, "pine_01", {})
    s.step()
    s.reset()
    check(s.result().met.is_empty(), "reset forgets the last run's units")
    s.emit("spawn", {"target": 99})
    check(s.result().met.is_empty(), "a spawn event without a unit records nothing")

# ---- 3. settle ----

func run_of(id: String, met: Array, outcome := "defeat") -> Dictionary:
    return {"stage": id, "outcome": outcome, "gold": 0, "xp": 0, "stars": {}, "drops": [], "met": met}

func test_settle():
    var cfg: Dictionary = SaveStore.new("").cfg
    var b := Profile.fresh(data, cfg, "p-c71")
    check(b.schema == 10 and b.bestiary == {} and Profile.check(b) == "", "a new profile has met nobody")
    var s := Profile.settle(b, "r1", run_of("pine_01", ["goblin", "runner"]), "", cfg, data)
    check(s.body.bestiary == {"goblin": 1, "runner": 1} and s.receipt.met_new == ["goblin", "runner"], "a run adds what it met")
    check(b.bestiary.is_empty(), "the input body is untouched")
    var s2 := Profile.settle(s.body, "r2", run_of("pine_01", ["runner", "guard"]), "", cfg, data)
    check(s2.body.bestiary == {"goblin": 1, "runner": 1, "guard": 1} and s2.receipt.met_new == ["guard"], "only the new one is new")
    var s3 := Profile.settle(s2.body, "r2", run_of("pine_03", ["ogre"]), "", cfg, data)
    check(s3.duplicate and not s3.body.bestiary.has("ogre"), "a replayed run_id adds nothing")
    check(Profile.check(s2.body) == "", "the settled body passes the check")
    var bad: Dictionary = s2.body.duplicate(true)
    bad.bestiary.goblin = 2
    check(Profile.check(bad) == "bestiary.goblin", "a value other than 1 is a damaged save")
    bad.erase("bestiary")
    check(Profile.check(bad) == "bestiary", "no bestiary is a damaged save")
    bad.bestiary = []
    check(Profile.check(bad) == "bestiary", "a bestiary that is not a table is a damaged save")

# ---- 4. migration ----

# A schema 9 body (KES-C-80): what this build writes, without the bestiary.
func v9(stages: Dictionary) -> Dictionary:
    var b := Profile.fresh(data, SaveStore.new("").cfg, "p-v9")
    b.schema = 9
    b.erase("bestiary")
    b.stages = stages
    b.wallet.coins = 321
    return b

# A schema 8 body (KES-C-77): no intros either.
func v8(stages: Dictionary) -> Dictionary:
    var b := v9(stages)
    b.schema = 8
    b.erase("intros")
    return b

# A schema 7 body: the KES-C-34 tree, no talent_free_reset, no bestiary.
func v7(stages: Dictionary) -> Dictionary:
    var b := v8(stages)
    b.schema = 7
    b.erase("talent_free_reset")
    return b

func st(first: bool, clear: bool) -> Dictionary:
    return {"stars": {"clear": clear, "hp": false, "time": false}, "first": first}

func test_migrate():
    var m := Profile.migrate(v9({}), data, "x")
    check(m.ok and m.from == 9 and m.body.schema == 10 and m.body.bestiary == {}, "nothing won: an empty bestiary")
    m = Profile.migrate(v9({"pine_01": st(true, true)}), data, "x")
    check(m.body.bestiary == {"goblin": 1, "runner": 1, "guard": 1}, "1-1 won: its units: %s" % m.body.bestiary)
    m = Profile.migrate(v9({"pine_01": st(true, true), "pine_02": st(true, true), "pine_03": st(false, true)}), data, "x")
    check(Bestiary.ids(data).all(func(u): return m.body.bestiary.has(u)), "1-3 cleared (star only): everyone, the ogre too")
    m = Profile.migrate(v9({"pine_01": st(true, true), "pine_02": st(false, false)}), data, "x")
    check(not m.body.bestiary.has("archer"), "a stage played but never won adds nothing")
    var before := v9({"pine_01": st(true, true)})
    var after: Dictionary = Profile.migrate(before, data, "x").body
    for k in before:
        if k != "schema":
            check(after[k] == before[k], "migration keeps %s" % k)
    check(Profile.check(Profile.normalize(after)) == "", "the migrated body passes the check")
    # Older saves go through every step: schema 8 through KES-C-80's intros step first (no intro
    # queued), schema 7 through KES-C-77's tree step before that.
    m = Profile.migrate(v8({"pine_01": st(true, true), "pine_02": st(true, true)}), data, "x")
    check(m.ok and m.from == 8 and m.body.schema == 10 and m.body.intros == [] and m.body.bestiary.has("archer")
        and not m.body.bestiary.has("ogre") and Profile.check(Profile.normalize(m.body)) == "", "8 -> 9 -> 10: no intros, the bestiary fills")
    var seven := v7({"pine_01": st(true, true), "pine_02": st(true, true)})
    seven.talents = {"strike": 1}
    m = Profile.migrate(seven, data, "x")
    check(m.ok and m.from == 7 and m.body.schema == 10 and m.body.bestiary.has("archer") and not m.body.bestiary.has("ogre")
        and m.body.talents_v7 == {"strike": 1} and m.body.talents.is_empty() and Profile.check(Profile.normalize(m.body)) == "",
        "7 -> 8 -> 9 -> 10: the old tree goes dark (KES-C-77) and the bestiary fills")
    var old := v7({"pine_01": st(true, true), "pine_02": st(true, true)})
    old.schema = 6
    old.gear.erase("worn")
    old.gear.equipped = {"weapon": "", "armor": "", "badge": ""}
    m = Profile.migrate(old, data, "x")
    check(m.ok and m.body.schema == 10 and m.body.bestiary.has("archer") and not m.body.bestiary.has("ogre"), "6 -> 10 fills it as well")
    check(Profile.migrate({"schema": 11}, data, "x").code == "newer", "schema 11 is newer than this build")

# ---- 4b. on disk ----

func test_disk():
    var dir := "user://c71_test/%d" % OS.get_process_id()
    _clear(dir)
    DirAccess.make_dir_recursive_absolute(dir)
    var store = SaveStore.new(dir)
    var body := v9({"pine_01": st(true, true), "pine_02": st(true, true)})
    body.rev = 5
    var fa := FileAccess.open(store.main_path(), FileAccess.WRITE)
    fa.store_string(store.encode(body))
    fa.close()
    var f = BattleFlow.new(data, {}, "user://c71_settings.cfg", dir)
    check(f.save_notice == "" and f.profile.schema == 10 and f.coins() == 321, "the game opens the schema 9 file")
    check(f.profile.bestiary == {"goblin": 1, "runner": 1, "guard": 1, "archer": 1}, "1-1 and 1-2 won: their units: %s" % f.profile.bestiary)
    check(FileAccess.file_exists(store.path("schema9")), "the old file is kept as profile.schema9")
    var again = SaveStore.new(dir).open_profile(data, func(): return "p")
    check(again.migrated_from == 0 and again.body.bestiary == f.profile.bestiary, "it reopens as schema 10 with the same bestiary")
    _clear(dir)

func _clear(dir: String):
    if not DirAccess.dir_exists_absolute(dir):
        return
    for n in DirAccess.get_files_at(dir):
        DirAccess.remove_absolute(dir.path_join(n))
    DirAccess.remove_absolute(dir)

# ---- 5. flow ----

func test_flow():
    var L: Dictionary = ui.layout
    var hb := BattleFlow.rect(L.home_tabs.codex)
    var bar := BattleFlow.rect(L.page_bar)
    var tiles: Array = L.bestiary_tiles.map(func(a): return BattleFlow.rect(a))
    var bt: Array = tiles + [BattleFlow.rect(L.page_back)]
    for i in range(bt.size()):
        check(SCREEN.encloses(bt[i]) and bt[i].size.x >= 96 and bt[i].size.y >= 96, "codex target %s inside, 48 dp" % bt[i])
        check(not bt[i].intersects(BattleFlow.rect(L.bestiary_detail)) and not bt[i].intersects(BattleFlow.rect(L.bestiary_count)),
            "codex target %s clear of the detail and the count" % bt[i])
        for j in range(i + 1, bt.size()):
            check(not bt[i].intersects(bt[j]), "codex targets apart: %s %s" % [bt[i], bt[j]])
    check(tiles.all(func(r): return not r.intersects(bar)), "tiles under the page header")
    check(BattleFlow.rect(L.bestiary_count).position.y >= bar.end.y and BattleFlow.rect(L.bestiary_detail).position.y >= bar.end.y,
        "count and detail under the page header")

    # KES-C-80: the 图鉴 tab opens with the first clear of 1-3 (tests/c80_unlocks.gd checks the
    # whole table); after that this test opens every feature (Unlocks.all_open).
    var f = BattleFlow.new(data, {}, "user://c71_settings.cfg", "")
    check(f.open_home() and f.overlay == "home", "home")
    check(not Unlocks.all_open and f.press(hb.get_center(), 0) == "locked" and f.overlay == "home", "a new profile: 图鉴 not open yet")
    f.profile.stages = {"pine_03": {"stars": {"clear": true, "hp": false, "time": false}, "first": true}}
    check(f.press(hb.get_center(), 0) == "codex" and f.overlay == "codex" and f.profile.bestiary.is_empty(), "1-3 won: 图鉴 opens")
    f.back()
    Unlocks.all_open = true
    f = BattleFlow.new(data, {}, "user://c71_settings.cfg", "")
    check(f.open_home() and f.overlay == "home", "home")
    check(f.press(hb.get_center(), 0) == "codex" and f.overlay == "codex", "the 图鉴 tab opens the codex")
    var m: Dictionary = f.bestiary_model()
    check(m.tiles.size() == 5 and m.met == 0 and m.total == 5 and m.count == "已遇到 0 / 5", "a new profile: five unknown tiles (%s)" % m.count)
    check(m.tiles.all(func(t): return not t.met and t.name == "？？？" and t.desc == "未遇到" and t.tip == "" and t.where == "" and t.kind == ""), "unknown: ？？？ and nothing else")
    check(m.detail.id == "goblin" and m.tiles[0].selected, "nothing met: the first tile shown")
    check(f.press(center(L.bestiary_tiles[4]), 0) == "beast:ogre" and f.bestiary_model().detail.id == "ogre", "a tile tap shows it")
    check(f.press(Vector2(360, 1100), 0) == "blocked" and f.overlay == "codex", "a press between targets does nothing")
    check(f.press(center(L.page_back), 0) == "back" and f.overlay == "home", "返回 goes home (据点)")
    f.press(hb.get_center(), 0)
    check(f.back() == "back" and f.overlay == "home", "device back goes home")
    f.overlay = "map"
    check(f.open_codex() == "blocked" and f.overlay == "map", "the codex opens from home only")
    f.overlay = "home"
    # Play 1-1 a moment, leave from the pause panel: the settlement books what it met.
    check(f.home_go() == "go" and f.overlay == "", "出战")
    f.advance(0.5)
    var met_now: Array = f.sim.result().met
    f.pause()
    f.quit()
    check(f.overlay == "result" and f.receipt.outcome == "defeat", "left from the pause panel")
    check(met_now.size() > 0 and met_now.all(func(u): return f.profile.bestiary.has(u)), "the settlement booked %s" % [met_now])
    check(f.receipt.met_new == met_now, "met_new on the receipt: %s" % [f.receipt.met_new])
    check(f.press(f.result_buttons().home.get_center(), 0) == "home", "回据点")
    check(f.open_codex() == "codex", "图鉴 again")
    m = f.bestiary_model()
    var g: Dictionary = m.tiles[0]
    check(g.met and g.name == "持刀哥布林" and g.kind == "小怪" and g.desc == str(Bestiary.entries(data)[0].desc), "the goblin shows its name, kind, description")
    check(g.where == "出没 1-1、1-2、1-3、1-4、1-5" and g.tip == "应对：" + str(ui.hints.goblin), "... where it appears and the tip: %s / %s" % [g.where, g.tip])
    check(m.detail.id == "ogre", "the last shown entry stays shown")
    check(not m.tiles[4].met and m.tiles[4].name == "？？？", "the ogre still unknown")
    check(m.met == met_now.filter(func(u): return Bestiary.ids(data).has(u)).size(), "count follows: %s" % m.count)
    # A tavern trial run (a team given to new_run) books nothing, the bestiary included.
    var before: Dictionary = f.profile.bestiary.duplicate()
    f.new_run("pine_03", {"lead": "bruno", "aids": [null, null]})
    check(f.trial, "a trial run")
    f.advance(0.5)
    check(f.sim.result().met.has("ogre"), "the trial met the ogre")
    f.pause()
    f.quit()
    check(f.profile.bestiary == before, "a trial run adds nothing to the bestiary")
    # A fresh page opens on the first one met.
    var f2 = BattleFlow.new(data, {}, "user://c71_settings.cfg", "")
    f2.profile.bestiary = {"archer": 1}
    f2.open_home()
    f2.open_codex()
    check(f2.bestiary_model().detail.id == "archer", "opens on the first one met")
    var t: Dictionary = f2.bestiary_model().tiles[2]
    check(t.where == "出没 1-2、1-3、1-4、1-5", "archer stages: %s" % t.where)
    f2.profile.bestiary = {"ogre": 1}
    var o: Dictionary = f2.beast_entry(Bestiary.entries(data)[4])
    check(o.boss and o.kind == "首领" and o.where == "出没 1-3、1-5", "the boss entry: %s %s" % [o.kind, o.where])

# ---- 6. probe ----

func frame(view):
    view.queue_redraw()
    await process_frame
    await process_frame

func check_inside(view, what: String) -> Array:
    var boxes: Array = view.ui_boxes.slice(view.ui_overlay_from)
    var frames: Array = boxes.filter(func(b): return b.kind == "frame")
    var items: Array = boxes.filter(func(b): return b.kind == "text" or b.kind == "sprite")
    check(items.size() > 5, "%s: the probe saw the screen (%d items)" % [what, items.size()])
    check(boxes.filter(func(b): return b.kind == "cut").is_empty(), "%s: no text cut: %s" % [what, boxes.filter(func(b): return b.kind == "cut")])
    for it in items:
        var r: Rect2 = it.rect
        var best = null
        for fr in frames:
            if fr.rect.has_point(r.get_center()) and (best == null or fr.rect.get_area() < best.rect.get_area()):
                best = fr
        var inner: Rect2 = best.inner if best != null else SCREEN
        check(inner.grow(0.5).encloses(r), "%s: %s '%s' %s inside %s %s" % [what, it.kind, it.get("s", it.get("name", "")), r,
            best.name if best != null else "screen", inner])
    var texts: Array = items.filter(func(b): return b.kind == "text")
    for i in range(texts.size()):
        for j in range(i + 1, texts.size()):
            if texts[i].rect.grow(-0.5).intersects(texts[j].rect.grow(-0.5)):
                check(false, "%s: '%s' %s overlaps '%s' %s" % [what, texts[i].s, texts[i].rect, texts[j].s, texts[j].rect])
    # Tile sprites stay above the tile's name, inside the tile.
    for t in view.flow.bestiary_model().tiles:
        var sp: Array = items.filter(func(b): return b.kind == "sprite" and b.name == t.id and t.rect.encloses(b.rect))
        var nm: Array = texts.filter(func(b): return b.s == t.name and t.rect.encloses(b.rect))
        check(sp.size() == 1 and sp[0].met == t.met, "%s: %s tile sprite (%s)" % [what, t.id, "met" if t.met else "silhouette"])
        check(nm.size() >= 1 and not sp.is_empty() and not sp[0].rect.intersects(nm[0].rect), "%s: %s name under its sprite" % [what, t.id])
    # KES-C-79 rules (tests/lib/ui_probe.gd): text and icons inside their frames, text in a box or
    # button at least 24 px; the shared header with its blue-grey 返回 (icon and text).
    for bad in UiProbe.inside(view, 24):
        check(false, "%s: %s" % [what, bad])
    check(UiProbe.icons(view).has("icon_back") and UiProbe.icons(view).has("icon_codex") and UiProbe.texts(view).has("图鉴"),
        "%s: the page header (返回, 图鉴 icon and name)" % what)
    return items

func test_probe():
    var view = load("res://scenes/battle.tscn").instantiate()
    view.manual = true
    view.save_dir = ""
    view.settings_path = "user://c71_settings.cfg"
    root.add_child(view)
    var f = view.flow
    view.ui_probe = true
    check(f.overlay == "home", "the game opens home")
    await frame(view)
    var home_texts: Array = view.ui_boxes.slice(view.ui_overlay_from).filter(func(b): return b.kind == "text").map(func(b): return b.s)
    check(home_texts.has("图鉴"), "home draws 图鉴")
    f.open_codex()
    await frame(view)
    check_inside(view, "nothing met")
    for u in ALL:
        f.profile.bestiary[u] = 1
    for u in ALL:
        f.beast_sel = u
        await frame(view)
        var items := check_inside(view, "all met, %s shown" % u)
        var d: Dictionary = f.bestiary_model().detail
        var texts: Array = items.filter(func(b): return b.kind == "text").map(func(b): return b.s)
        for s in [d.name, d.kind, d.where]:
            check(texts.has(s), "%s: '%s' drawn" % [u, s])
        check(texts.any(func(s): return s == d.desc) and texts.any(func(s): return s == d.tip), "%s: description and tip drawn" % u)
        var big: Array = items.filter(func(b): return b.kind == "sprite" and b.name == u and BattleFlow.rect(f.ui.layout.bestiary_portrait).encloses(b.rect))
        check(big.size() == 1 and big[0].met and big[0].rect.size.y >= 120, "%s: the big sprite in the detail (%s)" % [u, big.map(func(b): return b.rect)])
    root.remove_child(view)
    view.free()

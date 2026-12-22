extends SceneTree
# KES-C-74 two chapters and slower growth outside battle.
#  1. Chapters: battle.json "chapters" give the stage order (1-1 .. 1-5 in chapter 1) and the
#     labels; chapter 2 has no stages yet.
#  2. Stage select: one tab per chapter; chapter 1 shows its five stages, chapter 2 shows
#     下一轮开放 and a tap on it does nothing (the map stays on chapter 1, no run starts), also
#     with every stage of chapter 1 won; after 1-5 there is no 下一关.
#  3. A new chapter is data only: the same ui.json with three more stages listed in chapter
#     2 gives a locked tab until 1-5 is won, then three nodes 2-1 .. 2-3 laid out by the map,
#     a run on 2-1 and 下一关 from 1-5 to 2-1; a third, empty chapter is one more tab.
#  4. Old saves: a schema 6 file (0.3.1) and a schema 8 file from before this card open with
#     level, XP, coins, gear, talents, stars and first clears as they were; the map shows
#     chapter 1 won and 出战 on 1-5; the next level asks the new XP and coin price.
#  5. Growth: the reference player (tests/lib/c74_path.gd) walks 1-1 .. 1-5 from a fresh
#     save with the numbers before this card (tests/fixtures/c74_before.json) and with
#     today's; prints the expected level per stage before / after. Every stage is won by
#     the scripted runs in both; after is never ahead of before and ends lower, with fewer
#     coins and fewer gear drops.
#   godot --headless --path game --script res://tests/c74_chapters.gd
const Unlocks = preload("res://src/meta/unlocks.gd")
const BattleFlow = preload("res://src/ui/battle_flow.gd")
const Content = preload("res://src/battle/battle_content.gd")
const Campaign = preload("res://src/meta/campaign.gd")
const Profile = preload("res://src/meta/profile.gd")
const Progression = preload("res://src/meta/progression.gd")
const SaveStore = preload("res://src/meta/save_store.gd")
const V6 = preload("res://tests/lib/c60_v6.gd")
const Path = preload("res://tests/lib/c74_path.gd")
const CH1 := ["pine_01", "pine_02", "pine_03", "pine_04", "pine_05"]
const TAIL := 10      # runs on 1-5 after the walk (farming before chapter 2 opens)
var failures := 0
var data := {}
var cfg := {}
var save_root := ""
var settings := ""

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
    save_root = "user://c74_%d" % OS.get_process_id()
    settings = save_root.path_join("settings.cfg")
    wipe(save_root)
    DirAccess.make_dir_recursive_absolute(save_root)
    test_data()
    test_map()
    test_new_chapter()
    test_old_saves()
    test_growth()
    wipe(save_root)
    print("C74_CHAPTERS failures=%d" % failures)
    quit(1 if failures else 0)

func wipe(dir: String):
    if not DirAccess.dir_exists_absolute(dir):
        return
    for f in DirAccess.get_files_at(dir):
        DirAccess.remove_absolute(dir.path_join(f))
    for d in DirAccess.get_directories_at(dir):
        wipe(dir.path_join(d))
    DirAccess.remove_absolute(dir)

func win(f, id: String):
    f.new_run(id)
    f.sim._finish("victory", "clear")
    f.step()

func tab(f, i: int) -> Dictionary:
    return f.chapter_model()[i]

# ---- 1. chapters in the data ----

func test_data():
    var ch: Array = Campaign.chapters(data.battle)
    check(ch.size() == 2 and ch[0].stages == CH1 and ch[0].name == "松林要塞", "chapter 1: 1-1 .. 1-5 (%s)" % [ch])
    check(ch[1].stages.is_empty(), "chapter 2 has no stages this round")
    check(Campaign.stage_order(data.battle) == CH1, "stage order through the chapters")
    check(Campaign.locate(data.battle, "pine_04") == [0, 3] and Campaign.locate(data.battle, "nope") == [-1, -1], "locate")
    var one := {"stages": data.battle.stages}
    check(Campaign.chapters(one).size() == 1 and Campaign.stage_order(one) == CH1, "no chapters: one chapter of all stages")

# ---- 2. the stage select ----

func test_map():
    var f = BattleFlow.new(data, {}, settings, "")
    check(f.open_home() and f.open_map() and f.overlay == "map", "map opens from home")
    var tabs: Array = f.chapter_model()
    check(tabs.size() == 2, "two chapter tabs")
    check(tabs[0].title == "第一章" and tabs[0].name == "松林要塞" and tabs[0].open and tabs[0].shown and not tabs[0].soon,
        "chapter 1 tab: open and on show (%s)" % [tabs[0]])
    check(tabs[1].title == "第二章" and tabs[1].name == "下一轮开放" and tabs[1].soon and not tabs[1].open and not tabs[1].shown,
        "chapter 2 tab: 下一轮开放 (%s)" % [tabs[1]])
    check(not tabs[0].rect.intersects(tabs[1].rect) and tabs[0].rect.size.y >= 96 and tabs[1].rect.size.x >= 96, "tabs apart, 48 dp")
    check(f.map_title() == "松林要塞", "map title is the chapter name")
    var nodes: Array = f.map_model()
    check(nodes.map(func(n): return n.id) == CH1, "chapter 1 nodes 1-1 .. 1-5")
    check(nodes.map(func(n): return n.label) == ["1-1 冲出营道", "1-2 突破盾墙", "1-3 攻陷松林要塞", "1-4 夜袭伐木场", "1-5 食人魔王座"],
        "labels %s" % [nodes.map(func(n): return n.label)])
    var area := f.layout("map_stages")
    for i in range(nodes.size()):
        check(area.encloses(nodes[i].rect) and nodes[i].rect.size.y >= 96, "node %d in the stage area" % i)
        for j in range(i + 1, nodes.size()):
            check(not nodes[i].rect.intersects(nodes[j].rect), "nodes %d and %d apart" % [i, j])
        check(not nodes[i].rect.intersects(tabs[0].rect) and not nodes[i].rect.intersects(tabs[1].rect), "node %d clear of the tabs" % i)
    check(nodes[0].rect.position.y > nodes[4].rect.position.y, "1-1 at the bottom, 1-5 at the top")
    # The fixed rects KES-C-79 had (main dac3318 ui.json map_nodes) come out the same.
    check(nodes[0].rect == Rect2(48, 800, 624, 132) and nodes[4].rect == Rect2(48, 224, 624, 132), "same places as before (%s, %s)" % [nodes[0].rect, nodes[4].rect])
    var run0: int = f.runs
    check(f.press(tabs[1].rect.get_center(), 0) == "soon" and f.overlay == "map" and f.map_chapter == 0 and f.runs == run0,
        "tap on chapter 2: nothing opens")
    check(f.press(tabs[0].rect.get_center(), 0) == "chapter:0" and f.map_chapter == 0, "tap on chapter 1 keeps it")
    # Every stage of chapter 1 won: chapter 2 still cannot be entered, 1-5 has no 下一关.
    for id in CH1:
        win(f, id)
    check(f.stage_id == "pine_05" and f.next_stage_id() == "" and not f.result_buttons().has("next"), "after 1-5: no 下一关")
    check(f.open_home() and f.open_map() and f.map_chapter == 0, "map opens on 出战's chapter (1-5)")
    tabs = f.chapter_model()
    check(tabs[1].soon and not tabs[1].open and tabs[0].stars >= 5 and tabs[0].max_stars == 15, "chapter 2 still 下一轮开放; chapter 1 stars %d/15" % tabs[0].stars)
    run0 = f.runs
    check(f.press(tabs[1].rect.get_center(), 0) == "soon" and f.overlay == "map" and f.runs == run0, "chapter 2 still cannot be entered")
    check(f.home_stage() == "pine_05", "出战 stays on 1-5")
    check(f.stage_code("pine_03") == "1-3", "stage code")

# ---- 3. a new chapter is data only ----

func chapter2_data(extra_empty := false) -> Dictionary:
    var d: Dictionary = Content.load_all()
    var src := {"c2_01": "pine_01", "c2_02": "pine_02", "c2_03": "pine_04"}
    var names := {"c2_01": "试作一", "c2_02": "试作二", "c2_03": "试作三"}
    for id in src:
        var s: Dictionary = Content.find_stage(d.battle, src[id]).duplicate(true)
        s.id = id
        s.name = names[id]
        s.reward = ""
        d.battle.stages.append(s)
    d.battle.chapters[1] = {"id": "chapter_2", "name": "试作章", "stages": ["c2_01", "c2_02", "c2_03"]}
    if extra_empty:
        d.battle.chapters.append({"id": "chapter_3", "name": "", "stages": []})
    return d

func test_new_chapter():
    var ui := BattleFlow.load_ui()      # the very same ui.json: nothing per stage or chapter in it
    var f = BattleFlow.new(chapter2_data(), ui, settings, "")
    check(f.stage_order() == CH1 + ["c2_01", "c2_02", "c2_03"], "order runs into chapter 2")
    f.open_home()
    f.open_map()
    var tabs: Array = f.chapter_model()
    check(tabs[1].name == "试作章" and tabs[1].locked and not tabs[1].soon and not tabs[1].open, "chapter 2 with stages: locked before 1-5")
    check(f.press(tabs[1].rect.get_center(), 0) == "locked" and f.map_chapter == 0, "locked chapter cannot be opened")
    for id in CH1:
        win(f, id)
    check(f.next_stage_id() == "c2_01" and f.result_buttons().has("next"), "1-5 victory offers 2-1")
    check(f.open_home() and f.open_map() and f.map_chapter == 1 and f.map_sel == "c2_01", "map opens on 出战's chapter, now chapter 2")
    check(f.press(f.chapter_model()[0].rect.get_center(), 0) == "chapter:0" and f.map_chapter == 0, "back to chapter 1")
    tabs = f.chapter_model()
    check(tabs[1].open and not tabs[1].locked, "chapter 2 opens once 1-5 is won")
    check(f.press(tabs[1].rect.get_center(), 0) == "chapter:1" and f.map_chapter == 1 and f.map_title() == "试作章", "tap shows chapter 2")
    var nodes: Array = f.map_model()
    check(nodes.map(func(n): return n.label) == ["2-1 试作一", "2-2 试作二", "2-3 试作三"], "chapter 2 labels %s" % [nodes.map(func(n): return n.label)])
    check(nodes[0].unlocked and not nodes[1].unlocked and not nodes[2].unlocked, "2-1 open, 2-2 and 2-3 locked")
    var area := f.layout("map_stages")
    for i in range(nodes.size()):
        check(area.encloses(nodes[i].rect), "chapter 2 node %d laid out in the stage area" % i)
        for j in range(i + 1, nodes.size()):
            check(not nodes[i].rect.intersects(nodes[j].rect), "chapter 2 nodes apart")
    check(f.press(nodes[1].rect.get_center(), 0) == "locked", "2-2 locked")
    check(f.press(nodes[0].rect.get_center(), 0) == "select:c2_01" and f.map_sel == "c2_01", "2-1 picked")
    check(f.press(f.layout("map_go").get_center(), 0) == "stage:c2_01" and f.sim.stage.id == "c2_01" and f.overlay == "", "出战 starts 2-1")
    check(f.stage_label() == "2-1 试作一" and f.stage_code("c2_03") == "2-3", "labels in chapter 2")
    f.sim._finish("victory", "clear")
    f.step()
    check(f.result_model().stage_label == "2-1 试作一" and f.next_stage_id() == "c2_02", "2-1 result, 下一关 2-2")
    check(f.open_home() and f.open_map() and f.map_chapter == 1, "map from home after 2-1 shows chapter 2")
    # A third chapter, still empty: one more tab, the same layout.
    var g = BattleFlow.new(chapter2_data(true), ui, settings, "")
    g.open_home()
    g.open_map()
    tabs = g.chapter_model()
    check(tabs.size() == 3 and tabs[2].title == "第三章" and tabs[2].soon and tabs[2].rect.size.x >= 96, "a third chapter: three tabs")
    for i in range(3):
        check(g.layout("map_chapters").encloses(tabs[i].rect), "tab %d inside the tab row" % i)
        for j in range(i + 1, 3):
            check(not tabs[i].rect.intersects(tabs[j].rect), "tabs %d and %d apart" % [i, j])

# ---- 4. old saves ----

func write_raw(dir: String, raw: String):
    DirAccess.make_dir_recursive_absolute(dir)
    var file := FileAccess.open(dir.path_join("profile.sav"), FileAccess.WRITE)
    file.store_string(raw)
    file.close()

func test_old_saves():
    # 0.3.1 (schema 6): 1-1 .. 1-5 won, level 6, gear on the whole team, two talents.
    var v6 := V6.body(data, cfg, V6.copies(), V6.full_set(), V6.team3())
    v6.stages["pine_05"] = {"stars": {"clear": true, "hp": false, "time": true}, "first": true}
    var dir := save_root.path_join("v6")
    write_raw(dir, SaveStore.new("").encode(v6))
    var f = BattleFlow.new(data, {}, settings, dir)
    var b: Dictionary = f.profile
    check(f.save_notice == "" and b.schema == Profile.SCHEMA, "schema 6 file opens (notice '%s')" % f.save_notice)
    check(b.level == 6 and b.xp == 55 and b.wallet == v6.wallet and b.stages == v6.stages and b.gear.stock == v6.gear.stock
        and b.heroes == v6.heroes and b.team == v6.team, "schema 6: level, XP, wallet, stages, gear, heroes, team kept")
    old_progress(f, "schema 6", 6)
    # Schema 8 from before this card: level 9 with 350 XP and 2400 coins in hand.
    var b8 := Profile.fresh(data, cfg, "p-8")
    b8.level = 9
    b8.xp = 350
    b8.wallet = {"coins": 2400, "scrap": 30, "blue": 7}
    b8.team_slots = 3
    for id in ["bruno", "penny", "nick"]:
        b8.heroes.owned[id] = {"stars": 1}
    b8.team = V6.team3()
    b8.gear.stock = {"edge": [1, 1, 0, 0, 0], "plate": [0, 0, 1, 0, 0], "twin": [1, 0, 0, 0, 0]}
    b8.gear.worn = {"bruno": {"weapon": {"id": "edge", "q": 1}, "armor": {"id": "plate", "q": 2}, "badge": {"id": "twin", "q": 0}}}
    b8.talents = {"strike": 2, "vigor": 1}
    for id in CH1:
        b8.stages[id] = {"stars": {"clear": true, "hp": id != "pine_05", "time": false}, "first": true}
    check(Profile.check(b8) == "", "schema 8 body is valid (%s)" % Profile.check(b8))
    dir = save_root.path_join("v8")
    var w: Dictionary = SaveStore.new(dir).commit(b8)
    check(w.ok, "schema 8 file written")
    var g = BattleFlow.new(data, {}, settings, dir)
    var c: Dictionary = g.profile
    check(g.save_notice == "" and c.level == 9 and c.xp == 350 and c.wallet == b8.wallet and c.stages == b8.stages
        and c.gear == b8.gear and c.talents == b8.talents and c.team == b8.team, "schema 8: everything kept")
    old_progress(g, "schema 8", 9)
    # The level already reached stays; the next one asks the new price (XP 100 + 60 x 8, coins 300 + 200 x 8).
    var m: Dictionary = g.level_model()
    check(Progression.level_xp(c, data) == 580 and Progression.level_coins(c, data) == 1900 and m.price_xp == 580
        and m.price_coins == 1900 and not m.can and m.xp_text == "经验 350/580", "level 9 kept, the next costs 580 XP and 1900 coins (%s)" % m.xp_text)

func old_progress(f, what: String, level: int):
    check(Progression.level(f.profile) == level, "%s: level %d" % [what, level])
    f.open_home()
    check(f.open_map(), "%s: map opens" % what)
    for n in f.map_model():
        check(n.unlocked and n.cleared, "%s: %s won and open" % [what, n.label])
    var tabs: Array = f.chapter_model()
    check(tabs[0].open and tabs[1].soon, "%s: chapter 1 open, chapter 2 下一轮开放" % what)
    check(f.home_stage() == "pine_05", "%s: 出战 on 1-5" % what)

# ---- 5. growth before / after ----

func before_data() -> Dictionary:
    var d: Dictionary = Content.load_all()
    var fx: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tests/fixtures/c74_before.json"))
    for k in fx.progression:
        d.progression[k] = fx.progression[k]
    for s in d.battle.stages:
        if fx.pay.has(s.id):
            s.pay = fx.pay[s.id]
    return d

func test_growth():
    var before: Dictionary = Path.walk(before_data(), CH1, TAIL)
    var after: Dictionary = Path.walk(data, CH1, TAIL)
    print("C74_GROWTH 关 | 改前 进关/首通/离开 等级 | 改后 进关/首通/离开 等级 | 改前 首通用场 | 改后 首通用场")
    for i in range(CH1.size()):
        var a: Dictionary = before.rows[i]
        var z: Dictionary = after.rows[i]
        print("C74_GROWTH %s | %d / %d / %d | %d / %d / %d | %d | %d" % [CH1[i], a.enter_level, a.clear_level, a.after_level,
            z.enter_level, z.clear_level, z.after_level, a.tries, z.tries])
        check(a.won and z.won, "%s won by the scripted runs before (%d tries) and after (%d tries)" % [CH1[i], a.tries, z.tries])
        check(z.enter_level <= a.enter_level and z.after_level <= a.after_level, "%s: after never ahead of before" % CH1[i])
    var end_a: int = before.rows[CH1.size() - 1].after_level
    var end_z: int = after.rows[CH1.size() - 1].after_level
    print("C74_GROWTH 合计 场数 %d / %d · 胜 %d / %d · 金币收入 %d / %d · 掉落 %d / %d 件 · 打完第一章 %d / %d 级 · 再刷 1-5 %d 场后 %d / %d 级" % [
        before.runs, after.runs, before.wins, after.wins, before.coins, after.coins, before.drops, after.drops, end_a, end_z,
        TAIL, before.tail_level, after.tail_level])
    check(end_z < end_a and after.tail_level < before.tail_level, "slower: chapter 1 ends at level %d (was %d), +%d runs %d (was %d)" % [
        end_z, end_a, TAIL, after.tail_level, before.tail_level])
    check(after.coins < before.coins * 0.8 and after.drops < before.drops * 0.7, "fewer coins (%d / %d) and drops (%d / %d)" % [
        after.coins, before.coins, after.drops, before.drops])

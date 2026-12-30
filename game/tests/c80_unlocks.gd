extends SceneTree
# KES-C-80 功能按关开放与首次引导 (C-72 plan A, data/unlocks.json) on the real content:
#   - a new profile: 英雄 / 天赋 / 酒馆 / 图鉴 tabs grey with the stage that opens them, a press
#     does nothing; no level badge, tickets, scrap, 编队, stage or hero stars; the hero card and
#     工坊 do not open;
#   - 1-1 → 英雄 and (KES-C-101, C-94#37) 技能天赋, 1-2 → 编队 and 关卡星章, 1-3 → 图鉴, 1-4 → 酒馆
#     and hero stars, 1-5 → 工坊 and the chapter 2 preview (KES-C-74's tab: "通关 1-5" → "下一轮开放"),
#     each on its first clear only; no 远征团等级 any more;
#   - before 关卡星章 a run books the clear star alone and no star tickets; before 酒馆 tickets
#     are booked but not shown, and its first clear says how many were saved up;
#   - each intro once: the result's main button goes home, the tab glows, one step on the page,
#     a tap off the target (or back) skips it, a restart before it ran shows it again, never after;
#   - old saves (schema 8 and schema 1): KES-C-101 kept aside, a new profile with nothing open;
#   - every screen and the intro bubble through the layout probe (KES-C-52 / KES-C-79).
#   godot --headless --path game --script res://tests/c80_unlocks.gd
const Showcase = preload("res://src/meta/showcase.gd")   # KES-C-122 test seam
const BattleFlow = preload("res://src/ui/battle_flow.gd")
const Profile = preload("res://src/meta/profile.gd")
const SaveStore = preload("res://src/meta/save_store.gd")
const Progression = preload("res://src/meta/progression.gd")
const Heroes = preload("res://src/meta/heroes.gd")
const Unlocks = preload("res://src/meta/unlocks.gd")
const Content = preload("res://src/battle/battle_content.gd")
const TeamRules = preload("res://src/meta/team_rules.gd")
const UiProbe = preload("res://tests/lib/ui_probe.gd")
const ROOT := "user://c80_unlocks"
const SETTINGS := "user://c80_unlocks/settings.cfg"
var failures := 0
var checks := 0
var data: Dictionary
var concept_icons: Array = []

func check(ok: bool, what: String):
    checks += 1
    if not ok:
        failures += 1
        printerr("FAIL ", what)

# KES-C-100: gear.json ships the new gear on; this test checks the old three-slot gear, workshop and
# first clear badges (still there behind the switch), so it runs with the switch off (Gear.test_off).
const GearSwitch = preload("res://src/meta/gear.gd")

func _initialize():
    Showcase.off = true     # KES-C-122: the hero show and its 编队 guide are tests/c122_showcase.gd's subject
    GearSwitch.test_off = true
    run.call_deferred()

func run():
    data = Content.load_all()
    wipe(ROOT)
    DirAccess.make_dir_recursive_absolute(ROOT)
    var ui: Dictionary = BattleFlow.load_ui()
    for k in ui.icon_concepts:
        if k != "note":
            concept_icons.append(str(ui.icon_concepts[k]))
    test_table()
    test_new_profile()
    test_chapter_one()
    test_skip_and_restart()
    test_old_saves()
    await test_screens()
    wipe(ROOT)
    print("C80_UNLOCKS failures=%d checks=%d" % [failures, checks])
    quit(1 if failures else 0)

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

func center(r) -> Vector2:
    return (r if r is Rect2 else BattleFlow.rect(r)).get_center()

func tab(f, key: String) -> Vector2:
    return center(f.ui.layout.home_tabs[key])

# Wins stage id at once with all three stars in reach (20 s, nobody down), then the result.
func win(f, id: String):
    f.new_run(id)
    f.sim.tick_count = 1200
    f.sim._finish("victory", "clear")
    f.step()

func tab_state(f) -> Dictionary:
    var out := {}
    for t in f.home_model().tabs:
        out[t.key] = t.lock_code if t.locked else "open"
    return out

func ticket_kind() -> String:
    return str(data.progression.recruit_tickets.ticket)

# ---- the table ----

func test_table():
    var order := ["hero", "talent", "team", "stars", "codex", "tavern", "hero_star", "workshop", "chapter2", "nightmare"]
    check(data.unlocks.features.map(func(x): return str(x.id)) == order, "the opening order of C-72 plan A (KES-C-101: 技能天赋 with 英雄)")
    var at := {}
    for x in data.unlocks.features:
        at[str(x.id)] = str(x.stage)
    check(at == {"hero": "pine_01", "talent": "pine_01", "team": "pine_02", "stars": "pine_02", "codex": "pine_03",
        "tavern": "pine_04", "hero_star": "pine_04", "workshop": "pine_05", "chapter2": "pine_05", "nightmare": "pine_05"},
        "1-1 英雄和技能天赋 → 1-2 编队和星章 → 1-3 图鉴 → 1-4 酒馆和星级 → 1-5 工坊、第二章预告和噩梦 (KES-C-142) (%s)" % [at])
    check(Unlocks.with_intro(order, data) == ["hero", "talent", "team", "codex", "tavern", "workshop"], "the features with an intro")
    var b := Profile.fresh(data, SaveStore.load_config(), "p")
    check(Unlocks.open_ids(b, data).is_empty() and Unlocks.is_open(b, "map", data), "new profile: nothing of the table open, the rest is")
    check(not Unlocks.all_open, "the seam is off here")

# ---- a new profile ----

func test_new_profile():
    var f = BattleFlow.new({}, {}, SETTINGS, "")
    f.quit()
    check(f.open_home() and f.overlay == "home", "home")
    check(tab_state(f) == {"hero": "1-1", "talent": "1-1", "home": "open", "tavern": "1-4", "codex": "1-3"},
        "the tabs keep their places, grey with the stage that opens them: %s" % [tab_state(f)])
    for k in ["hero", "talent", "tavern", "codex"]:
        check(f.press(tab(f, k), 0) == "locked" and f.overlay == "home", "%s: a press does nothing" % k)
    var m: Dictionary = f.home_model()
    check(not m.level_on and m.chips.map(func(c): return c.icon) == ["icon_gold"] and not m.team_on and not m.stars_on and not m.hero_star_on,
        "no level badge, only coins, no 编队, no stage or hero stars")
    check(not m.tabs.any(func(t): return t.dot), "no red dot on a grey tab (the starting talent point waits for 天赋)")
    check(f.press(center(f.ui.layout.home_heroes.lead), 0) == "locked" and f.overlay == "home", "Bruno's card does not open the hero page yet")
    check(f.press(center(f.ui.layout.home_level), 0) == "blocked" and f.press(center(f.ui.layout.home_team), 0) == "blocked"
        and f.overlay == "home", "the level badge and 编队 are not there")
    check(f.press(center(f.ui.layout.home_chapter), 0) == "map" and f.overlay == "map", "选关 is open from the start")
    var mp: Dictionary = f.map_page()
    check(not mp.stars_on and mp.chapters[1].soon and mp.chapters[1].name == "通关 1-5", "the map: no stars, chapter 2 says 通关 1-5 (%s)" % mp.chapters[1].name)
    f.back()
    f.open_hero("bruno")
    check(f.press(center(f.ui.layout.hero_ws), 0) == "locked" and f.overlay == "hero" and not f.hero_model().ws_open
        and f.hero_model().ws_code == "1-5" and not f.hero_model().stars_on, "工坊 grey until 1-5, no hero stars")
    var p: Dictionary = f.prepare_model()
    check(p.cards.all(func(c): return c.star_text == "" and c.star_damage == ""), "formation cards: no hero stars")

# ---- chapter 1 in order ----

func test_chapter_one():
    var dir := fresh_dir("chapter")
    var f = BattleFlow.new({}, {}, SETTINGS, dir)
    f.quit()
    f.open_home()
    # 1-1: not rated, tickets booked but hidden, 英雄 and 技能天赋 open, 回据点穿上徽记.
    win(f, "pine_01")
    var r: Dictionary = f.result_model()
    check(not f.receipt.rated and f.receipt.unlocks == ["hero", "talent"], "1-1 receipt: not rated, opens 英雄 and 技能天赋 %s" % [f.receipt.unlocks])
    check(f.sim.stars().hp and f.sim.stars().time and f.profile.stages.pine_01.stars == {"clear": true, "hp": false, "time": false}
        and f.campaign.stars_of("pine_01") == {"clear": true, "hp": false, "time": false} and f.campaign.unlocked("pine_02"),
        "the run earned three stars, only the clear is booked (1-2 opens)")
    check(int(f.receipt.tickets) == 11 and int(f.profile.wallet[ticket_kind()]) == 11, "11 tickets booked (victory 1, first clear 10, no star tickets)")
    check(not r.rated and r.unlocks.line == "英雄、技能天赋" and r.unlocks.banked == "", "result: no star row, 新功能 英雄、技能天赋")
    check(not r.cells.any(func(c): return c.icon == "icon_ticket") and r.cells[0].text == "双翼徽记", "result cells: the badge, no ticket cell")
    var b: Dictionary = f.result_buttons()
    check(b.main_kind == "home" and f.result_intro_text() == "回据点穿上徽记" and b.retry == BattleFlow.rect(f.ui.layout.result_sub.left)
        and b.next == BattleFlow.rect(f.ui.layout.result_sub.right), "回据点穿上徽记 leads, 重试 and 下一关 under it")
    check(f.profile.intros == ["hero", "talent"], "the hero and tree intros are queued (%s)" % [f.profile.intros])
    check(Heroes.level(f.profile, "bruno", data) == 3, "80 XP: Bruno 3 级 (design section 6)")
    check(f.press(center(b.main), 0) == "home" and f.overlay == "home", "回据点")
    check(tab_state(f).hero == "open" and tab_state(f).talent == "open" and not f.home_model().level_on
        and f.home_model().chips.map(func(c): return c.icon) == ["icon_gold", "icon_scrap"], "据点: 英雄 and 天赋 lit, no level badge, coins and scrap")
    # The intro: the 英雄 tab glows, KES-C-102 the 装备 tab of the page switch, the bag's badge, 穿上.
    var it: Dictionary = f.intro_model()
    check(it.get("id", "") == "hero" and it.rect == BattleFlow.rect(f.ui.layout.home_tabs.hero) and it.text == "新功能：英雄", "intro step 1: the 英雄 tab")
    check(f.press(tab(f, "hero"), 0) == "hero" and f.overlay == "hero" and f.hero_seg == "overview", "the tab opens the hero page on 概览")
    it = f.intro_model()
    check(it.get("step", -1) == 1 and it.rect == BattleFlow.rect(f.ui.layout.hero_seg.gear) and it.text == "点装备", "intro step 2: the 装备 tab")
    check(f.press(it.rect.get_center(), 0) == "seg:gear" and f.hero_seg == "gear", "the press shows 装备")
    it = f.intro_model()
    var twin := Progression.gear_ids(data).find("twin")
    check(it.get("step", -1) == 2 and it.rect == BattleFlow.rect(f.ui.layout.hero_bag[twin]), "intro step 3: the badge in the bag")
    check(f.press(it.rect.get_center(), 0) == "focus" and f.hero_focus == "twin", "the press picks the badge")
    it = f.intro_model()
    check(it.get("step", -1) == 3 and it.rect == f.layout("hero_act") and it.text == "穿上它", "intro step 4: 穿上")
    check(f.press(it.rect.get_center(), 0) == "equip" and Progression.slot_item(f.profile, "bruno", "badge", data).get("id", "") == "twin",
        "the press puts the badge on")
    check(f.intro_id == "" and f.intro_model().is_empty() and f.profile.intros == ["talent"], "the hero intro is over")
    f.back()
    # KES-C-101: then the tree's: the 天赋 tab, a node that takes a point, 学会.
    var it2: Dictionary = f.intro_model()
    check(it2.get("id", "") == "talent" and it2.rect == BattleFlow.rect(f.ui.layout.home_tabs.talent), "intro: the 天赋 tab")
    f.press(tab(f, "talent"), 0)
    it2 = f.intro_model()
    var open_ids: Array = f.tree_ids().filter(func(id): return f.tree_node_rect(str(id)) == it2.get("rect", Rect2()))
    check(f.overlay == "tree" and it2.get("step", -1) == 1 and open_ids.size() == 1 and f.tree_state(str(open_ids[0])) == "open", "intro: a node that can take a point")
    f.press(it2.rect.get_center(), 0)
    it2 = f.intro_model()
    check(it2.get("step", -1) == 2 and it2.rect == f.layout("tree_act"), "intro: the button")
    var free: int = Heroes.points_free(Heroes.entry(f.profile, "bruno", data), data, "bruno")
    check(f.press(it2.rect.get_center(), 0) == "unlock" and Heroes.points_free(Heroes.entry(f.profile, "bruno", data), data, "bruno") == free - 1
        and f.profile.intros.is_empty(), "the press puts the point in, the intros are over")
    f.back()
    check(f.intro_model().is_empty(), "and nothing comes back on home")
    # 1-2: still not rated (星章 opens with it), 编队 and 星章 open.
    win(f, "pine_02")
    check(not f.receipt.rated and f.receipt.unlocks == ["team", "stars"] and f.profile.stages.pine_02.stars.hp == false,
        "1-2: not rated yet, opens 编队 and 关卡星章")
    check(f.result_buttons().main_kind == "home" and f.result_intro_text() == "回据点编队" and f.profile.intros == ["team"], "回据点编队")
    f.open_home()
    check(f.home_model().team_on and f.home_model().stars_on, "据点: 编队 and the chapter card's stars")
    it = f.intro_model()
    check(it.get("id", "") == "team" and it.rect == f.layout("home_team"), "intro: 编队")
    # KES-C-101: 佩妮 (the 1-2 gift) is already in the new slot, so the intro is the one step.
    check(TeamRules.slots(f.roster.team) == ["bruno", "penny", null] and f.profile.heroes.owned.has("penny"), "佩妮 given and placed in the opened slot: %s" % [TeamRules.slots(f.roster.team)])
    check(f.press(it.rect.get_center(), 0) == "team" and f.overlay == "prepare" and f.profile.intros.is_empty(), "编队 opens the formation, the intro is over")
    f.back()
    # 1-3: rated, 图鉴 (a dot only).
    win(f, "pine_03")
    check(f.receipt.rated and f.profile.stages.pine_03.stars == {"clear": true, "hp": true, "time": true} and int(f.receipt.tickets) == 17,
        "1-3 is rated: three stars, 17 tickets")
    check(f.receipt.unlocks == ["codex"] and f.profile.intros == ["codex"] and f.result_model().rated, "1-3 opens 图鉴")
    f.open_home()
    check(tab_state(f) == {"hero": "open", "talent": "open", "home": "open", "tavern": "1-4", "codex": "open"}, "据点 after 1-3: %s" % [tab_state(f)])
    var dots: Array = f.home_model().tabs.filter(func(t): return t.dot).map(func(t): return t.key)
    check(dots == ["talent", "codex"], "天赋 (free points) and 图鉴 (new) have dots: %s" % [dots])
    check(f.intro_model().is_empty(), "a dot intro does not spotlight")
    check(f.press(tab(f, "codex"), 0) == "codex" and f.profile.intros.is_empty(), "opening 图鉴 ends its dot")
    f.back()
    check(not f.home_model().tabs.any(func(t): return t.key == "codex" and t.dot), "no 图鉴 dot any more")
    # 1-4: 酒馆 and hero stars; the saved-up tickets are told once.
    var before := int(f.profile.wallet[ticket_kind()])
    check(before == 39 and not f.home_model().chips.any(func(c): return c.icon == "icon_ticket"), "39 tickets saved up, still hidden")
    win(f, "pine_04")
    var total := int(f.profile.wallet[ticket_kind()])
    r = f.result_model()
    check(total == 56 and f.receipt.unlocks == ["tavern", "hero_star"] and r.unlocks.banked == "已攒下 56 张招募券",
        "1-4 opens 酒馆 and hero stars, the result says 已攒下 56 张招募券 (%s)" % r.unlocks.banked)
    check(r.cells.any(func(c): return c.icon == "icon_ticket"), "the ticket cell shows from now on")
    f.open_home()
    check(f.home_model().chips.map(func(c): return c.icon) == ["icon_gold", "icon_ticket", "icon_scrap"] and f.home_model().hero_star_on,
        "据点: tickets and hero stars")
    it = f.intro_model()
    check(it.get("id", "") == "tavern", "intro: the 酒馆 tab")
    f.press(tab(f, "tavern"), 0)
    it = f.intro_model()
    check(f.overlay == "tavern" and it.get("step", -1) == 1 and it.rect == f.tavern.layout("multi") and it.text == "已攒下 56 张招募券，试试十连",
        "intro: 十连 with the saved-up tickets (%s)" % it.get("text", ""))
    check(f.press(it.rect.get_center(), 0) == "tavern:multi" and f.profile.intros.is_empty(), "十连 pulls, the intro is over")
    f.tavern.state = "main"
    f.back()
    # 1-5: 工坊, the chapter 2 tab and (KES-C-142) 噩梦; nothing comes again on a replay.
    win(f, "pine_05")
    check(f.receipt.unlocks == ["workshop", "chapter2", "nightmare"] and f.result_buttons().main_kind == "home" and not f.result_buttons().has("next")
        and f.result_buttons().retry == BattleFlow.rect(f.ui.layout.result_sub.mid), "1-5 opens 工坊 and the chapter 2 preview; 回据点, 重试")
    f.open_home()
    var mp: Dictionary = f.map_page()
    check(mp.chapters[1].title == "第二章" and mp.chapters[1].name == "下一轮开放" and mp.chapters[1].soon, "the map's chapter 2 tab: 下一轮开放")
    it = f.intro_model()
    check(it.get("id", "") == "workshop" and it.rect == BattleFlow.rect(f.ui.layout.home_tabs.hero), "intro: the 英雄 tab for 工坊")
    f.press(tab(f, "hero"), 0)
    it = f.intro_model()
    check(it.rect == f.layout("hero_ws") and f.press(it.rect.get_center(), 0) == "workshop" and f.overlay == "workshop", "intro: 工坊 opens")
    check(f.profile.intros.is_empty(), "every intro ran once")
    win(f, "pine_01")
    check(f.receipt.unlocks.is_empty() and f.receipt.rated and f.result_buttons().main_kind == "next" and f.profile.intros.is_empty(),
        "a replay of 1-1 opens nothing, is rated now (旧关可重打补星), 下一关 again")
    check(f.profile.stages.pine_01.stars == {"clear": true, "hp": true, "time": true} and int(f.receipt.tickets) == 1 + 2 * 2,
        "1-1 replayed: the two stars it lacked, with their tickets")
    var g = BattleFlow.new({}, {}, SETTINGS, dir)
    g.quit()
    g.open_home()
    check(g.intro_model().is_empty() and g.profile.intros.is_empty() and tab_state(g).values().all(func(v): return v == "open"),
        "a restart: everything open, no intro again")

# ---- skipping and restarting ----

func test_skip_and_restart():
    var dir := fresh_dir("skip")
    var f = BattleFlow.new({}, {}, SETTINGS, dir)
    f.quit()
    win(f, "pine_01")
    # Restart before home: the intro is still queued and shows then.
    var g = BattleFlow.new({}, {}, SETTINGS, dir)
    g.quit()
    g.open_home()
    check(g.profile.intros == ["hero", "talent"] and g.intro_model().get("id", "") == "hero", "killed before home: the intro shows after a restart")
    check(g.press(center(g.ui.layout.home_go), 0) == "intro_skip" and g.overlay == "home" and g.intro_model().get("id", "") == "talent",
        "a press off the target skips it and does nothing else; the next intro (技能天赋) shows")
    check(g.press(center(g.ui.layout.home_go), 0) == "intro_skip" and g.intro_model().is_empty(), "that one skipped too")
    check(g.press(center(g.ui.layout.home_chapter), 0) == "map", "the next press works as usual")
    var h = BattleFlow.new({}, {}, SETTINGS, dir)
    h.quit()
    h.open_home()
    check(h.profile.intros.is_empty() and h.intro_model().is_empty(), "the skipped intros never come back")
    # Device back skips too; leaving the page on its own step ends it.
    win(h, "pine_02")
    h.open_home()
    check(h.profile.intros == ["team"] and h.back() == "intro_skip" and h.overlay == "home" and h.profile.intros.is_empty(),
        "device back on 据点 skips the intro, even before anything drew it")
    # Leaving a page on its own step ends the intro too (the tree's, on a fresh folder).
    var dir2 := fresh_dir("skip_tree")
    var k = BattleFlow.new({}, {}, SETTINGS, dir2)
    k.quit()
    win(k, "pine_01")
    k.open_home()
    k.back()                       # skips the hero intro
    k.press(tab(k, "talent"), 0)
    check(k.overlay == "tree" and k.intro_model().get("step", -1) == 1, "on the tree's step")
    check(k.back() == "intro_skip" and k.overlay == "tree" and k.profile.intros.is_empty(), "back on the page's step: skipped, the page stays")


# ---- old saves ----

func write_body(dir: String, b: Dictionary):
    var w := FileAccess.open(dir.path_join("profile.sav"), FileAccess.WRITE)
    w.store_string(SaveStore.new("").encode(b))
    w.close()

func test_old_saves():
    # KES-C-101 (design KES-C-94 section 8): a schema 8 save that won 1-1 .. 1-3 is kept aside
    # and the game starts over: nothing open, no intro, the wipe notice.
    var dir := fresh_dir("v8")
    var b := {"schema": 8, "rev": 30, "profile_id": "p-v8", "team": {"lead": "bruno", "aids": [null, null]}, "wallet": {"coins": 90, "scrap": 0},
        "stages": {"pine_01": {"first": true, "stars": {"clear": true, "hp": true, "time": false}}}}
    write_body(dir, b)
    var f = BattleFlow.new({}, {}, SETTINGS, dir)
    check(f.save_notice == "wiped" and f.profile.schema == Profile.SCHEMA and f.profile.intros == [] and f.profile.stages.is_empty(),
        "schema 8: kept aside, a new profile")
    f.quit()
    f.open_home()
    check(tab_state(f) == {"hero": "1-1", "talent": "1-1", "home": "open", "tavern": "1-4", "codex": "1-3"} and not f.home_model().team_on,
        "nothing open: %s" % [tab_state(f)])
    check(f.intro_model().is_empty(), "no intro")
    # Schema 1 (plain JSON): the same.
    var dir1 := fresh_dir("v1")
    var v1 := {"schema": 1, "profile_id": "p-v1", "team": {"lead": "bruno", "aids": [null, null], "level": 3, "xp": 40},
        "heroes": {"bruno": {"stars": 1}}, "wallet": {"coins": 90}, "stars_by_stage": {"pine_01": 3},
        "flags": {"first:pine_01": true, "first:pine_02": true}}
    var w := FileAccess.open(dir1.path_join("profile.sav"), FileAccess.WRITE)
    w.store_string(JSON.stringify(v1))
    w.close()
    var g = BattleFlow.new({}, {}, SETTINGS, dir1)
    check(g.save_notice == "wiped" and g.profile.schema == Profile.SCHEMA and g.profile.intros == [] and Profile.check(g.profile) == "", "schema 1: a new profile")
    for v in range(1, Profile.SCHEMA):
        check(Profile.migrate({"schema": v, "profile_id": "p"}, data, "p").code == "old", "%d: old, not converted" % v)
    var bad := Profile.fresh(data, SaveStore.load_config(), "p")
    bad.intros = [3]
    check(Profile.check(bad) == "intros", "intros must be feature IDs")

# ---- screens through the probe ----

func new_view():
    var view = load("res://scenes/battle.tscn").instantiate()
    view.manual = true
    view.save_dir = ""
    view.settings_path = SETTINGS
    root.add_child(view)
    view.ui_probe = true
    return view

func frame(view):
    view.queue_redraw()
    await process_frame
    await process_frame

func screen(view, what: String):
    await frame(view)
    for bad in UiProbe.inside(view, 24, view.ui_overlay_from, 4):
        check(false, "%s: %s" % [what, bad])
    var kinds: Dictionary = UiProbe.button_kinds(view)
    check(int(kinds.get("primary", 0)) <= 1 and int(kinds.get("secondary", 0)) <= 2, "%s: one primary, at most two secondary (%s)" % [what, kinds])
    for ic in UiProbe.icons(view):
        check(concept_icons.has(ic), "%s: icon %s is in the one-icon-one-concept table" % [what, ic])

# The intro layer on its own: the bubble's text inside its box at 24 px or more, clear of the target.
func intro_screen(view, what: String):
    await frame(view)
    var m: Dictionary = view.flow.intro_model()
    check(not m.is_empty(), "%s: an intro step shows" % what)
    for bad in UiProbe.inside(view, 24, view.ui_intro_from, 1):
        check(false, "%s (intro): %s" % [what, bad])
    var texts: Array = view.ui_boxes.slice(view.ui_intro_from).filter(func(x): return x.kind == "text")
    check(texts.size() == 1 and texts[0].s == m.get("text", "") and not texts[0].rect.intersects(m.rect), "%s: one line, off the target" % what)

func test_screens():
    var view = new_view()
    var f = view.flow
    f.quit()
    f.open_home()
    await screen(view, "home (new)")
    var grey: Array = view.ui_boxes.slice(view.ui_overlay_from).filter(func(x): return x.kind == "text" and x.s in ["1-1", "1-3", "1-4"] and x.rect.position.y > 1100)
    check(grey.size() == 4, "four lock tags with their stage on the tab bar (%d)" % grey.size())
    f.open_map()
    await screen(view, "map (new)")
    f.back()
    f.open_hero("bruno")
    await screen(view, "hero page (new: 工坊 grey with 1-5)")
    check(UiProbe.texts(view).has("1-5"), "工坊's lock tag says 1-5")
    f.back()
    f.new_run("pine_01")
    f.sim.tick_count = 1200
    f.sim._finish("victory", "clear")
    f.step()
    await screen(view, "result 1-1 (新功能, no stars)")
    check(UiProbe.texts(view).has("新功能") and UiProbe.texts(view).has("回据点穿上徽记"), "the 新功能 strip and 回据点穿上徽记")
    f.press(f.result_buttons().main.get_center(), 0)
    await screen(view, "home after 1-1")
    await intro_screen(view, "intro: the 英雄 tab")
    f.press(tab(f, "hero"), 0)
    await intro_screen(view, "intro: the badge")
    f.press(f.intro_model().rect.get_center(), 0)
    await intro_screen(view, "intro: 穿上")
    f.press(f.intro_model().rect.get_center(), 0)
    f.back()
    for id in ["pine_02", "pine_03"]:
        f.new_run(id)
        f.sim.tick_count = 3000
        f.sim._finish("victory", "clear")
        f.step()
        await screen(view, "result %s" % id)
        f.open_home()
        f.back()     # skip the intro
    await screen(view, "home after 1-3")
    f.new_run("pine_04")
    f.sim.tick_count = 1200
    f.sim._finish("victory", "clear")
    f.step()
    await screen(view, "result 1-4 (已攒下 n 张)")
    check(UiProbe.texts(view).any(func(t): return t.begins_with("已攒下")), "the saved-up tickets line")
    f.open_home()
    await intro_screen(view, "intro: the 酒馆 tab")
    f.press(tab(f, "tavern"), 0)
    await intro_screen(view, "intro: 十连")
    f.back()
    f.back()
    f.new_run("pine_05")
    f.sim.tick_count = 1200
    f.sim._finish("victory", "clear")
    f.step()
    await screen(view, "result 1-5")
    f.open_home()
    f.back()
    await screen(view, "home (all open)")
    f.open_map()
    await screen(view, "map with the chapter 2 tab")
    check(UiProbe.texts(view).has("下一轮开放"), "第二章 下一轮开放")
    view.free()

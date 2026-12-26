extends SceneTree
# KES-C-79 UI framework (C-72 plan A): the five fixed tabs and the four layers, one layer up
# on 返回 and device back from every page, the shared page header, one primary button per
# screen (at most two secondary), every drawn icon in the one-icon-one-concept table, and on
# every screen (new and rich profile, worst-case numbers) every text and icon inside its
# frame, clear of each other, at 24 px or more (layout probe, as KES-C-52).
#   godot --headless --path game --script res://tests/c79_ui.gd
const Unlocks = preload("res://src/meta/unlocks.gd")
const BattleFlow = preload("res://src/ui/battle_flow.gd")
const Progression = preload("res://src/meta/progression.gd")
const Heroes = preload("res://src/meta/heroes.gd")
const Slots = preload("res://tests/lib/slots.gd")
const UiProbe = preload("res://tests/lib/ui_probe.gd")
const SETTINGS := "user://c79_ui_settings.cfg"
var failures := 0
var checks := 0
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
    GearSwitch.test_off = true
    Unlocks.all_open = true      # KES-C-80: every feature open, no intros (tests/c80_unlocks.gd checks the opening)
    run.call_deferred()

func run():
    DirAccess.remove_absolute(SETTINGS)
    var ui: Dictionary = BattleFlow.load_ui()
    for k in ui.icon_concepts:
        if k != "note":
            concept_icons.append(str(ui.icon_concepts[k]))
    test_tabs_and_layers()
    test_forge_again()
    test_team_hint()
    test_result_buttons()
    await test_screens(false)
    await test_screens(true)
    await test_battle_icons()
    DirAccess.remove_absolute(SETTINGS)
    print("C79_UI failures=%d checks=%d" % [failures, checks])
    quit(1 if failures else 0)

func center(r: Array) -> Vector2:
    return BattleFlow.rect(r).get_center()

# ---- layers and the way back ----

func test_tabs_and_layers():
    var f = BattleFlow.new({}, {}, SETTINGS, "")
    var L: Dictionary = f.ui.layout
    f.quit()
    check(f.open_home() and f.overlay == "home", "L0: home")
    var m: Dictionary = f.home_model()
    check(m.tabs.map(func(t): return [t.label, t.icon]) == [["英雄", "icon_hero"], ["天赋", "icon_talent"], ["据点", "icon_fort"],
        ["酒馆", "icon_tavern"], ["图鉴", "icon_codex"]], "five tabs, icon and name, fixed order: %s" % [m.tabs.map(func(t): return t.label)])
    # Every tab opens (Unlocks.all_open; the stage-by-stage opening is tests/c80_unlocks.gd).
    var pages := {"hero": "hero", "talent": "tree", "home": "home", "tavern": "tavern", "codex": "codex"}
    for k in pages:
        check(f.press(center(L.home_tabs[k]), 0) != "blocked" and f.overlay == pages[k], "tab %s opens %s" % [k, pages[k]])
        if f.overlay != "home":
            check(f.press(center(L.page_back), 0) in ["back", "tavern:close"] and f.overlay == "home", "%s: the header's 返回 goes home" % k)
    # Every entry the old home had is still reachable: 英雄 (tab, card), 编队, 天赋, 图鉴, 酒馆,
    # 工坊 (hero page), 选关 (chapter card), 设置 (KES-C-101: the expedition level badge is gone).
    var entries := [[center(L.home_heroes.lead), "hero"], [center(L.home_team), "prepare"], [center(L.home_chapter), "map"],
        [center(L.home_settings), "settings"]]
    for e in entries:
        check(f.press(e[0], 0) != "blocked" and f.overlay == e[1], "home reaches %s" % e[1])
        check(f.back() in ["back", "cancel"] and f.overlay == "home", "%s: back is one layer up (home)" % e[1])
    # One layer up from every page, never by where it was opened from.
    var up := {"map": "home", "prepare": "home", "hero": "home", "tree": "home", "codex": "home",
        "settings": "home", "workshop": "hero"}
    for page in up:
        f.overlay = "home"
        match page:
            "map":
                f.open_map()
            "prepare":
                f.open_prepare()
            "hero":
                f.open_hero("bruno")
            "tree":
                f.open_tree()
            "codex":
                f.open_codex()
            "settings":
                f.overlay = "settings"
            "workshop":
                f.open_hero("bruno")
                f.open_workshop()
        check(f.overlay == page, "%s opened" % page)
        f.back()
        check(f.overlay == up[page], "back from %s: %s (got %s)" % [page, up[page], f.overlay])
    # 重置 on the tree (KES-C-77's confirm box, an L3 popup): back closes it, the tree stays.
    f.overlay = "home"
    f.profile.wallet.coins = 1000
    f.open_tree("bruno")
    f.tree_light("w_charge")
    check(f.press(center(L.page_side), 0) == "confirm" and f.tree_confirm, "the header's red 重置 asks first")
    check(f.back() == "cancel" and f.overlay == "tree" and not f.tree_confirm, "back closes the confirm box, the tree stays")
    f.back()
    f.open_tree()
    f.press(center(L.page_side), 0)
    check(f.press(center(L.tree_confirm.yes), 0) == "reset" and Heroes.points_spent(Heroes.entry(f.profile, "bruno", f.data), f.data, "bruno") == 0, "确认 resets")
    f.back()
    # The tavern's records are its L2.
    f.overlay = "home"
    f.open_tavern()
    check(f.tavern.press(f.tavern.layout("records").get_center()) == "records" and f.tavern.state == "records", "记录 opens the records")
    check(f.press(f.tavern.layout("back").get_center(), 0) == "tavern:back" and f.overlay == "tavern" and f.tavern.state == "main", "records 返回: the tavern")
    check(f.press(f.tavern.layout("back").get_center(), 0) == "tavern:close" and f.overlay == "home", "tavern 返回: home")
    # Red dots only for something to do now.
    check(f.home_model().tabs.filter(func(t): return t.dot).map(func(t): return t.key) == ["talent"] and not f.home_model().team_dot,
        "new profile: the starting talent point puts the only dot on 天赋")
    f.open_tree("bruno")
    f.tree_light("w_charge")
    f.back()
    check(not f.home_model().tabs.any(func(t): return t.dot), "no free point: no dot")
    f.profile.heroes.owned.bruno.level = 3
    check(f.home_model().tabs.filter(func(t): return t.dot).map(func(t): return t.key) == ["talent"], "free talent points: 天赋 dot")

# The slot a result opened stays picked for 编队 (and its red dot stays) whatever runs since;
# an empty open hero card opens 编队 on that slot; a stage tap on the map is a plain click.
# Review V-263: a template already owned can still be forged from the hero page. One 锋刃 is
# forged and put on Bruno; with no free copy left the other heroes' pages offer 锻造 again, a
# second copy is forged and put on Penny; with a free copy the action is 穿上; a badge before its
# first clear has no action.
func test_forge_again():
    var f = BattleFlow.new({}, {}, SETTINGS, "")
    Slots.open_all(f)
    for id in f.stage_order():
        f.profile.stages[id] = {"first": true, "stars": {"clear": true, "hp": false, "time": false}}
    f._apply_profile()
    f.profile.wallet.scrap = 999
    f.quit()
    f.open_home()
    f.open_hero("bruno")
    f.hero_pick("edge")
    check(f.hero_model().act.kind == "craft" and f.hero_act() == "craft" and Progression.total(f.profile, "edge") == 1, "Bruno: 锻造 the first 锋刃")
    check(f.hero_model().act.kind == "equip" and f.hero_act() == "equip", "a free copy: 穿上")
    check(f.hero_model().act.kind == "unequip", "worn: 卸下")
    f.hero_tab("penny")
    f.hero_segment("gear")      # KES-C-102: the slots, bag and their action are on 装备
    f.hero_pick("edge")
    check(f.hero_model().act.kind == "craft" and f.hero_model().act.price > 0, "Penny, no free copy: 锻造 again (%s)" % f.hero_model().act.kind)
    check(f.press(f.layout("hero_act").get_center(), 0) == "craft" and Progression.total(f.profile, "edge") == 2, "the second 锋刃 forged from the page")
    check(f.hero_act() == "equip" and Progression.slot_item(f.profile, "penny", "weapon", f.data).get("id", "") == "edge", "and put on Penny")
    f.profile.wallet.scrap = 0
    f.hero_tab("nick")
    f.hero_pick("edge")
    check(f.hero_model().act.kind == "craft" and not f.hero_model().act.can and f.hero_act() == "rejected" and f.grow_notice.begins_with("锻材不足"),
        "short of scrap: 锻造 shown grey, refused with the reason (%s)" % f.grow_notice)
    var g = BattleFlow.new({}, {}, SETTINGS, "")
    g.quit()
    g.open_home()
    g.open_hero("bruno")
    g.hero_pick("fuse")
    check(g.hero_model().act.kind == "" and g.hero_act() == "blocked", "a badge before its first clear: no action")

func test_team_hint():
    var g = BattleFlow.new({}, {}, SETTINGS, "")
    g.new_run("pine_02")
    g.sim.tick_count = 3000
    g.sim._finish("victory", "clear")
    g.step()
    check(g.new_slot() == 1 and g.team_hint == 1, "1-2 first clear opens the left slot")
    g.retry()
    g.quit()
    g.open_home()
    check(g.home_model().team_dot, "the 编队 dot outlives a later run")
    g.open_prepare()
    check(g.pick_slot == 1 and not g.home_model().team_dot, "编队 opens on the slot the earlier result opened")
    g.back()
    g.roster.set_team({"lead": "bruno", "aids": [null, null]})
    check(g.press(center(g.ui.layout.home_heroes.left), 0) == "team" and g.overlay == "prepare" and g.pick_slot == 1,
        "an empty open hero card opens 编队 on that slot")
    var BattleView = load("res://src/ui/battle_view.gd")
    check(BattleView.ui_action("select:pine_01") == "click" and BattleView.ui_action("pick:edge") == "choice",
        "a stage tap on the map clicks; a level-up card pick keeps its cue")

func test_result_buttons():
    var f = BattleFlow.new({}, {}, SETTINGS, "")
    f.sim.tick_count = 3000
    f.sim._finish("victory", "clear")
    f.step()
    var b: Dictionary = f.result_buttons()
    check(b.main_kind == "next" and b.main == f.layout("result_main") and b.retry == BattleFlow.rect(f.ui.layout.result_sub.left)
        and b.home == BattleFlow.rect(f.ui.layout.result_sub.right), "a win with a next stage: 下一关, 重试, 回据点")
    check(f.press(b.retry.get_center(), 0) == "retry" and f.overlay == "", "重试 (small)")
    f.quit()
    b = f.result_buttons()
    check(b.main_kind == "retry" and b.retry == b.main and b.home == BattleFlow.rect(f.ui.layout.result_sub.mid) and not b.has("next"),
        "a defeat: 重试 is the main button, 回据点")
    check(f.press(b.main.get_center(), 0) == "retry", "重试 (main)")
    f.quit()
    check(f.press(f.result_buttons().home.get_center(), 0) == "home" and f.overlay == "home", "回据点")

# ---- every screen through the probe ----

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

# One screen: the probe's layout checks, at most one primary and two secondary buttons, the
# shared header on a page, and only icons from the concept table. popup: only what the popup
# drew (the page under it is checked on its own).
func screen(view, what: String, page := false, popup := false):
    await frame(view)
    var from: int = view.ui_popup_from if popup else view.ui_overlay_from
    for bad in UiProbe.inside(view, 24, from, 4):
        check(false, "%s: %s" % [what, bad])
    var kinds: Dictionary = UiProbe.button_kinds(view, from)
    check(int(kinds.get("primary", 0)) <= 1 and int(kinds.get("secondary", 0)) <= 2,
        "%s: one primary, at most two secondary buttons (%s)" % [what, kinds])
    for ic in UiProbe.icons(view, from):
        check(concept_icons.has(ic), "%s: icon %s is in the one-icon-one-concept table" % [what, ic])
    if page:
        var f = view.flow
        # (flat buttons snap to the 3 px art grid)
        var pb: Rect2 = f.layout("page_back")
        var back: Array = []
        for b in view.ui_boxes.slice(from):
            if b.kind == "frame" and b.has("button") and b.rect.position.distance_to(pb.position) <= 3.0 and absf(b.rect.size.x - pb.size.x) <= 3.0:
                back.append(b)
        check(back.size() == 1 and back[0].button == "normal", "%s: the header's 返回 (blue-grey) at the top left" % what)
        check(UiProbe.icons(view, from).has("icon_back") and UiProbe.texts(view, from).has(f.text("back")), "%s: 返回 is icon and text" % what)

# Review V-264 (KES-C-72 规范 2 第 5 条): quality only by colour, never written ("白", "·绿").
func no_quality_words(view, what: String):
    var qs: Array = view.flow.data.progression.qualities.map(func(x): return str(x[1]))
    for t in UiProbe.texts(view):
        for q in qs:
            check(t != q and not t.contains("·" + q) and not t.begins_with(q + " "), "%s: '%s' writes the quality %s" % [what, t, q])

func test_screens(rich: bool):
    var view = new_view()
    var f = view.flow
    var tag := "rich" if rich else "new"
    if rich:
        Slots.open_all(f)
        f.profile.wallet.coins = 99999
        f.profile.wallet.scrap = 99999
        f.profile.wallet[str(f.data.progression.recruit_tickets.ticket)] = 99999
        for id in ["bruno", "penny", "nick", "astra"]:
            f.profile.heroes.owned[id] = {"stars": 5, "shards": 0, "level": Heroes.max_level(f.data) - 1, "xp": Heroes.need(f.data, Heroes.max_level(f.data) - 1) - 1}
            f.profile.heroes.loans.erase(id)
        var stock := {}
        for id in Progression.gear_ids(f.data):
            stock[id] = [4, 4, 4, 4, 4] if Progression.normal_pool(f.data).has(id) else [2, 0, 0, 0, 0]
        f.profile.gear.stock = stock
        f.profile.gear.worn = {"bruno": {"weapon": {"id": "spring", "q": 4}, "armor": {"id": "boots", "q": 4}, "badge": {"id": "twin", "q": 0}},
            "penny": {"weapon": {"id": "edge", "q": 3}, "armor": {"id": "plate", "q": 2}, "badge": {"id": "fuse", "q": 0}},
            "nick": {"weapon": {"id": "spring", "q": 1}, "armor": {"id": "boots", "q": 0}, "badge": {"id": "coil", "q": 0}}}
        for id in f.stage_order():
            f.profile.stages[id] = {"first": true, "stars": {"clear": true, "hp": true, "time": true}}
        f._apply_profile()
        f.team_hint = 2
    f.quit()
    f.open_home()
    await screen(view, "home (%s)" % tag)
    check(UiProbe.icons(view).filter(func(n): return n in ["icon_hero", "icon_talent", "icon_fort", "icon_tavern", "icon_codex"]).size() >= 5,
        "home (%s): the five tab icons" % tag)
    f.overlay = "settings"
    await screen(view, "settings popup (%s)" % tag, false, true)
    f.back()
    f.open_map()
    await screen(view, "map (%s)" % tag, true)
    if rich:
        f.press(f.map_model()[2].rect.get_center(), 0)
        await screen(view, "map (1-3 picked, a boss)", true)
    f.back()
    for id in f.hero_ids():
        f.open_hero(id)
        await screen(view, "hero %s (%s)" % [id, tag], true)
        no_quality_words(view, "hero %s (%s)" % [id, tag])
        # KES-C-102: 技能 (every slot picked in turn, the spare picked for 换上) and 装备.
        f.hero_segment("skills")
        if rich:
            # every class skill learned at 5, the fourth spare
            var cls: Dictionary = Heroes.cls(f.data, id)
            var e: Dictionary = f.profile.heroes.owned[id]
            e["nodes"] = {}
            for sk in cls.skills:
                e.nodes[Heroes.skill_node(f.data, id, str(sk))] = 5
            e["slots"] = cls.skills.slice(0, 3)
        for i in range(3):
            f.skill_sel = i
            await screen(view, "hero %s, 技能 slot %d (%s)" % [id, i + 1, tag], true)
        if not f.hero_spare().is_empty():
            f.skill_swap = str(f.hero_spare()[0])
            await screen(view, "hero %s, 技能 换上 picked (%s)" % [id, tag], true)
            f.skill_swap = ""
        f.hero_segment("gear")
        await screen(view, "hero %s, 装备 (%s)" % [id, tag], true)
        if rich or id == "bruno":
            for g in Progression.gear_ids(f.data):
                f.hero_pick(str(g))
                await screen(view, "hero %s, %s picked (%s)" % [id, g, tag], true)
        f.back()
    f.open_hero("bruno")
    f.open_workshop()
    await screen(view, "workshop (%s)" % tag, true)
    f.ws_select("edge", 0)
    await screen(view, "workshop, a cell picked (%s)" % tag, true)
    no_quality_words(view, "workshop (%s)" % tag)
    f.back()
    f.back()
    f.open_tree()
    await screen(view, "talents (%s)" % tag, true)
    f.tree_tap("w_charge")
    await screen(view, "talents, a node picked (%s)" % tag, true)
    # KES-C-102: the canvas scrolled to the top and zoomed out, a passive and a hub 4 legend picked.
    f.tree_scroll = -99999.0
    f._tree_clamp()
    f.tree_tap("w_wargod")
    await screen(view, "talents, the top, a legend picked (%s)" % tag, true)
    f.tree_zoom_at(f.layout("tree_canvas").get_center(), 0.0)
    f.tree_tap("w_vigor")
    await screen(view, "talents, zoomed out, a passive picked (%s)" % tag, true)
    f.tree_home()
    f.profile.wallet.coins = maxi(f.coins(), 1000)
    f.tree_act()
    check(f.tree_ask_reset() == "confirm", "talents (%s): 重置 asks" % tag)
    await screen(view, "reset popup (%s)" % tag, false, true)
    f.back()
    f.back()
    f.open_tavern()
    await screen(view, "tavern (%s)" % tag, true)
    f.tavern.state = "records"
    await screen(view, "tavern records (%s)" % tag, true)
    f.tavern.state = "main"
    f.back()
    f.open_codex()
    await screen(view, "codex (%s)" % tag, true)
    f.back()
    f.open_prepare()
    await screen(view, "prepare (%s)" % tag, true)
    f.back()
    # Results: a defeat, and a win with the most reward cells there can be.
    f.home_go()
    f.quit()
    await screen(view, "result defeat (%s)" % tag)
    f.new_run("pine_01")
    f.sim.tick_count = 3000
    f.sim._finish("victory", "clear")
    f.step()
    if rich:
        var drops: Array = []
        for id in Progression.normal_pool(f.data):
            drops.append({"gear": id, "q": 4, "new": true})
        f._result.cells = f.result_cells("twin", 99999, 9999, 99, drops, 0)
    await screen(view, "result victory (%s)" % tag)
    view.free()

# The battle HUD and the level-up cards only use icons from the table too.
func test_battle_icons():
    var view = new_view()
    var f = view.flow
    f.quit()
    f.open_home()
    f.home_go()
    view.tick(1.0 / 60)
    await frame(view)
    var hud: Array = view.ui_boxes.filter(func(b): return b.kind == "icon").map(func(b): return str(b.name))
    check(hud.has("icon_heart") and hud.has("icon_clock") and hud.has("icon_skull") and hud.has("icon_pause"), "HUD: HP, time, kills, pause icons %s" % [hud])
    for ic in hud:
        check(concept_icons.has(ic) or ic == "slot", "HUD icon %s in the table (slot: the avatar's frame art)" % ic)
    for id in f.data.upgrades.upgrades.map(func(u): return str(u.id)):
        var name: String = view._upgrade_icon({"id": id})
        check(concept_icons.has(name) and name not in ["icon_sword", "icon_star"], "upgrade %s icon %s: in the table, not the weapon or star" % [id, name])
    view.free()

extends SceneTree
# KES-C-62 hero page: each hero's star and star bonus, free gear counted per quality, headless:
#   1. star: the page shows the shown hero's star and its damage / max HP bonus from
#      Progression.star_bonus; each tab carries its hero's star; 1 star and 5 stars read
#      differently; the numbers equal the formation card's and the result screen's (star_rows),
#      and the page's 生命 equals the max HP that hero gets in the next battle;
#   2. counts: a gear card lists its free copies per quality ("空闲 白2 蓝1"), not one total;
#      after putting one on, the counts drop for that quality only; badges keep "空闲 n 件";
#   3. layout: the overview (KES-C-102: 概览's head with the stars and shards) inside the screen,
#      clear of every target of the page;
#   4. probe: worst case (5 stars, every quality free, long names worn) every text inside its
#      frame, no smaller than 24 px in a box, nothing overlapping, on 概览, 技能 and 装备; the
#      per-quality counts (装备), the card stars, 概览's stars, shards and ten numbers at 24 px.
#   godot --headless --path game --script res://tests/c62_hero_page.gd
const Unlocks = preload("res://src/meta/unlocks.gd")
const BattleFlow = preload("res://src/ui/battle_flow.gd")
const Heroes = preload("res://src/meta/heroes.gd")
const Content = preload("res://src/battle/battle_content.gd")
const Progression = preload("res://src/meta/progression.gd")
const Slots = preload("res://tests/lib/slots.gd")
const SCREEN := Rect2(0, 0, 720, 1280)
var failures := 0
var checked := 0
var data: Dictionary
var probed := 0

func check(ok: bool, what: String):
    checked += 1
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
    data = Content.load_all()
    test_star()
    test_counts()
    test_layout()
    await test_probe()
    check(probed == 4, "the probe drew all four hero pages (%d)" % probed)
    print("C62_HERO_PAGE failures=%d checks=%d" % [failures, checked])
    quit(1 if failures else 0)

func team(lead, a, b) -> Dictionary:
    return {"lead": lead, "aids": [a, b]}

func w(id: String, q: int) -> Dictionary:
    return {"id": id, "q": q}

func center(a: Array) -> Vector2:
    return BattleFlow.rect(a).get_center()

# Bruno 5 stars, Penny 3, Nick 1, Astra 1 (KES-C-101: no trial loans, all owned); Bruno, Penny, Nick fielded.
func star_flow():
    var f = BattleFlow.new(data)
    f.profile.heroes.owned["bruno"] = {"stars": 5, "shards": 0}
    f.profile.heroes.owned["penny"] = {"stars": 3, "shards": 0}
    f.profile.heroes.owned["nick"] = {"stars": 1, "shards": 0}
    f.profile.heroes.loans.erase("penny")
    f.profile.heroes.loans.erase("nick")
    f.profile.heroes.owned["astra"] = Heroes.fresh_entry(data, "astra")
    Slots.open_all(f, team("bruno", "penny", "nick"))
    f.quit()
    f.open_home()
    return f

# ---- 1. star ----

func test_star():
    var f = star_flow()
    var want := {"bruno": [5, 12, 12], "penny": [3, 6, 6], "nick": [1, 0, 0], "astra": [1, 0, 0]}
    check(f.open_hero("bruno") == "hero", "Bruno's page")
    var m: Dictionary = f.hero_model()
    var tab_stars := {}
    for t in m.tabs:
        tab_stars[t.hero] = t.star_text
    check(tab_stars == {"bruno": "5★", "penny": "3★", "nick": "1★", "astra": "1★"}, "each tab carries its hero's star: %s" % tab_stars)
    var lines := {}
    var hp := {}
    for id in want:
        check(f.hero_tab(id) == "tab:" + id, "tab " + id)
        m = f.hero_model()
        lines[id] = m.star_line
        hp[id] = int(m.stats.split(" ")[1])
        var sb := Progression.star_bonus(data, Progression.hero_star(f.profile, id, data))
        check([m.star, m.star_damage, m.star_hp] == want[id] and [sb.star, sb.damage, sb.hp] == want[id],
            "%s: %d★ +%d%% +%d%% (want %s)" % [id, m.star, m.star_damage, m.star_hp, want[id]])
    check(lines.bruno == "5★ · 星级加成 伤害+12% · 生命+12%", "Bruno's star row: %s" % lines.bruno)
    check(lines.penny == "3★ · 星级加成 伤害+6% · 生命+6%", "Penny's star row: %s" % lines.penny)
    check(lines.nick == "1★ · 星级加成 伤害+0% · 生命+0%", "Nick's star row: %s" % lines.nick)
    check(lines.bruno != lines.nick and lines.penny != lines.nick, "1 star and higher stars read differently")
    check(lines.astra == lines.nick, "a loaned hero shows 1 star, as it fights")
    # The formation cards say the same.
    f.back()
    f.open_prepare()
    var pm: Dictionary = f.prepare_model()
    for cd in pm.cards:
        if want.has(cd.hero):
            check(cd.star == want[cd.hero][0] and cd.star_damage == "伤害+%d%%" % want[cd.hero][1] and cd.star_hp == "生命+%d%%" % want[cd.hero][2],
                "formation card %s: %s %s %s" % [cd.hero, cd.star_text, cd.star_damage, cd.star_hp])
            check(lines[cd.hero].find(cd.star_text) == 0 and lines[cd.hero].find(cd.star_damage) > 0 and lines[cd.hero].find(cd.star_hp) > 0,
                "hero page and formation card agree on %s" % cd.hero)
    f.back()
    # The next battle: the result screen's star row and each hero's max HP.
    f.home_go()
    var rows := {}
    for r in f.star_rows():
        rows[r.hero] = [r.star, r.damage, r.hp]
    check(rows == {"bruno": want.bruno, "penny": want.penny, "nick": want.nick}, "battle star row agrees: %s" % rows)
    for id in ["bruno", "penny", "nick"]:
        var h = null
        for x in f.sim.heroes:
            if str(x.stats.id) == id:
                h = x
        check(h != null and int(h.max_hp) == hp[id], "%s: page 生命 %d is the battle's max HP %s" % [id, hp[id], h.max_hp if h != null else "-"])
    check(hp.bruno == roundi(160 * 1.12), "Bruno 5 stars, level 1: 160 x 1.12 = %d" % hp.bruno)

# ---- 2. counts ----

func card(m: Dictionary, id: String) -> Dictionary:
    for c in m.cards:
        if c.id == id:
            return c
    return {}

func test_counts():
    var f = star_flow()
    f.profile.gear.stock = {"edge": [2, 0, 1, 0, 0], "spring": [1, 0, 0, 1, 0], "plate": [2, 0, 1, 0, 0], "boots": [1, 1, 0, 0, 0],
        "twin": [1, 0, 0, 0, 0], "fuse": [1, 0, 0, 0, 0], "coil": [2, 0, 0, 0, 0]}
    f.open_hero("bruno")
    var m: Dictionary = f.hero_model()
    var c := card(m, "edge")
    # The C-60 report: 锋刃·蓝 "空闲 3 件" was one blue and two white.
    check(c.name == "锋刃·蓝" and c.line == "空闲 白2 蓝1" and c.counts.map(func(x): return [x.q, x.n]) == [[0, 2], [2, 1]],
        "锋刃: %s %s" % [c.name, c.line])
    check(card(m, "spring").line == "空闲 白1 紫1" and card(m, "spring").name == "发条·紫", "发条: %s" % card(m, "spring").line)
    check(card(m, "boots").line == "空闲 白1 绿1", "疾行靴: %s" % card(m, "boots").line)
    check(card(m, "coil").line == "空闲 2 件" and card(m, "coil").counts.is_empty(), "a badge has one quality: %s" % card(m, "coil").line)
    for cd in m.cards:
        if cd.counts.is_empty():
            continue
        var n := 0
        for x in cd.counts:
            n += int(x.n)
            check(x.text == Progression.quality_name(data, int(x.q)) + str(x.n), "%s count text %s" % [cd.id, x.text])
        var free := 0
        for q in range(Progression.quality_count(data)):
            free += Progression.free_count(f.profile, cd.id, q)
        check(n == free, "%s: the per-quality counts add up to the free copies (%d / %d)" % [cd.id, n, free])
    # Put on the blue: only the blue count drops; the card now says the rest.
    check(f.hero_gear_tap("edge") == "equip", "Bruno puts on 锋刃·蓝")
    c = card(f.hero_model(), "edge")
    check(c.state == "mine" and c.name == "锋刃·蓝" and c.line == "空闲 白2", "worn, two white spare: %s" % c.line)
    f.hero_tab("penny")
    check(f.hero_gear_tap("edge") == "equip" and card(f.hero_model(), "edge").line == "空闲 白1", "Penny takes a white: one white left")
    f.hero_tab("nick")
    f.hero_gear_tap("edge")
    c = card(f.hero_model(), "edge")
    check(c.state == "mine" and c.line == f.text("grow_equipped") and c.counts.is_empty(), "the last white on Nick: %s" % c.line)
    f.hero_tab("astra")
    c = card(f.hero_model(), "edge")
    check(c.state == "others" and c.line.ends_with("穿着") and ["布鲁诺", "佩妮", "尼克"].all(func(n): return c.line.find(n) >= 0) and c.counts.is_empty(), "all worn: %s" % c.line)
    check(card(f.hero_model(), "twin").line == "空闲 1 件", "双翼 free: %s" % card(f.hero_model(), "twin").line)

# ---- 3. layout ----

func test_layout():
    var L: Dictionary = BattleFlow.load_ui().layout
    var taps: Array = []
    for a in L.hero_tabs:
        taps.append(BattleFlow.rect(a))
    for k in L.hero_seg:
        taps.append(BattleFlow.rect(L.hero_seg[k]))
    taps.append(BattleFlow.rect(L.hero_ws))
    taps.append(BattleFlow.rect(L.hero_talent))
    # KES-C-102: the stars and shards are in 概览's head block, clear of every target 概览 has.
    var row := BattleFlow.rect(L.hero_overview)
    check(SCREEN.encloses(row) and taps.all(func(r): return not r.intersects(row)), "overview (stars, shards) inside, clear of the targets")
    for k in ["hero_stats_box", "hero_talent_box"]:
        check(not row.intersects(BattleFlow.rect(L[k])), "overview clear of " + k)

# ---- 4. probe ----

func check_inside(view, what: String, min_k := 24):
    var boxes: Array = view.ui_boxes.slice(view.ui_overlay_from)
    var frames: Array = boxes.filter(func(b): return b.kind == "frame")
    var items: Array = boxes.filter(func(b): return b.kind != "frame")
    check(items.size() > 5, "%s: the probe saw the screen (%d items)" % [what, items.size()])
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

func frame(view):
    view.queue_redraw()
    await process_frame
    await process_frame

func test_probe():
    var view = load("res://scenes/battle.tscn").instantiate()
    view.manual = true
    view.save_dir = ""
    view.settings_path = "user://c62_settings.cfg"
    root.add_child(view)
    var f = view.flow
    view.ui_probe = true
    for id in ["bruno", "penny", "nick", "astra"]:
        f.profile.heroes.owned[id] = {"stars": 5, "shards": 0}
        f.profile.heroes.loans.erase(id)
    Slots.open_all(f, team("bruno", "astra", "penny"))
    f.quit()
    # Worst case: every quality of every normal template free (four of each, one worn), the
    # longest names in gold on the shown hero, 5 stars everywhere.
    var stock := {}
    for id in Progression.gear_ids(data):
        stock[id] = [4, 4, 4, 4, 4] if Progression.normal_pool(data).has(id) else [3, 0, 0, 0, 0]
    f.profile.gear.stock = stock
    f.profile.gear.worn = {"nick": {"weapon": w("spring", 4), "armor": w("boots", 4), "badge": w("coil", 0)}}
    f.open_home()
    for id in f.hero_ids():
        f.open_hero(id)
        await frame(view)
        var items: Array = check_inside(view, "hero page %s" % id)
        var texts: Array = items.filter(func(b): return b.kind == "text").map(func(b): return b.s)
        # KES-C-102 概览: every card shows its stars as icons and 概览 the shown hero's (5) with its
        # shards line; the ten numbers at 24 px.
        var hm: Dictionary = f.hero_model()
        check(texts.has(f.text("ov_shards") % hm.shard), "%s: the shards line is drawn" % id)
        var stars: int = items.filter(func(b): return b.kind == "icon" and b.name == "icon_star").size()
        check(stars >= 5 * f.hero_ids().size() + 5, "%s: every card and 概览 show five stars (%d star icons)" % [id, stars])
        for st in hm.overview.stats:
            var at: Array = items.filter(func(b): return b.kind == "text" and b.s == st.value)
            check(not at.is_empty() and at.all(func(b): return int(b.k) >= 24), "%s: %s '%s' drawn at 24 px or more" % [id, st.label, st.value])
        f.hero_segment("skills")
        await frame(view)
        check_inside(view, "hero page %s · 技能" % id)
        f.hero_segment("gear")
        await frame(view)
        items = check_inside(view, "hero page %s · 装备" % id)
        hm = f.hero_model()
        var want := 0
        for cd in hm.cards:
            want += (cd.counts as Array).size()
        var bag := BattleFlow.rect(f.ui.layout.hero_bag[0])
        for cell in f.ui.layout.hero_bag:
            bag = bag.merge(BattleFlow.rect(cell))
        var drawn: int = items.filter(func(b): return b.kind == "text" and str(b.s).is_valid_int() and bag.has_point(b.rect.get_center())).size()
        check(want > 0 and drawn == want, "%s: one count per quality with spare copies (%d / %d)" % [id, drawn, want])
        probed += 1
        f.back()
    root.remove_child(view)
    view.free()

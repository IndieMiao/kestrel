extends SceneTree
# KES-C-62 hero page: each hero's star and star bonus, free gear counted per quality, headless:
#   1. star: the page shows the shown hero's star and its damage / max HP bonus from
#      Progression.star_bonus; each tab carries its hero's star; 1 star and 5 stars read
#      differently; the numbers equal the formation card's and the result screen's (star_rows),
#      and the page's 生命 equals the max HP that hero gets in the next battle;
#   2. bag (KES-C-99: the eight slots of the new gear replace the per-quality counts): the bag
#      cells list the items best first, a slot tap lists only that slot, 穿上 moves an item from
#      the bag onto the hero and another hero takes it off the first;
#   3. layout: the star row inside the screen, clear of every target and of the stats line;
#   4. probe: worst case (5 stars, eight level 20 yellow and orange items worn, a full bag) every
#      text inside its frame, no smaller than 24 px in a box, nothing overlapping; every bag cell
#      and the tab stars are drawn; the star row and both stats lines keep 24 px.
#   godot --headless --path game --script res://tests/c62_hero_page.gd
const Unlocks = preload("res://src/meta/unlocks.gd")
const BattleFlow = preload("res://src/ui/battle_flow.gd")
const Heroes = preload("res://src/meta/heroes.gd")
const Content = preload("res://src/battle/battle_content.gd")
const Progression = preload("res://src/meta/progression.gd")
const Gear = preload("res://src/meta/gear.gd")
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

func _initialize():
    Unlocks.all_open = true      # KES-C-80: every feature open, no intros (tests/c80_unlocks.gd checks the opening)
    run.call_deferred()

func run():
    data = Content.load_all()
    test_star()
    test_bag()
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

# ---- 2. bag ----

func item(t: String, level: int, q: int) -> Dictionary:
    var td: Dictionary = data.gear.types[t]
    return {"type": t, "slot": str(td.slot), "level": level, "q": q, "lean": "phys", "base": {}, "affixes": [], "fixed": [],
        "name": str(td.name), "lock": false, "new": true}

func test_bag():
    var f = star_flow()
    var low := str(Gear.give(f.profile, item("helm", 2, 0), data).uid)
    var top := str(Gear.give(f.profile, item("sword", 6, 2), data).uid)
    var mid := str(Gear.give(f.profile, item("helm", 4, 1), data).uid)
    f.open_hero("bruno")
    var m: Dictionary = f.hero_model()
    check(m.cards.map(func(c): return c.id) == [top, mid, low], "bag best first: %s" % [m.cards.map(func(c): return c.base)])
    check(m.cards[0].base == "Lv6 长剑" and m.cards[0].q == 2 and m.bag_line == "背包 3/40", "a cell: level and type in its quality: %s" % m.cards[0].base)
    check(f.hero_slot_pick("head") == "empty" and f.hero_model().cards.map(func(c): return c.id) == [mid, low], "a slot lists its items only")
    check(f.hero_pick(mid) == "focus" and f.hero_act() == "equip" and Gear.worn_of(f.profile, "bruno").head == mid, "穿上: the blue helm on Bruno")
    m = f.hero_model()
    check(m.slots.filter(func(x): return x.slot == "head")[0].gear == mid and m.cards.map(func(c): return c.id) == [low], "the slot shows it, the bag no more")
    f.hero_tab("penny")
    check(f.hero_gear_tap(mid) == "equip" and Gear.wearer(f.profile, mid) == "penny" and f.grow_notice.find("布鲁诺") >= 0, "Penny takes it off Bruno: %s" % f.grow_notice)
    check(f.hero_auto() == "auto" and Gear.worn_of(f.profile, "penny").has("main"), "一键换装 puts the sword on Penny")

# ---- 3. layout ----

func test_layout():
    var L: Dictionary = BattleFlow.load_ui().layout
    var taps: Array = []
    for a in L.hero_tabs:
        taps.append(BattleFlow.rect(a))
    for k in L.hero_slots:
        taps.append(BattleFlow.rect(L.hero_slots[k]))
    for a in L.hero_bag:
        taps.append(BattleFlow.rect(a))
    taps.append(BattleFlow.rect(L.hero_auto))
    # KES-C-79: the star row is a line of the overview block, clear of every target.
    var row := BattleFlow.rect(L.hero_overview)
    check(SCREEN.encloses(row) and taps.all(func(r): return not r.intersects(row)), "overview (star row) inside, clear of the targets")
    for k in ["hero_detail", "hero_notice"]:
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
    # Worst case (KES-C-99): Nick in eight level 20 yellow and orange items, a full bag of them,
    # 5 stars everywhere.
    var rng := RandomNumberGenerator.new()
    rng.seed = 62
    for i in range(48):
        var q := Gear.ORANGE if i % 4 == 0 else Gear.YELLOW
        Gear.give(f.profile, Gear.roll_item(rng, data, {"level": 20, "q": q, "slot": data.gear.slots[i % 8]}), data)
    f.profile = Gear.auto_equip(f.profile, "nick", data).body
    f.open_home()
    for id in f.hero_ids():
        f.open_hero(id)
        await frame(view)
        var items: Array = check_inside(view, "hero page %s" % id)
        var texts: Array = items.filter(func(b): return b.kind == "text").map(func(b): return b.s)
        # KES-C-79: the star row is the star icon and "5 · 星级加成 伤害+12% · 生命+12%"; every tab
        # shows its stars as icons; the five numbers are icon chips; spare copies per quality are
        # quality-coloured squares with their counts.
        var hm: Dictionary = f.hero_model()
        check(texts.has(hm.star_text) and hm.star_text == "5 · 星级加成 伤害+12% · 生命+12%", "%s: the star row is drawn" % id)
        var stars: int = items.filter(func(b): return b.kind == "icon" and b.name == "icon_star").size()
        check(stars >= 5 * f.hero_ids().size() + 1, "%s: every tab shows its five stars (%d star icons)" % [id, stars])
        for c in hm.chips:
            var at: Array = items.filter(func(b): return b.kind == "text" and b.s == c.text)
            check(not at.is_empty() and at.all(func(b): return int(b.k) >= 24), "%s: '%s' drawn at 24 px or more" % [id, c.text])
            check(items.any(func(b): return b.kind == "icon" and b.name == c.icon), "%s: the %s chip has its icon" % [id, c.icon])
        var bag := BattleFlow.rect(f.ui.layout.hero_bag[0])
        for cell in f.ui.layout.hero_bag:
            bag = bag.merge(BattleFlow.rect(cell))
        var drawn: int = items.filter(func(b): return b.kind == "text" and str(b.s).begins_with("Lv") and bag.has_point(b.rect.get_center())).size()
        check(hm.cards.size() == 8 and drawn == 8, "%s: every bag cell drawn (%d / 8)" % [id, drawn])
        probed += 1
        f.back()
    root.remove_child(view)
    view.free()

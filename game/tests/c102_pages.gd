extends SceneTree
# KES-C-102 0.4.0 pages (design KES-C-94 v2.1 sections 9 and 10), headless:
#   1. hero page: a card per hero (rarity, class, level, a red dot while talent points are free),
#      the 概览 / 技能 / 装备 switch by taps, 概览's numbers for the design's sample (Bruno 12 3★:
#      生命 256, 攻击力 22, 11 points in, 3 free, legend hub shut), 技能天赋 opens this hero's tree;
#   2. skills: a slot tap picks it (its card below); the handle drags a slot to another place and
#      the others close up (saved, the next battle casts in that order); a tap off the handle or a
#      drag under the slop moves nothing; a cancelled touch moves nothing; 换上 then a slot puts the
#      spare there (the one it replaces becomes the spare); a hero change drops a pending 换上;
#   3. tree canvas: opens on the highest lit hub at tree_view.lit_at; a drag scrolls and stops at
#      the tree's ends; two fingers pinch (clamped to tree_view.zoom, the point under the fingers
#      stays put); the mouse wheel zooms; the mini map jumps; a node tap selects without spending;
#      学会 / 升级 / 改选 update the points and node states at once; a shut node says why; 重置 asks,
#      取消 keeps, 重置 gives every point back; the header switches heroes;
#   4. battle band: each hero's level, mana and slotted skills with the cooldown seconds and the
#      short-of-mana state; the chip draws three icons and the bars;
#   5. numbers: our hits in their school's colour (design section 10), an enemy hit on a hero in
#      its school's colour with "-", a hero heal "+n" in the heal colour; our skill hints mint;
#   6. the wipe notice: 游戏大改版 / 旧存档已重置 and 开始新档 alone.
#   godot --headless --path game --script res://tests/c102_pages.gd
const Unlocks = preload("res://src/meta/unlocks.gd")
const BattleFlow = preload("res://src/ui/battle_flow.gd")
const Heroes = preload("res://src/meta/heroes.gd")
const Content = preload("res://src/battle/battle_content.gd")
const Slots = preload("res://tests/lib/slots.gd")
const Finger = preload("res://tests/lib/scripted_finger.gd")
const LevelUp = preload("res://tests/lib/levelup.gd")
var failures := 0
var checked := 0
var data: Dictionary

func check(ok: bool, what: String):
    checked += 1
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    Unlocks.all_open = true
    run.call_deferred()

func run():
    data = Content.load_all()
    test_hero_page()
    test_skills()
    test_tree_canvas()
    test_tree_points()
    test_band()
    await test_numbers()
    test_notice()
    print("C102_PAGES failures=%d checks=%d" % [failures, checked])
    quit(1 if failures else 0)

func center(a: Array) -> Vector2:
    return BattleFlow.rect(a).get_center()

# Bruno 12 3★ as the design's sample (11 points in), Penny 10, Astra 4 (fielded), Nick 9 2★.
func grown_flow():
    var f = BattleFlow.new(data)
    f.profile.heroes.owned["bruno"] = {"stars": 3, "shards": 12, "level": 12, "xp": 210,
        "nodes": {"w_whirlwind": 4, "w_whirlwind_up": 1, "w_whirlwind_storm": 1, "w_charge": 2, "w_charge_up": 1,
            "w_shield_wall": 1, "w_war_cry": 1, "w_vigor": 1}, "slots": ["shield_wall", "charge", "whirlwind"]}
    f.profile.heroes.owned["penny"] = {"stars": 1, "shards": 0, "level": 10, "xp": 0,
        "nodes": {"p_heal": 3, "p_blessing": 2, "p_healing_ring": 2}, "slots": ["heal", "healing_ring", "blessing"]}
    f.profile.heroes.owned["nick"] = {"stars": 2, "shards": 0, "level": 9, "xp": 0, "nodes": {"m_fireball": 1}, "slots": ["fireball", null, null]}
    f.profile.heroes.owned["astra"] = {"stars": 1, "shards": 0, "level": 4, "xp": 0, "nodes": {"m_fireball": 2, "m_meteor": 1}, "slots": ["meteor", "fireball", null]}
    Slots.open_all(f, {"lead": "bruno", "aids": ["penny", "astra"]})
    f.quit()
    f.open_home()
    return f

func entry(f, hero: String) -> Dictionary:
    return Heroes.entry(f.profile, hero, data)

# ---- 1. hero page ----

func test_hero_page():
    var f = grown_flow()
    var L: Dictionary = f.ui.layout
    check(f.press(center(L.home_heroes.lead), 0) == "hero" and f.hero_seg == "overview", "the lead's card opens 概览")
    var m: Dictionary = f.hero_model()
    var b: Dictionary = m.tabs.filter(func(t): return t.hero == "bruno")[0]
    check(b.selected and b.rarity == "SR" and b.cls_glyph == "战" and b.level_text == "Lv 12" and b.dot, "Bruno's card: SR, 战, Lv 12, a red dot (3 free)")
    var a: Dictionary = m.tabs.filter(func(t): return t.hero == "astra")[0]
    check(a.rarity == "UR" and a.cls_glyph == "法" and not a.selected, "Astra's card: UR, 法")
    # Design 9.1 sample: 生命 256 = 160 x (1 + 4% x 11) x 1.05 (强健 1) x 1.06 (3★); 攻击力 22 = (10 + 11) x 1.06.
    var st := {}
    for x in m.overview.stats:
        st[x.key] = x.value
    check(st.hp == "256" and st.atk == "22" and st.spell == "0" and st.armor == "42" and st.crit == "5%" and st.crit_mult == "×1.5"
        and st.regen == "5" and st.on_hit == "6" and st.speed == "×1.0" and st.res == "0", "概览's ten numbers as the design's sample: %s" % [st])
    check(m.overview.stats.size() == 10 and m.overview.level_text == "Lv 12" and m.overview.xp_text == "210/428" and m.overview.rarity == "SR"
        and m.overview.cls == "战士", "level, XP 210/428, SR, 战士")
    check(m.overview.spent == 11 and m.overview.free == 3 and m.overview.legend == "未开放", "talents: 11 in, 3 free, 传奇 未开放")
    check(m.talent_open and m.talent_free == 3, "技能天赋 ◆3")
    for k in ["skills", "gear", "overview"]:
        check(f.press(center(L.hero_seg[k]), 0) == "seg:" + k and f.hero_seg == k and f.hero_model().segs.filter(func(s): return s.selected)[0].key == k,
            "the switch shows %s" % k)
    check(f.press(center(L.hero_tabs[2]), 0) == "tab:nick" and f.hero_seg == "overview" and f.hero_model().overview.cls == "法师", "Nick's card: his 概览")
    check(f.press(f.layout("hero_talent").get_center(), 0) == "tree" and f.overlay == "tree" and f.tree_hero == "nick", "技能天赋: Nick's tree")
    check(f.press(f.layout("page_back").get_center(), 0) == "back" and f.overlay == "home", "the tree's 返回: home (one layer up)")
    # Before 1-1 the 技能天赋 button is grey.
    Unlocks.all_open = false
    var g = BattleFlow.new(data)
    g.open_home()
    g.overlay = "home"
    g.open_hero("bruno")
    var gm: Dictionary = g.hero_model()
    check(not gm.talent_open and gm.talent_code == "1-1" and g.press(g.layout("hero_talent").get_center(), 0) == "locked", "技能天赋 shut before 1-1")
    Unlocks.all_open = true

# ---- 2. skills ----

func slots_of(f, hero := "bruno") -> Array:
    return Heroes.clean_slots(entry(f, hero), data, hero)

func test_skills():
    var f = grown_flow()
    var L: Dictionary = f.ui.layout
    f.open_hero("bruno")
    f.press(center(L.hero_seg.skills), 0)
    var m: Dictionary = f.hero_model().skills
    check(m.rows.map(func(r): return r.skill) == ["shield_wall", "charge", "whirlwind"] and m.spare.map(func(s): return s.skill) == ["war_cry"],
        "盾墙 / 冲锋 / 旋风斩, 战吼 spare")
    check(m.rows[1].cost == "蓝 15 · 10 秒" and m.rows[2].level == 4 and m.rows[0].glyph == "盾", "a row's mana · cooldown, level and glyph")
    var row1: Rect2 = BattleFlow.rect(L.hero_sk_rows[1])
    check(f.press(row1.get_center(), 0) == "slot:1" and f.skill_sel == 1 and f.hero_model().skills.detail.name == "冲锋", "a slot tap picks it: 冲锋's card")
    f.release(0)
    var card: Dictionary = f.hero_model().skills.detail
    var lines := {}
    for ln in card.lines:
        lines[ln.kind] = ln
    check(card.school_name == "物理" and card.shape == "单体" and lines.value.value == "16 × 1.15 + 攻击力" and lines.target.value == "最远敌人（120～260）"
        and lines.ms.label == "3 级" and lines.ms.value == "眩晕 +0.5 秒" and lines.ms.accent, "冲锋's card as design 9.1: %s" % [card.lines.map(func(l): return l.value)])
    # The handle drags slot 3 to slot 1; the others close up.
    var r2: Rect2 = BattleFlow.rect(L.hero_sk_rows[2])
    var grip := Vector2(r2.position.x + 20, r2.get_center().y)
    check(f.press(grip, 3) == "drag", "the handle starts a drag")
    f.move(3, grip + Vector2(0, -5))
    check(f.hero_model().skills.drag.moved == false, "under the slop: not moving yet")
    for y in range(int(grip.y), int(center(L.hero_sk_rows[0]).y) - 1, -12):
        f.move(3, Vector2(grip.x, y))
    check(f.hero_model().skills.rows[0].target and f.hero_model().skills.rows[2].dragging, "the landing row framed, the dragged one dimmed")
    f.release(3)
    check(slots_of(f) == ["whirlwind", "shield_wall", "charge"] and f.skill_sel == 0, "旋风斩 first, 盾墙 and 冲锋 closed up: %s" % [slots_of(f)])
    check(Heroes.loadout_of(f.profile, "bruno", data).slots == ["whirlwind", "shield_wall", "charge"], "the next battle's cast order")
    # Down 1 -> 2 by a drag.
    var r0: Rect2 = BattleFlow.rect(L.hero_sk_rows[0])
    f.press(Vector2(r0.position.x + 20, r0.get_center().y), 4)
    f.move(4, Vector2(r0.position.x + 20, center(L.hero_sk_rows[1]).y + 10))
    f.release(4)
    check(slots_of(f) == ["shield_wall", "whirlwind", "charge"], "旋风斩 dragged down one: %s" % [slots_of(f)])
    # A press off the handle or a drag cancelled moves nothing.
    f.press(r0.get_center() + Vector2(200, 0), 5)
    f.move(5, center(L.hero_sk_rows[2]))
    f.release(5)
    check(slots_of(f) == ["shield_wall", "whirlwind", "charge"], "a press off the handle does not drag")
    f.press(Vector2(r0.position.x + 20, r0.get_center().y), 6)
    f.move(6, Vector2(r0.position.x + 20, center(L.hero_sk_rows[2]).y))
    f.release(6, true)
    check(slots_of(f) == ["shield_wall", "whirlwind", "charge"] and f.slot_drag.is_empty(), "a cancelled touch does not drop")
    # 换上: the spare onto slot 3.
    var spare: Rect2 = f.hero_model().skills.spare[0].rect
    check(f.press(spare.get_center(), 0) == "swap" and f.skill_swap == "war_cry" and f.hero_model().skills.rows.all(func(r): return r.target), "换上 picks 战吼, every slot framed")
    check(f.press(center(L.hero_sk_rows[2]), 0) == "put" and slots_of(f) == ["shield_wall", "whirlwind", "war_cry"]
        and f.hero_model().skills.spare.map(func(s): return s.skill) == ["charge"], "战吼 into slot 3, 冲锋 spare")
    check(f.press(f.hero_model().skills.spare[0].rect.get_center(), 0) == "swap" and f.press(f.hero_model().skills.spare[0].rect.get_center(), 0) == "swap_off"
        and f.skill_swap == "", "a second tap on the spare drops 换上")
    f.press(f.hero_model().skills.spare[0].rect.get_center(), 0)
    f.hero_tab("penny")
    check(f.skill_swap == "" and f.hero_model().skills.rows.map(func(r): return r.skill) == ["heal", "healing_ring", "blessing"], "another hero: no 换上 left")
    # A hero with a free slot: an empty row reads 空格 and cannot be dragged.
    f.hero_tab("nick")
    var nr: Rect2 = BattleFlow.rect(L.hero_sk_rows[1])
    check(f.hero_model().skills.rows[1].empty and f.press(Vector2(nr.position.x + 20, nr.get_center().y), 7) == "slot:1", "an empty slot: no drag")
    f.release(7)

# ---- 3. tree canvas ----

func test_tree_canvas():
    var f = grown_flow()
    var L: Dictionary = f.ui.layout
    check(f.open_tree("bruno") == "tree", "Bruno's tree")
    var cv: Rect2 = f.layout("tree_canvas")
    var tv: Dictionary = f.tcfg()
    # Bruno has 11 in hubs 1-2 (hub 3 needs 10): the canvas opens on hub 3 near tree_view.lit_at, or as near as the tree's top allows.
    var hub3: Vector2 = f.tree_xy(Heroes.hubs(data)[2].pos)
    var want := cv.position.y + cv.size.y * float(tv.lit_at)
    check(absf(hub3.y - want) < 1.0 or f.tree_at(cv.position).y <= f.tree_bounds().position.y + 1.0, "opens on hub 3 (y %.0f, wanted %.0f or the top)" % [hub3.y, want])
    var vis: Array = f.tree_model().nodes.map(func(n): return n.id)
    check(vis.has("w_rage") and vis.has("w_precise"), "hub 3's keys on the canvas")
    # Drag: the finger up shows lower parts; the scroll stops at the tree's bottom.
    var s0: float = f.tree_scroll
    var p := cv.get_center() + Vector2(200, 200)
    check(f.press(p, 1) in ["canvas", "focus"], "a press on the canvas")
    f.move(1, p + Vector2(0, -4))
    check(is_equal_approx(f.tree_scroll, s0), "under the slop nothing moves")
    f.move(1, p + Vector2(0, -204))
    check(absf(f.tree_scroll - (s0 + 200.0 / f.tree_scale())) < 0.5, "200 px past the slop scroll %.0f tree units (%.1f)" % [200.0 / f.tree_scale(), f.tree_scroll - s0])
    for k in range(40):
        f.move(1, p + Vector2(0, -204 - 40 * k))
    f.release(1)
    var bottom: float = f.tree_at(cv.end).y
    check(absf(bottom - f.tree_bounds().end.y) < 1.0, "stops at the tree's bottom (%.0f / %.0f)" % [bottom, f.tree_bounds().end.y])
    check(f.tree_model().nodes.any(func(n): return n.id == "w_whirlwind"), "hub 1 in view")
    # Sideways only once zoomed wider than the screen.
    f.press(p, 1)
    f.move(1, p + Vector2(100, 0))
    f.release(1)
    check(f.tree_pan == 0.0, "at zoom 1 the tree does not pan sideways")
    # Pinch: spread zooms in around the fingers' midpoint, clamped.
    f.tree_home()
    var a := cv.get_center() + Vector2(100, -60)
    var b := cv.get_center() + Vector2(100, 60)
    var mid := (a + b) * 0.5
    var under: Vector2 = f.tree_at(mid)
    f.press(a, 2)
    check(f.press(b, 3) == "pinch", "the second finger starts a pinch")
    f.move(2, a + Vector2(0, -60))
    f.move(3, b + Vector2(0, 60))
    check(f.tree_zoom > 1.4 and f.tree_zoom <= float(tv.zoom[1]), "spread: zoomed in (%.2f)" % f.tree_zoom)
    check(f.tree_at(mid).distance_to(under) < 2.0, "the point under the fingers stays there")
    f.move(2, a + Vector2(0, -300))
    f.move(3, b + Vector2(0, 300))
    check(is_equal_approx(f.tree_zoom, float(tv.zoom[1])), "clamped at tree_view.zoom max")
    f.move(2, a + Vector2(0, 50))
    f.move(3, b + Vector2(0, -50))
    check(is_equal_approx(f.tree_zoom, float(tv.zoom[0])), "pinched together: clamped at the min (%.2f)" % f.tree_zoom)
    f.release(2)
    f.release(3)
    check(f._tptr.is_empty() and f._pinch.is_empty(), "fingers up: no gesture left")
    # Wheel (desktop).
    f.tree_zoom = 1.0
    f._tree_clamp()
    check(f.tree_wheel(cv.get_center(), 1.0) and is_equal_approx(f.tree_zoom, float(tv.wheel)), "a wheel notch zooms by tree_view.wheel")
    check(not f.tree_wheel(f.layout("tree_detail").get_center(), 1.0), "not over the detail area")
    # Zoomed in, the tree pans sideways (within its width).
    f.tree_zoom = float(tv.zoom[1])
    f._tree_clamp()
    f.press(p, 1)
    f.move(1, p + Vector2(400, 0))
    f.release(1)
    var wide: float = (f.tree_bounds().size.x * f.tree_scale() - cv.size.x) * 0.5
    check(f.tree_pan > 0.0 and f.tree_pan <= wide + 0.01, "zoomed in: pans sideways up to the tree's width (%.0f / %.0f)" % [f.tree_pan, wide])
    # Mini map: a press on its top jumps to the legends; the view frame follows.
    f.tree_zoom = 1.0
    f.tree_home()
    var mr: Rect2 = f.layout("tree_map")
    var mm: Dictionary = f.tree_map_model()
    check(mm.hubs.size() == 4 and mm.dots.size() == Heroes.tree_ids(data, "bruno").size() and mr.encloses(mm.view), "the mini map: hubs, a dot per node, the view frame")
    f.tree_scroll = 99999.0
    f._tree_clamp()
    var low: float = f.tree_scroll
    check(f.press(Vector2(mr.get_center().x, mr.position.y + 6), 1) == "map" and f.tree_scroll < low, "a press on the mini map's top scrolls up")
    f.release(1)
    check(f.tree_model().nodes.any(func(n): return n.id == "w_wargod"), "the legends in view")
    check(absf(f.tree_map_model().view.get_center().y - (mr.position.y + 6)) < mr.size.y * 0.5, "the view frame moved up")
    # A node tap selects without spending.
    var spent: int = f.tree_model().spent
    var nr: Rect2 = f.tree_node_rect("w_hone")
    if f.layout("tree_canvas").encloses(nr):
        check(f.press(nr.get_center(), 1) == "focus" and f.tree_focus == "w_hone" and f.tree_model().spent == spent, "a node tap selects, spends nothing")
        f.release(1)

# ---- 3b. points ----

func test_tree_points():
    var f = grown_flow()
    var L: Dictionary = f.ui.layout
    f.open_tree("bruno")
    check(f.tree_model().free == 3 and f.tree_model().spent == 11, "3 free, 11 in")
    f.tree_tap("w_whirlwind")
    var d: Dictionary = f.tree_detail()
    var vals: Array = d.lines.map(func(l): return l.value)
    var ms: Array = d.lines.filter(func(l): return l.kind == "ms")
    check(d.level == "Lv 4 → 5" and d.button == "升级 ◆1" and vals.has("23.4 × 1.45 → 1.60 + 攻击力") and ms.size() == 1 and ms[0].value == "半径 90 → 110"
        and ms[0].get("pair", {}).get("label", "") == "风暴", "旋风斩: Lv 4 → 5, 1.45 → 1.60, 5 级 半径, 风暴 已选 (%s)" % [vals])
    check(f.press(f.layout("tree_act").get_center(), 0) == "unlock", "升级")
    var m: Dictionary = f.tree_model()
    check(m.free == 2 and m.spent == 12 and Heroes.rank(entry(f, "bruno"), "w_whirlwind") == 5 and f.tree_detail().button == "已满"
        and f.tree_detail().level == "Lv 5", "at once: 2 free, 12 in, 旋风斩 5 (已满)")
    check(f.tree_state("w_whirlwind") == "full", "the node full")
    # A variant group switch (改选) costs nothing.
    f.tree_tap("w_whirlwind_blood")
    check(f.tree_state("w_whirlwind_blood") == "swap" and f.tree_detail().button == "改选", "血旋: 改选")
    check(f.tree_act() == "unlock" and f.tree_model().free == 2 and Heroes.rank(entry(f, "bruno"), "w_whirlwind_blood") == 1
        and Heroes.rank(entry(f, "bruno"), "w_whirlwind_storm") == 0, "改选: 血旋 lit, 风暴 out, no point spent")
    # A shut node says why, in red, and the button refuses.
    f.tree_tap("w_wargod")
    d = f.tree_detail()
    check(d.extra_bad and d.extra == "要前面合计投 15 点（已投 12）" and d.button == "未开放" and f.tree_act() == "rejected", "战神: why (%s)" % d.extra)
    # Another hero's exclusive legend: locked, named by the hero.
    var ex := ""
    for id in Heroes.tree_ids(data, "nick"):
        if str(Heroes.node(data, id).get("hero", "")) == "astra":
            ex = id
    f.tree_hero = "nick"
    f.tree_tap(ex)
    check(f.tree_state(ex) == "locked" and f.tree_detail().extra == "阿斯特拉专属" and f.tree_detail().button == "专属", "Astra's legend on Nick's tree: 阿斯特拉专属 (%s)" % f.tree_detail().extra)
    f.tree_hero = "bruno"
    f.tree_tap("w_bloodlust")
    check(f.tree_detail().level == "0/3 → 1/3" and f.tree_detail().button == "点亮 ◆1", "血性: 0/3 → 1/3, 点亮")
    # 重置: asks; 取消 keeps; 重置 gives every point back.
    check(f.press(f.layout("page_side").get_center(), 0) == "confirm" and f.tree_model().confirm_note == "布鲁诺 · 返还 ◆12", "重置 asks: 返还 ◆12")
    check(f.press(f.layout("tree_detail").get_center(), 0) == "blocked" and f.tree_confirm, "the popup swallows other presses")
    check(f.press(center(L.tree_confirm.no), 0) == "cancel" and f.tree_model().spent == 12, "取消 keeps every point")
    f.press(f.layout("page_side").get_center(), 0)
    check(f.press(center(L.tree_confirm.yes), 0) == "reset" and f.tree_model().spent == 0 and f.tree_model().free == 14
        and entry(f, "bruno").nodes == {"w_whirlwind": 1}, "重置: 14 free, the starter kept")
    check(f.tree_state("w_charge") == "open" and f.tree_state("w_war_cry") == "dark", "node states follow at once")
    # The header's hero: the next owned one.
    var order: Array = f.tree_heroes()
    check(f.press(f.layout("tree_hero").get_center(), 0) == "hero" and f.tree_hero == str(order[(order.find("bruno") + 1) % order.size()]), "the header switches hero")

# ---- 4. battle band ----

func test_band():
    var f = grown_flow()
    f.new_run("pine_05")
    for i in range(300):
        LevelUp.flow(f)
        Finger.active(f.sim)
        f.step()
    var av: Array = f.avatars()
    var by := {}
    for a in av:
        by[a.hero] = a
    check(by.keys().size() == 3 and by.bruno.level == 12 and by.penny.level == 10 and by.astra.level == 4, "levels on the chips")
    check(by.bruno.skills.map(func(s): return s.id) == ["shield_wall", "charge", "whirlwind"] and by.bruno.slots == 3, "Bruno's three skills in cast order")
    check(by.astra.skills.size() == 2 and by.astra.mana_max > 0.0, "Astra: two skills slotted, a mana bar")
    for a in av:
        for s in a.skills:
            check(s.cooling == (s.left > 0.0) and (not s.cooling or s.secs == ceili(s.left)) and not (s.cooling and s.no_mana), "%s %s: cooldown seconds / mana state" % [a.hero, s.id])
    var astra: Dictionary = {}
    for h in f.sim.heroes:
        if h.stats.id == "astra":
            astra = h
    astra.combat.mana = 3.0
    astra.combat.ready.clear()
    var aa: Dictionary = f.avatars().filter(func(x): return x.hero == "astra")[0]
    check(aa.skills.all(func(s): return s.no_mana and not s.cooling) and is_equal_approx(aa.mana, 3.0), "Astra out of mana: both skills 蓝")
    astra.combat.ready["meteor"] = f.sim.tick_count + roundi(4.2 * f.sim.hz)
    aa = f.avatars().filter(func(x): return x.hero == "astra")[0]
    check(aa.skills[0].cooling and aa.skills[0].secs == 5 and not aa.skills[0].no_mana, "陨石 cooling: 5 seconds, not 蓝")

# ---- 5. numbers ----

func test_numbers():
    var view = load("res://scenes/battle.tscn").instantiate()
    view.manual = true
    view.save_dir = ""
    view.settings_path = "user://c102_pages_settings.cfg"
    root.add_child(view)
    var f = view.flow
    var sc: Dictionary = f.ui.school_colors
    check(sc.fire == "ff8a1f" and sc.physical == "ffd23f" and sc.frost == "6cc8ff" and sc.arcane == "b98cff" and sc.nature == "62d36b"
        and sc.heal == "3fe8b0" and sc.warn == "e03b3b", "design section 10 colours in ui.json")
    check(view.school_color("fire") == Color("ff8a1f") and view.school_color("physical") == Color("ffd23f"), "the view's school colours")
    var fx = view.fx
    var hit := {"type": "damage", "tick": 1, "target": 7, "impact": Vector2(300, 400), "amount": 30, "coef": 1.0, "tag": "skill", "source_id": "nick", "school": "fire", "broke": false, "back": false}
    fx.consume(f.sim, [hit])
    var n: Array = fx.items.filter(func(it): return it.kind == "number")
    check(n.size() == 1 and n[0].school == "fire", "our fire hit: a fire number")
    var hit2: Dictionary = hit.duplicate()
    hit2.school = "physical"
    fx.consume(f.sim, [hit2])
    check(fx.items.filter(func(it): return it.kind == "number").size() == 2, "a physical hit on the same target is its own number (not merged into the fire one)")
    fx.consume(f.sim, [{"type": "team_damage", "tick": 2, "target": 3, "hero": "bruno", "pos": Vector2(300, 600), "damage": 12, "absorbed": 0, "school": "frost"}])
    var th: Array = fx.items.filter(func(it): return it.kind == "team_hit")
    check(th.size() == 1 and th[0].text == "-12" and th[0].school == "frost", "an enemy frost hit on a hero: -12, frost")
    fx.consume(f.sim, [{"type": "heal", "tick": 3, "hero": "penny", "target": "bruno", "amount": 25, "want": 25, "pos": Vector2(300, 600)}])
    var hl: Array = fx.items.filter(func(it): return it.kind == "text" and it.text == "+25")
    check(hl.size() == 1 and hl[0].color == sc.heal, "a hero heal: +25 in the heal colour")
    # A real battle: hero damage events carry their school (normal attacks the hero's basic school).
    Slots.open_all(f, {"lead": "bruno", "aids": ["penny", "nick"]})
    var schools := {}
    for i in range(900):
        LevelUp.flow(f)
        Finger.active(f.sim)
        for e in f.step():
            if e.type == "damage" and str(e.get("source_id", "")) in ["bruno", "penny", "nick"]:
                schools[str(e.get("school", ""))] = true
    check(schools.has("physical") and schools.has("arcane") and not schools.has(""), "hero hits name their school: %s" % [schools.keys()])
    view.queue_free()
    await process_frame

# ---- 6. notice ----

func test_notice():
    var f = BattleFlow.new(data)
    f.save_notice = "wiped"
    f.overlay = "notice"
    f.after_notice = "home"
    check(f.notice_button() == "开始新档" and f.text("wipe_title") == "游戏大改版" and f.text("wipe_line") == "旧存档已重置", "the wipe notice: its texts and one button")
    check(f.press(f.layout("panel").get_center() + Vector2(0, -200), 0) == "blocked" and f.overlay == "notice", "only its button closes it")
    check(f.press(f.layout("notice_ok").get_center(), 0) == "notice_ok" and f.overlay == "home", "开始新档: home")

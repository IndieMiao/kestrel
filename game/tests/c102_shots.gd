extends SceneTree
# KES-C-102 evidence tool (not in check.py): the 0.4.0 hero page, the big tree page, the battle
# top band and the popups on a (virtual) display. On Linux: Xvfb + Mesa llvmpipe software GL, not
# a physical screen.
#   xvfb-run -a -s "-screen 0 720x1280x24" godot --path game --resolution 720x1280 \
#     --script res://tests/c102_shots.gd -- <out dir>
# Without a display, "-- --dry" walks the same steps headless and saves nothing.
# Writes (PNG, 720x1280; the profile lives in memory only):
#   wipe            0.4.0 opened on an old save: 游戏大改版 / 旧存档已重置 / 开始新档
#   new_overview    a new profile (Bruno 1, every feature open): 英雄 · 概览
#   new_skills      ... 技能: 旋风斩 alone in slot 1
#   new_tree        ... 技能天赋 tree page on hub 1, 冲锋 picked (学会 ◆1)
#   new_tree_dark   ... a hub 2 node picked: why it cannot take a point (red)
#   lv12_overview   Bruno 12 3★ (11 points in, 3 free; design 9.1 sample), Penny 10, Nick 9, Astra 4
#   lv12_skills     ... 技能: 盾墙 / 冲锋 / 旋风斩, 战吼 spare, 冲锋 picked
#   lv12_swap       ... 换上 picked on 战吼: every slot framed
#   lv12_moved      ... 旋风斩 dragged from slot 3 to slot 1 by its handle (盾墙, 冲锋 close up)
#   lv12_gear       ... 装备 (the KES-C-79 slots and bag until KES-C-100)
#   lv12_tree       ... the tree on the highest lit hub, 旋风斩 picked (Lv 4 → 5, 风暴 已选)
#   lv12_tree_up    ... after 升级 (2 points left, the level cell lit, the notice)
#   lv12_tree_drag  ... dragged from hub 3 (where it opens) down to hubs 1 and 2
#   lv12_tree_zoom  ... pinched out to the smallest zoom: the whole tree, names hidden
#   lv12_tree_map   ... back on hub 3, a press on the mini map's bottom: the view jumps to hub 1
#   lv12_tree_reset ... 重置 asks first: 重置天赋？ / 布鲁诺 · 返还 ◆12 / 取消 · 重置
#   lv12_tree_after ... after 重置: every point back, the starter skill kept
#   battle_band     1-5 with Penny, Bruno, Astra (levels 10 / 12 / 4) at 10 s: three skill icons
#                   per hero (cooldown seconds, 蓝 on Astra with her mana run down), HP and mana bars
#   battle_numbers  the same battle a moment later: our numbers by school, a hit on a hero
#   intro_talent    a new profile right after the first clear of 1-1, the hero intro done: the
#                   技能天赋 intro's first step (the 天赋 tab glowing)
#   intro_tree      ... its second step on the tree page (the node that can be lit)
# Each shot prints C102_SHOTS <name> with what the page model says.
const Unlocks = preload("res://src/meta/unlocks.gd")
const Slots = preload("res://tests/lib/slots.gd")
const Finger = preload("res://tests/lib/scripted_finger.gd")
const LevelUp = preload("res://tests/lib/levelup.gd")
const HZ := 60.0
var out := ""
var view
var f
var failures := 0
var dry := false

func _initialize():
    run.call_deferred()

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func shot(name: String, note := ""):
    view.queue_redraw()
    await process_frame
    await process_frame
    if not dry:
        var img: Image = root.get_texture().get_image()
        check(img.get_size() == Vector2i(720, 1280), "%s is 720x1280 (got %s; pass --resolution 720x1280)" % [name, img.get_size()])
        img.save_png(out.path_join(name + ".png"))
    print("C102_SHOTS ", name, " (dry)" if dry else "", " overlay=", f.overlay, " ", note)

func tap_rect(r: Rect2, id := 1) -> String:
    return view.press(r.get_center(), id)

func make_view(settings: String):
    if view != null:
        view.queue_free()
        await process_frame
    view = load("res://scenes/battle.tscn").instantiate()
    view.manual = true
    view.save_dir = ""
    view.settings_path = settings
    root.add_child(view)
    f = view.flow
    f.set_low_fx(false)

# Bruno 12 3★ as in the design's sample (11 points in: 旋风斩 4 with 强化 and 风暴, 冲锋 2 with 强化,
# 盾墙 1, 战吼 1, 强健 1; slots 盾墙 / 冲锋 / 旋风斩), Penny 10, Nick 9 2★, Astra 4.
func grown():
    f.profile.heroes.owned["bruno"] = {"stars": 3, "shards": 12, "level": 12, "xp": 210,
        "nodes": {"w_whirlwind": 4, "w_whirlwind_up": 1, "w_whirlwind_storm": 1, "w_charge": 2, "w_charge_up": 1,
            "w_shield_wall": 1, "w_war_cry": 1, "w_vigor": 1}, "slots": ["shield_wall", "charge", "whirlwind"]}
    f.profile.heroes.owned["penny"] = {"stars": 1, "shards": 0, "level": 10, "xp": 40,
        "nodes": {"p_heal": 3, "p_blessing": 2, "p_healing_ring": 2}, "slots": ["heal", "healing_ring", "blessing"]}
    f.profile.heroes.owned["nick"] = {"stars": 2, "shards": 5, "level": 9, "xp": 0, "nodes": {"m_fireball": 3, "m_frost_nova": 2}, "slots": ["frost_nova", "fireball", null]}
    f.profile.heroes.owned["astra"] = {"stars": 1, "shards": 0, "level": 4, "xp": 0, "nodes": {"m_fireball": 2, "m_meteor": 1}, "slots": ["meteor", "fireball", null]}
    f.profile.heroes.loans = {}
    f.profile.gear.stock = {"edge": [2, 1, 1, 0, 0], "spring": [1, 0, 0, 1, 0], "plate": [2, 0, 1, 0, 0], "boots": [1, 1, 0, 0, 0],
        "twin": [1, 0, 0, 0, 0], "fuse": [1, 0, 0, 0, 0], "coil": [1, 0, 0, 0, 0]}
    f.profile.gear.worn = {"bruno": {"weapon": {"id": "edge", "q": 2}, "armor": {"id": "plate", "q": 2}, "badge": {"id": "twin", "q": 0}}}
    Slots.open_all(f, {"lead": "bruno", "aids": ["penny", "astra"]})
    f.save()
    f.quit()
    f.open_home()

func run():
    var args := OS.get_cmdline_user_args()
    dry = args.has("--dry")
    if args.is_empty() or (not dry and DisplayServer.get_name() == "headless"):
        printerr("usage (needs a display): -- <out dir>   or   -- --dry")
        quit(2)
        return
    if not dry:
        out = args[0]
        DirAccess.make_dir_recursive_absolute(out)
    Unlocks.all_open = true
    await make_view("user://c102_shots_settings.cfg")
    # The wipe notice as a 0.4.0 first start on an old save shows it.
    f.save_notice = "wiped"
    f.overlay = "notice"
    f.after_notice = "home"
    check(f.notice_button() == "开始新档", "the wipe notice's one button")
    await shot("wipe", f.notice_text())
    check(f.press(f.layout("notice_ok").get_center(), 1) == "notice_ok" and f.overlay == "home", "开始新档 goes home")
    # A new profile.
    check(f.open_hero("bruno") == "hero", "hero page")
    var m: Dictionary = f.hero_model()
    await shot("new_overview", "level=%s stats=%s" % [m.overview.level_text, m.overview.stats.map(func(s): return s.value)])
    tap_rect(f.rect(f.ui.layout.hero_seg.skills))
    m = f.hero_model()
    check(m.seg == "skills" and m.skills.rows[0].skill == "whirlwind", "技能: 旋风斩 in slot 1")
    await shot("new_skills", "rows=%s" % [m.skills.rows.map(func(r): return r.name)])
    check(tap_rect(f.layout("hero_talent")) == "tree", "技能天赋 opens the tree")
    f.tree_tap("w_charge")
    await shot("new_tree", "detail=%s button=%s" % [f.tree_detail().level, f.tree_detail().button])
    f.tree_tap("w_war_cry")
    var d: Dictionary = f.tree_detail()
    check(d.extra_bad and d.extra != "", "a hub 2 node says why: %s" % d.extra)
    await shot("new_tree_dark", "why=%s" % d.extra)
    tap_rect(f.layout("page_back"))
    # Bruno 12.
    grown()
    check(f.open_hero("bruno") == "hero", "hero page (Bruno 12)")
    m = f.hero_model()
    check(m.overview.spent == 11 and m.overview.free == 3, "11 points in, 3 free: %d %d" % [m.overview.spent, m.overview.free])
    await shot("lv12_overview", "stats=%s" % [m.overview.stats.map(func(s): return "%s %s" % [s.label, s.value])])
    f.hero_segment("skills")
    tap_rect(f.rect(f.ui.layout.hero_sk_rows[1]).grow(-40))
    m = f.hero_model()
    check(m.skills.rows.map(func(r): return r.skill) == ["shield_wall", "charge", "whirlwind"] and m.skills.spare[0].skill == "war_cry", "slots and the spare")
    await shot("lv12_skills", "detail=%s" % [m.skills.detail.lines.map(func(l): return "%s %s" % [l.label, l.value])])
    tap_rect(m.skills.spare[0].rect)
    await shot("lv12_swap", "swap=%s" % f.skill_swap)
    tap_rect(m.skills.spare[0].rect)       # picked again: off
    var h: Rect2 = f.rect(f.ui.layout.hero_sk_rows[2])
    var grip := h.position + Vector2(30, h.size.y * 0.5)
    view.press(grip, 4)
    for y in range(int(grip.y), int(f.rect(f.ui.layout.hero_sk_rows[0]).get_center().y), -10):
        f.move(4, Vector2(grip.x, y))
    f.release(4)
    m = f.hero_model()
    check(m.skills.rows.map(func(r): return r.skill) == ["whirlwind", "shield_wall", "charge"], "旋风斩 dragged to the front: %s" % [m.skills.rows.map(func(r): return r.skill)])
    await shot("lv12_moved", "rows=%s" % [m.skills.rows.map(func(r): return r.name)])
    f.hero_segment("gear")
    await shot("lv12_gear")
    check(tap_rect(f.layout("hero_talent")) == "tree", "技能天赋 (Bruno 12)")
    f.tree_tap("w_whirlwind")
    d = f.tree_detail()
    await shot("lv12_tree", "level=%s lines=%s" % [d.level, d.lines.map(func(l): return "%s %s" % [l.label, l.value])])
    check(tap_rect(f.layout("tree_act")) == "unlock" and f.tree_model().free == 2, "升级: 2 points left")
    await shot("lv12_tree_up", "notice=%s" % f.grow_notice)
    var cv: Rect2 = f.layout("tree_canvas")
    var p0 := cv.get_center() + Vector2(150, 300)
    var before: float = f.tree_scroll
    view.press(p0, 5)
    for k in range(1, 31):
        f.move(5, p0 - Vector2(0, 20 * k))
    f.release(5)
    check(f.tree_scroll > before + 500, "dragged down the tree: %.0f -> %.0f" % [before, f.tree_scroll])
    await shot("lv12_tree_drag", "scroll=%.0f" % f.tree_scroll)
    var a := cv.get_center() + Vector2(160, -150)
    var b := cv.get_center() + Vector2(160, 150)
    view.press(a, 6)
    view.press(b, 7)
    for k in range(1, 21):
        f.move(6, a + Vector2(0, 7 * k))
        f.move(7, b - Vector2(0, 7 * k))
    f.release(6)
    f.release(7)
    check(is_equal_approx(f.tree_zoom, float(f.tcfg().zoom[0])), "pinched to the smallest zoom: %.2f" % f.tree_zoom)
    await shot("lv12_tree_zoom", "zoom=%.2f" % f.tree_zoom)
    f.tree_zoom = 1.0
    f.tree_home()
    var mr: Rect2 = f.layout("tree_map")
    var top: float = f.tree_scroll
    check(tap_rect(Rect2(mr.position + Vector2(0, mr.size.y - 16), Vector2(mr.size.x, 8))) == "map" and f.tree_scroll > top, "the mini map's bottom: hub 1")
    await shot("lv12_tree_map", "scroll=%.0f" % f.tree_scroll)
    check(tap_rect(f.layout("page_side")) == "confirm", "重置 asks first")
    await shot("lv12_tree_reset", f.tree_model().confirm_note)
    check(tap_rect(f.rect(f.ui.layout.tree_confirm.yes)) == "reset" and f.tree_model().spent == 0, "重置: every point back")
    await shot("lv12_tree_after", "free=%d" % f.tree_model().free)
    # Battle band.
    grown()
    f.open_home()
    f.new_run("pine_05")
    for i in range(600):
        LevelUp.flow(f)
        Finger.active(f.sim)
        view.tick(1.0 / HZ)
    for x in f.sim.heroes:
        if x.stats.id == "astra":
            x.combat.mana = 4.0
            x.combat.ready.clear()
    var av: Array = f.avatars()
    await shot("battle_band", "chips=%s" % [av.map(func(c): return "%s Lv%s %s" % [c.hero, c.get("level", "-"),
        c.get("skills", []).map(func(s): return "%s:%s%s" % [s.glyph, s.secs if s.cooling else "", "蓝" if s.no_mana else ""])])])
    for i in range(40):
        Finger.active(f.sim)
        view.tick(1.0 / HZ)
    await shot("battle_numbers", "numbers=%s" % [view.fx.items.filter(func(it): return it.kind == "number").map(func(it): return "%s:%s" % [it.amount, it.get("school", "")])])
    # The talent intro after the first clear of 1-1 (real table, nothing open beforehand).
    Unlocks.all_open = false
    await make_view("user://c102_shots_intro.cfg")
    tap_rect(f.layout("home_go"))
    f.sim.goal_cfg.kills = 3
    for i in range(7200):
        if f.overlay == "result":
            break
        LevelUp.flow(f)
        Finger.active(f.sim)
        view.tick(1.0 / HZ)
    check(f.overlay == "result" and f.result_model().outcome == "victory", "1-1 won")
    tap_rect(f.result_buttons().main)
    check(f.intro_model().get("id", "") == "hero", "the hero intro first")
    f.back()       # skipped
    check(f.intro_model().get("id", "") == "talent", "then the 技能天赋 intro")
    await shot("intro_talent", f.intro_model().get("text", ""))
    tap_rect(f.intro_model().rect)
    check(f.overlay == "tree" and not f.intro_model().is_empty(), "the tree's step")
    await shot("intro_tree", f.intro_model().get("text", ""))
    tap_rect(f.intro_model().rect)
    tap_rect(f.intro_model().rect)
    check(f.intro_model().is_empty() and not f.profile.intros.has("talent"), "the intro runs once")
    check(view.art.warnings.is_empty() and view.sprites.warnings.is_empty(), "every piece of art loaded")
    print("C102_SHOTS failures=", failures)
    quit(1 if failures else 0)

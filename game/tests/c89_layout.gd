extends SceneTree
# KES-C-89 battle screen layout: no bottom bar; the hero chips (portrait, name, HP, 试用,
# 倒下 / 倒下 · 可扶起, the lock of a slot not open yet) sit in the top band clear of the boss
# bar and the timer; the field runs to the screen bottom and a press there (where the bottom
# bar was) opens the stick or aims the finger; the rally centre reaches the left, right and
# bottom edges of the map and the top as far as the heroes go, the heroes staying on screen
# and below the band.
# KES-C-116: the chapter's stages are dungeons now (tests/c116_chapter.gd); the screen-to-map layout here is the field's one-screen map, so this test
# runs on 0.5.0's field (each stage's dungeon block taken out, Content.field_stages, the fallback
# battle.json keeps).
#   godot --headless --path game --script res://tests/c89_layout.gd
const BattleFlow = preload("res://src/ui/battle_flow.gd")
const Content = preload("res://src/battle/battle_content.gd")
const Slots = preload("res://tests/lib/slots.gd")
const BattleSim = preload("res://src/battle/battle_sim.gd")
const RallyInput = preload("res://src/battle/rally_input.gd")
const Ground = preload("res://src/battle/ground.gd")
const SETTINGS := "user://c89_layout_settings.cfg"
const SCREEN := Rect2(0, 0, 720, 1280)
# A hero sprite (32 px x3 above the foot pivot) and its HP bar over it reach this far up.
const HERO_TOP_PX := 102.0
const HERO_SIDE_PX := 45.0      # the widest sprite (Bruno's shield) reaches 15 art pixels off its foot
const HERO_FOOT_PX := 12.0      # and 4 below it
const OLD_BAR_Y := 1106.0       # the top of the bottom bar before KES-C-89
var failures := 0

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    run.call_deferred()

func run():
    DirAccess.remove_absolute(SETTINGS)
    test_map()
    test_bottom_press()
    test_edges()
    await test_chips()
    DirAccess.remove_absolute(SETTINGS)
    print("C89_LAYOUT failures=", failures)
    quit(1 if failures else 0)

func flow(stage := "pine_01"):
    var f = BattleFlow.new(Content.field_stages(Content.load_all()), {}, SETTINGS, "")
    f.new_run(stage)
    f.sim.up.on = false          # no level-up panel in the middle of a measurement
    return f

func quiet(f):
    f.sim.field.initial = 0
    f.sim.field.cap = 0
    f.sim.mobs.clear()
    f.sim.barrels = []

func steps(f, n: int):
    for i in range(n):
        f.step()

func at(r: Array) -> Vector2:
    return BattleFlow.rect(r).get_center()

# ---- 1. the battle map and the screen ----

func test_map():
    var f = flow()
    var cfg: Dictionary = f.sim.cfg
    var L: Dictionary = f.ui.layout
    var field: Rect2 = f.layout("field")
    check(not L.has("bottom_bar") and field.end.y == SCREEN.end.y, "no bottom bar: the field reaches the screen bottom")
    check(field.position.y == BattleFlow.rect(L.top_bar).end.y and field.position.y == float(cfg.screen_origin_y), "the field starts under the top band, where the map does")
    # KES-C-102 (design KES-C-94 9.4): the band grew 195 -> 215 and the field moved down 20 with the same
    # map, so the map's bottom edge is up to 20 px under the screen bottom (hero_margin keeps the squad on screen).
    var over: float = Ground.to_screen(cfg, f.sim.size).y - field.end.y
    check(over >= 0.0 and over <= 20.0, "the map's bottom edge at most 20 px under the screen bottom (%.1f)" % over)
    check(f.input.field == field, "touches are taken on the whole field")
    # The squad lab keeps the K02 map (follow.json without battle_map).
    var lab: Dictionary = BattleSim.load_config()
    check(int(lab.screen_origin_y) == 140 and Vector2(lab.world_size[0], lab.world_size[1]) == Vector2(720, 1380) and float(lab.center_margin) == 130.0,
        "the squad lab map is unchanged")
    check(Ground.goal_box(cfg) == Ground.hero_box(cfg), "battle: the rally centre goes as far as hero feet")
    var box := Ground.hero_box(cfg)
    var lo := Ground.to_screen(cfg, box.position)
    var hi := Ground.to_screen(cfg, box.end)
    check(lo.x >= HERO_SIDE_PX and hi.x <= SCREEN.end.x - HERO_SIDE_PX, "a hero at the side edge stays on screen (feet x %.0f..%.0f)" % [lo.x, hi.x])
    check(lo.y - HERO_TOP_PX >= field.position.y and hi.y + HERO_FOOT_PX <= SCREEN.end.y, "a hero at the top or bottom edge stays between the band and the screen bottom (feet y %.0f..%.0f)" % [lo.y, hi.y])

# ---- 2. a press where the bottom bar was ----

func test_bottom_press():
    var L: Dictionary = flow().ui.layout
    for mode in [RallyInput.STICK, RallyInput.FINGER]:
        for p in [Vector2(360, 1250), Vector2(180, 1184), Vector2(40, 1270), Vector2(700, 1140)]:
            var f = flow()
            quiet(f)
            f.set_control(mode)
            var start: Vector2 = f.sim.center
            check(f.press(p, 0) == "rally" and f.input.pointer == 0, "%s: a press at %s (the old bottom bar) steers" % [mode, p])
            if mode == RallyInput.STICK:
                check(not f.input.stick_model().is_empty() and f.input.stick_model().origin == p, "stick: the ring opens at the press point %s" % p)
                f.move(0, p + Vector2(0, -110))
                steps(f, 30)
                check(f.sim.center.y < start.y - 100, "stick from %s: the squad walks up (%s -> %s)" % [p, start, f.sim.center])
            else:
                var g := Ground.clamp_goal(f.sim.cfg, Ground.to_ground(f.sim.cfg, p, f.input.lift()))
                check(f.sim.goal.is_equal_approx(g), "finger at %s: the rally point aims under the finger (%s)" % [p, f.sim.goal])
            f.release(0)
    # The band itself (bars, hero chips) still never steers.
    var f = flow()
    var hc: Dictionary = L.hero_chips
    for i in range(3):
        var c := Vector2(float(hc.x[i]) + float(hc.r), float(hc.y) + float(hc.h) * 0.5)
        check(f.press(c, 0) == "none" and f.input.pointer == RallyInput.NONE, "a hero chip does not steer (%s)" % c)
        check(f.press(c + Vector2(100, 0), 0) == "none" and f.input.pointer == RallyInput.NONE, "a chip's name and HP do not steer")

# ---- 3. the rally centre at the four edges ----

func test_edges():
    var cases := {"left": Vector2.LEFT, "right": Vector2.RIGHT, "up": Vector2.UP, "down": Vector2.DOWN}
    for k in cases:
        var f = flow()
        quiet(f)
        f.set_control(RallyInput.STICK)
        var cfg: Dictionary = f.sim.cfg
        var box := Ground.goal_box(cfg)
        var p := Vector2(360, 900)
        f.press(p, 0)
        f.move(0, p + cases[k] * 110)
        steps(f, 300)
        var c: Vector2 = f.sim.center
        match k:
            "left":
                check(is_equal_approx(c.x, box.position.x), "left: the centre reaches the left edge (%s)" % c)
            "right":
                check(is_equal_approx(c.x, box.end.x), "right: the centre reaches the right edge (%s)" % c)
            "up":
                check(is_equal_approx(c.y, box.position.y), "up: the centre reaches the top as far as the heroes go (%s)" % c)
            "down":
                check(is_equal_approx(c.y, box.end.y), "down: the centre reaches the bottom edge (%s)" % c)
        # Hold there: every hero stays on the map, on screen and below the band.
        steps(f, 120)
        var band: float = f.layout("field").position.y
        for h in f.sim.heroes:
            var foot := Ground.to_screen(cfg, h.p)
            check(foot.x - HERO_SIDE_PX >= -0.01 and foot.x + HERO_SIDE_PX <= SCREEN.end.x + 0.01 and foot.y + HERO_FOOT_PX <= SCREEN.end.y,
                "%s: %s on screen (foot %s)" % [k, h.stats.id, foot])
            check(foot.y - HERO_TOP_PX >= band - 0.01, "%s: %s below the top band (foot %s)" % [k, h.stats.id, foot])
        # The stick held into the edge keeps the centre there; release stops it.
        f.release(0)
        steps(f, 30)
        check(f.sim.center == c, "%s: the circle stays at the edge after release" % k)

# ---- 4. the hero chips ----

func new_view():
    var view = load("res://scenes/battle.tscn").instantiate()
    view.field_stages = true
    view.manual = true
    view.home_at_start = false
    view.save_dir = ""
    view.settings_path = SETTINGS
    root.add_child(view)
    view.ui_probe = true
    return view

func frame(view):
    view.tick(1.0 / 60)
    view.queue_redraw()
    await process_frame
    await process_frame

func chip_items(view, i: int) -> Array:
    var r: Rect2 = view.hero_chip_rect(i)
    return view.ui_boxes.filter(func(b): return b.kind in ["text", "icon"] and r.grow(1).has_point(b.rect.get_center()))

func texts(items: Array) -> Array:
    return items.filter(func(b): return b.kind == "text").map(func(b): return str(b.s))

# No text of chip i touches another text or icon of it.
func apart(view, i: int, what: String):
    var items := chip_items(view, i)
    for a in items:
        for b in items:
            if a != b and a.kind == "text" and a.rect.grow(-0.5).intersects(b.rect.grow(-0.5)):
                check(false, "%s: '%s' %s overlaps '%s' %s" % [what, a.s, a.rect, b.get("s", b.get("name", "")), b.rect])

func test_chips():
    var view = new_view()
    var f = view.flow
    var L: Dictionary = f.ui.layout
    var band := BattleFlow.rect(L.top_bar)
    # A new profile in 1-1: the lead alone, both aid slots locked.
    f.new_run("pine_01")
    await frame(view)
    check(texts(chip_items(view, 1)).any(func(s): return s.begins_with(f.hero_names.bruno)), "the lead's chip names it: %s" % [texts(chip_items(view, 1))])
    for i in [0, 2]:
        check(chip_items(view, i).any(func(b): return b.kind == "icon" and b.name == "icon_lock"), "aid slot %d shows the lock" % i)
    for b in view.ui_boxes.slice(0, view.ui_overlay_from):
        if b.kind in ["text", "icon"] and b.rect.end.y > OLD_BAR_Y:
            check(false, "no HUD where the bottom bar was: %s '%s' %s" % [b.kind, b.get("s", b.get("name", "")), b.rect])
    # Three heroes on the boss stage (KES-C-101: no trial loans, Penny and Astra joined): the chips
    # stay in the band, apart from each other and clear of the boss bar, the timer and pause.
    Slots.open_all(f, {"lead": "bruno", "aids": ["penny", "astra"]})
    f.new_run("pine_03")
    f.sim.up.on = false
    for i in range(240):
        f.step()
    await frame(view)
    var avs: Array = f.avatars()
    check(avs.size() == 3 and avs.all(func(a): return not a.empty), "three heroes fielded")
    var keep := [BattleFlow.rect(L.boss_bar), BattleFlow.rect(L.timer), BattleFlow.rect(L.pause), BattleFlow.rect(L.waves), BattleFlow.rect(L.hp)]
    for i in range(3):
        var r: Rect2 = view.hero_chip_rect(i)
        print("C89_CHIP %d %s %s" % [i, avs[i].hero, texts(chip_items(view, i))])
        check(band.encloses(r), "chip %d inside the top band" % i)
        for k in keep:
            check(not r.intersects(k), "chip %d clear of %s" % [i, k])
        var items := chip_items(view, i)
        for b in items:
            check(r.grow(1).encloses(b.rect), "chip %d: %s '%s' %s inside it" % [i, b.kind, b.get("s", b.get("name", "")), b.rect])
        for a in items:
            for b in items:
                if a != b and a.kind == "text" and a.rect.grow(-0.5).intersects(b.rect.grow(-0.5)):
                    check(false, "chip %d: '%s' overlaps %s" % [i, a.s, b.get("s", b.get("name", ""))])
        if avs[i].loan:
            check(texts(items).has(f.text("loan")), "chip %d of a borrowed hero says %s" % [i, f.text("loan")])
        # V-301: the 试用 text fits inside its tag (the probe's inner rect, as UiProbe), and the name next to it keeps the
        # chip's name size (阿斯特拉, the longest aid name, with the tag).
        for fr in view.ui_boxes.filter(func(b): return b.kind == "frame" and b.name == "tag" and r.grow(1).encloses(b.rect)):
            for b in items.filter(func(x): return x.kind == "text" and fr.rect.has_point(x.rect.get_center())):
                check(fr.inner.encloses(b.rect), "chip %d: '%s' %s inside its tag %s" % [i, b.s, b.rect, fr.inner])
        var name: String = f.hero_names[avs[i].hero] + (" ·主" if avs[i].role == "lead" else "")
        var nb: Array = items.filter(func(x): return x.kind == "text" and x.s == name)
        check(nb.size() == 1 and int(nb[0].k) == view.fs(18), "chip %d: %s at the chip's name size (%s)" % [i, name, nb.map(func(x): return x.k)])
    check(f.sim.find_mob(f.sim.boss_id) != null, "the boss is on the field (its bar drawn)")
    # A downed hero: 倒下 · 可扶起 while it can be revived, 倒下 once it cannot; the status line
    # stays clear of the name and the 试用 tag (V-304), for the lead (·主) and a borrowed aid.
    for id in ["astra", "bruno"]:
        var h: Dictionary = f.sim.heroes.filter(func(x): return x.stats.id == id)[0]
        var m: Dictionary = f.sim._make_enemy("goblin", Vector2(360, 260), -1)
        f.sim._strike(m, {"attack_id": "c89:down:" + id, "damage": 99999}, [h])
        await frame(view)
        var ni: int = avs.map(func(a): return a.hero).find(id)
        check(h.down and texts(chip_items(view, ni)).has(f.text("hero_down_revive")), "%s down, can be revived: %s" % [id, texts(chip_items(view, ni))])
        apart(view, ni, id + " down, can be revived")
        h.revives = 99
        await frame(view)
        check(not f.sim.can_revive(h) and texts(chip_items(view, ni)).has(f.text("hero_down")), "%s down past its revives: %s" % [id, texts(chip_items(view, ni))])
        apart(view, ni, id + " down for good")
    root.remove_child(view)
    view.free()

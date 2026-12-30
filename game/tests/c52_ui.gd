extends SceneTree
# KES-C-52 UI finish: a team wipe holds the result panel back until every hero's down
# animation has played out (the run is booked at once; the wait swallows touches, back and
# focus loss), time-outs / quitting / victories still open it at once; and on the result,
# growth and workshop screens every text and icon stays inside the frame it sits in (panel
# rim, button rim, cell outline), clear of the icons, under worst-case strings.
#   godot --headless --path game --script res://tests/c52_ui.gd
const BattleFlow = preload("res://src/ui/battle_flow.gd")
const Progression = preload("res://src/meta/progression.gd")
const Heroes = preload("res://src/meta/heroes.gd")
const Finger = preload("res://tests/lib/scripted_finger.gd")
const LevelUp = preload("res://tests/lib/levelup.gd")
const Slots = preload("res://tests/lib/slots.gd")
const SCREEN := Rect2(0, 0, 720, 1280)
var failures := 0

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    run.call_deferred()

func run():
    DirAccess.remove_absolute("user://c52_ui_settings.cfg")
    await test_wipe_waits()
    test_no_wait()
    test_delay_config()
    await test_result_layout()
    await test_grow_layout()   # KES-C-79: the hero page and the level popup
    await test_workshop_layout()
    print("C52_UI failures=", failures)
    quit(1 if failures else 0)

func new_view():
    var view = load("res://scenes/battle.tscn").instantiate()
    view.manual = true
    view.home_at_start = false   # KES-C-48: straight into 1-1
    view.save_dir = ""
    view.settings_path = "user://c52_ui_settings.cfg"
    root.add_child(view)
    return view

func frame(view) -> Array:
    view.queue_redraw()
    await process_frame
    await process_frame
    return view.ui_boxes

# ---- the wipe waits for the down animation ----

func test_wipe_waits():
    var view = new_view()
    var f = view.flow
    Slots.open_all(f)                  # KES-C-47: three heroes to fall (a new profile has Bruno alone)
    view.ui_probe = true
    var dt := 1.0 / float(f.sim.hz)
    wipe(view)
    check(f.sim.outcome == "defeat" and f.sim.end_reason == "hp", "every hero down ends in a wipe (%s %s)" % [f.sim.outcome, f.sim.end_reason])
    check(f.overlay == "falling" and f.result_delay() > 0.0, "a wipe holds the result back (overlay %s)" % f.overlay)
    check(not f.receipt.is_empty() and f.receipt.outcome == "defeat", "the wiped run is booked at once")
    var ids: Array = view.sprites.tracks.keys()
    check(ids.size() == f.sim.heroes.size() and ids.all(func(id): return view.sprites.tracks[id].anim == "down"), "every hero plays down")
    var boxes: Array = await frame(view)
    check(not boxes.any(func(b): return b.kind == "frame" and b.name == "panel"), "no result panel over the falling heroes")
    # The wait swallows everything: result buttons, the pause button, the field, back, focus loss.
    var runs: int = f.runs
    var L: Dictionary = f.ui.layout
    for p in [BattleFlow.rect(L.result_main).get_center(), BattleFlow.rect(L.pause).get_center(), f.layout("field").get_center()]:
        check(f.press(p, 0) == "blocked", "press at %s blocked while the team falls" % p)
    check(f.back() == "none" and f.overlay == "falling", "back does nothing while the team falls")
    f.focus_lost()
    check(f.overlay == "falling" and f.runs == runs, "focus loss neither pauses nor restarts")
    var waited := 0
    var down_done_before := false
    while f.overlay == "falling" and waited < 600:
        var now: int = view.sprites.now_tick(f.sim)
        down_done_before = ids.all(func(id): return view.sprites.done(id, now))
        view.tick(dt)
        waited += 1
    check(f.overlay == "result", "the result opens after the wait")
    var now: int = view.sprites.now_tick(f.sim)
    check(ids.all(func(id): return view.sprites.tracks[id].anim == "down" and view.sprites.done(id, now)),
        "every down animation has played out when the result opens")
    check(down_done_before, "the down animation even ends a little before the panel")
    # One-shot effects keep playing during the wait (fx_now runs on), so none is frozen over the heroes.
    check(absi(view.fx_now() - int(f.sim.tick_count) - waited) <= 1, "the effect clock runs on while the team falls (%d ticks after %d)" % [view.fx_now() - int(f.sim.tick_count), waited])
    check(view.fx.items.all(func(it): return view.BattleFx.age(it, view.fx_now()) >= 1.0 or it.dur > waited),
        "every short effect alive at the wipe has finished when the result opens")
    check(view.pfx.items.all(func(it): return view.pfx.frame(it, view.fx_now()) < 0 or float(view.art.items[it.id].frames) / float(view.art.items[it.id].fps) * 60.0 > waited),
        "every short pixel effect alive at the wipe has finished when the result opens")
    check(absf(waited * dt - f.result_delay()) <= dt + 1e-6, "the wait is wipe_result_delay_sec (%d ticks)" % waited)
    boxes = await frame(view)
    check(boxes.any(func(b): return b.kind == "frame" and b.name == "panel"), "the result panel draws after the wait")
    check(f.result_model().reason == "hp" and f.result_model().reason_text == "全队倒下", "the defeat result names the wipe")
    check(f.press(BattleFlow.rect(L.result_main).get_center(), 0) == "retry" and f.overlay == "" and f.falling_left == 0.0, "retry from the result")
    view.queue_free()

# KES-C-59: each hero has its own bar and the finger dodges, so nothing wipes the squad on its
# own in reasonable time. After a short fight the nearest enemy lands one lethal hit on every
# living hero (the sim's own damage path: events, down animations, the worst source), then
# the flow runs on to the defeat.
func wipe(view):
    var f = view.flow
    f.sim.up.xp = -1000000000          # no level-up shields
    f.sim.goal_cfg.kills = 1000000    # no early clear
    fight(view, func(): return f.sim.tick_count >= 90 and not f.sim.mobs.is_empty())
    var m: Dictionary = f.sim.mobs[0]
    f.sim._strike(m, {"attack_id": "c52:wipe", "damage": 99999}, f.sim.living())
    fight(view, func(): return f.sim.outcome != "")

# Plays with the scripted finger (into the mobs) and the level-up picks until done() holds.
func fight(view, done: Callable, limit := 12000):
    for i in range(limit):
        if done.call():
            return
        LevelUp.flow(view.flow)
        Finger.active(view.flow.sim)
        view.tick(1.0 / 60)

func test_no_wait():
    var f = BattleFlow.new({}, {}, "user://c52_ui_settings.cfg", "")
    # KES-C-66: no time limit, standing still never ends the run.
    for i in range(400):
        f.step()
    check(f.sim.outcome == "" and f.overlay == "", "standing still: no time-out (%s)" % f.sim.end_reason)
    f.new_run()
    for i in range(30):
        f.step()
    f.quit()
    check(f.overlay == "result" and f.result_model().reason == "quit", "quitting opens the result at once")
    f.new_run()
    f.sim.goal_cfg.kills = 1
    for i in range(6000):
        if f.sim.outcome != "":
            break
        LevelUp.flow(f)
        Finger.active(f.sim)
        f.step()
    check(f.sim.outcome == "victory" and f.overlay == "result", "a victory opens the result at once (%s)" % f.overlay)

# wipe_result_delay_sec covers the longest hero down animation and stays short.
func test_delay_config():
    var ui: Dictionary = BattleFlow.load_ui()
    var sp: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/sprites.json"))
    var longest := 0.0
    for id in sp.heroes:
        var meta: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(str(sp.heroes[id])))
        longest = maxf(longest, float(meta.animations.down.duration_s))
    var d := float(ui.get("wipe_result_delay_sec", 0))
    check(longest > 0.0 and d >= longest and d <= 3.0, "wipe_result_delay_sec %.2f covers the down animation %.2f and is at most 3 s" % [d, longest])
    # The runtime caps a bad value at 3 s too.
    var f = BattleFlow.new({}, {}, "user://c52_ui_settings.cfg", "")
    f.ui.wipe_result_delay_sec = 60
    f.sim.outcome = "defeat"
    f.sim.end_reason = "hp"
    check(f.result_delay() == BattleFlow.WIPE_DELAY_MAX, "result_delay caps a 60 s setting at %.1f s" % BattleFlow.WIPE_DELAY_MAX)

# ---- frames ----

# Every text and icon drawn by the overlay sits inside the inner rect of the smallest frame
# around its centre (the screen when none); no text touches an icon or another text.
# Text inside a button, a small cell or the result panel keeps at least min_k pixels (two font
# grid steps): it is laid out to fit, not shrunk to the 12 px minimum.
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

# On the result panel nothing but the button labels reaches the buttons.
func check_above_buttons(view, what: String):
    var boxes: Array = view.ui_boxes.slice(view.ui_overlay_from)
    var top := INF
    for b in boxes:
        if b.kind == "frame" and b.name == "button":
            top = minf(top, b.rect.position.y)
    for b in boxes:
        if b.kind != "frame" and b.rect.position.y < top and b.rect.end.y > top:
            check(false, "%s: '%s' %s runs into the buttons (top %d)" % [what, b.get("s", b.get("name", "")), b.rect, top])

func test_result_layout():
    var view = new_view()
    var f = view.flow
    # KES-C-129 (no 三选一 on the main line): Bruno alone loses 1-1 to the scripted finger on some run
    # seeds (about one run in three on this test's map); the subject here is the victory result's layout,
    # so the run is fought with the full team (KES-C-132, the merge check failing at random on it).
    Slots.open_all(f)
    view.ui_probe = true
    f.sim.goal_cfg.kills = 2
    fight(view, func(): return f.overlay == "result")
    check(f.overlay == "result" and f.result_model().outcome == "victory", "victory result")
    await frame(view)
    check_inside(view, "result (victory)")
    # A long gold line (about 420 px at 24 px): before KES-C-52 it ran under the coin icon.
    var m: Dictionary = f._result
    m.gold = 99999
    m.coins_total = 999999
    m.xp = 999
    await frame(view)
    check_inside(view, "result (long gold line)")
    check_above_buttons(view, "result (long gold line)")
    # Worst case: big numbers, the longest first clear badge with tickets, a long drop line.
    var longest := ""
    for g in Progression.gear_table(f.data).values():
        if str(g.name).length() > longest.length():
            longest = str(g.name)
    m.gold = 99999
    m.coins_total = 9999999
    m.xp = 9999
    m.first_clear_name = longest
    m.tickets = 99
    # KES-C-79: the rewards are cells; the most there can be, the longest names, big numbers.
    var long_id := ""
    for id in Progression.gear_ids(f.data):
        if str(Progression.gear_table(f.data)[id].name) == longest:
            long_id = str(id)
    var drops: Array = []
    for id in Progression.normal_pool(f.data):
        drops.append({"gear": id, "q": 4, "new": true})
        drops.append({"gear": id, "q": 4, "new": false})
    m.cells = f.result_cells(long_id, 99999, 9999, 99, drops, 999)
    check(m.cells.size() == int(f.ui.layout.result_cells.per_row) * int(f.ui.layout.result_cells.rows), "worst case fills every reward cell")
    m.slot_line = f.text("slot_join_line") % [3, "阿斯特拉", f.text("slot_right")]   # KES-C-47: a slot opened too
    await frame(view)
    check_inside(view, "result (worst-case rewards)")
    check_above_buttons(view, "result (worst-case rewards)")
    # A wipe: the worst source, the hint and a failed save line.
    m.slot_line = ""
    Slots.open_all(f)                  # KES-C-47: a full team to wipe (new run)
    wipe(view)
    fight(view, func(): return f.overlay == "result")
    check(f.overlay == "result" and f.result_model().reason == "hp", "defeat result (%s %s %s %s hp %d)" % [f.overlay, f.result_model().get("reason"), f.sim.outcome, f.sim.end_reason, f.sim.team_hp])
    f._result.save_failed = true
    f._result.cells = f.result_cells("", 10, 0, 0, [{"gear": "boots", "q": 3, "new": true}, {"gear": "spring", "q": 0, "new": false},
        {"gear": "plate", "q": 1, "new": false}], 4)
    await frame(view)
    check_inside(view, "result (defeat)")
    for u in f.ui.hints:
        f._result.hint = str(f.ui.hints[u])
        await frame(view)
        check_inside(view, "result (hint %s)" % u)
        check_above_buttons(view, "result (hint %s)" % u)
    view.queue_free()

# KES-C-79: the hero page (the growth screen's spends) on a new and a rich profile, every
# template picked once (its detail and action); KES-C-101: the level popup is gone, the hero's own
# level at the top.
func test_grow_layout():
    var view = new_view()
    var f = view.flow
    view.ui_probe = true
    f.quit()
    f.open_home()
    f.open_hero("bruno")
    await frame(view)
    check_inside(view, "hero page (new profile)")
    f.profile.heroes.owned.bruno.level = Heroes.max_level(f.data) - 1
    f.profile.wallet.coins = 9999999
    f.profile.wallet.scrap = 99999
    for id in Progression.gear_ids(f.data):
        f.hero_pick(str(id))
        await frame(view)
        check_inside(view, "hero page (rich, focus %s)" % id)
    f.profile.heroes.owned.bruno.level = Heroes.max_level(f.data)
    await frame(view)
    check_inside(view, "hero page (max level)")
    f.back()
    view.queue_free()

func test_workshop_layout():
    var view = new_view()
    var f = view.flow
    view.ui_probe = true
    f.quit()
    f.open_home()
    f.open_hero("bruno")
    f.open_workshop()
    await frame(view)
    check_inside(view, "workshop (empty)")
    f.profile.wallet.scrap = 99999
    for c in f.ws_cells():
        Progression._add(f.profile, str(c.id), int(c.q), 99, f.data)
    var cells: Array = f.ws_cells()
    f.ws_select(str(cells[cells.size() - 1].id), int(cells[cells.size() - 1].q))
    await frame(view)
    check_inside(view, "workshop (selected)")
    view.queue_free()

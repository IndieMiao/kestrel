extends SceneTree
# KES-C-64 floating stick: the default control opens a joystick where the thumb lands on the
# field; its direction and deflection drive the rally point (the circle's rules stay as
# they were); lifting stops it and hides the stick. Buttons, bars and panels never open it.
# 操控 on the pause panel and in 设置 switches back to finger follow (saved); arrow keys and
# WASD move the squad in either mode. Recorded stick input replays to the same events.
# Last, 1-1 to 1-5 in a row on one flow, steered by the stick only (tests/lib/stick_hand.gd).
# KES-C-116: the chapter's stages are dungeons now (tests/c116_chapter.gd); the stick checks here measure the circle on the field's one-screen map and steer 1-1 to 1-5 by its screen policy (the dungeon's stick, walls and camera: tests/c111_dungeon.gd, c113_dungeon.gd), so this test
# runs on 0.5.0's field (each stage's dungeon block taken out, Content.field_stages, the fallback
# battle.json keeps).
#   godot --headless --path game --script res://tests/c64_stick.gd
const BattleFlow = preload("res://src/ui/battle_flow.gd")
const Content = preload("res://src/battle/battle_content.gd")
const RallyInput = preload("res://src/battle/rally_input.gd")
const SquadSim = preload("res://src/battle/squad_sim.gd")
const Ground = preload("res://src/battle/ground.gd")
const Replay = preload("res://src/battle/replay.gd")
const ScreenPolicy = preload("res://tests/lib/screen_policy.gd")
const StickHand = preload("res://tests/lib/stick_hand.gd")
const LevelUp = preload("res://tests/lib/levelup.gd")
const Upgrades = preload("res://src/battle/upgrades.gd")
const FAR := Vector2(120, 300)      # top left of the field, far from the squad's start
const EPS := 0.01
var failures := 0
var settings := ""

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    run.call_deferred()

func run():
    settings = "user://c64_settings_%d.cfg" % OS.get_process_id()
    DirAccess.remove_absolute(settings)
    test_stick()
    test_not_on_buttons()
    test_settings()
    test_keys()
    test_replay()
    await test_view()
    test_all_stages()
    DirAccess.remove_absolute(settings)
    print("C64_STICK failures=", failures)
    quit(1 if failures else 0)

func flow():
    var f = BattleFlow.new(Content.field_stages(Content.load_all()), {}, settings, "")
    f.new_run("pine_01")
    f.sim.up.on = false          # no level-up panel in the middle of a measurement
    return f

func steps(f, n: int):
    for i in range(n):
        f.step()

func full(f, n: int) -> float:
    return float(f.sim.cfg.anchor_speed) * n / float(f.sim.hz)

func at(r: Array) -> Vector2:
    return BattleFlow.rect(r).get_center()

# ---- 1. the stick ----

func test_stick():
    var f = flow()
    check(f.control == RallyInput.STICK and f.input.control == RallyInput.STICK, "the stick is the default control")
    var start: Vector2 = f.sim.center
    check(Ground.to_screen(f.sim.cfg, start).distance_to(FAR) > 500, "the press point is far from the squad")
    check(f.press(FAR, 0) == "rally" and f.input.pointer == 0, "a press anywhere on the field takes the stick")
    var m: Dictionary = f.input.stick_model()
    check(m.origin == FAR and m.knob == FAR and is_equal_approx(m.radius, float(f.ui.stick.radius_px)), "the stick opens where the thumb lands")
    check(f.sim.goal == start, "the squad does not jump to the thumb")
    steps(f, 20)
    check(f.sim.center == start, "an untouched knob keeps the squad still")
    var r := float(f.ui.stick.radius_px)
    var dz := float(f.ui.stick.dead_px)
    f.move(0, FAR + Vector2(dz * 0.5, 0))
    steps(f, 20)
    check(f.sim.center == start, "inside the dead zone nothing moves")
    # Full deflection right: full anchor speed.
    f.move(0, FAR + Vector2(r, 0))
    var a: Vector2 = f.sim.center
    steps(f, 20)
    var d: Vector2 = f.sim.center - a
    check(absf(d.x - full(f, 20)) < 0.5 and absf(d.y) < EPS, "full deflection right: full speed right (%.1f of %.1f)" % [d.x, full(f, 20)])
    # Half deflection left: half speed.
    f.move(0, FAR + Vector2(-(dz + (r - dz) * 0.5), 0))
    a = f.sim.center
    steps(f, 20)
    d = f.sim.center - a
    check(absf(-d.x - full(f, 20) * 0.5) < 0.5 and absf(d.y) < EPS, "half deflection: half speed (%.1f)" % -d.x)
    # Up on screen is up on the field.
    f.move(0, FAR + Vector2(0, -r))
    a = f.sim.center
    steps(f, 20)
    d = f.sim.center - a
    check(absf(-d.y - full(f, 20)) < 0.5 and absf(d.x) < EPS, "stick up: the squad walks up the field")
    # A diagonal on screen is the same diagonal on screen for the squad.
    var dir := Vector2(1, -1).normalized()
    f.move(0, FAR + dir * r)
    var sa: Vector2 = Ground.to_screen(f.sim.cfg, f.sim.center)
    steps(f, 10)
    var sd: Vector2 = Ground.to_screen(f.sim.cfg, f.sim.center) - sa
    check(sd.normalized().distance_to(dir) < 0.01, "the circle moves the way the thumb points on screen")
    # Dragging past the ring pulls the stick along; the knob stays on the ring.
    f.move(0, FAR + Vector2(300, 0))
    m = f.input.stick_model()
    check(m.origin.is_equal_approx(FAR + Vector2(300 - r, 0)) and m.knob.is_equal_approx(FAR + Vector2(300, 0)), "the stick follows a thumb past its ring")
    # A second finger cannot take over.
    check(f.press(Vector2(600, 900), 1) == "none" and f.input.pointer == 0, "a second finger does not take the stick")
    f.move(1, Vector2(600, 400))
    check(f.input.stick_model().origin.is_equal_approx(FAR + Vector2(300 - r, 0)), "the second finger's drag is ignored")
    # Lift: the stick is gone and the circle stops where it is.
    f.release(0)
    check(f.input.stick_model().is_empty() and f.input.pointer == RallyInput.NONE, "lifting hides the stick")
    a = f.sim.center
    steps(f, 30)
    check(f.sim.center == a and f.sim.goal == a, "lifting stops the circle where it is")
    # The map edge holds the circle (no leaving the field), sliding along it.
    f.press(FAR, 0)
    f.move(0, FAR + Vector2(-r, -r))
    steps(f, 400)
    var lo: Vector2 = Ground.goal_box(f.sim.cfg).position     # KES-C-89: the battle map's hero box
    check(f.sim.center.is_equal_approx(lo), "the circle stops at the map's margin and slides into the corner")
    f.release(0)
    # Touch cancel stops it too.
    f.press(FAR, 0)
    f.move(0, FAR + Vector2(r, 0))
    steps(f, 5)
    f.release(0, true)
    a = f.sim.center
    steps(f, 10)
    check(f.sim.center == a and f.input.stick_model().is_empty(), "touch cancel stops the circle and hides the stick")
    # KES-C-101: the KES-C-77 chase burst (a talent) is gone with the old talent tree.

# ---- 2. buttons, bars and panels never open the stick ----

func test_not_on_buttons():
    var f = flow()
    var L: Dictionary = f.ui.layout
    # KES-C-89: the hero chips sit in the top band; there is no bottom bar any more (c89_layout).
    var chip := Vector2(float(L.hero_chips.x[0]) + float(L.hero_chips.r), float(L.hero_chips.y) + float(L.hero_chips.h) * 0.5)
    for p in [Vector2(100, 60), Vector2(360, 70), at(L.top_bar), chip]:
        check(f.press(p, 0) == "none" and f.input.pointer == RallyInput.NONE and f.input.stick_model().is_empty(), "no stick on the bars (%s)" % p)
    check(f.press(at(L.pause), 0) == "pause" and f.input.stick_model().is_empty(), "the pause button pauses, no stick")
    for k in L.panel_buttons:
        if k == "resume":
            continue
        var b: Rect2 = BattleFlow.rect(L.panel_buttons[k])
        # Panel blank space next to each button.
        check(f.press(Vector2(BattleFlow.rect(L.panel).position.x + 20, b.get_center().y), 0) == "blocked" and f.input.pointer == RallyInput.NONE, "pause panel blank (%s row) does not open the stick" % k)
    check(f.press(at(L.panel_buttons.resume), 0) == "resume", "resume")
    # The stick held when the pause button is hit by another finger: the pause wins, the stick goes.
    check(f.press(FAR, 0) == "rally", "stick down")
    check(f.press(at(L.pause), 1) == "pause" and f.input.stick_model().is_empty() and f.input.pointer == RallyInput.NONE, "pause wins over a held stick")
    f.press(at(L.panel_buttons.resume), 1)
    # A level-up panel: presses are swallowed.
    f.sim.up.on = true
    f.sim.up.xp = 1000000
    var n := 0
    # KES-C-68: no level-up before xp.first_sec of battle time; step past that wait.
    var wait: int = maxi(0, Upgrades.first_ticks(f.sim) - f.sim.tick_count)
    while f.overlay != "levelup" and n < wait + 600:
        f.step()
        n += 1
    check(f.overlay == "levelup", "a level-up panel opens")
    for p in [FAR, Vector2(360, 160), Vector2(600, 1080)]:
        if L.levelup_cards.any(func(c): return BattleFlow.rect(c).has_point(p)):
            continue
        check(f.press(p, 0) == "blocked" and f.input.stick_model().is_empty(), "the level-up panel blocks the stick (%s)" % p)
    # The result panel.
    f.sim.up.on = false
    LevelUp.flow(f)
    f.sim._finish("defeat", "quit")   # KES-C-66: no "time" reason any more
    f.step()
    check(f.overlay == "result" or f.overlay == "falling", "the result opens")
    check(f.press(FAR, 0) == "blocked" and f.input.stick_model().is_empty(), "the result panel blocks the stick")

# ---- 3. 操控 switch on the pause panel and in 设置 ----

func test_settings():
    DirAccess.remove_absolute(settings)
    var f = flow()
    var L: Dictionary = f.ui.layout
    f.press(at(L.pause), 0)
    check(f.press(at(L.panel_buttons.control), 0) == "control" and f.control == RallyInput.FINGER and f.input.control == RallyInput.FINGER, "操控 on the pause panel switches to finger follow")
    var c := ConfigFile.new()
    check(c.load(settings) == OK and str(c.get_value("input", "control", "")) == RallyInput.FINGER, "the choice is saved")
    f.press(at(L.panel_buttons.resume), 0)
    # Finger follow as before (K02): the goal is under the finger minus the lift.
    var p := Vector2(360, 600)
    check(f.press(p, 0) == "rally" and f.input.stick_model().is_empty(), "finger follow draws no stick")
    check(is_equal_approx(Ground.to_screen(f.sim.cfg, f.sim.goal).y, p.y - f.input.lift()) and is_equal_approx(f.sim.goal.x, p.x), "finger follow aims under the finger")
    f.release(0)
    f.retry()
    check(f.input.control == RallyInput.FINGER, "retry keeps the control")
    var g = BattleFlow.new(Content.field_stages(Content.load_all()), {}, settings, "")
    check(g.control == RallyInput.FINGER and g.input.control == RallyInput.FINGER, "a restart reads the saved control")
    # 设置 from home switches it back.
    g.open_home()
    check(g.press(at(L.home_settings), 0) == "settings", "设置 opens")
    check(g.press(at(L.settings_buttons.control), 0) == "control" and g.control == RallyInput.STICK, "操控 in 设置 switches to the stick")
    check(g.overlay == "settings", "the settings panel stays open")
    var h = BattleFlow.new(Content.field_stages(Content.load_all()), {}, settings, "")
    check(h.control == RallyInput.STICK, "saved back to the stick")
    # A bad saved value falls back to the default.
    c = ConfigFile.new()
    c.load(settings)
    c.set_value("input", "control", "wheel")
    c.save(settings)
    check(BattleFlow.new(Content.field_stages(Content.load_all()), {}, settings, "").control == str(f.ui.control_default), "an unknown saved control falls back to the default")
    DirAccess.remove_absolute(settings)

# ---- 4. arrow keys / WASD ----

func test_keys():
    for mode in [RallyInput.STICK, RallyInput.FINGER]:
        var f = flow()
        f.control = mode
        f.input.set_control(mode)
        var a: Vector2 = f.sim.center
        f.key_dir(Vector2.UP)
        steps(f, 20)
        var d: Vector2 = f.sim.center - a
        check(absf(-d.y - full(f, 20)) < 0.5 and absf(d.x) < EPS, "%s: a held up key walks the squad up at full speed" % mode)
        f.key_dir(Vector2(1, -1))
        a = f.sim.center
        steps(f, 10)
        var sd: Vector2 = Ground.to_screen(f.sim.cfg, f.sim.center) - Ground.to_screen(f.sim.cfg, a)
        check(sd.normalized().distance_to(Vector2(1, -1).normalized()) < 0.01, "%s: two keys walk diagonally on screen" % mode)
        f.key_dir(Vector2.ZERO)
        a = f.sim.center
        steps(f, 10)
        check(f.sim.center == a, "%s: letting go of the keys stops the squad" % mode)
        # A finger wins over the keys; the keys steer again after it lifts.
        f.key_dir(Vector2.RIGHT)
        var p := Ground.to_screen(f.sim.cfg, f.sim.center) + Vector2(0, f.input.lift())
        f.press(p, 0)
        a = f.sim.center
        steps(f, 10)
        check(f.sim.center.distance_to(a) < 1.0, "%s: a finger holding still beats the keys" % mode)
        f.release(0)
        a = f.sim.center
        steps(f, 10)
        check(f.sim.center.x - a.x > full(f, 10) - 0.5, "%s: the held key steers again after the finger lifts" % mode)
        # A panel forgets the keys; the view calls key_dir every tick, so they work again after it.
        f.press(at(f.ui.layout.pause), 1)
        f.key_dir(Vector2.RIGHT)
        check(f.input.key_dir == Vector2.ZERO, "%s: keys are ignored under the pause panel" % mode)
        f.press(at(f.ui.layout.panel_buttons.resume), 1)
        a = f.sim.center
        f.step()
        check(f.sim.center == a, "%s: resume alone does not move the squad" % mode)
        f.key_dir(Vector2.RIGHT)
        steps(f, 5)
        check(f.sim.center.x > a.x, "%s: the held key steers again after the panel" % mode)

# ---- 5. replays: recorded stick and key input repeats the same fight ----

func script_input(input, i: int):
    match i:
        0:
            input.set_control(RallyInput.STICK)
            input.down(0, Vector2(150, 1000))
        12:
            input.move(0, Vector2(150 + 40, 1000 - 100))
        90:
            input.move(0, Vector2(150 - 80, 1000 - 30))
        150:
            input.move(0, Vector2(150, 1000 + 6))
        200:
            input.up(0)
        260:
            input.keys(Vector2.UP)
        320:
            input.keys(Vector2(1, 1))
        360:
            input.keys(Vector2.ZERO)
        420:
            input.down(3, Vector2(600, 400))
            input.move(3, Vector2(560, 300))
        500:
            input.up(3, true)

func test_replay():
    var sim = SquadSim.new()
    var input = RallyInput.new(sim)
    input.recording = true
    var centers: Array = []
    for i in range(600):
        script_input(input, i)
        sim.step()
        centers.append(sim.center)
    var data := Replay.make("c64_stick", input.record_log, 600)
    var events: Array = Replay.signatures(sim.drain_events())
    var again: Dictionary = Replay.play(JSON.parse_string(JSON.stringify(data)))
    check(again.sim.center == sim.center, "replayed stick input ends on the same rally point")
    check(Replay.signatures(again.events) == events and events.size() > 0, "replayed stick input gives the same events (%d)" % events.size())
    check(centers[199].distance_to(centers[0]) > 100 and centers[359].distance_to(centers[259]) > 100, "the script moved the squad with the stick and the keys")
    check(input.record_log.any(func(e): return e.op == "control") and input.record_log.any(func(e): return e.op == "keys"), "the log keeps the control and key changes")

# ---- 6. the view: keys by physical key, the drawn stick, the circle dims when still ----

func key(view, code: int, down: bool):
    var e := InputEventKey.new()
    e.physical_keycode = code
    e.pressed = down
    view._input(e)

func touch(view, id: int, down: bool, p: Vector2):
    var e := InputEventScreenTouch.new()
    e.index = id
    e.pressed = down
    e.position = p
    view._input(e)

func drag(view, id: int, p: Vector2):
    var e := InputEventScreenDrag.new()
    e.index = id
    e.position = p
    view._input(e)

func test_view():
    var view = load("res://scenes/battle.tscn").instantiate()
    view.field_stages = true
    view.save_dir = ""
    view.settings_path = settings
    view.manual = true
    root.add_child(view)
    var f = view.flow
    view.press(at(f.ui.layout.home_go), 1)
    touch(view, 1, false, Vector2.ZERO)
    f.sim.up.on = false
    var a: Vector2 = f.sim.center
    key(view, KEY_W, true)
    key(view, KEY_UP, true)
    for i in range(10):
        view.tick(1.0 / 60)
    check(a.y - f.sim.center.y > full(f, 10) - 0.5 and absf(f.sim.center.x - a.x) < EPS, "W (and up held with it) walks the squad up at full speed")
    key(view, KEY_UP, false)
    a = f.sim.center
    for i in range(5):
        view.tick(1.0 / 60)
    check(a.y - f.sim.center.y > full(f, 5) - 0.5, "W still held after letting go of up")
    key(view, KEY_D, true)
    key(view, KEY_W, false)
    a = f.sim.center
    for i in range(5):
        view.tick(1.0 / 60)
    check(f.sim.center.x - a.x > full(f, 5) - 0.5 and absf(f.sim.center.y - a.y) < EPS, "D walks right")
    key(view, KEY_D, false)
    a = f.sim.center
    for i in range(5):
        view.tick(1.0 / 60)
    check(f.sim.center == a, "no key held: the squad stands")
    key(view, KEY_LEFT, true)
    view._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
    check(f.overlay == "pause" and view.key_vector() == Vector2.ZERO, "focus loss forgets the held keys")
    view.press(at(f.ui.layout.panel_buttons.resume), 1)
    touch(view, 1, false, Vector2.ZERO)
    # The stick is drawn while the thumb is down, not after.
    view.press(FAR, 0)
    drag(view, 0, FAR + Vector2(60, 0))
    view.tick(1.0 / 60)
    await process_frame
    await process_frame
    check(view.stick_drawn > 0, "the stick is drawn while held (%d)" % view.stick_drawn)
    touch(view, 0, false, FAR + Vector2(60, 0))
    var drawn: int = view.stick_drawn
    # Standing still: the circle dims as before.
    for i in range(roundi(float(f.ui.fx.circle_dim_after_sec) * 60) + 5):
        view.tick(1.0 / 60)
    await process_frame
    await process_frame
    check(view.stick_drawn == drawn, "no stick after the thumb lifts")
    check(view._still_ticks >= f.sim.ticks(f.ui.fx.circle_dim_after_sec), "the circle dims once it stands still")
    view.free()

# ---- 7. 1-1 to 1-5 in a row, the stick only ----

func play(f, stats: Dictionary):
    var down := false
    var n := 0
    while f.overlay != "result" and n < 9000:
        if f.overlay == "falling":
            f.step()
            n += 1
            continue
        if f.overlay == "levelup":
            down = false
            LevelUp.flow(f)
            continue
        var goal = ScreenPolicy.pick(f.sim)
        if goal == null:
            if down:
                f.release(0)
                down = false
        elif not down:
            if f.press(StickHand.BASE, 0) == "rally":
                down = true
                f.move(0, StickHand.knob_for(f, goal))
        else:
            f.move(0, StickHand.knob_for(f, goal))
            stats.stick_ticks += 1
        f.step()
        n += 1
    if down:
        f.release(0)

func test_all_stages():
    var f = BattleFlow.new(Content.field_stages(Content.load_all()), {}, settings, "")
    var line: Array = []
    for id in f.stage_order():
        f.new_run(id)
        f.sim.opts["seed"] = 3
        var stats := {"stick_ticks": 0}
        play(f, stats)
        var m: Dictionary = f.result_model()
        check(f.overlay == "result", "%s reaches its result with the stick" % id)
        check(stats.stick_ticks > 300 and int(f.sim.kills) > 0, "%s was fought with the stick (%d ticks, %d kills)" % [id, stats.stick_ticks, f.sim.kills])
        line.append("%s=%s/%s/%.1fs" % [id, m.outcome, m.reason, float(m.time)])
        print("C64_RUN stage=%s outcome=%s reason=%s time=%.2fs hp=%d/%d kills=%d team=%s" % [id, m.outcome, m.reason, m.time, m.hp, m.max_hp, f.sim.kills,
            ",".join(f.sim.heroes.map(func(h): return h.stats.id))])
    check(str(line[0]).contains("victory"), "1-1 is won with the stick")

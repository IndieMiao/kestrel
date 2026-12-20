extends SceneTree
# K02 headless acceptance tests: determinism, IN-01, IN-02, IN-03, COM-01, lock buffer,
# separation and tick conversion. Drives src/battle/ modules without any window.
const SquadSim = preload("res://src/battle/squad_sim.gd")
const RallyInput = preload("res://src/battle/rally_input.gd")
const Ground = preload("res://src/battle/ground.gd")
const EPS := 0.001
var failures := 0

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

# Default config with the lab spawner off and dummy mobs standing still.
func static_cfg() -> Dictionary:
    var c: Dictionary = SquadSim.load_config().duplicate(true)
    c.lab.mob_count = 0
    c.lab.mob_speed = 0
    return c

func hero(sim, id: String) -> Dictionary:
    for h in sim.heroes:
        if h.stats.id == id:
            return h
    return {}

func of(events: Array, type: String, hero_id := "") -> Array:
    return events.filter(func(e): return e.type == type and (hero_id == "" or e.get("hero", "") == hero_id))

func run(sim, n: int) -> Array:
    var out: Array = []
    for i in range(n):
        sim.step()
        out.append_array(sim.drain_events())
    return out

func _initialize():
    test_tick_conversion()
    test_determinism()
    test_render_independent()
    test_in01()
    test_in02()
    test_in03_follow()
    test_in03_pause()
    test_com01()
    test_forced_return_cancels()
    test_lock_buffer()
    test_tie_break()
    test_separation()
    print("K02_FOLLOW failures=", failures)
    quit(1 if failures else 0)

func test_tick_conversion():
    var s = SquadSim.new(static_cfg())
    check(s.ticks(0.25) == 15 and s.ticks(0.55) == 33 and s.ticks(0.001) == 1, "seconds -> ticks, at least 1")
    check(s is RefCounted and not (s is Node), "sim is a plain RefCounted")
    # Continuous melee attacks on one sturdy mob start exactly every cd ticks.
    s.mobs = [{"id": 1, "p": hero(s, "bruno").p + Vector2(0, -40), "hp": 99999.0}]
    var starts := of(run(s, 200), "attack_start", "bruno")
    var ok := starts.size() >= 5
    for i in range(1, starts.size()):
        ok = ok and starts[i].tick - starts[i - 1].tick == s.ticks(0.55)
    check(ok, "bruno attack cadence is 33 ticks")

func scripted(sim, input, n: int):
    var evs: Array = []
    for i in range(n):
        if i == 0:
            input.down(0, Vector2(360, 1000))
        elif i <= 50:
            input.move(0, Vector2(360 + 4 * i, 1000 - 14 * i))
        elif i <= 70:
            input.move(0, Vector2(560 - 20 * (i - 50), 300 + 30 * (i - 50)))
        elif i == 71:
            input.up(0)
        elif i == 300:
            input.down(3, Vector2(500, 600))
        elif i == 330:
            input.up(3, true)
        sim.step()
        evs.append_array(sim.drain_events())
    return evs

func test_determinism():
    var runs: Array = []
    for k in range(2):
        var s = SquadSim.new()
        runs.append({"sim": s, "events": scripted(s, RallyInput.new(s), 1200)})
    var a: Array = runs[0].events
    var b: Array = runs[1].events
    check(not of(a, "attack_hit").is_empty() and not of(a, "kill").is_empty(), "determinism run has combat")
    check(var_to_str(a) == var_to_str(b), "same input -> same event sequence")
    check(var_to_str(runs[0].sim.heroes) == var_to_str(runs[1].sim.heroes), "same input -> same hero state")

func test_render_independent():
    var fixed = SquadSim.new()
    var fixed_events := run(fixed, 900)
    var frames = SquadSim.new()
    var pattern := [1.0 / 30, 1.0 / 144, 1.0 / 90, 0.05, 1.0 / 60, 0.0, 1.0 / 240]
    var evs: Array = []
    var i := 0
    while frames.tick_count < 900:
        var left: float = float(900 - frames.tick_count) / 60.0
        frames.advance(minf(pattern[i % pattern.size()], left))
        evs.append_array(frames.drain_events())
        i += 1
    check(frames.tick_count == 900, "irregular frames accumulate to exact ticks")
    check(var_to_str(evs) == var_to_str(fixed_events), "frame rate does not change events")

func test_in01():
    var screen_y: Array = []
    for lift in [false, true]:
        var s = SquadSim.new(static_cfg())
        var input = RallyInput.new(s)
        input.set_lift_mode(lift)
        var start: Array = s.heroes.map(func(h): return h.p)
        check(input.down(0, Vector2(450, 720)), "IN-01 press accepted")
        var bounded := true
        for i in range(240):
            var prev: Vector2 = s.center
            s.step()
            bounded = bounded and s.center.distance_to(prev) <= s.cfg.anchor_speed / 60.0 + EPS
            if i == 0:
                check(s.center.distance_to(prev) > 8.0, "IN-01 rally moves on first tick without teleport")
        check(bounded, "IN-01 rally speed limited (lift=%s)" % lift)
        for k in range(3):
            check(s.heroes[k].p.distance_to(start[k]) > 100, "IN-01 hero %d feet moved" % k)
        check(s.center.is_equal_approx(s.goal), "IN-01 rally reached goal")
        screen_y.append(Ground.to_screen(s.cfg, s.center).y)
    check(absf(screen_y[0] - screen_y[1] - 96.0) < EPS, "IN-01 direct vs lift screen y differs by 96")

func test_in02():
    var s = SquadSim.new(static_cfg())
    var input = RallyInput.new(s)
    input.down(0, Vector2(360, 900))
    run(s, 20)
    var goal: Vector2 = s.goal
    check(not input.down(1, Vector2(100, 400)), "IN-02 second finger refused")
    input.move(1, Vector2(120, 420))
    input.up(1)
    check(input.pointer == 0 and s.goal == goal, "IN-02 second finger cannot take over")
    input.move(0, Vector2(300, 700))
    check(s.goal != goal, "IN-02 first finger still steers")
    run(s, 10)
    s.mobs = [{"id": 9, "p": s.center + Vector2(0, -110), "hp": 99999.0}]
    input.up(0, true)
    check(input.pointer == RallyInput.NONE and s.goal == s.center, "IN-02 cancel stops rally at center")
    var c: Vector2 = s.center
    var evs := run(s, 120)
    check(s.center == c and s.goal == c, "IN-02 no residual path after cancel")
    check(of(evs, "attack_hit").size() >= 3, "IN-02 attacks continue after cancel")

func test_in03_follow():
    var s = SquadSim.new(static_cfg())
    var input = RallyInput.new(s)
    var seen_start := false
    var seen_end := false
    var hysteresis := false
    var inside := true
    for i in range(1200):
        if i == 0:
            input.down(0, Vector2(360, 1000))
        elif i <= 90:
            input.move(0, Vector2(360, 1000 - 9 * i))
        elif i <= 110:
            input.move(0, Vector2(360 + 20 * (i - 90), 190 + 45 * (i - 90)))
        elif i <= 130:
            input.move(0, Vector2(760 - 40 * (i - 110), 1090))
            if i == 130:
                check(s.goal.x == s.cfg.center_margin, "IN-03 edge drag clamps goal to inset 130")
        elif i == 131:
            input.up(0)
        var before: Array = s.heroes.map(func(h): return h.p)
        s.step()
        for e in s.drain_events():
            var h := hero(s, e.get("hero", ""))
            if h.is_empty():
                continue
            var d: float = before[h.index].distance_to(s.center)
            if e.type == "return_start":
                seen_start = true
                check(d > s.cfg.leash, "IN-03 return starts only beyond 224")
            elif e.type == "return_end":
                seen_end = true
                check(d <= s.cfg.return_at, "IN-03 return ends only within 96")
        for h in s.heroes:
            var d: float = before[h.index].distance_to(s.center)
            if h.returning and d > s.cfg.return_at and d <= s.cfg.leash:
                hysteresis = true
            inside = inside and h.p.x >= s.cfg.edge_margin and h.p.x <= s.size.x - s.cfg.edge_margin \
                and h.p.y >= s.cfg.edge_margin and h.p.y <= s.size.y - s.cfg.edge_margin
    check(seen_start and seen_end, "IN-03 fast reversal enters and leaves forced return")
    check(hysteresis, "IN-03 two thresholds keep return between 96 and 224")
    check(inside, "IN-03 heroes stay inside map edge")
    for h in s.heroes:
        check(not h.returning and h.intent == "IDLE" and h.p.distance_to(s.slot_of(h)) < 1.0, "IN-03 empty field settles to slot %s" % h.stats.id)

func touch(lab, id: int, down: bool, pos: Vector2, cancel := false):
    var ev := InputEventScreenTouch.new()
    ev.index = id
    ev.pressed = down
    ev.position = pos
    ev.canceled = cancel
    lab._input(ev)

func drag(lab, id: int, pos: Vector2):
    var ev := InputEventScreenDrag.new()
    ev.index = id
    ev.position = pos
    lab._input(ev)

func frames(lab, n: int):
    for i in range(n):
        lab._physics_process(1.0 / 60)

func test_in03_pause():
    var lab = load("res://squad_lab.tscn").instantiate()
    root.add_child(lab)
    touch(lab, 0, true, Vector2(360, 600))
    frames(lab, 20)
    var finger_goal: Vector2 = lab.sim.goal
    check(lab.sim.center != finger_goal, "IN-03 pause setup: rally still travelling")
    touch(lab, 1, true, Vector2(600, 66))
    check(lab.paused and lab.pointer == RallyInput.NONE and lab.sim.goal == lab.sim.center, "IN-03 pause with second finger clears pointer")
    var c: Vector2 = lab.sim.center
    drag(lab, 0, Vector2(100, 300))
    touch(lab, 0, false, Vector2(100, 300))
    frames(lab, 30)
    check(lab.sim.center == c and lab.sim.goal == c, "IN-03 drag and lift while paused ignored")
    touch(lab, 1, false, Vector2(600, 66))
    touch(lab, 2, true, Vector2(600, 66))
    check(not lab.paused, "IN-03 resume")
    frames(lab, 60)
    check(lab.sim.center == c, "IN-03 resume does not jump to old fingertip")
    touch(lab, 2, false, Vector2(600, 66))
    touch(lab, 3, true, Vector2(500, 900))
    frames(lab, 5)
    check(lab.sim.center != c, "IN-03 new press moves again")
    lab.free()

func test_com01():
    var s = SquadSim.new(static_cfg())
    var r: float = s.cfg.radius
    var mob := {"id": 4, "p": s.center + Vector2(-(r + 20), 0), "hp": 99999.0}
    s.mobs = [mob]
    var penny := hero(s, "penny")
    check(penny.p.distance_to(mob.p) <= penny.stats.range, "COM-01 setup: penny range reaches R+20")
    var evs := run(s, 120)
    check(of(evs, "target").is_empty() and of(evs, "attack_start").is_empty(), "COM-01 no attack on R+20 while unlocked")
    s.set_goal(s.center + Vector2(-60, 0))
    var first_lock := -1
    for i in range(120):
        s.step()
        for e in s.drain_events():
            if e.type == "target" and first_lock < 0:
                first_lock = e.tick
                check(mob.p.distance_to(s.center) <= r + EPS, "COM-01 lock only inside R")
    check(first_lock > 0, "COM-01 engages after moving in")
    check(not of(run(s, 60), "attack_hit", "penny").is_empty(), "COM-01 penny hits after engaging")

func test_forced_return_cancels():
    var s = SquadSim.new(static_cfg())
    s.mobs = [{"id": 2, "p": s.center + Vector2(-60, -40), "hp": 99999.0}]
    var started := false
    for i in range(120):
        s.step()
        if not of(s.drain_events(), "attack_start", "penny").is_empty():
            started = true
            break
    check(started, "forced return setup: penny winds up")
    var penny := hero(s, "penny")
    penny.p = s.center + Vector2(-250, -150)
    s.mobs.append({"id": 3, "p": s.center + Vector2(-100, -100), "hp": 99999.0})
    var evs: Array = []
    var new_attack := false
    for i in range(60):
        s.step()
        var tick_evs: Array = s.drain_events()
        evs.append_array(tick_evs)
        if penny.returning and (penny.target != -1 or not of(tick_evs, "attack_start", "penny").is_empty()):
            new_attack = true
    check(of(evs, "return_start", "penny").size() == 1, "forced return triggers")
    check(of(evs, "attack_cancel", "penny").size() == 1, "forced return cancels windup")
    check(not new_attack, "COM-01 no new lock or attack while forced return")
    var first_hit := of(evs, "attack_hit", "penny")
    var end := of(evs, "return_end", "penny")
    check(not end.is_empty() and (first_hit.is_empty() or first_hit[0].tick > end[0].tick), "cancelled hit never lands; hits resume after return")

func test_lock_buffer():
    var s = SquadSim.new(static_cfg())
    var r: float = s.cfg.radius
    var mob := {"id": 6, "p": s.center + Vector2(0, -100), "hp": 99999.0}
    s.mobs = [mob]
    run(s, 5)
    var nick := hero(s, "nick")
    check(nick.target == 6, "lock setup: nick targets mob")
    mob.p = s.center + Vector2(0, -(r + 10))
    var lost := -1
    var start: int = s.tick_count
    for i in range(30):
        s.step()
        for e in of(s.drain_events(), "target_lost", "nick"):
            if lost < 0:
                lost = e.tick - start
                check(e.reason == "buffer", "lock buffer reason")
    check(lost == s.ticks(s.cfg.lock_grace_sec) + 1, "lock held 0.25 s in R..R+16, then dropped (got %d)" % lost)
    check(nick.target == -1, "no reselect outside R")
    mob.p = s.center + Vector2(0, -(r - 10))
    run(s, 2)
    check(nick.target == 6, "relock inside R")
    mob.p = s.center + Vector2(0, -(r + 20))
    var evs := run(s, 1)
    var l := of(evs, "target_lost", "nick")
    check(l.size() == 1 and l[0].reason == "range", "beyond R+16 drops immediately")
    s.mobs[0].p = s.center + Vector2(0, -100)
    run(s, 1)
    s.mobs[0].hp = 0
    var dead := of(run(s, 2), "target_lost", "nick")
    check(dead.size() == 1 and dead[0].reason == "dead", "dead target dropped")

func test_tie_break():
    var s = SquadSim.new(static_cfg())
    var b := hero(s, "bruno")
    s.mobs = [{"id": 5, "p": b.p + Vector2(30, 0), "hp": 999.0}, {"id": 3, "p": b.p + Vector2(-30, 0), "hp": 999.0}]
    var t := of(run(s, 1), "target", "bruno")
    check(t.size() == 1 and t[0].target == 3, "equal distance -> lower stable id")

func test_separation():
    var s = SquadSim.new(static_cfg())
    var a: Dictionary = s.heroes[0]
    var b: Dictionary = s.heroes[1]
    var far: Dictionary = s.heroes[2]
    far.p = Vector2(600, 300)
    a.p = Vector2(300, 600)
    b.p = Vector2(310, 600)
    s.apply_separation()
    check(a.p.is_equal_approx(Vector2(296, 600)) and b.p.is_equal_approx(Vector2(314, 600)), "separation: split, capped 4 per step")
    for i in range(10):
        s.apply_separation()
    check(a.p.distance_to(b.p) >= s.cfg.separation_radius - EPS, "separation: reaches 34")
    a.p = Vector2(300, 600)
    b.p = Vector2(310, 600)
    b.returning = true
    s.apply_separation()
    check(b.p == Vector2(310, 600) and a.p.is_equal_approx(Vector2(296, 600)), "separation: returning hero not pushed")
    b.returning = false
    a.p = Vector2(200, 200)
    b.p = Vector2(200, 200)
    s.apply_separation()
    check(a.p.distance_to(b.p) > 7.9, "separation: coincident heroes split")
    a.p = Vector2(28, 600)
    b.p = Vector2(40, 600)
    s.apply_separation()
    check(a.p.x >= s.cfg.edge_margin and b.p.x > 40, "separation: edge clamp by foot point")

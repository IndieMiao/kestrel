extends SceneTree
# K03b end-to-end: loads the main battle scene, plays 1-1 from the opening to the result
# with synthetic touches only (finger 0 steers, finger 1 taps HUD buttons), picks the
# wave 2 option on the panel, then taps "重试" and plays a second run without input.
# The view draws on real frames in between, so draw code runs too.
#   godot --headless --path game --script res://tests/k03b_autoplay.gd
# Screenshots (needs a display, not --headless; e.g. xvfb-run):
#   godot --path game --script res://tests/k03b_autoplay.gd -- --shots /tmp/k03b
const RallyInput = preload("res://src/battle/rally_input.gd")
const Ground = preload("res://src/battle/ground.gd")
const MAX_TICKS := 6000
var failures := 0
var view
var flow
var finger_down := false
var shots_dir := ""
var shot_ticks := {}

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    var args := OS.get_cmdline_user_args()
    var i := args.find("--shots")
    if i >= 0 and i + 1 < args.size():
        shots_dir = args[i + 1]
        DirAccess.make_dir_recursive_absolute(shots_dir)
    run.call_deferred()

func run():
    var main: String = ProjectSettings.get_setting("application/run/main_scene")
    check(main == "res://scenes/battle.tscn", "main scene is the 1-1 battle")
    view = load(main).instantiate()
    view.manual = true
    root.add_child(view)
    flow = view.flow
    check(flow != null and flow.sim.stage.id == "pine_01" and flow.overlay == "", "opens straight into 1-1")
    await process_frame
    # Run 1: scripted finger.
    var stats := {"choice": "", "next_wave": 0, "presses": 0, "blocked_in_choice": 0}
    var r1: Dictionary = await play(true, stats)
    check(r1.outcome != "", "run 1 reaches a result")
    check(flow.overlay == "result" and flow.input.pointer == RallyInput.NONE, "result overlay open, finger dropped")
    check(stats.choice == "regroup", "wave 2 choice picked on the panel")
    check(stats.blocked_in_choice == 1 and flow.sim.choice == "regroup", "choice panel swallowed a field press")
    check(stats.next_wave > 0, "next wave button used")
    var m1: Dictionary = flow.result_model()
    check(m1.gold == flow.sim.gold() and m1.gold > 0, "reward preview shows the ledger gold")
    if m1.outcome == "victory":
        check(m1.gold == 164 and m1.xp == 20 and m1.first_clear_name == "双翼徽记", "1-1 victory preview: 164 gold, 20 xp, first clear badge")
    print("K03B_RUN scripted outcome=%s reason=%s time=%.2fs hp=%d/%d kills=%d/%d gold=%d xp=%d first=%s presses=%d next_wave=%d draws=%d" % [
        m1.outcome, m1.reason, m1.time, m1.hp, m1.max_hp, m1.kills, m1.total, m1.gold, m1.xp,
        m1.first_clear_name, stats.presses, stats.next_wave, view.draw_count])
    await shot("result_1")
    # Field press on the result is swallowed; "重试" starts a fresh run.
    check(view.press(Vector2(360, 1000), 0) == "blocked", "result panel blocks field presses")
    check(tap(flow.ui.layout.result_retry) == "retry", "retry button")
    check(flow.runs == 2 and flow.overlay == "" and flow.sim.tick_count == 0 and flow.sim.team_hp == flow.sim.max_hp,
        "retry restarts 1-1 cleanly")
    check(view.fx.items.is_empty(), "retry clears effects")
    # Run 2: no finger at all (stand still), still has to pick on the wave 2 panel.
    var stats2 := {"choice": "", "next_wave": 0, "presses": 0, "blocked_in_choice": 0}
    var r2: Dictionary = await play(false, stats2)
    var m2: Dictionary = flow.result_model()
    check(r2.outcome != "" and flow.overlay == "result", "run 2 reaches a result")
    check(m2.first_clear_name == "" or m1.outcome != "victory", "first clear reward only once per session")
    print("K03B_RUN still outcome=%s reason=%s time=%.2fs hp=%d/%d kills=%d/%d gold=%d xp=%d first=%s" % [
        m2.outcome, m2.reason, m2.time, m2.hp, m2.max_hp, m2.kills, m2.total, m2.gold, m2.xp, m2.first_clear_name])
    check(view.draw_count > 0, "view drew frames (%d)" % view.draw_count)
    check(view.layer_log.size() == view.LAYERS.size(), "all layers drawn")
    view.free()
    print("K03B_AUTOPLAY failures=", failures)
    quit(1 if failures else 0)

# ---- synthetic input through the view ----

func touch(id: int, down: bool, pos: Vector2, cancel := false):
    var ev := InputEventScreenTouch.new()
    ev.index = id
    ev.pressed = down
    ev.position = pos
    ev.canceled = cancel
    view._input(ev)

func drag(id: int, pos: Vector2):
    var ev := InputEventScreenDrag.new()
    ev.index = id
    ev.position = pos
    view._input(ev)

# Taps the middle of a layout rect with finger 1 and returns what the flow did with it.
func tap(r: Array) -> String:
    var p := Vector2(r[0] + r[2] * 0.5, r[1] + r[3] * 0.5)
    var what: String = view.press(p, 1)
    touch(1, false, p)
    return what

func screen_for(goal: Vector2) -> Vector2:
    var lift: float = flow.input.lift()
    return Ground.to_screen(flow.sim.cfg, goal) + Vector2(0, lift)

func play(steer: bool, stats: Dictionary) -> Dictionary:
    var n := 0
    finger_down = false
    while flow.overlay != "result" and n < MAX_TICKS:
        if flow.overlay == "choice":
            if finger_down:
                touch(0, false, Vector2.ZERO)
                finger_down = false
            if stats.blocked_in_choice == 0:
                var before: int = flow.sim.tick_count
                if view.press(Vector2(360, 1000), 0) == "blocked":
                    stats.blocked_in_choice += 1
                view.tick(1.0 / 60)
                check(flow.sim.tick_count == before and flow.input.pointer == RallyInput.NONE, "choice panel holds the sim")
                await shot("choice")
            var what := tap(flow.ui.layout.choice_cards.regroup)
            if what.begins_with("choice:"):
                stats.choice = what.substr(7)
        elif steer:
            if flow.sim.can_call_next_wave() and tap(flow.ui.layout.next_wave) == "next_wave":
                stats.next_wave += 1
            var goal = policy(flow.sim)
            if goal == null:
                if finger_down:
                    touch(0, false, screen_for(flow.sim.center))
                    finger_down = false
            elif not finger_down:
                # Put the finger down on the rally point, then drag toward the goal.
                if view.press(screen_for(flow.sim.center), 0) == "rally":
                    finger_down = true
                    stats.presses += 1
                    drag(0, screen_for(goal))
            else:
                drag(0, screen_for(goal))
        view.tick(1.0 / 60)
        n += 1
        if n % 20 == 0:
            await process_frame
        if shots_dir != "" and n in [200, 700, 1300, 2000]:
            await shot("tick_%d" % n)
            if n == 200 and flow.runs == 1:
                # Pause panel picture; pausing does not change the sim, so the run is unchanged.
                tap(flow.ui.layout.pause)
                await shot("pause")
                tap(flow.ui.layout.panel_buttons.resume)
                finger_down = false
    if finger_down:
        touch(0, false, Vector2.ZERO)
        finger_down = false
    return flow.sim.result()

func shot(name: String):
    if shots_dir == "" or DisplayServer.get_name() == "headless":
        return
    await RenderingServer.frame_post_draw
    var img: Image = root.get_texture().get_image()
    var path := "%s/%02d_%s_run%d.png" % [shots_dir, shot_ticks.size(), name, flow.runs]
    shot_ticks[path] = true
    img.save_png(path)
    print("SHOT ", path)

# Scripted player (same idea as tests/k03_runs.gd): dodge red telegraphs, light the barrel
# under a crowd, approach guards from behind, otherwise walk at the nearest enemy.
# Returns a ground goal, or null to lift the finger.
func policy(s):
    var push := Vector2.ZERO
    for w in s.warnings():
        for h in s.heroes:
            if w.shape == "circle" and h.p.distance_to(w.center) <= w.radius + 20:
                push += (h.p - w.center).normalized() if h.p != w.center else Vector2.DOWN
            elif w.shape == "line":
                var q: Vector2 = Geometry2D.get_closest_point_to_segment(h.p, w.from, w.to)
                if h.p.distance_to(q) <= w.half_width + 20:
                    push += (h.p - q).normalized() if h.p != q else Vector2(-w.dir.y, w.dir.x)
    if push != Vector2.ZERO:
        return s.center + push.normalized() * 150
    if s.mobs.is_empty():
        return null
    for b in s.barrels:
        if b.lit:
            continue
        var k := 0
        for m in s.mobs:
            if m.p.distance_to(b.p) <= float(s.bcfg.barrel.radius) * 0.8:
                k += 1
        if k >= 3:
            return b.p + Vector2(0, 60)
    var best = null
    var bd := INF
    for m in s.mobs:
        var d: float = m.p.distance_to(s.center)
        if d < bd:
            best = m
            bd = d
    if best.shield and best.broken == 0:
        return best.p - best.facing * 90
    return best.p + (s.center - best.p).normalized() * 70

extends SceneTree
# K03b end-to-end: loads the main battle scene, plays 1-1 from the opening to the result
# with synthetic touches only (finger 0 steers, finger 1 taps HUD buttons), picks the
# wave 2 option on the panel, then taps "重试" and plays a second run without input.
# K05a: after that 1-1 victory taps "下一关", plays 1-2 (pine_02) with the same finger to
# its result, taps "重试" and plays 1-2 again without input (standing still loses there).
# K05b: from that defeat taps "选关", checks the map (1-1, 1-2 won, 1-3 open), starts 1-3
# from the map, plays it with the finger (rivets broken during the boss trial) to a win
# with its stars, retries it standing still (0 stars, best kept) and checks the map again.
# The view draws on real frames in between, so draw code runs too.
#   godot --headless --path game --script res://tests/k03b_autoplay.gd
# Screenshots (needs a display, not --headless; e.g. xvfb-run):
#   godot --path game --script res://tests/k03b_autoplay.gd -- --shots /tmp/k03b
const RallyInput = preload("res://src/battle/rally_input.gd")
const Ground = preload("res://src/battle/ground.gd")
const Campaign = preload("res://src/meta/campaign.gd")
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
    view.save_dir = ""   # K06a: in-memory profile, never the player's save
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
    check(view.press(Vector2(360, 860), 0) == "blocked", "result panel blocks field presses")
    check(flow.result_buttons().has("next") == (m1.outcome == "victory"), "next stage offered after the 1-1 win")
    check(tap_rect(flow.result_buttons().retry) == "retry", "retry button")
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
    # K05a: 1-1 cleared -> "下一关" opens 1-2.
    check(m2.outcome == "victory" and m2.next == "pine_02", "1-1 win offers 1-2")
    await shot("result_2")
    check(tap_rect(flow.result_buttons().next) == "next", "next stage button")
    check(flow.sim.stage.id == "pine_02" and flow.overlay == "" and flow.sim.tick_count == 0 and flow.runs == 3,
        "next stage starts 1-2 cleanly")
    var stats3 := {"choice": "", "next_wave": 0, "presses": 0, "blocked_in_choice": 0}
    var r3: Dictionary = await play(true, stats3)
    var m3: Dictionary = flow.result_model()
    check(r3.outcome == "victory" and flow.overlay == "result", "scripted finger clears 1-2")
    check(m3.stage_label == "1-2 突破盾墙" and m3.total == 28, "1-2 result names the stage and counts 28 enemies")
    check(m3.first_clear_name == "延时引信" and m3.gold == 28 * 2 + 4 * 15 + 50 and m3.xp == 20, "1-2 victory preview")
    check(m3.next == "pine_03" and flow.result_buttons().has("next"), "1-2 win offers 1-3")
    print("K05A_RUN scripted stage=%s outcome=%s reason=%s time=%.2fs hp=%d/%d kills=%d/%d gold=%d xp=%d first=%s presses=%d next_wave=%d" % [
        m3.stage, m3.outcome, m3.reason, m3.time, m3.hp, m3.max_hp, m3.kills, m3.total, m3.gold, m3.xp,
        m3.first_clear_name, stats3.presses, stats3.next_wave])
    await shot("result_3")
    check(tap_rect(flow.result_buttons().retry) == "retry" and flow.sim.stage.id == "pine_02" and flow.runs == 4,
        "retry replays 1-2")
    var stats4 := {"choice": "", "next_wave": 0, "presses": 0, "blocked_in_choice": 0}
    var r4: Dictionary = await play(false, stats4)
    var m4: Dictionary = flow.result_model()
    check(r4.outcome == "defeat" and m4.hint != "" and m4.worst_unit == "archer", "standing still loses 1-2 to the archers")
    check(not flow.result_buttons().has("next") and m4.first_clear_name == "", "defeat: retry only, no first clear")
    print("K05A_RUN still stage=%s outcome=%s reason=%s time=%.2fs hp=%d/%d kills=%d/%d gold=%d worst=%s %d hint=%s" % [
        m4.stage, m4.outcome, m4.reason, m4.time, m4.hp, m4.max_hp, m4.kills, m4.total, m4.gold, m4.worst_unit,
        m4.worst_damage, m4.hint])
    await shot("result_4")
    check(m4.stars == {"clear": false, "hp": false, "time": false} and m4.best.clear, "1-2 defeat: 0 stars, best kept")
    # K05b: "选关" -> campaign map -> 1-3.
    check(tap_rect(flow.result_buttons().map) == "map" and flow.overlay == "map", "map button opens the stage select")
    await shot("map_1")
    var nodes: Array = flow.map_model()
    check(nodes.map(func(n): return n.id) == ["pine_01", "pine_02", "pine_03"], "map lists 1-1, 1-2, 1-3")
    check(nodes[0].cleared and nodes[1].cleared and nodes[2].unlocked and not nodes[2].cleared, "1-1 and 1-2 won, 1-3 open")
    check(tap_rect(nodes[2].rect) == "stage:pine_03" and flow.sim.stage.id == "pine_03" and flow.overlay == ""
        and flow.runs == 5, "map starts 1-3")
    var stats5 := {"choice": "", "next_wave": 0, "presses": 0, "blocked_in_choice": 0, "trials": 0, "broken": 0}
    var r5: Dictionary = await play(true, stats5)
    var m5: Dictionary = flow.result_model()
    check(r5.outcome == "victory" and m5.stage_label == "1-3 攻陷松林要塞" and m5.reason_text == "要塞攻陷", "scripted finger clears 1-3")
    check(m5.total == 25 and m5.gold == 25 * 2 + 4 * 15 + 50 and m5.xp == 20 and m5.first_clear_name == "感应线圈", "1-3 victory preview")
    check(stats5.trials >= 1 and stats5.broken == stats5.trials, "rivet trial met and broken")
    check(m5.stars.clear and m5.best_count == Campaign.count(m5.stars), "1-3 stars judged on the result")
    check(m5.next == "" and flow.result_buttons().has("map") and not flow.result_buttons().has("next"), "1-3 is the last stage")
    print("K05B_RUN scripted stage=%s outcome=%s reason=%s time=%.2fs hp=%d/%d kills=%d/%d gold=%d xp=%d first=%s stars=%d%d%d trials=%d broken=%d" % [
        m5.stage, m5.outcome, m5.reason, m5.time, m5.hp, m5.max_hp, m5.kills, m5.total, m5.gold, m5.xp,
        m5.first_clear_name, int(m5.stars.clear), int(m5.stars.hp), int(m5.stars.time), stats5.trials, stats5.broken])
    await shot("result_5")
    check(tap_rect(flow.result_buttons().retry) == "retry" and flow.sim.stage.id == "pine_03" and flow.runs == 6, "retry replays 1-3")
    var stats6 := {"choice": "", "next_wave": 0, "presses": 0, "blocked_in_choice": 0, "trials": 0, "broken": 0}
    var r6: Dictionary = await play(false, stats6)
    var m6: Dictionary = flow.result_model()
    check(r6.outcome == "defeat" and Campaign.count(m6.stars) == 0, "standing still loses 1-3 with 0 stars")
    check(m6.best == m5.best and m6.best_count == m5.best_count, "1-3 best stars kept after the defeat")
    print("K05B_RUN still stage=%s outcome=%s reason=%s time=%.2fs hp=%d/%d kills=%d/%d stars=%d best=%d" % [
        m6.stage, m6.outcome, m6.reason, m6.time, m6.hp, m6.max_hp, m6.kills, m6.total, Campaign.count(m6.stars), m6.best_count])
    await shot("result_6")
    check(tap_rect(flow.result_buttons().map) == "map", "map from the 1-3 defeat")
    check(flow.map_model()[2].cleared and flow.map_model()[2].count == m5.best_count, "map shows the 1-3 best stars")
    await shot("map_2")
    check(tap_rect(flow.map_model()[0].rect) == "stage:pine_01" and flow.sim.stage.id == "pine_01" and flow.overlay == ""
        and flow.sim.team_hp == flow.sim.max_hp and flow.runs == 7, "map can replay 1-1")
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
    return tap_rect(Rect2(r[0], r[1], r[2], r[3]))

func tap_rect(r: Rect2) -> String:
    var p := r.get_center()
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
        if stats.has("trials"):
            # Trials seen, and stuns that just started (a stun only follows broken rivets).
            for m in flow.sim.mobs:
                if m.trial != null and not stats.has("seen_" + m.trial.id):
                    stats["seen_" + m.trial.id] = true
                    stats.trials += 1
                if m.trial != null and m.trial.rivets[0].broken != m.trial.rivets[1].broken and not stats.has("shot_" + m.trial.id):
                    stats["shot_" + m.trial.id] = true
                    await shot("boss_trial")
                var u: Dictionary = flow.sim.bcfg.units[m.unit]
                if u.has("trial") and m.stun == flow.sim.ticks(u.trial.stun_sec):
                    stats.broken += 1
                    await shot("boss_stun")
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

# Scripted player (same idea as tests/k03_runs.gd): break boss rivets during a trial (K05b),
# dodge red telegraphs, light the barrel
# under a crowd, approach guards from behind, otherwise walk at the nearest enemy.
# Returns a ground goal, or null to lift the finger.
func policy(s):
    # K05b: during a rivet trial walk the rally point onto the nearest unbroken rivet.
    for m in s.mobs:
        if m.trial == null or m.trial.fail != null:
            continue
        var goal = null
        for r in m.trial.rivets:
            if not r.broken and (goal == null or r.p.distance_to(s.center) < goal.distance_to(s.center)):
                goal = r.p
        if goal != null:
            return goal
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

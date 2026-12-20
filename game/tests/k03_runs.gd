extends SceneTree
# K03 scripted 1-1 runs: "原地不动" (no input at all) and "主动走位" (a scripted finger
# that walks into enemies, dodges red telegraphs, flanks guards, uses the barrel and calls
# the next wave). Both pick "regroup" at the wave 2 choice. Prints outcome, time and
# remaining HP for STATUS.md; numbers are reported as they are, not tuned to a target.
#   godot --headless --path game --script res://tests/k03_runs.gd
const BattleSim = preload("res://src/battle/battle_sim.gd")
const CHOICE := "regroup"
const MAX_TICKS := 6000
var failures := 0

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    var still := play("still", func(_s): pass)
    var active := play("active", active_policy)
    # Same finger without the "下一波" button, to separate movement from wave calls.
    var no_call := play("active_no_call", func(x): active_policy(x, false))
    check([no_call.ticks, no_call.hp, no_call.gold, no_call.xp] == [3300, 300, 164, 20], "1-1 no-call run unchanged (55.00s 300/300)")
    # Same build and input -> same result.
    check(play("still", func(_s): pass, false) == still, "still run is deterministic")
    check(play("active", active_policy, false) == active, "active run is deterministic")
    check(still.outcome != "" and active.outcome != "", "both runs reach an outcome")
    # K05a regression lock: 1-2 work must not move the recorded 1-1 numbers (K03a/K03b).
    check([still.ticks, still.hp, still.gold, still.xp] == [3976, 266, 164, 20], "1-1 still run unchanged (66.27s 266/300)")
    check([active.ticks, active.hp, active.gold, active.xp] == [1182, 284, 164, 20], "1-1 active run unchanged (19.70s 284/300)")
    print("K03_RUNS failures=", failures)
    quit(1 if failures else 0)

func play(name: String, policy: Callable, report := true) -> Dictionary:
    var s = BattleSim.new()
    var stats := {"dodged": 0, "hits": 0, "barrel": 0, "breaks": 0, "sparks": 0, "bombs": 0, "returns": 0, "taken": 0}
    while s.outcome == "" and s.tick_count < MAX_TICKS:
        if s.choice_pending:
            s.choose(CHOICE)
        policy.call(s)
        s.step()
        for e in s.drain_events():
            match e.type:
                "enemy_miss": stats.dodged += 1
                "team_damage":
                    stats.hits += 1
                    stats.taken += int(e.damage)
                "barrel_lit": stats.barrel += 1
                "sunder": stats.breaks += 1
                "spark": stats.sparks += 1
                "bomb_set": stats.bombs += 1
                "return_start": stats.returns += 1
    var r: Dictionary = s.result()
    r.merge(stats)
    if report:
        print("K03_RUN %s outcome=%s reason=%s time=%.2fs hp=%d/%d kills=%d/27 waves=%d gold=%d xp=%d taken=%d enemy_hits=%d dodged=%d barrel=%d breaks=%d sparks=%d bombs=%d returns=%d" % [
            name, r.outcome, r.reason, r.time, r.hp, s.max_hp, r.kills, r.waves_cleared, r.gold, r.xp,
            r.taken, r.hits, r.dodged, r.barrel, r.breaks, r.sparks, r.bombs, r.returns])
    return r

# Scripted finger: one decision per tick from the visible state (positions, telegraphs).
func active_policy(s, call_waves := true):
    if call_waves and s.can_call_next_wave():
        s.call_next_wave()
    # 1. Dodge: any hero foot inside (or near) a red telegraph -> push the rally point away.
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
        s.set_goal(s.center + push.normalized() * 150)
        return
    if s.mobs.is_empty():
        s.release()
        return
    # 2. Barrel: walk onto an unlit barrel when three or more enemies stand in its blast.
    for b in s.barrels:
        if b.lit:
            continue
        var n := 0
        for m in s.mobs:
            if m.p.distance_to(b.p) <= float(s.bcfg.barrel.radius) * 0.8:
                n += 1
        if n >= 3:
            s.set_goal(b.p + Vector2(0, 60))
            return
    # 3. Nearest enemy to the rally point; guards are approached from behind their shield.
    var best = null
    var bd := INF
    for m in s.mobs:
        var d: float = m.p.distance_to(s.center)
        if d < bd:
            best = m
            bd = d
    var aim: Vector2
    if best.shield and best.broken == 0:
        aim = best.p - best.facing * 90
    else:
        aim = best.p + (s.center - best.p).normalized() * 70
    s.set_goal(aim)

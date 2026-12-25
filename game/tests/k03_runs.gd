extends SceneTree
# K03 scripted 1-1 runs: "原地不动" (no input at all) and "主动走位" (a scripted finger
# that walks into enemies, dodges red telegraphs, flanks guards, uses the barrel and calls
# the next wave). Both pick "regroup" at the wave 2 choice. Prints outcome, time and
# remaining HP for STATUS.md; numbers are reported as they are, not tuned to a target.
#   godot --headless --path game --script res://tests/k03_runs.gd
const WaveContent = preload("res://tests/lib/wave_content.gd")  # KES-C-30: old timed-wave stages
const BattleSim = preload("res://src/battle/battle_sim.gd")
const Finger = preload("res://tests/lib/scripted_finger.gd")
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
    # KES-C-101 re-recorded (docs/plans/C-101.md): the heroes fight with their class attacks and
    # first skills, Penny and Nick have SSR HP (105 / 100, 365 in all), the run XP is each hero's
    # (1-1 replay: 40); the lead skill and the assists that broke shields and set bombs are gone.
    check([no_call.ticks, no_call.hp, no_call.gold, no_call.xp] == [3463, 365, 164, 40], "1-1 no-call run unchanged (57.72s 365/365) %s" % [[no_call.ticks, no_call.hp, no_call.gold, no_call.xp]])
    # Same build and input -> same result.
    check(play("still", func(_s): pass, false) == still, "still run is deterministic")
    check(play("active", active_policy, false) == active, "active run is deterministic")
    check(still.outcome != "" and active.outcome != "", "both runs reach an outcome")
    # K05a regression lock: 1-2 work must not move the recorded 1-1 numbers (K03a/K03b).
    check([still.ticks, still.hp, still.gold, still.xp] == [4065, 329, 164, 40], "1-1 still run unchanged (67.75s 329/365) %s" % [[still.ticks, still.hp, still.gold, still.xp]])
    check([active.ticks, active.hp, active.gold, active.xp] == [1549, 361, 164, 40], "1-1 active run unchanged (25.82s 361/365) %s" % [[active.ticks, active.hp, active.gold, active.xp]])
    print("K03_RUNS failures=", failures)
    quit(1 if failures else 0)

func play(name: String, policy: Callable, report := true) -> Dictionary:
    var s = BattleSim.new(WaveContent.load_all())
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

# Scripted finger shared with the K04 regressions (tests/lib/scripted_finger.gd).
func active_policy(s, call_waves := true):
    Finger.active(s, call_waves)

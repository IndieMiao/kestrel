extends SceneTree
# Reverse fast-drag regression. Plays tests/replays/reverse_drag.json through RallyInput
# and the squad simulation (lab scenario, mobs on), checks movement invariants and
# compares every event signature with the recorded expectation.
#
# Re-record after an intended behaviour change (review the diff of the JSON file):
#   godot --headless --path game --script res://tests/k02_replay.gd -- --record
const SquadSim = preload("res://src/battle/squad_sim.gd")
const RallyInput = preload("res://src/battle/rally_input.gd")
const Replay = preload("res://src/battle/replay.gd")
const PATH := "res://tests/replays/reverse_drag.json"
const TOTAL_TICKS := 720
const EPS := 0.001
var failures := 0

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    if "--record" in OS.get_cmdline_user_args():
        record()
    else:
        verify()
    print("K02_REPLAY failures=", failures)
    quit(1 if failures else 0)

# Scripted 60 Hz finger path: fast drag up into the spawn area and hold while the squad
# engages, then a sharp reversal to the bottom held long enough that heroes still
# fighting up top fall beyond the leash, a side flick into the right edge and back
# across to the left edge, then let go.
func finger(i: int) -> Array:
    if i == 0:
        return ["down", Vector2(360, 1040)]
    if i <= 48:
        return ["move", Vector2(360 + 3 * i, 1040 - 16 * i)]
    if i < 150:
        return []
    if i <= 162:
        return ["move", Vector2(504 - 6 * (i - 150), 272 + 65 * (i - 150))]
    if i < 270:
        return []
    if i <= 282:
        return ["move", Vector2(432 + 30 * (i - 270), 1052 - 10 * (i - 270))]
    if i <= 300:
        return ["move", Vector2(792 - 45 * (i - 282), 932 + 5 * (i - 282))]
    if i == 330:
        return ["up", Vector2.ZERO]
    return []

func record():
    var sim = SquadSim.new()
    var input = RallyInput.new(sim)
    input.recording = true
    input.set_lift_mode(true)
    for i in range(TOTAL_TICKS):
        var f := finger(i)
        if not f.is_empty():
            match f[0]:
                "down":
                    input.down(0, f[1])
                "move":
                    input.move(0, f[1])
                "up":
                    input.up(0)
        sim.step()
    var data := Replay.make("reverse_drag", input.record_log, TOTAL_TICKS)
    # Expectation comes from playing the saved log back, so recording == replaying.
    data.expect_events = Replay.signatures(Replay.play(JSON.parse_string(JSON.stringify(data))).events)
    var err := Replay.save(ProjectSettings.globalize_path(PATH), data)
    check(err == OK, "write " + PATH)
    print("REPLAY recorded inputs=", data.inputs.size(), " events=", data.expect_events.size())

func verify():
    var data := Replay.load_file(PATH)
    check(not data.is_empty() and int(data.schema) == Replay.SCHEMA, "load " + PATH)
    if data.is_empty():
        return
    var state := {"center": null, "heroes": [], "teleport": false, "outside": false,
        "returns": 0, "max_off": 0.0}
    var probe := SquadSim.new()
    var c: Dictionary = probe.cfg
    var on_tick := func(sim, evs: Array):
        if state.center != null and sim.center.distance_to(state.center) > c.anchor_speed / 60.0 + EPS:
            state.teleport = true
        for h in sim.heroes:
            if state.heroes.size() > h.index:
                var cap: float = h.stats.speed * c.return_multiplier / 60.0 + c.separation_max_step + EPS
                if h.p.distance_to(state.heroes[h.index]) > cap:
                    state.teleport = true
            if h.p.x < c.edge_margin or h.p.y < c.edge_margin or h.p.x > sim.size.x - c.edge_margin or h.p.y > sim.size.y - c.edge_margin:
                state.outside = true
            state.max_off = maxf(state.max_off, h.p.distance_to(sim.center))
        state.center = sim.center
        state.heroes = sim.heroes.map(func(h): return h.p)
        for e in evs:
            if e.type == "return_start":
                state.returns += 1
    var result := Replay.play(data, {}, on_tick)
    var sim = result.sim
    check(sim.tick_count == int(data.ticks), "replay ran all ticks")
    check(not state.teleport, "no teleport: rally and hero steps within speed limits")
    check(not state.outside, "heroes stay inside map edge")
    check(state.returns >= 1, "reverse drag triggers forced return (got %d)" % state.returns)
    check(state.max_off < c.leash + 120, "heroes never run off far beyond the leash (max %.1f)" % state.max_off)
    check(result.input.pointer == RallyInput.NONE and sim.goal == sim.center, "released at end")
    var got := Replay.signatures(result.events)
    var want := Replay.normalise(data.expect_events)
    check(got.size() == want.size(), "event count %d == %d" % [got.size(), want.size()])
    for i in range(mini(got.size(), want.size())):
        if got[i] != want[i]:
            check(false, "first event mismatch at #%d: got %s want %s" % [i, got[i], want[i]])
            break
    print("REPLAY reverse_drag ticks=", sim.tick_count, " events=", got.size(), " returns=", state.returns, " kills=", sim.kills)

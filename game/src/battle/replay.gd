extends RefCounted
# Input replays for the squad simulation. A replay is the RallyInput log (screen-space
# touch commands stamped with the sim tick they were applied at) plus the number of
# ticks to run and, for regression files, the expected event signatures.
const SquadSim = preload("res://src/battle/squad_sim.gd")
const RallyInput = preload("res://src/battle/rally_input.gd")
const SCHEMA := 1

static func make(name: String, inputs: Array, total_ticks: int, expect_events: Array = []) -> Dictionary:
    return {"schema": SCHEMA, "name": name, "tick_hz": 60, "ticks": total_ticks,
        "inputs": inputs, "expect_events": expect_events}

static func load_file(path: String) -> Dictionary:
    var data = JSON.parse_string(FileAccess.get_file_as_string(path))
    return data if data is Dictionary else {}

# One input / one event per line keeps diffs of regression files readable.
static func save(path: String, data: Dictionary) -> int:
    DirAccess.make_dir_recursive_absolute(path.get_base_dir())
    var f := FileAccess.open(path, FileAccess.WRITE)
    if f == null:
        return FileAccess.get_open_error()
    var lines: Array = []
    for key in ["schema", "name", "tick_hz", "ticks"]:
        lines.append("  %s: %s" % [JSON.stringify(key), JSON.stringify(data[key])])
    for key in ["inputs", "expect_events"]:
        var rows: Array = []
        for row in data.get(key, []):
            rows.append("    " + JSON.stringify(row))
        lines.append("  %s: [\n%s\n  ]" % [JSON.stringify(key), ",\n".join(rows)])
    f.store_string("{\n" + ",\n".join(lines) + "\n}\n")
    f.close()
    return OK

# Runs the replay on a fresh sim. on_tick(sim, tick_events) is called after every step.
static func play(data: Dictionary, cfg: Dictionary = {}, on_tick := Callable()) -> Dictionary:
    var sim = SquadSim.new(cfg)
    var input = RallyInput.new(sim)
    var inputs: Array = data.inputs
    var next := 0
    var all: Array = []
    for i in range(int(data.ticks)):
        while next < inputs.size() and int(inputs[next].tick) <= sim.tick_count:
            input.play_entry(inputs[next])
            next += 1
        sim.step()
        var evs: Array = sim.drain_events()
        all.append_array(evs)
        if on_tick.is_valid():
            on_tick.call(sim, evs)
    return {"sim": sim, "input": input, "events": all}

static func signatures(events: Array) -> Array:
    var out: Array = []
    for e in events:
        out.append(SquadSim.signature(e))
    return out

# JSON numbers load as floats; normalise before comparing.
static func normalise(rows: Array) -> Array:
    var out: Array = []
    for r in rows:
        out.append([int(r[0]), str(r[1]), str(r[2]), int(r[3])])
    return out

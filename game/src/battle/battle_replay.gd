extends RefCounted
# K04 battle replays: a formation plus the rally commands issued on each tick, played on a
# fresh BattleSim, compared by the hit sequence (every damage event as
# [tick, source, target, tag, amount, root]). Same build and same file -> same sequence.
#
# Commands: {"tick": t, "op": "goal", "p": [x, y]} (integer ground coordinates),
# {"tick": t, "op": "release"} and {"tick": t, "op": "next_wave"}, applied before step t+1.
# The wave 2 choice is the file's "choice". KES-C-101: "heroes" (optional) is BattleSim's
# options.heroes, each hero's level, tree points and skill slots ({} or missing: new heroes).
const BattleSim = preload("res://src/battle/battle_sim.gd")
const SCHEMA := 1

# Records what a policy does to the sim. Goals are rounded to whole units so the file
# replays exactly; repeated identical commands are stored once.
class Recorder extends "res://src/battle/battle_sim.gd":
    var log: Array = []
    var _last := []

    func _init(content: Dictionary, stage_id: String, options: Dictionary):
        super(content, stage_id, options)

    func _note(entry: Dictionary):
        var key := [entry.op, entry.get("p", [])]
        if key == _last:
            return
        _last = key
        var e := {"tick": tick_count}
        e.merge(entry)
        log.append(e)

    func set_goal(p: Vector2):
        var q := Vector2(roundi(p.x), roundi(p.y))
        _note({"op": "goal", "p": [int(q.x), int(q.y)]})
        super.set_goal(q)

    func release():
        if outcome == "":
            _note({"op": "release"})
        super.release()

    func call_next_wave() -> bool:
        var ok := super.call_next_wave()
        if ok:
            _note({"op": "next_wave"})
            _last = []
        return ok

static func hit_row(e: Dictionary) -> Array:
    return [int(e.tick), str(e.source_id), int(e.target), str(e.tag), int(e.amount), int(e.root_id)]

# Runs policy(sim) every tick on a Recorder until the battle ends.
static func record(content: Dictionary, name: String, stage_id: String, team: Dictionary, policy: Callable,
        choice := "regroup", max_ticks := 6000, heroes := {}) -> Dictionary:
    var s := Recorder.new(content, stage_id, {"team": team, "heroes": heroes})
    var hits: Array = []
    while s.outcome == "" and s.tick_count < max_ticks:
        if s.choice_pending:
            s.choose(choice)
        policy.call(s)
        s.step()
        for e in s.drain_events():
            if e.type == "damage":
                hits.append(hit_row(e))
    var data := {"schema": SCHEMA, "name": name, "stage": stage_id, "team": team, "heroes": heroes, "choice": choice,
        "ticks": s.tick_count, "commands": s.log}
    # Expectation comes from playing the stored commands back, so recording == replaying.
    var back := play(content, JSON.parse_string(JSON.stringify(data)))
    data.result = summary(back.sim)
    data.expect_hits = back.hits
    return data

static func play(content: Dictionary, data: Dictionary) -> Dictionary:
    var s = BattleSim.new(content, str(data.stage), {"team": data.team, "heroes": data.get("heroes", {})})
    var cmds: Array = data.commands
    var next := 0
    var hits: Array = []
    var events: Array = []
    for i in range(int(data.ticks)):
        if s.outcome != "":
            break
        if s.choice_pending:
            s.choose(str(data.choice))
        while next < cmds.size() and int(cmds[next].tick) <= s.tick_count:
            var c: Dictionary = cmds[next]
            match str(c.op):
                "goal":
                    s.set_goal(Vector2(float(c.p[0]), float(c.p[1])))
                "release":
                    s.release()
                "next_wave":
                    s.call_next_wave()
            next += 1
        s.step()
        for e in s.drain_events():
            events.append(e)
            if e.type == "damage":
                hits.append(hit_row(e))
    return {"sim": s, "hits": hits, "events": events}

static func summary(s) -> Dictionary:
    var r: Dictionary = s.result()
    return {"outcome": r.outcome, "reason": r.reason, "ticks": r.ticks, "hp": r.hp, "kills": r.kills, "gold": r.gold}

static func normalise_hits(rows: Array) -> Array:
    return rows.map(func(r): return [int(r[0]), str(r[1]), int(r[2]), str(r[3]), int(r[4]), int(r[5])])

static func save(path: String, data: Dictionary) -> int:
    DirAccess.make_dir_recursive_absolute(path.get_base_dir())
    var f := FileAccess.open(path, FileAccess.WRITE)
    if f == null:
        return FileAccess.get_open_error()
    var lines: Array = []
    for key in ["schema", "name", "stage", "team", "heroes", "choice", "ticks", "result"]:
        lines.append("  %s: %s" % [JSON.stringify(key), JSON.stringify(data[key])])
    for key in ["commands", "expect_hits"]:
        var rows: Array = []
        for row in data[key]:
            rows.append("    " + JSON.stringify(row))
        lines.append("  %s: [\n%s\n  ]" % [JSON.stringify(key), ",\n".join(rows)])
    f.store_string("{\n" + ",\n".join(lines) + "\n}\n")
    f.close()
    return OK

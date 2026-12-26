extends SceneTree
# K04 regression: the default lineup (Bruno lead, Penny left, Nick right) must play 1-1
# exactly as before K04. tests/replays/k04_default_baseline.json was recorded on the
# K03 code (main fbca9cb) and holds, for the three scripted runs of tests/k03_runs.gd,
# the result() dictionary and every event fingerprint. K06b loot events (drawn from their
# own random stream, they never change the fight) are not in the baseline: they are left
# out of the comparison and checked on their own (one per drop in result().drops).
# Re-recorded for KES-C-59 (one HP bar per hero): team_damage events name the hero hit, the
# result HP is the three bars added up (355 at full) and the regroup shield is 25 on each
# hero, so two hits in the active run soak more; every other event and the times are as before.
# Re-recorded for KES-C-101 (three classes, design KES-C-94): the default lineup now fights with
# its starter skills (旋风斩, 治疗术, 火球) and class attacks, has armor and SSR HP, and the result
# carries the new XP and progress, so the old K03 baseline cannot hold; the file is again the
# baseline of the shipped default lineup from here on.
#   godot --headless --path game --script res://tests/k04_default.gd [-- --record]
const WaveContent = preload("res://tests/lib/wave_content.gd")  # KES-C-30: old timed-wave stages
const BattleSim = preload("res://src/battle/battle_sim.gd")
const Finger = preload("res://tests/lib/scripted_finger.gd")
const PATH := "res://tests/replays/k04_default_baseline.json"
const MAX_TICKS := 6000
var failures := 0

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

# KES-C-100: gear.json ships the new gear on; this test checks the old three-slot gear, workshop and
# first clear badges (still there behind the switch), so it runs with the switch off (Gear.test_off).
const GearSwitch = preload("res://src/meta/gear.gd")

func _initialize():
    GearSwitch.test_off = true
    var runs := {
        "still": play(func(_s): pass),
        "active": play(func(s): Finger.active(s)),
        "active_no_call": play(func(s): Finger.active(s, false)),
    }
    if "--record" in OS.get_cmdline_user_args():
        var f := FileAccess.open(ProjectSettings.globalize_path(PATH), FileAccess.WRITE)
        var lines: Array = []
        for k in runs:
            var rows: Array = []
            for row in runs[k].events:
                rows.append("      " + JSON.stringify(row))
            lines.append("  %s: {\n    \"result\": %s,\n    \"events\": [\n%s\n    ]\n  }" % [
                JSON.stringify(k), JSON.stringify(runs[k].result), ",\n".join(rows)])
        f.store_string("{\n" + ",\n".join(lines) + "\n}\n")
        f.close()
        print("K04_DEFAULT recorded ", PATH)
    else:
        var want = JSON.parse_string(FileAccess.get_file_as_string(PATH))
        check(want is Dictionary and want.size() == 3, "load " + PATH)
        if want is Dictionary:
            for k in runs:
                compare(k, runs[k], want.get(k, {}))
    print("K04_DEFAULT failures=", failures)
    quit(1 if failures else 0)

func play(policy: Callable) -> Dictionary:
    var s = BattleSim.new(WaveContent.load_all())
    var events: Array = []
    var loot: Array = []
    while s.outcome == "" and s.tick_count < MAX_TICKS:
        if s.choice_pending:
            s.choose("regroup")
        policy.call(s)
        s.step()
        for e in s.drain_events():
            if e.type == "loot":
                loot.append(e.gear)
                continue
            events.append(Finger.signature(e))
    var r: Dictionary = s.result()
    check(loot == r.drops and (r.outcome != "victory" or loot.size() >= 1), "loot events match result().drops %s" % [loot])
    r.time = snappedf(r.time, 0.001)
    return {"result": r, "events": events}

# Arrays and Dictionaries compared as sorted JSON of their JSON round trip (ints and floats alike).
static func canon(v) -> String:
    return JSON.stringify(JSON.parse_string(JSON.stringify(v)), "", true)

func compare(name: String, got: Dictionary, want: Dictionary):
    var wr: Dictionary = want.get("result", {})
    for key in wr:
        var a = got.result.get(key)
        var b = wr[key]
        var same: bool = canon(a) == canon(b) if not (a is float or a is int) else is_equal_approx(float(a), float(b))
        check(same, "%s result.%s %s == %s" % [name, key, a, b])
    var we: Array = want.get("events", [])
    check(got.events.size() == we.size(), "%s event count %d == %d" % [name, got.events.size(), we.size()])
    for i in range(mini(got.events.size(), we.size())):
        var w: Array = we[i]
        var row := [int(w[0]), str(w[1]), str(w[2]), int(w[3]), str(w[4]), str(w[5]), int(w[6]), int(w[7])]
        if got.events[i] != row:
            check(false, "%s first event mismatch at #%d: got %s want %s" % [name, i, got.events[i], row])
            break
    print("K04_DEFAULT %s outcome=%s ticks=%d hp=%d kills=%d gold=%d events=%d" % [name, got.result.outcome,
        got.result.ticks, got.result.hp, got.result.kills, got.result.gold, got.events.size()])

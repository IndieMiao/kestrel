extends SceneTree
# K04 hit-sequence replays: 1-1 played by the scripted finger (tests/lib/scripted_finger.gd)
# with the fixed lineup and three swapped lineups, so every lead skill and every assist
# shows up. Each file in tests/replays/k04_hits_*.json stores the formation, the rally
# commands and the expected hit sequence; this test plays each file twice and compares.
# Re-record after an intended behaviour change (review the JSON diff):
#   godot --headless --path game --script res://tests/k04_hits.gd -- --record
const WaveContent = preload("res://tests/lib/wave_content.gd")  # KES-C-30: old timed-wave stages
const BattleReplay = preload("res://src/battle/battle_replay.gd")
const Content = preload("res://src/battle/battle_content.gd")
const Finger = preload("res://tests/lib/scripted_finger.gd")
const DIR := "res://tests/replays/"
const LINEUPS := {
    "fixed": {"lead": "bruno", "aids": ["penny", "nick"]},
    "penny_lead": {"lead": "penny", "aids": ["astra", "bruno"]},
    "nick_lead": {"lead": "nick", "aids": ["penny", "astra"]},
    "astra_lead": {"lead": "astra", "aids": ["nick", "bruno"]},
}
# Tags each lineup must show in its hit sequence (lead skill and assists).
const MUST := {
    "fixed": ["shield_out", "shield_back", "stick_bomb", "spark"],
    "penny_lead": ["bounce_bomb", "aftershock"],
    "nick_lead": ["arc", "stick_bomb"],
    "astra_lead": ["hammer", "spark"],
}
# Non-damage assist events each lineup must show (Bruno's guard shield is a team shield).
const MUST_EVENTS := {
    "fixed": ["bomb_set"],
    "penny_lead": ["guard_shield", "aftershock"],
    "nick_lead": ["bomb_set", "chain"],
    "astra_lead": ["guard_shield", "chain"],
}
var failures := 0

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    var content := WaveContent.load_all()
    var recording := "--record" in OS.get_cmdline_user_args()
    for name in LINEUPS:
        var path: String = DIR + "k04_hits_%s.json" % name
        if recording:
            var data := BattleReplay.record(content, name, "pine_01", LINEUPS[name], func(s): Finger.active(s))
            check(BattleReplay.save(ProjectSettings.globalize_path(path), data) == OK, "write " + path)
            print("K04_HITS recorded %s commands=%d hits=%d" % [name, data.commands.size(), data.expect_hits.size()])
        verify(content, name, path)
    print("K04_HITS failures=", failures)
    quit(1 if failures else 0)

func verify(content: Dictionary, name: String, path: String):
    var data = JSON.parse_string(FileAccess.get_file_as_string(path))
    check(data is Dictionary and int(data.get("schema", 0)) == BattleReplay.SCHEMA, "load " + path)
    if not data is Dictionary:
        return
    check(data.team == LINEUPS[name], "%s team in file matches the lineup" % name)
    var want := BattleReplay.normalise_hits(data.expect_hits)
    var a := BattleReplay.play(content, data)
    var b := BattleReplay.play(content, data)
    check(a.hits == b.hits, "%s: two plays give the same hit sequence" % name)
    check(a.hits.size() == want.size(), "%s hit count %d == %d" % [name, a.hits.size(), want.size()])
    for i in range(mini(a.hits.size(), want.size())):
        if a.hits[i] != want[i]:
            check(false, "%s first hit mismatch at #%d: got %s want %s" % [name, i, a.hits[i], want[i]])
            break
    var r := BattleReplay.summary(a.sim)
    for k in data.result:
        check(str(r[k]) == str(data.result[k]) if r[k] is String else int(r[k]) == int(data.result[k]),
            "%s result.%s %s == %s" % [name, k, r[k], data.result[k]])
    var tags := {}
    for h in a.hits:
        tags[h[3]] = int(tags.get(h[3], 0)) + 1
    for t in MUST[name]:
        check(tags.has(t), "%s shows %s in battle" % [name, t])
    var types := {}
    for e in a.events:
        types[e.type] = int(types.get(e.type, 0)) + 1
    for t in MUST_EVENTS[name]:
        check(types.has(t), "%s shows a %s event in battle" % [name, t])
    var ids: Array = a.sim.heroes.map(func(h): return h.stats.id)
    print("K04_HITS %s team=%s outcome=%s time=%.2fs hp=%d kills=%d hits=%d tags=%s" % [name, ",".join(ids),
        r.outcome, r.ticks / 60.0, r.hp, r.kills, a.hits.size(), tags])

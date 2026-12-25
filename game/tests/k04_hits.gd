extends SceneTree
# K04 hit-sequence replays: 1-1 played by the scripted finger (tests/lib/scripted_finger.gd)
# with the fixed lineup and three swapped lineups. KES-C-101: re-recorded for the three classes
# (the lead skills and assists are gone); each lineup's heroes carry skill loadouts (SLOTS) so the
# 12 skills show up between them. Each file in tests/replays/k04_hits_*.json stores the
# formation, the loadouts, the rally commands and the expected hit sequence; this test plays
# each file twice and compares.
# Re-record after an intended behaviour change (review the JSON diff):
#   godot --headless --path game --script res://tests/k04_hits.gd -- --record
const WaveContent = preload("res://tests/lib/wave_content.gd")  # KES-C-30: old timed-wave stages
const BattleReplay = preload("res://src/battle/battle_replay.gd")
const Content = preload("res://src/battle/battle_content.gd")
const Finger = preload("res://tests/lib/scripted_finger.gd")
const Heroes = preload("res://src/meta/heroes.gd")
const DIR := "res://tests/replays/"
const LINEUPS := {
    "fixed": {"lead": "bruno", "aids": ["penny", "nick"]},
    "penny_lead": {"lead": "penny", "aids": ["astra", "bruno"]},
    "nick_lead": {"lead": "nick", "aids": ["penny", "astra"]},
    "astra_lead": {"lead": "astra", "aids": ["nick", "bruno"]},
}
# KES-C-101: each lineup's heroes at level 2 with all four class skills learned (level 3) and
# three of them slotted, so the four replays between them cast all 12 skills in battle.
const SLOTS := {
    "fixed": {"bruno": ["whirlwind", "charge", "shield_wall"], "penny": ["heal", "thorns", "blessing"], "nick": ["fireball", "frost_nova", "meteor"]},
    "penny_lead": {"penny": ["healing_ring", "thorns", "heal"], "astra": ["arcane_missiles", "fireball", "frost_nova"], "bruno": ["war_cry", "charge", "whirlwind"]},
    "nick_lead": {"nick": ["meteor", "arcane_missiles", "fireball"], "penny": ["blessing", "healing_ring", "heal"], "astra": ["frost_nova", "fireball", "meteor"]},
    "astra_lead": {"astra": ["fireball", "meteor", "arcane_missiles"], "nick": ["frost_nova", "fireball", "arcane_missiles"], "bruno": ["shield_wall", "war_cry", "charge"]},
}
# Damage tags each lineup must show in its hit sequence (its damage skills).
const MUST := {
    "fixed": ["normal", "whirlwind", "charge", "thorns", "fireball", "frost_nova"],
    "penny_lead": ["normal", "thorns", "arcane_missiles", "fireball", "charge", "whirlwind"],
    "nick_lead": ["arcane_missiles", "fireball", "frost_nova", "meteor"],
    "astra_lead": ["fireball", "arcane_missiles", "frost_nova", "charge"],
}
# Skills each lineup must cast (skill events), damage or not: 10 of the 12 between them. 治疗术
# and 愈合之环 wait for hurt allies, which these 1-1 runs do not produce; tests/k04_skills.gd
# casts them.
const MUST_CASTS := {
    "fixed": ["whirlwind", "charge", "thorns", "fireball", "frost_nova", "blessing", "meteor", "shield_wall"],
    "penny_lead": ["thorns", "war_cry", "arcane_missiles", "fireball", "charge"],
    "nick_lead": ["blessing", "arcane_missiles", "fireball", "frost_nova", "meteor"],
    "astra_lead": ["fireball", "arcane_missiles", "frost_nova", "shield_wall", "war_cry", "meteor"],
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
            # The Penny-first lineup stands still (no dodging), so the squad gets hurt and heals.
            var policy := (func(_s): pass) if name == "penny_lead" else (func(s): Finger.active(s))
            var data := BattleReplay.record(content, name, "pine_01", LINEUPS[name], policy, "regroup", 6000, loadouts(content, name))
            check(BattleReplay.save(ProjectSettings.globalize_path(path), data) == OK, "write " + path)
            print("K04_HITS recorded %s commands=%d hits=%d" % [name, data.commands.size(), data.expect_hits.size()])
        verify(content, name, path)
    print("K04_HITS failures=", failures)
    quit(1 if failures else 0)

func loadouts(content: Dictionary, name: String) -> Dictionary:
    var out := {}
    for hero in SLOTS[name]:
        var nodes := {}
        for sk in Heroes.cls(content, hero).skills:
            nodes[Heroes.skill_node(content, hero, sk)] = 3
        out[hero] = {"level": 2, "stars": 1, "nodes": nodes, "slots": SLOTS[name][hero]}
    return out

func verify(content: Dictionary, name: String, path: String):
    var data = JSON.parse_string(FileAccess.get_file_as_string(path))
    check(data is Dictionary and int(data.get("schema", 0)) == BattleReplay.SCHEMA, "load " + path)
    if not data is Dictionary:
        return
    check(data.team == LINEUPS[name], "%s team in file matches the lineup" % name)
    check(JSON.stringify(data.get("heroes", {})) == JSON.stringify(JSON.parse_string(JSON.stringify(loadouts(content, name)))), "%s loadouts in file match" % name)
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
    var casts := {}
    for e in a.events:
        if e.type == "skill":
            casts[e.skill] = int(casts.get(e.skill, 0)) + 1
    for t in MUST_CASTS[name]:
        check(casts.has(t), "%s casts %s in battle" % [name, t])
    var ids: Array = a.sim.heroes.map(func(h): return h.stats.id)
    print("K04_HITS %s team=%s outcome=%s time=%.2fs hp=%d kills=%d hits=%d tags=%s casts=%s" % [name, ",".join(ids),
        r.outcome, r.ticks / 60.0, r.hp, r.kills, a.hits.size(), tags, casts])

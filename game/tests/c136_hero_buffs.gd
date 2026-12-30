extends SceneTree
# KES-C-136 (B0 of KES-C-134's second batch): the buffs on heroes run out in battle. Before, only
# the ones enemies put on a hero counted down (the web's root, KES-C-131); war cry, blessing,
# shield wall, sprint, guard, ring guard and undying's invuln stayed to the end of the run. Each
# check casts or applies the buff in a running BattleSim, steps it to the last tick of the buff's
# time (still on, its effect counts) and one tick more (gone, the stat back to the hero's own).
# Strength and time come from abilities.json / buffs.json and are not changed by the card.
#   godot --headless --path game --script res://tests/c136_hero_buffs.gd
const WaveContent = preload("res://tests/lib/wave_content.gd")  # KES-C-30: old timed-wave stages
const BattleSim = preload("res://src/battle/battle_sim.gd")
const Combat = preload("res://src/battle/combat.gd")
const Heroes = preload("res://src/meta/heroes.gd")
const EnemyRows = preload("res://tests/lib/enemy_rows.gd")
const NEVER := 1000000
const BIG := 99999.0
var failures := 0
var checks := 0

func check(ok: bool, what: String):
    checks += 1
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func near(a: float, b: float, eps := 0.001) -> bool:
    return absf(a - b) <= eps

func _initialize():
    test_war_cry()
    test_shield_wall()
    test_blessing()
    test_undying()
    test_table_buffs()
    test_run_long_and_down()
    test_root_end()
    test_default_duration()
    print("C136_HERO_BUFFS failures=%d checks=%d" % [failures, checks])
    quit(1 if failures else 0)

# ---- helpers (as tests/k04_skills.gd) ----

func content() -> Dictionary:
    var c: Dictionary = WaveContent.load_all().duplicate(true)
    for id in c.battle.units:
        c.battle.units[id].speed = 0
        EnemyRows.set_cd(c, id, 999)   # enemies never attack
    return c

func team(a, b = null, d = null) -> Dictionary:
    return {"lead": a, "aids": [b, d]}

func lo(hero_id: String, lvl: int, skills: Dictionary, slots: Array, extra := {}) -> Dictionary:
    var c := content()
    var nodes := {}
    for sk in skills:
        nodes[Heroes.skill_node(c, hero_id, sk)] = int(skills[sk])
    nodes.merge(extra, true)
    var sl := slots.duplicate()
    while sl.size() < 3:
        sl.append(null)
    return {"level": lvl, "stars": 1, "nodes": nodes, "slots": sl}

func bare(t: Dictionary, heroes := {}, c: Dictionary = {}):
    var s = BattleSim.new(c if not c.is_empty() else content(), "pine_01", {"team": t, "heroes": heroes, "seed": 7})
    for w in s.waves:
        w.spawned = true
        w.cleared = true
    s.waves.append({"index": s.waves.size(), "at_tick": 0, "units": {}, "pattern": "lanes", "spawned": true,
        "alive": 0, "cleared": false, "has_guard": false})
    s.barrels = []
    s.choice = "test"
    return s

func add(s, uid: String, p: Vector2, hp := BIG) -> Dictionary:
    var m: Dictionary = s._make_enemy(uid, p, s.waves.size() - 1)
    m.hp = hp
    m.max_hp = hp
    m.cd = NEVER
    m.bcd = NEVER
    s.mobs.append(m)
    s.waves[-1].alive += 1
    return m

func hero(s, id: String) -> Dictionary:
    for h in s.heroes:
        if h.stats.id == id:
            return h
    return {}

func run(s, n: int) -> Array:
    var out: Array = []
    for i in range(n):
        s.step()
        out.append_array(s.drain_events())
    return out

func of(events: Array, type: String, key := "", value = null) -> Array:
    return events.filter(func(e): return e.type == type and (key == "" or e.get(key) == value))

func no_normals(s):
    for h in s.heroes:
        h.stats.range = 9999.0
        h.cd = NEVER

func place(s, at: Vector2):
    s.center = at
    s.goal = at
    for h in s.heroes:
        h.p = at
        h.stats.offset = [0, 0]

# Steps s to the last tick of buff id on h (true when it is still there then), then one more.
# Returns [on at its last tick, gone the tick after].
func last_tick(s, h: Dictionary, id: String) -> Array:
    var b := Combat.buff(h.combat, id)
    if b.is_empty():
        return [false, false]
    run(s, int(b.left) - 1)
    var on := not Combat.buff(h.combat, id).is_empty() and int(Combat.buff(h.combat, id).left) == 1
    run(s, 1)
    return [on, Combat.buff(h.combat, id).is_empty()]

# ---- the cast buffs ----

func test_war_cry():
    var s = bare(team("bruno", "nick"), {"bruno": lo("bruno", 3, {"whirlwind": 1, "war_cry": 1}, ["war_cry"])})
    no_normals(s)
    place(s, Vector2(360, 700))
    add(s, "goblin", Vector2(360, 560))
    var ev := run(s, 30)
    check(of(ev, "skill", "skill", "war_cry").size() == 1, "战吼 cast")
    var n := hero(s, "nick")
    var b := hero(s, "bruno")
    var bf := Combat.buff(n.combat, "war_cry")
    check(not bf.is_empty() and int(bf.full) == 480 and int(bf.left) < 480, "8 s on the team, counting down (left %s)" % bf.get("left"))
    check(near(Combat.stat(s.data, n.combat, "dmg_bonus"), 0.15) and near(Combat.stat(s.data, b.combat, "dmg_bonus"), 0.15),
        "+15% damage while it lasts (strength unchanged)")
    var r := last_tick(s, n, "war_cry")
    check(r[0], "战吼 still on at its last tick")
    check(r[1] and Combat.buff(b.combat, "war_cry").is_empty(), "战吼 gone from both heroes after 8 s")
    check(near(Combat.stat(s.data, n.combat, "dmg_bonus"), 0.0) and near(Combat.stat(s.data, b.combat, "dmg_bonus"), 0.0),
        "damage back to the heroes' own")

func test_shield_wall():
    var s = bare(team("bruno"), {"bruno": lo("bruno", 3, {"whirlwind": 1, "shield_wall": 1}, ["shield_wall"])})
    no_normals(s)
    place(s, Vector2(360, 700))
    add(s, "goblin", Vector2(360, 1200))
    var h := hero(s, "bruno")
    h.hp = roundi(h.max_hp * 0.55)
    var ev := run(s, 20)
    check(of(ev, "skill", "skill", "shield_wall").size() == 1, "盾墙 cast under 60%")
    check(near(Combat.stat(s.data, h.combat, "dmg_taken"), -0.4) and int(Combat.buff(h.combat, "shield_wall").full) == 300,
        "-40% damage taken for 5 s (strength unchanged)")
    var t := {"raw": 100.0, "school": "physical", "damage": 100}
    var walled: int = s._land(h, t)
    h.hp = roundi(h.max_hp * 0.55)
    var r := last_tick(s, h, "shield_wall")
    check(r[0], "盾墙 still on at its last tick")
    check(r[1] and near(Combat.stat(s.data, h.combat, "dmg_taken"), 0.0), "盾墙 gone after 5 s, damage taken back to normal")
    var bare_hit: int = s._land(h, t)
    check(bare_hit > walled, "the same hit lands harder once the wall is down (%d -> %d)" % [walled, bare_hit])

func test_blessing():
    var s = bare(team("penny", "bruno"), {"penny": lo("penny", 3, {"heal": 1, "blessing": 1}, ["blessing"])})
    no_normals(s)
    place(s, Vector2(360, 700))
    add(s, "goblin", Vector2(360, 560))
    var ev := run(s, 30)
    var b := hero(s, "bruno")
    check(of(ev, "skill", "skill", "blessing").size() == 1 and near(Combat.stat(s.data, b.combat, "atk_speed"), 1.2, 0.01)
        and near(Combat.stat(s.data, b.combat, "move_pct"), 0.1), "祝福 +20% attack speed, +10% move")
    check(s.normal_cd(b) == roundi(72 / 1.2), "the warrior swings every 1.0 s while blessed")
    var r := last_tick(s, b, "blessing")
    check(r[0], "祝福 still on at its last tick")
    check(r[1] and near(Combat.stat(s.data, b.combat, "atk_speed"), 1.0, 0.01) and near(Combat.stat(s.data, b.combat, "move_pct"), 0.0),
        "祝福 gone after 8 s: attack and move speed back")
    check(s.normal_cd(b) == 72, "the warrior swings every 1.2 s again")

# 不屈 (talent w_undying): the hit that would drop the hero leaves it 1 HP and invulnerable for the
# rule's sec; before KES-C-136 that invulnerability never ran out.
func test_undying():
    var s = bare(team("bruno"), {"bruno": lo("bruno", 10, {"whirlwind": 1}, ["whirlwind"], {"w_undying": 1})})
    no_normals(s)
    place(s, Vector2(360, 700))
    var m := add(s, "goblin", Vector2(360, 1200))
    run(s, 2)
    var h := hero(s, "bruno")
    check(not h.get("rules", {}).get("undying", {}).is_empty(), "the hero has 不屈")
    h.hp = 5
    s._hurt(h, m, {"raw": 500.0, "school": "physical", "attack_id": 9001})
    var inv := Combat.buff(h.combat, "invuln")
    check(int(h.hp) == 1 and not inv.is_empty(), "不屈 keeps 1 HP and makes it invulnerable")
    if inv.is_empty():
        return
    check(int(inv.full) == roundi(float(h.rules.undying.sec) * s.hz), "for the rule's %.1f s" % float(h.rules.undying.sec))
    run(s, int(inv.left) - 1)
    s._hurt(h, m, {"raw": 50.0, "school": "physical", "attack_id": 9002})
    check(Combat.has_effect(h.combat, "invuln") and int(h.hp) == 1 and not h.down, "still invulnerable at its last tick")
    run(s, 1)
    check(not Combat.has_effect(h.combat, "invuln"), "不屈's invulnerability runs out")
    h.hp = 100
    s._hurt(h, m, {"raw": 50.0, "school": "physical", "attack_id": 9003})
    check(int(h.hp) < 100, "hits land again (HP %d)" % int(h.hp))

# The other buffs heroes take, applied as their sources do (the row's time), each runs out.
func test_table_buffs():
    var s = bare(team("bruno", "nick", "penny"))
    no_normals(s)
    place(s, Vector2(360, 700))
    add(s, "goblin", Vector2(360, 1200))
    var h := hero(s, "nick")
    var stat_of := {"war_song": "dmg_bonus", "sprint": "atk_speed", "guard_ally": "dmg_taken", "ring_guard": "dmg_taken",
        "blessing_mana": "mana_regen"}
    for id in stat_of:
        var st: String = stat_of[id]
        var base := Combat.stat(s.data, h.combat, st)
        var r0 := Combat.apply_buff(s.data, h.combat, id, {"hz": s.hz, "source": "bruno"})
        var want := roundi(float(Combat.buff_def(s.data, id).duration) * s.hz)
        check(r0.ok and int(r0.buff.full) == want, "%s on for its row's %d ticks" % [id, want])
        run(s, 1)
        check(not near(Combat.stat(s.data, h.combat, st), base), "%s changes %s while on" % [id, st])
        var r := last_tick(s, h, id)
        check(r[0] and r[1], "%s on at its last tick, gone after" % id)
        check(near(Combat.stat(s.data, h.combat, st), base), "%s: %s back to the hero's own" % [id, st])

func test_run_long_and_down():
    var s = bare(team("bruno", "nick"))
    no_normals(s)
    place(s, Vector2(360, 700))
    add(s, "goblin", Vector2(360, 1200))
    var b := hero(s, "bruno")
    var n := hero(s, "nick")
    Combat.apply_buff(s.data, b.combat, "boss_haste", {"hz": s.hz})      # a run-long row
    Combat.apply_buff(s.data, n.combat, "war_cry", {"hz": s.hz, "duration": 1.0, "over": {"dmg_bonus": 0.15}})
    n.hp = 0
    n.down = true
    run(s, 600)
    check(not Combat.buff(b.combat, "boss_haste").is_empty(), "a run-long buff stays (10 s on)")
    check(Combat.buff(n.combat, "war_cry").is_empty(), "a down hero's buff runs out too")

func test_root_end():
    var s = bare(team("bruno"))
    no_normals(s)
    place(s, Vector2(360, 700))
    add(s, "goblin", Vector2(360, 1200))
    var h := hero(s, "bruno")
    var r := Combat.apply_buff(s.data, h.combat, "root", {"hz": s.hz, "duration": 1.5})
    r.buff["foe"] = true
    var ev := run(s, 89)
    check(not Combat.buff(h.combat, "root").is_empty() and of(ev, "root_end").is_empty(), "the web's root still on at 89 ticks")
    ev = run(s, 1)
    check(Combat.buff(h.combat, "root").is_empty() and of(ev, "root_end").size() == 1, "root off at 1.5 s with root_end (KES-C-131)")

# A row without a duration (none now; verify.py wants one) lasts combat.json rules.buff_default_sec.
func test_default_duration():
    var c := content()
    var sec := float(c.combat.rules.buff_default_sec)
    check(near(sec, 6.0), "rules.buff_default_sec 6")
    c.buffs.buffs.war_song.erase("duration")
    var s = bare(team("bruno"), {}, c)
    var h := hero(s, "bruno")
    var r := Combat.apply_buff(s.data, h.combat, "war_song", {"hz": s.hz})
    check(r.ok and int(r.buff.full) == roundi(sec * 60), "a row without a duration lasts %.0f s" % sec)

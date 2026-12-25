extends SceneTree
# K03 headless acceptance tests for the 1-1 battle rules (src/battle/battle_sim.gd):
# stage load, enemy behaviour and telegraphs, shared HP, COM-02, COM-03, COM-05, wave 2
# choice, time limit, next wave, spawn safety and rewards (ECO-01 numbers). KES-C-101: the
# lead skills and assists these tests also covered are gone (the class skills are
# tests/k04_skills.gd); the rule checks run on the old flat hero attack (tests/lib/no_skills.gd
# legacy) so their numbers hold.
const WaveContent = preload("res://tests/lib/wave_content.gd")  # KES-C-30: old timed-wave stages
const BattleSim = preload("res://src/battle/battle_sim.gd")
const Content = preload("res://src/battle/battle_content.gd")
const EnemyRows = preload("res://tests/lib/enemy_rows.gd")
const Combat = preload("res://src/battle/combat.gd")
const NoSkills = preload("res://tests/lib/no_skills.gd")   # KES-C-101: skills off for mechanics checks
const NEVER := 1000000
var failures := 0

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    test_stage_load()
    test_goblin()
    test_guard_facing()
    test_runner()
    test_runner_edge()
    test_barrel()
    test_normal_attacks_and_rules()
    test_com02_front_back_return()
    test_com03()
    test_shield_absorbs()
    test_com05()
    test_wave_choice()
    test_time_limit()
    test_next_wave()
    test_spawn_safety()
    test_pause()
    test_rewards_and_determinism()
    test_defeat_keeps_loot()
    print("K03_BATTLE failures=", failures)
    quit(1 if failures else 0)

# ---- helpers ----

# Content copy with every enemy frozen in place (speed 0) unless overridden.
func content(frozen := true) -> Dictionary:
    var c: Dictionary = WaveContent.load_all().duplicate(true)
    if frozen:
        for id in c.battle.units:
            c.battle.units[id].speed = 0
    return c

# Stage waves marked done; tests place enemies themselves into one extra wave.
func bare(c: Dictionary = {}, options := {}, has_guard := true):
    var s = BattleSim.new(c if not c.is_empty() else content(), "pine_01", options)
    for w in s.waves:
        w.spawned = true
        w.cleared = true
    s.waves.append({"index": s.waves.size(), "at_tick": 0, "units": {}, "pattern": "lanes", "spawned": true,
        "alive": 0, "cleared": false, "has_guard": has_guard})
    s.barrels = []
    s.choice = "test"
    return s

func add(s, uid: String, p: Vector2, hp := -1.0) -> Dictionary:
    var m: Dictionary = s._make_enemy(uid, p, s.waves.size() - 1)
    if hp > 0:
        m.hp = hp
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

func play(s, policy: Callable, max_ticks := 7000) -> Array:
    var out: Array = []
    var n := 0
    while s.outcome == "" and n < max_ticks:
        if s.choice_pending:
            s.choose("regroup")
        policy.call(s)
        s.step()
        out.append_array(s.drain_events())
        n += 1
    return out

# ---- stage load ----

func test_stage_load():
    var s = BattleSim.new(WaveContent.load_all())
    # KES-C-59: one HP bar per hero (battle.json hero_hp); max_hp / team_hp add them up.
    # KES-C-101: SSR and UR heroes +5% HP (Penny 105, Nick 99.75 -> 100).
    check(hero(s, "bruno").max_hp == 160 and hero(s, "penny").max_hp == 105 and hero(s, "nick").max_hp == 100,
        "own HP: Bruno 160, Penny 105, Nick 100")
    check(s.max_hp == 365 and s.team_hp == 365 and s.heroes.all(func(h): return h.hp == h.max_hp and not h.down),
        "team totals 365, everyone full")
    check(not ("limit_ticks" in s), "no time limit (KES-C-66)")
    check(s.waves.size() == 4 and s.barrels.size() == 1 and s.barrels[0].p == Vector2(300, 680), "pine_01 waves and barrel")
    var total := 0
    var counts := {}
    for w in s.stage.waves:
        for e in Content.layout(s.bcfg, w):
            total += 1
            counts[e[0]] = counts.get(e[0], 0) + 1
    check(total == 27 and counts == {"goblin": 21, "runner": 2, "guard": 4}, "27 enemies: 21 goblin, 2 runner, 4 guard")
    var l0 := Content.layout(s.bcfg, s.stage.waves[0])
    check(l0[0][1] == Vector2(324, 820) and l0[1][1] == Vector2(396, 820) and l0[5][1] == Vector2(396, 656), "lanes layout")
    var l1 := Content.layout(s.bcfg, s.stage.waves[1])
    check(l1[0] == ["goblin", Vector2(75, 340)] and l1[7] == ["runner", Vector2(645, 700)], "flanks layout, goblins before runners")
    var l2 := Content.layout(s.bcfg, s.stage.waves[2])
    check(l2[0] == ["guard", Vector2(120, 520)] and l2[1][0] == "guard" and l2[5] == ["goblin", Vector2(120, 415)], "gate layout, guards first")
    var gate := Content.layout(s.bcfg, {"pattern": "gate", "units": {"archer": 1}})
    check(gate[0][1] == Vector2(120, 440), "gate archer set back 80")
    var boss := Content.layout(s.bcfg, {"pattern": "boss", "units": {"ogre": 1, "goblin": 4}})
    check(boss[4] == ["ogre", Vector2(360, 205)] and boss[0][1] == Vector2(150, 410), "boss layout")
    # Spawn ticks follow wave "at" seconds.
    var ev := run(s, 841)
    var starts := of(ev, "wave_start")
    check(starts.size() == 2 and starts[0].tick == 1 and starts[1].tick == 840, "waves start at 0 s and 14 s")
    check(of(ev, "spawn").size() == 14, "first two waves spawn 14 enemies")

# ---- enemies ----

func test_goblin():
    var c := content(false)
    var s = bare(c)
    NoSkills.legacy(s)
    var b := hero(s, "bruno")
    var g := add(s, "goblin", b.p + Vector2(0, -150), 99999)
    var ev := run(s, 400)
    var warns := of(ev, "warn", "target", g.id)
    check(warns.size() >= 2, "goblin telegraphs repeatedly")
    if warns.size() < 2:
        return
    var w0: Dictionary = warns[0]
    check(w0.shape == "circle" and is_equal_approx(w0.radius, 55) and w0.end_tick - w0.start_tick == s.ticks(0.32),
        "goblin warn: circle r55, 0.32 s")
    check(w0.has("attack_id") and w0.has("center") and w0.damage == 7, "warn carries attack id, locked point, damage")
    var hit := of(ev, "team_damage", "attack_id", w0.attack_id)
    check(hit.size() == 1 and hit[0].damage == 7 and hit[0].tick == w0.end_tick, "standing squad takes one goblin hit of 7")
    check(warns[1].tick - w0.end_tick == s.ticks(1.8), "goblin cooldown counts from resolution")

func test_guard_facing():
    var s = bare()
    NoSkills.legacy(s)
    var m := add(s, "guard", Vector2(560, 1130), 99999)
    m.cd = NEVER
    run(s, 1)
    var f0: Vector2 = m.facing
    check(m.face_lock == s.ticks(1.2) and f0.x < -0.9, "guard faces nearest hero and locks 1.2 s")
    s.set_goal(Vector2(360, 700))
    var changed_at := -1
    for i in range(80):
        s.step()
        if m.facing != f0 and changed_at < 0:
            changed_at = s.tick_count
    s.drain_events()
    check(changed_at == 1 + s.ticks(1.2), "guard facing held until lock ends")

func test_runner():
    var c := content(false)
    var s = bare(c)
    NoSkills.legacy(s)
    var b := hero(s, "bruno")
    var r := add(s, "runner", b.p + Vector2(0, -60), 99999)
    var ev := run(s, 60)
    var warns := of(ev, "warn", "target", r.id)
    check(warns.size() == 1, "runner telegraphs once")
    if warns.is_empty():
        return
    var w: Dictionary = warns[0]
    check(w.shape == "line" and is_equal_approx(w.half_width, 30) and is_equal_approx(w.from.distance_to(w.to), 190),
        "runner warn line 190 x 60")
    var dmg := of(ev, "team_damage", "attack_id", w.attack_id)
    check(dmg.size() == 1 and dmg[0].damage == 8, "runner charge through the squad hurts once")
    var s2 = bare(c)
    NoSkills.legacy(s2)
    var r2 := add(s2, "runner", hero(s2, "bruno").p + Vector2(0, -60), 99999)
    var end_p = null
    var charging := false
    for i in range(60):
        s2.step()
        if r2.charge != null:
            charging = true
        elif charging and end_p == null:
            end_p = r2.p
    s2.drain_events()
    check(end_p != null and end_p.distance_to(w.to) < 0.5, "runner charges the full 190 line, then stops")

func test_runner_edge():
    var s = bare()
    NoSkills.legacy(s)
    var r := add(s, "runner", Vector2(360, 1290), 99999)
    r.tell = {"attack_id": "edge", "shape": "line", "start_tick": 0, "end_tick": 1, "damage": 8,
        "from": r.p, "dir": Vector2.DOWN, "to": r.p + Vector2.DOWN * 190, "half_width": 30.0}
    run(s, 20)
    check(r.charge == null and is_equal_approx(r.p.y, s.size.y - s.cfg.edge_margin), "runner stops at the map edge")

func test_barrel():
    var s = bare()
    NoSkills.legacy(s)
    var b := hero(s, "bruno")
    s.barrels = [{"id": 0, "p": b.p + Vector2(0, -50), "lit": false, "blast_tick": -1, "done": false},
        {"id": 1, "p": b.p + Vector2(0, -200), "lit": false, "blast_tick": -1, "done": false}]
    var gob := add(s, "goblin", b.p + Vector2(-120, -120))
    var grd := add(s, "guard", b.p + Vector2(120, -120), 500)
    grd.cd = NEVER
    gob.cd = NEVER
    var hp0: int = s.team_hp
    var ev := run(s, 60)
    var lit := of(ev, "barrel_lit")
    check(lit.size() == 2 and lit[0].cause == "hero" and lit[0].tick == 1 and lit[1].cause == "barrel", "hero lights barrel, blast chains")
    var blasts := of(ev, "blast", "kind", "barrel")
    check(blasts.size() == 2 and blasts[0].tick == 1 + s.ticks(0.3), "barrel blasts 0.3 s after lighting, each once")
    var bd := of(ev, "damage", "source_id", "barrel")
    var on_guard := bd.filter(func(e): return e.target == grd.id)
    check(on_guard.size() >= 1 and on_guard[0].amount == 70 and on_guard[0].broke, "barrel hits guard for full 70 and breaks armor")
    check(of(ev, "kill", "target", gob.id).size() == 1, "barrel kills goblin")
    check(s.team_hp == hp0 and of(ev, "team_damage").is_empty(), "barrel never hurts the squad")
    check(of(ev, "spark").is_empty(), "barrel break does not trigger Nick")


# ---- heroes ----

func test_normal_attacks_and_rules():
    var s = bare(content(), {}, false)
    NoSkills.legacy(s)
    var b := hero(s, "bruno")
    var g := add(s, "goblin", b.p + Vector2(0, -40), 99999)
    g.cd = NEVER
    var ev := run(s, 120)
    for id in ["bruno", "penny", "nick"]:
        var hits := of(ev, "damage", "source_id", id).filter(func(e): return e.tag == "normal")
        var base: int = hero(s, id).stats.damage
        check(hits.size() >= 2 and hits.all(func(e): return e.amount == base), id + " normal attacks hit for base damage")
    var every := ev.filter(func(e): return e.type == "damage")
    check(every.all(func(e): return e.has("root_id") and e.has("source_id") and e.has("target_id") and e.has("tag") \
        and e.has("tick") and e.has("impact")), "damage events carry root/source/target/tag/tick/impact")


func guard_scene(facing: Vector2, options := {}):
    var s = bare(content(), options)
    var b := hero(s, "bruno")
    var m := add(s, "guard", b.p + Vector2(0, -60), 99999)
    m.cd = NEVER
    m.facing = facing
    m.face_lock = NEVER
    var other := add(s, "goblin", m.p + Vector2(-100, -40), 99999)
    other.cd = NEVER
    return [s, m, other]

func test_com02_front_back_return():
    # Front: normal attacks reduced to 30%, no break.
    var sc = guard_scene(Vector2.DOWN)
    var s = sc[0]
    var m: Dictionary = sc[1]
    NoSkills.legacy(s)
    var ev := run(s, 40)
    var bn := of(ev, "damage", "target", m.id).filter(func(e): return e.source_id == "bruno")
    check(bn.size() >= 1 and bn[0].amount == 7 and not bn[0].broke, "front hit 24 -> 7")
    check(of(ev, "sunder").is_empty(), "front hits never break")

    # Back: full damage, breaks.
    sc = guard_scene(Vector2.UP)
    s = sc[0]
    m = sc[1]
    NoSkills.legacy(s)
    ev = run(s, 150)
    var first := of(ev, "damage", "target", m.id).filter(func(e): return e.source_id == "bruno")
    check(first.size() >= 3 and first[0].amount == 24 and first[0].broke, "back hit is full and breaks")
    check(first.size() >= 3 and first[1].amount == 28, "broken guard takes x1.15 (24 -> 28)")

func test_com03():
    # A blast circle covering all three heroes hurts each of them once.
    var c := content()
    EnemyRows.slot(c, "goblin").radius = 220     # KES-C-97: the goblin's strike row
    var s = bare(c)
    NoSkills.legacy(s)
    for h in s.heroes:
        h.cd = NEVER
    var b := hero(s, "bruno")
    var g := add(s, "goblin", b.p + Vector2(0, -40), 99999)
    var ev := run(s, 30)
    var w := of(ev, "warn")
    check(w.size() == 1, "one telegraph")
    var all_in: bool = s.heroes.all(func(h): return h.p.distance_to(w[0].center) <= w[0].radius)
    check(all_in, "blast circle covers all three heroes")
    var td := of(ev, "team_damage")
    check(td.size() == 3 and td.map(func(e): return e.hero) == ["bruno", "penny", "nick"] and td.all(func(e): return e.damage == 7),
        "three heroes inside: each takes 7 once")
    check(s.heroes.all(func(h): return h.hp == h.max_hp - 7) and s.team_hp == s.max_hp - 21, "each hero's own bar: -7 (365 -> 344)")
    # Leaving the locked circle before it resolves takes no damage.
    # Small engage radius so no hero locks the goblin; this isolates the telegraph rule.
    var c2 := content()
    c2.follow.radius = 40
    var s2 = bare(c2)
    NoSkills.legacy(s2)
    for h in s2.heroes:
        h.cd = NEVER
    var b2 := hero(s2, "bruno")
    add(s2, "goblin", b2.p + Vector2(0, -40), 99999)
    s2.step()
    var w2 := of(s2.drain_events(), "warn")
    check(w2.size() == 1, "goblin telegraphs at once when in reach")
    s2.set_goal(s2.center + Vector2(220, 0))
    var ev2 := run(s2, 25)
    check(of(ev2, "team_damage").is_empty() and of(ev2, "enemy_miss").size() == 1 and s2.team_hp == s2.max_hp,
        "moving out of the red circle dodges: zero damage")

func test_shield_absorbs():
    var s = bare()
    NoSkills.legacy(s)
    s.shield = 5
    add(s, "goblin", hero(s, "bruno").p + Vector2(0, -40), 99999)
    var ev := run(s, 25)
    var d := of(ev, "team_damage")
    var b := hero(s, "bruno")
    check(d.size() == 1 and d[0].hero == "bruno" and d[0].absorbed == 5 and d[0].damage == 2 and b.hp == 158 and b.shield == 0,
        "temporary shield absorbs first, on the hero that was hit")
    check(hero(s, "penny").shield == 5 and hero(s, "nick").shield == 5, "the others keep their own shield")

# ---- outcome ----

func test_com05():
    # Last enemy and the last standing hero both hit zero on the same tick: victory, one reward.
    # (KES-C-66: no battle clock any more; tick 5400 is where the old 90 s limit fell.)
    var s = bare()
    NoSkills.legacy(s)
    var b := hero(s, "bruno")
    var g := add(s, "goblin", b.p + Vector2(0, -40), 1)
    s.tick_count = 5400 - 1
    for h in s.heroes:
        h.hp = 7
    g.tell = {"attack_id": "last", "shape": "circle", "start_tick": 0, "end_tick": 5400, "damage": 7,
        "center": b.p, "radius": 400.0}
    b.windup = 1
    b.windup_target = g.id
    var ev := run(s, 1)
    check(s.team_hp == 0 and of(ev, "team_damage").size() == 3 and of(ev, "hero_down").size() == 3,
        "every hero fell that tick")
    check(of(ev, "kill").size() == 1 and s.tick_count == 5400, "last enemy died that tick")
    check(s.outcome == "victory" and s.end_reason == "clear", "same-tick finish is a victory")
    var r1: Dictionary = s.result()
    run(s, 10)
    s._finish("defeat", "quit")
    var r2: Dictionary = s.result()
    check(r1 == r2 and of(ev, "battle_end").size() == 1, "outcome and rewards settle once")
    check(r1.gold == 2 + 15 + 50 and r1.xp == 40, "one kill + one wave + win (replay XP 80 x 50%), once")
    # The last wave cleared late in the run is a win.
    var s2 = bare()
    s2.tick_count = 5400 - 1
    s2.waves[-1].cleared = true
    run(s2, 1)
    check(s2.outcome == "victory", "clear field late in the run is a victory")

func test_wave_choice():
    var s = BattleSim.new(WaveContent.load_all())
    var ev := play_until(s, func(x): return x.choice_pending, 4000)
    check(s.choice_pending and s.waves[1].cleared, "wave 2 clear opens the choice")
    var offers := of(ev, "choice_offer")
    check(offers.size() == 1 and offers[0].options == ["rush", "regroup"], "choice offers rush and regroup once")
    var t: int = s.tick_count
    run(s, 30)
    check(s.tick_count == t, "no progress until a choice is made")
    check(not s.choose("nope") and s.choice_pending, "unknown option rejected")
    var s_r = s
    check(s_r.choose("rush") and not s_r.choice_pending and s_r.attack_mult == 0.85, "rush chosen")
    check(not s_r.choose("regroup"), "choice only once")
    var b := hero(s_r, "bruno")
    var cds: Array = []
    for i in range(1500):
        s_r.step()
        for e in s_r.drain_events():
            if e.type == "attack_start" and e.hero == "bruno":
                cds.append(b.cd)
    check(cds.size() > 0 and cds.all(func(v): return v == s_r.ticks(1.2 / Combat.stat(s_r.data, b.combat, "atk_speed") * 0.85)),
        "rush: attack interval x0.85 (the warrior's 1.2 s -> 61 ticks): %s" % [cds.slice(0, 4)])
    # Regroup: every hero heals 25% of its own max HP (capped) and gets 25 temporary shield.
    var s2 = BattleSim.new(WaveContent.load_all())
    play_until(s2, func(x): return x.choice_pending, 4000)
    for h in s2.heroes:
        h.hp = 40
    check(s2.choose("regroup") and [hero(s2, "bruno").hp, hero(s2, "penny").hp, hero(s2, "nick").hp] == [80, 66, 65]
        and s2.heroes.all(func(h): return h.shield == 25), "regroup: +25% of each hero's max (40, 26, 25) and 25 shield each")
    var s3 = BattleSim.new(WaveContent.load_all())
    play_until(s3, func(x): return x.choice_pending, 4000)
    for h in s3.heroes:
        h.hp = h.max_hp - 10
    s3.choose("regroup")
    check(s3.heroes.all(func(h): return h.hp == h.max_hp), "regroup heal capped at each max HP")

func play_until(s, cond: Callable, max_ticks: int) -> Array:
    var out: Array = []
    for i in range(max_ticks):
        if cond.call(s):
            break
        s.step()
        out.append_array(s.drain_events())
    return out

# KES-C-66: no time limit; a run where nobody wins or falls just goes on.
func test_time_limit():
    var s = bare()
    var m := add(s, "guard", Vector2(40, 40), 99999)
    m.cd = NEVER
    var ev := run(s, 9000)
    check(s.outcome == "" and s.end_reason == "" and s.tick_count == 9000, "150 s in: no time-out")
    check(of(ev, "battle_end").is_empty(), "no battle end")

func test_next_wave():
    var s = BattleSim.new(WaveContent.load_all())
    run(s, 2)
    for m in s.mobs:
        m.hp = 0
    run(s, 1)
    var cleared_at: int = s.tick_count
    check(not s.can_call_next_wave(), "next wave waits for the regroup pause")
    run(s, s.ticks(s.bcfg.rally_after_sec))
    check(s.can_call_next_wave() and s.call_next_wave(), "next wave available after rally_after_sec")
    var gap_before: int = s.waves[2].at_tick - s.waves[1].at_tick
    var ev := run(s, 1)
    check(of(ev, "wave_start").size() == 1 and of(ev, "wave_start")[0].wave == 1, "next wave spawns immediately")
    check(s.waves[2].at_tick - s.waves[1].at_tick == gap_before and s.waves[2].at_tick < 32 * 60, "later waves keep relative gaps")
    check(cleared_at > 0 and not s.call_next_wave(), "cannot call while enemies are on the field")

func test_spawn_safety():
    var s = BattleSim.new(WaveContent.load_all())
    s.center = Vector2(360, 760)
    s.goal = s.center
    for h in s.heroes:
        h.p = s.slot_of(h)
    var ev := run(s, 1)
    var warned := of(ev, "spawn_warn")
    check(warned.size() > 0 and s.pending.size() == warned.size(), "spawns near heroes wait behind a safety warning")
    check(s.warnings().filter(func(w): return w.shape == "spawn").size() == warned.size(), "safety warnings exposed to the view")
    var id: int = warned[0].target
    check(s.find_mob(id) == null, "warned spawn is not yet targetable")
    ev = run(s, s.ticks(0.8))
    check(of(ev, "activate", "target", id).size() == 1 and s.find_mob(id) != null, "activates after 0.8 s")

func test_pause():
    var s = BattleSim.new(WaveContent.load_all())
    s.set_goal(Vector2(360, 600))
    run(s, 10)
    s.pause()
    var t: int = s.tick_count
    run(s, 50)
    check(s.tick_count == t and s.goal == s.center, "paused: no ticks, rally point released")
    s.resume()
    run(s, 1)
    check(s.tick_count == t + 1, "resume continues")

# ---- rewards ----

func test_rewards_and_determinism():
    var still := func(_s): pass
    var s1 = BattleSim.new(WaveContent.load_all(), "pine_01", {"first_clear": true})
    var e1 := play(s1, still)
    var s2 = BattleSim.new(WaveContent.load_all(), "pine_01", {"first_clear": true})
    var e2 := play(s2, still)
    check(e1.map(BattleSim.signature) == e2.map(BattleSim.signature), "same input, same event sequence")
    var r: Dictionary = s1.result()
    check(r.outcome == "victory", "standing-still run on pine_01 finishes as a victory (see STATUS)")
    if r.outcome == "victory":
        check(r.kills == 27 and r.waves_cleared == 4 and r.gold == 164 and r.xp == 80, "no-buff 1-1 win: 164 gold, 80 xp (first clear)")
        check(r.first_clear == "twin", "first clear grants the twin badge")
    for id in ["bruno", "penny", "nick"]:
        check(of(e1, "damage", "source_id", id).size() > 0, id + " deals damage in the full stage")
    # Every enemy attack that resolved had a telegraph first, at least its tell long.
    var warns := {}
    for e in of(e1, "warn"):
        warns[e.attack_id] = e
    var resolved := e1.filter(func(e): return e.type == "team_damage" or e.type == "enemy_miss")
    check(resolved.size() > 0 and resolved.all(func(e): return warns.has(e.attack_id) \
        and e.tick >= warns[e.attack_id].end_tick), "every enemy attack resolves after its telegraph")

func test_defeat_keeps_loot():
    var s = BattleSim.new(WaveContent.load_all(), "pine_01", {"first_clear": true})
    NoSkills.legacy(s)     # no heals: three HP is a lost run
    s.team_hp = 3
    play(s, func(_s): pass)
    var r: Dictionary = s.result()
    check(r.outcome == "defeat" and r.reason == "hp", "low HP run is lost")
    check(r.gold == 2 * r.kills + 15 * r.waves_cleared and r.xp == roundi(80 * 0.3 * float(r.waves_cleared) / 4.0) and r.first_clear == "",
        "defeat keeps kill and wave gold, XP for the waves cleared (80 x 30% x share), no win gold or first clear")

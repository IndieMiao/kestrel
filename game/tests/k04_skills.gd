extends SceneTree
# K04 headless tests: formations in the battle sim, the four lead skills and four assists,
# faction pair bonuses and the timed guard shield. Each check names the rule in docs/03.
#   godot --headless --path game --script res://tests/k04_skills.gd
const WaveContent = preload("res://tests/lib/wave_content.gd")  # KES-C-30: old timed-wave stages
const BattleSim = preload("res://src/battle/battle_sim.gd")
const Content = preload("res://src/battle/battle_content.gd")
const TeamRules = preload("res://src/meta/team_rules.gd")
const EnemyRows = preload("res://tests/lib/enemy_rows.gd")
const NEVER := 1000000
const BIG := 99999.0
var failures := 0

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    test_formation_slots()
    test_empty_aid()
    test_normal_attacks_all_four()
    test_penny_lead_bomb()
    test_nick_lead_arc()
    test_storm_pair_jump()
    test_astra_lead_hammer()
    test_astra_aftershock()
    test_aftershock_needs_blast()
    test_bruno_guard_shield()
    test_wing_pair_break()
    test_banner()
    test_lead_skill_ready_and_cd()
    print("K04_SKILLS failures=", failures)
    quit(1 if failures else 0)

# ---- helpers (same shape as tests/k03_battle.gd) ----

func content() -> Dictionary:
    var c: Dictionary = WaveContent.load_all().duplicate(true)
    for id in c.battle.units:
        c.battle.units[id].speed = 0
        EnemyRows.set_cd(c, id, 999)   # enemies never attack unless a test wants it (KES-C-97: their rows)
    return c

func team(lead, left = null, right = null) -> Dictionary:
    return {"lead": lead, "aids": [left, right]}

func bare(t: Dictionary, c: Dictionary = {}, has_guard := true):
    var s = BattleSim.new(c if not c.is_empty() else content(), "pine_01", {"team": t})
    for w in s.waves:
        w.spawned = true
        w.cleared = true
    s.waves.append({"index": s.waves.size(), "at_tick": 0, "units": {}, "pattern": "lanes", "spawned": true,
        "alive": 0, "cleared": false, "has_guard": has_guard})
    s.barrels = []
    s.choice = "test"
    return s

func add(s, uid: String, p: Vector2, hp := BIG) -> Dictionary:
    var m: Dictionary = s._make_enemy(uid, p, s.waves.size() - 1)
    m.hp = hp
    m.cd = NEVER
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

# Normal attacks off for every hero, so only skills deal damage.
func no_normals(s):
    for h in s.heroes:
        h.stats.range = 0.0

# ---- formations ----

func test_formation_slots():
    var s = bare(team("nick", "astra", "bruno"))
    var ids: Array = s.heroes.map(func(h): return h.stats.id)
    check(ids == ["nick", "astra", "bruno"], "heroes in slot order lead, left, right: %s" % [ids])
    check(s.lead.stats.id == "nick" and s.lead_skill.kind == "chain" and s.lead_skill.tag == "arc", "Nick leads with arc")
    var offs: Array = s.heroes.map(func(h): return s.pair(h.stats.offset))
    check(offs == [Vector2(0, -72), Vector2(-82, 42), Vector2(82, 42)],
        "slot offsets stay with the slot, not the hero")
    var b := hero(s, "bruno")
    check(b.stats.speed == 410 and b.stats.range == 80 and b.stats.damage == 24 and b.stats.melee, "Bruno keeps his stats on the right")
    var a := hero(s, "astra")
    check(a.stats.speed == 400 and a.stats.range == 165 and a.stats.damage == 18 and is_equal_approx(a.stats.cd, 0.7) and not a.stats.melee,
        "Astra stats 400 / 165 / 18 / 0.70 s")
    check(s.assists.keys().has("aftershock") and s.assists.keys().has("guard_shield") and s.assists.size() == 2,
        "aids bring their assists only: %s" % [s.assists.keys()])
    check(not s.assists.has("sunder_spark"), "the lead's own assist is off")
    check(s.result().team == {"lead": "nick", "aids": ["astra", "bruno"]}, "result records the team")

func test_empty_aid():
    var s = bare(team("astra", null, "penny"))
    check(s.heroes.size() == 2 and s.heroes[1].stats.id == "penny" and s.heroes[1].slot == 2, "empty left aid: two heroes, Penny on the right")
    var g := add(s, "goblin", s.center + Vector2(0, -150))
    var ev := run(s, 120)
    check(not of(ev, "damage").is_empty() and s.outcome == "", "two-hero squad fights")

func test_normal_attacks_all_four():
    for id in ["bruno", "penny", "nick", "astra"]:
        var s = bare(team(id))
        s.lead_cd = NEVER
        var h := hero(s, id)
        var g := add(s, "goblin", h.p + Vector2(0, -60))
        var ev := run(s, 90)
        var hits := of(ev, "damage", "tag", "normal").filter(func(e): return e.source_id == id)
        check(not hits.is_empty() and hits[0].amount == int(h.stats.damage), "%s normal attack %d" % [id, int(h.stats.damage)])

# ---- lead skills ----

func test_penny_lead_bomb():
    var s = bare(team("penny", "nick", null))
    no_normals(s)
    var c: Vector2 = s.center
    var lone := add(s, "goblin", hero(s, "penny").p + Vector2(0, -30))       # nearest, alone
    var a := add(s, "goblin", c + Vector2(-60, -130))
    var b := add(s, "goblin", c + Vector2(20, -130))
    var d := add(s, "goblin", c + Vector2(-20, -60))
    var far := add(s, "goblin", c + Vector2(-60, -260))                     # outside the circle
    var ev := run(s, 1)
    var sk := of(ev, "skill")
    check(sk.size() == 1 and sk[0].hero == "penny" and sk[0].count == 4, "bomb picks the enemy with most neighbours within 105")
    var tgt: int = sk[0].target
    check(tgt in [a.id, d.id], "bomb target is in the cluster, not the nearest lone enemy")
    check(s.lead_cd == s.ticks(4.0), "lead cooldown 4 s")
    ev = run(s, 21)
    var blast := of(ev, "blast", "kind", "bounce_bomb")
    check(blast.size() == 1 and blast[0].tick == 22, "blast 0.35 s (21 ticks) after the throw")
    var dmg := of(ev, "damage", "tag", "bounce_bomb")
    var hit_ids: Array = dmg.map(func(e): return e.target)
    var tp: Vector2 = sk[0].pos
    for m in [lone, a, b, d, far]:
        var inside: bool = m.p.distance_to(tp) <= 105.0
        check(hit_ids.has(m.id) == inside, "enemy %d hit iff within 105 of the landing spot" % m.id)
    check(dmg.all(func(e): return e.amount == 48), "bomb 48 each")

func test_nick_lead_arc():
    var s = bare(team("nick", "bruno", "penny"))   # wing pair, no storm pair: jump 150
    no_normals(s)
    var n := hero(s, "nick")
    var g0 := add(s, "goblin", s.center + Vector2(0, -130))
    var g1 := add(s, "goblin", g0.p + Vector2(140, 0))
    var g2 := add(s, "goblin", g1.p + Vector2(0, -140))
    var g3 := add(s, "goblin", g2.p + Vector2(-140, 0))
    var ev := run(s, 1)
    var ch := of(ev, "chain")
    check(ch.size() == 1 and ch[0].targets == [g0.id, g1.id, g2.id], "arc: first target then two jumps, nearest unvisited")
    var d := of(ev, "damage", "tag", "arc")
    check(d.map(func(e): return e.amount) == [42, 34, 27], "arc 42, then -20%% per jump: %s" % [d.map(func(e): return e.amount)])
    check(not d.any(func(e): return e.target == g3.id), "arc stops after two jumps")
    var s2 = bare(team("nick", "bruno", "penny"))
    no_normals(s2)
    var h0 := add(s2, "goblin", s2.center + Vector2(0, -130))
    add(s2, "goblin", h0.p + Vector2(170, 0))
    var ev2 := run(s2, 1)
    check(of(ev2, "damage", "tag", "arc").size() == 1, "no storm pair: 170 is beyond the 150 jump")

func test_storm_pair_jump():
    var s = bare(team("nick", "astra", null))
    check(s.faction.active.has("storm") and is_equal_approx(s.jump_mult, 1.2), "Nick + Astra: storm pair active")
    no_normals(s)
    var h0 := add(s, "goblin", s.center + Vector2(0, -130))
    var h1 := add(s, "goblin", h0.p + Vector2(170, 0))
    var ev := run(s, 1)
    check(of(ev, "damage", "tag", "arc").size() == 2 and is_equal_approx(of(ev, "chain")[0].reach, 180.0),
        "storm pair: jump 150 x 1.2 = 180 reaches 170")
    # The pair bonus applies once even with more storm heroes counted.
    var c := content()
    for h in c.roster:
        if h.id == "bruno":
            h.faction = "storm"
    var s3 = BattleSim.new(c, "pine_01", {"team": team("nick", "astra", "bruno")})
    check(is_equal_approx(s3.jump_mult, 1.2) and s3.faction.banner == "storm", "three storm: bonus once, banner")

func test_astra_lead_hammer():
    var s = bare(team("astra", "bruno", "penny"))
    no_normals(s)
    var a := hero(s, "astra")
    var g: Array = []
    g.append(add(s, "goblin", s.center + Vector2(0, -130)))
    g.append(add(s, "goblin", g[0].p + Vector2(130, 0)))
    g.append(add(s, "goblin", g[1].p + Vector2(0, -130)))
    g.append(add(s, "goblin", g[2].p + Vector2(-130, 0)))
    var fifth := add(s, "goblin", s.center + Vector2(-120, -60))
    var ev := run(s, 1)
    var d := of(ev, "damage", "tag", "hammer")
    check(d.map(func(e): return e.amount) == [38, 30, 24, 19], "hammer 38 and three jumps at -20%%: %s" % [d.map(func(e): return e.amount)])
    var first_ids: Array = d.map(func(e): return e.target)
    check(first_ids[0] == g[0].id and first_ids.size() == 4, "first cast starts on the nearest enemy")
    check(not first_ids.has(fifth.id) or first_ids.size() == 4, "at most three extra jumps")
    var missed: Array = [g[0], g[1], g[2], g[3], fifth].filter(func(m): return not first_ids.has(m.id))
    ev = run(s, s.ticks(4.0))
    var d2 := of(ev, "damage", "tag", "hammer")
    check(not d2.is_empty() and d2[0].target == missed[0].id, "next cast starts on an enemy the last cast missed")

func test_astra_aftershock():
    var s = bare(team("penny", "astra", null))
    no_normals(s)
    var c: Vector2 = s.center
    var a := add(s, "goblin", c + Vector2(-30, -120))
    var b := add(s, "goblin", c + Vector2(30, -120))
    var near3 := add(s, "goblin", c + Vector2(0, -260))
    var ev := run(s, 22)
    var af := of(ev, "aftershock")
    check(af.size() == 1 and af[0].hero == "astra", "bomb hit two: aftershock fires once")
    var d := of(ev, "damage", "tag", "aftershock")
    check(d.size() == 2 and d.all(func(e): return e.amount == 20 and e.source_id == "astra"), "two bolts of 20")
    check(s.assists.aftershock.cd == s.ticks(3.0), "aftershock cooldown 3 s")
    # Lone enemy: the blast hits one, no aftershock.
    var s2 = bare(team("penny", "astra", null))
    no_normals(s2)
    add(s2, "goblin", s2.center + Vector2(0, -120))
    check(of(run(s2, 30), "aftershock").is_empty(), "blast hitting one enemy: no aftershock")

func test_aftershock_needs_blast():
    var t := team("bruno", "astra", "nick")
    var s = bare(t)
    var c: Vector2 = s.center
    for i in range(4):
        add(s, "goblin", c + Vector2(-60 + 40 * i, -110))
    var ev := run(s, 600)
    check(not of(ev, "skill").is_empty() and of(ev, "aftershock").is_empty(), "boomerang lead: aftershock never fires")
    check(not TeamRules.assist_triggers(t, s.data, "astra"), "prepare screen marks it: no lead blast")
    check(TeamRules.assist_triggers(team("penny", "astra"), s.data, "astra"), "Penny lead: aftershock can trigger")

func test_bruno_guard_shield():
    var c := content()
    EnemyRows.set_cd(c, "goblin", 0.1)
    var s = bare(team("nick", "bruno", null), c)
    no_normals(s)
    var n := hero(s, "nick")
    var a := add(s, "goblin", s.center + Vector2(0, -130))
    var b := add(s, "goblin", a.p + Vector2(100, 0))
    var ev := run(s, 1)
    var gs := of(ev, "guard_shield")
    var br := hero(s, "bruno")
    # KES-C-59: the two living heroes with the lowest HP ratio get 14 each (here both).
    check(gs.size() == 1 and gs[0].amount == 14 and n.shield == 14 and br.shield == 14 and s.shield == 28,
        "arc hit two enemies: 14 shield on each of the two heroes")
    check(n.timed.size() == 1 and n.timed[0].end_tick == 1 + s.ticks(3.0), "shield lasts 3 s")
    ev = run(s, s.ticks(3.0))
    check(not of(ev, "shield_end").is_empty() and s.shield == 0, "shield expires after 3 s")
    ev = run(s, s.ticks(4.0) - s.ticks(3.0))
    check(not of(ev, "skill").is_empty() and of(ev, "guard_shield").is_empty(), "second cast within 6 s: no shield (cd)")
    ev = run(s, s.ticks(4.0))
    check(of(ev, "guard_shield").size() == 1, "after the 6 s cooldown the next cast shields again")
    # Three heroes: only the two with the lowest HP ratio.
    var s4 = bare(team("nick", "bruno", "penny"), c)
    no_normals(s4)
    hero(s4, "penny").hp = 50
    hero(s4, "bruno").hp = 120
    add(s4, "goblin", s4.center + Vector2(0, -130))
    add(s4, "goblin", s4.center + Vector2(100, -130))
    var gs4 := of(run(s4, 1), "guard_shield")
    check(gs4.size() == 1 and gs4[0].heroes == ["penny", "bruno"] and hero(s4, "nick").shield == 0,
        "three heroes: the two lowest HP ratios (Penny 50%, Bruno 75%) get the shield, Nick not")
    # A single-target cast gives nothing.
    var s2 = bare(team("nick", "bruno", null))
    no_normals(s2)
    add(s2, "goblin", s2.center + Vector2(0, -130))
    check(of(run(s2, 2), "guard_shield").is_empty(), "one enemy hit: no shield")
    # Expiring shield is spent before the non-expiring (regroup) part.
    var s3 = bare(team("nick", "bruno", null))
    var n3 := hero(s3, "nick")
    s3.shield = 10
    s3.add_shield(n3, 18, 60)
    var m := add(s3, "goblin", s3.center)
    s3._strike(m, {"attack_id": "x", "damage": 20}, [n3])
    check(n3.shield == 8 and n3.timed.is_empty() and n3.hp == n3.max_hp, "20 damage: 18 timed then 2 of the rest")

func test_wing_pair_break():
    var s = bare(team("bruno", "penny", "nick"))
    check(s.faction.active.has("wing") and s.break_ticks == s.ticks(4.0), "Bruno + Penny: wing pair, break 3 + 1 s")
    var s2 = bare(team("bruno", "nick", "astra"))
    check(not s2.faction.active.has("wing") and s2.break_ticks == s2.ticks(3.0), "one wing hero: break 3 s")
    s.lead_cd = NEVER
    var gd := add(s, "guard", hero(s, "bruno").p + Vector2(0, -60))
    gd.facing = Vector2.UP          # back turned to Bruno
    gd.face_lock = NEVER
    var ev := run(s, 30)
    var br := of(ev, "sunder")
    check(not br.is_empty() and gd.broken > s.ticks(3.0) - 30, "back hit breaks for the wing length")

func test_banner():
    var c := content()
    for h in c.roster:
        if h.id == "nick":
            h.faction = "wing"
    var f := TeamRules.factions(team("bruno", "penny", "nick"), c)
    check(f.banner == "wing" and f.active.size() == 1, "three wing: banner")
    check(TeamRules.factions(team("bruno", "penny", "nick"), WaveContent.load_all()).banner == "", "default team: no banner")

func test_lead_skill_ready_and_cd():
    for id in ["bruno", "penny", "nick", "astra"]:
        var s = bare(team(id))
        add(s, "guard" if id == "bruno" else "goblin", s.center + Vector2(0, -120))
        var ev := run(s, 1)
        check(of(ev, "skill").size() == 1 and of(ev, "skill")[0].hero == id, "%s lead skill ready on the first tick" % id)
        ev = run(s, s.ticks(4.0) - 1)
        check(of(ev, "skill").is_empty(), "%s waits the 4 s lead cooldown" % id)
        ev = run(s, 1)
        check(of(ev, "skill").size() == 1, "%s casts again at 4 s" % id)
        var s2 = bare(team(id))
        add(s2, "goblin", s2.center + Vector2(0, -300))   # outside the circle
        check(of(run(s2, 30), "skill").is_empty() and s2.lead_cd == 0, "%s: no target in the circle, no cast, no cooldown" % id)

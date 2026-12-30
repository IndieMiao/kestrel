extends SceneTree
# K05a headless tests for 1-2 (pine_02) and the archer: stage layout with flank archers,
# archer approach / stand / aim line, charged volley cadence and size, dodging by moving,
# back attack bonus (archers only), a back hit breaking a charging volley, facing lock
# during the tell, 1-1 untouched by archer data, the 1-1 -> 1-2 flow (下一关, retry,
# per-stage first clear) and the view drawing archer telegraphs without script errors.
# KES-C-116: the chapter's stages are dungeons now (tests/c116_chapter.gd); 1-2 is judged here by the field's 40-kill goal and archers fighting at the start, so this test
# runs on 0.5.0's field (each stage's dungeon block taken out, Content.field_stages, the fallback
# battle.json keeps).
#   godot --headless --path game --script res://tests/k05_battle.gd
const Showcase = preload("res://src/meta/showcase.gd")   # KES-C-122 test seam
const GearSwitch = preload("res://src/meta/gear.gd")   # KES-C-100: the first clear badge only with the new gear off
const WaveContent = preload("res://tests/lib/wave_content.gd")  # KES-C-30: old timed-wave stages
const BattleSim = preload("res://src/battle/battle_sim.gd")
const BattleFlow = preload("res://src/ui/battle_flow.gd")
const Content = preload("res://src/battle/battle_content.gd")
const EnemyRows = preload("res://tests/lib/enemy_rows.gd")
const NoSkills = preload("res://tests/lib/no_skills.gd")
const Heroes = preload("res://src/meta/heroes.gd")
var failures := 0

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    Showcase.off = true     # KES-C-122: the hero show and its 编队 guide are tests/c122_showcase.gd's subject
    run.call_deferred()

func run():
    test_stage_layout()
    test_pine_01_untouched()
    test_archer_approach_and_aim()
    test_volley_cadence_and_hit()
    test_dodge()
    test_back_bonus()
    test_back_interrupt()
    test_facing_lock()
    test_flow_next_stage()
    await test_view_archer()
    print("K05_BATTLE failures=", failures)
    quit(1 if failures else 0)

# ---- helpers (same idea as k03_battle.gd) ----

func content(frozen := true) -> Dictionary:
    var c: Dictionary = WaveContent.load_all().duplicate(true)
    if frozen:
        for id in c.battle.units:
            c.battle.units[id].speed = 0
    return c

# 1-2 with its own waves marked done; tests place enemies into one extra wave.
func bare(c: Dictionary = {}):
    var s = BattleSim.new(c if not c.is_empty() else content(), "pine_02")
    for w in s.waves:
        w.spawned = true
        w.cleared = true
    s.waves.append({"index": s.waves.size(), "at_tick": 0, "units": {}, "pattern": "lanes", "spawned": true,
        "alive": 0, "cleared": false, "has_guard": false})
    s.barrels = []
    s.choice = "test"
    NoSkills.legacy(s)      # KES-C-101: the K05 heroes (no armor, no skills) for the enemy mechanics
    return s

func add(s, uid: String, p: Vector2) -> Dictionary:
    var m: Dictionary = s._make_enemy(uid, p, s.waves.size() - 1)
    s.mobs.append(m)
    s.waves[-1].alive += 1
    return m

func run_ticks(s, n: int) -> Array:
    var out: Array = []
    for i in range(n):
        s.step()
        out.append_array(s.drain_events())
    return out

func of(events: Array, type: String) -> Array:
    return events.filter(func(e): return e.type == type)

# Steps until the enemy starts a telegraph; returns the warn event (or {}).
func next_warn(s, m: Dictionary, max_ticks := 600) -> Dictionary:
    for i in range(max_ticks):
        s.step()
        for e in s.drain_events():
            if e.type == "warn" and e.target == m.id:
                return e
    return {}

# KES-C-97: the archer's unit entry with its two skill rows (abilities.json: archer_shot, the
# volley archer_volley) read back under the field names this test was written with.
func archer_cfg() -> Dictionary:
    var c := WaveContent.load_all()
    var u: Dictionary = c.battle.units.archer.duplicate(true)
    var shot := EnemyRows.slot(c, "archer", -1)
    var v := EnemyRows.slot(c, "archer", 0)
    u.merge({"reach": shot.range, "tell": shot.windup, "radius": shot.radius, "hit": shot.base, "cd": shot.cooldown,
        "volley": {"tell": v.windup, "radius": v.radius, "hit": v.base, "every": v.cast_if.nth.every}}, true)
    return u

# ---- stage ----

func test_stage_layout():
    var s = BattleSim.new(WaveContent.load_all(), "pine_02")
    check(s.waves.size() == 4 and not ("limit_ticks" in s) and s.stage.reward == "fuse", "pine_02: 4 waves, no time limit (KES-C-66), 延时引信")
    check(s.barrels.size() == 2 and s.barrels[0].p == Vector2(200, 600) and s.barrels[1].p == Vector2(540, 810), "pine_02 barrels")
    var l0 := Content.layout(s.bcfg, s.stage.waves[0])
    check(l0.size() == 6 and l0[0][1] == Vector2(324, 820) and l0[1][1] == Vector2(396, 820) and l0[5][1] == Vector2(396, 656),
        "wave 1 is the double-column lanes of 1-1")
    var l1 := Content.layout(s.bcfg, s.stage.waves[1])
    var want := [["guard", Vector2(120, 520)], ["guard", Vector2(240, 520)], ["guard", Vector2(360, 520)],
        ["archer", Vector2(75, 340)], ["archer", Vector2(645, 340)]]
    check(l1 == want, "wave 2: gate shield wall plus two flank archers (%s)" % str(l1))
    check(Content.wave_units(s.stage.waves[1]) == {"guard": 3, "archer": 2}, "extra groups count toward the wave")
    var total := 0
    var archers := 0
    for w in s.waves:
        for id in w.units:
            total += int(w.units[id])
        archers += int(w.units.get("archer", 0))
    check(total == 28 and archers == 8, "28 enemies, 8 archers")
    check(s.waves.map(func(w): return w.has_guard) == [false, true, false, true], "guard waves")
    # The extra group spawns with the wave and its kills clear the wave.
    var c := content()
    var t = BattleSim.new(c, "pine_02")
    t.waves[1].at_tick = 1
    for w in t.waves:
        if w.index != 1:
            w.at_tick = 1000000
    t.step()
    var spawned: Array = of(t.drain_events(), "spawn").map(func(e): return [e.unit, e.pos])
    check(spawned == want, "extra group spawned with the wave")
    check(t.waves[1].alive == 5, "wave 2 alive counts the flank archers")

func test_pine_01_untouched():
    var s = BattleSim.new(WaveContent.load_all())
    for w in s.stage.waves:
        check(not Content.wave_units(w).has("archer") and not w.has("extra"), "1-1 has no archers or extra groups")
    # Non-archer units have no back bonus, so 1-1 damage is unchanged from any side.
    var c := content()
    var b = BattleSim.new(c, "pine_01")
    b.mobs.clear()
    var g: Dictionary = b._make_enemy("goblin", Vector2(360, 600), 0)
    b.mobs.append(g)
    var out: Array = b._apply([b._hit(1, "bruno", g, "normal", 24.0, g.p + Vector2(0, -50))])
    check(out[0].amount == 24 and not out[0].back, "goblin hit from behind: no bonus")

# ---- archer ----

func test_archer_approach_and_aim():
    var u := archer_cfg()
    var s = bare(content(false))
    var m := add(s, "archer", Vector2(360, 300))
    var w := next_warn(s, m)
    check(not w.is_empty(), "archer starts a telegraph")
    var lead: Dictionary = s.heroes[0]
    check(absf(m.p.distance_to(lead.p) - float(u.reach)) < 1.5, "archer stops at reach %d (%.1f)" % [u.reach, m.p.distance_to(lead.p)])
    check(m.p.distance_to(s.center) > s.cfg.radius, "archer stands outside the engage circle (back row)")
    check(w.shape == "circle" and w.from == m.p and w.center == lead.p, "aim line from the bow to the nearest hero's foot")
    check(w.volley == true and w.radius == float(u.volley.radius) and w.damage == int(u.volley.hit), "opening shot is a charged volley")
    check(w.end_tick - w.start_tick == s.ticks(u.volley.tell), "volley tell %.1f s" % u.volley.tell)
    var stand: Vector2 = m.p
    run_ticks(s, 30)
    check(m.p == stand, "archer stands while aiming")
    var ws: Array = s.warnings()
    check(ws.size() == 1 and ws[0].has("from") and ws[0].volley, "warnings() carries the aim line and volley flag")

func test_volley_cadence_and_hit():
    var u := archer_cfg()
    var s = bare()
    var m := add(s, "archer", Vector2(360, 830))
    var shots: Array = []
    var dmg: Array = []
    for i in range(5):
        var w := next_warn(s, m, 1000)
        shots.append([w.get("volley", false), w.end_tick - w.start_tick, w.radius, w.damage])
        var ev := run_ticks(s, w.end_tick - s.tick_count)
        for e in of(ev, "team_damage"):
            dmg.append(e.damage)
    var v := [true, s.ticks(u.volley.tell), float(u.volley.radius), int(u.volley.hit)]
    var n := [false, s.ticks(u.tell), float(u.radius), int(u.hit)]
    check(shots == [v, n, n, v, n], "volley on shots 1 and 4, normal shots between (%s)" % str(shots))
    check(dmg == [30, 15, 15, 30, 15], "standing still eats every shot (%s)" % str(dmg))
    check(s.team_hp == s.max_hp - 105, "team hp after five shots (KES-C-59: each shot on one hero)")

func test_dodge():
    var s = bare()
    var m := add(s, "archer", Vector2(360, 830))
    var w := next_warn(s, m)
    check(w.volley, "volley telegraph up")
    s.set_goal(s.center + Vector2(300, 0))
    var ev := run_ticks(s, w.end_tick - s.tick_count + 1)
    var miss := of(ev, "enemy_miss").filter(func(e): return e.attack_id == w.attack_id)
    check(miss.size() == 1 and of(ev, "team_damage").is_empty() and s.team_hp == s.max_hp, "walking out of the volley circle dodges it")
    for h in s.heroes:
        check(h.p.distance_to(w.center) > w.radius, "every foot left the circle")

func test_back_bonus():
    var u := archer_cfg()
    var s = bare()
    var m := add(s, "archer", Vector2(360, 600))
    m.facing = Vector2.DOWN
    var hit := func(from: Vector2) -> Dictionary:
        m.hp = 1000.0
        return s._apply([s._hit(s._root(), "bruno", m, "normal", 24.0, from)])[0]
    var back: Dictionary = hit.call(m.p + Vector2(0, -60))
    var front: Dictionary = hit.call(m.p + Vector2(0, 60))
    var rear_side: Dictionary = hit.call(m.p + Vector2(60, -10))
    var front_side: Dictionary = hit.call(m.p + Vector2(60, 10))
    check(back.back and back.amount == roundi(24 * float(u.back_bonus)), "back hit x%.1f (%d)" % [u.back_bonus, back.amount])
    check(not front.back and front.amount == 24, "front hit full damage, no bonus")
    check(rear_side.back and not front_side.back, "rear arc is the half behind the facing (back_deg %d)" % u.back_deg)
    # Guards keep their own rule: a back hit breaks armor at full damage, no archer bonus.
    var g := add(s, "guard", Vector2(200, 600))
    g.facing = Vector2.DOWN
    var gr: Dictionary = s._apply([s._hit(s._root(), "bruno", g, "normal", 24.0, g.p + Vector2(0, -60))])[0]
    check(gr.broke and gr.amount == 24 and not gr.back, "guard back hit: armor break, no archer bonus")

func test_back_interrupt():
    var u := archer_cfg()
    var s = bare()
    var m := add(s, "archer", Vector2(360, 830))
    var w := next_warn(s, m)
    check(w.volley, "volley charging")
    var behind: Vector2 = m.p - m.facing * 60
    # A front hit does not break the volley.
    s._apply([s._hit(s._root(), "bruno", m, "normal", 1.0, m.p + m.facing * 60)])
    check(m.tell != null and of(s.drain_events(), "interrupt").is_empty(), "front hit leaves the volley")
    s._apply([s._hit(s._root(), "bruno", m, "normal", 1.0, behind)])
    var ev: Array = s.drain_events()
    check(of(ev, "interrupt").size() == 1 and m.tell == null and m.cd == s.ticks(u.cd), "back hit breaks the volley, cooldown restarts")
    ev = run_ticks(s, w.end_tick - s.tick_count + 2)
    check(of(ev, "team_damage").is_empty() and s.team_hp == s.max_hp and not s.team_hits.has(w.attack_id), "broken volley never lands")
    # A back hit on a normal shot gives the bonus but does not cancel the shot.
    var w2 := next_warn(s, m, 400)
    check(not w2.is_empty() and not w2.get("volley", false), "second shot is a normal one")
    s._apply([s._hit(s._root(), "bruno", m, "normal", 1.0, m.p - m.facing * 60)])
    check(m.tell != null and of(s.drain_events(), "interrupt").is_empty(), "normal shot is not interrupted")
    ev = run_ticks(s, w2.end_tick - s.tick_count)
    check(of(ev, "team_damage").size() == 1, "normal shot still lands")

func test_facing_lock():
    var u := archer_cfg()
    var s = bare()
    var m := add(s, "archer", Vector2(360, 830))
    # Looking away with a long turn lock: the shot itself must turn the archer to its aim.
    m.facing = Vector2.UP
    m.face_lock = 100000
    var w := next_warn(s, m)
    var aimed: Vector2 = m.facing
    check(aimed.is_equal_approx((w.center - m.p).normalized()), "archer faces the spot it aims at")
    s.set_goal(s.center + Vector2(-250, 0))
    run_ticks(s, w.end_tick - s.tick_count - 1)
    check(m.facing == aimed, "facing held for the whole tell")
    run_ticks(s, 2 + s.ticks(u.face_lock))
    var h: Dictionary = s._nearest_hero(m.p)
    check(m.tell == null and m.facing.dot(aimed) < 0.99 and m.facing.dot((h.p - m.p).normalized()) > 0.995,
        "turns to the nearest hero again after the tell")

# ---- flow ----

func center(r: Rect2) -> Vector2:
    return r.get_center()

func test_flow_next_stage():
    var f = BattleFlow.new(Content.field_stages(Content.load_all()))
    check(f.stage_id == "pine_01" and f.first_clear_open("pine_01") and f.first_clear_open("pine_02"), "starts at 1-1")
    var L: Dictionary = f.ui.layout
    var panel := BattleFlow.rect(L.result_panel)
    var pr := BattleFlow.rect(L.result_sub.left)
    var nx := BattleFlow.rect(L.result_main)
    check(panel.encloses(pr) and panel.encloses(nx) and not pr.intersects(nx), "next (main) and retry fit the result panel (KES-C-79)")
    check(pr.size.y >= 96 and nx.size.y >= 96 and pr.size.x >= 96 and nx.size.x >= 96, "result buttons at least 48 dp")
    # Defeat on 1-1: retry only.
    f.quit()
    check(f.overlay == "result" and not f.result_buttons().has("next") and f.next_stage_id() == "", "1-1 defeat: no next stage")
    check(f.press(center(f.result_buttons().retry), 0) == "retry" and f.stage_id == "pine_01", "retry stays on 1-1")
    # Victory on 1-1 (forced): next stage offered.
    f.sim._finish("victory", "clear")
    f.step()
    var m: Dictionary = f.result_model()
    check(f.overlay == "result" and m.next == "pine_02" and m.stage_label == "1-1 冲出营道", "1-1 win offers 1-2")
    check(m.reason_text == "攻破营道" and m.first_clear_name == ("" if GearSwitch.on(f.data) else "双翼徽记"), "1-1 result text unchanged (KES-C-100: no badge with the new gear on)")
    check(f.press(center(f.result_buttons().next) + Vector2(0, -60), 0) == "blocked", "press beside the buttons is swallowed")
    check(f.press(center(f.result_buttons().next), 0) == "next", "next button")
    check(f.stage_id == "pine_02" and f.sim.stage.id == "pine_02" and f.overlay == "" and f.sim.tick_count == 0 and f.runs == 3,
        "1-2 starts fresh")
    check(not f.first_clear_open("pine_01") and f.first_clear_open("pine_02"), "first clear tracked per stage")
    var lv := Heroes.level(f.profile, "bruno", f.data)
    check(f.hud().wave_label == "0/40" and f.hud().hp == roundi(160 * (1 + 0.04 * (lv - 1))),
        "1-2 HUD (KES-C-30: kills toward the goal; KES-C-47: 40; KES-C-59: Bruno alone; KES-C-101: at his level %d, %d)" % [lv, f.hud().hp])
    # Pause -> retry inside 1-2 stays on 1-2.
    f.press(center(BattleFlow.rect(L.pause)), 1)
    f.press(center(BattleFlow.rect(L.panel_buttons.retry)), 1)
    f.press(center(BattleFlow.rect(L.confirm_buttons.yes)), 1)
    check(f.sim.stage.id == "pine_02" and f.overlay == "" and f.runs == 4, "pause retry replays 1-2")
    f.sim._finish("victory", "clear")
    f.step()
    m = f.result_model()
    check(m.stage_label == "1-2 突破盾墙" and m.reason_text == "盾墙已破" and m.first_clear_name == ("" if GearSwitch.on(f.data) else "延时引信"), "1-2 victory result")
    check(m.total == 40 and m.next == "pine_03", "1-2 win: kill goal 40 (KES-C-47), 1-3 next (KES-C-30)")
    check(f.press(center(f.result_buttons().retry), 0) == "retry" and f.sim.stage.id == "pine_02" and f.sim.opts.first_clear == false,
        "replay 1-2 without a second first clear")

func test_view_archer():
    var view = load("res://scenes/battle.tscn").instantiate()
    view.field_stages = true
    view.save_dir = ""   # K06a: in-memory profile, never the player's save
    view.manual = true
    root.add_child(view)
    var f = view.flow
    f.new_run("pine_02")
    view.fx.clear()
    var s = f.sim
    s.field = {}    # KES-C-30: this check places its own archers (no respawning field)
    for w in s.waves:
        w.spawned = true
        w.cleared = true
    s.waves.append({"index": s.waves.size(), "at_tick": 0, "units": {}, "pattern": "lanes", "spawned": true,
        "alive": 0, "cleared": false, "has_guard": false})
    s.choice = "test"
    var a := add(s, "archer", Vector2(200, 820))
    var b := add(s, "archer", Vector2(520, 800))
    next_warn(s, a)
    b.shots = 1   # next shot of b is a normal one
    s._start_tell(b, s.ab("archer_shot"), s.heroes[-1])   # KES-C-47: a new profile fields Bruno alone
    var ws: Array = s.warnings()
    check(ws.size() == 2 and ws.any(func(w): return w.get("volley", false)) and ws.any(func(w): return not w.get("volley", false)),
        "one volley and one normal archer telegraph up")
    var n: int = view.draw_count
    await process_frame
    await process_frame
    check(view.draw_count > n and view.layer_log.size() == view.layers().size(), "view draws archer telegraphs")
    view.free()

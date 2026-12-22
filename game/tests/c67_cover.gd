extends SceneTree
# KES-C-67 cover against the boss's whole-field attacks (battle.json boss_kits.*.cover):
# rocks rise at random spots on both boss stages, never on a hero, the rally point, the boss,
# its route, an enemy, a barrel or a rivet, each after a gold hint; a whole-field warning keeps
# the rocks standing when it starts, a hero behind one (BattleSim.covered) is spared, the rest
# are hit; the rocks crumble when it lands and a new set rises later; the boss holds its
# barrage until a set stands; the rivet trial's time-out is covered the same way. The view
# draws hints, rocks and the shelters cut out of the red. Scripted 1-3 runs without level-ups,
# gear or team levels (Bruno + Penny, the team a new profile has there) show a route that wins
# by walking, and hiding behind rocks against standing in the open during barrages.
#   godot --headless --path game --script res://tests/c67_cover.gd
const BattleSim = preload("res://src/battle/battle_sim.gd")
const Content = preload("res://src/battle/battle_content.gd")
const Shapes = preload("res://src/ui/shapes.gd")
const Ground = preload("res://src/battle/ground.gd")
const BossFinger = preload("res://tests/lib/boss_finger.gd")
const Finger = preload("res://tests/lib/scripted_finger.gd")
const Play = preload("res://tests/lib/c39_play.gd")
const NEVER := 1000000
const SEEDS := 40
const RUN_SEEDS := 8
const DELAYS := [0, 9, 18]
var failures := 0

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    run.call_deferred()

func run():
    test_data()
    test_covered()
    test_shelter_shape()
    for stage_id in ["pine_03", "pine_05"]:
        test_placement(stage_id)
    test_field_spawns_avoid_rocks()
    test_barrage_waits()
    test_barrage_shelter()
    test_trial_timeout()
    test_last_phase()
    test_refresh_on_arrive()
    await test_view()
    test_runs()
    print("C67_COVER failures=", failures)
    quit(1 if failures else 0)

# ---- data ----

func test_data():
    var c := Content.load_all()
    for st in c.battle.stages:
        if not st.field.has("boss"):
            continue
        var kit: Dictionary = c.battle.boss_kits[st.field.boss.kit]
        check(kit.has("cover"), "%s: the boss kit has rocks" % st.id)
        check(not kit.skills.barrage.has("safe_sets"), "%s: rocks replace the barrage's safe circles" % st.id)
        check(kit.phases.any(func(ph): return ph.rotation.has("barrage")), "%s: the boss still casts its barrage" % st.id)

# ---- geometry ----

func rock(center: Vector2, r := 60.0, far := 600.0, widen := 0.4) -> Dictionary:
    return {"center": center, "radius": r, "far": far, "widen": widen}

func test_covered():
    var b := Vector2(360, 300)
    var c := rock(Vector2(360, 500), 60.0, 200.0 + 300.0)
    check(BattleSim.covered(b, c, Vector2(360, 500)), "on the rock itself is covered")
    check(BattleSim.covered(b, c, Vector2(400, 470)), "inside the rock's circle, boss side, is covered")
    check(BattleSim.covered(b, c, Vector2(360, 700)), "straight behind the rock is covered")
    check(BattleSim.covered(b, c, Vector2(360 + 60 + 0.4 * 200 - 2, 700)), "the shelter widens behind the rock")
    check(not BattleSim.covered(b, c, Vector2(360 + 60 + 0.4 * 200 + 3, 700)), "past the widening edge is open")
    check(not BattleSim.covered(b, c, Vector2(360, 420)), "between the boss and the rock is open")
    check(not BattleSim.covered(b, c, Vector2(440, 500)), "beside the rock is open")
    check(BattleSim.covered(b, c, Vector2(360, 798)) and not BattleSim.covered(b, c, Vector2(360, 803)), "the shelter ends far from the boss")
    var w := {"shape": "field", "cover_from": b, "covers": [c]}
    check(not BattleSim.in_danger(w, Vector2(360, 700)) and BattleSim.in_danger(w, Vector2(100, 700)),
        "a whole-field warning spares the shelter only")
    check(BattleSim.in_danger({"shape": "field"}, Vector2(360, 700)), "a whole-field warning without rocks hits everywhere")

# The drawn shelter (Shapes.shelter, screen) matches the sim's: a point well inside the sim's
# shelter is inside the polygon, a point well outside is outside.
func test_shelter_shape():
    var cfg: Dictionary = Content.load_all().follow
    var cases := [[Vector2(360, 300), Vector2(360, 520)], [Vector2(490, 780), Vector2(300, 950)], [Vector2(230, 780), Vector2(520, 600)]]
    var bad := 0
    var n := 0
    for cs in cases:
        var b: Vector2 = cs[0]
        var c := rock(cs[1], 60.0, b.distance_to(cs[1]) + 300.0)
        var poly := Shapes.shelter(cfg, b, c)
        var inner := rock(cs[1], 56.0, float(c.far) - 4.0)
        var outer := rock(cs[1], 64.0, float(c.far) + 4.0, 0.4)
        for x in range(0, 721, 15):
            for y in range(0, 1381, 15):
                var p := Vector2(x, y)
                var inside := Geometry2D.is_point_in_polygon(Ground.to_screen(cfg, p), poly)
                if BattleSim.covered(b, inner, p):
                    n += 1
                    bad += 0 if inside else 1
                elif not BattleSim.covered(b, outer, p):
                    n += 1
                    bad += 1 if inside else 0
    check(n > 1000 and bad == 0, "drawn shelter matches the sim (%d of %d points off)" % [bad, n])

# ---- placement ----

func sim_of(stage_id: String, seed: int, opts := {}):
    var o := {"seed": seed, "upgrades": false}
    o.merge(opts, true)
    return BattleSim.new({}, stage_id, o)

func angle_off(a: Vector2, b: Vector2) -> float:
    return absf(rad_to_deg(a.angle_to(b)))

func test_placement(stage_id: String):
    var sets := {}
    var worst := ""
    var full := 0
    var side := 0
    var total := 0
    for seed in range(1, SEEDS + 1):
        var s = sim_of(stage_id, seed)
        s.step()
        var ev: Array = s.drain_events()
        var cc: Dictionary = s.cover_cfg()
        var b = s.find_mob(s.boss_id)
        var warns := ev.filter(func(e): return e.type == "cover_warn")
        check(s.covers.size() >= 2 and s.covers.size() <= int(cc.count) and warns.size() == s.covers.size(),
            "%s seed %d: 2..%d rocks announced (%d)" % [stage_id, seed, int(cc.count), s.covers.size()])
        full += 1 if s.covers.size() == int(cc.count) else 0
        var key := []
        for c in s.covers:
            var p: Vector2 = c.p
            key.append(p.round())
            var why := []
            var d: float = p.distance_to(b.p)
            if d < float(cc.ring[0]) - 0.01 or d > float(cc.ring[1]) + 0.01:
                why.append("ring %.0f" % d)
            total += 1
            side += 1 if angle_off(s.center - b.p, p - b.p) <= float(cc.spread_deg) + 0.01 else 0
            if p.x < cc.area[0] or p.y < cc.area[1] or p.x > cc.area[2] or p.y > cc.area[3]:
                why.append("out of the area")
            var r := float(c.radius)
            var clear := float(cc.clear)
            if s.heroes.any(func(h): return h.p.distance_to(p) < r + clear) or s.center.distance_to(p) < r + clear:
                why.append("on the squad")
            if s.path_dist(p) < r + clear:
                why.append("on the boss route")
            if s.mobs.any(func(m): return m.p.distance_to(p) < r + clear):
                why.append("on an enemy")
            if s.barrels.any(func(x): return x.p.distance_to(p) < r + clear):
                why.append("on a barrel")
            var t: Dictionary = s.unit(b).trial
            if t.rivets.any(func(q): return Vector2(q[0], q[1]).distance_to(p) < r + clear + float(t.rivet_radius)):
                why.append("on a rivet")
            if s.covers.any(func(o): return o.id != c.id and o.p.distance_to(p) < float(cc.gap)):
                why.append("too close to another rock")
            if c.state != "hint" or int(c.up_tick) - int(c.start_tick) != s.ticks(float(cc.hint_sec)):
                why.append("no hint")
            if not why.is_empty():
                worst = "%s seed %d rock %s: %s" % [stage_id, seed, p, ", ".join(why)]
        sets[str(key)] = true
        var again = sim_of(stage_id, seed)
        again.step()
        check(again.covers.map(func(c): return c.p) == s.covers.map(func(c): return c.p), "%s seed %d: same seed, same rocks" % [stage_id, seed])
        var ups := 0
        for i in range(s.ticks(float(cc.hint_sec)) + 1):
            s.step()
            ups += s.drain_events().filter(func(e): return e.type == "cover_up").size()
        check(ups == s.covers.size() and s.covers_ready(), "%s seed %d: every rock rises after its hint" % [stage_id, seed])
    check(worst == "", "rocks keep clear of everything (%s)" % worst)
    check(sets.size() >= SEEDS * 3 / 4, "%s: rocks land in different spots run to run (%d sets of %d)" % [stage_id, sets.size(), SEEDS])
    check(full >= SEEDS * 3 / 4, "%s: usually the full set (%d of %d)" % [stage_id, full, SEEDS])
    check(side >= total * 3 / 5, "%s: rocks mostly on the squad's side of the boss (%d of %d)" % [stage_id, side, total])
    print("C67_PLACE %s seeds=%d distinct=%d full_sets=%d squad_side=%d/%d" % [stage_id, SEEDS, sets.size(), full, side, total])

func test_field_spawns_avoid_rocks():
    var bad := 0
    for seed in range(1, 11):
        var s = sim_of("pine_03", seed)
        for i in range(600):
            s.step()
            for e in s.drain_events():
                if e.type == "spawn" and not e.get("boss", false) and not e.get("summoned", false):
                    if s.covers.any(func(c): return c.p.distance_to(e.pos) < float(c.radius) + 30.0):
                        bad += 1
    check(bad == 0, "field enemies never spawn on a rock (%d did)" % bad)

# ---- the barrage ----

# 1-3 with only the boss, which casts rotation; heroes never attack.
func boss_only(rotation: Array, seed := 3):
    var s = sim_of("pine_03", seed)
    s.field.initial = 0
    s.field.cap = 0
    s.barrels = []
    s.kit = s.kit.duplicate(true)
    for ph in s.kit.phases:
        ph.rotation = rotation
    s.step()
    s.lead_cd = NEVER
    for h in s.heroes:
        h.cd = NEVER
    return s

func place(s, c: Vector2):
    s.center = c
    s.goal = c
    for h in s.heroes:
        h.p = c + s.pair(h.stats.offset)
        h.target = s.NO_TARGET

func boss_of(s) -> Dictionary:
    return s.find_mob(s.boss_id)

# The squad stands in reach under the boss from the first tick: the barrage still waits for the rocks.
func test_barrage_waits():
    var s = boss_only(["barrage"])
    place(s, boss_of(s).p + Vector2(0, 265))
    var up := -1
    var warn := -1
    for i in range(400):
        s.step()
        for e in s.drain_events():
            if e.type == "cover_up" and up < 0:
                up = s.tick_count
            if e.type == "warn" and e.get("skill", "") == "barrage" and warn < 0:
                warn = s.tick_count
        if warn >= 0:
            break
    check(up > 0 and warn >= up, "the boss holds its barrage until the rocks stand (rocks up %d, barrage %d)" % [up, warn])

# Two heroes behind a rock, one in the open: only the one in the open is hit; then the rocks
# crumble and a new set rises respawn_sec + hint_sec later.
func test_barrage_shelter():
    var s = boss_only(["barrage"])
    place(s, boss_of(s).p + Vector2(0, 265))
    var w := {}
    for i in range(400):
        s.step()
        for e in s.drain_events():
            if e.type == "warn" and e.get("skill", "") == "barrage":
                w = e
        if not w.is_empty():
            break
    check(not w.is_empty() and w.covers.size() == int(s.cover_cfg().count), "the barrage keeps every standing rock")
    if w.is_empty():
        return
    var c: Dictionary = w.covers[0]
    var u: Vector2 = (c.center - w.cover_from).normalized()
    var hide: Vector2 = c.center + u * (float(c.radius) + 70.0)
    var open: Vector2 = Vector2(clampf(c.center.x + 300.0 * (1.0 if c.center.x < 360.0 else -1.0), 120, 600), c.center.y)
    for k in range(40):
        if not w.covers.any(func(x): return BattleSim.covered(w.cover_from, x, open) or x.center.distance_to(open) < 120):
            break
        open.y = fmod(open.y + 97.0, 900.0) + 240.0
    s.heroes[0].p = hide
    s.heroes[1].p = hide + Vector2(0, 30)
    s.heroes[2].p = open
    s.center = hide
    s.goal = hide
    var hurt := {}
    var crumbled := 0
    var land := -1
    for i in range(300):
        for h in s.heroes:
            h.target = s.NO_TARGET
        s.heroes[0].p = hide
        s.heroes[1].p = hide + Vector2(0, 30)
        s.heroes[2].p = open
        s.step()
        for e in s.drain_events():
            if e.type == "team_damage" and e.attack_id == w.attack_id:
                hurt[str(e.get("hero", ""))] = int(e.damage) + int(e.absorbed)
            if e.type == "cover_break":
                crumbled += 1
            if e.type == "boss_barrage":
                land = s.tick_count
        if land >= 0:
            break
    var ids: Array = s.heroes.map(func(h): return str(h.stats.id))
    check(hurt.size() == 1 and hurt.has(ids[2]), "only the hero in the open is hit (%s)" % str(hurt))
    check(crumbled == w.covers.size() and s.covers.is_empty(), "the rocks crumble when the barrage lands")
    var cc: Dictionary = s.cover_cfg()
    var warned := -1
    var rose := -1
    for i in range(400):
        s.step()
        for e in s.drain_events():
            if e.type == "cover_warn" and warned < 0:
                warned = s.tick_count
            if e.type == "cover_up" and rose < 0:
                rose = s.tick_count
        if rose >= 0:
            break
    check(warned - land == s.ticks(float(cc.respawn_sec)) and rose - warned == s.ticks(float(cc.hint_sec)),
        "a new set is announced respawn_sec later and rises after its hint (%d, %d)" % [warned - land, rose - warned])

# The rivet trial's whole-field time-out spares heroes behind a rock too.
func test_trial_timeout():
    var s = boss_only(["trial"])
    for i in range(s.ticks(float(s.cover_cfg().hint_sec)) + 2):
        s.step()
    place(s, boss_of(s).p + Vector2(0, 265))
    var fail := {}
    for i in range(900):
        var b: Dictionary = boss_of(s)
        if b.trial != null and b.trial.fail != null:
            fail = b.trial.fail
            break
        s.step()
        s.drain_events()
    check(not fail.is_empty() and fail.covers.size() >= 1, "the trial's time-out keeps the standing rocks")
    if fail.is_empty() or fail.covers.is_empty():
        return
    var c: Dictionary = fail.covers[0]
    var hide: Vector2 = c.center + (c.center - fail.cover_from).normalized() * (float(c.radius) + 60.0)
    var open: Vector2 = hide + (c.center - fail.cover_from).normalized().orthogonal() * 260.0
    var hurt := {}
    for i in range(120):
        s.heroes[0].p = hide
        s.heroes[1].p = hide
        s.heroes[2].p = open
        s.step()
        for e in s.drain_events():
            if e.type == "team_damage" and e.attack_id == fail.attack_id:
                hurt[str(e.get("hero", ""))] = true
        if boss_of(s).trial == null:
            break
    check(hurt.size() == 1 and hurt.has(str(s.heroes[2].stats.id)) and s.covers.is_empty(),
        "trial time-out: only the hero in the open is hit, the rocks crumble (%s)" % str(hurt))

# The last phase (phases[i].cover) puts up fewer rocks.
func test_last_phase():
    var s = boss_only(["slam"])
    var b: Dictionary = boss_of(s)
    var last: int = s.kit.phases.size() - 1
    b.phase = last
    s.covers.clear()
    s._cover_place()
    var want := int(s.kit.cover.duplicate(true).merged(s.kit.phases[last].get("cover", {}), true).count)
    check(s.covers.size() == want and want < int(s.kit.cover.count), "the last phase puts up %d rocks (%d)" % [want, s.covers.size()])

# The walking boss reaches its next spot: the old rocks crumble and a new set is announced there.
func test_refresh_on_arrive():
    var s = boss_only(["slam"])
    for i in range(s.ticks(float(s.cover_cfg().hint_sec)) + 2):
        s.step()
    var old: Array = s.covers.map(func(c): return c.id)
    var b: Dictionary = boss_of(s)
    b.since_move = 99
    var broke := []
    var warned := []
    var arrived := false
    for i in range(1200):
        s.step()
        for e in s.drain_events():
            if e.type == "boss_arrive":
                arrived = true
            if e.type == "cover_break":
                broke.append(e.cover)
            if e.type == "cover_warn" and arrived:
                warned.append(e.cover)
        if arrived:
            break
    check(arrived and broke == old and warned.size() == s.covers.size() and s.covers.size() >= 2
        and s.covers.all(func(c): return c.state == "hint" and float(c.p.distance_to(b.p)) <= float(s.cover_cfg().ring[1]) + 0.01),
        "on reaching its next spot the boss gets a new set of rocks around it (%s -> %s)" % [old, warned])

# ---- view ----

func test_view():
    var view = load("res://scenes/battle.tscn").instantiate()
    view.save_dir = ""
    view.manual = true
    root.add_child(view)
    var f = view.flow
    f.new_run("pine_03")
    view.tick(1.0 / 60)
    var s = f.sim
    s.up.on = false
    s.kit = s.kit.duplicate(true)
    for ph in s.kit.phases:
        ph.rotation = ["barrage"]
    s.lead_cd = NEVER
    for h in s.heroes:
        h.cd = NEVER
    s.team_hp = 99999
    await process_frame
    check(s.covers.size() >= 2 and s.covers.all(func(c): return c.state == "hint") and view.layer_log.size() == view.LAYERS.size(),
        "rock hints drawn")
    for i in range(200):
        view.tick(1.0 / 60)
        if s.covers.any(func(c): return c.state == "up"):
            break
    await process_frame      # the frame a rock starts to rise
    check(s.covers_ready() and view.layer_log.size() == view.LAYERS.size(), "rocks drawn as they rise")
    place(s, boss_of(s).p + Vector2(0, 265))
    var warned := false
    for i in range(400):
        view.tick(1.0 / 60)
        var b: Dictionary = boss_of(s)
        if b.tell != null:
            warned = true
            break
    await process_frame
    var w: Array = s.warnings().filter(func(x): return x.shape == "field")
    check(warned and not w.is_empty() and view.holes(w[0]).size() == w[0].covers.size() and view.layer_log.size() == view.LAYERS.size(),
        "rocks and their shelters drawn under the barrage")
    f.low_fx = true
    view.tick(1.0 / 60)
    await process_frame
    check(view.layer_log.size() == view.LAYERS.size(), "low effects: rocks and shelters drawn")
    f.low_fx = false
    for i in range(200):
        view.tick(1.0 / 60)
        if boss_of(s).tell == null:
            break
    await process_frame
    check(s.covers.is_empty() and view.layer_log.size() == view.LAYERS.size(), "rocks crumble on screen")
    view.free()

# ---- scripted runs (KES-C-67 acceptance) ----

# One 1-3 run of a new profile's team without level-ups, gear or team levels. hide: dodge with
# tests/lib/boss_finger.gd (hide behind rocks); open: the same finger that ignores whole-field
# warnings (stays in the open during barrages and trial time-outs).
func play(seed: int, seen: int, hide: bool) -> Dictionary:
    var s = BattleSim.new({}, "pine_03", {"seed": seed, "upgrades": false, "team": Play.stage_team("pine_03")})
    var st := {"barrages": 0, "barrage_hits": 0, "spared": 0}
    var queue: Array = []
    while s.outcome == "" and s.tick_count < 9000:
        var g
        if hide:
            g = BossFinger.dodge(s, seen)
        else:
            var b = s.find_mob(s.boss_id)
            var field: bool = b != null and b.tell != null and b.tell.shape == "field"
            g = BossFinger.stand(s) if field else BossFinger.dodge(s, seen)
        queue.append(g)
        if queue.size() > seen:
            var q = queue.pop_front()
            if q == null:
                s.release()
            else:
                s.set_goal(q)
        s.step()
        for e in s.drain_events():
            if e.type == "warn" and e.get("skill", "") == "barrage":
                st.barrages += 1
            if e.type == "team_damage" and e.get("skill", "") == "barrage":
                st.barrage_hits += 1
    var r: Dictionary = s.result()
    r.merge(st)
    r["max_hp"] = s.max_hp
    r["heroes"] = s.heroes.size()
    return r

func test_runs():
    var team := Play.stage_team("pine_03")
    for hide in [true, false]:
        var rows: Array = []
        for seen in DELAYS:
            for seed in range(1, RUN_SEEDS + 1):
                var r := play(seed, seen, hide)
                rows.append(r)
                print("C67_RUN %s delay=%.2fs seed=%d outcome=%s reason=%s time=%.2fs hp=%d/%d barrages=%d barrage_hits=%d" % [
                    "hide" if hide else "open", seen / 60.0, seed, r.outcome, r.reason, r.time, r.hp, r.max_hp, r.barrages, r.barrage_hits])
        var wins := rows.filter(func(x): return x.outcome == "victory")
        var casts := 0
        var hits := 0
        for x in rows:
            casts += int(x.barrages)
            hits += int(x.barrage_hits)
        var tm := 0.0
        var hp := 0.0
        for x in wins:
            tm += float(x.time)
            hp += float(x.hp) / float(x.max_hp)
        var n := maxi(1, wins.size())
        print("C67_RATE %s team=%s level=1 gear=none upgrades=off clears=%d/%d avg_win_time=%.1fs avg_win_hp=%.0f%% barrages=%d hero_hits=%d hits_per_barrage=%.2f" % [
            "hide" if hide else "open", "+".join(Play.TeamRules.slots(team).filter(func(x): return x != null)), wins.size(), rows.size(),
            tm / n, 100.0 * hp / n, casts, hits, float(hits) / maxf(1.0, casts)])
        if hide:
            check(wins.size() >= rows.size() - 1, "1-3 without level-ups or gear: walking and hiding wins (%d/%d)" % [wins.size(), rows.size()])
            check(float(hits) / maxf(1.0, casts) <= 0.2, "hiding behind rocks dodges barrages (%.2f hero hits each)" % (float(hits) / maxf(1.0, casts)))
        else:
            check(float(hits) / maxf(1.0, casts) >= 1.0, "standing in the open, a barrage hits the squad (%.2f hero hits each)" % (float(hits) / maxf(1.0, casts)))

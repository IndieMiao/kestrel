extends SceneTree
# KES-C-31 1-3 boss kit on the shipped data (game/data/battle.json boss_kits.pine_ogre):
# at least three different red-warned skills (slam, summon, barrage with rocks to hide behind
# (KES-C-67, was safe circles), sweep) plus the rivet trial weak point, each dodged by walking out; phases by HP ratio
# change the rotation, call off the open warning, roar and raise a banner; the boss's death
# plays its show (others scatter, nothing hurts, nothing spawns) before the victory, whose
# time stops at the killing blow. Scripted 1-3 runs compare standing under the boss (tank)
# with dodging (dodge) and print one line per run plus a summary for STATUS.md.
# KES-C-51: the boss opens mid-field and walks its route (field.boss.path) in order after a
# hint, never while a warning is up and never toward a hero (test_walk).
# KES-C-116: the chapter's stages are dungeons now (tests/c116_chapter.gd); this is the field kit
# (route walk, battle-map cover and rivets), so the flow and view parts run on 0.5.0's field (each
# stage's dungeon block taken out, Content.field_stages, the fallback battle.json keeps).
#   godot --headless --path game --script res://tests/c31_boss.gd
const BattleSim = preload("res://src/battle/battle_sim.gd")
const BattleFlow = preload("res://src/ui/battle_flow.gd")
const Content = preload("res://src/battle/battle_content.gd")
const BossFinger = preload("res://tests/lib/boss_finger.gd")
const LevelUp = preload("res://tests/lib/levelup.gd")
const BossRoom = preload("res://tests/lib/boss_room.gd")
const Slots = preload("res://tests/lib/slots.gd")
const NoSkills = preload("res://tests/lib/no_skills.gd")   # KES-C-101: skills off for mechanics checks
const MAX_TICKS := 6900   # KES-C-51: past the 1-3 limit (110 s); the walking boss makes the fight longer
const DELAYS := [0, 9, 18]
const CHOICES := ["first", "defense"]   # KES-C-32 level-up picks (tests/lib/levelup.gd), was the wave choice
const GEARS := [[], ["twin"]]
const NEVER := 1000000
var failures := 0

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    run.call_deferred()

func run():
    test_data()
    for sid in ["slam", "summon", "barrage", "sweep"]:
        test_skill(sid)
    test_summon_minions()
    test_trial_in_kit()
    test_phases()
    test_phase_cancels_warning()
    test_walk("pine_03")
    test_walk("pine_05")
    test_walk_pauses()
    test_death_show()
    test_flow_death()
    test_glyphs()
    await test_view()
    await test_room("pine_03")
    await test_room("pine_05")
    test_runs()
    print("C31_BOSS failures=", failures)
    quit(1 if failures else 0)

func test_data():
    var c := Content.load_all()
    var st := Content.find_stage(c.battle, "pine_03")
    var kit: Dictionary = c.battle.boss_kits[st.field.boss.kit]
    var skills := {}
    for ph in kit.phases:
        for sid in ph.rotation:
            if sid != "trial":
                skills[sid] = true
    check(skills.size() >= 3, "at least three boss skills besides the trial (%s)" % str(skills.keys()))
    check(kit.phases.size() >= 2, "at least two phases")
    for i in range(1, kit.phases.size()):
        check(float(kit.phases[i].below) < (1.0 if i == 1 else float(kit.phases[i - 1].below)), "phase %d threshold falls" % i)
        check(kit.phases[i].rotation != kit.phases[i - 1].rotation, "phase %d changes the skill mix" % i)
    for ph in kit.phases:
        check(ph.rotation.has("trial"), "every phase keeps the rivet trial weak point")

# ---- one skill at a time ----

# 1-3 with only the boss (no field enemies, no barrels); heroes do not attack unless asked.
func boss_only(rotation: Array = [], attack := false):
    var s = BattleSim.new({}, "pine_03", {"upgrades": false})   # KES-C-32: boss mechanics only, no level-ups
    s.field.initial = 0
    s.field.cap = 0
    s.barrels = []
    s.kit = s.kit.duplicate(true)
    if not rotation.is_empty():
        for ph in s.kit.phases:
            ph.rotation = rotation
    s.step()
    if not attack:
        NoSkills.legacy(s)
        for h in s.heroes:
            h.cd = NEVER
    place(s, under(s))
    return s

# KES-C-51: the squad's test spot, as far under the boss as it stood before the boss moved
# down (265 below it).
func under(s) -> Vector2:
    return boss_of(s).p + Vector2(0, 265)

func place(s, c: Vector2):
    s.center = c
    s.goal = c
    for h in s.heroes:
        h.p = c + s.pair(h.stats.offset)
        h.target = s.NO_TARGET

func boss_of(s) -> Dictionary:
    return s.find_mob(s.boss_id)

# Steps until the boss warns with skill sid; returns the warn event ({} if none).
func wait_warn(s, sid: String, limit := 600) -> Dictionary:
    for i in range(limit):
        s.step()
        for e in s.drain_events():
            if e.type == "warn" and e.target == s.boss_id and e.get("skill", "") == sid:
                return e
    return {}

# Steps until attack_id resolves; returns "team_damage", "enemy_miss" or "". KES-C-59:
# resolved_hits counts the heroes it hurt (one team_damage each, all on that tick).
var resolved_hits := 0
var resolved_damage := 0
var resolved_capped := true

func resolve(s, attack_id: String, dodge: bool, limit := 400) -> String:
    resolved_hits = 0
    resolved_damage = 0
    resolved_capped = true
    for i in range(limit):
        if dodge:
            var ws := BossFinger.threats(s, 0)
            if not ws.is_empty():
                s.set_goal(BossFinger.escape(s, ws))
        s.step()
        var got := ""
        for e in s.drain_events():
            if e.get("attack_id", "") == attack_id and e.type in ["team_damage", "enemy_miss"]:
                got = e.type
                resolved_hits += 1 if e.type == "team_damage" else 0
                if e.type == "team_damage":
                    resolved_capped = resolved_capped and int(e.damage) + int(e.absorbed) <= int(e.max_hp)
                    resolved_damage += int(e.max_hp) - int(e.hp)     # the HP it cost (heroes start full here)
        if got != "":
            return got
    return ""

func test_skill(sid: String):
    for dodge in [false, true]:
        var s = boss_only([sid])
        var w := wait_warn(s, sid)
        check(not w.is_empty(), "%s: the boss warns first" % sid)
        if w.is_empty():
            return
        check(int(w.end_tick) - int(w.start_tick) >= s.ticks(0.8), "%s: warning at least 0.8 s before it lands" % sid)
        var ws: Array = s.warnings().filter(func(x): return x.get("attack_id", "") == w.attack_id)
        var parts := {"slam": 1, "summon": s.heroes.size(), "barrage": 1, "sweep": int(s.ab(s.kit.skills.sweep).count)}
        check(ws.size() == parts[sid], "%s: %d red areas drawn (%d)" % [sid, parts[sid], ws.size()])
        if sid == "barrage":
            # KES-C-67: rocks to hide behind instead of safe circles (tests/c67_cover.gd).
            check(ws[0].shape == "field" and (ws[0].get("safe", []).size() >= 1 or ws[0].get("covers", []).size() >= 1),
                "barrage: whole field with safe circles or rocks")
        var at: Vector2 = boss_of(s).p
        var got := resolve(s, w.attack_id, dodge)
        var hp_left: int = s.team_hp
        if dodge:
            check(got == "enemy_miss" and hp_left == s.max_hp, "%s: walking out dodges it (%s)" % [sid, got])
        else:
            # KES-C-59: every hero inside takes it once (a summon circle sits under each hero;
            # a barrage spares whoever happens to stand behind a rock).
            var want := {"slam": -1, "summon": s.heroes.size(), "barrage": -1, "sweep": -1}
            # KES-C-101: a hero with less HP left than the hit loses only what it has (1-3's boss hits
            # harder since the recalibration, so 100 HP Nick falls to a 104 barrage).
            var each: Array = s.heroes.map(func(h): return mini(int(h.max_hp), int(w.damage)))
            check(got == "team_damage" and hp_left == s.max_hp - resolved_damage and resolved_damage <= int(w.damage) * resolved_hits
                and resolved_damage >= each.min() * resolved_hits and (want[sid] < 0 or resolved_hits == want[sid]),
                "%s: standing still takes %d on each of %d heroes (%s; lost %d of %d, %s)" % [sid, int(w.damage), resolved_hits, got, s.max_hp - hp_left, resolved_damage, each])
        check(boss_of(s).p == at and at == s.boss_path[0], "%s: the boss stands on its spot while the warning is up" % sid)

func test_summon_minions():
    var s = boss_only(["summon"])
    var w := wait_warn(s, "summon")
    var spots: Array = s.warnings().map(func(x): return x.center)
    var spawned: Array = []
    for i in range(200):
        s.step()
        for e in s.drain_events():
            if e.type == "spawn" and e.get("summoned", false):
                spawned.append(e)
        if not spawned.is_empty():
            break
    check(spawned.size() == spots.size() and spawned.all(func(e): return e.unit == "goblin"), "summon: one goblin per circle (%d)" % spawned.size())
    check(spawned.all(func(e): return spots.any(func(p): return p.distance_to(e.pos) < 1.0)), "summon: minions where the circles were")

# The K05b rivet trial is the kit's weak point: rally point on both rivets -> stun x1.5.
func test_trial_in_kit():
    var s = boss_only(["trial"])
    var started := false
    for i in range(300):
        s.step()
        if s.drain_events().any(func(e): return e.type == "trial_start"):
            started = true
            break
    check(started, "trial in the kit rotation opens a rivet trial")
    var b := boss_of(s)
    var stunned := false
    for i in range(400):
        var g = BossFinger.rivet(s)
        if g != null:
            s.set_goal(g)
        s.step()
        if s.drain_events().any(func(e): return e.type == "stun"):
            stunned = true
            break
    check(stunned and b.stun > 0 and is_equal_approx(s._defense(b, Vector2(360, 400), false, false)[0], 1.0 + float(s.data.buffs.buffs.ogre_down.effects[1].add)),
        "breaking both rivets stuns the kit boss and exposes it")

func test_phases():
    var s = boss_only()
    var b := boss_of(s)
    var k: Dictionary = s.kit
    check(int(b.phase) == 0, "phase 1 at full HP")
    b.hp = b.max_hp * (float(k.phases[1].below) + 0.01)
    s.step()
    check(int(b.phase) == 0, "above the threshold: still phase 1")
    b.hp = b.max_hp * float(k.phases[1].below)
    s.step()
    var ev: Array = s.drain_events()
    var pe: Array = ev.filter(func(e): return e.type == "boss_phase")
    check(int(b.phase) == 1 and pe.size() == 1 and int(pe[0].phase) == 1, "at the threshold: phase 2, one banner event")
    check(b.roar > 0 and b.tell == null and int(b.phase_tick) == s.tick_count, "phase change: the boss roars, banner from now")
    var first := str(k.phases[1].rotation[0])
    var w := wait_warn(s, first)
    check(not w.is_empty() and int(w.start_tick) >= int(b.phase_tick) + s.ticks(float(s.ab(k.on_phase).windup)), "after the roar the new rotation opens with %s" % first)
    var c = boss_only()
    var cb := boss_of(c)
    cb.hp = 1.0
    c.step()
    var phases: Array = c.drain_events().filter(func(e): return e.type == "boss_phase")
    check(int(cb.phase) == k.phases.size() - 1 and phases.size() == 1, "a big hit skips straight to the last phase")
    # The mix differs between phases (the data check covers the rotations; here the sim uses them).
    var seen := {}
    for ph in range(k.phases.size()):
        var t = boss_only()
        t.team_hp = 99999      # KES-C-39: rotation order only; the standing squad must outlive six casts
        var tb := boss_of(t)
        if ph > 0:
            tb.hp = tb.max_hp * float(k.phases[ph].below)
            t._boss_phase_check()
        var skills := []
        for i in range(3000):
            t.step()
            for e in t.drain_events():
                if e.type == "warn" and e.target == t.boss_id and e.has("skill") and e.skill != "aftershock":
                    skills.append(str(e.skill))
                if e.type == "trial_start":
                    skills.append("trial")
            if skills.size() >= k.phases[ph].rotation.size():
                break
            if tb.trial != null and tb.trial.fail == null:
                tb.trial.end_tick = t.tick_count      # let trials time out at once
        seen[ph] = skills
        var want: Array = k.phases[ph].rotation
        check(skills.slice(0, want.size()) == want, "phase %d casts its rotation %s (%s)" % [ph + 1, want, skills])

func test_phase_cancels_warning():
    var s = boss_only(["slam"])
    var w := wait_warn(s, "slam")
    var b := boss_of(s)
    b.hp = b.max_hp * 0.5
    s.step()
    var ev: Array = s.drain_events()
    check(ev.any(func(e): return e.type == "boss_cancel" and e.attack_id == w.attack_id), "phase change calls off the open slam")
    check(resolve(s, w.attack_id, false, 200) == "", "the called-off slam never lands")

# KES-C-51: the boss walks its route point by point, in order, whatever the squad does: a
# hint of move.tell first (no warning opens), then move.speed to the spot, then it casts.
func test_walk(stage_id: String):
    var st := Content.find_stage(Content.load_all().battle, stage_id)
    var path: Array = st.field.boss.path.map(func(q): return Vector2(q[0], q[1]))
    var tracks: Array = []
    for spot in [Vector2(0, 265), Vector2(-200, 300)]:
        var s = BattleSim.new({}, stage_id, {"upgrades": false})
        s.field.initial = 0
        s.field.cap = 0
        s.barrels = []
        s.team_hp = 99999
        s.step()
        NoSkills.legacy(s)
        for h in s.heroes:
            h.cd = NEVER
        var b := boss_of(s)
        check(b.p == path[0] and b.p == Vector2(st.field.boss.pos[0], st.field.boss.pos[1]), "%s: the boss opens on its first route point" % stage_id)
        var mv: Dictionary = s.kit.move
        var casts := 0
        var legs: Array = []
        var bad := []
        var prev: Vector2 = b.p
        var hint := {}
        for i in range(9000):
            place(s, s.center if i > 0 else b.p + spot)
            s.step()
            var moved: float = b.p.distance_to(prev)
            if moved > float(mv.speed) / 60.0 + 0.001:
                bad.append("too fast %.2f at %d" % [moved, s.tick_count])
            if moved > 0.0 and b.tell != null:
                bad.append("walks with a warning up at %d" % s.tick_count)
            if moved > 0.0 and (hint.is_empty() or s.tick_count < int(hint.end_tick)):
                bad.append("walks before the hint ends at %d" % s.tick_count)
            prev = b.p
            for e in s.drain_events():
                match e.type:
                    "warn":
                        if e.target == s.boss_id and e.has("skill") and e.skill != "aftershock":
                            casts += 1
                            if b.move != null:
                                bad.append("casts on the way at %d" % s.tick_count)
                    "trial_start":
                        casts += 1
                    "boss_move":
                        check(casts == int(mv.every) * (legs.size() + 1), "%s: sets off after %d casts (%d)" % [stage_id, int(mv.every), casts])
                        check(int(e.end_tick) - s.tick_count >= s.ticks(float(mv.tell)) - 1, "%s: hint of %.1f s before walking" % [stage_id, float(mv.tell)])
                        hint = e
                        legs.append(e.to)
                    "boss_arrive":
                        check(b.p == hint.to and b.move == null, "%s: arrives on the spot" % stage_id)
            if b.trial != null and b.trial.fail == null:
                b.trial.end_tick = s.tick_count      # trials time out at once (rotation only)
            if legs.size() > path.size() and b.move == null:
                break
        check(bad.is_empty(), "%s: walk rules hold (%s)" % [stage_id, str(bad.slice(0, 3))])
        var want: Array = []
        for k in range(legs.size()):
            want.append(path[(k + 1) % path.size()])
        check(legs.size() > path.size() and legs == want, "%s: the route in order and round again (%s)" % [stage_id, str(legs)])
        tracks.append(legs)
        check(s.field_slots.all(func(q): return s.path_dist(q) >= float(mv.clear)), "%s: no spawn spot on the route" % stage_id)
    check(tracks[0] == tracks[1], "%s: same route wherever the squad stands (not toward a hero)" % stage_id)

# A roar (phase change) and frost hold the walk; it goes on afterwards.
func test_walk_pauses():
    var s = boss_only(["slam"])
    s.team_hp = 99999
    var b := boss_of(s)
    for i in range(3000):
        s.step()
        if b.move != null and s.tick_count > int(b.move.go_tick) + 10:
            break
    check(b.move != null, "the boss is walking")
    b.hp = b.max_hp * float(s.kit.phases[1].below)
    s.step()
    var p: Vector2 = b.p
    var held := true
    for i in range(s.ticks(float(s.ab(s.kit.on_phase).windup)) - 2):
        s.step()
        held = held and b.p == p
    check(b.roar > 0 or held, "roaring")
    check(held, "the walk waits through the roar")
    for i in range(10):
        s.step()
    check(b.p != p and b.move != null, "then it walks on")
    b.frozen = 30
    p = b.p
    for i in range(20):
        s.step()
    check(b.p == p, "frozen: the boss stands")

func test_death_show():
    var s = boss_only([], true)
    var g: Dictionary = s._make_enemy("goblin", Vector2(600, 900), -1)
    s.mobs.append(g)
    var b := boss_of(s)
    var before: int = s.team_hp
    var kills_before: int = s.kills
    b.hp = 0
    s.step()
    var ev: Array = s.drain_events()
    var kill_tick: int = s.tick_count
    check(ev.any(func(e): return e.type == "boss_death") and s.boss_dead and s.outcome == "" and s.boss_dying(), "boss down: death show, no result yet")
    check(ev.any(func(e): return e.type == "scatter" and e.target == g.id) and s.mobs.is_empty(), "the other enemies scatter")
    check(s.kills == kills_before + 1 and s.gold() == s.pay("kill", "kill_gold"), "a scattered enemy is no kill and no gold")
    var spawns := 0
    var hurt := 0
    var early := false
    for i in range(s.ticks(float(s.kit.death_sec)) - 1):
        s.step()
        early = early or s.outcome != ""
        for e in s.drain_events():
            if e.type == "spawn":
                spawns += 1
            if e.type == "team_damage":
                hurt += 1
    check(not early and spawns == 0 and hurt == 0 and s.team_hp == before, "the show runs its full length; nothing spawns or hurts")
    s.step()
    check(s.outcome == "victory" and s.end_reason == "clear", "victory after %.1f s of death show" % float(s.kit.death_sec))
    var r: Dictionary = s.result()
    check(r.ticks == kill_tick and is_equal_approx(r.time, kill_tick / 60.0), "result time stops at the killing blow")
    check(s.fight_ticks() == kill_tick and s.tick_count > kill_tick, "the show runs after the fight time")
    var q = boss_only([], true)
    boss_of(q).hp = 0
    q.step()
    q.quit_battle()
    check(q.outcome == "victory" and q.result().ticks == q.tick_count, "quitting during the death show keeps the win")

func test_flow_death():
    var f = BattleFlow.new(Content.field_stages(Content.load_all()))
    f.new_run("pine_03")
    f.step()
    var b = f.sim.find_mob(f.sim.boss_id)
    b.hp = 0
    f.step()
    check(f.overlay == "" and f.sim.boss_dying() and f.hud().wave_label == "首领 0%", "flow: the death show plays on the battle screen")
    for i in range(f.sim.ticks(float(f.sim.kit.death_sec))):
        f.step()
    check(f.overlay == "result" and f.result_model().outcome == "victory", "flow: then the result")

func test_glyphs():
    var ui := BattleFlow.load_ui()
    var font := FontFile.new()
    font.load_dynamic_font(str(ui.font_file))
    var missing := ""
    for t in ui.boss.phase_names + [ui.text.boss_down]:
        for c in str(t):
            if not font.has_char(c.unicode_at(0)):
                missing += c
    check(missing == "", "bundled font has every boss banner glyph (%s)" % missing)

func test_view():
    var view = load("res://scenes/battle.tscn").instantiate()
    view.field_stages = true
    view.save_dir = ""
    view.manual = true
    root.add_child(view)
    var f = view.flow
    f.new_run("pine_03")
    view.tick(1.0 / 60)
    var s = f.sim
    s.up.on = false    # KES-C-32: drawing the boss skills only, no level-up panel
    s.kit = s.kit.duplicate(true)
    NoSkills.legacy(s)
    for h in s.heroes:
        h.cd = NEVER
    place(s, under(s))
    s.team_hp = 99999      # drawing only: the squad stands in every skill
    for sid in ["barrage", "summon", "sweep", "slam"]:
        for ph in s.kit.phases:
            ph.rotation = [sid]
        var b = s.find_mob(s.boss_id)
        b.tell = null
        b.cd = 0
        b.since_move = 0       # KES-C-51: the walk is drawn below, after the four skills
        var warned := false
        for i in range(300):
            view.tick(1.0 / 60)
            if b.tell != null:
                warned = true
                break
        await process_frame
        check(warned and view.layer_log.size() == view.layers().size(), "%s warning drawn" % sid)
        for i in range(200):
            view.tick(1.0 / 60)
            if b.tell == null:
                break
        await process_frame
        check(view.layer_log.size() == view.layers().size(), "%s landing drawn" % sid)
    var b = s.find_mob(s.boss_id)
    for i in range(200):
        view.tick(1.0 / 60)
        if b.tell == null:
            break
    b.since_move = 99      # KES-C-51: the walk hint, then the walk
    view.tick(1.0 / 60)
    await process_frame
    check(b.move != null and view.layer_log.size() == view.layers().size(), "boss walk hint drawn")
    for i in range(s.ticks(float(s.kit.move.tell)) + 30):
        view.tick(1.0 / 60)
    await process_frame
    check(b.move != null and b.p != b.move.from and view.layer_log.size() == view.layers().size(), "boss walk drawn")
    b.hp = b.max_hp * 0.5
    view.tick(1.0 / 60)
    await process_frame
    check(int(b.phase) == 1 and view.layer_log.size() == view.layers().size(), "phase banner drawn (phase %d, overlay %s, outcome %s, layers %d)" % [int(b.phase), f.overlay, s.outcome, view.layer_log.size()])
    b.hp = 0
    view.tick(1.0 / 60)
    await process_frame
    check(s.boss_dying() and view.layer_log.size() == view.layers().size(), "death show drawn")
    for i in range(s.ticks(float(s.kit.death_sec)) + 2):
        view.tick(1.0 / 60)
    await process_frame
    check(f.overlay == "result", "result after the death show")
    view.free()

# KES-C-51 (V-165): on the opening spot there is room above the boss for the whole squad:
# some rally point straight above it puts every hero sprite under the boss bar and over the
# boss sprite (tests/lib/boss_room.gd), with at least 30 u of slack.
func test_room(stage_id: String):
    var view = load("res://scenes/battle.tscn").instantiate()
    view.field_stages = true
    view.save_dir = ""
    view.manual = true
    root.add_child(view)
    var f = view.flow
    f.new_run(stage_id)
    Slots.open_all(f)      # KES-C-47: all three heroes (a new profile fields Bruno alone)
    f.sim.up.on = false
    view.tick(1.0 / 60)
    await process_frame
    check(f.sim.heroes.size() == 3, "%s: room checked with three heroes" % stage_id)
    var spots: Array = BossRoom.spots(view, f.sim)
    print("C31_ROOM %s boss=%s squad_fits_at=%s" % [stage_id, f.sim.find_mob(f.sim.boss_id).p,
        "none" if spots.is_empty() else "%d..%d u above" % [spots[0], spots[-1]]])
    check(spots.size() >= 7, "%s: the squad fits above the boss (%d spots)" % [stage_id, spots.size()])
    view.free()

# ---- scripted runs ----

func play(style: String, delay: int, choice: String, gear: Array, report := true) -> Dictionary:
    var s = BattleSim.new({}, "pine_03", {"gear": gear})
    var st := {"warns": 0, "hits": 0, "boss_hits": 0, "boss_taken": 0, "taken": 0, "dodged": 0, "phases": 0,
        "trials": 0, "broken": 0, "kill_tick": -1, "skills": {}, "hit_by": {}, "moves": 0}
    var queue: Array = []
    while s.outcome == "" and s.tick_count < MAX_TICKS:
        LevelUp.sim(s, LevelUp.BUILDS[choice])
        var cmd = BossFinger.tank(s) if style == "tank" else BossFinger.dodge(s, delay)
        queue.append(cmd)
        if queue.size() > delay:
            var g = queue.pop_front()
            if g == null:
                s.release()
            else:
                s.set_goal(g)
        s.step()
        for e in s.drain_events():
            match e.type:
                "warn":
                    if e.target == s.boss_id:
                        st.warns += 1
                        var k := str(e.get("skill", "trial_fail"))
                        st.skills[k] = int(st.skills.get(k, 0)) + 1
                "team_damage":
                    st.taken += int(e.damage) + int(e.absorbed)
                    if e.target == s.boss_id:
                        st.boss_hits += 1
                        st.boss_taken += int(e.damage) + int(e.absorbed)
                        var hk := str(e.get("attack_id", "")).get_slice(":", 2)
                        st.hit_by[hk] = int(st.hit_by.get(hk, 0)) + 1
                "enemy_miss":
                    if e.target == s.boss_id:
                        st.dodged += 1
                "boss_phase": st.phases += 1
                "boss_move": st.moves += 1
                "trial_start": st.trials += 1
                "rivet_break": st.broken += 1
                "boss_death": st.kill_tick = s.tick_count
    var r: Dictionary = s.result()
    r.merge(st)
    if report:
        print("C31_RUN %s delay=%.2fs choice=%s gear=%s outcome=%s reason=%s time=%.2fs hp=%d/%d phases=%d boss_warns=%d boss_hits=%d dodged=%d boss_taken=%d taken=%d trials=%d rivets=%d moves=%d skills=%s hit_by=%s" % [
            style, delay / 60.0, choice, "twin" if gear.has("twin") else "none", r.outcome, r.reason, r.time, r.hp, s.max_hp,
            r.phases, r.warns, r.boss_hits, r.dodged, r.boss_taken, r.taken, r.trials, r.broken, r.moves, JSON.stringify(r.skills), JSON.stringify(r.hit_by)])
    return r

func test_runs():
    var table := {}
    for style in ["tank", "dodge"]:
        var rows: Array = []
        for delay in DELAYS:
            for choice in CHOICES:
                for gear in GEARS:
                    rows.append(play(style, delay, choice, gear))
        table[style] = rows
    for style in table:
        var rows: Array = table[style]
        var wins := rows.filter(func(r): return r.outcome == "victory")
        var hp := 0
        var t := 0.0
        var taken := 0
        for r in rows:
            taken += int(r.boss_taken)
        for r in wins:
            hp += int(r.hp)
            t += float(r.time)
        var n := maxi(1, wins.size())
        print("C31_RATE %s clears=%d/%d avg_win_time=%.2fs avg_win_hp=%d avg_boss_taken=%d" % [style, wins.size(), rows.size(),
            t / n, hp / n, taken / rows.size()])
    var tank_wins: int = table.tank.filter(func(r): return r.outcome == "victory").size()
    var dodge_wins: int = table.dodge.filter(func(r): return r.outcome == "victory").size()
    # Acceptance: standing under the boss loses clearly more often than dodging its skills.
    check(dodge_wins >= table.dodge.size() - 1 and tank_wins <= table.tank.size() / 4 and dodge_wins - tank_wins >= table.dodge.size() / 2,
        "standing still loses clearly more often (tank %d/%d, dodge %d/%d)" % [tank_wins, table.tank.size(), dodge_wins, table.dodge.size()])
    check(table.dodge.all(func(r): return r.phases == 2), "dodging runs see all three phases")
    var again := play("dodge", 9, "defense", [], false)
    var ref: Dictionary = table.dodge[DELAYS.find(9) * CHOICES.size() * GEARS.size() + CHOICES.find("defense") * GEARS.size()]
    check(again.ticks == ref.ticks and again.hp == ref.hp and again.taken == ref.taken, "same input, same boss run")

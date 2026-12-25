extends SceneTree
# KES-C-30 field gameplay on the shipped stages (game/data/battle.json): enemies never move
# (KES-C-51: but the 1-3 / 1-5 boss walks its route, tests/c31_boss.gd),
# the field refills as they die, the rally circle is the attack range, a kill goal (1-1,
# 1-2) or the boss (1-3) wins, a wiped team loses (KES-C-66: no time-out; standing still just
# never wins), every fought-out battle pays gold (a win more) and the wallet survives a restart.
#   still   原地不动: no input at all.
#   active  走位: tests/lib/scripted_finger.gd (dodge red telegraphs, walk at the nearest enemy).
# Prints one line per stage and style for STATUS.md.
#   godot --headless --path game --script res://tests/c30_field.gd
const BattleSim = preload("res://src/battle/battle_sim.gd")
const BattleFlow = preload("res://src/ui/battle_flow.gd")
const Content = preload("res://src/battle/battle_content.gd")
const Finger = preload("res://tests/lib/scripted_finger.gd")
const LevelUp = preload("res://tests/lib/levelup.gd")   # KES-C-32: take the first card on each level-up
const NoSkills = preload("res://tests/lib/no_skills.gd")   # KES-C-101: skills off for mechanics checks
const STAGES := ["pine_01", "pine_02", "pine_03", "pine_04", "pine_05"]   # KES-C-39: five stages
const BOSS_STAGES := ["pine_03", "pine_05"]
const MAX_TICKS := 8400   # 140 s: past the longest limit the stages had before KES-C-66 (1-5, 125 s)
const ROOT := "user://c30_test"
var failures := 0

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    test_data()
    for id in STAGES:
        var still := play(id, "still")
        var active := play(id, "active")
        check(still.outcome in ["", "defeat"] and still.reason != "time", "%s: standing still never wins, never times out (%s %s)" % [id, still.outcome, still.reason])
        # KES-C-39: a fresh squad is meant to struggle on 1-5 (tests/c39_balance.gd covers it with growth).
        check(active.outcome == "victory" or id == "pine_05", "%s: walking the squad wins (%s %s)" % [id, active.outcome, active.reason])
        check(active.gold > still.gold, "%s: the win pays more (%d > %d)" % [id, active.gold, still.gold])
        check(play(id, "active", false) == active, "%s: same input, same run" % id)
    test_runner_thrust()
    test_dodge_archer()
    test_goals()
    test_gold()
    test_save_restart()
    print("C30_FIELD failures=", failures)
    quit(1 if failures else 0)

func test_data():
    var c := Content.load_all()
    for id in STAGES:
        var st := Content.find_stage(c.battle, id)
        check(not st.has("limit") and st.has("field") and not st.has("waves"), "%s: field stage, no time limit (KES-C-66)" % id)
        check(st.goal.has("boss") == (id in BOSS_STAGES), "%s goal: %s" % [id, st.goal])
    check(Content.field_slots(c.battle).size() == 36, "36 grid spots")

# Plays one stage; checks every tick that no enemy moved, the field never empties, spawns
# keep clear of the rally circle and every hero target sits inside the circle.
func play(id: String, style: String, report := true) -> Dictionary:
    var s = BattleSim.new({}, id, {})
    var home := {}
    var moved := 0
    var empty_ticks := 0
    var near_spawn := 0
    var out_target := 0
    var spawns := 0
    var hits := 0
    var dodged := 0
    var min_alive := 999
    var reach: float = float(s.cfg.radius) + float(s.cfg.lock_extra) + 0.001
    while s.outcome == "" and s.tick_count < MAX_TICKS:
        LevelUp.sim(s)
        if style == "active":
            Finger.active(s)
        s.step()
        for e in s.drain_events():
            match e.type:
                "spawn":
                    spawns += 1
                    # Spawns happen before the rally point moves this tick: allow one tick of its travel.
                    # KES-C-31: boss summons land on the squad on purpose (red-warned).
                    if e.get("boss", false) == false and not e.get("summoned", false) and e.pos.distance_to(s.center) < float(s.bcfg.field_rules.clear_radius) - float(s.cfg.anchor_speed) * s.dt:
                        near_spawn += 1
                "team_damage": hits += 1
                "enemy_miss": dodged += 1
        var alive := 0
        for m in s.mobs:
            if not home.has(m.id):
                home[m.id] = m.p
            elif m.p != home[m.id] and m.id != s.boss_id:   # KES-C-51: only the boss walks (c31_boss test_walk)
                moved += 1
            if m.id != s.boss_id:
                alive += 1
        if s.outcome == "" and not s.boss_dying():   # KES-C-31: the field empties for the death show
            min_alive = mini(min_alive, alive)
            if alive == 0:
                empty_ticks += 1
        reach = float(s.cfg.radius) + float(s.cfg.lock_extra) + 0.001   # the 扩圈 upgrade widens the circle mid-run
        for h in s.heroes:
            if h.target != -1:
                for m in s.mobs:
                    if m.id == h.target and m.p.distance_to(s.center) > reach:
                        out_target += 1
    var r: Dictionary = s.result()
    check(moved == 0, "%s %s: no enemy ever moves (%d)" % [id, style, moved])
    check(empty_ticks == 0 and min_alive >= 1, "%s %s: always something to fight (min %d)" % [id, style, min_alive])
    check(near_spawn == 0, "%s %s: no spawn inside the rally clear radius" % [id, style])
    check(out_target == 0, "%s %s: heroes only target enemies in the circle" % [id, style])
    if style == "active":
        check(spawns > int(s.field.initial) + int(s.goal_cfg.get("kills", 0)) / 2, "%s: the field keeps refilling (%d spawns)" % [id, spawns])
    if report:
        print("C30_RUN %s %s outcome=%s reason=%s time=%.2fs hp=%d/%d kills=%d/%s boss=%s gold=%d spawns=%d enemy_hits=%d dodged=%d stars=%d%d%d" % [
            id, style, r.outcome, r.reason, r.time, r.hp, s.max_hp, r.kills, str(int(s.goal_cfg.kills)) if s.goal_cfg.has("kills") else "boss",
            s.boss_dead, r.gold, spawns, hits, dodged, int(r.stars.clear), int(r.stars.hp), int(r.stars.time)])
    return r

func field_only(id: String, uid: String, p: Vector2):
    var s = BattleSim.new({}, id, {"upgrades": false})   # KES-C-32: mechanics only, no level-ups
    s.field.initial = 0
    s.field.cap = 0
    s.field.erase("boss")
    s.barrels = []
    NoSkills.legacy(s)
    var m: Dictionary = s._make_enemy(uid, p, -1)
    s.mobs.append(m)
    return [s, m]

# Runners thrust along their red line and stay where they stand.
func test_runner_thrust():
    var x: Array = field_only("pine_01", "runner", Vector2(360, 1020))
    var s = x[0]
    var m: Dictionary = x[1]
    for h in s.heroes:
        h.cd = 1000000
    var ev: Array = []
    for i in range(120):
        s.step()
        ev.append_array(s.drain_events())
    var warn := ev.filter(func(e): return e.type == "warn" and e.target == m.id)
    check(not warn.is_empty() and warn[0].shape == "line", "runner next to the squad marks a line")
    check(m.p == Vector2(360, 1020), "runner thrust: no charge movement")
    check(ev.any(func(e): return e.type in ["team_damage", "enemy_miss"] and e.target == m.id), "runner thrust resolves")

# A red archer circle is dodged by walking the squad away before it lands.
func test_dodge_archer():
    var x: Array = field_only("pine_02", "archer", Vector2(360, 880))
    var s = x[0]
    var m: Dictionary = x[1]
    m.hp = 99999.0
    var warn := {}
    for i in range(240):
        s.step()
        for e in s.drain_events():
            if e.type == "warn" and e.target == m.id and warn.is_empty():
                warn = e
        if not warn.is_empty():
            break
    check(not warn.is_empty(), "archer in range telegraphs")
    if warn.is_empty():
        return
    var away: Vector2 = s.center + (s.center - Vector2(warn.center)).normalized() * 260 + Vector2(260, 0)
    s.set_goal(away)
    var result := ""
    for i in range(120):
        s.step()
        for e in s.drain_events():
            if e.get("attack_id", "") == warn.attack_id and e.type in ["team_damage", "enemy_miss"]:
                result = e.type
        if result != "":
            break
    check(result == "enemy_miss" and s.team_hp == s.max_hp, "walking out of the red circle dodges the arrow (%s)" % result)
    check(m.p == Vector2(360, 880), "the archer never moved")

func test_goals():
    var s = BattleSim.new({}, "pine_01", {})
    s.step()
    s.kills = 29
    s._outcome()
    check(s.outcome == "", "29 kills: not yet")
    s.kills = 30
    s._outcome()
    check(s.outcome == "victory" and s.end_reason == "clear", "30 kills win 1-1 (KES-C-45)")
    var t = BattleSim.new({}, "pine_03", {})
    t.step()
    check(t.boss_id >= 0 and t.mobs.any(func(m): return m.id == t.boss_id and m.max_hp == 3000.0), "1-3 boss on the field (KES-C-101: 3000 HP)")
    t.kills = 500
    t._outcome()
    check(t.outcome == "", "kills alone do not win 1-3")
    for m in t.mobs:
        if m.id == t.boss_id:
            m.hp = 0
    t.step()
    check(t.boss_dead and t.outcome == "" and t.boss_dying(), "boss down: the death show plays first (KES-C-31)")
    for i in range(t.ticks(float(t.kit.death_sec))):
        t.step()
    check(t.boss_dead and t.outcome == "victory", "boss down wins 1-3 after the death show")
    var u = BattleSim.new({}, "pine_02", {})
    # KES-C-66: no time-out; standing still on 1-2 is still running at 5:00.
    u.tick_count = 300 * 60
    u.step()
    check(u.outcome == "" and u.end_reason == "", "1-2: no time-out at 5:00")
    var w = BattleSim.new({}, "pine_01", {})
    w.step()
    w.team_hp = 0
    w._outcome()
    check(w.outcome == "defeat" and w.end_reason == "hp", "wiped team loses")
    check(not w.can_call_next_wave(), "no next wave in field stages")

func test_gold():
    var p: Dictionary = Content.load_all().progression
    var s = BattleSim.new({}, "pine_01", {})
    s.step()
    s.team_hp = 0
    s.step()
    check(s.outcome == "defeat" and s.end_reason == "hp" and s.gold() == int(p.defeat_gold), "team down with no kills: defeat gold %d" % int(p.defeat_gold))
    var q = BattleSim.new({}, "pine_01", {})
    q.step()
    q.quit_battle()
    check(q.gold() == 0, "quitting pays no defeat gold")
    var v = BattleSim.new({}, "pine_01", {})
    v.step()
    v._finish("victory", "clear")
    check(v.gold() == v.pay("win", "win_gold") and v.pay("win", "win_gold") > int(p.defeat_gold), "a win pays more than a loss (KES-C-74: 1-1 pays its own win gold)")

func wipe(dir: String):
    if not DirAccess.dir_exists_absolute(dir):
        return
    for f in DirAccess.get_files_at(dir):
        DirAccess.remove_absolute(dir.path_join(f))
    DirAccess.remove_absolute(dir)

# Result gold is booked into the save and is still there after a restart; a loss books too.
func test_save_restart():
    wipe(ROOT)
    DirAccess.make_dir_recursive_absolute(ROOT)
    var cfg := ROOT.path_join("settings.cfg")
    var f = BattleFlow.new({}, {}, cfg, ROOT)
    check(f.coins() == 0, "fresh profile")
    for i in range(MAX_TICKS):
        LevelUp.flow(f)
        Finger.active(f.sim)
        f.step()
        if f.overlay == "result":
            break
    var m: Dictionary = f.result_model()
    check(m.outcome == "victory" and m.gold > 0 and f.coins() == m.gold and m.coins_total == m.gold, "1-1 win: gold shown and booked (%d)" % m.gold)
    var g = BattleFlow.new({}, {}, cfg, ROOT)
    check(g.coins() == m.gold, "restart: the gold is still there (%d)" % g.coins())
    for i in range(MAX_TICKS):
        g.step()
        if g.overlay == "result":
            break
    # KES-C-66: standing still is never ended on time; the player quits (no defeat gold).
    check(g.overlay == "" and g.sim.outcome == "", "standing still: still running after 140 s")
    g.quit()
    var d: Dictionary = g.result_model()
    check(d.outcome == "defeat" and d.reason == "quit" and d.gold == 0 and g.coins() == m.gold, "standing still, then quit: booked, no gold")
    check(BattleFlow.new({}, {}, cfg, ROOT).coins() == m.gold, "restart again: wallet kept")
    wipe(ROOT)

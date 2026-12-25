extends SceneTree
# KES-C-66 no battle time limit, the boss speeds up instead, headless:
#   1. Data: no stage has a time limit, both boss kits have haste {start_sec, every_sec, step,
#      floor}; the sim has no clock to lose to.
#   2. Every stage with no input runs 200 s without ending (no "time" reason anywhere).
#   3. Haste schedule: level and rest factor at each step, the floor, one boss_haste event per
#      step; the rest after a rivet trial is never hasted.
#   4. In a long fight (heroes and boss kept alive) the boss casts more often late than early.
#   5. 1-1 to 1-5 played by the scripted finger with no time cap: every run is won.
#   6. 1-3 and 1-5 bosses press a fresh profile reacting in 0.5 s (moved here from
#      tests/c39_balance.gd): it does not clear every time, or keeps at most 80% HP (KES-C-67).
# Prints C66_* lines for docs/plans/C-66.md. Scripted fingers do not stand for a real hand.
#   godot --headless --path game --script res://tests/c66_no_limit.gd
const BattleSim = preload("res://src/battle/battle_sim.gd")
const Content = preload("res://src/battle/battle_content.gd")
const Play = preload("res://tests/lib/c39_play.gd")
const Combat = preload("res://src/battle/combat.gd")
const STAGES := ["pine_01", "pine_02", "pine_03", "pine_04", "pine_05"]
const BOSS_STAGES := ["pine_03", "pine_05"]
const HZ := 60
var failures := 0
var data: Dictionary

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    data = Content.load_all()
    test_data()
    test_no_time_out()
    test_haste_schedule()
    test_cadence()
    test_autoplay()
    test_pressure()
    print("C66_NO_LIMIT failures=", failures)
    quit(1 if failures else 0)

func test_data():
    for st in data.battle.stages:
        check(not st.has("limit"), "%s: no time limit" % st.id)
    for kit_id in ["pine_ogre", "pine_ogre_ii"]:
        var hs := haste_cfg(data, data.battle.boss_kits[kit_id])
        check(hs.has_all(["start_sec", "every_sec", "step", "floor"]) and 0.0 < float(hs.floor) and float(hs.floor) < 1.0,
            "%s: haste with a floor (%s)" % [kit_id, hs])
    var s = BattleSim.new({}, "pine_01", {})
    check(not ("limit_ticks" in s), "the sim has no time limit")

func test_no_time_out():
    for id in STAGES:
        var s = BattleSim.new({}, id, {"seed": 1})
        var ends := 0
        for i in range(200 * HZ):
            s.step()
            for e in s.drain_events():
                if e.type == "battle_end":
                    ends += 1
                    check(e.reason != "time", "%s: no time reason" % id)
            if s.outcome != "":
                break
        print("C66_STILL %s outcome=%s reason=%s time=%.1fs hp=%d/%d" % [id, s.outcome, s.end_reason, s.time_sec(), s.team_hp, s.max_hp])
        # Standing still never wins; on 1-4 / 1-5 the field may still wear the squad down.
        check(s.outcome != "victory" and s.end_reason != "time", "%s: standing still 200 s, no time-out (%s %s)" % [id, s.outcome, s.end_reason])
        check(ends == (0 if s.outcome == "" else 1), "%s: at most one battle end" % id)

func boss_of(s) -> Dictionary:
    return s.find_mob(s.boss_id)

# KES-C-97: the haste of a kit as numbers: its passive timer row (start_sec, every_sec) and the
# boss_haste buff it stacks (step = the cd_mult each stack takes off, floor at the timer's level).
func haste_cfg(d: Dictionary, kit: Dictionary) -> Dictionary:
    var ref: Dictionary = kit.passives[0]
    var a: Dictionary = d.abilities.abilities[str(ref.id)]
    var e: Dictionary = d.buffs.buffs[str(a.applies[0].buff)].effects[0]
    return {"start_sec": float(a.start_sec), "every_sec": float(a.every_sec), "step": -float(e.add),
        "floor": float(e.floor) + float(e.get("floor_per_level", 0.0)) * (int(ref.get("level", 1)) - 1)}

# Jumps the battle clock to sec: the boss_haste stacks are put on again by the kit's timer.
func at(s, m: Dictionary, sec: float):
    s.tick_count = roundi(sec * HZ)
    Combat.remove_buff(m.combat, "boss_haste")
    m.timers = {}
    s._passives(m)

func test_haste_schedule():
    for id in BOSS_STAGES:
        var s = BattleSim.new({}, id, {"seed": 1})
        s.step()
        var hs := haste_cfg(s.data, s.kit)
        var m := boss_of(s)
        var rest: float = float(s._phase(m).rest) * s.pace_of("boss_rest")
        var top := ceili((1.0 - float(hs.floor)) / float(hs.step) - 0.0001)
        var row: Array = []
        for t in [0.0, float(hs.start_sec) - 0.5, float(hs.start_sec), float(hs.start_sec) + float(hs.every_sec),
                float(hs.start_sec) + float(hs.every_sec) * (top - 1), float(hs.start_sec) + float(hs.every_sec) * (top + 5)]:
            at(s, m, t)
            row.append("%ds x%.2f %.2fs" % [roundi(t), s.haste_mult(), float(s._rest_ticks(m)) / HZ])
        print("C66_HASTE %s %s (floor at %ds)" % [id, " | ".join(row), roundi(float(hs.start_sec) + float(hs.every_sec) * (top - 1))])
        at(s, m, float(hs.start_sec) - 0.5)
        check(s.haste_level() == 0 and s.haste_mult() == 1.0 and s._rest_ticks(m) == s.ticks(rest), "%s: no haste before %.0f s" % [id, hs.start_sec])
        at(s, m, float(hs.start_sec))
        check(s.haste_level() == 1 and is_equal_approx(s.haste_mult(), 1.0 - float(hs.step)), "%s: first step at %.0f s" % [id, hs.start_sec])
        at(s, m, float(hs.start_sec) + float(hs.every_sec) * 2)
        check(s.haste_level() == 3 and is_equal_approx(s.haste_mult(), 1.0 - 3 * float(hs.step)), "%s: one step every %.0f s" % [id, hs.every_sec])
        at(s, m, 3600.0)
        check(s.haste_level() == top and is_equal_approx(s.haste_mult(), float(hs.floor)), "%s: an hour in, the floor %.2f" % [id, hs.floor])
        check(s._rest_ticks(m) == s.ticks(rest * float(hs.floor)) and s._rest_ticks(m) < s.ticks(rest), "%s: the rest is shorter at the floor" % id)
        check(s._rest_ticks(m, false) == s.ticks(rest), "%s: the rest after a rivet trial is not hasted" % id)
        var g: Dictionary = s._make_enemy("goblin", Vector2(100, 300), -1)
        check(s._unit_cd(g) == s.ticks(float(s.ab("goblin_strike").cooldown) * s.pace_of("enemy_cd")), "%s: the rank and file never haste" % id)
        # One boss_haste event per step, in a real run from the start.
        var t = BattleSim.new({}, id, {"seed": 1})
        var steps: Array = []
        for i in range(roundi((float(hs.start_sec) + float(hs.every_sec) * (top + 2)) * HZ)):
            keep_alive(t)
            t.step()
            for e in t.drain_events():
                if e.type == "boss_haste":
                    steps.append([t.tick_count, int(e.level), float(e.mult)])
        var want: Array = []
        for k in range(top):
            want.append(roundi((float(hs.start_sec) + float(hs.every_sec) * k) * HZ))
        check(steps.map(func(x): return x[0]) == want and steps.map(func(x): return x[1]) == range(1, top + 1)
            and is_equal_approx(float(steps[-1][2]), float(hs.floor)), "%s: one boss_haste per step, the last at the floor (%s)" % [id, steps])

# Heroes and the boss cannot fall and the boss stays in phase 1, the squad stands in reach.
func keep_alive(s):
    for h in s.heroes:
        h.max_hp = 1000000
        h.hp = 1000000
    var m = s.find_mob(s.boss_id)
    if m != null:
        m.hp = m.max_hp

# Gap from a boss attack landing to its next attack warning, when no walk or rivet trial
# comes between them: the 出招间隔 the haste shortens. Averaged per 30 s window.
func test_cadence():
    for id in BOSS_STAGES:
        var s = BattleSim.new({}, id, {"seed": 1, "upgrades": false})
        var win := 30 * HZ
        var gaps: Array = [[], [], [], [], [], []]
        var landed := -1
        for i in range(win * gaps.size()):
            keep_alive(s)
            var m = s.find_mob(s.boss_id)
            if m != null:
                s.set_goal(m.p + Vector2(0, 230))
            s.step()
            for e in s.drain_events():
                if e.get("target", -9) != s.boss_id:
                    continue
                if e.type in ["boss_slam", "boss_summon", "boss_sweep", "boss_barrage"]:
                    landed = s.tick_count
                elif e.type in ["trial_start", "boss_move", "stun", "boss_phase"]:
                    landed = -1
                elif e.type == "warn" and e.has("skill") and e.skill != "aftershock":
                    if landed >= 0:
                        gaps[mini(gaps.size() - 1, (s.tick_count - 1) / win)].append(s.tick_count - landed)
                    landed = -1
        var avg: Array = gaps.map(func(g): return 0.0 if g.is_empty() else float(g.reduce(func(a, b): return a + b, 0)) / g.size() / HZ)
        print("C66_CADENCE %s gap between boss skills per 30 s (s): %s (0-30 s ... 150-180 s)" % [id, avg.map(func(x): return "%.2f" % x)])
        check(gaps.all(func(g): return not g.is_empty()), "%s: gaps seen in every window" % id)
        var hs := haste_cfg(s.data, s.kit)
        var rest: float = float(s.kit.phases[0].rest) * s.pace_of("boss_rest")
        check(absf(avg[0] - rest) < 0.1, "%s: the first 30 s rest %.2f s (%.2f)" % [id, rest, avg[0]])
        check(avg[1] < avg[0] and avg[2] < avg[1] and avg[3] < avg[2], "%s: each window shorter than the one before until the floor" % id)
        check(absf(avg[4] - rest * float(hs.floor)) < 0.1 and absf(avg[5] - rest * float(hs.floor)) < 0.1,
            "%s: at the floor %.2f s (%.2f, %.2f)" % [id, rest * float(hs.floor), avg[4], avg[5]])

func test_autoplay():
    for id in STAGES:
        for sd in [1, 2]:
            var r: Dictionary = Play.play(id, {"style": "active", "seed": sd, "cap_sec": 0})
            print("C66_RUN %s seed=%d outcome=%s reason=%s time=%.1fs hp=%d/%d kills=%d stars=%d%d%d" % [id, sd, r.outcome, r.reason,
                r.time, r.hp, r.max_hp, r.kills, int(r.stars.clear), int(r.stars.hp), int(r.stars.time)])
            check(r.outcome == "victory", "%s seed %d: the scripted finger plays it to a win (%s %s)" % [id, sd, r.outcome, r.reason])

# Inside Play's judging window (the old time limits), seeds 1 and 2, 0.5 s reaction.
func test_pressure():
    for id in BOSS_STAGES:
        var rows: Array = []
        for sd in [1, 2]:
            rows.append(Play.play(id, {"style": "active", "seed": sd, "seen": 30}))
        var wins := rows.filter(func(r): return r.outcome == "victory")
        var hp := 0.0
        var taken := 0.0
        for r in wins:
            hp += float(r.hp) / float(r.max_hp)
        for r in rows:
            taken += float(r.taken) / float(r.max_hp)
        hp = hp / maxf(1, wins.size())
        taken = taken / rows.size()
        print("C66_PRESSURE %s fresh 0.5s wins=%d/%d avg_win_hp=%.0f%% taken=%.0f%%" % [id, wins.size(), rows.size(), hp * 100, taken * 100])
        # KES-C-67 rocks replace the far safe circles, so a fresh squad bleeds less on its way
        # across the field during barrages; the line follows c39_balance: a fifth of its HP or more.
        # KES-C-101: Penny heals it back, so the damage taken in total counts too (c39_rows.gd PRESSED).
        check(wins.size() < rows.size() or hp <= 0.8 or taken >= 0.2,
            "%s: the boss presses a fresh profile (0.5 s reaction: wins %d/%d, HP %.0f%%, taken %.0f%%)" % [id, wins.size(), rows.size(), hp * 100, taken * 100])

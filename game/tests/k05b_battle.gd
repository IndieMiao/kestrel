extends SceneTree
# K05b headless tests for 1-3 (pine_03), the ogre boss, stage stars and the campaign map:
# stage layout, hammer telegraph, strike order (2nd, 5th... strike is a rivet trial), the
# trial (boss stands, no attacks, damage x0.3), rivets broken by the rally point in any
# order with cumulative hold, success (stun 3 s, damage x1.5, no team damage) against
# timeout (COM-04: whole-field warning, 27 once on each hero), the attack cycle afterwards, aftershock
# below half HP, the boss dying mid-trial, COM-05 on the boss stage (sim and flow), star
# judgment at the thresholds, best-per-item across retries, unlocks, the map flow and the
# view drawing boss, rivets, field warning, result stars and map without script errors.
#   godot --headless --path game --script res://tests/k05b_battle.gd
const Showcase = preload("res://src/meta/showcase.gd")   # KES-C-122 test seam
const GearSwitch = preload("res://src/meta/gear.gd")   # KES-C-100: the first clear badge only with the new gear off
const Unlocks = preload("res://src/meta/unlocks.gd")
const WaveContent = preload("res://tests/lib/wave_content.gd")  # KES-C-30: old timed-wave stages
const BattleSim = preload("res://src/battle/battle_sim.gd")
const BattleFlow = preload("res://src/ui/battle_flow.gd")
const Content = preload("res://src/battle/battle_content.gd")
const Campaign = preload("res://src/meta/campaign.gd")
const Combat = preload("res://src/battle/combat.gd")
const NoSkills = preload("res://tests/lib/no_skills.gd")   # KES-C-101: skills off for mechanics checks
const NEVER := 1000000
var failures := 0

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    Showcase.off = true     # KES-C-122: the hero show and its 编队 guide are tests/c122_showcase.gd's subject
    Unlocks.all_open = true      # KES-C-80: every feature open, no intros (tests/c80_unlocks.gd checks the opening)
    run.call_deferred()

func run():
    test_stage_layout()
    test_trial_order()
    test_hammer_first()
    test_trial_stands_and_reduces()
    test_rivets_any_order()
    test_rivet_hold_cumulative()
    test_rivets_need_rally_point()
    test_trial_success()
    test_trial_timeout()
    test_one_rivet_is_not_enough()
    test_aftershock()
    test_boss_dies_in_trial()
    test_com05_boss()
    test_com05_boss_flow()
    test_stars()
    test_campaign()
    test_flow_stars_and_map()
    test_layout()
    await test_view()
    print("K05B_BATTLE failures=", failures)
    quit(1 if failures else 0)

# ---- helpers (same idea as k03_battle.gd / k05_battle.gd) ----

func content(frozen := true) -> Dictionary:
    var c: Dictionary = WaveContent.load_all().duplicate(true)
    if frozen:
        for id in c.battle.units:
            c.battle.units[id].speed = 0
    return c

# 1-3 with its own waves marked done; tests place enemies into one extra wave.
func bare(c: Dictionary = {}, opts := {}):
    var s = BattleSim.new(c if not c.is_empty() else content(), "pine_03", opts)
    for w in s.waves:
        w.spawned = true
        w.cleared = true
    s.waves.append({"index": s.waves.size(), "at_tick": 0, "units": {}, "pattern": "boss", "spawned": true,
        "alive": 0, "cleared": false, "has_guard": false})
    s.barrels = []
    s.choice = "test"
    NoSkills.legacy(s)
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

func ogre(s) -> Dictionary:
    return s.bcfg.units.ogre

# KES-C-97: the ogre's rivet trial row (abilities.json ogre_trial).
func trial_row(s) -> Dictionary:
    return s.ab(ogre(s).trial)

# An ogre in hammer reach of the squad (nearest hero ~110 u away, outside the engage
# circle so heroes do not hit it unless a test wants them to).
func boss(s) -> Dictionary:
    return add(s, "ogre", Vector2(360, 950))

# Keep the squad's normal attacks off the boss.
func no_attacks(s):
    for h in s.heroes:
        h.cd = NEVER

# Moves the rally point (and its goal) to p at once.
func rally(s, p: Vector2):
    s.center = p
    s.goal = p

# Opens the trial as the boss's strike trial.first (after one hammer), as in play.
func open_trial(s, m: Dictionary):
    m.shots = int(trial_row(s).cast_if.nth.first) - 1
    s._start_trial(m, trial_row(s))
    s.drain_events()

# ---- stage ----

func test_stage_layout():
    var s = BattleSim.new(WaveContent.load_all(), "pine_03")
    check(s.stage.name == "攻陷松林要塞" and s.waves.size() == 4, "1-3 loads")
    var total := 0
    for w in s.stage.waves:
        for n in Content.wave_units(w).values():
            total += int(n)
    check(total == 25, "1-3 has 25 enemies (%d)" % total)
    var last: Array = Content.layout(s.bcfg, s.stage.waves[3])
    check(last[4] == ["ogre", Vector2(360, 205)] and last.size() == 5, "boss wave: ogre at the gate plus 4 goblins")
    # KES-C-97: the trial, its timeout and the hammer are skill table rows; the damage taken and the
    # stun are the trial's buffs (ogre_trial_guard while it runs, ogre_down when it breaks).
    var t: Dictionary = trial_row(s)
    var bf: Dictionary = s.data.buffs.buffs
    var spots: Array = t.rivets.map(func(x): return Vector2(x[0], x[1]))
    check(spots == [Vector2(180, 360), Vector2(540, 360)] and int(t.rivet_radius) == 70 and float(t.rivet_hold) == 0.3, "rivets from docs/02")
    check(float(t.duration) == 5.0 and is_equal_approx(1.0 + float(bf.ogre_trial_guard.effects[0].add), 0.3)
        and float(bf.ogre_down.duration) == 3.0 and is_equal_approx(1.0 + float(bf.ogre_down.effects[1].add), 1.5)
        and str(bf.ogre_down.effects[0].type) == "stun" and str(bf.ogre_down.boss_rule) == "none", "trial numbers")
    var fail: Dictionary = s.ab(t.on_timeout)
    check(float(fail.windup) == 0.5 and int(fail.base) == 27 and str(fail.shape) == "field", "timeout numbers (KES-C-59: 27 on each living hero)")
    var hm: Dictionary = s.ab(ogre(s).slots[0])
    check(int(ogre(s).hp) == 620 and int(hm.base) == 54 and int(hm.radius) == 135 and float(hm.windup) == 1.25 and float(hm.range) == 245
        and float(hm.cooldown) == 4.2, "02 ogre row unchanged")
    check(s.stage.reward == "coil" and s.barrels.size() == 2, "1-3 first clear 感应线圈, two barrels")

func test_trial_order():
    var t: Dictionary = trial_row(BattleSim.new(WaveContent.load_all()))
    var picks: Array = []
    for n in range(1, 10):
        if Combat.nth_ok(t, n):
            picks.append(n)
    check(picks == [2, 5, 8], "strikes 2, 5, 8 are trials (%s)" % str(picks))
    var every3 := {"cast_if": {"nth": {"every": 3}}}
    check(Combat.nth_ok(every3, 3) and not Combat.nth_ok(every3, 2), "without first: every 3rd")

func test_hammer_first():
    var s = bare()
    no_attacks(s)
    var m := boss(s)
    var ev := run_ticks(s, 1)
    var w := of(ev, "warn")
    check(w.size() == 1 and w[0].shape == "circle" and float(w[0].radius) == 135.0 and int(w[0].damage) == 54, "first strike is a hammer")
    check(w[0].end_tick - w[0].start_tick == 75 and m.trial == null and m.shots == 1, "hammer tell 1.25 s")
    # Second strike: rivet trial instead of a hammer.
    ev = run_ticks(s, 75 + 252 + 2)
    check(of(ev, "team_damage").size() == 1 and of(ev, "trial_start").size() == 1 and m.trial != null and m.shots == 2,
        "after the hammer and its cooldown the second strike opens a trial")
    check(of(ev, "warn").size() == 0, "no hammer telegraph for strike 2")

func test_trial_stands_and_reduces():
    var s = bare(content(false))
    no_attacks(s)
    var m := add(s, "ogre", Vector2(360, 600))
    open_trial(s, m)
    var p0: Vector2 = m.p
    var ev := run_ticks(s, 120)
    check(m.p == p0 and of(ev, "warn").is_empty() and m.tell == null, "boss stands and does not attack during the trial")
    var hp0: float = m.hp
    var r: Array = s._apply([s._hit(0, "bruno", m, "normal", 100.0, m.p + Vector2(0, 50))])
    check(int(r[0].amount) == 30 and is_equal_approx(m.hp, hp0 - 30), "trial: damage x0.3")
    var g := add(s, "goblin", Vector2(100, 1000))
    r = s._apply([s._hit(0, "bruno", g, "normal", 10.0, g.p)])
    check(int(r[0].amount) == 10, "other units unaffected")

func test_rivets_any_order():
    for order in [[0, 1], [1, 0]]:
        var s = bare()
        no_attacks(s)
        var m := boss(s)
        open_trial(s, m)
        var spots: Array = m.trial.rivets.map(func(x): return x.p)
        var ev: Array = []
        rally(s, spots[order[0]])
        ev.append_array(run_ticks(s, 18))
        check(m.trial != null and m.trial.rivets[order[0]].broken and not m.trial.rivets[order[1]].broken,
            "rivet %d breaks after 0.3 s on it" % order[0])
        rally(s, spots[order[1]])
        ev.append_array(run_ticks(s, 18))
        var br := of(ev, "rivet_break")
        check(br.size() == 2 and br[0].rivet == order[0] and br[1].rivet == order[1], "order %s: both rivets broken" % str(order))
        check(m.trial == null and m.stun == 180 and of(ev, "stun").size() == 1, "order %s: stun 3 s" % str(order))

func test_rivet_hold_cumulative():
    var s = bare()
    no_attacks(s)
    var m := boss(s)
    open_trial(s, m)
    var spot: Vector2 = m.trial.rivets[0].p
    rally(s, spot)
    run_ticks(s, 10)
    rally(s, spot + Vector2(200, 0))
    run_ticks(s, 30)
    check(m.trial.rivets[0].hold == 10 and not m.trial.rivets[0].broken, "leaving keeps the held time")
    rally(s, spot + Vector2(70, 0))     # exactly on the zone edge counts
    run_ticks(s, 7)
    check(not m.trial.rivets[0].broken, "17 ticks in total: not yet")
    var ev := run_ticks(s, 1)
    check(m.trial.rivets[0].broken and of(ev, "rivet_break").size() == 1, "18th tick in total breaks it")

func test_rivets_need_rally_point():
    var s = bare()
    no_attacks(s)
    var m := boss(s)
    open_trial(s, m)
    var spot: Vector2 = m.trial.rivets[0].p
    # Heroes standing on the rivet while the rally point is 100 u away do nothing.
    rally(s, spot + Vector2(0, 100))
    for h in s.heroes:
        h.p = spot
    s.step()
    s.drain_events()
    check(m.trial.rivets[0].hold == 0, "only the rally point breaks rivets")

func test_trial_success():
    var s = bare()
    no_attacks(s)
    var m := boss(s)
    open_trial(s, m)
    var ev: Array = []
    for r in m.trial.rivets.duplicate():
        rally(s, r.p)
        ev.append_array(run_ticks(s, 18))
    check(m.stun == 180 and of(ev, "trial_end").size() == 1 and of(ev, "trial_end")[0].result == "broken", "trial broken")
    check(of(ev, "team_damage").is_empty() and s.team_hp == s.max_hp, "breaking the rivets costs no HP")
    var r: Array = s._apply([s._hit(0, "bruno", m, "normal", 100.0, m.p + Vector2(0, 50))])
    check(int(r[0].amount) == 150, "stunned: damage x1.5")
    # Bring the squad into reach: still no attack while stunned.
    rally(s, Vector2(360, 1130))
    ev = run_ticks(s, 179)
    check(of(ev, "warn").is_empty() and m.stun == 1 and of(ev, "stun_end").is_empty(), "no attack during the 3 s stun")
    ev = run_ticks(s, 1)
    check(m.stun == 0 and of(ev, "stun_end").size() == 1 and m.cd == 252, "attack cycle restarts after the stun (cd %d)" % m.cd)
    r = s._apply([s._hit(0, "bruno", m, "normal", 100.0, m.p + Vector2(0, 50))])
    check(int(r[0].amount) == 100, "full damage again after the stun")
    ev = run_ticks(s, 260)
    var w := of(ev, "warn")
    check(w.size() == 1 and w[0].shape == "circle" and m.shots == 3, "strike 3 is a hammer again")

func test_trial_timeout():
    # COM-04 timeout: whole-field warning for 0.5 s, then 27 once on every living hero
    # (KES-C-59), then the cycle restarts.
    var s = bare()
    no_attacks(s)
    var m := boss(s)
    open_trial(s, m)
    var start: int = m.trial.start_tick
    s.shield = 10
    var ev := run_ticks(s, 300)
    var w := of(ev, "warn")
    check(w.size() == 1 and w[0].shape == "field" and w[0].end_tick - w[0].start_tick == 30 and w[0].start_tick == start + 300,
        "timeout at 5 s opens a 0.5 s whole-field warning")
    check(s.warnings().filter(func(x): return x.shape == "field").size() == 1, "field warning listed for the view")
    check(of(ev, "team_damage").is_empty() and m.trial != null, "no damage before the warning ends")
    var r: Array = s._apply([s._hit(0, "bruno", m, "normal", 100.0, m.p)])
    check(int(r[0].amount) == 30, "still x0.3 during the warning")
    ev = run_ticks(s, 30)
    var td := of(ev, "team_damage")
    check(td.size() == 3 and td.all(func(e): return int(e.damage) + int(e.absorbed) == 27 and int(e.absorbed) == 10),
        "27 once on each hero (each one's shield first)")
    check(s.team_hp == s.max_hp - 51 and s.shield == 0, "team HP after the timeout")
    check(m.trial == null and m.tell == null and m.cd == 252 and of(ev, "trial_end")[0].result == "timeout", "trial over, cycle restarts")
    ev = run_ticks(s, 200)
    check(of(ev, "team_damage").is_empty() and of(ev, "warn").is_empty(), "the timeout settles only once")
    # Wherever the squad stands, the field warning lands.
    var s2 = bare()
    no_attacks(s2)
    var m2 := boss(s2)
    open_trial(s2, m2)
    run_ticks(s2, 300)
    rally(s2, Vector2(600, 1200))
    var ev2 := run_ticks(s2, 30)
    check(of(ev2, "team_damage").size() == 3 and s2.team_hp == s2.max_hp - 81, "field warning cannot be dodged")

func test_one_rivet_is_not_enough():
    var s = bare()
    no_attacks(s)
    var m := boss(s)
    open_trial(s, m)
    rally(s, m.trial.rivets[1].p)
    var ev := run_ticks(s, 330)
    check(of(ev, "rivet_break").size() == 1 and of(ev, "stun").is_empty(), "one rivet: no stun")
    check(of(ev, "team_damage").size() == 3 and s.team_hp == s.max_hp - 81, "one rivet: timeout 27 on each hero")

func test_aftershock():
    # Above half HP: the hammer only. At or below half: one 0.65 s aftershock, half damage.
    for half in [false, true]:
        var s = bare()
        no_attacks(s)
        var m := boss(s)
        if half:
            m.hp = 310.0
        var ev := run_ticks(s, 76)
        var td := of(ev, "team_damage")
        check(td.size() == 1 and int(td[0].damage) == 54, "hammer lands (half=%s)" % half)
        var after := of(ev, "warn").filter(func(e): return e.get("aftershock", false))
        if not half:
            check(after.is_empty() and m.tell == null, "no aftershock above half HP")
            continue
        check(after.size() == 1 and after[0].end_tick - after[0].start_tick == 39 and int(after[0].damage) == 27, "aftershock 0.65 s, 27")
        var first: Dictionary = of(ev, "warn")[0]
        check(after[0].center == first.center and float(after[0].radius) == float(first.radius), "same spot as the hammer")
        check(m.cd == 252, "cooldown runs from the hammer")
        ev = run_ticks(s, 39)
        td = of(ev, "team_damage")
        check(td.size() == 1 and int(td[0].damage) == 27 and s.team_hp == s.max_hp - 81, "aftershock lands once")
        check(m.tell == null and m.cd == 252 - 39 and of(ev, "warn").is_empty(), "no chained aftershock")
        # Leaving the circle dodges it.
        var s2 = bare()
        no_attacks(s2)
        var m2 := boss(s2)
        m2.hp = 300.0
        run_ticks(s2, 76)
        rally(s2, Vector2(620, 1100))
        for h in s2.heroes:
            h.p = s2.slot_of(h)
        var ev2 := run_ticks(s2, 39)
        check(of(ev2, "team_damage").is_empty() and of(ev2, "enemy_miss").size() == 1, "aftershock can be dodged")

func test_boss_dies_in_trial():
    var s = bare()
    no_attacks(s)
    var m := boss(s)
    open_trial(s, m)
    m.hp = 1.0
    var b: Dictionary = s.heroes[0]
    b.windup = 1
    b.windup_target = m.id
    var ev := run_ticks(s, 1)
    check(of(ev, "kill").size() == 1 and s.outcome == "victory", "boss killed mid-trial: victory")
    check(of(ev, "team_damage").is_empty(), "no timeout damage after the boss is gone")

# COM-05 on the boss stage: the ogre dies and the trial's timeout hit fells every hero on one
# tick -> victory, rewards once. (KES-C-66: no battle clock any more; tick 5400 is where the
# old 90 s limit fell.)
func setup_com05(s):
    no_attacks(s)
    var m := boss(s)
    open_trial(s, m)
    s.tick_count = 5400 - 1
    m.trial.fail = {"attack_id": "boss:fail", "shape": "field", "start_tick": s.tick_count - 29,
        "end_tick": 5400, "damage": 45, "trial": true}
    m.tell = m.trial.fail
    m.hp = 1.0
    s.team_hp = 45
    var b: Dictionary = s.heroes[0]
    b.windup = 1
    b.windup_target = m.id
    return m

func test_com05_boss():
    var s = bare({}, {"first_clear": true})
    setup_com05(s)
    var ev := run_ticks(s, 1)
    check(s.team_hp == 0 and of(ev, "team_damage").size() == 3 and of(ev, "hero_down").size() == 3, "timeout hit felled all three")
    check(of(ev, "kill").size() == 1 and s.mobs.is_empty() and s.tick_count == 5400, "boss died on that tick")
    check(s.outcome == "victory" and s.end_reason == "clear", "same-tick finish on 1-3 is a victory")
    var r1: Dictionary = s.result()
    run_ticks(s, 10)
    s._finish("defeat", "quit")
    var r2: Dictionary = s.result()
    check(r1 == r2 and of(ev, "battle_end").size() == 1, "settles once")
    check(r1.gold == 2 + 15 + 50 and r1.xp == 220 and r1.first_clear == "coil", "one kill + one wave + win + first clear (1-3 first clear XP 220), once")
    check(r1.stars == {"clear": true, "hp": false, "time": false}, "stars: cleared, heroes down, over 75 s")

func test_com05_boss_flow():
    var f = BattleFlow.new(WaveContent.load_all())
    f.new_run("pine_03")
    var s = f.sim
    for w in s.waves:
        w.spawned = true
        w.cleared = true
    s.waves.append({"index": s.waves.size(), "at_tick": 0, "units": {}, "pattern": "boss", "spawned": true,
        "alive": 0, "cleared": false, "has_guard": false})
    s.choice = "test"
    NoSkills.legacy(s)
    setup_com05(s)
    f.step()
    var m: Dictionary = f.result_model()
    check(f.overlay == "result" and m.outcome == "victory" and m.first_clear_name == ("" if GearSwitch.on(f.data) else "感应线圈"), "flow: 1-3 victory with first clear (KES-C-100: no badge with the new gear on)")
    check(m.gold == 67 and m.stars.clear and m.best_count == 1, "flow: one reward, clear star")
    check(f.step().is_empty() and f.result_model() == m, "flow: nothing more after the result")
    check(not f.first_clear_open("pine_03") and f.campaign.cleared("pine_03"), "flow: first clear used, stage won")
    f.retry()
    check(f.sim.opts.first_clear == false, "flow: replay has no second first clear")

# ---- stars ----

func test_stars():
    var s = BattleSim.new(WaveContent.load_all(), "pine_01")
    check(s.stars() == {"clear": false, "hp": false, "time": false}, "unfinished run: no stars")
    # KES-C-59: the "hp" star is 无人倒下: low HP keeps it, one fall (even revived) loses it.
    s.tick_count = 4500
    s.team_hp = 20
    s._finish("victory", "clear")
    check(s.stars() == {"clear": true, "hp": true, "time": true}, "nobody down (20 HP left) at 75.00 s: three stars")
    s.downs = 1
    s.tick_count = 4501
    check(s.stars() == {"clear": true, "hp": false, "time": false}, "a hero went down, 75.02 s: clear only")
    s.downs = 0
    check(s.stars() == {"clear": true, "hp": true, "time": false}, "items judged on their own")
    var d = BattleSim.new(WaveContent.load_all(), "pine_02")
    d.tick_count = 600
    d._finish("defeat", "quit")
    check(d.stars() == {"clear": false, "hp": false, "time": false} and d.team_hp == d.max_hp, "defeat: 0 stars even at full HP")
    check(d.result().stars == d.stars(), "result carries the stars")

func test_campaign():
    var c = Campaign.new(["pine_01", "pine_02", "pine_03"])
    check(c.unlocked("pine_01") and not c.unlocked("pine_02") and not c.unlocked("pine_03"), "only 1-1 open at start")
    check(not c.unlocked("nope"), "unknown stage locked")
    c.record("pine_01", {"clear": false, "hp": false, "time": false})
    check(not c.unlocked("pine_02"), "a defeat unlocks nothing")
    var b: Dictionary = c.record("pine_01", {"clear": true, "hp": false, "time": true})
    check(b == {"clear": true, "hp": false, "time": true} and c.unlocked("pine_02") and not c.unlocked("pine_03"), "1-1 win opens 1-2")
    b = c.record("pine_01", {"clear": true, "hp": true, "time": false})
    check(b == {"clear": true, "hp": true, "time": true} and Campaign.count(b) == 3, "best kept item by item")
    b = c.record("pine_01", {"clear": false, "hp": false, "time": false})
    check(Campaign.count(b) == 3 and c.cleared("pine_01"), "a later defeat keeps the best")
    var copy: Dictionary = c.stars_of("pine_01")
    copy.hp = false
    check(c.stars_of("pine_01").hp, "stars_of returns a copy")

# ---- flow and map ----

func center(r: Rect2) -> Vector2:
    return r.get_center()

# KES-C-59: down marks a run where a hero fell (no 无人倒下 star).
func win(f, down := false, ticks := 3000):
    f.sim.downs = 1 if down else 0
    f.sim.tick_count = ticks
    f.sim._finish("victory", "clear")
    f.step()

# KES-C-79: 选关 opens from home's chapter card (a result goes home first).
func to_map(f) -> bool:
    if f.overlay == "result":
        f.press(center(f.result_buttons().home), 0)
    return f.press(f.layout("home_chapter").get_center(), 0) == "map"

func test_flow_stars_and_map():
    var f = BattleFlow.new()
    check(f.stage_order() == ["pine_01", "pine_02", "pine_03", "pine_04", "pine_05"], "five stages in order (KES-C-39; KES-C-74: from battle.json chapters)")
    # 1-1 defeat: 0 stars, map shows 1-2 and 1-3 locked.
    f.quit()
    var m: Dictionary = f.result_model()
    check(Campaign.count(m.stars) == 0 and m.best_count == 0, "1-1 defeat: 0 stars")
    # KES-C-116: 1-1 is a dungeon now; its time star is the dungeon block's line (60 s, was the field's 66).
    var line := int(f.sim.star_time())
    check(line == int(Content.find_stage(f.data.battle, "pine_01").dungeon.star_time) and m.star_labels == {"clear": "通关", "hp": "无人倒下", "time": "%d 秒内" % line},
        "star labels (KES-C-116: 1-1 dungeon star_time %d; KES-C-37 wording without ≥ ≤; KES-C-59: 无人倒下)" % line)
    check(f.result_buttons().has("home") and not f.result_buttons().has("next"), "defeat: retry + 回据点")
    check(to_map(f) and f.overlay == "map", "map opens from home (KES-C-79)")
    var nodes: Array = f.map_model()
    check(nodes.size() == 5 and nodes[0].label == "1-1 冲出营道" and nodes[2].label == "1-3 攻陷松林要塞"
        and nodes[3].label == "1-4 夜袭伐木场" and nodes[4].label == "1-5 食人魔王座", "map labels")
    check(nodes.slice(1).all(func(n): return not n.unlocked), "1-2 to 1-5 locked at the start")
    check(nodes[0].unlocked and not nodes[1].unlocked and not nodes[2].unlocked, "1-2, 1-3 locked before any win")
    check(f.press(center(nodes[1].rect), 0) == "locked" and f.overlay == "map", "locked stage cannot start")
    check(f.press(Vector2(360, 1060), 0) == "blocked" and f.step().is_empty(), "map swallows other presses and holds time")
    check(f.back() == "back" and f.overlay == "home", "back from the map returns home (KES-C-79: one layer up)")
    check(to_map(f), "map again")
    check(f.press(center(nodes[0].rect), 0) == "select:pine_01" and f.press(f.layout("map_go").get_center(), 0) == "stage:pine_01"
        and f.overlay == "" and f.sim.tick_count == 0, "map picks and starts 1-1")
    # 1-1 win with a hero down and over time: HP and time stars missing.
    win(f, true, 4800)
    m = f.result_model()
    check(m.stars == {"clear": true, "hp": false, "time": false} and m.best_count == 1, "1-1 win: clear only")
    check(f.result_buttons().main_kind == "next" and f.result_buttons().has("retry") and f.result_buttons().has("home"), "win: next + retry + 回据点")
    f.retry()
    win(f, false, 4800)
    m = f.result_model()
    check(m.stars == {"clear": true, "hp": true, "time": false} and m.best == {"clear": true, "hp": true, "time": false}, "retry adds HP")
    check(m.best_before == {"clear": true, "hp": false, "time": false}, "result knows the earlier best")
    f.retry()
    f.quit()
    m = f.result_model()
    check(Campaign.count(m.stars) == 0 and m.best_count == 2, "a defeat keeps 2 best stars")
    f.retry()
    win(f, true, 1700)
    check(f.result_model().best_count == 3, "time star added by a third run")
    # 1-2 now open; 1-3 still locked.
    to_map(f)
    nodes = f.map_model()
    check(nodes[0].count == 3 and nodes[0].cleared and nodes[1].unlocked and not nodes[1].cleared and not nodes[2].unlocked,
        "map: 1-1 three stars, 1-2 open, 1-3 locked")
    check(nodes[1].current and not nodes[0].current, "the map starts on 出战's stage (1-2)")
    check(f.press(center(nodes[2].rect), 0) == "locked", "1-3 locked until 1-2 is won")
    f.press(f.layout("map_go").get_center(), 0)
    f.quit()
    check(not f.campaign.unlocked("pine_03"), "1-2 defeat keeps 1-3 locked")
    f.retry()
    win(f)
    check(f.result_model().next == "pine_03" and f.campaign.unlocked("pine_03"), "1-2 win opens 1-3")
    check(f.press(center(f.result_buttons().next), 0) == "next" and f.sim.stage.id == "pine_03", "next goes to 1-3")
    win(f, false, 3000)
    m = f.result_model()
    check(m.stage_label == "1-3 攻陷松林要塞" and m.reason_text == "要塞攻陷" and Campaign.count(m.stars) == 3, "1-3 result with stars")
    check(m.next == "pine_04" and f.result_buttons().has("next"), "1-3 win offers 1-4 (KES-C-39)")
    check(f.press(center(f.result_buttons().retry), 0) == "retry" and f.sim.stage.id == "pine_03", "retry stays on 1-3")
    f.quit()
    check(f.result_model().best_count == 3 and f.campaign.stars_of("pine_02").clear, "best per stage kept")
    # KES-C-39: 1-3 opens 1-4, 1-4 opens 1-5, and 1-5 is the last stage.
    f.retry()
    win(f, false, 3000)
    m = f.result_model()
    check(m.next == "pine_04" and f.campaign.unlocked("pine_04") and not f.campaign.unlocked("pine_05"), "1-3 win opens 1-4")
    check(f.press(center(f.result_buttons().next), 0) == "next" and f.sim.stage.id == "pine_04", "next goes to 1-4")
    f.quit()
    check(not f.campaign.unlocked("pine_05"), "1-4 defeat keeps 1-5 locked")
    f.retry()
    win(f, false, 2400)
    m = f.result_model()
    check(m.stage_label == "1-4 夜袭伐木场" and m.reason_text == "伐木场肃清" and m.next == "pine_05", "1-4 result opens 1-5")
    check(f.press(center(f.result_buttons().next), 0) == "next" and f.sim.stage.id == "pine_05", "next goes to 1-5")
    win(f, false, 3000)
    m = f.result_model()
    check(m.stage_label == "1-5 食人魔王座" and m.reason_text == "食人魔王倒下" and m.next == "" and not f.result_buttons().has("next"),
        "no stage after 1-5")
    to_map(f)
    check(f.map_model().all(func(n): return n.unlocked and n.cleared), "map: all five cleared")

func test_layout():
    var ui := BattleFlow.load_ui()
    var L: Dictionary = ui.layout
    var screen := Rect2(0, 0, 720, 1280)
    var panel := BattleFlow.rect(L.result_panel)
    # KES-C-79: the main button with 重试 / 回据点 under it, or 回据点 alone.
    for set in [[L.result_main, L.result_sub.left, L.result_sub.right], [L.result_main, L.result_sub.mid]]:
        for i in range(set.size()):
            var a := BattleFlow.rect(set[i])
            check(panel.encloses(a) and a.size.y >= 96 and a.size.x >= 96, "%s in the panel, 48 dp" % a)
            for j in range(i + 1, set.size()):
                check(not a.intersects(BattleFlow.rect(set[j])), "%s apart from %s" % [a, set[j]])
    var f = BattleFlow.new()
    var nodes: Array = f.map_model()
    for i in range(nodes.size()):
        var a: Rect2 = nodes[i].rect
        check(screen.encloses(a) and a.size.y >= 96, "map node %s on screen" % nodes[i].id)
        for j in range(i + 1, nodes.size()):
            check(not a.intersects(nodes[j].rect), "map nodes apart")
    check(nodes.size() == f.stage_order().size(), "one node per stage (KES-C-74: chapter 1 holds all five)")

func test_view():
    var view = load("res://scenes/battle.tscn").instantiate()
    view.save_dir = ""   # K06a: in-memory profile, never the player's save
    view.manual = true
    root.add_child(view)
    var f = view.flow
    f.new_run("pine_03")
    var s = f.sim
    for w in s.waves:
        w.spawned = true
        w.cleared = true
    s.waves.append({"index": s.waves.size(), "at_tick": 0, "units": {}, "pattern": "boss", "spawned": true,
        "alive": 0, "cleared": false, "has_guard": false})
    s.choice = "test"
    var m := add(s, "ogre", Vector2(360, 300))
    add(s, "goblin", Vector2(150, 410))
    open_trial(s, m)
    m.trial.rivets[0].hold = 9
    view.tick(1.0 / 60)
    await process_frame
    await process_frame
    check(view.layer_log.size() == view.layers().size(), "boss trial drawn")
    m.trial.rivets[0].broken = true
    s.tick_count = m.trial.end_tick
    view.tick(1.0 / 60)
    await process_frame
    check(s.warnings().any(func(w): return w.shape == "field"), "field warning drawn")
    m.trial = null
    m.tell = null
    s._apply_all(m, trial_row(s).on_break, {})    # KES-C-97: the stun is the ogre_down buff
    m.stun = 120
    view.tick(1.0 / 60)
    await process_frame
    check(view.layer_log.size() == view.layers().size(), "stunned boss drawn")
    s._finish("victory", "clear")
    view.tick(1.0 / 60)
    await process_frame
    check(f.overlay == "result" and f.result_model().stars.clear, "result with stars drawn")
    check(view.press(center(f.result_buttons().home), 0) == "home" and view.press(f.layout("home_chapter").get_center(), 0) == "map", "map from the view (回据点, chapter card)")
    await process_frame
    await process_frame
    check(f.overlay == "map" and view.layer_log.size() == view.layers().size(), "map drawn")
    view.free()

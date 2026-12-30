extends SceneTree
# KES-C-45 slower opening pace and a friendlier 1-1, headless:
#   1. Field pace (battle.json field_rules.pace): on a field stage the enemies' rest and their
#      warning time are longer than the table values; off the field (options.pace false, timed
#      waves) nothing changes. KES-C-101: the heroes' normal attack and skill cooldowns are the
#      class rows' own (design KES-C-94) and not stretched; gear, blessing and in-run upgrades
#      make them faster. Prints C45_PACE lines for the record.
#   2. 1-1: 普通走位 (casual) clears it every time, 原地不动 and 乱划 do not; casual on all five
#      stages for the record.
#   3. Drag guide on 1-1 until its first clear: shown at the start, gone after a drag, back
#      after standing idle, never on other stages or once 1-1 is cleared.
#   4. Defeat headline (全队倒下 / 主动退出). KES-C-66: no time limit, so no countdown; the top
#      timer counts the battle time up and dims once the time star is out of reach.
#   5. Quit or retry during the boss death show: the confirm note says the win is kept and
#      the result is a victory; before the show it says the quit counts as a defeat.
#   6. The view draws the guide and the timer; the bundled pixel font has every new glyph.
# Scripted fingers do not stand for a real hand.
#   godot --headless --path game --script res://tests/c45_pace.gd
const Unlocks = preload("res://src/meta/unlocks.gd")
const BattleSim = preload("res://src/battle/battle_sim.gd")
const Combat = preload("res://src/battle/combat.gd")
const BattleFlow = preload("res://src/ui/battle_flow.gd")
const Content = preload("res://src/battle/battle_content.gd")
const Progression = preload("res://src/meta/progression.gd")
const Upgrades = preload("res://src/battle/upgrades.gd")
const Play = preload("res://tests/lib/c39_play.gd")
const EnemyRows = preload("res://tests/lib/enemy_rows.gd")    # KES-C-97: enemy skill rows
const STAGES := ["pine_01", "pine_02", "pine_03", "pine_04", "pine_05"]
const SEEDS := [1, 2, 3, 4, 5, 6]
var failures := 0
var data: Dictionary
var settings := ""

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    Unlocks.all_open = true      # KES-C-80: every feature open, no intros (tests/c80_unlocks.gd checks the opening)
    run.call_deferred()

func run():
    data = Content.load_all()
    settings = "user://c45_settings_%d.cfg" % OS.get_process_id()
    test_pace_numbers()
    test_growth_speed()
    test_one_one()
    test_guide()
    test_timer_and_headline()
    test_boss_quit()
    test_glyphs()
    await test_view()
    DirAccess.remove_absolute(settings)
    print("C45_PACE failures=", failures)
    quit(1 if failures else 0)

func flow():
    return BattleFlow.new({}, {}, settings, "")

func hero(s, id: String) -> Dictionary:
    for h in s.heroes:
        if h.stats.id == id:
            return h
    return {}

func sec(s, t: int) -> float:
    return float(t) / s.hz

# Normal attack interval (seconds) of the default team and the first slot's skill cooldown of Nick.
func speeds(s) -> Dictionary:
    var n := hero(s, "nick")
    var ab: Dictionary = n.combat.slots[0]
    var cd := float(ab.cooldown) * float(n.combat.stats.cd_mult) * Upgrades.skill_cd_mult(s)
    return {"bruno": sec(s, s.normal_cd(hero(s, "bruno"))), "penny": sec(s, s.normal_cd(hero(s, "penny"))),
        "nick": sec(s, s.normal_cd(n)), "skill": cd}

func line(tag: String, s) -> Dictionary:
    var v := speeds(s)
    print("C45_PACE %s bruno=%.3fs penny=%.3fs nick=%.3fs fireball_cd=%.2fs" % [tag, v.bruno, v.penny, v.nick, v.skill])
    return v

# ---- 1. pace factors ----

func test_pace_numbers():
    var pc: Dictionary = data.battle.field_rules.pace
    var old = BattleSim.new(data, "pine_01", {"pace": false, "upgrades": false})
    var now = BattleSim.new(data, "pine_01", {"upgrades": false})
    check(old.pace.is_empty() and now.pace.enemy_cd == float(pc.enemy_cd) and not now.pace.has("hero_cd"), "pace only when on, enemies only (%s)" % now.pace)
    var a := line("no pace", old)
    var b := line("field Lv1", now)
    check(a == b and is_equal_approx(b.bruno, 1.2) and is_equal_approx(b.nick, 1.5) and is_equal_approx(b.skill, 4.0),
        "KES-C-101: the heroes keep their class rows' 1.2 s / 1.5 s and the 4 s fireball on the field (%s)" % b)
    # Enemies: rest and warning time.
    for s in [old, now]:
        s.step()
    var g_old: Dictionary = old.mobs.filter(func(m): return m.unit == "goblin")[0]
    var g_now: Dictionary = now.mobs.filter(func(m): return m.unit == "goblin")[0]
    var cd_old := sec(old, old._unit_cd(g_old))
    var cd_now := sec(now, now._unit_cd(g_now))
    print("C45_PACE enemy goblin_cd %.2fs -> %.2fs, goblin_tell %.2fs -> %.2fs, archer_tell %.2fs -> %.2fs, volley_tell %.2fs -> %.2fs" % [cd_old, cd_now,
        float(EnemyRows.slot(data, "goblin").windup), float(EnemyRows.slot(data, "goblin").windup) * float(pc.enemy_tell),
        float(EnemyRows.slot(data, "archer", -1).windup), float(EnemyRows.slot(data, "archer", -1).windup) * float(pc.enemy_tell),
        float(EnemyRows.slot(data, "archer", 0).windup), float(EnemyRows.slot(data, "archer", 0).windup) * float(pc.enemy_tell)])
    check(cd_now > cd_old * 1.3, "enemy rest longer")
    # A goblin's warning: from the tell to the hit is longer by enemy_tell.
    now.heroes[0].p = g_now.p + Vector2(0, 30)
    g_now.cd = 0
    var tell = null
    for i in range(30):
        now._move_mobs()
        if g_now.tell != null:
            tell = g_now.tell
            break
    check(tell != null and int(tell.end_tick) - int(tell.start_tick) == now.ticks(float(EnemyRows.slot(data, "goblin").windup) * float(pc.enemy_tell)),
        "goblin warning stretched by enemy_tell")
    # Boss stage: boss rest stretched by boss_rest.
    var boss = BattleSim.new(data, "pine_03", {"upgrades": false})
    var bm: Dictionary = {}
    boss.step()
    bm = boss.find_mob(boss.boss_id)
    check(boss._rest_ticks(bm) == boss.ticks(float(boss.kit.phases[0].rest) * float(pc.boss_rest)), "boss rest stretched")
    # Off the field: the timed-wave fixture keeps the table values.
    var wave := preload("res://tests/lib/wave_content.gd").load_all()
    var w = BattleSim.new(wave, "pine_01", {})
    check(w.pace.is_empty(), "timed waves keep the old pace")

# ---- 1b. what makes the heroes faster (KES-C-101) ----

func test_growth_speed():
    var fresh = BattleSim.new(data, "pine_01", {"upgrades": false})
    var lv20 = BattleSim.new(data, "pine_01", {"upgrades": false, "level": 20})
    var gear = BattleSim.new(data, "pine_01", {"upgrades": true, "gear": {"bruno": {"coil": 0}}})
    var f := line("Lv1", fresh)
    var t := line("Lv20", lv20)
    var g := line("coil", gear)
    check(f == t, "a level adds power, not speed: the intervals stay (%s / %s)" % [f, t])
    check(g.bruno < f.bruno and is_equal_approx(g.bruno, snappedf(1.2 * 0.92 * 60, 1) / 60.0), "感应线圈: Bruno's attack x0.92")
    Upgrades.grant(gear, "haste", 4)
    Upgrades.grant(gear, "horn", 4)
    var gh := line("coil+haste4+horn4", gear)
    check(gh.bruno < g.bruno and gh.nick < g.nick and gh.skill < g.skill, "疾攻 shortens the attacks, 战号 every hero's skill cooldowns")
    var b := hero(fresh, "bruno")
    Combat.apply_buff(data, b.combat, "blessing", {"over": {"atk_speed": 0.2, "move_pct": 0.1}})
    check(sec(fresh, fresh.normal_cd(b)) == 1.0, "祝福: attack speed +20%, 1.2 s -> 1.0 s")

# ---- 2. 1-1 for a new player ----

func rate(rows: Array) -> float:
    return float(rows.filter(func(r): return r.outcome == "victory").size()) / maxf(1.0, rows.size())

func avg(rows: Array, key: String) -> float:
    var t := 0.0
    for r in rows:
        t += float(r[key])
    return t / maxf(1.0, rows.size())

func report(stage: String, style: String, rows: Array):
    var wins: Array = rows.filter(func(r): return r.outcome == "victory")
    print("C45_RUN %s %s wins=%d/%d avg_win_time=%.1fs avg_win_hp=%.0f%% avg_kills=%.1f" % [stage, style, wins.size(), rows.size(),
        avg(wins, "time"), 100.0 * avg(wins.map(func(r): return {"x": float(r.hp) / r.max_hp}), "x"), avg(rows, "kills")])

func test_one_one():
    for id in STAGES:
        var cas: Array = []
        for sd in SEEDS:
            cas.append(Play.play(id, {"style": "casual", "seed": sd}))
        report(id, "casual", cas)
        if id == "pine_01":
            var still := [Play.play(id, {"style": "still", "seed": 1})]
            var rnd: Array = []
            for sd in SEEDS:
                rnd.append(Play.play(id, {"style": "random", "seed": sd}))
            report(id, "still", still)
            report(id, "random", rnd)
            check(rate(cas) == 1.0, "1-1: plain walking clears it every time (%.2f)" % rate(cas))
            # KES-C-66: no time-out any more; standing still just never gets there.
            check(rate(still) == 0.0 and still[0].outcome == "" and still[0].kills == 0, "1-1: standing still never wins, nothing ends it")
            # KES-C-66: judged inside Play's window (the old 60 s limit of 1-1).
            # KES-C-101: judged inside Play's 90 s window for 1-1 (one class attack every 1.2 s), so
            # random swiping may get there too; it does less often and later than plain walking.
            var rw := rnd.filter(func(r): return r.outcome == "victory")
            check(rate(rnd) < rate(cas) and (rw.is_empty() or avg(rw, "time") > avg(cas, "time")),
                "1-1: random swiping falls short of plain walking (%.2f, %.1f s vs %.1f s)" % [rate(rnd), avg(rw, "time") if not rw.is_empty() else 0.0, avg(cas, "time")])
            check(avg(cas.map(func(r): return {"x": r.time}), "x") < float(Play.JUDGE_SEC[id]) * 0.75,
                "1-1: plain walking has time to spare")

# ---- 3. drag guide ----

func steps(f, n: int):
    for i in range(n):
        f.step()

func test_guide():
    var f = flow()
    f.new_run("pine_01")
    f.sim.up.on = false
    f.step()
    var g: Dictionary = f.hud().guide
    check(not g.is_empty() and g.text == f.text("guide_stick") and not g.again, "1-1 on a new profile shows the drag guide")
    var near: Vector2 = Vector2.INF
    for m in f.sim.mobs:
        if m.p.distance_to(f.sim.center) < near.distance_to(f.sim.center):
            near = m.p
    # KES-C-116: 1-1 is a dungeon now; with the nearest enemy rooms away (or out of sight) the hand
    # points the way toward it, reach long (BattleFlow.guide_model).
    var reach := float(f.ui.drag_guide.reach)
    var seen: bool = near.distance_to(f.sim.center) <= reach * 3.0 and f.sim.can_see(f.sim.center, near)
    var want: Vector2 = near if seen or not f.dungeon_sim() else f.sim.center + (near - f.sim.center).normalized() * reach
    check(g.to.is_equal_approx(want) and g.from == f.sim.center, "the guide points from the squad toward the nearest enemy")
    # Drag: the rally point travels past drag_px and the guide goes.
    var start: Vector2 = f.sim.center
    check(f.press(Vector2(360, 900), 1) == "rally", "finger down on the field")
    for i in range(40):
        f.move(1, Vector2(360, 900 - i * 10))
        f.step()
    check(f.sim.center.distance_to(start) > float(f.ui.drag_guide.drag_px) and f.hud().guide.is_empty(), "a drag hides the guide")
    # Standing still for idle_sec brings it back.
    f.release(1)
    steps(f, roundi(float(f.ui.drag_guide.idle_sec) * 60) + 30)
    g = f.hud().guide
    check(not g.is_empty() and g.again, "standing idle brings the guide back")
    # Not on other stages, not in the result.
    f.sim._finish("defeat", "quit")
    f.step()
    check(f.hud().guide.is_empty(), "no guide on the result")
    f.new_run("pine_02")
    f.step()
    check(f.hud().guide.is_empty(), "no guide on 1-2")
    # Once 1-1 is cleared it never shows again.
    f.new_run("pine_01")
    f.sim.tick_count = 600
    f.sim._finish("victory", "clear")
    f.step()
    f.new_run("pine_01")
    f.step()
    check(not f.first_clear_open("pine_01") and f.hud().guide.is_empty(), "no guide after the first clear")

# ---- 4. timer and headline ----

func test_timer_and_headline():
    var f = flow()
    f.new_run("pine_01")
    f.sim.up.on = false
    f.step()
    var star: float = f.sim.star_time()
    check(f.hud().timer == "0:00" and f.hud().star_ok, "the timer starts at 0:00 (%s)" % f.hud().timer)
    check(not f.hud().has("countdown") and not f.ui.has("countdown_sec"), "no last-seconds countdown")
    f.sim.tick_count = roundi(star * 60) - 1
    f.step()
    check(f.hud().star_ok, "inside the star time the timer is lit")
    # KES-C-133: ten seconds past the stage's star time (1-1's is 75 s now), not a fixed 1:10.
    var past := roundi(star) + 10
    f.sim.tick_count = past * 60 - 1
    f.step()
    var lbl := "%d:%02d" % [past / 60, past % 60]
    check(f.hud().timer == lbl and not f.hud().star_ok, "%s counted up, past the star time (%d s, %s)" % [lbl, roundi(star), f.hud().timer])
    # Well past every old limit (125 s): still running, no defeat on time.
    f.sim.tick_count = 300 * 60
    f.step()
    check(f.sim.outcome == "" and f.overlay == "" and f.hud().timer == "5:00", "no time-out at 5:00 (%s)" % f.sim.end_reason)
    f.new_run("pine_01")
    f.sim.team_hp = 0
    f.sim._finish("defeat", "hp")
    f.step()
    check(f.result_model().headline == "全队倒下", "team down: big 全队倒下")
    f.new_run("pine_01")
    f.pause()
    f.quit()
    check(f.result_model().headline == "主动退出", "quit: big 主动退出")
    f.new_run("pine_01")
    f.sim.tick_count = 600
    f.sim._finish("victory", "clear")
    f.step()
    check(f.result_model().headline == "胜利", "a victory keeps 胜利")

# ---- 5. quit during the boss death show ----

func open_confirm(f, action: String):
    f.press(f.layout("pause").get_center(), 1)
    var b: Dictionary = f.ui.layout.panel_buttons
    f.press(BattleFlow.rect(b[action]).get_center(), 1)

func test_boss_quit():
    for action in ["quit", "retry"]:
        var f = flow()
        f.new_run("pine_03")
        f.sim.up.on = false
        f.step()
        open_confirm(f, action)
        check(f.overlay == "confirm" and f.confirm_note() == f.text("confirm_keep") % f.kept_gold(), "%s before the boss falls: defeat note" % action)
        f.press(BattleFlow.rect(f.ui.layout.confirm_buttons.no).get_center(), 1)
        f.press(BattleFlow.rect(f.ui.layout.panel_buttons.resume).get_center(), 1)
        var b = f.sim.find_mob(f.sim.boss_id)
        b.hp = 0
        f.step()
        check(f.sim.boss_dying() and f.overlay == "", "%s: death show running" % action)
        var t0: String = f.hud().timer
        for k in range(90):
            f.step()
        check(f.hud().timer == t0, "the timer stops at the killing blow during the death show")
        open_confirm(f, action)
        check(f.overlay == "confirm" and f.confirm_note() == f.text("confirm_win"), "%s during the death show: the note says the win is kept" % action)
        f.press(BattleFlow.rect(f.ui.layout.confirm_buttons.yes).get_center(), 1)
        if action == "quit":
            var m: Dictionary = f.result_model()
            check(f.overlay == "result" and m.outcome == "victory" and m.reason == "clear" and m.headline == "胜利", "quit during the show: victory result")
            check(f.campaign.cleared("pine_03"), "quit during the show: the clear is booked")
        else:
            check(f.overlay == "" and f.sim.outcome == "" and f.campaign.cleared("pine_03"), "retry during the show: the win is booked, a new run starts")

# ---- 6. glyphs and drawing ----

func test_glyphs():
    var ui := BattleFlow.load_ui()
    var font := FontFile.new()
    font.load_dynamic_font(str(ui.font_file))
    var missing := ""
    var texts: Array = ["guide_drag", "confirm_win", "headline_hp", "headline_quit", "defeat_line"].map(func(k): return str(ui.text[k]))
    texts.append("加快")   # KES-C-66 boss haste float text (battle_fx.gd)
    for t in texts:
        for c in str(t):
            if c.strip_edges() != "" and not font.has_char(c.unicode_at(0)) and not missing.contains(c):
                missing += c
    check(missing == "", "bundled pixel font has every new glyph (%s)" % missing)

func test_view():
    var view = load("res://scenes/battle.tscn").instantiate()
    view.save_dir = ""
    view.manual = true
    view.settings_path = settings
    root.add_child(view)
    var f = view.flow
    f.new_run("pine_01")
    f.sim.up.on = false
    view.tick(1.0 / 60)
    await process_frame
    check(not f.hud().guide.is_empty() and view.layer_log.size() == view.layers().size(), "view draws the drag guide")
    f.sim.tick_count = 200 * 60
    view.tick(2.0 / 60)
    await process_frame
    check(f.overlay == "" and not f.hud().star_ok and view.layer_log.size() == view.layers().size(), "view draws the dimmed timer at 3:20, no time-out")
    view.free()

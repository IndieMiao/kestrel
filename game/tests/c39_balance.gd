extends SceneTree
# KES-C-39 five stages (1-1 to 1-5) and difficulty tuning, headless:
#   1. 1-4 (kill goal) and 1-5 (boss, second skill kit) unlock in order on the map and are
#      played through BattleFlow with the scripted finger to the result; the gold is booked
#      and the profile on disk holds it after a restart.
#   2. Win rates per stage of 原地不动 (still), 站桩 (park), 乱划 (random) and 走位 (active,
#      reaction 0 / 0.15 / 0.3 s) on a fresh profile: the first three clearly below 走位.
#   3. The same stage with other upgrade builds and other gear: time and HP left differ.
#   4. 1-3 and 1-5: the growth reference clears them (KES-C-66: the boss pressure on a fresh
#      profile is checked in tests/c66_no_limit.gd).
# Scripted fingers do not stand for a real hand (docs/plans/C-39.md). Prints C39_* lines
# for that file.
#   godot --headless --path game --script res://tests/c39_balance.gd
const Unlocks = preload("res://src/meta/unlocks.gd")
const BattleFlow = preload("res://src/ui/battle_flow.gd")
const Content = preload("res://src/battle/battle_content.gd")
const Progression = preload("res://src/meta/progression.gd")
const Campaign = preload("res://src/meta/campaign.gd")
const Finger = preload("res://tests/lib/scripted_finger.gd")
const LevelUp = preload("res://tests/lib/levelup.gd")
const Play = preload("res://tests/lib/c39_play.gd")
const STAGES := ["pine_01", "pine_02", "pine_03", "pine_04", "pine_05"]
const SEEDS := [1, 2]
const RANDOM_SEEDS := [1, 2, 3, 4, 5, 6]
const DELAYS := [0, 9, 18]          # ticks: 0, 0.15, 0.3 s
const ROOT := "user://c39_test"
const FLOW_SEED := 3                 # pinned run seed for the flow playthrough (level-up offers, loot)
var failures := 0
var data: Dictionary
var active_fresh := {}               # stage -> 走位 rows on a fresh profile (test_styles, reused by test_growth)

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    Unlocks.all_open = true      # KES-C-80: every feature open, no intros (tests/c80_unlocks.gd checks the opening)
    data = Content.load_all()
    test_data()
    test_flow()
    test_styles()
    test_builds()
    test_gear()
    test_growth()
    print("C39_BALANCE failures=", failures)
    quit(1 if failures else 0)

# ---- growth reference ----

# 成长后 reference profile (docs/plans/C-39.md): team level 8, blue 锋刃 and 重甲, 感应线圈,
# 锋利 3/3, 急袭 2/2, 强攻 1/2 and 强健 1/3 (7 of 8 talent points; KES-C-77 tree). KES-C-60: the
# three pieces are worn by Bruno, the lead (where the schema 7 migration puts a team's set).
func grown_body() -> Dictionary:
    var b := {"level": 8, "xp": 0, "wallet": {"coins": 0, "scrap": 0}, "talent_refund": 0,
        "gear": {"stock": {"edge": [0, 0, 1, 0, 0], "plate": [0, 0, 1, 0, 0], "coil": [1, 0, 0, 0, 0]},
            "worn": {"bruno": {"weapon": {"id": "edge", "q": 2}, "armor": {"id": "plate", "q": 2}, "badge": {"id": "coil", "q": 0}}}},
        "talents": {"strike": 3, "haste": 2, "cast": 1, "vigor": 1}}
    return b

func grown_opts() -> Dictionary:
    return Progression.loadout(grown_body(), data)

# ---- 1. stages and flow ----

func test_data():
    check(Campaign.stage_order(data.battle) == STAGES, "stage order 1-1 to 1-5 (KES-C-74: battle.json chapters)")
    var b: Dictionary = data.battle
    var s4 := Content.find_stage(b, "pine_04")
    var s5 := Content.find_stage(b, "pine_05")
    check(s4.goal.has("kills") and not s4.field.has("boss"), "1-4 is a kill stage")
    check(s5.goal.has("boss") and str(s5.field.boss.kit) == "pine_ogre_ii", "1-5 is a boss stage with its own kit")
    var k1: Dictionary = b.boss_kits.pine_ogre
    var k2: Dictionary = b.boss_kits.pine_ogre_ii
    var rot := func(k): return k.phases.map(func(p): return p.rotation)
    check(rot.call(k1) != rot.call(k2), "1-5 boss uses another skill mix")
    check(float(s5.field.boss.hp) > float(Content.find_stage(b, "pine_03").field.boss.hp), "1-5 boss tougher than 1-3")
    check(int(k2.skills.slam.hit) > int(k1.skills.slam.hit) and int(k2.skills.sweep.lines) > int(k1.skills.sweep.lines),
        "1-5 boss hits harder and sweeps wider")

func wipe(dir: String):
    if not DirAccess.dir_exists_absolute(dir):
        return
    for f in DirAccess.get_files_at(dir):
        DirAccess.remove_absolute(dir.path_join(f))
    for d in DirAccess.get_directories_at(dir):
        wipe(dir.path_join(d))
    DirAccess.remove_absolute(dir)

func fresh_dir(name: String) -> String:
    var d := ROOT.path_join("%s_%d" % [name, OS.get_process_id()])
    wipe(d)
    DirAccess.make_dir_recursive_absolute(d)
    return d

func flow(dir: String):
    return BattleFlow.new({}, {}, ROOT.path_join("settings_%d.cfg" % OS.get_process_id()), dir)

func shortcut_win(f):
    f.sim.team_hp = f.sim.max_hp
    f.sim.tick_count = 1200
    f.sim._finish("victory", "clear")
    f.step()

# Plays the open run with the scripted finger (level-up cards pressed on the panel) to its
# result; the run seed is pinned before the first tick so the test repeats.
func play_flow(f) -> Dictionary:
    f.sim.opts["seed"] = FLOW_SEED
    var guard := 0
    while f.overlay != "result" and guard < 12000:
        guard += 1
        if f.overlay == "levelup":
            LevelUp.flow(f)
            continue
        Finger.active(f.sim, false)
        f.step()
    return f.result_model()

func test_flow():
    var dir := fresh_dir("flow")
    var f = flow(dir)
    var nodes: Array = []
    for id in ["pine_01", "pine_02", "pine_03"]:
        f.new_run(id)
        shortcut_win(f)
    # KES-C-79: 回据点, the chapter card opens 选关; a tap picks a stage, 出战 starts it.
    f.press(f.result_buttons().home.get_center(), 1)
    f.press(f.layout("home_chapter").get_center(), 1)
    nodes = f.map_model()
    check(nodes.map(func(n): return n.id) == STAGES, "map lists five stages")
    check(nodes[3].unlocked and not nodes[3].cleared and not nodes[4].unlocked, "after 1-3: 1-4 open, 1-5 locked")
    check(f.press(nodes[4].rect.get_center(), 1) == "locked", "1-5 locked until 1-4 is won")
    check(f.press(nodes[3].rect.get_center(), 1) == "select:pine_04" and f.press(f.layout("map_go").get_center(), 1) == "stage:pine_04"
        and f.sim.stage.id == "pine_04", "map starts 1-4")
    var coins0: int = f.coins()
    var m4: Dictionary = play_flow(f)
    check(m4.outcome == "victory" and m4.reason_text == "伐木场肃清" and m4.kills >= 55 and m4.total == 55, "1-4 played to a kill victory")
    check(m4.gold == m4.kills * 1 + 3 * 15 + 70 and m4.xp == 30 and f.coins() == coins0 + m4.gold, "1-4 pays its gold and XP (KES-C-74: 1 a kill, 15 a milestone, 70)")
    check(m4.next == "pine_05" and f.campaign.unlocked("pine_05"), "1-4 win opens 1-5")
    print("C39_FLOW stage=pine_04 outcome=%s time=%.2fs hp=%d/%d kills=%d gold=%d xp=%d" % [m4.outcome, m4.time, m4.hp,
        m4.max_hp, m4.kills, m4.gold, m4.xp])
    # 1-5 with the growth reference (written into the profile like the growth screen would).
    var g := grown_body()
    for k in ["level", "talents", "talent_refund"]:
        f.profile[k] = g[k]
    f.profile.gear = g.gear
    f.save()
    check(f.press(f.result_buttons().next.get_center(), 1) == "next" and f.sim.stage.id == "pine_05", "next goes to 1-5")
    check(f.sim.opts.level == 8 and f.sim.opts.gear.bruno.size() == 3, "1-5 run uses the grown loadout")
    var coins1: int = f.coins()
    var m5: Dictionary = play_flow(f)
    check(m5.outcome == "victory" and m5.reason_text == "食人魔王倒下" and f.sim.boss_dead and m5.total == 0, "1-5 played to a boss victory")
    var w5: int = f.sim.result().waves_cleared
    check(m5.gold == m5.kills * 1 + w5 * 15 + 90 and m5.xp == 45 and f.coins() == coins1 + m5.gold, "1-5 pays its gold and XP (KES-C-74: 1, 15, 90)")
    check(m5.next == "" and not f.result_buttons().has("next"), "1-5 is the last stage")
    print("C39_FLOW stage=pine_05 outcome=%s time=%.2fs hp=%d/%d kills=%d gold=%d xp=%d" % [m5.outcome, m5.time, m5.hp,
        m5.max_hp, m5.kills, m5.gold, m5.xp])
    # Restart: the profile on disk holds both clears and the coins.
    var h = flow(dir)
    check(h.coins() == f.coins() and h.coins() > 0, "coins survive a restart (%d)" % h.coins())
    check(h.campaign.cleared("pine_04") and h.campaign.cleared("pine_05"), "1-4 and 1-5 clears survive a restart")
    check(h.profile.stages.pine_04.first and h.profile.stages.pine_05.first, "first clears booked")
    wipe(dir)

# ---- 2. styles ----

func rate(rows: Array) -> float:
    return float(rows.filter(func(r): return r.outcome == "victory").size()) / maxf(1.0, rows.size())

func mean(rows: Array, key: String, wins_only := true) -> float:
    var xs := rows.filter(func(r): return not wins_only or r.outcome == "victory")
    if xs.is_empty():
        return 0.0
    var t := 0.0
    for r in xs:
        t += float(r[key]) if key != "hp_ratio" else float(r.hp) / float(r.max_hp)
    return t / xs.size()

func runs(stage: String, style: String, opts: Dictionary, seeds: Array, delays: Array = [0], build: Array = []) -> Array:
    var out: Array = []
    for sd in seeds:
        for d in delays:
            out.append(Play.play(stage, {"style": style, "seed": sd, "seen": d, "opts": opts, "build": build}))
    return out

func line(tag: String, stage: String, what: String, rows: Array):
    print("C39_%s %s %s wins=%d/%d avg_win_time=%.1fs avg_win_hp=%.0f%% avg_kills=%.1f boss_left=%.0f%%" % [tag, stage, what,
        rows.filter(func(r): return r.outcome == "victory").size(), rows.size(), mean(rows, "time"), mean(rows, "hp_ratio") * 100,
        mean(rows, "kills", false), mean(rows, "boss_left", false) * 100])

func test_styles():
    for id in STAGES:
        var still := runs(id, "still", {}, [1])
        var park := runs(id, "park", {}, [1])
        var rnd := runs(id, "random", {}, RANDOM_SEEDS)
        var act := runs(id, "active", {}, SEEDS, DELAYS)
        active_fresh[id] = act
        line("STYLE", id, "still", still)
        line("STYLE", id, "park", park)
        line("STYLE", id, "random", rnd)
        line("STYLE", id, "active", act)
        check(rate(still) == 0.0 and rate(park) == 0.0, "%s: standing still and parking never clear" % id)
        check(rate(rnd) <= 0.34, "%s: random swiping rarely clears (%.2f)" % [id, rate(rnd)])
        check(rate(act) >= (0.5 if id == "pine_05" else 0.8), "%s: walking the squad clears (%.2f)" % [id, rate(act)])
        check(rate(act) >= rate(rnd) + 0.4, "%s: walking clearly beats random swiping (%.2f vs %.2f)" % [id, rate(act), rate(rnd)])

# ---- 3. builds and gear ----

# Spread of a comparison: max - min of the average win time and of the average HP ratio left.
func spread(table: Dictionary) -> Dictionary:
    var ts: Array = []
    var hs: Array = []
    for k in table:
        ts.append(mean(table[k], "time"))
        hs.append(mean(table[k], "hp_ratio"))
    return {"time": ts.max() - ts.min(), "hp": hs.max() - hs.min()}

func test_builds():
    for id in ["pine_02", "pine_04"]:
        var table := {}
        for name in ["first", "offense", "defense", "summon", "control"]:
            table[name] = runs(id, "active", {}, SEEDS, [9], LevelUp.BUILDS[name])
            line("BUILD", id, name, table[name])
        table["none"] = runs(id, "active", {"upgrades": false}, SEEDS, [9])
        line("BUILD", id, "none", table["none"])
        var sp := spread(table)
        check(sp.time >= 4.0 or sp.hp >= 0.15, "%s: builds change time or HP (%.1f s, %.0f%%)" % [id, sp.time, sp.hp * 100])
        check(rate(table["none"]) <= rate(table["first"]), "%s: no upgrades never beats taking them" % id)

const GEAR_SETS := {
    "none": {},
    "edge+plate": {"gear": ["edge", "plate"], "gear_q": {"edge": 2, "plate": 2}},
    "spring+boots": {"gear": ["spring", "boots"], "gear_q": {"spring": 2, "boots": 2}},
    "edge+boots+coil": {"gear": ["edge", "boots", "coil"], "gear_q": {"edge": 2, "boots": 2, "coil": 0}},
}

func test_gear():
    for id in ["pine_04", "pine_03"]:
        var table := {}
        for name in GEAR_SETS:
            table[name] = runs(id, "active", GEAR_SETS[name], SEEDS, [9])
            line("GEAR", id, name, table[name])
        var sp := spread(table)
        check(sp.time >= 4.0 or sp.hp >= 0.15, "%s: gear changes time or HP (%.1f s, %.0f%%)" % [id, sp.time, sp.hp * 100])

# ---- 4. boss pressure and growth ----

func test_growth():
    for id in ["pine_03", "pine_05"]:
        var fresh: Array = active_fresh[id]
        var grown := runs(id, "active", grown_opts(), SEEDS, DELAYS)
        line("GROWTH", id, "fresh", fresh)
        line("GROWTH", id, "grown", grown)
        var hp_f := mean(fresh, "hp_ratio")
        # KES-C-67: rocks near the fight replace the far safe circles, so the zero-delay finger no
        # longer bleeds on its way across the field during barrages: 1-3 ends at about 75% HP
        # (was 59%). Pressure is now "loses a fifth of its HP or more" (was 40%).
        # KES-C-66: a fresh profile reacting in 0.5 s is checked in tests/c66_no_limit.gd as well.
        check(rate(fresh) < 1.0 or hp_f <= 0.8, "%s: the boss presses a fresh profile (wins %.2f, HP %.0f%%)" % [id, rate(fresh), hp_f * 100])
        check(rate(grown) >= 0.83, "%s: the grown profile clears it (%.2f)" % [id, rate(grown)])
        check(rate(grown) >= rate(fresh) and mean(grown, "time") < mean(fresh, "time"), "%s: growth clears more and faster" % id)

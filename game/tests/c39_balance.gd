extends SceneTree
# KES-C-39 five stages (1-1 to 1-5) and difficulty tuning, headless:
#   1. 1-4 (kill goal) and 1-5 (boss, second skill kit) unlock in order on the map and are
#      played through BattleFlow with the scripted finger to the result; the gold is booked
#      and the profile on disk holds it after a restart.
#   2. Win rates per stage of 原地不动 (still), 站桩 (park), 乱划 (random) and 走位 (active,
#      reaction 0 / 0.15 / 0.3 s) on a fresh profile, 1-1 to 1-4: the first three clearly
#      below 走位.
#   4. 1-3 styles and the growth reference: tests/c39_fort.gd (KES-C-101, split for the 90 s limit).
# KES-C-84: 1-5 styles and growth are tests/c39_boss.gd, builds and gear (3.) are
# tests/c39_builds.gd, so each engine test stays well inside the 90 s limit; the runs, C39_*
# lines and judgements are shared in tests/lib/c39_rows.gd. Scripted fingers do not stand for
# a real hand (docs/plans/C-39.md). Prints C39_* lines for that file.
# KES-C-116: the chapter's stages are dungeons now (tests/c116_chapter.gd); 1-4 and 1-5 here are judged by the field's kill goal, milestones and boss route, so this test
# runs on 0.5.0's field (each stage's dungeon block taken out, Content.field_stages, the fallback
# battle.json keeps).
#   godot --headless --path game --script res://tests/c39_balance.gd
const Showcase = preload("res://src/meta/showcase.gd")   # KES-C-122 test seam
const Unlocks = preload("res://src/meta/unlocks.gd")
const BattleFlow = preload("res://src/ui/battle_flow.gd")
const Content = preload("res://src/battle/battle_content.gd")
const Campaign = preload("res://src/meta/campaign.gd")
const Finger = preload("res://tests/lib/scripted_finger.gd")
const LevelUp = preload("res://tests/lib/levelup.gd")
const Rows = preload("res://tests/lib/c39_rows.gd")
const Heroes = preload("res://src/meta/heroes.gd")
const HeroPath = preload("res://tests/lib/hero_path.gd")
const STAGES := ["pine_01", "pine_02", "pine_03", "pine_04", "pine_05"]
const ROOT := "user://c39_test"
const FLOW_SEED := 3                 # pinned run seed for the flow playthrough (level-up offers, loot)
var failures := 0
var data: Dictionary
var active_fresh := {}               # stage -> 走位 rows on a fresh profile (test_styles, reused by test_growth)

func check_all(results: Array):
    for r in results:
        check(r[0], r[1])

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

# KES-C-100: gear.json ships the new gear on; this test checks the old three-slot gear, workshop and
# first clear badges (still there behind the switch), so it runs with the switch off (Gear.test_off).
const GearSwitch = preload("res://src/meta/gear.gd")

func _initialize():
    Showcase.off = true     # KES-C-122: the hero show and its 编队 guide are tests/c122_showcase.gd's subject
    GearSwitch.test_off = true
    Unlocks.all_open = true      # KES-C-80: every feature open, no intros (tests/c80_unlocks.gd checks the opening)
    data = Content.load_all()
    test_data()
    test_flow()
    test_styles()
    print("C39_BALANCE failures=", failures)
    quit(1 if failures else 0)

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
    var row := func(k, sid): return data.abilities.abilities[str(k.skills[sid])]     # KES-C-97: the kits' skill rows
    check(int(row.call(k2, "slam").base) > int(row.call(k1, "slam").base) and int(row.call(k2, "sweep").count) > int(row.call(k1, "sweep").count),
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
    return BattleFlow.new(Content.field_stages(Content.load_all()), {}, ROOT.path_join("settings_%d.cfg" % OS.get_process_id()), dir)

func shortcut_win(f):
    f.sim.team_hp = f.sim.max_hp
    f.sim.tick_count = 1200
    f.sim._finish("victory", "clear")
    f.step()

# Plays the open run with the scripted finger (level-up cards pressed on the panel) to its
# result; the run seed is pinned before the first tick so the test repeats. KES-C-84: the
# rock stream of a boss stage (BattleSim._cover_rng, KES-C-67) is seeded from the run seed when
# the sim is built, so it is pinned the same way here (before, the 1-5 C39_FLOW line changed
# from run to run).
func play_flow(f) -> Dictionary:
    f.sim.opts["seed"] = FLOW_SEED
    f.sim._cover_rng.seed = hash("%d/%s/cover" % [FLOW_SEED, str(f.sim.stage.get("id", ""))])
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
    check(m4.gold == m4.kills * 1 + 3 * 15 + 70 and m4.xp == Heroes.stage_xp(data, "pine_04", true, true) and f.coins() == coins0 + m4.gold,
        "1-4 pays its gold and XP (KES-C-74: 1 a kill, 15 a milestone, 70; KES-C-101: each hero 200 for the first clear)")
    check(m4.next == "pine_05" and f.campaign.unlocked("pine_05"), "1-4 win opens 1-5")
    print("C39_FLOW stage=pine_04 outcome=%s time=%.2fs hp=%d/%d kills=%d gold=%d xp=%d" % [m4.outcome, m4.time, m4.hp,
        m4.max_hp, m4.kills, m4.gold, m4.xp])
    # 1-5 with the growth reference (written into the profile like the growth screen would).
    # KES-C-101: every owned hero at level 8 with the plain point path, the gear on Bruno.
    var g := Rows.grown_body()
    for id in f.profile.heroes.owned:
        f.profile.heroes.owned[id] = HeroPath.spend(data, str(id), int(g.level)).heroes.owned[id]
    f.profile.gear = g.gear
    f.save()
    check(f.press(f.result_buttons().next.get_center(), 1) == "next" and f.sim.stage.id == "pine_05", "next goes to 1-5")
    check(f.sim.opts.heroes.bruno.level == 8 and f.sim.opts.gear.bruno.size() == 3, "1-5 run uses the grown loadout")
    var coins1: int = f.coins()
    var m5: Dictionary = play_flow(f)
    check(m5.outcome == "victory" and m5.reason_text == "食人魔王倒下" and f.sim.boss_dead and m5.total == 0, "1-5 played to a boss victory")
    var w5: int = f.sim.result().waves_cleared
    check(m5.gold == m5.kills * 1 + w5 * 15 + 90 and m5.xp == Heroes.stage_xp(data, "pine_05", true, true) and f.coins() == coins1 + m5.gold,
        "1-5 pays its gold and XP (KES-C-74: 1, 15, 90; KES-C-101: each hero 320 for the first clear)")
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

func test_styles():
    # KES-C-101: 1-3 styles and growth are tests/c39_fort.gd (90 s engine test limit).
    for id in ["pine_01", "pine_02", "pine_04"]:
        var st: Dictionary = Rows.styles(id)
        active_fresh[id] = st.active
        check_all(st.checks)

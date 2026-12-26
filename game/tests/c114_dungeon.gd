extends SceneTree
# KES-C-114 the fourth dungeon experiment (KES-C-113) in the main line, the game itself unchanged.
#  1. The game: the main scene is still scenes/battle.tscn; its own flow (BattleFlow, no content
#     given) has no dungeon stage, the map the same two chapter tabs, 出战 on 1-1.
#  2. The dungeon scene (scenes/dungeon.tscn, DungeonView over DungeonFlow) is driven by the
#     autopilot through both stages to victory with the fourth version's defaults: fog on and
#     drawn, every ambience switch on, trees fading; 随机地下城 in the jungle art, 地下城首领 in the
#     dungeon art with the boss down on the way. A dungeon run is a trial: the profile's wallet
#     and the campaign's stars are untouched.
#   godot --headless --path game --script res://tests/c114_dungeon.gd
const BattleFlow = preload("res://src/ui/battle_flow.gd")
const Content = preload("res://src/battle/battle_content.gd")
const Campaign = preload("res://src/meta/campaign.gd")
const Unlocks = preload("res://src/meta/unlocks.gd")
const Pilot = preload("res://tests/lib/dungeon_pilot.gd")
const CFG := "user://c114_dungeon.cfg"
const PINE := ["pine_01", "pine_02", "pine_03", "pine_04", "pine_05"]
var failures := 0
var checks := 0

func check(ok: bool, what: String):
    checks += 1
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    Unlocks.all_open = true      # KES-C-80: every feature open, no intros
    run.call_deferred()

func run():
    game_unchanged()
    await both_stages()
    DirAccess.remove_absolute(CFG)
    print("C114_DUNGEON failures=", failures, " checks=", checks)
    quit(1 if failures else 0)

# ---- 1. the game ----

func game_unchanged():
    var main := str(ProjectSettings.get_setting("application/run/main_scene"))
    check(main == "res://scenes/battle.tscn", "the main scene is the game's (%s)" % main)
    var f = BattleFlow.new({}, {}, CFG, "")
    # KES-C-116: the chapter's stages are dungeons now, so the game's content reads dungeon.json
    # (tests/c116_chapter.gd checks the game); still no lab stage in it.
    check(f.data.has("dungeon"), "the game's content reads dungeon.json (KES-C-116)")
    check(f.stage_order() == PINE and f.stage_order() == Campaign.stage_order(Content.load_all().battle), "the stage order is the campaign's (%s)" % [f.stage_order()])
    check(not f.data.battle.stages.any(func(st): return str(st.id).begins_with("dungeon_")), "no dungeon stage among the game's stages")
    check(f.open_home() and f.open_map(), "the map opens")
    var tabs: Array = f.chapter_model()
    check(tabs.size() == 2 and tabs[0].name == "松林要塞" and tabs[1].soon, "the map: the same two chapter tabs (%d)" % tabs.size())
    check(f.map_model().map(func(n): return n.id) == PINE, "chapter 1 rows 1-1 .. 1-5")
    check(f.press(f.layout("map_go").get_center(), 0) == "stage:pine_01" and f.sim.stage.id == "pine_01", "出战 1-1")

# ---- 2. both dungeon stages through the dungeon scene ----

func both_stages():
    DirAccess.remove_absolute(CFG)
    var v = load("res://scenes/dungeon.tscn").instantiate()
    v.manual = true
    v.save_dir = ""
    v.settings_path = CFG
    v.home_at_start = false
    root.add_child(v)
    await process_frame
    var f = v.flow
    var wallet: Dictionary = f.profile.wallet.duplicate(true)
    var stars: Dictionary = f.campaign.best.duplicate(true)
    check(f.fog_on() and f.amb_mode("occlude") == "fade", "fog on, trees fade by default")
    check(f.data.dungeon.ambience.items.all(func(it): return it.has("modes") or f.amb_on(str(it.id))), "every ambience switch on by default")
    for c in [["dungeon_01", 3, "jungle", false], ["dungeon_02", 2, "dungeon", true]]:
        f.next_seed = c[1]
        f.new_run(c[0])
        f.sim.opts["seed"] = 7      # the run's random streams (upgrade offers) fixed for the test
        f.sim.reset()
        check(f.dungeon_sim() and f.trial and f.theme == c[2], "%s: a dungeon trial in the %s art (%s)" % [c[0], c[2], f.theme])
        var fog0: int = -1
        var fogged0: int = v.fog_drawn
        var n := 0
        while f.sim.outcome == "" and n < 60 * 300:
            Pilot.drive(f)
            v.tick(1.0 / 60.0)
            Pilot.pick(f)
            n += 1
            if fog0 < 0 and f.fog != null:
                fog0 = int(f.fog.opened)
            if n % 120 == 0:
                v.queue_redraw()
                await process_frame
        check(f.sim.outcome == "victory" and f.sim.mobs.is_empty(), "%s seed %d: cleared (%s after %.0f s, %d left)" % [c[0], c[1], f.sim.outcome, n / 60.0, f.sim.mobs_left()])
        if c[3]:
            check(f.sim.boss_dead, "%s: the boss fell on the way" % c[0])
        check(f.fog != null and int(f.fog.opened) > fog0 and fog0 > 0, "%s: the fog opened as the squad went (%d -> %d)" % [c[0], fog0, int(f.fog.opened) if f.fog != null else -1])
        check(v.fog_drawn > fogged0 and v.mini_drawn > 0, "%s: the fog and the minimap drawn" % c[0])
        v.tick(1.0 / 60.0)
        check(f.overlay == "result", "%s: the result (%s)" % [c[0], f.overlay])
        check(f.profile.wallet == wallet and f.campaign.best == stars, "%s: nothing booked (a trial)" % c[0])
        f.open_home()
    v.queue_free()
    await process_frame

extends SceneTree
# K03b end-to-end: loads the main battle scene, taps "出战" on home (KES-C-48), plays 1-1 to the result
# with synthetic touches only (finger 0 steers, finger 1 taps HUD buttons), picks the
# wave 2 option on the panel, then taps "重试" and plays a second run without input.
# KES-C-32: field stages open the level-up panel instead; the finger is lifted, a field
# press is swallowed once and the first card is tapped each time.
# KES-C-30: the second 1-1 run has no input, enemies stand still; KES-C-66: with no time
# limit it never ends by itself, so after MAX_TICKS (past every old limit) the player quits
# from the pause panel. "选关" then starts 1-2 (pine_02), played with the same finger to its
# result, then "重试" and 1-2 again without input (standing still, then quit).
# K05b: from that defeat taps "选关", checks the map (1-1, 1-2 won, 1-3 open), starts 1-3
# from the map, plays it with the finger (rivets broken during the boss trial) to a win
# with its stars, retries it standing still (0 stars, best kept) and checks the map again.
# KES-C-47: a new profile fields Bruno alone. The 1-2 win opens the second slot and Penny
# joins it: the result says so and lights 换队; that opens the prepare screen with the left
# slot picked, Nick is tapped in instead and 出战 starts 1-2 again with the two of them (the
# standing-still run), so 1-3 is fought as a pair.
# KES-C-64: steering is the floating stick (the default control): finger 0 goes down on a
# blank spot of the field far from the squad (tests/lib/stick_hand.gd) and slides the knob
# toward the policy's goal; the stick is drawn while it is held and gone once it lifts.
# The view draws on real frames in between, so draw code runs too.
# KES-C-116: the chapter's stages are dungeons now (tests/c116_chapter.gd); this end-to-end run is judged by the field's kill goals, milestones and the 1-3 rivets on the battle map (the game's dungeon end to end: tests/c116_chapter.gd), so this test
# runs on 0.5.0's field (each stage's dungeon block taken out, Content.field_stages, the fallback
# battle.json keeps).
#   godot --headless --path game --script res://tests/k03b_autoplay.gd
# Screenshots (needs a display, not --headless; e.g. xvfb-run):
#   godot --path game --script res://tests/k03b_autoplay.gd -- --shots /tmp/k03b
const Showcase = preload("res://src/meta/showcase.gd")   # KES-C-122 test seam
const GearSwitch = preload("res://src/meta/gear.gd")   # KES-C-100: the first clear badge only with the new gear off
const Unlocks = preload("res://src/meta/unlocks.gd")
const Content = preload("res://src/battle/battle_content.gd")
const RallyInput = preload("res://src/battle/rally_input.gd")
const Ground = preload("res://src/battle/ground.gd")
const Campaign = preload("res://src/meta/campaign.gd")
const Heroes = preload("res://src/meta/heroes.gd")
const ScreenPolicy = preload("res://tests/lib/screen_policy.gd")
const StickHand = preload("res://tests/lib/stick_hand.gd")
const SETTINGS := "user://k03b_autoplay_settings.cfg"
const MAX_TICKS := 8400   # 140 s: past the longest time limit the stages had before KES-C-66 (125 s)
var failures := 0
var view
var flow
var finger_down := false
var shots_dir := ""
var shot_ticks := {}

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    Showcase.off = true     # KES-C-122: the hero show and its 编队 guide are tests/c122_showcase.gd's subject
    Unlocks.all_open = true      # KES-C-80: every feature open, no intros (tests/c80_unlocks.gd checks the opening)
    var args := OS.get_cmdline_user_args()
    var i := args.find("--shots")
    if i >= 0 and i + 1 < args.size():
        shots_dir = args[i + 1]
        DirAccess.make_dir_recursive_absolute(shots_dir)
    run.call_deferred()

func run():
    var main: String = ProjectSettings.get_setting("application/run/main_scene")
    check(main == "res://scenes/battle.tscn", "main scene is the 1-1 battle")
    view = load(main).instantiate()
    view.save_dir = ""   # K06a: in-memory profile, never the player's save
    DirAccess.remove_absolute(SETTINGS)
    view.settings_path = SETTINGS   # KES-C-64: default switches (stick control), not the player's
    view.manual = true
    view.field_stages = true
    root.add_child(view)
    flow = view.flow
    # KES-C-48: the game opens on home; "出战" starts 1-1.
    check(flow != null and flow.overlay == "home" and flow.home_model().go == "pine_01", "opens on home, 出战 offers 1-1")
    check(flow.control == RallyInput.STICK and flow.input.control == RallyInput.STICK, "the floating stick is the default control (KES-C-64)")
    await process_frame
    check(view.press(flow.layout("home_go").get_center(), 1) == "go" and flow.sim.stage.id == "pine_01" and flow.overlay == "", "出战 starts 1-1")
    view.flow.release(1)
    check(flow.sim.heroes.size() == 1 and flow.sim.heroes[0].stats.id == "bruno", "a new profile fields Bruno alone (KES-C-47)")
    check(flow.hud().avatars.map(func(a): return a.get("locked", false)) == [true, false, true], "both aid slots show locked")
    await process_frame
    # Run 1: scripted finger.
    var stats := {"choice": "", "next_wave": 0, "presses": 0, "blocked_in_choice": 0}
    var r1: Dictionary = await play(true, stats)
    check(r1.outcome != "", "run 1 reaches a result")
    check(int(stats.get("far", 0)) > 600, "the stick steered with the thumb far from the squad (%d ticks)" % int(stats.get("far", 0)))
    check(flow.input.stick_model().is_empty(), "the stick is gone with the result")
    check(flow.overlay == "result" and flow.input.pointer == RallyInput.NONE, "result overlay open, finger dropped")
    check(int(stats.get("picks", 0)) > 0 and flow.sim.up.picks.size() == int(stats.picks), "level-up cards picked on the panel (%d)" % int(stats.get("picks", 0)))
    check(stats.blocked_in_choice == 1 and flow.sim.choice == "", "level-up panel swallowed a field press, no wave choice")
    check(stats.next_wave == 0 and not flow.hud().next_wave, "field stage: no next wave button (KES-C-30)")
    var m1: Dictionary = flow.result_model()
    check(m1.gold == flow.sim.gold() and m1.gold > 0, "reward preview shows the ledger gold")
    if m1.outcome == "victory":
        var w1: int = flow.sim.result().waves_cleared
        check(m1.total == 30 and m1.kills >= 30 and w1 == 3 and m1.gold == m1.kills * 2 + w1 * 10 + 40
            and m1.xp == Heroes.stage_xp(flow.data, "pine_01", true, true) and m1.first_clear_name == ("" if GearSwitch.on(flow.data) else "双翼徽记"),
            "1-1 victory: 30 kills, kill (2 each) + milestone (10) + win gold (40, KES-C-74), 80 XP for Bruno (KES-C-101), first clear badge (KES-C-100: none with the new gear on)")
        check(m1.gold == flow.coins(), "1-1 gold booked into the wallet")
    print("K03B_RUN scripted outcome=%s reason=%s time=%.2fs hp=%d/%d kills=%d/%d gold=%d xp=%d first=%s presses=%d next_wave=%d draws=%d" % [
        m1.outcome, m1.reason, m1.time, m1.hp, m1.max_hp, m1.kills, m1.total, m1.gold, m1.xp,
        m1.first_clear_name, stats.presses, stats.next_wave, view.draw_count])
    await shot("result_1")
    # Field press on the result is swallowed; "重试" starts a fresh run.
    check(view.press(Vector2(360, 860), 0) == "blocked", "result panel blocks field presses")
    check(flow.result_buttons().main_kind == "next" == (m1.outcome == "victory"), "next stage offered after the 1-1 win")
    check(tap_rect(retry_rect()) == "retry", "retry button")
    check(flow.runs == 3 and flow.overlay == "" and flow.sim.tick_count == 0 and flow.sim.team_hp == flow.sim.max_hp,
        "retry restarts 1-1 cleanly")
    check(view.fx.items.is_empty(), "retry clears effects")
    # Run 2: no finger at all (stand still), still has to pick on the wave 2 panel.
    var stats2 := {"choice": "", "next_wave": 0, "presses": 0, "blocked_in_choice": 0}
    var r2: Dictionary = await play(false, stats2)
    check(r2.outcome == "" and flow.overlay == "" and r2.kills == 0, "standing still on 1-1: still fighting after 140 s, no time-out")
    check(give_up() == "quit" and flow.overlay == "result", "run 2 quits to a result")
    var m2: Dictionary = flow.result_model()
    check(m2.first_clear_name == "" or m1.outcome != "victory", "first clear reward only once per session")
    print("K03B_RUN still outcome=%s reason=%s time=%.2fs hp=%d/%d kills=%d/%d gold=%d xp=%d first=%s" % [
        m2.outcome, m2.reason, m2.time, m2.hp, m2.max_hp, m2.kills, m2.total, m2.gold, m2.xp, m2.first_clear_name])
    # KES-C-30: enemies never come to a squad that stands still; quitting pays no defeat gold.
    check(m2.outcome == "defeat" and m2.reason == "quit" and m2.kills == 0 and m2.gold == 0 and m2.next == "",
        "quitting a standing-still 1-1: defeat, no gold")
    check(flow.coins() == m1.gold + m2.gold, "defeat gold booked too")
    await shot("result_2")
    # 1-1 was won in run 1: the map opens 1-2.
    check(to_map() and pick(1) == "stage:pine_02", "map starts 1-2")
    check(flow.sim.stage.id == "pine_02" and flow.overlay == "" and flow.sim.tick_count == 0 and flow.runs == 4,
        "1-2 starts cleanly")
    var stats3 := {"choice": "", "next_wave": 0, "presses": 0, "blocked_in_choice": 0}
    var r3: Dictionary = await play(true, stats3)
    var m3: Dictionary = flow.result_model()
    check(r3.outcome == "victory" and flow.overlay == "result", "scripted finger clears 1-2")
    check(m3.stage_label == "1-2 突破盾墙" and m3.total == 40 and m3.kills >= 40, "1-2 result names the stage and the 40 kill goal (KES-C-47)")
    check(m3.first_clear_name == ("" if GearSwitch.on(flow.data) else "延时引信") and m3.gold == m3.kills * 1 + 3 * 10 + 65
        and m3.xp == Heroes.stage_xp(flow.data, "pine_02", true, true), "1-2 victory preview (KES-C-74: 1 a kill, 10 a milestone, win 65; KES-C-101: 120 XP)")
    check(m3.slot_line == "解锁第 2 个英雄位：佩妮 加入左援！回据点点「编队」调整" and flow.profile.team_slots == 2
        and flow.roster.team.aids == ["penny", null], "1-2 first clear opens the second slot, Penny joins")
    check(m3.next == "pine_03" and flow.result_buttons().main_kind == "next", "1-2 win offers 1-3")
    print("K05A_RUN scripted stage=%s outcome=%s reason=%s time=%.2fs hp=%d/%d kills=%d/%d gold=%d xp=%d first=%s presses=%d next_wave=%d" % [
        m3.stage, m3.outcome, m3.reason, m3.time, m3.hp, m3.max_hp, m3.kills, m3.total, m3.gold, m3.xp,
        m3.first_clear_name, stats3.presses, stats3.next_wave])
    await shot("result_3")
    # KES-C-47: 编队 opens the prepare screen on the new slot (KES-C-79: from home, where it has
    # a red dot); KES-C-101: Penny, the 1-2 gift, is in it already; 出战 starts home's stage (1-3,
    # left at once), then 1-2 is replayed from the map.
    check(tap_rect(flow.result_buttons().home) == "home" and flow.home_model().team_dot, "回据点: 编队 has the red dot")
    check(tap(flow.ui.layout.home_team) == "team" and flow.overlay == "prepare" and flow.pick_slot == 1, "编队 opens with the new slot picked")
    check(not flow.home_model().team_dot, "the dot goes once the prepare screen is open")
    await shot("prepare_1")
    check(flow.prepare_model().slots[1].hero == "penny" and Heroes.owned(flow.profile, "penny"), "Penny (the 1-2 gift) in the left slot")
    check(flow.prepare_model().slots[2].locked and flow.prepare_model().slots[2].lock_text == "通关 1-4 解锁", "right slot still locked until 1-4")
    check(tap(flow.ui.layout.prepare_start) == "start" and flow.sim.stage.id == "pine_03" and flow.runs == 5
        and flow.sim.heroes.size() == 2, "出战 starts 1-3 (出战's stage) with Bruno and Penny")
    flow.pause()
    flow.quit()
    check(tap_rect(flow.result_buttons().home) == "home" and to_map() and pick(1) == "stage:pine_02" and flow.runs == 6, "1-2 again from the map")
    var stats4 := {"choice": "", "next_wave": 0, "presses": 0, "blocked_in_choice": 0}
    var r4: Dictionary = await play(false, stats4)
    # KES-C-39: the sparser 1-2 field leaves no archer in reach of the start; KES-C-66: nothing
    # ends the run on time, the player quits.
    check(r4.outcome == "" and r4.kills == 0, "standing still on 1-2: no time-out")
    check(give_up() == "quit", "quit 1-2")
    var m4: Dictionary = flow.result_model()
    check(m4.outcome == "defeat" and m4.reason == "quit", "standing still loses 1-2")
    check(flow.result_buttons().main_kind != "next" and m4.first_clear_name == "", "defeat: retry only, no first clear")
    print("K05A_RUN still stage=%s outcome=%s reason=%s time=%.2fs hp=%d/%d kills=%d/%d gold=%d worst=%s %d hint=%s" % [
        m4.stage, m4.outcome, m4.reason, m4.time, m4.hp, m4.max_hp, m4.kills, m4.total, m4.gold, m4.worst_unit,
        m4.worst_damage, m4.hint])
    await shot("result_4")
    check(m4.stars == {"clear": false, "hp": false, "time": false} and m4.best.clear, "1-2 defeat: 0 stars, best kept")
    # K05b: "选关" -> campaign map -> 1-3.
    check(to_map() and flow.overlay == "map", "回据点, then the chapter card opens the stage select")
    await shot("map_1")
    var nodes: Array = flow.map_model()
    check(nodes.map(func(n): return n.id) == ["pine_01", "pine_02", "pine_03", "pine_04", "pine_05"], "map lists 1-1 to 1-5 (KES-C-39)")
    check(nodes[0].cleared and nodes[1].cleared and nodes[2].unlocked and not nodes[2].cleared, "1-1 and 1-2 won, 1-3 open")
    check(pick(2) == "stage:pine_03" and flow.sim.stage.id == "pine_03" and flow.overlay == ""
        and flow.runs == 7, "map starts 1-3")
    check_trial_rule()
    var stats5 := {"choice": "", "next_wave": 0, "presses": 0, "blocked_in_choice": 0, "trials": [], "stuns": 0, "boss_tick": -1}
    var r5: Dictionary = await play(true, stats5)
    var m5: Dictionary = flow.result_model()
    check(r5.outcome == "victory" and m5.stage_label == "1-3 攻陷松林要塞" and m5.reason_text == "要塞攻陷", "scripted finger clears 1-3")
    var w5: int = flow.sim.result().waves_cleared
    check(m5.total == 0 and flow.sim.boss_dead and m5.gold == m5.kills * 1 + w5 * 10 + 65 and m5.xp == Heroes.stage_xp(flow.data, "pine_03", true, true)   # KES-C-74 1-3 pay
        and m5.first_clear_name == ("" if GearSwitch.on(flow.data) else "感应线圈"), "1-3 victory: boss down, kill + milestone + win gold")
    var trial_fail := trials_broken(stats5)
    check(trial_fail == "", "rivet trial met and broken: " + trial_fail)
    check(m5.stars.clear and m5.best_count == Campaign.count(m5.stars), "1-3 stars judged on the result")
    check(m5.next == "pine_04" and flow.result_buttons().main_kind == "next", "1-3 win offers 1-4 (KES-C-39)")
    print("K05B_RUN scripted stage=%s outcome=%s reason=%s time=%.2fs hp=%d/%d kills=%d/%d gold=%d xp=%d first=%s stars=%d%d%d trials=%s" % [
        m5.stage, m5.outcome, m5.reason, m5.time, m5.hp, m5.max_hp, m5.kills, m5.total, m5.gold, m5.xp,
        m5.first_clear_name, int(m5.stars.clear), int(m5.stars.hp), int(m5.stars.time), trials_text(stats5)])
    await shot("result_5")
    check(tap_rect(retry_rect()) == "retry" and flow.sim.stage.id == "pine_03" and flow.runs == 8, "retry replays 1-3")
    var stats6 := {"choice": "", "next_wave": 0, "presses": 0, "blocked_in_choice": 0, "trials": [], "stuns": 0, "boss_tick": -1}
    var r6: Dictionary = await play(false, stats6)
    check(r6.outcome != "" or give_up() == "quit", "standing still on 1-3: down or quit, never a time-out")
    var m6: Dictionary = flow.result_model()
    check(m6.outcome == "defeat" and m6.reason != "time" and Campaign.count(m6.stars) == 0, "standing still loses 1-3 with 0 stars")
    check(m6.best == m5.best and m6.best_count == m5.best_count, "1-3 best stars kept after the defeat")
    print("K05B_RUN still stage=%s outcome=%s reason=%s time=%.2fs hp=%d/%d kills=%d/%d stars=%d best=%d" % [
        m6.stage, m6.outcome, m6.reason, m6.time, m6.hp, m6.max_hp, m6.kills, m6.total, Campaign.count(m6.stars), m6.best_count])
    await shot("result_6")
    check(to_map(), "map from the 1-3 defeat")
    check(flow.map_model()[2].cleared and flow.map_model()[2].count == m5.best_count, "map shows the 1-3 best stars")
    await shot("map_2")
    check(pick(0) == "stage:pine_01" and flow.sim.stage.id == "pine_01" and flow.overlay == ""
        and flow.sim.team_hp == flow.sim.max_hp and flow.runs == 9, "map can replay 1-1")
    check(view.draw_count > 0, "view drew frames (%d)" % view.draw_count)
    check(view.stick_drawn > 0, "the floating stick was drawn while held (%d frames)" % view.stick_drawn)
    check(view.layer_log.size() == view.layers().size(), "all layers drawn")
    view.free()
    print("K03B_AUTOPLAY failures=", failures)
    quit(1 if failures else 0)

# KES-C-79: 重试 is the main button after a defeat, a small one after a victory.
func retry_rect() -> Rect2:
    var b: Dictionary = flow.result_buttons()
    return b.retry if b.has("retry") else b.main

# From a result (or home): 回据点, then the chapter card opens 选关.
func to_map() -> bool:
    if flow.overlay == "result":
        tap_rect(flow.result_buttons().home)
    return tap(flow.ui.layout.home_chapter) == "map" and flow.overlay == "map"

# On the map: tap stage i (picks it), then 出战.
func pick(i: int) -> String:
    var r: String = tap_rect(flow.map_model()[i].rect)
    if not r.begins_with("select:"):
        return r
    return tap(flow.ui.layout.map_go)

# ---- synthetic input through the view ----

func touch(id: int, down: bool, pos: Vector2, cancel := false):
    var ev := InputEventScreenTouch.new()
    ev.index = id
    ev.pressed = down
    ev.position = pos
    ev.canceled = cancel
    view._input(ev)

func drag(id: int, pos: Vector2):
    var ev := InputEventScreenDrag.new()
    ev.index = id
    ev.position = pos
    view._input(ev)

# Taps the middle of a layout rect with finger 1 and returns what the flow did with it.
func tap(r: Array) -> String:
    return tap_rect(Rect2(r[0], r[1], r[2], r[3]))

func tap_rect(r: Rect2) -> String:
    var p := r.get_center()
    var what: String = view.press(p, 1)
    touch(1, false, p)
    return what

func screen_for(goal: Vector2) -> Vector2:
    var lift: float = flow.input.lift()
    return Ground.to_screen(flow.sim.cfg, goal) + Vector2(0, lift)

# KES-C-45: every run's seed (level-up offers, loot) is pinned before its first tick, so the
# scripted runs repeat; a fresh run_id would otherwise draw a new seed each time.
# KES-C-82: the KES-C-67 cover rocks draw from a stream the sim seeds once at reset, from
# the run_id seed, before the pin; it is seeded again here the same way, else the rocks (and
# with them the 1-3 boss fight: 72 to 99 s, 2 to 4 rivet trials) change from run to run.
const RUN_SEED := 3
func play(steer: bool, stats: Dictionary) -> Dictionary:
    if flow.sim.tick_count == 0:
        flow.sim.opts["seed"] = RUN_SEED
        check(flow.sim.covers.is_empty(), "no cover rocks before the first tick")
        flow.sim._cover_rng.seed = hash("%d/%s/cover" % [RUN_SEED, str(flow.sim.stage.get("id", ""))])
    var n := 0
    finger_down = false
    while flow.overlay != "result" and n < MAX_TICKS:
        if flow.overlay == "choice" or flow.overlay == "levelup":
            if finger_down:
                touch(0, false, Vector2.ZERO)
                finger_down = false
            if stats.blocked_in_choice == 0:
                var before: int = flow.sim.tick_count
                if view.press(Vector2(360, 1000), 0) == "blocked":
                    stats.blocked_in_choice += 1
                view.tick(1.0 / 60)
                check(flow.sim.tick_count == before and flow.input.pointer == RallyInput.NONE, "panel holds the sim")
                await shot(flow.overlay)
            if flow.overlay == "levelup":
                if tap(flow.ui.layout.levelup_cards[0]).begins_with("pick:"):
                    stats["picks"] = int(stats.get("picks", 0)) + 1
            else:
                var what := tap(flow.ui.layout.choice_cards.regroup)
                if what.begins_with("choice:"):
                    stats.choice = what.substr(7)
        elif steer:
            if flow.sim.can_call_next_wave() and tap(flow.ui.layout.next_wave) == "next_wave":
                stats.next_wave += 1
            var goal = policy(flow.sim)
            if goal == null:
                if finger_down:
                    touch(0, false, screen_for(flow.sim.center))
                    finger_down = false
            elif not finger_down:
                # KES-C-64: thumb down on a blank spot far from the squad, then the knob toward the goal.
                if view.press(StickHand.BASE, 0) == "rally":
                    finger_down = true
                    stats.presses += 1
                    check(flow.input.stick_model().origin == StickHand.BASE and flow.sim.goal == flow.sim.center, "the stick opens where the thumb lands, the squad does not jump")
                    drag(0, StickHand.knob_for(flow, goal))
            else:
                drag(0, StickHand.knob_for(flow, goal))
                if StickHand.BASE.distance_to(Ground.to_screen(flow.sim.cfg, flow.sim.center)) > 200:
                    stats["far"] = int(stats.get("far", 0)) + 1
        view.tick(1.0 / 60)
        if finger_down and flow.overlay == "":
            stats["stick_frames"] = int(stats.get("stick_frames", 0)) + 1
        if stats.has("trials"):
            # KES-C-82: the rivet trials from this tick's sim events, one entry per trial.
            for e in view.last_events:
                if e.type == "trial_start":
                    stats.trials.append({"tick": int(e.tick), "rivets": 0, "end": ""})
                elif e.type == "rivet_break" and not stats.trials.is_empty():
                    stats.trials[-1].rivets += 1
                    if stats.trials[-1].rivets == 1:
                        await shot("boss_trial")
                elif e.type == "trial_end" and not stats.trials.is_empty():
                    stats.trials[-1].end = str(e.result)
                elif e.type == "stun":
                    # The boss really stands stunned for stun_sec from that tick on.
                    var b = null
                    for m in flow.sim.mobs:
                        if m.id == e.target:
                            b = m
                    var full: int = flow.sim.ticks(float(flow.sim.data.buffs.buffs.ogre_down.duration))   # KES-C-97: the trial's down buff
                    if (b == null and flow.sim.boss_dead) or (b != null and b.stun == full - (flow.sim.tick_count - int(e.tick))):
                        stats.stuns += 1
                    await shot("boss_stun")
                elif e.type == "boss_death":
                    stats.boss_tick = int(e.tick)
        n += 1
        if n % 20 == 0:
            await process_frame
        if shots_dir != "" and n in [200, 700, 1300, 2000]:
            await shot("tick_%d" % n)
            if n == 200 and flow.runs == 2:
                # Pause panel picture; pausing does not change the sim, so the run is unchanged.
                tap(flow.ui.layout.pause)
                await shot("pause")
                tap(flow.ui.layout.panel_buttons.resume)
                finger_down = false
    if finger_down:
        touch(0, false, Vector2.ZERO)
        finger_down = false
    return flow.sim.result()

# KES-C-82: every rivet trial that ended before the boss fell was won (both rivets, then
# the boss stunned for stun_sec), and at least one did. How many trials a run sees depends
# on how long the boss lives (2 to 4), and the boss may fall while the last one is still
# open: that one has no end and is left out (only the last trial can be open, and only
# with the boss down). Counted from the sim's events, so a level-up panel opening on the
# stun's tick no longer counts that stun twice.
# Returns "" when the trials are fine, else what is wrong.
func trials_broken(stats: Dictionary) -> String:
    var ended: Array = stats.trials.filter(func(t): return t.end != "")
    if ended.is_empty():
        return "no trial ended before the boss fell (%s)" % trials_text(stats)
    for t in ended:
        if t.end != "broken" or t.rivets != 2:
            return "a trial ended %s with %d rivets broken (%s)" % [t.end, t.rivets, trials_text(stats)]
    if stats.stuns != ended.size():
        return "%d real stuns after %d broken trials (%s)" % [stats.stuns, ended.size(), trials_text(stats)]
    for i in range(stats.trials.size()):
        var t: Dictionary = stats.trials[i]
        if t.end == "" and (i != stats.trials.size() - 1 or stats.boss_tick < t.tick):
            return "a trial never ended though the boss stood (%s)" % trials_text(stats)
    return ""

# KES-C-82: the rule on made-up trial lists, both run lengths and the ways it must fail.
func check_trial_rule():
    var won := {"tick": 100, "rivets": 2, "end": "broken"}
    var cut := {"tick": 900, "rivets": 1, "end": ""}
    var cases := [
        [[won], 1, 600, true, "one trial won"],
        [[won, won, won, won], 4, 6000, true, "four trials won"],
        [[won, won, cut], 2, 950, true, "the boss fell during the last trial"],
        [[], 0, 600, false, "no trial"],
        [[cut], 0, 950, false, "the only trial cut short"],
        [[won, {"tick": 500, "rivets": 0, "end": "timeout"}], 1, 900, false, "a trial timed out"],
        [[{"tick": 100, "rivets": 1, "end": "broken"}], 1, 600, false, "broken with one rivet"],
        [[won, won], 1, 900, false, "a stun missing"],
        [[won, cut, won], 2, 950, false, "an earlier trial never ended"],
        [[won, cut], 1, 800, false, "open though the boss fell before it"],
        [[won, cut], 1, -1, false, "open with the boss standing"]]
    for c in cases:
        var got := trials_broken({"trials": c[0], "stuns": c[1], "boss_tick": c[2]})
        check((got == "") == c[3], "trial rule: %s (%s)" % [c[4], got])

# "tick:end:rivets" per trial ("open" when the boss fell during it), then the boss death tick.
func trials_text(stats: Dictionary) -> String:
    var parts: Array = stats.trials.map(func(t): return "%d:%s:%d" % [t.tick, t.end if t.end != "" else "open", t.rivets])
    return "[%s] boss_down=%d" % [",".join(parts), stats.boss_tick]

# KES-C-66: quit the running battle from the pause panel (pause, 退出, 确定).
func give_up() -> String:
    if tap(flow.ui.layout.pause) != "pause" or tap(flow.ui.layout.panel_buttons.quit) != "confirm_quit":
        return "fail"
    return tap(flow.ui.layout.confirm_buttons.yes)

func shot(name: String):
    if shots_dir == "" or DisplayServer.get_name() == "headless":
        return
    await RenderingServer.frame_post_draw
    var img: Image = root.get_texture().get_image()
    var path := "%s/%02d_%s_run%d.png" % [shots_dir, shot_ticks.size(), name, flow.runs]
    shot_ticks[path] = true
    img.save_png(path)
    print("SHOT ", path)

# Scripted player: tests/lib/screen_policy.gd (shared with tests/tour_record.gd).
func policy(s):
    return ScreenPolicy.pick(s)

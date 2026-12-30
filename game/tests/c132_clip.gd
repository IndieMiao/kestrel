extends SceneTree
# engine-tests: skip KES-C-132 evidence clip of props, shrines and loot (needs a display; tools/record_c132.py records it)
# KES-C-132 clip: one chapter stage played at real speed through scenes/battle.tscn (the game) by a scripted
# thumb on the stick (tests/lib/loot_pilot.gd picks where to walk: what lies near first, then the next pack;
# the boss finger in the arena; the thumb steers there, tests/lib/stick_hand.gd), one rendered frame at a
# time (Movie Maker), to the victory, its result with 本局拾取 and the opened chest. Captions name what
# happens: a prop opened, a shrine's boon, something picked up, the locked chest opening.
#   --stage pine_01: a new in-memory profile (Bruno alone) opens on home; the thumb taps 出战 (1-1, jungle).
#   --stage pine_03 --team: test set-up, said on the title: the in-memory profile gets the heroes a player
#            has on first reaching the stage (tests/lib/hero_path.gd); started from the map (dungeon art).
# Level-up cards are taken (the first one) after a moment. The map seed is given (--seed).
# Title card and bottom strip say "非实体屏幕"; the steering thumb shows as a dot, taps as rings.
#   godot --headless --path game --script res://tests/c132_clip.gd -- --stage pine_01 --seed 3   (flow check)
#   python3 tools/record_c132.py   (the mp4s)
const Unlocks = preload("res://src/meta/unlocks.gd")
const Profile = preload("res://src/meta/profile.gd")
const Pilot = preload("res://tests/lib/dungeon_pilot.gd")
const Loot = preload("res://tests/lib/loot_pilot.gd")
const StickHand = preload("res://tests/lib/stick_hand.gd")
const HeroPath = preload("res://tests/lib/hero_path.gd")
const Play = preload("res://tests/lib/c39_play.gd")
const SETTINGS := "user://c132_clip_settings.cfg"
const THUMB := Vector2(200, 1060)
const HZ := 60
const STRIP := Rect2(0, 1244, 720, 36)
const LIMIT_SEC := 300.0
var failures := 0
var view
var flow
var fps := 30
var commit := "unknown"
var machine := "unknown"
var screen := "虚拟屏幕"
var stage := "pine_01"
var seed := 1
var team := false
var overlay: Node2D
var caption := ""
var title := true
var finger_down := false
var finger_at := Vector2.ZERO
var ring := Vector2(-1, -1)
var ring_left := 0
var frames := 0
var facts := {"opened": {}, "pickups": 0, "items": 0, "shrines": 0, "chest": 0, "spawn": 0, "picks": 0, "mini_frames": 0}

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    var args := OS.get_cmdline_user_args()
    for k in range(0, args.size()):
        match args[k]:
            "--fps": fps = int(args[k + 1])
            "--commit": commit = args[k + 1]
            "--machine": machine = args[k + 1]
            "--screen": screen = args[k + 1]
            "--stage": stage = args[k + 1]
            "--seed": seed = int(args[k + 1])
            "--team": team = true
    check(fps > 0 and HZ % fps == 0, "--fps divides %d" % HZ)
    run.call_deferred()

func run():
    Unlocks.all_open = true
    view = load("res://scenes/battle.tscn").instantiate()
    view.save_dir = ""
    DirAccess.remove_absolute(SETTINGS)
    view.settings_path = SETTINGS
    view.manual = true
    root.add_child(view)
    view.hitstop_on = bool(view.impact.cfg.hitstop.on)
    flow = view.flow
    var layer := CanvasLayer.new()
    layer.layer = 100
    root.add_child(layer)
    overlay = Node2D.new()
    overlay.draw.connect(_draw_overlay)
    layer.add_child(overlay)
    print("CLIP start fps=%d commit=%s machine=%s movie=%s adapter=%s stage=%s seed=%d" % [fps, commit, machine,
        Engine.get_write_movie_path(), RenderingServer.get_video_adapter_name(), stage, seed])
    if team:
        var lv: Dictionary = HeroPath.levels(flow.data)[stage]
        for h in lv:
            flow.profile.heroes.owned[h] = HeroPath.spend(flow.data, str(h), int(lv[h])).heroes.owned[h]
        var t: Dictionary = Play.stage_team(stage, flow.data)
        flow.profile.team_slots = 1 + t.aids.filter(func(x): return x != null).size()
        flow._roster_from_profile()
        flow.roster.set_team(t)
        flow.profile = Profile.with_team(flow.profile, flow.roster.team)
        for id in ["pine_01", "pine_02", "pine_03", "pine_04"]:
            if id < stage:
                flow.campaign.best[id] = {"clear": true, "hp": false, "time": false}
    flow.next_seed = seed
    await hold(3.5)
    title = false
    if stage == "pine_01":
        caption = "据点：点出战进入 1-1"
        await hold(1.5)
        tap(flow.layout("home_go").get_center())
    else:
        caption = "测试设置：内存存档带上初次打到该关时的队伍，从选关进入"
        await hold(1.5)
        tap(flow.layout("home_chapter").get_center())
        await hold(1.0)
        flow.map_sel = stage
        tap(flow.layout("map_go").get_center())
    check(flow.stage_id == stage and flow.dungeon_sim(), "the stage started as a dungeon (%s)" % flow.stage_id)
    flow.sim.opts["seed"] = seed   # the run's own random streams fixed
    flow.sim.reset()
    view.tick(1.0 / HZ)
    var s = flow.sim
    caption = "%s · 种子 %d：%d 只怪%s，清完整张图获胜" % [s.stage.name, seed, s.total_mobs, "（含首领）" if s.boss_id >= 0 else ""]
    await play(4.0)
    caption = "圈里没有怪时，英雄自动去打圈里的树叶堆、垃圾堆、箱子和骨堆"
    var t := 0
    while flow.sim.outcome == "" and t < LIMIT_SEC * HZ:
        t += await play(1.0)
    lift_finger()
    caption = "结算页：本局拾取列出捡到的金币、草药和装备" if flow.sim.outcome == "victory" else "演示结束"
    var n := 0
    while flow.overlay != "result" and n < 10 * HZ:
        view.tick(1.0 / HZ)
        n += 1
        if n % (HZ / fps) == 0:
            await frame()
    await hold(4.0)
    if flow.kit_on() and not flow.kit.chest_model(flow.result_lift()).is_empty():
        caption = "宝箱照旧只在胜利时给"
        tap(flow.kit.chest_model(flow.result_lift()).rect.get_center())
        await hold(4.0)
    var hm: Dictionary = flow.result_model().get("haul", {})
    print("CLIP_RUN stage=%s seed=%d outcome=%s seconds=%.1f frames=%d total=%d kills=%d overlay=%s gold=%d opened=%s pickups=%d items=%d shrines=%d chest=%d spawn=%d haul_items=%d haul_gold=%d picks=%d mini_frames=%d" % [
        stage, seed, flow.sim.outcome, float(frames) / fps, frames, flow.sim.total_mobs, flow.sim.kills, flow.overlay,
        int(flow.result_model().get("gold", 0)) if flow.overlay == "result" else 0, var_to_str(facts.opened).replace("\n", ""), facts.pickups,
        facts.items, facts.shrines, facts.chest, facts.spawn, hm.get("items", []).size(), int(hm.get("gold", 0)), facts.picks, facts.mini_frames])
    check(flow.sim.outcome == "victory" and flow.overlay == "result", "%s: the victory and its result (%s, %s)" % [stage, flow.sim.outcome, flow.overlay])
    check(not facts.opened.is_empty() and facts.pickups > 0 and facts.shrines > 0, "props opened, something picked up, a shrine used")
    check(not hm.is_empty() and view.haul_drawn, "the result showed 本局拾取")
    DirAccess.remove_absolute(SETTINGS)
    print("C132_CLIP failures=", failures)
    quit(1 if failures else 0)

# Plays sec of battle at real speed with the thumb on the stick. Returns the ticks played.
func play(sec: float) -> int:
    var n := 0
    var total := maxi(1, roundi(sec * HZ))
    while n < total and flow.sim.outcome == "":
        if flow.overlay == "levelup":
            lift_finger()
            await hold(0.6)
            if Pilot.pick(flow):
                facts.picks += 1
            continue
        if flow.overlay == "":
            var goal = Loot.goal_of(flow.sim, 9)
            if goal == null:
                lift_finger()
            elif not finger_down:
                if view.press(THUMB, 0) == "rally":
                    finger_down = true
                    drag(0, StickHand.knob_for(flow, goal))
            else:
                drag(0, StickHand.knob_for(flow, goal))
        view.tick(1.0 / HZ)
        for e in view.last_events:
            match str(e.type):
                "prop_open":
                    facts.opened[str(e.kind)] = int(facts.opened.get(str(e.kind), 0)) + 1
                    var nm := str(flow.sim.pcfg.kinds[str(e.kind)].name)
                    if str(e.kind) == "chest":
                        facts.chest += 1
                        caption = "同房间的怪清完了：上锁宝箱自动打开，必出一件装备"
                    else:
                        caption = "打开%s：掉出的东西在地上发光，走过去就捡" % nm
                "prop_spawn":
                    facts.spawn += 1
                    caption = "垃圾堆里窜出一只哥布林！"
                "pickup":
                    facts.pickups += 1
                    if str(e.kind) == "gear":
                        facts.items += 1
                        caption = "捡到装备：%s（回据点再穿）" % str(e.name)
                "shrine":
                    facts.shrines += 1
                    var kd: Dictionary = flow.sim.pcfg.shrines.kinds[str(e.kind)]
                    caption = "%s神龛：30 秒%s，左上角显示剩余时间，战斗不停" % [str(kd.name), str(kd.line)]
        n += 1
        if n % (HZ / fps) == 0:
            await frame()
    return n

func frame():
    overlay.queue_redraw()
    await process_frame
    frames += 1
    facts.mini_frames = view.mini_drawn
    if ring_left > 0:
        ring_left -= 1

func hold(sec: float):
    for k in range(roundi(sec * fps)):
        await frame()

func tap(p: Vector2):
    view.press(p, 1)
    ring = p
    ring_left = roundi(0.5 * fps)

func touch(id: int, down: bool, pos: Vector2):
    var ev := InputEventScreenTouch.new()
    ev.index = id
    ev.pressed = down
    ev.position = pos
    view._input(ev)

func drag(id: int, pos: Vector2):
    var ev := InputEventScreenDrag.new()
    ev.index = id
    ev.position = pos
    view._input(ev)
    finger_at = pos

func lift_finger():
    if finger_down:
        touch(0, false, finger_at)
        finger_down = false

func _draw_overlay():
    var font: Font = view.font
    if title:
        overlay.draw_rect(Rect2(0, 0, 720, 1280), Color(0.03, 0.06, 0.1))
        var lines := [["红隼 可互动探索物、神龛与局内掉落（KES-C-132）", 32, Color.WHITE], ["非实体屏幕", 64, Color("ffd166")],
            [screen, 28, Color.WHITE], [RenderingServer.get_video_adapter_name(), 22, Color("9fb4c8")],
            ["提交 " + commit, 26, Color.WHITE], ["录制机器 " + machine, 26, Color.WHITE],
            ["%s · 种子 %d" % [stage, seed], 28, Color.WHITE],
            ["测试设置：内存存档带初次打到该关时的队伍" if team else "新的内存存档：布鲁诺一人", 26, Color.WHITE],
            ["氛围效果全开（默认）", 26, Color.WHITE],
            ["合成触摸自动操作（先捡附近的东西），录屏无声音；升级卡自动选第一张", 22, Color("9fb4c8")]]
        var y := 330.0
        for l in lines:
            overlay.draw_string(font, Vector2(0, y), l[0], HORIZONTAL_ALIGNMENT_CENTER, 720, l[1], l[2])
            y += l[1] * 1.9
        return
    if finger_down:
        overlay.draw_circle(finger_at, 22, Color(1, 1, 1, 0.45))
    if ring_left > 0:
        overlay.draw_arc(ring, 34, 0, TAU, 32, Color(1, 1, 1, 0.8), 4)
    overlay.draw_rect(STRIP, Color(0, 0, 0, 0.6))
    overlay.draw_string(font, STRIP.position + Vector2(14, 26), "非实体屏幕", HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Color("ffd166"))
    overlay.draw_string(font, STRIP.position + Vector2(150, 26), caption, HORIZONTAL_ALIGNMENT_RIGHT, 556, 20)

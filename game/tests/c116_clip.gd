extends SceneTree
# engine-tests: skip KES-C-116 evidence clip of the chapter's dungeon stages (needs a display; tools/record_c116.py records it)
# KES-C-116 clip: one chapter stage played at real speed through scenes/battle.tscn (the game, not the
# lab) by a scripted thumb on the stick (tests/lib/dungeon_pilot.gd picks where to walk, the boss finger
# in the arena; the thumb steers there, tests/lib/stick_hand.gd), one rendered frame at a time (Movie
# Maker), to the victory and its result panel. Every ambience switch on (the defaults), fog on.
#   --stage pine_01: a new in-memory profile (Bruno alone) opens on home; the thumb taps 出战 (1-1).
#   --stage pine_05 --team: test set-up, said on the title: the in-memory profile gets the heroes a
#            player has on first reaching 1-5 (tests/lib/hero_path.gd), Bruno, Penny and Nick; 1-5 is
#            started from the map. The captions name the ogre's moves as they are warned.
# Level-up cards are taken (the first one) after a moment. The map seed is given (--seed).
# Title card and bottom strip say "非实体屏幕"; the steering thumb shows as a dot, taps as rings.
#   godot --headless --path game --script res://tests/c116_clip.gd -- --stage pine_01 --seed 1   (flow check)
#   python3 tools/record_c116.py   (the mp4s)
const Unlocks = preload("res://src/meta/unlocks.gd")
const Profile = preload("res://src/meta/profile.gd")
const Pilot = preload("res://tests/lib/dungeon_pilot.gd")
const StickHand = preload("res://tests/lib/stick_hand.gd")
const HeroPath = preload("res://tests/lib/hero_path.gd")
const SETTINGS := "user://c116_clip_settings.cfg"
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
var facts := {"charge": 0, "leap": 0, "shift": 0, "trial": 0, "rivets": 0, "barrage": 0, "picks": 0, "mini_frames": 0, "fogged": 0}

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
        flow.profile.team_slots = 3
        flow._roster_from_profile()
        flow.roster.set_team({"lead": "bruno", "aids": ["penny", "nick"]})
        flow.profile = Profile.with_team(flow.profile, flow.roster.team)
        for id in ["pine_01", "pine_02", "pine_03", "pine_04"]:
            flow.campaign.best[id] = {"clear": true, "hp": false, "time": false}
    flow.next_seed = seed
    await hold(3.5)
    title = false
    if stage == "pine_01":
        caption = "据点：点出战进入 1-1"
        await hold(1.5)
        tap(flow.layout("home_go").get_center())
    else:
        caption = "测试设置：内存存档带上 1-5 时的三人队，从选关进入 1-5"
        await hold(1.5)
        tap(flow.layout("home_chapter").get_center())
        await hold(1.0)
        flow.map_sel = stage
        tap(flow.layout("map_go").get_center())
    check(flow.stage_id == stage and flow.dungeon_sim(), "the stage started as a dungeon (%s)" % flow.stage_id)
    flow.sim.opts["seed"] = 1      # the run's own random streams fixed, as tests/c116_chapter.gd
    flow.sim.reset()
    view.tick(1.0 / HZ)
    var s = flow.sim
    caption = "%s · 种子 %d：%d 只怪%s，清完整张图获胜" % [s.stage.name, seed, s.total_mobs, "（含首领）" if s.boss_id >= 0 else ""]
    await play(4.0)
    caption = "怪群固定摆放、不刷新；进警戒圈整群追来，跑远了回家"
    var t := 0
    while flow.sim.outcome == "" and t < LIMIT_SEC * HZ:
        t += await play(1.0)
        if t > 20 * HZ and t < 21 * HZ:
            caption = "小地图只画探开的地方，红点是探开区域里的怪"
    lift_finger()
    caption = "胜利：结算金币、首通、星章" if flow.sim.outcome == "victory" else "演示结束"
    var n := 0
    while flow.overlay != "result" and n < 10 * HZ:
        view.tick(1.0 / HZ)
        n += 1
        if n % (HZ / fps) == 0:
            await frame()
    await hold(5.0)
    print("CLIP_RUN stage=%s seed=%d outcome=%s seconds=%.1f frames=%d total=%d kills=%d boss=%s overlay=%s gold=%d charge=%d leap=%d shift=%d trial=%d rivets=%d barrage=%d picks=%d mini_frames=%d" % [
        stage, seed, flow.sim.outcome, float(frames) / fps, frames, flow.sim.total_mobs, flow.sim.kills, flow.sim.boss_dead, flow.overlay,
        int(flow.result_model().get("gold", 0)) if flow.overlay == "result" else 0, facts.charge, facts.leap, facts.shift, facts.trial, facts.rivets,
        facts.barrage, facts.picks, facts.mini_frames])
    check(flow.sim.outcome == "victory" and flow.overlay == "result", "%s: the victory and its result (%s, %s)" % [stage, flow.sim.outcome, flow.overlay])
    check(facts.mini_frames > 0, "the minimap was on screen")
    if s.boss_id >= 0:
        check(flow.sim.boss_dead and facts.charge + facts.leap + facts.shift > 0, "the ogre fell after its arena moves")
    DirAccess.remove_absolute(SETTINGS)
    print("C116_CLIP failures=", failures)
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
            var goal = Pilot.goal_boss(flow)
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
                "boss_charge": facts.charge += 1
                "boss_leap": facts.leap += 1
                "boss_shift": facts.shift += 1
                "trial_start":
                    facts.trial += 1
                    caption = "铆钉试炼：首领护身，小队踩住场地上的两个铆钉打破它"
                "rivet_break": facts.rivets += 1
                "boss_daze": caption = "躲开冲锋：首领撞上障碍物，晕住了"
                "warn":
                    match str(e.get("skill", "")):
                        "charge": caption = "冲锋：先亮红色预警线，再沿线冲过去"
                        "leap": caption = "跳砸：跳向最远的英雄，红圈是落点"
                        "shift": caption = "换位：跳到场地另一头，落地马上扇形横扫"
                        "slam": caption = "砸地：红圈落在最近的英雄脚下"
                        "summon": caption = "召唤：每个英雄脚下一个红圈，落地出小怪"
                        "barrage":
                            facts.barrage += 1
                            caption = "全屏弹幕：躲到石头后面"
                        "sweep": caption = "扇形横扫"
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
        var lines := [["红隼 0.6.0 第一章地下城（KES-C-116）", 38, Color.WHITE], ["非实体屏幕", 64, Color("ffd166")],
            [screen, 28, Color.WHITE], [RenderingServer.get_video_adapter_name(), 22, Color("9fb4c8")],
            ["提交 " + commit, 26, Color.WHITE], ["录制机器 " + machine, 26, Color.WHITE],
            ["%s · 种子 %d" % [stage, seed], 28, Color.WHITE],
            ["测试设置：内存存档带 1-5 时的三人队" if team else "新的内存存档：布鲁诺一人", 26, Color.WHITE],
            ["氛围效果全开（默认）", 26, Color.WHITE],
            ["合成触摸自动操作，录屏无声音；升级卡自动选第一张", 24, Color("9fb4c8")]]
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

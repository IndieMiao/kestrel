extends SceneTree
# engine-tests: skip KES-C-112 evidence clip of the third dungeon experiment (needs a display; tools/record_c112.py records it)
# KES-C-112 clip (from C-111's): one dungeon run played at real speed through scenes/dungeon.tscn by a scripted thumb
# on the stick (tests/lib/dungeon_pilot.gd picks where to walk, the thumb steers there), one rendered
# frame at a time (Movie Maker). Test set-up, said on the title: an in-memory profile, the stage and
# seed given, the trial team of dungeon.json. With --stroll (the no-boss clip) the squad first stands
# a while near a pack, out of its alert radius, so its enemies are seen strolling round their spot,
# then walks in: the pack wakes and runs at it. On the boss stage the captions name the boss's
# charge, leap and shift as they are warned. Level-up cards are taken (the first one) after a moment. Ends on the result.
# Title card and bottom strip say "非实体屏幕"; the steering thumb shows as a dot.
#   godot --headless --path game --script res://tests/c112_clip.gd -- --stage dungeon_01 --seed 3 --stroll   (flow check)
#   python3 tools/record_c112.py                                                                            (the mp4s)
const Unlocks = preload("res://src/meta/unlocks.gd")
const Pilot = preload("res://tests/lib/dungeon_pilot.gd")
const StickHand = preload("res://tests/lib/stick_hand.gd")
const DungeonGen = preload("res://src/battle/dungeon_gen.gd")
const SETTINGS := "user://c112_clip_settings.cfg"
const THUMB := Vector2(200, 1060)
const HZ := 60
const STRIP := Rect2(0, 1244, 720, 36)
const LIMIT_SEC := 330.0
var failures := 0
var view
var flow
var fps := 30
var commit := "unknown"
var machine := "unknown"
var screen := "虚拟屏幕"
var stage := "dungeon_01"
var seed := 3
var stroll := false
var overlay: Node2D
var caption := ""
var title := true
var finger_down := false
var finger_at := Vector2.ZERO
var frames := 0
var facts := {"charge": 0, "leap": 0, "shift": 0, "daze": 0, "boss_hits": 0, "boss_misses": 0, "strolled": 0, "alerts": 0, "returns": 0, "homes": 0, "max_on_screen": 0, "arrow_frames": 0, "mini_frames": 0, "picks": 0,
    "frame_ms_max": 0.0, "cam_x": [INF, -INF], "cam_y": [INF, -INF]}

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
            "--stroll": stroll = true
    check(fps > 0 and HZ % fps == 0, "--fps divides %d" % HZ)
    run.call_deferred()

func run():
    Unlocks.all_open = true
    view = load("res://scenes/dungeon.tscn").instantiate()
    view.save_dir = ""
    DirAccess.remove_absolute(SETTINGS)
    view.settings_path = SETTINGS
    view.manual = true
    view.home_at_start = false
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
    flow.next_seed = seed
    flow.new_run(stage)
    flow.sim.opts["seed"] = 7
    flow.sim.reset()
    view.tick(1.0 / HZ)
    await hold(3.5)
    title = false
    var s = flow.sim
    caption = "种子 %d · %s：%d 只怪，%s" % [seed, s.stage.name, s.total_mobs, "有首领" if s.boss_id >= 0 else "无首领"]
    await play(2.0, func(): return null)
    if stroll:
        await stroll_demo()
    caption = "清图：小怪成小群散在房间各处，发现你就快速追来"
    var t := 0
    while flow.sim.outcome == "" and t < LIMIT_SEC * HZ:
        t += await play(1.0, Pilot.goal.bind(flow))
        if flow.sim.boss_dead and caption.find("首领倒下") < 0 and flow.sim.boss_id >= 0:
            caption = "首领倒下，不清场：剩余的怪照样要清"
    lift_finger()
    check(flow.sim.outcome == "victory", "the run is won (%s)" % flow.sim.outcome)
    caption = "清完整张图：胜利"
    await hold(3.0)
    facts.cam = [facts.cam_x, facts.cam_y]
    print("CLIP_EXTRA theme=%s props_drawn=%d props_faded=%d unsticks=%d bake_ms=%.0f wanders=%d strolled_on_screen=%d boss_moves=%s charge=%d leap=%d shift=%d daze=%d boss_hits=%d boss_misses=%d dash_frames=%d" % [
        flow.theme, view.props_drawn, view.props_faded, flow.sim.unsticks, view.bake_ms, flow.sim.wanders, facts.strolled,
        var_to_str(flow.sim.boss_moves).replace("\n", " "), facts.charge, facts.leap, facts.shift, facts.daze, facts.boss_hits, facts.boss_misses, view.dash_drawn])
    print("CLIP_RUN stage=%s seed=%d outcome=%s seconds=%.1f frames=%d total=%d kills=%d alerts=%d returns=%d homes=%d max_on_screen=%d arrow_frames=%d mini_frames=%d picks=%d frame_ms_max=%.1f cam_x=%s cam_y=%s" % [
        stage, seed, flow.sim.outcome, float(frames) / fps, frames, flow.sim.total_mobs, flow.sim.kills, facts.alerts, facts.returns,
        facts.homes, facts.max_on_screen, facts.arrow_frames, facts.mini_frames, facts.picks, facts.frame_ms_max,
        facts.cam_x, facts.cam_y])
    check(facts.mini_frames > 0, "the minimap was on screen")
    check(facts.cam_x[1] - facts.cam_x[0] > 200 and facts.cam_y[1] - facts.cam_y[0] > 200, "the camera moved both ways")
    if stroll:
        check(facts.strolled > 0, "enemies strolled on screen")
    if flow.sim.boss_id >= 0:
        check(facts.charge > 0 and facts.leap > 0, "the boss charged and leapt on screen (%d, %d)" % [facts.charge, facts.leap])
    DirAccess.remove_absolute(SETTINGS)
    check(facts.arrow_frames == 0, "no off-screen enemy arrow")
    print("C112_CLIP failures=", failures)
    quit(1 if failures else 0)

# Stand near the nearest pack (out of its alert radius, in view of it) while its enemies stroll,
# then walk in: it wakes and runs at the squad.
func stroll_demo():
    var s = flow.sim
    var from := DungeonGen.bfs(s.map.grid, s.map.cols, s.map.rows, DungeonGen.tile_of(s.map, s.center), -1)
    var near: Array = []
    for i in range(s.map.packs.size()):
        var pt := DungeonGen.tile_of(s.map, s.map.packs[i].center)
        near.append([from[pt.y * s.map.cols + pt.x], i])
    near = near.filter(func(x): return x[0] >= 0)
    near.sort()
    var target: int = near[0][1]
    var spot: Vector2 = s.map.packs[target].center
    var to_pack := DungeonGen.bfs(s.map.grid, s.map.cols, s.map.rows, DungeonGen.tile_of(s.map, spot), -1)
    var stand := float(s.ai.alert_radius) + 220.0
    caption = "走向一群怪：还没发现你"
    var approach := func():
        var d = Pilot.dodge(s)
        if d != null:
            return d
        if s.center.distance_to(spot) <= stand and s.can_see(s.center, spot):
            return null
        if s.can_see(s.center, spot):
            return spot
        var q := DungeonGen.descend(s.map, to_pack, s.center, 5)
        return spot if q == Vector2.INF else q
    var t := 0
    while t < 30 * HZ and not (s.center.distance_to(spot) <= stand + 1.0 and s.can_see(s.center, spot)):
        t += await play(1.0 / HZ, approach)
        if s.mobs.any(func(m): return int(m.get("pack", -9)) == target and str(m.get("ai", "")) == "chase"):
            break
    caption = "没发现你时：怪在出生点附近游走，不再原地站着"
    await play(6.0, func(): return null)
    caption = "进警戒圈：整群快速追来"
    var woke := false
    t = 0
    while not woke and t < 15 * HZ:
        t += await play(1.0 / HZ, func(): return spot)
        woke = s.mobs.any(func(m): return int(m.get("pack", -9)) == target and str(m.get("ai", "")) == "chase")
    check(woke, "the pack woke")
    await play(3.0, func(): return null)

func flow_or_dodge(flee: Callable):
    var d = Pilot.dodge(flow.sim)
    return d if d != null else flee.call()

# Plays sec of battle at real speed; goal_of() gives the ground point the thumb steers to (null:
# thumb up). Returns the ticks played.
func play(sec: float, goal_of: Callable) -> int:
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
            var goal = goal_of.call()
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
                "mob_alert": facts.alerts += 1
                "mob_return": facts.returns += 1
                "mob_home": facts.homes += 1
                "boss_charge": facts.charge += 1
                "boss_leap": facts.leap += 1
                "boss_shift": facts.shift += 1
                "boss_daze":
                    facts.daze += 1
                    caption = "躲开冲锋：首领撞上障碍物，晕住了"
                "warn":
                    match str(e.get("skill", "")):
                        "charge": caption = "冲锋：先亮红色预警线，再沿线冲过去，躲开就行"
                        "leap": caption = "跳砸：跳向最远的英雄，红圈是落点，走出红圈"
                        "shift": caption = "换位：跳到场地另一头，落地马上扇形横扫"
                        "slam": caption = "砸地：红圈落在最近的英雄脚下"
                        "summon": caption = "召唤：每个英雄脚下一个红圈，落地出小怪"
                "team_damage":
                    if int(e.get("target", -1)) == flow.sim.boss_id:
                        facts.boss_hits += 1
                "enemy_miss":
                    if int(e.get("target", -1)) == flow.sim.boss_id:
                        facts.boss_misses += 1
        n += 1
        if n % (HZ / fps) == 0:
            await frame()
    return n

func frame():
    overlay.queue_redraw()
    await process_frame
    frames += 1
    facts.max_on_screen = maxi(facts.max_on_screen, view.on_screen)
    var g: Rect2 = view.view_ground()
    for m in flow.sim.mobs:
        if m.get("stroll") != null and g.has_point(m.p):
            facts.strolled += 1
    facts.arrow_frames = view.arrow_drawn
    facts.mini_frames = view.mini_drawn
    facts.cam_x = [minf(facts.cam_x[0], view.cam.x), maxf(facts.cam_x[1], view.cam.x)]
    facts.cam_y = [minf(facts.cam_y[0], view.cam.y), maxf(facts.cam_y[1], view.cam.y)]

func hold(sec: float):
    for k in range(roundi(sec * fps)):
        await frame()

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
        var lines := [["红隼 地下城实验第三版（不合并）", 40, Color.WHITE], ["非实体屏幕", 64, Color("ffd166")],
            [screen, 28, Color.WHITE], [RenderingServer.get_video_adapter_name(), 22, Color("9fb4c8")],
            ["提交 " + commit, 26, Color.WHITE], ["录制机器 " + machine, 26, Color.WHITE],
            ["%s · 种子 %d · %s风格" % [stage, seed, flow.data.dungeon.art.themes[flow.theme_for(stage)].name], 28, Color.WHITE],
            ["试玩队伍：布鲁诺、佩妮、尼克，内存存档", 26, Color.WHITE],
            ["先看小怪游走，再引一群追来" if stroll else "首领冲锋、跳砸、换位横扫", 26, Color.WHITE],
            ["合成触摸自动操作，无声音；升级卡自动选第一张", 24, Color("9fb4c8")]]
        var y := 330.0
        for l in lines:
            overlay.draw_string(font, Vector2(0, y), l[0], HORIZONTAL_ALIGNMENT_CENTER, 720, l[1], l[2])
            y += l[1] * 1.9
        return
    if finger_down:
        overlay.draw_circle(finger_at, 22, Color(1, 1, 1, 0.45))
    overlay.draw_rect(STRIP, Color(0, 0, 0, 0.6))
    overlay.draw_string(font, STRIP.position + Vector2(14, 26), "非实体屏幕", HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Color("ffd166"))
    overlay.draw_string(font, STRIP.position + Vector2(150, 26), caption, HORIZONTAL_ALIGNMENT_RIGHT, 556, 20)

extends SceneTree
# engine-tests: skip KES-C-111 evidence clip of the second dungeon experiment (needs a display; tools/record_c111.py records it)
# KES-C-111 clip (from C-107's): one dungeon run played at real speed through scenes/dungeon.tscn by a scripted thumb
# on the stick (tests/lib/dungeon_pilot.gd picks where to walk, the thumb steers there), one rendered
# frame at a time (Movie Maker). Test set-up, said on the title: an in-memory profile, the stage and
# seed given, the trial team of dungeon.json. With --leash (the no-boss clip) the squad first wakes
# the nearest pack, then runs off past its leash until the pack has walked home whole, then clears
# the map. Level-up cards are taken (the first one) after a moment. Ends on the result.
# Title card and bottom strip say "非实体屏幕"; the steering thumb shows as a dot.
#   godot --headless --path game --script res://tests/c111_clip.gd -- --stage dungeon_01 --seed 3 --leash   (flow check)
#   python3 tools/record_c111.py                                                                           (the mp4s)
const Unlocks = preload("res://src/meta/unlocks.gd")
const Pilot = preload("res://tests/lib/dungeon_pilot.gd")
const StickHand = preload("res://tests/lib/stick_hand.gd")
const DungeonGen = preload("res://src/battle/dungeon_gen.gd")
const SETTINGS := "user://c111_clip_settings.cfg"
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
var leash := false
var overlay: Node2D
var caption := ""
var title := true
var finger_down := false
var finger_at := Vector2.ZERO
var frames := 0
var facts := {"alerts": 0, "returns": 0, "homes": 0, "max_on_screen": 0, "arrow_frames": 0, "mini_frames": 0, "picks": 0,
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
            "--leash": leash = true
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
    if leash:
        await leash_demo()
    caption = "清图：大房间绕障碍打，小地图只看周围，剩余数看顶栏"
    var t := 0
    while flow.sim.outcome == "" and t < LIMIT_SEC * HZ:
        t += await play(1.0, Pilot.goal.bind(flow))
        if flow.sim.boss_dead and caption.find("首领") < 0 and flow.sim.boss_id >= 0:
            caption = "首领倒下，不清场：剩余的怪照样要清"
    lift_finger()
    check(flow.sim.outcome == "victory", "the run is won (%s)" % flow.sim.outcome)
    caption = "清完整张图：胜利"
    await hold(3.0)
    facts.cam = [facts.cam_x, facts.cam_y]
    print("CLIP_EXTRA theme=%s props_drawn=%d unsticks=%d bake_ms=%.0f" % [flow.theme, view.props_drawn, flow.sim.unsticks, view.bake_ms])
    print("CLIP_RUN stage=%s seed=%d outcome=%s seconds=%.1f frames=%d total=%d kills=%d alerts=%d returns=%d homes=%d max_on_screen=%d arrow_frames=%d mini_frames=%d picks=%d frame_ms_max=%.1f cam_x=%s cam_y=%s" % [
        stage, seed, flow.sim.outcome, float(frames) / fps, frames, flow.sim.total_mobs, flow.sim.kills, facts.alerts, facts.returns,
        facts.homes, facts.max_on_screen, facts.arrow_frames, facts.mini_frames, facts.picks, facts.frame_ms_max,
        facts.cam_x, facts.cam_y])
    check(facts.mini_frames > 0, "the minimap was on screen")
    check(facts.cam_x[1] - facts.cam_x[0] > 200 and facts.cam_y[1] - facts.cam_y[0] > 200, "the camera moved both ways")
    if leash:
        check(facts.returns > 0 and facts.homes > 0, "a pack gave up and walked home")
    DirAccess.remove_absolute(SETTINGS)
    check(facts.arrow_frames == 0, "no off-screen enemy arrow")
    print("C111_CLIP failures=", failures)
    quit(1 if failures else 0)

# Wake the nearest pack, then run off until it is home again.
func leash_demo():
    var s = flow.sim
    caption = "走近怪群：进警戒圈，整群追来"
    # The biggest of the three nearest packs (by walk).
    var from := DungeonGen.bfs(s.map.grid, s.map.cols, s.map.rows, DungeonGen.tile_of(s.map, s.center), -1)
    var near: Array = []
    for i in range(s.map.packs.size()):
        var pt := DungeonGen.tile_of(s.map, s.map.packs[i].center)
        near.append([from[pt.y * s.map.cols + pt.x], i])
    near = near.filter(func(x): return x[0] >= 0)
    near.sort()
    var target: int = near[0][1]
    for x in near.slice(0, 3):
        if s.map.packs[x[1]].units.size() > s.map.packs[target].units.size():
            target = x[1]
    var spot: Vector2 = s.map.packs[target].center
    var to_pack := DungeonGen.bfs(s.map.grid, s.map.cols, s.map.rows, DungeonGen.tile_of(s.map, spot), -1)
    var approach := func():
        var d = Pilot.dodge(s)
        if d != null:
            return d
        if s.can_see(s.center, spot):
            return spot
        var q := DungeonGen.descend(s.map, to_pack, s.center, 5)
        return spot if q == Vector2.INF else q
    var woke := -1
    var t := 0
    while woke < 0 and t < 30 * HZ:
        t += await play(1.0 / HZ, approach)
        for m in s.mobs:
            if str(m.get("ai", "")) == "chase" and int(m.pack) == target:
                woke = int(m.pack)
    check(woke >= 0, "a pack woke")
    await play(0.6, func(): return null)
    var home: Vector2 = s.map.packs[woke].center
    # Run to the nearest room (by walk) past the leash with no enemy near it.
    var walk := DungeonGen.bfs(s.map.grid, s.map.cols, s.map.rows, DungeonGen.tile_of(s.map, s.center), -1)
    var far := DungeonGen.room_centre(s.map, s.map.start)
    var best := 1 << 30
    for i in range(s.map.rooms.size()):
        var c := DungeonGen.room_centre(s.map, i)
        var tt := DungeonGen.tile_of(s.map, c)
        var w: int = walk[tt.y * s.map.cols + tt.x]
        if c.distance_to(home) > float(s.ai.leash_radius) + 200.0 and w >= 0 and w < best \
                and s.mobs.all(func(m): return m.p.distance_to(c) > 500.0):
            best = w
            far = c
    var field := DungeonGen.bfs(s.map.grid, s.map.cols, s.map.rows, DungeonGen.tile_of(s.map, far), -1)
    caption = "拉着怪跑：跑出脱离范围，它们放弃追击"
    var flee := func():
        if s.center.distance_to(far) < 60.0:
            return null
        if s.can_see(s.center, far):
            return far
        var q := DungeonGen.descend(s.map, field, s.center, 5)
        return far if q == Vector2.INF else q
    t = 0
    var pack: Array = s.mobs.filter(func(m): return int(m.get("pack", -9)) == woke)
    while t < 25 * HZ and pack.any(func(m): return m.hp > 0 and str(m.ai) == "chase"):
        t += await play(0.25, flow_or_dodge.bind(flee))
    caption = "怪回出生点，回满血，重新待命"
    t = 0
    while t < 20 * HZ and pack.any(func(m): return m.hp > 0 and str(m.ai) == "return"):
        t += await play(0.25, func(): return null)
    await play(1.5, func(): return null)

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
        n += 1
        if n % (HZ / fps) == 0:
            await frame()
    return n

func frame():
    overlay.queue_redraw()
    await process_frame
    frames += 1
    facts.max_on_screen = maxi(facts.max_on_screen, view.on_screen)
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
        var lines := [["红隼 地下城实验第二版（不合并）", 40, Color.WHITE], ["非实体屏幕", 64, Color("ffd166")],
            [screen, 28, Color.WHITE], [RenderingServer.get_video_adapter_name(), 22, Color("9fb4c8")],
            ["提交 " + commit, 26, Color.WHITE], ["录制机器 " + machine, 26, Color.WHITE],
            ["%s · 种子 %d · %s风格" % [stage, seed, flow.data.dungeon.art.themes[flow.theme_for(stage)].name], 28, Color.WHITE],
            ["试玩队伍：布鲁诺、佩妮、尼克，内存存档", 26, Color.WHITE],
            ["先演示警戒与脱离" if leash else "含固定首领场地", 26, Color.WHITE],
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

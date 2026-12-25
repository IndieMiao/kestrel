extends SceneTree
# engine-tests: skip KES-C-103 evidence clip of the 集合 button (needs a display; tools/record_clip.py records it)
# KES-C-103 clip: the 集合 button in a real battle, played by synthetic touches through the main
# scene at real speed, one rendered frame at a time (Movie Maker). Test set-up, said on the title:
# an in-memory profile with all three slots open (Bruno, Penny, Nick) and fresh settings (so the
# one-time guide shows), 1-4, in-run level-ups off so no panel covers the field. Then: the guide
# spotlight, a press (2.5 x speed into the middle, 1 s, back), a press on cooldown (nothing, the
# seconds count down), the stick toward the enemies and 集合 pressed with a second finger while
# the first steers (the three walk with the rally point and keep attacking), two heroes laid down
# by the test (grey, a press does nothing), then 设置 moves the button to the lower left. Title
# card and bottom strip say "非实体屏幕"; taps show as rings, the steering thumb as a dot.
#   godot --headless --path game --script res://tests/c103_clip.gd     (flow check only)
#   python3 tools/record_clip.py                                        (the mp4)
const Unlocks = preload("res://src/meta/unlocks.gd")
const ScreenPolicy = preload("res://tests/lib/screen_policy.gd")
const StickHand = preload("res://tests/lib/stick_hand.gd")
const Slots = preload("res://tests/lib/slots.gd")
const SETTINGS := "user://c103_clip_settings.cfg"
const TEAM := {"lead": "bruno", "aids": ["penny", "nick"]}
const THUMB := Vector2(220, 1000)
const HZ := 60
const STRIP := Rect2(0, 1244, 720, 36)
const CAPTION_W := 556
const RING_SEC := 0.4
var failures := 0
var view
var flow
var fps := 30
var commit := "unknown"
var machine := "unknown"
var screen := "虚拟屏幕"
var overlay: Node2D
var caption := ""
var title := true
var rings: Array = []
var finger_down := false
var finger_at := Vector2.ZERO
var frames := 0
var counts := {"ready": 0, "active": 0, "cooldown": 0, "alone": 0, "guide": 0, "attacks_in_huddle": 0, "huddles": 0}

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    var args := OS.get_cmdline_user_args()
    for k in range(0, args.size() - 1):
        match args[k]:
            "--fps": fps = int(args[k + 1])
            "--commit": commit = args[k + 1]
            "--machine": machine = args[k + 1]
            "--screen": screen = args[k + 1]
    check(fps > 0 and HZ % fps == 0, "--fps divides %d" % HZ)
    run.call_deferred()

func run():
    Unlocks.all_open = false
    view = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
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
    print("CLIP start fps=%d commit=%s machine=%s movie=%s adapter=%s" % [fps, commit, machine,
        Engine.get_write_movie_path(), RenderingServer.get_video_adapter_name()])
    await hold(3.5)
    title = false
    flow.stage_id = "pine_04"
    Slots.open_all(flow, TEAM)
    flow.sim.up.on = false
    flow.sim.opts["seed"] = 7
    check(not flow.hud().huddle_guide.is_empty(), "the first battle with the button opens the guide")
    caption = "第一次出现：聚光引导，只弹一次"
    await play(2.5)
    caption = "点集合：2.5 倍移速靠到圈中心，停 1 秒"
    check(await tap(flow.huddle_center()) == "huddle", "集合")
    counts.huddles += 1
    check(flow.hud().huddle_guide.is_empty(), "the press ends the guide")
    await play(1.6)
    caption = "回到各自原站位；冷却 8 秒，显示剩余秒数"
    await play(1.4)
    caption = "冷却中按了无效"
    check(await tap(flow.huddle_center()) == "huddle_wait", "on cooldown")
    await play(1.5)
    caption = "轮盘带队去打怪"
    while flow.sim.huddle_cd_left() > 0:
        await play(1.0 / fps, true)
    # Press once an enemy is in the circle (at most 6 s more), so the huddle has someone to hit.
    var waited := 0
    while waited < 6 * fps and not flow.sim.mobs.any(func(m): return m.hp > 0 and m.p.distance_to(flow.sim.center) < 130.0):
        await play(1.0 / fps, true)
        waited += 1
    caption = "拖着轮盘按集合：三人跟着集结点走，照常攻击"
    check(await tap(flow.huddle_center()) == "huddle", "集合 with a second finger while steering")
    counts.huddles += 1
    check(finger_down and flow.input.pointer == 0, "the thumb keeps steering")
    await play(3.0, true)
    caption = "松手停驻，照常打"
    lift_finger()
    await play(2.5)
    caption = "（测试布置）两人倒下：只剩一人，按钮置灰"
    for h in flow.sim.heroes:
        if h.stats.id in ["penny", "nick"] and not h.down:
            lay_down(h)
    await play(1.0)
    check(await tap(flow.huddle_center()) == "huddle_wait", "one standing: nothing")
    await play(1.5)
    # 设置: to the lower left.
    caption = "设置里可把集合按钮换到左下"
    check(await tap(flow.layout("pause"), false) == "pause", "pause")
    check(await tap(BattleFlow_rect(flow.ui.layout.panel_buttons.quit), false) == "confirm_quit", "quit")
    check(await tap(BattleFlow_rect(flow.ui.layout.confirm_buttons.yes), false) == "quit", "yes")
    if flow.overlay == "result":
        check(await tap(flow.result_buttons().home, false) == "home", "home")
    check(flow.overlay == "home", "home")
    check(await tap(BattleFlow_rect(flow.ui.layout.home_settings)) == "settings", "设置")
    check(await tap(BattleFlow_rect(flow.ui.layout.settings_buttons.huddle)) == "huddle_side" and flow.huddle_side == "left", "to the left")
    await hold(1.0)
    check(await tap(BattleFlow_rect(flow.ui.layout.settings_buttons.back)) == "back", "close")
    caption = "左下的集合按钮"
    flow.new_run("pine_04")
    flow.sim.up.on = false
    await play(1.0)
    check(await tap(flow.huddle_center()) == "huddle", "集合 on the left")
    counts.huddles += 1
    await play(2.5)
    check(counts.ready > 0 and counts.active > 0 and counts.cooldown > 0 and counts.alone > 0 and counts.guide > 0,
        "every look of the button was on screen: %s" % [counts])
    check(counts.attacks_in_huddle > 0, "attacks during a huddle were on screen")
    print("CLIP_RUN frames=%d seconds=%.1f ready=%d active=%d cooldown=%d alone=%d guide=%d attacks_in_huddle=%d huddles=%d" % [
        frames, float(frames) / fps, counts.ready, counts.active, counts.cooldown, counts.alone, counts.guide,
        counts.attacks_in_huddle, counts.huddles])
    DirAccess.remove_absolute(SETTINGS)
    print("C103_CLIP failures=", failures)
    quit(1 if failures else 0)

func BattleFlow_rect(a: Array) -> Rect2:
    return Rect2(a[0], a[1], a[2], a[3])

# Plays sec of battle at real speed; steer: the thumb on the stick walks at the nearest enemy.
func play(sec: float, steer := false):
    var n := 0
    var total := maxi(1, roundi(sec * HZ))
    while n < total:
        if steer and flow.overlay == "":
            var goal = ScreenPolicy.pick(flow.sim)
            if goal == null:
                lift_finger()
            elif not finger_down:
                if view.press(THUMB, 0) == "rally":
                    finger_down = true
                    drag(0, StickHand.knob_for(flow, goal))
            else:
                drag(0, StickHand.knob_for(flow, goal))
        view.tick(1.0 / HZ)
        if flow.sim.huddling():
            for e in view.last_events:
                if e.type == "attack_start":
                    counts.attacks_in_huddle += 1
        n += 1
        if n % (HZ / fps) == 0:
            await frame()

func frame():
    overlay.queue_redraw()
    await process_frame
    frames += 1
    if view.huddle_drawn != "":
        counts[view.huddle_drawn] += 1
    if flow.overlay == "" and not flow.hud().huddle_guide.is_empty():
        counts.guide += 1
    for r in rings:
        r[1] -= 1
    rings = rings.filter(func(r): return r[1] > 0)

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

# Test set-up: a hit far beyond the hero's HP from an enemy made for it (as tests/c59_heroes.gd).
func lay_down(h: Dictionary):
    var s = flow.sim
    var m: Dictionary = s._make_enemy("goblin", Vector2(360, 260), -1)
    s._strike(m, {"attack_id": "clip:%s" % h.stats.id, "damage": 99999}, [h])

func lift_finger():
    if finger_down:
        touch(0, false, finger_at)
        finger_down = false

# Taps a point (or the middle of a rect) with finger `id`, shows the ring; in a battle the fight
# runs on for a moment, elsewhere the screen holds.
func tap(at, run := true, id := 1) -> String:
    var p: Vector2 = at.get_center() if at is Rect2 else at
    var what: String = view.press(p, id)
    touch(id, false, p)
    rings.append([p, roundi(RING_SEC * fps)])
    if run and flow.overlay == "":
        await play(0.3, finger_down)
    else:
        await hold(0.5)
    return what

func _draw_overlay():
    var font: Font = view.font
    if title:
        overlay.draw_rect(Rect2(0, 0, 720, 1280), Color(0.03, 0.06, 0.1))
        var lines := [["红隼 局内“集合”按钮演示", 44, Color.WHITE], ["非实体屏幕", 64, Color("ffd166")],
            [screen, 28, Color.WHITE], [RenderingServer.get_video_adapter_name(), 22, Color("9fb4c8")],
            ["提交 " + commit, 26, Color.WHITE], ["录制机器 " + machine, 26, Color.WHITE],
            ["测试布置：三格全开（布鲁诺、佩妮、尼克）", 26, Color.WHITE],
            ["1-4，关掉局内升级弹窗，新的设置文件", 26, Color.WHITE],
            ["聚光引导 → 集合 → 冷却 → 拖轮盘时集合", 26, Color.WHITE],
            ["→ 只剩一人置灰 → 设置换到左下", 26, Color.WHITE],
            ["合成触摸自动操作，无声音", 26, Color("9fb4c8")]]
        var y := 330.0
        for l in lines:
            overlay.draw_string(font, Vector2(0, y), l[0], HORIZONTAL_ALIGNMENT_CENTER, 720, l[1], l[2])
            y += l[1] * 1.9
        return
    for r in rings:
        var a: float = float(r[1]) / (RING_SEC * fps)
        overlay.draw_arc(r[0], 46.0 - 18.0 * a, 0, TAU, 40, Color(1, 1, 1, a), 5)
    if finger_down:
        overlay.draw_circle(finger_at, 22, Color(1, 1, 1, 0.45))
    overlay.draw_rect(STRIP, Color(0, 0, 0, 0.6))
    overlay.draw_string(font, STRIP.position + Vector2(14, 26), "非实体屏幕", HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Color("ffd166"))
    overlay.draw_string(font, STRIP.position + Vector2(150, 26), caption, HORIZONTAL_ALIGNMENT_RIGHT, CAPTION_W, 22)

extends SceneTree
# Tour recording (KES-C-28; KES-C-30 field gameplay captions and gold): the main scene played at real speed by synthetic touches
# only, one rendered frame at a time: 1-1 to its result, "下一关", 1-2 left at once from the
# pause panel so its result offers "换队" (the prepare screen only opens from a result and
# "出战" restarts that stage), Astra put in Penny's slot, "出战" plays 1-2 with the new team,
# "下一关" plays 1-3 to its result. Nothing in the game is changed; the in-memory profile
# never touches the player's save. A title card and a bottom strip mark the picture as a
# virtual screen, not a physical display; taps show as rings, the steering finger as a dot.
#   godot --headless --path game --script res://tests/tour_record.gd      (flow check only)
# Recorded by tools/record_tour.py (Movie Maker under xvfb-run), which passes:
#   -- --fps 30 --commit <sha> --machine <host> --screen "<virtual screen>"
const RallyInput = preload("res://src/battle/rally_input.gd")
const Ground = preload("res://src/battle/ground.gd")
const ScreenPolicy = preload("res://tests/lib/screen_policy.gd")
const HZ := 60
const MAX_TICKS := 6000
const TITLE_SEC := 4.0
const RESULT_SEC := 3.0
const STEP_SEC := 1.0
const RING_SEC := 0.4
const STRIP := Rect2(0, 1244, 720, 36)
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
var rings: Array = []         # [position, frames left]
var finger_down := false
var finger_at := Vector2.ZERO
var frames := 0
var log_steps: Array = []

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
    check(fps > 0 and HZ % fps == 0, "--fps divides %d (got %d)" % [HZ, fps])
    if failures:
        quit(1)
        return
    run.call_deferred()

func run():
    view = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
    view.save_dir = ""   # in-memory profile, never the player's save
    view.manual = true
    root.add_child(view)
    flow = view.flow
    var layer := CanvasLayer.new()
    layer.layer = 100
    root.add_child(layer)
    overlay = Node2D.new()
    overlay.draw.connect(_draw_overlay)
    layer.add_child(overlay)
    check(flow.sim.stage.id == "pine_01" and flow.overlay == "", "opens straight into 1-1")
    print("TOUR start fps=%d commit=%s machine=%s screen=%s movie=%s adapter=%s" % [fps, commit, machine, screen,
        Engine.get_write_movie_path(), RenderingServer.get_video_adapter_name()])
    await hold(TITLE_SEC)
    title = false
    # 1-1
    caption = "1-1 战斗：怪原地不动、打掉就刷新，手指圈即攻击范围"
    var m1: Dictionary = await play()
    check(m1.stage == "pine_01" and m1.outcome == "victory", "1-1 won")
    caption = "1-1 结算：本局金币 +%d" % m1.gold
    await hold(RESULT_SEC)
    check(await tap(flow.result_buttons().next) == "next" and flow.sim.stage.id == "pine_02", "next: 1-2")
    # 1-2 left at once: its result is where "换队" opens for 1-2.
    caption = "1-2 开局即退出，到结算页换队"
    await hold(STEP_SEC)
    check(await tap(rect(flow.ui.layout.pause)) == "pause", "pause")
    check(await tap(rect(flow.ui.layout.panel_buttons.quit)) == "confirm_quit", "quit asks")
    check(await tap(rect(flow.ui.layout.confirm_buttons.yes)) == "quit" and flow.overlay == "result", "quit to the result")
    var lead: String = flow.roster.team.lead
    check(await tap(rect(flow.ui.layout.result_team)) == "team" and flow.overlay == "prepare", "team opens the prepare screen")
    caption = "战前换队：阿斯特拉换下佩妮"
    var left_slot = flow.roster.team.aids[0]
    check(await tap(rect(flow.ui.layout.prepare_slots.left)) == "slot:1", "pick the left aid slot")
    var card: Array = flow.ui.layout.prepare_cards[flow.selectable().find("astra")]
    check(await tap(rect(card)) == "hero:astra", "Astra into the slot")
    check(flow.draft.aids[0] == "astra" and flow.draft.lead == lead, "draft: Astra replaces %s" % left_slot)
    check(await tap(rect(flow.ui.layout.prepare_start)) == "start", "start")
    check(flow.roster.team.aids[0] == "astra" and flow.sim.stage.id == "pine_02" and flow.overlay == "", "1-2 with the new team")
    log_steps.append("team %s,%s->%s" % [lead, left_slot, ",".join(flow.roster.team.aids)])
    caption = "1-2 战斗（新编队）：击杀 50 即胜"
    var m2: Dictionary = await play()
    check(m2.stage == "pine_02" and m2.outcome == "victory", "1-2 won with the new team")
    caption = "1-2 结算：本局金币 +%d" % m2.gold
    await hold(RESULT_SEC)
    check(await tap(flow.result_buttons().next) == "next" and flow.sim.stage.id == "pine_03", "next: 1-3")
    caption = "1-3 战斗：躲开首领红区与弹幕，打死首领即胜"
    var m3: Dictionary = await play()
    check(m3.stage == "pine_03" and m3.outcome == "victory", "1-3 won")
    caption = "1-3 结算：本局金币 +%d" % m3.gold
    await hold(RESULT_SEC + 1.0)
    print("TOUR steps ", " | ".join(log_steps))
    print("TOUR frames=%d seconds=%.2f" % [frames, float(frames) / fps])
    print("TOUR_RECORD failures=", failures)
    view.free()
    quit(1 if failures else 0)

# ---- frames ----

func frame():
    overlay.queue_redraw()
    await process_frame
    frames += 1
    for r in rings:
        r[1] -= 1
    rings = rings.filter(func(r): return r[1] > 0)

func hold(sec: float):
    for k in range(roundi(sec * fps)):
        await frame()

# ---- synthetic input through the view ----

func rect(a: Array) -> Rect2:
    return Rect2(a[0], a[1], a[2], a[3])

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

# Taps the middle of a rect with finger 1, shows the ring, then lets the screen settle.
func tap(r: Rect2, settle := STEP_SEC) -> String:
    var p := r.get_center()
    var what: String = view.press(p, 1)
    touch(1, false, p)
    rings.append([p, roundi(RING_SEC * fps)])
    log_steps.append(what)
    await hold(settle)
    return what

func screen_for(goal: Vector2) -> Vector2:
    return Ground.to_screen(flow.sim.cfg, goal) + Vector2(0, flow.input.lift())

# Plays the current stage to its result at real speed (HZ / fps sim ticks per frame).
func play() -> Dictionary:
    var n := 0
    finger_down = false
    while flow.overlay != "result" and n < MAX_TICKS:
        if flow.overlay == "choice":
            lift_finger()
            await hold(STEP_SEC)
            await tap(rect(flow.ui.layout.choice_cards.regroup), 0.3)
            continue
        if flow.overlay == "levelup":
            # KES-C-32: take the first card, with a short look at the panel.
            lift_finger()
            await hold(STEP_SEC)
            await tap(rect(flow.ui.layout.levelup_cards[0]), 0.3)
            continue
        if flow.sim.can_call_next_wave():
            await tap(rect(flow.ui.layout.next_wave), 0.0)
        var goal = ScreenPolicy.pick(flow.sim)
        if goal == null:
            lift_finger()
        elif not finger_down:
            # Put the finger down on the rally point, then drag toward the goal.
            if view.press(screen_for(flow.sim.center), 0) == "rally":
                finger_down = true
                drag(0, screen_for(goal))
        else:
            drag(0, screen_for(goal))
        view.tick(1.0 / HZ)
        n += 1
        if n % (HZ / fps) == 0:
            await frame()
    lift_finger()
    check(flow.overlay == "result", "%s reaches a result within %d ticks" % [flow.sim.stage.id, MAX_TICKS])
    var m: Dictionary = flow.result_model()
    print("TOUR_RUN stage=%s outcome=%s time=%.2fs hp=%d/%d kills=%d/%d gold=%d team=%s" % [m.stage, m.outcome, m.time,
        m.hp, m.max_hp, m.kills, m.total, m.gold, ",".join([flow.roster.team.lead] + flow.roster.team.aids)])
    log_steps.append("%s %s" % [m.stage, m.outcome])
    return m

func lift_finger():
    if finger_down:
        touch(0, false, finger_at)
        finger_down = false

# ---- overlay (recording marks, not game UI) ----

func _draw_overlay():
    var font: Font = view.font
    if title:
        overlay.draw_rect(Rect2(0, 0, 720, 1280), Color(0.03, 0.06, 0.1))
        var lines := [["红隼 玩法改正 自动对局录屏", 44, Color.WHITE], ["非实体屏幕", 64, Color("ffd166")],
            [screen, 28, Color.WHITE], [RenderingServer.get_video_adapter_name(), 22, Color("9fb4c8")],
            ["提交 " + commit, 26, Color.WHITE], ["录制机器 " + machine, 26, Color.WHITE],
            ["1-1 → 1-2（战前换队）→ 1-3", 30, Color.WHITE], ["怪不动 · 持续刷新 · 手指圈控制攻击范围", 26, Color.WHITE], ["合成触摸自动操作，无声音", 26, Color("9fb4c8")]]
        var y := 360.0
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
    overlay.draw_string(font, STRIP.position + Vector2(14, 26), "非实体屏幕", HORIZONTAL_ALIGNMENT_LEFT, -1, 22,
        Color("ffd166"))
    overlay.draw_string(font, STRIP.position + Vector2(150, 26), caption, HORIZONTAL_ALIGNMENT_RIGHT, 556, 22)

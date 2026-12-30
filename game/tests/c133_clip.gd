extends SceneTree
# engine-tests: skip KES-C-133 evidence clip of 1-1 / 1-2's first dangers (needs a display; tools/record_c133.py records it)
# KES-C-133 clip (made from tests/c132_clip.gd): one chapter stage played at real speed through scenes/battle.tscn (the
# game) by a scripted thumb on the stick (the 走位 finger: tests/lib/loot_pilot.gd with the dungeon pilot's dodge, which
# drags the rally point out of a red warning on a hero 9 ticks after it shows; tests/lib/stick_hand.gd), one rendered
# frame at a time (Movie Maker), to the victory and its result. Captions name the dangers as they come: a bomber's red
# circle (its time from the start), a shaman's ward, a guard's slam, an archer's volley, a web.
#   --stage pine_01: a new in-memory profile (Bruno alone) opens on home; the thumb taps 出战 (1-1).
#   --stage pine_02 --team: test set-up, said on the title: the in-memory profile gets the heroes a player
#            has on first reaching the stage (tests/lib/hero_path.gd: Bruno alone, level 3); started from the map.
# The map seed is given (--seed). Title card and bottom strip say "非实体屏幕"; the steering thumb shows as a
# dot, taps as rings.
#   godot --headless --path game --script res://tests/c133_clip.gd -- --stage pine_01 --seed 3   (flow check)
#   python3 tools/record_c133.py   (the mp4s)
const Unlocks = preload("res://src/meta/unlocks.gd")
const Profile = preload("res://src/meta/profile.gd")
const Pilot = preload("res://tests/lib/dungeon_pilot.gd")
const Loot = preload("res://tests/lib/loot_pilot.gd")
const StickHand = preload("res://tests/lib/stick_hand.gd")
const HeroPath = preload("res://tests/lib/hero_path.gd")
const Play = preload("res://tests/lib/c39_play.gd")
const Rows = preload("res://tests/lib/c133_rows.gd")
const SETTINGS := "user://c133_clip_settings.cfg"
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
var facts := {"bomber_sec": -1.0, "bomber_hits": 0, "ward": 0, "warn": {}, "hits": {}, "first_room": [], "picks": 0, "mini_frames": 0}
var seen_warn := {}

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
    facts.first_room = Rows.first_room(s.map)
    caption = "种子 %d · 第一个房间：%s" % [seed, room_line(facts.first_room)]
    await play(4.0)
    var t := 0
    while flow.sim.outcome == "" and t < LIMIT_SEC * HZ:
        t += await play(1.0)
    lift_finger()
    caption = "通关：剩余生命 %d / %d" % [flow.sim.team_hp, flow.sim.max_hp] if flow.sim.outcome == "victory" else "演示结束"
    var n := 0
    while flow.overlay != "result" and n < 10 * HZ:
        view.tick(1.0 / HZ)
        n += 1
        if n % (HZ / fps) == 0:
            await frame()
    await hold(4.0)
    print("CLIP_RUN stage=%s seed=%d outcome=%s seconds=%.1f frames=%d total=%d kills=%d overlay=%s hp=%d/%d bomber_sec=%.1f bomber_hits=%d ward=%d warn=%s hits=%s first_room=%s mini_frames=%d" % [
        stage, seed, flow.sim.outcome, float(frames) / fps, frames, flow.sim.total_mobs, flow.sim.kills, flow.overlay, flow.sim.team_hp, flow.sim.max_hp,
        float(facts.bomber_sec), facts.bomber_hits, facts.ward, var_to_str(facts.warn).replace("\n", ""), var_to_str(facts.hits).replace("\n", ""),
        ",".join(facts.first_room), facts.mini_frames])
    check(flow.sim.outcome == "victory" and flow.overlay == "result", "%s: the victory and its result (%s, %s)" % [stage, flow.sim.outcome, flow.overlay])
    if stage == "pine_01":
        check(facts.bomber_sec >= 0.0 and facts.bomber_sec <= Rows.EARLY_SEC, "1-1: a bomber's red circle inside 15 s (%.1f)" % facts.bomber_sec)
    if stage == "pine_02":
        check(facts.first_room.has("shaman") and facts.first_room.has("guard"), "1-2: a shaman and a guard in the first room (%s)" % [facts.first_room])
        check(facts.ward > 0, "1-2: the shaman warded")
    DirAccess.remove_absolute(SETTINGS)
    print("C133_CLIP failures=", failures)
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
        watch()
        for e in view.last_events:
            match str(e.type):
                "mob_ward":
                    facts.ward += 1
                    caption = "萨满给身边的怪加护盾和狂怒（蓝泡、火苗）：先切后排的萨满"
                "team_damage":
                    if not e.has("basic"):
                        facts.hits[str(e.unit)] = int(facts.hits.get(str(e.unit), 0)) + 1
                        if str(e.unit) == "bomber":
                            facts.bomber_hits += 1
        n += 1
        if n % (HZ / fps) == 0:
            await frame()
    return n

# Captions for each new kind of red warning, the bomber's with its time from the start of the fight.
func watch():
    var s = flow.sim
    for w in s.warnings():
        var u := str(w.get("unit", ""))
        if str(w.get("shape", "")) == "spawn" or u == "":
            continue
        var key := str(w.get("attack_id", w.get("enemy", "")))
        if seen_warn.has(key):
            continue
        seen_warn[key] = true
        var first: bool = not facts.warn.has(u)
        facts.warn[u] = int(facts.warn.get(u, 0)) + 1
        var sec := float(s.fight_ticks()) / HZ
        if OS.get_environment("C133_CLIP_DEBUG") != "":
            print("WARN %.1f %s center=%s" % [sec, u, str(s.center)])
        if u == "bomber" and facts.bomber_sec < 0.0:
            facts.bomber_sec = sec
            caption = "第 %.1f 秒：炸药哥布林脚下亮红圈，1 秒后自爆，把圈拉开躲出去" % sec
        elif first:
            match u:
                "guard": caption = "盾兵砸击：红圈落在英雄脚下，拉开躲"
                "archer": caption = "弓手：红圈从中心长到边，填满前离开"
                "spider": caption = "结网蜘蛛：虚线指向落点，被网住会定身"
                "goblin": caption = "哥布林挥砍：红圈很快落下"
                "runner": caption = "突袭兵突刺：一条红带，侧移躲开"

func room_line(units: Array) -> String:
    var names: Dictionary = flow.ui.get("unit_names", {})
    var n := {}
    for u in units:
        n[u] = int(n.get(u, 0)) + 1
    # The dangers first (V-393: the caption was cut at the screen edge before the shaman and the guard).
    var order: Array = ["shaman", "guard", "bomber", "archer", "spider", "runner", "goblin", "skeleton"]
    var keys: Array = n.keys()
    keys.sort_custom(func(a, b): return order.find(a) < order.find(b))
    var parts: Array = []
    for u in keys:
        parts.append("%s×%d" % [str(names.get(u, u)), n[u]])
    return "、".join(parts)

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
        var lines := [["红隼 前期难度重调（KES-C-133）", 32, Color.WHITE], ["非实体屏幕", 64, Color("ffd166")],
            [screen, 28, Color.WHITE], [RenderingServer.get_video_adapter_name(), 22, Color("9fb4c8")],
            ["提交 " + commit, 26, Color.WHITE], ["录制机器 " + machine, 26, Color.WHITE],
            ["%s · 种子 %d" % [stage, seed], 28, Color.WHITE],
            ["测试设置：内存存档带初次打到该关时的队伍" if team else "新的内存存档：布鲁诺一人", 26, Color.WHITE],
            ["氛围效果全开（默认）", 26, Color.WHITE],
            ["合成触摸自动操作（走位手指：红圈出现 9 帧后躲开），录屏无声音", 22, Color("9fb4c8")]]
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

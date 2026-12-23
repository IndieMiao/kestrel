extends SceneTree
# Tour recording (KES-C-28; KES-C-30 field gameplay captions and gold; KES-C-40 the 0.2.0 final
# cut; KES-C-48 home; KES-C-47 slot unlocks; KES-C-53 the 0.3.0 cut: slower pace, boss walk,
# hit feel and the wipe-out fall in the captions, boss walks counted in the log; KES-C-87 the 0.3.2
# cut: the floating stick (KES-C-64), the warning countdown (KES-C-65) and the boss stage cover
# rocks (KES-C-67) in the captions and counted in the log): the main scene played at real speed by synthetic
# touches only, one rendered frame at a time: the home screen and its "出战", Bruno alone plays
# 1-1 to its result, "下一关", 1-2 to its result, whose first clear opens the second hero slot
# (Penny joins it); "换队" opens the prepare screen on that slot, Astra takes it, "出战" restarts
# 1-2 with the pair, left at once from the pause panel; "选关" and the map open 1-3: first the squad stands
# under the boss without dodging until it is wiped out (the heroes' death), "重试", then it
# dodges every skill through all boss phases to the boss's death show and the victory, then
# "回主页" shows home again with the coins, tickets and drops of the tour. Last a
# short labelled showcase: 1-2 with every upgrade evolved and a full field (a test set-up, not
# a normal run, as tests/c37_shots.gd late_full). Level-up cards prefer an evolution, then the
# upgrade already highest, then the summon build, so the field fills with effects. Nothing in
# the game is changed; the in-memory profile never touches the player's save. A title card and
# a bottom strip mark the picture as a virtual screen, not a physical display; taps show as
# rings, the steering thumb (KES-C-64: on the floating stick, away from the squad) as a dot.
#   godot --headless --path game --script res://tests/tour_record.gd      (flow check only)
# Recorded by tools/record_tour.py (Movie Maker under xvfb-run), which passes:
#   -- --fps 30 --commit <sha> --machine <host> --screen "<virtual screen>" --version <v> [--sound]
const Unlocks = preload("res://src/meta/unlocks.gd")
const RallyInput = preload("res://src/battle/rally_input.gd")
const ScreenPolicy = preload("res://tests/lib/screen_policy.gd")
const StickHand = preload("res://tests/lib/stick_hand.gd")   # KES-C-64: steering is the floating stick
const SETTINGS := "user://tour_record_settings.cfg"
const BossFinger = preload("res://tests/lib/boss_finger.gd")
const Upgrades = preload("res://src/battle/upgrades.gd")
const LevelUp = preload("res://tests/lib/levelup.gd")
const HZ := 60
const MAX_TICKS := 8400   # 140 s: past the longest time limit the stages had before KES-C-66 (125 s)
const TITLE_SEC := 4.0
const RESULT_SEC := 3.0
const STEP_SEC := 1.0
const RING_SEC := 0.4
const SHOWCASE_SEC := 10.0
const STRIP := Rect2(0, 1244, 720, 36)
const CAPTION_W := 556   # caption box right of the "非实体屏幕" mark
var failures := 0
var view
var flow
var fps := 30
var commit := "unknown"
var machine := "unknown"
var screen := "虚拟屏幕"
var version := ""
var sound := false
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
    Unlocks.all_open = true      # KES-C-80: every feature open, no intros (tests/c80_unlocks.gd checks the opening)
    var args := OS.get_cmdline_user_args()
    for k in range(0, args.size() - 1):
        match args[k]:
            "--fps": fps = int(args[k + 1])
            "--commit": commit = args[k + 1]
            "--machine": machine = args[k + 1]
            "--screen": screen = args[k + 1]
            "--version": version = args[k + 1]
    sound = args.has("--sound")
    if version == "":
        version = str(ProjectSettings.get_setting("application/config/version", ""))
    check(fps > 0 and HZ % fps == 0, "--fps divides %d (got %d)" % [HZ, fps])
    if failures:
        quit(1)
        return
    run.call_deferred()

func run():
    view = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
    view.save_dir = ""   # in-memory profile, never the player's save
    DirAccess.remove_absolute(SETTINGS)
    view.settings_path = SETTINGS   # KES-C-64: default switches (stick control), not the player's
    view.manual = true
    root.add_child(view)
    # KES-C-53 (KES-C-50 note): the game's hitstop, off for manual views, is on as in the game.
    view.hitstop_on = bool(view.impact.cfg.hitstop.on)
    flow = view.flow
    var layer := CanvasLayer.new()
    layer.layer = 100
    root.add_child(layer)
    overlay = Node2D.new()
    overlay.draw.connect(_draw_overlay)
    layer.add_child(overlay)
    check(flow.overlay == "home" and flow.home_model().go == "pine_01", "opens on home, 出战 offers 1-1")
    print("TOUR start fps=%d commit=%s machine=%s screen=%s movie=%s adapter=%s" % [fps, commit, machine, screen,
        Engine.get_write_movie_path(), RenderingServer.get_video_adapter_name()])
    await hold(TITLE_SEC)
    title = false
    # KES-C-48: home first, then 出战.
    caption = "据点：队伍、每人装备、金币和招募券"
    await hold(RESULT_SEC)
    # KES-C-53: the version shows on the 设置 panel (the home corner sits under the strip).
    check(await tap(rect(flow.ui.layout.home_settings)) == "settings" and flow.overlay == "settings", "home: 设置")
    caption = "设置：%s，没有帧率数字" % flow.version_line()
    await hold(RESULT_SEC)
    check(await tap(rect(flow.ui.layout.settings_buttons.back)) == "back" and flow.overlay == "home", "设置: back home")
    caption = "据点：出战开下一关 1-1"
    await hold(STEP_SEC)
    check(await tap(rect(flow.ui.layout.home_go)) == "go" and flow.sim.stage.id == "pine_01" and flow.overlay == "", "出战: 1-1")
    # 1-1: a new profile fields Bruno alone (KES-C-47).
    check(flow.sim.heroes.size() == 1, "1-1 with Bruno alone")
    caption = "1-1 轮盘：按住空白处出轮盘，往哪拖往哪走"
    var m1: Dictionary = await play()
    check(m1.stage == "pine_01" and m1.outcome == "victory", "1-1 won")
    caption = "1-1 结算：本局金币 +%d" % m1.gold
    await hold(RESULT_SEC)
    check(await tap(flow.result_buttons().next) == "next" and flow.sim.stage.id == "pine_02", "next: 1-2")
    caption = "1-2 击杀 %d：松手队伍停住，照样自动打" % int(flow.sim.goal_cfg.kills)
    var m2: Dictionary = await play()
    check(m2.stage == "pine_02" and m2.outcome == "victory", "1-2 won by Bruno alone")
    check(flow.result_model().slot_line != "", "the 1-2 result announces the second slot")
    caption = "1-2 首通：开第二个英雄位，佩妮加入"
    await hold(RESULT_SEC + 1.0)
    var lead: String = flow.roster.team.lead
    # KES-C-79: 回据点 (编队 has its red dot), a look at 选关, then 编队 on the new slot.
    check(await tap(flow.result_buttons().home) == "home" and flow.overlay == "home" and flow.home_model().team_dot, "回据点, 编队 lit")
    caption = "据点：底部五个页签，编队亮红点"
    await hold(STEP_SEC)
    check(await tap(rect(flow.ui.layout.home_chapter)) == "map" and flow.map_sel == "pine_03", "选关 opens on 1-3")
    caption = "选关：1-3 已开放，1-4、1-5 锁着"
    await hold(STEP_SEC)
    check(await tap(rect(flow.ui.layout.page_back)) == "back" and flow.overlay == "home", "返回: 据点")
    check(await tap(rect(flow.ui.layout.home_team)) == "team" and flow.overlay == "prepare" and flow.pick_slot == 1,
        "编队 opens the prepare screen on the new slot")
    caption = "编队：新开的左援位换上阿斯特拉"
    await hold(STEP_SEC)
    var left_slot = flow.roster.team.aids[0]
    var card: Array = flow.ui.layout.prepare_cards[flow.selectable().find("astra")]
    check(await tap(rect(card)) == "hero:astra", "Astra into the slot")
    check(flow.draft.aids[0] == "astra" and flow.draft.lead == lead, "draft: Astra in the new slot (was %s)" % left_slot)
    await hold(STEP_SEC)
    check(await tap(rect(flow.ui.layout.prepare_start)) == "start", "start")
    check(flow.roster.team.aids[0] == "astra" and flow.sim.stage.id == "pine_03" and flow.overlay == "" and flow.sim.heroes.size() == 2,
        "出战: 1-3 with the new team")
    log_steps.append("team %s,%s->%s" % [lead, left_slot, ",".join(flow.roster.team.aids.map(func(x): return str(x)))])
    # KES-C-40: 1-3 first without dodging (the squad is wiped out), then "重试" and dodge.
    caption = "1-3 先硬打不躲：预警圈填满就落下"
    var m3: Dictionary = await play(BossFinger.tank)
    check(m3.stage == "pine_03" and m3.outcome == "defeat" and m3.reason == "hp", "1-3 lost by standing still (wiped out)")
    caption = "全队倒下：倒地动画播完才出结算"
    await hold(RESULT_SEC)
    check(await tap(flow.result_buttons().retry) == "retry" and flow.sim.stage.id == "pine_03" and flow.overlay == "", "retry 1-3")
    caption = "1-3 重试：看倒计时走位，躲到岩石背后"
    var m4: Dictionary = await play()
    check(m4.stage == "pine_03" and m4.outcome == "victory", "1-3 won by dodging")
    check(m4.phases >= 3 and m4.death_show, "1-3 shows every boss phase and the death show")
    check(m4.boss_moves >= 1, "1-3 shows the boss walking its route (KES-C-51)")
    check(m4.fronts >= 1 and m4.rocks >= 1 and m4.cover_barrages >= 1,
        "1-3 shows the warning countdown, the cover rocks and a barrage with rocks standing (KES-C-65, KES-C-67)")
    caption = "1-3 结算：本局金币 +%d" % m4.gold
    await hold(RESULT_SEC + 1.0)
    check(await tap(flow.result_buttons().home) == "home" and flow.overlay == "home", "回据点")
    caption = "回据点：金币、招募券和装备已更新"
    await hold(RESULT_SEC)
    await showcase()
    print("TOUR steps ", " | ".join(log_steps))
    print("TOUR frames=%d seconds=%.2f" % [frames, float(frames) / fps])
    print("TOUR_RECORD failures=", failures)
    view.free()
    quit(1 if failures else 0)

# ---- frames ----

var _checked_caption := ""
func frame():
    # KES-C-53: every caption must fit the strip (a long one ran off its right end).
    if caption != _checked_caption:
        _checked_caption = caption
        var w: float = view.font.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x
        check(w <= CAPTION_W, "caption fits the strip (%.0f > %d px): %s" % [w, CAPTION_W, caption])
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

# Plays the current stage to its result at real speed (HZ / fps sim ticks per frame), steering
# with policy (sim -> ground goal or null). Notes the deepest boss phase and the death show.
# KES-C-45: each run's seed (level-up offers, loot) is pinned before its first tick, so the
# tour plays the same every time (a fresh run_id draws a new seed).
# KES-C-85 (as KES-C-82 k03b_autoplay, KES-C-84 c39_balance): the KES-C-67 cover rocks of a boss
# stage draw from a stream the sim seeds once at reset, from the run_id seed, before the pin;
# it is seeded again here with the sim's own formula, else the 1-3 rocks (and the boss fight
# with them) change from tour to tour.
const RUN_SEED := 3
func pin_seed():
    check(flow.sim.tick_count == 0 and flow.sim.covers.is_empty(), "%s: no tick and no cover rocks before the seed pin" % flow.sim.stage.id)
    flow.sim.opts["seed"] = RUN_SEED
    flow.sim._cover_rng.seed = hash("%d/%s/cover" % [RUN_SEED, str(flow.sim.stage.get("id", ""))])

func play(policy: Callable = ScreenPolicy.pick) -> Dictionary:
    if flow.sim.tick_count == 0:
        pin_seed()
    var n := 0
    var phase := -1
    var death_show := false
    var boss_moves := 0
    var walking := false
    var base_caption := caption
    # KES-C-87: frames with the floating stick drawn and with a countdown front drawn, the most
    # rocks standing at once, barrages cast while rocks stood; the caption names the rocks and
    # the barrage while they are on screen (the boss walk caption first).
    var stick0: int = view.stick_drawn
    var fronts := 0
    var rocks := 0
    var cover_barrages := 0
    var barrage_on := false
    var special := ""
    finger_down = false
    while flow.overlay != "result" and n < MAX_TICKS:
        if flow.overlay == "choice":
            lift_finger()
            await hold(STEP_SEC)
            await tap(rect(flow.ui.layout.choice_cards.regroup), 0.3)
            continue
        if flow.overlay == "levelup":
            # KES-C-32 panel, with a short look at it; KES-C-40 card choice: see showy_card().
            lift_finger()
            await hold(STEP_SEC)
            await tap(rect(flow.ui.layout.levelup_cards[showy_card()]), 0.3)
            continue
        if flow.sim.can_call_next_wave():
            await tap(rect(flow.ui.layout.next_wave), 0.0)
        var b = flow.sim.find_mob(flow.sim.boss_id) if not flow.sim.kit.is_empty() else null
        if b != null and b.has("phase"):
            phase = maxi(phase, int(b.phase))
        death_show = death_show or flow.sim.boss_dying()
        # KES-C-53: while the boss walks (hint, then the walk), the caption says so.
        var walk_now: bool = b != null and b.get("move") != null
        if walk_now and not walking:
            boss_moves += 1
        walking = walk_now
        var up: Array = flow.sim.covers_up()
        rocks = maxi(rocks, up.size())
        var barrage_now: bool = flow.sim.warnings().any(func(w): return w.shape == "field" and not w.get("covers", []).is_empty())
        if barrage_now and not barrage_on:
            cover_barrages += 1
        barrage_on = barrage_now
        var want := ""
        if walk_now:
            want = "首领走位：先画路线和落点，走时不出招"
        elif barrage_now:
            want = "全屏弹幕：躲进岩石背后的淡绿区域"
        elif flow.sim.covers.any(func(c): return c.state == "hint"):
            want = "首领关岩石：金圈提示后立起巨石"
        if want != special:
            if special == "":
                base_caption = caption
            caption = want if want != "" else base_caption
            special = want
        var goal = policy.call(flow.sim)
        if goal == null:
            lift_finger()
        elif not finger_down:
            # KES-C-64: thumb down on a blank spot, then the stick's knob toward the goal.
            if view.press(StickHand.BASE, 0) == "rally":
                finger_down = true
                drag(0, StickHand.knob_for(flow, goal))
        else:
            drag(0, StickHand.knob_for(flow, goal))
        view.tick(1.0 / HZ)
        n += 1
        if n % (HZ / fps) == 0:
            await frame()
            if view.warn_fronts > 0:
                fronts += 1
    lift_finger()
    if special != "":
        caption = base_caption
    check(flow.overlay == "result", "%s reaches a result within %d ticks" % [flow.sim.stage.id, MAX_TICKS])
    var m: Dictionary = flow.result_model()
    m["reason"] = str(flow.sim.end_reason)
    m["phases"] = phase + 1
    m["death_show"] = death_show
    m["boss_moves"] = boss_moves
    m["stick"] = view.stick_drawn - stick0
    m["fronts"] = fronts
    m["rocks"] = rocks
    m["cover_barrages"] = cover_barrages
    check(m.stick >= 1, "%s: the floating stick is drawn (KES-C-64)" % m.stage)
    print("TOUR_RUN stage=%s outcome=%s reason=%s time=%.2fs hp=%d/%d kills=%d/%d gold=%d phases=%d death_show=%s boss_moves=%d stick=%d fronts=%d rocks=%d cover_barrages=%d team=%s" % [
        m.stage, m.outcome, m.reason, m.time, m.hp, m.max_hp, m.kills, m.total, m.gold, m.phases,
        "yes" if death_show else "no", boss_moves, m.stick, fronts, rocks, cover_barrages, ",".join(flow.sim.heroes.map(func(h): return str(h.stats.id)))])   # KES-C-47: who fought (a slot may open after)
    log_steps.append("%s %s" % [m.stage, m.outcome])
    return m

# KES-C-40: level-up card for a busy screen: one that evolves, else the upgrade already
# highest, else the summon build (orbit, spirit, meteor, nova, chain, burn), else the first.
func showy_card() -> int:
    var offer: Array = flow.sim.up.get("offer", [])
    var n := mini(offer.size(), flow.ui.layout.levelup_cards.size())
    var best := -1
    var best_from := 0
    for i in range(n):
        var c: Dictionary = Upgrades.card(flow.sim, offer[i])
        if c.fallback:
            continue
        if c.evolve:
            return i
        if int(c.from) > best_from:
            best = i
            best_from = int(c.from)
    if best >= 0:
        return best
    return LevelUp.choose(offer.slice(0, n), LevelUp.BUILDS.summon)

# KES-C-40: a few seconds of 1-2 with every upgrade evolved and a full field (26 enemies with
# 12x HP, no level-ups, team HP topped up every tick), as tests/c37_shots.gd late_full. A test
# set-up, not a normal run; the caption says so.
func showcase():
    flow.new_run("pine_02")
    pin_seed()   # KES-C-85: the showcase repeats too (loot stream; pine_02 has no rocks)
    var s = flow.sim
    s.field.cap = 26
    s.field.initial = 26
    s.field.respawn_sec = 0.2
    for uid in s.bcfg.units:
        s.bcfg.units[uid].hp = float(s.bcfg.units[uid].hp) * 12.0
    s.goal_cfg.kills = 1000000
    s.up.xp = -1000000000
    for id in Upgrades.defs(s):
        Upgrades.grant(s, id, Upgrades.max_level(s))
    caption = "满场特效演示：全部强化已进化（测试布置）"
    finger_down = false
    var most := 0
    for n in range(roundi(SHOWCASE_SEC * HZ)):
        s.team_hp = s.max_hp
        var goal = ScreenPolicy.pick(s)
        if goal == null:
            lift_finger()
        elif not finger_down:
            if view.press(StickHand.BASE, 0) == "rally":
                finger_down = true
                drag(0, StickHand.knob_for(flow, goal))
        else:
            drag(0, StickHand.knob_for(flow, goal))
        view.tick(1.0 / HZ)
        if (n + 1) % (HZ / fps) == 0:
            await frame()
            most = maxi(most, int(view.fx_drawn))
    lift_finger()
    check(flow.overlay == "" and s.outcome == "", "showcase stays in the fight")
    check(Upgrades.owned(s).all(func(o): return o.evolved), "showcase: every upgrade evolved")
    print("TOUR_SHOWCASE stage=%s seconds=%.1f mobs=%d upgrades=%d fx_max=%d" % [s.stage.id, SHOWCASE_SEC, s.mobs.size(),
        Upgrades.owned(s).size(), most])
    log_steps.append("showcase")

func lift_finger():
    if finger_down:
        touch(0, false, finger_at)
        finger_down = false

# ---- overlay (recording marks, not game UI) ----

func _draw_overlay():
    var font: Font = view.font
    if title:
        overlay.draw_rect(Rect2(0, 0, 720, 1280), Color(0.03, 0.06, 0.1))
        var lines := [["红隼 %s 自动对局录屏" % version, 44, Color.WHITE], ["非实体屏幕", 64, Color("ffd166")],
            [screen, 28, Color.WHITE], [RenderingServer.get_video_adapter_name(), 22, Color("9fb4c8")],
            ["提交 " + commit, 26, Color.WHITE], ["录制机器 " + machine, 26, Color.WHITE],
            ["据点 → 1-1 → 1-2 开第二个英雄位 → 编队 → 1-3", 28, Color.WHITE],
            ["全屏轮盘操控、预警圈倒计时、首领关岩石", 26, Color.WHITE],
            ["1-3 先不躲技能全队倒下，再躲到岩石后打过三个阶段", 26, Color.WHITE],
            ["回据点，最后是满场特效演示（测试布置）", 26, Color.WHITE],
            ["合成触摸自动操作，" + ("游戏音效为录制混音" if sound else "无声音"), 26, Color("9fb4c8")]]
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
    overlay.draw_string(font, STRIP.position + Vector2(14, 26), "非实体屏幕", HORIZONTAL_ALIGNMENT_LEFT, -1, 22,
        Color("ffd166"))
    overlay.draw_string(font, STRIP.position + Vector2(150, 26), caption, HORIZONTAL_ALIGNMENT_RIGHT, CAPTION_W, 22)

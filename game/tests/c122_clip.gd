extends SceneTree
# engine-tests: skip KES-C-122 evidence clips of the hero arrival show (needs a display; tools/record_c122.py records them)
# KES-C-122 clips through scenes/battle.tscn (the game), one rendered frame at a time (Movie Maker),
# the show at its real speed, taps synthesised and drawn as rings:
#   --clip gift    test set-up (said on the title and in the strip): an in-memory profile with 1-1 won;
#                  据点 → 出战 1-2 → a few seconds of battle → the run is judged a victory at once (test
#                  set-up, the battle itself is not the subject) → the result and 佩妮's show over it,
#                  played out and held → a tap closes it → 回据点编队 → the one-time guide: 编队 →
#                  her slot → 出战.
#   --clip tavern  test set-up: an in-memory profile with 1-1 .. 1-4 won (佩妮, 尼克 given), 40 tickets,
#                  scripted rolls: 据点 → 酒馆 → 单抽 阿斯特拉 (UR, the full show) → her card → 稍后 →
#                  单抽 布鲁诺 (已拥有, the full duplicate show: 碎片 +20 and 升星) → 单抽 布鲁诺 again,
#                  tapped half way (skips to its end) → 十连 of duplicates (the summary, 已拥有) → 据点 →
#                  her guide: 编队 → the slot to replace → her card → 出战.
# Title card and bottom strip say "非实体屏幕"; the sound is not recorded.
#   godot --headless --path game --script res://tests/c122_clip.gd -- --clip gift   (flow check)
#   python3 tools/record_c122.py   (the mp4s)
const Unlocks = preload("res://src/meta/unlocks.gd")
const Showcase = preload("res://src/meta/showcase.gd")
const SETTINGS := "user://c122_clip_settings.cfg"
const HZ := 60
const STRIP := Rect2(0, 1244, 720, 36)
var failures := 0
var view
var flow
var fps := 30
var commit := "unknown"
var machine := "unknown"
var screen := "虚拟屏幕"
var clip := "gift"
var overlay: Node2D
var caption := ""
var title := true
var ring := Vector2(-1, -1)
var ring_left := 0
var frames := 0
var facts := {"show_frames": 0, "held_frames": 0, "guide_frames": 0, "cards": []}
var rc: Dictionary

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
            "--clip": clip = args[k + 1]
    check(fps > 0 and HZ % fps == 0, "--fps divides %d" % HZ)
    check(clip in ["gift", "tavern"], "--clip gift or tavern")
    run.call_deferred()

func run():
    rc = JSON.parse_string(FileAccess.get_file_as_string("res://data/recruit.json"))
    view = load("res://scenes/battle.tscn").instantiate()
    view.save_dir = ""
    DirAccess.remove_absolute(SETTINGS)
    view.settings_path = SETTINGS
    view.manual = true
    view.home_at_start = false
    root.add_child(view)
    view.transitions_on = true      # the game's screen transitions, as on a phone
    flow = view.flow
    var layer := CanvasLayer.new()
    layer.layer = 100
    root.add_child(layer)
    overlay = Node2D.new()
    overlay.draw.connect(_draw_overlay)
    layer.add_child(overlay)
    print("CLIP start fps=%d commit=%s machine=%s movie=%s adapter=%s clip=%s" % [fps, commit, machine,
        Engine.get_write_movie_path(), RenderingServer.get_video_adapter_name(), clip])
    win_now("pine_01")
    if clip == "tavern":
        for id in ["pine_02", "pine_03", "pine_04"]:
            win_now(id)
            if flow.show != null:
                flow.show.skip_all()
        flow.profile.wallet[str(flow.data.progression.recruit_tickets.ticket)] = 40
        flow.team_hint = -1
    flow.open_home()
    while flow.intro_id != "" or not flow.intro_model().is_empty():
        flow._intro_end()
    flow.save()
    await hold(3.5)
    title = false
    if clip == "gift":
        await gift()
    else:
        await tavern()
    print("CLIP_RUN clip=%s seconds=%.1f frames=%d show_frames=%d held_frames=%d guide_frames=%d cards=%s overlay=%s" % [
        clip, float(frames) / fps, frames, facts.show_frames, facts.held_frames, facts.guide_frames, ",".join(facts.cards), flow.overlay])
    check(facts.show_frames > 2 * fps and facts.guide_frames > fps, "the show and the guide were on screen")
    DirAccess.remove_absolute(SETTINGS)
    view.queue_free()
    await create_timer(0.1).timeout     # players released before the exit (as the c117 scripts)
    print("C122_CLIP failures=", failures)
    quit(1 if failures else 0)

func win_now(id: String):
    flow.new_run(id)
    flow.sim.tick_count = 1200
    flow.sim._finish("victory", "clear")
    flow.step()

func gift():
    caption = "测试设置：内存存档已通关 1-1；据点点出战进入 1-2"
    await hold(2.0)
    tap(flow.layout("home_go").get_center())
    check(flow.stage_id == "pine_02" and flow.overlay == "", "1-2 started")
    caption = "1-2（战斗本身不是本段内容）"
    await play(4.0)
    caption = "测试设置：直接判 1-2 胜利"
    flow.sim.tick_count = maxi(flow.sim.tick_count, 1200)
    flow.sim._finish("victory", "clear")
    view.tick(1.0 / HZ)
    check(flow.showing() and flow.show.current().hero == "penny", "佩妮's show over the result")
    caption = "首通 1-2 送佩妮（SSR）：蓄力、爆开、登场，名字、稀有度、职业"
    await show_out(flow.show, 2.0)
    tap(Vector2(360, 640))
    caption = "点一下关掉演出，结算页照常；主按钮“回据点编队”"
    await hold(2.5)
    tap(flow.result_buttons().main.get_center())
    caption = "新英雄编队引导（只出现一次）"
    await guide()

func tavern():
    caption = "测试设置：内存存档已通关 1-1～1-4，40 张招募券，抽卡结果按脚本"
    await hold(2.5)
    tap(flow.rect(flow.ui.layout.home_tabs.tavern))
    var t = flow.tavern
    check(flow.overlay == "tavern" and t.showcase_on(), "the formal tavern, the show on")
    await hold(1.5)
    t.source = scripted([0])
    caption = "单抽：第一次抽到阿斯特拉（UR，最隆重的一档：金门）"
    tap(t.layout("single"))
    await show_out(t.show, 2.0)
    tap(Vector2(360, 640))
    caption = "演出之后：替换主将 / 放入援军 / 稍后（这里点稍后）"
    await hold(2.5)
    tap(flow.rect(rc.layout.place.later))
    await hold(1.0)
    t.source = scripted([9999])
    caption = "单抽：布鲁诺已拥有，演出不同：已拥有章、碎片飞进碎片条"
    tap(t.layout("single"))
    await show_out(t.show, 2.0)
    tap(Vector2(360, 640))
    await hold(1.0)
    t.source = scripted([9999])
    caption = "再抽到布鲁诺：演出中点一下，直接到结尾"
    tap(t.layout("single"))
    await play_show(t.show, 0.5)
    tap(Vector2(360, 640))
    await hold(2.0)
    tap(Vector2(360, 640))
    await hold(1.0)
    t.source = scripted([9999, 9999, 9999, 9999, 9999, 9999, 9999, 9999, 9999, 5000], [0, 0, 0, 0, 0, 0, 0, 0, 0, 1])
    caption = "十连全是已拥有：没有登场演出，总览里每张标“已拥有”和碎片"
    tap(t.layout("multi"))
    await hold(3.5)
    tap(t.layout("ok"))
    await hold(0.8)
    tap(t.layout("back"))
    caption = "回到据点：阿斯特拉的编队引导（只出现一次）"
    await guide()

# Plays the show at real speed until it holds, then hold_sec more.
func show_out(sh, hold_sec: float):
    var n := 0
    while sh.active() and not sh.held and n < 20 * HZ:
        await step_view()
        n += 1
        if sh.model().get("entry", {}).get("hero", "") != "" and not facts.cards.has(str(sh.current().hero) + ":" + str(sh.current().kind)):
            facts.cards.append(str(sh.current().hero) + ":" + str(sh.current().kind))
    await hold(hold_sec)

func play_show(sh, sec: float):
    for i in range(roundi(sec * HZ)):
        if not sh.active() or sh.held:
            return
        await step_view()

# One real-time tick of the view; a frame every HZ / fps ticks.
var _tick := 0
func step_view():
    view.tick(1.0 / HZ)
    _tick += 1
    if _tick % (HZ / fps) == 0:
        await frame()

func play(sec: float):
    for i in range(roundi(sec * HZ)):
        await step_view()

# The guide's steps on home and the formation, each held a moment, then 出战.
func guide():
    var n := 0
    while flow.intro_model().size() > 0 and n < 8:
        await hold(2.2)
        var m: Dictionary = flow.intro_model()
        if m.is_empty():
            break
        tap(m.rect.get_center())
        n += 1
        if flow.overlay == "":
            break
    check(flow.overlay == "" and flow.intro_id == "", "the guide ended on 出战 (%s)" % flow.overlay)
    caption = "带上新英雄出战"
    await play(2.0)

func frame():
    overlay.queue_redraw()
    await process_frame
    frames += 1
    if flow.showing() or (flow.overlay == "tavern" and flow.tavern.show != null):
        facts.show_frames += 1
        var sh = flow.show if flow.showing() else flow.tavern.show
        if sh.held:
            facts.held_frames += 1
    if not flow.intro_model().is_empty():
        facts.guide_frames += 1
    if ring_left > 0:
        ring_left -= 1

func hold(sec: float):
    for k in range(roundi(sec * fps)):
        if flow.overlay == "" and flow.sim.outcome == "":
            for j in range(HZ / fps):
                view.tick(1.0 / HZ)
        else:
            view.tick(1.0 / fps)
        await frame()

func tap(r):
    var p: Vector2 = r.get_center() if r is Rect2 else r
    view.press(p, 1)
    ring = p
    ring_left = roundi(0.5 * fps)

func scripted(tier_rolls: Array, idx: Array = []) -> Callable:
    var st := {"t": 0, "h": 0}
    return func(mx: int) -> int:
        if mx == 9999:
            var r: int = tier_rolls[mini(st.t, tier_rolls.size() - 1)]
            st.t += 1
            return r
        var k: int = idx[st.h] if st.h < idx.size() else 0
        st.h += 1
        return mini(k, mx)

func _draw_overlay():
    var font: Font = view.font
    if title:
        overlay.draw_rect(Rect2(0, 0, 720, 1280), Color(0.03, 0.06, 0.1))
        var lines := [["红隼 · 获得新英雄的演出与引导", 34, Color.WHITE], ["KES-C-122", 30, Color("9fb4c8")], ["非实体屏幕", 64, Color("ffd166")],
            [screen, 28, Color.WHITE], [RenderingServer.get_video_adapter_name(), 22, Color("9fb4c8")],
            ["提交 " + commit, 26, Color.WHITE], ["录制机器 " + machine, 26, Color.WHITE],
            ["首通送英雄（1-2 佩妮）" if clip == "gift" else "酒馆抽到新英雄和已拥有英雄", 28, Color.WHITE],
            ["测试设置：内存存档，" + ("1-1 已通关，1-2 直接判胜" if clip == "gift" else "1-1～1-4 已通关，抽卡结果按脚本"), 24, Color.WHITE],
            ["合成触摸自动操作，录屏无声音", 24, Color("9fb4c8")]]
        var y := 330.0
        for i in range(lines.size()):
            var l: Array = lines[i]
            var k := fit_size(font, str(l[0]), int(l[1]), 680.0)
            check(font.get_string_size(str(l[0]), HORIZONTAL_ALIGNMENT_LEFT, -1, k).x <= 680.0, "title line fits the screen: " + str(l[0]))
            overlay.draw_string(font, Vector2(20, y), l[0], HORIZONTAL_ALIGNMENT_CENTER, 680, k, l[2])
            # Baseline to baseline: this line's descent and the next line's ascent, with a gap.
            var nxt: int = int(lines[i + 1][1]) if i + 1 < lines.size() else 0
            y += float(l[1]) * 0.35 + float(nxt) * 1.05 + 16.0
        return
    if ring_left > 0:
        overlay.draw_arc(ring, 34, 0, TAU, 32, Color(1, 1, 1, 0.8), 4)
    overlay.draw_rect(STRIP, Color(0, 0, 0, 0.6))
    overlay.draw_string(font, STRIP.position + Vector2(14, 26), "非实体屏幕", HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Color("ffd166"))
    overlay.draw_string(font, STRIP.position + Vector2(150, 26), caption, HORIZONTAL_ALIGNMENT_RIGHT, 556, fit_size(font, caption, 20, 556.0))

# The largest size up to `size` at which `s` fits in `width` px (title and strip lines never run off
# the screen: they shrink first).
static func fit_size(font: Font, s: String, size: int, width: float) -> int:
    var k := size
    while k > 10 and font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, k).x > width:
        k -= 1
    return k

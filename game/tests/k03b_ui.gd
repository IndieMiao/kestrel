extends SceneTree
# K03b headless tests for the 1-1 flow and view: HUD model, layout, pause / confirm /
# choice / result panels intercepting touches, device back and focus loss, finger lift
# toggle, next wave button, defeat hints, effect bookkeeping, telegraph hatching geometry
# and the drawing layer order (hatching above the engage circle). K03c: UI font pick skips
# system font files without readable outlines and falls back to the Godot default.
# K03d: the bundled Noto Sans SC subset comes first and by itself covers every character
# in game/data and game/src, so machines without a Chinese system font show no boxes.
#   godot --headless --path game --script res://tests/k03b_ui.gd
const Unlocks = preload("res://src/meta/unlocks.gd")
const BattleFlow = preload("res://src/ui/battle_flow.gd")
const NoSkills = preload("res://tests/lib/no_skills.gd")
const BattleFx = preload("res://src/ui/battle_fx.gd")
const Shapes = preload("res://src/ui/shapes.gd")
const RallyInput = preload("res://src/battle/rally_input.gd")
const Ground = preload("res://src/battle/ground.gd")
const UiFont = preload("res://src/ui/ui_font.gd")
const Finger = preload("res://tests/lib/scripted_finger.gd")
const Slots = preload("res://tests/lib/slots.gd")
const Content = preload("res://src/battle/battle_content.gd")
const WaveContent = preload("res://tests/lib/wave_content.gd")  # KES-C-30: old timed-wave stages for wave UI checks
const FIELD_PT := Vector2(360, 900)
var failures := 0

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

# KES-C-100: gear.json ships the new gear on; this test checks the old three-slot gear, workshop and
# first clear badges (still there behind the switch), so it runs with the switch off (Gear.test_off).
const GearSwitch = preload("res://src/meta/gear.gd")

func _initialize():
    GearSwitch.test_off = true
    Unlocks.all_open = true      # KES-C-80: every feature open, no intros (tests/c80_unlocks.gd checks the opening)
    run.call_deferred()

func run():
    test_hud_field()
    test_hud_initial()
    test_layout()
    test_pause_intercepts()
    test_back_and_focus()
    test_lift_toggle()
    test_choice_intercepts()
    test_confirm_quit()
    test_confirm_retry()
    test_defeat_hints()
    test_avatars()
    test_next_wave_button()
    test_fx()
    test_font()
    test_home_layout()
    test_home()
    test_home_from_result()
    await test_view_layers()
    await test_view_home()
    print("K03B_UI failures=", failures)
    quit(1 if failures else 0)

# ---- helpers ----

func center(a: Array) -> Vector2:
    return Vector2(a[0] + a[2] * 0.5, a[1] + a[3] * 0.5)

func steps(f, n: int):
    for i in range(n):
        f.step()

# Steps with no input (or the scripted finger) until cond(f) holds or max ticks pass; returns whether it held.
func until(f, cond: Callable, max_ticks := 6000, finger := false) -> bool:
    for i in range(max_ticks):
        if cond.call(f):
            return true
        if finger:
            Finger.active(f.sim)
        f.step()
    return cond.call(f)

# ---- tests ----

# KES-C-30 shipped 1-1: a field stage (45 s since KES-C-39), the HUD counts kills toward the goal and shows
# one segment per kill milestone; there is no "下一波" in field stages.
func test_hud_field():
    # KES-C-116: the field's HUD (kills toward the goal): 1-1 on 0.5.0's field (Content.field_stages,
    # the fallback battle.json keeps); the dungeon's 剩余 n: tests/c116_chapter.gd.
    var f = BattleFlow.new(Content.field_stages(Content.load_all()))
    var h: Dictionary = f.hud()
    check(f.sim.stage.id == "pine_01" and not f.sim.field.is_empty(), "1-1 is a field stage")
    check(h.wave_label == "0/30" and h.wave_icon == "icon_skull" and h.waves == ["pending", "pending", "pending"] and h.timer == "0:00", "field HUD at start (KES-C-66: timer counts up)")
    f.step()
    h = f.hud()
    check(h.waves[0] == "active" and f.sim.mobs.size() == int(f.sim.field.initial), "first milestone active, field filled")
    f.sim.mobs[0].hp = 0
    f.step()
    check(f.hud().wave_label == "1/30" and not f.hud().next_wave, "a kill counts, no next wave button")
    # KES-C-32: field stages show the run level and XP instead of a milestone choice.
    check(h.level_on and h.level == 1 and h.xp == 0 and h.xp_need == 2, "field HUD: Lv 1, XP 0/2")
    check(f.hud().xp == 1, "a goblin kill gives 1 XP")
    f.new_run("pine_03")
    f.step()
    check(f.hud().wave_label == "首领 100%", "1-3 HUD shows the boss HP")

func test_hud_initial():
    var f = BattleFlow.new(WaveContent.load_all())
    var h: Dictionary = f.hud()
    check(f.overlay == "" and f.sim.stage.id == "pine_01", "flow opens 1-1 without a menu")
    check(h.wave_label == "1/4" and h.wave_icon == "icon_wave" and h.waves == ["pending", "pending", "pending", "pending"], "wave progress at start")
    check(h.timer == "0:00" and h.hp == 365 and h.max_hp == 365 and h.shield == 0, "timer and team HP (KES-C-59: 160 + 100 + 95; KES-C-101 SSR +5%: 105, 100) at start")
    var av: Array = h.avatars
    check(av.map(func(a): return [a.hero, a.hp, a.max_hp, a.down]) == [["penny", 105, 105, false], ["bruno", 160, 160, false],
        ["nick", 100, 100, false]], "avatars carry each hero's own HP (KES-C-59)")
    check(h.avatars.map(func(a): return a.hero) == ["penny", "bruno", "nick"], "avatars: left, lead, right")
    # KES-C-101: no lead skill; each ring is that hero's first skill slot, ready at the start.
    check(h.avatars.all(func(a): return a.ready and a.progress == 1.0), "first skills ready at start")
    check(not h.next_wave, "no next wave button at start")
    f.step()
    h = f.hud()
    check(h.wave_label == "1/4" and h.waves[0] == "active", "first wave active after spawn")
    steps(f, 59)
    check(f.hud().timer == "0:01", "timer counts battle seconds up (KES-C-66)")

func test_layout():
    var ui := BattleFlow.load_ui()
    var screen := Rect2(0, 0, 720, 1280)
    var L: Dictionary = ui.layout
    var rects := {}
    for k in ["field", "top_bar", "pause", "next_wave", "waves", "hp", "timer", "panel", "result_panel", "result_main"]:
        rects[k] = BattleFlow.rect(L[k])
    for k in L.panel_buttons:
        rects["pb_" + k] = BattleFlow.rect(L.panel_buttons[k])
    for k in L.confirm_buttons:
        rects["cb_" + k] = BattleFlow.rect(L.confirm_buttons[k])
    for k in L.choice_cards:
        rects["cc_" + k] = BattleFlow.rect(L.choice_cards[k])
    for k in rects:
        check(screen.encloses(rects[k]), "%s inside the 720x1280 screen" % k)
    check(rects.top_bar.encloses(rects.pause) and rects.pause.size.x >= 96 and rects.pause.size.y >= 96, "pause button 96 px (48 dp) in the top bar")
    check(rects.next_wave.size.y >= 96, "next wave button 96 px tall")
    for k in ["pb_resume", "pb_control", "pb_lift", "pb_sfx", "pb_retry", "pb_quit", "cb_yes", "cb_no"]:
        check(rects.panel.encloses(rects[k]) and rects[k].size.y >= 96, "%s inside the panel, 96 px tall" % k)
    check(rects.result_panel.encloses(rects.result_main), "the main button inside the result panel")
    var pb := ["pb_resume", "pb_control", "pb_lift", "pb_sfx", "pb_retry", "pb_quit"]
    for i in range(pb.size()):
        for j in range(i + 1, pb.size()):
            check(not rects[pb[i]].intersects(rects[pb[j]]), "%s and %s do not overlap" % [pb[i], pb[j]])
    check(not rects.cb_yes.intersects(rects.cb_no) and not rects.cc_rush.intersects(rects.cc_regroup), "confirm and choice buttons apart")
    # KES-C-89: no bottom bar; the field runs from the top band to the screen bottom and the hero
    # chips sit in the band.
    check(rects.field.end.y == screen.end.y and rects.field.position.y == rects.top_bar.end.y, "the top band and the screen bottom frame the field")
    for x in L.hero_chips.x:
        check(rects.top_bar.encloses(Rect2(x, L.hero_chips.y, L.hero_chips.w, L.hero_chips.h)), "hero chip inside the top band")

func test_pause_intercepts():
    var f = BattleFlow.new(WaveContent.load_all())
    check(f.press(FIELD_PT, 0) == "rally" and f.input.pointer == 0, "first finger steers")
    var goal: Vector2 = f.sim.goal
    check(f.press(center(f.ui.layout.pause), 1) == "pause", "pause wins while a finger steers")
    check(f.overlay == "pause" and f.input.pointer == RallyInput.NONE and f.sim.paused, "pause drops the finger")
    var t: int = f.sim.tick_count
    check(f.advance(1.0).is_empty() and f.sim.tick_count == t, "paused: no ticks")
    check(f.press(Vector2(40, 600), 2) == "blocked" and f.input.pointer == RallyInput.NONE, "pause panel blocks field presses")
    f.move(0, Vector2(100, 400))
    f.release(0)
    check(f.sim.goal == goal or f.sim.goal == f.sim.center, "old finger cannot steer under the panel")
    check(f.press(center(f.ui.layout.panel_buttons.resume), 2) == "resume" and f.overlay == "" and not f.sim.paused, "resume")
    f.step()
    check(f.sim.tick_count == t + 1, "resumed ticks")
    check(f.input.pointer == RallyInput.NONE, "resume never restores the old finger")
    # The pause button toggles back too.
    f.press(center(f.ui.layout.pause), 1)
    check(f.press(center(f.ui.layout.pause), 1) == "resume" and f.overlay == "", "pause button resumes")

func test_back_and_focus():
    var f = BattleFlow.new(WaveContent.load_all())
    check(f.back() == "pause" and f.overlay == "pause", "back pauses")
    check(f.back() == "resume" and f.overlay == "", "back closes pause")
    f.press(FIELD_PT, 0)
    f.focus_lost()
    check(f.overlay == "pause" and f.input.pointer == RallyInput.NONE and f.sim.paused, "focus loss pauses and drops the finger")
    f.press(center(f.ui.layout.panel_buttons.quit), 1)
    check(f.overlay == "confirm" and f.confirm_action == "quit", "quit asks first")
    check(f.back() == "cancel" and f.overlay == "pause", "back from confirm returns to pause")
    f.overlay = "choice"
    check(f.back() == "none" and f.overlay == "choice", "back does not skip the wave choice")

func test_lift_toggle():
    var f = BattleFlow.new(WaveContent.load_all())
    # KES-C-64: the lift only applies to finger follow (the stick is the default control).
    f.control = RallyInput.FINGER
    f.input.set_control(f.control)
    check(f.lift_mode and f.input.lift_mode, "lift 96 by default")
    f.press(center(f.ui.layout.pause), 0)
    check(f.press(center(f.ui.layout.panel_buttons.lift), 0) == "lift" and not f.lift_mode and not f.input.lift_mode, "toggle to direct")
    f.press(center(f.ui.layout.panel_buttons.resume), 0)
    f.press(FIELD_PT, 0)
    check(is_equal_approx(Ground.to_screen(f.sim.cfg, f.sim.goal).y, FIELD_PT.y), "direct mode aims under the finger")
    f.release(0)
    f.retry()
    check(not f.input.lift_mode, "retry keeps the finger mode")
    f.set_lift_mode(true)
    f.press(FIELD_PT, 0)
    check(is_equal_approx(Ground.to_screen(f.sim.cfg, f.sim.goal).y, FIELD_PT.y - 96), "lift mode aims 96 px above")

func test_choice_intercepts():
    var f = BattleFlow.new(WaveContent.load_all())
    f.press(f.input.field.get_center(), 0)   # finger held when the panel appears
    check(until(f, func(x): return x.overlay == "choice"), "wave 2 clear opens the choice panel")
    check(f.sim.choice_pending and f.input.pointer == RallyInput.NONE, "choice panel drops the finger")
    var t: int = f.sim.tick_count
    check(f.press(FIELD_PT, 0) == "blocked" and f.input.pointer == RallyInput.NONE, "choice panel blocks field presses")
    check(f.press(center(f.ui.layout.pause), 0) == "blocked", "choice panel also covers the pause button")
    check(f.step().is_empty() and f.advance(0.5).is_empty() and f.sim.tick_count == t, "no ticks until a pick")
    var cm: Array = f.choice_model()
    check(cm[0].id == "rush" and cm[0].desc == "普攻间隔 ×0.85", "rush text from battle.json")
    check(cm[1].id == "regroup" and cm[1].desc == "回复 25% 生命\n+25 临时护盾", "regroup text from battle.json")
    check(f.press(center(f.ui.layout.choice_cards.rush), 0) == "choice:rush" and f.overlay == "", "pick rush on the panel")
    check(f.sim.attack_mult == 0.85 and f.sim.choice == "rush", "rush applied")
    f.step()
    check(f.sim.tick_count == t + 1, "battle continues after the pick")
    check(not until(f, func(x): return x.overlay == "choice", 600), "choice offered once")

func test_confirm_quit():
    var f = BattleFlow.new(WaveContent.load_all())
    check(until(f, func(x): return x.sim.waves[0].cleared), "wave 1 cleared standing still")
    var kept: int = f.kept_gold()
    check(kept == 6 * 2 + 15, "kept gold: 6 kills and wave 1")
    f.press(center(f.ui.layout.pause), 0)
    f.press(center(f.ui.layout.panel_buttons.quit), 0)
    check(f.overlay == "confirm" and f.confirm_action == "quit", "quit confirm")
    check(f.press(FIELD_PT, 0) == "blocked", "confirm blocks other presses")
    check(f.press(center(f.ui.layout.confirm_buttons.no), 0) == "cancel" and f.overlay == "pause" and f.sim.outcome == "", "cancel keeps the battle")
    f.press(center(f.ui.layout.panel_buttons.quit), 0)
    check(f.press(center(f.ui.layout.confirm_buttons.yes), 0) == "quit", "confirm quit")
    var r: Dictionary = f.result_model()
    check(f.overlay == "result" and r.outcome == "defeat" and r.reason == "quit" and r.title == "失败", "quit settles as defeat")
    # KES-C-101: a defeat gives each hero up to 30% of the stage XP by its progress.
    check(r.gold == kept and int(r.xp) <= 24 and r.first_clear_name == "" and r.win_gold == 0, "quit keeps kill and wave gold only")
    check(r.kill_gold == 12 and r.wave_gold == 15, "gold split")
    check(f.first_clear_open("pine_01"), "a defeat does not use up the first clear")
    check(f.press(Vector2(360, 860), 0) == "blocked" and f.step().is_empty(), "result blocks input and time")
    check(f.result_buttons().main_kind == "retry" and f.press(center(f.ui.layout.result_main), 0) == "retry" and f.overlay == "" and f.sim.tick_count == 0 and f.runs == 2, "retry from result")

func test_confirm_retry():
    var f = BattleFlow.new(WaveContent.load_all())
    steps(f, 120)
    f.press(center(f.ui.layout.pause), 0)
    f.press(center(f.ui.layout.panel_buttons.retry), 0)
    check(f.overlay == "confirm" and f.confirm_action == "retry", "retry asks first")
    check(f.press(center(f.ui.layout.confirm_buttons.yes), 0) == "retry", "confirm retry")
    check(f.overlay == "" and f.sim.tick_count == 0 and f.sim.team_hp == 365 and f.runs == 2 and not f.sim.paused, "fresh 1-1")
    check(f.team_damage_by_unit.is_empty() and f.result_model().is_empty(), "run stats reset")

func test_defeat_hints():
    var f = BattleFlow.new(WaveContent.load_all())
    NoSkills.off(f.sim)     # KES-C-101: no heals, so the low team falls
    f.sim.team_hp = 8
    check(until(f, func(x): return x.overlay == "result"), "low hp run ends")
    var r: Dictionary = f.result_model()
    check(r.outcome == "defeat" and r.reason == "hp" and r.reason_text == "全队倒下", "hp defeat")
    check(r.worst_unit != "" and r.worst_damage > 0 and r.hint == str(f.ui.hints[r.worst_unit]), "defeat names the worst source and a hint")
    check(r.worst_name == str(f.ui.unit_names[r.worst_unit]), "worst source display name")
    # KES-C-66: no time-out reason, so no time hint; a quit gives no hint either.
    var g = BattleFlow.new(WaveContent.load_all())
    g.step()
    g.quit()
    var r2: Dictionary = g.result_model()
    check(r2.reason == "quit" and r2.hint == "" and not g.ui.hints.has("time"), "no time defeat hint")

# KES-C-101: each ring shows its hero's first skill slot cooldown (Penny's bomb pips are gone).
func test_avatars():
    var f = BattleFlow.new(WaveContent.load_all())
    var nick := func(x):
        for h in x.sim.heroes:
            if h.stats.id == "nick":
                return h
        return {}
    check(until(f, func(x): return int(nick.call(x).casts) > 0, 1200), "Nick casts his first skill")
    var a: Array = f.avatars()
    check(not a[2].ready and a[2].progress >= 0.0 and a[2].progress < 1.0, "Nick's ring shows the cooldown")
    check(a.all(func(x): return x.pips_max == 0), "no hit pips")

func test_next_wave_button():
    var f = BattleFlow.new(WaveContent.load_all())
    var nw: Vector2 = center(f.ui.layout.next_wave)
    check(f.press(nw, 0) == "rally", "button area steers while the button is hidden")
    f.release(0)
    check(until(f, func(x): return x.hud().next_wave, 1200), "next wave button appears after a clear")
    var w = f.sim._next_wave()
    check(f.press(nw, 1) == "next_wave" and f.input.pointer == RallyInput.NONE, "next wave tap does not steer")
    f.step()
    check(w.spawned, "next wave starts on the next tick")

func test_fx():
    var f = BattleFlow.new(WaveContent.load_all())
    var fx = BattleFx.new(f.ui.fx, 60)
    f.sim.tick_count = 10
    var m: Dictionary = {"id": 7, "p": Vector2(300, 600)}
    f.sim.mobs = [m]
    fx.consume(f.sim, [])
    fx.consume(f.sim, [{"tick": 10, "type": "damage", "target": 7, "source_id": "bruno", "tag": "normal", "amount": 24,
        "impact": m.p, "coef": 1.0, "broke": false}])
    fx.consume(f.sim, [{"tick": 11, "type": "damage", "target": 7, "source_id": "nick", "tag": "spark", "amount": 18,
        "impact": m.p, "coef": 1.0, "broke": true}])
    var nums: Array = fx.items.filter(func(i): return i.kind == "number")
    check(nums.size() == 1 and nums[0].amount == 42, "hits within the merge window share one number")
    check(fx.items.any(func(i): return i.kind == "slash") and fx.items.any(func(i): return i.kind == "spark"), "melee slash and spark drawn")
    check(fx.items.any(func(i): return i.kind == "text" and i.text == "破甲"), "armor break marked")
    check(fx.flashing(7, 11) and not fx.flashing(7, 11 + 6), "hit flash lasts 0.1 s")
    f.sim.mobs = []
    fx.consume(f.sim, [{"tick": 12, "type": "kill", "target": 7}, {"tick": 12, "type": "team_damage", "damage": 7, "absorbed": 0},
        {"tick": 12, "type": "enemy_miss"}])
    check(fx.items.any(func(i): return i.kind == "coin" and i.pos == Vector2(300, 600)), "coin at the last known spot")
    check(fx.items.any(func(i): return i.kind == "team_hit" and i.text == "-7") and fx.team_hit_tick == 12, "team hit number")
    check(fx.items.any(func(i): return i.kind == "text" and i.text == "躲开"), "dodge mark")
    fx.prune(1000)
    check(fx.items.is_empty(), "effects expire")

# ---- K03c font pick ----

const FONT_DIR := "user://k03c_fonts"
const PINGFANG_UI := "/System/Library/PrivateFrameworks/FontServices.framework/Resources/Reserved/PingFangUI.ttc"

func sfnt_face(version: int, tags: Array, declared := -1) -> PackedByteArray:
    var b := StreamPeerBuffer.new()
    b.big_endian = true
    b.put_u32(version)
    b.put_u16(tags.size() if declared < 0 else declared)
    b.put_u16(0); b.put_u16(0); b.put_u16(0)
    for t in tags:
        b.put_data(str(t).to_ascii_buffer())
        b.put_u32(0); b.put_u32(0); b.put_u32(0)
    return b.data_array

func collection(faces: Array) -> PackedByteArray:
    var b := StreamPeerBuffer.new()
    b.big_endian = true
    b.put_u32(0x74746366)
    b.put_u32(0x00020000)
    b.put_u32(faces.size())
    var at := 12 + 4 * faces.size()
    for f in faces:
        b.put_u32(at)
        at += f.size()
    for f in faces:
        b.put_data(f)
    return b.data_array

func font_file(file: String, bytes: PackedByteArray) -> String:
    var path := FONT_DIR + "/" + file
    var fa := FileAccess.open(path, FileAccess.WRITE)
    fa.store_buffer(bytes)
    fa.close()
    return path

func test_font():
    DirAccess.make_dir_recursive_absolute(FONT_DIR)
    var glyf := sfnt_face(0x00010000, ["OS/2", "cmap", "glyf", "head", "loca"])
    var hvgl := sfnt_face(0x00010000, ["BASE", "GSUB", "OS/2", "cmap", "fvar", "head", "hvgl", "name"])
    var cases := {
        "glyf.ttf": [glyf, true],
        "cff.otf": [sfnt_face(0x4F54544F, ["CFF ", "OS/2", "cmap"]), true],
        "cff2.otf": [sfnt_face(0x4F54544F, ["CFF2", "OS/2", "cmap"]), true],
        "apple_true.ttf": [sfnt_face(0x74727565, ["cmap", "glyf"]), true],
        "hvgl.ttf": [hvgl, false],
        "glyf.ttc": [collection([glyf, glyf]), true],
        "mixed.ttc": [collection([glyf, hvgl]), false],
        "hvgl.ttc": [collection([hvgl, hvgl, hvgl]), false],
        "empty.ttc": [collection([]), false],
        "truncated.ttf": [sfnt_face(0x00010000, ["glyf"], 20), false],
        "no_tables.ttf": [sfnt_face(0x00010000, []), false],
        "garbage.ttf": ["hello, font!".to_ascii_buffer(), false],
        "short.ttf": [PackedByteArray([0, 1, 0, 0]), false],
        "web.woff": ["wOFF".to_ascii_buffer() + glyf, true],
    }
    for file in cases:
        var path := font_file(file, cases[file][0])
        check(UiFont.readable(path) == cases[file][1], "font readable check " + file)
    check(not UiFont.readable(FONT_DIR + "/missing.ttf"), "missing font file is not readable")
    if FileAccess.file_exists(PINGFANG_UI):
        check(not UiFont.readable(PINGFANG_UI), "macOS PingFangUI.ttc (hvgl outlines) is skipped")
    for file in cases:
        DirAccess.remove_absolute(FONT_DIR + "/" + file)
    DirAccess.remove_absolute(FONT_DIR)

    # Nothing usable -> Godot default font, still measures text.
    check(UiFont.pick([]) == "", "no candidates, no pick")
    var none: Font = UiFont.make([])
    check(none == ThemeDB.fallback_font, "no usable font falls back to the Godot default")
    check(none.get_string_size("暂停 3/4").x > 0, "default font measures text")

    # ui.json candidates: every name before the pick is missing or unreadable.
    var names: Array = BattleFlow.load_ui().font_names
    var picked := UiFont.pick(names)
    var font: Font = UiFont.make(names)
    if picked == "":
        check(font == ThemeDB.fallback_font, "no system font: default font")
    else:
        check(font is SystemFont and Array(font.font_names) == [picked], "SystemFont bound to the picked name only")
        check(UiFont.readable(OS.get_system_font_path(picked)), "picked font file is readable")
        for n in names.slice(0, names.find(picked)):
            var p := OS.get_system_font_path(n)
            check(p == "" or not UiFont.readable(p), "earlier candidate skipped for a reason: " + n)
        # With a Chinese system font, every character the UI can show is in that font itself
        # (no tofu, no system fallback). CI images without CJK fonts only log the gap.
        var ui := BattleFlow.load_ui()
        var cjk := "生".unicode_at(0)
        var missing := ""
        for group in [ui.text, ui.unit_names, ui.hints]:
            for k in group:
                for c in str(group[k]):
                    if c.strip_edges() != "" and not font.has_char(c.unicode_at(0)) and not missing.contains(c):
                        missing += c
        if font.has_char(cjk):
            check(missing == "", "picked font covers all ui.json text, missing: " + missing)
        else:
            print("K03C_FONT no Chinese glyphs in ", picked, "; ui.json text would use fallback or show boxes")
    check(font.get_string_size("第 1/4 波 · 生命 300/300").x > 0, "UI font measures Chinese text")
    print("K03C_FONT picked=", picked if picked != "" else "<godot default>", " path=", OS.get_system_font_path(picked) if picked != "" else "")
    test_bundled_font(names, picked)

# ---- K03d bundled font ----

# Every non-ASCII character in res://data/*.json and res://src/**/*.gd, plus printable ASCII.
func ui_chars() -> String:
    var seen := {}
    for c in range(0x20, 0x7F):
        seen[char(c)] = true
    var files: Array = []
    for f in DirAccess.get_files_at("res://data"):
        if f.ends_with(".json"):
            files.append("res://data/" + f)
    var dirs := ["res://src"]
    while not dirs.is_empty():
        var d: String = dirs.pop_back()
        for sub in DirAccess.get_directories_at(d):
            dirs.append(d + "/" + sub)
        for f in DirAccess.get_files_at(d):
            if f.ends_with(".gd"):
                files.append(d + "/" + f)
    for path in files:
        for c in FileAccess.get_file_as_string(path):
            if c.unicode_at(0) > 0x7E:
                seen[c] = true
    var out := ""
    for c in seen:
        out += c
    return out

func test_bundled_font(names: Array, picked: String):
    var ui := BattleFlow.load_ui()
    var file: String = ui.font_file
    var dir := file.get_base_dir()
    check(FileAccess.file_exists(file) and file.begins_with("res://assets/fonts/"), "bundled font in the repo: " + file)
    check(FileAccess.get_file_as_string(dir + "/OFL.txt").contains("SIL Open Font License"), "OFL license next to the font")
    check(FileAccess.get_file_as_string(file + ".import").contains("importer=\"keep\""), "font kept as a raw file for export")
    var own := UiFont.bundled(file)
    check(own != null and own.get_font_name().begins_with("Fusion Pixel"), "bundled font loads (KES-C-37: Fusion Pixel 12 px)")
    if own == null:
        return
    # Coverage by the bundled font alone (a fresh FontFile has no fallbacks), so the result
    # is the same on machines with or without a Chinese system font.
    var chars := ui_chars()
    var missing := ""
    for c in chars:
        if c.strip_edges() != "" and not own.has_char(c.unicode_at(0)):
            missing += c
    check(chars.length() > 300 and missing == "", "bundled font covers %d UI characters, missing: %s" % [chars.length(), missing])
    for c in "红隼暂停继续音效胜利失败破甲躲开":
        check(own.has_char(c.unicode_at(0)), "bundled font has " + c)
    check(own.get_string_size("第 1/4 波 · 生命 300/300", HORIZONTAL_ALIGNMENT_LEFT, -1, 24).x > 200, "bundled font measures Chinese text")
    # Bundled first; the system pick (if any) and the Godot default follow as fallbacks.
    var font: Font = UiFont.make(names, file)
    check(font is FontFile and font.get_font_name() == own.get_font_name(), "UI font is the bundled one")
    var fb: Array = font.fallbacks
    check(not fb.is_empty() and fb[-1] == ThemeDB.fallback_font, "Godot default font is the last fallback")
    if picked != "":
        check(fb.size() == 2 and fb[0] is SystemFont and Array(fb[0].font_names) == [picked], "system pick is the first fallback")
    else:
        check(fb.size() == 1, "no system pick: only the Godot default behind the bundled font")
    # Missing bundled file -> the K03c system pick, unchanged.
    check(UiFont.bundled("res://assets/fonts/missing.ttf") == null and UiFont.bundled("") == null, "missing bundled font -> null")
    var sys: Font = UiFont.make(names, "res://assets/fonts/missing.ttf")
    check((sys is SystemFont and Array(sys.font_names) == [picked]) if picked != "" else sys == ThemeDB.fallback_font,
        "missing bundled font falls back to the system pick")
    # KES-C-37: the pixel font draws hard-edged; the Noto subset is its first fallback (for any
    # character it lacks), then the system pick and the Godot default.
    var noto := UiFont.bundled(str(ui.font_fallback_file))
    check(noto != null and noto.get_font_name().begins_with("Noto Sans SC"), "Noto subset loads as the fallback")
    var px: Font = UiFont.make(names, file, str(ui.font_fallback_file), true)
    check(px is FontFile and px.antialiasing == TextServer.FONT_ANTIALIASING_NONE and px.hinting == TextServer.HINTING_NONE
        and px.subpixel_positioning == TextServer.SUBPIXEL_POSITIONING_DISABLED, "pixel font: no anti-aliasing, hinting or subpixel offsets")
    check(not px.fallbacks.is_empty() and px.fallbacks[0] is FontFile and px.fallbacks[0].get_font_name().begins_with("Noto Sans SC")
        and px.fallbacks[-1] == ThemeDB.fallback_font, "Noto first, Godot default last behind the pixel font")
    check(UiFont.px_size(22, 12) == 24 and UiFont.px_size(30, 12) == 36 and UiFont.px_size(28, 12) == 24
        and UiFont.px_size(44, 12) == 48 and UiFont.px_size(18, 12) == 24 and UiFont.px_size(12, 12) == 12
        and UiFont.px_size(26, 0) == 26, "text sizes snap to whole multiples of the 12 px grid")
    print("K03D_FONT bundled=", own.get_font_name(), " file=", file, " covers=", chars.length(), " fallback=", picked if picked != "" else "<godot default>")

func test_view_layers():
    DirAccess.remove_absolute("user://k03b_settings.cfg")
    var view = load("res://scenes/battle.tscn").instantiate()
    view.save_dir = ""   # K06a: in-memory profile, never the player's save
    view.manual = true
    view.home_at_start = false   # KES-C-48: straight into 1-1 (test_view_home covers home)
    view.settings_path = "user://k03b_settings.cfg"
    root.add_child(view)
    var f = view.flow
    check(view.font is FontFile and view.font.get_font_name().begins_with("Fusion Pixel") and view.font_grid == 12
        and view.font.fallbacks[0].get_font_name().begins_with("Noto Sans SC"), "battle scene draws with the bundled pixel font, Noto behind it")
    Slots.open_all(f)   # KES-C-47: the full team, as before slot unlocks (a new profile has Bruno alone)
    # KES-C-30: enemies stay put, so the scripted finger walks the squad into them.
    check(until(f, func(x): return x.sim.warnings().any(func(w): return w.shape != "spawn"), 900, true), "an enemy telegraph is up")
    await process_frame
    await process_frame
    var order: Array = view.layer_log
    check(view.draw_count > 0 and order.size() == view.layers().size(), "view drew every layer")
    var at := func(l): return order.find(l)
    check(at.call("rally_circle") < at.call("danger_fill"), "red warning fill above the engage circle")
    check(at.call("danger_fill") < at.call("units") and at.call("units") < at.call("warn_outline"), "outline above units")
    check(not order.has("warn_stripes"), "KES-C-65: no red hatching layer")
    check(at.call("numbers") < at.call("hud") and at.call("hud") < at.call("overlay"), "HUD and panels on top")
    # Every overlay draws without script errors.
    for step in ["pause", "lift", "sfx", "confirm", "cancel", "quit_confirm", "result"]:
        match step:
            "pause": view.press(center(f.ui.layout.pause), 1)
            "lift": view.press(center(f.ui.layout.panel_buttons.lift), 1)
            "sfx": view.press(center(f.ui.layout.panel_buttons.sfx), 1)
            "confirm": view.press(center(f.ui.layout.panel_buttons.retry), 1)
            "cancel": view.press(center(f.ui.layout.confirm_buttons.no), 1)
            "quit_confirm": view.press(center(f.ui.layout.panel_buttons.quit), 1)
            "result": view.press(center(f.ui.layout.confirm_buttons.yes), 1)
        var n: int = view.draw_count
        await process_frame
        check(view.draw_count > n, "frame drawn after " + step)
    check(f.overlay == "result" and not f.sfx_on, "panels walked to the result")
    view.free()
    DirAccess.remove_absolute("user://k03b_settings.cfg")

# ---- KES-C-48 home; KES-C-79 据点 with the tab bar ----

func test_home_layout():
    var L: Dictionary = BattleFlow.load_ui().layout
    var screen := Rect2(0, 0, 720, 1280)
    var taps: Array = []
    for k in ["home_go", "home_level", "home_settings", "home_chapter", "home_team"]:
        taps.append(BattleFlow.rect(L[k]))
    for k in L.home_heroes:
        taps.append(BattleFlow.rect(L.home_heroes[k]))
    for k in L.home_tabs:
        taps.append(BattleFlow.rect(L.home_tabs[k]))
    for i in range(taps.size()):
        check(screen.encloses(taps[i]) and taps[i].size.x >= 96 and taps[i].size.y >= 96, "home target %s inside, 48 dp" % taps[i])
        for j in range(i + 1, taps.size()):
            check(not taps[i].intersects(taps[j]), "home targets apart: %s %s" % [taps[i], taps[j]])
    var panel := BattleFlow.rect(L.settings_panel)    # KES-C-103: 设置 has its own taller panel (集合按钮 side)
    var sb: Array = L.settings_buttons.values().map(func(a): return BattleFlow.rect(a))
    for i in range(sb.size()):
        check(panel.encloses(sb[i]) and sb[i].size.y >= 96, "settings button inside the panel, 96 px tall")
        for j in range(i + 1, sb.size()):
            check(not sb[i].intersects(sb[j]), "settings buttons apart")
    var rp := BattleFlow.rect(L.result_panel)
    for r in [BattleFlow.rect(L.result_main)] + L.result_sub.values().map(func(a): return BattleFlow.rect(a)):
        check(rp.encloses(r) and r.size.x >= 96 and r.size.y >= 96, "result button inside the result panel: %s" % r)

# Home on a new profile: what it shows, nothing moves under it, every entry opens its page and
# 返回 / device back come home (one layer up), 出战 starts the first stage.
func test_home():
    var cfg := "user://k03b_home.cfg"
    DirAccess.remove_absolute(cfg)
    var f = BattleFlow.new({}, {}, cfg)
    var L: Dictionary = f.ui.layout
    check(f.open_home() and f.overlay == "home", "home opens before the first battle")
    var m: Dictionary = f.home_model()
    check(m.team.map(func(h): return h.key) == ["left", "lead", "right"], "team in battle order")
    var lead: Dictionary = m.team[1]
    # KES-C-101: no lead skill, so the first card is no longer crowned; it names its skill slots.
    check(lead.hero == f.roster.team.lead and lead.name == f.hero_names[lead.hero] and lead.tier != "" and lead.skill != "" and not lead.lead,
        "first slot with name, tier and skills")
    check(m.team.all(func(h): return h.hero == "" or f.hero_names.has(h.hero)), "aids from the saved team")
    # KES-C-60 / 79: each fielded hero's own three slots on its card, empty on a new profile.
    check(lead.slots.map(func(x): return x.slot) == f.data.progression.slots and lead.slots.all(func(x): return x.gear == ""),
        "each hero's three gear slots, empty on a new profile")
    check(lead.level == 1 and not m.level_on and m.coins == f.coins() and m.tickets == f.tickets() and m.scrap == f.scrap(),
        "Bruno's own level 1 (no expedition level), coins, tickets and scrap")
    check(m.go == "pine_01" and m.go_label.begins_with("1-1"), "出战 offers 1-1 on a new profile")
    check(m.tabs.map(func(t): return t.key) == ["hero", "talent", "home", "tavern", "codex"]
        and m.tabs.map(func(t): return t.label) == ["英雄", "天赋", "据点", "酒馆", "图鉴"], "the five tabs, icon and name each")
    check(m.tabs.filter(func(t): return t.current).map(func(t): return t.key) == ["home"], "据点 is the current tab")
    check(f.advance(1.0).is_empty() and f.sim.tick_count == 0, "no battle time passes at home")
    check(f.press(Vector2(360, 1000), 0) == "blocked" and f.input.pointer == RallyInput.NONE, "home swallows presses between buttons")
    # Every L1 page and its way back home: the header's 返回 and device back.
    var walks := [[center(L.home_chapter), "map"], [center(L.home_team), "prepare"], [center(L.home_tabs.hero), "hero"],
        [center(L.home_tabs.talent), "tree"], [center(L.home_tabs.codex), "codex"], [center(L.home_heroes.lead), "hero"]]
    for w in walks:
        check(f.press(w[0], 0) != "blocked" and f.overlay == w[1], "%s opens %s" % [w[0], w[1]])
        check(f.press(center(L.page_back), 0) == "back" and f.overlay == "home", "返回 on %s returns home" % w[1])
        f.press(w[0], 0)
        check(f.back() == "back" and f.overlay == "home", "device back from %s returns home" % w[1])
    check(f.press(center(L.home_tabs.home), 0) == "home" and f.overlay == "home", "据点 tab stays home")
    check(f.press(center(L.home_tabs.tavern), 0) == "tavern" and f.overlay == "tavern" and f.tavern == f.formal_tavern, "酒馆 opens the formal tavern")
    check(f.press(f.tavern.layout("back").get_center(), 0) == "tavern:close" and f.overlay == "home", "tavern 返回 closes to home")
    f.press(center(L.home_tabs.tavern), 0)
    check(f.back() == "back" and f.overlay == "home", "device back from the tavern returns home")
    check(f.press(center(L.home_heroes.lead), 0) == "hero" and f.overlay == "hero" and f.hero_sel == f.roster.team.lead,
        "the lead's card opens its hero page")
    # The workshop is the hero page's L2: back returns to the hero page, then home.
    check(f.press(center(L.hero_ws), 0) == "workshop" and f.overlay == "workshop", "工坊 from the hero page")
    check(f.press(center(L.page_back), 0) == "back" and f.overlay == "hero", "workshop 返回 returns to the hero page")
    f.open_workshop()
    check(f.back() == "back" and f.overlay == "hero" and f.back() == "back" and f.overlay == "home", "device back: workshop, hero page, home")
    # KES-C-101: no expedition level badge (each hero has its own level).
    check(f.press(center(L.home_level), 0) == "blocked" and f.overlay == "home", "no level popup")
    # 设置: the three switches, saved, and 关闭.
    check(f.press(center(L.home_settings), 0) == "settings" and f.overlay == "settings", "设置 opens")
    var sb: Dictionary = L.settings_buttons
    check(f.press(center(sb.sfx), 0) == "sfx" and not f.sfx_on, "sound switch")
    check(f.press(center(sb.fx), 0) == "fx" and f.low_fx, "effects switch")
    check(f.press(center(sb.lift), 0) == "lift" and not f.lift_mode, "finger switch")
    check(f.press(Vector2(40, 40), 0) == "blocked", "settings swallows other presses")
    var g = BattleFlow.new({}, {}, cfg)
    check(not g.sfx_on and g.low_fx, "settings switches saved")
    check(f.press(center(sb.back), 0) == "back" and f.overlay == "home", "settings 关闭 to home")
    f.press(center(L.home_settings), 0)
    check(f.back() == "back" and f.overlay == "home", "device back from settings")
    check(f.back() == "none" and f.overlay == "home", "device back on home stays")
    # 出战.
    check(f.press(center(L.home_go), 0) == "go" and f.overlay == "" and f.sim.stage.id == "pine_01" and f.runs == 2, "出战 starts 1-1")
    f.step()
    check(not f.open_home() and f.overlay == "", "home never opens over a running battle")
    DirAccess.remove_absolute(cfg)

func win(f):
    f.sim.tick_count = 3000
    f.sim._finish("victory", "clear")
    f.step()

# KES-C-79 result buttons: a victory with a later stage has 下一关 as its main button with 重试
# and 回据点 under it; a defeat has 重试 as its main button and 回据点. Device back on a result
# goes home. After a win 出战 moves on; the map picks a stage and 出战 starts it.
func test_home_from_result():
    var f = BattleFlow.new()
    var L: Dictionary = f.ui.layout
    win(f)
    check(f.overlay == "result" and f.result_model().outcome == "victory", "1-1 won")
    var b: Dictionary = f.result_buttons()
    check(b.main_kind == "next" and b.has("retry") and b.home == BattleFlow.rect(L.result_sub.right), "victory: 下一关, 重试, 回据点")
    check(f.press(b.home.get_center(), 0) == "home" and f.overlay == "home", "回据点 on a victory")
    check(f.home_model().go == "pine_02", "after a 1-1 win 出战 offers 1-2")
    f.press(center(L.home_team), 0)
    check(f.press(center(L.prepare_start), 0) == "start" and f.sim.stage.id == "pine_02" and f.overlay == "", "编队 from home starts 出战's stage")
    f.pause()
    f.quit()
    check(f.overlay == "result" and f.result_model().outcome == "defeat", "1-2 left: defeat result")
    b = f.result_buttons()
    check(b.main_kind == "retry" and b.retry == b.main and not b.has("next") and b.home == BattleFlow.rect(L.result_sub.mid), "defeat: 重试 is the main button, 回据点")
    check(f.back() == "home" and f.overlay == "home", "device back on a result goes home")
    check(f.home_model().go == "pine_02", "1-2 still offered after the defeat")
    f.press(center(L.home_chapter), 0)
    check(f.overlay == "map" and f.map_sel == "pine_02", "the map opens on 出战's stage")
    var nodes: Array = f.map_model()
    check(f.press(nodes[nodes.size() - 1].rect.get_center(), 0) == "locked" and f.map_sel == "pine_02", "a locked stage cannot be picked")
    check(f.press(nodes[0].rect.get_center(), 0) == "select:pine_01" and f.overlay == "map" and f.map_sel == "pine_01", "a tap picks a stage")
    check(f.map_page().go.ends_with("1-1"), "出战 names the picked stage")
    check(f.press(center(L.map_go), 0) == "stage:pine_01" and f.overlay == "" and f.sim.stage.id == "pine_01", "出战 starts the picked stage")
    f.sim.team_hp = 0
    check(until(f, func(x): return x.overlay == "result", 600), "wiped out: result after the fall (KES-C-52)")
    check(f.result_model().outcome == "defeat" and f.press(f.result_buttons().home.get_center(), 0) == "home", "回据点 on a defeat")

# The game opens on home: drawn with every layer, 设置 drawn over it, 出战 starts the battle;
# the home theme at home and the battle track in the battle.
func test_view_home():
    DirAccess.remove_absolute("user://k03b_home_view.cfg")
    var view = load("res://scenes/battle.tscn").instantiate()
    view.save_dir = ""
    view.manual = true
    view.settings_path = "user://k03b_home_view.cfg"
    root.add_child(view)
    var f = view.flow
    check(f.overlay == "home" and f.sim.tick_count == 0, "the game opens on home")
    view.tick(1.0 / 60)
    check(f.sim.tick_count == 0 and view.music_scene == "home" and view.music_wanted, "home: no battle time, home theme (KES-C-49)")
    await process_frame
    check(view.layer_log.size() == view.layers().size(), "home drawn")
    var L: Dictionary = f.ui.layout
    var walk := [center(L.home_settings), center(L.settings_buttons.back), center(L.home_chapter), center(L.page_back),
        center(L.home_tabs.hero), center(L.page_back), center(L.home_tabs.talent), center(L.page_back),
        center(L.home_tabs.codex), center(L.page_back)]
    for p in walk:
        view.press(p, 1)
        var n: int = view.draw_count
        await process_frame
        check(view.draw_count > n, "frame drawn after a press at %s (%s)" % [p, f.overlay])
    check(f.overlay == "home", "back on home")
    check(view.press(center(f.ui.layout.home_go), 1) == "go" and f.overlay == "", "出战")
    view.tick(1.0 / 60)
    check(f.sim.tick_count > 0 and view.music_scene == "stage_" + f.theme, "battle runs with its theme's stage track (KES-C-49, KES-C-120: %s)" % view.music_scene)
    f.pause()
    f.quit()
    view.tick(1.0 / 60)
    var n: int = view.draw_count
    await process_frame
    check(f.overlay == "result" and view.draw_count > n, "result drawn with 回据点")
    check(view.press(f.result_buttons().home.get_center(), 1) == "home" and f.overlay == "home", "回据点")
    view.free()
    DirAccess.remove_absolute("user://k03b_home_view.cfg")

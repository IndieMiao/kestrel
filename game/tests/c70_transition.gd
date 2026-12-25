extends SceneTree
# KES-C-70 pixel screen transitions, headless.
#   "$GODOT_BIN" --headless --path game --script res://tests/c70_transition.gd
# 1. The module (src/ui/pixel_transition.gd): phases, coverage, blocks on the art pixel grid
#    covering the whole screen at full coverage, one pattern per kind, low effects mode
#    (shorter, or off with low_fx_scale 0), a restart over a reveal picks up where it was.
# 2. Which change of screen gets which kind (PixelTransition.pick).
# 3. The real view (scenes/battle.tscn) with transitions on: 出战 from home, a stage from the
#    map, 重试 on a result, a battle ending on its result, 回主页 and device back on a result;
#    menus opening and closing stay cuts; presses are dropped and the battle clock holds
#    while the blocks cover; the view is not redrawn while it is frozen; low effects mode.
const Unlocks = preload("res://src/meta/unlocks.gd")
const PT = preload("res://src/ui/pixel_transition.gd")
const Finger = preload("res://tests/lib/scripted_finger.gd")
const LevelUp = preload("res://tests/lib/levelup.gd")
const HZ := 60.0
var failures := 0
var checks := 0
var view
var f

func _initialize():
    Unlocks.all_open = true      # KES-C-80: every feature open, no intros (tests/c80_unlocks.gd checks the opening)
    run.call_deferred()

func check(ok: bool, what: String):
    checks += 1
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func palette() -> Array:
    # art/pixelart.json sits next to the Godot project (not in it, not in the export).
    var path := ProjectSettings.globalize_path("res://").path_join("../art/pixelart.json").simplify_path()
    var p: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else {}
    var out: Array = []
    for c in p.get("palette", {}).get("colors", []):
        out.append(Color(str(c)))
    return out

# Steps one transition to its end; returns {cover, hold, reveal (seconds), mono (coverage
# rises in cover and falls in reveal), blocking (seconds)}.
func run_out(tr) -> Dictionary:
    var r := {"cover": 0.0, "hold": 0.0, "reveal": 0.0, "mono": true, "blocking": 0.0, "steps": 0}
    var last := -1.0
    var last_phase := ""
    while tr.active() and r.steps < 600:
        var ph: String = tr.phase()
        var c: float = tr.coverage()
        if ph == last_phase and ((ph == "cover" and c < last) or (ph == "reveal" and c > last) or (ph == "hold" and c != 1.0)):
            r.mono = false
        r[ph] += 1.0 / HZ
        if tr.blocking():
            r.blocking += 1.0 / HZ
        last = c
        last_phase = ph
        tr.update(1.0 / HZ)
        r.steps += 1
    return r

func covered_set(tr) -> Dictionary:
    var s := {}
    for c in tr.cells():
        s[c.rect.get_center().snapped(Vector2(48, 48))] = true
    return s

func unit(cfg: Dictionary):
    var pal := palette()
    check(pal.size() == 32, "kestrel32 palette read (%d)" % pal.size())
    var cell := float(cfg.cell)
    var cols := ceili(720.0 / cell)
    var rows := ceili(1280.0 / cell)
    var patterns := {}
    for k in PT.KINDS:
        check(cfg.kinds.has(k), k + " configured")
        patterns[str(cfg.kinds[k].pattern)] = k
        var tr = PT.new(cfg, 3)
        check(not tr.active() and tr.cells().is_empty() and not tr.blocking() and not tr.frozen(), k + ": idle draws nothing, blocks nothing")
        check(tr.start(k, false), k + " starts")
        check(tr.phase() == "cover" and tr.frozen() and tr.blocking() and tr.cells().is_empty(), k + ": starts in cover at coverage 0, nothing drawn yet")
        var kc: Dictionary = cfg.kinds[k]
        var want := float(kc.cover_sec) + float(kc.hold_sec) + float(kc.reveal_sec)
        check(is_equal_approx(tr.total_sec(), want), k + " total = cover + hold + reveal")
        check(tr.total_sec() <= 0.5 and float(kc.cover_sec) + float(kc.hold_sec) <= 0.3, k + " is short: %.2f s, presses dropped %.2f s" % [tr.total_sec(), float(kc.cover_sec) + float(kc.hold_sec)])
        # Mid cover: some blocks growing in the edge colour, on whole art pixels.
        tr.update(float(kc.cover_sec) * 0.5)
        var mid: Array = tr.cells()
        var grown := 0
        var growing := 0
        var on_grid := true
        var in_pal := true
        for c in mid:
            var r: Rect2 = c.rect
            if is_equal_approx(r.size.x, cell):
                grown += 1
            else:
                growing += 1
            on_grid = on_grid and is_equal_approx(fmod(r.size.x, 3.0), 0.0) and r.size.x == r.size.y and r.size.x >= 3.0
            in_pal = in_pal and pal.any(func(p): return p.is_equal_approx(c.color))
        check(growing > 0 and mid.size() < cols * rows, k + ": half way through cover some blocks are growing (%d growing, %d full of %d)" % [growing, grown, cols * rows])
        check(on_grid, k + ": block sizes are whole art pixels, square")
        check(in_pal, k + ": block colours are kestrel32")
        # Full coverage: every block full size, the whole 720x1280 covered.
        tr.t = float(kc.cover_sec) + float(kc.hold_sec) * 0.5
        check(tr.phase() == "hold" and tr.coverage() == 1.0 and tr.blocking() and not tr.frozen(), k + ": hold is fully covered, the new screen draws under it")
        var full: Array = tr.cells()
        var area := 0.0
        var all_ink := true
        for c in full:
            area += c.rect.get_area()
            all_ink = all_ink and c.color.is_equal_approx(Color(str(cfg.ink)))
        check(full.size() == cols * rows and area >= 720.0 * 1280.0 and all_ink, k + ": at full coverage %d ink blocks cover the screen" % full.size())
        var again: Array = tr.cells()
        check(str(again) == str(full), k + ": the same moment draws the same blocks")
        tr.t = float(kc.cover_sec) + float(kc.hold_sec) + 0.0001
        check(tr.phase() == "reveal" and not tr.blocking() and not tr.frozen(), k + ": presses and the battle go on through the reveal")
        # Whole run: monotonic, the phase lengths from the config.
        tr.stop()
        tr.start(k, false)
        var r := run_out(tr)
        check(r.mono, k + ": coverage rises in cover, stays full in hold, falls in reveal")
        check(absf(r.cover - float(kc.cover_sec)) < 1.5 / HZ and absf(r.reveal - float(kc.reveal_sec)) < 1.5 / HZ, k + ": phases last as configured (cover %.3f reveal %.3f)" % [r.cover, r.reveal])
        check(not tr.active() and tr.cells().is_empty(), k + ": over, nothing drawn")
        # Low effects mode: every phase times low_fx_scale.
        check(tr.start(k, true) and is_equal_approx(tr.total_sec(), want * float(cfg.low_fx_scale)) and tr.total_sec() < want, k + ": low effects mode %.2f s (normal %.2f s)" % [tr.total_sec(), want])
        tr.stop()
    check(patterns.size() == PT.KINDS.size(), "each kind has its own pattern")
    # Different kinds cover different blocks first.
    var firsts := {}
    for k in PT.KINDS:
        var tr = PT.new(cfg, 3)
        tr.start(k, false)
        tr.t = tr.cover_sec * 0.35
        firsts[str(covered_set(tr).keys())] = k
    check(firsts.size() == PT.KINDS.size(), "the four kinds look different a third of the way in")
    # The diamond starts in the middle, the stairs top left, the rain at the top.
    var d = PT.new(cfg, 3)
    check(d.threshold("diamond", cols / 2, rows / 2, cols, rows) < d.threshold("diamond", 0, 0, cols, rows), "diamond grows from the centre")
    check(d.threshold("stairs", 0, 0, cols, rows) < d.threshold("stairs", cols - 1, rows - 1, cols, rows), "stairs from the top left")
    check(d.threshold("rain", 3, 0, cols, rows) < d.threshold("rain", 3, rows - 1, cols, rows), "rain from the top")
    # Off switches.
    var off := cfg.duplicate(true)
    off.low_fx_scale = 0.0
    var t0 = PT.new(off, 3)
    check(not t0.start("battle_in", true) and not t0.active(), "low_fx_scale 0: no transition in low effects mode")
    check(t0.start("battle_in", false), "... still on in full effects")
    off.on = false
    var t1 = PT.new(off, 3)
    check(not t1.start("battle_in", false), "on = false: no transitions")
    check(not PT.new(cfg, 3).start("nope", false), "an unknown kind does not start")
    # A restart over a reveal picks up at the coverage already on screen.
    var rs = PT.new(cfg, 3)
    rs.start("result_in", false)
    rs.t = rs.cover_sec + rs.hold_sec + rs.reveal_sec * 0.4
    var c0: float = rs.coverage()
    rs.start("home_in", false)
    check(rs.kind == "home_in" and rs.phase() == "cover" and absf(rs.coverage() - c0) < 0.02, "a restart over a reveal continues from coverage %.2f (got %.2f)" % [c0, rs.coverage()])

func rules():
    var cases := [
        [{}, {"scene": "battle", "runs": 1}, ""],
        [{"scene": "home", "runs": 0}, {"scene": "battle", "runs": 1}, "battle_in"],
        [{"scene": "menu", "runs": 3}, {"scene": "battle", "runs": 4}, "battle_in"],
        [{"scene": "result", "runs": 3}, {"scene": "battle", "runs": 4}, "stage_start"],
        [{"scene": "battle", "runs": 3}, {"scene": "battle", "runs": 4}, "stage_start"],
        [{"scene": "battle", "runs": 3}, {"scene": "result", "runs": 3}, "result_in"],
        [{"scene": "result", "runs": 3}, {"scene": "home", "runs": 3}, "home_in"],
        [{"scene": "battle", "runs": 3}, {"scene": "home", "runs": 3}, "home_in"],
        [{"scene": "home", "runs": 3}, {"scene": "menu", "runs": 3}, ""],
        [{"scene": "menu", "runs": 3}, {"scene": "home", "runs": 3}, ""],
        [{"scene": "result", "runs": 3}, {"scene": "menu", "runs": 3}, ""],
        [{"scene": "menu", "runs": 3}, {"scene": "result", "runs": 3}, ""],
        [{"scene": "battle", "runs": 3}, {"scene": "battle", "runs": 3}, ""],
    ]
    for c in cases:
        check(PT.pick(c[0], c[1]) == c[2], "pick %s -> %s is '%s' (got '%s')" % [c[0], c[1], c[2], PT.pick(c[0], c[1])])
    for o in ["", "pause", "confirm", "choice", "levelup", "falling"]:
        check(PT.scene_of(o) == "battle", "'%s' is the battle" % o)
    for o in ["map", "prepare", "hero", "tree", "workshop", "tavern", "codex", "settings", "level", "notice"]:
        check(PT.scene_of(o) == "menu", o + " is a menu")
    check(PT.scene_of("result") == "result" and PT.scene_of("home") == "home", "result and home are their own screens")

func tap(key: String) -> String:
    return view.press(f.layout(key).get_center(), 1)

func ticks(n: int):
    for i in range(n):
        view.tick(1.0 / HZ)

func finish():
    var n := 0
    while view.trans.active() and n < 600:
        view.tick(1.0 / HZ)
        n += 1

func play(limit: int):
    for i in range(limit):
        if f.overlay == "result":
            return
        LevelUp.flow(f)
        Finger.active(f.sim)
        view.tick(1.0 / HZ)

func frames(n: int):
    for i in range(n):
        await process_frame

func view_flow(cfg: Dictionary):
    view = load("res://scenes/battle.tscn").instantiate()
    view.manual = true
    view.save_dir = ""
    view.settings_path = "user://c70_transition_settings.cfg"
    root.add_child(view)
    f = view.flow
    f.set_low_fx(false)
    check(not view.transitions_on, "manual (headless) views keep transitions off unless a test asks")
    check(view.trans_layer != null and view.trans_layer.get_parent() == view, "the transition layer is a child of the view (drawn over it)")
    view.transitions_on = true
    check(f.overlay == "home" and not view.trans.active(), "the game opens on home without a transition")
    # 出战 from home.
    await frames(2)
    var drawn: int = view.draw_count
    check(tap("home_go") == "go" and view.trans.kind == "battle_in", "出战 from home: battle_in (got '%s')" % view.trans.kind)
    check(view.trans.frozen() and view.trans.blocking(), "... starts frozen over the home screen")
    await frames(3)
    check(view.draw_count == drawn, "the view is not redrawn while the blocks cover the old screen (%d -> %d)" % [drawn, view.draw_count])
    check(view.press(Vector2(360, 700), 2) == "blocked" and view.back() == "blocked", "presses and device back are dropped while covered")
    var held := 0
    while view.trans.blocking() and held < 120:
        view.tick(1.0 / HZ)
        held += 1
    # The tick whose clock reaches the reveal steps the battle once.
    check(held > 0 and f.sim.tick_count == 1 and view.trans_held == held - 1, "the battle clock holds while covered (%d ticks held, sim tick %d)" % [view.trans_held, f.sim.tick_count])
    check(view.trans.phase() == "reveal", "then the reveal")
    await frames(2)
    check(view.draw_count > drawn, "the new screen draws as soon as the cover is full")
    ticks(3)
    check(f.sim.tick_count == 4, "the battle runs through the reveal (sim tick %d)" % f.sim.tick_count)
    finish()
    check(not view.trans.active(), "over")
    # A battle ending on its result.
    f.sim.goal_cfg.kills = 3
    play(7200)
    check(f.overlay == "result" and view.trans.kind == "result_in", "battle -> result: result_in (got '%s', overlay %s)" % [view.trans.kind, f.overlay])
    finish()
    # 重试 on a result: stage_start.
    var runs: int = f.runs
    check(view.press(f.result_buttons().retry.get_center(), 1) == "retry" and f.runs == runs + 1, "重试")
    check(view.trans.kind == "stage_start", "result -> next battle: stage_start (got '%s')" % view.trans.kind)
    finish()
    # Quit from the pause panel ends on the result: result_in.
    ticks(30)
    check(tap("pause") == "pause" and not view.trans.active(), "pausing is a cut")
    f.quit()
    view.tick(1.0 / HZ)
    check(f.overlay == "result" and view.trans.kind == "result_in", "quit from the pause panel -> result: result_in")
    finish()
    # 回主页.
    check(view.press(f.result_buttons().home.get_center(), 1) == "home" and view.trans.kind == "home_in", "回据点: home_in (got '%s')" % view.trans.kind)
    finish()
    # Menus stay cuts (KES-C-79: pages open from 据点 and close with the header's 返回).
    var L: Dictionary = f.ui.layout
    # KES-C-101: no level badge any more, 设置 instead.
    for r in [f.layout("home_chapter"), f.layout("home_team"), f.rect(L.home_tabs.hero), f.rect(L.home_tabs.talent),
            f.layout("home_settings")]:
        view.press(r.get_center(), 1)
        check(f.overlay != "home" and not view.trans.active(), f.overlay + " opens without a transition")
        view.back()
        check(f.overlay == "home" and not view.trans.active(), "back home without a transition")
    # A stage from the map (a menu): battle_in.
    tap("home_chapter")
    var node: Dictionary = f.map_model().filter(func(n): return n.unlocked)[0]
    view.press(node.rect.get_center(), 1)
    check(tap("map_go").begins_with("stage:") and view.trans.kind == "battle_in", "a stage from the map: battle_in")
    finish()
    f.pause()
    f.quit()
    view.tick(1.0 / HZ)
    finish()
    # Device back on a result goes home: home_in.
    check(view.back() == "home" and view.trans.kind == "home_in", "device back on a result: home_in")
    finish()
    # Low effects mode: shorter.
    f.set_low_fx(true)
    tap("home_go")
    var full := float(cfg.kinds.battle_in.cover_sec) + float(cfg.kinds.battle_in.hold_sec) + float(cfg.kinds.battle_in.reveal_sec)
    check(view.trans.kind == "battle_in" and is_equal_approx(view.trans.total_sec(), full * float(cfg.low_fx_scale)), "low effects mode: battle_in %.2f s (normal %.2f s)" % [view.trans.total_sec(), full])
    finish()
    f.set_low_fx(false)
    # Off: a cut.
    view.transitions_on = false
    f.pause()
    f.quit()
    view.tick(1.0 / HZ)
    check(f.overlay == "result" and not view.trans.active(), "transitions off: a cut")
    check(view.trans.started == ["battle_in", "result_in", "stage_start", "result_in", "home_in", "battle_in", "result_in", "home_in", "battle_in"],
        "kinds started in order: %s" % [view.trans.started])
    view.free()

func run():
    var cfg: Dictionary = PT.load_config()
    unit(cfg)
    rules()
    await view_flow(cfg)
    print("C70_TRANSITION failures=%d checks=%d" % [failures, checks])
    quit(1 if failures else 0)

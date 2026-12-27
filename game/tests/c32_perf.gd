extends SceneTree
# KES-C-32 late-game stress: the real battle scene on 1-1 with every upgrade evolved at
# once (6 orbit blades, 4 hawks, chain storms, meteors, novas, fire patches, frost...), the
# field cap raised to fill the screen and the respawn sped up, the scripted finger walking
# the squad through it. One sim tick and one drawn frame per loop; prints frame times.
#   headless (sim + draw command cost only, no rendering):
#     godot --headless --path game --script res://tests/c32_perf.gd
#   on a (virtual) screen, rendering included, e.g. Xvfb with Mesa llvmpipe software GL:
#     xvfb-run -a -s "-screen 0 720x1280x24" godot --path game --resolution 720x1280 \
#       --script res://tests/c32_perf.gd -- --frames 1800
# Options after --: --frames N (default 900), --cap N (field cap, default 30), --bare 1
# (baseline: the shipped 1-1 field and no upgrades, same finger, same frame count),
# --shot <png> (display mode: saves the last frame).
# Checks that it never stalls (no frame over STALL_MS) and the screen really is full; the
# frame time numbers depend on the machine and are only printed (STATUS.md). Enemy HP x20
# keeps the field full while everything fires.
# KES-C-116: the chapter's stages are dungeons now (tests/c116_chapter.gd); the stress fills the field by raising its cap and respawn, so this test
# runs on 0.5.0's field (each stage's dungeon block taken out, Content.field_stages, the fallback
# battle.json keeps).
const Upgrades = preload("res://src/battle/upgrades.gd")
const Content = preload("res://src/battle/battle_content.gd")
const Finger = preload("res://tests/lib/scripted_finger.gd")
const LevelUp = preload("res://tests/lib/levelup.gd")
const STALL_MS := 1000.0
const WARMUP := 60
const HP_MULT := 20.0
var failures := 0

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    run.call_deferred()

func arg(name: String, d: int) -> int:
    var a := OS.get_cmdline_user_args()
    var i := a.find(name)
    return int(a[i + 1]) if i >= 0 and i + 1 < a.size() else d

static func stats(v: Array) -> Dictionary:
    var s := v.duplicate()
    s.sort()
    var sum := 0.0
    for x in s:
        sum += x
    var at := func(q: float): return s[clampi(int(ceil(q * s.size())) - 1, 0, s.size() - 1)]
    return {"mean": sum / maxf(1, s.size()), "p50": at.call(0.5), "p95": at.call(0.95), "p99": at.call(0.99),
        "max": s[-1] if not s.is_empty() else 0.0}

func run():
    var frames := arg("--frames", 900)
    var bare := arg("--bare", 0) == 1
    var cap := arg("--cap", 30)
    DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
    Engine.max_fps = 0
    var view = load("res://scenes/battle.tscn").instantiate()
    view.field_stages = true
    view.manual = true
    view.home_at_start = false   # KES-C-48: straight into 1-1
    view.save_dir = ""
    view.settings_path = "user://c32_perf_settings.cfg"
    root.add_child(view)
    var f = view.flow
    var s = f.sim
    if bare:
        f.new_run("", {})
        f.sim.goal_cfg.kills = 1000000
        f.sim.max_hp = 1000000
        f.sim.team_hp = 1000000
        f.sim.up.on = false
        await measure(view, f, frames, int(f.sim.field.cap), "bare")
        return
    # Stress setup: a full field that never ends, everything evolved.
    s.field.cap = cap
    s.field.initial = cap
    s.field.respawn_sec = 0.1
    for uid in s.bcfg.units:      # tougher enemies so the screen stays full under every upgrade
        s.bcfg.units[uid].hp = float(s.bcfg.units[uid].hp) * HP_MULT
    s.goal_cfg.kills = 1000000
    s.up.xp = -1000000000
    s.max_hp = 1000000
    s.team_hp = s.max_hp
    for id in Upgrades.defs(s):
        Upgrades.grant(s, id, Upgrades.max_level(s))
    s.max_hp = 1000000
    s.team_hp = s.max_hp
    await measure(view, f, frames, cap, "evolved_all")

func measure(view, f, frames: int, cap: int, setup: String):
    var s = f.sim
    var headless := DisplayServer.get_name() == "headless"
    RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
    var frame_ms: Array = []
    var tick_ms: Array = []
    var render_ms: Array = []
    var enemies: Array = []
    var items: Array = []
    var last := Time.get_ticks_usec()
    for i in range(frames + WARMUP):
        LevelUp.flow(f)
        Finger.active(s)
        var t0 := Time.get_ticks_usec()
        view.tick(1.0 / 60)
        var t1 := Time.get_ticks_usec()
        await process_frame
        var now := Time.get_ticks_usec()
        if i >= WARMUP:
            frame_ms.append((now - last) / 1000.0)
            tick_ms.append((t1 - t0) / 1000.0)
            render_ms.append(RenderingServer.viewport_get_measured_render_time_cpu(root.get_viewport_rid())
                + RenderingServer.get_frame_setup_time_cpu())
            enemies.append(s.mobs.size())
            items.append(view.fx.items.size() + s.up.burns.size() + s.up.meteors.size() + Upgrades.blades(s).size()
                + s.up.spirits.size())
        last = now
    var fs := stats(frame_ms)
    var ts := stats(tick_ms)
    var rs := stats(render_ms)
    var es := stats(enemies.map(func(x): return float(x)))
    var xs := stats(items.map(func(x): return float(x)))
    var slow := frame_ms.filter(func(x): return x > 1000.0 / 30).size()
    var adapter := RenderingServer.get_video_adapter_name()
    print("C32_PERF setup=%s mode=%s adapter=%s method=%s frames=%d cap=%d enemies_mean=%.1f enemies_max=%d effects_mean=%.1f effects_max=%d kills=%d" % [
        setup, "headless" if headless else "display", adapter if adapter != "" else "none",
        str(ProjectSettings.get_setting("rendering/renderer/rendering_method")), frames, cap, es.mean, int(es.max),
        xs.mean, int(xs.max), s.kills])
    print("C32_PERF frame_ms mean=%.2f p50=%.2f p95=%.2f p99=%.2f max=%.2f over_33ms=%d fps_mean=%.1f" % [
        fs.mean, fs.p50, fs.p95, fs.p99, fs.max, slow, 1000.0 / maxf(0.001, fs.mean)])
    print("C32_PERF tick_ms (sim + effects + sound) mean=%.2f p95=%.2f max=%.2f; render_cpu_ms mean=%.2f p95=%.2f max=%.2f" % [
        ts.mean, ts.p95, ts.max, rs.mean, rs.p95, rs.max])
    var a := OS.get_cmdline_user_args()
    var k := a.find("--shot")
    if k >= 0 and k + 1 < a.size() and not headless:
        root.get_texture().get_image().save_png(a[k + 1])
        print("C32_PERF shot ", a[k + 1])
    check(s.outcome == "" and s.tick_count >= frames, "the stress battle ran every frame")
    check(setup == "bare" or (es.mean >= cap * 0.5 and xs.mean >= 20), "a full screen: %.1f enemies, %.1f effects on average" % [es.mean, xs.mean])
    check(fs.max < STALL_MS, "no stall: slowest frame %.1f ms" % fs.max)
    root.remove_child(view)
    view.free()
    print("C32_PERF failures=", failures)
    quit(1 if failures else 0)

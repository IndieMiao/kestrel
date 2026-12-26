extends SceneTree
# KES-C-50 hit feel (src/ui/impact.gd, pixel_sparks.gd, battle_view.gd, data/impact.json):
# each tier from sim events gets its layers (hitstop, shake, sparks, debris, rings, the
# impact star), hitstop stays inside its budget and never holds a panel, the shake is whole
# art pixels and decays, procs cannot shake past their cap, particles are capped and move in
# whole art pixels, the hit flash goes white then bright, damage numbers carry heavy / crit
# and pop again on a merge; in the real scene a battle shows all of it, the HUD never
# shakes, warning outlines draw after (over) every particle and particles over a warning are
# dimmed; low effects mode draws no shake, particles, rings or geometric decoration while
# the warning layers and the hitstop stay. Headless (draw command counts, no rendering).
# KES-C-116: the chapter's stages are dungeons now (tests/c116_chapter.gd); a real battle here is the field's crowd within its first 600 ticks, so this test
# runs on 0.5.0's field (each stage's dungeon block taken out, Content.field_stages, the fallback
# battle.json keeps).
#   godot --headless --path game --script res://tests/c50_impact.gd
const Impact = preload("res://src/ui/impact.gd")
const Content = preload("res://src/battle/battle_content.gd")
const PixelSparks = preload("res://src/ui/pixel_sparks.gd")
const BattleFx = preload("res://src/ui/battle_fx.gd")
const Upgrades = preload("res://src/battle/upgrades.gd")
const Finger = preload("res://tests/lib/scripted_finger.gd")
const LevelUp = preload("res://tests/lib/levelup.gd")
const HZ := 60
var failures := 0
var cfg: Dictionary

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

class FakeSim extends RefCounted:
    var tick_count := 0
    var mobs: Array = []
    func find_mob(id):
        for m in mobs:
            if m.id == id:
                return m
        return null

func _initialize():
    run.call_deferred()

func run():
    cfg = Impact.load_config()
    for t in ["test_config", "test_tiers", "test_budget", "test_shake", "test_low", "test_particles", "test_numbers"]:
        call(t)
        print("C50I ran ", t)
    await test_scene()
    await test_scene_low()
    print("C50_IMPACT failures=", failures)
    quit(1 if failures else 0)

func dmg(tag: String, extra := {}) -> Dictionary:
    var e := {"type": "damage", "tick": 0, "tag": tag, "impact": Vector2(300, 400), "target": 1, "amount": 10, "coef": 1.0,
        "broke": false, "source_id": "bruno"}
    e.merge(extra, true)
    return e

func fresh(low := false) -> Array:
    var im = Impact.new(cfg, 3, HZ)
    var s := FakeSim.new()
    s.mobs = [{"id": 1, "unit": "goblin", "p": Vector2(300, 400)}, {"id": 9, "unit": "ogre", "p": Vector2(360, 200), "phase": 1}]
    im.consume(s, [], {}, low)
    return [im, s]

# ---- config ----

func test_config():
    check(cfg.schema == 1, "impact.json schema 1")
    for t in ["heavy", "crit", "kill_big", "boss_land", "boss_phase", "boss_death"]:
        check(float(cfg.hitstop.sec[t]) > 0.0 and (float(cfg.hitstop.sec[t]) <= float(cfg.hitstop.budget_sec) or cfg.hitstop.unbudgeted.has(t)),
            "%s has a hitstop within the budget" % t)
    check(float(cfg.hitstop.sec.boss_death) <= 0.25, "the longest stop stays short")
    check(float(cfg.hitstop.sec.boss_death) >= float(cfg.hitstop.sec.boss_land) and float(cfg.hitstop.sec.boss_land) > float(cfg.hitstop.sec.heavy),
        "bigger moments stop longer")
    check(float(cfg.shake.trauma.boss_death) >= float(cfg.shake.trauma.boss_land) and float(cfg.shake.trauma.boss_land) > float(cfg.shake.trauma.heavy),
        "bigger moments shake harder")
    check(not cfg.shake.trauma.has("hit") and not cfg.hitstop.sec.has("hit"), "a normal hit neither stops nor shakes")

# ---- tiers: each one's layers ----

func test_tiers():
    var r := fresh()
    var im = r[0]
    var s = r[1]
    # Normal hit: sparks and a small star, no stop, no shake.
    im.consume(s, [dmg("normal")], {}, false)
    check(im.tiers.get("hit", 0) == 1 and im.sparks.items.size() == int(cfg.particles.burst.hit.spark), "hit: sparks")
    check(im.sparks.stars.size() == 1, "hit: an impact star")
    check(im.hold == 0.0 and im.trauma == 0.0, "hit: no hitstop, no shake")
    # Heavy: a hero skill tag, a back hit or an armour break.
    for e in [dmg("hammer"), dmg("shield_out"), dmg("normal", {"back": true}), dmg("normal", {"broke": true})]:
        check(Impact.is_heavy(e, cfg.heavy_tags), "%s is heavy" % str(e))
    check(not Impact.is_heavy(dmg("normal"), cfg.heavy_tags) and not Impact.is_heavy(dmg("up_orbit"), cfg.heavy_tags), "normal and proc hits are not heavy")
    r = fresh()
    im = r[0]
    im.consume(s, [dmg("hammer")], {}, false)
    var kinds := {}
    for it in im.sparks.items:
        kinds[it.k] = true
    check(kinds.has("spark") and kinds.has("chunk") and im.sparks.rings.size() == 1 and im.sparks.stars.size() == 1,
        "heavy: sparks, chunks, a ring and a star (%s)" % str(kinds.keys()))
    check(is_equal_approx(im.hold, float(cfg.hitstop.sec.heavy)) and im.trauma > 0.0, "heavy: hitstop and shake")
    # Crit: gold sparks, ring, longer stop.
    r = fresh()
    im = r[0]
    im.consume(s, [dmg("normal", {"crit": true})], {}, false)
    check(im.tiers.get("crit", 0) == 1 and im.sparks.items.any(func(it): return it.k == "crit") and im.sparks.rings.size() == 1,
        "crit: crit sparks and a ring")
    check(im.hold > 0.0 and im.trauma > 0.0, "crit: hitstop and shake")
    # Kills: debris in the unit's colours; a big unit adds dust, a stop and a shake.
    r = fresh()
    im = r[0]
    im.consume(s, [{"type": "kill", "tick": 0, "target": 1, "unit": "goblin"}], {1: Vector2(300, 400)}, false)
    var goblin: Array = cfg.particles.unit_colors.goblin.map(func(c): return Color(c))
    var chunks: Array = im.sparks.items.filter(func(it): return it.k == "chunk")
    check(chunks.size() == int(cfg.particles.burst.kill.chunk) and chunks.all(func(it): return goblin.has(it.c)),
        "kill: debris in the goblin's colours")
    check(im.hold == 0.0 and im.trauma == 0.0, "a small kill does not stop or shake")
    im.consume(s, [{"type": "kill", "tick": 0, "target": 2, "unit": "guard"}], {2: Vector2(200, 300)}, false)
    check(im.tiers.get("kill_big", 0) == 1 and im.sparks.items.any(func(it): return it.k == "dust"), "guard kill: the big burst with dust")
    check(im.hold > 0.0 and im.trauma > 0.0, "guard kill: hitstop and shake")
    # Blast: embers, ring over its radius, shake.
    r = fresh()
    im = r[0]
    im.consume(s, [{"type": "blast", "tick": 0, "pos": Vector2(300, 300), "radius": 100.0, "kind": "bounce_bomb"}], {}, false)
    check(im.sparks.items.any(func(it): return it.k == "ember") and im.sparks.rings.size() == 1
        and is_equal_approx(im.sparks.rings[0].r1, 100.0 * float(cfg.particles.rings.blast.to)), "blast: embers and a ring over its radius")
    check(im.trauma > 0.0, "blast: shake")
    # Boss skill landing: two rings, dust from the rim, rocks, the long stop and a strong shake.
    r = fresh()
    im = r[0]
    im.consume(s, [{"type": "boss_slam", "tick": 0, "parts": [{"shape": "circle", "center": Vector2(360, 500), "radius": 120.0}]}], {}, false)
    check(im.sparks.rings.size() == 2, "boss landing: shockwave and echo rings")
    var dust: Array = im.sparks.items.filter(func(it): return it.k == "dust")
    check(dust.size() == int(cfg.particles.burst.boss_land.dust) and dust.all(func(it): return it.off.length() > 40.0),
        "boss landing: dust rolls out from the rim of the area")
    check(is_equal_approx(im.hold, float(cfg.hitstop.sec.boss_land)) and is_equal_approx(im.trauma, float(cfg.shake.trauma.boss_land)),
        "boss landing: hitstop and a strong shake")
    im.consume(s, [{"type": "boss_sweep", "tick": 0, "parts": [{"shape": "line", "from": Vector2(100, 500), "to": Vector2(600, 500), "half_width": 40.0}]}], {}, false)
    check(im.tiers.get("boss_line", 0) == 1, "boss sweep: dust along the line")
    # Phase and death.
    r = fresh()
    im = r[0]
    s = r[1]
    im.consume(s, [{"type": "boss_phase", "tick": 0, "target": 9, "phase": 1}], {}, false)
    check(im.tiers.get("boss_phase", 0) == 1 and im.sparks.rings.size() == 1 and im.trauma >= float(cfg.shake.trauma.boss_phase) - 0.001, "boss phase: ring, burst, shake")
    im.consume(s, [{"type": "boss_death", "tick": 0, "target": 9, "unit": "ogre", "pos": Vector2(360, 200)}], {}, false)
    check(im.tiers.get("boss_death", 0) == 1 and is_equal_approx(im.trauma, 1.0), "boss death: the biggest shake")
    # Squad hit: the hero hit flashes white, then red, for hero_hit.tint_sec (KES-C-65); shake.
    r = fresh()
    im = r[0]
    s = r[1]
    s.tick_count = 10
    im.consume(s, [{"type": "team_damage", "tick": 10, "damage": 12, "hero": "bruno", "pos": Vector2(300, 600)}], {}, false)
    check(im.hero_mod("bruno", 10) != Color.WHITE and im.hero_mod("bruno", 10 + int(ceil(float(cfg.hero_hit.tint_sec) * HZ)) + 1) == Color.WHITE
        and im.hero_mod("penny", 10) == Color.WHITE, "squad hit: a short flash on the hero hit")
    check(im.trauma > 0.0, "squad hit: shake")
    # Hit flash: white for white_sec, then bright.
    check(im.flash_mod(0, 0) == float(cfg.flash.white_mod) and im.flash_mod(0, int(ceil(float(cfg.flash.white_sec) * HZ)) + 1) == float(cfg.flash.bright_mod),
        "the hit flash goes white, then bright")

# ---- hitstop budget ----

func test_budget():
    var r := fresh()
    var im = r[0]
    var s = r[1]
    var held := 0
    for i in range(120):       # two seconds of crits every tick
        im.update(1.0 / HZ, true)
        if im.take_hold(1.0 / HZ):
            held += 1
            continue
        s.tick_count += 1
        im.consume(s, [dmg("normal", {"crit": true, "tick": s.tick_count})], {}, false)
    var per_sec := float(cfg.hitstop.budget_sec) / float(cfg.hitstop.window_sec)
    check(im.stopped_sec <= per_sec * 2.0 + float(cfg.hitstop.sec.crit) + 0.001, "hitstop stays inside its budget (%.2f s in 2 s)" % im.stopped_sec)
    check(held > 0 and held <= int(ceil(im.stopped_sec * HZ)) + im.stops, "held frames match the stops, each rounded up to whole frames (%d)" % held)
    # A stop is whole frames: 0.05 s holds three 60 Hz frames, not four.
    r = fresh()
    im = r[0]
    im.consume(r[1], [dmg("hammer")], {}, false)
    var n := 0
    while im.take_hold(1.0 / HZ):
        n += 1
    check(n == int(roundf(float(cfg.hitstop.sec.heavy) * HZ)), "heavy hitstop holds %d frames (%d)" % [int(roundf(float(cfg.hitstop.sec.heavy) * HZ)), n])
    # A panel stops the clock (no shake, no particle time).
    var c0: float = im.clock
    im.update(0.5, false)
    check(im.clock == c0, "a panel stops the hit-feel clock")

# ---- shake ----

func test_shake():
    var r := fresh()
    var im = r[0]
    var s = r[1]
    im.consume(s, [{"type": "boss_death", "tick": 0, "target": 9, "unit": "ogre", "pos": Vector2(360, 200)}], {}, false)
    var moved := 0
    var on_grid := true
    var within := true
    for i in range(90):
        im.update(1.0 / HZ, true)
        var o: Vector2 = im.shake(false)
        if o != Vector2.ZERO:
            moved += 1
        on_grid = on_grid and is_equal_approx(fposmod(o.x, 3.0), 0.0) and is_equal_approx(fposmod(o.y, 3.0), 0.0)
        within = within and absf(o.x) <= float(cfg.shake.max_px) + 3 and absf(o.y) <= float(cfg.shake.max_px) + 3
    check(moved > 5, "a boss death shakes the field (%d frames)" % moved)
    check(on_grid, "the shake moves in whole art pixels")
    check(within, "the shake stays within max_px")
    im.update(1.0 / float(cfg.shake.decay_per_sec), true)
    check(im.trauma == 0.0 and im.shake(false) == Vector2.ZERO, "the shake decays to rest")
    # Procs cannot push it past proc_cap.
    r = fresh()
    im = r[0]
    for i in range(40):
        im.update(0.25, true)
        im.consume(s, [{"type": "up_fx", "fx": "meteor", "tick": 0, "pos": Vector2(300, 300), "radius": 80.0}], {}, false)
    check(im.trauma <= float(cfg.shake.proc_cap) + 0.001, "procs shake at most proc_cap (%.2f)" % im.trauma)
    # Cooldown: a burst of heavy hits raises the shake once.
    r = fresh()
    im = r[0]
    im.consume(s, [dmg("hammer"), dmg("hammer"), dmg("hammer")], {}, false)
    check(im.shakes == 1, "one shake per cooldown for a burst of heavy hits (%d)" % im.shakes)

# ---- low effects ----

func test_low():
    var r := fresh(true)
    var im = r[0]
    var s = r[1]
    var all := [dmg("normal"), dmg("hammer"), dmg("normal", {"crit": true}), {"type": "kill", "tick": 0, "target": 2, "unit": "guard"},
        {"type": "blast", "tick": 0, "pos": Vector2(300, 300), "radius": 100.0, "kind": "barrel"},
        {"type": "boss_slam", "tick": 0, "parts": [{"shape": "circle", "center": Vector2(360, 500), "radius": 120.0}]},
        {"type": "boss_death", "tick": 0, "target": 9, "unit": "ogre", "pos": Vector2(360, 200)}]
    im.consume(s, all, {2: Vector2(200, 300)}, true)
    im.update(1.0 / HZ, true)
    check(im.sparks.items.is_empty() and im.sparks.rings.is_empty() and im.sparks.stars.is_empty(), "low effects: no particles, rings or stars")
    check(im.trauma == 0.0 and im.shake(true) == Vector2.ZERO, "low effects: no shake")
    check(bool(cfg.hitstop.low_fx) == (im.stops > 0), "low effects keeps the hitstop (hitstop.low_fx)")

# ---- particles ----

func test_particles():
    var ps = PixelSparks.new(cfg.particles, 3, HZ)
    for i in range(100):
        ps.emit("spark", 10, Vector2(100, 100), 0.0)
        ps.ring(Vector2(100, 100), 10, 50, 0.0, 0.3, Color.WHITE)
        ps.star(Vector2(100, 100), -20, 5, 0.0, 0.1, Color.WHITE)
    check(ps.items.size() == int(cfg.particles.max) and ps.rings.size() == int(cfg.particles.max_rings)
        and ps.stars.size() == int(cfg.particles.get("max_stars", 32)), "particles, rings and stars are capped")
    var q: Vector2 = ps.snap(Vector2(100.7, 51.2))
    check(q == Vector2(99, 51), "particles sit on the art-pixel grid (%s)" % q)
    ps.clear()
    ps.emit("chunk", 20, Vector2(100, 100), 0.0, -20.0)
    var landed := true
    for it in ps.items:
        var end: Vector2 = PixelSparks.offset_at(it, float(it.life))
        var top := 0.0
        for k in range(1, 20):
            top = minf(top, PixelSparks.offset_at(it, float(it.life) * k / 20.0).y - (it.v * float(it.life) * k / 20.0).y)
        landed = landed and top < -20.0
        landed = landed and absf(end.y - it.v.y * 0.0) < 1000.0
    check(landed, "debris is thrown up above the hit before it falls")
    var it0: Dictionary = ps.items[0]
    check(PixelSparks.alpha_at(it0, 0.0) == 1.0 and PixelSparks.alpha_at(it0, float(it0.life) * 0.9) < 0.5, "particles fade in steps")
    ps.prune(10.0)
    check(ps.items.is_empty(), "particles end after their life")
    var st := {"r": 6, "life": 0.1}
    check(PixelSparks.star_at(st, 0.0) == 6 and PixelSparks.star_at(st, 0.1) == 0, "the impact star shrinks to nothing")
    var rg := {"r0": 10.0, "r1": 50.0, "life": 0.3}
    check(PixelSparks.ring_at(rg, 0.0).x == 10.0 and is_equal_approx(PixelSparks.ring_at(rg, 0.3).x, 50.0) and PixelSparks.ring_at(rg, 0.3).y == 0.0,
        "a ring grows from r0 to r1 and fades out")

# ---- numbers ----

func test_numbers():
    var ui: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/ui.json"))
    var fx = BattleFx.new(ui.fx, HZ)
    fx.heavy_tags = cfg.heavy_tags
    var s := FakeSim.new()
    s.set_meta("x", 1)
    fx._number(0, 1, Vector2.ZERO, 10, false, false, false)
    fx._number(1, 1, Vector2.ZERO, 5, false, true, true)
    fx._number(2, 2, Vector2.ZERO, 7, false, false, false)
    var nums: Array = fx.items.filter(func(it): return it.kind == "number")
    check(nums.size() == 2 and nums[0].amount == 15 and nums[0].crit and nums[0].heavy and nums[0].bump == 1,
        "a hit merging into a number adds, keeps crit / heavy and pops it again")
    check(nums[0].seq != nums[1].seq, "numbers alternate their drift")
    var n: Dictionary = cfg.numbers
    check(int(n.pop_size) > int(n.size) and int(n.crit_pop_size) > int(n.crit_size) and int(n.crit_size) > int(n.size), "pop and crit numbers are larger")
    for k in ["size", "pop_size", "heavy_size", "crit_size", "crit_pop_size", "reduced_size"]:
        check(int(n[k]) % 12 == 0, "number %s on the pixel font grid" % k)

# ---- the real scene ----

func new_view(low := false):
    var view = load("res://scenes/battle.tscn").instantiate()
    view.field_stages = true
    view.manual = true
    view.home_at_start = false   # KES-C-48: straight into a battle
    view.save_dir = ""
    view.settings_path = "user://c50_impact_settings.cfg"
    root.add_child(view)
    view.flow.set_low_fx(low)
    return view

func late(view):
    # 1-2, everything evolved, a full field (as c37_shots late_full).
    var f = view.flow
    f.new_run("pine_02")
    var s = f.sim
    s.field.cap = 24
    s.field.initial = 24
    for uid in s.bcfg.units:
        s.bcfg.units[uid].hp = float(s.bcfg.units[uid].hp) * 8.0
    s.goal_cfg.kills = 1000000
    s.up.xp = -1000000000
    for id in Upgrades.defs(s):
        Upgrades.grant(s, id, Upgrades.max_level(s))
    s.max_hp = 1000000
    s.team_hp = s.max_hp

func test_scene():
    var view = new_view()
    check(not view.hitstop_on, "headless manual views keep exact stepping (hitstop off unless asked)")
    view.hitstop_on = true
    var f = view.flow
    f.new_run("pine_02")
    var s = f.sim
    s.up.xp = -1000000000
    Upgrades.grant(s, "crit", Upgrades.max_level(s))
    s.max_hp = 1000000
    s.team_hp = s.max_hp
    var frames := 600
    var drawn := 0
    var shaken := 0
    var hud_still := true
    var numbers := 0
    for i in range(frames):
        LevelUp.flow(f)
        Finger.active(s)
        view.tick(1.0 / HZ)
        if view.impact.shake(f.low_fx) != Vector2.ZERO:
            shaken += 1
        if i % 6 == 0:
            await process_frame
            drawn = maxi(drawn, view.sparks_drawn)
            hud_still = hud_still and view._shake == Vector2.ZERO
            numbers += view.fx.items.filter(func(it): return it.kind == "number").size()
    for t in ["hit", "heavy", "crit", "kill"]:
        check(view.impact.tiers.get(t, 0) > 0, "a real battle has %s feedback (%s)" % [t, str(view.impact.tiers)])
    check(view.held_frames > 0 and s.tick_count + view.held_frames == frames, "hitstop held %d frames (sim %d ticks)" % [view.held_frames, s.tick_count])
    check(float(view.held_frames) / frames < 0.25, "hitstop is a small share of the battle (%d / %d)" % [view.held_frames, frames])
    check(drawn > 10, "particles drawn (up to %d at once)" % drawn)
    check(shaken > 0, "the field shook (%d frames)" % shaken)
    check(hud_still, "the shake is reset before the HUD and panels")
    check(numbers > 0, "damage numbers drawn")
    var order: Array = view.layer_log
    check(order.find("skills") < order.find("warn_outline"), "warning outlines draw after the particles")
    # A panel holds no frames and shakes nothing.
    view.impact.hold = 0.2
    f.pause()
    view.tick(1.0 / HZ)
    check(view.impact.hold == 0.2 and f.overlay == "pause", "the pause panel is not used up by a hitstop")
    f.resume()
    view.impact.hold = 0.0
    # Late game: particles over a live warning are dimmed.
    late(view)
    var dimmed := 0
    var warned := 0
    for i in range(420):
        LevelUp.flow(f)
        Finger.active(f.sim)
        view.tick(1.0 / HZ)
        if i % 10 == 0:
            await process_frame
            dimmed += view.sparks_dimmed
            if f.sim.warnings().any(func(w): return w.shape != "spawn"):
                warned += 1
            check(view.impact.sparks.items.size() <= int(cfg.particles.max), "particles stay under the cap")
    check(warned > 0 and dimmed > 0, "particles over a live warning are dimmed (%d)" % dimmed)
    print("C50I scene tiers=", view.impact.tiers, " stops=", view.impact.stops, " held=", view.held_frames, " shakes=", view.impact.shakes,
        " particles=", view.impact.sparks.spawned)
    root.remove_child(view)
    view.free()

func test_scene_low():
    var view = new_view(true)
    view.hitstop_on = true
    var f = view.flow
    late(view)
    var drawn := 0
    var decor := 0
    var fxd := 0
    var shaken := 0
    var warned := 0
    for i in range(420):
        LevelUp.flow(f)
        Finger.active(f.sim)
        view.tick(1.0 / HZ)
        if view.impact.shake(f.low_fx) != Vector2.ZERO:
            shaken += 1
        if i % 10 == 0:
            await process_frame
            drawn += view.sparks_drawn
            decor += view.decor_drawn
            fxd += view.fx_drawn
            check(view.layer_log.has("warn_outline") and view.layer_log.has("danger_fill"),
                "low effects keeps every warning layer")
            if f.sim.warnings().any(func(w): return w.shape != "spawn"):
                warned += 1
    check(drawn == 0 and fxd == 0, "low effects: no particles, rings or pixel effects (%d, %d)" % [drawn, fxd])
    check(decor == 0, "low effects: no geometric decoration (blast fills, fire flicker) (%d)" % decor)
    check(shaken == 0, "low effects: no shake")
    check(warned > 0, "warnings were on screen")
    check(view.impact.sparks.spawned == 0, "low effects spawns no particles")
    check(view.impact.stops > 0, "low effects keeps the hitstop")
    root.remove_child(view)
    view.free()
    DirAccess.remove_absolute("user://c50_impact_settings.cfg")

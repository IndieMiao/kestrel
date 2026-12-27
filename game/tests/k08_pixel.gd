extends SceneTree
# KES-C-37 old-school pixel art in the game: every packed piece loads at its declared size,
# draws at the one whole-number art scale (nine-slice pieces too: each screen piece is its
# source times the scale, never stretched), mobs and the boss face the side of their nearest
# hero (mirrored when that is the right side, with a dead zone; guards and archers keep their
# gameplay facing) with the atlas pivot on the sim foot point, enemy attacks show the contact
# frame on the tick the telegraph lands, kills leave a corpse playing down, the pixel effects
# come from sim events and end after one cycle, low effects mode draws none of them while every
# warning layer still draws after the effects, effects over a live warning are dimmed and the
# warning's hatching is drawn again over them, and a
# missing background, icon or mob set falls back to the placeholder with one warning each while
# a battle runs on.
# KES-C-116: the chapter's stages are dungeons now (tests/c116_chapter.gd); the late-game crowd here is the field's, so this test
# runs on 0.5.0's field (each stage's dungeon block taken out, Content.field_stages, the fallback
# battle.json keeps).
#   godot --headless --path game --script res://tests/k08_pixel.gd
const PixelArt = preload("res://src/ui/pixel_art.gd")
const Content = preload("res://src/battle/battle_content.gd")
const MobSprites = preload("res://src/ui/mob_sprites.gd")
const PixelFx = preload("res://src/ui/pixel_fx.gd")
const HeroSprites = preload("res://src/ui/hero_sprites.gd")
const Ground = preload("res://src/battle/ground.gd")
const Upgrades = preload("res://src/battle/upgrades.gd")
const Finger = preload("res://tests/lib/scripted_finger.gd")
const LevelUp = preload("res://tests/lib/levelup.gd")
const MISSING := "res://tests/fixtures/pixel_art_missing.json"
var failures := 0
var follow: Dictionary

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

class FakeSim extends RefCounted:
    var cfg: Dictionary
    var heroes: Array = []
    var mobs: Array = []
    var tick_count := 0
    var boss_id := -1

func _initialize():
    run.call_deferred()

func run():
    follow = JSON.parse_string(FileAccess.get_file_as_string("res://data/follow.json"))
    for t in ["test_load", "test_scale", "test_nine", "test_mob_facing", "test_mob_foot", "test_mob_anim",
            "test_fx_events", "test_missing"]:
        call(t)
        print("K08P ran ", t)
    await test_view_fx()
    await test_missing_scene()
    print("K08_PIXEL failures=", failures)
    quit(1 if failures else 0)

func mob(id: int, unit: String, p: Vector2) -> Dictionary:
    return {"id": id, "unit": unit, "p": p, "facing": Vector2.LEFT, "hp": 10}

func fake(hero_at: Vector2) -> FakeSim:
    var s := FakeSim.new()
    s.cfg = follow
    s.heroes = [{"stats": {"id": "bruno"}, "p": hero_at}]
    return s

# ---- loading ----

func test_load():
    var art = PixelArt.new()
    check(art.warnings.is_empty(), "every required piece and mob set loads: %s" % [art.warnings])
    for id in art.cfg.required:
        check(art.has(str(id)), str(id) + " loaded")
    for id in art.items:
        var it: Dictionary = art.items[id]
        check(Vector2i(it.tex.get_size()) == Vector2i(it.size.x * int(it.frames), it.size.y), id + " strip matches its pack size")
    for u in ["goblin", "guard", "archer", "runner", "ogre", "shaman", "bomber"]:
        check(art.has_mob(u), u + " sprite set loaded")
    # Every unit battle.json fields has a set; the boss has its cast animation.
    var battle: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/battle.json"))
    for u in battle.units:
        check(art.has_mob(str(u)), "battle unit %s has a pixel set" % u)
    check(art.mobs.ogre.tex.has("cast"), "the boss set has its cast animation")
    for st in ["pine_01", "pine_02", "pine_03"]:
        var id: String = art.stage_bg(st)
        check(id != "" and Vector2(art.size(id)) * art.scale >= Vector2(720, 1280), st + " background covers the 720x1280 view at the art scale")

func test_scale():
    var art = PixelArt.new()
    var sp = HeroSprites.new()
    check(art.scale == 3 and int(sp.cfg.scale) == art.scale, "heroes and pixel art share one whole-number scale (x3)")
    check(Array(PixelArt.load_config().get("required", [])).size() >= 40, "required list in data/pixel_art.json")
    # Every effect scale stays a whole number inside [scale, scale_max].
    for id in art.items:
        if str(id).begins_with("fx."):
            for span in [0.0, 50.0, 200.0, 2000.0]:
                var k: int = art.scale_for(id, span)
                check(k >= art.scale and k <= int(art.cfg.fx.scale_max), "%s scale %d for span %d" % [id, k, span])
    # Hero draw rect is its region times the scale (no stretch, no mirror).
    var hs := FakeHeroSim.new()
    hs.cfg = follow
    hs.heroes = [{"stats": {"id": "bruno", "windup": 0.1}, "p": Vector2(360, 600), "target": -1, "returning": false}]
    sp.observe(hs, [])
    var d: Dictionary = sp.draw_info(hs, hs.heroes[0], Vector2(200.4, 500.6))
    check(d.rect.size == d.region.size * 3.0 and d.rect.position == d.rect.position.round(), "hero drawn x3 on whole pixels")

class FakeHeroSim extends RefCounted:
    var cfg: Dictionary
    var heroes: Array = []
    var mobs: Array = []
    var tick_count := 0
    var outcome := ""
    var center := Vector2(360, 900)
    func find_mob(_id: int):
        return null

func test_nine():
    var art = PixelArt.new()
    for name in art.cfg.nine:
        for r in [Rect2(100, 300, 520, 680), Rect2(90, 900, 260, 100), Rect2(30, 1134, 140, 110), Rect2(60, 26, 600, 96),
                Rect2(13, 17, 211, 97)]:
            var pieces: Array = art.nine_pieces(str(name), r)
            check(not pieces.is_empty(), "%s has nine-slice pieces" % name)
            var bound := Rect2()
            for i in range(pieces.size()):
                var pc: Dictionary = pieces[i]
                check(pc.dest.size == pc.src.size * float(art.scale) and pc.dest.position == pc.dest.position.round(),
                    "%s piece %d: source x%d on whole pixels, not stretched" % [name, i, art.scale])
                bound = pc.dest if i == 0 else bound.merge(pc.dest)
            # The frame fits the asked rect (snapped down to whole source pixels), centred.
            if int(art.cfg.nine[name][1]) + int(art.cfg.nine[name][3]) > 0:
                check(bound.size.x <= r.size.x and bound.size.y <= r.size.y and r.size.x - bound.size.x < art.scale * 2
                    and r.size.y - bound.size.y < art.scale * 2, "%s covers %s (got %s)" % [name, r, bound])
    check(art.nine_pieces("nothing", Rect2(0, 0, 100, 100)).is_empty(), "unknown piece: no pieces (caller keeps its placeholder)")

# ---- mobs ----

func test_mob_facing():
    var art = PixelArt.new()
    var ms = MobSprites.new(art)
    var s := fake(Vector2(600, 600))
    s.mobs = [mob(1, "goblin", Vector2(300, 600)), mob(2, "guard", Vector2(300, 700)), mob(3, "ogre", Vector2(360, 205))]
    ms.observe(s, [])
    check(ms.tracks[1].flip, "hero on the right: the goblin is mirrored to face right")
    check(ms.tracks[3].flip, "the boss faces the hero side too")
    check(not ms.tracks[2].flip, "a guard keeps its gameplay facing (shield to the left)")
    s.heroes[0].p = Vector2(100, 600)
    s.tick_count += 1
    ms.observe(s, [])
    check(not ms.tracks[1].flip, "hero moves to the left: the goblin faces left (unmirrored)")
    # Inside the dead zone the facing holds.
    var dz := float(art.cfg.mob_face_deadzone_px)
    s.heroes[0].p = Vector2(300 + dz * 0.5, 900)
    s.tick_count += 1
    ms.observe(s, [])
    check(not ms.tracks[1].flip, "hero right above / below inside the dead zone: facing holds")
    s.heroes[0].p = Vector2(300 + dz * 2.0, 900)
    s.tick_count += 1
    ms.observe(s, [])
    check(ms.tracks[1].flip, "past the dead zone it turns")
    s.mobs[1].facing = Vector2(1, 0.1)
    s.tick_count += 1
    ms.observe(s, [])
    check(ms.tracks[2].flip, "a guard turned right by the sim is drawn facing right")

func test_mob_foot():
    var art = PixelArt.new()
    var ms = MobSprites.new(art)
    for unit in ["goblin", "ogre"]:
        for hero_x in [100.0, 600.0]:
            var s := fake(Vector2(hero_x, 600))
            var m := mob(1, unit, Vector2(360, 600))
            s.mobs = [m]
            ms.observe(s, [])
            var foot := Ground.to_screen(follow, m.p) + Vector2(0.3, -0.2)
            var d: Dictionary = ms.draw_info(s, m, foot)
            var at = art.mobs[unit].atlas
            var left: float = d.rect.position.x     # mirrored: negative width, same left edge
            var px: float = at.pivot().x if not d.flip else at.cell().x - at.pivot().x
            var placed := Vector2(left + px * art.scale, d.rect.position.y + at.pivot().y * art.scale)
            check(absf(placed.x - foot.x) <= 0.5 and absf(placed.y - foot.y) <= 0.5,
                "%s (%s) pivot on the sim foot point: %s vs %s" % [unit, "mirrored" if d.flip else "plain", placed, foot])
            check(absf(d.rect.size.x) == d.region.size.x * art.scale and d.rect.size.y == d.region.size.y * art.scale,
                unit + " drawn x3")
            check((d.rect.size.x < 0) == d.flip, unit + " mirrored exactly when facing right")
            check(int(d.region.position.y) == 0, unit + " uses its one (W) row")

func test_mob_anim():
    var art = PixelArt.new()
    var ms = MobSprites.new(art)
    var s := fake(Vector2(600, 600))
    var m := mob(7, "goblin", Vector2(300, 600))
    s.mobs = [m]
    ms.observe(s, [])
    var at = art.mobs.goblin.atlas
    var end := 40
    s.tick_count = 1
    ms.observe(s, [{"type": "warn", "tick": 1, "target": 7, "end_tick": end}])
    var seen_attack := false
    for t in range(2, end + 1):
        s.tick_count = t
        ms.observe(s, [])
        var d: Dictionary = ms.draw_info(s, m, Vector2(300, 600))
        if d.anim == "attack":
            seen_attack = true
        if t == end:
            check(d.anim == "attack" and d.frame == int(at.meta.animations.attack.contact_frame) - 1,
                "the contact frame shows on the tick the telegraph lands (got %s %d)" % [d.anim, d.frame])
    check(seen_attack, "warn plays attack")
    for t in range(end + 1, end + 60):
        s.tick_count = t
        ms.observe(s, [])
    check(ms.tracks[7].anim == "idle", "attack ends back in idle")
    s.tick_count += 1
    ms.observe(s, [{"type": "damage", "tick": s.tick_count, "target": 7}])
    check(ms.tracks[7].anim == "hit", "a hit plays hit")
    # Killed: removed from the sim, a corpse plays down where it fell, then goes.
    s.mobs = []
    s.tick_count += 1
    ms.observe(s, [{"type": "kill", "tick": s.tick_count, "target": 7, "unit": "goblin"}])
    check(ms.corpses.size() == 1 and ms.corpses[0].p == m.p and not ms.tracks.has(7), "a kill leaves a corpse")
    var c: Dictionary = ms.corpses[0]
    var d: Dictionary = ms.corpse_info(c, s.tick_count, Vector2(300, 600))
    check(d.anim == "down" and d.alpha == 1.0, "the corpse plays down")
    s.tick_count += roundi(ms.corpse_sec("goblin") * 60) + 1
    ms.observe(s, [])
    check(ms.corpses.is_empty(), "the corpse is gone after down + linger")
    # The boss has its own death show: no corpse.
    s.mobs = [mob(9, "ogre", Vector2(360, 205))]
    s.boss_id = 9
    ms.observe(s, [])
    s.mobs = []
    s.tick_count += 1
    ms.observe(s, [{"type": "kill", "tick": s.tick_count, "target": 9, "unit": "ogre"}])
    check(ms.corpses.is_empty(), "no corpse for the boss (its death show draws it)")

# ---- effects ----

func test_fx_events():
    var art = PixelArt.new()
    var pfx = PixelFx.new(art)
    var sim := FxSim.new()
    sim.cfg = follow
    sim.heroes = [{"stats": {"id": "bruno", "melee": true}, "p": Vector2(360, 600)}]
    var ev := [
        {"type": "damage", "tick": 0, "source_id": "bruno", "tag": "normal", "impact": Vector2(300, 600), "crit": false},
        {"type": "damage", "tick": 0, "source_id": "bruno", "tag": "normal", "impact": Vector2(310, 600), "crit": true},
        {"type": "blast", "tick": 0, "pos": Vector2(400, 600), "radius": 120.0},
        {"type": "kill", "tick": 0, "target": 5},
        {"type": "level_up", "tick": 0},
        {"type": "boss_slam", "tick": 0, "parts": [{"shape": "circle", "center": Vector2(360, 400), "radius": 135.0}]},
        {"type": "up_fx", "tick": 0, "fx": "nova", "pos": Vector2(360, 600), "radius": 160.0},
    ]
    pfx.consume(sim, ev, {5: Vector2(200, 500)})
    var ids: Array = pfx.items.map(func(it): return it.id)
    for want in ["fx.hit_slash", "fx.hit_crit", "fx.bomb_blast", "fx.death_poof", "fx.coin_burst", "fx.level_up", "fx.boss_slam", "fx.aftershock_ring"]:
        check(ids.has(want), "event spawns " + want)
    for it in pfx.items:
        check(int(it.s) >= art.scale and int(it.s) <= int(art.cfg.fx.scale_max), it.id + " whole-number scale in range")
    var blast: Dictionary = pfx.items.filter(func(it): return it.id == "fx.bomb_blast")[0]
    check(art.size("fx.bomb_blast").x * int(blast.s) >= 120.0 * float(art.cfg.fx.area_span) or int(blast.s) == int(art.cfg.fx.scale_max),
        "an area effect is sized to its radius (area_span)")
    check(float(blast.a) == float(art.cfg.fx.area_alpha), "area effects are a little see-through")
    # One cycle, then gone (level_up loops in its pack).
    var longest := 0.0
    for it in pfx.items:
        longest = maxf(longest, art.duration(it.id))
    sim.tick_count = ceili(longest * 60) + 2
    pfx.consume(sim, [], {})
    check(pfx.items.is_empty(), "every event effect ends after one cycle")
    # Cap.
    var many: Array = []
    for i in range(400):
        many.append({"type": "damage", "tick": sim.tick_count, "source_id": "bruno", "tag": "normal", "impact": Vector2(i, 600), "crit": false})
    pfx.consume(sim, many, {})
    check(pfx.items.size() == int(art.cfg.fx.max_items), "at most fx.max_items live effects")

class FxSim extends RefCounted:
    var cfg: Dictionary
    var heroes: Array = []
    var mobs: Array = []
    var tick_count := 0
    var center := Vector2(360, 600)

func test_missing():
    var art = PixelArt.new(PixelArt.load_config(MISSING))
    var ids: Array = art.warnings.map(func(w): return w.id)
    check(not art.has("bg.pine_01") and ids.has("bg.pine_01") and ids.has("bg.pine_03"), "missing background pack: warned, has() false")
    check(ids.has("ui.icon_nothing") and not art.has("ui.icon_nothing"), "an icon missing from its pack is warned")
    check(not art.has_mob("goblin") and ids.has("mob.goblin") and art.has_mob("guard"), "a missing mob set is warned, the others load")
    check(art.stage_bg("pine_01") == "", "no background: the stage draws its placeholder ground")
    check(art.has("ui.panel") and art.has("fx.hit_slash"), "everything else still loads")

# ---- in the battle scene ----

func new_view(cfg_path := ""):
    var view = load("res://scenes/battle.tscn").instantiate()
    view.field_stages = true
    view.manual = true
    view.home_at_start = false   # KES-C-48: straight into 1-1
    view.save_dir = ""
    view.settings_path = "user://k08_pixel_settings.cfg"
    if cfg_path != "":
        view.pixel_art_path = cfg_path
    root.add_child(view)
    return view

func test_view_fx():
    DirAccess.remove_absolute("user://k08_pixel_settings.cfg")
    var view = new_view()
    var f = view.flow
    check(view.texture_filter == CanvasItem.TEXTURE_FILTER_NEAREST, "the battle view samples nearest")
    check(not f.low_fx, "full effects by default (ui.json low_fx_default)")
    # Late game on 1-2: everything evolved, a full field.
    f.new_run("pine_02")
    var s = f.sim
    s.field.cap = 24
    s.field.initial = 24
    for uid in s.bcfg.units:
        s.bcfg.units[uid].hp = float(s.bcfg.units[uid].hp) * 12.0
    s.goal_cfg.kills = 1000000
    s.up.xp = -1000000000
    for id in Upgrades.defs(s):
        Upgrades.grant(s, id, Upgrades.max_level(s))
    s.max_hp = 1000000
    s.team_hp = s.max_hp
    var most := 0
    var dimmed := 0
    var warned := 0
    for i in range(600):
        LevelUp.flow(f)
        Finger.active(s)
        view.tick(1.0 / 60)
        if i % 20 == 0:
            await process_frame
            most = maxi(most, view.fx_drawn)
            dimmed += view.fx_dimmed
            if s.warnings().any(func(w): return w.shape != "spawn"):
                warned += 1
    check(view.pfx.spawned > 200 and most >= 10, "late game: lots of pixel effects (spawned %d, up to %d at once)" % [view.pfx.spawned, most])
    check(warned > 0 and dimmed > 0, "effects over a live warning are dimmed (%d)" % dimmed)
    var order: Array = view.layer_log
    check(order.find("skills") < order.find("warn_outline") and order.find("danger_fill") < order.find("units"),
        "warning outlines draw after (over) the effects")
    # Low effects: same battle, no decorative effects drawn, warnings still drawn.
    check(f.press(f.layout("pause").get_center(), 0) == "pause", "pause")
    check(f.press(BattleFlowRect.of(f.ui.layout.panel_buttons.fx).get_center(), 0) == "fx" and f.low_fx, "pause panel turns low effects on")
    f.press(BattleFlowRect.of(f.ui.layout.panel_buttons.resume).get_center(), 0)
    var cf := ConfigFile.new()
    check(cf.load("user://k08_pixel_settings.cfg") == OK and cf.get_value("video", "low_fx", false) == true, "low effects saved in settings.cfg")
    var drawn := 0
    for i in range(120):
        LevelUp.flow(f)
        Finger.active(s)
        view.tick(1.0 / 60)
        if i % 10 == 0:
            await process_frame
            drawn += view.fx_drawn
            check(view.layer_log.has("warn_outline") and view.layer_log.has("danger_fill"),
                "low effects keeps every warning layer")
    check(drawn == 0, "low effects draws no decorative pixel effect (%d)" % drawn)
    for k in ["blast", "up_blast", "up_meteor", "up_nova", "lash"]:
        check(not view.DECOR_STROKES.has(k), "low effects keeps the %s range / landing ring" % k)
    # KES-C-50: the squad shield ring is decoration too (the amount shows as text and on the bar).
    check(view.DECOR_STROKES.has("slash") and view.DECOR_STROKES.has("puff") and view.DECOR_STROKES.has("shield"),
        "low effects drops decorative strokes")
    root.remove_child(view)
    view.free()
    # The switch survives a restart.
    var again = new_view()
    check(again.flow.low_fx, "low effects read back from settings.cfg")
    again.flow.set_low_fx(false)
    root.remove_child(again)
    again.free()

class BattleFlowRect:
    static func of(a: Array) -> Rect2:
        return Rect2(a[0], a[1], a[2], a[3])

func test_missing_scene():
    var view = new_view(MISSING)
    var f = view.flow
    check(not view.art.warnings.is_empty(), "the scene reports the missing pieces")
    for i in range(600):
        LevelUp.flow(f)
        Finger.active(f.sim)
        view.tick(1.0 / 60)
        if i % 60 == 0:
            await process_frame
    check(f.sim.tick_count >= 600 and view.draw_count > 0, "a battle runs and draws with pieces missing (placeholders)")
    check(f.sim.mobs.any(func(m): return m.unit == "goblin") or f.sim.kills > 0, "goblins (placeholder) are in the battle")
    root.remove_child(view)
    view.free()

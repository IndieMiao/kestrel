extends SceneTree
# K08a hero sprites: the four packed sets load from game/assets, foot pivots sit on the sim
# foot point, facing follows movement with hysteresis, sharp reversals step through the rows in
# between, attacks show the contact frame on the tick the sim lands the hit, team hits play
# "hit" on the covered heroes, a wiped team plays "down", rows are never mirrored, a hero whose
# atlas is deleted falls back to the placeholder with a warning while the battle runs on, and
# watching a battle with sprites leaves the sim results untouched.
# KES-C-37: the sets are the 32 px old-school ones (anchor 0.5, 0.94; 36 px cells), drawn at a
# whole-number scale; penny carries the one reviewed waiver.
#   godot --headless --path game --script res://tests/k08_sprites.gd
const HeroSprites = preload("res://src/ui/hero_sprites.gd")
const BattleSim = preload("res://src/battle/battle_sim.gd")
const BattleFlow = preload("res://src/ui/battle_flow.gd")
const Ground = preload("res://src/battle/ground.gd")
const Finger = preload("res://tests/lib/scripted_finger.gd")
const LevelUp = preload("res://tests/lib/levelup.gd")   # KES-C-32
const HEROES := ["bruno", "penny", "nick", "astra"]
const DIRS := ["S", "SW", "W", "NW", "N", "NE", "E", "SE"]
const FOOT_TOL := 2.0          # px on a 96 px figure; KES-C-37 scales it (and the 12 px band) with the figure size, like validate
const CONTENT := 32            # KES-C-37: the KES-C-36 old-school sets are 32 px, shown at sprites.json scale
var failures := 0
var follow: Dictionary

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

# Minimal stand-in for BattleSim: what HeroSprites reads, fully scripted by the test.
class FakeSim extends RefCounted:
    var cfg: Dictionary
    var heroes: Array = []
    var mobs: Array = []
    var tick_count := 0
    var outcome := ""
    var center := Vector2(360, 900)
    func find_mob(id: int):
        for m in mobs:
            if m.id == id:
                return m
        return null

func _initialize():
    run.call_deferred()

func run():
    follow = JSON.parse_string(FileAccess.get_file_as_string("res://data/follow.json"))
    for t in ["test_load", "test_foot_pivot", "test_eight_way_run", "test_sharp_turn", "test_hysteresis",
            "test_attack_contact", "test_cancel_and_skill", "test_team_hit", "test_down", "test_battle_contact",
            "test_sim_untouched", "test_no_config"]:
        call(t)
        print("K08 ran ", t)
    await test_fallback_scene()
    print("K08_SPRITES failures=", failures)
    quit(1 if failures else 0)

# ---- helpers ----

func fake(ids := ["bruno"]) -> FakeSim:
    var s := FakeSim.new()
    s.cfg = follow
    for i in range(ids.size()):
        s.heroes.append({"stats": {"id": ids[i], "windup": 0.1}, "p": Vector2(300 + 60 * i, 900), "target": -1,
            "returning": false})
    return s

func tick(sp, s, events := [], delta := 0.0):
    s.tick_count += 1
    for e in events:
        e["tick"] = s.tick_count
    sp.observe(s, events, delta)

# World step whose screen direction is `dir` (screen y is world y * y_scale).
func world_step(dir: String, px: float) -> Vector2:
    var v: Vector2 = Vector2.DOWN.rotated(deg_to_rad(45.0 * DIRS.find(dir)))
    return Vector2(v.x, v.y / float(follow.y_scale)) * px

# Foot point of an opaque figure in an image region, measured like tools/assets.py validate:
# lower edge of the lowest row with alpha >= 128, mean x of the opaque pixels in the 12 rows above.
func foot_of(img: Image, r: Rect2i, band := 12) -> Vector2:
    var bottom := -1
    for y in range(r.size.y - 1, -1, -1):
        for x in range(r.size.x):
            if img.get_pixel(r.position.x + x, r.position.y + y).a >= 0.5:
                bottom = y
                break
        if bottom >= 0:
            break
    var sx := 0.0
    var n := 0
    for y in range(maxi(0, bottom - band + 1), bottom + 1):
        for x in range(r.size.x):
            if img.get_pixel(r.position.x + x, r.position.y + y).a >= 0.5:
                sx += x + 0.5
                n += 1
    return Vector2(sx / maxf(1, n), bottom + 1)

func median(v: Array) -> float:
    var a := v.duplicate()
    a.sort()
    var n := a.size()
    return a[n / 2] if n % 2 else (a[n / 2 - 1] + a[n / 2]) * 0.5

# ---- tests ----

func test_load():
    var sp = HeroSprites.new()
    check(sp.warnings.is_empty(), "all sets load without warnings: %s" % [sp.warnings])
    for id in HEROES:
        check(sp.has(id), id + " sprite set loaded")
        if not sp.has(id):
            continue
        var at = sp.atlas(id)
        check(str(at.meta.review).begins_with("human:"), id + " metadata carries the review record")
        check(Array(at.directions()) == DIRS and at.meta.anchor == [0.5, 0.94] and at.cell() == Vector2i(CONTENT + 4, CONTENT + 4),
            id + " eight rows, 32 px cells with 2 px padding, foot anchor")
        for anim in sp.cfg.animations:
            var t: CanvasTexture = sp.sets[id].tex[anim]
            check(t.texture_filter == CanvasItem.TEXTURE_FILTER_NEAREST and t.diffuse_texture.get_size() ==
                Vector2(at.meta.animations[anim].atlas_px[0], at.meta.animations[anim].atlas_px[1]), id + " " + anim + " texture")
    check(sp.atlas("bruno").meta.get("accepted", []).is_empty(), "bruno's 32 px set needs no waiver")
    var acc: Array = sp.atlas("penny").meta.get("accepted", [])
    check(acc.size() == 1 and acc[0].code == "edge_pixels" and acc[0].field == "assets[0].rows[4].frames[3]",
        "penny's one reviewed waiver (idle.N frame 4 touches the top) is recorded in the metadata")
    check(int(sp.cfg.scale) == 3, "KES-C-37: heroes drawn at the art scale x3")

func test_foot_pivot():
    var sp = HeroSprites.new()
    var s := fake(HEROES)
    sp.observe(s, [])
    for h in s.heroes:
        var id: String = h.stats.id
        var at = sp.atlas(id)
        if at == null:
            continue
        # The view puts the pivot on the sim foot (rounded to whole pixels), unscaled and unmirrored.
        var foot: Vector2 = Ground.to_screen(follow, h.p) + Vector2(0.3, -0.4)
        var d: Dictionary = sp.draw_info(s, h, foot)
        var placed: Vector2 = d.rect.position + at.pivot() * float(sp.cfg.scale)
        check(absf(placed.x - foot.x) <= 0.5 and absf(placed.y - foot.y) <= 0.5, id + " pivot lands on the foot point")
        check(d.rect.size.x > 0 and d.rect.size.y > 0 and d.rect.size == d.region.size * float(sp.cfg.scale), id + " not mirrored")
        # Same rule as validate's foot_anchor: each idle / run row's median foot within 2 px.
        var worst := 0.0
        for anim in ["idle", "run"]:
            var img: Image = sp.sets[id].tex[anim].diffuse_texture.get_image()
            for dir in DIRS:
                var xs: Array = []
                var ys: Array = []
                for f in range(at.frame_count(anim)):
                    var p: Vector2 = foot_of(img, at.frame_rect(anim, dir, f), maxi(1, roundi(12.0 * CONTENT / 96.0)))
                    xs.append(p.x)
                    ys.append(p.y)
                var off: Vector2 = Vector2(median(xs), median(ys)) - at.pivot()
                worst = maxf(worst, maxf(absf(off.x), absf(off.y)))
        var tol := FOOT_TOL * CONTENT / 96.0
        check(worst <= tol + 0.001, "%s drawn row foot within %.2f px of the pivot in idle/run (worst %.2f)" % [id, tol, worst])
        print("K08_FOOT ", id, " worst=%.2f px" % worst)

func test_eight_way_run():
    for dir in DIRS:
        var sp = HeroSprites.new()
        var s := fake()
        var h: Dictionary = s.heroes[0]
        sp.observe(s, [])
        for i in range(12):
            h.p += world_step(dir, 6.0)
            tick(sp, s)
        var tr: Dictionary = sp.tracks.bruno
        check(tr.dir == dir and tr.anim == "run", "running %s faces %s (got %s %s)" % [dir, dir, tr.anim, tr.dir])
        var d: Dictionary = sp.draw_info(s, h, Ground.to_screen(follow, h.p))
        check(int(d.region.position.y) == DIRS.find(dir) * sp.atlas("bruno").cell().y and d.texture == sp.sets.bruno.tex.run, dir + " uses its own run row")
        var f0: int = d.frame
        for i in range(sp.ticks(float(sp.cfg.idle_after_sec)) + 1):
            tick(sp, s)
        check(tr.anim == "idle" and tr.dir == dir, "stopping after %s idles facing %s" % [dir, dir])
        check(f0 >= 0 and f0 < 8, "run frame in range")

func test_sharp_turn():
    var sp = HeroSprites.new()
    var s := fake()
    var h: Dictionary = s.heroes[0]
    sp.observe(s, [])
    for i in range(20):
        h.p += world_step("E", 6.0)
        tick(sp, s)
    check(sp.tracks.bruno.dir == "E", "running east")
    var seen: Array = ["E"]
    var ticks_to_w := -1
    for i in range(20):
        h.p += world_step("W", 6.0)
        tick(sp, s)
        var d: String = sp.tracks.bruno.dir
        if d != seen[-1]:
            seen.append(d)
        if d == "W" and ticks_to_w < 0:
            ticks_to_w = i + 1
        check(sp.tracks.bruno.anim == "run", "keeps running through the turn")
    var adjacent := true
    for k in range(1, seen.size()):
        var diff := posmod(DIRS.find(seen[k]) - DIRS.find(seen[k - 1]), 8)
        adjacent = adjacent and (diff == 1 or diff == 7)
    var step: int = sp.ticks(float(sp.cfg.turn_step_sec))
    check(seen.size() == 5 and seen[-1] == "W" and adjacent, "reversal E->W steps through three rows: %s" % [seen])
    check(ticks_to_w > 0 and ticks_to_w <= 1 + 4 * step, "reversal done within %d ticks (took %d)" % [1 + 4 * step, ticks_to_w])
    print("K08_TURN rows=", "->".join(seen), " ticks=", ticks_to_w)

func test_hysteresis():
    var sp = HeroSprites.new()
    var hy: float = sp.cfg.dir_hysteresis_deg
    var at := func(deg: float) -> Vector2: return Vector2.DOWN.rotated(deg_to_rad(deg))
    check(sp.octant(at.call(0.0)) == "S" and sp.octant(at.call(45.0)) == "SW" and sp.octant(at.call(-90.0)) == "E", "octants")
    check(sp.octant(at.call(22.5 + hy - 1.0), "S") == "S", "inside the hysteresis band keeps S")
    check(sp.octant(at.call(22.5 + hy + 1.0), "S") == "SW", "past the band turns to SW")
    check(sp.octant(at.call(24.0)) == "SW", "with no current row the nearest octant wins")

func test_attack_contact():
    var sp = HeroSprites.new()
    var s := fake()
    var h: Dictionary = s.heroes[0]
    s.mobs.append({"id": 7, "p": h.p + Vector2(70, 0)})
    h.target = 7
    sp.observe(s, [])
    tick(sp, s, [{"type": "attack_start", "hero": "bruno", "target": 7}])
    var t0: int = s.tick_count
    var tr: Dictionary = sp.tracks.bruno
    check(tr.anim == "attack" and tr.dir == "E", "attack snaps to face the target (got %s)" % tr.dir)
    var frames: Array = []
    var foot: Vector2 = Ground.to_screen(follow, h.p)
    frames.append(sp.draw_info(s, h, foot).frame)
    var windup: int = sp.ticks(0.1)
    while sp.tracks.bruno.anim == "attack" and s.tick_count < t0 + 60:
        tick(sp, s)
        if sp.tracks.bruno.anim == "attack":
            frames.append(sp.draw_info(s, h, foot).frame)
    var contact: int = int(sp.atlas("bruno").meta.animations.attack.contact_frame) - 1
    check(frames.size() > windup and frames[windup] == contact, "contact frame %d shows on the hit tick (frames %s)" % [contact + 1, frames])
    check(frames.slice(0, windup).all(func(f): return f < contact), "frames before the hit tick come before contact")
    check(frames[-1] == 7 and sp.tracks.bruno.anim == "idle", "attack plays to its last frame, then idles")
    var sorted_frames := frames.duplicate()
    sorted_frames.sort()
    check(frames == sorted_frames, "attack frames never go back")

func test_cancel_and_skill():
    var sp = HeroSprites.new()
    var s := fake()
    var h: Dictionary = s.heroes[0]
    s.mobs.append({"id": 3, "p": h.p + Vector2(0, -60)})
    sp.observe(s, [])
    tick(sp, s, [{"type": "attack_start", "hero": "bruno", "target": 3}])
    check(sp.tracks.bruno.anim == "attack" and sp.tracks.bruno.dir == "N", "attack north")
    tick(sp, s, [{"type": "return_start", "hero": "bruno"}])
    check(sp.tracks.bruno.anim == "idle", "forced return drops the swing")
    tick(sp, s, [{"type": "skill", "hero": "bruno", "target": 3}])
    check(sp.tracks.bruno.anim == "attack" and sp.tracks.bruno.windup == 0, "lead skill plays the attack")

func test_team_hit():
    var sp = HeroSprites.new()
    var s := fake(["bruno", "penny", "nick"])
    s.mobs.append({"id": 9, "p": Vector2(300, 700)})
    sp.observe(s, [])
    var penny: Dictionary = s.heroes[1]
    tick(sp, s, [{"type": "warn", "attack_id": "9:1", "shape": "circle", "center": penny.p, "radius": 40.0, "target": 9}])
    tick(sp, s, [{"type": "team_damage", "attack_id": "9:1", "target": 9, "damage": 8}])
    check(sp.tracks.penny.anim == "hit" and sp.tracks.bruno.anim != "hit" and sp.tracks.nick.anim != "hit",
        "only the hero inside the telegraph plays hit")
    # Runner line: the heroes along the charge path.
    tick(sp, s, [{"type": "warn", "attack_id": "9:3", "shape": "line", "from": Vector2(100, 900), "to": Vector2(700, 900),
        "half_width": 30.0, "target": 9}])
    s.mobs[0].p = Vector2(330, 900)
    tick(sp, s, [{"type": "team_damage", "attack_id": "9:3", "target": 9, "damage": 8}])
    check(sp.tracks.bruno.anim == "hit" and sp.tracks.nick.anim != "hit", "a charge hits the heroes it has passed")
    for i in range(30):
        tick(sp, s)
    check(sp.tracks.penny.anim == "idle" and sp.tracks.bruno.anim == "idle", "hit plays once")

func test_down():
    var sp = HeroSprites.new()
    var s := fake(["bruno", "penny"])
    sp.observe(s, [])
    tick(sp, s, [{"type": "battle_end", "result": "defeat", "reason": "time"}])
    check(sp.tracks.bruno.anim != "down", "time-out is not a wipe")
    s.outcome = ""
    tick(sp, s, [{"type": "battle_end", "result": "defeat", "reason": "hp"}])
    s.outcome = "defeat"
    check(sp.tracks.bruno.anim == "down" and sp.tracks.penny.anim == "down", "a wipe plays down on everyone")
    # The sim no longer ticks on the result screen; real time drives the fall to its last frame.
    var h: Dictionary = s.heroes[0]
    var foot: Vector2 = Ground.to_screen(follow, h.p)
    var first: int = sp.draw_info(s, h, foot).frame
    for i in range(60):
        sp.observe(s, [], 1.0 / 60.0)
    check(first == 0 and sp.draw_info(s, h, foot).frame == 7, "down plays on after the sim stops and holds the last frame")
    var s2 := fake(["bruno"])
    sp.observe(s2, [])
    check(sp.tracks.bruno.anim == "idle" and not sp.tracks.has("penny"), "a new battle resets the tracks")

# Real 1-1 with the scripted finger: every normal hit a sprite hero lands shows its contact frame
# on that tick, and every hero runs, attacks and faces several rows.
func test_battle_contact():
    var sp = HeroSprites.new()
    var sim = BattleSim.new()
    sp.observe(sim, [])
    var hits := {}
    var bad := 0
    var rows := {}
    var anims := {}
    while sim.outcome == "" and sim.tick_count < 6000:
        LevelUp.sim(sim)
        Finger.active(sim)
        sim.step()
        var ev: Array = sim.drain_events()
        sp.observe(sim, ev)
        for h in sim.heroes:
            var d: Dictionary = sp.draw_info(sim, h, Ground.to_screen(sim.cfg, h.p))
            rows[h.stats.id + d.dir] = true
            anims[h.stats.id + d.anim] = true
        for e in ev:
            # KES-C-101: a warrior's swing lands on the contact frame; a mage's or priest's normal
            # attack is a bolt released on it (hero_bolt), landing later.
            var src := ""
            if e.type == "damage" and e.tag == "normal" and sp.has(str(e.source_id)):
                var hs = sp._hero(sim, str(e.source_id))
                if str(hs.basic.get("delivery", "melee")) != "projectile":
                    src = str(e.source_id)
            elif e.type == "hero_bolt" and e.tag == "normal" and sp.has(str(e.hero)):
                src = str(e.hero)
            if src != "":
                var h = sp._hero(sim, src)
                var d: Dictionary = sp.draw_info(sim, h, Ground.to_screen(sim.cfg, h.p))
                hits[src] = int(hits.get(src, 0)) + 1
                if d.anim != "attack" or d.frame != 3:
                    bad += 1
    check(sim.outcome == "victory", "scripted 1-1 still wins with sprites watching")
    for id in ["bruno", "penny", "nick"]:
        check(int(hits.get(id, 0)) > 5, id + " landed normal hits")
        for a in ["idle", "run", "attack"]:
            check(anims.has(id + a), "%s played %s" % [id, a])
        check(DIRS.filter(func(d): return rows.has(id + d)).size() >= 5, id + " faced at least five rows")
    check(bad == 0, "every normal hit or bolt release drawn on the contact frame (%d off)" % bad)
    print("K08_CONTACT hits=", hits, " off=", bad, " ticks=", sim.tick_count)

# The sprites only read the sim: the same scripted run with and without them ends identically.
func test_sim_untouched():
    var out: Array = []
    for watch in [false, true]:
        var sp = HeroSprites.new()
        var sim = BattleSim.new()
        var log: Array = []
        while sim.outcome == "" and sim.tick_count < 6000:
            LevelUp.sim(sim)
            Finger.active(sim)
            sim.step()
            var ev: Array = sim.drain_events()
            if watch:
                sp.observe(sim, ev)
                for h in sim.heroes:
                    sp.draw_info(sim, h, Ground.to_screen(sim.cfg, h.p))
            for e in ev:
                log.append([int(e.tick), str(e.type)])
        out.append([sim.result(), log])
    check(out[0][0] == out[1][0] and out[0][1] == out[1][1], "result and event log identical with sprites watching")

# No data/sprites.json at all: every hero falls back with one warning each and the per-frame
# bookkeeping keeps running on the defaults.
func test_no_config():
    var sp = HeroSprites.new({})
    var s := fake(["bruno", "penny"])
    for i in range(20):
        s.heroes[0].p += world_step("E", 6.0)
        tick(sp, s)
    check(not sp.has("bruno") and not sp.has("penny"), "no config, no sprite sets")
    check(sp.warnings.map(func(w): return w.hero) == ["bruno", "penny"], "one warning per hero: %s" % [sp.warnings])
    check(sp.tracks.bruno.anim == "run" and sp.tracks.bruno.dir == "E", "tracks still follow the squad")

# Delete one hero's atlas: the scene still runs, that hero is drawn as the placeholder and a
# warning names it; the others keep their sprites.
func test_fallback_scene():
    var dir := "user://k08_assets"
    _wipe(dir)
    var cfg: Dictionary = HeroSprites.load_config()
    var heroes := {}
    for id in cfg.heroes:
        var src: String = str(cfg.heroes[id]).get_base_dir()
        DirAccess.make_dir_recursive_absolute(dir.path_join(id))
        for f in DirAccess.get_files_at(src):
            if f.ends_with(".import") or (id == "penny" and f.ends_with(".run.png")):
                continue
            DirAccess.copy_absolute(src.path_join(f), dir.path_join(id).path_join(f))
        heroes[id] = dir.path_join(id).path_join(str(cfg.heroes[id]).get_file())
    cfg.heroes = heroes
    var cfg_path := "user://k08_sprites.json"
    var fa := FileAccess.open(cfg_path, FileAccess.WRITE)
    fa.store_string(JSON.stringify(cfg))
    fa.close()
    DirAccess.remove_absolute("user://k08_settings.cfg")
    var view = load("res://scenes/battle.tscn").instantiate()
    view.save_dir = ""   # K06a: in-memory profile, never the player's save
    view.manual = true
    view.home_at_start = false   # KES-C-48: straight into 1-1
    view.settings_path = "user://k08_settings.cfg"
    view.sprites_path = cfg_path
    root.add_child(view)
    var sp = view.sprites
    check(not sp.has("penny") and sp.has("bruno") and sp.has("nick"), "penny falls back, the others keep sprites")
    check(sp.warnings.size() == 1 and sp.warnings[0].hero == "penny" and str(sp.warnings[0].reason).begins_with("missing atlas"),
        "one warning names penny's missing atlas: %s" % [sp.warnings])
    var n0: int = view.draw_count
    for i in range(240):
        view.tick(1.0 / 60.0)
        if i % 60 == 0:
            await process_frame
    await process_frame
    check(view.flow.sim.tick_count >= 240 and view.flow.overlay == "", "battle keeps running")
    check(view.draw_count > n0, "frames drawn with a mixed sprite / placeholder squad")
    check(view.flow.sim.kills > 0 or view.flow.sim.mobs.size() > 0, "battle state advances")
    view.free()
    _wipe(dir)
    DirAccess.remove_absolute(cfg_path)
    DirAccess.remove_absolute("user://k08_settings.cfg")

func _wipe(dir: String):
    if not DirAccess.dir_exists_absolute(dir):
        return
    for sub in DirAccess.get_directories_at(dir):
        for f in DirAccess.get_files_at(dir.path_join(sub)):
            DirAccess.remove_absolute(dir.path_join(sub).path_join(f))
        DirAccess.remove_absolute(dir.path_join(sub))
    DirAccess.remove_absolute(dir)

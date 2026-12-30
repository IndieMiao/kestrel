extends RefCounted
# K08a hero battle sprites. Loads the packed atlases listed in data/sprites.json (written by
# `tools/assets.py install`) and turns BattleSim hero state plus sim events into an animation,
# one of eight rows and a frame per hero. View-only: reads the sim, never writes to it.
# A hero whose set fails to load keeps the K03b geometric placeholder and is reported once
# through push_warning and `warnings`; the battle runs the same either way.
#
# Animation priority: down (KES-C-59: this hero's own HP reached 0; up again on hero_revive)
# > attack (attack_start or lead skill, played to its last frame) > hit (a team_damage on this
# hero) > run / idle (foot
# movement measured on each observe). Facing: an attack snaps to its target; movement faces the
# screen-space velocity with a little hysteresis at octant borders; standing with a locked
# target faces it. Movement turns step one octant per turn_step_sec along the shorter side, so a
# sharp reversal passes through the rows in between instead of popping. Rows are never mirrored:
# the shield stays on the hand the art put it on.
# Attack timing (docs/06): the sim's windup ticks are mapped onto frames 1..contact, so the
# contact frame shows on the tick the sim lands the hit; the rest plays at the atlas fps.
const AnimAtlas = preload("res://src/anim_atlas.gd")
const Ground = preload("res://src/battle/ground.gd")
const BattleSim = preload("res://src/battle/battle_sim.gd")   # KES-C-31: in_danger for any warning shape
const CONFIG_PATH := "res://data/sprites.json"
const DIRS := ["S", "SW", "W", "NW", "N", "NE", "E", "SE"]
const NO_TARGET := -1
# Used when data/sprites.json is missing or partial: every hero then falls back with a warning
# and the per-frame bookkeeping still has its numbers.
const DEFAULTS := {"heroes": {}, "animations": ["idle", "run", "attack", "hit", "down"], "scale": 1,
    "start_dir": "S", "run_speed_min": 40, "idle_after_sec": 0.1, "turn_step_sec": 0.033,
    "dir_hysteresis_deg": 8, "baked_shadow": []}

var cfg: Dictionary
var hz := 60
var sets := {}             # hero id -> {"atlas": AnimAtlas, "tex": {anim: CanvasTexture}}
var warnings: Array = []   # [{"hero", "reason"}], one per hero that fell back
var tracks := {}           # hero id -> animation state, see _track()
var _sim = null
var _tells := {}           # attack_id -> warn event, to find the heroes a team hit covered
var _end_sec := 0.0        # real seconds since the battle ended (the sim stops ticking then)

static func load_config(path := CONFIG_PATH) -> Dictionary:
    var data = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null
    return data if data is Dictionary else {}

# config: parsed data/sprites.json; null reads the default file.
func _init(config = null, tick_hz := 60):
    cfg = DEFAULTS.merged(load_config() if config == null else config, true)
    hz = tick_hz
    for id in cfg.get("heroes", {}):
        _load(str(id), str(cfg.heroes[id]))

func ticks(sec: float) -> int:
    return maxi(1, roundi(sec * hz))

func has(id: String) -> bool:
    return sets.has(id)

func atlas(id: String):
    return sets[id].atlas if sets.has(id) else null

# ---- loading ----

func _load(id: String, path: String):
    var at = AnimAtlas.new()
    var reason := ""
    var tex := {}
    if not at.load_file(path):
        reason = at.error
    elif Array(at.directions()) != DIRS:
        reason = "rows are not " + ",".join(DIRS)
    for anim in cfg.animations:
        if reason != "":
            break
        if not at.has_anim(anim):
            reason = "no " + anim + " animation"
            break
        var file: String = at.atlas_path(anim)
        if not FileAccess.file_exists(file):
            reason = "missing atlas " + file
            break
        # Read the bytes ourselves: the PNGs ship as importer="keep" files, not imported textures.
        var img := Image.new()
        if img.load_png_from_buffer(FileAccess.get_file_as_bytes(file)) != OK:
            reason = "unreadable atlas " + file
            break
        var a: Dictionary = at.meta.animations[anim]
        if img.get_size() != Vector2i(int(a.atlas_px[0]), int(a.atlas_px[1])):
            reason = "atlas size %s != %s in %s" % [img.get_size(), a.atlas_px, file]
            break
        var ct := CanvasTexture.new()
        ct.diffuse_texture = ImageTexture.create_from_image(img)
        ct.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
        tex[anim] = ct
    if reason == "":
        sets[id] = {"atlas": at, "tex": tex}
    else:
        _warn(id, reason)

func _warn(id: String, reason: String):
    for w in warnings:
        if w.hero == id:
            return
    warnings.append({"hero": id, "reason": reason})
    push_warning("K08 sprites: %s falls back to the placeholder: %s" % [id, reason])

# ---- state ----

func _track(id: String, foot: Vector2, now: int) -> Dictionary:
    if not tracks.has(id):
        var d := str(cfg.get("start_dir", "S"))
        tracks[id] = {"anim": "idle", "t0": now, "windup": 0, "dir": d, "want": d, "turn_tick": now,
            "foot": foot, "seen": now, "moving": false, "still": 0, "vel": Vector2.ZERO}
    return tracks[id]

func now_tick(sim) -> int:
    return int(sim.tick_count) + (int(floor(_end_sec * hz)) if sim.outcome != "" else 0)

# Feed every batch of sim events (in order) and call once per view frame; real_delta keeps the
# defeat and idle loops moving on the result screen after the sim has stopped.
func observe(sim, events: Array, real_delta := 0.0):
    if not is_same(sim, _sim):
        _sim = sim
        tracks.clear()
        _tells.clear()
        _end_sec = 0.0
    if sim.outcome != "":
        _end_sec += real_delta
    var now := now_tick(sim)
    for h in sim.heroes:
        var id: String = h.stats.id
        if not sets.has(id) and not cfg.get("heroes", {}).has(id):
            _warn(id, "no sprite set in data/sprites.json")
        _track(id, Ground.to_screen(sim.cfg, h.p), now)
    for e in events:
        _event(sim, e)
    for h in sim.heroes:
        _update(sim, h, now)

func _event(sim, e: Dictionary):
    var t := int(e.tick)
    match str(e.type):
        "warn":
            _tells[e.attack_id] = e
        "attack_start":
            var h = _hero(sim, str(e.hero))
            if h != null:
                _play(str(e.hero), "attack", t, ticks(float(h.stats.windup)))
                _face_mob(sim, h, int(e.target), true)
        "prop_swing":
            # KES-C-132: a normal attack at a prop: the attack row, facing the prop.
            var h = _hero(sim, str(e.hero))
            if h != null and tracks.has(str(e.hero)):
                _play(str(e.hero), "attack", t, int(e.get("windup", 0)))
                var v: Vector2 = Ground.to_screen(sim.cfg, e.at) - Ground.to_screen(sim.cfg, h.p)
                if v.length() > 1.0:
                    tracks[str(e.hero)].want = octant(v, tracks[str(e.hero)].want)
                    tracks[str(e.hero)].dir = tracks[str(e.hero)].want
        "skill":
            var tr = tracks.get(str(e.hero))
            if tr != null and tr.anim != "attack" and tr.anim != "down":
                _play(str(e.hero), "attack", t, 0)
                var h = _hero(sim, str(e.hero))
                if h != null:
                    _face_mob(sim, h, int(e.get("target", NO_TARGET)), true)
        "attack_cancel", "return_start":
            var tr = tracks.get(str(e.hero))
            if tr != null and tr.anim == "attack":
                _play(str(e.hero), "idle", t, 0)
        "team_damage":
            for id in ([str(e.hero)] if e.has("hero") else covered(sim, e)):
                var tr = tracks.get(id)
                if tr != null and tr.anim != "attack" and tr.anim != "down":
                    _play(id, "hit", t, 0)
        "hero_down":
            if tracks.has(str(e.hero)):
                _play(str(e.hero), "down", t, 0)
        "hero_revive":
            if tracks.has(str(e.hero)):
                _play(str(e.hero), "idle", t, 0)
        "battle_end":
            # docs/06: down only when the whole team falls, not on time-out or quitting; a
            # hero already lying keeps its last frame.
            if str(e.result) == "defeat" and str(e.reason) == "hp":
                for id in tracks:
                    if tracks[id].anim != "down":
                        _play(id, "down", t, 0)

func _hero(sim, id: String):
    for h in sim.heroes:
        if h.stats.id == id:
            return h
    return null

func _play(id: String, anim: String, t: int, windup: int):
    var tr: Dictionary = tracks[id]
    tr.anim = anim
    tr.t0 = t
    tr.windup = windup

# Heroes whose foot was inside the telegraph that just hurt the team (the sim checks any hero
# foot), else the hero nearest to the attacker.
func covered(sim, e: Dictionary) -> Array:
    var out: Array = []
    var tell = _tells.get(e.get("attack_id", ""))
    var m = sim.find_mob(int(e.target))
    if tell != null:
        for h in sim.heroes:
            var inside := false
            if tell.shape == "line":
                # The sim sweeps only this tick's stretch of the charge; without unit data (or once
                # the charger is gone) use the path so far.
                var end: Vector2 = m.p if m != null else tell.to
                var start: Vector2 = tell.from
                if m != null and sim.has_method("charge_speed"):
                    var back: Vector2 = end - tell.dir * float(sim.charge_speed(m)) / hz   # KES-C-97: the runner row's charge
                    if back.distance_to(end) < tell.from.distance_to(end):
                        start = back
                var q := Geometry2D.get_closest_point_to_segment(h.p, start, end)
                inside = h.p.distance_to(q) <= float(tell.half_width)
            else:
                # Circles, KES-C-31 multi-area boss skills and whole-field warnings (safe circles out).
                inside = BattleSim.in_danger(tell, h.p)
            if inside:
                out.append(h.stats.id)
    if out.is_empty() and not sim.heroes.is_empty():
        var from: Vector2 = m.p if m != null else (tell.get("center", tell.get("from", sim.center)) if tell != null else sim.center)
        var best = sim.heroes[0]
        for h in sim.heroes:
            if h.p.distance_to(from) < best.p.distance_to(from):
                best = h
        out.append(best.stats.id)
    return out

func _face_mob(sim, h: Dictionary, target: int, snap: bool):
    var m = sim.find_mob(target) if target != NO_TARGET else null
    if m == null or m.p == h.p:
        return
    var tr: Dictionary = tracks[h.stats.id]
    var v: Vector2 = Ground.to_screen(sim.cfg, m.p) - Ground.to_screen(sim.cfg, h.p)
    tr.want = octant(v, tr.want)
    if snap:
        tr.dir = tr.want

func _update(sim, h: Dictionary, now: int):
    var id: String = h.stats.id
    var tr: Dictionary = tracks[id]
    var foot: Vector2 = Ground.to_screen(sim.cfg, h.p)
    var elapsed: int = now - int(tr.seen)
    if elapsed > 0:
        tr.vel = (foot - tr.foot) * float(hz) / float(elapsed)
        tr.moving = tr.vel.length() >= float(cfg.run_speed_min)
        tr.still = 0 if tr.moving else int(tr.still) + elapsed
    tr.foot = foot
    tr.seen = now
    if (tr.anim == "attack" or tr.anim == "hit") and done(id, now):
        _play(id, "idle", now, 0)
    if tr.anim == "idle" or tr.anim == "run":
        var run: bool = tr.moving or (tr.anim == "run" and int(tr.still) < ticks(float(cfg.idle_after_sec)))
        var want := "run" if run else "idle"
        if want != tr.anim:
            _play(id, want, now, 0)
    if tr.anim == "down":
        return
    if tr.anim == "attack":
        _face_mob(sim, h, int(h.target), true)
    elif tr.moving:
        tr.want = octant(tr.vel, tr.want)
    elif h.target != NO_TARGET:
        _face_mob(sim, h, int(h.target), false)
    _turn(tr, now)

# One octant per turn_step_sec toward the wanted row, along the shorter side.
func _turn(tr: Dictionary, now: int):
    var step := ticks(float(cfg.turn_step_sec))
    if tr.dir == tr.want:
        tr.turn_tick = now
        return
    while tr.dir != tr.want and int(tr.turn_tick) <= now:
        var a := DIRS.find(tr.dir)
        var b := DIRS.find(tr.want)
        var diff := posmod(b - a, 8)
        tr.dir = DIRS[posmod(a + (1 if diff <= 4 else -1), 8)]
        tr.turn_tick = int(tr.turn_tick) + step

# Row for a screen-space vector (y down, S faces the viewer). Keeps `current` until the vector
# leaves its 45° sector by more than dir_hysteresis_deg.
func octant(v: Vector2, current := "") -> String:
    var deg := rad_to_deg(atan2(v.y, v.x)) - 90.0
    var i := DIRS.find(current)
    if i >= 0 and absf(wrapf(deg - i * 45.0, -180.0, 180.0)) <= 22.5 + float(cfg.dir_hysteresis_deg):
        return current
    return DIRS[posmod(roundi(deg / 45.0), 8)]

# ---- timing ----

# Seconds into the current animation. Attacks with a windup run frames 1..contact over the
# windup ticks, then the atlas fps.
func anim_time(id: String, now: int) -> float:
    var tr: Dictionary = tracks[id]
    var t := float(now - int(tr.t0)) / hz
    if tr.anim == "attack" and int(tr.windup) > 0 and sets.has(id):
        var w := float(tr.windup) / hz
        var c: float = sets[id].atlas.contact_time("attack")
        return t * c / w if t < w else c + (t - w)
    return t

func done(id: String, now: int) -> bool:
    var tr: Dictionary = tracks[id]
    if not sets.has(id):
        return true
    var a: Dictionary = sets[id].atlas.meta.animations[tr.anim]
    return anim_time(id, now) >= float(a.duration_s)

# What to draw for hero h whose foot is at screen point `foot`: texture, atlas region and the
# screen rect that puts the atlas pivot (the foot) on `foot`, rounded to whole pixels.
func draw_info(sim, h: Dictionary, foot: Vector2) -> Dictionary:
    if not is_same(sim, _sim):
        observe(sim, [])     # a retry drew before the next tick: start clean tracks
    var id: String = h.stats.id
    var at = sets[id].atlas
    var now := now_tick(sim)
    var tr: Dictionary = _track(id, foot, now)
    var frame: int = at.frame_at(tr.anim, anim_time(id, now))
    var region := Rect2(at.frame_rect(tr.anim, tr.dir, frame))
    var s := float(cfg.scale)
    return {"texture": sets[id].tex[tr.anim], "region": region, "anim": tr.anim, "dir": tr.dir, "frame": frame,
        "rect": Rect2((foot - at.pivot() * s).round(), region.size * s)}

func baked_shadow(id: String) -> bool:
    return cfg.get("baked_shadow", []).has(id)

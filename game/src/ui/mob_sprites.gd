extends RefCounted
# KES-C-37 mob and boss sprites. The KES-C-36 sets only face left (W row); a mob faces the
# side its nearest hero is on (C-29#16) and is drawn mirrored when that is the right side,
# with a dead zone (mob_face_deadzone_px) so it does not flicker when a hero passes right
# above or below it. Guards and archers (mob_facing_units) keep their gameplay facing
# instead (the shield side, the aimed shot), by the sign of its x.
#
# Animation from sim events, view-only (never writes the sim):
#   warn (its own telegraph)  -> attack, timed so the contact frame shows on the tick the
#                                 telegraph lands (idle until then)
#   mob_basic (KES-C-90)      -> attack the same way, the contact frame on the tick the normal
#                                 attack lands (physical) or the bolt leaves (magic)
#   damage on it              -> hit, unless it is attacking
#   boss_summon / boss_phase  -> cast (boss sets that have it), else attack
#   kill                      -> a corpse plays down where it fell, then fades over corpse_linger_sec
#   mob_ward (KES-C-131)      -> attack (the shaman raising its staff)
#   bone_rise (KES-C-131)     -> rise: the down row backwards (the skeleton standing up from its
#                                 pile); the pile itself (pile_info) plays down and holds its last frame
# Everything else idles. The foot pivot of the atlas sits on the sim foot point.
const Ground = preload("res://src/battle/ground.gd")

var art
var hz := 60
var tracks := {}          # mob id -> {"unit", "anim", "t0", "flip", "p"}
var corpses: Array = []   # {"unit", "p", "t0", "flip"}
var pile_flip := {}       # KES-C-131: skeleton id -> its facing when it fell (the pile keeps it)
var _sim = null

func _init(pixel_art, tick_hz := 60):
    art = pixel_art
    hz = tick_hz

func ticks(sec: float) -> int:
    return maxi(1, roundi(sec * hz))

func has(unit: String) -> bool:
    return art.has_mob(unit)

func _atlas(unit: String):
    return art.mobs[unit].atlas

func _track(m: Dictionary, now: int) -> Dictionary:
    if not tracks.has(m.id):
        tracks[m.id] = {"unit": str(m.unit), "anim": "idle", "t0": now, "flip": false, "p": m.p}
    return tracks[m.id]

func observe(sim, events: Array):
    if not is_same(sim, _sim):
        _sim = sim
        tracks.clear()
        corpses.clear()
        pile_flip.clear()
    var now: int = sim.tick_count
    for m in sim.mobs:
        _track(m, now)
    for e in events:
        var t := int(e.tick)
        match str(e.type):
            "warn", "mob_basic":
                var tr = tracks.get(e.get("target", -1))
                if tr != null and has(tr.unit):
                    var c: float = _atlas(tr.unit).contact_time("attack")
                    tr.anim = "attack"
                    tr.t0 = maxi(t, int(e.end_tick) - ceili(maxf(c, 0.0) * hz))
            "damage":
                var tr = tracks.get(e.get("target", -1))
                if tr != null and tr.anim != "attack" and tr.anim != "cast" and tr.anim != "rise":
                    tr.anim = "hit"
                    tr.t0 = t
            "mob_ward":
                var tr = tracks.get(e.get("target", -1))
                if tr != null and has(tr.unit):
                    tr.anim = "attack"
                    tr.t0 = t
            "bone_pile":
                var tr = tracks.get(e.get("target", -1))
                pile_flip[e.get("target", -1)] = tr.flip if tr != null else false
            "bone_rise":
                var m = sim.find_mob(int(e.get("target", -1)))
                if m != null and has(str(m.unit)):
                    var tr := _track(m, now)
                    tr.anim = "rise"
                    tr.t0 = t
            "boss_summon", "boss_phase":
                var tr = tracks.get(e.get("target", -1))
                if tr != null and has(tr.unit):
                    tr.anim = "cast" if art.mobs[tr.unit].tex.has("cast") else "attack"
                    tr.t0 = t
            "kill":
                var tr = tracks.get(e.get("target", -1))
                # The boss has its own death show (sim.boss_death), drawn by the view.
                if tr != null and e.get("target", -1) != sim.get("boss_id"):
                    corpses.append({"unit": tr.unit, "p": tr.p, "t0": t, "flip": tr.flip})
                tracks.erase(e.get("target", -1))
    var alive := {}
    for m in sim.mobs:
        alive[m.id] = true
        var tr: Dictionary = tracks[m.id]
        tr.p = m.p
        tr.flip = _facing_right(sim, m, tr.flip)
        if (tr.anim == "hit" or tr.anim == "attack" or tr.anim == "cast" or tr.anim == "rise") and has(tr.unit) and now >= int(tr.t0) \
                and float(now - int(tr.t0)) / hz >= float(_atlas(tr.unit).meta.animations["down" if tr.anim == "rise" else tr.anim].duration_s):
            tr.anim = "idle"
            tr.t0 = now
    for id in tracks.keys():
        if not alive.has(id):
            tracks.erase(id)
    corpses = corpses.filter(func(c): return has(c.unit) and float(now - int(c.t0)) / hz < corpse_sec(c.unit))

func corpse_sec(unit: String) -> float:
    return float(_atlas(unit).meta.animations.down.duration_s) + float(art.cfg.corpse_linger_sec)

# true = mirrored (facing right).
func _facing_right(sim, m: Dictionary, current: bool) -> bool:
    if art.cfg.mob_facing_units.has(str(m.unit)) and m.has("facing") and absf(float(m.facing.x)) > 0.2:
        return float(m.facing.x) > 0.0
    if sim.heroes.is_empty():
        return current
    var best = sim.heroes[0]
    for h in sim.heroes:
        if h.p.distance_squared_to(m.p) < best.p.distance_squared_to(m.p):
            best = h
    var dx: float = Ground.to_screen(sim.cfg, best.p).x - Ground.to_screen(sim.cfg, m.p).x
    if absf(dx) <= float(art.cfg.mob_face_deadzone_px):
        return current
    return dx > 0.0

# Texture, region and screen rect (foot pivot on `foot`, whole pixels; mirrored = negative
# width, position still the left edge) for mob m; anim/frame/flip for tests.
func draw_info(sim, m: Dictionary, foot: Vector2) -> Dictionary:
    var now: int = sim.tick_count
    var tr: Dictionary = _track(m, now)
    var anim: String = tr.anim
    var t := float(now - int(tr.t0)) / hz
    if t < 0.0:
        anim = "idle"
        t = float(now) / hz
    return _info(str(m.unit), anim, t, tr.flip, foot)

func corpse_info(c: Dictionary, now: int, foot: Vector2) -> Dictionary:
    var d := _info(str(c.unit), "down", float(now - int(c.t0)) / hz, c.flip, foot)
    var down_s: float = float(_atlas(c.unit).meta.animations.down.duration_s)
    d["alpha"] = clampf(1.0 - (float(now - int(c.t0)) / hz - down_s) / maxf(0.01, float(art.cfg.corpse_linger_sec)), 0.0, 1.0)
    return d

# KES-C-131: a bone pile (sim.piles entry): the down row from when it fell, its last frame held.
func pile_info(pl: Dictionary, now: int, foot: Vector2) -> Dictionary:
    return _info(str(pl.unit), "down", float(now - int(pl.start_tick)) / hz, bool(pile_flip.get(pl.id, false)), foot)

# The boss down animation for the KES-C-31 death show, k = 0..1 through the show.
func down_info(unit: String, t: float, flip: bool, foot: Vector2) -> Dictionary:
    return _info(unit, "down", t, flip, foot)

func _info(unit: String, anim: String, t: float, flip: bool, foot: Vector2) -> Dictionary:
    var at = _atlas(unit)
    var shown := anim
    if anim == "rise":
        shown = "down"      # KES-C-131: standing up from the pile, the down row backwards
    var frame: int = at.frame_at(shown, t)
    if anim == "rise":
        frame = at.frame_count("down") - 1 - frame
    anim = shown
    var region := Rect2(at.frame_rect(anim, "W", frame))
    var s := float(art.scale)
    var pivot: Vector2 = at.pivot()
    var x := foot.x - pivot.x * s
    if flip:
        x = foot.x - (region.size.x - pivot.x) * s
    var rect := Rect2(Vector2(x, foot.y - pivot.y * s).round(), region.size * s)
    if flip:
        rect.size.x = -rect.size.x      # Godot mirrors a negative width in place: same left edge
    return {"texture": art.mobs[unit].tex[anim], "region": region, "rect": rect, "anim": anim, "frame": frame,
        "flip": flip, "alpha": 1.0}

extends RefCounted
# KES-C-50 pixel particles: sparks, debris chunks, embers, dust and shockwave rings spawned by
# src/ui/impact.gd from sim events. View-only. Every particle is a square of whole art pixels
# (pixel_art.json scale) in a kestrel32 colour, drawn on the art-pixel grid; motion is a closed
# form of its age, so particles cost nothing to update. Ages run on Impact.clock (real seconds
# while fighting): a burst keeps flying through the hitstop that holds the battle, and stops
# while a panel is open. Rings are pixel polylines on the ground ellipse.
#
# Particle: {k, p (ground), off (screen start offset), v (screen px/s), vz (up px/s), g (px/s2),
#   t0 (clock sec), life (sec), s (art px), c (Color), trail, bounce}
# Ring: {p (ground), r0, r1 (ground px), t0 (clock sec), life, c, w (art px)}
# Star: {p (ground), dy, r (art px), t0, life, c}: the impact flash, a pixel cross that
#   shrinks to nothing over its short life (white core, tier colour arms).
var cfg: Dictionary          # impact.json particles
var px := 3                  # art pixel in screen px
var hz := 60
var items: Array = []
var rings: Array = []
var stars: Array = []
var spawned := 0             # particles ever spawned (tests)
var rng := RandomNumberGenerator.new()

func _init(particles_cfg: Dictionary, art_px := 3, tick_hz := 60):
    cfg = particles_cfg
    px = maxi(1, art_px)
    hz = tick_hz
    rng.seed = 5050

func clear():
    items.clear()
    rings.clear()
    stars.clear()

func reseed(s: int):
    rng.seed = s

func _range(a: Array) -> float:
    return rng.randf_range(float(a[0]), float(a[1]))

func _color(cols: Array) -> Color:
    return Color(str(cols[rng.randi() % cols.size()]))

# n particles of one kind at ground point p, lifted dy screen px. dir: preferred screen
# direction (ZERO = all round); spread: radians around dir. cols overrides the kind colours.
func emit(kind: String, n: int, p: Vector2, t: float, dy := -20.0, cols: Array = [], radius := 0.0,
        dir := Vector2.ZERO, spread := PI):
    var k: Dictionary = cfg.kinds.get(kind, {})
    if k.is_empty() or n <= 0:
        return
    var palette: Array = cols if not cols.is_empty() else k.colors
    # Density control: on a busy field every burst throws half as many (rounded up).
    if items.size() >= int(cfg.get("busy", cfg.max)):
        n = (n + 1) / 2
    for i in range(n):
        var ang := rng.randf() * TAU
        if dir != Vector2.ZERO:
            ang = dir.angle() + rng.randf_range(-spread, spread)
        var d := Vector2(cos(ang), sin(ang))
        var sp := _range(k.speed)
        var it := {"k": kind, "p": p, "off": Vector2(0, dy), "t0": t, "life": _range(k.life), "s": int(k.size),
            "c": _color(palette), "trail": bool(k.get("trail", false)), "vz": 0.0, "g": 0.0, "bounce": 0.0}
        match kind:
            "chunk":
                it.v = Vector2(d.x, d.y * 0.5) * sp
                it.vz = _range(k.up)
                it.g = float(cfg.gravity)
                it.bounce = float(k.get("bounce", 0.0))
                it.off = Vector2(0, 0)
                it.z0 = -dy
            "ember":
                it.v = Vector2(d.x, d.y * 0.4) * sp
                it.vz = _range(k.rise)
            "dust":
                # Starts on the rim of the area (radius) and rolls outward on the ground.
                it.off = Vector2(d.x * radius, d.y * radius * 0.5)
                it.v = Vector2(d.x, d.y * 0.5) * sp
            _:
                it.v = d * sp
        items.append(it)
        spawned += 1
    var cap := int(cfg.max)
    if items.size() > cap:
        items = items.slice(items.size() - cap)

func ring(p: Vector2, r0: float, r1: float, t: float, life: float, col: Color, w := 1):
    rings.append({"p": p, "r0": r0, "r1": r1, "t0": t, "life": life, "c": col, "w": w})
    var cap := int(cfg.max_rings)
    if rings.size() > cap:
        rings = rings.slice(rings.size() - cap)

func star(p: Vector2, dy: float, r: int, t: float, life: float, col: Color):
    stars.append({"p": p, "dy": dy, "r": r, "t0": t, "life": life, "c": col})
    var cap := int(cfg.get("max_stars", 32))
    if stars.size() > cap:
        stars = stars.slice(stars.size() - cap)

# Arm length (art px) of a star at age t: full, then shrinking in whole pixels.
static func star_at(it: Dictionary, t: float) -> int:
    var u := clampf(t / maxf(0.001, float(it.life)), 0.0, 1.0)
    return int(ceil(float(it.r) * (1.0 - u * u)))

func prune(now: float):
    stars = stars.filter(func(it): return now - float(it.t0) < float(it.life))
    items = items.filter(func(it): return now - float(it.t0) < float(it.life))
    rings = rings.filter(func(it): return now - float(it.t0) < float(it.life))

# Screen offset (from the ground point's screen position) of a particle at age t sec.
static func offset_at(it: Dictionary, t: float) -> Vector2:
    var life: float = maxf(0.001, float(it.life))
    var u := clampf(t / life, 0.0, 1.0)
    var o: Vector2 = it.off
    match str(it.k):
        "chunk":
            # Thrown up from the hit height, lands, one smaller hop, then slides to a stop.
            var g: float = it.g
            var z0: float = it.z0
            var vz: float = it.vz
            var tl := (vz + sqrt(vz * vz + 2.0 * g * z0)) / g
            var z := 0.0
            var slide := t
            if t < tl:
                z = z0 + vz * t - 0.5 * g * t * t
            else:
                var v2 := (g * tl - vz) * float(it.bounce)
                var tb := t - tl
                z = maxf(0.0, v2 * tb - 0.5 * g * tb * tb)
                slide = tl + tb * 0.4
            return o + it.v * slide + Vector2(0, -z)
        "ember":
            return o + it.v * t * (1.0 - 0.5 * u) + Vector2(0, -float(it.vz) * t)
        _:
            # Sparks and dust slow down over their life.
            return o + it.v * t * (1.0 - 0.5 * u)

# 1 for most of the life, then steps down (pixel-style fade, three levels).
static func alpha_at(it: Dictionary, t: float) -> float:
    var u := clampf(t / maxf(0.001, float(it.life)), 0.0, 1.0)
    if u < 0.55:
        return 1.0
    if u < 0.8:
        return 0.66
    return 0.33

func snap(p: Vector2) -> Vector2:
    return Vector2(floorf(p.x / px) * px, floorf(p.y / px) * px)

# Ring radius (ground px) and alpha at age t: fast out, eased.
static func ring_at(it: Dictionary, t: float) -> Vector2:
    var u := clampf(t / maxf(0.001, float(it.life)), 0.0, 1.0)
    var e := 1.0 - (1.0 - u) * (1.0 - u)
    return Vector2(lerpf(float(it.r0), float(it.r1), e), 1.0 - u * u)

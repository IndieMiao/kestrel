extends RefCounted
# Screen-space geometry for placeholder drawing. Pure functions; tests check them directly.
# Ground circles become ellipses only here (docs/02: distances stay on the ground).
const Ground = preload("res://src/battle/ground.gd")

# Ground circle -> screen polygon.
static func ellipse(cfg: Dictionary, center: Vector2, radius: float, n := 40) -> PackedVector2Array:
    var out := PackedVector2Array()
    for i in range(n):
        var a := TAU * i / n
        out.append(Ground.to_screen(cfg, center + Vector2(cos(a), sin(a)) * radius))
    return out

# Ground strip from a to b with half width -> screen quad (runner charge lane).
static func lane(cfg: Dictionary, a: Vector2, b: Vector2, half: float) -> PackedVector2Array:
    var d := (b - a).normalized() if b != a else Vector2.UP
    var side := Vector2(-d.y, d.x) * half
    var out := PackedVector2Array()
    for p in [a + side, b + side, b - side, a - side]:
        out.append(Ground.to_screen(cfg, p))
    return out

# The whole ground rectangle -> screen quad (K05b boss whole-field warning).
static func field(cfg: Dictionary, size: Vector2) -> PackedVector2Array:
    var out := PackedVector2Array()
    for p in [Vector2.ZERO, Vector2(size.x, 0), size, Vector2(0, size.y)]:
        out.append(Ground.to_screen(cfg, p))
    return out

# Ground arc around c (radius r) facing dir, spanning deg degrees -> screen polyline.
static func arc(cfg: Dictionary, c: Vector2, r: float, dir: Vector2, deg: float, n := 12) -> PackedVector2Array:
    var base := dir.angle()
    var half := deg_to_rad(deg) * 0.5
    var out := PackedVector2Array()
    for i in range(n + 1):
        var a := base - half + 2.0 * half * i / n
        out.append(Ground.to_screen(cfg, c + Vector2(cos(a), sin(a)) * r))
    return out

# Polygon scaled about its centroid (telegraph fill growing toward the hit moment).
static func scaled(poly: PackedVector2Array, k: float) -> PackedVector2Array:
    var c := Vector2.ZERO
    for p in poly:
        c += p
    c /= maxf(1.0, poly.size())
    var out := PackedVector2Array()
    for p in poly:
        out.append(c + (p - c) * k)
    return out

# Diagonal stripes clipped to a polygon: list of 2-point segments, spacing in pixels,
# at 45 degrees (screen). Used for every enemy telegraph (red hatching).
static func stripes(poly: PackedVector2Array, spacing: float) -> Array:
    var out: Array = []
    if poly.size() < 3 or spacing <= 0.0:
        return out
    var lo := INF
    var hi := -INF
    var top := INF
    var bottom := -INF
    for p in poly:
        lo = minf(lo, p.x + p.y)
        hi = maxf(hi, p.x + p.y)
        top = minf(top, p.y)
        bottom = maxf(bottom, p.y)
    # Lines x + y = k, k stepping by spacing * sqrt(2) so the perpendicular gap is `spacing`.
    var step := spacing * sqrt(2.0)
    var k := ceilf(lo / step) * step
    while k <= hi:
        var line := PackedVector2Array([Vector2(k - (top - 1.0), top - 1.0), Vector2(k - (bottom + 1.0), bottom + 1.0)])
        for seg in Geometry2D.intersect_polyline_with_polygon(line, poly):
            if seg.size() >= 2:
                out.append(seg)
        k += step
    return out

# KES-C-67: the shelter behind rock c ({center, radius, far, widen}, BattleSim.covered) seen
# from the boss spot b -> screen polygon: the rock's near half circle, then a strip behind its
# centre along b -> centre, widening by widen per unit, ending far from b.
static func shelter(cfg: Dictionary, b: Vector2, c: Dictionary, n := 12) -> PackedVector2Array:
    var o: Vector2 = c.center
    var r := float(c.radius)
    var u := (o - b).normalized() if o != b else Vector2.DOWN
    var back := maxf(0.0, float(c.far) - b.distance_to(o))
    var wide := r + float(c.widen) * back
    var base := (-u).angle()
    var out := PackedVector2Array()
    for i in range(n + 1):
        var a := base - PI * 0.5 + PI * i / n
        out.append(Ground.to_screen(cfg, o + Vector2(cos(a), sin(a)) * r))
    var side := (-u).rotated(PI * 0.5)
    out.append(Ground.to_screen(cfg, o + u * back + side * wide))
    out.append(Ground.to_screen(cfg, o + u * back - side * wide))
    return out

# KES-C-31: stripe segments with the parts inside any hole polygon cut away (barrage safe circles).
static func cut(segments: Array, holes: Array) -> Array:
    var out := segments
    for hole in holes:
        var next: Array = []
        for seg in out:
            for piece in Geometry2D.clip_polyline_with_polygon(PackedVector2Array(seg), hole):
                if piece.size() >= 2:
                    next.append(piece)
        out = next
    return out

# Small kite shield polygon around p, pointing along dir (screen).
static func kite(p: Vector2, dir: Vector2, s: float) -> PackedVector2Array:
    var d := dir.normalized() if dir != Vector2.ZERO else Vector2.UP
    var n := Vector2(-d.y, d.x)
    return PackedVector2Array([p + d * s, p + n * s * 0.7 + d * s * 0.2, p - d * s * 0.8, p - n * s * 0.7 + d * s * 0.2])

static func regular(p: Vector2, r: float, sides: int, rot := 0.0) -> PackedVector2Array:
    var out := PackedVector2Array()
    for i in range(sides):
        var a := rot + TAU * i / sides
        out.append(p + Vector2(cos(a), sin(a)) * r)
    return out

# Five-point star around p (K05b stage stars), point up.
static func star(p: Vector2, r: float) -> PackedVector2Array:
    var out := PackedVector2Array()
    for i in range(10):
        var a := -PI * 0.5 + PI * i / 5.0
        out.append(p + Vector2(cos(a), sin(a)) * (r if i % 2 == 0 else r * 0.45))
    return out

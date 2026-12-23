extends RefCounted
# Ground plane <-> screen mapping from follow.json. Pure functions, shared by input and view.
# Logic distance is measured on the ground; only drawing squashes circles into ellipses.

static func pair(a: Array) -> Vector2:
    return Vector2(a[0], a[1])

static func to_screen(cfg: Dictionary, p: Vector2) -> Vector2:
    return Vector2(p.x, cfg.screen_origin_y + p.y * cfg.y_scale)

# Screen point minus the vertical finger lift, then inverse projection. Not clamped.
static func to_ground(cfg: Dictionary, screen: Vector2, lift: float) -> Vector2:
    return Vector2(screen.x, (screen.y - lift - cfg.screen_origin_y) / cfg.y_scale)

# Rally goals stay inside the map shrunk by center_margin; KES-C-89: on a map with hero_margin
# (the battle map) inside the hero box instead.
static func clamp_goal(cfg: Dictionary, p: Vector2) -> Vector2:
    var b := goal_box(cfg)
    return p.clamp(b.position, b.end)

static func goal_box(cfg: Dictionary) -> Rect2:
    if cfg.has("hero_margin"):
        return hero_box(cfg)
    var margin := Vector2.ONE * float(cfg.center_margin)
    return Rect2(margin, pair(cfg.world_size) - margin * 2)

# Hero feet stay inside the map shrunk by edge_margin; KES-C-89: hero_margin [side, top, bottom]
# when set (the battle map: a hero's sprite stays on screen and its head and HP bar below the
# HUD band), which is also where the rally centre can go.
static func clamp_hero(cfg: Dictionary, p: Vector2) -> Vector2:
    var b := hero_box(cfg)
    return p.clamp(b.position, b.end)

static func hero_box(cfg: Dictionary) -> Rect2:
    var size := pair(cfg.world_size)
    var m: Array = cfg.get("hero_margin", [cfg.edge_margin, cfg.edge_margin, cfg.edge_margin])
    var lo := Vector2(float(m[0]), float(m[1]))
    return Rect2(lo, size - lo - Vector2(float(m[0]), float(m[2])))

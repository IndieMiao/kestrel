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

# Rally goals stay inside the map shrunk by center_margin.
static func clamp_goal(cfg: Dictionary, p: Vector2) -> Vector2:
    var margin := Vector2.ONE * float(cfg.center_margin)
    return p.clamp(margin, pair(cfg.world_size) - margin)

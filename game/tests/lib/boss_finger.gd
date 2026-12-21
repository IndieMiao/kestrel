extends RefCounted
# KES-C-31 scripted fingers for the 1-3 boss kit (tests/c31_boss.gd). Each returns a ground
# goal for the rally point (or null to lift the finger) from the visible state only.
#   tank   原地不动打首领: walk to the stand spot under the boss and stay; never dodge,
#          never go for the rivets.
#   dodge  走位躲技能: leave every red area for the nearest spot where all three hero slots
#          are clear (a barrage's safe circle counts as clear), break the rivets during a
#          trial, otherwise go back under the boss.
# The stand spot is boss + STAND: close enough for every hero to reach the boss.
const BattleSim = preload("res://src/battle/battle_sim.gd")
const Ground = preload("res://src/battle/ground.gd")
const STAND := Vector2(0, 150)
const MARGIN := 28.0
const RINGS := [0.0, 70.0, 140.0, 210.0, 280.0, 350.0, 420.0, 520.0, 640.0, 780.0]
const DIRS := 24

static func boss(s):
    return s.find_mob(s.boss_id)

static func stand(s):
    var b = boss(s)
    return null if b == null else b.p + STAND

static func tank(s):
    return stand(s)

# Warnings at least `seen` ticks old (reaction delay), spawn markers left out.
static func threats(s, seen: int) -> Array:
    return s.warnings().filter(func(w): return w.shape != "spawn" and s.tick_count - int(w.get("start_tick", s.tick_count)) >= seen)

static func point_hit(ws: Array, p: Vector2) -> bool:
    for w in ws:
        for o in [Vector2.ZERO, Vector2(MARGIN, 0), Vector2(-MARGIN, 0), Vector2(0, MARGIN), Vector2(0, -MARGIN)]:
            if BattleSim.in_danger(w, p + o):
                return true
    return false

# Where a hero ends up if the rally point goes to c: a hero locked on an enemy that stays
# inside the circle (R + lock_extra) keeps fighting where it stands; the others fall back to
# their slots around c.
static func predict(s, h: Dictionary, c: Vector2) -> Vector2:
    if h.target != s.NO_TARGET and not h.returning:
        var m = s.find_mob(h.target)
        if m != null and m.p.distance_to(c) <= float(s.cfg.radius) + float(s.cfg.lock_extra):
            return h.p
    return c + s.pair(h.stats.offset)

# Heroes (predicted for rally point c) inside a threat.
static func exposure(s, ws: Array, c: Vector2) -> int:
    var n := 0
    for h in s.heroes:
        if point_hit(ws, predict(s, h, c)):
            n += 1
    return n

static func clamp_center(s, p: Vector2) -> Vector2:
    return Ground.clamp_goal(s.cfg, p)

static func escape(s, ws: Array):
    var best = null
    var best_score := INF
    var feet_hit := false
    for h in s.heroes:
        if point_hit(ws, h.p):
            feet_hit = true
    if not feet_hit and exposure(s, ws, s.center) == 0:
        return s.center
    # Keep the spot picked for this same set of warnings while it stays clear (no flip-flop).
    var key := ",".join(ws.map(func(w): return str(w.get("attack_id", ""))))
    var memo: Dictionary = s.get_meta("boss_finger", {})
    if memo.get("key", "") == key and exposure(s, ws, memo.goal) == 0:
        return memo.goal
    var home = stand(s)
    for r in RINGS:
        for k in range(DIRS if r > 0.0 else 1):
            var c := clamp_center(s, s.center + Vector2.RIGHT.rotated(TAU * k / DIRS) * r)
            var score := float(exposure(s, ws, c)) * 10000.0 + c.distance_to(s.center)
            if home != null:
                score += 0.15 * c.distance_to(home)
            if score < best_score:
                best = c
                best_score = score
    s.set_meta("boss_finger", {"key": key, "goal": best})
    return best

static func rivet(s):
    var b = boss(s)
    if b == null or b.trial == null or b.trial.fail != null:
        return null
    var goal = null
    for r in b.trial.rivets:
        if not r.broken and (goal == null or r.p.distance_to(s.center) < goal.distance_to(s.center)):
            goal = r.p
    return goal

static func dodge(s, seen := 0):
    var ws := threats(s, seen)
    if not ws.is_empty():
        return escape(s, ws)
    var g = rivet(s)
    if g != null:
        return g
    return stand(s)

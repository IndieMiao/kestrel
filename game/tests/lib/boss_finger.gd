extends RefCounted
# KES-C-31 scripted fingers for the 1-3 boss kit (tests/c31_boss.gd). Each returns a ground
# goal for the rally point (or null to lift the finger) from the visible state only.
#   tank   原地不动打首领: walk to the stand spot under the boss and stay; never dodge,
#          never go for the rivets.
#   dodge  走位躲技能: leave every red area for the nearest spot where all three hero slots
#          are clear (a barrage's safe circle or, KES-C-67, a rock's shelter counts as clear;
#          spots down each shelter are tried too), break the rivets during a
#          trial (then only the boss's own warnings are dodged), otherwise revive a downed
#          hero (KES-C-59) or go back under the boss. Only living heroes are kept clear.
# The stand spot is boss + STAND: close enough for every hero to reach the boss.
const BattleSim = preload("res://src/battle/battle_sim.gd")
const Ground = preload("res://src/battle/ground.gd")
const STAND := Vector2(0, 150)
const MARGIN := 28.0
const RINGS := [0.0, 70.0, 140.0, 210.0, 280.0, 350.0, 420.0, 520.0, 640.0, 780.0]
const DIRS := 24
const SHELTER := [60.0, 100.0, 140.0, 180.0, 220.0]   # KES-C-67: depths behind a rock's edge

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
# inside the circle (R + lock_extra) keeps fighting: a melee hero where it stands, a ranged
# one drifts toward its slot as far as its range allows (KES-C-51, squad_sim ATTACK); the
# others fall back to their slots around c (KES-C-89: held inside the map, the rally point
# now reaches the edge where a slot can lie past it).
static func predict(s, h: Dictionary, c: Vector2) -> Vector2:
    var slot: Vector2 = s._clamp_hero(c + s.pair(h.stats.offset))
    if h.target != s.NO_TARGET and not h.returning:
        var m = s.find_mob(h.target)
        if m != null and m.p.distance_to(c) <= float(s.cfg.radius) + float(s.cfg.lock_extra):
            if h.stats.melee:
                return h.p
            return m.p + (slot - m.p).limit_length(float(h.stats.range))
    return slot

# Heroes (predicted for rally point c) inside a threat.
static func exposure(s, ws: Array, c: Vector2) -> int:
    var n := 0
    for h in s.living():
        if point_hit(ws, predict(s, h, c)):
            n += 1
    return n

static func clamp_center(s, p: Vector2) -> Vector2:
    return Ground.clamp_goal(s.cfg, p)

static func escape(s, ws: Array):
    var best = null
    var best_score := INF
    var feet_hit := false
    for h in s.living():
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
    var left: int = ws.map(func(w): return int(w.end_tick)).min() - s.tick_count
    for c0 in candidates(s, ws):
        var c := clamp_center(s, c0)
        var score := float(exposure(s, ws, c)) * 10000.0 + c.distance_to(s.center)
        if late(s, c, left):
            score += 10000.0 * s.living().size()    # KES-C-51: a spot no hero reaches in time is no escape
        if home != null:
            score += 0.15 * c.distance_to(home)
        if score < best_score:
            best = c
            best_score = score
    s.set_meta("boss_finger", {"key": key, "goal": best})
    return best

# Rally spots to try: rings around the rally point and (KES-C-67) spots down the middle of
# each shelter behind a rock that a whole-field warning keeps.
static func candidates(s, ws: Array) -> Array:
    var out: Array = []
    for r in RINGS:
        for k in range(DIRS if r > 0.0 else 1):
            out.append(s.center + Vector2.RIGHT.rotated(TAU * k / DIRS) * r)
    for w in ws:
        for c in w.get("covers", []):
            var u: Vector2 = (c.center - w.cover_from).normalized()
            for k in SHELTER:
                out.append(c.center + u * (float(c.radius) + k))
    return out

# True when some hero cannot walk to where it would stand for rally point c within `left` ticks.
static func late(s, c: Vector2, left: int) -> bool:
    for h in s.living():
        if h.p.distance_to(predict(s, h, c)) / float(h.stats.speed) * s.hz > left:
            return true
    return false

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
    var g = rivet(s)
    if g != null:
        # KES-C-51: during a trial only the boss's own warnings are worth leaving the rivets for.
        ws = ws.filter(func(w): return w.get("enemy", -1) == s.boss_id)
    if not ws.is_empty():
        return escape(s, ws)
    if g != null:
        return g
    for h in s.heroes:
        if s.can_revive(h):
            return s.revive_spot(h)
    return stand(s)

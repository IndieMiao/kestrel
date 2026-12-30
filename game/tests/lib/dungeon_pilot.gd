extends RefCounted
# KES-C-107 autopilot for the dungeon experiment's tests, shots and clip. Policy: while an enemy the
# rally point can see is inside hold x the engage radius, stand and fight; else walk toward the
# enemy the shortest walk away (the boss last); out of a red warning first (down a walk field from its tile, round the walls). goal() gives the
# next ground point to walk to (null: stand); drive() steers the sim straight (tests), the clip
# moves a thumb on the stick toward the same point (tests/lib/stick_hand.gd).
const DungeonGen = preload("res://src/battle/dungeon_gen.gd")
const HOLD := 0.85
const SEEN := 9          # KES-C-133: reaction (ticks) before a red warning on a hero is dodged
const DRAG := 300.0      # ... and how far past that hero the rally point is dragged

static func goal(f):
    return goal_of(f.sim)

# dodging false (KES-C-133 原地 finger): never steps out of a red warning.
static func goal_of(s, dodging := true):
    if s.outcome != "" or s.mobs.is_empty():
        return null
    var away = dodge(s) if dodging else null
    if away != null:
        return away
    for m in s.mobs:
        if m.p.distance_to(s.center) <= float(s.cfg.radius) * HOLD and s.can_see(s.center, m.p):
            return null
    var map: Dictionary = s.map
    var ct := DungeonGen.tile_of(map, s.center)
    if s.get_meta("pilot_ct", Vector2i(-9, -9)) != ct:
        s.set_meta("pilot_ct", ct)
        s.set_meta("pilot_from", DungeonGen.bfs(map.grid, map.cols, map.rows, ct, -1))
    var from: PackedInt32Array = s.get_meta("pilot_from")
    var best = null
    var bd := 1 << 30
    var last_boss: bool = s.mobs.size() > 1     # the boss last
    # KES-C-116: and the whole arena last (its escorts wake the boss) while the rest has enemies.
    var arena_last: bool = s.has_method("in_arena") and s.mobs.any(func(x): return x.id != s.boss_id and not s.in_arena(x.p))
    for m in s.mobs:
        if last_boss and m.id == s.boss_id:
            continue
        if arena_last and s.in_arena(m.p):
            continue
        var t := DungeonGen.tile_of(map, m.p)
        if not DungeonGen.floor_at(map, t):
            continue
        var v: int = from[t.y * map.cols + t.x]
        if v >= 0 and (v < bd or (v == bd and m.id < best.id)):
            bd = v
            best = m
    if best == null:
        return s.mobs[0].p
    # KES-C-116: straight only when the rally point's circle can walk there (low obstacles, a
    # puddle or rubble, do not block the sight line but do block the walk).
    if DungeonGen.clear_path(map, s.center, best.p, float(s.dcfg.squad.center_radius)):
        return best.p
    var mt := DungeonGen.tile_of(map, best.p)
    if s.get_meta("pilot_mt", Vector2i(-9, -9)) != mt:
        s.set_meta("pilot_mt", mt)
        s.set_meta("pilot_to", DungeonGen.bfs(map.grid, map.cols, map.rows, mt, -1))
    var q := DungeonGen.descend(map, s.get_meta("pilot_to"), s.center, 5, float(s.dcfg.squad.center_radius))
    return best.p if q == Vector2.INF else q

# Out of a red warning: first (KES-C-133) a warning on a hero's foot, then one on the rally point.
# Before KES-C-133 only the rally point was looked at, and a melee hero fighting at the leash stayed in
# the red (1-1, 1-2: the 走位 finger took nearly what the 原地 one did).
static func dodge(s):
    var g = evade(s)
    if g != null:
        return g
    return dodge_center(s)

# KES-C-133: away from the red warnings (SEEN ticks old) covering a living hero: the rally point DRAG past
# the hero, the direction turned up to 90 degrees either way until the walk there is clear; null: none.
static func evade(s):
    var push := Vector2.ZERO
    var who = null
    var memo: Dictionary = s.get_meta("c133_evade", {})
    for w in BossFinger.threats(s, SEEN):
        for h in s.living():
            if not BossFinger.point_hit([w], h.p):     # the foot or a step (MARGIN) round it in the red
                continue
            # One way per warning (the first look decides), so the drag does not flip as the circle moves.
            var key := "%s/%s" % [str(w.get("attack_id", w.get("enemy", ""))), str(h.stats.id)]
            if not memo.has(key):
                var from: Vector2 = h.p
                match str(w.shape):
                    "circle":
                        from = w.center
                    "line":
                        from = Geometry2D.get_closest_point_to_segment(h.p, w.from, w.to)
                var d: Vector2 = h.p - from
                if d.length() < 8.0:
                    var m = s.find_mob(int(w.get("enemy", -1)))
                    d = (h.p - m.p) if m != null else (h.p - s.center)
                memo[key] = d.normalized() if d.length() > 0.5 else Vector2.DOWN
            push += memo[key]
            who = h
    s.set_meta("c133_evade", memo)
    if who == null or push == Vector2.ZERO:
        return null
    var r := float(s.dcfg.squad.center_radius)
    for a in [0.0, 0.5, -0.5, 1.0, -1.0, 1.57, -1.57]:
        var q: Vector2 = DungeonGen.resolve(s.map, who.p + push.normalized().rotated(a) * DRAG, r)
        if DungeonGen.clear_path(s.map, s.center, q, r):
            return q
    return DungeonGen.resolve(s.map, who.p + push.normalized() * DRAG, r)

# Out of a red warning the rally point stands in: away from a circle's centre, sideways off a line.
static func dodge_center(s):
    for w in s.warnings():
        var c: Vector2 = s.center
        match str(w.get("shape", "")):
            "circle":
                if c.distance_to(w.center) < float(w.radius) + 50.0:
                    var d: Vector2 = (c - w.center) if c != w.center else Vector2.DOWN
                    return c + d.normalized() * 200.0
            "line":
                var a: Vector2 = w.from
                var b: Vector2 = w.to
                var q := Geometry2D.get_closest_point_to_segment(c, a, b)
                if c.distance_to(q) < float(w.half_width) + 50.0:
                    var n := (b - a).orthogonal().normalized()
                    if n.dot(c - q) < 0.0:
                        n = -n
                    return c + n * 200.0
    return null

static func drive(f):
    if f.overlay != "":
        return
    var g = goal(f)
    if g == null:
        f.sim.set_drive(Vector2.ZERO)
    else:
        f.sim.set_drive((g - f.sim.center).normalized())

# A level-up panel: take the first card (as a tap on it). True when it took one.
static func pick(f) -> bool:
    if f.overlay != "levelup":
        return false
    return str(f.press(f.levelup_rects()[0].get_center(), -1)).begins_with("pick:")

# ---- KES-C-116 the chapter's stages (tests/lib/scripted_finger.gd hands a dungeon run over here) ----
const BossFinger = preload("res://tests/lib/boss_finger.gd")

# goal() until the squad stands in the arena or the boss is awake (it may fight at its door); then the 1-3 boss finger
# (tests/lib/boss_finger.gd dodge: out of every red area after `seen` ticks, behind a rock for a
# barrage, the rivets during a trial, a downed hero, else under the boss), the spot pushed out
# of the walls. Stands for no real hand.
static func goal_boss(f, seen := 9):
    return boss_goal_of(f.sim, seen)

static func boss_goal_of(s, seen := 9):
    var b = s.find_mob(s.boss_id) if s.boss_id >= 0 else null
    if b == null or s.outcome != "" or not (s.in_arena(s.center) or s.boss_fight()):
        return goal_of(s)
    var g = BossFinger.dodge(s, seen)
    if g == null:
        return null
    return routed(s, DungeonGen.resolve(s.map, g, float(s.dcfg.squad.center_radius)))

# KES-C-133: a goal the rally point cannot walk to straight (the boss finger reviving a hero round a
# corner, the boss off its arena) goes by the walk field instead (as the looting pilot does); a corner
# held the squad for the rest of a 1-5 run before.
static func routed(s, g):
    if g == null:
        return null
    var r := float(s.dcfg.squad.center_radius)
    if DungeonGen.clear_path(s.map, s.center, g, r):
        return g
    var gt := DungeonGen.tile_of(s.map, g)
    if not DungeonGen.in_map(s.map, gt):
        return g
    if s.get_meta("c133_gt", Vector2i(-9, -9)) != gt:
        s.set_meta("c133_gt", gt)
        s.set_meta("c133_field", DungeonGen.bfs(s.map.grid, s.map.cols, s.map.rows, gt, -1))
    var q := DungeonGen.descend(s.map, s.get_meta("c133_field"), s.center, 5, r)
    return g if q == Vector2.INF else q


# The rally point toward g at most its speed a tick, so it stops on g (no overshoot); null stands.
# Held on a corner (under 12 units in a second while steering): a second to one side.
static func steer(s, g):
    var st: Dictionary = s.get_meta("pilot_stuck", {"p": s.center, "t": s.tick_count, "side": 0, "dir": Vector2.ZERO})
    if s.tick_count < int(st.side) and g != null:
        s.set_drive(st.dir)
        return
    if g == null or s.center.distance_to(g) < 1.0:
        s.set_drive(Vector2.ZERO)
        s.set_meta("pilot_stuck", {"p": s.center, "t": s.tick_count, "side": 0, "dir": Vector2.ZERO})
        return
    if s.tick_count - int(st.t) >= s.hz:
        if s.center.distance_to(st.p) < 12.0 and s.center.distance_to(g) > 40.0:
            var side: Vector2 = (g - s.center).normalized().orthogonal() * (1.0 if (s.tick_count / s.hz) % 2 == 0 else -1.0)
            s.set_meta("pilot_stuck", {"p": s.center, "t": s.tick_count + s.hz, "side": s.tick_count + s.hz, "dir": side})
            s.set_drive(side)
            return
        s.set_meta("pilot_stuck", {"p": s.center, "t": s.tick_count, "side": 0, "dir": Vector2.ZERO})
    var step: float = float(s.cfg.anchor_speed) * s.dt
    s.set_drive((g - s.center) / maxf(step, s.center.distance_to(g)) * minf(1.0, s.center.distance_to(g) / step))

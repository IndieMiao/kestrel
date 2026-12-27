extends RefCounted
# Scripted 1-1 finger shared by K03 runs and K04 regressions (KES-C-116: on a dungeon run it hands
# over to tests/lib/dungeon_pilot.gd): one decision per tick from
# the visible state (positions, telegraphs). Walks into enemies, dodges red telegraphs,
# flanks guards, uses the barrel and (optionally) calls the next wave. On a stage with a
# boss kit (KES-C-31) it hands over to tests/lib/boss_finger.gd. KES-C-59: only living
# heroes are kept out of the red; with nothing to dodge it walks the rally point onto a
# downed hero that can still be revived and holds it there.
const BossFinger = preload("res://tests/lib/boss_finger.gd")
const DungeonPilot = preload("res://tests/lib/dungeon_pilot.gd")

# seen (KES-C-39): reaction delay in ticks; a red telegraph younger than that is not dodged yet.
static func active(s, call_waves := true, seen := 0):
    if s.get("map") != null and not s.map.is_empty():
        # KES-C-116: the chapter's stages are dungeons: the dungeon autopilot (walls, packs, the
        # arena boss with the boss finger) instead.
        DungeonPilot.steer(s, DungeonPilot.boss_goal_of(s, seen))
        return
    if call_waves and s.can_call_next_wave():
        s.call_next_wave()
    if not s.kit.is_empty():
        # KES-C-31: against a boss kit, the boss-aware finger (dodge skills, break rivets).
        var g = BossFinger.dodge(s, seen)
        if g == null:
            s.release()
        else:
            s.set_goal(g)
        return
    # 1. Dodge: any hero foot inside (or near) a red telegraph -> push the rally point away.
    var push := Vector2.ZERO
    for w in s.warnings():
        if seen > 0 and s.tick_count - int(w.get("start_tick", s.tick_count)) < seen:
            continue
        for h in s.living():
            if w.shape == "circle" and h.p.distance_to(w.center) <= w.radius + 20:
                push += (h.p - w.center).normalized() if h.p != w.center else Vector2.DOWN
            elif w.shape == "line":
                var q: Vector2 = Geometry2D.get_closest_point_to_segment(h.p, w.from, w.to)
                if h.p.distance_to(q) <= w.half_width + 20:
                    push += (h.p - q).normalized() if h.p != q else Vector2(-w.dir.y, w.dir.x)
    if push != Vector2.ZERO:
        s.set_goal(s.center + push.normalized() * 150)
        return
    var down = fallen(s)
    if down != null:
        s.set_goal(s.revive_spot(down))
        return
    if s.mobs.is_empty():
        s.release()
        return
    # 2. Barrel: walk onto an unlit barrel when three or more enemies stand in its blast.
    for b in s.barrels:
        if b.lit:
            continue
        var n := 0
        for m in s.mobs:
            if m.p.distance_to(b.p) <= float(s.bcfg.barrel.radius) * 0.8:
                n += 1
        if n >= 3:
            s.set_goal(b.p + Vector2(0, 60))
            return
    # 3. Nearest enemy to the rally point; guards are approached from behind their shield.
    var best = null
    var bd := INF
    for m in s.mobs:
        var d: float = m.p.distance_to(s.center)
        if d < bd:
            best = m
            bd = d
    var aim: Vector2
    if best.shield and best.broken == 0:
        aim = best.p - best.facing * 90
    else:
        aim = best.p + (s.center - best.p).normalized() * 70
    s.set_goal(aim)

# KES-C-59: the downed hero nearest the rally point that can still be revived (null: none).
static func fallen(s):
    var best = null
    for h in s.heroes:
        if s.can_revive(h) and (best == null or s.revive_spot(h).distance_to(s.center) < s.revive_spot(best).distance_to(s.center)):
            best = h
    return best

# Float-free event fingerprint for whole-run comparisons.
static func signature(e: Dictionary) -> Array:
    return [int(e.tick), str(e.type), str(e.get("hero", "")), int(e.get("target", -1)),
        str(e.get("source_id", "")), str(e.get("tag", "")), int(e.get("amount", e.get("damage", 0))),
        int(e.get("root_id", 0))]

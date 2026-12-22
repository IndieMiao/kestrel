extends RefCounted
# Screen-driven scripted player shared by tests/k03b_autoplay.gd and tests/tour_record.gd
# (same idea as tests/lib/scripted_finger.gd, but it only picks a goal; the caller moves a
# synthetic finger there): break boss rivets during a trial (K05b), dodge red telegraphs,
# light the barrel under a crowd, approach guards from behind, otherwise walk at the
# nearest enemy. Returns a ground goal, or null to lift the finger. Against a boss kit
# (KES-C-31) it uses tests/lib/boss_finger.gd. KES-C-59: only living heroes dodge; with
# nothing to dodge it revives a downed hero first.
const BossFinger = preload("res://tests/lib/boss_finger.gd")
const Finger = preload("res://tests/lib/scripted_finger.gd")

static func pick(s):
    if not s.kit.is_empty():
        return BossFinger.dodge(s)    # KES-C-31: boss kit skills, rivets, back under the boss
    # K05b: during a rivet trial walk the rally point onto the nearest unbroken rivet.
    for m in s.mobs:
        if m.trial == null or m.trial.fail != null:
            continue
        var goal = null
        for r in m.trial.rivets:
            if not r.broken and (goal == null or r.p.distance_to(s.center) < goal.distance_to(s.center)):
                goal = r.p
        if goal != null:
            return goal
    var push := Vector2.ZERO
    for w in s.warnings():
        for h in s.living():
            if w.shape == "circle" and h.p.distance_to(w.center) <= w.radius + 20:
                push += (h.p - w.center).normalized() if h.p != w.center else Vector2.DOWN
            elif w.shape == "line":
                var q: Vector2 = Geometry2D.get_closest_point_to_segment(h.p, w.from, w.to)
                if h.p.distance_to(q) <= w.half_width + 20:
                    push += (h.p - q).normalized() if h.p != q else Vector2(-w.dir.y, w.dir.x)
    if push != Vector2.ZERO:
        return s.center + push.normalized() * 150
    var down = Finger.fallen(s)
    if down != null:
        return s.revive_spot(down)
    if s.mobs.is_empty():
        return null
    for b in s.barrels:
        if b.lit:
            continue
        var k := 0
        for m in s.mobs:
            if m.p.distance_to(b.p) <= float(s.bcfg.barrel.radius) * 0.8:
                k += 1
        if k >= 3:
            return b.p + Vector2(0, 60)
    var best = null
    var bd := INF
    for m in s.mobs:
        var d: float = m.p.distance_to(s.center)
        if d < bd:
            best = m
            bd = d
    if best.shield and best.broken == 0:
        return best.p - best.facing * 90
    return best.p + (s.center - best.p).normalized() * 70

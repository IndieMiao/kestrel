extends RefCounted
# KES-C-64 scripted thumb on the floating stick, shared by tests/k03b_autoplay.gd and
# tests/tour_record.gd. The caller's policy picks a ground goal (or null); the thumb goes down
# once at BASE, a blank spot of the field away from the squad and every button, and each tick
# slides the knob from the stick's base toward the goal as seen on screen: full deflection
# while the goal is more than NEAR away, less as the rally point closes in (so it settles on
# the goal instead of running past it), the dead zone once it is there.
const Ground = preload("res://src/battle/ground.gd")
const BASE := Vector2(200, 960)
const NEAR := 48.0      # ground units: closer than this the stick eases off
const ARRIVED := 2.0    # ground units: closer than this the knob rests at the base

# Screen point for the knob that steers flow's rally point toward goal (ground).
static func knob_for(flow, goal: Vector2) -> Vector2:
    var s = flow.sim
    var base: Vector2 = flow.input.origin
    var dist: float = goal.distance_to(s.center)
    if dist < ARRIVED:
        return base
    var d: Vector2 = Ground.to_screen(s.cfg, goal) - Ground.to_screen(s.cfg, s.center)
    var r := float(flow.input.stick.radius_px)
    var dz := float(flow.input.stick.dead_px)
    var reach: float = dz + clampf(dist / NEAR, 0.0, 1.0) * (r - dz)
    return base + d.normalized() * reach

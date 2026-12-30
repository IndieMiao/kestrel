extends RefCounted
# KES-C-132 autopilot that also loots (tests/c132_runs.gd, the shots and the clip): the dungeon autopilot
# (tests/lib/dungeon_pilot.gd) with a detour: while no enemy is in the fight, the rally point first
# walks to the nearest thing worth having within reach_tiles of walking (ground loot, a closed prop
# that is not locked, an unused shrine), stands on it until it is opened or picked up, then goes on
# to the next pack. Stands for a player who opens what lies on the way; no real hand.
const DungeonGen = preload("res://src/battle/dungeon_gen.gd")
const Pilot = preload("res://tests/lib/dungeon_pilot.gd")
const REACH_TILES := 14

# evade false (KES-C-133 原地 finger): the same walk and looting, but it never steps out of a red
# warning; in the boss fight it walks to the boss (escorts first) and stands there.
static func goal_of(s, seen := 9, reach_tiles := REACH_TILES, evade := true):
    if s.outcome != "" or s.mobs.is_empty():
        return null
    var b = s.find_mob(s.boss_id) if s.boss_id >= 0 else null
    if b != null and (s.in_arena(s.center) or s.boss_fight()):
        return Pilot.boss_goal_of(s, seen) if evade else Pilot.goal_of(s, false)
    var away = Pilot.dodge(s) if evade else null
    if away != null:
        return away
    for m in s.mobs:
        if m.p.distance_to(s.center) <= float(s.cfg.radius) * Pilot.HOLD and s.can_see(s.center, m.p):
            return null
    var t = target(s, reach_tiles)
    if t == null:
        return Pilot.boss_goal_of(s, seen) if evade else Pilot.goal_of(s, false)
    if s.center.distance_to(t) < 6.0:
        return null
    if DungeonGen.clear_path(s.map, s.center, t, float(s.dcfg.squad.center_radius)):
        return t
    var f := DungeonGen.bfs(s.map.grid, s.map.cols, s.map.rows, DungeonGen.tile_of(s.map, t), -1)
    var q := DungeonGen.descend(s.map, f, s.center, 5, float(s.dcfg.squad.center_radius))
    return t if q == Vector2.INF else q

# The nearest loot, closed prop or unused shrine within reach_tiles of walking (not in the arena), or null.
static func target(s, reach_tiles: int):
    if not s.props_on:
        return null
    var map: Dictionary = s.map
    var ct := DungeonGen.tile_of(map, s.center)
    if s.get_meta("loot_ct", Vector2i(-9, -9)) != ct:
        s.set_meta("loot_ct", ct)
        s.set_meta("loot_from", DungeonGen.bfs(map.grid, map.cols, map.rows, ct, reach_tiles))
    var from: PackedInt32Array = s.get_meta("loot_from")
    var spots: Array = []
    for g in s.ground:
        # KES-C-140: an elite's item lands where it died and is booked whether or not it is picked up, so
        # the pilot does not detour for it (its walks stay those of before the card; the squad standing
        # there picks most of them up anyway).
        if not g.has("elite"):
            spots.append(g.p)
    for p in s.props:
        if not p.open and not p.locked:
            spots.append(p.p)
    for sh in s.shrines:
        if not sh.used:
            spots.append(sh.p)
    var best = null
    var bd := 1 << 30
    for p in spots:
        if s.in_arena(p):
            continue
        var t := DungeonGen.tile_of(map, p)
        var v: int = from[t.y * map.cols + t.x] if DungeonGen.in_map(map, t) else -1
        if v >= 0 and v < bd:
            bd = v
            best = DungeonGen.resolve(map, p, float(s.dcfg.squad.center_radius))
    return best

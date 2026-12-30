extends SceneTree
# KES-C-112 dungeon experiment, third version: faster chasers, small packs spread over the rooms,
# idle enemies strolling round their spot, the boss's charge / leap / shift over the whole arena,
# the jungle's tall trees. Headless.
#   godot --headless --path game --script res://tests/c112_dungeon.gd
const DungeonGen = preload("res://src/battle/dungeon_gen.gd")
const DungeonSim = preload("res://src/battle/dungeon_sim.gd")
const DungeonGround = preload("res://src/ui/dungeon_ground.gd")
const Content = preload("res://src/battle/battle_content.gd")
const Pilot = preload("res://tests/lib/dungeon_pilot.gd")
const Combat = preload("res://src/battle/combat.gd")
const TEAM := {"lead": "bruno", "aids": ["penny", "nick"]}
# C-111's numbers (data/dungeon.json at 90cfffe), for the before / after rows.
const C111_CHASE_MULT := 1.8
const C111_PACKS := {"per_tiles": 200, "min": 2, "max": 3, "gap": 8, "size": [3, 5], "spacing": 52}
var failures := 0
var dcfg: Dictionary
var content: Dictionary

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    run.call_deferred()

func run():
    content = Content.load_all()
    dcfg = Content.read("dungeon")
    chase_speed()
    packs_spread()
    wander()
    boss_charge()
    boss_charge_wall()
    boss_leap()
    boss_shift()
    boss_gap()
    boss_whole_arena()
    trees()
    print("C112_DUNGEON failures=", failures)
    quit(1 if failures else 0)

func sim(stage: String, seed: int) -> DungeonSim:
    var s := DungeonSim.new(content, stage, {"dungeon_seed": seed, "team": TEAM, "upgrades": false, "seed": 7})
    s.step()
    return s

func put(s: DungeonSim, p: Vector2):
    s.center = p
    s.goal = p
    s.set_drive(Vector2.ZERO)
    for h in s.heroes:
        h.p = s._clamp_hero(s.slot_of(h))
        h.target = s.NO_TARGET
        h.returning = false

func only(s: DungeonSim, keep: Array):
    s.mobs = s.mobs.filter(func(m): return keep.has(m))

# ---- small enemies ----

# A test map: one open 40 x 30 room.
func open_map() -> Dictionary:
    var cols := 42
    var rows := 32
    var g := PackedByteArray()
    g.resize(cols * rows)
    for y in range(rows):
        for x in range(cols):
            g[y * cols + x] = DungeonGen.FLOOR if x > 0 and y > 0 and x < cols - 1 and y < rows - 1 else DungeonGen.WALL
    var t: float = dcfg.map.tile
    var m := {"cols": cols, "rows": rows, "tile": t, "grid": g, "rooms": [Rect2i(1, 1, cols - 2, rows - 2)], "start": 0,
        "boss_room": -1, "boss_spot": Vector2i(-1, -1), "edges": [], "tree_edges": 0, "obstacles": [], "doors": [], "seed": 0,
        "packs": []}
    m.walk = DungeonGen.bfs(g, cols, rows, Vector2i(20, 15), -1)
    return m

# Each unit chasing across open floor: its speed over the first 0.4 s, against C-111's 1.8 x speed.
func chase_speed():
    var t: float = dcfg.map.tile
    var rows: Array = []
    for uid in ["goblin", "guard", "archer", "runner"]:
        var m := open_map()
        m.packs = [{"room": 0, "center": Vector2(4.5 * t, 15.5 * t), "units": [[uid, Vector2(4.5 * t, 15.5 * t)]]}]
        var s := DungeonSim.new(content, "dungeon_01", {"dungeon_seed": 1, "dungeon_map": m, "team": TEAM, "upgrades": false, "seed": 7})
        put(s, Vector2(13.5 * t, 15.5 * t))
        s.step()
        var x: Dictionary = s.mobs[0]
        x.max_hp = 100000.0
        x.hp = x.max_hp
        x.seen_hp = x.hp
        put(s, Vector2(13.5 * t, 15.5 * t))
        x.ai = "chase"
        var p0: Vector2 = x.p
        for k in range(24):         # 0.4 s: an archer stops at its reach soon after
            put(s, Vector2(13.5 * t, 15.5 * t))
            s.step()
        var v: float = x.p.distance_to(p0) / 0.4
        var old := float(content.battle.units[uid].speed) * C111_CHASE_MULT
        rows.append("%s %.0f -> %.0f u/s (x%.2f)" % [uid, old, v, v / old])
        check(absf(v - float(dcfg.ai.chase_speed[uid])) <= 0.06 * float(dcfg.ai.chase_speed[uid]), "%s chases at its chase_speed (%.0f u/s)" % [uid, v])
        if uid != "runner":
            check(v >= 1.7 * old, "%s chases clearly faster than C-111 (%.0f vs %.0f u/s)" % [uid, v, old])
    var squad := float(content.follow.anchor_speed)
    check(dcfg.ai.chase_speed.values().all(func(v): return float(v) < squad), "the squad (%.0f u/s) still outruns every chaser" % squad)
    print("C112 chase speed: ", ", ".join(rows))

# Pack sizes, how many per room and how far apart, over ten maps each, against C-111's settings
# on the same seeds.
func packs_spread():
    var old_cfg: Dictionary = dcfg.duplicate(true)
    old_cfg.packs.merge(C111_PACKS, true)
    var out := {}
    for tag in ["c111", "c112"]:
        var c: Dictionary = old_cfg if tag == "c111" else dcfg
        var sizes := 0
        var packs := 0
        var mobs := 0
        var near_sum := 0.0
        var near_n := 0
        var spread_sum := 0.0
        var spread_n := 0
        var min_gap := INF
        var crowd := 0.0
        var crowd_n := 0
        for boss in [false, true]:
            for seed in range(1, 11):
                var m := DungeonGen.generate(c, seed, boss)
                for i in range(m.rooms.size()):
                    var ps: Array = m.packs.filter(func(p): return p.room == i)
                    if ps.size() < 2:
                        continue
                    # How much of the room the packs cover: their centres' spread over the room's size.
                    var r: Rect2i = m.rooms[i]
                    var lo := Vector2(INF, INF)
                    var hi := -lo
                    for p in ps:
                        lo = lo.min(p.center)
                        hi = hi.max(p.center)
                    spread_sum += ((hi - lo) / (Vector2(r.size) * m.tile)).length() / sqrt(2.0)
                    spread_n += 1
                    for p in ps:
                        var best := INF
                        for q in ps:
                            if q != p:
                                best = minf(best, p.center.distance_to(q.center))
                        near_sum += best / m.tile
                        near_n += 1
                        min_gap = minf(min_gap, best / m.tile)
                var all: Array = []
                for p in m.packs:
                    for u in p.units:
                        all.append(u[1])
                for x in all:
                    for y in all:
                        if x != y and x.distance_to(y) < 300.0:
                            crowd += 1
                    crowd_n += 1
                for p in m.packs:
                    packs += 1
                    sizes += p.units.size()
                    mobs += p.units.size()
                    if tag == "c112":
                        check(p.units.size() >= int(dcfg.packs.size[0]) and p.units.size() <= int(dcfg.packs.size[1]), "pack of %d" % p.units.size())
        out[tag] = {"size": float(sizes) / packs, "packs": packs / 20.0, "mobs": mobs / 20.0, "near": near_sum / near_n,
            "min_gap": min_gap, "spread": spread_sum / spread_n, "crowd": crowd / crowd_n}
    var a: Dictionary = out.c111
    var b: Dictionary = out.c112
    check(b.size <= 2.6 and b.size < a.size - 1.0, "packs smaller (%.1f vs %.1f a pack)" % [b.size, a.size])
    check(b.near > a.near, "packs farther apart (nearest pack %.1f vs %.1f tiles)" % [b.near, a.near])
    check(b.min_gap >= float(dcfg.packs.gap) - 0.01, "no two packs closer than gap (%.1f tiles)" % b.min_gap)
    check(b.spread > a.spread, "packs spread wider over their room (%.2f vs %.2f of its size)" % [b.spread, a.spread])
    check(b.mobs >= 0.65 * a.mobs, "still a full map of enemies (%.1f vs %.1f)" % [b.mobs, a.mobs])
    check(b.crowd < 0.6 * a.crowd, "far fewer enemies close round each enemy (%.2f vs %.2f within 300)" % [b.crowd, a.crowd])
    print("C112 packs (20 maps): C-111 %.1f a pack, %.1f packs, %.1f enemies a map, nearest pack %.1f tiles, spread %.2f, %.2f enemies within 300; C-112 %.1f a pack, %.1f packs, %.1f enemies, nearest %.1f tiles (min %.1f), spread %.2f, %.2f within 300" % [
        a.size, a.packs, a.mobs, a.near, a.spread, a.crowd, b.size, b.packs, b.mobs, b.near, b.min_gap, b.spread, b.crowd])

# Idle enemies stroll round their spot (within radius, on the floor, never through a wall), the
# same way every time for a seed, and still wake up when the squad comes.
func wander():
    var w: Dictionary = dcfg.ai.wander
    var positions := []
    for rep in range(2):
        var s := sim("dungeon_01", 3)
        var homes := {}
        var moved := {}
        var far := 0.0
        var off_floor := 0
        for m in s.mobs:
            homes[m.id] = m.p
        for k in range(60 * 12):
            s.step()
            for m in s.mobs:
                if m.ai != "idle":
                    continue
                if m.p.distance_to(homes[m.id]) > 20.0:
                    moved[m.id] = true
                far = maxf(far, m.p.distance_to(m.home))
                if not DungeonGen.floor_at(s.map, DungeonGen.tile_of(s.map, m.p)):
                    off_floor += 1
        var idle: Array = s.mobs.filter(func(m): return m.ai == "idle")
        positions.append(var_to_str(s.mobs.map(func(m): return m.p)))
        if rep == 0:
            check(idle.size() >= s.mobs.size() - 6, "the squad standing in the start room wakes no pack far away (%d of %d idle)" % [idle.size(), s.mobs.size()])
            check(moved.size() >= 0.85 * idle.size(), "idle enemies stroll: %d of %d left their spot in 12 s" % [moved.size(), idle.size()])
            check(far <= float(w.radius) + float(dcfg.ai.mob_radius) + 4.0, "they stay round their spot (farthest %.0f, radius %.0f)" % [far, float(w.radius)])
            check(off_floor == 0, "never off the floor (%d)" % off_floor)
            check(s.wanders > idle.size(), "%d strolls" % s.wanders)
            print("C112 wander: %d of %d idle enemies strolled in 12 s, %d strolls, farthest %.0f from the spot" % [moved.size(), idle.size(), s.wanders, far])
            # A strolling pack still turns to chase when the squad comes into view.
            var m: Dictionary = idle[0]
            var spot = null
            for a in range(16):
                var p := DungeonGen.resolve(s.map, m.p + Vector2.RIGHT.rotated(TAU * a / 16.0) * 220.0, 40.0)
                if s.can_see(m.p, p) and p.distance_to(m.p) < float(dcfg.ai.alert_radius) - 30.0:
                    spot = p
                    break
            check(spot != null, "a spot in view of a strolling enemy")
            if spot != null:
                put(s, spot)
                s.step()
                s.step()
                check(m.ai == "chase" and m.stroll == null, "a strolling enemy turns to chase (%s)" % m.ai)
    check(positions[0] == positions[1], "the same seed strolls the same way")

# ---- the boss ----

# The boss stage with only the boss left, tough enough to last the test, and the squad at tile
# (x, y) of the arena (layout coordinates).
func boss_sim(x: int, y: int) -> DungeonSim:
    var s := sim("dungeon_02", 2)
    var b = s.find_mob(s.boss_id)
    only(s, [b])
    b.max_hp = 1000000.0
    b.hp = b.max_hp
    put(s, at(s, x, y))
    return s

func at(s: DungeonSim, x: int, y: int) -> Vector2:
    var r := s.arena_rect()
    return DungeonGen.centre_of(s.map, r.position + Vector2i(x, y))

func boss(s: DungeonSim) -> Dictionary:
    return s.find_mob(s.boss_id)

# Steps with the heroes held at their places round p (they do not walk into or out of a lane).
func hold(s: DungeonSim, p: Vector2, n: int) -> Array:
    var ev: Array = []
    for k in range(n):
        put(s, p)
        s.step()
        ev.append_array(s.drain_events())
    return ev

func hurt(ev: Array, attack: String) -> int:
    return ev.filter(func(e): return e.type == "team_damage" and str(e.get("attack_id", "")).begins_with(attack)).size()

func cast(s: DungeonSim, sid: String):
    var b := boss(s)
    b.cd = 0
    b.then = sid
    s.drain_events()

func boss_charge():
    # Boss on its spot (top middle), the squad straight below in the open: the lane runs at the
    # squad and a little past it, no wall at its end.
    var s := boss_sim(13, 20)
    var p := s.center
    cast(s, "charge")
    var ev := hold(s, p, 1)
    var b := boss(s)
    check(b.tell != null and b.tell.get("dash") == "charge" and b.tell.shape == "line", "charge: a red lane warning")
    if b.tell == null:
        return
    var tell: Dictionary = b.tell
    var start: Vector2 = b.p
    check(not bool(tell.wall), "open ground past the squad: no wall at the lane's end")
    check(tell.to.distance_to(start) > start.distance_to(p), "the lane runs past the squad (%.0f vs %.0f)" % [tell.to.distance_to(start), start.distance_to(p)])
    var windup := int(tell.go_tick) - int(tell.start_tick)
    check(windup >= s.ticks(0.8), "warned %.2f s before it rushes" % (windup / 60.0))
    ev = hold(s, p, windup - 2)
    check(b.p == start, "it stands still while the lane is warned")
    var id := str(tell.attack_id)
    ev = hold(s, p, 60)
    check(b.dash == null and b.tell == null, "the rush is over within a second")
    check(b.p.distance_to(tell.to) < 1.0, "it rushed down the whole lane (%.0f away from its end)" % b.p.distance_to(tell.to))
    check(start.distance_to(b.p) > 600.0, "a big move across the arena (%.0f)" % start.distance_to(b.p))
    check(hurt(ev, id) >= 1, "heroes standing in the lane are hit (%d)" % hurt(ev, id))
    check(ev.any(func(e): return e.type == "boss_charge"), "boss_charge event")
    check(b.stun == 0, "no wall: not dazed")
    # Dodge: the squad steps out of the lane once it is warned; nobody is hit.
    s = boss_sim(13, 20)
    cast(s, "charge")
    hold(s, p, 1)
    b = boss(s)
    tell = b.tell
    id = str(tell.attack_id)
    var side := at(s, 20, 20)
    ev = hold(s, side, 120)
    check(hurt(ev, id) == 0, "stepping out of the lane dodges the charge")
    check(ev.any(func(e): return e.type == "enemy_miss" and str(e.attack_id) == id), "counted as a miss")

func boss_charge_wall():
    # The squad just above the rubble in the arena's lower half: the lane past it ends on the
    # rubble, the boss crashes into it and is dazed (the dungeon_ogre_dazed buff: stunned, takes more).
    var s := boss_sim(13, 25)
    var p := s.center
    cast(s, "charge")
    hold(s, p, 1)
    var b := boss(s)
    check(b.tell != null and bool(b.tell.wall), "lane ends on an obstacle")
    if b.tell == null:
        return
    var side := at(s, 20, 24)
    var ev := hold(s, side, s.ticks(1.1) + 60)
    check(b.stun > 0 and not Combat.buff(b.combat, "dungeon_ogre_dazed").is_empty(), "crashed into the rubble: dazed (stun %d ticks)" % b.stun)
    check(ev.any(func(e): return e.type == "boss_daze"), "boss_daze event")
    check(Combat.stat(s.data, b.combat, "dmg_taken") > 0.0, "dazed, it takes more damage (%.2f)" % Combat.stat(s.data, b.combat, "dmg_taken"))
    check(s.dazes == 1, "one daze counted")
    check(DungeonGen.resolve(s.map, b.p, 46.0).distance_to(b.p) < 0.5, "the boss stands clear of the obstacle")
    var stun := int(b.stun)
    hold(s, side, stun + 2)
    check(b.stun == 0, "the daze wears off")

func boss_leap():
    # Squad far down the arena: the leap's circle is on the farthest hero; the boss is in the air
    # (air buff), lands there and hits whoever is still inside.
    var s := boss_sim(13, 28)
    var p := s.center
    cast(s, "leap")
    hold(s, p, 1)
    var b := boss(s)
    check(b.tell != null and b.tell.get("dash") == "leap" and b.tell.shape == "circle", "leap: a red circle warning")
    if b.tell == null:
        return
    var tell: Dictionary = b.tell
    var start: Vector2 = b.p
    var far := 0.0
    for h in s.heroes:
        far = maxf(far, h.p.distance_to(start))
    check(tell.center.distance_to(start) > 700.0, "it leaps far (%.0f)" % tell.center.distance_to(start))
    check(s.heroes.any(func(h): return h.p.distance_to(tell.center) < 60.0), "the circle is on a hero's foot")
    var id := str(tell.attack_id)
    var air := false
    var ev: Array = []
    var lifted := false
    while b.dash != null and ev.size() < 100000:
        put(s, p)
        s.step()
        ev.append_array(s.drain_events())
        if b.dash != null and s.tick_count >= int(b.dash.go_tick):
            air = air or not Combat.buff(b.combat, "dungeon_ogre_air").is_empty()
            lifted = lifted or (b.p.distance_to(start) > 50.0 and b.p.distance_to(tell.center) > 50.0)
        elif b.dash != null:
            check(b.p == start, "it crouches on its spot while the circle is warned")
    check(air, "in the air it carries the air buff")
    check(lifted, "it flies over the arena to the circle")
    check(b.p.distance_to(tell.center) < 1.0, "lands on the circle")
    check(Combat.buff(b.combat, "dungeon_ogre_air").is_empty(), "air buff off on landing")
    check(hurt(ev, id) >= 1, "heroes in the circle are hit (%d)" % hurt(ev, id))
    check(ev.any(func(e): return e.type == "boss_leap"), "boss_leap event")
    # Dodge: out of the circle before it lands.
    s = boss_sim(13, 28)
    cast(s, "leap")
    hold(s, p, 1)
    b = boss(s)
    id = str(b.tell.attack_id)
    ev = hold(s, at(s, 4, 18), s.ticks(2.5))
    check(hurt(ev, id) == 0, "walking out of the circle dodges the leap")
    # Squad close by: it still leaps at least min_dist, past the squad.
    s = boss_sim(13, 13)
    cast(s, "leap")
    hold(s, s.center, 1)
    b = boss(s)
    check(b.tell.center.distance_to(b.p) >= float(dcfg.abilities.dungeon_ogre_leap.min_dist) - 61.0, "a near squad: it leaps at least min_dist (%.0f)" % b.tell.center.distance_to(b.p))
    check(s.in_arena(b.tell.center), "the circle stays in the arena")

func boss_shift():
    # Shift: to an arena spot away from the boss and min_dist..max_dist from the squad, then the
    # sweep from there at once.
    var s := boss_sim(13, 20)
    var p := s.center
    cast(s, "shift")
    hold(s, p, 1)
    var b := boss(s)
    check(b.tell != null and b.tell.get("dash") == "leap", "shift: a warned leap")
    if b.tell == null:
        return
    var start: Vector2 = b.p
    var to: Vector2 = b.tell.center
    var d := to.distance_to(p)
    var row: Dictionary = dcfg.abilities.dungeon_ogre_shift
    check(d >= float(row.min_dist) - 1.0 and d <= float(row.max_dist) + 1.0, "the spot is %.0f from the squad (%.0f..%.0f)" % [d, float(row.min_dist), float(row.max_dist)])
    check(to.distance_to(start) > 500.0, "it crosses the arena (%.0f)" % to.distance_to(start))
    var ev := hold(s, p, s.ticks(1.5))
    check(ev.any(func(e): return e.type == "boss_shift"), "landed")
    var sweep: Array = ev.filter(func(e): return e.type == "warn" and str(e.get("skill", "")) == "sweep")
    check(not sweep.is_empty(), "then opens the sweep at once")
    if not sweep.is_empty():
        var land: Array = ev.filter(func(e): return e.type == "boss_shift")
        check(int(sweep[0].tick) - int(land[0].tick) <= 2, "the sweep starts right after landing (%d ticks)" % (int(sweep[0].tick) - int(land[0].tick)))
        check(sweep[0].parts[0].from.distance_to(to) < 1.0, "from the spot it landed on")

func boss_gap():
    # The squad beyond the slam's reach: the boss does not wait, it closes in with a charge or leap.
    var s := boss_sim(13, 29)
    var b := boss(s)
    b.rot = 1                       # next in rotation: slam (needs reach)
    b.cd = 0
    s.drain_events()
    hold(s, s.center, 1)
    check(b.tell != null and str(b.tell.skill) in ["charge", "leap"], "a far squad: a gap closer instead of the slam (%s)" % (b.tell.skill if b.tell != null else "none"))
    check(int(b.rot) == 1, "the rotation waits for the slam")
    # Out of the arena (and out of reach): the boss stays asleep.
    s = sim("dungeon_02", 2)
    b = boss(s)
    s.drain_events()
    for k in range(120):
        s.step()
    check(b.tell == null and b.p == DungeonGen.room_centre(s.map, s.map.boss_room), "the squad in the start room: the boss waits on its spot")

# A squad kiting round the arena fights the boss alone for a while: where the boss goes. It
# follows over most of the arena both ways and most of its ninths, with all three big moves.
func boss_whole_arena():
    var s := boss_sim(13, 30)
    var b := boss(s)
    var r := s.arena_rect()
    var t: float = s.map.tile
    var lo := Vector2(INF, INF)
    var hi := -lo
    var cells := {}
    var hits := 0
    for k in range(60 * 75):
        Fake.drive(s)
        s.step()
        for e in s.drain_events():
            if e.type == "team_damage":
                hits += 1
        var q: Vector2 = (b.p / t) - Vector2(r.position)
        lo = lo.min(q)
        hi = hi.max(q)
        cells[Vector2i(clampi(int(q.x * 3.0 / r.size.x), 0, 2), clampi(int(q.y * 3.0 / r.size.y), 0, 2))] = true
    var cover := (hi - lo) / Vector2(r.size)
    check(cover.x >= 0.55 and cover.y >= 0.55, "the boss ranges over the arena (%.0f%% x %.0f%% of it)" % [cover.x * 100, cover.y * 100])
    check(cells.size() >= 6, "it visits %d of the arena's 9 parts" % cells.size())
    for sid in ["charge", "leap", "shift"]:
        check(int(s.boss_moves.get(sid, 0)) >= 3, "%s used (%d)" % [sid, int(s.boss_moves.get(sid, 0))])
    print("C112 boss 75 s, squad kiting round the arena: ranged over %.0f%% x %.0f%% of the arena, %d of 9 parts; moves %s; %d dazes; %d hits on the team" % [
        cover.x * 100, cover.y * 100, cells.size(), var_to_str(s.boss_moves).replace("\n", " "), s.dazes, hits])

# A player kiting round the arena: out of a red warning first (the autopilot's dodge), else on to
# the next of four spots near the arena's corners (the heroes fight what comes into reach).
# KES-C-133: the rally point's own dodge (the pilot's dodge now drags a hero out first, which changes the
# kiting this measures).
class Fake:
    static func drive(s):
        var g = Pilot.dodge_center(s)
        if g == null:
            var r: Rect2i = s.arena_rect()
            var ring := [Vector2i(4, 8), Vector2i(23, 8), Vector2i(23, 28), Vector2i(4, 28)]
            var i := int(s.get_meta("ring", 0))
            var to := DungeonGen.centre_of(s.map, r.position + ring[i])
            if to.distance_to(s.center) < 80.0:
                s.set_meta("ring", (i + 1) % ring.size())
            g = to
        s.set_drive((g - s.center).normalized())

# ---- trees ----

func trees():
    var m := DungeonGen.generate(dcfg, 2, false)
    var ids: Array = dcfg.art.themes.jungle.edge_trees.ids
    var jp := DungeonGround.standing_props(m, dcfg, "jungle")
    var dp := DungeonGround.standing_props(m, dcfg, "dungeon")
    var edge: Array = jp.filter(func(p): return p[2].get("edge", false))
    check(edge.size() >= 15, "tall trees stand along the jungle's top walls (%d)" % edge.size())
    check(dp.all(func(p): return not p[2].get("edge", false)), "none in the dungeon theme")
    check(edge.all(func(p): return ids.has(p[2].id)), "edge trees are tree sprites")
    var kinds := {}
    for p in jp:
        if not p[2].get("edge", false) and p[2].id != "door_post" and p[2].id != "crates":
            kinds[p[2].id] = true
    check(kinds.size() >= 2, "the jungle's pillar obstacles use several tree sprites (%s)" % str(kinds.keys()))
    check(var_to_str(jp) == var_to_str(DungeonGround.standing_props(m, dcfg, "jungle")), "the same map stands the same trees")
    for e in edge:
        var wt := DungeonGen.tile_of(m, e[2].foot - Vector2(0, 10))
        check(m.grid[wt.y * m.cols + wt.x] == DungeonGen.WALL and DungeonGen.floor_at(m, wt + Vector2i(0, 1)), "an edge tree stands on a wall face")
    for id in ["pillar", "pillar_b", "edge_tree", "edge_tree_b"]:
        var img := DungeonGround.art_img(dcfg, id, "jungle")
        check(img != null and img.get_height() >= 96 and img.get_height() > img.get_width() * 1.4, "%s is a tall tree (%s)" % [id, str(img.get_size()) if img != null else "missing"])

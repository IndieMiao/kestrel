extends SceneTree
# KES-C-107 dungeon experiment: generator, enemy alert / chase / leash, the clear goal, the view's
# camera. Headless.
#   godot --headless --path game --script res://tests/c107_dungeon.gd
const DungeonGen = preload("res://src/battle/dungeon_gen.gd")
const DungeonSim = preload("res://src/battle/dungeon_sim.gd")
const DungeonFlow = preload("res://src/ui/dungeon_flow.gd")
const Content = preload("res://src/battle/battle_content.gd")
const Ground = preload("res://src/battle/ground.gd")
const Pilot = preload("res://tests/lib/dungeon_pilot.gd")
const TEAM := {"lead": "bruno", "aids": ["penny", "nick"]}
const SETTINGS := "user://c107_dungeon_settings.cfg"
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
    generator()
    no_respawn()
    chase_round_wall()
    leash_and_home()
    alert_and_pack()
    hidden_not_targeted()
    boss_death_keeps_the_rest()
    clears()
    camera()
    DirAccess.remove_absolute(SETTINGS)
    print("C107_DUNGEON failures=", failures)
    quit(1 if failures else 0)

func sim(stage := "dungeon_01", seed := 3) -> DungeonSim:
    var s := DungeonSim.new(content, stage, {"dungeon_seed": seed, "team": TEAM, "upgrades": false, "seed": 7})
    s.step()
    return s

# ---- generator ----

func generator():
    var screen_w := 720.0
    var screen_h := 1065.0 / 0.7      # ground units of one battle screen (follow.json battle_map)
    var a := DungeonGen.generate(dcfg, 1)
    var b := DungeonGen.generate(dcfg, 1)
    check(a.grid == b.grid and var_to_str(a.packs) == var_to_str(b.packs) and a.rooms == b.rooms, "same seed, same map and packs")
    var grids := {}
    for seed in range(1, 21):
        var m := DungeonGen.generate(dcfg, seed)
        grids[m.grid] = 1
        check(m.four_ways, "seed %d: rooms left, right, above and below the start %s" % [seed, m.ways])
        check(m.cols * m.tile >= 2.0 * screen_w and m.rows * m.tile >= 1.5 * screen_h, "seed %d: wider and taller than a screen" % seed)
        var floor := 0
        for v in m.grid:
            floor += 1 if v == DungeonGen.FLOOR else 0
        var walk: PackedInt32Array = DungeonGen.bfs(m.grid, m.cols, m.rows, DungeonGen._mid(m.rooms[m.start]), -1)
        var reached := 0
        for v in walk:
            if v >= 0:
                reached += 1
        check(reached == floor, "seed %d: every floor tile is reachable from the start (%d / %d)" % [seed, reached, floor])
        check(m.boss_room == -1 and m.rooms.size() >= 6, "seed %d: %d rooms, no boss arena on a no-boss map (KES-C-111: fewer, bigger rooms)" % [seed, m.rooms.size()])
        var n := 0
        for p in m.packs:
            check(p.room != m.start, "seed %d: no pack in the start room" % seed)
            for u in p.units:
                n += 1
                check(DungeonGen.floor_at(m, DungeonGen.tile_of(m, u[1])), "seed %d: unit on the floor" % seed)
        check(n >= 30, "seed %d: %d enemies on the map" % [seed, n])
    check(grids.size() == 20, "20 seeds, 20 different maps (%d)" % grids.size())

# ---- no respawn ----

func no_respawn():
    var s := sim()
    var spawns := 0
    var late := 0
    for k in range(60 * 20):
        s.step()
        for e in s.drain_events():
            if e.type == "spawn":
                spawns += 1
                late += 1 if int(e.tick) > 1 else 0
    check(late == 0, "nothing spawns after the start (%d late)" % late)
    check(s.total_mobs > 0 and s.mobs_left() == s.total_mobs - s.kills, "left = total - kills (%d, %d, %d)" % [s.mobs_left(), s.total_mobs, s.kills])

# Puts the squad on p (heroes on their slots, out of the walls).
func place(s: DungeonSim, p: Vector2):
    s.center = p
    s.goal = p
    s.set_drive(Vector2.ZERO)
    for h in s.heroes:
        h.p = s._clamp_hero(p + s.pair(h.stats.offset))
        h.target = s.NO_TARGET
        h.returning = false

func only(s: DungeonSim, keep: Array):
    s.mobs = s.mobs.filter(func(m): return keep.has(m))

# A floor point near d (dmin..dmax) from mob m's home that m cannot see, with a walk round
# the walls at least detour x the straight line.
func hidden_spot(s: DungeonSim, m: Dictionary, dmin: float, dmax: float, detour: float):
    var map: Dictionary = s.map
    var walk := DungeonGen.bfs(map.grid, map.cols, map.rows, DungeonGen.tile_of(map, m.p), -1)
    for y in range(map.rows):
        for x in range(map.cols):
            var t := Vector2i(x, y)
            if not DungeonGen.floor_at(map, t):
                continue
            var p := DungeonGen.centre_of(map, t)
            var d := p.distance_to(m.p)
            if d < dmin or d > dmax or s.can_see(m.p, p):
                continue
            if walk[y * map.cols + x] * map.tile < detour * d:
                continue
            # The squad's slots must fit there too, and the rally circle must not be pushed off it.
            if DungeonGen.resolve(map, p, float(dcfg.squad.center_radius)).distance_to(p) < 0.5 and s.heroes.all(func(h): return DungeonGen.floor_at(map, DungeonGen.tile_of(map, p + s.pair(h.stats.offset)))):
                return p
    return null

func chase_round_wall():
    var found := false
    for seed in range(1, 12):
        var s := sim("dungeon_01", seed)
        for m in s.mobs:
            if m.unit == "archer":
                continue        # KES-C-111: an archer may shoot over a low obstacle from where it stands
            var p = hidden_spot(s, m, 200.0, 520.0, 1.3)
            if p == null:
                continue
            found = true
            only(s, [m])
            place(s, p)
            m.ai = "chase"
            var start: Vector2 = m.p
            var walked := 0.0
            var prev: Vector2 = m.p
            var reached := false
            var in_wall := false
            for k in range(60 * 15):
                s.step()
                walked += prev.distance_to(m.p)
                prev = m.p
                in_wall = in_wall or not DungeonGen.floor_at(s.map, DungeonGen.tile_of(s.map, m.p))
                var h := s._nearest_hero(m.p)
                if m.hp <= 0 or (m.p.distance_to(h.p) <= s.reach_of(s.unit(m)) + 60.0 and s.can_see(m.p, h.p)):
                    reached = true
                    break
            check(reached, "seed %d: a chasing %s walks round the wall to the squad" % [seed, m.unit])
            check(not in_wall, "seed %d: it never stands in a wall" % seed)
            # KES-C-111: the heroes come out to meet it once the rally point sees it (0.8 before)
            check(walked > start.distance_to(p) * 0.5, "seed %d: it walked a way round (%.0f for %.0f straight)" % [seed, walked, start.distance_to(p)])
            check(str(m.ai) == "chase", "seed %d: still chasing" % seed)
            break
        if found:
            break
    check(found, "a mob and a spot round a wall from it")

func leash_and_home():
    var s := sim("dungeon_01", 4)
    var m: Dictionary = s.mobs.filter(func(x): return x.unit == "goblin")[0]
    only(s, [m])
    # KES-C-111: tough enough that the heroes' hits still in flight cannot kill it (that ended the run)
    m.max_hp = 10000.0
    m.hp = m.max_hp
    m.seen_hp = m.hp
    # Near it first (it sees the squad and chases), then the squad is gone far away.
    var near := DungeonGen.resolve(s.map, m.p + Vector2(0, 200), 40.0)
    place(s, near)
    for k in range(20):
        s.step()
    check(str(m.ai) == "chase", "a hero in view inside the alert radius: chase (%s)" % m.ai)
    var far := Vector2.ZERO
    for i in range(s.map.rooms.size()):
        var c := DungeonGen.room_centre(s.map, i)
        if c.distance_to(m.home) > far.distance_to(m.home):
            far = c
    check(far.distance_to(m.home) > float(dcfg.ai.leash_radius) + 100.0, "a room beyond the leash")
    m.p = DungeonGen.resolve(s.map, m.p + Vector2(40, 0), 20.0)
    m.hp = m.max_hp * 0.5
    m.seen_hp = m.hp
    place(s, far)
    var went := false
    var home := false
    var at_home := INF
    # KES-C-112: an idle enemy strolls round its spot, so where it stands is read on the tick it
    # arrives (mob_home), which may already come within these 90 ticks (it was 40 from home).
    for k in range(90):
        s.step()
        for e in s.drain_events():
            went = went or e.type == "mob_return"
            if e.type == "mob_home" and not home:
                home = true
                at_home = m.p.distance_to(m.home)
    check(went and str(m.ai) in ["return", "idle"], "squad beyond the leash: it goes home (%s)" % m.ai)
    for k in range(60 * 30):
        if home:
            break
        s.step()
        for e in s.drain_events():
            if e.type == "mob_home" and not home:
                home = true
                at_home = m.p.distance_to(m.home)
    check(home and str(m.ai) == "idle" and at_home <= float(dcfg.ai.home_settle) + 1.0, "back on its spot and idle (%.1f away)" % at_home)
    check(is_equal_approx(m.hp, m.max_hp), "whole again at home")

func alert_and_pack():
    var s := sim("dungeon_01", 5)
    var pk := -1
    for i in range(s.map.packs.size()):
        if s.map.packs[i].units.size() >= 3:
            pk = i
            break
    var mates: Array = s.mobs.filter(func(x): return int(x.get("pack", -9)) == pk)
    var first: Dictionary = mates[0]
    var far: Array = s.mobs.filter(func(x): return x.p.distance_to(first.p) > 1800.0)
    check(not far.is_empty(), "a pack far away")
    var spot = null
    for a in range(16):
        var p := DungeonGen.resolve(s.map, first.p + Vector2.RIGHT.rotated(TAU * a / 16.0) * 250.0, 40.0)
        if s.can_see(first.p, p) and p.distance_to(first.p) < float(dcfg.ai.alert_radius) - 20.0:
            spot = p
            break
    check(spot != null, "a spot in view of the pack")
    if spot == null:
        return
    for m in mates:
        check(str(m.ai) == "idle", "idle before")
    place(s, spot)
    s.step()
    s.step()
    for m in mates:
        if m.p.distance_to(first.p) <= float(dcfg.ai.pack_radius):
            check(str(m.ai) == "chase", "pack mate %d alerted with the first" % m.id)
    check(far.all(func(x): return str(x.ai) == "idle"), "the far pack stays idle")
    # Hurt from out of view: it turns to chase (and, the squad being beyond its leash, goes home).
    var x: Dictionary = far[0]
    s.drain_events()
    x.hp -= 1.0
    s.step()
    var ev: Array = s.drain_events()
    check(ev.any(func(e): return e.type == "mob_alert" and int(e.target) == int(x.id)), "a hurt enemy turns to chase")
    check(str(x.ai) == "return", "out of its leash it goes home (%s)" % x.ai)

func hidden_not_targeted():
    var found := false
    for seed in range(1, 15):
        var s := sim("dungeon_01", seed)
        var pair = behind_wall(s, float(s.cfg.radius) - 10.0)
        if pair == null:
            continue
        found = true
        only(s, [])
        s._add_pack_mob("goblin", pair[1], 99)
        var m: Dictionary = s.mobs[0]
        place(s, pair[0])
        var locked := false
        for k in range(30):
            s.step()
            # KES-C-111: pinned there (an obstacle is small; it would walk round it into view)
            m.p = pair[1]
            m.ai = "idle"
            locked = locked or s.heroes.any(func(h): return h.target == m.id)
        check(m.p.distance_to(s.center) <= float(s.cfg.radius) and not s.can_see(s.center, m.p), "inside the circle, behind a wall")
        check(not locked, "seed %d: no hero locks an enemy the rally point cannot see" % seed)
        break
    check(found, "a spot with an enemy inside the circle behind a wall")

# [squad spot, enemy spot]: floor tile centres at most r apart with no line between them; the
# squad's slots fit on the floor there.
func behind_wall(s: DungeonSim, r: float):
    var map: Dictionary = s.map
    var n := ceili(r / map.tile)
    for y in range(map.rows):
        for x in range(map.cols):
            var c := DungeonGen.centre_of(map, Vector2i(x, y))
            if not DungeonGen.floor_at(map, Vector2i(x, y)):
                continue
            if not s.heroes.all(func(h): return DungeonGen.floor_at(map, DungeonGen.tile_of(map, c + s.pair(h.stats.offset)))):
                continue
            if DungeonGen.resolve(map, c, float(dcfg.squad.center_radius)).distance_to(c) > 0.5:
                continue
            for dy in range(-n, n + 1):
                for dx in range(-n, n + 1):
                    var t := Vector2i(x + dx, y + dy)
                    var q := DungeonGen.centre_of(map, t)
                    if DungeonGen.floor_at(map, t) and q.distance_to(c) <= r and not s.can_see(c, q):
                        return [c, q]
    return null

func boss_death_keeps_the_rest():
    var s := sim("dungeon_02", 3)
    var boss = s.find_mob(s.boss_id)
    check(boss != null and boss.unit == "ogre", "the boss stage has its boss")
    var n := s.mobs.size()
    boss.hp = 0
    for k in range(60 * 4):
        s.step()
    check(s.boss_dead and s.outcome == "" and not s.mobs.is_empty() and s.find_mob(s.boss_id) == null,
        "boss down, the rest still to clear (%s, %d of %d left)" % [s.outcome, s.mobs.size(), n])
    check(not s.goal_met(), "the goal waits for the whole map")
    s.mobs.clear()
    s.step()
    check(s.outcome == "victory", "map clear: victory (%s)" % s.outcome)

# The autopilot clears a no-boss and a boss stage through the flow.
func clears():
    for c in [["dungeon_01", 3], ["dungeon_02", 3]]:
        var f := DungeonFlow.new(content, {}, SETTINGS, "")
        f.next_seed = c[1]
        f.new_run(c[0])
        f.sim.opts["seed"] = 7      # the run's random streams (upgrade offers) fixed for the test
        f.sim.reset()
        check(f.trial and f.dungeon_seed == c[1], "%s: a trial on seed %d" % c)
        var n := 0
        var boss_left := -1
        while f.sim.outcome == "" and n < 60 * 300:
            Pilot.drive(f)
            f.step()
            Pilot.pick(f)
            n += 1
            if boss_left < 0 and f.sim.boss_dead:
                boss_left = f.sim.mobs_left()
        check(f.sim.outcome == "victory" and f.sim.mobs.is_empty(), "%s seed %d: cleared (%s after %.0f s, %d left)" % [c[0], c[1], f.sim.outcome, n / 60.0, f.sim.mobs_left()])
        check(f.hud().wave_label == str(dcfg.text.left) % 0, "%s: 剩余 0 (%s)" % [c[0], f.hud().wave_label])
        if c[0] == "dungeon_02":
            check(f.sim.boss_dead, "the boss fell on the way")
        check(f.next_stage_id() == c[0] and f.text("next_stage") == str(dcfg.text.new_map), "%s: the result offers 换一张图" % c[0])
        var seed: int = f.dungeon_seed
        f.retry()
        check(f.dungeon_seed == seed and f.sim.map.grid == DungeonGen.generate(dcfg, seed, c[0] == "dungeon_02").grid, "重试 keeps the map")
        f.open_home()
        f.new_run(c[0])
        check(f.dungeon_seed == seed + 1, "a new run takes the next seed")
        check(f.campaign.unlocked("dungeon_02") and f.campaign.unlocked("pine_01") and not f.campaign.unlocked("pine_02"),
            "dungeon stages open, the campaign's own chain kept")

func camera():
    var view = load("res://scenes/dungeon.tscn").instantiate()
    view.save_dir = ""
    view.settings_path = SETTINGS
    view.manual = true
    view.home_at_start = false
    root.add_child(view)
    var f = view.flow
    f.next_seed = 6
    f.new_run("dungeon_01")
    view.tick(1.0 / 60.0)
    var at: Array = f.data.dungeon.view.camera_screen
    var on: Vector2 = Ground.to_screen(f.sim.cfg, f.sim.center) + view.cam
    check(on.distance_to(Vector2(at[0], at[1])) < 1.0 or view.cam.x == 0.0 or view.cam.y == 0.0, "the rally point sits on the camera spot (%s)" % on)
    check(f.input.cam == view.cam.round(), "the finger mapping knows the camera")
    var lo: Vector2 = view.cam
    var hi: Vector2 = view.cam
    var off_screen := 0
    var field: Rect2 = f.layout("field")
    for k in range(60 * 40):
        Pilot.drive(f)
        view.tick(1.0 / 60.0)
        Pilot.pick(f)
        lo = lo.min(view.cam)
        hi = hi.max(view.cam)
        if not field.has_point(Ground.to_screen(f.sim.cfg, f.sim.center) + view.cam):
            off_screen += 1
    check(hi.x - lo.x > 200.0 and hi.y - lo.y > 200.0, "the camera followed the squad both ways (%s .. %s)" % [lo, hi])
    check(off_screen == 0, "the rally point never left the field on screen (%d ticks)" % off_screen)
    # Kept inside the map.
    f.sim.center = Vector2(f.sim.map.tile * 1.5, f.sim.map.tile * 1.5)
    view.update_camera(10.0)
    check(view.cam.x <= 0.0 and view.cam.y <= 0.0, "never past the map's top left (%s)" % view.cam)
    # A finger in finger mode aims under itself on the moved map.
    f.input.set_control("finger")
    var goal_screen := Vector2(360, 700)
    f.input.set_lift_mode(false)
    view.press(goal_screen, 0)
    var want := Ground.to_ground(f.sim.cfg, goal_screen - f.input.cam, 0.0)
    check(f.sim.goal.distance_to(DungeonGen.resolve(f.sim.map, want, float(f.data.dungeon.squad.center_radius))) < 1.0, "finger goal on the moved map")
    view.queue_free()

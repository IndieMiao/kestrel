extends "res://src/battle/battle_sim.gd"
# KES-C-107 (KES-C-116: the chapter's dungeons, formerly the experiment): BattleSim on a seeded random dungeon (src/battle/dungeon_gen.gd,
# data/dungeon.json). Logic only, no Node or scene access.
#
# The stage comes from dungeon.json stages (options.dungeon_seed picks the map; same seed, same
# map and the same packs). The map is the battle map (follow.json battle_map) widened to the
# dungeon: world_size cols x rows tiles, the squad starts in the start room. Walls stop the
# rally point, the heroes and the enemies (circles pushed out of wall tiles, so they slide along).
#
# Enemies stand in packs in the rooms from the start and never respawn. Each is "idle" until a
# living hero it can see comes within ai.alert_radius, or it is hurt; then it and every idle
# enemy of its pack within pack_radius turn "chase": they walk at chase_speed_mult x their unit
# speed toward their target (straight when they can see it, else down a distance field to the
# rally point round the walls) and fight as on the field (warned skills and normal attacks, only
# at a hero they can see). Once the nearest living hero is more than leash_radius from an
# enemy's spawn spot it turns "return": it walks home (return_speed_mult, down its pack's field),
# fights nobody on the way, is whole again when it arrives (return_heal) and goes idle there.
# Heroes only lock enemies the rally point can see; a hero cut off from the rally point by a wall
# walks the distance field back to it. The goal is the whole map cleared (the boss, when the
# stage has one, counts like any other enemy; its death show no longer clears the rest). The
# kit boss stands in the boss room and casts only while a hero it can see is within kit.reach.
#
# KES-C-112 (third version): chasers run at ai.chase_speed[unit] u/s (else chase_speed_mult x the
# unit's speed); an idle enemy strolls round its spot (ai.wander: a random floor point at most
# radius from home it can walk to straight, at speed, then a pause of pause[0]..pause[1] s; its own
# random stream per run, so a run replays the same) and still turns to chase as before. The kit
# boss is awake while a living hero stands in its arena (or, as before, in view within kit.reach)
# and uses the whole arena: besides the warned moves above, kit moves whose row has shape
#   "charge": a lane locked toward the nearest hero, overshoot past it (at most length), cut short
#             where the boss's body (kit.body) would touch a wall, an obstacle or leave the arena;
#             after windup it rushes
#             down the lane at displace.speed and hurts every hero its lane passes over once; a lane
#             that ended on a wall or obstacle leaves the boss with the row's on_wall buffs (stunned);
#   "leap":   a circle locked on the farthest hero's foot (target "farthest"; at least min_dist from the
#             boss, else that far on the same line) or on one of the arena's spots min_dist..max_dist
#             from the squad and far from the boss (target "spot"); after windup the boss is in the air
#             for air seconds (the row's air_buffs on it), lands there and hurts every hero in the
#             circle; with then, it opens that kit move (the sweep) at once from where it landed.
# A move that needs a hero within kit.reach (slam, sweep, summon) when the nearest is farther:
# the next of kit.gap (charge, leap) instead, the rotation waits. dungeon.json abilities / buffs
# rows join the skill and buff tables (copies; abilities.json and buffs.json are not changed).
#
# KES-C-132 (src/battle/dungeon_loot.gd, dungeon.json props): on the chapter's stages the map also has
# interactable props (leaf piles, camp trash, crates, bone piles, a locked chest), shrines and loot on
# the ground. A hero with no enemy to lock hits a closed prop inside the circle with its normal
# attack; drops are picked up by walking over them; result().haul lists what this run picked up
# (Profile.settle books its items). options.props false: none (tests that pin older numbers).
const DungeonGen = preload("res://src/battle/dungeon_gen.gd")
const DungeonLoot = preload("res://src/battle/dungeon_loot.gd")

var dcfg: Dictionary = {}
var dstage: Dictionary = {}
var map: Dictionary = {}
var dseed := 0
var total_mobs := 0
var to_center := PackedInt32Array()   # walk field (tiles) to the rally point's tile
var _center_tile := Vector2i(-1, -1)
var _home_fields := {}                # pack -> walk field to its spot
var ai: Dictionary = {}
var spawned := false
var returns := 0                      # enemies that gave up and went home (tests, report)
var alerts := 0                       # enemies that turned to chase (tests, report)
var unsticks := 0                     # hero moves the wall rules took over (tests, report)
var wanders := 0                      # KES-C-112: strolls started by idle enemies (tests, report)
var boss_moves := {}                  # ... kit moves the boss opened {sid: n} (tests, report)
var dazes := 0                        # ... charges that ended on a wall (tests, report)
var boss_woke := -1                   # KES-C-116: tick the boss first woke (-1: still asleep)
var _wrng := RandomNumberGenerator.new()   # idle strolls
var _brng := RandomNumberGenerator.new()   # the boss's arena spots
var props_on := false                 # KES-C-132: props, shrines and ground loot on this stage
var pcfg: Dictionary = {}             # ... dungeon.json props (with the stage's overrides)
var props: Array = []                 # ... {id, kind, p, room, hits, radius, locked, open, opened_tick}
var shrines: Array = []               # ... {id, kind, p, room, used, used_tick}
var ground: Array = []                # ... drops on the ground {id, kind, p, from, ready, amount | heal | item}
var boons := {}                       # ... shrine kind -> tick it runs out
var picked := {}                      # ... this run's haul (DungeonLoot.haul)
var _loot_id := 0
var gold_carry := 0.0                 # KES-C-138: the part of a coin 拾取金币 left over (DungeonLoot.pick)

func _init(content: Dictionary = {}, stage_id := "dungeon_01", options := {}):
    var base: Dictionary = content if not content.is_empty() else Content.load_all()
    var d0: Dictionary = base.dungeon if base.has("dungeon") else Content.read("dungeon")
    dstage = stage_entry(base, d0, stage_id)
    assert(not dstage.is_empty(), "unknown dungeon stage " + stage_id)
    dcfg = stage_cfg(d0, dstage.get("over", {}))
    ai = dcfg.ai
    dseed = int(options.get("dungeon_seed", 1))
    map = options.get("dungeon_map", {})
    if map.is_empty():
        map = DungeonGen.generate(dcfg, dseed, bool(dstage.boss))
    pcfg = DungeonLoot.cfg_of(dcfg)
    props_on = DungeonLoot.enabled(dcfg, not chapter_stage(base, stage_id).is_empty()) and bool(options.get("props", true))
    if props_on:
        DungeonLoot.place(dcfg, map, str(dstage.get("theme", "dungeon")), stage_id)
    super(with_dungeon(base, d0, map, stage_id), stage_id, options)

# ---- KES-C-116: the chapter stages ----
# A battle.json stage with a "dungeon" block is played as a dungeon (by BattleFlow); the block
# holds the stage's own numbers: star_time, pay, scale, theme and, section by section, what
# it changes of dungeon.json's map, packs, ai, obstacles, squad and boss (boss present: the stage
# has the arena and that boss). A section's keys replace dungeon.json's (one level, so a
# stage's packs.weights or boss.escort is its own). The stage's field and goal stay for the
# plain BattleSim (the 0.5.0 field, kept as the fallback with the block taken out). dungeon.json
# stages (dungeon_01, dungeon_02) stay as the experiment's own stages.
const OVER_KEYS := ["map", "packs", "ai", "obstacles", "squad", "boss", "props"]

# The battle.json stage stage_id when it has a dungeon block, else {}.
static func chapter_stage(base: Dictionary, stage_id: String) -> Dictionary:
    if not base.has("battle"):
        return {}
    for s in base.battle.stages:
        if str(s.id) == stage_id and s.get("dungeon") is Dictionary:
            return s
    return {}

# True when stage_id is played as a dungeon: a chapter stage with a dungeon block or a
# dungeon.json stage.
static func is_dungeon_stage(base: Dictionary, stage_id: String) -> bool:
    if not chapter_stage(base, stage_id).is_empty():
        return true
    var d: Dictionary = base.get("dungeon", {})
    return d.get("stages", []).any(func(x): return str(x.id) == stage_id)

# {id, name, boss, star_time, pay, scale, theme, reward, over}: the dungeon.json stage, or the
# chapter stage's block (over: its section overrides).
static func stage_entry(base: Dictionary, d: Dictionary, stage_id: String) -> Dictionary:
    var cs := chapter_stage(base, stage_id)
    if not cs.is_empty():
        var b: Dictionary = cs.dungeon
        var over := {}
        for k in OVER_KEYS:
            if b.has(k):
                over[k] = b[k]
        return {"id": str(cs.id), "name": str(cs.name), "boss": b.has("boss"), "star_time": b.star_time,
            "pay": b.pay, "scale": b.scale, "theme": str(b.get("theme", "dungeon")), "reward": str(cs.get("reward", "")),
            "over": over}
    for x in d.get("stages", []):
        if str(x.id) == stage_id:
            return x
    return {}

# dungeon.json with a stage's section overrides on top (copies; one level per section).
static func stage_cfg(d: Dictionary, over: Dictionary) -> Dictionary:
    if over.is_empty():
        return d
    var c := d.duplicate()
    for k in over:
        var sec: Dictionary = d.get(k, {}).duplicate(true)
        sec.merge(over[k], true)
        c[k] = sec
    return c

# content with the dungeon's stage and boss kits in battle and the map's size and start in the
# battle map (copies; the shared content is never changed).
static func with_dungeon(base: Dictionary, d: Dictionary, m: Dictionary, stage_id: String) -> Dictionary:
    var c := base.duplicate()
    c.dungeon = d
    c.battle = base.battle.duplicate()
    var kits: Dictionary = base.battle.boss_kits.duplicate()
    kits.merge(d.boss_kits, true)
    c.battle.boss_kits = kits
    merge_tables(c, base, d)
    Elites.merge_rows(c)        # KES-C-130: the elites' skill rows
    c.battle.stages = base.battle.stages.map(func(s): return stage_def(d, stage_id, base) if s.id == stage_id else s)
    if not c.battle.stages.any(func(s): return s.id == stage_id):
        c.battle.stages = c.battle.stages + [stage_def(d, stage_id, base)]
    c.follow = base.follow.duplicate(true)
    var bm: Dictionary = c.follow.get("battle_map", {})
    var t: float = m.tile
    bm.world_size = [m.cols * t, m.rows * t]
    bm.hero_margin = [t, t, t]
    var s := DungeonGen.room_centre(m, m.start)
    bm.start = [s.x, s.y]
    c.follow.battle_map = bm
    return c

# KES-C-112: dungeon.json "abilities" and "buffs" rows on top of copies of the skill and buff tables.
static func merge_tables(c: Dictionary, base: Dictionary, d: Dictionary):
    for k in ["abilities", "buffs"]:
        if not d.has(k) or not base.has(k):
            continue
        var t: Dictionary = base[k].duplicate()
        var rows: Dictionary = base[k][k].duplicate()
        rows.merge(d[k], true)
        t[k] = rows
        c[k] = t

# The battle.json-style stage of a dungeon stage: field mode with no grid spawns, the whole map
# to clear. A chapter stage keeps its name, reward (first clear) and dungeon block.
static func stage_def(d: Dictionary, stage_id: String, base: Dictionary = {}) -> Dictionary:
    var st := stage_entry(base, d, stage_id)
    var dc := stage_cfg(d, st.get("over", {}))
    var field := {"initial": 0, "cap": 0, "respawn_sec": 9999, "order": ["goblin"], "milestones": [], "scale": st.scale}
    if bool(st.boss):
        var b: Dictionary = dc.boss
        field.boss = {"unit": b.unit, "pos": [0, 0], "hp": b.hp, "hit": b.hit, "kit": b.kit}
    var cs := chapter_stage(base, stage_id)
    return {"id": st.id, "name": st.name, "reward": str(st.get("reward", "")), "barrels": [], "goal": {"clear": true},
        "star_time": st.star_time, "pay": st.pay, "field": field, "dungeon": cs.dungeon if not cs.is_empty() else true}

func reset():
    super.reset()
    spawned = false
    total_mobs = 0
    returns = 0
    alerts = 0
    unsticks = 0
    wanders = 0
    boss_moves = {}
    dazes = 0
    boss_woke = -1
    _wrng.seed = hash("dungeon-wander/%s/%d/%d" % [str(dstage.get("id", "")), dseed, int(opts.get("seed", 0))])
    _brng.seed = hash("dungeon-boss/%s/%d/%d" % [str(dstage.get("id", "")), dseed, int(opts.get("seed", 0))])
    _center_tile = Vector2i(-1, -1)
    _home_fields = {}
    field_slots = []
    DungeonLoot.reset(self)

# ---- spawning: every pack at the start, the boss in the boss room, nothing later ----

func _spawn_field():
    if spawned:
        return
    spawned = true
    var b: Dictionary = field.get("boss", {})
    var packs: Array = map.packs
    if not b.is_empty():
        var at := DungeonGen.room_centre(map, map.boss_room)
        packs = packs.filter(func(p): return p.room != map.boss_room)
        var m := _make_enemy(str(b.unit), at, -1)
        m.hp = float(b.get("hp", bcfg.units[str(b.unit)].hp))
        m.max_hp = m.hp
        m.hit_mult = float(b.get("hit", 1.0))
        m.combat = {"stats": Combat.stats(data, "boss", bcfg.units[str(b.unit)].get("stats", {})), "buffs": [], "side": "boss"}
        boss_id = m.id
        if not kit.is_empty():
            m.merge({"phase": 0, "rot": 0, "roar": 0, "casts": {}, "phase_tick": -1,
                "move": null, "leg": 0, "since_move": 0, "haste": 0, "dash": null, "gaps": 0, "then": ""}, true)
        _ai_init(m, -1)
        mobs.append(m)
        emit("spawn", {"target": m.id, "unit": m.unit, "wave": -1, "pos": m.p, "boss": true})
        if cover_on():
            _cover_place()      # KES-C-116: the kit's rocks first, the escorts keep off them
        var k := 0
        var esc: Dictionary = dcfg.boss.escort
        var names: Array = esc.keys()
        names.sort()
        for uid in names:
            for i in range(int(esc[uid])):
                var a := TAU * k / 5.0
                k += 1
                _add_pack_mob(str(uid), DungeonGen.resolve(map, at + Vector2(cos(a), sin(a)) * 170.0, float(ai.mob_radius)), map.packs.size())
    for pi in range(map.packs.size()):
        var p: Dictionary = map.packs[pi]
        if not packs.has(p):
            continue
        for u in p.units:
            _add_pack_mob(str(u[0]), u[1], pi)
    total_mobs = mobs.size()
    Elites.promote(self)        # KES-C-130: the elite packs (their own random stream; the map is unchanged)

func _add_pack_mob(uid: String, p: Vector2, pack: int):
    var m := _make_enemy(uid, p, -1)
    _ai_init(m, pack)
    mobs.append(m)
    emit("spawn", {"target": m.id, "unit": m.unit, "wave": -1, "pos": m.p, "pack": pack})

func _ai_init(m: Dictionary, pack: int):
    m.merge({"ai": "idle", "home": m.p, "pack": pack, "seen_hp": m.hp, "stroll": null, "rest": 0}, true)

func mobs_left() -> int:
    return mobs.size() + pending.size() + piles.size()      # KES-C-131: a bone pile still has to be broken or beaten

# ---- goal ----

func goal_met() -> bool:
    return spawned and mobs.is_empty() and pending.is_empty() and piles.is_empty()

func _scatter():
    boss_death.scattered = true     # the rest of the map stays to be cleared

# KES-C-129: the chapter's stages (a battle.json dungeon block) are the main line; the lab's are not.
func main_line() -> bool:
    return stage.get("dungeon") is Dictionary

func kill_total() -> int:
    return total_mobs

func progress() -> float:
    if outcome == "victory":
        return 1.0
    return clampf(float(kills) / maxf(1.0, float(total_mobs)), 0.0, 1.0)

# ---- walls ----

func _clamp_hero(p: Vector2) -> Vector2:
    return DungeonGen.resolve(map, super._clamp_hero(p), float(dcfg.squad.hero_radius))

# KES-C-111: the stick's goal slides along walls and obstacles and round corners.
func _steer(speed := -1.0):
    var g0 := goal
    super._steer(speed)
    if drive != Vector2.ZERO:
        goal = _slide(center, goal - center, float(dcfg.squad.center_radius))
    elif goal != g0:
        goal = DungeonGen.resolve(map, goal, float(dcfg.squad.center_radius))

func _turns() -> Array:
    return dcfg.slide.turns

func _slide(p: Vector2, step: Vector2, r: float) -> Vector2:
    var sc: Dictionary = dcfg.slide
    return DungeonGen.slide(map, p, step, r, sc.turns, float(sc.keep), float(sc.nudge))

func set_goal(p: Vector2):
    super.set_goal(p)
    goal = DungeonGen.resolve(map, goal, float(dcfg.squad.center_radius))

func can_see(a: Vector2, b: Vector2) -> bool:
    return DungeonGen.los(map, a, b)

func _can_target(m) -> bool:
    return can_see(center, m.p)

# The walk field to the rally point's tile, made again when that tile changes.
func _update_center_field():
    var t := DungeonGen.tile_of(map, center)
    if t == _center_tile:
        return
    _center_tile = t
    to_center = DungeonGen.bfs(map.grid, map.cols, map.rows, t, int(ai.field_tiles))

func _home_field(m: Dictionary) -> PackedInt32Array:
    var key: int = int(m.pack)
    if key < 0:
        key = -1000 - int(m.id)     # boss escorts and summons: their own spot
    if not _home_fields.has(key):
        _home_fields[key] = DungeonGen.bfs(map.grid, map.cols, map.rows, DungeonGen.tile_of(map, m.home), -1)
    return _home_fields[key]

# One step of dist toward goal: straight when p sees it, else down field; then out of the walls.
# KES-C-111: "can go straight" is a clear path for the walker's circle (not just a sight line),
# checked only within ai.straight_tiles (farther goals follow the field, which looks a few tiles
# ahead), and the step slides round corners and obstacles.
func _walk(p: Vector2, goal_p: Vector2, dist: float, f: PackedInt32Array, r: float) -> Vector2:
    var to := goal_p
    var near := p.distance_to(goal_p) <= float(ai.straight_tiles) * float(map.tile)
    if not (near and DungeonGen.clear_path(map, p, goal_p, r)):
        var q := DungeonGen.descend(map, f, p, int(ai.lookahead), r)
        if q != Vector2.INF:
            to = q
    return _slide(p, (to - p).limit_length(dist), r)

# ---- heroes: formation squeezed by the walls, round corners when cut off ----

# KES-C-111: a hero's place is cut short where the walls are (the line from the rally point to
# its formation place stops a hero radius before the first wall or obstacle), so in a corridor
# the squad files up instead of pressing into the walls.
func slot_of(h: Dictionary) -> Vector2:
    var want: Vector2 = super.slot_of(h)
    if map.is_empty():
        return want
    return ray_free(center, want, float(dcfg.squad.hero_radius))

# The farthest point on the line a -> b a circle of radius r reaches from a without touching a
# wall (a itself when a is not clear).
func ray_free(a: Vector2, b: Vector2, r: float) -> Vector2:
    var l := a.distance_to(b)
    var n := maxi(1, ceili(l / (float(map.tile) / 4.0)))
    var last := a
    for k in range(1, n + 1):
        var q := a.lerp(b, float(k) / n)
        if DungeonGen.resolve(map, q, r).distance_to(q) > 0.5:
            break
        last = q
    return last

# After the normal move: a hero that cannot go straight to where it is heading (its place, or
# the enemy it chases) heads for the rally point instead, round the walls down the distance field
# when it cannot see that either; a hero whose straight step was stopped (a corner) slides.
func _think_and_move(h: Dictionary):
    var p0: Vector2 = h.p
    _wall_move(h, p0)
    if props_on:
        DungeonLoot.hero_think(self, h, p0)     # KES-C-132: no enemy to lock: a prop in the circle

func _wall_move(h: Dictionary, p0: Vector2):
    super._think_and_move(h)
    if h.down or h.get("dash") != null or str(h.intent) == "ATTACK":
        return
    var dest: Vector2 = slot_of(h)
    if str(h.intent) == "CHASE" and h.target != NO_TARGET:
        var m = find_mob(h.target)
        if m != null:
            dest = m.p
    var d0 := p0.distance_to(dest)
    if d0 < 1.0:
        return
    var speed: float = float(h.stats.speed) * (float(cfg.return_multiplier) if h.returning else 1.0)
    if huddling():
        speed = float(h.stats.speed) * huddle_speed_mult()
    var want := minf(speed * dt, d0)
    var r := float(dcfg.squad.hero_radius)
    if DungeonGen.clear_path(map, p0, dest, r):
        if h.p.distance_to(p0) < 0.5 * want:
            h.p = _slide(p0, (dest - p0).limit_length(want), r)
            unsticks += 1
        return
    var to := center
    if not DungeonGen.clear_path(map, p0, center, r):
        var q := DungeonGen.descend(map, to_center, p0, int(ai.lookahead), r)
        if q != Vector2.INF:
            to = q
    h.p = _slide(p0, (to - p0).limit_length(minf(speed * dt, p0.distance_to(to))), r)
    unsticks += 1

# ---- KES-C-132: props, shrines, loot ----

func _normal_attacks(hits: Array):
    super._normal_attacks(hits)
    if props_on:
        DungeonLoot.swings(self)

func _cleanup():
    super._cleanup()
    DungeonLoot.tick(self)

# 财富 doubles the coins of kills (and pickups, DungeonLoot.pick) while it runs.
func _grant(key: String, amount: int):
    if props_on and key.begins_with("kill:") and not ledger.has(key):
        var k := DungeonLoot.gold_mult(self)
        picked.bonus = int(picked.get("bonus", 0)) + amount * (k - 1)
        amount *= k
    super._grant(key, amount)

# A victory picks up what is still on the ground; a loss keeps the haul unless keep_on_defeat is off.
func _finish(result: String, reason: String):
    if outcome != "":
        return
    if props_on and result == "victory":
        DungeonLoot.sweep(self)
    elif props_on and not bool(pcfg.get("keep_on_defeat", true)):
        for k in ledger.keys():
            if str(k).begins_with("pick:"):
                ledger.erase(k)
        picked.items = []
        picked.gold = 0
    super._finish(result, reason)

func shrine_boons() -> Array:
    return DungeonLoot.boons_view(self) if props_on else []

func result() -> Dictionary:
    var r := super.result()
    r["haul"] = DungeonLoot.haul(self) if props_on else {}
    return r

# ---- enemies: idle / chase / return ----

func _move_mobs():
    center = DungeonGen.resolve(map, center, float(dcfg.squad.center_radius))
    _update_center_field()
    super._move_mobs()
    _separate_mobs()

func _boss_think(m: Dictionary):
    if m.dash != null:
        if m.tell == null:
            _dash_cancel(m)         # a phase change called its warning off
        else:
            _dash_tick(m)
            return
    var awake := boss_awake(m)
    if awake and int(m.get("woke", -1)) < 0:
        m.woke = tick_count         # KES-C-116: the fight starts (kit.timer_from "wake")
        boss_woke = tick_count
    if not (awake or m.tell != null or m.trial != null or m.roar > 0):
        return
    if not kit.has("gap"):
        super._boss_think(m)
        return
    # KES-C-112: the base think up to choosing the move (no route walk in the dungeon).
    var lv := haste_level()
    if lv > int(m.haste):
        m.haste = lv
        emit("boss_haste", {"target": m.id, "unit": m.unit, "pos": m.p, "level": lv, "mult": haste_mult()})
    if m.roar > 0:
        m.roar -= 1
        return
    if m.tell != null or m.trial != null:
        return
    var h := _nearest_hero(m.p)
    if h.p != m.p:
        m.facing = (h.p - m.p).normalized()
    if m.cd > 0:
        return
    var rot: Array = _phase(m).rotation
    var sid: String = str(m.then) if str(m.then) != "" else str(rot[int(m.rot) % rot.size()])
    var forced := str(m.then) != ""
    var gap: bool = not forced and not _dash_move(sid) and m.p.distance_to(h.p) > float(kit.reach) + 0.001
    if gap:
        # Too far for this move: a gap closer instead; the rotation waits for it.
        var gaps: Array = kit.gap
        sid = str(gaps[int(m.gaps) % gaps.size()])
    # KES-C-116 (the chapter's kits): a barrage waits for a standing set of rocks, as on the field.
    var sk0: Dictionary = ab(unit(m).trial) if sid == "trial" else _kit_skill(m, sid)
    if bool(sk0.get("cast_if", {}).get("cover_ready", false)) and cover_on() and not covers_ready():
        if cover_next < 0 and covers.is_empty():
            _cover_place()
        return
    m.then = ""
    if gap:
        m.gaps += 1
    elif not forced:
        m.rot += 1
    m.since_move += 1
    boss_moves[sid] = int(boss_moves.get(sid, 0)) + 1
    if sid == "trial":
        _start_trial(m, ab(unit(m).trial))
        return
    var sk := _kit_skill(m, sid)
    match str(sk.shape):
        "charge":
            if not _start_charge(m, sid, sk, h):
                boss_moves[sid] -= 1
                var alt := str(kit.gap[-1])
                boss_moves[alt] = int(boss_moves.get(alt, 0)) + 1
                _start_leap(m, alt, _kit_skill(m, alt), h)
        "leap":
            _start_leap(m, sid, sk, h)
        _:
            _boss_cast(m, sid, sk, h)

# ---- KES-C-116: the field kits' rivet trial and cover in the arena ----

# The rivets on the arena's rivet tiles (boss_room legend "rivet"), else the row's own spots.
func trial_spots(a: Dictionary) -> Array:
    var ts: Array = map.get("rivets", [])
    if ts.is_empty():
        return super.trial_spots(a)
    return ts.map(func(t): return DungeonGen.centre_of(map, t))

# Rocks rise on the arena's floor (two tiles in from its edge), clear of walls and obstacles; the
# kit's area (battle-map units) is not used.
func _cover_spot_ok(p: Vector2, r: float, _area: Array) -> bool:
    var ar := arena_rect()
    if ar.size == Vector2i.ZERO:
        return false
    var t := DungeonGen.tile_of(map, p)
    if not ar.grow(-2).has_point(t):
        return false
    return DungeonGen.resolve(map, p, r).distance_to(p) < 0.5

func _cover_hide_ok(hide: Vector2) -> bool:
    return in_arena(hide) and DungeonGen.resolve(map, hide, float(dcfg.squad.center_radius)).distance_to(hide) < 0.5

func boss_fight() -> bool:
    return boss_id >= 0 and boss_woke >= 0

# KES-C-116: with kit.timer_from "wake" (the chapter kits) 越战越急 counts from when the boss first
# woke, not from the start of the run (the squad clears the rooms first); -1 before that.
func _passive_clock(m: Dictionary) -> int:
    if str(kit.get("timer_from", "")) != "wake":
        return super._passive_clock(m)
    return tick_count - int(m.woke) if int(m.get("woke", -1)) >= 0 else -1

func _dash_move(sid: String) -> bool:
    return kit.skills.has(sid) and str(ab(kit.skills[sid]).shape) in ["charge", "leap"]

# The boss arena (tiles) or an empty rect on a stage without one.
func arena_rect() -> Rect2i:
    var i := int(map.get("boss_room", -1))
    return map.rooms[i] if i >= 0 else Rect2i()

func in_arena(p: Vector2) -> bool:
    var r := arena_rect()
    return r.size != Vector2i.ZERO and r.has_point(DungeonGen.tile_of(map, p))

# Awake while a living hero stands in the arena, or (as before) one it can see is within reach.
func boss_awake(m: Dictionary) -> bool:
    for h in living():
        if in_arena(h.p):
            return true
        if h.p.distance_to(m.p) <= float(kit.reach) + 0.001 and can_see(m.p, h.p):
            return true
    return false

func _body() -> float:
    return float(kit.get("body", 46.0))

# Charge: the lane toward h from the boss, as far as its body goes clear (inside the arena), at
# most sk.length. false when the lane is shorter than sk.min_length (nothing to rush down).
func _start_charge(m: Dictionary, sid: String, sk: Dictionary, h: Dictionary) -> bool:
    var dir: Vector2 = (h.p - m.p).normalized() if h.p.distance_to(m.p) > 1.0 else m.facing
    var lane := charge_lane(m.p, dir, minf(float(sk.length), m.p.distance_to(h.p) + float(sk.get("overshoot", 1e9))))
    if m.p.distance_to(lane.to) < float(sk.get("min_length", 200.0)):
        return false
    m.facing = dir
    var go := tick_count + ticks(float(sk.windup) * pace_of("boss_tell"))
    var run := maxi(1, ceili(m.p.distance_to(lane.to) / float(sk.displace.speed) * hz))
    var tell := {"attack_id": "%d:%d:%s" % [m.id, tick_count, sid], "skill": sid, "start_tick": tick_count,
        "end_tick": go + run, "go_tick": go, "phase": int(m.phase), "shape": "line", "from": m.p, "dir": dir,
        "to": lane.to, "half_width": float(sk.width) * 0.5, "dash": "charge", "wall": lane.wall}
    tell.merge(_hit_fields(m, sk, float(m.hit_mult)))
    m.dash = {"kind": "charge", "sid": sid, "from": m.p, "to": lane.to, "go_tick": go, "end_tick": go + run, "wall": lane.wall}
    _set_tell(m, tell)
    return true

# {to, wall}: how far a body of radius _body() gets from p along dir (at most length) without
# touching a wall or an obstacle or leaving the arena; wall true when it was stopped before length.
func charge_lane(p: Vector2, dir: Vector2, length: float) -> Dictionary:
    var stepl := float(map.tile) / 4.0
    var last := p
    var n := ceili(length / stepl)
    for k in range(1, n + 1):
        var q := p + dir * minf(length, k * stepl)
        var inside := arena_rect().size == Vector2i.ZERO or in_arena(q)
        if not inside or DungeonGen.resolve(map, q, _body()).distance_to(q) > 0.5:
            return {"to": last, "wall": true}
        last = q
    return {"to": last, "wall": false}

# Leap: the circle on the farthest hero (or an arena spot), the boss in the air at the end.
func _start_leap(m: Dictionary, sid: String, sk: Dictionary, h: Dictionary):
    var to := leap_target(m, sk)
    var go := tick_count + ticks(float(sk.windup) * pace_of("boss_tell"))
    var air := maxi(1, ticks(float(sk.air)))
    var tell := {"attack_id": "%d:%d:%s" % [m.id, tick_count, sid], "skill": sid, "start_tick": tick_count,
        "end_tick": go + air, "go_tick": go, "phase": int(m.phase), "shape": "circle", "center": to,
        "radius": float(sk.radius), "dash": "leap"}
    tell.merge(_hit_fields(m, sk, float(m.hit_mult)))
    m.dash = {"kind": "leap", "sid": sid, "from": m.p, "to": to, "go_tick": go, "end_tick": go + air, "up": false}
    _set_tell(m, tell)

func leap_target(m: Dictionary, sk: Dictionary) -> Vector2:
    var to: Vector2 = m.p
    if str(sk.target) == "spot":
        to = arena_spot(m, float(sk.min_dist), float(sk.max_dist))
    else:
        var far: Dictionary = {}
        for x in living():
            if far.is_empty() or x.p.distance_to(m.p) > far.p.distance_to(m.p):
                far = x
        to = far.p if not far.is_empty() else m.p
        if to.distance_to(m.p) < float(sk.min_dist):
            var dir: Vector2 = (to - m.p).normalized() if to.distance_to(m.p) > 1.0 else m.facing
            to = m.p + dir * float(sk.min_dist)
    return _arena_floor(to)

# p kept inside the arena (two tiles in from its edge) on floor the boss's body fits on.
func _arena_floor(p: Vector2) -> Vector2:
    var r := arena_rect()
    if r.size != Vector2i.ZERO:
        var t: float = map.tile
        p = p.clamp((Vector2(r.position) + Vector2(2, 2)) * t, (Vector2(r.end) - Vector2(2, 2)) * t)
    var q := DungeonGen.resolve(map, p, _body())
    if r.size != Vector2i.ZERO and not in_arena(q):
        q = DungeonGen.room_centre(map, int(map.boss_room))
    return q

# An arena floor spot dmin..dmax from the rally point, among the three farthest from the boss
# (its own random stream), so the boss crosses the arena; else the arena's farthest spot.
func arena_spot(m: Dictionary, dmin: float, dmax: float) -> Vector2:
    var r := arena_rect()
    var cands: Array = []
    var t: float = map.tile
    if r.size == Vector2i.ZERO:
        return m.p
    for y in range(r.position.y + 2, r.end.y - 2, 2):
        for x in range(r.position.x + 2, r.end.x - 2, 2):
            var q := DungeonGen.centre_of(map, Vector2i(x, y))
            if DungeonGen.resolve(map, q, _body()).distance_to(q) > 0.5:
                continue
            var dc := q.distance_to(center)
            if dc >= dmin and dc <= dmax:
                cands.append(q)
    if cands.is_empty():
        return m.p
    cands.sort_custom(func(a, b): return a.distance_to(m.p) > b.distance_to(m.p))
    return cands[_brng.randi() % mini(3, cands.size())]

# One tick of an open charge or leap (after its warning time: the rush, the flight).
func _dash_tick(m: Dictionary):
    var dsh: Dictionary = m.dash
    if tick_count < int(dsh.go_tick):
        return
    var sk := _kit_skill(m, str(dsh.sid))
    var tell: Dictionary = m.tell
    if dsh.kind == "charge":
        var prev: Vector2 = m.p
        m.p = m.p.move_toward(dsh.to, float(sk.displace.speed) * dt)
        if prev == dsh.from:
            emit("boss_rush", {"target": m.id, "unit": m.unit, "from": dsh.from, "to": dsh.to, "end_tick": dsh.end_tick})
        _strike(m, tell, living().filter(func(x): return _seg_dist(x.p, prev, m.p) <= float(tell.half_width)))
        if m.p.distance_to(dsh.to) < 0.001 or tick_count >= int(dsh.end_tick):
            m.p = dsh.to
            _dash_end(m, sk)
        return
    # leap
    if not dsh.up:
        dsh.up = true
        _apply_all(m, sk.get("air_buffs", []), sk)
        emit("boss_jump", {"target": m.id, "unit": m.unit, "from": dsh.from, "to": dsh.to, "end_tick": dsh.end_tick})
    var k := clampf(float(tick_count - int(dsh.go_tick)) / maxf(1.0, float(int(dsh.end_tick) - int(dsh.go_tick))), 0.0, 1.0)
    m.p = (dsh.from as Vector2).lerp(dsh.to, k)
    if tick_count >= int(dsh.end_tick):
        m.p = dsh.to
        for x in sk.get("air_buffs", []):
            Combat.remove_buff(m.combat, str(x.buff))
        _resolve(m, tell, living().filter(func(x): return in_danger(tell, x.p)))
        _dash_end(m, sk)

# The move is over: its event, the wall stun (charge), the aftershock (leap in an aftershock
# phase), the rest, and then-move.
func _dash_end(m: Dictionary, sk: Dictionary):
    var dsh: Dictionary = m.dash
    var tell: Dictionary = m.tell
    m.dash = null
    m.tell = null
    _resolve(m, tell, [])
    emit("boss_" + str(dsh.sid), {"target": m.id, "unit": m.unit, "attack_id": tell.attack_id,
        "hit": _hit_any(tell), "pos": m.p, "shape": tell.shape,
        "parts": [{"shape": tell.shape, "center": tell.get("center", m.p), "radius": float(tell.get("radius", 0.0)),
            "from": tell.get("from", Vector2.ZERO), "to": tell.get("to", Vector2.ZERO), "half_width": float(tell.get("half_width", 0.0))}]})
    m.cd = _rest_ticks(m)
    if cover_on() and bool(kit.cover.get("on_arrive", false)):
        _cover_refresh()        # KES-C-116: as after the field boss's walk, the rocks stay round it
    if dsh.kind == "charge" and bool(dsh.wall) and not sk.get("on_wall", []).is_empty():
        _apply_all(m, sk.on_wall, sk)
        m.stun = maxi(0, Combat.effect_left(m.combat, "stun"))
        dazes += 1
        emit("boss_daze", {"target": m.id, "unit": m.unit, "pos": m.p})
        emit("stun", {"target": m.id, "unit": m.unit, "end_tick": tick_count + m.stun})
    if dsh.kind == "leap" and _phase(m).get("aftershock", false) and kit.skills.has("aftershock"):
        var a := _kit_skill(m, "aftershock")
        var after := {"attack_id": tell.attack_id + ":after", "skill": "aftershock", "shape": "circle",
            "center": tell.center, "radius": float(tell.radius) * float(sk.get("after_scale", 1.4)), "start_tick": tick_count,
            "end_tick": tick_count + ticks(float(a.windup) * pace_of("boss_tell")), "aftershock": true, "phase": int(m.phase)}
        after.merge(_hit_fields(m, a, 1.0, float(tell.raw)))
        _set_tell(m, after)
    if sk.has("then") and kit.skills.has(str(sk.then)):
        m.then = str(sk.then)
        m.cd = 0

func _hit_any(tell: Dictionary) -> bool:
    var pre := str(tell.attack_id) + "/"
    for k in team_hits:
        if str(k).begins_with(pre):
            return true
    return false

# A frozen or phase-cut move: the boss stays where it got to (on the floor), its air buffs off.
func _dash_cancel(m: Dictionary):
    var sk := _kit_skill(m, str(m.dash.sid))
    for x in sk.get("air_buffs", []):
        Combat.remove_buff(m.combat, str(x.buff))
    m.p = _arena_floor(m.p) if arena_rect().size != Vector2i.ZERO else DungeonGen.resolve(map, m.p, _body())
    m.dash = null

# The base resolves a boss warning at its end tick; a charge or leap ends in _dash_tick (also when
# the boss is frozen past it: then it ends where the boss stands).
func _boss_resolve(m: Dictionary):
    if m.tell != null and m.tell.has("dash") and m.dash != null:
        if m.dash.kind == "leap":
            m.p = m.dash.to
            m.dash.up = true
            m.dash.end_tick = tick_count
        else:
            m.dash.to = m.p
        _dash_tick(m)
        return
    super._boss_resolve(m)

func _mob_engaged(m: Dictionary, h: Dictionary) -> bool:
    if not m.has("ai"):
        _ai_init(m, -1)         # a boss summon: chases from where it climbs out
        m.ai = "chase"
        alerts += 1
    var hurt: bool = m.hp < float(m.seen_hp) - 0.001
    m.seen_hp = m.hp
    match str(m.ai):
        "idle":
            var d: float = m.p.distance_to(h.p)
            if not h.down and (hurt or (d <= float(ai.alert_radius) and can_see(m.p, h.p))):
                m.stroll = null
                _alert(m)
            else:
                _wander(m)
                return false
        "return":
            var u := unit(m)
            m.p = _walk(m.p, m.home, float(u.speed) * float(ai.return_speed_mult) * dt, _home_field(m), float(ai.mob_radius))
            if m.p.distance_to(m.home) <= float(ai.home_settle):
                m.ai = "idle"
                if bool(ai.return_heal):
                    m.hp = m.max_hp
                m.seen_hp = m.hp
                emit("mob_home", {"target": m.id, "unit": m.unit})
            return false
    # chase: give up once the nearest living hero is beyond the leash from home.
    if h.down or h.p.distance_to(m.home) > float(ai.leash_radius):
        m.ai = "return"
        returns += 1
        cancel_basic(m)
        emit("mob_return", {"target": m.id, "unit": m.unit, "pos": m.p})
        return false
    return true

# KES-C-112: an idle enemy strolls round its spot: after a pause, to a random floor point at most
# wander.radius from home that its circle can walk to straight, at wander.speed; then pauses again.
func _wander(m: Dictionary):
    var w: Dictionary = ai.get("wander", {})
    if w.is_empty() or float(w.get("radius", 0.0)) <= 0.0 or m.id == boss_id:
        return
    var r := float(ai.mob_radius)
    if m.stroll != null:
        var to: Vector2 = m.stroll
        var q: Vector2 = DungeonGen.resolve(map, m.p.move_toward(to, float(w.speed) * dt), r)
        if q.distance_to(to) < 2.0 or q.distance_to(m.p) < 0.05:
            m.stroll = null
            m.rest = ticks(_wrng.randf_range(float(w.pause[0]), float(w.pause[1])))
        m.p = q
        return
    if int(m.rest) > 0:
        m.rest -= 1
        return
    for k in range(int(w.get("tries", 4))):
        var a := _wrng.randf() * TAU
        var to: Vector2 = m.home + Vector2(cos(a), sin(a)) * float(w.radius) * sqrt(_wrng.randf())
        if to.distance_to(m.p) >= float(w.get("min_step", 30.0)) and DungeonGen.clear_path(map, m.p, to, r):
            m.stroll = to
            wanders += 1
            if m.p.x != to.x:
                m.facing = Vector2(signf(to.x - m.p.x), 0.0)
            return
    m.rest = ticks(float(w.pause[0]))

func strolling(m: Dictionary) -> bool:
    return m.get("stroll") != null

# Chase speed (u/s): ai.chase_speed[unit], else chase_speed_mult x the unit's speed.
func chase_speed(m: Dictionary) -> float:
    var t: Dictionary = ai.get("chase_speed", {})
    var k := float(m.get("speed_mult", 1.0))     # KES-C-130 frenzy
    if t.has(str(m.unit)):
        return float(t[str(m.unit)]) * k
    return float(unit(m).speed) * float(ai.chase_speed_mult) * k

func _alert(m: Dictionary):
    for x in mobs:
        if x.get("ai", "") != "idle":
            continue
        if x == m or (int(m.pack) >= 0 and int(x.pack) == int(m.pack) and x.p.distance_to(m.p) <= float(ai.pack_radius)):
            x.ai = "chase"
            x.stroll = null
            alerts += 1
            emit("mob_alert", {"target": x.id, "unit": x.unit, "pos": x.p})

# Walk toward the target up to the unit's reach; attack only a hero it can see (else the
# distance is INF, so nothing is cast).
func _mob_walk(m: Dictionary, u: Dictionary, h: Dictionary, reach: float) -> float:
    var d: float = m.p.distance_to(h.p)
    # KES-C-111: sight is only looked up near the target (it matters for the straight walk and
    # the attack; a far chaser follows the field), which keeps a whole map of chasers cheap.
    var sees := d <= float(ai.straight_tiles) * float(map.tile) and can_see(m.p, h.p)
    if d > reach or not sees:
        var step := chase_speed(m) * dt
        if sees:
            step = minf(step, d - reach)
        m.p = _walk(m.p, h.p, step, to_center, float(ai.mob_radius))
        d = m.p.distance_to(h.p)
        sees = d <= reach + 0.001 and can_see(m.p, h.p)
    return d if sees else INF

# Moving enemies keep mob_gap apart (pushed half each, at most mob_push a tick).
func _separate_mobs():
    var gap := float(ai.mob_gap)
    var push := float(ai.mob_push)
    var moving: Array = mobs.filter(func(x): return (str(x.get("ai", "")) in ["chase", "return"] or x.get("stroll") != null) and x.id != boss_id)
    for i in range(moving.size()):
        for j in range(i + 1, moving.size()):
            var a: Dictionary = moving[i]
            var b: Dictionary = moving[j]
            var v: Vector2 = a.p - b.p
            var l := v.length()
            if l >= gap:
                continue
            var dir := v / l if l > 0.0001 else Vector2.RIGHT.rotated(float(a.id))
            var s := minf(push, (gap - l) * 0.5)
            a.p = DungeonGen.resolve(map, a.p + dir * s, float(ai.mob_radius))
            b.p = DungeonGen.resolve(map, b.p - dir * s, float(ai.mob_radius))

# Enemies on screen around the rally point (a ground rect of view_size centred on p): the view's
# count and the perf report.
func mobs_in(rect: Rect2) -> int:
    var n := 0
    for m in mobs:
        if rect.has_point(m.p):
            n += 1
    return n

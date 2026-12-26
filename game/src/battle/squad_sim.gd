extends RefCounted
# K02 squad follow simulation. Fixed-step, render-independent, no Node or scene access.
#
# Drive it with set_goal()/release() between steps and step() once per logic tick
# (or advance(seconds) to accumulate real time into whole ticks). Each step appends
# plain dictionaries to `events`; consumers call drain_events(). Same config and same
# command sequence on the same build produce the same event sequence.
# KES-C-64: set_drive() steers like a joystick instead: a direction and a fraction of
# anchor_speed that puts the goal one tick ahead of the rally point every step, until
# set_goal() or release().
#
# Step order (docs/02): input -> spawn -> rally & mob movement -> hero state/target/move
# -> separation & edge clamp -> attacks (batched hits) -> cleanup -> outcome.
const Ground = preload("res://src/battle/ground.gd")
const NO_TARGET := -1

var cfg: Dictionary
var hz: int
var dt: float
var size: Vector2
var center: Vector2
var goal: Vector2
var drive := Vector2.ZERO      # KES-C-64 joystick: ground direction x speed fraction (length <= 1)
var heroes: Array = []
var mobs: Array = []
var kills := 0
var remaining := 0
var tick_count := 0
var events: Array = []
var cleared := false
var next_spawn_tick := 0
var _acc := 0.0

static func load_config(path := "res://data/follow.json") -> Dictionary:
    return JSON.parse_string(FileAccess.get_file_as_string(path))

func _init(config: Dictionary = {}):
    cfg = config if not config.is_empty() else load_config()
    hz = int(cfg.tick_hz)
    dt = 1.0 / hz
    size = pair(cfg.world_size)
    reset()

func pair(a: Array) -> Vector2:
    return Ground.pair(a)

# Seconds from config -> whole logic ticks, at least one.
func ticks(sec: float) -> int:
    return maxi(1, roundi(sec * hz))

func reset():
    center = pair(cfg.start)
    goal = center
    heroes.clear()
    mobs.clear()
    events.clear()
    kills = 0
    remaining = int(cfg.lab.mob_count)
    tick_count = 0
    next_spawn_tick = 0
    cleared = false
    _acc = 0.0
    var ids := lineup_ids()
    for i in range(cfg.slots.size()):
        if i >= ids.size() or ids[i] == null or str(ids[i]) == "":
            continue
        var stats := hero_stats(str(ids[i]), i)
        heroes.append({
            "index": heroes.size(), "slot": i, "stats": stats, "p": center + pair(stats.offset),
            "cd": 0, "windup": 0, "windup_target": NO_TARGET,
            "returning": false, "intent": "IDLE", "target": NO_TARGET, "out_ticks": 0,
        })

# Hero IDs per slot (lead, left aid, right aid); null leaves an aid slot empty. Subclasses
# override to field a chosen formation; the lab uses follow.json "team".
func lineup_ids() -> Array:
    return team_ids(cfg.team)

static func team_ids(team: Dictionary) -> Array:
    var out: Array = [team.get("lead")]
    out.append_array(team.get("aids", []))
    return out

# Per-hero stats (follow.json "heroes") plus the position of the slot it fills. Changing the
# lead only swaps which hero data sits in which slot (docs/02).
func hero_stats(id: String, slot_index: int) -> Dictionary:
    assert(cfg.heroes.has(id), "unknown hero " + id)
    var slot: Dictionary = cfg.slots[slot_index]
    var stats: Dictionary = cfg.heroes[id].duplicate()
    stats.merge({"id": id, "offset": slot.offset, "slot": slot.id}, true)
    return stats

# ---- commands (applied immediately, take effect on the next step) ----

func set_goal(p: Vector2):
    drive = Vector2.ZERO
    goal = Ground.clamp_goal(cfg, p)

# Release or touch cancel: rally point stops where it is; fighting continues.
func release():
    drive = Vector2.ZERO
    goal = center

# KES-C-64 joystick: v is a ground direction scaled by the fraction of anchor_speed (clamped
# to 1). Each step the goal is put one tick of that speed ahead of the rally point, so the
# circle moves while the stick is held and stops on release(). Zero stops it now.
func set_drive(v: Vector2):
    drive = v.limit_length(1.0)
    if drive == Vector2.ZERO:
        goal = center

# speed: this tick's rally speed (BattleSim passes anchor_speed with its temporary boosts).
func _steer(speed := -1.0):
    if drive != Vector2.ZERO:
        var v: float = float(cfg.anchor_speed) if speed < 0.0 else speed
        goal = Ground.clamp_goal(cfg, center + drive * v * dt)

# ---- time ----

func advance(seconds: float) -> int:
    _acc += seconds
    var n := int(floor(_acc * hz + 1e-6))
    _acc = maxf(0.0, _acc - float(n) / hz)
    for i in range(n):
        step()
    return n

func step():
    tick_count += 1
    _spawn()
    _steer()
    center = center.move_toward(goal, cfg.anchor_speed * dt)
    _move_mobs()
    for h in heroes:
        _think_and_move(h)
    apply_separation()
    _attacks()
    _cleanup()

func drain_events() -> Array:
    var out := events
    events = []
    return out

func emit(type: String, data := {}):
    var e := {"tick": tick_count, "type": type}
    e.merge(data)
    events.append(e)

# ---- lab scenario: dummy mobs walking at the squad ----

func _spawn():
    if remaining <= 0 or tick_count < next_spawn_tick:
        return
    var total := int(cfg.lab.mob_count)
    for i in range(mini(int(cfg.lab.wave_size), remaining)):
        var index := total - remaining
        var pos := Vector2(90 + (index * 103 + 17) % 540, 75 + (index * 61) % 310)
        mobs.append({"id": index, "p": pos, "hp": float(cfg.lab.mob_hp)})
        remaining -= 1
        emit("spawn", {"target": index})
    next_spawn_tick = tick_count + ticks(cfg.lab.wave_interval_sec)

func _move_mobs():
    var spd: float = cfg.lab.mob_speed * dt
    for m in mobs:
        m.p = m.p.move_toward(center, minf(spd, maxf(0.0, m.p.distance_to(center) - cfg.lab.mob_hold)))

func find_mob(id: int):
    for m in mobs:
        if m.id == id:
            return m
    return null

func slot_of(h: Dictionary) -> Vector2:
    return center + pair(h.stats.offset)

# ---- hero AI: forced return > attack > chase > follow ----

func _think_and_move(h: Dictionary):
    h.cd = maxi(0, h.cd - 1)
    var dist: float = h.p.distance_to(center)
    if not h.returning and dist > cfg.leash:
        h.returning = true
        emit("return_start", {"hero": h.stats.id})
        if h.windup > 0:
            emit("attack_cancel", {"hero": h.stats.id, "target": h.windup_target})
            h.windup = 0
            h.windup_target = NO_TARGET
        _drop_target(h, "return")
    elif h.returning and dist <= cfg.return_at:
        h.returning = false
        emit("return_end", {"hero": h.stats.id})
    var slot := slot_of(h)
    var speed: float = h.stats.speed
    if huddling():
        _huddle_move(h, slot, speed)
        return
    if h.returning:
        h.intent = "RETURN"
        h.p = _clamp_hero(h.p.move_toward(slot, speed * cfg.return_multiplier * dt))
        return
    var target = _update_target(h)
    if target == null:
        h.intent = "IDLE" if h.p.distance_to(slot) <= cfg.slot_settle else "FOLLOW"
        h.p = _clamp_hero(h.p.move_toward(slot, speed * dt))
        return
    var rng: float = h.stats.range
    if h.p.distance_to(target.p) > rng:
        h.intent = "CHASE"
        h.p = _clamp_hero(h.p.move_toward(target.p, speed * dt))
    else:
        h.intent = "ATTACK"
        if not h.stats.melee:
            # Ranged heroes drift back toward their slot while staying in range.
            var next: Vector2 = h.p.move_toward(slot, speed * dt)
            if next.distance_to(target.p) <= rng:
                h.p = _clamp_hero(next)

# KES-C-103 集合 hooks: BattleSim turns huddling() on for a few seconds; while it is on,
# slot_of() gives each hero its place in a tight triangle at the rally point. The lab never
# huddles.
func huddling() -> bool:
    return false

func huddle_speed_mult() -> float:
    return 1.0

# Huddle move: every hero runs to its huddle place at huddle_speed_mult() times its speed and
# keeps the rally point's pace once there. It keeps its lock and attacks whatever is in reach
# from where it stands (BattleSim's normal attacks), but never chases. A returning hero keeps
# returning (no new target) until it is back inside return_at.
func _huddle_move(h: Dictionary, slot: Vector2, speed: float):
    var target = null if h.returning else _update_target(h)
    h.p = _clamp_hero(h.p.move_toward(slot, speed * huddle_speed_mult() * dt))
    if h.returning:
        h.intent = "RETURN"
    elif target != null and h.p.distance_to(target.p) <= float(h.stats.range):
        h.intent = "ATTACK"
    else:
        h.intent = "IDLE" if h.p.distance_to(slot) <= cfg.slot_settle else "FOLLOW"

# Keeps a lock inside R, or inside R+lock_extra for at most lock_grace_sec; else reselects
# the nearest mob (by hero distance, ties by id) whose distance to the center is <= R.
func _update_target(h: Dictionary):
    var r: float = cfg.radius
    if h.target != NO_TARGET:
        var m = find_mob(h.target)
        if m == null or m.hp <= 0:
            _drop_target(h, "dead")
        else:
            var dc: float = m.p.distance_to(center)
            var seen := _can_target(m)
            if dc <= r and seen:
                h.out_ticks = 0
                return m
            if seen and dc <= r + cfg.lock_extra and h.out_ticks < ticks(cfg.lock_grace_sec):
                h.out_ticks += 1
                return m
            _drop_target(h, "range" if dc > r + cfg.lock_extra else "buffer")
    var best = null
    var best_d := INF
    for m in mobs:
        if m.hp <= 0 or m.p.distance_to(center) > r or not _can_target(m):
            continue
        var d: float = m.p.distance_squared_to(h.p)
        if d < best_d or (d == best_d and m.id < best.id):
            best = m
            best_d = d
    if best != null:
        h.target = best.id
        h.out_ticks = 0
        emit("target", {"hero": h.stats.id, "target": best.id})
    return best

# KES-C-107 hook: a mob the squad may lock (the dungeon: one the rally point can see).
func _can_target(_m) -> bool:
    return true

func _drop_target(h: Dictionary, reason: String):
    if h.target == NO_TARGET:
        return
    emit("target_lost", {"hero": h.stats.id, "target": h.target, "reason": reason})
    h.target = NO_TARGET
    h.out_ticks = 0

# ---- separation: overlap split half each, capped per step, returning heroes are not pushed ----
# A downed hero (BattleSim, KES-C-59) lies where it fell: it neither pushes nor is pushed.

func apply_separation():
    var sep: float = separation_radius()
    var push: Array = []
    for i in range(heroes.size()):
        push.append(Vector2.ZERO)
    for i in range(heroes.size()):
        for j in range(i + 1, heroes.size()):
            var a: Dictionary = heroes[i]
            var b: Dictionary = heroes[j]
            var d: float = a.p.distance_to(b.p)
            if d >= sep or (a.returning and b.returning) or a.get("down", false) or b.get("down", false):
                continue
            var dir: Vector2 = (a.p - b.p) / d if d > 0.0001 else Vector2.LEFT
            var overlap := sep - d
            if a.returning:
                push[j] -= dir * overlap
            elif b.returning:
                push[i] += dir * overlap
            else:
                push[i] += dir * overlap * 0.5
                push[j] -= dir * overlap * 0.5
    for i in range(heroes.size()):
        var v: Vector2 = push[i]
        if v != Vector2.ZERO:
            heroes[i].p = _clamp_hero(heroes[i].p + v.limit_length(cfg.separation_max_step))

# Hero spacing the separation keeps (BattleSim's huddle squeezes it).
func separation_radius() -> float:
    return float(cfg.separation_radius)

func _clamp_edge(p: Vector2) -> Vector2:
    var e := Vector2.ONE * float(cfg.edge_margin)
    return p.clamp(e, size - e)

# Hero feet (KES-C-89: hero_margin on the battle map, see Ground.clamp_hero).
func _clamp_hero(p: Vector2) -> Vector2:
    return Ground.clamp_hero(cfg, p)

# ---- attacks: windup then hit; hits resolved in one batch ----

func _attacks():
    var hits: Array = []
    for h in heroes:
        if h.windup > 0:
            h.windup -= 1
            if h.windup == 0:
                hits.append([h, h.windup_target])
                h.windup_target = NO_TARGET
            continue
        if h.returning or h.target == NO_TARGET or h.cd > 0:
            continue
        var m = find_mob(h.target)
        if m == null or h.p.distance_to(m.p) > h.stats.range:
            continue
        h.cd = ticks(h.stats.cd)
        h.windup = ticks(h.stats.windup)
        h.windup_target = m.id
        emit("attack_start", {"hero": h.stats.id, "target": m.id})
    for hit in hits:
        var h: Dictionary = hit[0]
        var m = find_mob(hit[1])
        if m == null:
            emit("attack_miss", {"hero": h.stats.id, "target": hit[1]})
            continue
        m.hp -= h.stats.damage
        emit("attack_hit", {"hero": h.stats.id, "target": m.id, "damage": h.stats.damage, "impact": m.p})

func _cleanup():
    for i in range(mobs.size() - 1, -1, -1):
        if mobs[i].hp <= 0:
            kills += 1
            emit("kill", {"target": mobs[i].id})
            mobs.remove_at(i)
    if not cleared and remaining == 0 and mobs.is_empty() and kills > 0:
        cleared = true
        emit("clear")

# Compact, float-free view of an event for regression comparison.
static func signature(e: Dictionary) -> Array:
    return [int(e.tick), str(e.type), str(e.get("hero", "")), int(e.get("target", NO_TARGET))]

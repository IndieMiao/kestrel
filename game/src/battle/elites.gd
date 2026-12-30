extends RefCounted
# KES-C-130 (A2, design KES-C-119 v2 section 2.4 items 1 and 8) elite packs on the chapter's
# dungeon stages, data/elites.json. Static helpers on the sim (like HeroSkills and Upgrades);
# logic only, no Node access. Every number is a default (docs/plans/C-130.md).
#
# Which: once the packs stand (DungeonSim._spawn_field), promote() makes one enemy of each of the
# packs farthest from the start room an elite (one a room while rooms last), and with "escort" one
# of the boss's escorts; its own random stream (stage and map seed), so the map, the packs and the
# rest of the run are what they were, and 重试 (same map) has the same elites. The affixes are
# drawn by weight, different elites different affixes while there are any left.
# What: HP x hp_mult, hits and normal attacks x hit_mult, drawn size x size with a bright outline
# and a name plate "<affixes>的 <name>". Its death pays drop.gold ("elite:<id>" in the ledger) and
# puts {key, kind, unit, odds, up, find (KES-C-138 寻宝, only when the team has some)} on s.elite_drops:
# the settlement turns each into one item (Gear.book_drops, the normal chest's odds one quality up), on a loss too, as the gold.
# KES-C-140 (design KES-C-134 v2 section 5, plan R-A): on a stage with ground loot (DungeonSim props_on) the
# item is rolled at the death instead, on the settlement's own stream (Gear.roll_drop: the sim is given the
# profile_id and run_id), so it is the same item; the row carries it ("item") and it lands on the ground
# to be picked up (DungeonLoot.elite_drop). The row is booked as before whether or not it was picked up.
# Affixes (elites.json affixes): frenzy (attack interval and chase speed), armored (front hits
# taken less, the guard's facing check), fire (a trail of burning patches while chasing), frost (a
# red-warned circle on itself every few seconds, chill on the heroes it hits), summon (goblins
# climbing out round it, a spawn warning first) and guardian (its pack takes less while it lives).
# s.elite_log counts each affix's triggers and the heroes it hit, and each elite's kill time (from
# the tick it first chased or was hurt to its death): the scripted runs' report.
const Combat = preload("res://src/battle/combat.gd")
const DungeonGen = preload("res://src/battle/dungeon_gen.gd")
const DungeonLoot = preload("res://src/battle/dungeon_loot.gd")
const IDS := ["frenzy", "armored", "fire", "frost", "summon", "guardian"]

static func cfg(data: Dictionary) -> Dictionary:
    return data.get("elites", {})

# The stage's elite plan (elites.json stages[id]; options.elite_stage replaces it, options.elites
# false turns elites off), {} when it has none.
static func stage_plan(s) -> Dictionary:
    var c := cfg(s.data)
    if c.is_empty() or not bool(c.get("on", true)) or not bool(s.opts.get("elites", true)):
        return {}
    if s.opts.has("elite_stage"):
        return s.opts.elite_stage
    return c.get("stages", {}).get(str(s.stage.get("id", "")), {})

# elites.json rows on top of a copy of the skill table (the content is shared, never changed).
static func merge_rows(c: Dictionary):
    var rows: Dictionary = c.get("elites", {}).get("abilities", {})
    if rows.is_empty() or not c.has("abilities"):
        return
    var t: Dictionary = c.abilities.duplicate()
    var all: Dictionary = c.abilities.abilities.duplicate()
    all.merge(rows, true)
    t.abilities = all
    c.abilities = t

static func reset(s):
    s.elite_drops = []
    s.elite_fire = []
    s.elite_log = {"affixes": {}, "elites": [], "kills": []}
    for id in IDS:
        s.elite_log.affixes[id] = {"elites": 0, "triggers": 0, "hits": 0}

static func affix(s, id: String) -> Dictionary:
    return cfg(s.data).affixes[id]

static func has(m: Dictionary, id: String) -> bool:
    return m.has("elite") and m.elite.affixes.has(id)

static func _count(s, id: String, key: String, n := 1):
    s.elite_log.affixes[id][key] = int(s.elite_log.affixes[id][key]) + n

# ---- which enemies ----

static func promote(s):
    var plan := stage_plan(s)
    var want: Array = plan.get("affixes", [])
    if want.is_empty():
        return
    var rng := RandomNumberGenerator.new()
    rng.seed = hash("elites/%s/%d" % [str(s.stage.get("id", "")), int(s.dseed)])
    var c := cfg(s.data)
    var units: Array = plan.get("units", c.get("units", []))
    var escort: bool = int(plan.get("escort", 0)) > 0 and int(s.boss_id) >= 0
    var n_packs := want.size() - (1 if escort else 0)
    var picks: Array = []      # mob dicts, in the order of want
    # KES-C-131: a pack may now hold only enemies that never turn elite (the new four, the guards of
    # 1-1 / 1-2). Then the next farthest pack of the same room stands in for it; a room with none
    # is passed over for the next room; past one a room, the farthest packs left (far_packs order).
    var order := far_packs(s, s.map.packs.size())
    var has_cand := func(pi: int) -> bool:
        return s.mobs.any(func(x): return int(x.get("pack", -2)) == pi and units.has(str(x.unit)) and not x.has("elite"))
    var chosen: Array = []
    var rooms := {}
    for pi in order:
        var room := int(s.map.packs[pi].room)
        if chosen.size() >= n_packs or rooms.has(room):
            continue
        for pj in order:       # this room's packs, farthest first
            if int(s.map.packs[pj].room) == room and has_cand.call(pj):
                chosen.append(pj)
                rooms[room] = true
                break
    for pi in order:
        if chosen.size() >= n_packs:
            break
        if not chosen.has(pi) and has_cand.call(pi):
            chosen.append(pi)
    for pi in chosen:
        var cand: Array = s.mobs.filter(func(x): return int(x.get("pack", -2)) == pi and units.has(str(x.unit)) and not x.has("elite"))
        picks.append(cand[rng.randi() % cand.size()])
    if escort:
        var ep: int = s.map.packs.size()
        var cand: Array = s.mobs.filter(func(x): return int(x.get("pack", -2)) == ep and units.has(str(x.unit)))
        if not cand.is_empty():
            picks.append(cand[rng.randi() % cand.size()])
    var forced: Array = s.opts.get("elite_affixes", [])
    var used := {}
    for i in range(picks.size()):
        var ids: Array = forced[i] if i < forced.size() else draw(rng, c.affixes, int(want[mini(i, want.size() - 1)]), used)
        make(s, picks[i], ids)

# Pack indices (map.packs, the boss room's left out) farthest from the start room by walk
# distance, n of them: one a room first, then the rest of the farthest.
static func far_packs(s, n: int) -> Array:
    var m: Dictionary = s.map
    var ranked: Array = []
    for pi in range(m.packs.size()):
        var p: Dictionary = m.packs[pi]
        if int(p.room) == int(m.get("boss_room", -1)):
            continue
        var t := DungeonGen.tile_of(m, p.center)
        var d := 0
        if m.has("walk") and DungeonGen.in_map(m, t):
            d = int(m.walk[t.y * int(m.cols) + t.x])
        ranked.append([d, pi, int(p.room)])
    ranked.sort_custom(func(a, b): return a[0] > b[0] or (a[0] == b[0] and a[1] < b[1]))
    var out: Array = []
    var rooms := {}
    for r in ranked:
        if out.size() < n and not rooms.has(r[2]):
            out.append(r[1])
            rooms[r[2]] = true
    for r in ranked:
        if out.size() < n and not out.has(r[1]):
            out.append(r[1])
    return out

# k affixes by weight, none twice on one elite and, while there are any, none another elite of the
# run already has (used is updated).
static func draw(rng: RandomNumberGenerator, table: Dictionary, k: int, used: Dictionary) -> Array:
    var out: Array = []
    for i in range(k):
        var pool: Array = IDS.filter(func(id): return table.has(id) and not out.has(id) and not used.has(id))
        if pool.is_empty():
            pool = IDS.filter(func(id): return table.has(id) and not out.has(id))
        if pool.is_empty():
            break
        var total := 0.0
        for id in pool:
            total += float(table[id].get("weight", 1))
        var x := rng.randf() * total
        var pick: String = pool[-1]
        for id in pool:
            x -= float(table[id].get("weight", 1))
            if x < 0.0:
                pick = id
                break
        out.append(pick)
        used[pick] = true
    return out

# Turns enemy m into an elite with affixes ids.
static func make(s, m: Dictionary, ids: Array):
    var c := cfg(s.data)
    m.hp = float(m.hp) * float(c.hp_mult)
    m.max_hp = m.hp
    m.seen_hp = m.hp
    m.hit_mult = float(m.hit_mult) * float(c.hit_mult)
    m.basic_mult = float(m.basic_mult) * float(c.hit_mult)
    m.elite = {"affixes": ids.duplicate(), "name": plate(s.data, str(m.unit), ids), "engaged": -1, "next_frost": -1,
        "next_summon": -1, "trail": m.p}
    if ids.has("frenzy"):
        var fz := affix(s, "frenzy")
        m.cd_mult = float(fz.cd_mult)
        m.basic_cd = float(m.basic_cd) * float(fz.cd_mult)
        m.speed_mult = float(fz.speed_mult)
    if ids.has("guardian"):
        for x in s.mobs:
            if x != m and int(x.get("pack", -2)) == int(m.pack) and not x.has("elite"):
                x.guard_by = m.id
    for id in ids:
        _count(s, id, "elites")
    s.elite_log.elites.append({"id": m.id, "unit": str(m.unit), "affixes": ids.duplicate(), "pack": int(m.pack)})
    s.emit("elite", {"target": m.id, "unit": m.unit, "affixes": ids.duplicate(), "name": m.elite.name, "pos": m.p})

# The name plate: the affix names joined, then the unit's short name ("狂暴的 盾兵").
static func plate(data: Dictionary, uid: String, ids: Array) -> String:
    var c := cfg(data)
    var names: Array = ids.map(func(id): return str(c.affixes[id].name))
    return str(c.plate_format) % [str(c.joiner).join(names), str(c.names.get(uid, uid))]

# ---- the fight ----

# An engaged elite (chasing, nothing open) before its normal attack choice: its facing (armored),
# its frost circle and its summons. true when it started something this tick (no other attack).
static func think(s, m: Dictionary, h: Dictionary) -> bool:
    var e: Dictionary = m.elite
    var now: int = s.tick_count
    if int(e.engaged) < 0:
        e.engaged = now
    if has(m, "armored") and not m.shield and h.p != m.p:
        m.facing = (h.p - m.p).normalized()
    if has(m, "summon"):
        _summon(s, m)
    if has(m, "frost"):
        var fr := affix(s, "frost")
        if int(e.next_frost) < 0:
            e.next_frost = now + s.ticks(float(fr.first))
        var a: Dictionary = s.ab(str(fr.ability))
        if now >= int(e.next_frost) and not h.down and m.p.distance_to(h.p) <= float(a.radius) + float(fr.reach_add):
            e.next_frost = now + s.ticks(float(fr.every))
            var tell := {"attack_id": "%d:%d:frost" % [m.id, now], "shape": "circle", "center": m.p, "radius": float(a.radius),
                "start_tick": now, "end_tick": now + maxi(1, s.ticks(float(a.windup))), "skill": "elite_frost",
                "hero_buffs": [{"buff": str(fr.buff), "sec": float(fr.buff_sec)}], "elite": "frost"}
            tell.merge(s._hit_fields(m, a, float(m.hit_mult)))
            s._set_tell(m, tell)
            _count(s, "frost", "triggers")
            return true
    return false

static func _summon(s, m: Dictionary):
    var e: Dictionary = m.elite
    var sm := affix(s, "summon")
    var now: int = s.tick_count
    if int(e.next_summon) < 0:
        e.next_summon = now + s.ticks(float(sm.first))
    if now < int(e.next_summon):
        return
    e.next_summon = now + s.ticks(float(sm.every))
    var alive := 0
    for x in s.mobs:
        if int(x.get("summoned_by", -1)) == m.id:
            alive += 1
    for p in s.pending:
        if int(p.enemy.get("summoned_by", -1)) == m.id:
            alive += 1
    var n := mini(int(sm.count), int(sm.max) - alive)
    if n <= 0:
        return
    _count(s, "summon", "triggers")
    var warn: int = s.ticks(float(sm.warn_sec))
    for k in range(n):
        var a := TAU * (float(k) / n) + float(now % 97) * 0.1
        var at: Vector2 = m.p + Vector2(cos(a), sin(a)) * float(sm.ring)
        if s.get("map") != null and not s.map.is_empty():
            at = DungeonGen.resolve(s.map, at, float(s.ai.mob_radius))
        var x: Dictionary = s._make_enemy(str(sm.unit), at, -1)
        x.summoned_by = m.id
        x.summoned = true       # the summons' common mark (KES-C-129: no hero XP for summons)
        if has(m, "guardian"):
            x.guard_by = m.id
        x.merge({"ai": "chase", "home": at, "pack": int(m.pack), "seen_hp": x.hp, "stroll": null, "rest": 0}, true)
        s.alerts += 1
        s.pending.append({"enemy": x, "activate_tick": now + warn})
        s.emit("spawn_warn", {"target": x.id, "unit": x.unit, "pos": at, "radius": float(sm.ring) * 0.5, "end_tick": now + warn, "summon": true})
        s.emit("spawn", {"target": x.id, "unit": x.unit, "wave": -1, "pos": at, "summoned": true, "summoned_by": m.id})
        _count(s, "summon", "hits")      # summon: "hits" counts the goblins that climbed out

# Each tick after the enemies moved: the fire trails (laid while chasing, burning heroes in them
# every tick seconds) and the heroes' elite chills running out.
static func tick(s):
    if s.elite_log.is_empty():
        return
    var now: int = s.tick_count
    for m in s.mobs:
        # Its fight starts (the kill time's clock) when it first chases or is hurt.
        if m.has("elite") and int(m.elite.engaged) < 0 and (str(m.get("ai", "chase")) == "chase" or float(m.hp) < float(m.max_hp)):
            m.elite.engaged = now
    for h in s.heroes:
        if h.has("elite_fx") and not h.elite_fx.buffs.is_empty():
            Combat.tick_buffs(s.data, h.elite_fx, s.hz)
    if s.elite_fire.is_empty() and s.elite_log.affixes.fire.elites == 0:
        return
    var fa := affix(s, "fire")
    for m in s.mobs:
        if not has(m, "fire") or str(m.get("ai", "chase")) != "chase":
            continue
        if m.p.distance_to(m.elite.trail) >= float(fa.every):
            m.elite.trail = m.p
            s.elite_fire.append({"p": m.p, "radius": float(fa.radius), "start_tick": now, "end_tick": now + s.ticks(float(fa.sec)), "owner": m.id})
            _count(s, "fire", "triggers")
    s.elite_fire = s.elite_fire.filter(func(f): return now < int(f.end_tick))
    var every: int = maxi(1, s.ticks(float(fa.tick)))
    if s.elite_fire.is_empty() or now % every != 0:
        return
    var a: Dictionary = s.ab(str(fa.ability))
    for h in s.living():
        for f in s.elite_fire:
            if h.p.distance_to(f.p) > float(f.radius):
                continue
            var m = s.find_mob(int(f.owner))
            if m == null:
                continue
            var tell := {"attack_id": "%d:%d:fire" % [int(f.owner), now], "shape": "circle", "center": f.p, "radius": float(f.radius),
                "start_tick": now, "end_tick": now, "skill": "elite_fire", "elite": "fire"}
            tell.merge(s._hit_fields(m, a, float(m.hit_mult)))
            s.team_hits[tell.attack_id] = true      # no "miss" for a patch nobody stands in
            s._strike(m, tell, [h])
            _count(s, "fire", "hits")
            break

# A hero hit by an elite attack: its chill (frost). Called from BattleSim._hurt.
static func on_hurt(s, h: Dictionary, tell: Dictionary):
    if not tell.has("elite"):
        return
    if str(tell.elite) == "frost":
        _count(s, "frost", "hits")
    for b in tell.get("hero_buffs", []):
        if not h.has("elite_fx"):
            h.elite_fx = {"buffs": [], "stats": {}}
        Combat.apply_buff(s.data, h.elite_fx, str(b.buff), {"hz": s.hz, "duration": float(b.sec)})
        s.emit("elite_chill", {"hero": h.stats.id, "pos": h.p, "end_tick": s.tick_count + s.ticks(float(b.sec))})

# Movement factor of a hero's elite chill (1 without).
static func hero_move(h: Dictionary) -> float:
    return Combat.move_factor(h.elite_fx) if h.has("elite_fx") else 1.0

static func chilled(h: Dictionary) -> bool:
    return h.has("elite_fx") and Combat.has_effect(h.elite_fx, "slow")

# Damage taken factor of m for a hero hit from `from`: armored (from inside its front arc) and
# guardian (its guard elite alive). 1 for a plain enemy.
static func taken(s, m: Dictionary, from: Vector2) -> float:
    var f := 1.0
    if has(m, "armored"):
        var ar := affix(s, "armored")
        var v: Vector2 = from - m.p
        if v.length_squared() < 0.000001 or m.facing.dot(v.normalized()) >= cos(deg_to_rad(float(ar.front_deg) * 0.5)) - 0.000001:
            f *= float(ar.taken)
            _count(s, "armored", "triggers")
    if int(m.get("guard_by", -1)) >= 0:
        var g = s.find_mob(int(m.guard_by))
        if g != null and g.hp > 0:
            f *= float(affix(s, "guardian").taken)
            _count(s, "guardian", "triggers")
    return f

# Counted when an elite starts an attack (frenzy: its quicker attacks).
static func on_attack(s, m: Dictionary):
    if has(m, "frenzy"):
        _count(s, "frenzy", "triggers")

# The gold a dying enemy pays: an elite's summons their own (none by default), else pay.
static func kill_pay(s, m: Dictionary, pay: int) -> int:
    if int(m.get("summoned_by", -1)) >= 0:
        return int(affix(s, "summon").get("gold", 0))
    return pay

# An elite died: its gold, its drop, its kill time, its fire out.
static func on_kill(s, m: Dictionary):
    if not m.has("elite"):
        return
    var d: Dictionary = cfg(s.data).drop
    var key := "elite:%d" % m.id
    s._grant(key, int(d.gold))
    var fd: float = s.team_gear("find")
    for k in range(int(d.gear)):
        var row := {"key": key if k == 0 else "%s/%d" % [key, k], "kind": "elite", "unit": str(m.unit),
            "odds": str(d.odds), "up": int(d.quality_up)}
        if fd > 0.0:
            row["find"] = fd        # KES-C-138 寻宝: the team's chance, rolled with the item at the settlement
        s.elite_drops.append(row)
        DungeonLoot.elite_drop(s, row, m.p)     # KES-C-140: with ground loot, rolled now and dropped where it died
    var from := int(m.elite.engaged)
    var sec: float = float(int(s.tick_count) - from) / float(s.hz) if from >= 0 else 0.0
    s.elite_log.kills.append({"id": m.id, "unit": str(m.unit), "affixes": m.elite.affixes.duplicate(), "sec": sec, "tick": s.tick_count})
    s.elite_fire = s.elite_fire.filter(func(f): return int(f.owner) != m.id)
    s.emit("elite_kill", {"target": m.id, "unit": m.unit, "pos": m.p, "gold": int(d.gold), "gear": int(d.gear), "name": m.elite.name})

# The elites' gold of the run (the ledger's elite:<id> entries).
static func gold(s) -> int:
    var g := 0
    for k in s.ledger:
        if str(k).begins_with("elite:"):
            g += int(s.ledger[k])
    return g

# The guardian lines: [[elite pos, ward pos], ...] of living guardians to their living wards.
static func guard_lines(s) -> Array:
    var out: Array = []
    for m in s.mobs:
        if int(m.get("guard_by", -1)) < 0:
            continue
        var g = s.find_mob(int(m.guard_by))
        if g != null and g.hp > 0:
            out.append([g.p, m.p])
    return out

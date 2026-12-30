extends RefCounted
# KES-C-132 (design KES-C-119 v2 section 2.4 item 7 and the shrines, A4 of the grinder plan the owner
# picked in Q-173): interactable props, shrines and loot on the ground of the chapter's dungeons.
# Logic only on DungeonSim (s) and plain Dictionaries, no Node access; every number is dungeon.json
# "props" (see its note). Gear is rolled with Gear.roll_item at the stage's gear.json drop level.
#
# place(): the props and shrines of a map, once per map (map.props, map.shrines; seeded by the map
#   seed and the stage, so a retry on the same map sees the same props). Crates come out of the
#   map's crate obstacles first: their tiles turn to floor and the obstacle is gone from the list.
# reset(s): every run starts from the map's definitions (all closed, nothing on the ground).
# hero_think(s, h, p0): after the hero's normal move: with no enemy target, it takes the nearest
#   closed prop the rally point's circle holds (one the rally point can see) and walks to it.
# swings(s): a hero next to its prop swings its normal attack at it (interval and windup of the
#   class row, "prop_swing"); the last hit opens it ("prop_open") and its drops land ("loot_drop").
# tick(s): the locked chests whose room has no enemy of its packs left open; drops are picked up
#   ("pickup"), shrines are used ("shrine") and run out ("shrine_end").
# Rolls: one RandomNumberGenerator per prop, seeded by the run seed, the stage, the map seed and the
# prop, so what a prop gives never depends on what else happened first.
# KES-C-141 team legends (BattleSim.team_rule): 寻宝者之戒 (seeker) gives a prop one more drop with its chance
# (its own stream, so the first drop is what it was) and adds its share to the coins picked up; 神龛行者
# (shrine_walker) makes the shrines' boons last sec_add seconds longer and heals the team when one is used.
const Gear = preload("res://src/meta/gear.gd")
const Combat = preload("res://src/battle/combat.gd")
const DungeonGen = preload("res://src/battle/dungeon_gen.gd")
const NO_TARGET := -1

static func cfg_of(dcfg: Dictionary) -> Dictionary:
    return dcfg.get("props", {})

# Props on this stage: the section is on and the stage is a chapter stage (stages "chapter") or any
# stage (stages "all").
static func enabled(dcfg: Dictionary, chapter: bool) -> bool:
    var pc := cfg_of(dcfg)
    if pc.is_empty() or not bool(pc.get("on", false)):
        return false
    return chapter or str(pc.get("stages", "chapter")) == "all"

# ---- placing (once per map) ----

static func place(dcfg: Dictionary, m: Dictionary, theme: String, stage_id: String):
    if m.has("props"):
        return
    var pc := cfg_of(dcfg)
    var rng := RandomNumberGenerator.new()
    rng.seed = hash("dungeon-props/%d/%s" % [int(m.get("seed", 0)), stage_id])
    var props: Array = []
    var shrines: Array = []
    var taken: Array = []          # Vector2i tiles already used
    var names: Array = pc.get("kinds", {}).keys()
    names.sort()
    for k in names:
        var kd: Dictionary = pc.kinds[k]
        if not kd.get("themes", []).has(theme):
            continue
        var n := rng.randi_range(int(kd.count[0]), int(kd.count[1]))
        var from := str(kd.get("from_obstacle", ""))
        if from != "":
            var cands: Array = []
            for o in m.obstacles:
                if str(o.kind) == from and int(o.get("room", -1)) >= 0 and int(o.get("room", -1)) != int(m.boss_room):
                    cands.append(o)
            _shuffle(cands, rng)
            for o in cands.slice(0, mini(n, cands.size())):
                var r: Rect2i = o.rect
                for yy in range(r.position.y, r.end.y):
                    for xx in range(r.position.x, r.end.x):
                        m.grid[yy * m.cols + xx] = DungeonGen.FLOOR
                m.obstacles.erase(o)
                var t := r.position + r.size / 2
                taken.append(t)
                props.append({"id": props.size(), "kind": k, "p": (Vector2(r.position) + Vector2(r.size) * 0.5) * float(m.tile),
                    "room": int(o.room), "tile": t})
                n -= 1
        for i in range(n):
            var rooms := _rooms_for(m, bool(kd.get("locked", false)), false)
            var spot := _spot(pc, m, rooms, taken, rng)
            if spot.is_empty():
                continue
            props.append({"id": props.size(), "kind": k, "p": spot.p, "room": spot.room, "tile": spot.tile})
    var sc: Dictionary = pc.get("shrines", {})
    if not sc.is_empty():
        var kinds: Array = sc.kinds.keys()
        kinds.sort()
        var n := rng.randi_range(int(sc.count[0]), int(sc.count[1]))
        for i in range(n):
            if kinds.is_empty():
                break
            var total := 0.0
            for x in kinds:
                total += float(sc.kinds[x].get("weight", 1.0))
            var pick: String = kinds[-1]
            var roll := rng.randf() * total
            for x in kinds:
                roll -= float(sc.kinds[x].get("weight", 1.0))
                if roll < 0.0:
                    pick = x
                    break
            var spot := _spot(pc, m, _rooms_for(m, false, true), taken, rng)
            if spot.is_empty():
                continue
            kinds.erase(pick)
            shrines.append({"id": shrines.size(), "kind": pick, "p": spot.p, "room": spot.room, "tile": spot.tile})
    m.props = props
    m.shrines = shrines

static func _shuffle(a: Array, rng: RandomNumberGenerator):
    for i in range(a.size() - 1, 0, -1):
        var j := rng.randi_range(0, i)
        var x = a[i]
        a[i] = a[j]
        a[j] = x

# Rooms a prop may stand in: never the boss arena; a locked chest only where packs stand; a shrine
# not in the start room.
static func _rooms_for(m: Dictionary, packs_only: bool, no_start: bool) -> Array:
    var out: Array = []
    var with_packs := {}
    for p in m.packs:
        with_packs[int(p.room)] = true
    for i in range(m.rooms.size()):
        if i == int(m.boss_room):
            continue
        if packs_only and not with_packs.has(i):
            continue
        if no_start and i == int(m.start):
            continue
        out.append(i)
    return out

# A free floor tile in one of rooms (random room, random tile), spacing tiles from what is taken,
# start_clear from the start room's centre, door_clear from doorways, off the pack spots. {} if none.
static func _spot(pc: Dictionary, m: Dictionary, rooms: Array, taken: Array, rng: RandomNumberGenerator) -> Dictionary:
    if rooms.is_empty():
        return {}
    var margin := int(pc.get("wall_margin", 2))
    var s := Vector2(m.rooms[m.start].get_center())
    for a in range(int(pc.get("tries", 60))):
        var ri: int = rooms[rng.randi_range(0, rooms.size() - 1)]
        var r: Rect2i = m.rooms[ri]
        if r.size.x <= 2 * margin + 1 or r.size.y <= 2 * margin + 1:
            continue
        var t := Vector2i(rng.randi_range(r.position.x + margin, r.end.x - 1 - margin), rng.randi_range(r.position.y + margin, r.end.y - 1 - margin))
        if not DungeonGen._free_round(m, t, 1):
            continue
        if ri == int(m.start) and Vector2(t).distance_to(s) < float(pc.get("start_clear", 4)):
            continue
        var ok := true
        for o in taken:
            if Vector2(o).distance_to(Vector2(t)) < float(pc.get("spacing", 3)):
                ok = false
                break
        if ok:
            for d in m.doors:
                for c in d.cells:
                    if Vector2(c).distance_to(Vector2(t)) < float(pc.get("door_clear", 3)):
                        ok = false
        if ok:
            for p in m.packs:
                if DungeonGen.tile_of(m, p.center).distance_to(t) < 2.0:
                    ok = false
        if not ok:
            continue
        taken.append(t)
        return {"p": DungeonGen.centre_of(m, t), "room": ri, "tile": t}
    return {}

# ---- a run ----

static func reset(s):
    s.props = []
    s.shrines = []
    s.ground = []
    s.boons = {}
    s.picked = {"gold": 0, "herbs": 0, "heal": 0, "items": [], "opened": {}, "shrines": [], "spawned": 0, "swept": 0, "bonus": 0, "elites": 0}
    s._loot_id = 0
    s.gold_carry = 0.0
    if not s.props_on:
        return
    var pc: Dictionary = s.pcfg
    for d in s.map.get("props", []):
        var kd: Dictionary = pc.kinds[str(d.kind)]
        s.props.append({"id": int(d.id), "kind": str(d.kind), "p": d.p, "room": int(d.room), "hits": int(kd.hits),
            "radius": float(kd.get("radius", 26.0)), "locked": bool(kd.get("locked", false)), "open": false, "opened_tick": -1})
    for d in s.map.get("shrines", []):
        s.shrines.append({"id": int(d.id), "kind": str(d.kind), "p": d.p, "room": int(d.room), "used": false, "used_tick": -1})

static func find_prop(s, id: int):
    for p in s.props:
        if int(p.id) == id:
            return p
    return null

static func _rng(s, key: String) -> RandomNumberGenerator:
    var rng := RandomNumberGenerator.new()
    rng.seed = hash("dungeon-loot/%d/%s/%d/%s" % [int(s.opts.get("seed", 0)), str(s.dstage.get("id", "")), int(s.dseed), key])
    return rng

# ---- heroes on props ----

# After h's own move (p0: where it stood): with no enemy locked it goes for a prop.
static func hero_think(s, h: Dictionary, p0: Vector2):
    if h.down or h.get("dash") != null or h.returning or s.huddling() or h.target != NO_TARGET or s.outcome != "":
        _drop(h)
        return
    var pr = _prop_for(s, h)
    if pr == null:
        _drop(h)
        return
    if int(h.get("prop", -1)) != int(pr.id):
        h.prop = int(pr.id)
        h.pwind = 0
    var reach := float(h.stats.range) + float(pr.radius)
    var d: float = p0.distance_to(pr.p)
    if d <= reach:
        h.p = p0            # stands and swings
        h.intent = "OPEN"
        return
    var want := minf(float(h.stats.speed) * s.dt, d - reach * 0.8)
    var r := float(s.dcfg.squad.hero_radius)
    if DungeonGen.clear_path(s.map, p0, pr.p, r):
        h.p = s._slide(p0, (pr.p - p0).limit_length(want), r)
        h.intent = "CHASE"

static func _drop(h: Dictionary):
    h.prop = -1
    h.pwind = 0

# The hero's prop (kept while it stays closed inside the circle) or the nearest closed, unlocked prop
# inside the rally point's circle the rally point can see; null when none.
static func _prop_for(s, h: Dictionary):
    var r := float(s.cfg.radius)
    var cur = find_prop(s, int(h.get("prop", -1)))
    if cur != null and not cur.open and cur.p.distance_to(s.center) <= r + float(s.cfg.lock_extra):
        return cur
    var best = null
    var bd := INF
    for p in s.props:
        if p.open or p.locked or p.p.distance_to(s.center) > r or not s.can_see(s.center, p.p):
            continue
        var d: float = h.p.distance_squared_to(p.p)
        if d < bd:
            best = p
            bd = d
    return best

# Normal attacks on props: a hero with its prop in reach, no enemy and its attack ready swings; the
# swing lands after the class row's windup.
static func swings(s):
    for h in s.heroes:
        if int(h.get("prop", -1)) < 0:
            continue
        if h.down or h.target != NO_TARGET or h.windup > 0:
            _drop(h)
            continue
        var pr = find_prop(s, int(h.prop))
        if pr == null or pr.open:
            _drop(h)
            continue
        if int(h.pwind) > 0:
            h.pwind -= 1
            if int(h.pwind) == 0:
                _hit(s, pr, h)
            continue
        if h.cd > 0 or h.p.distance_to(pr.p) > float(h.stats.range) + float(pr.radius):
            continue
        h.cd = s.normal_cd(h)
        h.pwind = s.ticks(float(h.stats.windup))
        s.emit("prop_swing", {"hero": h.stats.id, "prop": int(pr.id), "kind": pr.kind, "at": pr.p, "windup": int(h.pwind)})

static func _hit(s, pr: Dictionary, h: Dictionary):
    pr.hits = maxi(0, int(pr.hits) - 1)
    pr["hit_tick"] = s.tick_count
    s.emit("prop_hit", {"hero": h.stats.id, "prop": int(pr.id), "kind": pr.kind, "pos": pr.p, "left": int(pr.hits)})
    if int(pr.hits) == 0:
        open_prop(s, pr)

# Opens pr: its drops land round it (or what climbs out of it chases the squad).
static func open_prop(s, pr: Dictionary):
    if pr.open:
        return
    pr.open = true
    pr.opened_tick = s.tick_count
    for h in s.heroes:
        if int(h.get("prop", -1)) == int(pr.id):
            _drop(h)
    var pc: Dictionary = s.pcfg
    var kd: Dictionary = pc.kinds[pr.kind]
    var rng := _rng(s, "prop:%d" % int(pr.id))
    var what: String = Gear._weighted(rng, kd.drops)
    var out: Array = []
    match what:
        "gold":
            out.append(_gold(s, kd, rng))
        "herb":
            out.append({"kind": "herb", "heal": float(pc.herb.heal)})
        "gear":
            var it := _gear(s, kd, rng)
            out.append(it if not it.is_empty() else _gold(s, kd, rng))
        "spawn":
            var uid := str(kd.get("spawn", ""))
            if s.bcfg.units.has(uid):
                _spawn(s, uid, pr)
            else:
                out.append(_gold(s, kd, rng))    # KES-C-131's skeleton not in yet: coins
    var sk: Dictionary = s.team_rule("seeker")
    if not sk.is_empty():
        var r2 := _rng(s, "prop:%d/seeker" % int(pr.id))
        if r2.randf() < float(sk.get("extra", 0.0)):
            # 寻宝者之戒: one more drop off the prop's table on its own stream; nothing climbs out of it (coins instead).
            var more: String = Gear._weighted(r2, kd.drops)
            var x := {}
            match more:
                "herb":
                    x = {"kind": "herb", "heal": float(pc.herb.heal)}
                "gear":
                    x = _gear(s, kd, r2)
            out.append(x if not x.is_empty() else _gold(s, kd, r2))
            s.emit("gear_proc", {"gear": "seeker", "prop": int(pr.id), "kind": str(out[-1].kind)})
    s.picked.opened[pr.kind] = int(s.picked.opened.get(pr.kind, 0)) + 1
    s.emit("prop_open", {"prop": int(pr.id), "kind": pr.kind, "pos": pr.p, "drop": what if not out.is_empty() or what == "spawn" else "none"})
    var sc: Array = pc.get("scatter", [36, 70])
    for i in range(out.size()):
        var a := rng.randf() * TAU
        var to := DungeonGen.resolve(s.map, pr.p + Vector2(cos(a), sin(a)) * rng.randf_range(float(sc[0]), float(sc[1])), 14.0)
        var g: Dictionary = out[i]
        g.merge({"id": s._loot_id, "p": to, "from": pr.p, "ready": s.tick_count + s.ticks(float(pc.pickup.delay_sec)), "prop": int(pr.id)}, true)
        s._loot_id += 1
        s.ground.append(g)
        s.emit("loot_drop", {"loot": int(g.id), "kind": g.kind, "pos": to, "from": pr.p, "q": int(g.get("item", {}).get("q", -1))})

# KES-C-140 (design KES-C-134 v2 section 5, plan R-A): an elite's drop row (Elites.on_kill) on a stage with
# ground loot and elites.json drop.ground on: its item is rolled now by Gear.roll_drop on the settlement's
# stream (the sim's opts profile_id and run_id), kept on the row ("item", booked by the settlement as it is,
# picked up or not) and dropped where the elite died; picking it up only shows it (pick: not part of the
# props' items, the row books it). The spot is drawn on its own stream, never the item's.
static func elite_drop(s, row: Dictionary, at: Vector2):
    if s.get("props_on") != true or not bool(s.data.get("elites", {}).get("drop", {}).get("ground", false)) or not Gear.on(s.data):
        return
    var it := Gear.roll_drop(str(s.opts.get("profile_id", "")), str(s.opts.get("run_id", "")), str(s.stage.get("id", "")), row,
        Gear.team_classes(s.data, s.lineup_ids()), s.data)
    if it.is_empty():
        return
    row["item"] = it
    var pc: Dictionary = s.pcfg
    var rng := _rng(s, str(row.key))
    var sc: Array = pc.get("scatter", [36, 70])
    var a := rng.randf() * TAU
    var to := DungeonGen.resolve(s.map, at + Vector2(cos(a), sin(a)) * rng.randf_range(float(sc[0]), float(sc[1])) * 0.5, 14.0)
    var g := {"kind": "gear", "item": it, "elite": str(row.key), "id": s._loot_id, "p": to, "from": at,
        "ready": s.tick_count + s.ticks(float(pc.pickup.delay_sec))}
    s._loot_id += 1
    s.ground.append(g)
    s.emit("loot_drop", {"loot": int(g.id), "kind": "gear", "pos": to, "from": at, "q": int(it.q), "elite": true})

static func _gold(s, kd: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
    var g: Array = kd.get("gold", [1, 1])
    return {"kind": "gold", "amount": maxi(1, rng.randi_range(int(g[0]), int(g[1])))}

# One item at the stage's drop level, quality by gear_odds raised q_up steps (and KES-C-138 寻宝: one more
# with the team's chance); {} when the stage has
# no drop level (the lab's stages) or gear is off.
static func _gear(s, kd: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
    var data: Dictionary = s.data
    var cap := Gear.stage_cap(data, str(s.stage.id))
    if cap <= 0 or not Gear.on(data):
        return {}
    var odds: Array = Gear.cfg(data).chests[str(s.pcfg.get("gear_odds", "normal"))].odds
    var q := mini(Gear.ORANGE, Gear._pick(rng, odds) + int(kd.get("q_up", 0)))
    q = Gear.find_up(rng, q, s.team_gear("find"))      # KES-C-138 寻宝 (no roll when the team has none)
    var item := Gear.roll_item(rng, data, {"level": Gear.drop_level(rng, data, cap), "q": q, "prefer": Gear.stage_legends(data, str(s.stage.id))},
        Gear.team_classes(data, s.lineup_ids()))
    return {"kind": "gear", "item": item}

static func _spawn(s, uid: String, pr: Dictionary):
    s._add_pack_mob(uid, DungeonGen.resolve(s.map, pr.p, float(s.ai.mob_radius)), -1)
    var m: Dictionary = s.mobs[-1]
    m.ai = "chase"
    s.alerts += 1
    s.total_mobs += 1
    s.picked.spawned = int(s.picked.spawned) + 1
    s.emit("prop_spawn", {"prop": int(pr.id), "kind": pr.kind, "target": m.id, "unit": uid, "pos": m.p})

# ---- every tick ----

static func tick(s):
    if not s.props_on or s.outcome != "":
        return
    _chests(s)
    _pickups(s)
    _shrines(s)

# A locked chest opens once its room's packs have nobody left (it waits for the packs to spawn).
static func _chests(s):
    if not s.spawned:
        return
    for pr in s.props:
        if pr.open or not pr.locked:
            continue
        var left := false
        for m in s.mobs:
            var pk := int(m.get("pack", -1))
            if pk >= 0 and pk < s.map.packs.size() and int(s.map.packs[pk].room) == int(pr.room):
                left = true
                break
        if not left:
            open_prop(s, pr)

static func _pickups(s):
    var pc: Dictionary = s.pcfg
    var rc := float(pc.pickup.center)
    var rh := float(pc.pickup.hero)
    for g in s.ground.duplicate():
        if s.tick_count < int(g.ready):
            continue
        var who := ""
        if s.center.distance_to(g.p) <= rc:
            who = "center"
        else:
            for h in s.heroes:
                if not h.down and h.p.distance_to(g.p) <= rh:
                    who = str(h.stats.id)
                    break
        if who != "":
            pick(s, g, who)

# Picks up drop g (who: a hero, "center" or "sweep").
static func pick(s, g: Dictionary, who: String):
    s.ground.erase(g)
    var e := {"loot": int(g.id), "kind": g.kind, "pos": g.p, "by": who}
    match str(g.kind):
        "gold":
            var n := int(g.amount) * gold_mult(s)
            # KES-C-138 拾取金币 (the affixes, capped) and KES-C-141 寻宝者之戒's share on top of the cap.
            var gf: float = s.team_gear("gold_find") + float(s.team_rule("seeker").get("gold", 0.0))
            if gf > 0.0:
                # KES-C-138 拾取金币: + the team's share; the part of a coin left over is kept for the next
                # pickup (gold_carry), so small piles add up to what the share says.
                var raw: float = float(n) * (1.0 + gf) + float(s.gold_carry)
                n = floori(raw + 0.000001)
                s.gold_carry = maxf(0.0, raw - float(n))
            s._grant("pick:%d" % int(g.id), n)
            s.picked.gold = int(s.picked.gold) + n
            e["amount"] = n
        "herb":
            var n := 0
            for h in s.living():
                var v: int = s.heal(h, roundi(float(h.max_hp) * float(g.heal)))
                n += v
            s.picked.herbs = int(s.picked.herbs) + 1
            s.picked.heal = int(s.picked.heal) + n
            e["amount"] = n
        "gear":
            # KES-C-140: an elite's item is booked from its row (s.elite_drops), so it is counted apart.
            if g.has("elite"):
                s.picked.elites = int(s.picked.get("elites", 0)) + 1
            else:
                s.picked.items.append(g.item.duplicate(true))
            e.merge({"q": int(g.item.q), "name": str(g.item.name), "slot": str(g.item.slot), "item": g.item, "elite": g.has("elite")}, true)
    s.emit("pickup", e)

# What is still on the ground at a victory joins the haul.
static func sweep(s):
    if not s.props_on or not bool(s.pcfg.get("sweep_on_win", true)):
        return
    for g in s.ground.duplicate():
        pick(s, g, "sweep")
        s.picked.swept = int(s.picked.swept) + 1

static func _shrines(s):
    var sc: Dictionary = s.pcfg.get("shrines", {})
    if sc.is_empty():
        return
    for k in s.boons.keys():
        # A hero raised while the boon runs gets it for the time left (only heroes standing take buffs).
        var b0 := str(sc.kinds[k].get("buff", ""))
        var left: int = int(s.boons[k]) - s.tick_count
        if b0 != "" and left > 0:
            for h in s.living():
                if Combat.buff(h.combat, b0).is_empty():
                    Combat.apply_buff(s.data, h.combat, b0, {"hz": s.hz, "duration": float(left) / s.hz, "source": "shrine"})
        if s.tick_count >= int(s.boons[k]):
            s.boons.erase(k)
            # The heroes' boon buffs run out on their own (KES-C-136 HeroSkills.tick_buffs: they were given
            # the time left); taking them off here as well keeps a boon from outliving its chip.
            var bid := str(sc.kinds[k].get("buff", ""))
            if bid != "":
                for h in s.heroes:
                    Combat.remove_buff(h.combat, bid)
            s.emit("shrine_end", {"kind": k})
    for sh in s.shrines:
        if sh.used or s.center.distance_to(sh.p) > float(sc.radius):
            continue
        sh.used = true
        sh.used_tick = s.tick_count
        var kd: Dictionary = sc.kinds[sh.kind]
        var sec := shrine_sec(s)
        var end: int = s.tick_count + s.ticks(sec)
        s.boons[sh.kind] = end
        var buff := str(kd.get("buff", ""))
        if buff != "":
            for h in s.living():
                Combat.apply_buff(s.data, h.combat, buff, {"hz": s.hz, "duration": sec, "source": "shrine"})
        s.picked.shrines.append(sh.kind)
        s.emit("shrine", {"shrine": int(sh.id), "kind": sh.kind, "pos": sh.p, "end_tick": end, "name": str(kd.name)})
        var sw: Dictionary = s.team_rule("shrine_walker")
        if float(sw.get("heal", 0.0)) > 0.0:
            # 神龛行者: the team heals heal of each one's max HP ("heal" events tagged shrine_walker).
            for h in s.living():
                var got: int = s.heal(h, roundi(float(h.max_hp) * float(sw.heal)))
                s.emit("heal", {"hero": str(h.stats.id), "target": str(h.stats.id), "amount": got, "want": roundi(float(h.max_hp) * float(sw.heal)),
                    "tag": "shrine_walker", "pos": h.p, "crit": false})
            s.emit("gear_proc", {"gear": "shrine_walker", "shrine": int(sh.id)})

# How long a shrine's boon lasts: dungeon.json shrines sec, plus 神龛行者's sec_add when a fielded hero wears it.
static func shrine_sec(s) -> float:
    return float(s.pcfg.get("shrines", {}).get("sec", 0.0)) + float(s.team_rule("shrine_walker").get("sec_add", 0.0))

# Coins are worth this many times while 财富 runs.
static func gold_mult(s) -> int:
    var m := 1
    var sc: Dictionary = s.pcfg.get("shrines", {})
    for k in s.boons:
        m *= int(sc.get("kinds", {}).get(k, {}).get("gold_mult", 1))
    return m

# The shrine boons running now, for the HUD: [{kind, name, line, color, left (seconds), full}].
static func boons_view(s) -> Array:
    var out: Array = []
    var sc: Dictionary = s.pcfg.get("shrines", {})
    var keys: Array = s.boons.keys()
    keys.sort()
    for k in keys:
        var kd: Dictionary = sc.kinds[k]
        out.append({"kind": k, "name": str(kd.name), "line": str(kd.get("line", "")), "color": str(kd.get("color", "ffffff")),
            "left": maxf(0.0, float(int(s.boons[k]) - s.tick_count) / s.hz), "full": shrine_sec(s)})
    return out

# The run's haul for result(): coins (gold) and items picked up, herbs picked up and the HP they gave
# (heal), props opened by kind, shrines used, enemies that climbed out (spawned), drops picked up by the
# victory (swept), the extra kill coins of 财富 (bonus; already in the kill coins) and KES-C-140 the elites'
# items picked up (elites; not in items: the settlement books them from result().elite_drops).
static func haul(s) -> Dictionary:
    return s.picked.duplicate(true)

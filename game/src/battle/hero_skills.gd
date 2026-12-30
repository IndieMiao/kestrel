extends RefCounted
# KES-C-101 hero side of the KES-C-97 skill system (design KES-C-94 v2.1 sections 1-3, 7.1):
# the three classes' normal attacks, each hero's three skill slots cast by priority (the slot
# order) under mana plan A, and the talent tree's effects. Static functions on a BattleSim (s),
# like Upgrades. Numbers come from classes.json, abilities.json, buffs.json, talent_trees.json
# and combat.json; a hero's level, stars, tree points and slots come in options.heroes
# (Heroes.loadout_of), missing ones read as a new hero's.
#
# One hero (setup): h.lo (level, stars, nodes, slots), h.cls (class), h.basic (its class normal
# attack row), h.combat (a Combat caster: stats with level, rarity and the tree's stat effects,
# mana, cooldowns, buffs; also the target side of enemy hits, so armor and dmg_taken buffs
# count), h.rules (the tree's rule effects) and h.casts (skills cast this run).
#
# Every 0.25 s (combat.json ai.hero) a living hero that is not charging casts the first slot
# whose cooldown is ready, whose cost it can pay and whose target and cast_if hold (Combat.think).
# Targets: enemies inside the rally circle and within the row's range (nearest, farthest from
# range_min on, lowest_hp, densest: most enemies within the row's radius); self (enemies within
# its radius around the hero: whirlwind, frost nova); the team; the living ally with the lowest
# HP ratio within range (heal). Kinds: nova (circle around the hero; with channel the storm
# variant spins every channel_tick, following the hero), charge (dash at displace.speed, hits and
# stuns on arrival), team_buff / self_buff (buffs.json rows with their own strength over),
# bolt (projectiles: fireball, thorns, arcane missiles; homing, they land when they arrive unless
# the target is gone), ground (meteor: an ally-coloured hint for windup, then the circle) heal and
# ring (heal over channel seconds in channel_tick parts).
#
# KES-C-99 new gear (switch on; BattleSim.gear_of: Gear.hero_bonus): its stats join the hero's stats before the
# caster is made; a skill cast adds the gear's tag bonus to its dmg_bonus (范围 / 单体 by shape,
# 冰系 of the frost set; 持续伤害 on burn, poison and the healing ring); the set and legend rules
# (h.gear_rules): frost_crit (冰冷 targets +crit for frost skills), pine_guard (shield under
# 50 % HP), ember (burn share and 2 stacks), cliff (area physical hits cut cooldowns), dawn (heal
# crits shield the target); KES-C-141's second batch: rift (a whirlwind where a charge ends), meteor_ground
# (burning ground after a meteor), abyss (frost nova on an elite or boss halves its cooldown), thorn_crown
# (thorns bounce once more), grove (林泉圣咏 4 件: a heal crit's overflow shields); seeker and shrine_walker
# work for the team on the props and shrines (DungeonLoot).
# Damage and heals: Combat.outgoing (steps 1-3) with the hero's caster (atk / spell + school
# power, dmg_bonus or heal_bonus, crit on the hero's own random stream), x classes.json
# damage_scale (heal_scale for heals and shields) x the row's out_mult; BattleSim._apply then
# adds stars, gear, upgrades and the enemy side (shield fronts, armor break, buffs taken). The
# school's buff (burn, chill, poison) and the row's control go on after the hit lands.
const Combat = preload("res://src/battle/combat.gd")
const Heroes = preload("res://src/meta/heroes.gd")
const Upgrades = preload("res://src/battle/upgrades.gd")
const Gear = preload("res://src/meta/gear.gd")

const MELEE_REACH := 130.0      # an enemy hit counts as melee (recoil, counter) from this close

# ---- setup ----

static func cfg(s) -> Dictionary:
    return s.data.get("classes", {})

static func loadout(s, id: String) -> Dictionary:
    var lo = s.opts.get("heroes", {}).get(id, null)
    if lo is Dictionary and not lo.is_empty():
        var out: Dictionary = lo.duplicate(true)
        if not out.has("slots") or not out.has("nodes"):
            var f := Heroes.fresh_entry(s.data, id)
            if not out.has("nodes"):
                out.nodes = f.nodes
            if not out.has("slots"):
                out.slots = f.slots
        out.level = int(out.get("level", 1))
        out.stars = int(out.get("stars", s.opts.get("stars", {}).get(id, 1)))
        return out
    var e := Heroes.fresh_entry(s.data, id)
    return {"level": int(s.opts.get("level", 1)), "stars": int(s.opts.get("stars", {}).get(id, 1)), "nodes": e.nodes, "slots": e.slots}

static func setup(s, h: Dictionary):
    var id := str(h.stats.id)
    var lo := loadout(s, id)
    var c := Heroes.cls(s.data, id)
    var st := Heroes.stats(s.data, id, lo)
    # KES-C-60 gear on the wearer: 发条 its skill cooldowns (cd_mult), 双翼 its skills' reach (range_add).
    st.cd_mult = float(st.cd_mult) * float(s.hmod(id, "cd_mult", 1.0))
    var gb: Dictionary = s.gear_of(id)
    Gear.apply_stats(st, gb)       # KES-C-99: the new gear's stats on the KES-C-93 stats (none with the switch off)
    var cast := Combat.caster(s.data, st, [], str(c.get("role", "caster")), "hero", s.hz)
    cast.slots = Heroes.slot_rows(s.data, id, lo)
    var wide := 1.0 + float(s.hmod(id, "range_add", 0.0))
    if wide != 1.0:
        for row in cast.slots:
            for k in ["range", "radius"]:
                if row.has(k):
                    row[k] = float(row[k]) * wide
    cast["side"] = "hero"
    cast["cd_scale"] = 1.0
    var rng := RandomNumberGenerator.new()
    rng.seed = hash("%d/%s/hero/%s" % [int(s.opts.get("seed", 0)), str(s.stage.get("id", "")), id])
    h.merge({"lo": lo, "cls": Heroes.class_id(s.data, id), "basic": Combat.ability(s.data, str(c.get("basic", "warrior_basic"))),
        "combat": cast, "rules": Heroes.rules(s.data, id, lo), "gear_tags": gb.get("tags", {}), "gear_rules": gb.get("rules", {}),
        "pine_next": 0, "cliff_cast": -1, "cliff_hits": 0, "dawn_shields": {}, "grove_shields": {}, "casts": 0, "since_free": 0, "free_next": false, "dash": null,
        "fireballs": 0, "undying_used": false, "revival_used": false, "angel_next": {}, "rng": rng,
        "base_speed": float(h.stats.speed),
        "elite_dmg": Gear.hook(gb, "elite_dmg"), "kill_heal": roundi(Gear.hook(gb, "kill_heal"))}, true)     # KES-C-138
    h.stats.range = float(h.basic.range)
    h.stats.cd = float(h.basic.cooldown)

static func max_hp(s, id: String) -> int:
    var lo := loadout(s, id)
    var st := Heroes.stats(s.data, id, lo)
    Gear.apply_stats(st, s.gear_of(id))
    return Heroes.max_hp(st, float(s.hmod(id, "hp_pct", 0.0)))

static func rule(h: Dictionary, key: String) -> Dictionary:
    return h.get("rules", {}).get(key, {})

# KES-C-99: a set or legend rule of h's new gear ({} when it has none).
static func grule(h: Dictionary, key: String) -> Dictionary:
    return h.get("gear_rules", {}).get(key, {})

# ---- outgoing ----

static func scale_of(s, heal: bool) -> float:
    return float(cfg(s).get("heal_scale" if heal else "damage_scale", 1.0))

# Steps 1-3 of row ab cast by h: [{value, crit}] one per part, scaled. bonus: extra dmg_bonus for
# this cast (元素过载); 血性 adds its share while the hero is under its line.
static func out(s, h: Dictionary, ab: Dictionary, bonus := 0.0) -> Array:
    var heal := str(ab.get("school", "")) == "heal" or str(ab.get("effect", "")) in ["heal", "shield"]
    var st: Dictionary = h.combat.stats
    var extra := bonus
    var bl := rule(h, "bloodlust")
    if not heal and not bl.is_empty() and float(h.hp) < float(h.max_hp) * float(bl.below):
        extra += float(bl.add)
    if ab != h.get("basic", {}):
        extra += Gear.tag_bonus(h.get("gear_tags", {}), ab)     # KES-C-99: skills only
    var key := "heal_bonus" if heal else "dmg_bonus"
    st[key] = float(st.get(key, 0.0)) + extra
    var parts := Combat.outgoing(s.data, ab, h.combat, {"rng": h.rng})
    st[key] = float(st[key]) - extra
    var k := scale_of(s, heal) * float(ab.get("out_mult", 1.0))
    for p in parts:
        p.value = float(p.value) * k
        p["extra"] = extra     # KES-C-100: this cast's dmg_bonus share on top of the hero's (dot_factor)
    return parts

# A hero hit request on m from h with value (steps 1-3 done), tag and the on-hit work in on.
static func hit(s, h: Dictionary, m: Dictionary, tag: String, value: float, kind: String, on := {}) -> Dictionary:
    var fc := grule(h, "frost_crit")
    if not fc.is_empty() and kind == "skill" and str(on.get("school", "")) == "frost" and not bool(on.get("crit", false)) \
            and bool(on.get("ab", {}).get("can_crit", false)) and not Combat.buff(m.combat, "chill").is_empty():
        # KES-C-99 霜纹秘仪 4 件: a frost skill on a chilled enemy crits add more often (rolled per
        # target on top of the cast's own roll, so the chance is crit + add).
        var cr := Combat.stat(s.data, h.combat, "crit")
        if h.rng.randf() < float(fc.add) / maxf(0.01, 1.0 - cr):
            value *= clampf(Combat.stat(s.data, h.combat, "crit_mult"), float(s.data.combat.rules.crit_mult), float(s.data.combat.rules.crit_mult_max))
            on = on.duplicate()
            on["crit"] = true
            on["gear_crit"] = true
    var ed := float(h.get("elite_dmg", 0.0))
    if ed > 0.0 and (m.has("elite") or s.is_boss(m)):
        # KES-C-138 对精英和首领伤害 joins step 2's sum: the value holds x (1 + B), B the hero's dmg_bonus
        # and this cast's own share (on.extra, when the caller passes it) floored like the formula; it now
        # holds x (1 + B + ed). A burn or poison it leaves takes its share of this value, so it carries it too.
        var b := Combat.stat(s.data, h.combat, "dmg_bonus") + float(on.get("extra", 0.0))
        var bf := 1.0 + maxf(float(s.data.combat.rules.bonus_floor), b)
        value *= (bf + ed) / maxf(0.1, bf)
    var r: Dictionary = s._hit(s._root(), str(h.stats.id), m, tag, value, h.p, false, kind)
    r["on"] = on
    if bool(on.get("crit", false)):
        r["crit"] = true
    return r

# KES-C-138 击杀回血: after the kill of m (BattleSim._cleanup), the living hero whose hit felled it heals
# its gear's kill_heal (a "heal" event tagged kill_heal, the "+n" over the hero). A kill no hero landed
# (a barrel, a burn of a hero who is down) heals nobody.
static func on_kill(s, m: Dictionary):
    var h := hero(s, str(m.get("last_src", "")))
    if h.is_empty() or h.down or int(h.get("kill_heal", 0)) <= 0:
        return
    heal_hero(s, h, h, int(h.kill_heal), "kill_heal")

# ---- normal attacks ----

# The wind-up of h's normal attack on m ended: a melee swing lands now, a projectile flies.
static func normal(s, h: Dictionary, m: Dictionary, hits: Array):
    var p: Dictionary = out(s, h, h.basic)[0]
    var nh := hit(s, h, m, "normal", float(p.value), "normal", {"normal": true, "crit": p.crit})
    nh.ignore_front = Upgrades.ignore_front(s)      # KES-C-32 破军
    Upgrades.on_normal(s, nh)
    if str(h.basic.get("delivery", "melee")) == "projectile":
        _fly(s, h, m, nh, float(h.basic.get("speed", 500.0)))
    else:
        hits.append(nh)

static func _fly(s, h: Dictionary, m: Dictionary, hreq: Dictionary, speed: float, delay := 0):
    var d: float = h.p.distance_to(m.p)
    var t := maxi(1, roundi(d / maxf(1.0, speed) * s.hz)) + delay
    s.hero_bolts.append({"hero": str(h.stats.id), "target": int(m.id), "hit": hreq, "from": h.p,
        "start": s.tick_count + delay, "land": s.tick_count + t})
    if delay == 0:
        s.emit("hero_bolt", {"hero": str(h.stats.id), "target": int(m.id), "tag": str(hreq.tag), "from": h.p, "to": m.p,
            "end_tick": s.tick_count + t})

# Bolts in flight land on their target (moved to where it stands now) or miss when it is gone;
# missiles with retarget pick the lowest-HP enemy in the circle instead.
static func advance_bolts(s, hits: Array):
    for b in s.hero_bolts.duplicate():
        if s.tick_count < int(b.land):
            continue
        s.hero_bolts.erase(b)
        var m = s.find_mob(int(b.target))
        if (m == null or m.hp <= 0) and bool(b.hit.on.get("retarget", false)):
            var h := hero(s, str(b.hero))
            m = _pick_lowest(s, h, 9999.0) if not h.is_empty() else null
        if m == null or m.hp <= 0:
            continue
        var r: Dictionary = b.hit
        r.target = m.id
        r.impact = m.p
        r.from = b.from
        hits.append(r)

static func hero(s, id: String) -> Dictionary:
    for h in s.heroes:
        if str(h.stats.id) == id:
            return h
    return {}

# ---- auto-cast ----

static func think(s, hits: Array):
    var cdk: float = Upgrades.skill_cd_mult(s)
    for h in s.heroes:
        if h.down:
            Combat.think(s.data, h.combat, s.tick_count, func(_a): return false, false)
            continue
        if h.dash != null:
            _advance_dash(s, h, hits)
            continue
        h.combat.cd_scale = cdk
        h.combat.cost_mult = 0.0 if h.free_next else 1.0
        var pick := {}
        var ok := func(ab):
            var t = target(s, h, ab)
            if t == null:
                return false
            pick["t"] = t
            return true
        var r := Combat.think(s.data, h.combat, s.tick_count, ok, true)
        if not r.is_empty():
            cast(s, h, r.ability, pick.t, hits)

# The target of row ab for h now, or null (no fit target, or cast_if does not hold).
static func target(s, h: Dictionary, ab: Dictionary):
    var ci: Dictionary = ab.get("cast_if", {})
    match str(ab.get("target", "nearest")):
        "self":
            if str(ab.get("kind", "")) == "nova":
                var n := _count_near(s, h.p, float(ab.get("radius", 0.0)))
                return {"pos": h.p} if n >= maxi(1, int(ci.get("enemies_in", {}).get("min", 1))) else null
            var low := float(h.hp) < float(h.max_hp) * float(ci.get("self_below", -1.0))
            var warned := bool(ci.get("or_warned", false)) and _warned(s, h.p)
            return {} if low or warned else null
        "team":
            if ci.has("enemy_within") and not _any_enemy(s, h.p, float(ci.enemy_within)):
                return null
            if ci.has("allies_below"):
                var hit_any := false
                for rule_v in ci.allies_below:
                    var n2 := 0
                    for x in s.living():
                        if float(x.hp) < float(x.max_hp) * float(rule_v[1]):
                            n2 += 1
                    if n2 >= int(rule_v[0]):
                        hit_any = true
                if not hit_any:
                    return null
            return {}
        "lowest_ally":
            var best = null
            var br := INF
            for x in s.living():
                if x.p.distance_to(h.p) > float(ab.get("range", INF)):
                    continue
                var ratio := float(x.hp) / maxf(1.0, float(x.max_hp))
                if ratio < float(ci.get("ally_below", 1.01)) and ratio < br:
                    best = x
                    br = ratio
            return {"hero": best} if best != null else null
        "densest":
            var best_m = null
            var bn := -1
            for m in _in_reach(s, h, ab):
                var n3 := _count_near(s, m.p, float(ab.get("radius", 0.0)))
                if n3 > bn or (n3 == bn and m.id < best_m.id):
                    best_m = m
                    bn = n3
            if best_m == null:
                return null
            var enough := bn >= int(ci.get("enemies_in", {}).get("min", 1))
            if not enough and not (bool(ci.get("or_boss", false)) and s.is_boss(best_m)):
                return null
            return {"m": best_m, "pos": best_m.p}
        "lowest_hp":
            var m2 = _pick_lowest(s, h, float(ab.get("range", INF)))
            return {"m": m2} if m2 != null else null
        "farthest":
            var far = null
            var fd := -1.0
            for m in _in_reach(s, h, ab):
                var d: float = m.p.distance_to(h.p)
                if d >= float(ab.get("range_min", 0.0)) and (d > fd or (d == fd and m.id < far.id)):
                    far = m
                    fd = d
            return {"m": far} if far != null else null
        _:
            var near = null
            var nd := INF
            for m in _in_reach(s, h, ab):
                var d2: float = m.p.distance_to(h.p)
                if d2 < nd or (d2 == nd and m.id < near.id):
                    near = m
                    nd = d2
            return {"m": near} if near != null else null

# Enemies in the rally circle (the finger's attack area) and within the row's range of h.
static func _in_reach(s, h: Dictionary, ab: Dictionary) -> Array:
    var out: Array = []
    var r := float(ab.get("range", INF))
    for m in s.mobs:
        if m.hp > 0 and m.p.distance_to(s.center) <= float(s.cfg.radius) and m.p.distance_to(h.p) <= r:
            out.append(m)
    return out

static func _pick_lowest(s, h: Dictionary, r: float, skip := {}):
    var best = null
    for m in s.mobs:
        if m.hp <= 0 or skip.has(m.id) or m.p.distance_to(s.center) > float(s.cfg.radius) or m.p.distance_to(h.p) > r:
            continue
        if best == null or m.hp < best.hp or (m.hp == best.hp and m.id < best.id):
            best = m
    return best

static func _count_near(s, p: Vector2, r: float) -> int:
    var n := 0
    for m in s.mobs:
        if m.hp > 0 and m.p.distance_to(p) <= r:
            n += 1
    return n

static func _any_enemy(s, p: Vector2, r: float) -> bool:
    return s.mobs.any(func(m): return m.hp > 0 and m.p.distance_to(p) <= r)

static func _warned(s, p: Vector2) -> bool:
    for w in s.warnings():
        if s.in_danger(w, p):
            return true
    return false

static func cast(s, h: Dictionary, ab: Dictionary, t: Dictionary, hits: Array):
    h.casts = int(h.casts) + 1
    var bonus := 0.0
    var ov := rule(h, "overload")
    if not ov.is_empty():
        if bool(h.free_next):
            h.free_next = false
            h.since_free = 0
            bonus = float(ov.add)
        else:
            h.since_free = int(h.since_free) + 1
            if int(h.since_free) >= int(ov.every):
                h.free_next = true
    var root: int = s._root()
    var e := {"hero": str(h.stats.id), "skill": str(ab.id), "kind": str(ab.get("kind", "")), "root_id": root,
        "level": int(ab.level), "pos": h.p, "free": bonus > 0.0}
    match str(ab.get("kind", "")):
        "nova":
            _nova(s, h, ab, bonus, hits, e)
        "charge":
            _start_dash(s, h, ab, t.m, bonus, e)
        "team_buff":
            _team_buff(s, h, ab, e)
        "self_buff":
            _self_buff(s, h, ab, e)
        "bolt":
            _bolt(s, h, ab, t.m, bonus, e)
        "ground":
            _ground(s, h, ab, t.pos, bonus, e)
        "heal":
            _heal(s, h, ab, t.hero, hits, e)
        "ring":
            _ring(s, h, ab, e)
    if t.has("m") and t.m != null:
        e["target"] = int(t.m.id)
    s.emit("skill", e)
    if float(ab.get("team_cd", 0.0)) > 0.0:
        # 祝福·迅捷: every hero's skill cooldowns run team_cd seconds on.
        for x in s.living():
            for k in x.combat.ready:
                x.combat.ready[k] = int(x.combat.ready[k]) - roundi(float(ab.team_cd) * s.hz)

# ---- kinds ----

# extra: the cast's dmg_bonus share out() added (blood lust, 元素过载, gear tags), for dot_factor.
static func _school_on(ab: Dictionary, crit: bool, extra = null) -> Dictionary:
    var on := {"ab": ab, "school": str(ab.get("school", "physical")), "crit": crit}
    if extra != null:
        on["extra"] = float(extra)
    return on

static func _nova(s, h: Dictionary, ab: Dictionary, bonus: float, hits: Array, e: Dictionary):
    var parts := out(s, h, ab, bonus)
    if float(ab.get("channel", 0.0)) > 0.0:
        # 风暴: spins every channel_tick around the hero (it follows the rally circle), one part a spin.
        s.hero_fx.append({"type": "spin", "hero": str(h.stats.id), "ab": ab, "parts": parts, "next": s.tick_count,
            "every": Combat.ticks(float(s.data.combat.rules.channel_tick), s.hz)})
        e["channel"] = float(ab.channel)
        _spin(s, s.hero_fx[-1], hits)
        return
    var n := _nova_hits(s, h, ab, parts[0], hits)
    e["hits"] = n
    if float(ab.get("team_shield_sec", 0.0)) > 0.0:
        # 寒甲: every living hero gets a shield as big as the nova's raw hit (one part).
        var amt := _shield_amount(s, h, float(parts[0].value))
        for x in s.living():
            s.add_shield(x, amt, Combat.ticks(float(ab.team_shield_sec), s.hz))
        s.emit("guard_shield", {"hero": str(h.stats.id), "amount": amt, "heroes": s.living().map(func(x): return x.stats.id),
            "pos": s.living().map(func(x): return x.p), "end_tick": s.tick_count + Combat.ticks(float(ab.team_shield_sec), s.hz),
            "shield": s.shield})

static func _spin(s, fx: Dictionary, hits: Array):
    var h := hero(s, str(fx.hero))
    if h.is_empty() or h.down or fx.parts.is_empty():
        s.hero_fx.erase(fx)
        return
    var p: Dictionary = fx.parts.pop_front()
    _nova_hits(s, h, fx.ab, p, hits)
    fx.next = s.tick_count + int(fx.every)
    if fx.parts.is_empty():
        s.hero_fx.erase(fx)

static func _nova_hits(s, h: Dictionary, ab: Dictionary, p: Dictionary, hits: Array) -> int:
    var r := float(ab.get("radius", 0.0))
    var n := 0
    var big := false
    for m in s.mobs:
        if m.hp <= 0 or m.p.distance_to(h.p) > r:
            continue
        var on := _school_on(ab, bool(p.crit), float(p.get("extra", 0.0)))
        hits.append(hit(s, h, m, str(ab.id), float(p.value), "skill", on))
        n += 1
        big = big or m.has("elite") or s.is_boss(m)
    s.emit("blast", {"kind": str(ab.id), "root_id": -1, "source_id": str(h.stats.id), "pos": h.p, "radius": r})
    _cliff(s, h, ab, n)
    if big and str(ab.id) == "frost_nova":
        _abyss(s, h, ab)
    if n > 0:
        if float(ab.get("mana_per_hit", 0.0)) > 0.0:
            h.combat.mana = minf(float(h.combat.mana_max), float(h.combat.mana) + float(ab.mana_per_hit) * n)
        var wh := rule(h, "whirl_heal")
        if not wh.is_empty() and str(ab.id) == "whirlwind":
            heal_hero(s, h, h, roundi(float(h.max_hp) * float(wh.pct) * n), "whirl_heal")
    return n

# KES-C-99 断崖: each enemy an area physical skill hits cuts all h's skill cooldowns by cut
# seconds, at most max_hits enemies a cast (a storm's spins count as one cast).
static func _cliff(s, h: Dictionary, ab: Dictionary, n: int):
    var cl := grule(h, "cliff")
    if cl.is_empty() or n <= 0 or Gear.is_single(ab) or str(ab.get("school", "physical")) != str(cl.get("school", "physical")):
        return
    if int(h.cliff_cast) != int(h.casts):
        h.cliff_cast = int(h.casts)
        h.cliff_hits = 0
    var k := mini(n, int(cl.max_hits) - int(h.cliff_hits))
    if k <= 0:
        return
    h.cliff_hits = int(h.cliff_hits) + k
    var cut := roundi(float(cl.cut) * k * s.hz)
    for key in h.combat.ready:
        h.combat.ready[key] = maxi(s.tick_count, int(h.combat.ready[key]) - cut)
    s.emit("gear_proc", {"hero": str(h.stats.id), "gear": "cliff", "sec": float(cl.cut) * k})

# KES-C-141 寒渊指环: a frost nova that hit an elite or the boss has what is left of its cooldown cut by
# cut (half), once a cast.
static func _abyss(s, h: Dictionary, ab: Dictionary):
    var ar := grule(h, "abyss")
    var id := str(ab.id)
    if ar.is_empty() or not h.combat.ready.has(id):
        return
    var left: int = int(h.combat.ready[id]) - s.tick_count
    if left <= 0:
        return
    var cut := roundi(left * float(ar.get("cut", 0.5)))
    h.combat.ready[id] = int(h.combat.ready[id]) - cut
    s.emit("gear_proc", {"hero": str(h.stats.id), "gear": "abyss", "sec": float(cut) / s.hz})

# KES-C-141 裂地战靴: where a charge ends, a whirlwind of ratio of its damage (the hero's own whirlwind row,
# level 1 when it has not learned it; no mana, no cooldown, not a cast of its own).
static func _rift(s, h: Dictionary, hits: Array):
    var rf := grule(h, "rift")
    if rf.is_empty():
        return
    var w := Heroes.skill_row(s.data, str(h.stats.id), "whirlwind", h.lo)
    var p: Dictionary = out(s, h, w)[0]
    var r := float(w.get("radius", 0.0))
    var n := 0
    for m in s.mobs:
        if m.hp > 0 and m.p.distance_to(h.p) <= r:
            hits.append(hit(s, h, m, "rift", float(p.value) * float(rf.get("ratio", 0.5)), "skill", _school_on(w, bool(p.crit), float(p.get("extra", 0.0)))))
            n += 1
    s.emit("blast", {"kind": "whirlwind", "root_id": -1, "source_id": str(h.stats.id), "pos": h.p, "radius": r})
    s.emit("gear_proc", {"hero": str(h.stats.id), "gear": "rift", "hits": n})

static func _start_dash(s, h: Dictionary, ab: Dictionary, m: Dictionary, bonus: float, e: Dictionary):
    var spd := float(ab.get("displace", {}).get("speed", 900.0))
    var d: float = h.p.distance_to(m.p)
    var t := maxi(1, roundi(d / spd * s.hz))
    h.dash = {"ab": ab, "target": int(m.id), "from": h.p, "to": m.p, "t0": s.tick_count, "end": s.tick_count + t,
        "bonus": bonus, "path": {}}
    s._drop_target(h, "charge")
    if h.windup > 0:
        s.emit("attack_cancel", {"hero": h.stats.id, "target": h.windup_target})
        h.windup = 0
        h.windup_target = s.NO_TARGET
    e["to"] = m.p
    e["end_tick"] = s.tick_count + t

static func _advance_dash(s, h: Dictionary, hits: Array):
    var dd: Dictionary = h.dash
    var m = s.find_mob(int(dd.target))
    if m != null and m.hp > 0:
        dd.to = m.p
    var k := float(s.tick_count - int(dd.t0)) / maxf(1.0, float(int(dd.end) - int(dd.t0)))
    var prev: Vector2 = h.p
    h.p = s._clamp_hero(dd.from.lerp(dd.to, clampf(k, 0.0, 1.0)))
    var ab: Dictionary = dd.ab
    if float(ab.get("path_ratio", 0.0)) > 0.0:
        # 5 级: the enemies on the way take path_ratio of the hit, once.
        for x in s.mobs:
            if x.hp > 0 and x.id != int(dd.target) and not dd.path.has(x.id) \
                    and s._seg_dist(x.p, prev, h.p) <= float(ab.get("path_width", 50.0)):
                dd.path[x.id] = true
                var pp: Dictionary = out(s, h, ab, float(dd.bonus))[0]
                hits.append(hit(s, h, x, "charge_path", float(pp.value) * float(ab.path_ratio), "skill", _school_on(ab, bool(pp.crit), float(pp.get("extra", 0.0)))))
    if s.tick_count < int(dd.end):
        return
    h.dash = null
    s.emit("skill_end", {"hero": str(h.stats.id), "skill": str(ab.id)})
    if m != null and m.hp > 0:
        var p: Dictionary = out(s, h, ab, float(dd.bonus))[0]
        var on := _school_on(ab, bool(p.crit), float(p.get("extra", 0.0)))
        on["stun"] = float(ab.get("stun_sec", 0.0))
        hits.append(hit(s, h, m, "charge", float(p.value), "skill", on))
    _rift(s, h, hits)
    var shock := rule(h, "charge_shock")
    if not shock.is_empty():
        for x in s.mobs:
            if x.hp > 0 and x != m and x.p.distance_to(h.p) <= float(shock.radius):
                stun(s, x, float(ab.get("stun_sec", 0.0)), h)
        s.emit("blast", {"kind": "charge_shock", "root_id": -1, "source_id": str(h.stats.id), "pos": h.p, "radius": float(shock.radius)})
    var sp := rule(h, "charge_sprint")
    if not sp.is_empty():
        Combat.apply_buff(s.data, h.combat, str(sp.buff), {"hz": s.hz, "source": str(h.stats.id)})
    if not rule(h, "war_god").is_empty():
        # 战神: a free whirlwind (no mana, no cooldown) when the whirlwind is learned.
        var lv := Heroes.skill_level({"nodes": h.lo.nodes}, s.data, str(h.stats.id), "whirlwind")
        if lv > 0:
            var w := Heroes.skill_row(s.data, str(h.stats.id), "whirlwind", h.lo)
            var e := {"hero": str(h.stats.id), "skill": "whirlwind", "kind": "nova", "root_id": s._root(), "level": lv,
                "pos": h.p, "free": true, "war_god": true}
            _nova(s, h, w, 0.0, hits, e)
            s.emit("skill", e)

static func _team_buff(s, h: Dictionary, ab: Dictionary, e: Dictionary):
    var sec := float(ab.get("buff_sec", 8.0))
    if float(ab.get("awe_radius", 0.0)) > 0.0:
        # 威压: instead of the team's buff, enemies within awe_radius deal 20 % less (weak).
        var n := 0
        for m in s.mobs:
            if m.hp > 0 and m.p.distance_to(h.p) <= float(ab.awe_radius):
                Combat.apply_buff(s.data, m.combat, "weak", {"hz": s.hz, "duration": sec, "source": str(h.stats.id)})
                n += 1
        e["awe"] = n
        s.emit("blast", {"kind": "awe", "root_id": -1, "source_id": str(h.stats.id), "pos": h.p, "radius": float(ab.awe_radius)})
    else:
        var bid := str(ab.get("buff", ""))
        var over := {}
        match bid:
            "blessing":
                over = {"atk_speed": float(ab.buff_add), "move_pct": 0.1}
            _:
                over = {"dmg_bonus": float(ab.buff_add)}
        for x in s.living():
            Combat.apply_buff(s.data, x.combat, bid, {"hz": s.hz, "duration": sec, "over": over, "level": int(ab.level), "source": str(h.stats.id)})
            if float(ab.get("team_regen", 0.0)) > 0.0:
                Combat.apply_buff(s.data, x.combat, "blessing_mana", {"hz": s.hz, "duration": sec, "over": {"mana_regen": float(ab.team_regen)}})
        e["buff"] = bid
        e["heroes"] = s.living().map(func(x): return x.stats.id)
    if bool(ab.get("cleanse_self", false)):
        for b in h.combat.buffs.duplicate():
            if str(b.id) in ["chill", "root", "slow"]:
                h.combat.buffs.erase(b)
    if float(ab.get("team_mana", 0.0)) > 0.0:
        for x in s.living():
            x.combat.mana = minf(float(x.combat.mana_max), float(x.combat.mana) + float(ab.team_mana))

static func _self_buff(s, h: Dictionary, ab: Dictionary, e: Dictionary):
    var sec := float(ab.get("buff_sec", 5.0))
    Combat.apply_buff(s.data, h.combat, str(ab.buff), {"hz": s.hz, "duration": sec, "over": {"dmg_taken": float(ab.buff_add)},
        "level": int(ab.level), "source": str(h.stats.id)})
    if float(ab.get("taunt_radius", 0.0)) > 0.0:
        var n := 0
        for m in s.mobs:
            if m.hp > 0 and m.p.distance_to(h.p) <= float(ab.taunt_radius):
                var r := Combat.apply_buff(s.data, m.combat, "taunt", {"hz": s.hz, "duration": float(ab.get("taunt_sec", 2.0)), "source": str(h.stats.id)})
                if r.ok:
                    n += 1
        e["taunt"] = n
    if bool(ab.get("guard_ally", false)):
        var best = null
        for x in s.weakest():
            if x != h:
                best = x
                break
        if best != null:
            Combat.apply_buff(s.data, best.combat, "guard_ally", {"hz": s.hz, "duration": sec, "source": str(h.stats.id)})
            e["guard"] = str(best.stats.id)

static func _bolt(s, h: Dictionary, ab: Dictionary, m: Dictionary, bonus: float, e: Dictionary):
    var parts := out(s, h, ab, bonus)
    var spd := float(ab.get("speed", 600.0))
    var gap := Combat.ticks(float(ab.get("hit_gap", 0.1)), s.hz)
    if str(ab.id) == "arcane_missiles":
        var used := {}
        for i in range(parts.size()):
            var tm: Dictionary = m
            if bool(ab.get("split", false)) and i > 0:
                var nx = _pick_lowest(s, h, float(ab.get("range", INF)), used)
                if nx != null:
                    tm = nx
            used[tm.id] = true
            var v := float(parts[i].value)
            if float(ab.get("focus_step", 0.0)) > 0.0:
                v *= 1.0 + float(ab.focus_step) * i          # 专注: each part +15 % on the one before
            var on := _school_on(ab, bool(parts[i].crit), float(parts[i].get("extra", 0.0)))
            on["retarget"] = bool(ab.get("retarget", false))
            _fly(s, h, tm, hit(s, h, tm, str(ab.id), v, "skill", on), spd, gap * i)
        return
    var n := 1
    if str(ab.id) == "fireball":
        h.fireballs = int(h.fireballs) + 1
        var vo := rule(h, "volley")
        if not vo.is_empty() and int(h.fireballs) % int(vo.every) == 0:
            n += int(vo.extra)
            e["volley"] = true
    for i in range(n):
        var p: Dictionary = parts[0] if i == 0 else out(s, h, ab, bonus)[0]
        var on := _school_on(ab, bool(p.crit), float(p.get("extra", 0.0)))
        on["primary"] = true
        _fly(s, h, m, hit(s, h, m, str(ab.id), float(p.value), "skill", on), spd, gap * i)

static func _ground(s, h: Dictionary, ab: Dictionary, pos: Vector2, bonus: float, e: Dictionary):
    var end_tick: int = s.tick_count + Combat.ticks(float(ab.get("windup", 0.0)), s.hz) if float(ab.get("windup", 0.0)) > 0.0 else s.tick_count
    s.hero_fx.append({"type": "ground", "hero": str(h.stats.id), "ab": ab, "pos": pos, "land": end_tick, "bonus": bonus})
    e["pos"] = pos
    e["radius"] = float(ab.get("radius", 0.0))
    e["end_tick"] = end_tick
    s.emit("hero_tell", {"hero": str(h.stats.id), "skill": str(ab.id), "pos": pos, "radius": float(ab.get("radius", 0.0)),
        "start_tick": s.tick_count, "end_tick": end_tick})

static func _heal(s, h: Dictionary, ab: Dictionary, x: Dictionary, hits: Array, e: Dictionary):
    var p: Dictionary = out(s, h, ab)[0]
    var amt := float(p.value)
    var got := heal_target(s, h, ab, x, amt, bool(p.crit))
    e["heal"] = got
    e["to"] = str(x.stats.id)
    if float(ab.get("second_ratio", 0.0)) > 0.0:
        for y in s.weakest():
            if y != x and float(y.hp) < float(y.max_hp):
                heal_target(s, h, ab, y, amt * float(ab.second_ratio), bool(p.crit))
                break
    var bf := rule(h, "bounce_flask")
    if not bf.is_empty():
        # 弹跳药瓶: the flask bounces ally -> enemy -> ally -> enemy up to bounces times: an enemy
        # takes ratio of the heal as nature damage (and its poison), an ally is healed again.
        var at: Vector2 = x.p
        var seen := {}
        var last_ally: Dictionary = x
        var pts: Array = [h.p, x.p]
        for k in range(int(bf.bounces)):
            if k % 2 == 0:
                var en = s._nearest_enemy_not(at, float(bf.range), seen)
                if en == null:
                    break
                seen[en.id] = true
                var row: Dictionary = {"id": "bounce_flask", "school": "nature", "level": int(ab.level)}
                hits.append(hit(s, h, en, "bounce_flask", amt * float(bf.ratio) / scale_of(s, true) * scale_of(s, false), "skill", _school_on(row, false)))
                at = en.p
            else:
                var nx: Dictionary = {}
                for y in s.weakest():
                    if y != last_ally and y.p.distance_to(at) <= float(bf.range):
                        nx = y
                        break
                if nx.is_empty():
                    break
                heal_target(s, h, ab, nx, amt, false)
                last_ally = nx
                at = nx.p
            pts.append(at)
        if pts.size() > 2:
            s.emit("chain", {"hero": str(h.stats.id), "root_id": -1, "tag": "bounce_flask", "points": pts, "targets": []})

# One heal of amt from h on x: 5 级 low_bonus under low_below, 慈悲 under its line, x's heal_taken;
# overflow becomes a shield with 圣盾 (overflow_shield of x's max HP at most).
static func heal_target(s, h: Dictionary, ab: Dictionary, x: Dictionary, amt: float, crit := false) -> int:
    var ratio := float(x.hp) / maxf(1.0, float(x.max_hp))
    var k := 1.0
    if float(ab.get("low_below", 0.0)) > 0.0 and ratio < float(ab.low_below):
        k += float(ab.low_bonus)
    var mc := rule(h, "mercy")
    if not mc.is_empty() and ratio < float(mc.below):
        k += float(mc.add)
    var r := Combat.incoming(s.data, amt * k, "heal", x.combat)
    var want := int(r.heal)
    var got := heal_hero(s, h, x, want, str(ab.get("id", "heal")), crit)
    var dw := grule(h, "dawn")
    if crit and not dw.is_empty() and not x.down:
        _dawn_shield(s, h, x, roundi(want * float(dw.ratio)), Combat.ticks(float(dw.sec), s.hz))
    var gv := grule(h, "grove")
    if crit and not gv.is_empty() and not x.down and want > got:
        _grove_shield(s, h, x, _shield_amount(s, h, float(want - got)), roundi(float(x.max_hp) * float(gv.cap)), Combat.ticks(float(gv.sec), s.hz))
    var os := float(ab.get("overflow_shield", 0.0))
    if os > 0.0 and want > got:
        var cap := roundi(float(x.max_hp) * os)
        var sh := mini(cap, _shield_amount(s, h, float(want - got)))
        if sh > 0:
            s.add_shield(x, sh, Combat.ticks(float(ab.get("overflow_sec", 5.0)), s.hz))
            s.emit("guard_shield", {"hero": str(h.stats.id), "amount": sh, "heroes": [x.stats.id], "pos": [x.p],
                "end_tick": s.tick_count + Combat.ticks(float(ab.get("overflow_sec", 5.0)), s.hz), "shield": s.shield})
    return got

# KES-C-99 晨祷念珠: a heal crit shields its target (ratio of the heal, sec seconds); one such
# shield per target from one priest, the strongest kept (a weaker one while it lasts is dropped).
static func _dawn_shield(s, h: Dictionary, x: Dictionary, amt: int, t: int):
    if amt <= 0:
        return
    var id := str(x.stats.id)
    var old = h.dawn_shields.get(id, null)
    if old != null and x.timed.has(old):
        if int(old.amount) >= amt:
            return
        x.timed.erase(old)
        x.shield = maxi(0, int(x.shield) - int(old.amount))
    s.add_shield(x, amt, t)
    for e in x.timed:
        if int(e.end_tick) == s.tick_count + t and int(e.amount) == amt:
            h.dawn_shields[id] = e
    s.emit("guard_shield", {"hero": str(h.stats.id), "amount": amt, "heroes": [id], "pos": [x.p],
        "end_tick": s.tick_count + t, "shield": s.shield, "gear": "dawn"})

# KES-C-141 林泉圣咏 4 件: a heal crit's overflow (amt, with 护盾强度) becomes a shield on x for t ticks; one
# such shield per target from one priest: a new overflow adds to what is left of it, at most cap (15 % of
# x's max HP), and its time starts again.
static func _grove_shield(s, h: Dictionary, x: Dictionary, amt: int, cap: int, t: int):
    if amt <= 0 or cap <= 0:
        return
    var id := str(x.stats.id)
    var old = h.grove_shields.get(id, null)
    var left := 0
    if old != null and x.timed.has(old):
        left = int(old.amount)
        x.timed.erase(old)
        x.shield = maxi(0, int(x.shield) - left)
    var total := mini(cap, left + amt)
    s.add_shield(x, total, t)
    h.grove_shields.erase(id)
    for e in x.timed:
        if int(e.end_tick) == s.tick_count + t and int(e.amount) == total:
            h.grove_shields[id] = e
    s.emit("guard_shield", {"hero": str(h.stats.id), "amount": total, "heroes": [id], "pos": [x.p],
        "end_tick": s.tick_count + t, "shield": s.shield, "gear": "grove"})

static func heal_hero(s, h: Dictionary, x: Dictionary, amount: int, tag: String, crit := false) -> int:
    var got: int = s.heal(x, amount)
    s.emit("heal", {"hero": str(h.stats.id), "target": str(x.stats.id), "amount": got, "want": amount, "tag": tag,
        "pos": x.p, "crit": crit})
    return got

static func _shield_amount(s, h: Dictionary, v: float) -> int:
    return roundi(v * (1.0 + float(Combat.stat(s.data, h.combat, "shield_pct"))))

static func _ring(s, h: Dictionary, ab: Dictionary, e: Dictionary):
    var parts := out(s, h, ab)
    var sec := float(ab.get("channel", 4.0))
    var g := float(ab.get("ring_guard", 0.0))
    for x in s.living():
        if g != 0.0:
            Combat.apply_buff(s.data, x.combat, "ring_guard", {"hz": s.hz, "duration": sec, "over": {"dmg_taken": g}, "source": str(h.stats.id)})
        for k in range(int(ab.get("purify", 0))):
            for b in x.combat.buffs:
                if str(b.def.get("polarity", "")) == "debuff" and bool(b.def.get("dispellable", true)):
                    x.combat.buffs.erase(b)
                    break
    s.hero_fx.append({"type": "ring", "hero": str(h.stats.id), "ab": ab, "parts": parts, "next": s.tick_count,
        "every": Combat.ticks(float(s.data.combat.rules.channel_tick), s.hz)})
    e["channel"] = sec
    s.emit("blast", {"kind": "healing_ring", "root_id": -1, "source_id": str(h.stats.id), "pos": h.p, "radius": float(s.cfg.radius)})

# ---- timed effects: storm spins, ring ticks, meteors and fire ground ----

static func tick(s, hits: Array):
    for fx in s.hero_fx.duplicate():
        if not s.hero_fx.has(fx):
            continue
        match str(fx.type):
            "spin":
                if s.tick_count >= int(fx.next):
                    _spin(s, fx, hits)
            "ring":
                if s.tick_count < int(fx.next):
                    continue
                var h := hero(s, str(fx.hero))
                var p: Dictionary = fx.parts.pop_front()
                if not h.is_empty():
                    for x in s.living():
                        heal_target(s, h, fx.ab, x, float(p.value), bool(p.crit))
                fx.next = s.tick_count + int(fx.every)
                if fx.parts.is_empty() or h.is_empty():
                    s.hero_fx.erase(fx)
            "ground":
                if s.tick_count < int(fx.land):
                    continue
                s.hero_fx.erase(fx)
                var h2 := hero(s, str(fx.hero))
                if h2.is_empty():
                    continue
                var ab: Dictionary = fx.ab
                var r := float(ab.get("radius", 0.0))
                var parts := out(s, h2, ab, float(fx.bonus))
                for m in s.mobs:
                    if m.hp > 0 and m.p.distance_to(fx.pos) <= r:
                        hits.append(hit(s, h2, m, str(ab.id), float(parts[0].value), "skill", _school_on(ab, bool(parts[0].crit), float(parts[0].get("extra", 0.0)))))
                s.emit("blast", {"kind": str(ab.id), "root_id": -1, "source_id": str(h2.stats.id), "pos": fx.pos, "radius": r})
                s.emit("up_fx", {"fx": "meteor", "pos": fx.pos, "radius": r})
                var mg := grule(h2, "meteor_ground")
                if not mg.is_empty():
                    # KES-C-141 陨星法杖: burning ground for sec seconds; every every seconds each enemy in it takes
                    # ratio of the meteor's hit (its crit taken out) as fire, so it burns again.
                    var mv := float(parts[0].value)
                    if bool(parts[0].crit):
                        mv /= clampf(Combat.stat(s.data, h2.combat, "crit_mult"), float(s.data.combat.rules.crit_mult), float(s.data.combat.rules.crit_mult_max))
                    var ev := Combat.ticks(float(mg.get("every", 0.5)), s.hz)
                    var mend: int = s.tick_count + Combat.ticks(float(mg.get("sec", 3.0)), s.hz)
                    s.hero_fx.append({"type": "fire", "hero": str(h2.stats.id), "pos": fx.pos, "radius": r, "value": mv * float(mg.get("ratio", 0.1)),
                        "next": s.tick_count + ev, "every": ev, "end": mend, "tag": "meteor_burn", "on": _school_on(ab, false, float(parts[0].get("extra", 0.0)))})
                    s.emit("hero_ground", {"hero": str(h2.stats.id), "pos": fx.pos, "radius": r, "end_tick": mend, "gear": "meteor_staff"})
                var gs := float(ab.get("fire_ground_sec", 0.0))
                if gs > 0.0:
                    # Fire ground: every second fire_ground_ratio of the row's base (x level, x scale), no crit.
                    var v := float(ab.base) * float(ab.lm) * float(ab.get("fire_ground_ratio", 0.2)) * scale_of(s, false)
                    s.hero_fx.append({"type": "fire", "hero": str(h2.stats.id), "pos": fx.pos, "radius": r, "value": v,
                        "next": s.tick_count + s.hz, "end": s.tick_count + Combat.ticks(gs, s.hz)})
                    s.emit("hero_ground", {"hero": str(h2.stats.id), "pos": fx.pos, "radius": r, "end_tick": s.tick_count + Combat.ticks(gs, s.hz)})
            "fire":
                if s.tick_count < int(fx.next):
                    continue
                var h3 := hero(s, str(fx.hero))
                if not h3.is_empty():
                    for m in s.mobs:
                        if m.hp > 0 and m.p.distance_to(fx.pos) <= float(fx.radius):
                            hits.append(hit(s, h3, m, str(fx.get("tag", "fire_ground")), float(fx.value), "skill", fx.get("on", {})))
                fx.next = int(fx.next) + int(fx.get("every", s.hz))
                if int(fx.next) > int(fx.end):
                    s.hero_fx.erase(fx)

# ---- after a hero hit landed (BattleSim._apply) ----

# Extra factor on a hero hit before it lands: 冰火交融 (fire on a chilled enemy).
static func pre_mult(s, m: Dictionary, r: Dictionary) -> float:
    var on: Dictionary = r.get("on", {})
    if on.is_empty() or str(on.get("school", "")) != "fire":
        return 1.0
    var h := hero(s, str(r.source))
    var fi := rule(h, "fire_ice") if not h.is_empty() else {}
    if not fi.is_empty() and not Combat.buff(m.combat, "chill").is_empty():
        return 1.0 + float(fi.add)
    return 1.0

static func stun(s, m: Dictionary, sec: float, h: Dictionary):
    if sec <= 0.0 or m.hp <= 0:
        return
    var r := Combat.apply_buff(s.data, m.combat, "stun", {"hz": s.hz, "duration": sec, "source": str(h.stats.id)})
    if r.ok:
        m.stun = maxi(int(m.stun), Combat.effect_left(m.combat, "stun"))
        if m.tell != null and not s.is_boss(m):
            # A stunned rank-and-file enemy's open warning breaks off (design KES-C-93 section 8).
            s.emit("interrupt", {"target": m.id, "attack_id": m.tell.attack_id, "unit": m.unit})
            m.tell = null
            m.cd = s._unit_cd(m)
        s.emit("stun", {"target": m.id, "unit": m.unit, "source": str(h.stats.id), "sec": sec})

# KES-C-100 (review V-332 #2, design KES-C-95 section 4: damage bonuses add up and apply once): the
# 持续伤害 tag of h's gear joins the cast's dmg_bonus sum for the burn or poison it leaves. The hit
# value a dot is made from already holds 1 + B (B: the hero's dmg_bonus and this skill's tag bonus),
# so the dot's share is scaled by (1 + B + dot) / (1 + B) rather than multiplied by 1 + dot on top.
# B includes the cast's extra share (on.extra, review V-334).
static func dot_factor(s, h: Dictionary, ab: Dictionary, on := {}) -> float:
    var dt := float(h.get("gear_tags", {}).get("dot", 0.0))
    if dt == 0.0:
        return 1.0
    var fl := float(s.data.combat.rules.bonus_floor)
    # The cast's own share as out() added it (blood lust, 元素过载 and the gear tags); a hit made
    # without out() falls back to the gear tags alone.
    var extra := float(on.get("extra", 0.0)) if on.has("extra") else Gear.tag_bonus(h.get("gear_tags", {}), ab)
    var b := Combat.stat(s.data, h.combat, "dmg_bonus") + extra
    return (1.0 + maxf(fl, b + dt)) / (1.0 + maxf(fl, b))

# r: the applied hit (amount in), m: the enemy it landed on.
static func landed(s, m: Dictionary, r: Dictionary, applied: Array):
    var on: Dictionary = r.get("on", {})
    if on.is_empty():
        return
    var h := hero(s, str(r.source))
    if h.is_empty():
        return
    if bool(on.get("normal", false)):
        Combat.on_basic_hit(h.combat)
        return
    var ab: Dictionary = on.get("ab", {})
    var value := float(r.base)
    # The school's buff: burn (fire), chill (frost), poison (nature), on every enemy hit.
    match str(on.get("school", "")):
        "fire":
            var em := grule(h, "ember")      # KES-C-99 余烬之心: share 30 % -> 50 %, 2 stacks
            var ratio := (float(ab.get("school_buff_ratio", 0.3)) + float(em.get("burn_add", 0.0))) * (1.0 + Combat.stat(s.data, h.combat, "burn_pct"))
            var py := rule(h, "pyro")
            if bool(on.get("crit", false)) and not py.is_empty():
                ratio *= float(py.mult)
            ratio *= dot_factor(s, h, ab, on)
            var bc := {"hz": s.hz, "value": value, "ratio": ratio, "level": int(ab.get("level", 1)), "source": str(h.stats.id)}
            if int(em.get("burn_stacks", 1)) > 1:
                bc["stacking"] = "stack"
                bc["max_stacks"] = int(em.burn_stacks)
            Combat.apply_buff(s.data, m.combat, "burn", bc)
        "frost":
            var mv := float(ab.get("chill_move", -0.2)) - Combat.stat(s.data, h.combat, "chill_pct")
            Combat.apply_buff(s.data, m.combat, "chill", {"hz": s.hz, "duration": float(ab.get("chill_sec", 2.0)), "over": {"move": mv},
                "level": int(ab.get("level", 1)), "source": str(h.stats.id)})
        "nature":
            var pc := {"hz": s.hz, "value": value, "level": int(ab.get("level", 1)), "source": str(h.stats.id)}
            var dk := dot_factor(s, h, ab, on)
            if dk != 1.0:
                pc["ratio"] = float(Combat._effect(Combat.buff_def(s.data, "poison"), "dot").get("ratio", 0.0)) * dk
            if ab.has("poison_max"):
                pc["max_stacks"] = int(ab.poison_max)
            Combat.apply_buff(s.data, m.combat, "poison", pc)
    if float(on.get("stun", 0.0)) > 0.0:
        stun(s, m, float(on.stun), h)
    if float(ab.get("root_sec", 0.0)) > 0.0 and m.hp > 0:
        Combat.apply_buff(s.data, m.combat, "root", {"hz": s.hz, "duration": float(ab.root_sec), "source": str(h.stats.id)})
    var sid := str(ab.get("id", ""))
    if sid == "fireball" and bool(on.get("primary", false)):
        if float(ab.get("splash_radius", 0.0)) > 0.0:
            for x in s.mobs:
                if x != m and x.hp > 0 and x.p.distance_to(m.p) <= float(ab.splash_radius):
                    s._pending_hero_hits.append(hit(s, h, x, "fireball_splash", value * float(ab.splash_ratio), "skill", _school_on(ab, false, on.get("extra"))))
        var sc := rule(h, "star_chain")
        if not sc.is_empty():
            # 星链: the fireball jumps on to jumps more enemies within range, each jump decay less.
            var seen := {m.id: true}
            var at: Vector2 = m.p
            var pts: Array = [m.p]
            for k in range(int(sc.jumps)):
                var nx = s._nearest_enemy_not(at, float(sc.range), seen)
                if nx == null:
                    break
                seen[nx.id] = true
                s._pending_hero_hits.append(hit(s, h, nx, "star_chain", value * pow(1.0 - float(sc.decay), k + 1), "skill", _school_on(ab, false, on.get("extra"))))
                at = nx.p
                pts.append(at)
            if pts.size() > 1:
                s.emit("chain", {"hero": str(h.stats.id), "root_id": -1, "tag": "star_chain", "points": pts, "targets": seen.keys()})
    var tc := grule(h, "thorn_crown")       # KES-C-141 荆棘冠冕: extra more bounces at ratio of the hit
    var nb := int(ab.get("bounces", 0)) + int(tc.get("extra", 0))
    if sid == "thorns" and nb > 0 and bool(on.get("primary", false)):
        var seen2 := {m.id: true}
        var at2: Vector2 = m.p
        var pts2: Array = [m.p]
        for k in range(nb):
            var nx2 = s._nearest_enemy_not(at2, float(ab.get("bounce_range", 150.0)), seen2)
            if nx2 == null:
                break
            seen2[nx2.id] = true
            var crown := k >= int(ab.get("bounces", 0))
            s._pending_hero_hits.append(hit(s, h, nx2, "thorn_crown" if crown else "thorns", value * (float(tc.get("ratio", 1.0)) if crown else 1.0),
                "skill", _school_on(ab, false, on.get("extra"))))
            at2 = nx2.p
            pts2.append(at2)
        if pts2.size() > 1:
            s.emit("chain", {"hero": str(h.stats.id), "root_id": -1, "tag": "thorns", "points": pts2, "targets": seen2.keys()})
    if sid == "arcane_missiles":
        var ae := rule(h, "arcane_echo")
        if not ae.is_empty():
            Combat.apply_buff(s.data, m.combat, "arcane_mark", {"hz": s.hz, "source": str(h.stats.id)})
            if Combat.stacks(m.combat, "arcane_mark") >= int(ae.stacks):
                # 奥术回响: five marks blow: arcane damage around the target, the missiles' whole base.
                Combat.remove_buff(m.combat, "arcane_mark")
                var row := {"id": "arcane_echo", "school": "arcane", "effect": "damage", "base": float(ab.base), "lm": float(ab.lm), "can_crit": true, "level": int(ab.level)}
                var v := float(out(s, h, row)[0].value)
                for x in s.mobs:
                    if x.hp > 0 and x.p.distance_to(m.p) <= float(ae.radius):
                        s._pending_hero_hits.append(hit(s, h, x, "arcane_echo", v, "skill", {}))
                s.emit("blast", {"kind": "arcane_echo", "root_id": -1, "source_id": str(h.stats.id), "pos": m.p, "radius": float(ae.radius)})

# ---- enemy hits on heroes ----

# The hit dmg (after armor and buffs taken) that m lands on h becomes what h actually takes:
# 不屈 (invulnerable for a while, once a run it keeps 1 HP), 法力护盾 (share of it paid with mana);
# 反震 and 盾墙·反击 hit melee attackers back.
static func hurt(s, h: Dictionary, m: Dictionary, dmg: int) -> int:
    if Combat.has_effect(h.combat, "invuln"):
        return 0
    var melee: bool = m.p.distance_to(h.p) <= MELEE_REACH
    if melee and m.hp > 0:
        var ratio := float(rule(h, "recoil").get("ratio", 0.0))
        if not rule(h, "wall_counter").is_empty() and not Combat.buff(h.combat, "shield_wall").is_empty():
            ratio += float(rule(h, "wall_counter").ratio)
        if ratio > 0.0:
            s.thorn_hits.append(hit(s, h, m, "recoil", float(dmg) * ratio, "skill", {}))
            s.emit("thorns", {"target": m.id, "unit": m.unit, "from": h.p, "pos": m.p, "base": float(dmg) * ratio, "hero": str(h.stats.id)})
    var ms := rule(h, "mana_shield")
    if not ms.is_empty() and dmg > 0:
        var share := floori(dmg * float(ms.share))
        var pay := mini(share, floori(float(h.combat.mana) * float(ms.hp_per_mana)))
        if pay > 0:
            h.combat.mana = float(h.combat.mana) - float(pay) / float(ms.hp_per_mana)
            dmg -= pay
            s.emit("mana_shield", {"hero": str(h.stats.id), "absorbed": pay, "mana": float(h.combat.mana)})
    var ud := rule(h, "undying")
    if not ud.is_empty() and not bool(h.undying_used) and int(h.hp) + int(h.shield) - dmg <= 0:
        h.undying_used = true
        dmg = maxi(0, int(h.hp) + int(h.shield) - 1)
        Combat.apply_buff(s.data, h.combat, "invuln", {"hz": s.hz, "duration": float(ud.sec)})
        s.emit("undying", {"hero": str(h.stats.id), "pos": h.p, "end_tick": s.tick_count + Combat.ticks(float(ud.sec), s.hz)})
    return dmg

# After h lost HP (from before): 守护天使 of any living priest shields an ally under its line;
# KES-C-99 松林守望 4 件: h dropping under below of its max HP gets a shield of ratio of it for sec
# seconds, at most once every every seconds.
static func after_loss(s, h: Dictionary, before := -1):
    if h.down:
        return
    var pg := grule(h, "pine_guard")
    var line := float(h.max_hp) * float(pg.get("below", 0.5))
    if not pg.is_empty() and float(h.hp) < line and (before < 0 or float(before) >= line) and s.tick_count >= int(h.pine_next):
        h.pine_next = s.tick_count + Combat.ticks(float(pg.every), s.hz)
        var amt := roundi(float(h.max_hp) * float(pg.ratio))
        s.add_shield(h, amt, Combat.ticks(float(pg.sec), s.hz))
        s.emit("guard_shield", {"hero": str(h.stats.id), "amount": amt, "heroes": [str(h.stats.id)], "pos": [h.p],
            "end_tick": s.tick_count + Combat.ticks(float(pg.sec), s.hz), "shield": s.shield, "gear": "pine_guard"})
    for p in s.heroes:
        var an := rule(p, "angel")
        if an.is_empty() or p.down or float(h.hp) >= float(h.max_hp) * float(an.below):
            continue
        var id := str(h.stats.id)
        if s.tick_count < int(p.angel_next.get(id, 0)):
            continue
        p.angel_next[id] = s.tick_count + Combat.ticks(float(an.every), s.hz)
        var amt := _shield_amount(s, p, float(h.max_hp) * float(an.ratio) * scale_of(s, true))
        s.add_shield(h, amt, Combat.ticks(float(an.sec), s.hz))
        s.emit("guard_shield", {"hero": str(p.stats.id), "amount": amt, "heroes": [id], "pos": [h.p],
            "end_tick": s.tick_count + Combat.ticks(float(an.sec), s.hz), "shield": s.shield, "angel": true})

# h has just fallen: 复苏 of a living priest raises it at once, once a run.
static func on_fall(s, h: Dictionary):
    for p in s.heroes:
        var rv := rule(p, "revival")
        if rv.is_empty() or p.down or bool(p.revival_used) or p == h:
            continue
        p.revival_used = true
        s.raise_hero(h, float(rv.ratio), "revival")
        return

# KES-C-136: every buff on a hero counts down in battle, one tick a step, and comes off when its
# time is up (before, only the ones enemies put on it did; war cry, blessing, shield wall, sprint,
# guard, ring guard, undying's invuln and the shrines' boons stayed to the end of the run). The
# time is the one apply_buff gave it (the ability's buff_sec, else the buffs.json row's duration,
# else combat.json rules.buff_default_sec); a run-long row ("duration": "run") stays. A down hero's
# count goes on too. No row puts damage over time on a hero, so none is dealt here. Event
# "root_end" when the web's root runs out (KES-C-131).
static func tick_buffs(s):
    for h in s.heroes:
        if h.combat.get("buffs", []).is_empty():
            continue
        var r := Combat.tick_buffs(s.data, h.combat, s.hz)
        if "root" in r.expired:
            s.emit("root_end", {"hero": str(h.stats.id), "pos": h.p})

# A poison tick (source: a hero) with 自然之力 heals the lowest ally ratio of the tick.
static func dot_tick(s, d: Dictionary, loss: int):
    if str(d.get("buff", "")) != "poison" or loss <= 0:
        return
    var h := hero(s, str(d.get("source", "")))
    if h.is_empty():
        return
    var nf := rule(h, "nature_force")
    if nf.is_empty():
        return
    var w: Array = s.weakest()
    if not w.is_empty():
        heal_hero(s, h, w[0], roundi(loss * float(nf.ratio)), "nature_force")

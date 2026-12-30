extends RefCounted
# KES-C-131 the first four new rank-and-file enemies (C-119 v2 section 2.4, scheme A3). Logic only,
# static helpers on the battle (s: BattleSim / DungeonSim), like HeroSkills. Numbers are the rows'
# own (battle.json units, abilities.json, buffs.json); nothing here changes the four old enemies or
# the ogre (their rows never carry the keys below).
#
# 哥布林萨满 (shaman, slot effect "ward"): when its attack cycle is ready and the nearest hero is in
#   the row's range (its reach, so it keeps that far back behind its pack), every other living
#   rank-and-file enemy within radius gets the row's applies: buffs.json "shield" absorbing
#   row.shield (Combat shields, soaked by hero hits in BattleSim._apply via soak()) and "rage"
#   (damage +20 %). No ally within radius: it tries again 0.5 s later. Its cooldown x the field pace
#   (enemy_cd 1.5: 4.0 s -> every 6 s). Event "mob_ward".
# 炸药哥布林 (bomber, row "at": "self", "self_destruct"): it chases fast (dungeon.json chase_speed)
#   and, within range, lights a red circle of radius on its own feet (windup x the field pace:
#   0.8 -> 1.0 s); when it lands it hurts the heroes in it as any warning, then blows up: every
#   other living enemy within the radius loses the hit's raw value x ally_ratio (shields first) and
#   the bomber itself is gone (a kill). Event "blast" kind "bomber_blast" (also an area hit, so it
#   breaks bone piles).
# 结网蜘蛛 (spider, unit aim like the archer: the dashed aim line from its body to the locked
#   circle): the web row's applies with "to": "target" go on each hero it lands on (buffs.json
#   "root", duration 1.5 s, the hero's tenacity / cc resist apply): the hero does not move (speed
#   0) until it runs out; it still attacks and casts. Heroes' buffs put on by enemies count down
#   here (tick_heroes); the heroes' own buffs keep their rules. Events "hero_rooted", "root_end".
# 骸骨兵 (skeleton, unit "pile" {rise_sec, rises, rise_hp, radius, not_area}): the first rises
#   times it drops to 0 HP it is not killed but becomes a bone pile where it fell (sim.piles; out of
#   sim.mobs, so nothing targets, hits or counts it as alive, but the map is not cleared while a pile
#   lies there); rise_sec later it stands up again with rise_hp of its max HP and fights on. An area
#   hit on the pile (a "blast" event of this tick, or an upgrade's blast / nova / meteor, whose
#   circle reaches within radius of it; not the kinds in not_area, the priest's heal ring) breaks
#   it for good: that is the kill (gold, kill count). A skeleton that has risen rises times dies
#   as any enemy. Events "bone_pile", "bone_rise", "bone_shatter".
const Combat = preload("res://src/battle/combat.gd")

const AREA_FX := ["blast", "nova", "meteor"]

# ---- the slot dispatch: true when the row is one of the kinds here and was taken care of ----

static func cast(s, m: Dictionary, a: Dictionary, _h: Dictionary) -> bool:
    if str(a.get("effect", "")) != "ward":
        return false
    var r := float(a.get("radius", 300.0))
    var allies: Array = []
    for x in s.mobs:
        if x.id != m.id and x.hp > 0 and not s.is_boss(x) and x.p.distance_to(m.p) <= r + 0.001:
            allies.append(x)
    if allies.is_empty():
        m.cd = s.ticks(0.5)
        return true
    m.ab = a
    m.shots += 1
    for x in allies:
        for e in a.get("applies", []):
            if str(e.get("to", "allies")) != "allies":
                continue
            var ctx := {"hz": s.hz, "source": m.id}
            if str(e.buff) == "shield":
                ctx["amount"] = int(a.get("shield", 0))
            Combat.apply_buff(s.data, x.combat, str(e.buff), ctx)
    m.cd = s._unit_cd(m)
    s.kit_counts.wards += 1
    s.emit("mob_ward", {"target": m.id, "unit": m.unit, "pos": m.p, "radius": r, "allies": allies.map(func(x): return x.id),
        "at": allies.map(func(x): return x.p), "shield": int(a.get("shield", 0)), "end_tick": s.tick_count})
    return true

# Where a warned circle of row a goes: on the caster's own feet ("at": "self", the bomber) or on h's.
static func circle_at(m: Dictionary, a: Dictionary, h: Dictionary) -> Vector2:
    return m.p if str(a.get("at", "")) == "self" else h.p

# ---- 炸药哥布林 ----

# After the bomber's warning landed on the heroes: the blast on the other enemies, then it is gone.
static func after_resolve(s, m: Dictionary, a: Dictionary, tell: Dictionary):
    if not bool(a.get("self_destruct", false)):
        return
    var amount := maxi(1, roundi(float(tell.get("raw", tell.get("damage", 0))) * float(a.get("ally_ratio", 1.0))))
    var c: Vector2 = tell.center
    var hit := 0
    for x in s.mobs:
        if x.id == m.id or x.hp <= 0 or x.p.distance_to(c) > float(tell.radius) + 0.001:
            continue
        hurt_mob(s, x, amount, "bomber_blast", "mob:%d" % m.id, c, str(a.get("school", "physical")))
        hit += 1
    m.hp = 0.0
    s.kit_counts.blasts += 1
    s.kit_counts.blast_mob_hits += hit
    s.emit("blast", {"kind": "bomber_blast", "root_id": -1, "source_id": "mob:%d" % m.id, "pos": c, "radius": float(tell.radius),
        "mobs": hit})

# An enemy-made hit on an enemy (the bomber's blast): its damage taken buffs, then its shields.
static func hurt_mob(s, x: Dictionary, amount: int, tag: String, source: String, from: Vector2, school := "physical"):
    var n := maxi(1, roundi(float(amount) * s._taken(x)))
    var absorbed := Combat.absorb(x.combat, n, school)
    x.hp -= n - absorbed
    s.emit("damage", {"root_id": -1, "source_id": source, "target": x.id, "target_id": x.id, "tag": tag, "amount": n,
        "absorbed": absorbed, "impact": x.p, "coef": 1.0, "broke": false, "hp": x.hp, "back": false, "school": school, "from": from})

# BattleSim._apply: what the enemy's shields (the shaman's) soak of a hero hit of amount.
static func soak(m: Dictionary, amount: int, hit: Dictionary) -> int:
    if m.combat.buffs.is_empty():
        return 0
    var sch := "physical"
    if hit.has("on") and hit.on is Dictionary and hit.on.has("school"):
        sch = str(hit.on.school)
    return Combat.absorb(m.combat, amount, sch)

# ---- 结网蜘蛛 ----

# An enemy attack landed on hero h: the row's applies "to": "target" (the web's root) go on it.
static func on_hero_hit(s, h: Dictionary, m: Dictionary, tell: Dictionary):
    if h.down or not tell.has("ability") or Combat.has_effect(h.combat, "invuln"):
        return
    var a: Dictionary = s.ab(str(tell.ability))
    for e in a.get("applies", []):
        if str(e.get("to", "target")) != "target":
            continue
        var ctx := {"hz": s.hz, "source": "mob:%d" % m.id}
        if e.has("duration"):
            ctx["duration"] = float(e.duration)
        var r := Combat.apply_buff(s.data, h.combat, str(e.buff), ctx)
        if not r.ok:
            continue
        r.buff["foe"] = true
        if str(e.buff) == "root":
            s.kit_counts.roots += 1
            s.emit("hero_rooted", {"hero": str(h.stats.id), "target": m.id, "unit": m.unit, "pos": h.p,
                "end_tick": s.tick_count + int(r.buff.left)})

# The heroes' buffs from enemies count down (one tick); the run-out ones come off.
static func tick_heroes(s):
    for h in s.heroes:
        var bs: Array = h.combat.get("buffs", [])
        if bs.is_empty():
            continue
        for b in bs.duplicate():
            if not b.get("foe", false) or int(b.left) == Combat.NO_TICK:
                continue
            b.left -= 1
            if int(b.left) <= 0:
                bs.erase(b)
                if str(b.id) == "root":
                    s.emit("root_end", {"hero": str(h.stats.id), "pos": h.p})

static func rooted(h: Dictionary) -> bool:
    return not h.combat.get("buffs", []).is_empty() and Combat.has_effect(h.combat, "root")

# Ticks of root left on hero h (0: free), for the view.
static func root_left(h: Dictionary) -> int:
    return Combat.effect_left(h.combat, "root") if rooted(h) else 0

# ---- 骸骨兵 ----

# Start of BattleSim._cleanup: fallen skeletons become piles; piles an area hit of this tick reaches
# go back as dead (the cleanup loop then books the kill); piles whose time is up stand again.
static func cleanup(s):
    for i in range(s.mobs.size() - 1, -1, -1):
        var m: Dictionary = s.mobs[i]
        if m.hp > 0 or bool(m.get("final", false)):
            continue
        var pc: Dictionary = s.unit(m).get("pile", {})
        if pc.is_empty() or int(m.get("rises", 0)) >= int(pc.get("rises", 1)):
            continue
        s.mobs.remove_at(i)
        for h in s.heroes:
            if h.target == m.id:
                s._drop_target(h, "dead")
        s.cancel_basic(m)
        m.tell = null
        m.charge = null
        m.hp = 0.0
        var pile := {"mob": m, "id": m.id, "unit": m.unit, "p": m.p, "start_tick": s.tick_count,
            "rise_tick": s.tick_count + s.ticks(float(pc.get("rise_sec", 5.0))), "radius": float(pc.get("radius", 24.0))}
        s.piles.append(pile)
        s.kit_counts.piles += 1
        s.emit("bone_pile", {"target": m.id, "unit": m.unit, "pos": m.p, "rise_tick": pile.rise_tick})
    if s.piles.is_empty():
        return
    var areas := areas_now(s)
    for pile in s.piles.duplicate():
        var not_area: Array = s.unit(pile.mob).get("pile", {}).get("not_area", [])
        var broke := false
        for ar in areas:
            if not_area.has(str(ar.kind)):
                continue
            if (pile.p as Vector2).distance_to(ar.pos) <= float(ar.radius) + float(pile.radius) + 0.001:
                broke = true
                break
        var m: Dictionary = pile.mob
        if broke:
            s.piles.erase(pile)
            m.final = true
            m.hp = 0.0
            s.mobs.append(m)
            s.kit_counts.shatters += 1
            s.emit("bone_shatter", {"target": m.id, "unit": m.unit, "pos": pile.p})
        elif s.tick_count >= int(pile.rise_tick):
            s.piles.erase(pile)
            var pc: Dictionary = s.unit(m).get("pile", {})
            m.rises = int(m.get("rises", 0)) + 1
            m.hp = maxf(1.0, float(m.max_hp) * float(pc.get("rise_hp", 1.0)))
            m.combat.buffs = []
            m.cd = s.ticks(0.5)
            m.bcd = 0
            m.stun = 0
            m.frozen = 0
            if m.has("ai"):
                m.ai = "chase"
                m.seen_hp = m.hp
                m.stroll = null
            s.mobs.append(m)
            s.kit_counts.rises += 1
            s.emit("bone_rise", {"target": m.id, "unit": m.unit, "pos": m.p, "hp": m.hp})

# Area hits of this tick: {kind, pos, radius} of the "blast" events and the upgrades' area effects.
static func areas_now(s) -> Array:
    var out: Array = []
    for i in range(s.events.size() - 1, -1, -1):
        var e: Dictionary = s.events[i]
        if int(e.tick) != s.tick_count:
            break
        if not e.has("pos") or not e.has("radius"):
            continue
        if str(e.type) == "blast":
            out.append({"kind": str(e.get("kind", "")), "pos": e.pos, "radius": float(e.radius)})
        elif str(e.type) == "up_fx" and AREA_FX.has(str(e.get("fx", ""))):
            out.append({"kind": "up_" + str(e.fx), "pos": e.pos, "radius": float(e.radius)})
    return out

# Share of a pile's wait gone by (0 when it fell, 1 when it stands), for the view.
static func pile_progress(s, pile: Dictionary) -> float:
    return clampf(float(s.tick_count - int(pile.start_tick)) / maxf(1.0, float(int(pile.rise_tick) - int(pile.start_tick))), 0.0, 1.0)

# The view's look-ups: hero h's enemy-made buff id ({} without), an enemy's buff id ({} without).
static func foe_buff(h: Dictionary, id: String) -> Dictionary:
    return Combat.buff(h.combat, id)

static func mob_buff(m: Dictionary, id: String) -> Dictionary:
    return Combat.buff(m.combat, id)

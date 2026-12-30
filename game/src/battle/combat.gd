extends RefCounted
# KES-C-97 general skill and buff system (design KES-C-93 v3.1, the owner's plan A "cooldown
# first" from Q-144; damage formula as the owner wrote it in C-93#41). Shared by heroes, mobs
# and bosses. Logic only on plain Dictionaries, no Node access; every number comes from
# game/data: combat.json (stat table, damage schools, settlement rules, mana plans, auto-cast
# timing), abilities.json (the skill table) and buffs.json (the buff table). BattleSim keeps
# its own state machines (warnings, charges, the rivet trial, the boss rotation) and asks this
# module for the ability fields, the damage of a hit and the buffs on a unit.
#
# Units: anything with "stats" (stats(): the combat.json defaults of its side, "hero", "mob" or
# "boss", with its own values on top) and "buffs" (an Array of buff instances, apply_buff()).
# A unit with "boss" true (or side "boss") is a boss for the control rules.
#
# Ability (ability()): the skill table row with level milestones and per-level steps folded in
# and the caller's overrides (a boss phase) on top; "level" and "lm" (level multiplier:
# 1 + growth x (level - 1), growth 15 % unless the row says otherwise) are added.
#
# One hit (design section 6), left to right, nothing rounded before the last step:
#   1 raw     = base x lm x scale + power (physical: atk; frost / fire / arcane / nature: spell +
#               that school's spell power; heal and shields: spell + spell_heal). scale is the
#               stage's hit multiplier for mobs and bosses (KES-C-39), 1 for heroes. hits > 1 or a
#               channel splits base and power evenly; each part rolls its own crit.
#   2 bonus   x (1 + sum of dmg_bonus) (heal and shields: heal_bonus), the sum floored at -90 %
#   3 crit    x crit_mult (1.5, talents up to 2.0) when the crit roll hits; mobs, bosses, damage
#             over time and shields never crit
#   --- outgoing() stops here: this is the number burn and poison take their share of ---
#   4 resist  R >= 0: x (1 - min(75 %, R / (R + 100))); R < 0: x (1 + min(50 %, -R / 100)); heal skips
#   5 taken   x (1 + sum of dmg_taken), the sum floored at -90 % (heal: x heal_taken)
#   6 round   half away from zero, at least 1 (heal at least 0), then shields absorb before HP
#
# Buffs (design section 4): stacking refresh (time back to full, effect as it was), refresh_higher
# (burn: a stronger new value replaces the old, the time refreshes either way), stack (one more
# stack up to max_stacks and the time refreshes; effects x stacks), independent (each one on its
# own) and strongest (only the strongest of the same name counts). Bosses: control (stun, root,
# slow) is cut by their cc_resist (50 %: stun and root last half as long, a slow is half as
# strong), they are immune to knockback and taunt, and a stun that has run its course leaves
# them 6 s of tenacity (no stun or root takes). boss_rule "none" (the rivet trial's down) skips
# all three; "immune" refuses the buff on a boss. Damage over time snapshots its value when put
# on, ticks every tick seconds (the last tick on the expiry tick), never crits and goes through
# steps 4 to 6 on its own.
#
# Casters (design sections 7, 8): mana, regen every tick_sec, the warrior's mana on a normal hit,
# cooldowns and the priority auto-cast: every think_sec, unless stunned, winding up or within
# gap_sec of the last cast, the first slot whose cooldown is ready, whose cost leaves at least
# its reserve and whose target and cast_if the caller accepts is cast.

const NO_TICK := -1

static func ticks(sec: float, hz: int) -> int:
    return maxi(1, roundi(sec * hz))

# ---- data ----

# "id" or {"id", "level"} (units and kits refer to abilities either way).
static func ref_id(ref) -> String:
    return str(ref.get("id", "")) if ref is Dictionary else str(ref)

static func ref_level(ref) -> int:
    return int(ref.get("level", 1)) if ref is Dictionary else 1

static func has_ability(data: Dictionary, id: String) -> bool:
    return data.get("abilities", {}).get("abilities", {}).has(id)

# The skill table row of id at level, milestones (keys "3", "5": field overrides from that level
# on) and per_level steps (field + step x (level - 1)) folded in, then over on top.
static func ability(data: Dictionary, id: String, level := 1, over := {}) -> Dictionary:
    var row: Dictionary = data.abilities.abilities.get(id, {})
    assert(not row.is_empty(), "unknown ability " + id)
    var ab := row.duplicate(true)
    ab.erase("milestones")
    ab.erase("per_level")
    var ms: Dictionary = row.get("milestones", {})
    var keys: Array = ms.keys()
    keys.sort_custom(func(a, b): return int(a) < int(b))
    for k in keys:
        if int(k) <= level:
            ab.merge(ms[k], true)
    for f in row.get("per_level", {}):
        ab[f] = float(ab.get(f, 0.0)) + float(row.per_level[f]) * (level - 1)
    ab.merge(over, true)
    ab["id"] = id
    ab["level"] = level
    ab["lm"] = level_mult(data, ab)
    return ab

static func level_mult(data: Dictionary, ab: Dictionary) -> float:
    var growth := float(ab.get("growth", data.combat.rules.growth))
    return 1.0 + growth * (int(ab.get("level", 1)) - 1)

static func school(data: Dictionary, id: String) -> Dictionary:
    return data.combat.schools.get(id, {})

# The full stat table of a unit of side ("hero", "mob", "boss"): the defaults, the side's own,
# then over.
static func stats(data: Dictionary, side: String, over := {}) -> Dictionary:
    var d: Dictionary = data.combat.stats.defaults
    var s: Dictionary = d.all.duplicate()
    s.merge(d.get(side, {}), true)
    s.merge(over, true)
    return s

static func is_boss(u: Dictionary) -> bool:
    return bool(u.get("boss", false)) or str(u.get("side", "")) == "boss"

# A stat with the unit's buffs: base x (1 + sum of pct) + sum of add (each x stacks), at least the
# highest floor of the buffs that change it, inside the stat's range. The three percentage sums
# (dmg_bonus, heal_bonus, dmg_taken) are left unclamped here; the formula floors them.
static func stat(data: Dictionary, u: Dictionary, key: String) -> float:
    var base := float(u.get("stats", {}).get(key, data.combat.stats.defaults.all.get(key, 0.0)))
    var add := 0.0
    var pct := 0.0
    var floor_v := -INF
    for b in u.get("buffs", []):
        for e in b.def.effects:
            if str(e.type) != "stat" or str(e.stat) != key:
                continue
            # KES-C-101: a buff put on with its own strength (ctx over {stat: add}, e.g. war cry by level).
            add += float(b.get("over", {}).get(key, e.get("add", 0.0))) * int(b.stacks)
            pct += float(e.get("pct", 0.0)) * int(b.stacks)
            if e.has("floor"):
                floor_v = maxf(floor_v, float(e.floor) + float(e.get("floor_per_level", 0.0)) * (int(b.level) - 1))
    var v := base * (1.0 + pct) + add if pct != 0.0 else base + add
    if floor_v > -INF:
        v = maxf(v, floor_v)
    if key in ["dmg_bonus", "heal_bonus", "dmg_taken"]:
        return v
    var r: Array = data.combat.stats.ranges.get(key, [])
    return clampf(v, float(r[0]), float(r[1])) if r.size() == 2 else v

# ---- damage ----

# Step 1's added power for school: the stats the school names (combat.json schools.power).
static func power(data: Dictionary, school_id: String, u: Dictionary) -> float:
    var n := 0.0
    for k in school(data, school_id).get("power", []):
        n += stat(data, u, str(k))
    return n

static func _bonus_factor(data: Dictionary, u: Dictionary, key: String) -> float:
    return 1.0 + maxf(float(data.combat.rules.bonus_floor), stat(data, u, key))

# Target side step 5 for damage: 1 + the summed dmg_taken, never below 1 - 90 %.
static func taken_factor(data: Dictionary, u: Dictionary) -> float:
    return 1.0 + maxf(float(data.combat.rules.taken_floor), stat(data, u, "dmg_taken"))

static func resist_factor(data: Dictionary, r: float) -> float:
    var rr: Dictionary = data.combat.rules.resist
    if r >= 0.0:
        return 1.0 - minf(float(rr.cap), r / (r + float(rr.k)))
    return 1.0 + minf(float(rr.neg_cap), -r * float(rr.neg_per))

# Number of parts one cast splits into on one target: hits, or the channel's settlements.
static func parts(data: Dictionary, ab: Dictionary) -> int:
    var ch := float(ab.get("channel", 0.0))
    if ch > 0.0:
        return maxi(1, roundi(ch / float(data.combat.rules.channel_tick)))
    return maxi(1, int(ab.get("hits", 1)))

# Steps 1 to 3 of one cast on one target: [{value, crit}] one per part. caster: a unit (stats,
# buffs). opts: scale (the base's stage multiplier), rng (RandomNumberGenerator for crits; none:
# no crit), crit (true / false forces the roll), parent (the triggering hit's value, for rows with
# base_from "parent": value = parent x ratio, no power or bonus again).
static func outgoing(data: Dictionary, ab: Dictionary, caster: Dictionary, opts := {}) -> Array:
    var sch := str(ab.get("school", "physical"))
    var heal := sch == "heal" or str(ab.get("effect", "damage")) in ["heal", "shield"]
    if str(ab.get("base_from", "")) == "parent":
        return [{"value": float(opts.get("parent", 0.0)) * float(ab.get("ratio", 1.0)), "crit": false}]
    var n := parts(data, ab)
    var raw := float(ab.get("base", 0.0)) * float(ab.get("lm", 1.0)) * float(opts.get("scale", 1.0))
    var pw := power(data, sch, caster)
    if heal:
        pw = power(data, "heal", caster)
    raw += pw
    if n > 1:
        raw /= n
    var v := raw * _bonus_factor(data, caster, "heal_bonus" if heal else "dmg_bonus")
    var out: Array = []
    var can := bool(ab.get("can_crit", false)) and not (str(ab.get("effect", "")) == "shield" and not bool(data.combat.rules.shield_crit))
    var cm := clampf(stat(data, caster, "crit_mult"), float(data.combat.rules.crit_mult), float(data.combat.rules.crit_mult_max))
    var cr := stat(data, caster, "crit")
    if heal:
        # KES-C-101: heal-only crit chance and multiplier (priest 神恩, 回响), on top of the shared ones.
        cr += stat(data, caster, "heal_crit")
        cm = minf(float(data.combat.rules.crit_mult_max), cm + stat(data, caster, "heal_crit_mult"))
    for k in range(n):
        var crit := false
        if can:
            if opts.has("crit"):
                crit = bool(opts.crit)
            elif opts.has("rng"):
                crit = (opts.rng as RandomNumberGenerator).randf() < cr
        out.append({"value": v * cm if crit else v, "crit": crit})
    return out

# Steps 4 to 6 on target: {total (after rounding, before shields), absorbed, loss (HP lost),
# heal (HP gained, heals only)}. Shield buffs on the target soak damage (only their schools when
# they name some), the soonest to run out first; opts.shields false leaves them alone. Damage over
# time ticks come through here the same way.
static func incoming(data: Dictionary, value: float, school_id: String, target: Dictionary, opts := {}) -> Dictionary:
    if school_id == "heal":
        var h := maxi(0, roundi(value * stat(data, target, "heal_taken")))
        return {"total": h, "absorbed": 0, "loss": 0, "heal": h}
    var x := value
    var res := str(school(data, school_id).get("resist", ""))
    if res != "":
        x *= resist_factor(data, stat(data, target, res))
    x *= taken_factor(data, target)
    var total := maxi(int(data.combat.rules.min_damage), roundi(x))
    var absorbed := 0
    if opts.get("shields", true):
        absorbed = _soak(target, total, school_id)
    return {"total": total, "absorbed": absorbed, "loss": total - absorbed, "heal": 0}

# KES-C-131: what target's shield buffs soak of amount (used up shields come off); the hit itself
# is worked out elsewhere (an enemy hit by a hero or by the bomber's blast).
static func absorb(target: Dictionary, amount: int, school_id: String) -> int:
    return _soak(target, amount, school_id)

static func _soak(target: Dictionary, amount: int, school_id: String) -> int:
    var left := amount
    var shields: Array = []
    for b in target.get("buffs", []):
        if b.has("absorb") and int(b.absorb) > 0 and (b.only.is_empty() or b.only.has(school_id)):
            shields.append(b)
    if shields.is_empty():
        return 0
    shields.sort_custom(func(a, b): return _left_or_inf(a) < _left_or_inf(b))
    for b in shields:
        var take := mini(left, int(b.absorb))
        b.absorb -= take
        left -= take
        if left == 0:
            break
    for b in shields:
        if int(b.absorb) <= 0:
            target.buffs.erase(b)     # a used-up shield is gone
    return amount - left

static func _left_or_inf(b: Dictionary) -> float:
    return INF if int(b.left) == NO_TICK else float(b.left)

# The whole hit at once (tests and tools): outgoing then incoming for each part, summed.
static func hit(data: Dictionary, ab: Dictionary, caster: Dictionary, target: Dictionary, opts := {}) -> Dictionary:
    var out := {"total": 0, "absorbed": 0, "loss": 0, "heal": 0, "parts": []}
    for p in outgoing(data, ab, caster, opts):
        var r := incoming(data, float(p.value), str(ab.get("school", "physical")), target, opts)
        for k in ["total", "absorbed", "loss", "heal"]:
            out[k] += int(r[k])
        out.parts.append({"value": p.value, "crit": p.crit, "total": r.total})
    return out

# The buffs one landed part of a hit puts on target: its school's own (chill, burn, poison; on
# every target it hits, never from damage over time; school_buff false turns it off, and
# school_buff_ratio sets the share a burn or poison takes) and the row's applies {buff, chance
# (0-1, 1 when left out; rng rolls it), to: target}. value: the part's step 3 number. ctx goes on
# to apply_buff (hz, rng). Returns [{buff, ok, reason}].
static func after_hit(data: Dictionary, ab: Dictionary, target: Dictionary, value: float, ctx := {}) -> Array:
    var out: Array = []
    var own := str(school(data, str(ab.get("school", "physical"))).get("buff", ""))
    if own != "" and bool(ab.get("school_buff", true)) and not bool(ctx.get("dot", false)):
        var c := {"value": value, "level": int(ab.get("level", 1)), "source": ctx.get("source", null), "hz": int(ctx.get("hz", 60))}
        if ab.has("school_buff_ratio"):
            c["ratio"] = float(ab.school_buff_ratio)
        var r := apply_buff(data, target, own, c)
        out.append({"buff": own, "ok": r.ok, "reason": r.get("reason", "")})
    for x in ab.get("applies", []):
        if str(x.get("to", "target")) != "target":
            continue
        var chance := float(x.get("chance", 1.0))
        if chance < 1.0 and ctx.has("rng") and (ctx.rng as RandomNumberGenerator).randf() >= chance:
            continue
        var c2 := {"value": value, "level": int(ab.get("level", 1)), "source": ctx.get("source", null), "hz": int(ctx.get("hz", 60))}
        for k in ["duration", "ratio", "amount", "only"]:
            if x.has(k):
                c2[k] = x[k]
        var r2 := apply_buff(data, target, str(x.buff), c2)
        out.append({"buff": str(x.buff), "ok": r2.ok, "reason": r2.get("reason", "")})
    return out

# What a warning shows before it lands on anyone: the hit rounded, at least 1.
static func preview(data: Dictionary, value: float) -> int:
    return maxi(int(data.combat.rules.min_damage), roundi(value))

# ---- buffs ----

static func buff_def(data: Dictionary, id: String) -> Dictionary:
    var d: Dictionary = data.get("buffs", {}).get("buffs", {}).get(id, {})
    assert(not d.is_empty(), "unknown buff " + id)
    return d

static func _effect(def: Dictionary, type: String) -> Dictionary:
    for e in def.effects:
        if str(e.type) == type:
            return e
    return {}

static func _control(def: Dictionary) -> Array:
    var out: Array = []
    for e in def.effects:
        if str(e.type) in ["stun", "root", "slow"]:
            out.append(str(e.type))
    return out

# How the boss rules treat def: "cc" (control, cut by cc_resist), "immune" or "none".
static func boss_rule(def: Dictionary) -> String:
    if def.has("boss_rule"):
        return str(def.boss_rule)
    return "cc" if not _control(def).is_empty() else "none"

# Puts buff id on target. ctx: hz (ticks a second, 60), level (the source ability's), source,
# value (damage over time: the triggering hit's step 3 number), ratio (overrides the dot share),
# duration (overrides the table's; a row without one: combat.json rules.buff_default_sec, KES-C-136), amount (a shield's absorb; else ability: the shield is worked
# out like a heal from ability and caster), only (schools a shield blocks), stacking and
# max_stacks (override the table's for this source).
# Returns {ok, reason ("immune", "tenacity", "weaker"), buff}.
static func apply_buff(data: Dictionary, target: Dictionary, id: String, ctx := {}) -> Dictionary:
    var def := buff_def(data, id)
    var hz := int(ctx.get("hz", 60))
    var boss := is_boss(target)
    var rule := boss_rule(def)
    var ctl := _control(def)
    if boss and rule == "immune":
        return {"ok": false, "reason": "immune"}
    if boss and str(def.get("boss_rule", "")) != "none":
        for e in def.effects:
            if str(e.type) in data.combat.rules.boss.immune:
                return {"ok": false, "reason": "immune"}
    if rule != "none" and (ctl.has("stun") or ctl.has("root")):
        for b in target.get("buffs", []):
            var ci := _effect(b.def, "cc_immune")
            if not ci.is_empty() and ci.get("kinds", []).any(func(k): return ctl.has(k)):
                return {"ok": false, "reason": "tenacity"}
    var dur = ctx.get("duration", def.get("duration", data.get("combat", {}).get("rules", {}).get("buff_default_sec", 6.0)))
    var left := NO_TICK
    var cc := stat(data, target, "cc_resist") if rule == "cc" else 0.0
    if str(dur) != "run":
        var sec := float(dur)
        if ctl.has("stun") or ctl.has("root"):
            sec *= 1.0 - cc
        left = ticks(sec, hz)
    var inst := {"id": id, "def": def, "level": int(ctx.get("level", 1)), "stacks": 1, "left": left, "full": left,
        "source": ctx.get("source", null), "slow_mult": 1.0 - cc if ctl.has("slow") else 1.0}
    if ctx.has("over"):
        inst["over"] = ctx.over      # KES-C-101: this instance's own effect values {stat or "move": add}
    var dot := _effect(def, "dot")
    if not dot.is_empty():
        var tk := ticks(float(def.get("tick", 1.0)), hz)
        var n := maxi(1, roundi(float(left) / tk)) if left != NO_TICK else 1
        var share := float(ctx.get("ratio", dot.get("ratio", 0.0)))
        inst.merge({"tick": tk, "tick_left": tk, "value": float(ctx.get("value", 0.0)),
            "per_tick": float(ctx.get("value", 0.0)) * share / n, "school": str(def.get("school", ctx.get("school", "physical")))})
    if not _effect(def, "shield").is_empty():
        var amount := int(ctx.get("amount", -1))
        if amount < 0 and ctx.has("ability"):
            amount = roundi(float(outgoing(data, ctx.ability, ctx.get("caster", {}), {"crit": false})[0].value))
        inst["absorb"] = maxi(0, amount)
        inst["only"] = ctx.get("only", [])
    if not target.has("buffs"):
        target["buffs"] = []
    var old: Dictionary = buff(target, id)
    var stacking := str(ctx.get("stacking", def.get("stacking", "refresh")))     # KES-C-99: 余烬之心 stacks burn
    if old.is_empty() or stacking == "independent":
        target.buffs.append(inst)
        return {"ok": true, "buff": inst}
    match stacking:
        "refresh":
            old.left = inst.left
            old.full = inst.full
            if inst.has("absorb"):
                old.absorb = inst.absorb
        "refresh_higher":
            old.left = inst.left
            old.full = inst.full
            if float(inst.get("per_tick", 0.0)) > float(old.get("per_tick", 0.0)):
                old.value = inst.value
                old.per_tick = inst.per_tick
        "stack":
            # KES-C-101: ctx max_stacks raises the cap for this source (荆棘·疫病 5 -> 8).
            old.stacks = mini(int(old.stacks) + 1, int(ctx.get("max_stacks", def.get("max_stacks", 1))))
            old.left = inst.left
            old.full = inst.full
            if inst.has("per_tick"):
                old.value = inst.value
                old.per_tick = inst.per_tick
        "strongest":
            if _strength(inst) > _strength(old):
                target.buffs.erase(old)
                target.buffs.append(inst)
                return {"ok": true, "buff": inst}
            if _strength(inst) < _strength(old):
                return {"ok": false, "reason": "weaker", "buff": old}
            old.left = inst.left
            old.full = inst.full
    return {"ok": true, "buff": old}

# strongest stacking: the level decides (the same buff grows with its source's level).
static func _strength(b: Dictionary) -> float:
    return float(b.level)

static func buff(u: Dictionary, id: String) -> Dictionary:
    for b in u.get("buffs", []):
        if str(b.id) == id:
            return b
    return {}

static func stacks(u: Dictionary, id: String) -> int:
    var b := buff(u, id)
    return int(b.stacks) if not b.is_empty() else 0

static func remove_buff(u: Dictionary, id: String) -> bool:
    var b := buff(u, id)
    if b.is_empty():
        return false
    u.buffs.erase(b)
    return true

static func has_effect(u: Dictionary, type: String) -> bool:
    for b in u.get("buffs", []):
        if not _effect(b.def, type).is_empty():
            return true
    return false

# Ticks left of the longest buff on u with an effect of type (0: none; run-long: -1).
static func effect_left(u: Dictionary, type: String) -> int:
    var best := 0
    for b in u.get("buffs", []):
        if _effect(b.def, type).is_empty():
            continue
        if int(b.left) == NO_TICK:
            return NO_TICK
        best = maxi(best, int(b.left))
    return best

# Movement speed factor of u's slows: 1 + the summed slows (a boss's halved), at least 0.1.
static func move_factor(u: Dictionary) -> float:
    var f := 1.0
    for b in u.get("buffs", []):
        var e := _effect(b.def, "slow")
        if not e.is_empty():
            f += float(b.get("over", {}).get("move", e.get("move", 0.0))) * float(b.slow_mult) * int(b.stacks)
    return maxf(0.1, f)

# One tick of u's buffs: damage over time due this tick and buffs run out. Returns {dots:
# [{buff, school, value, source}], expired: [ids]}. A boss's control stun that runs out leaves
# it tenacity (combat.json rules.boss.tenacity) when the stun's boss_rule is "cc".
static func tick_buffs(data: Dictionary, u: Dictionary, hz := 60) -> Dictionary:
    var out := {"dots": [], "expired": []}
    for b in u.get("buffs", []).duplicate():
        if b.has("per_tick"):
            b.tick_left -= 1
            if int(b.tick_left) <= 0:
                b.tick_left = b.tick
                out.dots.append({"buff": b.id, "school": b.school, "value": float(b.per_tick) * int(b.stacks), "source": b.source})
        if int(b.left) == NO_TICK:
            continue
        b.left -= 1
        if int(b.left) <= 0:
            u.buffs.erase(b)
            out.expired.append(b.id)
            if is_boss(u) and boss_rule(b.def) == "cc" and _control(b.def).has("stun"):
                apply_buff(data, u, str(data.combat.rules.boss.tenacity), {"hz": hz})
    return out

# A knockback, pull or charge from the ability's displace {dir: push / pull / charge, dist}:
# {immune, offset (Vector2 to move the target by), ticks (spread over knockback_sec)}. Bosses
# are immune to being pushed or pulled (rules.boss.immune "knockback"); a charge moves the caster.
static func displace(data: Dictionary, ab: Dictionary, from: Vector2, target: Dictionary, at: Vector2, hz := 60) -> Dictionary:
    var dp: Dictionary = ab.get("displace", {})
    var dir := str(dp.get("dir", "push"))
    if dir in ["push", "pull"] and is_boss(target) and "knockback" in data.combat.rules.boss.immune:
        return {"immune": true, "offset": Vector2.ZERO, "ticks": 0}
    var v := at - from
    var u := v.normalized() if v.length_squared() > 0.000001 else Vector2.DOWN
    var dist := float(dp.get("dist", 0.0))
    if dir == "pull":
        dist = minf(dist, v.length())
        u = -u
    return {"immune": false, "offset": u * dist, "ticks": ticks(float(data.combat.rules.knockback_sec), hz)}

# ---- casters: mana, cooldowns, priority auto-cast ----

# A caster of side with stat table st and slots (ability refs, priority order) under the active
# mana plan; role "warrior" regenerates less and gains mana on normal hits.
static func caster(data: Dictionary, st: Dictionary, slots: Array, role := "caster", side := "hero", hz := 60) -> Dictionary:
    var plan: Dictionary = mana_plan(data)
    var ai: Dictionary = data.combat.ai.get(side, data.combat.ai.hero)
    var top := float(st.get("mana_max", 0.0))
    var regen := float(st.get("mana_regen", 0.0))
    var hit := float(st.get("mana_on_hit", 0.0))
    if top > 0.0:
        regen += float(plan.regen.get(role, 0.0))
        hit += float(plan.on_hit.get(role, 0.0))
    var rows: Array = []
    for r in slots:
        rows.append(ability(data, ref_id(r), ref_level(r)))
    var tick_sec := float(plan.get("tick_sec", 0.25))
    return {"stats": st, "buffs": [], "role": role, "mana_max": top, "mana": top * float(plan.start.get(role, 1.0)),
        "regen": regen - float(st.get("mana_regen", 0.0)), "on_hit": hit, "slots": rows, "ready": {}, "last": -(1 << 30), "busy_until": 0,
        "think": maxi(1, roundi(float(ai.think_sec) * hz)) if float(ai.think_sec) > 0.0 else 1,
        "gap": roundi(float(ai.gap_sec) * hz), "regen_step": ticks(tick_sec, hz), "next_regen": 0, "next_think": 0, "hz": hz,
        "mana_low": top * float(plan.start.get(role, 1.0))}

static func mana_plan(data: Dictionary) -> Dictionary:
    var m: Dictionary = data.combat.mana
    return m.plans[str(m.plan)]

# One tick of a caster at tick now. ok(ability) -> bool: the caller's "a fit target in range and
# cast_if holds". alive false: no regen and no cast (a downed hero keeps its mana). Returns the
# cast {ability, tick} or {}.
static func think(data: Dictionary, c: Dictionary, now: int, ok: Callable, alive := true) -> Dictionary:
    if not alive:
        c.next_regen = now + int(c.regen_step)
        return {}
    if now >= int(c.next_regen):
        # c.regen is the plan's share; the caster's own mana_regen (gear, talents, buffs) comes from its stats.
        var rg := float(c.regen) + stat(data, c, "mana_regen")
        if now > 0 and rg > 0.0:
            c.mana = minf(float(c.mana_max), float(c.mana) + rg * float(c.regen_step) / int(c.hz))
        c.next_regen = now + int(c.regen_step)
    if now < int(c.next_think):
        return {}
    c.next_think = now + int(c.think)
    if has_effect(c, "stun") or now < int(c.busy_until) or now - int(c.last) < int(c.gap):
        return {}
    for ab in c.slots:
        if bool(ab.get("passive_slot", false)):
            continue
        if now < int(c.ready.get(ab.id, 0)):
            continue
        var cost := float(ab.get("mana_cost", 0.0)) * float(c.get("cost_mult", 1.0))
        if float(c.mana) - cost < float(ab.get("mana_reserve", 0.0)) - 0.000001:
            continue
        if not ok.call(ab):
            continue
        c.mana = float(c.mana) - cost
        c.mana_low = minf(float(c.mana_low), float(c.mana))
        c.ready[ab.id] = now + roundi(float(ab.get("cooldown", 0.0)) * stat(data, c, "cd_mult") * float(c.get("cd_scale", 1.0)) * int(c.hz))
        c.last = now
        c.busy_until = now + roundi(float(ab.get("windup", 0.0)) * int(c.hz))
        return {"ability": ab, "tick": now}
    return {}

# The warrior's (and any on_hit gear's) mana for a normal attack that hit.
static func on_basic_hit(c: Dictionary):
    c.mana = minf(float(c.mana_max), float(c.mana) + float(c.on_hit))

# cast_if {nth: {first, every}}: the n-th cast of the unit (from 1) qualifies when n >= first and
# (n - first) % every == 0 (the archer's volley every third shot, the ogre's rivet trial).
static func nth_ok(ab: Dictionary, n: int) -> bool:
    var nth: Dictionary = ab.get("cast_if", {}).get("nth", {})
    if nth.is_empty():
        return true
    var first := int(nth.get("first", nth.get("every", 1)))
    return n >= first and (n - first) % int(nth.every) == 0

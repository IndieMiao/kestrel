extends RefCounted
# KES-C-32 in-run upgrades for BattleSim field stages. Logic only, no Node access; every
# function takes the sim (s) and keeps its state in s.up, so the sim stays one plain,
# deterministic object (same seed, same input, same picks -> same run).
#
# Kills give run XP (upgrades.json xp.units); reaching the next level pauses the battle
# (KES-C-68: never before xp.first_sec of battle time; XP from that wait banks up to
# xp.first_bank levels, so the first offer opens at first_sec at the earliest)
# (s.levelup_pending()) and offers offer.count different upgrades, rolled on their own
# random stream (run seed, stage, level), weighted by weight x owned_weight once owned x
# evolve_weight when the pick would evolve it. pick() applies one; further level-ups
# queued on the same tick open one after the other. Each upgrade has max_level levels:
# the lower ones stack, the last is its evolved form (own name, stronger values, sometimes
# an extra effect). Maxed upgrades leave the pool; the fallback card (heal) fills the offer
# when fewer than offer.count can still level.
#
# Effects (all numbers from upgrades.json, one lv entry per level, full values):
#   stats    wide (circle radius; evolved also hero speed), haste (normal attack
#            interval), edge (normal damage; evolved ignores shield fronts), crit (every
#            n-th normal hit), vigor (each hero's max HP +pct; evolved refills and raises the
#            downed), swift (rally and hero speed), horn (KES-C-101: every hero's skill cooldowns;
#            was the lead skill's)
#   on hit   ricochet, pierce, blast (normal hits only; their extra hits are "proc" hits
#            that never proc again), frost (every n-th normal hit freezes its target:
#            no movement, no attacks, its telegraph is cancelled; evolved also takes more)
#   timed    chain, nova, meteor (red-free orange marker, lands after fall seconds),
#            orbit blades, spirit hawks, pulse shields (one per living hero), regen (each
#            living hero)
#   on kill  leech (heals the hero that landed the kill, else the weakest; evolved shield),
#            burn (fire patch), blast evolved (kill blast)
#   on hurt  thorns (per hero hit: the attacker takes damage; evolved freezes it)
# The fallback card heals every living hero pct of its max and raises the downed (KES-C-59).
# Extra hits go through BattleSim._apply with kind "upgrade" (scaled like skills) or
# "proc" (already scaled: derived from the dealt amount), source "up:<id>", tag "up_<id>".
# They never trigger assists.

static func enabled(s) -> bool:
    return bool(s.up.get("on", false))

static func cfg(s) -> Dictionary:
    return s.data.get("upgrades", {})

static func defs(s) -> Dictionary:
    return s.up.get("defs", {})

static func max_level(s) -> int:
    return int(cfg(s).get("max_level", 4))

# Called from BattleSim.reset(); on: field stage with upgrades.json and options.upgrades
# not false.
static func reset(s, on: bool):
    var d := {}
    for u in cfg(s).get("upgrades", []):
        d[str(u.id)] = u
    s.up = {"on": on and not d.is_empty(), "defs": d, "xp": 0, "level": 1, "stacks": {}, "offer": [],
        "queue": 0, "picks": [], "normal_n": 0, "frost_n": 0, "timers": {}, "blade_hit": {}, "spirits": [],
        "burns": [], "meteors": [], "thorns": [], "kill_blasts": [], "regen_acc": 0.0,
        "base_radius": float(s.cfg.radius), "base_anchor": float(s.cfg.anchor_speed), "dealt": {}}
    for h in s.heroes:
        h["base_speed"] = float(h.stats.speed)

static func level_of(s, id: String) -> int:
    return int(s.up.get("stacks", {}).get(id, 0))

# Values of the upgrade's current level ({} while not taken).
static func p(s, id: String) -> Dictionary:
    var n := level_of(s, id)
    if n <= 0:
        return {}
    return defs(s)[id].lv[mini(n, max_level(s)) - 1]

static func evolved(s, id: String) -> bool:
    return level_of(s, id) >= max_level(s)

# XP from level L to L + 1.
static func need(s, level := -1) -> int:
    var x: Dictionary = cfg(s).get("xp", {})
    var l: int = int(s.up.level) if level < 0 else level
    return maxi(1, mini(int(x.get("cap", 12)), int(x.get("base", 2)) + int(x.get("step", 1)) * (l - 1)))

# KES-C-68: battle ticks before the first offer may open (xp.first_sec; 0 = no wait).
static func first_ticks(s) -> int:
    var sec := float(cfg(s).get("xp", {}).get("first_sec", 0.0))
    return s.ticks(sec) if sec > 0.0 else 0

static func waiting(s) -> bool:
    return int(s.up.level) == 1 and s.tick_count < first_ticks(s)

static func gain(s, unit_id: String):
    if not enabled(s):
        return
    s.up.xp += int(cfg(s).xp.units.get(unit_id, 1))
    if waiting(s):
        # During the wait XP banks up to xp.first_bank levels (default 1); the rest is lost.
        var bank := 0
        for l in range(1, 1 + maxi(0, int(cfg(s).xp.get("first_bank", 1)))):
            bank += need(s, l)
        s.up.xp = mini(int(s.up.xp), bank)

# End of a tick with no outcome: turn banked XP into level-ups, then open the next offer.
static func check_level(s):
    if not enabled(s) or waiting(s):
        return
    while int(s.up.xp) >= need(s):
        s.up.xp -= need(s)
        s.up.level += 1
        s.up.queue += 1
    if s.up.offer.is_empty() and int(s.up.queue) > 0:
        _open(s)

static func _open(s):
    s.up.offer = roll(s, int(s.up.level))
    s.emit("level_up", {"level": int(s.up.level), "options": s.up.offer.duplicate(), "queue": int(s.up.queue)})

static func can_level(s, id: String) -> bool:
    return defs(s).has(id) and level_of(s, id) < max_level(s)

# offer.count different upgrades for this level (weighted, no repeats), fallback padded.
# KES-C-77 博闻: the talent snapshot's offer_add cards more.
static func roll(s, level: int) -> Array:
    var oc: Dictionary = cfg(s).get("offer", {})
    var pool: Array = []
    var weights: Array = []
    for id in defs(s):
        if not can_level(s, id):
            continue
        var w := float(defs(s)[id].get("weight", 1))
        if level_of(s, id) > 0:
            w *= float(oc.get("owned_weight", 1.0))
        if level_of(s, id) == max_level(s) - 1:
            w *= float(oc.get("evolve_weight", 1.0))
        pool.append(id)
        weights.append(w)
    var rng := RandomNumberGenerator.new()
    rng.seed = hash("%d/%s/up/%d" % [int(s.opts.get("seed", 0)), str(s.stage.id), level])
    var out: Array = []
    var n := int(oc.get("count", 3)) + int(s.mods.get("offer_add", 0))
    while out.size() < n and not pool.is_empty():
        var total := 0.0
        for w in weights:
            total += w
        var r := rng.randf() * total
        var k := 0
        while k < pool.size() - 1 and r >= float(weights[k]):
            r -= float(weights[k])
            k += 1
        out.append(pool[k])
        pool.remove_at(k)
        weights.remove_at(k)
    var fb: Dictionary = cfg(s).get("fallback", {})
    while out.size() < n and not fb.is_empty() and not out.has(str(fb.id)):
        out.append(str(fb.id))
    return out

# Takes one offered card. Returns false (nothing changes) for anything not on offer.
static func pick(s, id: String) -> bool:
    if not s.up.offer.has(id):
        return false
    var fb: Dictionary = cfg(s).get("fallback", {})
    if id == str(fb.get("id", "")):
        var n: int = s.heal_all_ratio(float(fb.pct) / 100.0)
        for h in s.heroes:
            if h.down:
                s.raise_hero(h, float(fb.revive_pct) / 100.0, "up:" + id)
        s.emit("heal", {"amount": n, "hp": s.team_hp, "upgrade": id})
    else:
        grant(s, id, level_of(s, id) + 1)
    s.up.picks.append({"level": int(s.up.level) - int(s.up.queue) + 1, "offer": s.up.offer.duplicate(), "pick": id,
        "tick": s.tick_count})
    s.up.offer = []
    s.up.queue -= 1
    if int(s.up.queue) > 0:
        _open(s)
    return true

# Sets an upgrade to a level (pick() and tests / the stress bench). Emits upgrade, and
# evolve when it reaches its evolved form.
static func grant(s, id: String, level: int):
    var lv := clampi(level, 0, max_level(s))
    var before := level_of(s, id)
    s.up.stacks[id] = lv
    _refresh(s, id, before)
    s.emit("upgrade", {"id": id, "level": lv, "evolved": lv >= max_level(s)})
    if lv >= max_level(s) and before < max_level(s):
        s.emit("evolve", {"id": id, "name": str(defs(s)[id].evolve)})

# Recomputes the stat upgrades from their bases (all of them: wide and swift share speed).
static func _refresh(s, id: String, _before: int):
    var w := p(s, "wide")
    var sw := p(s, "swift")
    s.cfg.radius = float(s.up.base_radius) + float(w.get("add", 0))
    s.cfg.anchor_speed = float(s.up.base_anchor) * (1.0 + float(sw.get("anchor", 0)) / 100.0)
    var spd := speed_add(s)
    for h in s.heroes:
        h.stats.speed = float(h.get("base_speed", h.stats.speed)) * (1.0 + spd)
    if id == "vigor":
        # KES-C-59: each hero's max HP from its own base; the living gain what their max gained.
        var v := p(s, "vigor")
        for h in s.heroes:
            var old: int = h.max_hp
            h.max_hp = roundi(float(h.base_max) * (1.0 + float(v.get("pct", 0)) / 100.0))
            if not h.down:
                h.hp = clampi(h.hp + h.max_hp - old, 1, h.max_hp)
        for h in s.heroes:
            if bool(v.get("revive", false)) and h.down:
                s.raise_hero(h, 1.0, "up:vigor")
            if bool(v.get("full", false)) and not h.down:
                h.hp = h.max_hp

# ---- stat hooks read by BattleSim ----

# Hero move speed the wide (evolved) and swift upgrades add (KES-C-101: BattleSim adds blessing's
# move_pct on top each tick).
static func speed_add(s) -> float:
    return (float(p(s, "wide").get("speed", 0)) + float(p(s, "swift").get("speed", 0))) / 100.0

static func interval_mult(s) -> float:
    return 1.0 - float(p(s, "haste").get("pct", 0)) / 100.0

static func normal_add(s) -> float:
    return float(p(s, "edge").get("pct", 0)) / 100.0

static func ignore_front(s) -> bool:
    return bool(p(s, "edge").get("ignore_front", false))

static func skill_cd_mult(s) -> float:
    return 1.0 - float(p(s, "horn").get("pct", 0)) / 100.0

# Damage taken by a frozen enemy (frost evolved).
static func taken(s, m: Dictionary) -> float:
    if int(m.get("frozen", 0)) <= 0:
        return 1.0
    return 1.0 + float(p(s, "frost").get("taken", 0)) / 100.0

# A new normal hit request: count it for crit.
static func on_normal(s, hit: Dictionary):
    var c := p(s, "crit")
    if c.is_empty():
        return
    s.up.normal_n += 1
    if int(s.up.normal_n) % int(c.every) == 0:
        hit.mult *= float(c.mult)
        hit["crit"] = true

# Freezes an enemy for sec (not the boss unless freeze_boss, never during a rivet trial or
# a charge). Cancels its telegraph and (KES-C-90) the normal attack it is winding up.
static func freeze(s, m: Dictionary, sec: float) -> bool:
    if m.hp <= 0 or sec <= 0.0 or m.trial != null or m.charge != null:
        return false
    if m.id == s.boss_id and not bool(cfg(s).get("freeze_boss", false)):
        return false
    m.frozen = maxi(int(m.frozen), s.ticks(sec))
    if m.tell != null:
        s.emit("warn_cancel", {"target": m.id, "attack_id": m.tell.attack_id})
        m.tell = null
    s.cancel_basic(m)       # KES-C-90: a normal attack being wound up stops too
    s.emit("freeze", {"target": m.id, "pos": m.p, "end_tick": s.tick_count + int(m.frozen)})
    return true

static func _hit(s, id: String, m: Dictionary, base: float, from: Vector2, kind := "upgrade") -> Dictionary:
    var h: Dictionary = s._hit(0, "up:" + id, m, "up_" + id, base, from, false, kind)
    h.root = s._root()
    return h

static func _alive_in(s, c: Vector2, r: float, exclude := -1) -> Array:
    var out: Array = []
    for m in s.mobs:
        if m.hp > 0 and m.id != exclude and m.p.distance_to(c) <= r:
            out.append(m)
    return out

static func _in_circle(s) -> Array:
    return _alive_in(s, s.center, float(s.cfg.radius))

static func _timer(s, id: String) -> bool:
    var t: Dictionary = s.up.timers
    if not t.has(id):
        t[id] = 0
    if int(t[id]) > 0:
        t[id] -= 1
        return false
    return true

static func _rearm(s, id: String, cd: float):
    s.up.timers[id] = s.ticks(cd)

# ---- after a batch: procs from normal hits ----

# Normal hits applied this tick -> ricochet, pierce, blast extra hits and frost.
static func follow(s, applied: Array) -> Array:
    var out: Array = []
    if not enabled(s) or s.up.stacks.is_empty() or s.boss_dying():
        return out
    var rc := p(s, "ricochet")
    var pc := p(s, "pierce")
    var bl := p(s, "blast")
    var fr := p(s, "frost")
    for r in applied:
        if r.kind != "normal":
            continue
        var dealt: float = float(r.amount) / maxf(0.01, float(r.coef))
        var m = s.find_mob(r.target)
        if not rc.is_empty():
            var visited := {r.target: true}
            var at: Vector2 = r.impact
            var points: Array = [at]
            for k in range(int(rc.n)):
                var nxt = s._nearest_enemy_not(at, float(rc.range), visited)
                if nxt == null:
                    break
                visited[nxt.id] = true
                out.append(_hit(s, "ricochet", nxt, dealt * float(rc.pct) / 100.0, at, "proc"))
                at = nxt.p
                points.append(at)
            if points.size() > 1:
                s.emit("up_fx", {"fx": "bounce", "points": points})
        if not pc.is_empty() and r.from != r.impact:
            var dir: Vector2 = (r.impact - r.from).normalized()
            var to: Vector2 = r.impact + dir * float(pc.len)
            for o in s.mobs:
                if o.hp > 0 and o.id != r.target and s._seg_dist(o.p, r.impact, to) <= float(pc.width) + 14.0:
                    out.append(_hit(s, "pierce", o, dealt * float(pc.pct) / 100.0, r.impact, "proc"))
            s.emit("up_fx", {"fx": "pierce", "from": r.impact, "to": to, "width": float(pc.width)})
        if not bl.is_empty():
            for o in _alive_in(s, r.impact, float(bl.radius), r.target):
                out.append(_hit(s, "blast", o, dealt * float(bl.pct) / 100.0, r.impact, "proc"))
            s.emit("up_fx", {"fx": "blast", "pos": r.impact, "radius": float(bl.radius)})
        if not fr.is_empty() and m != null:
            s.up.frost_n += 1
            if int(s.up.frost_n) % int(fr.every) == 0:
                freeze(s, m, float(fr.sec))
    return out

# ---- every tick: timed effects (added to the tick's hit batch) ----

static func tick(s, hits: Array):
    if not enabled(s) or s.up.stacks.is_empty() or s.boss_dying():
        return    # KES-C-31 boss death show: nothing fires
    var now: int = s.tick_count
    var rg := p(s, "regen")
    if not rg.is_empty():
        for h in s.living():
            if h.hp >= h.max_hp:
                continue
            h.regen_acc += float(rg.hps) / s.hz
            var whole := int(floor(h.regen_acc))
            if whole > 0:
                h.regen_acc -= whole
                s.heal(h, whole)
    var pu := p(s, "pulse")
    if not pu.is_empty() and _timer(s, "pulse"):
        s.shield_all(int(pu.shield), s.ticks(float(pu.sec)))
        s.emit("up_fx", {"fx": "pulse", "pos": s.center, "amount": int(pu.shield)})
        _rearm(s, "pulse", float(pu.cd))
    var ch := p(s, "chain")
    if not ch.is_empty() and _timer(s, "chain"):
        var first = s._nearest_enemy_not(s.lead.p, INF, {}, s.center, float(s.cfg.radius))
        if first != null:
            var visited := {first.id: true}
            var points: Array = [s.lead.p, first.p]
            hits.append(_hit(s, "chain", first, float(ch.dmg), s.lead.p))
            var at: Vector2 = first.p
            for k in range(int(ch.jumps) - 1):
                var nxt = s._nearest_enemy_not(at, float(ch.range), visited)
                if nxt == null:
                    break
                visited[nxt.id] = true
                hits.append(_hit(s, "chain", nxt, float(ch.dmg), at))
                at = nxt.p
                points.append(at)
            s.emit("up_fx", {"fx": "chain", "points": points})
            _rearm(s, "chain", float(ch.cd))
    var nv := p(s, "nova")
    if not nv.is_empty() and _timer(s, "nova"):
        var inside := _in_circle(s)
        if not inside.is_empty():
            for m in inside:
                hits.append(_hit(s, "nova", m, float(nv.dmg), s.center))
            s.emit("up_fx", {"fx": "nova", "pos": s.center, "radius": float(s.cfg.radius)})
            _rearm(s, "nova", float(nv.cd))
    _meteors(s, hits, now)
    _orbit(s, hits, now)
    _spirits(s, hits)
    for b in s.up.burns.duplicate():
        if now >= int(b.next):
            for m in _alive_in(s, b.p, float(b.radius)):
                hits.append(_hit(s, "burn", m, float(b.dmg), b.p))
            b.next = now + s.ticks(float(b.every))
        if now >= int(b.end):
            s.up.burns.erase(b)
    for k in s.up.kill_blasts:
        var bl := p(s, "blast")
        for m in _alive_in(s, k, float(bl.radius)):
            hits.append(_hit(s, "blast", m, float(bl.kill_dmg), k))
        s.emit("up_fx", {"fx": "blast", "pos": k, "radius": float(bl.radius), "kill": true})
    s.up.kill_blasts = []
    for t in s.up.thorns:
        var m = s.find_mob(int(t.target))
        if m == null or m.hp <= 0:
            continue
        hits.append(_hit(s, "thorns", m, float(t.dmg), s.center))
        s.emit("up_fx", {"fx": "thorns", "from": s.center, "pos": m.p})
        if float(t.freeze) > 0.0:
            freeze(s, m, float(t.freeze))
    s.up.thorns = []

static func _meteors(s, hits: Array, now: int):
    var me := p(s, "meteor")
    if me.is_empty():
        return
    if _timer(s, "meteor"):
        var inside := _in_circle(s)
        if not inside.is_empty():
            var taken := {}
            for c in range(int(me.count)):
                var best = null
                var best_n := -1
                for m in inside:
                    if taken.has(m.id):
                        continue
                    var n := _alive_in(s, m.p, float(me.radius)).size()
                    if n > best_n or (n == best_n and m.id < best.id):
                        best = m
                        best_n = n
                if best == null:
                    break
                taken[best.id] = true
                s.up.meteors.append({"p": best.p, "land": now + s.ticks(float(me.fall)), "start": now,
                    "radius": float(me.radius), "dmg": float(me.dmg)})
                s.emit("up_fx", {"fx": "meteor_mark", "pos": best.p, "radius": float(me.radius),
                    "end_tick": now + s.ticks(float(me.fall))})
                _rearm(s, "meteor", float(me.cd))
    for x in s.up.meteors.duplicate():
        if now < int(x.land):
            continue
        s.up.meteors.erase(x)
        for m in _alive_in(s, x.p, float(x.radius)):
            hits.append(_hit(s, "meteor", m, float(x.dmg), x.p))
        s.emit("up_fx", {"fx": "meteor", "pos": x.p, "radius": float(x.radius)})
        s._ignite_in_circle(x.p, float(x.radius), "meteor")

# Blade k of n sits on the orbit around the rally point, all turning at spin rad/s.
static func blades(s) -> Array:
    var o := p(s, "orbit")
    var out: Array = []
    if o.is_empty():
        return out
    var a0: float = float(s.tick_count) / s.hz * float(o.spin)
    for k in range(int(o.n)):
        var a := a0 + TAU * k / int(o.n)
        out.append(s.center + Vector2(cos(a), sin(a)) * float(o.orbit))
    return out

static func _orbit(s, hits: Array, now: int):
    var o := p(s, "orbit")
    if o.is_empty():
        return
    var bh: Dictionary = s.up.blade_hit
    for b in blades(s):
        for m in _alive_in(s, b, float(o.hit_r) + 14.0):
            if int(bh.get(m.id, -1)) > now:
                continue
            bh[m.id] = now + s.ticks(float(o.hit_cd))
            hits.append(_hit(s, "orbit", m, float(o.dmg), b))

# Hawks: fly to the nearest enemy inside the circle and strike it every cd seconds; with no
# target they circle back over the rally point.
static func _spirits(s, hits: Array):
    var sp := p(s, "spirit")
    if sp.is_empty():
        return
    var list: Array = s.up.spirits
    while list.size() < int(sp.n):
        list.append({"p": s.center + Vector2(0, -60).rotated(TAU * list.size() / maxf(1, int(sp.n))), "cd": 0,
            "target": -1})
    var dt: float = s.dt
    for k in range(list.size()):
        var x: Dictionary = list[k]
        if int(x.cd) > 0:
            x.cd -= 1
        var t = s.find_mob(int(x.target))
        if t == null or t.hp <= 0 or t.p.distance_to(s.center) > float(s.cfg.radius):
            t = s._nearest_enemy_not(x.p, INF, {}, s.center, float(s.cfg.radius))
            x.target = t.id if t != null else -1
        if t == null:
            var home: Vector2 = s.center + Vector2(0, -70).rotated(TAU * k / list.size() + float(s.tick_count) / s.hz)
            x.p = x.p.move_toward(home, float(sp.speed) * dt)
            continue
        var d: float = x.p.distance_to(t.p)
        if d > float(sp.reach):
            x.p = x.p.move_toward(t.p, minf(float(sp.speed) * dt, d - float(sp.reach) * 0.5))
        elif int(x.cd) == 0:
            hits.append(_hit(s, "spirit", t, float(sp.dmg), x.p))
            x.cd = s.ticks(float(sp.cd))
            s.emit("up_fx", {"fx": "spirit", "from": x.p, "pos": t.p})

# ---- kills and team hits ----

static func on_kill(s, m: Dictionary):
    if not enabled(s):
        return
    gain(s, str(m.unit))
    var le := p(s, "leech")
    var h = killer(s, m)
    if not le.is_empty() and h != null:
        s.heal(h, int(le.heal))
        if int(le.shield) > 0:
            s.add_shield(h, int(le.shield))
    var bu := p(s, "burn")
    if not bu.is_empty():
        s.up.burns.append({"p": m.p, "radius": float(bu.radius), "dmg": float(bu.dmg), "every": float(bu.every),
            "next": s.tick_count + 1, "end": s.tick_count + s.ticks(float(bu.sec))})
    var bl := p(s, "blast")
    if not bl.is_empty() and float(bl.get("kill_dmg", 0)) > 0.0:
        s.up.kill_blasts.append(m.p)

# The living hero whose hit felled m, else the living hero with the lowest HP ratio.
static func killer(s, m: Dictionary):
    for h in s.living():
        if h.stats.id == str(m.get("last_src", "")):
            return h
    var w: Array = s.weakest()
    return null if w.is_empty() else w[0]

static func on_team_hit(s, m: Dictionary):
    var th := p(s, "thorns")
    if th.is_empty():
        return
    s.up.thorns.append({"target": m.id, "dmg": float(th.dmg), "freeze": float(th.freeze)})

# Dealt damage per upgrade (for tests and the build comparison).
static func record(s, r: Dictionary):
    var src: String = str(r.source)
    if src.begins_with("up:"):
        var id := src.substr(3)
        s.up.dealt[id] = int(s.up.dealt.get(id, 0)) + int(r.amount)

# ---- card text for the level-up panel ----

static func _fmt(v) -> String:
    if v is float and absf(v - roundf(v)) < 0.0001:
        return str(int(roundf(v)))
    return str(v)

static func describe(s, id: String, level: int) -> String:
    var fb: Dictionary = cfg(s).get("fallback", {})
    var src: Dictionary
    var tmpl: String
    if id == str(fb.get("id", "")):
        src = fb
        tmpl = str(fb.desc)
    else:
        var u: Dictionary = defs(s)[id]
        src = u.lv[clampi(level, 1, max_level(s)) - 1]
        tmpl = str(u.get("evolve_desc", u.desc)) if level >= max_level(s) else str(u.desc)
    var vals := {}
    for k in src:
        vals[k] = _fmt(src[k])
    return tmpl.format(vals)

# One card: what taking it does from the current level.
static func card(s, id: String) -> Dictionary:
    var fb: Dictionary = cfg(s).get("fallback", {})
    if id == str(fb.get("id", "")):
        return {"id": id, "name": str(fb.name), "from": 0, "to": 0, "evolve": false, "desc": describe(s, id, 0),
            "color": "9ff5a8", "fallback": true}
    var u: Dictionary = defs(s)[id]
    var to := level_of(s, id) + 1
    var evo := to >= max_level(s)
    return {"id": id, "name": str(u.evolve) if evo else str(u.name), "base_name": str(u.name), "from": to - 1, "to": to,
        "evolve": evo, "desc": describe(s, id, to), "color": str(u.get("color", "ffffff")), "fallback": false}

# Owned upgrades in pick order: [{id, name, level, evolved}].
static func owned(s) -> Array:
    var out: Array = []
    var seen := {}
    for x in s.up.get("picks", []):
        seen[x.pick] = true
    var ids: Array = seen.keys()
    for id in s.up.stacks:
        if not ids.has(id):
            ids.append(id)
    for id in ids:
        var n := level_of(s, id)
        if n <= 0:
            continue
        var u: Dictionary = defs(s)[id]
        out.append({"id": id, "name": str(u.evolve) if n >= max_level(s) else str(u.name), "level": n,
            "evolved": n >= max_level(s), "color": str(u.get("color", "ffffff"))})
    return out

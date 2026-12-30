extends RefCounted
# Short-lived presentation effects built from sim events: hit flashes, damage numbers,
# attack rays, sparks, blasts, coins and dodge marks. View-only: nothing here feeds back
# into the simulation. Ages are counted in sim ticks, so effects freeze while paused.
#
# Item: {kind, t0, dur, pos (ground), ...}. kinds: number, ray, slash, spark, chain,
# shield, blast, coin, text, team_hit. K05b adds texts for a broken
# rivet and the boss stun (KES-C-66: and each boss haste step). KES-C-31 adds lash (a boss sweep line landing), flash (whole
# screen: barrage, phase change, boss death) and puff (an enemy scattering at the boss death;
# KES-C-67 also a rock rising or crumbling).
# KES-C-32 upgrades: up_<fx> items (bounce, pierce, blast, nova, chain, meteor, pulse,
# thorns, spirit), frost marks, crit numbers and a banner for each pick and evolution.
# KES-C-90: mob_physical / mob_magic on a hero hit by an enemy normal attack; its number
# (team_hit with basic) is drawn smaller and in the attack's colour.
# KES-C-131: the shaman's ward (a green ring out to its reach, a shield ring on each ally, "护盾 ·
# 狂怒" over the shaman), the bomber's blast (a blast like the heroes'), "定身" on a webbed hero, the
# skeleton's pile (dust), its standing up ("复活") and its pile breaking (dust, "碎骨").
const Impact = preload("res://src/ui/impact.gd")
var fx: Dictionary
var hz := 60
var items: Array = []
var flash := {}          # enemy id -> tick of the last hit
var last_pos := {}       # enemy id -> last ground position (kills arrive after removal)
var team_hit_tick := -100000
var number_seq := 0      # KES-C-50: numbers alternate their sideways drift by this
var heavy_tags: Array = []   # KES-C-50 impact.json heavy_tags: these hits get the bigger number
var school_colors := {}      # KES-C-102 ui.json school_colors (the view sets it): heal numbers
var kit_colors: Array = []      # KES-C-132 ui.json kit_quality_colors (the view sets it): picked-up items
const BETTER := "6fdc6f"        # KES-C-140: the 更好 green (KitView C_GOOD) of a picked-up item's "▲name"

func _init(fx_cfg: Dictionary, tick_hz := 60):
    fx = fx_cfg
    hz = tick_hz

func ticks(sec: float) -> int:
    return maxi(1, roundi(sec * hz))

func clear():
    items.clear()
    flash.clear()
    last_pos.clear()
    team_hit_tick = -100000

func hero_pos(sim, id: String):
    for h in sim.heroes:
        if h.stats.id == id:
            return h.p
    return null

func consume(sim, events: Array):
    for e in events:
        var t: int = int(e.tick)
        match str(e.type):
            "damage":
                flash[e.target] = t
                _number(t, e.target, e.impact, int(e.amount), float(e.coef) < 1.0, bool(e.get("crit", false)), _heavy(e), str(e.get("school", "")))
                var from = hero_pos(sim, str(e.source_id))
                if e.tag == "normal" and from != null:
                    var melee := false
                    for h in sim.heroes:
                        if h.stats.id == e.source_id:
                            melee = bool(h.stats.melee)
                    items.append({"kind": "slash" if melee else "ray", "t0": t, "dur": ticks(fx.ray_sec),
                        "from": from, "pos": e.impact, "hero": e.source_id})
                elif (str(e.tag).begins_with("spark") or e.tag == "aftershock") and from != null:
                    items.append({"kind": "spark", "t0": t, "dur": ticks(fx.spark_sec), "from": from, "pos": e.impact})
                if e.broke:
                    items.append({"kind": "text", "t0": t, "dur": ticks(fx.number_sec), "pos": e.impact,
                        "text": "破甲", "color": "ffd166"})
            "chain":
                items.append({"kind": "chain", "t0": t, "dur": ticks(fx.spark_sec), "pos": e.points[-1],
                    "points": e.points, "tag": e.tag})
            "guard_shield":
                # KES-C-59: on each hero that got the shield.
                for p in e.get("pos", [sim.center]):
                    items.append({"kind": "shield", "t0": t, "dur": ticks(fx.team_hit_sec), "pos": p})
                    items.append({"kind": "text", "t0": t, "dur": ticks(fx.number_sec), "pos": p + Vector2(0, -40),
                        "text": "+%d 盾" % int(e.amount), "color": "bfe6ff"})
            "blast":
                items.append({"kind": "blast", "t0": t, "dur": ticks(fx.blast_sec), "pos": e.pos,
                    "radius": float(e.radius), "blast": e.kind})
            "kill":
                if last_pos.has(e.target):
                    items.append({"kind": "coin", "t0": t, "dur": ticks(fx.coin_sec), "pos": last_pos[e.target],
                        "text": "+%d" % int(sim.data.progression.kill_gold)})
                flash.erase(e.target)
            "team_damage":
                # KES-C-59: the number rises from the hero that was hit.
                team_hit_tick = t
                var basic := str(e.get("basic", ""))
                # KES-C-102 (design KES-C-94 section 10): in the hit's school colour, "-" first.
                items.append({"kind": "team_hit", "t0": t, "dur": ticks(fx.team_hit_sec), "pos": e.get("pos", sim.center),
                    "text": "-%d" % int(e.damage) if int(e.damage) > 0 else "盾 -%d" % int(e.absorbed), "basic": basic,
                    "school": str(e.get("school", "physical"))})
                if basic != "":
                    # KES-C-90: an enemy normal attack marks the hero it hit: claw marks (physical) or
                    # a violet burst (magic), unlike the red-warned skills.
                    var from = last_pos.get(e.target, e.get("pos", sim.center))
                    items.append({"kind": "mob_" + basic, "t0": t, "dur": ticks(float(fx.get("mob_hit_sec", 0.3))),
                        "pos": e.get("pos", sim.center), "from": from, "hero": str(e.get("hero", ""))})
            "hero_down":
                items.append({"kind": "text", "t0": t, "dur": ticks(fx.number_sec) * 2, "pos": e.pos + Vector2(0, -50),
                    "text": "倒下", "color": "ff8a7a"})
            "hero_revive":
                items.append({"kind": "shield", "t0": t, "dur": ticks(fx.team_hit_sec), "pos": e.pos})
                items.append({"kind": "text", "t0": t, "dur": ticks(fx.number_sec) * 2, "pos": e.pos + Vector2(0, -50),
                    "text": "扶起", "color": "f2c84b"})
            "thorns":
                # KES-C-34 thorns capstone: the hit goes back from the nearest hero to the attacker.
                items.append({"kind": "spark", "t0": t, "dur": ticks(fx.spark_sec), "from": e.from, "pos": e.pos})
                items.append({"kind": "text", "t0": t, "dur": ticks(fx.number_sec), "pos": e.pos + Vector2(0, -30),
                    "text": "反震", "color": "ffb36b"})
            "rivet_break":
                items.append({"kind": "text", "t0": t, "dur": ticks(fx.number_sec), "pos": e.pos,
                    "text": "击碎", "color": "8fd3ff"})
            "stun":
                if last_pos.has(e.target):
                    items.append({"kind": "text", "t0": t, "dur": ticks(fx.number_sec), "pos": last_pos[e.target],
                        "text": "眩晕", "color": "ffd166"})
            "pickup":
                # KES-C-132: what was picked up rises from where it lay: coins, the herb's HP, the item's
                # name in its quality's colour.
                var txt := ""
                var col := "ffd166"
                match str(e.kind):
                    "gold":
                        txt = "+%d" % int(e.amount)
                    "herb":
                        txt = "草药 +%d" % int(e.amount)
                        col = "7be37b"
                    "gear":
                        txt = str(e.name)
                        var qc: Array = kit_colors
                        col = str(qc[int(e.q)]) if int(e.q) < qc.size() else "ffffff"
                if txt != "":
                    var it := {"kind": "text", "t0": t, "dur": ticks(fx.coin_sec) * 2, "pos": e.pos + Vector2(0, -50), "text": txt, "color": col}
                    if str(e.get("better_name", "")) != "":
                        # KES-C-140: better for a fielded hero (BattleFlow annotates the event): a green "▲name" after it.
                        it.merge({"tail": "▲" + str(e.better_name), "tail_color": BETTER}, true)
                    items.append(it)
            "shrine":
                items.append({"kind": "text", "t0": t, "dur": ticks(fx.coin_sec) * 3, "pos": e.pos + Vector2(0, -120),
                    "text": "%s神龛" % str(e.name), "color": "fff2b0"})
            "prop_spawn":
                items.append({"kind": "text", "t0": t, "dur": ticks(fx.number_sec) * 2, "pos": e.pos + Vector2(0, -60),
                    "text": "窜出来了！", "color": "ff9c8a"})
            "loot":
                # K06b: the drop is booked at once; this only shows its name rising from the squad.
                var names := {}
                for g in sim.data.progression.gear:
                    names[g[0]] = g[1]
                items.append({"kind": "text", "t0": t, "dur": ticks(fx.coin_sec) * 2, "pos": sim.center + Vector2(0, -70),
                    "text": "+" + str(names.get(e.gear, e.gear)), "color": "ffe9a8"})
            "heal":
                if int(e.amount) > 0 and e.has("hero") and e.has("pos"):
                    # KES-C-102: a hero's heal rises from the hero healed, "+n" in the heal colour.
                    items.append({"kind": "text", "t0": t, "dur": ticks(fx.number_sec), "pos": e.pos + Vector2(0, -40),
                        "text": "+%d" % int(e.amount), "color": str(school_colors.get("heal", "3fe8b0"))})
                elif int(e.amount) > 0:
                    items.append({"kind": "text", "t0": t, "dur": ticks(fx.number_sec), "pos": sim.center + Vector2(0, -40),
                        "text": "+%d 生命" % int(e.amount), "color": "9ff5a8"})
            "boss_slam", "boss_aftershock", "boss_summon", "boss_sweep", "boss_barrage", "boss_leap", "boss_shift", "boss_charge":
                # KES-C-31: where a boss skill lands. Circles burst, lines flash, a barrage
                # flashes the whole screen.
                for part in e.parts:
                    if part.shape == "circle":
                        items.append({"kind": "blast", "t0": t, "dur": ticks(fx.blast_sec) * 2, "pos": part.center,
                            "radius": float(part.radius), "blast": "boss"})
                    elif part.shape == "line":
                        items.append({"kind": "lash", "t0": t, "dur": ticks(fx.blast_sec) * 2, "pos": part.from,
                            "from": part.from, "to": part.to, "half_width": float(part.half_width)})
                if e.type == "boss_barrage":
                    items.append({"kind": "flash", "t0": t, "dur": ticks(fx.boss_flash_sec), "pos": Vector2.ZERO,
                        "color": "ff3b2e"})
            "boss_haste":
                # KES-C-66: one more haste step (shorter rest between the boss's skills).
                items.append({"kind": "text", "t0": t, "dur": ticks(fx.number_sec) * 2, "pos": e.pos + Vector2(0, -120),
                    "text": "加快", "color": "ff9a4d"})
            "boss_phase":
                items.append({"kind": "flash", "t0": t, "dur": ticks(fx.boss_flash_sec) * 2, "pos": Vector2.ZERO,
                    "color": "ff5a2e"})
            "boss_death":
                items.append({"kind": "flash", "t0": t, "dur": ticks(fx.boss_flash_sec) * 2, "pos": Vector2.ZERO,
                    "color": "ffffff"})
            "scatter", "cover_up", "cover_break":
                # KES-C-67: dust where a rock rises or crumbles, like an enemy scattering.
                items.append({"kind": "puff", "t0": t, "dur": ticks(fx.coin_sec), "pos": e.pos})
            "up_fx":
                # KES-C-32 upgrade effects; meteor marks live in sim.up.meteors (drawn from state).
                if str(e.fx) != "meteor_mark":
                    var it := {"kind": "up_" + str(e.fx), "t0": t, "dur": ticks(fx.get("up_" + str(e.fx) + "_sec", fx.blast_sec)),
                        "pos": e.get("pos", e.get("to", Vector2.ZERO))}
                    for k in ["points", "from", "to", "width", "radius", "kill"]:
                        if e.has(k):
                            it[k] = e[k]
                    items.append(it)
                if str(e.fx) == "pulse":
                    items.append({"kind": "text", "t0": t, "dur": ticks(fx.number_sec), "pos": sim.center + Vector2(0, -40),
                        "text": "+%d 盾" % int(e.amount), "color": "bfe6ff"})
            "freeze":
                items.append({"kind": "up_frost", "t0": t, "dur": ticks(fx.spark_sec) * 2, "pos": e.pos})
            "upgrade", "evolve":
                var u: Dictionary = {}
                for x in sim.data.get("upgrades", {}).get("upgrades", []):
                    if x.id == e.id:
                        u = x
                if not u.is_empty() and (e.type == "evolve" or not bool(e.get("evolved", false))):
                    items.append({"kind": "banner", "t0": t, "dur": ticks(fx.coin_sec) * 3, "pos": sim.center,
                        "text": ("进化 · " + str(u.evolve)) if e.type == "evolve" else "%s Lv%d" % [str(u.name), int(e.level)],
                        "color": str(u.get("color", "ffffff")), "evolve": e.type == "evolve"})
            "mob_ward":
                items.append({"kind": "ward", "t0": t, "dur": ticks(fx.blast_sec) * 2, "pos": e.pos, "radius": float(e.radius)})
                for p in e.get("at", []):
                    items.append({"kind": "shield", "t0": t, "dur": ticks(fx.team_hit_sec), "pos": p})
                items.append({"kind": "text", "t0": t, "dur": ticks(fx.number_sec) * 2, "pos": e.pos + Vector2(0, -60),
                    "text": "护盾 · 狂怒", "color": "7dffa0"})
            "hero_rooted":
                items.append({"kind": "text", "t0": t, "dur": ticks(fx.number_sec) * 2, "pos": e.pos + Vector2(0, -60),
                    "text": "定身", "color": "f0f0e8"})
            "bone_pile":
                items.append({"kind": "puff", "t0": t, "dur": ticks(fx.coin_sec), "pos": e.pos})
            "bone_rise":
                items.append({"kind": "text", "t0": t, "dur": ticks(fx.number_sec) * 2, "pos": e.pos + Vector2(0, -60),
                    "text": "复活", "color": "e8e2cf"})
            "bone_shatter":
                items.append({"kind": "puff", "t0": t, "dur": ticks(fx.coin_sec), "pos": e.pos})
                items.append({"kind": "text", "t0": t, "dur": ticks(fx.number_sec), "pos": e.pos + Vector2(0, -40),
                    "text": "碎骨", "color": "e8e2cf"})
            "enemy_miss":
                items.append({"kind": "text", "t0": t, "dur": ticks(fx.dodge_sec), "pos": sim.center + Vector2(0, -40),
                    "text": "躲开", "color": "9ff5ff"})
    for m in sim.mobs:
        last_pos[m.id] = m.p
    prune(sim.tick_count)

func _heavy(e: Dictionary) -> bool:
    return Impact.is_heavy(e, heavy_tags)

# Damage on the same target within number_merge_sec adds into one number.
# KES-C-50: a merge pops the number again (bump = tick of the last added hit).
func _number(t: int, target, pos: Vector2, amount: int, reduced: bool, crit := false, heavy := false, school := ""):
    for it in items:
        if it.kind == "number" and it.target == target and t - it.t0 <= ticks(fx.number_merge_sec) and str(it.get("school", "")) == school:
            it.amount += amount
            it.reduced = it.reduced and reduced
            it.crit = it.crit or crit
            it.heavy = it.heavy or heavy
            it.bump = t
            return
    number_seq += 1
    items.append({"kind": "number", "t0": t, "dur": ticks(fx.number_sec), "pos": pos, "target": target,
        "amount": amount, "reduced": reduced, "crit": crit, "heavy": heavy, "bump": t, "seq": number_seq, "school": school})

func prune(now: int):
    items = items.filter(func(it): return now - it.t0 <= it.dur)

func flashing(id, now: int) -> bool:
    return flash.has(id) and now - int(flash[id]) < ticks(fx.hit_flash_sec)

# 0 at the start of an item, 1 at its end.
static func age(it: Dictionary, now: int) -> float:
    return clampf(float(now - it.t0) / maxf(1.0, it.dur), 0.0, 1.0)

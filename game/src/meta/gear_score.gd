extends RefCounted
# KES-C-137 装备分 (design KES-C-134 v2 sections 2 and 3, plan G-A; the owner picked it in Q-193): how
# much better a hero's whole kit is, used by the 更好 hints, 一键换装 and 全队换装. Pure logic next to
# gear.gd on plain Dictionaries; nothing is saved (the save format is unchanged). Every number is
# gear.json "score":
#   - a stat (an item's base, affixes, a set bonus; Gear.hero_bonus) turns into how many percent it
#     raises the hero's output (dps), survival (tough) or healing (heal), against the hero without
#     gear (Heroes.stats): rows {to, how, k, lean, school}; how "per" (v / the hero's own <of>), "flat"
#     (v), "neg" (-v, for the ones where less is better), "crit" (v x (crit_mult - 1)), "crit_mult"
#     (v x crit), "hp" (v / max HP), "armor" / "resist" (v / (that stat + 100), the damage formula's
#     resist); all x k. A row with lean counts only for a hero of that lean (gear.json class_lean), a
#     row with school only for a hero with a skill of that school: what a hero cannot use is worth 0;
#   - a set's or legend's rule (rules) is worth its own row (default rule_default), with the same
#     school gate; one the hero cannot use counts against by rule_waste of its worth (a legend of
#     another class is not 更好 for it just for its plain stats);
#   - the score is the class's weights (weights) times the three, as a fraction (0.14 shows as
#     "综合 +14%").
# A whole kit is scored, never one item alone: putting an item on (swap(), the way Gear.equip does it:
# a two-hander pushes the off hand out, an off hand a two-hander, a legend already worn on another
# slot refuses) and scoring the result counts a set made or broken. An item is better for a hero when
# that raises the score by at least "better" (1 point), or by anything at all when it pushes nothing
# out (fill_empty: an empty slot takes any item of use that has no lean or the hero's own).
const Gear = preload("res://src/meta/gear.gd")
const Heroes = preload("res://src/meta/heroes.gd")

const EPS := 0.000001
const CHANNELS := ["dps", "tough", "heal"]

static func cfg(data: Dictionary) -> Dictionary:
    return Gear.cfg(data).get("score", {})

static func better_at(data: Dictionary) -> float:
    return float(cfg(data).get("better", 0.01))

# ---- the hero ----

# The schools a hero has skills of (its class skills and its exclusive one).
static func schools(data: Dictionary, hero: String) -> Array:
    var out: Array = []
    var sks: Array = Heroes.cls(data, hero).get("skills", []).duplicate()
    var ex := str(Heroes.info(data, hero).get("exclusive", ""))
    if ex != "":
        sks.append(ex)
    for sk in sks:
        var s = data.get("abilities", {}).get("abilities", {}).get(str(sk), {}).get("school", "")
        if s != null and str(s) != "" and not out.has(str(s)):
            out.append(str(s))
    return out

static func lean(data: Dictionary, hero: String) -> String:
    return str(Gear.cfg(data).get("class_lean", {}).get(Heroes.class_id(data, hero), ""))

# What scoring needs of one hero in profile b: {hero, lean, schools, st (its stats without gear), hp,
# w (its class's weights)}.
static func who(b: Dictionary, data: Dictionary, hero: String) -> Dictionary:
    var st := Heroes.stats(data, hero, Heroes.loadout_of(b, hero, data))
    return {"hero": hero, "lean": lean(data, hero), "schools": schools(data, hero), "st": st, "hp": float(Heroes.max_hp(st)),
        "w": cfg(data).get("weights", {}).get(Heroes.class_id(data, hero), {})}

static func _fits(w: Dictionary, row: Dictionary) -> bool:
    if row.has("lean") and str(row.lean) != str(w.lean):
        return false
    return not row.has("school") or w.schools.has(str(row.school))

# One stat's share of one row, as a fraction.
static func _part(w: Dictionary, stat: String, v: float, row: Dictionary) -> float:
    var st: Dictionary = w.st
    var k := float(row.get("k", 1.0))
    match str(row.get("how", "flat")):
        "per":
            return v / maxf(1.0, float(st.get(str(row.get("of", "atk")), 0.0))) * k
        "neg":
            return -v * k
        "crit":
            return v * (float(st.get("crit_mult", 1.5)) - 1.0) * k
        "crit_mult":
            return v * float(st.get("crit", 0.0)) * k
        "hp":
            return v / maxf(1.0, float(w.hp)) * k
        "armor", "resist":
            return v / (maxf(0.0, float(st.get(str(row.get("of", stat)), 0.0))) + 100.0) * k
    return v * k

# What a hero's whole bonus (Gear.hero_bonus) is worth: {dps, tough, heal, total} as fractions.
static func value(data: Dictionary, w: Dictionary, bonus: Dictionary) -> Dictionary:
    var c := cfg(data)
    var out := {"dps": 0.0, "tough": 0.0, "heal": 0.0}
    var table: Dictionary = c.get("stats", {})
    for src in ["stats", "tags"]:
        var d: Dictionary = bonus.get(src, {})
        for k in d:
            for row in table.get(str(k), []):
                if _fits(w, row):
                    out[str(row.to)] = float(out[str(row.to)]) + _part(w, str(k), float(d[k]), row)
    for r in bonus.get("rules", {}):
        var row: Dictionary = c.get("rules", {}).get(str(r), c.get("rule_default", {}))
        if row.is_empty():
            continue
        if _fits(w, row):
            out[str(row.to)] = float(out[str(row.to)]) + float(row.get("v", 0.0))
        else:
            # A rule of a school the hero has no skill of is wasted on it (余烬之心 on a warrior): that
            # share of its worth counts against, so a hero who can use it gets it first.
            out[str(row.to)] = float(out[str(row.to)]) - float(row.get("v", 0.0)) * float(c.get("rule_waste", 0.0))
    var total := 0.0
    for ch in CHANNELS:
        total += float(w.w.get(ch, 0.0)) * float(out[ch])
    out["total"] = total
    return out

# The score of a kit given as {slot: item}.
static func score(data: Dictionary, w: Dictionary, worn: Dictionary) -> float:
    if worn.is_empty():
        return 0.0
    return float(value(data, w, Gear.hero_bonus(data, worn.values())).total)

# ---- putting on ----

# The hero's worn items in profile b as {slot: item}.
static func worn_map(b: Dictionary, hero: String) -> Dictionary:
    var out := {}
    var w := Gear.worn_of(b, hero)
    for s in w:
        var it := Gear.item(b, str(w[s]))
        if not it.is_empty():
            out[str(s)] = it
    return out

# worn after putting it on as Gear.equip does (what it pushes out is gone), null when Gear.equip
# refuses (the same legend already on another slot).
static func swap(data: Dictionary, worn: Dictionary, it: Dictionary):
    var slot := str(it.slot)
    if it.has("legend"):
        for s in worn:
            if s != slot and str(worn[s].get("legend", "")) == str(it.legend):
                return null
    var out := worn.duplicate()
    out[slot] = it
    if Gear.two_hand(data, it):
        out.erase("off")
    if slot == "off" and worn.has("main") and Gear.two_hand(data, worn.main):
        out.erase("main")
    return out

# What putting it on would push out of worn (the items, not counting a same-uid one).
static func pushed(data: Dictionary, worn: Dictionary, it: Dictionary) -> Array:
    var out: Array = []
    var slot := str(it.slot)
    if worn.has(slot) and str(worn[slot].get("uid", "")) != str(it.get("uid", "-")):
        out.append(worn[slot])
    if Gear.two_hand(data, it) and worn.has("off"):
        out.append(worn.off)
    if slot == "off" and worn.has("main") and Gear.two_hand(data, worn.main):
        out.append(worn.main)
    return out

# {gain (the score after putting it on minus now), ok (false: Gear.equip would refuse), empty (it
# pushes nothing out), better}. An item the hero already wears gains 0.
static func gain(data: Dictionary, w: Dictionary, worn: Dictionary, it: Dictionary) -> Dictionary:
    var slot := str(it.slot)
    if worn.has(slot) and str(worn[slot].get("uid", "")) == str(it.get("uid", "-")):
        return {"gain": 0.0, "ok": true, "empty": false, "better": false}
    var after = swap(data, worn, it)
    if after == null:
        return {"gain": 0.0, "ok": false, "empty": false, "better": false}
    var d := score(data, w, after) - score(data, w, worn)
    var empty := pushed(data, worn, it).is_empty()
    return {"gain": d, "ok": true, "empty": empty, "better": is_better(data, d, empty and lean_fits(w, it))}

# An item of no lean or of the hero's own: only these fill an empty slot on the strength of any gain
# (a warrior's empty main hand does not take a wand for its crit; review V-397).
static func lean_fits(w: Dictionary, it) -> bool:
    return it is Dictionary and str(it.get("lean", "")) in ["", str(w.lean)]

static func is_better(data: Dictionary, d: float, empty: bool) -> bool:
    if d >= better_at(data) - EPS:
        return true
    return empty and bool(cfg(data).get("fill_empty", true)) and d > EPS

# ---- profile reads ----

# The loose items (bag, then stash) as uids; free: only those 一键 / 全队换装 may move (not locked).
static func loose(b: Dictionary, free := false) -> Array:
    var out: Array = []
    for u in Gear.g(b).get("bag", []) + Gear.g(b).get("stash", []):
        var it := Gear.item(b, str(u))
        if not it.is_empty() and not (free and bool(it.get("lock", false))):
            out.append(str(u))
    return out

# Every loose item against each of heroes (owned ones): {uid: {hero: gain()}}.
static func board(b: Dictionary, data: Dictionary, heroes: Array) -> Dictionary:
    var out := {}
    var ws := {}
    var worn := {}
    for h in heroes:
        ws[h] = who(b, data, str(h))
        worn[h] = worn_map(b, str(h))
    for u in loose(b):
        var it := Gear.item(b, u)
        var row := {}
        for h in heroes:
            row[h] = gain(data, ws[h], worn[h], it)
        out[u] = row
    return out

# The heroes profile b owns (any of them may wear gear), in the class table's order.
static func owned(b: Dictionary, data: Dictionary) -> Array:
    return data.get("classes", {}).get("heroes", {}).keys().filter(func(h): return Heroes.owned(b, str(h))).map(func(h): return str(h))

# KES-C-139 (plan F-A, design section 2.2 对任何英雄更好): the uids of items (loose ones, as given) that
# are better for at least one of heroes (all owned when null). 一键卖出 保留更好的 and 结算时自动卖
# keep these.
static func better_any(b: Dictionary, data: Dictionary, uids: Array, heroes = null) -> Array:
    var hs: Array = owned(b, data) if heroes == null else heroes
    var ws := {}
    var worn := {}
    for h in hs:
        ws[h] = who(b, data, str(h))
        worn[h] = worn_map(b, str(h))
    var out: Array = []
    for u in uids:
        var it := Gear.item(b, str(u))
        if it.is_empty():
            continue
        for h in hs:
            if bool(gain(data, ws[h], worn[h], it).better):
                out.append(str(u))
                break
    return out

# ---- 一键换装 ----

# The plan of 一键换装 for hero in b: the loose, unlocked items that raise its score most, slot by
# slot (passes until nothing better is left, so a set piece that completes a bonus counts); the
# weapons as one choice among keeping them, the best two-hander, and the best one-hander with the
# best off hand. A locked worn item stays (and so does what it would push out). Returns {puts [uids
# in the order to put on], from (score now), to (after), gain}.
static func plan(b: Dictionary, data: Dictionary, hero: String, pool = null) -> Dictionary:
    var w := who(b, data, hero)
    var worn := worn_map(b, hero)
    var start := worn.duplicate()
    var cand: Array = loose(b, true) if pool == null else pool
    var items: Array = cand.map(func(u): return Gear.item(b, str(u))).filter(func(x): return not x.is_empty())
    var now := score(data, w, worn)
    for _pass in range(int(cfg(data).get("passes", 3))):
        var moved := false
        for slot in Gear.cfg(data).get("slots", []):
            if slot in ["main", "off"]:
                continue
            var best = _best_in(data, w, worn, items, str(slot))
            if best != null:
                worn = best.worn
                moved = true
        var wp = _best_weapons(data, w, worn, items)
        if wp != null:
            worn = wp
            moved = true
        if not moved:
            break
    var puts: Array = []
    for slot in Gear.cfg(data).get("slots", []):
        if worn.has(slot) and (not start.has(slot) or str(start[slot].uid) != str(worn[slot].uid)):
            puts.append(str(worn[slot].uid))
    var to := score(data, w, worn)
    return {"puts": puts, "from": now, "to": to, "gain": to - now}

static func _locked(it) -> bool:
    return it is Dictionary and bool(it.get("lock", false))

static func _used(worn: Dictionary, uid: String) -> bool:
    for s in worn:
        if str(worn[s].get("uid", "")) == uid:
            return true
    return false

# The best change of one slot (not a weapon): {worn} or null.
static func _best_in(data: Dictionary, w: Dictionary, worn: Dictionary, items: Array, slot: String):
    if _locked(worn.get(slot)):
        return null
    var base := score(data, w, worn)
    var top := base
    var pick = null
    for it in items:
        if str(it.slot) != slot or _used(worn, str(it.uid)):
            continue
        var after = swap(data, worn, it)
        if after == null:
            continue
        var s := score(data, w, after)
        if s > top + EPS:
            top = s
            pick = after
    if pick == null or not is_better(data, top - base, not worn.has(slot) and lean_fits(w, pick[slot])):
        return null
    return {"worn": pick}

# The best weapons (main and off as one choice): the new worn or null.
static func _best_weapons(data: Dictionary, w: Dictionary, worn: Dictionary, items: Array):
    var main = worn.get("main")
    var off = worn.get("off")
    if _locked(main) and (Gear.two_hand(data, main) or _locked(off)):
        return null
    var base := score(data, w, worn)
    var opts: Array = []
    var mains: Array = items.filter(func(x): return str(x.slot) == "main" and not _used(worn, str(x.uid)))
    var offs: Array = items.filter(func(x): return str(x.slot) == "off" and not _used(worn, str(x.uid)))
    if not _locked(main):
        # The best two-hander (it pushes the off hand out: not with a locked one).
        if not _locked(off):
            for it in mains:
                if Gear.two_hand(data, it):
                    opts.append(swap(data, worn, it))
        # The best one-hander (keeping a one-handed off hand), then the best off hand with it.
        var one: Array = [worn] if main == null or not Gear.two_hand(data, main) else []
        for it in mains:
            if not Gear.two_hand(data, it):
                one.append(swap(data, worn, it))
        var top = null
        var ts := -INF
        for o in one:
            if o == null:
                continue
            var s := score(data, w, o)
            if s > ts:
                ts = s
                top = o
        if top != null:
            opts.append(top)
            opts.append(_with_off(data, w, top, offs))
    elif not Gear.two_hand(data, main):
        opts.append(_with_off(data, w, worn, offs))
    var pick = null
    var best := base
    for o in opts:
        if o == null:
            continue
        var s := score(data, w, o)
        if s > best + EPS:
            best = s
            pick = o
    if pick == null:
        return null
    # Nothing pushed out (both weapons worn still worn): an empty hand filled, as gain() counts it.
    var kept: bool = (main == null or _used(pick, str(main.uid))) and (off == null or _used(pick, str(off.uid))) \
        and ["main", "off"].all(func(k): return not pick.has(k) or _used(worn, str(pick[k].uid)) or lean_fits(w, pick[k]))
    if not is_better(data, best - base, kept):
        return null
    return pick

# worn with the best of offs in the off hand when that scores higher (a two-handed main stays: an off
# hand would push it out).
static func _with_off(data: Dictionary, w: Dictionary, worn: Dictionary, offs: Array):
    if _locked(worn.get("off")) or (worn.has("main") and Gear.two_hand(data, worn.main)):
        return worn
    var top := score(data, w, worn)
    var pick := worn
    for it in offs:
        var after = swap(data, worn, it)
        if after == null:
            continue
        var s := score(data, w, after)
        if s > top + EPS:
            top = s
            pick = after
    return pick

# Puts plan's items on hero in b, main before off (Gear.equip each, so what comes off goes to the bag
# and a full bag refuses only that one; a refused main hand skips the off hand chosen with it, which
# would otherwise push a two-hander out and leave the main hand empty). Returns {body, changes [{slot,
# uid, name}], code}.
static func apply(b: Dictionary, data: Dictionary, hero: String, puts: Array) -> Dictionary:
    var n := b
    var changes: Array = []
    var code := ""
    var order: Array = puts.duplicate()
    order.sort_custom(func(x, y): return _rank(data, Gear.item(b, str(x))) < _rank(data, Gear.item(b, str(y))))
    var main_refused := false
    for u in order:
        if main_refused and str(Gear.item(b, str(u)).get("slot", "")) == "off":
            continue
        var r := Gear.equip(n, hero, str(u), data)
        if not r.ok and str(Gear.item(b, str(u)).get("slot", "")) == "main":
            main_refused = true
        if r.ok:
            n = r.body
            changes.append({"slot": str(Gear.item(n, str(u)).slot), "uid": str(u), "name": str(Gear.item(n, str(u)).name)})
        else:
            code = str(r.code)
    return {"body": n, "changes": changes, "code": code}

static func _rank(data: Dictionary, it: Dictionary) -> int:
    return Gear.cfg(data).get("slots", []).find(str(it.get("slot", "")))

# 一键换装 (Gear.auto_equip): {ok, body, code ("nothing_better", "bag_full"), args, changes}.
static func auto_equip(b: Dictionary, hero: String, data: Dictionary) -> Dictionary:
    var p := plan(b, data, hero)
    if p.puts.is_empty():
        return Gear._res(false, b, "nothing_better", [], {"changes": []})
    var a := apply(b, data, hero, p.puts)
    if a.changes.is_empty():
        return Gear._res(false, b, a.code if a.code != "" else "nothing_better", [], {"changes": []})
    return Gear._res(true, a.body, "", [], {"changes": a.changes})

# 全队换装: the team's heroes (owned ones) one after another, the one whose 一键换装 raises its score
# most first, each from the loose, unlocked items left (what an earlier one took off is loose again;
# nothing is taken off a teammate). Returns {ok, body, code, args, changes [{hero, slot, uid, name}]}.
# KES-C-140 pool (uids): only those of them still loose and unlocked are put on (the result's 全部换上: the
# run's own items); what comes off goes to the bag and is not taken again.
static func team_equip(b: Dictionary, heroes: Array, data: Dictionary, pool = null) -> Dictionary:
    var n := b
    var left: Array = heroes.filter(func(h): return h != null and Heroes.owned(b, str(h))).map(func(h): return str(h))
    var changes: Array = []
    var code := ""
    while not left.is_empty():
        var top := ""
        var tp := {}
        var free = null
        if pool != null:
            var lo := loose(n, true)
            free = pool.filter(func(u): return lo.has(str(u))).map(func(u): return str(u))
        for h in left:
            var p := plan(n, data, h, free)
            if not p.puts.is_empty() and (top == "" or float(p.gain) > float(tp.gain) + EPS):
                top = h
                tp = p
        if top == "":
            break
        var a := apply(n, data, top, tp.puts)
        n = a.body
        if a.code != "":
            code = a.code
        for c in a.changes:
            var x: Dictionary = c.duplicate()
            x["hero"] = top
            changes.append(x)
        left.erase(top)
    if changes.is_empty():
        return Gear._res(false, b, code if code != "" else "nothing_better", [], {"changes": []})
    return Gear._res(true, n, "", [], {"changes": changes})

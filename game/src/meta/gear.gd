extends RefCounted
# KES-C-99 gear (design KES-C-95 v2, the owner picked plan A in Q-145: chests first, the market
# fills gaps). Pure logic on plain Dictionaries; every number is game/data/gear.json.
#
# An item (saved as it was rolled, so later table changes never touch owned gear):
#   {uid, type, slot, level, q (0 white, 1 blue, 2 yellow, 3 green set, 4 orange legend), lean
#    (phys / spell), base {stat: value}, affixes [[affix, value]] (the random ones), fixed
#    [[affix, value]] (a set piece's set affix, a legend's main stats), set / part (green),
#    legend (orange), name, lock, new}
# The switch (PM, C-99#6): gear.json "enabled" (on()), false by default until the screens of
# KES-C-100 are in. Off, the game is as before: the three slots, forging, merging, dismantling,
# scrap, the drops in battle and the first clear badges (progression.gd); nothing here is used and
# the kit stays empty. On: chests, bag, market and the eight slots below; the old forge, merge and
# dismantle refuse ("off"); a profile's old gear and scrap turn into coins once (convert()).
# Percentages are fractions (0.031 = 3.1 %). The profile keeps (profile.gd, next to the old gear):
#   kit: {items {uid: item}, bag [uid] (at most bag.size), stash [uid] (the 暂存, bag.stash; yellow+
#          may go over it), worn {hero: {slot: uid}}, next (the next uid number), pity {stage:
#          boss replays in a row without yellow+}, market {level, seq, free, shelf [{item, price,
#          sold}]}}
# Every item is in exactly one of bag, stash or worn (check()).
#
# Where gear comes from: book_chest() rolls the chest of a won run inside Profile.settle, so the
# items, the coins and the first clear are one commit and one ledger entry per run (a run_id
# booked twice gives nothing twice); buy() takes the coins and gives the item in one body.
# Spending (sell, quick_sell, refresh, buy) takes a request ID like Progression: {ok, body,
# receipt, code, args, duplicate}; a request ID already in body.ops returns the stored receipt.
# equip / unequip / auto_equip / take_stash / seen / set_lock cost nothing and take none
# (KES-C-137: auto_equip and 全队换装 are scored in gear_score.gd).
#
# In battle (hero_bonus): the stats only add to the KES-C-93 section 1 stats (combat.json) and the
# percentages join the existing sums; 范围 / 单体 / 持续伤害 and the frost set's 冰系 are tag
# bonuses HeroSkills adds to the cast's dmg_bonus; sets and legends add rules HeroSkills reads.

const OPS_KEEP := 64
const WHITE := 0
const BLUE := 1
const YELLOW := 2
const GREEN := 3
const ORANGE := 4

static func cfg(data: Dictionary) -> Dictionary:
    return data.get("gear", {})

# test_off: a test seam like Unlocks.all_open, never set by the game. Engine tests whose subject is
# the old three-slot gear, the workshop or the first clear badges (all still there behind the
# switch) set it, so they keep checking that path now that gear.json ships the switch on (KES-C-100).
static var test_off := false

# The switch: the new gear is in play (gear.json enabled; on since KES-C-100).
static func on(data: Dictionary) -> bool:
    return not test_off and bool(cfg(data).get("enabled", false))

static func q_count(data: Dictionary) -> int:
    return cfg(data).get("qualities", []).size()

static func quality_name(data: Dictionary, q: int) -> String:
    var qs: Array = cfg(data).get("qualities", [])
    return str(qs[q].name) if q >= 0 and q < qs.size() else ""

static func type_def(data: Dictionary, t: String) -> Dictionary:
    return cfg(data).get("types", {}).get(t, {})

static func affix_def(data: Dictionary, id: String) -> Dictionary:
    return cfg(data).get("affixes", {}).get(id, {})

static func two_hand(data: Dictionary, item: Dictionary) -> bool:
    return int(type_def(data, str(item.get("type", ""))).get("hands", 1)) == 2

static func fresh_gear() -> Dictionary:
    return {"items": {}, "bag": [], "stash": [], "worn": {}, "next": 1, "pity": {},
        "market": {"level": 0, "seq": 0, "free": false, "shelf": []}}

# ---- rolling ----

static func _pick(rng: RandomNumberGenerator, odds: Array) -> int:
    var total := 0.0
    for w in odds:
        total += float(w)
    var x := rng.randf() * total
    for i in range(odds.size()):
        x -= float(odds[i])
        if x < 0.0 and float(odds[i]) > 0.0:
            return i
    for i in range(odds.size() - 1, -1, -1):
        if float(odds[i]) > 0.0:
            return i
    return 0

static func _weighted(rng: RandomNumberGenerator, pairs: Array):
    return pairs[_pick(rng, pairs.map(func(p): return p[1]))][0]

# The [lo, hi] of a range row ({l1, l10}) at level: linear between the two ends, on past 10.
static func range_at(row: Dictionary, level: int) -> Array:
    var f := float(level - 1) / 9.0
    return [float(row.l1[0]) + (float(row.l10[0]) - float(row.l1[0])) * f,
        float(row.l1[1]) + (float(row.l10[1]) - float(row.l1[1])) * f]

static func round_to(v: float, dec: int) -> float:
    if dec <= 0:
        return float(roundi(v))
    var p := pow(10.0, dec)
    return roundf(v * p) / p

# A rolled number as it is saved: whole numbers as int (so a reloaded item equals the one rolled),
# the rest as float.
static func _out(v: float, dec: int):
    return roundi(v) if dec <= 0 else v

# A value in [lo, hi]: integers between the rounded ends, decimals rounded to dec places. upper:
# only the upper half (lo moves to the middle; hi is always the strong end, negatives included).
static func roll_value(rng: RandomNumberGenerator, r: Array, dec: int, upper := false) -> float:
    var lo := float(r[0])
    var hi := float(r[1])
    if upper:
        lo = (lo + hi) * 0.5
    if dec <= 0:
        var a := roundi(lo)
        var b := roundi(hi)
        return float(rng.randi_range(mini(a, b), maxi(a, b)))
    return round_to(rng.randf_range(lo, hi), dec)

static func base_value(data: Dictionary, b: Array, level: int, roll: float, legend: bool, stat: String) -> float:
    var v := (float(b[0]) + float(b[1]) * (level - 1)) * roll
    if legend:
        v *= float(cfg(data).get("legend_base_mult", 1.0))
    return round_to(v, int(cfg(data).get("base_dec", {}).get(stat, 0)))

# Lean for a drop: team_lean of the time one of the given classes' (the team), else either.
static func roll_lean(rng: RandomNumberGenerator, data: Dictionary, classes: Array) -> String:
    var c := cfg(data)
    var leans: Array = c.get("leans", ["phys", "spell"])
    var known: Array = classes.filter(func(k): return c.get("class_lean", {}).has(str(k)))
    if not known.is_empty() and rng.randf() < float(c.get("team_lean", 0.6)):
        return str(c.class_lean[str(known[rng.randi_range(0, known.size() - 1)])])
    return str(leans[rng.randi_range(0, leans.size() - 1)])

# A type for slot and lean: main hands first (main_one_hand), then the types of that lean (a type
# with no lean fits both); none of that lean (feet, ring): any of the slot.
static func pick_type(rng: RandomNumberGenerator, data: Dictionary, slot: String, lean: String) -> String:
    var types: Dictionary = cfg(data).get("types", {})
    var pool: Array = []
    for t in types:
        if str(types[t].slot) == slot:
            pool.append(str(t))
    if slot == "main":
        var hands := 1 if rng.randf() < float(cfg(data).get("main_one_hand", 0.6)) else 2
        pool = pool.filter(func(t): return int(types[t].get("hands", 1)) == hands)
    var fit: Array = pool.filter(func(t): return str(types[t].get("lean", "")) in ["", lean])
    if fit.is_empty():
        fit = pool
    return str(fit[rng.randi_range(0, fit.size() - 1)]) if not fit.is_empty() else ""

# The affixes slot can roll (the table's slots), with their weights for lean (off_lean on the
# other lean's kind), leaving out those in skip.
static func affix_pool(data: Dictionary, slot: String, lean: String, skip: Array) -> Array:
    var c := cfg(data)
    var out: Array = []
    for id in c.get("affixes", {}):
        var a: Dictionary = c.affixes[id]
        if not a.slots.has(slot) or skip.has(id):
            continue
        var w := float(a.get("weight", 1.0))
        var k := str(a.get("kind", ""))
        if k != "" and lean != "" and k != lean:
            w *= float(c.get("off_lean", 0.25))
        out.append([str(id), w])
    return out

static func affix_range(data: Dictionary, id: String, level: int, hands: int) -> Array:
    var a := affix_def(data, id)
    var r := range_at(a, level)
    if hands == 2 and bool(a.get("two_hand", false)):
        var m := float(cfg(data).get("two_hand_mult", 1.6))
        r = [r[0] * m, r[1] * m]
    return r

# One item. spec: level, q, and optionally slot (a set piece or legend then fits that slot when
# one does), lean, set, legend, prefer (KES-C-141: the stage's preferred legends, stage_legends).
# classes: the team's classes for the lean roll.
static func roll_item(rng: RandomNumberGenerator, data: Dictionary, spec: Dictionary, classes: Array = []) -> Dictionary:
    var c := cfg(data)
    var level := maxi(1, int(spec.get("level", 1)))
    var q := clampi(int(spec.get("q", WHITE)), WHITE, ORANGE)
    var want_slot := str(spec.get("slot", ""))
    var it := {"level": level, "q": q, "affixes": [], "fixed": [], "lock": false, "new": true}
    var t := ""
    var lean := ""
    var name := ""
    var fixed_rows: Array = []     # [affix, range]
    if q == GREEN:
        var sets: Array = c.get("sets", {}).keys()
        var choice: Array = []
        for sid in sets:
            for i in range(c.sets[sid].parts.size()):
                var pt: Dictionary = c.sets[sid].parts[i]
                if (want_slot == "" or str(type_def(data, str(pt.type)).slot) == want_slot) \
                        and (str(spec.get("set", "")) in ["", str(sid)]):
                    choice.append([str(sid), i])
        if choice.is_empty():
            q = YELLOW
        else:
            # A set first (equally likely), then one of its parts (equally likely).
            var sids: Array = []
            for ch in choice:
                if not sids.has(ch[0]):
                    sids.append(ch[0])
            var sid: String = sids[rng.randi_range(0, sids.size() - 1)]
            var parts: Array = choice.filter(func(ch): return ch[0] == sid)
            var pick: Array = parts[rng.randi_range(0, parts.size() - 1)]
            var part: Dictionary = c.sets[sid].parts[int(pick[1])]
            t = str(part.type)
            lean = str(c.sets[sid].get("lean", ""))
            name = str(part.name)
            it["set"] = sid
            it["part"] = int(pick[1])
            fixed_rows.append([str(part.fixed), affix_range(data, str(part.fixed), level, int(type_def(data, t).get("hands", 1)))])
    if q == ORANGE:
        var ids: Array = []
        for lid in c.get("legends", {}):
            var lt := str(c.legends[lid].type)
            if (want_slot == "" or str(type_def(data, lt).slot) == want_slot) and str(spec.get("legend", "")) in ["", str(lid)]:
                ids.append(str(lid))
        if ids.is_empty():
            q = YELLOW
        else:
            var pref: Array = spec.get("prefer", [])
            var lid2: String
            if pref.is_empty():
                lid2 = ids[rng.randi_range(0, ids.size() - 1)]
            else:
                # KES-C-141 每关偏好掉落: the stage's legends weigh legend_prefer (x3), the rest 1; which
                # orange it is, never whether it is one.
                var pw := float(c.get("legend_prefer", 1.0))
                lid2 = str(_weighted(rng, ids.map(func(x): return [x, pw if pref.has(x) else 1.0])))
            var lg: Dictionary = c.legends[lid2]
            t = str(lg.type)
            lean = str(lg.get("lean", ""))
            if lean == "":
                # KES-C-141: a legend for anyone (寻宝者之戒, 神龛行者) takes a lean like an ordinary piece of
                # its slot, so its random affixes suit the team.
                lean = str(spec.get("lean", "")) if str(spec.get("lean", "")) != "" else roll_lean(rng, data, classes)
            name = str(lg.name)
            it["legend"] = lid2
            for f in lg.get("fixed", []):
                fixed_rows.append([str(f.affix), range_at(f, level)])
    it.q = q
    if t == "":
        var slots: Array = c.get("slots", [])
        var slot := want_slot if want_slot != "" else str(slots[rng.randi_range(0, slots.size() - 1)])
        lean = str(spec.get("lean", ""))
        if lean == "":
            lean = roll_lean(rng, data, classes)
        t = pick_type(rng, data, slot, lean)
        var tl := str(type_def(data, t).get("lean", ""))
        if tl != "":
            lean = tl      # a weapon's (or typed armour's) lean is its type's
    var td := type_def(data, t)
    var hands := int(td.get("hands", 1))
    it["type"] = t
    it["slot"] = str(td.slot)
    it["lean"] = lean
    var base := {}
    var br: Array = c.get("base_roll", [1.0, 1.0])
    for st in td.get("base", {}):
        base[str(st)] = _out(base_value(data, td.base[st], level, rng.randf_range(float(br[0]), float(br[1])), q == ORANGE, str(st)),
            int(c.get("base_dec", {}).get(str(st), 0)))
    it["base"] = base
    var taken: Array = []
    for fr in fixed_rows:
        var ad := affix_def(data, str(fr[0]))
        it.fixed.append([str(fr[0]), _out(roll_value(rng, fr[1], int(ad.get("dec", 0))), int(ad.get("dec", 0)))])
        taken.append(str(fr[0]))
    var qd: Dictionary = c.qualities[q]
    var n := int(_weighted(rng, qd.get("affixes", [[0, 1.0]])))
    var upper := bool(qd.get("upper_half", false))
    for k in range(n):
        var pool := affix_pool(data, str(td.slot), lean, taken)
        if pool.is_empty():
            break
        var aid := str(_weighted(rng, pool))
        taken.append(aid)
        var ad2 := affix_def(data, aid)
        it.affixes.append([aid, _out(roll_value(rng, affix_range(data, aid, level, hands), int(ad2.get("dec", 0)), upper), int(ad2.get("dec", 0)))])
    if name == "":
        match q:
            BLUE:
                var first: String = it.affixes[0][0] if not it.affixes.is_empty() else ""
                name = str(affix_def(data, first).get("prefix", "")) + str(td.name)
            YELLOW:
                var a1: Array = c.get("rare_first", [""])
                var a2: Array = c.get("rare_second", [""])
                name = "%s%s · %s" % [a1[rng.randi_range(0, a1.size() - 1)], a2[rng.randi_range(0, a2.size() - 1)], td.name]
            _:
                name = str(td.name)
    it["name"] = name
    return it

# ---- stats ----

# What one item adds: {stats {stat: value}, tags {tag: value}} (res_all spread over the four
# resistances; tag affixes are aoe / single / dot).
static func item_stats(data: Dictionary, item: Dictionary) -> Dictionary:
    var out := {"stats": {}, "tags": {}}
    for k in item.get("base", {}):
        out.stats[str(k)] = float(out.stats.get(str(k), 0.0)) + float(item.base[k])
    for row in item.get("fixed", []) + item.get("affixes", []):
        var a := affix_def(data, str(row[0]))
        if a.is_empty():
            continue
        var v := float(row[1])
        var st := str(a.stat)
        if bool(a.get("tag", false)):
            out.tags[st] = float(out.tags.get(st, 0.0)) + v
        elif st == "res_all":
            for r in cfg(data).get("res_all", []):
                out.stats[str(r)] = float(out.stats.get(str(r), 0.0)) + v
        else:
            out.stats[st] = float(out.stats.get(st, 0.0)) + v
    return out

# What a hero's worn items add in battle: {stats, tags, rules, sets {set: pieces}, legends [id]}.
# Affix sums of cd_mult and dmg_taken stop at caps (出招更快 -25 %, 受到伤害降低 -20 %); set
# bonuses (2 and 4 pieces on the same hero) come on top; legends add their rules.
static func hero_bonus(data: Dictionary, items: Array) -> Dictionary:
    var c := cfg(data)
    var out := {"stats": {}, "tags": {}, "rules": {}, "sets": {}, "legends": []}
    for it in items:
        var s := item_stats(data, it)
        for k in s.stats:
            out.stats[k] = float(out.stats.get(k, 0.0)) + float(s.stats[k])
        for k in s.tags:
            out.tags[k] = float(out.tags.get(k, 0.0)) + float(s.tags[k])
        if it.has("set"):
            out.sets[str(it.set)] = int(out.sets.get(str(it.set), 0)) + 1
        if it.has("legend") and c.get("legends", {}).has(str(it.legend)):
            out.legends.append(str(it.legend))
            out.rules.merge(c.legends[str(it.legend)].get("rules", {}).duplicate(true), true)
    for k in c.get("caps", {}):
        if out.stats.has(k):
            var cap := float(c.caps[k])
            out.stats[k] = maxf(float(out.stats[k]), cap) if cap < 0.0 else minf(float(out.stats[k]), cap)
    for sid in out.sets:
        var bonus: Dictionary = c.get("sets", {}).get(sid, {}).get("bonus", {})
        for need in bonus:
            if int(out.sets[sid]) < int(need):
                continue
            var b: Dictionary = bonus[need]
            for k in b.get("stats", {}):
                out.stats[k] = float(out.stats.get(k, 0.0)) + float(b.stats[k])
            for k in b.get("tags", {}):
                out.tags[k] = float(out.tags.get(k, 0.0)) + float(b.tags[k])
            out.rules.merge(b.get("rules", {}).duplicate(true), true)
    return out

# Adds a bonus's stats to a hero stat table (Heroes.stats) in place: hp is flat max HP (hp_add),
# the rest adds to the stat of the same name.
static func apply_stats(st: Dictionary, bonus: Dictionary):
    for k in bonus.get("stats", {}):
        var v := float(bonus.stats[k])
        if k == "hp":
            st["hp_add"] = float(st.get("hp_add", 0.0)) + v
        else:
            st[k] = float(st.get(k, 0.0)) + v

# The tag bonus a hero's gear gives one cast of ab (skills only, damage only): 范围 for a skill
# whose shape is not single, 单体 for one that is, 持续伤害 for a ring (heal over time) and the
# set's school bonus (school_<school>).
static func tag_bonus(tags: Dictionary, ab: Dictionary) -> float:
    if tags.is_empty():
        return 0.0
    var v := 0.0
    var heal := str(ab.get("school", "")) == "heal" or str(ab.get("effect", "")) in ["heal", "shield"]
    if str(ab.get("kind", "")) == "ring":
        v += float(tags.get("dot", 0.0))
    if heal:
        return v
    v += float(tags.get("single" if is_single(ab) else "aoe", 0.0))
    v += float(tags.get("school_" + str(ab.get("school", "physical")), 0.0))
    return v

static func is_single(ab: Dictionary) -> bool:
    return str(ab.get("shape", "single")) == "single"

# KES-C-138 hook stats (gear.json affixes with hook): what one hero's gear bonus (hero_bonus) gives of
# key (elite_dmg, kill_heal), 0 without it. They ride in bonus.stats like the others; only the battle
# and the drops read them.
static func hook(bonus: Dictionary, key: String) -> float:
    return float(bonus.get("stats", {}).get(key, 0.0))

# KES-C-138: the team's sum of key (find, gold_find) over the fielded heroes' gear bonuses, at most
# gear.json team_caps[key] (寻宝 30 %, 拾取金币 50 %).
static func team_stat(data: Dictionary, bonuses: Array, key: String) -> float:
    var v := 0.0
    for b in bonuses:
        v += hook(b, key)
    var cap = cfg(data).get("team_caps", {}).get(key, null)
    return minf(v, float(cap)) if cap != null else v

# KES-C-138 寻宝: q one quality up with chance find (rolled on rng only when find > 0, so a team
# without it rolls exactly as before); orange stays orange.
static func find_up(rng: RandomNumberGenerator, q: int, find: float) -> int:
    if find <= 0.0 or q >= ORANGE:
        return q
    return q + 1 if rng.randf() < find else q

# KES-C-141: a legend or set rule key as the fielded heroes wear it (寻宝者之戒, 神龛行者 work for the whole
# team): the first hero's params in bonuses that has it, {} when nobody does. Two heroes wearing it do
# not add up.
static func team_rule(bonuses: Array, key: String) -> Dictionary:
    for b in bonuses:
        var r = b.get("rules", {}).get(key, null)
        if r is Dictionary and not r.is_empty():
            return r
    return {}

# ---- profile reads ----

static func g(b: Dictionary) -> Dictionary:
    return b.get("kit", {})

static func item(b: Dictionary, uid: String) -> Dictionary:
    return g(b).get("items", {}).get(uid, {})

static func bag_size(data: Dictionary) -> int:
    return int(cfg(data).get("bag", {}).get("size", 40))

static func stash_size(data: Dictionary) -> int:
    return int(cfg(data).get("bag", {}).get("stash", 10))

static func bag_free(b: Dictionary, data: Dictionary) -> int:
    return bag_size(data) - g(b).get("bag", []).size()

# Where an item is: "bag", "stash", "worn:<hero>" or "".
static func place(b: Dictionary, uid: String) -> String:
    if g(b).get("bag", []).has(uid):
        return "bag"
    if g(b).get("stash", []).has(uid):
        return "stash"
    var w: Dictionary = g(b).get("worn", {})
    for h in w:
        for s in w[h]:
            if str(w[h][s]) == uid:
                return "worn:" + str(h)
    return ""

static func wearer(b: Dictionary, uid: String) -> String:
    var p := place(b, uid)
    return p.substr(5) if p.begins_with("worn:") else ""

static func worn_of(b: Dictionary, hero: String) -> Dictionary:
    return g(b).get("worn", {}).get(hero, {})

static func worn_items(b: Dictionary, hero: String) -> Array:
    var out: Array = []
    var w := worn_of(b, hero)
    for s in cfg_slots_order(w):
        var it := item(b, str(w[s]))
        if not it.is_empty():
            out.append(it)
    return out

static func cfg_slots_order(w: Dictionary) -> Array:
    return w.keys()

# What a battle needs: {hero: [worn items]} of every hero wearing something.
static func loadout(b: Dictionary) -> Dictionary:
    var out := {}
    for h in g(b).get("worn", {}):
        var its := worn_items(b, str(h))
        if not its.is_empty():
            out[str(h)] = its.duplicate(true)
    return out

# ---- prices ----

static func gamble_price(data: Dictionary, t: String, level: int) -> int:
    var m: Dictionary = cfg(data).get("market", {})
    var raw := (float(m.get("base", 100)) + float(m.get("per_level", 40)) * level) * float(type_def(data, t).get("price", 1.0))
    var step := int(m.get("round", 5))
    return roundi(raw / step) * step

static func sell_price(data: Dictionary, it: Dictionary) -> int:
    return int(gamble_price(data, str(it.get("type", "")), int(it.get("level", 1))) / int(cfg(data).get("market", {}).get("sell_div", 5)))

static func refresh_price(data: Dictionary, level: int) -> int:
    var m: Dictionary = cfg(data).get("market", {})
    return int(m.get("refresh_base", 10)) + int(m.get("refresh_per_level", 2)) * level

# ---- placing items (in place on a body being built) ----

# Gives n a new item: the bag while it has room, else the stash; with the stash full a white or
# blue drop (sell_full) turns into its sell price in coins, yellow and up stay in the stash over
# its size. Returns {uid, to ("bag", "stash", "sold"), coins, name, q, level, slot, type}.
static func give(n: Dictionary, it: Dictionary, data: Dictionary, sell_full := true) -> Dictionary:
    var gr: Dictionary = n.kit
    var uid := "g%d" % int(gr.get("next", 1))
    gr.next = int(gr.get("next", 1)) + 1
    var x: Dictionary = it.duplicate(true)
    x["uid"] = uid
    x["new"] = true
    var to := "bag"
    var coins := 0
    if gr.bag.size() < bag_size(data):
        gr.bag.append(uid)
    elif gr.stash.size() < stash_size(data) or int(x.q) > BLUE or not sell_full:
        to = "stash"
        gr.stash.append(uid)
    else:
        to = "sold"
        coins = sell_price(data, x)
        n.wallet.coins = int(n.wallet.coins) + coins
    if to != "sold":
        gr.items[uid] = x
    return {"uid": uid, "to": to, "coins": coins, "name": str(x.name), "q": int(x.q), "level": int(x.level),
        "slot": str(x.slot), "type": str(x.type)}

# ---- KES-C-139 结算时自动卖 (design KES-C-134 v2 section 4, plan F-A) ----

# The modes of 结算时自动卖 in the order 设置 cycles them (gear.json bag.auto_sell): [{id, q}].
static func auto_sell_modes(data: Dictionary) -> Array:
    return cfg(data).get("bag", {}).get("auto_sell", {}).get("modes", [])

static func auto_sell_default(data: Dictionary) -> String:
    return str(cfg(data).get("bag", {}).get("auto_sell", {}).get("default", "off"))

static func auto_sell_ids(data: Dictionary) -> Array:
    return auto_sell_modes(data).map(func(m): return str(m.get("id", "")))

# The qualities mode sells (white and blue only, whatever the table says); [] for off or a mode not in the table.
static func auto_sell_q(data: Dictionary, mode: String) -> Array:
    for m in auto_sell_modes(data):
        if str(m.get("id", "")) == mode:
            return m.get("q", []).map(func(q): return int(q)).filter(func(q): return q <= BLUE)
    return []

# Sells, in n in place, this settlement's new items (receipts: give() receipts of the chest and the
# finds) of qualities that are still in the bag or stash, unless their uid is in keep (better for a
# hero) or locked: each gone from the kit, its price into the wallet, its receipt turned into a sold
# one ({to "sold", coins, auto true}) like a white or blue over a full stash. The items the bag held
# before the run are never in receipts, so never sold. Returns the coins.
static func auto_sell(n: Dictionary, receipts: Array, qualities: Array, keep: Array, data: Dictionary) -> int:
    var qs: Array = qualities.map(func(q): return int(q)).filter(func(q): return q <= BLUE)
    var total := 0
    if qs.is_empty():
        return 0
    for r in receipts:
        var u := str(r.get("uid", ""))
        if not str(r.get("to", "")) in ["bag", "stash"] or keep.has(u) or not _loose(n, u):
            continue
        var it := item(n, u)
        if it.is_empty() or not qs.has(int(it.q)) or bool(it.get("lock", false)):
            continue
        var coins := sell_price(data, it)
        _take_out(n, u)
        n.kit.items.erase(u)
        n.wallet.coins = int(n.wallet.coins) + coins
        r["to"] = "sold"
        r["coins"] = coins
        r["auto"] = true
        total += coins
    return total

static func _take_out(n: Dictionary, uid: String):
    n.kit.bag.erase(uid)
    n.kit.stash.erase(uid)
    var w: Dictionary = n.kit.worn
    for h in w.keys():
        for s in w[h].keys():
            if str(w[h][s]) == uid:
                w[h].erase(s)
        if w[h].is_empty():
            w.erase(h)

# ---- chests ----

static func stage_info(data: Dictionary, stage: String) -> Dictionary:
    return cfg(data).get("stages", {}).get(stage, {})

static func stage_cap(data: Dictionary, stage: String) -> int:
    return int(stage_info(data, stage).get("cap", 0))

static func is_boss_stage(data: Dictionary, stage: String) -> bool:
    return bool(stage_info(data, stage).get("boss", false))

# KES-C-142: the chests row a stage's chest, elites and props roll quality on (gear.json stages chest,
# the nightmare stages' "nightmare"), "" for the default rows (normal, replay).
static func stage_chest(data: Dictionary, stage: String) -> String:
    var row := str(stage_info(data, stage).get("chest", ""))
    return row if cfg(data).get("chests", {}).has(row) else ""

# KES-C-141 每关偏好掉落: the legends stage prefers (gear.json stages legends), [] for none. Shown nowhere.
static func stage_legends(data: Dictionary, stage: String) -> Array:
    return Array(stage_info(data, stage).get("legends", [])).map(func(x): return str(x))

# A drop's level: the cap minus 0 / 1 / 2 (level_roll), at least 1.
static func drop_level(rng: RandomNumberGenerator, data: Dictionary, cap: int) -> int:
    return maxi(1, cap - int(_weighted(rng, cfg(data).get("level_roll", [[0, 1.0]]))))

static func team_classes(data: Dictionary, ids: Array) -> Array:
    var out: Array = []
    for id in ids:
        if id == null:
            continue
        var k := str(data.get("classes", {}).get("heroes", {}).get(str(id), {}).get("class", ""))
        if k != "":
            out.append(k)
    return out

# The chest of a won run of stage (plan A, gear.json chests), booked into n in place: a normal
# chest (1 item) for an ordinary stage; a boss stage's first victory gives the boss chest (the
# first item yellow or better at the stage cap, the second as a normal chest), a boss stage
# replay 1 item on the replay odds with the pity (pity runs in a row without yellow+ make the
# next one yellow). Random from profile_id and run_id only, so the same run always rolls the
# same chest. Returns {kind ("" none, "normal", "boss", "replay"), items [give() receipts]}.
static func book_chest(n: Dictionary, run_id: String, stage: String, win: bool, first_win: bool, ids: Array,
        data: Dictionary) -> Dictionary:
    var cap := stage_cap(data, stage)
    if not win or cap <= 0 or cfg(data).is_empty():
        return {"kind": "", "items": []}
    var ch: Dictionary = cfg(data).chests
    var rng := RandomNumberGenerator.new()
    rng.seed = hash("%s/%s/chest" % [str(n.get("profile_id", "")), run_id])
    var classes := team_classes(data, ids)
    var specs: Array = []
    var kind := "normal"
    var pref := stage_legends(data, stage)
    var row := stage_chest(data, stage)     # KES-C-142: a nightmare stage's own row instead of normal / replay
    if is_boss_stage(data, stage) and first_win:
        kind = "boss"
        specs.append({"level": cap, "q": _pick(rng, ch.boss.floor)})
        specs.append({"level": drop_level(rng, data, cap), "q": _pick(rng, ch[row if row != "" else str(ch.boss.get("extra", "normal"))].odds)})
    elif is_boss_stage(data, stage):
        kind = "replay"
        var q := _pick(rng, ch[row].odds if row != "" else ch.replay.odds)
        var miss := int(n.kit.pity.get(stage, 0))
        var pq := int(ch.replay.get("pity_quality", YELLOW))
        if q < pq and miss + 1 >= int(ch.replay.get("pity", 0)) and int(ch.replay.get("pity", 0)) > 0:
            q = pq
        n.kit.pity[stage] = 0 if q >= pq else miss + 1
        specs.append({"level": drop_level(rng, data, cap), "q": q})
    else:
        specs.append({"level": drop_level(rng, data, cap), "q": _pick(rng, ch[row].odds if row != "" else ch.normal.odds)})
    var out: Array = []
    for sp in specs:
        sp["prefer"] = pref
        out.append(give(n, roll_item(rng, data, sp, classes), data))
    return {"kind": kind, "items": out}

# KES-C-132 (the shape KES-C-130 gives it, PM C-132#7: the one way in for drops found in a run): the run's
# own drops booked into n in place on any outcome, after the chest. A drop {key, kind, item} (KES-C-132:
# picked up from the ground, rolled in the run so it showed with its name and quality) is given as it
# is; a drop {key, kind, odds (a chests row, "normal"), up (qualities raised, at most orange), find (KES-C-138
# 寻宝: the team's chance of one quality more, only there when it had some)} (KES-C-130: an elite's) rolls
# one item at the stage's level (drop_level) on its own stream (profile_id, run_id and the drop's key), so
# the same run always books the same items. Each goes through give() (bag, stash, then a white or blue
# over a full stash sold for coins). Returns the give() receipts, each with its key and kind.
# KES-C-140: an elite's drop rolled in the run already (roll_drop, on the ground) comes with its item.
static func book_drops(n: Dictionary, run_id: String, stage: String, drops: Array, ids: Array, data: Dictionary) -> Array:
    var out: Array = []
    if drops.is_empty() or cfg(data).is_empty():
        return out
    var classes := team_classes(data, ids)
    for d in drops:
        var it: Dictionary = d.get("item", {})
        if it.is_empty():
            it = roll_drop(str(n.get("profile_id", "")), run_id, stage, d, classes, data)
            if it.is_empty():
                continue
        var r := give(n, it, data)
        r["key"] = str(d.get("key", ""))
        r["kind"] = str(d.get("kind", ""))
        out.append(r)
    return out

# The item of one drop row {key, odds, up, find} (an elite's): at the stage's level on its own stream
# (profile_id, run_id and the row's key), {} when the stage has no drop level or gear is off. The one
# roll for it: the settlement's (book_drops) and, KES-C-140, the run's at the elite's death (DungeonLoot
# elite_drop, the sim given the same profile_id and run_id), so rolling it early gives the same item.
static func roll_drop(profile_id: String, run_id: String, stage: String, d: Dictionary, classes: Array, data: Dictionary) -> Dictionary:
    var cap := stage_cap(data, stage)
    if cap <= 0 or cfg(data).is_empty():
        return {}
    var ch: Dictionary = cfg(data).chests
    var rng := RandomNumberGenerator.new()
    rng.seed = hash("%s/%s/%s/drop" % [profile_id, run_id, str(d.get("key", ""))])
    var name := str(d.get("odds", "normal"))
    if name == "normal" and stage_chest(data, stage) != "":
        name = stage_chest(data, stage)     # KES-C-142: on a nightmare stage "normal" means its own row
    var odds := odds_up(ch.get(name, ch.normal).odds, int(d.get("up", 0)))
    var lv := drop_level(rng, data, cap)
    var q := find_up(rng, _pick(rng, odds), float(d.get("find", 0.0)))     # KES-C-138 寻宝 (the team's, at the kill)
    return roll_item(rng, data, {"level": lv, "q": q, "prefer": stage_legends(data, stage)}, classes)     # KES-C-141 每关偏好掉落

# Quality odds with every quality raised k steps (the top one keeps what would go past it).
static func odds_up(odds: Array, k: int) -> Array:
    var out: Array = []
    out.resize(odds.size())
    out.fill(0.0)
    for q in range(odds.size()):
        var to := mini(q + maxi(0, k), odds.size() - 1)
        out[to] = float(out[to]) + float(odds[q])
    return out

# ---- receipts (spending) ----

static func find_op(b: Dictionary, req: String) -> Dictionary:
    for e in b.get("ops", []):
        if str(e.get("req", "")) == req:
            return e
    return {}

static func _reject(b: Dictionary, code: String, args: Array = []) -> Dictionary:
    return {"ok": false, "body": b, "receipt": {}, "code": code, "args": args, "duplicate": false}

static func _done(n: Dictionary, e: Dictionary) -> Dictionary:
    n.ops.append(e)
    while n.ops.size() > OPS_KEEP:
        n.ops.pop_front()
    return {"ok": true, "body": n, "receipt": e.duplicate(true), "code": "", "args": [], "duplicate": false}

static func _replay(b: Dictionary, req: String) -> Dictionary:
    var op := find_op(b, req)
    if op.is_empty():
        return {}
    return {"ok": true, "body": b, "receipt": op.duplicate(true), "code": "", "args": [], "duplicate": true}

static func _loose(b: Dictionary, uid: String) -> bool:
    var p := place(b, uid)
    return p == "bag" or p == "stash"

# Sells items in the bag or stash (worn ones are taken off first, locked ones never): every coin
# and every item gone in one body. Codes: nothing, unknown, worn, locked.
static func sell(b: Dictionary, req: String, uids: Array, data: Dictionary) -> Dictionary:
    var r := _replay(b, req)
    if not r.is_empty():
        return r
    if uids.is_empty():
        return _reject(b, "nothing")
    var coins := 0
    for u in uids:
        var it := item(b, str(u))
        if it.is_empty():
            return _reject(b, "unknown", [str(u)])
        if not _loose(b, str(u)):
            return _reject(b, "worn", [str(it.name)])
        if bool(it.get("lock", false)):
            return _reject(b, "locked", [str(it.name)])
        coins += sell_price(data, it)
    var n: Dictionary = b.duplicate(true)
    for u in uids:
        _take_out(n, str(u))
        n.kit.items.erase(str(u))
    n.wallet.coins = int(n.wallet.coins) + coins
    return _done(n, {"req": req, "op": "sell", "coins": coins, "items": uids.map(func(u): return str(u))})

# The bag and stash items 一键卖出 would sell for qualities (only those in bag.quick_sell: white,
# blue, yellow; green and orange never), locked ones left out, and (KES-C-139 保留更好的) the uids in
# keep left out (the caller works out which are better for a hero: GearScore.better_any).
static func quick_list(b: Dictionary, qualities: Array, data: Dictionary, keep: Array = []) -> Array:
    var allowed: Array = cfg(data).get("bag", {}).get("quick_sell", [WHITE, BLUE, YELLOW]).map(func(q): return int(q))
    var qs: Array = qualities.filter(func(q): return allowed.has(int(q))).map(func(q): return int(q))
    var out: Array = []
    for u in g(b).get("bag", []) + g(b).get("stash", []):
        var it := item(b, str(u))
        if not it.is_empty() and qs.has(int(it.q)) and not bool(it.get("lock", false)) and not keep.has(str(u)):
            out.append(str(u))
    return out

static func quick_sell(b: Dictionary, req: String, qualities: Array, data: Dictionary, keep: Array = []) -> Dictionary:
    var r := _replay(b, req)
    if not r.is_empty():
        return r
    var list := quick_list(b, qualities, data, keep)
    if list.is_empty():
        return _reject(b, "nothing")
    var res := sell(b, req, list, data)
    if res.ok:
        res.body.ops[-1]["op"] = "quick_sell"
        res.body.ops[-1]["qualities"] = qualities.duplicate()
        res.receipt = res.body.ops[-1].duplicate(true)
    return res

# ---- bag housekeeping (free) ----

# 收进背包: stash items into the bag's free cells, oldest first. Returns the new body (b when
# nothing moved).
static func take_stash(b: Dictionary, data: Dictionary) -> Dictionary:
    if g(b).get("stash", []).is_empty() or bag_free(b, data) <= 0:
        return b
    var n: Dictionary = b.duplicate(true)
    while not n.kit.stash.is_empty() and n.kit.bag.size() < bag_size(data):
        n.kit.bag.append(n.kit.stash.pop_front())
    return n

static func seen(b: Dictionary, uids: Array) -> Dictionary:
    var n := b
    for u in uids:
        var it := item(b, str(u))
        if bool(it.get("new", false)):
            if is_same(n, b):
                n = b.duplicate(true)
            n.kit.items[str(u)].new = false
    return n

static func set_lock(b: Dictionary, uid: String, on: bool) -> Dictionary:
    var it := item(b, uid)
    if it.is_empty() or bool(it.get("lock", false)) == on:
        return b
    var n: Dictionary = b.duplicate(true)
    n.kit.items[uid].lock = on
    return n

# ---- wearing (free) ----

static func _res(ok: bool, body: Dictionary, code := "", args: Array = [], extra := {}) -> Dictionary:
    var r := {"ok": ok, "body": body, "code": code, "args": args}
    r.merge(extra, true)
    return r

# Puts item uid on hero (any owned hero, no level or class gate). It comes from the bag, the stash
# or another hero (taken off them: "from"). What it pushes out goes to the bag: the item in its
# slot, the off hand for a two-handed weapon, a two-handed weapon for an off hand. Codes: unknown,
# not_owned, unique (an orange of the same name on another slot), bag_full (what comes off has no bag
# cell; nothing changes). Returns {ok, body, code, args, from, back [uids]}.
static func equip(b: Dictionary, hero: String, uid: String, data: Dictionary) -> Dictionary:
    var it := item(b, uid)
    if it.is_empty():
        return _res(false, b, "unknown", [uid])
    if not b.get("heroes", {}).get("owned", {}).has(hero):
        return _res(false, b, "not_owned", [hero])
    var w := worn_of(b, hero)
    var slot := str(it.slot)
    if str(w.get(slot, "")) == uid:
        return _res(true, b, "", [], {"from": "", "back": []})
    if it.has("legend"):
        for s in w:
            if s != slot and str(item(b, str(w[s])).get("legend", "")) == str(it.legend):
                return _res(false, b, "unique", [str(it.name)])
    var back: Array = []
    if w.has(slot):
        back.append(str(w[slot]))
    if two_hand(data, it) and w.has("off"):
        back.append(str(w.off))
    if slot == "off" and w.has("main") and two_hand(data, item(b, str(w.main))):
        back.append(str(w.main))
    var from := wearer(b, uid)
    var frees := 1 if place(b, uid) == "bag" else 0
    if back.size() - frees > bag_free(b, data):
        return _res(false, b, "bag_full")
    var n: Dictionary = b.duplicate(true)
    _take_out(n, uid)
    for u in back:
        _take_out(n, u)
        n.kit.bag.append(u)
    if not n.kit.worn.has(hero):
        n.kit.worn[hero] = {}
    n.kit.worn[hero][slot] = uid
    n.kit.items[uid].new = false
    return _res(true, n, "", [], {"from": from, "back": back})

static func unequip(b: Dictionary, hero: String, slot: String, data: Dictionary) -> Dictionary:
    var uid := str(worn_of(b, hero).get(slot, ""))
    if uid == "":
        return _res(false, b, "nothing")
    if bag_free(b, data) <= 0:
        return _res(false, b, "bag_full")
    var n: Dictionary = b.duplicate(true)
    _take_out(n, uid)
    n.kit.bag.append(uid)
    return _res(true, n, "", [], {"back": [uid]})

# A simple ranking (quality, then level, then the number of affixes): the market's 卖出 grid order.
# KES-C-137: no longer what 一键换装 goes by (it put a wand on a warrior); that is the 装备分.
static func score(it: Dictionary) -> int:
    if it.is_empty():
        return -1
    return int(it.q) * 10000 + int(it.level) * 100 + it.get("affixes", []).size() + it.get("fixed", []).size()

# 一键换装 (KES-C-137): by the 装备分 of src/meta/gear_score.gd (the hero's class, sets and legends
# counted; one-hander plus off hand weighed against a two-hander; locked items stay where they are).
# Loaded when called: gear_score.gd preloads this file. Returns {ok, body, changes [{slot, uid,
# name}], code ("nothing_better", "bag_full")}.
static func auto_equip(b: Dictionary, hero: String, data: Dictionary) -> Dictionary:
    return load("res://src/meta/gear_score.gd").auto_equip(b, hero, data)

# ---- market (plan A) ----

# Open with the switch on once gear.json market.stage (1-2) is cleared.
static func market_open(b: Dictionary, data: Dictionary) -> bool:
    var st := str(cfg(data).get("market", {}).get("stage", ""))
    return on(data) and (st == "" or bool(b.get("stages", {}).get(st, {}).get("first", false)))

# The shelf level: the highest stage cap among the stages cleared (1-5 cleared: 10).
static func market_level(b: Dictionary, data: Dictionary) -> int:
    var lv := 0
    for s in b.get("stages", {}):
        if bool(b.stages[s].get("first", false)):
            lv = maxi(lv, stage_cap(data, str(s)))
    return lv

# A new shelf of shelf unknown items at the market level on n in place: each one's quality on the
# market odds (no white), a set piece or legend then picks its own slot; at least one weapon and
# one piece of jewellery (an ordinary item is rolled again in that slot, its quality kept, so the
# public odds hold). Random from profile_id and the shelf number.
static func _new_shelf(n: Dictionary, data: Dictionary):
    var m: Dictionary = cfg(data).market
    var mk: Dictionary = n.kit.market
    mk.seq = int(mk.get("seq", 0)) + 1
    mk.level = market_level(n, data)
    var rng := RandomNumberGenerator.new()
    rng.seed = hash("%s/market/%d" % [str(n.get("profile_id", "")), int(mk.seq)])
    var classes := team_classes(data, [n.get("team", {}).get("lead")] + Array(n.get("team", {}).get("aids", [])))
    var items: Array = []
    for i in range(int(m.get("shelf", 6))):
        items.append(roll_item(rng, data, {"level": int(mk.level), "q": _pick(rng, m.odds)}, classes))
    var needs: Array = [m.get("weapon", ["main"]), m.get("jewelry", ["neck", "ring"])]
    var special: Array = needs[0] + needs[1]
    for need in needs:
        if items.any(func(x): return need.has(str(x.slot))):
            continue
        var at := -1
        for i in range(items.size()):
            if not special.has(str(items[i].slot)) and int(items[i].q) <= YELLOW:
                at = i
                break
        if at < 0:
            # KES-C-138: no ordinary piece outside the weapon and jewellery slots (they were all set pieces
            # or legends, or there were none): a spare ordinary piece of the other kind, so it still has one.
            for i in range(items.size()):
                var sl := str(items[i].slot)
                var group: Array = needs[0] if needs[0].has(sl) else needs[1]
                if int(items[i].q) <= YELLOW and not need.has(sl) and items.filter(func(x): return group.has(str(x.slot))).size() > 1:
                    at = i
                    break
        if at >= 0:
            items[at] = roll_item(rng, data, {"level": int(mk.level), "q": int(items[at].q),
                "slot": str(need[rng.randi_range(0, need.size() - 1)])}, classes)
    mk.shelf = []
    for x in items:
        mk.shelf.append({"item": x, "price": gamble_price(data, str(x.type), int(x.level)), "sold": false})

# The body with a shelf at the current market level (a new one when there is none or the level
# has risen since), b itself when nothing changes or the market is still closed.
static func ensure_shelf(b: Dictionary, data: Dictionary) -> Dictionary:
    if not market_open(b, data):
        return b
    var mk: Dictionary = g(b).get("market", {})
    if not mk.get("shelf", []).is_empty() and int(mk.get("level", 0)) == market_level(b, data):
        return b
    var n: Dictionary = b.duplicate(true)
    _new_shelf(n, data)
    return n

# What the shelf shows before buying: slot, type, lean and price (quality and affixes hidden).
static func shelf_view(b: Dictionary, data: Dictionary) -> Array:
    var out: Array = []
    for e in g(b).get("market", {}).get("shelf", []):
        out.append({"slot": str(e.item.slot), "type": str(e.item.type), "lean": str(e.item.lean),
            "name": str(type_def(data, str(e.item.type)).get("name", "")), "level": int(e.item.level),
            "price": int(e.price), "sold": bool(e.sold)})
    return out

# 刷新: a new shelf for refresh_price (free once after each victory, not saved up). Codes: locked,
# coins.
static func refresh(b: Dictionary, req: String, data: Dictionary) -> Dictionary:
    var r := _replay(b, req)
    if not r.is_empty():
        return r
    if not market_open(b, data):
        return _reject(b, "locked")
    var free := bool(g(b).get("market", {}).get("free", false))
    var price := 0 if free else refresh_price(data, market_level(b, data))
    if int(b.wallet.coins) < price:
        return _reject(b, "coins", [price])
    var n: Dictionary = b.duplicate(true)
    n.wallet.coins = int(n.wallet.coins) - price
    n.kit.market.free = false
    _new_shelf(n, data)
    return _done(n, {"req": req, "op": "refresh", "coins": -price, "free": free})

# 买下 shelf item i: the coins go and the item comes (bag, or the stash, never sold off) in the
# same body. Codes: locked, unknown, sold, coins.
static func buy(b: Dictionary, req: String, i: int, data: Dictionary) -> Dictionary:
    var r := _replay(b, req)
    if not r.is_empty():
        return r
    if not market_open(b, data):
        return _reject(b, "locked")
    var shelf: Array = g(b).get("market", {}).get("shelf", [])
    if i < 0 or i >= shelf.size():
        return _reject(b, "unknown", [i])
    if bool(shelf[i].sold):
        return _reject(b, "sold")
    var price := int(shelf[i].price)
    if int(b.wallet.coins) < price:
        return _reject(b, "coins", [price])
    var n: Dictionary = b.duplicate(true)
    n.wallet.coins = int(n.wallet.coins) - price
    var got := give(n, n.kit.market.shelf[i].item, data, false)
    n.kit.market.shelf[i].sold = true
    return _done(n, {"req": req, "op": "buy", "coins": -price, "index": i, "item": got})

# ---- the old gear into coins (KES-C-99, with the switch on) ----

const CONVERT_REQ := "convert-gear"

# True when the body still has old gear or scrap to turn into coins and has not been converted.
# KES-C-100 (review V-332 #3): "converted" is kit.converted, kept for good; ops keeps only the last
# OPS_KEEP receipts, so the convert-gear receipt alone is only read for files converted before it.
static func needs_convert(b: Dictionary, data: Dictionary) -> bool:
    if not on(data) or bool(g(b).get("converted", false)) or not find_op(b, CONVERT_REQ).is_empty():
        return false
    var v := old_value(b, data)
    return int(v.copies) > 0 or int(v.scrap) > 0

# The old gear (every copy of gear.stock, worn or not) and the scrap become coins (old_value) in a
# copy of b: gear {stock, worn} and scrap emptied, the kit kept, receipt convert-gear {coins,
# scrap, copies} in ops and kit.converted set (KES-C-100). Once per profile.
static func convert(b: Dictionary, data: Dictionary) -> Dictionary:
    var n: Dictionary = b.duplicate(true)
    var v := old_value(b, data)
    n.wallet.coins = int(n.wallet.get("coins", 0)) + int(v.coins)
    if n.wallet.has("scrap"):
        n.wallet.scrap = 0
    n.gear = {"stock": {}, "worn": {}}
    if not (n.get("kit") is Dictionary):
        n.kit = fresh_gear()
    n.kit["converted"] = true
    if not (n.get("ops") is Array):
        n.ops = []
    n.ops.append({"req": CONVERT_REQ, "op": "convert", "coins": int(v.coins), "scrap": int(v.scrap), "copies": int(v.copies)})
    return n

# The coins the old gear and scrap are worth (gear.json convert): scrap x convert.scrap, plus
# every old copy (worn or not) by its old quality (white, green, blue, purple, gold).
static func old_value(old: Dictionary, data: Dictionary) -> Dictionary:
    var cv: Dictionary = cfg(data).get("convert", {})
    var scrap := int(old.get("wallet", {}).get("scrap", 0))
    var copies := 0
    var coins := scrap * int(cv.get("scrap", 0))
    var stock = old.get("gear", {}).get("stock", {})
    if stock is Dictionary:
        var rates: Array = cv.get("copy", [])
        for id in stock:
            var row = stock[id]
            if not (row is Array):
                continue
            for q in range(row.size()):
                var k := int(row[q])
                copies += k
                coins += k * int(rates[mini(q, rates.size() - 1)]) if not rates.is_empty() else 0
    return {"coins": coins, "scrap": scrap, "copies": copies}

# ---- checks ----

static func _count(v) -> bool:
    return (v is float or v is int) and float(v) >= 0 and float(v) == floorf(float(v)) and float(v) < 1e15

static func _num(v) -> bool:
    return v is float or v is int

static func _item_bad(it) -> String:
    if not (it is Dictionary):
        return ""
    for k in ["type", "slot", "name", "lean"]:
        if not (it.get(k) is String):
            return "." + k
    if not _count(it.get("level")) or int(it.level) < 1 or not _count(it.get("q")) or int(it.q) > ORANGE:
        return ".level"
    if not (it.get("base") is Dictionary) or not it.base.values().all(func(v): return _num(v)):
        return ".base"
    for k in ["affixes", "fixed"]:
        if not (it.get(k) is Array):
            return "." + k
        for row in it[k]:
            if not (row is Array) or row.size() != 2 or not (row[0] is String) or not _num(row[1]):
                return "." + k
    if not (it.get("lock") is bool) or not (it.get("new") is bool):
        return ".lock"
    return ""

# Shape check of the body's kit; "" or the first bad field.
static func check(b: Dictionary) -> String:
    var gr = b.get("kit")
    if not (gr is Dictionary) or not (gr.get("items") is Dictionary):
        return "kit"
    for k in ["bag", "stash"]:
        if not (gr.get(k) is Array) or not gr[k].all(func(u): return u is String):
            return "kit." + k
    if not (gr.get("worn") is Dictionary) or not _count(gr.get("next")) or not (gr.get("pity") is Dictionary):
        return "kit.worn"
    if gr.has("converted") and not (gr.converted is bool):
        return "kit.converted"
    var seen_u := {}
    for u in gr.bag + gr.stash:
        if seen_u.has(u) or not gr.items.has(u):
            return "kit.bag." + str(u)
        seen_u[u] = true
    for h in gr.worn:
        if not (gr.worn[h] is Dictionary):
            return "kit.worn." + str(h)
        for s in gr.worn[h]:
            var u = gr.worn[h][s]
            if not (u is String) or seen_u.has(u) or not gr.items.has(u) or str(gr.items[u].get("slot", "")) != str(s):
                return "kit.worn.%s.%s" % [h, s]
            seen_u[u] = true
    for u in gr.items:
        if not seen_u.has(u):
            return "kit.items." + str(u)
        var bad := _item_bad(gr.items[u])
        if bad != "":
            return "kit.items.%s%s" % [u, bad]
    for s in gr.pity:
        if not _count(gr.pity[s]):
            return "kit.pity"
    var mk = gr.get("market")
    if not (mk is Dictionary) or not _count(mk.get("level")) or not _count(mk.get("seq")) or not (mk.get("free") is bool) \
            or not (mk.get("shelf") is Array):
        return "kit.market"
    for e in mk.shelf:
        if not (e is Dictionary) or _item_bad(e.get("item")) != "" or not (e.get("item") is Dictionary) or not _count(e.get("price")) \
                or not (e.get("sold") is bool):
            return "kit.market.shelf"
    return ""

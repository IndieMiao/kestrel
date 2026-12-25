extends RefCounted
# K06b growth rules, what is left of them after KES-C-99: the battle loadout (each hero's level,
# stars, tree and worn gear), the hero stars (KES-C-61) and the spending receipts Heroes uses.
# KES-C-99 (design KES-C-95 v2, plan A): forging, merging, dismantling, scrap and the old three
# slot gear (weapon, armor, badge; white..gold copies per template) are gone; gear is
# src/meta/gear.gd (chests, bag, market, eight slots). KES-C-101: the team level and the KES-C-77
# talent tree (三翼星盘) are gone; each hero's level, XP and skill tree are src/meta/heroes.gd.
#
# A spending transaction takes a request ID and returns {ok, body, receipt, code, args, duplicate}:
#   - ok false: nothing changed, body is the input; code names the reason, args fill the text.
#   - ok true: body is a new deep copy with the cost taken and the thing given in the same body,
#     so one commit holds both (SAVE-01: never paid without it, never twice). The receipt is
#     appended to body.ops.
#   - a request ID already in body.ops returns the stored receipt and the body unchanged.
const Gear = preload("res://src/meta/gear.gd")
const OPS_KEEP := 64

# What a new battle starts with (BattleSim options). gear: {hero: [worn items]} (KES-C-99; the
# battle only reads its fielded heroes). KES-C-61: stars ({hero ID: n}) of every owned hero.
# KES-C-101: heroes {id: level, stars, tree points, skill slots} (Heroes.loadout_of).
static func loadout(b: Dictionary, data: Dictionary) -> Dictionary:
    var stars := {}
    var heroes := {}
    var hs = load("res://src/meta/heroes.gd")      # (heroes.gd preloads this file)
    for id in b.get("heroes", {}).get("owned", {}):
        stars[str(id)] = hero_star(b, str(id), data)
        if data.get("classes", {}).get("heroes", {}).has(str(id)):
            heroes[str(id)] = hs.loadout_of(b, str(id), data)
    return {"gear": Gear.loadout(b), "stars": stars, "heroes": heroes}

# ---- stars (KES-C-61) ----

# Star of a hero in the profile: 1 when on loan or unknown, never above the star table.
static func hero_star(b: Dictionary, id: String, data: Dictionary) -> int:
    var h = b.get("heroes", {}).get("owned", {}).get(id, {})
    var n := int(h.get("stars", 1)) if h is Dictionary else 1
    return clampi(n, 1, max_star(data))

static func max_star(data: Dictionary) -> int:
    return maxi(1, mini(data.progression.get("star_damage", [1.0]).size(), data.progression.get("star_hp", [1.0]).size()))

# Damage and max HP factors one hero gets from its own star (progression.json star_damage,
# star_hp; docs/04: at most +12% each). Out-of-range stars clamp to the table.
static func star_damage(data: Dictionary, star: int) -> float:
    return float(data.progression.get("star_damage", [1.0])[clampi(star, 1, max_star(data)) - 1])

static func star_hp(data: Dictionary, star: int) -> float:
    return float(data.progression.get("star_hp", [1.0])[clampi(star, 1, max_star(data)) - 1])

# Whole percent a star adds ({damage, hp}), for the screens.
static func star_bonus(data: Dictionary, star: int) -> Dictionary:
    return {"star": clampi(star, 1, max_star(data)), "damage": roundi((star_damage(data, star) - 1.0) * 100.0),
        "hp": roundi((star_hp(data, star) - 1.0) * 100.0)}

# ---- transactions ----

static func find_op(b: Dictionary, req: String) -> Dictionary:
    for e in b.get("ops", []):
        if e.req == req:
            return e.duplicate(true)
    return {}

static func _reject(b: Dictionary, code: String, args: Array) -> Dictionary:
    return {"ok": false, "body": b, "receipt": {}, "code": code, "args": args, "duplicate": false}

static func _done(n: Dictionary, e: Dictionary) -> Dictionary:
    if not n.has("ops"):
        n.ops = []
    n.ops.append(e)
    while n.ops.size() > OPS_KEEP:
        n.ops.pop_front()
    return {"ok": true, "body": n, "receipt": e.duplicate(true), "code": "", "args": [], "duplicate": false}

static func _replay(b: Dictionary, req: String) -> Dictionary:
    var old := find_op(b, req)
    if old.is_empty():
        return {}
    return {"ok": true, "body": b, "receipt": old, "code": "", "args": [], "duplicate": true}

static func hero_known(hero: String, data: Dictionary) -> bool:
    return data.get("classes", {}).get("heroes", {}).has(hero)

extends RefCounted
# KES-C-122: the hero arrival show (data/showcase.json), pure timing and models; the
# drawing is src/ui/showcase_view.gd. One show plays a queue of entries, one at a time:
#   new   a hero got for the first time (a first clear's gift, a tavern card of kind "new"): a
#         charge (a light orb whose colour steps up to the tier: SR blue, SSR blue then purple, UR
#         blue, purple, then gold behind a closed gate), the burst (flash, rays, sparks, shake; UR's
#         gate opens), the hero drops in and lands, then name, tier, class and stars in turn;
#   dupe  a tavern card of a hero already owned (kind shards / star_up / universal): no charge or
#         burst; the card slides in, an "已拥有" stamp, the portrait breaks into shards that fly
#         into the shard bar, which fills from before to after (a star up fills it and says so).
# Once an entry has played it holds (the hero idles) until a tap. A tap while it plays jumps to
# its end; a tap on the end goes to the next entry; skip_all() ends the whole queue. Events
# (charge, step, burst, land, stamp, shards) are drained by the view for its sounds and shake.
# Nothing here books anything: what is shown was booked and saved before the show starts.
const Heroes = preload("res://src/meta/heroes.gd")
const Unlocks = preload("res://src/meta/unlocks.gd")

var cfg: Dictionary
var queue: Array = []
var index := 0
var t := 0.0
var held := false
var events: Array = []

static func cfg_of(data: Dictionary) -> Dictionary:
    return data.get("showcase", {})

# off: a test seam like Unlocks.all_open, never set by the game. Engine tests whose subject is not
# this card set it, so results, the tavern and the intro queue are as before it;
# tests/c122_showcase.gd checks the real thing.
static var off := false

# The show is on when the content has data/showcase.json with enabled true.
static func on(data: Dictionary) -> bool:
    return not off and bool(cfg_of(data).get("enabled", false))

func _init(config: Dictionary):
    cfg = config

# One entry from a hero id and what it became ({kind, stars, shards, universal}: a tavern
# item, or {kind: "new"} for a gift). tcfg is data/tavern.json (shard costs).
static func entry(data: Dictionary, tcfg: Dictionary, hero: String, it: Dictionary, source: String) -> Dictionary:
    var info: Dictionary = {}
    for h in data.get("roster", []):
        if str(h.id) == hero:
            info = h
    var kind := str(it.get("kind", "new"))
    var e := {"hero": hero, "name": str(info.get("name", hero)), "tier": str(it.get("tier", info.get("tier", "SR"))),
        "cls": str(Heroes.cls(data, hero).get("name", "")) if data.has("classes") else "", "kind": kind, "source": source,
        "stars": int(it.get("stars", 1)), "gain": 0, "before": 0, "after": 0, "need": 0, "universal": int(it.get("universal", 0))}
    var dup := int(tcfg.get("duplicate", 0))
    var cost: Array = tcfg.get("rank_up_cost", [])
    var star := int(e.stars)
    match kind:
        "shards":
            e.gain = dup
            e.after = int(it.get("shards", 0))
            e.before = maxi(0, e.after - dup)
            e.need = int(cost[star - 1]) if star - 1 < cost.size() else e.after
        "star_up":
            # The bar fills to the old star's cost, the star goes up, what is left over carries on.
            var c := int(cost[star - 2]) if star >= 2 and star - 2 < cost.size() else dup
            e.gain = dup
            e.need = c
            e.after = c
            e.before = maxi(0, int(it.get("shards", 0)) + c - dup)
    return e

# ---- the one-time 编队 guide (data/showcase.json guide) ----
# Queued in the body's existing intros list as "hero:<id>" (no new save field), so the flow's
# intro machinery shows it on home and takes it off the queue once it ended: it shows once.
# front: before the other queued intros (a gift: the guide comes before 酒馆's). Not queued under
# Unlocks.all_open (the test seam whose tests queue no intro) or with the show off.
static func queue_guide(b: Dictionary, hero: String, data: Dictionary, front := false):
    if not on(data) or Unlocks.all_open or cfg_of(data).get("guide", {}).is_empty():
        return
    var id := "hero:" + hero
    var q: Array = b.get("intros", []).duplicate()
    if q.has(id):
        return
    if front:
        q.insert(0, id)
    else:
        q.append(id)
    b["intros"] = q

# The player put the hero in the team by themselves (the tavern's 替换主将 / 放入援军): no guide.
static func drop_guide(b: Dictionary, hero: String):
    if b.has("intros"):
        b.intros = b.intros.filter(func(x): return x != "hero:" + hero)

static func guide_hero(intro_id: String) -> String:
    return intro_id.substr(5) if intro_id.begins_with("hero:") else ""

static func is_new(e: Dictionary) -> bool:
    return str(e.get("kind", "")) == "new"

func start(entries: Array):
    queue = entries.duplicate(true)
    index = 0
    _begin()

func _begin():
    t = 0.0
    held = false
    if active():
        events.append({"type": "charge" if is_new(current()) else "slide", "tier": str(current().tier)})

func active() -> bool:
    return index < queue.size()

func current() -> Dictionary:
    return queue[index] if active() else {}

func tier_cfg(e := {}) -> Dictionary:
    var x: Dictionary = e if not e.is_empty() else current()
    return cfg.get("new", {}).get(str(x.get("tier", "SR")), cfg.get("new", {}).get("SR", {}))

# Seconds the current entry plays before it holds.
func total() -> float:
    if not active():
        return 0.0
    return float(tier_cfg().get("sec", 2.0)) if is_new(current()) else float(cfg.get("dupe", {}).get("sec", 1.5))

# Moments of the current entry, in seconds: [[time, event type], ...] in order.
func marks() -> Array:
    if not active():
        return []
    if is_new(current()):
        var tc := tier_cfg()
        var cols: Array = tc.get("colors", [""])
        var out: Array = []
        for i in range(1, cols.size()):
            out.append([float(tc.charge) * float(i) / float(cols.size()), "step"])
        out.append([float(tc.burst), "burst"])
        out.append([float(tc.burst) + float(cfg.get("land_sec", 0.3)), "land"])
        return out
    var d: Dictionary = cfg.get("dupe", {})
    return [[float(d.get("stamp", 0.25)), "stamp"], [float(d.get("fly", 0.5)) + float(d.get("fly_sec", 0.5)), "shards"]]

func advance(sec: float):
    if not active() or held:
        return
    var t0 := t
    t = minf(t + sec, total())
    for m in marks():
        if float(m[0]) > t0 and float(m[0]) <= t:
            events.append({"type": str(m[1]), "tier": str(current().tier)})
    if t >= total():
        held = true

# A tap anywhere: "skip" (jumped to the end of the playing entry), "next" (the next entry
# starts) or "done" (that was the last one).
func tap() -> String:
    if not active():
        return "done"
    if not held:
        # Only the main moment's sound when it has not played yet (burst, or the shards).
        var main := "burst" if is_new(current()) else "shards"
        for m in marks():
            if str(m[1]) == main and float(m[0]) > t:
                events.append({"type": main, "tier": str(current().tier), "skipped": true})
        t = total()
        held = true
        return "skip"
    index += 1
    _begin()
    return "next" if active() else "done"

func skip_all() -> String:
    index = queue.size()
    held = false
    t = 0.0
    return "done"

func drain_events() -> Array:
    var e := events
    events = []
    return e

func text(key: String) -> String:
    return str(cfg.get("text", {}).get(key, key))

func rect(key: String) -> Rect2:
    var a: Array = cfg.get("layout", {}).get(key, [0, 0, 0, 0])
    return Rect2(a[0], a[1], a[2], a[3])

# What the view draws now: the entry, its clock (t, total, k in 0..1, held), the stage of the
# show (for a new hero: charge 0..1, burst age in seconds, -1 before it; land age; which text
# lines are in) and the queue position.
func model() -> Dictionary:
    if not active():
        return {}
    var e := current()
    var m := {"entry": e, "t": t, "total": total(), "k": t / maxf(0.001, total()), "held": held,
        "index": index, "count": queue.size(), "new": is_new(e), "tier_cfg": tier_cfg(),
        "count_text": text("count") % [index + 1, queue.size()] if queue.size() > 1 else ""}
    if is_new(e):
        var tc := tier_cfg()
        var burst := float(tc.burst)
        m.charge = clampf(t / maxf(0.001, float(tc.charge)), 0.0, 1.0)
        m.burst_age = t - burst if t >= burst else -1.0
        m.land_age = t - burst - float(cfg.get("land_sec", 0.3)) if t >= burst + float(cfg.get("land_sec", 0.3)) else -1.0
        var cols: Array = tc.get("colors", ["ffffff"])
        m.color_index = mini(cols.size() - 1, int(floor(m.charge * cols.size()))) if t < burst else cols.size() - 1
        m.color = str(cols[m.color_index])
        var after := t - burst
        var at: Dictionary = cfg.get("text_at", {})
        for k in ["name", "tier", "cls", "stars"]:
            m["show_" + k] = after >= float(at.get(k, 0.0))
        m.title = str(tc.get("title", ""))
    else:
        var d: Dictionary = cfg.get("dupe", {})
        m.stamp = t >= float(d.get("stamp", 0.25))
        var fly := float(d.get("fly", 0.5))
        m.fly = clampf((t - fly) / maxf(0.001, float(d.get("fly_sec", 0.5))), 0.0, 1.0) if t >= fly else 0.0
        var shown := lerpf(float(e.before), float(e.after), m.fly)
        m.bar_n = int(round(shown))
        m.star_up = str(e.kind) == "star_up" and m.fly >= 1.0
        m.line = _dupe_line(e)
    m.source_text = text(str(e.source))
    return m

func _dupe_line(e: Dictionary) -> String:
    match str(e.kind):
        "shards":
            return text("shards") % int(e.gain)
        "star_up":
            return text("shards") % int(e.gain)
        "universal":
            return text("universal") % [str(e.tier), int(e.universal)]
    return ""

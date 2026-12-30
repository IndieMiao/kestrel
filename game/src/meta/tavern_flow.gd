extends RefCounted
# K07b recruitment flow (KES-C-35): the tavern screens over one profile body. The formal
# tavern (data/recruit.json, opened from the campaign map "酒馆") works on the formal profile:
# BattleFlow hands its live body in with use() and every booked change goes back through
# commit_fn (BattleFlow writes it with its SaveStore and refreshes roster and team). The dev
# test pool (src/dev/dev_tavern.gd, development builds only) extends this class with its
# own test profile file, reset and trial.
#
# Rules (rates, pity, duplicates) are src/meta/tavern.gd with data/tavern.json. Tickets are
# wallet entries of the profile (formal: wallet.blue, shown as "招募券"); the formal game
# earns them only from battles (Profile.settle, progression.json recruit_tickets). Nothing
# here sells anything.
#
# Screens (state): "main" (pool tabs, tickets, pool heroes with their next draw chance,
# next draw rates with pity, the worst case, single / ten pull, records, back), "reveal"
# (the best new card plays for its tier time, 跳过 ends it at once), "summary" (a ten
# pull's ten slots in draw order: new card, shards or star up; tap one to look again),
# "detail" (one card; a new card offers 替换主将 / 放入援军 / 稍后) and "records" (latest
# recruitment lines). Subclasses may add states (_press_other) and main buttons
# (_press_main_extra, buttons()).
#
# A pull is booked and saved before anything is shown, so skipping or leaving never draws
# again or loses a card; a failed save keeps the old body and shows why.
#
# KES-C-122: with config "showcase" true (the formal recruit.json; the dev pool keeps the
# old timed frame) and data/showcase.json on, "reveal" plays the hero show (src/meta/showcase.gd,
# show): a single pull shows its card (a new hero's tier show, or the duplicate's shards), a ten
# pull shows each new hero in draw order, then the summary. It holds on each card until a tap;
# 跳过 or device back skips the rest. A new hero queues the one-time 编队 guide in the booked body
# (Showcase.queue_guide); 替换主将 / 放入援军 drop it again (the player placed the hero already).
const Tavern = preload("res://src/meta/tavern.gd")
const Profile = preload("res://src/meta/profile.gd")
const RosterState = preload("res://src/meta/roster_state.gd")
const TeamRules = preload("res://src/meta/team_rules.gd")
const Campaign = preload("res://src/meta/campaign.gd")
const Showcase = preload("res://src/meta/showcase.gd")   # KES-C-122
const CONFIG_PATH := "res://data/recruit.json"

var cfg: Dictionary               # recruit.json (or dev_tavern.json for the dev pool)
var tcfg: Dictionary              # tavern.json (rates, pity, duplicates)
var data: Dictionary              # Content.load_all()
var commit_fn: Callable           # (body) -> {ok, body}; how a booked body is saved
var body := {}                    # the profile body the tavern works on
var state := "main"
var pool_index := 0
var notice := ""
var order := {}                   # last booked order
var highlight := -1               # item index playing in "reveal"
var reveal_left := 0.0            # seconds left of the reveal
var detail_index := -1
var detail_from := "main"         # where "稍后" / back returns
var source: Callable              # (max) -> int in [0, max]; tests replace it
var new_order_id: Callable
var hero_names := {}
var hero_tier := {}
var _rng := RandomNumberGenerator.new()
var show = null                   # KES-C-122 Showcase while "reveal" plays it (null: the old timed frame)

static func load_config(path := CONFIG_PATH) -> Dictionary:
    var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
    assert(parsed is Dictionary, "cannot parse " + path)
    return parsed

static func rect(a: Array) -> Rect2:
    return Rect2(a[0], a[1], a[2], a[3])

func _init(content: Dictionary, tavern_cfg: Dictionary, config: Dictionary = {}, start_body: Dictionary = {},
        commit: Callable = Callable()):
    data = content
    tcfg = tavern_cfg
    cfg = config if not config.is_empty() else load_config()
    commit_fn = commit
    for h in data.roster:
        hero_names[h.id] = h.name
        hero_tier[h.id] = h.tier
    _rng.randomize()
    source = func(mx: int) -> int: return _rng.randi_range(0, mx)
    new_order_id = func() -> String: return "order-" + Crypto.new().generate_random_bytes(8).hex_encode()
    if not start_body.is_empty():
        use(start_body)

# Takes the host's current body (the formal profile changes between visits: battles book
# tickets, the team screen moves heroes) and opens the main screen.
func use(b: Dictionary):
    body = Tavern.with_state(b)
    state = "main"
    notice = ""

# Saves a booked body. {ok, body}: on success body is what was written (rev + 1).
func _commit(b: Dictionary) -> Dictionary:
    if not commit_fn.is_valid():
        return {"ok": false, "body": b}
    return commit_fn.call(b)

func text(key: String) -> String:
    return str(cfg.text[key])

func layout(key: String) -> Rect2:
    return rect(cfg.layout[key])

func pool() -> Dictionary:
    return cfg.pools[pool_index]

func multi() -> int:
    return int(cfg.multi)

func label() -> String:
    return str(cfg.get("label", ""))

# Main screen buttons besides the pool tabs.
func buttons() -> Array:
    return ["single", "multi", "records", "back"]

func tickets(kind: String) -> int:
    return int(body.get("wallet", {}).get(kind, 0))

# Ticket kinds of the configured pools, in pool order, each once.
func ticket_kinds() -> Array:
    var out: Array = []
    for p in cfg.pools:
        if not out.has(str(p.ticket)):
            out.append(str(p.ticket))
    return out

func roster():
    var r = RosterState.new(data, {"owned": body.heroes.owned, "loans": body.heroes.loans}, body.team)
    r.open_slots = open_slots()
    return r

# KES-C-47: open team slots of the body (a body without team_slots has them all).
func open_slots() -> int:
    return int(body.get("team_slots", TeamRules.MAX_SLOTS))

# ---- pulls ----

# Returns "pulled", "tickets" (refused, nothing deducted) or "save_failed".
func pull(count: int) -> String:
    var r: Dictionary = Tavern.pull(body, pool(), count, new_order_id.call(), source, tcfg, cfg.keep)
    if not r.ok:
        if r.code == "tickets":
            notice = text("no_tickets") % [text("ticket_" + str(pool().ticket)), count]
            return "tickets"
        notice = r.code
        return r.code
    if showcase_on():
        for it in r.order.items:
            if str(it.kind) == "new":
                Showcase.queue_guide(r.body, str(it.hero), data)
    var w: Dictionary = _commit(r.body)
    if not w.ok:
        notice = text("save_failed")
        return "save_failed"
    body = w.body
    order = r.order
    notice = ""
    _start_reveal()
    return "pulled"

# KES-C-122: the hero show plays the tavern's reveal.
func showcase_on() -> bool:
    return bool(cfg.get("showcase", false)) and Showcase.on(data)

func _start_reveal():
    var items: Array = order.items
    if showcase_on():
        var entries: Array = []
        for it in items:
            if items.size() == 1 or str(it.kind) == "new":
                entries.append(Showcase.entry(data, tcfg, str(it.hero), it, "tavern"))
        if entries.is_empty():
            _after_reveal()
            return
        show = Showcase.new(Showcase.cfg_of(data))
        show.start(entries)
        state = "reveal"
        return
    highlight = Tavern.best_index(items, true)
    if highlight < 0:
        _after_reveal()
        return
    state = "reveal"
    reveal_left = float(cfg.anim_sec[items[highlight].tier])

func _after_reveal():
    highlight = -1
    reveal_left = 0.0
    var shown := show != null
    show = null
    if (order.items as Array).size() == 1:
        if shown and str(order.items[0].kind) != "new":
            state = "main"       # KES-C-122: the show already said what the duplicate became
            return
        open_detail(0, "main")
    else:
        state = "summary"

func skip():
    if state == "reveal":
        if show != null:
            show.skip_all()
        _after_reveal()

func advance(seconds: float):
    if state != "reveal":
        return
    if show != null:
        show.advance(seconds)      # KES-C-122: holds on each card until a tap
        return
    reveal_left -= seconds
    if reveal_left <= 0.0:
        _after_reveal()

func open_detail(i: int, from: String):
    detail_index = i
    detail_from = from
    state = "detail"

func detail_item() -> Dictionary:
    return order.items[detail_index] if detail_index >= 0 and detail_index < (order.get("items", []) as Array).size() else {}

# 替换主将 / 放入援军: the new hero goes into the body's team if TeamRules accepts it.
func place(where: String) -> String:
    var it := detail_item()
    if it.is_empty():
        return "none"
    if where == "aid" and open_slots() < 2:
        notice = text("placed_locked") % stage_code(TeamRules.unlock_stage(data, 1))
        return "locked"
    var cand := Tavern.place(body.team, str(it.hero), where, open_slots())
    if TeamRules.slots(cand) == TeamRules.slots(body.team):
        notice = text("placed_same")
        return "same"
    var r: Dictionary = TeamRules.validate(cand, roster(), data)
    if not r.ok:
        notice = text("placed_bad") % str(r.code)
        return "rejected"
    var n: Dictionary = Profile.with_team(body, cand)
    Showcase.drop_guide(n, str(it.hero))     # KES-C-122: placed by the player, no 编队 guide
    var w: Dictionary = _commit(n)
    if not w.ok:
        notice = text("save_failed")
        return "save_failed"
    body = w.body
    notice = text("placed_" + where)
    state = detail_from
    return "placed_" + where

# "1-2" for a stage ID: its chapter and place in it (KES-C-74 battle.json chapters).
func stage_code(id: String) -> String:
    var at: Array = Campaign.locate(data.battle, id)
    return "%d-%d" % [at[0] + 1, at[1] + 1] if at[0] >= 0 else id

# ---- input ----

# Returns what handled the press: "pool:<id>", "single", "multi", "tickets", "records",
# "back" (one screen up), "close" (leave the tavern), "skip", "slot:<i>", "ok", "lead",
# "aid", "later", "same", "rejected", "save_failed", "blocked", or what a subclass adds.
func press(p: Vector2) -> String:
    # KES-C-79: the header's 返回 on every screen is the device back (main: leave the tavern).
    if state != "confirm" and layout("back").has_point(p):
        return back()
    if state == "main":
        return _press_main(p)
    var L: Dictionary = cfg.layout
    match state:
        "reveal":
            if show != null:
                # KES-C-122: 跳过 skips the rest; a tap anywhere else ends the card or goes on.
                if show.rect("skip").has_point(p):
                    skip()
                    return "skip"
                var what: String = show.tap()
                if what == "done":
                    _after_reveal()
                return "show_" + what
            if layout("skip").has_point(p):
                skip()
                return "skip"
            return "blocked"
        "summary":
            for i in range((order.items as Array).size()):
                if rect(L.slots[i]).has_point(p):
                    open_detail(i, "summary")
                    return "slot:%d" % i
            if layout("ok").has_point(p):
                state = "main"
                return "ok"
            return "blocked"
        "detail":
            var it := detail_item()
            if it.get("kind", "") == "new":
                for k in ["lead", "aid"]:
                    if rect(L.place[k]).has_point(p):
                        var r := place(k)
                        return k if r.begins_with("placed") else r
                if rect(L.place.later).has_point(p):
                    state = detail_from
                    return "later"
            elif layout("ok").has_point(p):
                state = detail_from
                return "ok"
            return "blocked"
        "records":
            return "blocked"
    return _press_other(p)

func _press_main(p: Vector2) -> String:
    var L: Dictionary = cfg.layout
    for i in range(cfg.pools.size()):
        if rect(L.pool_tabs[i]).has_point(p):
            pool_index = i
            notice = ""
            return "pool:" + str(cfg.pools[i].id)
    if layout("single").has_point(p):
        var r := pull(1)
        return "single" if r == "pulled" else r
    if layout("multi").has_point(p):
        var r := pull(multi())
        return "multi" if r == "pulled" else r
    if layout("records").has_point(p):
        state = "records"
        return "records"
    var extra := _press_main_extra(p)
    if extra != "":
        return extra
    return "blocked"

# Subclass hooks: main screen buttons beyond the common ones ("" when none was hit), and
# states this class does not know.
func _press_main_extra(_p: Vector2) -> String:
    return ""

func _press_other(_p: Vector2) -> String:
    return "blocked"

# Device back: one layer up; "close" leaves the tavern. A playing reveal is skipped.
func back() -> String:
    match state:
        "main":
            return "close"
        "reveal":
            skip()
            return "skip"
        "detail":
            state = detail_from
            return "back"
        _:
            state = "main"
            return "back"

# ---- models for the view ----

static func pct(bp: float) -> String:
    var s := "%.2f" % (bp / 100.0)
    while s.contains(".") and (s.ends_with("0") or s.ends_with(".")):
        s = s.substr(0, s.length() - 1)
    return s + "%"

func hero_line(id: String) -> String:
    return star_line(body.heroes.owned.get(id, {}))

# "2★ 碎片 20/40", "5★ 满星" or "未拥有" for h = {stars, shards}.
func star_line(h: Dictionary) -> String:
    if h.is_empty():
        return text("not_owned")
    var star := int(h.stars)
    if star >= Tavern.max_star(tcfg):
        return text("stars_max") % star
    return text("stars") % [star, int(h.get("shards", 0)), int(tcfg.rank_up_cost[star - 1])]

func kind_text(it: Dictionary) -> String:
    match str(it.kind):
        "new":
            return text("kind_new")
        "shards":
            return text("kind_shards") % int(tcfg.duplicate)
        "star_up":
            return text("kind_star_up") % int(it.stars)
        "universal":
            return text("kind_universal") % [str(it.tier), int(it.universal)]
    return str(it.kind)

func tickets_line() -> String:
    var vals: Array = []
    for k in ticket_kinds():
        vals.append(tickets(k))
    return text("tickets") % vals

func main_model() -> Dictionary:
    var p := pool()
    var c := Tavern.counts(body, str(p.family))
    var tiers := Tavern.next_odds(c, tcfg)
    var per := Tavern.hero_odds(p, c, tcfg)
    var worst := Tavern.worst_case(c, tcfg)
    var heroes: Array = []
    for tier in ["UR", "SSR", "SR"]:
        for id in p.heroes[tier]:
            var h: Dictionary = body.heroes.owned.get(id, {})
            var star := int(h.get("stars", 0))
            var shard_text := text("stars_full") if star >= Tavern.max_star(tcfg) else "%d/%d" % [int(h.get("shards", 0)),
                int(tcfg.rank_up_cost[maxi(0, star - 1)])]
            heroes.append({"hero": id, "name": hero_names.get(id, id), "tier": tier, "chance": pct(per[id]),
                "line": hero_line(id), "owned": body.heroes.owned.has(id), "in_team": TeamRules.slots(body.team).has(id),
                "stars": star, "shard_text": shard_text})
    var tabs: Array = []
    for i in range(cfg.pools.size()):
        tabs.append({"id": cfg.pools[i].id, "name": "%s · %s" % [cfg.pools[i].name, text("version") % int(cfg.pools[i].get("version", 1))],
            "selected": i == pool_index})
    var have := tickets(str(p.ticket))
    return {"title": text("title"), "label": label(), "tabs": tabs,
        "tickets": tickets_line(), "heroes": heroes,
        "odds": text("odds") % [pct(tiers.SR), pct(tiers.SSR), pct(tiers.UR)],
        "worst": text("worst") % [worst.UR, worst.SSR_plus], "counts": c,
        "single": text("single") % 1, "multi": text("multi") % multi(),
        "can_single": have >= 1, "can_multi": have >= multi(), "notice": notice,
        "buttons": buttons(),
        # KES-C-79: the two pity counters as progress (draws since the last UR / SSR or better).
        "pity": [{"label": text("pity_ur"), "n": int(c.miss_ur), "max": int(tcfg.max_gap.UR)},
            {"label": text("pity_ssr"), "n": int(c.miss_high), "max": int(tcfg.max_gap.SSR_plus)}]}

func item_model(it: Dictionary) -> Dictionary:
    return {"hero": str(it.hero), "name": hero_names.get(it.hero, it.hero), "tier": str(it.tier), "kind": str(it.kind),
        "kind_text": kind_text(it), "line": star_line({"stars": it.stars, "shards": it.shards}), "n": int(it.n)}

func order_model() -> Dictionary:
    var items: Array = []
    for it in order.get("items", []):
        items.append(item_model(it))
    var hl: Dictionary = items[highlight] if highlight >= 0 and highlight < items.size() else {}
    var total := float(cfg.anim_sec[hl.tier]) if not hl.is_empty() else 0.0
    return {"items": items, "highlight": hl, "reveal_left": reveal_left,
        "reveal_progress": 1.0 - reveal_left / total if total > 0 else 1.0,
        "detail": item_model(detail_item()) if not detail_item().is_empty() else {}, "notice": notice}

# Newest first, one line per card: pool, version, draw number, hero, tier, result.
func records(limit := -1) -> Array:
    var out: Array = []
    var orders: Array = body.tavern.orders
    var names := {}
    for p in cfg.pools:
        names[p.id] = p.name
    for oi in range(orders.size() - 1, -1, -1):
        var o: Dictionary = orders[oi]
        var items: Array = o.items
        for k in range(items.size() - 1, -1, -1):
            var it: Dictionary = items[k]
            out.append({"order": o.order, "pool": o.pool, "version": int(o.version), "n": int(it.n), "hero": it.hero,
                "tier": it.tier, "kind": it.kind,
                "line": text("record_line") % [names.get(o.pool, o.pool), text("version") % int(o.version),
                    text("kind_single") if items.size() == 1 else text("kind_multi"), int(it.n),
                    hero_names.get(it.hero, it.hero), it.tier, kind_text(it)]})
            if limit > 0 and out.size() >= limit:
                return out
    return out

func record_count() -> int:
    var n := 0
    for o in body.tavern.orders:
        n += (o.items as Array).size()
    return n

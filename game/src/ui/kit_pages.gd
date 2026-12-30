extends RefCounted
# KES-C-100 gear screens, plan A (design KES-C-95 v2 section 11, the owner picked plan A in Q-145),
# on the KES-C-99 logic (src/meta/gear.gd). Only used with the new gear switched on (gear.json
# enabled). Like BattleFlow it has no Node access: it builds models for the view and routes presses
# by screen position, so headless tests drive it. It lives on the flow (flow.kit) and reads and
# writes the flow's profile; every change is saved at once through the flow.
#
# Screens:
#   - the hero page's 装备 segment (doll_model): the paper doll, eight slots around the hero (left 头
#     肩膀 衣服 鞋子, right 项链 戒指 主手 副手); a two-handed weapon shows in the off-hand cell too
#     (dimmed, dashed) with its name under the hero; the set the hero wears and the bonus reached, six
#     numbers, the last result, 一键换装. The page's bottom row is 市场 (the old 工坊 place, open after
#     1-2) and 背包 n/40 (green; a red dot while something is new). A slot tap opens the slot's list
#     (pop "pick": what the hero wears there and the loose items for it) or, with nothing loose for it,
#     the worn item's detail straight away.
#   - the item detail (pop "item"): name in its quality colour, slot · level · lean · quality, the base
#     stats, the affixes (one the shown hero cannot use is grey; a tap on it says why), a legend's rule,
#     the comparison with what the hero wears in that slot (green up triangle better, red down worse), a set
#     piece's four parts (worn ones ticked) and its 2 / 4 piece bonus; the lock at the top right; the
#     actions of where it was opened (ctx): doll 卖出 n / 装备 (卸下 for what the hero wears), bag
#     卖出 n / 给X穿上, the market's reveal 收进背包 / 给X穿上, the result 给谁穿上 (one button per hero of
#     the team). Selling yellow or better asks first (pop "sell_one").
#   - 背包 (overlay "bag", L2 of the hero page): the stash bar (暂存 n, 收进背包), 部位 filter (pop
#     "filter": 全部 and the eight slots) and 排序 (品质 / 等级), the 40 cells (icon, quality rim, Lv, 新,
#     the lock), 一键卖出 (pop "quick": white / blue / yellow ticks, counts and coins, the locked count;
#     yellow asks again, pop "quick_yellow").
#   - 市场 (overlay "market", L2 of the hero page): 赌博 (six unknown items: slot, type and lean with
#     the price; a tap asks "花 n 金币买下？" (pop "buy"), 买下 takes the coins and gives the item in
#     one save, then shows it (pop "item", ctx reveal, a light pillar for yellow and up); 概率 (pop
#     "odds", the published odds); 刷新 (free once after each victory)) and 卖出 (the bag's cells, tap to
#     tick, 选白蓝, 卖出 n 件; green and orange never tick, yellow asks first, pop "sell_yellow").
#   - the result's chest (chest_model): closed (a wooden chest, a boss chest in gold; light from the
#     lid when yellow or better is inside) until tapped, then its cards (level, 新 or 暂存, name in
#     its colour, slot and affix count); a card opens its detail (ctx result). The chest is booked
#     with the settlement (Profile.settle), so opening it only shows; the result's buttons never
#     change.
#   - KES-C-137 更好 (design KES-C-134 v2 section 3, plan G-A, the 装备分 of src/meta/gear_score.gd): a
#     green up triangle on a doll slot with a better loose item for the shown hero, on a hero's
#     portrait (hero page cards, 据点's team cards) when 一键换装 has something for it, on a bag or slot
#     list cell better for someone (with that hero's class glyph at the bottom left; 排序 has 更好), on
#     the result's chest cards and 本局拾取 cells better for a hero of the team; the detail's comparison
#     head says 综合 +x %; 一键换装 ▲n (grey with nothing to change) and 全队换装 (the team one after
#     another, loose unlocked items only).
#   - KES-C-140 (design KES-C-134 v2 section 5, plan R-A): an item picked up in a run better for a fielded
#     hero names it in the float text (pick_better, flow annotates the pickup event); the result's row under
#     本局拾取 "▲ n 件比身上好 · 全部换上" (wear_model): 全队换装 with only this run's items, saved at once.
# Rects are ui.json layout kit_*; texts ui.json text kit_*.
const Gear = preload("res://src/meta/gear.gd")
const GearScore = preload("res://src/meta/gear_score.gd")
const Heroes = preload("res://src/meta/heroes.gd")
const TeamRules = preload("res://src/meta/team_rules.gd")
const Progression = preload("res://src/meta/progression.gd")

var f                          # the BattleFlow
var pop := ""                  # popup over the page ("" none): pick item sell_one filter quick quick_yellow buy odds sell_yellow
var ctx := ""                  # where the item popup was opened: doll, bag, reveal, result
var pop_back := ""             # what closing the item popup goes back to ("pick" or "")
var slot := ""                 # the doll slot whose list is open
var uid := ""                  # the item the detail shows
var hint := ""                 # why the tapped grey affix does nothing for the hero
var bag_filter := ""           # 背包 部位 filter ("" all)
var bag_sort := "q"            # "q" quality first, "level" level first, "better" (KES-C-137) the most better first
var quick: Array = []          # 一键卖出 qualities ticked
var keep_better := true        # KES-C-139 一键卖出 保留更好的 (ticked on every open, gear.json bag.keep_better)
var mtab := "gamble"           # 市场: gamble or sell
var msel: Array = []           # 市场 卖出: the uids ticked
var buy_i := -1                # the shelf item the buy confirm asks about
var chest_open := false        # the result's chest has been tapped open (this run)
var _board := {}               # KES-C-137: {uid: {hero: GearScore.gain()}}, loose items x owned heroes
var _plans := {}               # KES-C-137: {hero: GearScore.plan()} as asked for
var _board_key = null          # what _board and _plans were worked out for (the kit, heroes, team and data)
var _seen_ref = null           # the profile and [frame, kit.next, bag, stash sizes] board() last checked
var _seen_quick: Array = []
var wear_note := ""            # KES-C-140: what the result's 全部换上 did (its row shows it), "" before
var wear_ok := true
var _run_who := {}             # KES-C-140: {hero: [GearScore.who, worn_map]} read once a run for the pickup hints

func _init(flow):
    f = flow
    quick = default_quick()

func t(key: String) -> String:
    return str(f.ui.text.get(key, key))

func L(key: String):
    return f.ui.layout[key]

func R(a) -> Rect2:
    return Rect2(a[0], a[1], a[2], a[3])

func data() -> Dictionary:
    return f.data

func gcfg() -> Dictionary:
    return Gear.cfg(f.data)

func default_quick() -> Array:
    return gcfg().get("bag", {}).get("quick_default", [0, 1]).map(func(q): return int(q))

func item(u: String) -> Dictionary:
    return Gear.item(f.profile, u)

func slot_name(s: String) -> String:
    return str(gcfg().get("slot_names", {}).get(s, s))

func slot_icon(s: String) -> String:
    return str(f.ui.get("kit_slot_icons", {}).get(s, "icon_chest"))

func hero_name(h: String) -> String:
    return str(f.hero_names.get(h, h))

# Closes any popup (the page stays).
func close():
    pop = ""
    hint = ""
    buy_i = -1

# A page opens: no popup, nothing picked.
func reset():
    close()
    ctx = ""
    pop_back = ""
    slot = ""
    uid = ""

func new_run():
    reset()
    chest_open = false
    wear_note = ""
    wear_ok = true
    _run_who = {}

# ---- the hero's numbers and what it can use ----

# The schools a hero has skills of (its class skills and its exclusive one).
func hero_schools(hero: String) -> Array:
    return GearScore.schools(f.data, hero)

func hero_lean(hero: String) -> String:
    var k := str(f.data.get("classes", {}).get("heroes", {}).get(hero, {}).get("class", ""))
    return str(gcfg().get("class_lean", {}).get(k, ""))

# Why a stat does nothing for the hero ("" when it is of use): an attack stat on a caster, a spell
# stat on a fighter, a school's spell power (or a school's own stat, kit_stat_school) on a hero with
# no skill of that school.
func stat_why(hero: String, stat: String, kind := "") -> String:
    var lean := hero_lean(hero)
    var nm := hero_name(hero)
    var k := kind
    if k == "":
        k = "phys" if stat in ["atk", "atk_speed", "mana_on_hit"] else ("spell" if stat == "spell" or stat.begins_with("spell_") else "")
    if k == "phys" and lean == "spell":
        return t("kit_why_phys") % nm
    if k == "spell" and lean == "phys":
        return t("kit_why_spell") % nm
    var sch := stat.substr(6) if stat.begins_with("spell_") else str(f.ui.get("kit_stat_school", {}).get(stat, ""))
    if sch != "" and not hero_schools(hero).has(sch):
        # KES-C-138: also 治疗效果 / 治疗暴击 (heal), 灼烧 (fire) and 冰冷减速 (frost), ui.json kit_stat_school.
        return t("kit_why_school") % [nm, str(f.ui.text.get("kit_school_" + sch, sch))]
    return ""

# One stat value as shown: percentages with one decimal (whole when it is whole), else whole or one decimal.
static func fmt(v: float, dec: int, sign := true) -> String:
    var s := ""
    if dec >= 3:
        var p := v * 100.0
        s = ("%+.0f%%" if absf(p - roundf(p)) < 0.05 else "%+.1f%%") % p
    elif dec > 0:
        s = ("%+.0f" if absf(v - roundf(v)) < 0.05 else "%+.1f") % v
    else:
        s = "%+d" % roundi(v)
    if not sign and s.begins_with("+"):
        s = s.substr(1)
    return s

func stat_dec(stat: String) -> int:
    if stat in ["crit", "dmg_bonus", "aoe", "single", "dot", "atk_speed", "cd_mult", "dmg_taken", "cc_resist", "heal_taken", "move_pct",
            "chill_pct", "crit_mult", "heal_bonus", "heal_crit", "burn_pct", "shield_pct", "elite_dmg", "find", "gold_find"] \
            or stat.begins_with("school_"):     # KES-C-138: the second batch's percentages (kill_heal is whole HP)
        return 3
    return 1 if stat == "mana_regen" else 0

# ---- KES-C-137 更好 (the 装备分, src/meta/gear_score.gd) ----

# The owned heroes (any of them may wear gear), in the class table's order.
func score_heroes() -> Array:
    return GearScore.owned(f.profile, f.data)

# The team's owned heroes (上阵), battle order.
func team_ids() -> Array:
    return TeamRules.slots(f.roster.team).filter(func(x): return x != null and Heroes.owned(f.profile, str(x))).map(func(x): return str(x))

# Every loose item against every owned hero, worked out again only when what it depends on changes:
# where the items are (bag, stash, worn), new items (kit.next), the locks, the heroes (levels, trees)
# and the score table (a hash of them; an item's 新 flag or the market do not count). The pages are
# drawn every frame, so within one frame the same profile with the same item count and bag reuses it
# without hashing again.
func board() -> Dictionary:
    var kit: Dictionary = Gear.g(f.profile)
    var fast := [Engine.get_process_frames(), int(kit.get("next", 0)), kit.get("bag", []).size(), kit.get("stash", []).size()]
    if _board_key != null and is_same(_seen_ref, f.profile) and fast == _seen_quick:
        return _board
    _seen_ref = f.profile
    _seen_quick = fast
    var items: Dictionary = kit.get("items", {})
    var locks: Array = items.keys().filter(func(u): return bool(items[u].get("lock", false)))
    var key := hash([kit.get("bag", []), kit.get("stash", []), kit.get("worn", {}), kit.get("next", 0), locks, f.profile.get("heroes", {}),
        Gear.cfg(f.data).get("score", {}), Gear.on(f.data)])
    if _board_key == null or int(_board_key) != key:
        _board_key = key
        _plans = {}
        _board = GearScore.board(f.profile, f.data, score_heroes()) if Gear.on(f.data) else {}
    return _board

func gain_of(u: String, hero: String) -> Dictionary:
    return board().get(u, {}).get(hero, {})

# The heroes uid is better for (among those given, all owned when empty), most raised first.
func better_for(u: String, among: Array = []) -> Array:
    var row: Dictionary = board().get(u, {})
    var out: Array = row.keys().filter(func(h): return bool(row[h].get("better", false)) and (among.is_empty() or among.has(h)))
    out.sort_custom(func(a, b): return float(row[a].gain) > float(row[b].gain))
    return out

# A cell's mark: {better, cls (the class glyph of the hero it is better for: hero first when it is
# one of them, else the most raised)}.
func mark(u: String, hero := "", among: Array = []) -> Dictionary:
    var hs := better_for(u, among)
    if hs.is_empty():
        return {"better": false, "cls": ""}
    var h: String = hero if hs.has(hero) else str(hs[0])
    return {"better": true, "cls": str(Heroes.cls(f.data, h).get("name", "")).left(1)}

# Better for a hero of the team (the result's chest and 本局拾取).
func team_better(u: String) -> bool:
    return not better_for(u, team_ids()).is_empty()

# KES-C-140 (design KES-C-134 v2 section 5, plan R-A): the fielded hero an item picked up in the run (not
# in the kit yet) is better for than what it wears, the most raised one; "" for nobody. Each hero's
# numbers and worn kit are read once a run (the profile does not change until the settlement).
func pick_better(it: Dictionary) -> String:
    if it.is_empty() or not Gear.on(f.data) or GearScore.cfg(f.data).is_empty():
        return ""
    var top := ""
    var best := -INF
    for h in team_ids():
        if not _run_who.has(h):
            _run_who[h] = [GearScore.who(f.profile, f.data, h), GearScore.worn_map(f.profile, h)]
        var g := GearScore.gain(f.data, _run_who[h][0], _run_who[h][1], it)
        if bool(g.better) and float(g.gain) > best:
            best = float(g.gain)
            top = h
    return top

# A loose item better for hero in slot s.
func slot_better(hero: String, s: String) -> bool:
    var bd := board()
    for u in bd:
        if str(item(u).get("slot", "")) == s and bool(bd[u].get(hero, {}).get("better", false)):
            return true
    return false

func plan_of(hero: String) -> Dictionary:
    board()
    if not _plans.has(hero):
        _plans[hero] = GearScore.plan(f.profile, f.data, hero) if Heroes.owned(f.profile, hero) and Gear.on(f.data) else {"puts": [], "gain": 0.0}
    return _plans[hero]

# How many items 一键换装 would put on hero.
func auto_n(hero: String) -> int:
    return plan_of(hero).puts.size()

# The portrait's triangle: 一键换装 has something for the hero, or a slot has a better loose item.
func hero_better(hero: String) -> bool:
    if not Gear.on(f.data) or not Heroes.owned(f.profile, hero):
        return false
    if auto_n(hero) > 0:
        return true
    for s in gcfg().get("slots", []):
        if slot_better(hero, str(s)):
            return true
    return false

func team_can() -> bool:
    return team_ids().any(func(h): return auto_n(h) > 0)

# 综合: what wearing it would change of hero's 装备分 ({} for an item the hero wears).
func total_line(it: Dictionary, hero: String) -> Dictionary:
    if not Gear.on(f.data) or GearScore.cfg(f.data).is_empty():
        return {}
    var g := GearScore.gain(f.data, GearScore.who(f.profile, f.data, hero), GearScore.worn_map(f.profile, hero), it)
    if not g.ok:
        return {}
    var d := float(g.gain)
    return {"text": t("kit_cmp_total") % fmt(d, 3), "gain": d, "better": bool(g.better), "worse": d <= -GearScore.better_at(f.data)}

func short_name(stat: String) -> String:
    return str(f.ui.get("kit_short", {}).get(stat, stat))

func base_name(stat: String) -> String:
    return str(f.ui.get("kit_stat_names", {}).get(stat, short_name(stat)))

# ---- the item detail ----

# Lines of one item for hero: {uid, name, q, level, icon, sub, base [{label, value, grey, why}],
# affixes [...], legend, set {name, have, need, parts [{name, slot, worn}], bonus [{need, text, on}]},
# compare {head, rows [{label, value, better}]}, sell, lock, wearer, new}.
func item_view(u: String, hero: String) -> Dictionary:
    var it := item(u)
    if it.is_empty():
        return {}
    var c := gcfg()
    var ty := Gear.type_def(f.data, str(it.type))
    var slot_label := slot_name(str(it.slot))
    if str(it.slot) == "main":
        slot_label = t("kit_two_hand") % slot_label if Gear.two_hand(f.data, it) else t("kit_one_hand") % slot_label
    var q_title := str(c.qualities[int(it.q)].get("title", "")) if int(it.q) < c.qualities.size() else ""
    var sub := " · ".join([slot_label, "Lv %d" % int(it.level), str(c.get("lean_names", {}).get(str(it.lean), "")), q_title])
    var base: Array = []
    for k in it.get("base", {}):
        var why := stat_why(hero, str(k))
        base.append({"label": base_name(str(k)), "value": fmt(float(it.base[k]), stat_dec(str(k))), "grey": why != "", "why": why})
    var rows: Array = []
    for row in it.get("fixed", []) + it.get("affixes", []):
        var a := Gear.affix_def(f.data, str(row[0]))
        var st := str(a.get("stat", row[0]))
        var why := stat_why(hero, st, str(a.get("kind", "")))
        rows.append({"label": str(a.get("name", row[0])), "value": fmt(float(row[1]), int(a.get("dec", 0))), "grey": why != "", "why": why,
            "fixed": it.get("fixed", []).has(row)})
    var out := {"uid": u, "name": str(it.name), "q": int(it.q), "level": int(it.level), "icon": slot_icon(str(it.slot)), "slot": str(it.slot),
        "type": str(ty.get("name", "")), "sub": sub, "base": base, "affixes": rows, "legend": "", "set": {}, "compare": {},
        "sell": Gear.sell_price(f.data, it), "lock": bool(it.get("lock", false)), "wearer": Gear.wearer(f.profile, u), "new": bool(it.get("new", false))}
    if it.has("legend"):
        out.legend = str(c.get("legends", {}).get(str(it.legend), {}).get("text", ""))
    if it.has("set"):
        out.set = set_view(str(it.set), hero)
    out.compare = compare(it, hero)
    return out

# A set as the hero wears it: parts (ticked when worn), pieces worn, the bonuses and whether reached.
func set_view(sid: String, hero: String) -> Dictionary:
    var sd: Dictionary = gcfg().get("sets", {}).get(sid, {})
    var worn := Gear.worn_items(f.profile, hero)
    var have := 0
    var parts: Array = []
    for i in range(sd.get("parts", []).size()):
        var pd: Dictionary = sd.parts[i]
        var on := worn.any(func(x): return str(x.get("set", "")) == sid and int(x.get("part", -1)) == i)
        if on:
            have += 1
        var pslot := str(Gear.type_def(f.data, str(pd.type)).get("slot", ""))
        parts.append({"name": str(pd.name), "short": str(pd.name).substr(2) if str(pd.name).length() > 2 else str(pd.name), "slot": pslot, "worn": on})
    var bonus: Array = []
    for need in sd.get("bonus", {}):
        bonus.append({"need": int(need), "text": str(sd.bonus[need].get("text", "")), "on": have >= int(need)})
    return {"id": sid, "name": str(sd.get("name", sid)), "have": have, "need": sd.get("parts", []).size(), "parts": parts, "bonus": bonus}

# The item against what hero wears in its slot: one row per stat that differs (at most kit_compare_max)
# and (KES-C-137) total {text 综合 +x %, gain, better, worse}: the 装备分 after wearing it, the whole kit
# (what it pushes out, a set made or broken) counted.
func compare(it: Dictionary, hero: String) -> Dictionary:
    var on_u := str(Gear.worn_of(f.profile, hero).get(str(it.slot), ""))
    if on_u == str(it.get("uid", "")):
        return {}
    var on := item(on_u)
    var a := Gear.item_stats(f.data, it)
    var b := Gear.item_stats(f.data, on) if not on.is_empty() else {"stats": {}, "tags": {}}
    var keys: Array = []
    for src in [a.stats, a.tags, b.stats, b.tags]:
        for k in src:
            if not keys.has(str(k)):
                keys.append(str(k))
    var rows: Array = []
    for k in keys:
        var d := float(a.stats.get(k, a.tags.get(k, 0.0))) - float(b.stats.get(k, b.tags.get(k, 0.0)))
        if absf(d) < 0.0005:
            continue
        var better := d < 0.0 if k in ["cd_mult", "dmg_taken"] else d > 0.0
        rows.append({"label": short_name(k), "value": fmt(d, stat_dec(k)), "better": better, "grey": stat_why(hero, k) != ""})
    var head := t("kit_cmp_empty") % slot_name(str(it.slot)) if on.is_empty() else t("kit_cmp_head")
    return {"head": head, "name": str(on.get("name", "")), "q": int(on.get("q", -1)), "level": int(on.get("level", 0)),
        "rows": rows.slice(0, int(f.ui.get("kit_compare_max", 6))), "total": total_line(it, hero)}     # KES-C-137 综合

# The detail popup's buttons for the item, by where it was opened: [{key, text, kind, rect, can, price}].
func item_buttons() -> Array:
    var it := item(uid)
    if it.is_empty():
        return []
    var P: Dictionary = L("kit_item")
    var who: String = f.hero_sel
    var wearer := Gear.wearer(f.profile, uid)
    var loose := wearer == ""
    var can_sell := loose and not bool(it.get("lock", false))
    var sell := {"key": "sell", "text": t("kit_sell"), "kind": "secondary", "rect": R(P.left), "can": can_sell, "price": Gear.sell_price(f.data, it)}
    match ctx:
        "doll":
            if wearer == who:
                return [{"key": "unequip", "text": t("unequip"), "kind": "normal", "rect": R(P.right), "can": true, "price": 0}]
            return [sell, {"key": "equip", "text": t("kit_equip"), "kind": "primary", "rect": R(P.right), "can": true, "price": 0}]
        "bag":
            if wearer == who:
                return [{"key": "unequip", "text": t("unequip"), "kind": "normal", "rect": R(P.right), "can": true, "price": 0}]
            return [sell, {"key": "equip", "text": t("kit_give") % hero_name(who), "kind": "primary", "rect": R(P.right), "can": true, "price": 0}]
        "reveal":
            return [{"key": "close", "text": t("kit_keep"), "kind": "secondary", "rect": R(P.left), "can": true, "price": 0},
                {"key": "equip", "text": t("kit_give") % hero_name(who), "kind": "primary", "rect": R(P.right), "can": true, "price": 0}]
        "result":
            var ids: Array = TeamRules.slots(f.roster.team).filter(func(x): return x != null).map(func(x): return str(x))
            var out: Array = []
            var row: Array = P.heroes
            var n := mini(ids.size(), row.size())
            for i in range(n):
                var h: String = ids[i]
                out.append({"key": "give:" + h, "text": hero_name(h) if n > 1 else t("kit_give") % hero_name(h), "kind": "primary" if i == 0 else "normal",
                    "rect": R(row[i]) if n > 1 else R(P.wide), "can": wearer != h, "price": 0})
            return out
    return []

func item_model() -> Dictionary:
    var who: String = f.hero_sel
    if ctx == "result":
        who = str(f.roster.team.lead)
    var v := item_view(uid, who)
    if v.is_empty():
        return {}
    v.merge({"buttons": item_buttons(), "hint": hint, "ctx": ctx, "pillar": ctx == "reveal" and int(v.q) >= Gear.YELLOW,
        "lock_rect": R(L("kit_item").lock), "panel": R(L("kit_item").panel), "give_line": t("kit_give_who") if ctx == "result" and item_buttons().size() > 1 else ""}, true)
    return v

# The rects of the grey rows of the detail as the view lays them out (rows from kit_item.rows_y, row_h each).
func detail_rows(v: Dictionary) -> Array:
    var P: Dictionary = L("kit_item")
    var out: Array = []
    var y := float(P.rows_y)
    for r in v.get("base", []):
        out.append({"rect": Rect2(P.panel[0], y, P.panel[2], P.row_h), "row": r})
        y += float(P.row_h)
    y += float(P.gap)
    for r in v.get("affixes", []):
        out.append({"rect": Rect2(P.panel[0], y, P.panel[2], P.row_h), "row": r})
        y += float(P.row_h)
    return out

func open_item(u: String, from: String, back := "") -> String:
    if item(u).is_empty():
        return "blocked"
    uid = u
    ctx = from
    pop_back = back
    pop = "item"
    hint = ""
    if bool(item(u).get("new", false)):
        f.profile = Gear.seen(f.profile, [u])
        f.save()
    return "item"

func _press_item(p: Vector2) -> String:
    for b in item_buttons():
        if b.rect.has_point(p):
            if not b.can:
                return "off"
            return item_act(str(b.key))
    if R(L("kit_item").lock).has_point(p):
        return toggle_lock()
    var v := item_view(uid, f.hero_sel if ctx != "result" else str(f.roster.team.lead))
    for r in detail_rows(v):
        if r.rect.has_point(p):
            hint = str(r.row.why)
            return "why" if hint != "" else "blocked"
    if not R(L("kit_item").panel).has_point(p):
        return close_item()
    return "blocked"

func close_item() -> String:
    var back := pop_back
    close()
    if back == "pick" and not open_list(slot).is_empty():
        pop = "pick"
    return "close"

func item_act(key: String) -> String:
    var it := item(uid)
    var who: String = f.hero_sel
    if key.begins_with("give:"):
        who = key.substr(5)
        key = "equip"
    match key:
        "equip":
            var r := Gear.equip(f.profile, who, uid, f.data)
            var from := str(r.get("from", ""))
            var ok := t("kit_ok_take") % [hero_name(who), str(it.name), hero_name(from)] if from != "" else t("kit_ok_equip") % [hero_name(who), str(it.name)]
            var res := apply_free(r, ok)
            if res == "ok":
                close()
                return "equip"
            return res
        "unequip":
            var res := apply_free(Gear.unequip(f.profile, who, str(it.slot), f.data), t("kit_ok_unequip") % [hero_name(who), str(it.name)])
            if res == "ok":
                close()
                return "unequip"
            return res
        "sell":
            if int(it.q) >= Gear.YELLOW:
                pop = "sell_one"
                return "ask"
            return sell_now([uid], "sell")
        "close":
            close()
            return "close"
    return "blocked"

func toggle_lock() -> String:
    var it := item(uid)
    if it.is_empty():
        return "blocked"
    f.profile = Gear.set_lock(f.profile, uid, not bool(it.get("lock", false)))
    f.save()
    return "lock" if bool(item(uid).get("lock", false)) else "unlock"

# A free change (wearing, the stash): accepted, saved; rejected, the reason. "ok" or "rejected".
func apply_free(r: Dictionary, ok_text: String) -> String:
    f.last_op = r
    if not r.ok:
        set_notice(err(r), false)
        return "rejected"
    f.profile = r.body
    f.save()
    set_notice(ok_text, true)
    return "ok"

# A spend (sell, buy, refresh) with its request ID: accepted, saved once; rejected, the reason.
func apply_op(r: Dictionary, ok_text: String) -> String:
    f.last_op = r
    if not r.ok:
        set_notice(err(r), false)
        return "rejected"
    if not bool(r.get("duplicate", false)):
        f.profile = r.body
        f.save()
    set_notice(ok_text, true)
    return "ok"

func err(r: Dictionary) -> String:
    var k := "kit_err_" + str(r.get("code", ""))
    var s := t(k) if f.ui.text.has(k) else (t("grow_err_" + str(r.code)) if f.ui.text.has("grow_err_" + str(r.code)) else str(r.code))
    return s % r.get("args", []) if s.count("%") > 0 and r.get("args", []).size() >= s.count("%") else s.replace("%s", "").replace("%d", "")

func set_notice(s: String, ok: bool):
    f.grow_notice = s
    f.grow_notice_ok = ok

func sell_now(uids: Array, what: String) -> String:
    var r := Gear.sell(f.profile, f.new_id("req"), uids, f.data)
    var res := apply_op(r, t("kit_ok_sell") % [uids.size(), int(r.get("receipt", {}).get("coins", 0))])
    if res == "ok":
        close()
        msel = msel.filter(func(u): return not uids.has(u))
        return what
    return res

# ---- the 装备 segment: the paper doll ----

func worn_uid(hero: String, s: String) -> String:
    return str(Gear.worn_of(f.profile, hero).get(s, ""))

# Loose items (bag, then stash) for slot s, best first (KES-C-137: what raises the shown hero's 装备分
# most, then quality and level).
func loose_for(s: String) -> Array:
    var out: Array = []
    for u in Gear.g(f.profile).get("bag", []) + Gear.g(f.profile).get("stash", []):
        if str(item(str(u)).get("slot", "")) == s:
            out.append(str(u))
    var hero: String = f.hero_sel
    var bd := board()
    out.sort_custom(func(a, b):
        var ga := float(bd.get(a, {}).get(hero, {}).get("gain", 0.0))
        var gb := float(bd.get(b, {}).get(hero, {}).get("gain", 0.0))
        if absf(ga - gb) > GearScore.EPS:
            return ga > gb
        return Gear.score(item(a)) > Gear.score(item(b)))
    return out

func any_new() -> bool:
    for u in Gear.g(f.profile).get("bag", []) + Gear.g(f.profile).get("stash", []):
        if bool(item(str(u)).get("new", false)):
            return true
    return false

# The first new loose item (bag before stash), "" none.
func first_new() -> String:
    for u in Gear.g(f.profile).get("bag", []) + Gear.g(f.profile).get("stash", []):
        if bool(item(str(u)).get("new", false)):
            return str(u)
    return ""

func two_hander(hero: String) -> Dictionary:
    var m := item(worn_uid(hero, "main"))
    return m if not m.is_empty() and Gear.two_hand(f.data, m) else {}

func doll_model() -> Dictionary:
    var hero: String = f.hero_sel
    var D: Dictionary = L("kit_doll")
    var slots: Array = []
    var th := two_hander(hero)
    for s in gcfg().get("slots", []):
        var it := item(worn_uid(hero, str(s)))
        var blocked: bool = str(s) == "off" and not th.is_empty()
        slots.append({"slot": str(s), "label": slot_name(str(s)), "uid": str(it.get("uid", "")), "q": int(it.get("q", -1)), "level": int(it.get("level", 0)),
            "icon": slot_icon(str(s)), "rect": R(D[str(s)]), "picked": slot == str(s) and pop != "", "blocked": blocked,
            "blocked_q": int(th.get("q", -1)), "name": str(it.get("name", "")), "better": slot_better(hero, str(s))})
    var bonus := Gear.hero_bonus(f.data, Gear.worn_items(f.profile, hero))
    var set_line := {}
    var best := ""
    for sid in bonus.sets:
        if best == "" or int(bonus.sets[sid]) > int(bonus.sets[best]):
            best = str(sid)
    if best != "":
        var sv := set_view(best, hero)
        var top := {}
        var nxt := {}
        for b in sv.bonus:
            if b.on:
                top = b
            elif nxt.is_empty():
                nxt = b
        var line2 := ""
        if not nxt.is_empty():
            var miss: Array = sv.parts.filter(func(x): return not x.worn)
            if int(nxt.need) - int(sv.have) == 1 and miss.size() == 1:
                line2 = t("kit_set_miss") % [int(nxt.need), str(miss[0].name), slot_name(str(miss[0].slot))]
            else:
                line2 = t("kit_set_next") % [int(nxt.need), str(nxt.text)]
        elif sv.bonus.size() > 1:
            line2 = t("kit_set_next") % [int(sv.bonus[sv.bonus.size() - 1].need), str(sv.bonus[sv.bonus.size() - 1].text)]
        set_line = {"name": str(sv.name), "have": int(sv.have), "need": int(sv.need), "text": str(top.get("text", "")),
            "line": t("kit_set_head") % [str(sv.name), int(sv.have), int(sv.need)], "line2": line2, "on": not top.is_empty()}
    var bag: Array = Gear.g(f.profile).get("bag", [])
    return {"hero": hero, "slots": slots, "two_hand": {"name": str(th.name), "type": str(Gear.type_def(f.data, str(th.type)).get("name", "")), "q": int(th.q)} if not th.is_empty() else {},
        "set": set_line, "stats": hero_chips(hero, bonus), "bag_text": t("bag_count") % [bag.size(), Gear.bag_size(f.data)],
        "bag_dot": any_new(), "stash": Gear.g(f.profile).get("stash", []).size(),
        "market_open": market_open(), "market_code": f.feature_code("market"),
        "notice": f.grow_notice, "notice_ok": f.grow_notice_ok,
        # KES-C-137: 一键换装 ▲n (grey with nothing to change) and 全队换装 (grey when no one of the team has).
        "auto_n": auto_n(hero), "auto_text": f.text("hero_auto"), "team_can": team_can(), "team_text": t("kit_team_auto")}

func market_open() -> bool:
    return Gear.market_open(f.profile, f.data) and f.feature_open("market")

# Six numbers under the doll (design 11.1): a fighter 生命 攻击 护甲 暴击 受伤 攻速, a caster 生命 法强
# <its best school> 暴击 护甲 出招, with the gear's share in the percentages.
func hero_chips(hero: String, bonus: Dictionary) -> Array:
    var nums := {}
    for n in f.hero_numbers(hero):
        nums[str(n.key)] = str(n.value)
    var gs: Dictionary = bonus.get("stats", {})
    var out: Array = [{"icon": "icon_heart", "label": short_name("hp"), "value": nums.get("hp", "0")}]
    if hero_lean(hero) == "phys":
        out.append({"icon": "icon_attack", "label": short_name("atk"), "value": nums.get("atk", "0")})
        out.append({"icon": "icon_armor", "label": short_name("armor"), "value": nums.get("armor", "0")})
        out.append({"icon": "icon_bolt", "label": short_name("crit"), "value": nums.get("crit", "0%")})
        out.append({"icon": "icon_shield", "label": short_name("dmg_taken"), "value": fmt(float(gs.get("dmg_taken", 0.0)), 3)})
        out.append({"icon": "icon_speed", "label": short_name("atk_speed"), "value": fmt(float(gs.get("atk_speed", 0.0)), 3)})
    else:
        out.append({"icon": "icon_bolt", "label": short_name("spell"), "value": nums.get("spell", "0")})
        var top := ""
        for sch in hero_schools(hero):
            if sch == "physical":
                continue
            if top == "" or float(gs.get("spell_" + sch, 0.0)) > float(gs.get("spell_" + top, 0.0)):
                top = sch
        out.append({"icon": "icon_talent_point", "label": short_name("spell_" + top), "value": fmt(float(gs.get("spell_" + top, 0.0)), 0)})
        out.append({"icon": "icon_attack", "label": short_name("crit"), "value": nums.get("crit", "0%")})
        out.append({"icon": "icon_armor", "label": short_name("armor"), "value": nums.get("armor", "0")})
        out.append({"icon": "icon_cooldown", "label": short_name("cd_mult"), "value": fmt(float(gs.get("cd_mult", 0.0)), 3)})
    return out

func press_doll(p: Vector2) -> String:
    var D: Dictionary = L("kit_doll")
    for s in gcfg().get("slots", []):
        if R(D[str(s)]).has_point(p):
            return tap_slot(str(s))
    if R(L("kit_auto")).has_point(p):
        return auto() if auto_n(f.hero_sel) > 0 else "off"
    if R(L("kit_team")).has_point(p):
        return team() if team_can() else "off"
    return "blocked"

# A slot: its list (what is worn there and the loose items for it); nothing loose: the worn item's
# detail; nothing at all: says so. The off hand under a two-handed weapon opens the weapon.
func tap_slot(s: String) -> String:
    var hero: String = f.hero_sel
    f.grow_notice = ""
    slot = s
    var th := two_hander(hero)
    if s == "off" and not th.is_empty() and loose_for("off").is_empty():
        return open_item(str(th.uid), "doll")
    if not loose_for(s).is_empty():
        pop = "pick"
        return "pick"
    var w := worn_uid(hero, s)
    if w != "":
        return open_item(w, "doll")
    set_notice(t("kit_none_for") % slot_name(s), false)
    return "empty"

# The list popup: {title, worn {uid, name, q, level, icon, rect}, cells [{uid, q, level, icon, new, lock, rect}], more}.
func open_list(s: String) -> Dictionary:
    if s == "":
        return {}
    var P: Dictionary = L("kit_pick")
    var hero: String = f.hero_sel
    var loose := loose_for(s)
    var w := item(worn_uid(hero, s))
    var cells: Array = []
    for i in range(mini(loose.size(), P.cells.size())):
        var it := item(str(loose[i]))
        var c := {"uid": str(loose[i]), "q": int(it.q), "level": int(it.level), "icon": slot_icon(s), "new": bool(it.get("new", false)),
            "lock": bool(it.get("lock", false)), "rect": R(P.cells[i]), "name": str(it.name)}
        c.merge(mark(str(loose[i]), hero), true)
        cells.append(c)
    return {"title": t("kit_pick_title") % [slot_name(s), loose.size()], "slot": s,
        "worn": {"uid": str(w.uid), "name": str(w.name), "q": int(w.q), "level": int(w.level), "icon": slot_icon(s), "rect": R(P.worn),
            "line": t("kit_pick_worn") % [str(w.name), int(w.level)]} if not w.is_empty() else {},
        "cells": cells, "more": maxi(0, loose.size() - cells.size()), "panel": R(P.panel), "close": R(P.close)}

func _press_pick(p: Vector2) -> String:
    var m := open_list(slot)
    if m.is_empty():
        close()
        return "close"
    if not m.worn.is_empty() and m.worn.rect.has_point(p):
        return open_item(str(m.worn.uid), "doll", "pick")
    for c in m.cells:
        if c.rect.has_point(p):
            return open_item(str(c.uid), "doll", "pick")
    if m.close.has_point(p) or not m.panel.has_point(p):
        close()
        return "close"
    return "blocked"

func auto() -> String:
    var r := Gear.auto_equip(f.profile, f.hero_sel, f.data)
    var parts: Array = r.get("changes", []).map(func(c): return str(c.name))
    var res := apply_free(r, t("kit_ok_auto") % [hero_name(f.hero_sel), "、".join(parts)])
    return "auto" if res == "ok" else res

# KES-C-137 全队换装: the team's heroes in turn (the most raised first), loose unlocked items only;
# the notice names how many each one put on.
func team() -> String:
    var r := GearScore.team_equip(f.profile, team_ids(), f.data)
    var per := {}
    var order: Array = []
    for c in r.get("changes", []):
        if not per.has(c.hero):
            per[c.hero] = 0
            order.append(str(c.hero))
        per[c.hero] += 1
    var parts: Array = order.map(func(h): return t("kit_team_part") % [hero_name(h), int(per[h])])
    var res := apply_free(r, t("kit_ok_team") % "、".join(parts))
    return "team" if res == "ok" else res

# ---- popups (whichever page) ----

func press_pop(p: Vector2) -> String:
    match pop:
        "pick":
            return _press_pick(p)
        "item":
            return _press_item(p)
        "sell_one", "quick_yellow", "sell_yellow", "buy":
            var C: Dictionary = L("kit_confirm")
            if R(C.yes).has_point(p):
                return confirm_yes()
            if R(C.no).has_point(p) or not R(C.box).has_point(p):
                return confirm_no()
            return "blocked"
        "filter":
            var F: Array = L("kit_filter_cells")
            var keys: Array = [""] + gcfg().get("slots", [])
            for i in range(mini(keys.size(), F.size())):
                if R(F[i]).has_point(p):
                    bag_filter = str(keys[i])
                    close()
                    return "filter:" + (bag_filter if bag_filter != "" else "all")
            close()
            return "close"
        "quick":
            return _press_quick(p)
        "odds":
            close()
            return "close"
    return "blocked"

func confirm_yes() -> String:
    var what := pop
    match what:
        "sell_one":
            return sell_now([uid], "sell")
        "quick_yellow":
            return quick_sell_now()
        "sell_yellow":
            return market_sell_now()
        "buy":
            return buy_now()
    return "blocked"

func confirm_no() -> String:
    match pop:
        "sell_one":
            pop = "item"
        "quick_yellow":
            pop = "quick"
        _:
            close()
    return "cancel"

# The confirm box's question and its yes button: {title, line, yes, yes_kind, box, yes_rect, no_rect}.
func confirm_model() -> Dictionary:
    var C: Dictionary = L("kit_confirm")
    var out := {"box": R(C.box), "yes_rect": R(C.yes), "no_rect": R(C.no), "no": t("kit_cancel"), "yes_kind": "danger"}
    match pop:
        "sell_one":
            var it := item(uid)
            out.merge({"title": t("kit_ask_sell_one") % str(it.get("name", "")), "line": t("kit_ask_gain") % Gear.sell_price(f.data, it), "yes": t("kit_sell")}, true)
        "quick_yellow":
            var l := quick_now()
            out.merge({"title": t("kit_ask_yellow") % count_q(l, Gear.YELLOW), "line": t("kit_ask_gain") % price_of(l), "yes": t("kit_sell")}, true)
        "sell_yellow":
            out.merge({"title": t("kit_ask_yellow") % count_q(msel, Gear.YELLOW), "line": t("kit_ask_gain") % price_of(msel), "yes": t("kit_sell")}, true)
        "buy":
            var e := shelf_entry(buy_i)
            out.merge({"title": t("kit_ask_buy") % int(e.get("price", 0)), "line": shelf_line(e),
                "yes": t("kit_buy"), "yes_kind": "primary"}, true)
    return out

func count_q(uids: Array, q: int) -> int:
    return uids.filter(func(u): return int(item(str(u)).get("q", -1)) == q).size()

func price_of(uids: Array) -> int:
    var n := 0
    for u in uids:
        n += Gear.sell_price(f.data, item(str(u)))
    return n

# ---- 背包 (overlay "bag") ----

func open_bag() -> String:
    reset()
    f.overlay = "bag"
    f.grow_notice = ""
    return "bag"

func bag_uids() -> Array:
    var out: Array = []
    for u in Gear.g(f.profile).get("bag", []):
        if bag_filter == "" or str(item(str(u)).get("slot", "")) == bag_filter:
            out.append(str(u))
    var by_q := bag_sort != "level"
    # KES-C-137 更好: better for someone first, the most raised (for whoever it raises most) first.
    var up := {}
    if bag_sort == "better":
        for u in out:
            var hs := better_for(u)
            up[u] = float(gain_of(u, hs[0]).gain) if not hs.is_empty() else -INF
    out.sort_custom(func(a, b):
        if bag_sort == "better" and float(up[a]) != float(up[b]):
            return float(up[a]) > float(up[b])
        var x := item(a)
        var y := item(b)
        var ka := [int(x.q), int(x.level)] if by_q else [int(x.level), int(x.q)]
        var kb := [int(y.q), int(y.level)] if by_q else [int(y.level), int(y.q)]
        if ka[0] != kb[0]:
            return ka[0] > kb[0]
        if ka[1] != kb[1]:
            return ka[1] > kb[1]
        return str(a) < str(b))
    return out

func cell(u: String, r: Rect2) -> Dictionary:
    var it := item(u)
    return {"uid": u, "q": int(it.q), "level": int(it.level), "icon": slot_icon(str(it.slot)), "new": bool(it.get("new", false)),
        "lock": bool(it.get("lock", false)), "rect": r, "picked": msel.has(u), "can_tick": int(it.q) <= Gear.YELLOW and not bool(it.get("lock", false))}

func bag_model() -> Dictionary:
    var G: Array = L("kit_grid")
    var uids := bag_uids()
    var cells: Array = []
    for i in range(mini(uids.size(), G.size())):
        var c := cell(str(uids[i]), R(G[i]))
        c.merge(mark(str(uids[i]), f.hero_sel), true)       # KES-C-137 (the market's 卖出 grid goes without)
        cells.append(c)
    var stash: Array = Gear.g(f.profile).get("stash", [])
    var shown: Array = []
    for i in range(mini(stash.size(), int(f.ui.get("kit_stash_shown", 6)))):
        var it := item(str(stash[i]))
        shown.append({"uid": str(stash[i]), "q": int(it.q), "icon": slot_icon(str(it.slot))})
    var bag: Array = Gear.g(f.profile).get("bag", [])
    return {"title": t("bag_count") % [bag.size(), Gear.bag_size(f.data)], "coins": f.coins(), "cells": cells, "empty": G.size() - cells.size(),
        "slots_left": maxi(0, Gear.bag_size(f.data) - bag.size()),
        "stash": shown, "stash_n": stash.size(), "stash_more": maxi(0, stash.size() - shown.size()),
        "stash_line": t("kit_stash") % stash.size(), "can_take": not stash.is_empty() and Gear.bag_free(f.profile, f.data) > 0,
        "filter_text": t("kit_filter") % (slot_name(bag_filter) if bag_filter != "" else t("kit_all")),
        "sort_text": t("kit_sort_" + bag_sort), "notice": f.grow_notice, "notice_ok": f.grow_notice_ok,
        "can_quick": not Gear.quick_list(f.profile, [0, 1, 2], f.data).is_empty()}

func press_bag(p: Vector2) -> String:
    if pop != "":
        return press_pop(p)
    if R(L("page_back")).has_point(p):
        return back_to_hero()
    if R(L("kit_stash_take")).has_point(p):
        return take_stash()
    if R(L("kit_filter_btn")).has_point(p):
        pop = "filter"
        return "filter"
    if R(L("kit_sort_btn")).has_point(p):
        bag_sort = {"q": "level", "level": "better"}.get(bag_sort, "q")      # 品质 → 等级 → 更好 (KES-C-137)
        return "sort:" + bag_sort
    if R(L("kit_quick_btn")).has_point(p):
        if Gear.quick_list(f.profile, [0, 1, 2], f.data).is_empty():
            set_notice(t("kit_err_nothing"), false)
            return "rejected"
        quick = default_quick()
        keep_better = bool(gcfg().get("bag", {}).get("keep_better", true))
        pop = "quick"
        return "quick"
    for c in bag_model().cells:
        if c.rect.has_point(p):
            return open_item(str(c.uid), "bag")
    return "blocked"

func back_to_hero() -> String:
    reset()
    f.overlay = "hero"
    f.grow_notice = ""
    return "back"

func take_stash() -> String:
    var n := Gear.take_stash(f.profile, f.data)
    if is_same(n, f.profile):
        set_notice(t("kit_err_bag_full") if not Gear.g(f.profile).get("stash", []).is_empty() else t("kit_err_stash_empty"), false)
        return "rejected"
    var moved: int = Gear.g(f.profile).get("stash", []).size() - Gear.g(n).get("stash", []).size()
    f.profile = n
    f.save()
    set_notice(t("kit_ok_take_stash") % moved, true)
    return "take"

# KES-C-139 保留更好的: the loose items better for an owned hero (the 更好 board), kept out of 一键卖出 while ticked.
func better_uids() -> Array:
    var bd := board()
    return bd.keys().filter(func(u): return not better_for(str(u)).is_empty()).map(func(u): return str(u))

func quick_keep() -> Array:
    return better_uids() if keep_better else []

# What 卖出 sells now: the ticked qualities, less the better ones while 保留更好的 is ticked.
func quick_now() -> Array:
    return Gear.quick_list(f.profile, quick, f.data, quick_keep())

# 一键卖出 rows: [{q, name, n, coins, on, rect}] for the qualities it may sell (what each would sell, the
# better ones left out while 保留更好的 is ticked), the 保留更好的 row (KES-C-139: {on, n (the better ones of
# the ticked qualities it keeps), text, rect}), the locked count, the total.
func quick_model() -> Dictionary:
    var P: Dictionary = L("kit_quick")
    var rows: Array = []
    var allowed: Array = gcfg().get("bag", {}).get("quick_sell", [0, 1, 2])
    var keep := quick_keep()
    for i in range(allowed.size()):
        var q := int(allowed[i])
        var l := Gear.quick_list(f.profile, [q], f.data, keep)
        rows.append({"q": q, "name": Gear.quality_name(f.data, q), "n": l.size(), "coins": price_of(l), "on": quick.has(q), "rect": R(P.rows[i]),
            "count": t("kit_count") % l.size()})
    var locked := 0
    for u in Gear.g(f.profile).get("bag", []) + Gear.g(f.profile).get("stash", []):
        if bool(item(str(u)).get("lock", false)):
            locked += 1
    var picked := Gear.quick_list(f.profile, quick, f.data, keep)
    var kept: int = Gear.quick_list(f.profile, quick, f.data).size() - Gear.quick_list(f.profile, quick, f.data, better_uids()).size()
    var out := {"rows": rows, "locked": locked, "locked_line": t("kit_locked_n") % locked, "n": picked.size(), "coins": price_of(picked),
        "panel": R(P.panel), "no": R(P.no), "yes": R(P.yes), "sell_text": t("kit_sell_n") % picked.size(), "title": t("kit_quick"),
        "locked_y": float(P.get("locked_y", P.panel[1] + 412))}
    if P.has("keep"):
        out["keep"] = {"on": keep_better, "n": kept, "text": t("kit_keep_better") % kept, "rect": R(P.keep)}
    return out

func _press_quick(p: Vector2) -> String:
    var m := quick_model()
    for r in m.rows:
        if r.rect.has_point(p):
            if quick.has(int(r.q)):
                quick.erase(int(r.q))
            else:
                quick.append(int(r.q))
            return "tick"
    if m.has("keep") and m.keep.rect.has_point(p):
        keep_better = not keep_better
        return "keep"
    if m.yes.has_point(p):
        if int(m.n) == 0:
            return "off"
        if count_q(quick_now(), Gear.YELLOW) > 0:
            pop = "quick_yellow"
            return "ask"
        return quick_sell_now()
    if m.no.has_point(p) or not m.panel.has_point(p):
        close()
        return "close"
    return "blocked"

func quick_sell_now() -> String:
    var r := Gear.quick_sell(f.profile, f.new_id("req"), quick, f.data, quick_keep())
    var res := apply_op(r, t("kit_ok_sell") % [r.get("receipt", {}).get("items", []).size(), int(r.get("receipt", {}).get("coins", 0))])
    close()
    return "quick_sell" if res == "ok" else res

# ---- 市场 (overlay "market") ----

func open_market() -> String:
    if not market_open():
        return "locked"
    reset()
    mtab = "gamble"
    msel = []
    var n := Gear.ensure_shelf(f.profile, f.data)
    if not is_same(n, f.profile):
        f.profile = n
        f.save()
    f.overlay = "market"
    f.grow_notice = ""
    return "market"

func shelf_entry(i: int) -> Dictionary:
    var v := Gear.shelf_view(f.profile, f.data)
    return v[i] if i >= 0 and i < v.size() else {}

# A shelf item as the card and the buy confirm name it: the type for a weapon ("法杖"), else the slot
# ("项链"), then the lean ("法术").
func shelf_line(e: Dictionary) -> String:
    var what := str(e.get("name", "")) if str(e.get("slot", "")) == "main" else slot_name(str(e.get("slot", "")))
    return "%s · %s" % [what, str(gcfg().get("lean_names", {}).get(str(e.get("lean", "")), ""))]

func market_model() -> Dictionary:
    var S: Array = L("kit_shelf")
    var cards: Array = []
    var v := Gear.shelf_view(f.profile, f.data)
    for i in range(mini(v.size(), S.size())):
        var e: Dictionary = v[i]
        cards.append({"i": i, "slot": str(e.slot), "icon": slot_icon(str(e.slot)), "line": shelf_line(e), "price": int(e.price), "sold": bool(e.sold), "rect": R(S[i]),
            "afford": f.coins() >= int(e.price)})
    var mk: Dictionary = Gear.g(f.profile).get("market", {})
    var free := bool(mk.get("free", false))
    var G: Array = L("kit_mgrid")
    var uids := []
    for u in Gear.g(f.profile).get("bag", []):
        uids.append(str(u))
    uids.sort_custom(func(a, b): return Gear.score(item(a)) > Gear.score(item(b)) if int(item(a).q) != int(item(b).q) else str(a) < str(b))
    var cells: Array = []
    for i in range(mini(uids.size(), G.size())):
        cells.append(cell(str(uids[i]), R(G[i])))
    var tabs: Array = []
    for k in ["gamble", "sell"]:
        tabs.append({"key": k, "label": t("kit_tab_" + k), "rect": R(L("kit_mtabs")[k]), "selected": mtab == k})
    return {"tab": mtab, "tabs": tabs, "coins": f.coins(), "level_text": t("kit_shelf_level") % int(mk.get("level", Gear.market_level(f.profile, f.data))),
        "cards": cards, "free": free, "refresh_price": 0 if free else Gear.refresh_price(f.data, Gear.market_level(f.profile, f.data)),
        "cells": cells, "picked": msel.size(), "picked_coins": price_of(msel), "picked_line": t("kit_picked") % msel.size(),
        "sell_text": t("kit_sell_n") % msel.size(), "notice": f.grow_notice, "notice_ok": f.grow_notice_ok}

func press_market(p: Vector2) -> String:
    if pop != "":
        return press_pop(p)
    if R(L("page_back")).has_point(p):
        return back_to_hero()
    for k in ["gamble", "sell"]:
        if R(L("kit_mtabs")[k]).has_point(p):
            mtab = k
            f.grow_notice = ""
            return "tab:" + k
    if mtab == "gamble":
        if R(L("kit_odds")).has_point(p):
            pop = "odds"
            return "odds"
        if R(L("kit_refresh")).has_point(p):
            return refresh()
        for c in market_model().cards:
            if c.rect.has_point(p):
                if c.sold:
                    return "sold"
                if not c.afford:
                    set_notice(t("kit_err_coins") % int(c.price), false)
                    return "rejected"
                buy_i = int(c.i)
                pop = "buy"
                return "ask"
        return "blocked"
    if R(L("kit_msel_wb")).has_point(p):
        msel = []
        for u in Gear.g(f.profile).get("bag", []):
            var it := item(str(u))
            if int(it.q) <= Gear.BLUE and not bool(it.get("lock", false)):
                msel.append(str(u))
        return "pick_wb"
    if R(L("kit_msell")).has_point(p):
        if msel.is_empty():
            return "off"
        if count_q(msel, Gear.YELLOW) > 0:
            pop = "sell_yellow"
            return "ask"
        return market_sell_now()
    for c in market_model().cells:
        if c.rect.has_point(p):
            if not c.can_tick:
                set_notice(t("kit_err_locked") % str(item(str(c.uid)).name) if c.lock else t("kit_no_tick"), false)
                return "rejected"
            if msel.has(c.uid):
                msel.erase(c.uid)
            else:
                msel.append(c.uid)
            return "tick"
    return "blocked"

func market_sell_now() -> String:
    var l := msel.duplicate()
    return sell_now(l, "sell")

func refresh() -> String:
    var r := Gear.refresh(f.profile, f.new_id("req"), f.data)
    var res := apply_op(r, t("kit_ok_refresh_free") if bool(r.get("receipt", {}).get("free", false)) else t("kit_ok_refresh") % -int(r.get("receipt", {}).get("coins", 0)))
    return "refresh" if res == "ok" else res

func buy_now() -> String:
    var i := buy_i
    var r := Gear.buy(f.profile, f.new_id("req"), i, f.data)
    var got: Dictionary = r.get("receipt", {}).get("item", {})
    var res := apply_op(r, t("kit_ok_buy") % [str(got.get("name", "")), -int(r.get("receipt", {}).get("coins", 0))])
    close()
    if res != "ok":
        return res
    open_item(str(got.uid), "reveal")
    return "buy"

# The 概率 popup: one row per quality the market can give (name, colour, odds).
func odds_model() -> Dictionary:
    var rows: Array = []
    var odds: Array = gcfg().get("market", {}).get("odds", [])
    for q in range(odds.size()):
        if float(odds[q]) > 0.0:
            var pct := float(odds[q]) * 100.0
            rows.append({"q": q, "name": Gear.quality_name(f.data, q) + " · " + str(gcfg().qualities[q].get("title", "")),
                "value": ("%.0f%%" if absf(pct - roundf(pct)) < 0.05 else "%.1f%%") % pct})
    return {"title": t("kit_odds_title"), "rows": rows, "box": R(L("kit_odds_box")), "close": R(L("kit_odds_close")), "line": t("kit_odds_line")}

# ---- the result's chest ----

func chest_items() -> Array:
    var out: Array = []
    for d in f.receipt.get("drops", []):
        if d is Dictionary and d.has("uid"):
            out.append(d)
    return out

# The chest under the result's rewards (new gear on, a victory with a chest): {kind, open, rect,
# best_q (the lid's light, -1 under yellow), title, cards [{uid, name, q, level, icon, sub, tag,
# rect, exists, better}], bag_line}; {} when the run has no chest.
func chest_model(lift: float) -> Dictionary:
    var items := chest_items()
    var kind := str(f.receipt.get("chest", ""))
    if items.is_empty() or kind == "" or f.trial:
        return {}
    var C: Dictionary = L("kit_chest")
    var y := float(C.y) - lift
    var best := -1
    for d in items:
        best = maxi(best, int(d.get("q", 0)))
    var n := items.size()
    var cw := float(C.card_w)
    var gap := float(C.gap)
    var cx := float(L("kit_wear").side_cx) if wear_side() else 360.0      # KES-C-140: 全部换上 beside it
    var x0 := cx - (n * cw + (n - 1) * gap) * 0.5
    var cards: Array = []
    for i in range(n):
        var d: Dictionary = items[i]
        var it := item(str(d.uid))
        var na: int = it.get("affixes", []).size() + it.get("fixed", []).size()
        var to := str(d.get("to", "bag"))
        var tag := t("drop_stash_tag") if to == "stash" else ("" if to == "sold" else (t("levelup_new") if bool(it.get("new", false)) else ""))
        var sub := t("kit_card_sold") % int(d.get("coins", 0)) if to == "sold" else t("kit_card_sub") % [int(d.level), na]
        cards.append({"uid": str(d.uid), "name": str(d.name), "q": int(d.q), "level": int(d.level), "icon": slot_icon(str(d.slot)), "sub": sub,
            "tag": tag, "rect": Rect2(x0 + i * (cw + gap), y + float(C.card_y), cw, float(C.card_h)), "exists": not it.is_empty(),
            "better": not f.trial and team_better(str(d.uid))})      # KES-C-137: better for a hero of the team
    var bag: Array = Gear.g(f.profile).get("bag", [])
    var boss := kind == "boss"
    return {"kind": kind, "boss": boss, "open": chest_open, "best_q": best if best >= Gear.YELLOW else -1,
        "rect": Rect2(cx - float(C.box_w) * 0.5, y, float(C.box_w), float(C.h)), "area": Rect2(96, y, 528, float(C.h)),
        "title": t("kit_boss_chest") if boss else t("kit_chest"), "tap": t("kit_chest_tap"), "cards": cards,
        "bag_line": t("bag_count") % [bag.size(), Gear.bag_size(f.data)]}

# A press on the result with the new gear on: the popup first, then the chest (closed: open it;
# open: a card's detail). "" when the press is not the chest's.
func press_result(p: Vector2, lift: float) -> String:
    if pop != "":
        return press_pop(p)
    var wm := wear_model(lift)
    if not wm.is_empty() and int(wm.n) > 0 and wm.button.has_point(p):
        return wear_all()
    var m := chest_model(lift)
    if m.is_empty():
        return ""
    if not chest_open:
        if m.rect.has_point(p):
            chest_open = true
            return "chest_open"
        return ""
    for c in m.cards:
        if c.rect.has_point(p) and c.exists:
            return open_item(str(c.uid), "result")
    return ""

# ---- KES-C-140 the result's 全部换上 (design KES-C-134 v2 section 5, plan R-A) ----

# This run's own items as booked (the chest's and 本局拾取's, the elites' among them) still loose and
# unlocked: what 全部换上 may put on.
func run_items() -> Array:
    var out: Array = []
    if f.trial:
        return out
    for d in f.receipt.get("drops", []) + f.receipt.get("finds", []):
        if not (d is Dictionary) or str(d.get("uid", "")) == "" or str(d.get("to", "bag")) == "sold":
            continue
        var u := str(d.uid)
        var it := item(u)
        if not it.is_empty() and Gear.place(f.profile, u) in ["bag", "stash"] and not bool(it.get("lock", false)) and not out.has(u):
            out.append(u)
    return out

# Of them, the ones better for a hero of the team (the ▲ n of the row).
func run_better() -> Array:
    return run_items().filter(func(u): return team_better(str(u)))

# The row under 本局拾取: {n, line, ok, side, rect, button (Rect2(): none), button_text}; {} when there is
# nothing better and 全部换上 was not pressed (no row). Its place is where the view draws it: under the chest
# (or the reward chips) and the 本局拾取 strip with its sold line. On a first clear whose 新功能 strip and
# slot line fill the panel (本局拾取 is a chip) there is no room under them: it stands beside the chest's one
# card (side; the chest moves left), a short count over the button.
func wear_model(lift: float) -> Dictionary:
    if f.trial or not Gear.on(f.data) or f.receipt.is_empty():
        return {}
    var n := run_better().size()
    if n == 0 and wear_note == "":
        return {}
    var W: Dictionary = L("kit_wear")
    var side := wear_side()
    var r: Rect2
    var b := Rect2()
    if side:
        var C: Dictionary = L("kit_chest")
        var y0 := float(C.y) - lift + float(C.card_y)
        r = Rect2(float(W.side_x), y0, float(W.side_w), float(C.card_h))
        if n > 0:
            b = Rect2(r.position.x, r.end.y - float(W.side_btn_h), r.size.x, float(W.side_btn_h))
    else:
        r = Rect2(float(W.x), wear_y(lift), float(W.w), float(W.h))
        if n > 0:
            b = Rect2(r.end.x - float(W.btn_w), r.position.y + (r.size.y - float(W.btn_h)) * 0.5, float(W.btn_w), float(W.btn_h))
    var line := t("kit_wear_side" if side else "kit_wear_line") % n
    var ok := true
    if wear_note != "" and (n == 0 or not wear_ok):
        line = wear_note        # what the press did (all on), or why nothing moved (the button stays)
        ok = wear_ok
    return {"n": n, "line": line, "ok": ok, "side": side, "rect": r, "button": b, "button_text": t("kit_wear_all")}

# Beside the chest: 本局拾取 folded into a chip with the slot line under the 新功能 strip, the chest with one
# card (the panel has no row left under them).
func wear_side() -> bool:
    if not bool(f.result_model().get("haul", {}).get("chip", false)) or f.slot_line() == "" or chest_items().size() != 1:
        return false
    return wear_note != "" or not run_better().is_empty()

func wear_y(lift: float) -> float:
    var C: Dictionary = L("result_cells")
    var W: Dictionary = L("kit_wear")
    var ch := chest_model(lift)
    var y: float = (ch.rect.end.y if not ch.is_empty() else float(C.y) - lift + 48.0) + 8.0
    var hm: Dictionary = f.result_model().get("haul", {})
    if not hm.is_empty() and not bool(hm.get("chip", false)):
        y += float(W.haul_h) + (float(W.sold_h) if str(hm.get("sold_line", "")) != "" else 0.0) + 8.0
    return y

# 全部换上: one 全队换装 with only this run's items (GearScore.team_equip pool), saved at once; what comes
# off goes to the bag. The row then says who put on how many (or why nothing moved).
func wear_all() -> String:
    var r := GearScore.team_equip(f.profile, team_ids(), f.data, run_items())
    var per := {}
    var order: Array = []
    for c in r.get("changes", []):
        if not per.has(c.hero):
            per[c.hero] = 0
            order.append(str(c.hero))
        per[c.hero] += 1
    var parts: Array = order.map(func(h): return t("kit_team_part") % [hero_name(h), int(per[h])])
    var side := wear_side()
    var res := apply_free(r, t("kit_wear_side_done") % r.get("changes", []).size() if side else t("kit_wear_done") % "、".join(parts))
    wear_ok = res == "ok"
    wear_note = f.grow_notice
    f.refresh_haul()
    return "wear_all" if res == "ok" else res

# ---- intro targets (unlocks.json kit intros) ----

# "kit:new": the doll slot of the first new loose item; "pick:new": that item's cell in the open list;
# "act": the detail's main button (wearing it). An empty rect when it is not on the page.
func intro_target(what: String) -> Rect2:
    match what:
        "kit:new":
            var u := first_new()
            if u == "" or f.overlay != "hero" or f.hero_seg != "gear" or pop != "":
                return Rect2()
            return R(L("kit_doll")[str(item(u).slot)])
        "pick:new":
            if pop != "pick":
                return Rect2()
            for c in open_list(slot).get("cells", []):
                if c.new:
                    return c.rect
            return Rect2()
        "act":
            if pop != "item":
                return Rect2()
            for b in item_buttons():
                if str(b.key) == "equip" and b.can:
                    return b.rect
            return Rect2()
    return Rect2()

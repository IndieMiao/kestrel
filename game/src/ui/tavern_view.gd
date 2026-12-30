extends RefCounted
# K07 tavern drawing. Called from battle_view.gd's overlay layer with the view node (for
# its draw helpers and font) and the open tavern flow (src/meta/tavern_flow.gd: the formal
# tavern, or the dev test pool in development builds); only reads the flow's models. The
# main screen draws the buttons the flow lists (main_model().buttons); the red badge only
# when the flow has a label ("开发测试池"). Cards are geometric placeholders (hero icon,
# tier frame); the docs/04 reveal art (SR flip, SSR blink, UR gate) is not made yet, only its
# timing: the frame fills over the tier's reveal time and 跳过 ends it.
# KES-C-79 (L1 page): the shared header (返回, icon and 酒馆, the tickets as icon chips, 记录 at
# the right: the records are its L2), the pool name on a banner (tabs only when there are
# two pools), one row per pool hero (rarity rim in the quality colours, star and shards as
# icons, next draw chance), the two pity counters as gold progress bars, 单抽 (wood) and 十连
# (green) with the ticket price inside the button.
const C_BG := Color("1a1830")
const C_CARD := Color("24304a")
const C_TEXT2 := Color("cfe3f5")
const C_WARN := Color("ff9c8a")
const C_GOLD := Color("ffd166")
const Showcase = preload("res://src/meta/showcase.gd")

static func R(a: Array) -> Rect2:
    return Rect2(a[0], a[1], a[2], a[3])

func draw(v: Node2D, t):
    v.screen_bg(C_BG)       # KES-C-37: the darkened fortress background (or the flat colour)
    match t.state:
        "main", "confirm":
            _main(v, t)
            if t.state == "confirm":
                _confirm(v, t)
        "reveal":
            _reveal(v, t)
        "summary":
            _summary(v, t)
        "detail":
            _detail(v, t)
        "records":
            _records(v, t)

func tier_color(v: Node2D, tier: String) -> Color:
    return v.tier_color(tier)

# Header; the dev test pool adds its always visible "开发测试池" badge under it.
func _header(v: Node2D, t, title := "", side := ""):
    var chips: Array = []
    var kinds: Array = t.ticket_kinds()
    for i in range(kinds.size()):
        chips.append(["icon_ticket", v.num(t.tickets(str(kinds[i])))])
    v.page_header(title if title != "" else t.text("title"), "icon_tavern", chips, side)
    if t.label() == "":
        return
    var b: Rect2 = t.layout("badge")
    v.box(b, Color("b4283a"))
    v.center_label(b, t.label(), 24, Color.WHITE)

func _main(v: Node2D, t):
    var m: Dictionary = t.main_model()
    var L: Dictionary = t.cfg.layout
    _header(v, t, "", t.text("records_short") if m.buttons.has("records") else "")
    for i in range(m.tabs.size()):
        var tab: Dictionary = m.tabs[i]
        var r: Rect2 = R(L.pool_tabs[i])
        if m.tabs.size() == 1:
            # One pool: its name on a banner, not a button.
            v.art.nine(v, "banner", r)
            v.center_label(r, tab.name, 24, Color("ffe9a8"))
            continue
        v.box(r, v.C_BTN if tab.selected else Color("1c2a40"), v.ui_color("edge", "select") if tab.selected else v.C_BTN_EDGE, 6 if tab.selected else 2)
        v.center_label(r, tab.name, 24, Color.WHITE if tab.selected else Color("8aa2b8"))
    for i in range(mini(m.heroes.size(), L.hero_rows.size())):
        var h: Dictionary = m.heroes[i]
        var r: Rect2 = R(L.hero_rows[i])
        var col := tier_color(v, h.tier)
        v.box(r, C_CARD, col, 4.0)
        v._hero_icon(r.position + Vector2(54, r.size.y * 0.5), h.hero, 32)
        v.dstr(r.position + Vector2(108, 44), h.name, HORIZONTAL_ALIGNMENT_LEFT, -1, 24, Color.WHITE)
        var nw: float = v.font.get_string_size(h.name, HORIZONTAL_ALIGNMENT_LEFT, -1, v.fs(24)).x
        v.dstr(r.position + Vector2(116 + nw, 44), h.tier, HORIZONTAL_ALIGNMENT_LEFT, -1, 24, col)
        var row := Rect2(r.position + Vector2(108, 56), Vector2(360, 36))
        if h.owned:
            var parts := [{"icon": "icon_star"}, str(h.stars), {"icon": "icon_shard"}, h.shard_text]
            var w: float = v._parts_width(parts, v.fs(24), 1)
            v.parts_row(Rect2(row.position, Vector2(w, row.size.y)), parts, 24, C_TEXT2, false, 1)
        else:
            v.dstr(row.position + Vector2(0, 26), t.text("not_owned"), HORIZONTAL_ALIGNMENT_LEFT, -1, 24, Color("8aa2b8"))
        v.dstr(r.position + Vector2(0, r.size.y * 0.5 + 14), h.chance, HORIZONTAL_ALIGNMENT_RIGHT, r.size.x - 24, 36, Color.WHITE)
    # Pity counters as gold bars (colour group "bar": 金 = 保底进度).
    for i in range(mini(m.pity.size(), L.pity.size())):
        var pr: Rect2 = R(L.pity[i])
        var p: Dictionary = m.pity[i]
        v.dstr(pr.position + Vector2(0, 30), p.label, HORIZONTAL_ALIGNMENT_LEFT, -1, 24, Color("7bead3"))
        var bar := Rect2(pr.position + Vector2(168, 12), Vector2(pr.size.x - 168, 18))
        v.draw_rect(bar.grow(3), v.C_INK)
        v.draw_rect(bar, Color("2d3f52"))
        v.draw_rect(Rect2(bar.position, Vector2(bar.size.x * clampf(float(p.n) / maxf(1.0, p.max), 0.0, 1.0), bar.size.y)), v.ui_color("bar", "pity"))
        v.dstr(Vector2(bar.position.x, bar.end.y + 30), "%d / %d" % [p.n, p.max], HORIZONTAL_ALIGNMENT_LEFT, -1, 24, C_TEXT2)
    if m.notice != "":
        v.center_label(t.layout("notice"), m.notice, 24, C_WARN)
    _price_button(v, t.layout("single"), t.text("single_btn"), 1, "secondary" if m.can_single else "off")
    _price_button(v, t.layout("multi"), t.text("multi_btn"), t.multi(), "primary" if m.can_multi else "off")
    for k in ["trial", "reset"]:
        if m.buttons.has(k):
            v.button(t.layout(k), t.text(k), 24, "normal" if k == "trial" else "danger")

# A pull button: the action and its ticket price inside it.
func _price_button(v: Node2D, r: Rect2, s: String, n: int, kind: String):
    var inner: Rect2 = v._btn_bg(r, kind)
    v.parts_row(inner, [s, {"icon": "icon_ticket"}, str(n)], 36, Color.WHITE, kind != "off", 1)

func _confirm(v: Node2D, t):
    v.draw_rect(Rect2(0, 0, 720, 1280), Color(0, 0, 0, 0.5))
    var r: Rect2 = t.layout("confirm_panel")
    v.panel(r)
    v.dmstr(r.position + Vector2(40, 120), t.text("reset_confirm") % int(t.cfg.grant.blue),
        HORIZONTAL_ALIGNMENT_CENTER, r.size.x - 80, 32, -1, Color("ffc865"))
    v.button(R(t.cfg.layout.confirm.yes), t.text("yes"), 30, "danger")
    v.button(R(t.cfg.layout.confirm.no), t.text("no"), 30, "normal")

# One card: tier frame, hero icon, name, tier, result line and star progress. fill < 1
# draws the frame only that far round (reveal timing).
func _card(v: Node2D, r: Rect2, it: Dictionary, big: bool, fill := 1.0):
    var col: Color = tier_color(v, it.tier)
    if big:
        v.card(r, col, 6.0)
    else:
        v.box(r, C_CARD, col, 4.0)
    if fill < 1.0:
        v.draw_rect(Rect2(r.position.x, r.end.y - 10, r.size.x * clampf(fill, 0, 1), 10), col)
    var s := 1.0 if big else 0.42
    var c := r.position + Vector2(r.size.x * 0.5, 190 * s) if big else r.position + Vector2(56, r.size.y * 0.5)
    v._hero_icon(c, it.hero, 110 * s if big else 34)
    if big:
        v.center_label(Rect2(r.position + Vector2(0, 330), Vector2(r.size.x, 60)), it.name, 44)
        v.center_label(Rect2(r.position + Vector2(0, 392), Vector2(r.size.x, 50)), it.tier, 38, col)
        v.center_label(Rect2(r.position + Vector2(0, 452), Vector2(r.size.x, 46)), it.kind_text, 32,
            C_GOLD if it.kind == "new" else C_TEXT2)
        v.center_label(Rect2(r.position + Vector2(0, 504), Vector2(r.size.x, 40)), it.line, 24, C_TEXT2)
    else:
        v.label(r.position + Vector2(104, 44), "%s  %s" % [it.name, it.tier], 24, col)
        v.label(r.position + Vector2(104, 88), it.kind_text, 24, C_GOLD if it.kind == "new" else C_TEXT2)
        v.label(r.position + Vector2(104, 126), it.line, 24, Color("8aa2b8"))
    if it.kind == "new" and not big:
        v._tag(r.position + Vector2(r.size.x - 66, 8), t_new(v), "new")

# KES-C-122: a duplicate in the ten pull's summary: greyed, with the 已拥有 mark (its line says the shards).
func _owned(v: Node2D, r: Rect2, t):
    v.draw_rect(r.grow(-6), Color(0.05, 0.05, 0.1, 0.35))
    var tr := Rect2(r.position.x + 14, r.position.y + 112, 84, 28)     # under the portrait, clear of the three lines
    v.draw_rect(tr, Color("8a2232"))
    v.center_label(tr, str(Showcase.cfg_of(t.data).get("text", {}).get("owned", "")), 18, Color("ffe0e0"))

func t_new(v: Node2D) -> String:
    return v.flow.text("levelup_new")

func _reveal(v: Node2D, t):
    if t.get("show") != null:
        v.show_view.draw(v, t.show)      # KES-C-122: the hero arrival show
        return
    var m: Dictionary = t.order_model()
    _header(v, t)
    if not m.highlight.is_empty():
        _card(v, t.layout("card"), m.highlight, true, m.reveal_progress)
    v.button(t.layout("skip"), t.text("skip"), 30, "normal")

func _summary(v: Node2D, t):
    var m: Dictionary = t.order_model()
    _header(v, t)
    for i in range(m.items.size()):
        _card(v, R(t.cfg.layout.slots[i]), m.items[i], false)
        if t.get("show") == null and t.showcase_on() and m.items[i].kind != "new":
            _owned(v, R(t.cfg.layout.slots[i]), t)
    v.button(t.layout("ok"), t.text("ok"), 32, "primary")

func _detail(v: Node2D, t):
    var m: Dictionary = t.order_model()
    if m.detail.is_empty():
        return
    _header(v, t)
    _card(v, t.layout("detail"), m.detail, true)
    if m.notice != "":
        v.center_label(Rect2(0, 830, 720, 44), m.notice, 24, C_WARN)
    if m.detail.kind == "new":
        for k in ["lead", "aid", "later"]:
            v.button(R(t.cfg.layout.place[k]), t.text(k), 28, "primary" if k == "lead" else ("secondary" if k == "aid" else "normal"))
    else:
        v.button(t.layout("ok"), t.text("ok"), 32, "primary")

# 招募记录 (L2 of the tavern): the header, the count, the newest rows.
func _records(v: Node2D, t):
    _header(v, t, t.text("records"))
    var L: Dictionary = t.cfg.layout
    var rows: Array = t.records(int(t.cfg.record_rows))
    var first: Rect2 = R(L.record_first)
    v.center_label(Rect2(0, 146, 720, 36), t.text("records_count") % t.record_count(), 24, C_TEXT2)
    if rows.is_empty():
        v.center_label(Rect2(first.position, Vector2(first.size.x, 120)), t.text("records_empty"), 30, Color("8aa2b8"))
    for i in range(rows.size()):
        var r := Rect2(first.position + Vector2(0, i * float(L.record_step)), first.size)
        v.draw_rect(r, C_CARD)
        v.draw_rect(Rect2(r.position, Vector2(8, r.size.y)), tier_color(v, str(rows[i].tier)))
        v.label(r.position + Vector2(24, 44), rows[i].line, 24, Color.WHITE)

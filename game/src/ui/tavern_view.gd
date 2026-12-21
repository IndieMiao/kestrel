extends RefCounted
# K07 tavern drawing. Called from battle_view.gd's overlay layer with the view node (for
# its draw helpers and font) and the open tavern flow (src/meta/tavern_flow.gd: the formal
# tavern, or the dev test pool in development builds); only reads the flow's models. The
# main screen draws the buttons the flow lists (main_model().buttons); the red badge only
# when the flow has a label ("开发测试池"). Cards are geometric placeholders (hero icon,
# tier frame); the docs/04 reveal art (SR flip, SSR blink, UR gate) is not made yet, only its
# timing: the frame fills over the tier's reveal time and 跳过 ends it.
const TIER_COLORS := {"SR": Color("4f8fd6"), "SSR": Color("b066e8"), "UR": Color("f2b33d")}
const C_BG := Color("1a1830")
const C_CARD := Color("24304a")
const C_TEXT2 := Color("cfe3f5")
const C_WARN := Color("ff9c8a")
const C_GOLD := Color("ffd166")

static func R(a: Array) -> Rect2:
    return Rect2(a[0], a[1], a[2], a[3])

func draw(v: Node2D, t):
    v.draw_rect(Rect2(0, 0, 720, 1280), C_BG)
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

# Header; the dev test pool adds its always visible "开发测试池" badge.
func _header(v: Node2D, t):
    v.center_label(t.layout("title"), t.text("title"), 44, Color("ffc865"))
    if t.label() == "":
        return
    var b: Rect2 = t.layout("badge")
    v.draw_rect(b, Color("c0392b"))
    v.center_label(b, t.label(), 28, Color.WHITE)

func _main(v: Node2D, t):
    var m: Dictionary = t.main_model()
    var L: Dictionary = t.cfg.layout
    _header(v, t)
    for i in range(m.tabs.size()):
        var tab: Dictionary = m.tabs[i]
        var r: Rect2 = R(L.pool_tabs[i])
        v.draw_rect(r, v.C_BTN if tab.selected else Color("1c2a40"))
        v.draw_rect(r, Color("f2c84b") if tab.selected else v.C_BTN_EDGE, false, 4 if tab.selected else 2)
        v.center_label(r, tab.name, 28, Color.WHITE if tab.selected else Color("8aa2b8"))
    v.center_label(t.layout("tickets"), m.tickets, 28, C_GOLD)
    for i in range(mini(m.heroes.size(), L.hero_rows.size())):
        var h: Dictionary = m.heroes[i]
        var r: Rect2 = R(L.hero_rows[i])
        v.draw_rect(r, C_CARD)
        v.draw_rect(r, TIER_COLORS[h.tier], false, 3)
        v._hero_icon(r.position + Vector2(52, r.size.y * 0.5), h.hero, 32)
        v.label(r.position + Vector2(104, 40), "%s  %s" % [h.name, h.tier], 28, TIER_COLORS[h.tier].lightened(0.3))
        v.label(r.position + Vector2(104, 78), h.line, 22, C_TEXT2)
        v.label(r.position + Vector2(r.size.x - 180, 58), h.chance, 30, Color.WHITE, 160, HORIZONTAL_ALIGNMENT_RIGHT)
    v.center_label(t.layout("odds"), m.odds, 24, C_TEXT2)
    v.center_label(t.layout("worst"), m.worst, 24, Color("7bead3"))
    if m.notice != "":
        v.center_label(t.layout("notice"), m.notice, 26, C_WARN)
    v.button(t.layout("single"), m.single, 32, Color("2f6a3f") if m.can_single else Color("2a3646"))
    v.button(t.layout("multi"), m.multi, 32, Color("2f6a3f") if m.can_multi else Color("2a3646"))
    var sizes := {"records": 28, "trial": 28, "reset": 26, "back": 32}
    for k in sizes:
        if m.buttons.has(k):
            v.button(t.layout(k), t.text(k), sizes[k])

func _confirm(v: Node2D, t):
    v.draw_rect(Rect2(0, 0, 720, 1280), Color(0, 0, 0, 0.5))
    var r: Rect2 = t.layout("confirm_panel")
    v.draw_rect(r, v.C_PANEL)
    v.draw_rect(r, v.C_BTN_EDGE, false, 3)
    v.draw_multiline_string(v.font, r.position + Vector2(40, 120), t.text("reset_confirm") % int(t.cfg.grant.blue),
        HORIZONTAL_ALIGNMENT_CENTER, r.size.x - 80, 32, -1, Color("ffc865"))
    v.button(R(t.cfg.layout.confirm.yes), t.text("yes"))
    v.button(R(t.cfg.layout.confirm.no), t.text("no"))

# One card: tier frame, hero icon, name, tier, result line and star progress. fill < 1
# draws the frame only that far round (reveal timing).
func _card(v: Node2D, r: Rect2, it: Dictionary, big: bool, fill := 1.0):
    var col: Color = TIER_COLORS.get(it.tier, Color.WHITE)
    v.draw_rect(r, C_CARD)
    v.draw_rect(r, col, false, 6 if big else 3)
    if fill < 1.0:
        v.draw_rect(Rect2(r.position.x, r.end.y - 10, r.size.x * clampf(fill, 0, 1), 10), col)
    var s := 1.0 if big else 0.42
    var c := r.position + Vector2(r.size.x * 0.5, 190 * s) if big else r.position + Vector2(56, r.size.y * 0.5)
    v._hero_icon(c, it.hero, 110 * s if big else 34)
    if big:
        v.center_label(Rect2(r.position + Vector2(0, 330), Vector2(r.size.x, 60)), it.name, 44)
        v.center_label(Rect2(r.position + Vector2(0, 392), Vector2(r.size.x, 50)), it.tier, 38, col.lightened(0.3))
        v.center_label(Rect2(r.position + Vector2(0, 452), Vector2(r.size.x, 46)), it.kind_text, 32,
            C_GOLD if it.kind == "new" else C_TEXT2)
        v.center_label(Rect2(r.position + Vector2(0, 504), Vector2(r.size.x, 40)), it.line, 26, C_TEXT2)
    else:
        v.label(r.position + Vector2(104, 44), "%s  %s" % [it.name, it.tier], 26, col.lightened(0.3))
        v.label(r.position + Vector2(104, 88), it.kind_text, 24, C_GOLD if it.kind == "new" else C_TEXT2)
        v.label(r.position + Vector2(104, 126), it.line, 20, Color("8aa2b8"))

func _reveal(v: Node2D, t):
    var m: Dictionary = t.order_model()
    _header(v, t)
    if not m.highlight.is_empty():
        _card(v, t.layout("card"), m.highlight, true, m.reveal_progress)
    v.button(t.layout("skip"), t.text("skip"), 30)

func _summary(v: Node2D, t):
    var m: Dictionary = t.order_model()
    _header(v, t)
    for i in range(m.items.size()):
        _card(v, R(t.cfg.layout.slots[i]), m.items[i], false)
    v.button(t.layout("ok"), t.text("ok"), 32)

func _detail(v: Node2D, t):
    var m: Dictionary = t.order_model()
    if m.detail.is_empty():
        return
    _header(v, t)
    _card(v, t.layout("detail"), m.detail, true)
    if m.notice != "":
        v.center_label(Rect2(0, 830, 720, 44), m.notice, 26, C_WARN)
    if m.detail.kind == "new":
        for k in ["lead", "aid", "later"]:
            v.button(R(t.cfg.layout.place[k]), t.text(k), 28)
    else:
        v.button(t.layout("ok"), t.text("ok"), 32)

func _records(v: Node2D, t):
    _header(v, t)
    var L: Dictionary = t.cfg.layout
    var rows: Array = t.records(int(t.cfg.record_rows))
    var first: Rect2 = R(L.record_first)
    v.center_label(Rect2(0, 146, 720, 36), t.text("records_count") % t.record_count(), 24, C_TEXT2)
    if rows.is_empty():
        v.center_label(Rect2(first.position, Vector2(first.size.x, 120)), t.text("records_empty"), 30, Color("8aa2b8"))
    for i in range(rows.size()):
        var r := Rect2(first.position + Vector2(0, i * float(L.record_step)), first.size)
        v.draw_rect(r, C_CARD)
        v.draw_rect(Rect2(r.position, Vector2(8, r.size.y)), TIER_COLORS.get(rows[i].tier, Color.WHITE))
        v.label(r.position + Vector2(24, 44), rows[i].line, 22, Color.WHITE)
    v.button(t.layout("back"), t.text("back"), 32)

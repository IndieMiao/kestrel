extends RefCounted
# KES-C-100 gear screens drawing (design KES-C-95 v2 section 11, plan A): the hero page's paper doll,
# the item detail and the other popups, 背包, 市场 and the result's chest. Called from battle_view.gd
# with the view node (its draw helpers, font, art and sprites) and the flow's KitPages (flow.kit);
# only reads the models. Quality is the rim colour (ui.json kit_quality_colors); a picked cell lifts
# 2 px, gets a lighter fill and a white triangle under it (no yellow glow, which would read as a
# yellow item). Icons are the game's pixel icons (ui.json kit_slot_icons); the chest is drawn from
# blocks on the art pixel grid (a placeholder until a chest sprite is made).
const C_FILL := Color("1c3652")
const C_FILL_HI := Color("2b4d72")
const C_EMPTY := Color("152a40")
const C_DIM := Color("8aa2b8")
const C_GREY := Color("5d6b7c")
const C_GOOD := Color("6fdc6f")
const C_BAD := Color("ff6b5e")
const C_WARN := Color("ffc865")
const C_TEAL := Color("7bead3")
const C_ORANGE := Color("ff9b2f")

static func R(a: Array) -> Rect2:
    return Rect2(a[0], a[1], a[2], a[3])

# ---- shared pieces ----

# KES-C-137 更好: a green disc with a dark up triangle centred on c (radius r), drawn over a corner.
func better_badge(v, c: Vector2, r := 13.0):
    v.draw_circle(c, r + 3.0, v.C_INK)
    v.draw_circle(c, r, C_GOOD)
    var h := r * 0.5
    v.draw_colored_polygon(PackedVector2Array([c + Vector2(-h - 1, h * 0.8), c + Vector2(h + 1, h * 0.8), c + Vector2(0, -h)]), Color("10233a"))

# One item cell: quality rim, slot icon, Lv at the bottom right, 新 at the top left, the lock at the
# top right; picked (lifted, lighter, white triangle) or ticked (a check in the corner). KES-C-137: better
# for someone, the green triangle on the top right corner (the lock moves down) and that hero's class
# glyph at the bottom left.
func item_cell(v, c: Dictionary, picked := false, ticked := false):
    var r: Rect2 = c.rect
    if picked:
        r.position.y -= 2
    v.box(r, C_FILL_HI if picked else C_FILL, v.kit_color(int(c.q)), 6.0)
    v.icon(str(c.icon), r.position + Vector2(r.size.x * 0.5, r.size.y * 0.36), Color.WHITE, 2)
    var s := "Lv%d" % int(c.level)
    v.dstr(Vector2(r.position.x, r.end.y - 16), s, HORIZONTAL_ALIGNMENT_RIGHT, r.size.x - 14, 18, Color.WHITE)
    if bool(c.get("new", false)):
        v._tag(r.position + Vector2(4, -14), v.flow.text("levelup_new"), "new")
    var better := bool(c.get("better", false))
    if bool(c.get("lock", false)):
        v.icon("icon_lock", r.position + Vector2(r.size.x - 20, 40 if better else 20), Color.WHITE, 1)
    if better and str(c.get("cls", "")) != "":
        var gr := Rect2(r.position.x + 4, r.end.y - 36, 30, 32)
        v.draw_rect(gr, Color("10233a"))
        v.draw_rect(gr.grow(-1.5), C_GOOD, false, 3)
        v._probe_frame("tag", gr, gr.grow(-1))
        v.center_label(gr, str(c.cls), 18, Color.WHITE)
    if ticked:
        var tr := Rect2(r.end.x - 42, r.position.y + 8, 34, 34)
        v.draw_rect(tr, v.C_INK)
        v.draw_rect(tr.grow(-3), C_GOOD)
        v.icon("icon_check", tr.get_center(), Color.WHITE, 1)
    if picked:
        v._up_triangle(r.get_center().x, c.rect.end.y + 4)
    if better:
        better_badge(v, Vector2(r.end.x - 12, r.position.y + 12), 11.0)     # inside the 6 px row gap of the bag

func empty_cell(v, r: Rect2):
    v.draw_rect(r.grow(-3), Color(v.C_INK, 0.35))
    var pts := [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]
    for i in range(4):
        v.draw_dashed_line(pts[i], pts[(i + 1) % 4], Color("3a5068"), 3, 10)

func notice_line(v, r: Rect2, s: String, ok: bool):
    if s != "":
        v.center_label(r, s, 24, Color("9ff5a8") if ok else Color("ff9c8a"))

# A pixel chest from blocks on the art grid, centred on c, w wide (boss: gold trim). open: the lid
# raised; glow: the colour seeping from the lid (Color(0,0,0,0) for none).
func chest(v, c: Vector2, w: float, boss: bool, open: bool, glow: Color):
    var u := roundf(w / 14.0)
    var o := (c - Vector2(7, 5) * u).round()
    var wood := Color("8c4a2c")
    var dark := Color("5a2e1e")
    var trim := Color("f5b331") if boss else Color("c77b45")
    if glow.a > 0.0:
        for i in range(4):
            v.draw_circle(c + Vector2(0, -u * 2), u * (9 - i * 1.6), Color(glow, 0.10 + 0.06 * i))
    var lid_y := -3.0 if open else 0.0
    # body
    v.draw_rect(Rect2(o + Vector2(0, 4) * u, Vector2(14, 6) * u), v.C_INK)
    v.draw_rect(Rect2(o + Vector2(1, 5) * u, Vector2(12, 4) * u), wood)
    v.draw_rect(Rect2(o + Vector2(1, 8) * u, Vector2(12, 1) * u), dark)
    if open:
        v.draw_rect(Rect2(o + Vector2(1, 4) * u, Vector2(12, 1) * u), Color(glow, 0.9) if glow.a > 0.0 else Color("3b2d3f"))
    # lid
    v.draw_rect(Rect2(o + Vector2(0, lid_y) * u, Vector2(14, 4) * u), v.C_INK)
    v.draw_rect(Rect2(o + Vector2(1, lid_y + 1) * u, Vector2(12, 2) * u), wood)
    v.draw_rect(Rect2(o + Vector2(1, lid_y + 1) * u, Vector2(12, 1) * u), trim)
    if not open and glow.a > 0.0:
        v.draw_rect(Rect2(o + Vector2(1, 3.5) * u, Vector2(12, 0.5) * u), glow)
    # bands and the lock plate
    v.draw_rect(Rect2(o + Vector2(3, 4) * u, Vector2(1, 6) * u), trim)
    v.draw_rect(Rect2(o + Vector2(10, 4) * u, Vector2(1, 6) * u), trim)
    if not open:
        v.draw_rect(Rect2(o + Vector2(6, 3) * u, Vector2(2, 3) * u), v.C_INK)
        v.draw_rect(Rect2(o + Vector2(6.5, 3.5) * u, Vector2(1, 2) * u), Color("fff07a") if boss else Color("f5b331"))

# ---- the hero page's 装备 segment ----

func doll(v, m: Dictionary, hm: Dictionary):
    var fl = v.flow
    var L: Dictionary = fl.ui.layout
    # The hero in the middle, on a shadow.
    var fr: Rect2 = R(L.kit_figure)
    var feet := Vector2(fr.get_center().x, fr.position.y + fr.size.y * 0.72)
    v.draw_set_transform(feet, 0.0, Vector2(1, 0.32))
    v.draw_circle(Vector2.ZERO, 150, Color("62feda", 0.10))
    v.draw_arc(Vector2.ZERO, 150, 0, TAU, 48, Color("62feda", 0.25), 3)
    v.draw_set_transform(Vector2.ZERO)
    if not v.portrait(feet - Vector2(0, 96), str(m.hero), 6):
        v._hero_icon(feet - Vector2(0, 96), str(m.hero), 70)
    if not m.two_hand.is_empty():
        var tr: Rect2 = R(L.kit_two_hand)
        v.box(tr, Color("10233a"), Color("3a5068"))
        v.center_label(tr, "%s · %s" % [str(m.two_hand.name), str(m.two_hand.type)], 24, v.kit_color(int(m.two_hand.q)))
    for s in m.slots:
        var r: Rect2 = s.rect
        if s.blocked:
            # The off hand under a two-handed weapon: the weapon, dimmed, in a dashed brown rim.
            v.draw_rect(r.grow(-3), Color(v.C_INK, 0.45))
            var pts := [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]
            for i in range(4):
                v.draw_dashed_line(pts[i], pts[(i + 1) % 4], Color("8c6a3c"), 4, 12)
            v.icon(str(fl.ui.kit_slot_icons.get("main", "icon_sword")), r.get_center(), Color(1, 1, 1, 0.35), 2)
            continue
        if s.uid == "":
            empty_cell(v, r)
            v.icon(str(s.icon), r.get_center() + Vector2(0, -10), Color(0.32, 0.36, 0.44), 2)
            v.center_label(Rect2(r.position.x, r.end.y - 34, r.size.x, 28), str(s.label), 18, C_GREY)
            if s.picked:
                v._up_triangle(r.get_center().x, r.end.y + 4)
            if s.better:
                better_badge(v, Vector2(r.end.x - 4, r.position.y + 4))
            continue
        item_cell(v, {"rect": r, "q": s.q, "icon": s.icon, "level": s.level}, bool(s.picked))
        if s.better:
            better_badge(v, Vector2(r.end.x - 4, r.position.y + (2 if s.picked else 4)))
    if not m.set.is_empty():
        var sr: Rect2 = R(L.kit_set)
        v.box(sr, Color("10233a"))
        var inner: Rect2 = v.box_inner(sr)
        var head := str(m.set.line)
        var hk: int = v.fit(head, 24, inner.size.x * 0.45)
        v.dstr(Vector2(inner.position.x + 8, inner.position.y + 28), head, HORIZONTAL_ALIGNMENT_LEFT, -1, hk, C_GOOD)
        var hw: float = v.font.get_string_size(head, HORIZONTAL_ALIGNMENT_LEFT, -1, hk).x
        if str(m.set.text) != "":
            var tx := str(m.set.text)
            v.dstr(Vector2(inner.position.x + 20 + hw, inner.position.y + 28), tx, HORIZONTAL_ALIGNMENT_LEFT, -1,
                v.fit(tx, 24, inner.size.x - hw - 32), C_GOOD)
        var l2 := str(m.set.line2)
        if l2 != "":
            v.dstr(Vector2(inner.position.x + 8, inner.position.y + 60), l2, HORIZONTAL_ALIGNMENT_LEFT, -1, v.fit(l2, 18, inner.size.x - 16), C_DIM)
    var S: Dictionary = L.kit_stats
    for i in range(mini(m.stats.size(), 6)):
        var st: Dictionary = m.stats[i]
        var r := Rect2(float(S.x[i % 3]), float(S.y[i / 3]), float(S.w), float(S.h))
        v.box(r, C_FILL)
        v.parts_row(v.box_inner(r), [{"icon": str(st.icon)}, "%s %s" % [str(st.label), str(st.value)]], 24, Color.WHITE, false, 1)
    notice_line(v, R(L.kit_notice), str(m.notice), bool(m.notice_ok))
    # KES-C-137: 一键换装 ▲n (grey with nothing to change), 全队换装.
    var n := int(m.get("auto_n", 0))
    var kind := "normal" if n > 0 else "off"
    var inner: Rect2 = v._btn_bg(R(L.kit_auto), kind)
    var lab := str(m.get("auto_text", fl.text("hero_auto")))
    var cnt := str(n) if n > 0 else ""
    var k: int = v.fs(30)
    var lw: float = v.font.get_string_size(lab, HORIZONTAL_ALIGNMENT_LEFT, -1, k).x
    var cw: float = v.font.get_string_size(cnt, HORIZONTAL_ALIGNMENT_LEFT, -1, v.fs(24)).x if cnt != "" else 0.0
    var tw := lw + (20.0 + 22.0 + cw if cnt != "" else 0.0)
    var x0 := inner.get_center().x - tw * 0.5
    var cy := inner.get_center().y
    v.dstr(Vector2(x0, cy + k * 0.36), lab, HORIZONTAL_ALIGNMENT_LEFT, -1, 30, Color.WHITE if n > 0 else Color("c8ccd4"))
    if cnt != "":
        arrow(v, Vector2(x0 + lw + 28.0, cy), true, C_GOOD)
        v.dstr(Vector2(x0 + lw + 42.0, cy + v.fs(24) * 0.36), cnt, HORIZONTAL_ALIGNMENT_LEFT, -1, 24, C_GOOD)
    v.button(R(L.kit_team), str(m.get("team_text", "")), 30, "normal" if m.get("team_can", false) else "off")

# The hero page's bottom row with the new gear: 市场 (wood, grey with its stage before 1-2) and, on 装备,
# 背包 n/40 (green, a red dot while something is new).
func bottom(v, hm: Dictionary, gear_seg: bool) -> bool:
    var fl = v.flow
    var wr: Rect2 = fl.layout("hero_ws")
    if hm.market_open:
        v.button(wr, fl.text("market"), 30, "secondary", "", Color.WHITE, "icon_market")
    else:
        v.button(wr, fl.text("market"), 30, "off", "", Color.WHITE, "icon_market")
        if str(hm.market_code) != "":
            v.lock_tag(Vector2(wr.end.x - 2, wr.position.y - 14), str(hm.market_code))
    if not gear_seg:
        return false
    var m: Dictionary = hm.kit
    var br: Rect2 = fl.layout("hero_talent")
    v.button(br, str(m.bag_text), 30, "primary", "", Color.WHITE, "icon_bag")
    if m.bag_dot:
        v.red_dot(Vector2(br.end.x - 10, br.position.y + 8))
    return true

# ---- popups ----

func popup(v, kit):
    if kit.pop == "":
        return
    v.ui_popup_from = v.ui_boxes.size()     # the layout probe tells the popup from the page under it
    match kit.pop:
        "pick":
            v._dim()
            pick(v, kit.open_list(kit.slot))
        "item", "sell_one":
            v._dim()
            item(v, kit.item_model())
            if kit.pop == "sell_one":
                v._dim()
                v.ui_popup_from = v.ui_boxes.size()     # the confirm over the detail is probed on its own
                confirm(v, kit.confirm_model())
        "quick", "quick_yellow":
            v._dim()
            quick(v, kit.quick_model())
            if kit.pop == "quick_yellow":
                v._dim()
                v.ui_popup_from = v.ui_boxes.size()
                confirm(v, kit.confirm_model())
        "buy", "sell_yellow":
            v._dim()
            confirm(v, kit.confirm_model())
        "odds":
            v._dim()
            odds(v, kit.odds_model())
        "filter":
            v._dim()
            filter(v, kit)

func pick(v, m: Dictionary):
    if m.is_empty():
        return
    var pr: Rect2 = m.panel
    v.box(pr, Color("13283f"), Color("6f9ac0"), 6.0)
    v.center_label(Rect2(pr.position.x, pr.position.y + 16, pr.size.x, 48), str(m.title), 30, C_WARN)
    if not m.worn.is_empty():
        var wr: Rect2 = m.worn.rect
        v.box(wr, C_FILL, v.kit_color(int(m.worn.q)), 6.0)
        v.icon(str(m.worn.icon), wr.position + Vector2(52, wr.size.y * 0.5), Color.WHITE, 2)
        var s := str(m.worn.line)
        v.dstr(Vector2(wr.position.x + 100, wr.position.y + wr.size.y * 0.5 + 9), s, HORIZONTAL_ALIGNMENT_LEFT, -1,
            v.fit(s, 24, wr.size.x - 116), v.kit_color(int(m.worn.q)))
    for c in m.cells:
        item_cell(v, c)
    if int(m.more) > 0:
        v.center_label(Rect2(pr.position.x, 812, pr.size.x, 40), "+%d" % int(m.more), 24, C_DIM)
    v.button(m.close, v.flow.text("kit_close"), 30, "normal")

func item(v, m: Dictionary):
    if m.is_empty():
        return
    var fl = v.flow
    var P: Dictionary = fl.ui.layout.kit_item
    var pr: Rect2 = m.panel
    var qc: Color = v.kit_color(int(m.q))
    if m.pillar:
        v.draw_rect(Rect2(pr.get_center().x - 130, 0, 260, 1280), Color(qc, 0.16))
        v.draw_rect(Rect2(pr.get_center().x - 70, 0, 140, 1280), Color(qc, 0.22))
    v.box(pr, Color("13283f"), qc, 6.0)
    var ib := Rect2(pr.position.x + 32, pr.position.y + 24, 112, 112)
    v.box(ib, Color("10233a"), qc, 6.0)
    v.icon(str(m.icon), ib.get_center(), Color.WHITE, 3)
    var tx := pr.position.x + 160
    var tw: float = m.lock_rect.position.x - tx - 8
    v.dstr(Vector2(tx, pr.position.y + 66), str(m.name), HORIZONTAL_ALIGNMENT_LEFT, -1, v.fit(str(m.name), 36, tw), qc)
    # The sub line runs under the lock, to the panel's inner edge.
    v.dstr(Vector2(tx, pr.position.y + 122), str(m.sub), HORIZONTAL_ALIGNMENT_LEFT, -1, v.fit(str(m.sub), 24, pr.end.x - 32 - tx), C_DIM)
    v.icon("icon_lock", m.lock_rect.get_center(), Color.WHITE if m.lock else Color(1, 1, 1, 0.3), 2)
    var x0 := pr.position.x + 32
    var w := pr.size.x - 64
    var y := float(P.rows_y)
    var rh := float(P.row_h)
    v.draw_rect(Rect2(x0, y - 10, w, 2), Color("3a5068"))
    for r in m.base:
        _row(v, x0, y, w, r)
        y += rh
    y += float(P.gap)
    if not m.affixes.is_empty():
        v.draw_rect(Rect2(x0, y - 10, w, 2), Color("3a5068"))
    for r in m.affixes:
        _row(v, x0, y, w, r)
        y += rh
    y += 8.0
    if str(m.legend) != "":
        v.dmstr(Vector2(x0, y + 26), str(m.legend), HORIZONTAL_ALIGNMENT_LEFT, w, 24, 2, C_ORANGE)
        y += 72.0
    if not m.compare.is_empty():
        var cm: Dictionary = m.compare
        v.dstr(Vector2(x0, y + 28), str(cm.head), HORIZONTAL_ALIGNMENT_LEFT, -1, 24, C_DIM)
        if str(cm.name) != "":
            var hw: float = v.font.get_string_size(str(cm.head), HORIZONTAL_ALIGNMENT_LEFT, -1, v.fs(24)).x
            var nm := "%s Lv%d" % [str(cm.name), int(cm.level)]
            var tot_w: float = _total_w(v, cm)
            v.dstr(Vector2(x0 + hw + 10, y + 28), nm, HORIZONTAL_ALIGNMENT_LEFT, -1, v.fit(nm, 24, w - hw - 10 - tot_w), v.kit_color(int(cm.q)))
        _total(v, cm, x0 + w, y + 20)
        y += 44.0
        var cw := (w - 24.0) / 3.0
        for i in range(cm.rows.size()):
            var row: Dictionary = cm.rows[i]
            var cr := Rect2(x0 + (i % 3) * (cw + 12.0), y + (i / 3) * 56.0, cw, 48)
            v.box(cr, Color("10233a"))
            var col: Color = C_GREY if row.grey else (C_GOOD if row.better else C_BAD)
            var s := "%s %s" % [str(row.label), str(row.value)]
            var ci: Rect2 = v.box_inner(cr)
            var k: int = v.fit(s, 24, ci.size.x - 30)
            var sw: float = v.font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, k).x
            var sx := ci.get_center().x - (sw + 22.0) * 0.5
            v.dstr(Vector2(sx, ci.get_center().y + k * 0.36), s, HORIZONTAL_ALIGNMENT_LEFT, -1, k, col)
            arrow(v, Vector2(sx + sw + 14.0, ci.get_center().y), row.better, col)
        y += ceilf(cm.rows.size() / 3.0) * 56.0 + 4.0
    if not m.set.is_empty():
        var st: Dictionary = m.set
        var head := "%s %d/%d" % [str(st.name), int(st.have), int(st.need)]
        v.dstr(Vector2(x0, y + 28), head, HORIZONTAL_ALIGNMENT_LEFT, -1, 24, C_GOOD)
        var px: float = x0 + v.font.get_string_size(head, HORIZONTAL_ALIGNMENT_LEFT, -1, v.fs(24)).x + 16.0
        var names: Array = st.parts.map(func(p): return str(p.short))
        var pk: int = v.fit(" · ".join(names), 24, x0 + w - px)
        for p in st.parts:
            var s := str(p.short)
            v.dstr(Vector2(px, y + 28), s, HORIZONTAL_ALIGNMENT_LEFT, -1, pk, C_GOOD if p.worn else C_GREY)
            px += v.font.get_string_size(s + " · ", HORIZONTAL_ALIGNMENT_LEFT, -1, pk).x
        y += 40.0
        for b in st.bonus:
            var s := "%s  %s" % [fl.text("kit_set_pieces") % int(b.need), str(b.text)]
            v.dmstr(Vector2(x0, y + 26), s, HORIZONTAL_ALIGNMENT_LEFT, w, 24, 2, C_GOOD if b.on else C_GREY)
            y += 36.0 if v.font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, v.fs(24)).x <= w else 68.0
    if str(m.hint) != "":
        v.center_label(Rect2(x0, minf(y + 4, 940), w, 36), str(m.hint), 24, C_WARN)
    if str(m.give_line) != "":
        v.center_label(Rect2(x0, 976, w, 36), str(m.give_line), 24, C_DIM)
    for b in m.buttons:
        var kind := str(b.kind) if b.can else "off"
        if str(b.key) == "sell":
            var inner: Rect2 = v._btn_bg(b.rect, kind)
            v.parts_row(inner, [str(b.text), {"icon": "icon_gold"}, str(int(b.price))], 30, Color.WHITE, kind in ["primary", "secondary"], 1)
        else:
            v.button(b.rect, str(b.text), 30, kind)

# KES-C-137 综合 +x % at the right end of the comparison head (right edge x, centre y): green with an up
# triangle when better, red with a down one when worse, grey otherwise.
func _total_w(v, cm: Dictionary) -> float:
    var tot: Dictionary = cm.get("total", {})
    if tot.is_empty():
        return 0.0
    return v.font.get_string_size(str(tot.text), HORIZONTAL_ALIGNMENT_LEFT, -1, v.fs(24)).x + 34.0

func _total(v, cm: Dictionary, x: float, y: float):
    var tot: Dictionary = cm.get("total", {})
    if tot.is_empty():
        return
    var col: Color = C_GOOD if tot.better else (C_BAD if tot.worse else C_DIM)
    var s := str(tot.text)
    var sw: float = v.font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, v.fs(24)).x
    v.dstr(Vector2(x - sw, y + 8), s, HORIZONTAL_ALIGNMENT_LEFT, -1, 24, col)
    if tot.better or tot.worse:
        arrow(v, Vector2(x - sw - 16.0, y), bool(tot.better), col)

# A small triangle (the pixel font has no down triangle): up for better, down for worse, centred on c.
func arrow(v, c: Vector2, up: bool, col: Color):
    var h := 7.0 if up else -7.0
    v.draw_colored_polygon(PackedVector2Array([c + Vector2(-8, h), c + Vector2(8, h), c + Vector2(0, -h)]), col)

func _row(v, x: float, y: float, w: float, r: Dictionary):
    var col: Color = C_GREY if r.grey else Color.WHITE
    v.dstr(Vector2(x, y + 20), str(r.label), HORIZONTAL_ALIGNMENT_LEFT, -1, 24, col)
    v.dstr(Vector2(x, y + 20), str(r.value), HORIZONTAL_ALIGNMENT_RIGHT, w, 24, col)

func confirm(v, m: Dictionary):
    var br: Rect2 = m.box
    v.box(br, Color("13283f"), Color("6f9ac0"), 6.0)
    var inner: Rect2 = v.box_inner(br)
    v.center_label(Rect2(inner.position.x, br.position.y + 40, inner.size.x, 56), str(m.title), 36, C_WARN)
    v.center_label(Rect2(inner.position.x, br.position.y + 108, inner.size.x, 48), str(m.get("line", "")), 24, Color.WHITE)
    v.button(m.no_rect, str(m.no), 30, "normal")
    v.button(m.yes_rect, str(m.yes), 30, str(m.yes_kind))

func odds(v, m: Dictionary):
    var br: Rect2 = m.box
    v.box(br, Color("13283f"), Color("6f9ac0"), 6.0)
    var inner: Rect2 = v.box_inner(br)
    v.center_label(Rect2(inner.position.x, br.position.y + 24, inner.size.x, 56), str(m.title), 36, C_WARN)
    var y := br.position.y + 96
    for r in m.rows:
        var rr := Rect2(inner.position.x + 24, y, inner.size.x - 48, 56)
        v.box(rr, C_FILL, v.kit_color(int(r.q)), 4.0)
        var ri: Rect2 = v.box_inner(rr)
        v.dstr(Vector2(ri.position.x + 12, ri.get_center().y + 9), str(r.name), HORIZONTAL_ALIGNMENT_LEFT, -1, 24, v.kit_color(int(r.q)))
        v.dstr(Vector2(ri.position.x, ri.get_center().y + 9), str(r.value), HORIZONTAL_ALIGNMENT_RIGHT, ri.size.x - 12, 24, Color.WHITE)
        y += 66
    v.button(m.close, v.flow.text("kit_close"), 30, "normal")

func filter(v, kit):
    var fl = v.flow
    var br: Rect2 = fl.layout("kit_filter_box")
    v.box(br, Color("13283f"), Color("6f9ac0"), 6.0)
    var keys: Array = [""] + kit.gcfg().get("slots", [])
    var F: Array = fl.ui.layout.kit_filter_cells
    for i in range(mini(keys.size(), F.size())):
        var r := R(F[i])
        var k := str(keys[i])
        var sel: bool = k == kit.bag_filter
        v.box(r, Color("1d5448") if sel else C_FILL, v.C_MINT if sel else v.C_BTN_EDGE, 6.0 if sel else 3.0)
        v.center_label(v.box_inner(r), fl.text("kit_all") if k == "" else kit.slot_name(k), 24, Color.WHITE)

func quick(v, m: Dictionary):
    var pr: Rect2 = m.panel
    v.box(pr, Color("13283f"), Color("6f9ac0"), 6.0)
    var inner: Rect2 = v.box_inner(pr)
    v.dstr(Vector2(inner.position.x + 20, pr.position.y + 56), str(m.title), HORIZONTAL_ALIGNMENT_LEFT, -1, 30, C_WARN)
    for r in m.rows:
        var rr: Rect2 = r.rect
        v.box(rr, C_FILL)
        var cb := Rect2(rr.position.x + 18, rr.get_center().y - 20, 40, 40)
        v.draw_rect(cb, v.C_INK)
        v.draw_rect(cb.grow(-4), C_GOOD if r.on else Color("10233a"))
        if r.on:
            v.icon("icon_check", cb.get_center(), Color.WHITE, 1)
        var base := rr.get_center().y + 9
        v.dstr(Vector2(rr.position.x + 76, base), str(r.name), HORIZONTAL_ALIGNMENT_LEFT, -1, 30, v.kit_color(int(r.q)))
        v.dstr(Vector2(rr.position.x + 150, base), str(r.count), HORIZONTAL_ALIGNMENT_LEFT, -1, 24, Color.WHITE)
        v.chip(Rect2(rr.end.x - 164, rr.get_center().y - 24, 148, 48), "icon_gold", v.num(int(r.coins)))
    if m.has("keep"):                  # KES-C-139 保留更好的 n 件 (a tick box and the green triangle)
        var kr: Rect2 = m.keep.rect
        v.box(kr, C_FILL)
        var kb := Rect2(kr.position.x + 18, kr.get_center().y - 20, 40, 40)
        v.draw_rect(kb, v.C_INK)
        v.draw_rect(kb.grow(-4), C_GOOD if m.keep.on else Color("10233a"))
        if m.keep.on:
            v.icon("icon_check", kb.get_center(), Color.WHITE, 1)
        better_badge(v, Vector2(kr.position.x + 92, kr.get_center().y))
        v.dstr(Vector2(kr.position.x + 120, kr.get_center().y + 9), str(m.keep.text), HORIZONTAL_ALIGNMENT_LEFT, -1, 30, Color.WHITE)
    var ly := float(m.get("locked_y", pr.position.y + 412))
    v.icon("icon_lock", Vector2(inner.position.x + 36, ly), Color.WHITE, 1)
    v.dstr(Vector2(inner.position.x + 60, ly + 9), str(m.locked_line), HORIZONTAL_ALIGNMENT_LEFT, -1, 24, C_DIM)
    v.button(m.no, v.flow.text("kit_cancel"), 30, "normal")
    var kind := "primary" if int(m.n) > 0 else "off"
    var bin: Rect2 = v._btn_bg(m.yes, kind)
    v.parts_row(bin, [str(m.sell_text), {"icon": "icon_gold"}, v.num(int(m.coins))], 30, Color.WHITE, kind == "primary", 1)

# ---- 背包 ----

func bag(v, kit):
    var fl = v.flow
    var m: Dictionary = kit.bag_model()
    var L: Dictionary = fl.ui.layout
    v.screen_bg()
    v.page_header(str(m.title), "icon_bag", [["icon_gold", v.num(int(m.coins))]])
    var sr := R(L.kit_stash)
    v.box(sr, Color("3a2e12"), Color("8c6a3c"))
    var take := R(L.kit_stash_take)
    if str(m.notice) != "":
        notice_line(v, Rect2(sr.position.x + 8, sr.position.y, take.position.x - sr.position.x - 16, sr.size.y), str(m.notice), bool(m.notice_ok))
    else:
        var x := sr.position.x + 20
        var cy := sr.get_center().y
        var sl := str(m.stash_line)
        v.dstr(Vector2(x, cy + 9), sl, HORIZONTAL_ALIGNMENT_LEFT, -1, 24, C_WARN)
        x += v.font.get_string_size(sl, HORIZONTAL_ALIGNMENT_LEFT, -1, v.fs(24)).x + 16
        for s in m.stash:
            var r := Rect2(x, cy - 30, 60, 60)
            v.box(r, C_FILL, v.kit_color(int(s.q)), 4.0)
            v.icon(str(s.icon), r.get_center(), Color.WHITE, 1)
            x += 66
        if int(m.stash_more) > 0:
            v.dstr(Vector2(x, cy + 9), "+%d" % int(m.stash_more), HORIZONTAL_ALIGNMENT_LEFT, -1, 24, C_DIM)
    v.button(take, fl.text("kit_take"), 24, "normal" if m.can_take else "off")
    v.button(R(L.kit_filter_btn), str(m.filter_text), 24, "normal")
    v.button(R(L.kit_sort_btn), str(m.sort_text), 24, "normal")
    var G: Array = L.kit_grid
    for c in m.cells:
        item_cell(v, c)
    for i in range(m.cells.size(), mini(G.size(), m.cells.size() + int(m.slots_left))):
        empty_cell(v, R(G[i]))
    var qr := R(L.kit_quick_btn)
    var kind := "secondary" if m.can_quick else "off"
    var qin: Rect2 = v._btn_bg(qr, kind)
    v.parts_row(qin, [{"icon": "icon_gold"}, fl.text("kit_quick")], 30, Color.WHITE, kind == "secondary", 1)
    popup(v, kit)

# ---- 市场 ----

func market(v, kit):
    var fl = v.flow
    var m: Dictionary = kit.market_model()
    var L: Dictionary = fl.ui.layout
    v.screen_bg()
    v.page_header(fl.text("market"), "icon_market", [["icon_gold", v.num(int(m.coins))]])
    for tb in m.tabs:
        v._seg_tab(tb.rect, str(tb.label), bool(tb.selected))
    if m.tab == "gamble":
        var lr := R(L.kit_mlevel)
        v.dstr(Vector2(lr.position.x, lr.get_center().y + 9), str(m.level_text), HORIZONTAL_ALIGNMENT_RIGHT, lr.size.x, 24, C_DIM)
        for c in m.cards:
            var r: Rect2 = c.rect
            if c.sold:
                v.box(r, C_EMPTY, Color("3a5068"))
                v.icon(str(c.icon), r.position + Vector2(r.size.x * 0.5, 64), Color(1, 1, 1, 0.25), 2)
                v.center_label(Rect2(r.position.x, r.position.y + 112, r.size.x, 40), fl.text("kit_sold"), 24, C_GREY)
                continue
            v.box(r, C_FILL)
            var ic := r.position + Vector2(r.size.x * 0.5, 64)
            v.icon(str(c.icon), ic, Color(0.55, 0.6, 0.7), 2)
            v.dstr(ic + Vector2(30, 14), "?", HORIZONTAL_ALIGNMENT_LEFT, -1, 36, Color("ffd94a"))
            v.center_label(Rect2(r.position.x + 8, r.position.y + 104, r.size.x - 16, 36), str(c.line), 24, Color.WHITE)
            v.chip(Rect2(r.get_center().x - 70, r.position.y + 142, 140, 48), "icon_gold", v.num(int(c.price)),
                Color("ffd166") if c.afford else C_BAD)
        notice_line(v, R(L.kit_mnotice), str(m.notice), bool(m.notice_ok))
        v.button(R(L.kit_odds), fl.text("kit_odds"), 30, "normal")
        var rr := R(L.kit_refresh)
        var rin: Rect2 = v._btn_bg(rr, "normal")
        if m.free:
            v.parts_row(rin, [{"icon": "icon_retry"}, fl.text("kit_refresh")], 30, Color.WHITE, false, 1)
            v._tag(Vector2(rr.end.x - 8 - v.tag_width(fl.text("kit_free")), rr.position.y - 12), fl.text("kit_free"), "trial")
        else:
            v.parts_row(rin, [{"icon": "icon_retry"}, fl.text("kit_refresh"), {"icon": "icon_gold"}, str(int(m.refresh_price))], 30, Color.WHITE, false, 1)
    else:
        v.button(R(L.kit_msel_wb), fl.text("kit_pick_wb"), 24, "normal")
        for c in m.cells:
            item_cell(v, c, false, bool(c.picked))
            if not c.can_tick:
                v.draw_rect(c.rect.grow(-6), Color(0, 0, 0, 0.35))
        var pr := R(L.kit_mpicked)
        v.dstr(Vector2(pr.position.x + 8, pr.get_center().y + 9), str(m.picked_line), HORIZONTAL_ALIGNMENT_LEFT, -1, 24, Color.WHITE)
        v.chip(Rect2(pr.end.x - 150, pr.position.y, 150, pr.size.y), "icon_gold", v.num(int(m.picked_coins)))
        notice_line(v, Rect2(24, 1100, 672, 44), str(m.notice), bool(m.notice_ok))
        v.button(R(L.kit_msell), str(m.sell_text), 30, "primary" if int(m.picked) > 0 else "off")
    popup(v, kit)

# ---- the result's chest ----

func chest_area(v, m: Dictionary):
    if m.is_empty():
        return
    var fl = v.flow
    var glow: Color = v.kit_color(int(m.best_q)) if int(m.best_q) >= 0 else Color(0, 0, 0, 0)
    var r: Rect2 = m.rect
    if not m.open:
        chest(v, Vector2(r.get_center().x, r.position.y + 52), 140.0 if m.boss else 112.0, m.boss, false, glow)
        # The chest's name and the 点开宝箱 tag on one line under it.
        var k: int = v.fs(24)
        var nw: float = v.font.get_string_size(str(m.title), HORIZONTAL_ALIGNMENT_LEFT, -1, k).x
        var tw: float = v.font.get_string_size(str(m.tap), HORIZONTAL_ALIGNMENT_LEFT, -1, v.fs(18)).x + 28
        var x0: float = r.get_center().x - (nw + 12.0 + tw) * 0.5
        v.dstr(Vector2(x0, r.position.y + 124 + k * 0.36), str(m.title), HORIZONTAL_ALIGNMENT_LEFT, -1, k, Color("ffd166") if m.boss else Color.WHITE)
        var tr := Rect2(x0 + nw + 12.0, r.position.y + 108, tw, 32)
        v.draw_rect(tr, Color("10233a"))
        v.draw_rect(tr.grow(-1.5), Color("ffd166"), false, 3)
        v.center_label(tr, str(m.tap), 18, Color("ffd166"))
        return
    var top := Vector2(r.get_center().x, r.position.y + 16)
    if glow.a > 0.0:
        v.draw_rect(Rect2(top.x - 40, r.position.y, 80, float(fl.ui.layout.kit_chest.card_y)), Color(glow, 0.18))
    chest(v, top, 42.0, m.boss, true, glow)
    var area: Rect2 = m.area
    v.dstr(Vector2(area.position.x, area.position.y + 30), str(m.bag_line), HORIZONTAL_ALIGNMENT_RIGHT, area.size.x, 18, C_DIM)
    for c in m.cards:
        var cr: Rect2 = c.rect
        var qc: Color = v.kit_color(int(c.q))
        v.box(cr, Color("13283f"), qc, 6.0)
        var ib := Rect2(cr.position.x + 9, cr.get_center().y - 33, 66, 66)
        v.box(ib, Color("10233a"), qc, 4.0)
        v.icon(str(c.icon), ib.get_center(), Color.WHITE, 2)
        var tx := ib.end.x + 8
        var tw := cr.end.x - tx - 8
        v.dstr(Vector2(tx, cr.position.y + 48), str(c.name), HORIZONTAL_ALIGNMENT_LEFT, -1, v.fit(str(c.name), 24, tw), qc)
        v.dstr(Vector2(tx, cr.position.y + 86), str(c.sub), HORIZONTAL_ALIGNMENT_LEFT, -1, v.fit(str(c.sub), 18, tw), C_DIM)
        if str(c.tag) != "":
            v._tag(cr.position + Vector2(8, -16), str(c.tag), "new" if str(c.tag) == fl.text("levelup_new") else "plain")
        if c.get("better", false):
            better_badge(v, Vector2(cr.end.x - 4, cr.position.y + 4))

# The rewards as a row of small chips (coins, XP, tickets) instead of the old cells (design 11.5).
var chips_rect := Rect2()       # the reward chips row last drawn (tests)
func reward_chips(v, cells: Array, y: float):
    var parts: Array = cells.filter(func(c): return not c.get("gear", false))
    # KES-C-132: with a fourth chip (本局拾取 on a crowded first clear) the chips are packed tighter
    # (less padding and gap, no minimum width) so the row stays inside the panel.
    var four: bool = parts.size() > 3
    var least := 140.0 if not four else 0.0
    var pad := 40.0 if not four else 26.0
    var gap := 12.0 if not four else 8.0
    var ws: Array = parts.map(func(c): return maxf(least, v._parts_width([{"icon": str(c.icon)}, str(c.text)], v.fs(24), 1) + pad))
    var total := 0.0
    for w in ws:
        total += float(w)
    total += gap * maxf(0.0, parts.size() - 1)
    var x := 360.0 - total * 0.5
    chips_rect = Rect2(x, y, total, 48)
    for i in range(parts.size()):
        v.chip(Rect2(x, y, float(ws[i]), 48), str(parts[i].icon), str(parts[i].text), Color("ffd166") if str(parts[i].icon) == "icon_gold" else Color.WHITE)
        x += float(ws[i]) + gap

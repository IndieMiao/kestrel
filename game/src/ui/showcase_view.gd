extends RefCounted
# KES-C-122: draws the hero arrival show (src/meta/showcase.gd model) over the whole
# 720x1280 screen with battle_view.gd's helpers (v: font, sprites, buttons, tier colours). Only
# reads the model; the clock and taps are the Showcase's. Shapes are drawn in code (rays, orb,
# gate, sparks, shards on the art pixel grid); the hero is its own 32 px sprite set at
# showcase.json scale (8 for a new hero, 5 for a duplicate), its idle animation looping.
const C_INK := Color("140c1c")
const C_GOLD := Color("ffd166")
const C_TEXT2 := Color("cfe3f5")

var drawn := 0                 # frames drawn (tests)
var last := {}                 # what the last frame drew: {new, burst, gate, rays, sparks, hero, texts: [...]} (tests)
var _o := Vector2.ZERO         # this frame's shake offset

func _xf(v: Node2D, pos: Vector2, rot: float, sc: Vector2):
    v.draw_set_transform(_o + pos, rot, sc)

func _xf0(v: Node2D):
    v.draw_set_transform(_o)

# Deterministic noise in 0..1 for spark i, channel c.
static func _h(i: int, c: int) -> float:
    var x := sin(float(i) * 12.9898 + float(c) * 78.233) * 43758.5453
    return x - floor(x)

static func ease_out(x: float) -> float:
    var k := clampf(x, 0.0, 1.0)
    return 1.0 - (1.0 - k) * (1.0 - k)

func draw(v: Node2D, show):
    var m: Dictionary = show.model()
    if m.is_empty():
        return
    drawn += 1
    if v.ui_probe:
        v.ui_overlay_from = v.ui_boxes.size()     # the show covers the screen: it is the overlay now
    last = {"new": m.new, "texts": [], "hero": false, "burst": false, "gate": false, "rays": 0, "sparks": 0, "held": m.held, "source_strip": Rect2()}
    var shake := Vector2.ZERO
    if m.new and m.burst_age >= 0.0:
        var amp: float = float(m.tier_cfg.get("shake", 0)) * maxf(0.0, 1.0 - m.burst_age / 0.45)
        if amp > 0.5:
            var ph := float(Time.get_ticks_msec())
            shake = Vector2(sin(ph * 0.09), cos(ph * 0.13)) * amp
    _o = shake
    _xf0(v)
    v.draw_rect(Rect2(-40, -40, 800, 1360), Color("0c0814"))
    if m.new:
        _new(v, show, m)
    else:
        _dupe(v, show, m)
    _o = Vector2.ZERO
    _xf0(v)
    # Buttons stay put while the screen shakes.
    v.button(show.rect("skip"), show.text("skip"), 26, "normal")
    if m.held:
        v.button(show.rect("next"), show.text("next"), 32, "primary")
    if m.count_text != "":
        v.center_label(Rect2(20, 40, 200, 90), m.count_text, 26, C_TEXT2)

func _tier_col(v: Node2D, tier: String) -> Color:
    return v.tier_color(tier)

# Outlined centred text; probe false for text drawn under a transform (the layout probe would
# see it at the wrong place).
func _text(v: Node2D, r: Rect2, s: String, size: int, col: Color, alpha := 1.0, probe := true):
    if s == "" or alpha <= 0.0:
        return
    var k: int = v.fit(s, size, r.size.x)
    var p := Vector2(r.position.x, r.position.y + r.size.y * 0.5 + k * 0.36)
    v.draw_string_outline(v.font, p.round(), s, HORIZONTAL_ALIGNMENT_CENTER, r.size.x, k, maxi(4, k / 5), Color(C_INK, alpha))
    if probe:
        v.dstr(p, s, HORIZONTAL_ALIGNMENT_CENTER, r.size.x, k, Color(col, col.a * alpha))
    else:
        v.draw_string(v.font, p.round(), s, HORIZONTAL_ALIGNMENT_CENTER, r.size.x, k, Color(col, col.a * alpha))
    last.texts.append(s)

# The hero's idle frame (south) at scale k with its foot on `foot`; false without a sprite set.
func _hero(v: Node2D, id: String, foot: Vector2, k: float, t: float, mod := Color.WHITE) -> bool:
    if not v.sprites.has(id):
        v._hero_icon(foot - Vector2(0, 16 * k), id, 14 * k)
        return false
    var at = v.sprites.atlas(id)
    var fr: int = at.frame_at("idle", t)
    var region := Rect2(at.frame_rect("idle", "S", fr))
    var piv: Vector2 = at.pivot()
    v.draw_texture_rect_region(v.sprites.sets[id].tex.idle, Rect2((foot - piv * k).round(), region.size * k), region, mod)
    last.hero = true
    return true

func _new(v: Node2D, show, m: Dictionary):
    var e: Dictionary = m.entry
    var tc: Dictionary = m.tier_cfg
    var L: Dictionary = show.cfg.get("layout", {})
    var hy := float(L.get("hero_y", 560))
    var c := Vector2(360, hy - 110)
    var col := _tier_col(v, str(e.tier))
    var orb := Color(str(m.color))
    var a: float = m.burst_age
    var gate := bool(tc.get("gate", false))
    last.gate = gate
    # Background glow in the colour reached so far.
    for i in range(6):
        var r := 620.0 - i * 90.0
        v.draw_circle(c, r, Color(orb, 0.035 + 0.012 * i * (m.charge if a < 0 else 1.0)))
    if a < 0.0:
        # Charge: particles drawn in, the orb swelling and pulsing, its colour stepping up.
        var n := int(tc.get("sparks", 30)) / 2
        for i in range(n):
            var ph := fmod(m.t * (0.9 + _h(i, 1)) + _h(i, 2), 1.0)
            var ang := _h(i, 3) * TAU
            var dist := 420.0 * (1.0 - ph)
            var p := c + Vector2(cos(ang), sin(ang)) * dist
            var s := 3.0 + 6.0 * _h(i, 4)
            v.draw_rect(Rect2((p / 3.0).round() * 3.0, Vector2(s, s)), Color(orb, 0.3 + 0.7 * ph))
        last.sparks = n
        var pulse := 1.0 + 0.08 * sin(m.t * 18.0)
        var rad: float = (26.0 + 70.0 * m.charge) * pulse
        v.draw_circle(c, rad * 1.8, Color(orb, 0.18))
        v.draw_circle(c, rad * 1.3, Color(orb, 0.35))
        v.draw_circle(c, rad, orb)
        v.draw_circle(c, rad * 0.55, Color(1, 1, 1, 0.9))
        if gate:
            _gate(v, c, 0.0, orb, m.charge)
        return
    last.burst = true
    # Rays turning slowly behind the hero.
    var rays := int(tc.get("rays", 8))
    last.rays = rays
    var spin := a * 0.35
    var grow := ease_out(a / 0.35)
    for i in range(rays):
        var ang := spin + TAU * float(i) / float(rays)
        var w := 0.11 if i % 2 == 0 else 0.07
        var len := 980.0 * grow
        var ray_col := Color(col, 0.22) if i % 2 == 0 else Color(Color.WHITE if gate else col.lightened(0.4), 0.14)
        v.draw_colored_polygon(PackedVector2Array([c, c + Vector2(cos(ang - w), sin(ang - w)) * len,
            c + Vector2(cos(ang + w), sin(ang + w)) * len]), ray_col)
    # The burst ring.
    if a < 0.6:
        var rr := 60.0 + a * 1100.0
        v.draw_arc(c, rr, 0, TAU, 64, Color(Color.WHITE, 0.8 * (1.0 - a / 0.6)), 10.0 * (1.0 - a / 0.6) + 2.0)
    # Sparks thrown out, falling; then a slow twinkle round the hero.
    var ns := int(tc.get("sparks", 30))
    var shown := 0
    for i in range(ns):
        var life := 0.9 + 0.8 * _h(i, 5)
        if a < life:
            var ang := _h(i, 6) * TAU
            var sp := 300.0 + 700.0 * _h(i, 7)
            var p := c + Vector2(cos(ang), sin(ang)) * sp * a + Vector2(0, 420.0 * a * a)
            var s := 4.0 + 8.0 * _h(i, 8)
            var sc := col.lightened(0.5 * _h(i, 9)) if _h(i, 10) > 0.3 else Color.WHITE
            v.draw_rect(Rect2((p / 3.0).round() * 3.0, Vector2(s, s)), Color(sc, 1.0 - a / life))
            shown += 1
    for i in range(ns / 4):
        var tw := 0.5 + 0.5 * sin(m.t * (2.0 + 3.0 * _h(i, 11)) + _h(i, 12) * TAU)
        var p := c + Vector2((_h(i, 13) - 0.5) * 560.0, (_h(i, 14) - 0.5) * 520.0)
        var s := 3.0 + 3.0 * tw
        v.draw_rect(Rect2((p / 3.0).round() * 3.0 - Vector2(s, s) * 0.5, Vector2(s, s)), Color(col.lightened(0.6), 0.25 + 0.6 * tw))
        shown += 1
    last.sparks = shown
    if gate:
        _gate(v, c, ease_out(a / 0.7), Color(C_GOLD), 1.0)
    # The hero drops in, lands with a squash and a dust ring.
    var land := float(show.cfg.get("land_sec", 0.3))
    var k := float(show.cfg.get("scale", {}).get("new", 8))
    var foot := Vector2(360, hy + 110)
    var sq := Vector2.ONE
    if a < land:
        var x := a / land
        foot.y -= 620.0 * (1.0 - x * x)
    elif m.land_age < 0.25:
        var b: float = m.land_age / 0.25
        sq = Vector2(1.0 + 0.12 * (1.0 - b), 1.0 - 0.12 * (1.0 - b))
    # Shadow, then the sprite (the squash scales it round the foot), then the dust ring.
    _xf(v, Vector2(360, hy + 110), 0.0, Vector2(1.0, 0.35))
    v.draw_circle(Vector2.ZERO, 70.0, Color(0, 0, 0, 0.45))
    _xf(v, foot * (Vector2.ONE - sq), 0.0, sq)
    _hero(v, str(e.hero), foot, k, m.t)
    _xf0(v)
    if m.land_age >= 0.0 and m.land_age < 0.5:
        var d: float = m.land_age / 0.5
        _xf(v, foot, 0.0, Vector2(1.0, 0.3))
        v.draw_arc(Vector2.ZERO, 70.0 + 160.0 * d, 0, TAU, 40, Color(Color("e8d6b0"), 0.7 * (1.0 - d)), 14.0)
        _xf0(v)
    # Flash over everything at the burst.
    var fl := float(tc.get("flash", 0.5)) * maxf(0.0, 1.0 - a / 0.35)
    if fl > 0.0:
        v.draw_rect(Rect2(-40, -40, 800, 1360), Color(1, 1, 1, fl))
    # Title ribbon, then name, tier, class and stars in turn.
    var title_a := clampf(a / 0.25, 0.0, 1.0)
    var rib := Rect2(80, 150, 560, 86)
    v.draw_rect(rib, Color(C_INK, 0.75 * title_a))
    v.draw_rect(Rect2(rib.position.x, rib.position.y, rib.size.x, 6), Color(col, title_a))
    v.draw_rect(Rect2(rib.position.x, rib.end.y - 6, rib.size.x, 6), Color(col, title_a))
    _text(v, rib, str(m.title), 44, C_GOLD if gate else Color.WHITE, title_a)
    # The source line (酒馆招募 / 首通奖励) sits on a dark strip of its own: at the burst the rays and
    # UR's white light run right behind it.
    var src := str(m.source_text)
    if src != "":
        var sw: float = v.font.get_string_size(src, HORIZONTAL_ALIGNMENT_LEFT, -1, v.fit(src, 24, 560.0)).x + 48.0
        var sr := Rect2(360.0 - sw * 0.5, 244, sw, 40)
        v.draw_rect(sr, Color(C_INK, 0.85 * title_a))
        last.source_strip = sr
    _text(v, Rect2(80, 242, 560, 44), src, 24, C_TEXT2, title_a)
    var at: Dictionary = show.cfg.get("text_at", {})
    if m.show_name:
        var x := clampf((a - float(at.get("name", 0.3))) / 0.2, 0.0, 1.0)
        _text(v, Rect2(0, float(L.get("name_y", 760)) + 40.0 * (1.0 - x), 720, 80), str(e.name), 64, Color.WHITE, x)
    if m.show_tier:
        var x := clampf((a - float(at.get("tier", 0.55))) / 0.15, 0.0, 1.0)
        var s := lerpf(2.2, 1.0, x)
        var ty := float(L.get("tier_y", 840))
        var br := Rect2(360 - 70 * s, ty - 30 * s, 140 * s, 60 * s)
        v.draw_rect(br, Color(C_INK, 0.9))
        v.draw_rect(br, col, false, 5.0)
        _text(v, br, str(e.tier), int(44 * s), col, 1.0, x >= 1.0)
    if m.show_cls and str(e.cls) != "":
        var x := clampf((a - float(at.get("cls", 0.75))) / 0.2, 0.0, 1.0)
        _text(v, Rect2(0, float(L.get("cls_y", 910)) - 30, 720, 60), str(e.cls), 34, C_TEXT2, x)
    if m.show_stars:
        v.star_icons(Vector2(360, float(L.get("stars_y", 975))), int(e.stars), 1, 2, 44.0)

# UR's gate: two doors over the orb, a seam of light between them; open 0..1 slides them out.
func _gate(v: Node2D, c: Vector2, open: float, glow: Color, charge: float):
    var top := c.y - 330.0
    var h := 620.0
    var off := 300.0 * open
    var door := Color("3a2418")
    var trim := Color("8c6a2c")
    for side in [-1, 1]:
        var x0: float = c.x - 240.0 - off if side < 0 else c.x + off
        var r := Rect2(x0, top, 240.0, h)
        v.draw_rect(r, door)
        v.draw_rect(r.grow(-6), trim, false, 6.0)
        for j in range(4):
            var y := top + 70.0 + j * 160.0
            v.draw_rect(Rect2(r.position.x + 18, y, r.size.x - 36, 10), trim)
            v.draw_circle(Vector2(r.position.x + 30, y + 5), 7, C_GOLD)
            v.draw_circle(Vector2(r.end.x - 30, y + 5), 7, C_GOLD)
    if open < 1.0:
        var w := 6.0 + 26.0 * charge + 200.0 * open
        v.draw_rect(Rect2(c.x - w * 0.5, top, w, h), Color(glow, 0.55 + 0.45 * charge))
        v.draw_rect(Rect2(c.x - w * 0.18, top, w * 0.36, h), Color(1, 1, 1, 0.85 * charge))

func _dupe(v: Node2D, show, m: Dictionary):
    var e: Dictionary = m.entry
    var col := _tier_col(v, str(e.tier))
    var L: Dictionary = show.cfg.get("layout", {})
    var slide := ease_out(m.t / 0.25)
    var card := Rect2(160, 230 + 700.0 * (1.0 - slide), 400, 640)
    v.box(card, Color("1c2433"), Color("6b7a8c"), 4.0)
    var foot := card.position + Vector2(200, 380)
    var k := float(show.cfg.get("scale", {}).get("dupe", 5))
    _hero(v, str(e.hero), foot, k, m.t, Color(0.62, 0.66, 0.76, 1.0 - 0.6 * m.fly))
    _text(v, Rect2(card.position.x, card.position.y + 420, card.size.x, 60), str(e.name), 44, Color.WHITE)
    _text(v, Rect2(card.position.x, card.position.y + 480, card.size.x, 44), "%s · %s" % [str(e.tier), str(e.cls)] if str(e.cls) != "" else str(e.tier), 28, col)
    if m.stamp:
        # The 已拥有 stamp: tilted, landing from big.
        var d: Dictionary = show.cfg.get("dupe", {})
        var x := clampf((m.t - float(d.get("stamp", 0.25))) / 0.12, 0.0, 1.0)
        var s := lerpf(1.8, 1.0, x)
        var sc := card.position + Vector2(290, 90)
        _xf(v, sc, -0.25, Vector2(s, s))
        var r := Rect2(-100, -36, 200, 72)
        v.draw_rect(r, Color("8a2232", 0.85 * x))
        v.draw_rect(r.grow(-4), Color("ffb3b3", x), false, 4.0)
        _text(v, r, show.text("owned"), 34, Color("ffe0e0"), x, false)
        _xf0(v)
    var bar: Rect2 = show.rect("bar")
    bar.position.y += 700.0 * (1.0 - slide)
    # Shards flying from the portrait into the bar.
    var n := int(show.cfg.get("dupe", {}).get("shards_n", 10))
    if m.fly > 0.0 and m.fly < 1.0:
        var from: Vector2 = foot - Vector2(0, 16.0 * k)
        var to: Vector2 = bar.position + Vector2(bar.size.x * 0.5, bar.size.y * 0.5)
        for i in range(n):
            var f := clampf(m.fly * 1.4 - 0.4 * _h(i, 1), 0.0, 1.0)
            var mid: Vector2 = (from + to) * 0.5 + Vector2((_h(i, 2) - 0.5) * 360.0, -160.0 - 120.0 * _h(i, 3))
            var p := from.lerp(mid, f).lerp(mid.lerp(to, f), f)
            v.draw_colored_polygon(PackedVector2Array([p + Vector2(0, -12), p + Vector2(8, 0), p + Vector2(0, 12), p + Vector2(-8, 0)]),
                col.lightened(0.3))
        last.sparks = n
    if str(e.kind) == "universal":
        _text(v, Rect2(0, bar.position.y - 10, 720, 60), str(m.line), 34, C_GOLD, slide)
        return
    var need := maxf(1.0, float(e.need))
    v.draw_rect(bar.grow(4), C_INK)
    v.draw_rect(bar, Color("2d3f52"))
    v.draw_rect(Rect2(bar.position, Vector2(bar.size.x * clampf(float(m.bar_n) / need, 0.0, 1.0), bar.size.y)), col)
    _text(v, Rect2(bar.position.x, bar.end.y + 8, bar.size.x, 40), show.text("shards_line") % [int(m.bar_n), int(e.need)], 24, C_TEXT2)
    if m.star_up:
        _text(v, Rect2(0, bar.end.y + 56, 720, 64), show.text("star_up") % [int(e.gain), int(e.stars)], 48, Color("ffe9a8"))
    elif m.fly >= 1.0:
        _text(v, Rect2(0, bar.end.y + 56, 720, 64), str(m.line), 48, C_GOLD)

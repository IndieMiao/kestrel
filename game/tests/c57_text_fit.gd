extends SceneTree
# KES-C-57 text fit: every level-up description (each upgrade at each level, evolutions and the
# fallback card) is drawn in full inside its card: wrapped to the card's text width, clear of
# the frame art (the corners and the side tabs), no line cut off, nothing overlapping the
# name, tag or icon; the formation page shows every hero's lead and assist description in full
# inside its hero card; the export carries the ICU break data (include_text_server_data), without
# which Android wraps Chinese only at spaces and the lines run out of the card.
#   godot --headless --path game --script res://tests/c57_text_fit.gd
const BattleFlow = preload("res://src/ui/battle_flow.gd")
const Upgrades = preload("res://src/battle/upgrades.gd")
const Slots = preload("res://tests/lib/slots.gd")
const SCREEN := Rect2(0, 0, 720, 1280)
var failures := 0
var checked := 0

func check(ok: bool, what: String):
    checked += 1
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    run.call_deferred()

func run():
    DirAccess.remove_absolute("user://c57_settings.cfg")
    test_text_server_data()
    await test_levelup_cards()
    await test_prepare_cards()
    print("C57_TEXT_FIT failures=", failures, " checks=", checked)
    quit(1 if failures else 0)

func new_view():
    var view = load("res://scenes/battle.tscn").instantiate()
    view.manual = true
    view.home_at_start = false
    view.save_dir = ""
    view.settings_path = "user://c57_settings.cfg"
    root.add_child(view)
    return view

func frame(view) -> Array:
    view.queue_redraw()
    await process_frame
    await process_frame
    return view.ui_boxes.slice(view.ui_overlay_from)

# ---- the break data ----

func test_text_server_data():
    check(bool(ProjectSettings.get_setting("internationalization/locale/include_text_server_data", false)),
        "project.godot internationalization/locale/include_text_server_data is true (exports carry the ICU line break data)")
    var ts := TextServerManager.get_primary_interface()
    check(ts.has_feature(TextServer.FEATURE_BREAK_ITERATORS), "the text server breaks lines with ICU (%s)" % ts.get_name())

# ---- level-up cards ----

# Opaque pixels of a nine-slice frame inside rect r (frame art drawn by PixelArt.nine at the art
# scale); [] when none. The text must not sit on the rim, the corners or the side tabs.
func frame_hits(view, name: String, fr: Rect2, r: Rect2) -> Array:
    var art = view.art
    if not art.has("ui." + name):
        return []
    var img: Image = art.items["ui." + name].tex.get_image()
    var k := float(art.scale)
    var hits: Array = []
    for pc in art.nine_pieces(name, fr):
        var d: Rect2 = pc.dest
        if not d.intersects(r):
            continue
        var src: Rect2 = pc.src
        for sy in range(int(src.size.y)):
            for sx in range(int(src.size.x)):
                var cell := Rect2(d.position + Vector2(sx, sy) * k, Vector2(k, k))
                if cell.intersects(r) and img.get_pixel(int(src.position.x) + sx, int(src.position.y) + sy).a > 0.0:
                    hits.append(cell.position)
    return hits

# Every (upgrade, level) once, three to an offer: [[id, level], ...] per offer.
func offers(view) -> Array:
    var s = view.flow.sim
    var maxl := Upgrades.max_level(s)
    var ids: Array = s.up.defs.keys()
    var out: Array = []
    for lv in range(1, maxl + 1):
        var row: Array = []
        for id in ids:
            row.append([id, lv])
            if row.size() == 3:
                out.append(row)
                row = []
        if not row.is_empty():
            out.append(row)
    var fb: Dictionary = Upgrades.cfg(s).get("fallback", {})
    out.append([[str(fb.id), 0], [ids[0], 1], [ids[1], maxl]])
    return out

func test_levelup_cards():
    var view = new_view()
    var f = view.flow
    view.ui_probe = true
    var T: Dictionary = f.ui.layout.levelup_text
    var seen := {}
    for offer in offers(view):
        var stacks := {"haste": 2, "edge": 4, "wide": 3, "pulse": 1, "orbit": 2}   # an owned line too
        var ids: Array = []
        for o in offer:
            ids.append(o[0])
            stacks[o[0]] = maxi(0, int(o[1]) - 1)
        f.sim.up.stacks = stacks
        f.sim.up.offer = ids
        f.sim.up.level = 12
        f.overlay = "levelup"
        var boxes := await frame(view)
        var model: Dictionary = f.levelup_model()
        var texts: Array = boxes.filter(func(b): return b.kind == "text")
        var items: Array = boxes.filter(func(b): return b.kind in ["text", "icon"])
        for b in boxes:
            check(b.kind != "cut", "levelup: '%s' cut at %d of %d lines" % [b.get("s", ""), b.get("max", 0), b.get("lines", 0)])
        for c in model.cards:
            var cr: Rect2 = c.rect
            var what := "levelup %s Lv%d→%d '%s'" % [c.id, c.from, c.to, c.desc]
            seen["%s:%d" % [c.id, c.to]] = true
            var desc: Array = texts.filter(func(b): return b.s == c.desc and cr.encloses(b.rect.grow(-1)))
            check(desc.size() == 1, what + ": description drawn once on its card")
            if desc.size() != 1:
                continue
            var d: Rect2 = desc[0].rect
            var width: float = cr.size.x - 2.0 * float(T.desc_inset)
            check(d.size.x <= width + 0.5, "%s: every line within %d px (widest %d)" % [what, width, d.size.x])
            check(int(desc[0].k) == view.fs(int(T.desc_size)), "%s: drawn at %d px (got %d)" % [what, view.fs(int(T.desc_size)), desc[0].k])
            var on_card: Array = texts.filter(func(b): return cr.intersects(b.rect))
            for b in on_card:
                check(cr.encloses(b.rect), "%s: '%s' %s inside the card %s" % [what, b.s, b.rect, cr])
                var hits := frame_hits(view, "card", cr, b.rect.grow(1))
                check(hits.is_empty(), "%s: '%s' %s clear of the card frame (touches it at %s)" % [what, b.s, b.rect, hits.slice(0, 3)])
            var name_box: Array = on_card.filter(func(b): return b.s == c.name)
            check(name_box.size() == 1 and int(name_box[0].k) == view.fs(30), "%s: name '%s' at full size" % [what, c.name])
        no_overlap(items, "levelup %s" % [ids])
        # Title and owned line inside the panel's wood rim.
        var pr: Rect2 = f.layout("levelup_panel")
        var pin: Rect2 = view.frame_inner("panel", pr)
        for b in texts:
            if not model.cards.any(func(c): return c.rect.intersects(b.rect)):
                check(pin.grow(0.5).encloses(b.rect), "levelup: '%s' %s inside the panel rim %s" % [b.s, b.rect, pin])
    var maxl := Upgrades.max_level(f.sim)
    check(seen.size() == f.sim.up.defs.size() * maxl + 1, "every upgrade at every level and the fallback card seen (%d)" % seen.size())
    view.queue_free()

func no_overlap(items: Array, what: String):
    for i in range(items.size()):
        if items[i].kind != "text":
            continue
        for j in range(items.size()):
            if j == i or (items[j].kind == "text" and j < i):
                continue
            if items[i].rect.grow(-0.5).intersects(items[j].rect.grow(-0.5)):
                check(false, "%s: text '%s' %s overlaps %s '%s' %s" % [what, items[i].s, items[i].rect, items[j].kind,
                    items[j].get("s", items[j].get("name", "")), items[j].rect])

# ---- formation page ----

func test_prepare_cards():
    var view = new_view()
    var f = view.flow
    Slots.open_all(f)
    view.ui_probe = true
    f.quit()
    f.open_home()
    f.open_prepare()
    # Every hero the page can show, lead and assist text, at the card's description width.
    var font: Font = view.font
    var k: int = view.fs(20)
    var card_w: float = BattleFlow.rect(f.ui.layout.prepare_cards[0]).size.x - 140.0
    for id in f.heroes_info:
        for key in ["lead", "assist"]:
            var s := str(f.heroes_info[id].get(key, ""))
            var n := roundi(font.get_multiline_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, card_w, k, -1, view.BRK).y / font.get_height(k))
            check(n <= 3, "formation: %s %s fits three lines (%d): %s" % [id, key, n, s])
    for slot in [-1, 1]:
        f.pick_slot = slot
        var boxes := await frame(view)
        var what := "formation (%s)" % ("assist" if slot > 0 else "lead")
        for b in boxes:
            check(b.kind != "cut", "%s: '%s' cut at %d of %d lines" % [what, b.get("s", ""), b.get("max", 0), b.get("lines", 0)])
        var frames: Array = boxes.filter(func(b): return b.kind == "frame")
        var items: Array = boxes.filter(func(b): return b.kind in ["text", "icon"])
        # KES-C-101: the description is the class, level and skills, so two new mages (Nick and
        # Astra) read the same: one drawn text per card that has it.
        var cards: Array = f.prepare_model().cards
        for card in cards:
            var t: Array = items.filter(func(b): return b.kind == "text" and b.s == card.desc)
            check(t.size() == cards.filter(func(c): return c.desc == card.desc).size(), "%s: %s description drawn" % [what, card.hero])
        for it in items:
            var best = null
            for fr in frames:
                if fr.rect.has_point(it.rect.get_center()) and (best == null or fr.rect.get_area() < best.rect.get_area()):
                    best = fr
            var inner: Rect2 = best.inner if best != null else SCREEN
            check(inner.grow(0.5).encloses(it.rect), "%s: %s '%s' %s inside %s %s" % [what, it.kind, it.get("s", it.get("name", "")),
                it.rect, best.name if best != null else "screen", inner])
        no_overlap(items, what)
    view.queue_free()

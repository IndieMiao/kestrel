extends RefCounted
# KES-C-52 / KES-C-79 layout probe checks shared by the UI tests: with view.ui_probe on, every
# text and icon the overlay layer drew sits inside the inner rect of the smallest frame around
# its centre (the screen when none); no text touches an icon or another text; text in a
# button, box or panel keeps at least min_k pixels. Returns the failures as strings.
const SCREEN := Rect2(0, 0, 720, 1280)

static func inside(view, min_k := 24, from := -1, min_items := 6) -> Array:
    var bad: Array = []
    var boxes: Array = view.ui_boxes.slice(view.ui_overlay_from if from < 0 else from)
    var frames: Array = boxes.filter(func(b): return b.kind == "frame")
    var items: Array = boxes.filter(func(b): return b.kind in ["text", "icon"])
    if items.size() < min_items:
        bad.append("the probe saw the screen (%d items)" % items.size())
    for it in items:
        var r: Rect2 = it.rect
        var best = null
        for fr in frames:
            if fr.rect.has_point(r.get_center()) and (best == null or fr.rect.get_area() < best.rect.get_area()):
                best = fr
        var inner: Rect2 = best.inner if best != null else SCREEN
        if not inner.grow(0.5).encloses(r):
            bad.append("%s '%s' %s not inside %s %s" % [it.kind, it.get("s", it.get("name", "")), r, best.name if best != null else "screen", inner])
        if it.kind == "text" and best != null and best.name in ["button", "box", "panel"] and int(it.k) < min_k:
            bad.append("'%s' in a %s at %d px (< %d)" % [it.s, best.name, int(it.k), min_k])
    for i in range(items.size()):
        if items[i].kind != "text":
            continue
        for j in range(items.size()):
            if j == i or (items[j].kind == "text" and j < i):
                continue
            if items[i].rect.grow(-0.5).intersects(items[j].rect.grow(-0.5)):
                bad.append("text '%s' %s overlaps %s '%s' %s" % [items[i].s, items[i].rect, items[j].kind,
                    items[j].get("s", items[j].get("name", "")), items[j].rect])
    for b in boxes:
        if b.kind == "cut":
            bad.append("'%s' cut at %d of %d lines" % [b.s, int(b.max), int(b.lines)])
    return bad

# Buttons drawn by kind ({"primary": n, ...}) from `from` on.
static func button_kinds(view, from := -1) -> Dictionary:
    var out := {}
    for b in view.ui_boxes.slice(view.ui_overlay_from if from < 0 else from):
        if b.kind == "frame" and b.has("button"):
            out[b.button] = int(out.get(b.button, 0)) + 1
    return out

static func icons(view, from := -1) -> Array:
    return view.ui_boxes.slice(view.ui_overlay_from if from < 0 else from).filter(func(b): return b.kind == "icon").map(func(b): return str(b.name))

static func texts(view, from := -1) -> Array:
    return view.ui_boxes.slice(view.ui_overlay_from if from < 0 else from).filter(func(b): return b.kind == "text").map(func(b): return str(b.s))

extends RefCounted
# KES-C-37 old-school pixel art. Loads the packed prop groups (backgrounds, UI pieces,
# projectiles, effects: game/assets/pixel/<group>/<group>.pixel.json, written by
# `tools/assets.py install`) and the mob / boss sprite sets listed in data/pixel_art.json,
# and draws them at one whole-number scale (data scale, 3) with nearest sampling: a source
# pixel is always scale x scale screen pixels, never stretched or blended.
#
# View-only. A piece that fails to load (pack missing, file missing, wrong size, unreadable)
# is reported once through push_warning and `warnings`
# ("C37 pixel art: <id> falls back to the placeholder: <reason>"); has() is then false and
# the caller keeps its geometric placeholder, so the game runs the same either way.
#
# The PNGs ship as importer="keep" files (like the hero atlases and the fonts): read the
# bytes, decode, make an ImageTexture.
const AnimAtlas = preload("res://src/anim_atlas.gd")
const CONFIG_PATH := "res://data/pixel_art.json"
const WARN := "C37 pixel art: %s falls back to the placeholder: %s"
const DEFAULTS := {"scale": 3, "packs": {}, "required": [], "nine": {}, "fills": {}, "fill_alpha": 1.0,
    "stage_bg": {}, "menu_bg": "", "menu_dim": 0.72, "upgrade_icons": {}, "mobs": {}, "mob_animations": ["idle", "attack", "hit", "down"],
    "mob_face_deadzone_px": 12, "mob_outline_alpha": 0.0, "mob_facing_units": [], "corpse_linger_sec": 0.25,
    "fx": {"max_items": 96, "in_danger_alpha": 0.45, "area_alpha": 0.8, "area_span": 1.6, "scale_max": 5, "map": {}, "big": []}}

var cfg: Dictionary
var scale := 3
var items := {}            # "group.id" -> {"tex", "size": Vector2i, "frames", "fps", "loop", "anchor": Vector2}
var mobs := {}             # unit -> {"atlas": AnimAtlas, "tex": {anim: Texture2D}}
var warnings: Array = []   # [{"id", "reason"}], one per piece that fell back

static func load_config(path := CONFIG_PATH) -> Dictionary:
    var data = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null
    return data if data is Dictionary else {}

# config: parsed data/pixel_art.json; null reads the default file.
func _init(config = null):
    cfg = DEFAULTS.merged(load_config() if config == null else config, true)
    scale = maxi(1, int(cfg.scale))
    for g in cfg.packs:
        _load_pack(str(g), str(cfg.packs[g]))
    for id in cfg.required:
        if not items.has(str(id)):
            _warn(str(id), "not in its pack")
    for u in cfg.mobs:
        _load_mob(str(u), str(cfg.mobs[u]))

func _warn(id: String, reason: String):
    for w in warnings:
        if w.id == id:
            return
    warnings.append({"id": id, "reason": reason})
    push_warning(WARN % [id, reason])

static func texture_from(file: String) -> Texture2D:
    if not FileAccess.file_exists(file):
        return null
    var img := Image.new()
    if img.load_png_from_buffer(FileAccess.get_file_as_bytes(file)) != OK:
        return null
    return ImageTexture.create_from_image(img)

func _load_pack(group: String, path: String):
    var meta = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null
    if not (meta is Dictionary) or meta.get("kind") != "kestrel.pixel_pack":
        for id in cfg.required:
            if str(id).begins_with(group + "."):
                _warn(str(id), "cannot read pack " + path)
        return
    for id in meta.get("items", {}):
        var e: Dictionary = meta.items[id]
        var key := group + "." + str(id)
        var file := path.get_base_dir().path_join(str(e.file))
        var tex := texture_from(file)
        var size := Vector2i(int(e.size[0]), int(e.size[1]))
        var n := maxi(1, int(e.get("frames", 1)))
        if tex == null:
            _warn(key, "missing or unreadable " + file)
            continue
        if Vector2i(tex.get_size()) != Vector2i(size.x * n, size.y):
            _warn(key, "%s is %s, pack says %dx%d" % [file, tex.get_size(), size.x * n, size.y])
            continue
        var anc: Array = e.get("anchor", [size.x * 0.5, size.y * 0.5])
        items[key] = {"tex": tex, "size": size, "frames": n, "fps": float(e.get("fps", 12)),
            "loop": bool(e.get("loop", false)), "anchor": Vector2(float(anc[0]), float(anc[1]))}

func _load_mob(unit: String, path: String):
    var at = AnimAtlas.new()
    var reason := ""
    var tex := {}
    if not at.load_file(path):
        reason = at.error
    elif not Array(at.directions()).has("W"):
        reason = "no W row"
    for anim in cfg.mob_animations:
        if reason != "":
            break
        if not at.has_anim(anim):
            reason = "no " + anim + " animation"
            break
        var file: String = at.atlas_path(anim)
        var t := texture_from(file)
        if t == null:
            reason = "missing or unreadable atlas " + file
            break
        var a: Dictionary = at.meta.animations[anim]
        if Vector2i(t.get_size()) != Vector2i(int(a.atlas_px[0]), int(a.atlas_px[1])):
            reason = "atlas size %s != %s in %s" % [t.get_size(), a.atlas_px, file]
            break
        tex[anim] = t
    if reason == "" and at.has_anim("cast"):
        var t := texture_from(at.atlas_path("cast"))
        if t != null:
            tex["cast"] = t
    if reason == "":
        mobs[unit] = {"atlas": at, "tex": tex}
    else:
        _warn("mob." + unit, reason)

# ---- lookups ----

func has(id: String) -> bool:
    return items.has(id)

func size(id: String) -> Vector2i:
    return items[id].size if items.has(id) else Vector2i.ZERO

func has_mob(unit: String) -> bool:
    return mobs.has(unit)

# Background for a stage ("" when the stage has none or it failed to load).
func stage_bg(stage: String) -> String:
    var id := str(cfg.stage_bg.get(stage, ""))
    return id if items.has(id) else ""

# Frame of an effect t seconds after it started; -1 once a one-shot has played out. once:
# a looping effect plays one cycle and ends too (effects spawned by an event).
func frame_at(id: String, t: float, once := false) -> int:
    var it: Dictionary = items[id]
    var f := int(floor(maxf(t, 0.0) * float(it.fps) + 0.000001))
    if it.loop and not once:
        return posmod(f, int(it.frames))
    return f if f < int(it.frames) else -1

func duration(id: String) -> float:
    var it: Dictionary = items[id]
    return float(it.frames) / maxf(1.0, float(it.fps))

# Whole-number scale that makes an effect at least `span` screen pixels wide (min `scale`).
func scale_for(id: String, span: float) -> int:
    var w := maxf(1.0, float(size(id).x))
    return clampi(ceili(span / w), scale, int(cfg.fx.scale_max))

# ---- drawing (ci: the CanvasItem drawing this frame) ----

# Top-left at pos (rounded to whole screen pixels), frame k of a strip, mirrored on request.
func draw(ci: CanvasItem, id: String, pos: Vector2, frame := 0, s := -1, flip := false, mod := Color.WHITE) -> bool:
    if not items.has(id):
        return false
    var it: Dictionary = items[id]
    var k := scale if s < 1 else s
    var sz: Vector2 = Vector2(it.size)
    var region := Rect2(Vector2(sz.x * clampi(frame, 0, int(it.frames) - 1), 0), sz)
    var rect := Rect2(pos.round(), sz * k)
    if flip:
        rect.size.x = -rect.size.x      # Godot mirrors a negative width in place (same left edge)
    ci.draw_texture_rect_region(it.tex, rect, region, mod)
    return true

# Centred on c.
func draw_center(ci: CanvasItem, id: String, c: Vector2, frame := 0, s := -1, mod := Color.WHITE) -> bool:
    if not items.has(id):
        return false
    var k := scale if s < 1 else s
    return draw(ci, id, c - Vector2(items[id].size) * k * 0.5, frame, k, false, mod)

# An effect whose origin (the pack anchor) sits on p.
func draw_fx(ci: CanvasItem, id: String, p: Vector2, frame: int, s := -1, mod := Color.WHITE) -> bool:
    if not items.has(id) or frame < 0:
        return false
    var k := scale if s < 1 else s
    return draw(ci, id, p - items[id].anchor * k, frame, k, false, mod)

# Nine-slice frame over r: the rect snaps to whole source pixels (centred), corners stay,
# edges and the middle repeat at the same scale (cut at the far end) instead of stretching.
# A piece with a "fills" colour gets that colour under its transparent middle first (hollow:
# skip it). Margins [left, top, right, bottom] in source pixels from data nine; false when missing.
func nine(ci: CanvasItem, name: String, r: Rect2, mod := Color.WHITE, hollow := false) -> bool:
    var pieces := nine_pieces(name, r)
    if pieces.is_empty():
        return false
    var it: Dictionary = items["ui." + name]
    if cfg.fills.has(name) and not hollow:
        var inner: Rect2 = pieces[0].inner
        ci.draw_rect(inner, Color(Color(str(cfg.fills[name])), float(cfg.fill_alpha) * mod.a))
    for pc in pieces:
        ci.draw_texture_rect_region(it.tex, pc.dest, pc.src, mod)
    return true

# The pieces nine() draws: [{"dest": screen Rect2, "src": source Rect2, "inner": fill rect}].
# Every dest is its src times the art scale, so nothing is stretched. Empty when missing.
func nine_pieces(name: String, r: Rect2) -> Array:
    var id := "ui." + name
    if not items.has(id) or not cfg.nine.has(name):
        return []
    var it: Dictionary = items[id]
    var m: Array = cfg.nine[name]
    var l := int(m[0])
    var t := int(m[1])
    var rr := int(m[2])
    var b := int(m[3])
    var sw: int = it.size.x
    var sh: int = it.size.y
    var w := maxi(l + rr + 1, int(r.size.x / scale))
    var h := maxi(t + b + 1, int(r.size.y / scale)) if t + b > 0 else sh
    var o := (r.position + (r.size - Vector2(w, h) * scale) * 0.5).round()
    var inset := (Vector2(l, t) * scale * 0.5).round()
    var inner := Rect2(o + inset, Vector2(w, h) * scale - inset * 2)
    var out: Array = []
    var cols := [[0, l, 0, l], [l, sw - l - rr, l, w - l - rr], [sw - rr, rr, w - rr, rr]]
    var rows := [[0, t, 0, t], [t, sh - t - b, t, h - t - b], [sh - b, b, h - b, b]]
    for row in rows:
        if row[3] <= 0 or row[1] <= 0:
            continue
        for col in cols:
            if col[3] <= 0 or col[1] <= 0:
                continue
            var y := 0
            while y < row[3]:
                var ph := mini(row[1], row[3] - y)
                var x := 0
                while x < col[3]:
                    var pw := mini(col[1], col[3] - x)
                    out.append({"dest": Rect2(o + Vector2(col[2] + x, row[2] + y) * scale, Vector2(pw, ph) * scale),
                        "src": Rect2(col[0], row[0], pw, ph), "inner": inner})
                    x += pw
                y += ph
    return out

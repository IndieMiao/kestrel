extends SceneTree
# K03d glyph sheet: rasterizes every UI string (ui.json text, unit names, hints, hero names)
# with the bundled font alone (no system fallback) into a PNG on the CPU, so it also runs
# headless on machines without a GPU or a Chinese system font. Counts glyphs that would be
# boxes (glyph index 0). Evidence tool, not part of check.py:
#   godot --headless --path game --script res://tests/font_sheet.gd -- <out.png>
const UiFont = preload("res://src/ui/ui_font.gd")
const SIZE := 28
const LINE := 40
const WIDTH := 1100

func _initialize():
    run.call_deferred()

func run():
    var args := OS.get_cmdline_user_args()
    var out: String = args[0] if args.size() > 0 else "user://font_sheet.png"
    var ui = JSON.parse_string(FileAccess.get_file_as_string("res://data/ui.json"))
    var roster = JSON.parse_string(FileAccess.get_file_as_string("res://data/roster.json"))
    var font := UiFont.bundled(ui.font_file)
    var lines: Array = ["%s · %s" % [font.get_font_name(), ui.font_file]]
    for group in [ui.text, ui.unit_names, ui.hints]:
        for k in group:
            for l in str(group[k]).split("\n"):
                lines.append("%s  %s" % [k, l])
    lines.append("  ".join(roster.map(func(h): return str(h.name))))
    var img := Image.create(WIDTH, 24 + LINE * lines.size(), false, Image.FORMAT_RGBA8)
    img.fill(Color("10233a"))
    var boxes := 0
    var drawn := 0
    var size := Vector2i(SIZE, 0)
    for i in range(lines.size()):
        var x := 16.0
        var base := 16.0 + LINE * i + SIZE
        for c in str(lines[i]):
            var g := font.get_glyph_index(SIZE, c.unicode_at(0), 0)
            if g == 0 and c != " ":
                boxes += 1
            font.render_glyph(0, size, g)
            var tex := font.get_glyph_texture_idx(0, size, g)
            var uv := font.get_glyph_uv_rect(0, size, g)
            if tex >= 0 and uv.size.x > 0:
                var atlas := font.get_texture_image(0, size, tex)
                atlas.convert(Image.FORMAT_RGBA8)
                var glyph := atlas.get_region(Rect2i(uv))
                var off := font.get_glyph_offset(0, size, g)
                img.blend_rect(glyph, Rect2i(Vector2i.ZERO, glyph.get_size()), Vector2i(roundi(x + off.x), roundi(base + off.y)))
                drawn += 1
            x += font.get_glyph_advance(0, SIZE, g).x
    img.save_png(out)
    print("FONT_SHEET lines=", lines.size(), " glyphs=", drawn, " boxes=", boxes, " out=", out)
    quit(1 if boxes else 0)

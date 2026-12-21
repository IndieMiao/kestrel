extends RefCounted
# K03c UI font pick. Takes the first ui.json font_names entry the OS resolves to a file
# whose every face carries outlines FreeType can read (glyf, CFF or CFF2), and returns a
# SystemFont bound to that one name. macOS 26 resolves "PingFang SC" to PingFangUI.ttc,
# whose faces only have Apple's hvgl outlines; Godot 4.8 then logs
# "FreeType: Error loading font: 'unknown file format'" on every draw, so such files are
# skipped here instead of being handed to SystemFont. Nothing found -> Godot default font.
#
# K03d: the bundled Noto Sans SC subset (ui.json font_file, OFL, kept as a raw file by its
# .import "keep" mode so exports carry it) comes first; the system pick and the Godot
# default font become its fallbacks for anything outside the subset.

const OUTLINE_TABLES := ["glyf", "CFF ", "CFF2"]
const SFNT_VERSIONS := [0x00010000, 0x4F54544F, 0x74727565]   # 1.0, "OTTO", "true"
const TTC_TAG := 0x74746366                                  # "ttcf"
const WOFF_TAGS := [0x774F4646, 0x774F4632]                  # "wOFF", "wOF2"
const MAX_FACES := 256
const MAX_TABLES := 512

#
# KES-C-37: font_file is now the Fusion Pixel 12 px font (OFL, game/assets/fonts/fusion/), drawn
# without anti-aliasing, hinting or subpixel offsets so its pixels stay square; the views snap
# every text size to a whole multiple of its 12 px grid (px_size). The Noto subset
# (fallback_file) covers characters the pixel font lacks, then the system pick, then Godot's.
static func make(names: Array, file := "", fallback_file := "", pixel := false) -> Font:
    var sys := system(names)
    var f := bundled(file)
    var chain: Array = []
    if fallback_file != "" and fallback_file != file:
        var fb := bundled(fallback_file)
        if fb != null:
            chain.append(fb)
    if sys != ThemeDB.fallback_font:
        chain.append(sys)
    chain.append(ThemeDB.fallback_font)
    if f == null:
        if chain.size() > 1:
            chain[0].fallbacks = chain.slice(1)
        return chain[0]
    if pixel:
        f.antialiasing = TextServer.FONT_ANTIALIASING_NONE
        f.hinting = TextServer.HINTING_NONE
        f.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_DISABLED
    f.fallbacks = chain
    return f

# Text size on the pixel font's grid: whole multiples of `grid` (12), at least two cells for
# anything above `grid` so labels stay readable. grid 0 leaves the size alone.
static func px_size(size: int, grid: int) -> int:
    if grid <= 0 or size <= grid:
        return size if grid <= 0 else grid
    return maxi(grid * 2, grid * int(floor(float(size + 6) / grid)))

# The bundled font file, or null when the path is empty, missing or not a font.
static func bundled(file: String) -> FontFile:
    if file == "" or not FileAccess.file_exists(file):
        return null
    var f := FontFile.new()
    if f.load_dynamic_font(file) != OK or f.get_font_name() == "":
        return null
    return f

# SystemFont bound to the first usable candidate, or the Godot default font.
static func system(names: Array) -> Font:
    var name := pick(names)
    if name == "":
        return ThemeDB.fallback_font
    var f := SystemFont.new()
    f.font_names = PackedStringArray([name])
    f.fallbacks = [ThemeDB.fallback_font]
    return f

# First candidate whose resolved file is readable; "" when none is.
static func pick(names: Array) -> String:
    for n in names:
        var path := OS.get_system_font_path(str(n))
        if path != "" and readable(path):
            return str(n)
    return ""

# Header-only check: every face of a font or collection file has an outline table.
# WOFF / WOFF2 are taken as readable (FreeType decodes them; system paths rarely are).
static func readable(path: String) -> bool:
    var fa := FileAccess.open(path, FileAccess.READ)
    if fa == null:
        return false
    fa.big_endian = true
    if fa.get_length() < 12:
        return false
    var tag := fa.get_32()
    if tag in WOFF_TAGS:
        return true
    var offsets: Array = [0]
    if tag == TTC_TAG:
        fa.get_32()                       # collection version
        var n := fa.get_32()
        if n == 0 or n > MAX_FACES or fa.get_length() < 12 + 4 * n:
            return false
        offsets = []
        for i in range(n):
            offsets.append(fa.get_32())
    for o in offsets:
        if not _face_has_outlines(fa, o):
            return false
    return true

static func _face_has_outlines(fa: FileAccess, offset: int) -> bool:
    if offset + 12 > fa.get_length():
        return false
    fa.seek(offset)
    if not (fa.get_32() in SFNT_VERSIONS):
        return false
    var tables := fa.get_16()
    if tables == 0 or tables > MAX_TABLES or offset + 12 + 16 * tables > fa.get_length():
        return false
    for i in range(tables):
        fa.seek(offset + 12 + 16 * i)
        if fa.get_buffer(4).get_string_from_ascii() in OUTLINE_TABLES:
            return true
    return false

extends RefCounted
# KES-C-70 pixel screen transitions (data/transitions.json), view only: the simulation never
# reads it. Four kinds, each its own drawn pattern of square pixel blocks in kestrel32 colours:
#   battle_in    home or a menu -> a battle (出战, a stage on the map, 出战 on the team page)
#   stage_start  a result or the pause panel -> the next battle (下一关, 重试)
#   result_in    a battle -> its result panel
#   home_in      a result or a battle -> home (回主页, device back on a result)
# A transition has three phases: cover (blocks grow over the last frame of the old screen,
# which the view keeps on screen by not redrawing), hold (fully covered; the view draws the
# new screen underneath) and reveal (blocks shrink off the new screen). Presses are dropped and
# the battle clock is held during cover and hold only, so the new screen can be played as it
# appears. Low effects mode multiplies every phase by low_fx_scale (0 turns transitions off).
# Patterns: each block has a threshold in [0, 1) and grows over a band `spread` wide as the
# coverage goes from 0 to 1, in whole art pixels (pixel_art.json scale), so it is fully grown
# at coverage 1 and gone at 0:
#   diamond  from the centre out (Manhattan distance), the classic pixel diamond wipe
#   dither   4x4 ordered (Bayer) dissolve with a little per-block jitter
#   stairs   a diagonal staircase from the top left
#   rain     columns falling from the top, each column a little early or late
# Change docs/05 (KES-C-70), docs/plans/C-70.md and tools/verify.py test_transitions together.
const CONFIG_PATH := "res://data/transitions.json"
const KINDS := ["battle_in", "stage_start", "result_in", "home_in"]
const PATTERNS := ["diamond", "dither", "stairs", "rain"]
const BAYER := [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5]
const BATTLE := ["", "pause", "confirm", "choice", "levelup", "falling"]

var cfg: Dictionary
var px := 3                  # art pixel: block sizes snap to it
var kind := ""               # "" when idle
var t := 0.0                 # seconds into the current transition
var cover_sec := 0.0
var hold_sec := 0.0
var reveal_sec := 0.0
var started: Array = []      # kinds started, in order (tests and evidence tools)

static func load_config(path := CONFIG_PATH) -> Dictionary:
    return JSON.parse_string(FileAccess.get_file_as_string(path))

func _init(c: Dictionary, art_px := 3):
    cfg = c
    px = maxi(1, art_px)

# ---- which transition a change of screen gets ----

# The flow overlay as a screen: "battle" (the field, with or without its pause, choice and
# level-up panels), "result", "home" or "menu" (map, team, hero, tree, workshop, codex, the popups,
# tavern, settings, the start notice).
static func scene_of(overlay: String) -> String:
    if overlay in BATTLE:
        return "battle"
    if overlay in ["result", "home"]:
        return overlay
    return "menu"

# `prev` and `now` are {scene, runs} (BattleFlow.runs counts the battles started). A new run
# from home or a menu is battle_in, from a result or a battle stage_start; a battle ending on
# its result is result_in; home reached from a result or a battle is home_in. Anything else
# (menus opening and closing) is "" and stays a cut.
static func pick(prev: Dictionary, now: Dictionary) -> String:
    if prev.is_empty():
        return ""
    if int(now.runs) != int(prev.runs):
        return "battle_in" if str(prev.scene) in ["home", "menu"] else "stage_start"
    if now.scene == "result" and prev.scene == "battle":
        return "result_in"
    if now.scene == "home" and str(prev.scene) in ["result", "battle"]:
        return "home_in"
    return ""

# ---- timing ----

func scale_for(low_fx: bool) -> float:
    return float(cfg.get("low_fx_scale", 1.0)) if low_fx else 1.0

# Starts kind `k`; false when transitions are off or scaled to nothing. Started over the
# reveal of another one, the cover picks up at the coverage already on screen.
func start(k: String, low_fx: bool) -> bool:
    var kc: Dictionary = cfg.get("kinds", {}).get(k, {})
    var sc := scale_for(low_fx)
    if not bool(cfg.get("on", true)) or kc.is_empty() or sc <= 0.0:
        return false
    var was := coverage() if active() else 0.0
    kind = k
    cover_sec = float(kc.cover_sec) * sc
    hold_sec = float(kc.hold_sec) * sc
    reveal_sec = float(kc.reveal_sec) * sc
    t = cover_sec * was
    started.append(k)
    return true

func update(delta: float):
    if kind == "":
        return
    t += delta
    if t >= total_sec():
        stop()

func stop():
    kind = ""
    t = 0.0

func total_sec() -> float:
    return cover_sec + hold_sec + reveal_sec

func active() -> bool:
    return kind != ""

func phase() -> String:
    if kind == "":
        return ""
    if t < cover_sec:
        return "cover"
    if t < cover_sec + hold_sec:
        return "hold"
    return "reveal"

# The old screen stays on screen (the view does not redraw it) while the blocks cover it.
func frozen() -> bool:
    return phase() == "cover"

# Presses are dropped and the battle clock stands still until the new screen starts to show.
func blocking() -> bool:
    return phase() in ["cover", "hold"]

# 0 nothing covered .. 1 fully covered.
func coverage() -> float:
    match phase():
        "cover":
            return clampf(t / cover_sec, 0.0, 1.0) if cover_sec > 0.0 else 1.0
        "hold":
            return 1.0
        "reveal":
            return clampf(1.0 - (t - cover_sec - hold_sec) / reveal_sec, 0.0, 1.0) if reveal_sec > 0.0 else 0.0
    return 0.0

# ---- blocks ----

func threshold(pattern: String, i: int, j: int, cols: int, rows: int) -> float:
    var v := 0.0
    match pattern:
        "diamond":
            var dx: float = absf(i + 0.5 - cols * 0.5) / (cols * 0.5)
            var dy: float = absf(j + 0.5 - rows * 0.5) / (rows * 0.5)
            v = (dx + dy) * 0.5
        "dither":
            v = (BAYER[(j % 4) * 4 + (i % 4)] + _hash(i, j) * 0.9) / 16.0
        "stairs":
            v = (float(i) / cols + float(j) / rows) * 0.5
        "rain":
            v = float(j) / rows * 0.75 + _hash(i, 7) * 0.25
    return clampf(v, 0.0, 0.999)

# Stable 0..1 value per block (no RNG state: the same frame draws the same blocks).
static func _hash(i: int, j: int) -> float:
    var h := (i * 73856093) ^ (j * 19349663)
    h = (h ^ (h >> 13)) * 1274126177
    return float(absi(h) % 1000) / 1000.0

# The blocks to draw over `size` (the 720x1280 design screen) at the current coverage:
# [{rect, color}], full blocks in `ink`, growing ones in the kind's `edge` colour.
func cells(size := Vector2(720, 1280)) -> Array:
    var out: Array = []
    var c := coverage()
    if kind == "" or c <= 0.0:
        return out
    var kc: Dictionary = cfg.kinds[kind]
    var cell := float(cfg.cell)
    var cols := ceili(size.x / cell)
    var rows := ceili(size.y / cell)
    var spread := float(kc.get("spread", cfg.get("spread", 0.3)))
    var ink := Color(str(cfg.ink))
    var edge := Color(str(kc.edge))
    var pattern := str(kc.pattern)
    for j in range(rows):
        for i in range(cols):
            var f := clampf((c * (1.0 + spread) - threshold(pattern, i, j, cols, rows)) / spread, 0.0, 1.0)
            if f <= 0.0:
                continue
            var s := cell if f >= 1.0 else maxf(px, floorf(cell * f / (px * 2)) * px * 2)
            var o := Vector2(i * cell + (cell - s) * 0.5, j * cell + (cell - s) * 0.5)
            out.append({"rect": Rect2(o, Vector2(s, s)), "color": ink if f >= 1.0 else edge})
    return out

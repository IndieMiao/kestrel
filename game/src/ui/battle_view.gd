extends Node2D
# K03b 1-1 battle scene view. Draws BattleFlow / BattleSim state with geometric
# placeholders and forwards mouse and touch to the flow. No battle rules live here.
#
# Layer order follows docs/05 (far to near): ground, decals, rally circle, danger fill,
# units sorted by foot y, skills, telegraph outlines, numbers, HUD, panels. Enemy telegraph
# fills and outlines are therefore always above the engage circle. KES-C-65: no red hatching
# any more; a light wash, a countdown fill growing to the rim and its bright front edge (over
# the units) show how long is left, and the hero that was hit flashes white then red and jolts.
# K05b: the 1-3 ogre (rivet trial ring, stun), blue rivet zones, the whole-field timeout
# warning, a boss HP bar, stage stars on the result panel and the campaign map overlay.
# KES-C-31 boss kit: a barrage's safe circles cut out of the red field, multi-area skills
# (each part drawn as its own warning), the boss tinted per phase with roar rings, phase
# marks on the boss bar, a phase banner, landing bursts and screen flashes, and the death
# show (the boss flashes, sinks and shakes the ground with rings, "首领倒下").
# K03d: plays synthesized cues (src/ui/sfx.gd) on a small pool of AudioStreamPlayers.
# KES-C-38: recorded clips where there are any, UI cues (button click, choice pick, tavern
# draw, result gold) and the looping battle track on its own player; the pause panel's
# sound switch silences all of it.
# KES-C-69: voices play on the Sfx bus and music on the Music bus, each with a hard limiter
# (sfx.json buses); each cue takes its next variant clip and pitch step (sfx.voice).
# KES-C-32: XP bar and run level under the top bar, the level-up panel (three cards), and
# the upgrade effects: orbit blades, hawks, fire patches, meteor marks, frozen enemies,
# bounce / pierce / blast / nova / chain strokes, crit numbers and pick banners.
# K08a: heroes draw as packed eight-direction sprites (src/ui/hero_sprites.gd) with the foot
# pivot on the sim foot point; a hero without a loadable set keeps its placeholder.
# KES-C-34: the talent tree overlay; with the skirmish capstone the rally circle gets an
# outer gold ring while the rally point travels (the faster attacks are on).
# KES-C-77: the tree is drawn as the KES-C-73 net (三翼星盘); with 伏击 charged the rally circle
# turns gold.
# KES-C-37: the KES-C-36 old-school pixel art (src/ui/pixel_art.gd): the stage background,
# mob and boss sprites facing the hero side (mob_sprites.gd), kegs, bombs, rivets and the
# thrown shield as sprites, pixel effects from sim events (pixel_fx.gd), nine-slice wood
# panels, buttons and cards, icons, hero portraits, and the Fusion Pixel font on its 12 px
# grid. Everything draws at the one whole-number art scale with nearest sampling. Anything
# that did not load keeps its geometric placeholder (one warning each). Low effects mode
# (pause panel) skips the decorative effects and screen flashes; warnings, ranges and landing
# marks always draw, and an effect over a live warning is dimmed. Telegraph outlines get a
# dark under-stroke so they read over bright effects.
# KES-C-50 hit feel (src/ui/impact.gd, data/impact.json): hitstop (tick() skips the sim for a
# few frames, budgeted), screen shake of the whole field in whole art pixels (the bars and
# panels stay put), a white-then-bright hit flash on enemies and a red tint on the heroes when
# the squad is hit, pixel sparks / debris / embers / dust and shockwave rings
# (pixel_sparks.gd) and damage numbers that pop, hop, rebound and fade (dark shadow or outline).
# Low effects mode draws no shake, particles, rings, flashes or other geometric decoration
# (roar rings, the boss death rings, the shield ring, blast fills, fire flicker); warnings,
# ranges, landing outlines and numbers stay.
# KES-C-67 cover: the boss stage's rocks stand among the units (sorted by foot y), rise out
# of a gold hint ring, and while a whole-field warning is up the shelter behind each rock it
# keeps is cut out of the red like a safe circle (plain ground, mint wash, pulsing mint edge).
# KES-C-48: the game opens on the home screen (home_at_start; tests that want a battle at once
# turn it off), drawn with the same background, cards, slots and buttons; 设置 is a panel over
# it. Music follows the screen (KES-C-49, sfx.music_scene): the stage or boss track in a
# battle, the home theme on home and the menus, nothing on a result.
# KES-C-79 UI framework (C-72 plan A, docs/05): 据点 with its top bar, chapter card, hero cards
# and the fixed tab bar (tab_bar); every L1 / L2 page under the same header (page_header: 返回,
# icon and name, the resources it spends as chips, an optional small button); L3 popups over a
# dimmed page (settings, the level popup, the talent reset). Buttons come in the colour group
# "button" (button(kind): primary green, secondary wood, normal blue-grey, danger red, off
# grey); rims, status bars and reminders likewise (ui.json colors, ui_color). Icons go through
# icon(name, c, mod, k) at 1x / 2x / 3x of their 24 px source; parts_row lays icons and text in
# one row (prices inside buttons). The probe records each button's kind for the tests.
# KES-C-70 pixel transitions (src/ui/pixel_transition.gd, data/transitions.json): home or a
# menu into a battle, a result or the pause panel into the next battle, a battle into its
# result and a result into home each get their own pattern of growing pixel blocks, drawn by a
# child node on top. While the blocks cover the old screen this node is not redrawn, so its
# last frame stays under them; presses are dropped and the battle clock holds until the new
# screen shows. On in the game, off for manual (headless) views unless a test turns it on.
# KES-C-90 enemy normal attacks (ui.json mob_attack): no red warning; the enemy plays its attack
# animation, a caster holds a growing violet orb and looses a violet bolt that follows its hero;
# a hit draws orange claw marks (physical) or a violet disc, ring and star (magic) on the hero,
# over the warnings, with a smaller number in that colour, apart from the red skill hits.
# KES-C-103 集合 button (KES-C-94 design 9.5) in the HUD under the stick: wood (secondary) circle
# with four arrows pointing in and 集合; a white ring while the huddle runs; grey with the gone
# share of the cooldown swept clockwise and the seconds left; grey and dim with one hero
# standing. Its first battle dims the screen but for a spotlight on it and one line (C-72 guide
# style) while the battle runs on, until the first press or guide_sec. Space presses it on desktop.
const BattleFlow = preload("res://src/ui/battle_flow.gd")
const Content = preload("res://src/battle/battle_content.gd")   # KES-C-116 field_stages
const BattleFx = preload("res://src/ui/battle_fx.gd")
const Shapes = preload("res://src/ui/shapes.gd")
const Ground = preload("res://src/battle/ground.gd")
const RallyInput = preload("res://src/battle/rally_input.gd")
const UiFont = preload("res://src/ui/ui_font.gd")
const Sfx = preload("res://src/ui/sfx.gd")
const HeroSprites = preload("res://src/ui/hero_sprites.gd")
const PixelArt = preload("res://src/ui/pixel_art.gd")
const MobSprites = preload("res://src/ui/mob_sprites.gd")
const PixelFx = preload("res://src/ui/pixel_fx.gd")
const Impact = preload("res://src/ui/impact.gd")
const BattleSimRef = preload("res://src/battle/battle_sim.gd")   # in_danger for any warning shape
const Upgrades = preload("res://src/battle/upgrades.gd")
const MobKits = preload("res://src/battle/mob_kits.gd")     # KES-C-131 piles, webs, shaman marks
const Elites = preload("res://src/battle/elites.gd")    # KES-C-130
const PixelTransition = preload("res://src/ui/pixel_transition.gd")

const LAYERS := ["ground", "decals", "rally_circle", "danger_fill", "units", "skills",
    "warn_outline", "numbers", "hud", "overlay"]

const C_GRASS := Color("3e7b3a")
const C_GRASS2 := Color("37703a")
const C_BAR := Color("10233a")
const C_PANEL := Color("13283f")
const C_BTN := Color("264764")
const C_BTN_EDGE := Color("6f9ac0")
const C_MINT := Color("62feda")
const C_DANGER := Color(0.95, 0.12, 0.1)
const C_FRIEND := Color("1d3f8f")
const C_RIVET := Color("4fb3ff")
const C_STAR := Color("ffd166")
const DECOR_STROKES := ["slash", "ray", "spark", "chain", "puff", "coin", "up_bounce", "up_pierce", "up_chain",
    "up_thorns", "up_spirit", "up_frost", "up_pulse", "shield"]
# KES-C-50: layers drawn with the screen shake (the field); hud and overlay never move.
const SHAKEN := ["ground", "decals", "rally_circle", "danger_fill", "units", "skills",
    "warn_outline", "numbers"]
const C_GO := Color("2f6a3f")        # primary / affordable button
const C_OFF := Color("2a3646")       # unaffordable button
const C_INK := Color("140c1c")       # kestrel32 darkest: pixel outlines and bars
const C_WOOD := Color("8c4a2c")
const C_BEVEL := Color("6b5a6e")
const HERO_COLORS := {"bruno": Color("2f6fe0"), "penny": Color("ef6e36"), "nick": Color("17a9b6"), "astra": Color("6d5cff")}
const HERO_LETTER := {"bruno": "B", "penny": "P", "nick": "N", "astra": "A"}

var flow
var fx
var font: Font
var sfx
var sprites
var voices: Array = []         # AudioStreamPlayer pool, round robin
var buses := {}                # KES-C-69: {sfx, music} bus names (Sfx.setup_buses)
var solo_voices := {}          # KES-C-65: cue -> its own player (sfx.json solo: one at a time, never stacked)
var music_player: AudioStreamPlayer   # the current track, fading in
var music_out: AudioStreamPlayer      # KES-C-49: the previous track, fading out
var music_wanted := false      # a track should be playing (sound on and a scene with music)
var music_scene := ""          # KES-C-49: scene of the current track: "stage", "boss", "home", ""
var music_fade := 1.0          # progress of the crossfade into the current track, 0..1
var music_out_gain := 0.0      # clip gain of the track fading out
var music_out_level := 0.0     # its linear level when it started fading out (a swap mid-fade)
var home_at_start := true      # KES-C-48: open on the home screen
# The headless Dummy driver never mixes, so started playbacks would leak at exit; there the
# voices only get their streams. Movie Maker (--write-movie) also runs on the Dummy driver but
# mixes every frame into the recording, so there the voices do play (KES-C-38).
var audible: bool = AudioServer.get_driver_name() != "Dummy" or Engine.get_write_movie_path() != ""
var manual := false            # headless tests call tick() themselves
var settings_path: String = BattleFlow.SETTINGS_PATH   # tests point this elsewhere before _ready
var save_dir: String = BattleFlow.SAVE_DIR             # K06a profile folder; "" keeps it in memory
var sprites_path: String = HeroSprites.CONFIG_PATH      # likewise
var pixel_art_path: String = PixelArt.CONFIG_PATH       # KES-C-37, likewise
var art                        # PixelArt
var mob_sprites                # MobSprites
var pfx                        # PixelFx
var impact                     # KES-C-50 Impact: hitstop, shake, flashes, particles
var impact_path: String = Impact.CONFIG_PATH
var hitstop_on := false        # set in _ready: on in the game, off for manual (headless) tests unless they ask
var held_frames := 0           # frames the hitstop held the battle (tests)
var sparks_drawn := 0          # KES-C-50 particles and rings drawn in the last frame (tests)
var sparks_dimmed := 0         # ... of which over a live enemy warning, dimmed
var decor_drawn := 0           # geometric decoration drawn in the last frame (low effects: 0)
var _shake := Vector2.ZERO     # field offset this frame
var last_events: Array = []    # sim events of the last tick() (evidence tools)
var _num := {}                 # KES-C-50 number style (impact.json numbers, parsed once)
var _busy_numbers := false     # more than numbers.busy on screen this frame
var font_grid := 0             # pixel font grid (ui.json font_pixel); text sizes snap to it
var fx_drawn := 0              # decorative pixel effects drawn in the last frame (tests)
var fx_dimmed := 0             # ... of which over a live enemy warning, dimmed
var warn_fronts := 0           # KES-C-65 countdown fronts drawn in the last frame (tests)
var mob_marks := {}            # KES-C-90 normal attack pieces drawn in the last frame: {charge, bolt, physical, magic} (tests)
var draw_count := 0
var stick_drawn := 0           # KES-C-64: frames the floating stick was drawn (tests)
var huddle_drawn := ""         # KES-C-103: state of the 集合 button drawn in the last frame ("" none, tests)
var huddle_guide_drawn := 0    # KES-C-103: frames the 集合 guide spotlight was drawn (tests)
var webs_drawn := 0            # KES-C-131: webbed heroes drawn (tests; counts up)
var mob_wards_drawn := 0       # KES-C-131: shield bubbles and rage marks on enemies drawn (tests; counts up)
var piles_drawn := 0           # KES-C-131: bone piles drawn (tests; counts up)
var pile_rings_drawn := 0      # KES-C-131: their countdown rings drawn (tests; counts up)
var layer_log: Array = []      # layers drawn in the last frame, in order
# KES-C-52 layout probe (tests): with ui_probe on, each frame records every text, icon and frame
# it draws as {"kind": "text"|"icon"|"frame", "rect", "inner" (frames: where text may go),
# "s" and "k" (text, its pixel size) / "name"}; icons record their opaque pixels. Off in the game.
var ui_probe := false
var ui_boxes: Array = []
var ui_overlay_from := 0       # index of the first box the overlay layer drew
var ui_popup_from := 0         # KES-C-79: ... the first box of an L3 popup over a page (settings, level, reset)
var ui_intro_from := 0         # KES-C-80: ... the first box of a first-time intro over the page
var _icon_used := {}           # icon id -> opaque Rect2i in source pixels (probe only)
var _cfg: Dictionary
var _still_ticks := 0
var _last_center := Vector2.INF
var _voice := 0
var _result_cued := 0          # flow.runs whose result cue has played
const TavernView = preload("res://src/ui/tavern_view.gd")
var _tavern_view = TavernView.new()   # K07 / K07b tavern drawer (formal and dev test pool)
const KitView = preload("res://src/ui/kit_view.gd")
const ShowcaseView = preload("res://src/ui/showcase_view.gd")
var show_view = ShowcaseView.new()    # KES-C-122: the hero arrival show (gift and tavern)
var _kit_view = KitView.new()         # KES-C-100 gear screens (paper doll, bag, market, chest)
var trans                      # KES-C-70 PixelTransition
var transitions_path: String = PixelTransition.CONFIG_PATH
var transitions_on := false    # set in _ready: on in the game, off for manual (headless) tests unless they ask
var trans_layer: Node2D        # draws the blocks over this node
var trans_held := 0            # ticks the transition held the battle (tests)
var _scene_seen := {}          # {scene, runs} last seen by _watch_scene

# KES-C-70: a child drawn after (over) the view; only the transition blocks.
class TransitionLayer extends Node2D:
    var view
    func _draw():
        if view != null:
            view._draw_transition(self)

# KES-C-116: tests that check 0.5.0's field through the view set this before _ready (the chapter's
# stages without their dungeon blocks, Content.field_stages).
var field_stages := false

# KES-C-107 hook: the flow this view drives (the dungeon experiment's view makes its own).
func _new_flow():
    return BattleFlow.new(Content.field_stages(Content.load_all()) if field_stages else {}, {}, settings_path, save_dir)

# KES-C-116: the layers a frame draws, in order (layer_log of a whole frame).
func layers() -> Array:
    return LAYERS

func _ready():
    flow = _new_flow()
    fx = BattleFx.new(flow.ui.fx, flow.sim.hz)
    sfx = Sfx.new({}, flow.sim.hz)
    sprites = HeroSprites.new(HeroSprites.load_config(sprites_path), flow.sim.hz)
    sprites.observe(flow.sim, [])
    art = PixelArt.new(PixelArt.load_config(pixel_art_path))
    mob_sprites = MobSprites.new(art, flow.sim.hz)
    mob_sprites.observe(flow.sim, [])
    pfx = PixelFx.new(art, flow.sim.hz)
    impact = Impact.new(Impact.load_config(impact_path), art.scale, flow.sim.hz)
    fx.heavy_tags = impact.cfg.heavy_tags
    fx.school_colors = flow.ui.get("school_colors", {})
    fx.kit_colors = flow.ui.get("kit_quality_colors", [])
    _num = _number_style()
    hitstop_on = bool(impact.cfg.hitstop.on) and not manual
    trans = PixelTransition.new(PixelTransition.load_config(transitions_path), art.scale)
    transitions_on = not manual
    trans_layer = TransitionLayer.new()
    trans_layer.view = self
    trans_layer.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
    add_child(trans_layer)
    texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
    buses = Sfx.setup_buses(sfx.cfg)     # KES-C-69: Sfx and Music buses with hard limiters
    for i in range(int(sfx.cfg.voices)):
        var v := AudioStreamPlayer.new()
        v.volume_db = float(sfx.cfg.volume_db)
        v.bus = buses.sfx
        add_child(v)
        voices.append(v)
    for id in sfx.cfg.get("solo", []):
        var v := AudioStreamPlayer.new()
        v.bus = buses.sfx
        add_child(v)
        solo_voices[id] = v
    music_player = AudioStreamPlayer.new()
    music_out = AudioStreamPlayer.new()
    for m in [music_player, music_out]:
        m.volume_db = float(sfx.cfg.get("music_volume_db", -14))
        m.bus = buses.music
        add_child(m)
    for scene in sfx.cfg.get("music", {}):
        sfx.music(scene)        # KES-C-49: load every track now, not at the moment the scene changes
    font_grid = int(flow.ui.get("font_pixel", 0))
    font = UiFont.make(flow.ui.font_names, flow.ui.font_file, str(flow.ui.get("font_fallback_file", "")), font_grid > 0)
    get_tree().quit_on_go_back = false
    if home_at_start:
        flow.open_home()
    _scene_seen = _scene_now()

# ---- time ----

func _physics_process(delta):
    if not manual:
        tick(delta)

func _process(_delta):
    _watch_scene()
    # KES-C-70: while the blocks cover the old screen its last frame stays (no redraw).
    if not trans.frozen():
        queue_redraw()
    trans_layer.queue_redraw()

func tick(delta: float):
    # KES-C-50: real-time clock for the shake; a hitstop holds the battle (not the finger).
    impact.update(delta, _feel_live())
    last_events = []
    # KES-C-70: the transition's own clock; the battle waits until the new screen shows.
    trans.update(delta)
    flow.key_dir(key_vector())   # KES-C-64: held keys steer again once a panel closes
    if trans.blocking() and flow.overlay == "":
        trans_held += 1
        return
    if hitstop_on and flow.overlay == "" and impact.take_hold(delta):
        held_frames += 1
        return
    var ev: Array = flow.advance(delta)
    last_events = ev
    pfx.consume(flow.sim, ev, fx.last_pos)
    impact.consume(flow.sim, ev, fx.last_pos, flow.low_fx)
    fx.consume(flow.sim, ev)
    sprites.observe(flow.sim, ev, delta)
    mob_sprites.observe(flow.sim, ev)
    _cue(ev, _show_cues(), delta)
    _watch_scene()
    var c: Vector2 = flow.sim.center
    if c.is_equal_approx(_last_center):
        _still_ticks += 1 if flow.overlay == "" else 0
    else:
        _still_ticks = 0
    _last_center = c

# ---- input ----

func _input(e):
    if e is InputEventScreenTouch:
        if e.pressed and not e.canceled:
            press(e.position, e.index)
        else:
            flow.release(e.index, e.canceled)
    elif e is InputEventScreenDrag:
        flow.move(e.index, e.position)
    elif e is InputEventMouseButton and e.pressed and e.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
        flow.tree_wheel(e.position, 1.0 if e.button_index == MOUSE_BUTTON_WHEEL_UP else -1.0)    # KES-C-102 desktop zoom
    elif e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT:
        if e.pressed:
            press(e.position, -1)
        else:
            flow.release(-1)
    elif e is InputEventMouseMotion:
        flow.move(-1, e.position)
    elif e is InputEventKey and not e.echo and _key_axis(e) != Vector2.ZERO:
        var k: int = e.physical_keycode if e.physical_keycode != KEY_NONE else e.keycode
        if e.pressed:
            _held_keys[k] = _key_axis(e)
        else:
            _held_keys.erase(k)
        flow.key_dir(key_vector())
    elif e is InputEventKey and e.pressed and not e.echo and e.keycode == KEY_ESCAPE:
        back()
    elif e is InputEventKey and e.pressed and not e.echo and (e.physical_keycode == KEY_SPACE or e.keycode == KEY_SPACE):
        huddle_key()

# KES-C-103: Space presses the 集合 button (as a tap on it) while it is on screen.
func huddle_key() -> String:
    if flow.huddle_model().is_empty():
        return "none"
    return press(flow.huddle_center(), -3)

# Device back (Esc on desktop); dropped while a transition covers the screen (KES-C-70).
func back() -> String:
    if trans.blocking():
        return "blocked"
    var what: String = flow.back()
    _watch_scene()
    return what

# KES-C-64: arrow keys and WASD (by physical key, so other keyboard layouts work too).
const KEY_AXES := {KEY_UP: Vector2.UP, KEY_W: Vector2.UP, KEY_DOWN: Vector2.DOWN, KEY_S: Vector2.DOWN,
    KEY_LEFT: Vector2.LEFT, KEY_A: Vector2.LEFT, KEY_RIGHT: Vector2.RIGHT, KEY_D: Vector2.RIGHT}
var _held_keys := {}              # held key (physical code) -> its direction

static func _key_axis(e: InputEventKey) -> Vector2:
    var k: int = e.physical_keycode if e.physical_keycode != KEY_NONE else e.keycode
    if KEY_AXES.has(k):
        return KEY_AXES[k]
    return KEY_AXES.get(e.keycode, Vector2.ZERO)

# Sum of the held directions (opposite keys cancel), x right and y down.
func key_vector() -> Vector2:
    var v := Vector2.ZERO
    for k in _held_keys:
        v += _held_keys[k]
    return v

func press(p: Vector2, id: int) -> String:
    if trans.blocking():
        return "blocked"
    var runs: int = flow.runs
    var what: String = flow.press(p, id)
    _watch_scene()
    if flow.runs != runs:
        fx.clear()
        pfx.clear()
        impact.clear()
        sfx.clear()
        _still_ticks = 0
    if what == "sfx" and not flow.sfx_on:
        for v in voices + solo_voices.values():
            v.stop()
    var ui: Array = []
    var action := ui_action(what)
    if action == "draw" and draw_is_rare(flow.tavern):
        action = "draw_rare"
    if action != "":
        sfx.enabled = flow.sfx_on
        var cue: String = sfx.ui_cue(action, flow.sim.tick_count)
        if cue != "":
            ui.append(cue)
    _cue([], ui)
    return what

# KES-C-38: the UI cue a handled press raises: "choice" for a wave choice card, "draw" for a
# tavern pull, "click" for any other button; presses on the field or on nothing are silent.
const SILENT_PRESSES := ["", "none", "rally", "blocked", "rejected", "empty", "locked", "huddle_wait"]

# A pull whose best card is in sfx.json rare_tiers (SSR, UR) gets the rare reveal sound.
func draw_is_rare(tavern) -> bool:
    if tavern == null or not (tavern.get("order") is Dictionary):
        return false
    var items: Array = tavern.order.get("items", [])
    return items.any(func(it): return str(it.get("tier", "")) in sfx.cfg.get("rare_tiers", []))

# KES-C-122: the playing show's moments as UI cues (showcase.json sounds: event -> sfx.json ui
# action; "burst_<tier>" before "burst").
func _show_cues() -> Array:
    var sh = flow.show if flow.showing() else (flow.tavern.show if flow.overlay == "tavern" and flow.tavern != null and flow.tavern.get("show") != null else null)
    if sh == null:
        return []
    var out: Array = []
    var snd: Dictionary = sh.cfg.get("sounds", {})
    sfx.enabled = flow.sfx_on
    for e in sh.drain_events():
        var act := str(snd.get(str(e.type) + "_" + str(e.tier), snd.get(str(e.type), "")))
        if act != "":
            var cue: String = sfx.ui_cue(act, flow.sim.tick_count)
            if cue != "" and not out.has(cue):
                out.append(cue)
    return out

static func ui_action(what: String) -> String:
    if what in SILENT_PRESSES:
        return ""
    if what.begins_with("choice:") or what.begins_with("pick:"):
        return "choice"
    if what in ["tavern:single", "tavern:multi"]:
        return "draw"
    return "click"

# ---- sound ----

func _cue(ev: Array, extra: Array = [], delta := 0.0):
    sfx.enabled = flow.sfx_on
    var ids: Array = sfx.cues(ev) + extra
    if flow.overlay == "result" and _result_cued != flow.runs:
        _result_cued = flow.runs
        var res: Dictionary = flow.result_model()
        var r: String = sfx.result_cue(str(res.outcome), flow.sim.tick_count)
        if r != "":
            ids.append(r)
        if int(res.get("gold", 0)) > 0:
            var g: String = sfx.ui_cue("gold", flow.sim.tick_count)
            if g != "":
                ids.append(g)
    _music(delta)
    for id in ids:
        var v: AudioStreamPlayer = solo_voices.get(id)
        if v == null:
            v = voices[_voice]
            _voice = (_voice + 1) % voices.size()
        v.stop()
        # KES-C-69: the cue's next variant and pitch step at the sfx volume, its clip gain (levelled WAVs: 0)
        # and its cue_gain_db (KES-C-65).
        var vo: Dictionary = sfx.voice(id)
        v.stream = vo.stream
        v.volume_db = vo.volume_db
        v.pitch_scale = vo.pitch
        if audible:
            v.play()

# KES-C-49: the stage track loops while a battle runs or is paused, the boss track once the
# boss is on the field, the home theme on the map and menus (sfx.music_scene); a change of
# scene crossfades over music_fade_sec, the result panel fades the track out under its jingle.
# Sound off (pause panel) stops both players at once. KES-C-120: a jungle or dungeon run plays
# its theme's own stage track (_music_theme); the 设置 volumes sit on the buses.
func _music(delta := 0.0):
    _bus_levels()
    var want: String = sfx.music_scene(flow.overlay, flow.sim.boss_fight(), _music_theme()) if flow.sfx_on else ""
    if want == "" or sfx.music(want) == null:
        want = ""
    if not flow.sfx_on:
        for m in [music_player, music_out]:
            m.stop()
            m.stream = null
        music_scene = ""
        music_fade = 1.0
    elif want != music_scene:
        var old := music_out
        old.stop()
        music_out = music_player     # keeps playing and fades out from where it is
        music_out_gain = sfx.music_gain_db(music_scene)
        music_out_level = music_fade
        music_player = old
        music_player.stream = sfx.music(want) if want != "" else null
        music_scene = want
        music_fade = 0.0
        if audible and music_player.stream != null:
            music_player.play()
    var fade := float(sfx.cfg.get("music_fade_sec", 0.0))
    music_fade = 1.0 if fade <= 0.0 else minf(1.0, music_fade + delta / fade)
    var base := float(sfx.cfg.get("music_volume_db", -14))
    music_player.volume_db = base + sfx.music_gain_db(music_scene) + linear_to_db(maxf(music_fade, 0.001))
    music_out.volume_db = base + music_out_gain + linear_to_db(maxf(music_out_level * (1.0 - music_fade), 0.001))
    if music_fade >= 1.0 and music_out.stream != null:
        music_out.stop()
        music_out.stream = null
    music_wanted = music_player.stream != null
    if audible and music_wanted and not music_player.playing:
        music_player.play()

# KES-C-120: the art theme whose own stage / boss track a battle plays ("" none; DungeonView: the run's theme).
func _music_theme() -> String:
    return ""

# KES-C-120: the 设置 music and sound volumes on the Music and Sfx buses, set when they change.
var bus_levels := []
func _bus_levels():
    var now := [flow.music_level, flow.sfx_level]
    if now != bus_levels:
        bus_levels = now
        Sfx.set_bus_levels(sfx.cfg, buses, flow.music_level, flow.sfx_level)

func _notification(what):
    if flow == null:
        return
    if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_PAUSED:
        _held_keys.clear()      # KES-C-64: key-up events are lost while away
        flow.focus_lost()
    elif what == NOTIFICATION_WM_GO_BACK_REQUEST:
        back()

# ---- screen transitions (KES-C-70) ----

func _scene_now() -> Dictionary:
    return {"scene": PixelTransition.scene_of(flow.overlay), "runs": flow.runs}

# Called after every press, tick and frame: a change of screen that has a transition starts it.
func _watch_scene() -> String:
    var now := _scene_now()
    var k := PixelTransition.pick(_scene_seen, now)
    _scene_seen = now
    if k != "" and transitions_on and trans.start(k, flow.low_fx):
        trans_layer.queue_redraw()
        return k
    return ""

func _draw_transition(ci: CanvasItem):
    for c in trans.cells(Vector2(720, 1280)):
        ci.draw_rect(c.rect, c.color)

# ---- drawing helpers ----

# KES-C-50: transforms keep the field's shake offset.
func _xf(c: Vector2, k: Vector2):
    draw_set_transform(c + _shake, 0, k)

func _xf0():
    draw_set_transform(_shake)

func scr(p: Vector2) -> Vector2:
    return Ground.to_screen(_cfg, p)

# KES-C-37: every text size goes through fs() onto the pixel font's grid.
func fs(size: int) -> int:
    return UiFont.px_size(size, font_grid)

func dstr(p: Vector2, s: String, align: int, width: float, size: int, col := Color.WHITE):
    draw_string(font, p.round(), s, align, width, fs(size), col)
    if ui_probe and s != "":
        _probe_text(p.round(), s, align, width, fs(size), font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs(size)))

# KES-C-57: BREAK_ADAPTIVE lets a run with no break opportunity that is wider than the line
# wrap at a character instead of running past the width. With the ICU break data in the export
# (project.godot include_text_server_data) Chinese breaks between characters anyway.
const BRK := TextServer.BREAK_MANDATORY | TextServer.BREAK_WORD_BOUND | TextServer.BREAK_ADAPTIVE

func dmstr(p: Vector2, s: String, align: int, width: float, size: int, max_lines := -1, col := Color.WHITE):
    draw_multiline_string(font, p.round(), s, align, width, fs(size), max_lines, col, BRK)
    if ui_probe and s != "":
        _probe_text(p.round(), s, align, width, fs(size), font.get_multiline_string_size(s, align, width, fs(size), max_lines, BRK))
        # KES-C-57: lines max_lines cut off, so a test can tell a clipped description.
        var all := font.get_multiline_string_size(s, align, width, fs(size), -1, BRK)
        if max_lines > 0 and roundi(all.y / font.get_height(fs(size))) > max_lines:
            ui_boxes.append({"kind": "cut", "s": s, "k": fs(size), "lines": roundi(all.y / font.get_height(fs(size))), "max": max_lines})

# Ink box of a draw_string at baseline p: aligned inside width; from the top of the tallest
# glyph to the bottom of a descender (the font's ascent and descent include line spacing).
func _probe_text(p: Vector2, s: String, align: int, width: float, k: int, sz: Vector2):
    var x := p.x
    if width > 0.0 and align == HORIZONTAL_ALIGNMENT_CENTER:
        x += (width - sz.x) * 0.5
    elif width > 0.0 and align == HORIZONTAL_ALIGNMENT_RIGHT:
        x += width - sz.x
    var ink := _ink(k)
    var lines := maxi(1, roundi(sz.y / font.get_height(k)))
    ui_boxes.append({"kind": "text", "s": s, "k": k, "rect": Rect2(x, p.y + ink.x, sz.x, -ink.x + ink.y + (lines - 1) * font.get_height(k))})

var _ink_cache := {}
func _ink(k: int) -> Vector2:
    if not _ink_cache.has(k):
        var ts := TextServerManager.get_primary_interface()
        var line := TextLine.new()
        line.add_string("升级经验Agjy", font, k)
        var top := 0.0
        var bot := 0.0
        for g in ts.shaped_text_get_glyphs(line.get_rid()):
            if g.font_rid == RID():
                continue
            var off: Vector2 = ts.font_get_glyph_offset(g.font_rid, Vector2i(k, 0), g.index)
            var gs: Vector2 = ts.font_get_glyph_size(g.font_rid, Vector2i(k, 0), g.index)
            top = minf(top, off.y)
            bot = maxf(bot, off.y + gs.y)
        _ink_cache[k] = Vector2(top, bot)
    return _ink_cache[k]

func _probe_frame(name: String, r: Rect2, inner: Rect2):
    if ui_probe:
        ui_boxes.append({"kind": "frame", "name": name, "rect": r, "inner": inner})

# KES-C-52: where text may go inside a nine-slice frame: its margins at the art scale (the
# rim and bevel), or 8 px without the art.
func frame_inner(name: String, r: Rect2) -> Rect2:
    var m: Array = art.cfg.nine.get(name, []) if art.has("ui." + name) else []
    if m.size() < 4:
        return r.grow(-8.0)
    var k := float(art.scale)
    return Rect2(r.position + Vector2(m[0], m[1]) * k, r.size - Vector2(float(m[0]) + float(m[2]), float(m[1]) + float(m[3])) * k)

# Inside of a box(): the dark outline and the widest inner ring (one art pixel each, two when
# highlighted).
func box_inner(r: Rect2) -> Rect2:
    return r.grow(-3.0 * float(art.scale))

# Width of a pixel icon on screen (the whole source square, transparent margin included).
func icon_width(name: String) -> float:
    var id := "ui." + name if art.has("ui." + name) else "icons." + name
    return float(art.size(id).x * art.scale) if art.has(id) else 0.0

func label(p: Vector2, s: String, size: int, col := Color.WHITE, width := -1.0,
        align := HORIZONTAL_ALIGNMENT_LEFT):
    dstr(p, s, align, width, size, col)

# Largest grid size up to fs(size) at which s fits in `width` (one grid step at a time).
func fit(s: String, size: int, width: float) -> int:
    var k := fs(size)
    while font_grid > 0 and k > font_grid and font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, k).x > width:
        k -= font_grid
    return k

func center_label(r: Rect2, s: String, size: int, col := Color.WHITE, dy := 0.0):
    var k := fit(s, size, r.size.x)
    dstr(Vector2(r.position.x, r.position.y + r.size.y * 0.5 + k * 0.36 + dy), s, HORIZONTAL_ALIGNMENT_CENTER, r.size.x, k, col)

# Button by kind (KES-C-79 colour group "button", ui.json colors): "primary" green (one per
# screen), "secondary" wood (at most two), "normal" blue-grey (返回, records, switches),
# "danger" red (always asks first), "off" grey (cannot be afforded or done now). The wood
# kinds are the nine-slice button tinted; the others a flat box. A Color is still taken for the
# older callers (C_GO primary, C_OFF off, anything else secondary). `ic` puts an icon left of
# the text (2x); `sub` adds a second line (sub_col) below it, both centred in the inner height.
# KES-C-52: the label fits inside the rim (frame_inner).
func button(r: Rect2, s: String, size := 30, kind = "secondary", sub := "", sub_col := Color("ffd166"), ic := ""):
    var k := _btn_kind(kind)
    var inner := _btn_bg(r, k)
    var wood: bool = k in ["primary", "secondary"] and art.has("ui.button")
    if sub == "":
        var parts: Array = ([{"icon": ic}] if ic != "" else []) + ([s] if s != "" else [])
        parts_row(Rect2(r.position.x, inner.position.y, r.size.x, inner.size.y), parts, size, Color.WHITE, wood, 2, inner.size.x)
        return
    var k1 := fit(s, size, inner.size.x)
    var k2 := fit(sub, size, inner.size.x)
    var gap := (inner.size.y - k1 - k2) / 3.0
    if wood:
        _outlined(Vector2(r.position.x, inner.position.y + gap + k1 * 0.86).round(), s, r.size.x, k1, Color.WHITE)
        _outlined(Vector2(r.position.x, inner.end.y - gap - k2 * 0.14).round(), sub, r.size.x, k2, sub_col)
        return
    center_label(Rect2(inner.position, Vector2(inner.size.x, inner.size.y * 0.5)), s, size)
    center_label(Rect2(inner.position + Vector2(0, inner.size.y * 0.5), Vector2(inner.size.x, inner.size.y * 0.5)), sub, size, sub_col)

static func _btn_kind(kind) -> String:
    if kind is String:
        return kind
    if kind == C_GO:
        return "primary"
    if kind == C_OFF:
        return "off"
    return "secondary"

# The button's background; returns where its content may go.
func _btn_bg(r: Rect2, k: String) -> Rect2:
    if k in ["primary", "secondary"]:
        var mod := Color.WHITE
        if k == "primary":
            mod = Color(0.6, 1.0, 0.5)
        var inner := frame_inner("button", r)
        _probe_frame("button", r, inner)
        _probe_kind(k)
        if art.nine(self, "button", r, mod):
            return inner
        draw_rect(r, ui_color("button", k))
        draw_rect(r, C_BTN_EDGE, false, 3)
        return inner
    var fill := ui_color("button", k)
    box(r, fill, fill.lightened(0.35), 3.0)
    _probe_kind(k)
    return box_inner(r)

# Probe (tests): the frame just recorded is a button of kind k (colour group "button").
func _probe_kind(k: String):
    if ui_probe and not ui_boxes.is_empty():
        ui_boxes[ui_boxes.size() - 1]["button"] = k

# KES-C-79 ui.json colors[group][key].
func ui_color(group: String, key: String) -> Color:
    return Color(str(flow.ui.get("colors", {}).get(group, {}).get(key, "ffffff")))

# A row of text and icons ({"icon": name}) centred in r at one size (shrunk a grid step at a time
# until it fits max_w), icons at icon_k x their 24 px source and 8 px apart from the text.
# Wood buttons get the dark text outline. Returns the row's width.
const PART_GAP := 8.0
func parts_row(r: Rect2, parts: Array, size: int, col: Color, outlined := false, icon_k := 2, max_w := -1.0, gap := PART_GAP) -> float:
    var room := r.size.x if max_w < 0.0 else max_w
    var k := fs(size)
    var w := _parts_width(parts, k, icon_k, gap)
    while font_grid > 0 and k > font_grid * 2 and w > room:
        k -= font_grid
        w = _parts_width(parts, k, icon_k, gap)
    var x := r.position.x + maxf(0.0, (r.size.x - w) * 0.5)
    var cy := r.position.y + r.size.y * 0.5
    for p in parts:
        if p is Dictionary:
            var iw := 24.0 * icon_k
            icon(str(p.icon), Vector2(x + iw * 0.5, cy), p.get("mod", Color.WHITE), icon_k)
            x += iw + gap
        else:
            var tw := font.get_string_size(str(p), HORIZONTAL_ALIGNMENT_LEFT, -1, k).x
            var base := Vector2(x, cy + k * 0.36).round()
            if outlined:
                draw_string_outline(font, base, str(p), HORIZONTAL_ALIGNMENT_LEFT, -1, k, maxi(4, k / 6), C_INK)
            dstr(base, str(p), HORIZONTAL_ALIGNMENT_LEFT, -1, k, col)
            x += tw + gap
    return w

func _parts_width(parts: Array, k: int, icon_k: int, gap := PART_GAP) -> float:
    var w := 0.0
    for p in parts:
        w += (24.0 * icon_k if p is Dictionary else font.get_string_size(str(p), HORIZONTAL_ALIGNMENT_LEFT, -1, k).x) + gap
    return maxf(0.0, w - gap)

# "1,240": thousands with commas (resources); from 100,000 on in 万 ("123万") so a chip
# keeps its width.
static func num(n: int) -> String:
    if absi(n) >= 100000:
        return ("-" if n < 0 else "") + "%d万" % (absi(n) / 10000)
    var s := str(absi(n))
    var out := ""
    while s.length() > 3:
        out = "," + s.right(3) + out
        s = s.left(s.length() - 3)
    return ("-" if n < 0 else "") + s + out

# KES-C-79 resource chip: icon (1x, inline with the number) and number in a small dark box.
func chip(r: Rect2, ic: String, s: String, col := Color("ffd166")):
    box(r, Color("1c3652"))
    parts_row(box_inner(r), [{"icon": ic}, s], 24, col, false, 1)

# Red dot (colour group "remind"): something can be done there now.
func red_dot(c: Vector2):
    draw_circle(c, 11, C_INK)
    draw_circle(c, 8, ui_color("remind", "dot"))

# KES-C-79 page header (L1 / L2): 返回 on the left, icon and page name in the middle, the
# resources the page spends on the right ([[icon, text], ...], right to left from side or the
# edge), and an optional small button (side, its kind) at the right end.
func page_header(title: String, ic: String, chips: Array = [], side := "", side_kind := "normal"):
    var bar: Rect2 = flow.layout("page_bar")
    _bar_band(bar, false)
    var back: Rect2 = flow.layout("page_back")
    button(back, flow.text("back"), 24, "normal", "", Color.WHITE, "icon_back")
    var C: Dictionary = flow.ui.layout.page_chip
    var x := bar.end.x - 16.0
    if side != "":
        var sr: Rect2 = flow.layout("page_side")
        button(sr, side, 24, side_kind)
        x = sr.position.x - float(C.gap)
    for i in range(chips.size() - 1, -1, -1):
        var cr := Rect2(x - float(C.w), float(C.y), float(C.w), float(C.h))
        chip(cr, str(chips[i][0]), str(chips[i][1]))
        x = cr.position.x - float(C.gap)
    # The title centred in page_title, kept between 返回 and the chips when they reach into it.
    var tr: Rect2 = flow.layout("page_title")
    var left := maxf(tr.position.x, back.end.x + 8.0)
    var right := minf(tr.end.x, x - 2.0)
    if right - left < tr.size.x:
        tr = Rect2(left, tr.position.y, maxf(0.0, right - left), tr.size.y)
    parts_row(tr, [{"icon": ic}, title], 36, Color("ffc865"), true, 2)

# Stars as a row of n icons (1x), the first `lit` bright, centred on c.
func star_icons(c: Vector2, lit: int, n: int, k := 1, pitch := 22.0):
    var x0 := c.x - pitch * (n - 1) * 0.5
    for i in range(n):
        var at := Vector2(x0 + i * pitch, c.y)
        if not icon("icon_star", at, Color.WHITE if i < lit else Color(0.25, 0.25, 0.32), k):
            draw_colored_polygon(Shapes.star(at, 9.0 * k), C_STAR if i < lit else Color("243a52"))

# Centred button text with a dark outline so it reads on the wood.
func _outlined(p: Vector2, s: String, width: float, k: int, col: Color):
    draw_string_outline(font, p, s, HORIZONTAL_ALIGNMENT_CENTER, width, k, maxi(4, k / 6), C_INK)
    dstr(p, s, HORIZONTAL_ALIGNMENT_CENTER, width, k, col)

# Big framed panel: the wood nine-slice over a dark fill, or the K03b flat panel.
func panel(r: Rect2):
    _probe_frame("panel", r, frame_inner("panel", r))
    if not art.nine(self, "panel", r):
        draw_rect(r, C_PANEL)
        draw_rect(r, C_BTN_EDGE, false, 3)

# Small cell on the art pixel grid: fill, a one-art-pixel dark outline and a lighter inner
# ring; a highlight colour (selected, equipped, lit) replaces the inner ring and thickens it.
func box(r: Rect2, fill: Color, edge := C_BTN_EDGE, width := 3.0):
    var k := float(art.scale)
    var q := Rect2((r.position / k).round() * k, (r.size / k).round() * k)
    _probe_frame("box", q, box_inner(q))
    draw_rect(q, fill)
    draw_rect(q.grow(-k * 0.5), C_INK, false, k)
    var ring := C_BEVEL if edge == C_BTN_EDGE else edge
    var w := k if edge == C_BTN_EDGE or width <= 3.0 else k * 2.0
    draw_rect(q.grow(-k - w * 0.5), ring, false, w)

# Card frame (blue nine-slice) with an optional highlight inside the frame.
func card(r: Rect2, edge := Color(0, 0, 0, 0), width := 3.0):
    if not art.nine(self, "card", r):
        draw_rect(r, C_BTN)
        draw_rect(r, edge if edge.a > 0 else C_BTN_EDGE, false, width)
        return
    if edge.a > 0:
        var k := float(art.scale)
        draw_rect(r.grow(-k * 4), edge, false, maxf(k, width))

# Full-screen menus (map, prepare, growth, workshop, talents, tavern): the fortress background
# darkened, or the flat K03b colour.
func screen_bg(fallback: Color = C_PANEL):
    var id: String = str(art.cfg.menu_bg)
    if art.draw(self, id, Vector2.ZERO):
        draw_rect(Rect2(0, 0, 720, 1280), Color(C_INK, float(art.cfg.menu_dim)))
    else:
        draw_rect(Rect2(0, 0, 720, 1280), fallback)

# Pixel icon (ui.<name>, else KES-C-79 icons.<name>) centred on c at the art scale, or at k x
# its 24 px source (1x inline, 2x buttons and resources, 3x tabs); false when missing.
func icon(name: String, c: Vector2, mod := Color.WHITE, k := -1) -> bool:
    var id := "ui." + name if art.has("ui." + name) else "icons." + name
    var ok: bool = art.draw_center(self, id, c, 0, k, mod)
    if ok and ui_probe:
        if not _icon_used.has(id):
            var tex = art.items[id].tex
            var img: Image = tex.get_image() if tex is Texture2D else null
            _icon_used[id] = img.get_used_rect() if img != null else Rect2i(Vector2i.ZERO, art.size(id))
        var ks := float(art.scale if k < 1 else k)
        var u: Rect2i = _icon_used[id]
        var o: Vector2 = (c - Vector2(art.size(id)) * ks * 0.5).round()
        ui_boxes.append({"kind": "icon", "name": name, "rect": Rect2(o + Vector2(u.position) * ks, Vector2(u.size) * ks)})
    return ok

# KES-C-37 hero portrait: the hero's south-facing idle frame at scale k (the art scale unless
# a big card asks for a multiple of it), centred on c; false when the set is missing.
func portrait(c: Vector2, id: String, k := 0) -> bool:
    if not sprites.has(id):
        return false
    var at = sprites.atlas(id)
    var region := Rect2(at.frame_rect("idle", "S", 0))
    var s := float(k if k > 0 else art.scale)
    draw_texture_rect_region(sprites.sets[id].tex.idle, Rect2((c - region.size * s * 0.5).round(), region.size * s), region)
    return true

func shadow(f: Vector2, r: float, col := Color(0, 0, 0, 0.3)):
    _xf(f, Vector2(1, 0.5))
    draw_circle(Vector2.ZERO, r, col)
    _xf0()

func closed(poly: PackedVector2Array) -> PackedVector2Array:
    var out := poly.duplicate()
    if poly.size() > 0:
        out.append(poly[0])
    return out

func warn_poly(w: Dictionary) -> PackedVector2Array:
    if w.shape == "field":
        return Shapes.field(_cfg, flow.sim.size)
    if w.shape == "line":
        return Shapes.lane(_cfg, w.from, w.to, w.half_width)
    return Shapes.ellipse(_cfg, w.center, w.radius)

# Share of the tell gone by, counting the tick on screen: a sim step resolves the attack the
# moment tick_count reaches end_tick, so the last frame before the hit (end_tick - 1) shows 1.0
# and the next frame is the hit (KES-C-65: the countdown ends when the damage lands).
func warn_progress(w: Dictionary) -> float:
    var start := float(w.get("start_tick", int(w.end_tick) - flow.sim.ticks(flow.sim.bcfg.spawn_safe_sec)))
    return clampf((flow.sim.tick_count + 1 - start) / maxf(1.0, float(w.end_tick) - start), 0.0, 1.0)

# KES-C-65 countdown fill of a warning at progress t: grows from the middle (circle, whole
# field) or from the attacker's end (line) and covers the area exactly when the hit lands.
func warn_fill(w: Dictionary, poly: PackedVector2Array, t: float) -> PackedVector2Array:
    if w.shape == "line":
        return Shapes.lane(_cfg, w.from, w.from + (w.to - w.from) * t, w.half_width)
    return Shapes.scaled(poly, t)

# Its leading edge: the rim of the fill (circle, field) or the far end of the lane (line).
func warn_front(w: Dictionary, fill: PackedVector2Array) -> PackedVector2Array:
    if w.shape == "line":
        return PackedVector2Array([fill[1], fill[2]])
    return closed(fill)

# Screen polygons a warning leaves unhurt: KES-C-31 safe circles and (KES-C-67) the shelter
# behind each rock it keeps, cut to the field.
func holes(w: Dictionary) -> Array:
    var out: Array = []
    for z in w.get("safe", []):
        out.append(Shapes.ellipse(_cfg, z.center, z.radius, 48))
    if w.has("covers"):
        var field := Shapes.field(_cfg, flow.sim.size)
        for c in w.covers:
            var cut := Geometry2D.intersect_polygons(Shapes.shelter(_cfg, w.cover_from, c), field)
            if not cut.is_empty():
                out.append(cut[0])
    return out

# ---- frame ----

func _draw():
    if flow == null:
        return
    _cfg = flow.sim.cfg
    draw_count += 1
    layer_log.clear()
    ui_boxes.clear()
    decor_drawn = 0
    var shake: Vector2 = impact.shake(flow.low_fx) if _feel_live() else Vector2.ZERO
    for l in LAYERS:
        layer_log.append(l)
        if l == "overlay":
            ui_overlay_from = ui_boxes.size()
        _shake = shake if SHAKEN.has(l) else Vector2.ZERO
        draw_set_transform(_shake)
        call("_layer_" + l)
    _shake = Vector2.ZERO
    draw_set_transform(Vector2.ZERO)

func _layer_ground():
    var field: Rect2 = flow.layout("field")
    # KES-C-37: the stage's pixel background covers the whole view at the art scale
    # (240x427 x3); the bars draw over its top and bottom.
    if _shake != Vector2.ZERO:
        # KES-C-50: the edge the shaken background leaves open is the darkest palette colour.
        # Only the strips the offset opens (a full-screen fill costs fill rate on every frame).
        var o := -_shake
        if _shake.x > 0:
            draw_rect(Rect2(o, Vector2(_shake.x, 1280)), C_INK)
        elif _shake.x < 0:
            draw_rect(Rect2(o + Vector2(720 + _shake.x, 0), Vector2(-_shake.x, 1280)), C_INK)
        if _shake.y > 0:
            draw_rect(Rect2(o, Vector2(720, _shake.y)), C_INK)
        elif _shake.y < 0:
            draw_rect(Rect2(o + Vector2(0, 1280 + _shake.y), Vector2(720, -_shake.y)), C_INK)
    # KES-C-89: the art keeps its place on the map (layout stage_bg_y: the map top moved down
    # with the taller HUD band); its bottom now shows where the bottom bar was.
    if art.draw(self, art.stage_bg(str(flow.sim.stage.id)), Vector2(0, float(flow.ui.layout.get("stage_bg_y", 0)))):
        return
    draw_rect(field, C_GRASS)
    var tile := 90.0
    for row in range(int(flow.sim.size.y / tile) + 1):
        for col in range(int(flow.sim.size.x / tile)):
            if (row + col) % 2 == 0:
                continue
            var a := scr(Vector2(col * tile, row * tile))
            var b := scr(Vector2((col + 1) * tile, minf((row + 1) * tile, flow.sim.size.y)))
            draw_rect(Rect2(a, b - a), C_GRASS2)

func _layer_decals():
    # Fortress wall and gate along the far edge, pines on both sides, the 1-1 barrel spot.
    # KES-C-37: the pixel backgrounds already paint the camp, the shield wall and the gate.
    if art.stage_bg(str(flow.sim.stage.id)) == "":
        _placeholder_decals()
    _draw_rivet_zones()
    _draw_boss_move()
    _draw_cover_hints()
    _upgrade_ground()

func _placeholder_decals():
    var top: float = scr(Vector2.ZERO).y
    draw_rect(Rect2(0, top, 720, 64), Color("8d8477"))
    for i in range(12):
        draw_rect(Rect2(8 + i * 60, top - 2, 34, 16), Color("a59c8f"))
    draw_rect(Rect2(0, top + 56, 720, 8), Color("6d665c"))
    draw_rect(Rect2(318, top + 6, 84, 58), Color("4a2f1f"))
    for i in range(4):
        draw_line(Vector2(328 + i * 21, top + 8), Vector2(328 + i * 21, top + 62), Color("2a1b12"), 3)
    for x in [240.0, 470.0]:
        draw_rect(Rect2(x, top + 6, 26, 40), Color("2a4fa8"))
        draw_colored_polygon(PackedVector2Array([Vector2(x + 4, top + 16), Vector2(x + 22, top + 16), Vector2(x + 13, top + 30)]),
            Color("f2c84b"))
    for i in range(7):
        for side in [0, 1]:
            var x: float = 22.0 if side == 0 else 698.0
            var y: float = 290 + i * 120 + side * 60
            draw_colored_polygon(PackedVector2Array([Vector2(x, y - 46), Vector2(x - 22, y + 8), Vector2(x + 22, y + 8)]),
                Color("1f4d2b"))

func _layer_rally_circle():
    var sim = flow.sim
    var c := scr(sim.center)
    var dim: float = float(flow.ui.fx.circle_dim_alpha) if _still_ticks >= sim.ticks(flow.ui.fx.circle_dim_after_sec) else 1.0
    var r: float = sim.cfg.radius
    _xf(c, Vector2(1, sim.cfg.y_scale))
    draw_circle(Vector2.ZERO, r, Color(0.1, 1, 0.78, 0.15 * dim))
    draw_arc(Vector2.ZERO, r, 0, TAU, 96, Color(C_MINT, dim), 3, true)
    for k in range(4):
        var d := Vector2.RIGHT.rotated(k * PI * 0.5)
        draw_line(d * (r - 12), d * (r + 12), Color(C_MINT, dim), 4)
    _xf0()
    if flow.input.pointer != RallyInput.NONE and flow.input.control == RallyInput.FINGER:   # KES-C-64: the stick has no goal mark
        if sim.goal.distance_to(sim.center) > sim.cfg.goal_line_min:
            draw_dashed_line(c, scr(sim.goal), Color(C_MINT, 0.9), 3, 10)
        draw_circle(scr(sim.goal), 9, Color.WHITE, false, 2)
    draw_circle(c, 8, Color.WHITE)

# KES-C-65: a light red wash over the area (no hatching: the units in it stay plain to see)
# and the countdown fill growing to the rim; both under the units.
func _layer_danger_fill():
    _draw_elite_ground()        # KES-C-130: fire trails and guardian lines under the units
    var wc: Dictionary = flow.ui.warn
    for w in flow.sim.warnings():
        if w.shape == "spawn":
            continue
        var poly := warn_poly(w)
        draw_colored_polygon(poly, Color(C_DANGER, float(wc.area_alpha)))
        var t := warn_progress(w)
        if t > 0.02:
            draw_colored_polygon(warn_fill(w, poly, t), Color(C_DANGER, float(wc.fill_alpha)))
        for hole in holes(w):
            # KES-C-31 barrage: the safe circles (KES-C-67: the shelters behind rocks) are
            # plain ground with a mint wash.
            # KES-C-37: plain ground is the background texture itself, re-drawn inside the hole.
            _ground_patch(hole)
            draw_colored_polygon(hole, Color(C_MINT, 0.22))

# Ground under a polygon: the stage background (same pixels, same place) or the K03b grass.
func _ground_patch(poly: PackedVector2Array):
    var id: String = art.stage_bg(str(flow.sim.stage.id))
    if id == "":
        draw_colored_polygon(poly, C_GRASS)
        return
    var full: Vector2 = Vector2(art.size(id)) * art.scale
    var uv := PackedVector2Array()
    for q in poly:
        uv.append(q / full)
    draw_colored_polygon(poly, Color.WHITE, uv, art.items[id].tex)

func _layer_units():
    var sim = flow.sim
    var list: Array = []
    for b in sim.barrels:
        if not b.done:
            list.append([b.p.y, "barrel", b])
    for h in sim.heroes:
        list.append([h.p.y, "hero", h])
    for m in sim.mobs:
        if on_view(m.p):
            list.append([m.p.y, "mob", m])
    for p in sim.pending:
        list.append([p.enemy.p.y, "ghost", p.enemy])
    for c in sim.covers:
        if c.state == "up":
            list.append([c.p.y, "cover", c])
    for pl in sim.piles:
        if on_view(pl.p):
            list.append([pl.p.y, "pile", pl])
    if not sim.boss_death.is_empty():
        list.append([sim.boss_death.p.y, "corpse", sim.boss_death])
    _unit_extras(list)
    list.sort_custom(func(a, b): return a[0] < b[0])
    for it in list:
        match it[1]:
            "corpse": _draw_boss_death(it[2])
            "barrel": _draw_barrel(it[2])
            "cover": _draw_cover(it[2])
            "pile": _draw_pile(it[2])
            "hero": _draw_hero(it[2])
            "mob": _draw_mob(it[2], 1.0)
            "ghost": _draw_mob(it[2], 0.5 if mob_sprites.has(str(it[2].unit)) else 0.35)
            _: _draw_extra(it)

# KES-C-111 hooks: more [foot y, kind, data] entries sorted in with the units (the dungeon's
# standing scenery) and how to draw them. None by default.
func _unit_extras(_list: Array):
    pass

# KES-C-131: a skeleton's bone pile: its down row played out and held (a geometric heap without the
# sprite set); its countdown ring is drawn later, over the ambience (_pile_rings).
func _draw_pile(pl: Dictionary):
    var sim = flow.sim
    var f := scr(pl.p)
    piles_drawn += 1
    shadow(f, 20)
    if mob_sprites.has(str(pl.unit)):
        var d: Dictionary = mob_sprites.pile_info(pl, sim.tick_count, f)
        draw_texture_rect_region(d.texture, d.rect, d.region, Color(1, 1, 1, 1))
    else:
        for q in [Vector2(-12, -4), Vector2(8, -6), Vector2(-2, -12), Vector2(12, 2), Vector2(-8, 4)]:
            draw_line(f + q, f + q + Vector2(10, -3), Color("e8e2cf"), 4)

# KES-C-131: each pile's ring over the ambience and the fog (drawn with the warning outlines, so a
# dark dungeon corner never hides how soon it stands up).
func _pile_rings():
    var sim = flow.sim
    for pl in sim.piles:
        if not on_view(pl.p):
            continue
        var k := MobKits.pile_progress(sim, pl)
        pile_rings_drawn += 1
        _xf(scr(pl.p), Vector2(1, sim.cfg.y_scale))
        draw_arc(Vector2.ZERO, 30, 0, TAU, 40, Color(C_INK, 0.7), 8)
        draw_arc(Vector2.ZERO, 30, -PI * 0.5, -PI * 0.5 + TAU * k, 40, Color("f2ece4"), 5)
        _xf0()

func _draw_extra(_it: Array):
    pass

# KES-C-107 hook: whether a ground point is worth drawing (the dungeon culls off-screen enemies).
func on_view(_p: Vector2) -> bool:
    return true

func _draw_barrel(b: Dictionary):
    var f := scr(b.p)
    shadow(f, 18)
    var lit: bool = b.lit and int(flow.sim.tick_count / 4.0) % 2 == 0
    # KES-C-37: the powder keg sprite; lit, it blinks orange and the fuse sparks.
    if art.has("proj.keg"):
        var k: int = art.scale
        art.draw(self, "proj.keg", f - Vector2(art.size("proj.keg").x * k * 0.5, art.size("proj.keg").y * k - 3),
            0, -1, false, Color(1.6, 0.9, 0.5) if lit else Color.WHITE)
        if b.lit and art.has("fx.fuse_spark"):
            art.draw_fx(self, "fx.fuse_spark", f + Vector2(0, -art.size("proj.keg").y * k + 6),
                art.frame_at("fx.fuse_spark", flow.sim.tick_count / float(flow.sim.hz)))
        return
    var body := Color("e0802a") if lit else Color("8b5a2b")
    draw_rect(Rect2(f + Vector2(-15, -38), Vector2(30, 36)), body)
    draw_rect(Rect2(f + Vector2(-15, -30), Vector2(30, 4)), Color("3b2414"))
    draw_rect(Rect2(f + Vector2(-15, -14), Vector2(30, 4)), Color("3b2414"))
    draw_colored_polygon(Shapes.regular(f + Vector2(0, -20), 7, 4, PI * 0.25), Color("e23b2e"))

# KES-C-67: a rock about to rise: a gold ring on the spot that fills up through the hint and
# a chevron bobbing over it (drawn in low effects mode too: it is a warning).
func _draw_cover_hints():
    var sim = flow.sim
    var col := Color(str(flow.ui.boss.cover_hint_color))
    for c in sim.covers:
        if c.state != "hint":
            continue
        var k := clampf(float(sim.tick_count - int(c.start_tick)) / maxf(1.0, float(int(c.up_tick) - int(c.start_tick))), 0.0, 1.0)
        var f := scr(c.p)
        var ring := Shapes.ellipse(_cfg, c.p, float(c.radius), 40)
        draw_colored_polygon(Shapes.scaled(ring, k), Color(col, 0.3))
        draw_polyline(closed(ring), Color(C_INK, 0.6), 7, true)
        draw_polyline(closed(ring), col, 3, true)
        var top := f + Vector2(0, -float(c.radius) * sim.cfg.y_scale - 26 - 8 * sin(sim.tick_count * 0.25))
        var arrow := PackedVector2Array([top + Vector2(-15, -12), top + Vector2(15, -12), top + Vector2(0, 6)])
        draw_colored_polygon(arrow, C_INK)
        draw_colored_polygon(Shapes.scaled(arrow, 0.62), col)

# KES-C-67: a rock (program-drawn boulder on the art grid): shadow, dark outline, grey body
# with a lit facet and a crack, rising out of the ground (from 30% height) for cover_rise_sec.
func _draw_cover(c: Dictionary):
    var sim = flow.sim
    var f := scr(c.p)
    var r := float(c.radius)
    var h := r * 1.3
    var rise := lerpf(0.3, 1.0, clampf(float(sim.tick_count - int(c.up_tick)) / maxf(1.0, sim.ticks(float(flow.ui.boss.cover_rise_sec))), 0.0, 1.0))
    shadow(f, r * 0.95, Color(0, 0, 0, 0.35))
    var g := float(art.scale)
    var shape := func(pts: Array) -> PackedVector2Array:
        var out := PackedVector2Array()
        for q in pts:
            out.append((f + Vector2(q.x * r, q.y * h * rise)).snapped(Vector2(g, g)))
        return out
    var body: PackedVector2Array = shape.call([Vector2(-0.95, 0.12), Vector2(-0.9, -0.5), Vector2(-0.5, -0.92), Vector2(0.05, -1.0),
        Vector2(0.62, -0.82), Vector2(0.95, -0.38), Vector2(0.92, 0.1), Vector2(0.4, 0.26), Vector2(-0.5, 0.24)])
    var lit: PackedVector2Array = shape.call([Vector2(-0.82, -0.48), Vector2(-0.46, -0.86), Vector2(0.04, -0.93), Vector2(0.4, -0.72),
        Vector2(0.05, -0.5), Vector2(-0.45, -0.32)])
    var dark: PackedVector2Array = shape.call([Vector2(0.4, -0.72), Vector2(0.88, -0.36), Vector2(0.86, 0.08), Vector2(0.38, 0.2),
        Vector2(0.3, -0.25)])
    draw_polyline(closed(body), C_INK, 6)
    draw_colored_polygon(body, Color(str(flow.ui.boss.cover_color)))
    draw_colored_polygon(dark, Color(str(flow.ui.boss.cover_dark)))
    draw_colored_polygon(lit, Color(str(flow.ui.boss.cover_lit)))
    draw_polyline(shape.call([Vector2(-0.2, -0.62), Vector2(-0.05, -0.38), Vector2(-0.18, -0.12)]), C_INK, 3)

# KES-C-51: where the boss is about to walk (under the red warnings, never red): a dashed
# route with chevrons to a ring at the spot; through the hint the ring fills up, then it
# stays while the boss walks there.
func _draw_boss_move():
    var sim = flow.sim
    var m = sim.find_mob(sim.boss_id)
    if m == null or m.get("move") == null:
        return
    var mv: Dictionary = m.move
    var col := Color(str(flow.ui.boss.move_color))
    var a := scr(m.p)
    var b := scr(mv.to)
    var k := clampf(float(sim.tick_count - int(mv.start_tick)) / maxf(1.0, float(int(mv.go_tick) - int(mv.start_tick))), 0.0, 1.0)
    if a.distance_to(b) > 8.0:
        draw_line(a, b, Color(C_INK, 0.55), 7)
        draw_dashed_line(a, b, col, 3, 14)
        var dir := (b - a).normalized()
        var step := 46.0
        var d := fmod(float(sim.tick_count) * 1.5, step)
        while d < a.distance_to(b) - 24.0:
            var q := a + dir * d
            draw_polyline(PackedVector2Array([q - dir.rotated(0.6) * 12, q, q - dir.rotated(-0.6) * 12]), col, 4)
            d += step
    var ring := Shapes.ellipse(_cfg, mv.to, 60, 40)
    draw_colored_polygon(ring, Color(col, 0.12 + 0.1 * k))
    draw_polyline(closed(ring), Color(C_INK, 0.6), 7, true)
    draw_polyline(closed(ring), col, 3, true)
    if k < 1.0:
        _xf(b, Vector2(1, sim.cfg.y_scale))
        draw_arc(Vector2.ZERO, 44, -PI * 0.5, -PI * 0.5 + TAU * k, 40, col, 6)
        _xf0()

# K05b rivet trial: each unbroken rivet's zone (rivet_radius on the ground) under the units.
func _draw_rivet_zones():
    for m in flow.sim.mobs:
        if m.trial == null or m.trial.fail != null:
            continue
        for r in m.trial.rivets:
            if r.broken:
                continue
            var c := scr(r.p)
            _xf(c, Vector2(1, flow.sim.cfg.y_scale))
            draw_circle(Vector2.ZERO, m.trial.radius, Color(C_RIVET, 0.18))
            draw_arc(Vector2.ZERO, m.trial.radius, 0, TAU, 48, Color(C_RIVET, 0.9), 3, true)
            _xf0()

# Rivet bodies with the hold progress ring, drawn over the units.
func _draw_rivets():
    for m in flow.sim.mobs:
        if m.trial == null or m.trial.fail != null:
            continue
        for r in m.trial.rivets:
            if r.broken:
                continue
            var b := scr(r.p) + Vector2(0, -22)
            if not art.draw_center(self, "proj.rivet", b):
                draw_colored_polygon(Shapes.regular(b, 18, 4, 0), Color("1b3d66"))
                draw_colored_polygon(Shapes.regular(b, 14, 4, 0), C_RIVET)
                draw_circle(b, 5, Color("e8f6ff"))
            var k := clampf(float(r.hold) / maxf(1.0, m.trial.hold), 0.0, 1.0)
            var rr: float = 25.0 if not art.has("proj.rivet") else art.size("proj.rivet").x * art.scale * 0.5 + 6
            draw_arc(b, rr, -PI * 0.5, -PI * 0.5 + TAU, 32, Color(0, 0, 0, 0.45), 4)
            if k > 0.0:
                draw_arc(b, rr, -PI * 0.5, -PI * 0.5 + TAU * k, 32, Color("e8f6ff"), 4)

func _draw_hero(h: Dictionary):
    var sim = flow.sim
    var id: String = h.stats.id
    var f := scr(h.p)
    _draw_elite_chill(h)        # KES-C-130
    var sprite: bool = sprites.has(id)
    var down: bool = h.get("down", false)
    if down:
        _revive_ring(h)
    if not (sprite and sprites.baked_shadow(id)):
        shadow(f, 20)
    if not down and (flow.input.pointer != RallyInput.NONE or (sprite and h.returning)):
        _xf(f, Vector2(1, 0.5))
        draw_arc(Vector2.ZERO, 22, 0, TAU, 32, Color("ffc768") if sprite and h.returning else Color(1, 1, 1, 0.85), 2)
        _xf0()
    # KES-C-65: the hero that was hit flashes white then red and jolts sideways (impact.gd).
    var now: int = fx_now()
    var hit_mod: Color = impact.hero_mod(id, now) if not down else Color.WHITE
    var jolt: Vector2 = impact.hero_jolt(id, now, flow.low_fx) if not down else Vector2.ZERO
    if sprite:
        var d: Dictionary = sprites.draw_info(sim, h, f)
        var rect: Rect2 = d.rect
        rect.position += jolt
        draw_texture_rect_region(d.texture, rect, d.region, hit_mod)
        if not down:
            _web(h, f)
            _hero_bar(h, f.x, minf(d.rect.position.y, d.rect.end.y) + 3 * art.scale)
        return
    if down:
        # Placeholder: the hero lies flat, greyed.
        _xf(f + Vector2(0, -8), Vector2(1.4, 0.45))
        draw_circle(Vector2.ZERO, 21, Color(HERO_COLORS.get(id, Color.WHITE), 0.45))
        _xf0()
        return
    _hero_bar(h, f.x, f.y - 48)
    var b := f + Vector2(0, -24) + jolt
    draw_circle(b, 24, Color("ffc768") if h.returning else Color("d8eeff"))
    draw_circle(b, 21, Color(C_FRIEND * hit_mod, 1.0))
    var col: Color = HERO_COLORS.get(id, Color.WHITE)
    var face := Vector2.UP
    if h.target != sim.NO_TARGET:
        var m = sim.find_mob(h.target)
        if m != null and m.p != h.p:
            face = (scr(m.p) - f).normalized()
    match id:
        "bruno":
            draw_rect(Rect2(b - Vector2(15, 15), Vector2(30, 30)), col)
            draw_colored_polygon(Shapes.kite(b + face * 18, face, 12), Color("f2c84b"))
        "penny":
            draw_circle(b, 16, col)
            draw_circle(b + Vector2(16, 8), 7, Color("1b1b1b"))
            draw_line(b + Vector2(18, 1), b + Vector2(22, -6), Color("ffd166"), 2)
        "nick":
            draw_colored_polygon(Shapes.regular(b, 19, 4, 0), col)
            draw_polyline(PackedVector2Array([b + Vector2(-4, -11), b + Vector2(3, -2), b + Vector2(-3, 2), b + Vector2(5, 11)]),
                Color("fff27a"), 2)
        "astra":
            _astra_body(b, 18, face)
        _:
            draw_circle(b, 16, col)
    label(b + Vector2(-8, 9), HERO_LETTER.get(id, "?"), 22, Color.WHITE)
    _web(h, f)

# KES-C-131: a hero the spider's web roots: white strands round its feet, thinning as it runs out.
func _web(h: Dictionary, f: Vector2):
    var left: int = MobKits.root_left(h)
    if left <= 0:
        return
    webs_drawn += 1
    var b: Dictionary = MobKits.foe_buff(h, "root")
    var k := clampf(float(left) / maxf(1.0, float(b.get("full", left))), 0.0, 1.0)
    var col := Color(0.96, 0.96, 0.92, 0.45 + 0.5 * k)
    var c := f + Vector2(0, -14)
    for i in range(6):
        var a := TAU * i / 6.0 + 0.3
        draw_line(c, c + Vector2(cos(a) * 30, sin(a) * 20), col, 2)
    for r in [12.0, 22.0]:
        var pts := PackedVector2Array()
        for i in range(7):
            var a := TAU * i / 6.0 + 0.3
            pts.append(c + Vector2(cos(a) * r * 1.35, sin(a) * r * 0.9))
        draw_polyline(pts, col, 2)

# KES-C-59: a hero's own HP bar over its head, the mobs' bar style (ink rim, 36 x 6) in the
# hero colour of ui.json hero_bar, its shield as a light strip along the top.
func _hero_bar(h: Dictionary, x: float, top: float):
    var w := 36.0
    var bar := Rect2(Vector2(roundf(x - w * 0.5), top - 12), Vector2(w, 6))
    var hb: Dictionary = flow.ui.hero_bar
    draw_rect(bar.grow(3), Color(C_INK, 0.8))
    draw_rect(Rect2(bar.position, Vector2(roundf(w * clampf(float(h.hp) / maxf(1.0, h.max_hp), 0.0, 1.0)), 6)),
        Color(str(hb.color)))
    if int(h.shield) > 0:
        draw_rect(Rect2(bar.position, Vector2(roundf(w * minf(1.0, float(h.shield) / maxf(1.0, h.max_hp))), 2)),
            Color(str(hb.shield)))

# KES-C-59: around a downed hero that can still be revived, a gold ring on the ground
# (revive.radius round its revive spot: where the rally point has to stand) that fills while
# it stands there.
func _revive_ring(h: Dictionary):
    var sim = flow.sim
    if not sim.can_revive(h):
        return
    var col := Color(str(flow.ui.hero_bar.revive))
    var r := float(sim.revive.radius)
    var k := clampf(float(h.revive_hold) / maxf(1.0, sim.revive_ticks()), 0.0, 1.0)
    _xf(scr(sim.revive_spot(h)), Vector2(1, sim.cfg.y_scale))
    draw_circle(Vector2.ZERO, r, Color(col, 0.12 + 0.18 * k))
    draw_arc(Vector2.ZERO, r, 0, TAU, 48, Color(C_INK, 0.6), 7, true)
    draw_arc(Vector2.ZERO, r, 0, TAU, 48, Color(col, 0.55), 3, true)
    if k > 0.0:
        draw_arc(Vector2.ZERO, r, -PI * 0.5, -PI * 0.5 + TAU * k, 48, col, 8, true)
    _xf0()

# Astra placeholder: indigo pentagon with gold shoulder bars and a hammer toward the target.
func _astra_body(b: Vector2, r: float, face: Vector2):
    draw_colored_polygon(Shapes.regular(b, r, 5, -PI * 0.5), HERO_COLORS.astra)
    draw_rect(Rect2(b + Vector2(-r, -r * 0.45), Vector2(r * 0.5, r * 0.3)), Color("f2c84b"))
    draw_rect(Rect2(b + Vector2(r * 0.5, -r * 0.45), Vector2(r * 0.5, r * 0.3)), Color("f2c84b"))
    var tip := b + face * (r + 8)
    draw_line(b + face * r * 0.6, tip, Color("d8eeff"), 3)
    draw_rect(Rect2(tip - Vector2(6, 6), Vector2(12, 12)), Color("9ff5ff"))

func _draw_mob(m: Dictionary, alpha: float):
    if mob_sprites.has(str(m.unit)):
        _draw_mob_sprite(m, alpha)
        return
    if m.has("elite") and not m.has("elite_drawn"):
        # KES-C-130: the placeholder elite drawn bigger round its foot, a bright ring, its plate.
        var ef := scr(m.p)
        var k := elite_size()
        var em: Dictionary = m.duplicate()
        em["elite_drawn"] = true
        draw_arc(ef + Vector2(0, -20), 24.0 * k, 0, TAU, 32, Color(elite_color("outline"), alpha), 4)
        draw_set_transform(ef * (1.0 - k), 0, Vector2(k, k))
        _draw_mob(em, alpha)
        draw_set_transform(Vector2.ZERO, 0, Vector2.ONE)
        _elite_plate(m, ef.y - 60.0 * k, ef.x, alpha)
        return
    var sim = flow.sim
    var f := scr(m.p)
    shadow(f, 18, Color(0, 0, 0, 0.3 * alpha))
    var flash: bool = fx.flashing(m.id, sim.tick_count)
    var b := f + Vector2(0, -20)
    var outline := Color(0.55, 0.08, 0.08, alpha)
    match m.unit:
        "guard":
            draw_colored_polygon(Shapes.regular(b, 22, 6, PI / 6), outline)
            draw_colored_polygon(Shapes.regular(b, 18, 6, PI / 6), Color(1, 1, 1, alpha) if flash else Color(0.42, 0.29, 0.23, alpha))
            var arc := Shapes.arc(_cfg, m.p, 30, m.facing, float(sim.bcfg.guard_front_deg))
            for i in range(arc.size()):
                arc[i] += Vector2(0, -20)
            if m.broken > 0:
                draw_polyline(arc, Color(0.6, 0.6, 0.6, alpha), 4)
                draw_arc(b, 27, 0, TAU, 24, Color(0.75, 0.45, 1.0, alpha), 3)
            else:
                draw_polyline(arc, Color(1, 1, 1, alpha), 9)
                draw_polyline(arc, Color(0.85, 0.15, 0.12, alpha), 6)
        "runner":
            var dir := Vector2.DOWN
            if m.tell != null and m.tell.has("dir"):
                dir = (scr(m.p + m.tell.dir) - f).normalized()
            else:
                var h: Dictionary = sim._nearest_hero(m.p)
                if h.p != m.p:
                    dir = (scr(h.p) - f).normalized()
            var tri := Shapes.regular(b, 20, 3, dir.angle())
            draw_colored_polygon(Shapes.regular(b, 24, 3, dir.angle()), outline)
            draw_colored_polygon(tri, Color(1, 1, 1, alpha) if flash else Color(0.9, 0.62, 0.18, alpha))
        "ogre":
            # K05b boss: big brown body with a hammer; a blue ring counts down a rivet trial,
            # gold stars spin while stunned.
            b = f + Vector2(0, -36)
            var body := Color(0.55, 0.36, 0.25, alpha)
            if m.has("phase"):
                # KES-C-31 kit boss: body colour per phase; red rings while it roars.
                body = Color(_phase_color(int(m.phase)), alpha)
                if m.roar > 0 and not flow.low_fx:
                    for k in range(3):
                        var rr: float = 40.0 + fmod(sim.tick_count * 3.0 + k * 30.0, 90.0)
                        draw_arc(b, rr, 0, TAU, 40, Color(1, 0.3, 0.2, 1.0 - (rr - 40.0) / 90.0), 4)
            draw_circle(b, 38, outline)
            draw_circle(b, 33, Color(1, 1, 1, alpha) if flash else body)
            draw_rect(Rect2(b + Vector2(26, -40), Vector2(10, 44)), Color(0.35, 0.25, 0.18, alpha))
            draw_rect(Rect2(b + Vector2(16, -52), Vector2(30, 18)), Color(0.5, 0.5, 0.55, alpha))
            if m.trial != null:
                var tr: Dictionary = m.trial
                var left := 0.0
                if tr.fail == null:
                    left = clampf(float(tr.end_tick - sim.tick_count) / maxf(1.0, tr.end_tick - tr.start_tick), 0.0, 1.0)
                draw_arc(b, 46, -PI * 0.5, -PI * 0.5 + TAU, 48, Color(0, 0, 0, 0.4), 6)
                if left > 0.0:
                    draw_arc(b, 46, -PI * 0.5, -PI * 0.5 + TAU * left, 48, C_RIVET, 6)
            if m.stun > 0:
                for k in range(3):
                    var a: float = sim.tick_count * 0.12 + k * TAU / 3
                    draw_colored_polygon(Shapes.star(b + Vector2(cos(a) * 30, -44 + sin(a) * 8), 9), C_STAR)
            var bar_o := Rect2(b + Vector2(-30, -52), Vector2(60, 7))
            draw_rect(bar_o, Color(0, 0, 0, 0.6 * alpha))
            draw_rect(Rect2(bar_o.position, Vector2(60 * clampf(float(m.hp) / float(m.get("max_hp", sim.bcfg.units[m.unit].hp)), 0.0, 1.0), 7)),
                Color(1, 0.35, 0.3, alpha))
            return
        "archer":
            # Violet hood with a bow drawn on the facing side (back attacks come from the other side).
            var face: Vector2 = (scr(m.p + m.facing) - f).normalized()
            draw_circle(b, 17, outline)
            draw_circle(b, 14, Color(1, 1, 1, alpha) if flash else Color(0.58, 0.36, 0.78, alpha))
            draw_arc(b + face * 12, 13, face.angle() - 1.2, face.angle() + 1.2, 12, Color(0.95, 0.85, 0.55, alpha), 3)
            draw_line(b + face * 12 + face.rotated(-1.2) * 13, b + face * 12 + face.rotated(1.2) * 13,
                Color(0.9, 0.9, 0.9, alpha), 1)
        _:
            draw_circle(b, 17, outline)
            draw_circle(b, 14, Color(1, 1, 1, alpha) if flash else Color(0.62, 0.77, 0.23, alpha))
            draw_line(b + Vector2(10, -2), b + Vector2(22, -14), Color(0.85, 0.85, 0.9, alpha), 3)
    if int(m.get("frozen", 0)) > 0:
        # KES-C-32 frost: an ice shell over the body.
        draw_colored_polygon(Shapes.regular(b, 26, 6, PI / 6), Color(0.6, 0.88, 1.0, 0.45 * alpha))
        draw_polyline(closed(Shapes.regular(b, 26, 6, PI / 6)), Color(0.85, 0.97, 1.0, 0.9 * alpha), 2)
    var u: Dictionary = sim.bcfg.units[m.unit]
    var frac := clampf(float(m.hp) / float(m.get("max_hp", u.hp)), 0.0, 1.0)
    var bar := Rect2(b + Vector2(-18, -32), Vector2(36, 5))
    draw_rect(bar, Color(0, 0, 0, 0.6 * alpha))
    draw_rect(Rect2(bar.position, Vector2(36 * frac, 5)), Color(1, 0.35, 0.3, alpha))

# KES-C-37: a mob or the boss as its pixel sprite (mirrored toward the hero side), with the
# gameplay marks the placeholder had: the guard's shield arc, frost, the boss trial ring, stun
# stars and roar rings, and the HP bar over its head. Flash = drawn bright for a hit.
func _draw_mob_sprite(m: Dictionary, alpha: float):
    var sim = flow.sim
    var f := scr(m.p)
    var u: Dictionary = sim.bcfg.units[m.unit]
    var boss: bool = u.has("trial") or m.has("phase")
    shadow(f, 40.0 if boss else 20.0, Color(0, 0, 0, 0.3 * alpha))
    if m.get("move") != null and sim.tick_count >= int(m.move.go_tick):
        f.y -= art.scale if posmod(sim.tick_count, 16) >= 8 else 0   # KES-C-51: no walk frames; the boss bobs one art pixel as it walks
    var b := f + Vector2(0, -84 if boss else -40)
    if m.has("phase") and m.roar > 0 and not flow.low_fx:
        for k in range(3):
            var rr: float = 60.0 + fmod(sim.tick_count * 3.0 + k * 30.0, 90.0)
            draw_arc(b, rr, 0, TAU, 40, Color(1, 0.3, 0.2, 1.0 - (rr - 60.0) / 90.0), 4)
    var d: Dictionary = mob_sprites.draw_info(sim, m, f)
    var elite: bool = m.has("elite")
    if elite:
        d = d.duplicate()
        d.rect = elite_rect(d.rect)         # KES-C-130: bigger round its foot
    var mod := Color(1, 1, 1, alpha)
    if fx.flashing(m.id, sim.tick_count):
        # KES-C-50: white for the first frames of a hit, then bright until the flash ends.
        var w: float = impact.flash_mod(int(fx.flash[m.id]), sim.tick_count)
        mod = Color(w, w, w, alpha)
    elif int(m.get("frozen", 0)) > 0:
        mod = Color(0.62, 0.86, 1.4, alpha)
    elif m.has("phase") and int(m.phase) > 0:
        var pc := _phase_color(int(m.phase)).lightened(0.55)
        mod = Color(pc.r * 1.15, pc.g * 1.15, pc.b * 1.15, alpha)
    # One-art-pixel dark outline (the sprite four times, black, offset by a grid step) so mobs
    # and the grey-armoured boss stand out from busy backgrounds.
    var ol := float(art.cfg.get("mob_outline_alpha", 0.0)) * alpha
    if elite:
        # KES-C-130: an elite's outline is bright and two art pixels wide.
        var oc := elite_color("outline")
        var sil := _silhouette(d.texture, d.region)
        for o in [Vector2(-2, 0), Vector2(2, 0), Vector2(0, -2), Vector2(0, 2), Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
            if sil != null:
                draw_texture_rect_region(sil, Rect2(d.rect.position + o * art.scale, d.rect.size), Rect2(Vector2.ZERO, d.region.size), Color(oc, alpha))
            else:
                draw_texture_rect_region(d.texture, Rect2(d.rect.position + o * art.scale, d.rect.size), d.region, Color(oc, alpha))
    elif ol > 0.0:
        for o in [Vector2(-1, 0), Vector2(1, 0), Vector2(0, -1), Vector2(0, 1)]:
            draw_texture_rect_region(d.texture, Rect2(d.rect.position + o * art.scale, d.rect.size), d.region, Color(0, 0, 0, ol))
    draw_texture_rect_region(d.texture, d.rect, d.region, mod)
    var top: float = minf(d.rect.position.y, d.rect.end.y) + 3 * art.scale
    match str(m.unit):
        "guard":
            var arc := Shapes.arc(_cfg, m.p, 34, m.facing, float(sim.bcfg.guard_front_deg))
            for i in range(arc.size()):
                arc[i] += Vector2(0, -36)
            if m.broken > 0:
                draw_polyline(arc, Color(0.6, 0.6, 0.6, alpha), 4)
                draw_arc(b, 34, 0, TAU, 24, Color(0.75, 0.45, 1.0, alpha), 3)
            else:
                draw_polyline(arc, Color(1, 1, 1, 0.9 * alpha), 7)
                draw_polyline(arc, Color(0.85, 0.15, 0.12, alpha), 4)
    if int(m.get("frozen", 0)) > 0:
        draw_polyline(closed(Shapes.regular(b, 34, 6, PI / 6)), Color(0.85, 0.97, 1.0, 0.9 * alpha), 3)
    _ward_marks(m, b, top, alpha)
    if m.trial != null:
        var tr: Dictionary = m.trial
        var left := 0.0
        if tr.fail == null:
            left = clampf(float(tr.end_tick - sim.tick_count) / maxf(1.0, tr.end_tick - tr.start_tick), 0.0, 1.0)
        draw_arc(b, 96, -PI * 0.5, -PI * 0.5 + TAU, 64, Color(0, 0, 0, 0.4), 6)
        if left > 0.0:
            draw_arc(b, 96, -PI * 0.5, -PI * 0.5 + TAU * left, 64, C_RIVET, 6)
    if m.get("stun", 0) > 0:
        for k in range(3):
            var a: float = sim.tick_count * 0.12 + k * TAU / 3
            draw_colored_polygon(Shapes.star(Vector2(b.x, top) + Vector2(cos(a) * 36, -6 + sin(a) * 8), 9), C_STAR)
    if alpha < 1.0:
        return       # a spawn about to appear: no HP bar yet
    var w := 60.0 if boss else (48.0 if elite else 36.0)
    var frac := clampf(float(m.hp) / float(m.get("max_hp", u.hp)), 0.0, 1.0)
    var bar := Rect2(Vector2(roundf(f.x - w * 0.5), top - 12), Vector2(w, 6))
    draw_rect(bar.grow(3), Color(C_INK, 0.8 * alpha))
    draw_rect(Rect2(bar.position, Vector2(roundf(w * frac), 6)), Color(1, 0.35, 0.3, alpha))
    if elite:
        _elite_plate(m, top - 22, f.x, alpha)

# ---- KES-C-130 elites (data/elites.json) ----

var elite_plates := 0           # name plates drawn (tests)
var elite_last_plate := ""      # ... the last one's text
var elite_fire_drawn := 0       # fire patches drawn (tests)
var elite_lines_drawn := 0      # guardian lines drawn (tests)

func elite_cfg() -> Dictionary:
    return flow.data.get("elites", {})

func elite_size() -> float:
    return float(elite_cfg().get("size", 1.3))

func elite_color(k: String) -> Color:
    return Color(str(elite_cfg().get(k, "ffd84a")))

# A sprite rect (a mirrored one has a negative width, same left edge) grown by the elite size round
# the middle of its bottom edge, the foot.
func elite_rect(r: Rect2) -> Rect2:
    var k := elite_size()
    var w := absf(r.size.x)
    var cx := r.position.x + w * 0.5
    var bottom := r.position.y + r.size.y
    return Rect2(Vector2(roundf(cx - w * k * 0.5), roundf(bottom - r.size.y * k)), Vector2(r.size.x * k, r.size.y * k).round())

# The name plate over an elite's HP bar: its affixes and name, bright on a dark outline; baseline y.
func _elite_plate(m: Dictionary, y: float, x: float, alpha: float):
    var t := str(m.elite.name)
    var k := fs(20)
    var p := Vector2(x - 120.0, y).round()
    draw_string_outline(font, p, t, HORIZONTAL_ALIGNMENT_CENTER, 240, k, maxi(4, k / 5), Color(C_INK, alpha))
    dstr(p, t, HORIZONTAL_ALIGNMENT_CENTER, 240, 20, Color(elite_color("plate"), alpha))
    elite_plates += 1
    elite_last_plate = t

# A white copy of a sprite frame (alpha kept), so a modulate draws it in one solid colour: the
# elite's outline. Cached per texture and region; null when the texture's pixels cannot be read
# (the headless renderer), then the outline falls back to the tinted frame.
var _sil := {}
var _sil_img := {}
func _silhouette(tex: Texture2D, region: Rect2) -> Texture2D:
    var key := "%d/%s" % [tex.get_rid().get_id(), region]
    if _sil.has(key):
        return _sil[key]
    var tk := tex.get_rid().get_id()
    if not _sil_img.has(tk):
        _sil_img[tk] = tex.get_image()
    var img: Image = _sil_img[tk]
    var t: Texture2D = null
    if img != null and not img.is_empty():
        var sub := img.get_region(Rect2i(region))
        if sub.is_compressed():
            sub.decompress()
        sub.convert(Image.FORMAT_RGBA8)
        for y in range(sub.get_height()):
            for x in range(sub.get_width()):
                sub.set_pixel(x, y, Color(1, 1, 1, sub.get_pixel(x, y).a))
        t = ImageTexture.create_from_image(sub)
    _sil[key] = t
    return t

# Fire trails (a low flickering orange disc each, fading out) on the ground under the units.
func _draw_elite_ground():
    var sim = flow.sim
    for fp in sim.elite_fire:
        if not on_view(fp.p):
            continue
        var left := clampf(float(int(fp.end_tick) - sim.tick_count) / maxf(1.0, float(int(fp.end_tick) - int(fp.start_tick))), 0.0, 1.0)
        var c := scr(fp.p)
        var fl := 0.85 + 0.15 * sin(float(sim.tick_count) * 0.5 + fp.p.x)
        _xf(c, Vector2(1, sim.cfg.y_scale))
        draw_circle(Vector2.ZERO, float(fp.radius), Color(1.0, 0.42, 0.1, 0.45 * left * fl))
        draw_circle(Vector2.ZERO, float(fp.radius) * 0.55, Color(1.0, 0.8, 0.25, 0.55 * left * fl))
        _xf0()
        elite_fire_drawn += 1

# The guardian's lines from it to each of its pack, over the units (they stand close together).
func _draw_guard_lines():
    var sim = flow.sim
    var col := elite_color("outline")
    var pulse := 0.65 + 0.35 * sin(float(sim.tick_count) * 0.15)
    for ln in Elites.guard_lines(sim):
        if not (on_view(ln[0]) or on_view(ln[1])):
            continue
        var a := scr(ln[0]) + Vector2(0, -30)
        var b := scr(ln[1]) + Vector2(0, -24)
        draw_line(a, b, Color(C_INK, 0.6), 6)
        draw_line(a, b, Color(col, pulse), 3)
        draw_circle(b, 6, Color(C_INK, 0.7))
        draw_circle(b, 4, Color(col, pulse))
        elite_lines_drawn += 1

# A hero chilled by a frost circle: an icy ring at its foot.
func _draw_elite_chill(h: Dictionary):
    if h.get("down", false) or not Elites.chilled(h):
        return
    var f := scr(h.p)
    _xf(f, Vector2(1, 0.5))
    draw_arc(Vector2.ZERO, 26, 0, TAU, 32, Color(0.62, 0.9, 1.0, 0.95), 4)
    _xf0()

# KES-C-131: the shaman's gifts on an enemy: its shield as a pale cyan bubble (thinner as it is
# used up), its rage as small orange flames over its head. Nothing without them.
func _ward_marks(m: Dictionary, b: Vector2, top: float, alpha: float):
    var bs: Array = m.combat.get("buffs", [])
    if bs.is_empty():
        return
    var sh := MobKits.mob_buff(m, "shield")
    if not sh.is_empty() and int(sh.get("absorb", 0)) > 0:
        var k := clampf(float(sh.absorb) / 15.0, 0.25, 1.0)
        draw_arc(b, 30, 0, TAU, 32, Color(0.55, 0.92, 1.0, 0.25 * alpha), 10)
        draw_arc(b, 30, 0, TAU, 32, Color(0.75, 0.97, 1.0, (0.5 + 0.4 * k) * alpha), 2.0 + 3.0 * k)
        mob_wards_drawn += 1
    if not MobKits.mob_buff(m, "rage").is_empty():
        for i in range(3):
            var x := b.x + (i - 1) * 12.0
            var y := top - 20.0 - (4.0 if posmod(flow.sim.tick_count / 6 + i, 2) == 0 else 0.0)
            draw_colored_polygon(PackedVector2Array([Vector2(x - 5, y + 8), Vector2(x, y - 6), Vector2(x + 5, y + 8)]),
                Color(1.0, 0.45, 0.12, alpha))
        mob_wards_drawn += 1

# KES-C-52: the clock one-shot effects (bursts, swings, numbers, flashes) play on: the sim tick,
# plus real time once the battle has ended, so they finish while the team falls instead of
# freezing over it. The same clock the hero sprites use for their down animation.
# KES-C-50: shake and particles run while fighting and through the KES-C-52 wipe delay
# ("falling", the squad's fall before the result); every other panel stops them.
func _feel_live() -> bool:
    return flow.overlay == "" or flow.overlay == "falling"

func fx_now() -> int:
    return sprites.now_tick(flow.sim)

func _layer_skills():
    var sim = flow.sim
    var now: int = fx_now()
    _draw_guard_lines()         # KES-C-130
    for e in sim.effects:
        var c := scr(e.center)
        _xf(c, Vector2(1, sim.cfg.y_scale))
        draw_arc(Vector2.ZERO, e.radius, 0, TAU, 64, Color(1, 0.62, 0.2, 0.75), 2, true)
        _xf0()
        if e.kind == "bomb" or e.kind == "bounce_bomb":
            # KES-C-37: the bomb sprite with its fuse spark.
            if art.draw_center(self, "proj.bomb", c + Vector2(0, -18)):
                art.draw_fx(self, "fx.fuse_spark", c + Vector2(6, -36), art.frame_at("fx.fuse_spark", now / float(sim.hz)))
                continue
            draw_circle(c + Vector2(0, -8), 12 if e.kind == "bounce_bomb" else 9, Color("1b1b1b"))
            draw_circle(c + Vector2(5, -18), 3, Color("ffd166") if now % 6 < 3 else Color("ff7a3a"))
    # KES-C-101 hero skills (placeholder look until KES-C-102): a meteor's hint is a cyan dashed
    # circle filling up (our side's colour, never the enemy red), fire ground a low orange disc,
    # bolts in flight a small orb in their school's number colour (design KES-C-94 section 10).
    for fx_e in sim.hero_fx:
        match str(fx_e.type):
            "ground":
                var gc := scr(fx_e.pos)
                var gr := float(fx_e.ab.get("radius", 0.0))
                var t0 := int(fx_e.land) - roundi(float(fx_e.ab.get("windup", 0.0)) * sim.hz)
                var gk := clampf(float(now - t0) / maxf(1.0, float(int(fx_e.land) - t0)), 0.0, 1.0)
                _xf(gc, Vector2(1, sim.cfg.y_scale))
                draw_circle(Vector2.ZERO, gr * gk, Color(0.38, 0.99, 0.85, 0.16))
                _xf0()
                _dashed_ellipse(gc, gr, Color(0.38, 0.99, 0.85, 0.9))
            "fire":
                var fc := scr(fx_e.pos)
                _xf(fc, Vector2(1, sim.cfg.y_scale))
                draw_circle(Vector2.ZERO, float(fx_e.radius), Color(1.0, 0.54, 0.12, 0.18))
                _xf0()
    for b in sim.hero_bolts:
        if now < int(b.start):
            continue
        var m = sim.find_mob(int(b.target))
        var to: Vector2 = m.p if m != null else b.hit.impact
        var bk := clampf(float(now - int(b.start)) / maxf(1.0, float(int(b.land) - int(b.start))), 0.0, 1.0)
        var bp := scr(b.from.lerp(to, bk)) + Vector2(0, -24)
        var col := school_color(str(b.hit.get("on", {}).get("school", "arcane")))
        draw_circle(bp, 7, C_INK)
        draw_circle(bp, 5, col)
    _draw_rivets()
    _upgrade_state()
    _pixel_fx()
    _sparks()
    for it in fx.items:
        # KES-C-37: low effects also drops the decorative strokes (swings, rays, sparks, chains,
        # puffs, coins, upgrade trails); ranges and landing rings (blasts, nova, shield, lash) stay.
        if flow.low_fx and DECOR_STROKES.has(str(it.kind)):
            continue
        var a := BattleFx.age(it, now)
        match it.kind:
            "up_bounce":
                for k in range(it.points.size() - 1):
                    draw_line(scr(it.points[k]) + Vector2(0, -20), scr(it.points[k + 1]) + Vector2(0, -20), Color(1, 0.82, 0.4, 1 - a), 3)
            "up_pierce":
                draw_line(scr(it.from) + Vector2(0, -20), scr(it.to) + Vector2(0, -20), Color(0.75, 0.9, 1, 0.8 * (1 - a)),
                    maxf(2.0, float(it.width) * 0.5))
            "up_blast", "up_meteor":
                var c := scr(it.pos)
                var rr: float = float(it.radius) * (0.3 + 0.7 * a)
                var col := Color(1, 0.55, 0.15) if it.kind == "up_blast" else Color(1, 0.4, 0.1)
                _xf(c, Vector2(1, sim.cfg.y_scale))
                if not flow.low_fx:
                    draw_circle(Vector2.ZERO, rr, Color(col, 0.3 * (1 - a)))
                    decor_drawn += 1
                draw_arc(Vector2.ZERO, rr, 0, TAU, 40, Color(1, 0.85, 0.4, 1 - a), 3)
                _xf0()
            "up_nova":
                _xf(scr(it.pos), Vector2(1, sim.cfg.y_scale))
                draw_arc(Vector2.ZERO, float(it.radius) * (0.2 + 0.8 * a), 0, TAU, 64, Color(1, 0.95, 0.65, 1 - a), 6)
                _xf0()
            "up_chain":
                for k in range(it.points.size() - 1):
                    _zigzag(scr(it.points[k]) + Vector2(0, -22), scr(it.points[k + 1]) + Vector2(0, -20), Color(0.62, 0.92, 1, 1 - a))
            "up_thorns", "up_spirit":
                var col := Color(0.55, 0.85, 0.48, 1 - a) if it.kind == "up_thorns" else Color(1, 0.78, 0.94, 1 - a)
                draw_line(scr(it.from) + Vector2(0, -20), scr(it.pos) + Vector2(0, -20), col, 3)
            "up_pulse":
                draw_arc(scr(it.pos) + Vector2(0, -24), 50 + 30 * a, 0, TAU, 48, Color(0.75, 0.9, 1, 1 - a), 4)
            "up_frost":
                draw_colored_polygon(Shapes.star(scr(it.pos) + Vector2(0, -20), 16 + 10 * a), Color(0.8, 0.95, 1, 1 - a))
            "ray":
                draw_line(scr(it.from) + Vector2(0, -24), scr(it.pos) + Vector2(0, -20), Color(1, 0.89, 0.55, 1 - a), 4)
            "slash":
                var p := scr(it.pos) + Vector2(0, -20)
                draw_arc(p, 22, -PI * 0.9 + a, -PI * 0.1 + a, 10, Color(1, 1, 1, 1 - a), 4)
            "spark":
                _zigzag(scr(it.from) + Vector2(0, -24), scr(it.pos) + Vector2(0, -20), Color(0.55, 0.95, 1, 1 - a))
            "chain":
                var col := Color(0.75, 0.7, 1, 1 - a) if it.tag == "hammer" else Color(0.55, 0.95, 1, 1 - a)
                for k in range(it.points.size() - 1):
                    _zigzag(scr(it.points[k]) + Vector2(0, -22), scr(it.points[k + 1]) + Vector2(0, -20), col)
            "shield":
                var c := scr(it.pos) + Vector2(0, -24)
                draw_arc(c, 60 + 20 * a, 0, TAU, 48, Color(0.75, 0.9, 1, 1 - a), 4)
            "ward":
                # KES-C-131: the shaman's ward spreads as a green ring out to its reach.
                _xf(scr(it.pos), Vector2(1, sim.cfg.y_scale))
                draw_arc(Vector2.ZERO, float(it.radius) * (0.15 + 0.85 * a), 0, TAU, 64, Color(0.45, 1.0, 0.6, 1 - a), 5)
                _xf0()
            "blast":
                var c := scr(it.pos)
                _xf(c, Vector2(1, sim.cfg.y_scale))
                if not flow.low_fx:
                    draw_circle(Vector2.ZERO, it.radius * (0.4 + 0.6 * a), Color(1, 0.7, 0.25, 0.35 * (1 - a)))
                    decor_drawn += 1
                draw_arc(Vector2.ZERO, it.radius * (0.4 + 0.6 * a), 0, TAU, 48, Color(1, 0.85, 0.4, 1 - a), 4)
                _xf0()
            "lash":
                # KES-C-50 low effects: the swept lane as an outline only.
                var lane := Shapes.lane(_cfg, it.from, it.to, it.half_width * (1.0 - 0.5 * a))
                if flow.low_fx:
                    draw_polyline(closed(lane), Color(1, 0.55, 0.3, 1 - a), 3)
                else:
                    draw_colored_polygon(lane, Color(1, 0.55, 0.3, 0.55 * (1 - a)))
                    decor_drawn += 1
            "puff":
                var p := scr(it.pos) + Vector2(0, -20)
                draw_circle(p, 14 + 22 * a, Color(0.85, 0.85, 0.85, 0.5 * (1 - a)))
            "coin":
                var p := scr(it.pos) + Vector2(0, -30 - 40 * a)
                draw_circle(p, 8, Color(1, 0.82, 0.25, 1 - a * 0.5))
                draw_circle(p, 5, Color(1, 0.93, 0.55, 1 - a * 0.5))

# ---- KES-C-90 enemy normal attacks (ui.json mob_attack) ----

# Drawn at the start of the numbers layer, over the units, the effects and the red warning
# outlines, in both effect modes (they say what hit a hero, or what is about to): a caster
# winding up holds a growing violet orb on its hand; magic bolts fly as a violet orb with a
# halo and a trail; hits mark the hero with orange claws (physical) or a violet burst (magic).
func _mob_attacks():
    mob_marks = {"charge": 0, "bolt": 0, "physical": 0, "magic": 0}
    var sim = flow.sim
    var ma: Dictionary = flow.ui.mob_attack
    var violet := Color(str(ma.magic))
    var core := Color(str(ma.magic_core))
    for m in sim.mobs:
        if m.get("swing") == null or str(m.swing.basic) != "magic":
            continue
        var k := clampf(float(sim.tick_count - int(m.swing.start_tick)) / maxf(1.0, float(int(m.swing.end_tick) - int(m.swing.start_tick))), 0.0, 1.0)
        var side := signf(scr(m.swing.hero.p).x - scr(m.p).x)
        var hand := scr(m.p) + Vector2(side * 14.0, -44.0)
        var r := float(ma.charge_px) * (0.35 + 0.65 * k)
        draw_circle(hand, r + 3.0, Color(C_INK, 0.6))
        draw_circle(hand, r, violet)
        draw_circle(hand, r * 0.5, core)
        mob_marks.charge += 1
    var br := float(ma.bolt_px)
    for bolt in sim.bolts:
        var p := scr(sim.bolt_pos(bolt)) + Vector2(0, -30)
        var back := (scr(bolt.from) + Vector2(0, -44) - p).normalized()
        for i in range(int(ma.bolt_trail), 0, -1):
            draw_circle(p + back * br * 0.9 * i, br * (1.0 - 0.14 * i), Color(violet, 0.75 - 0.12 * i))
        draw_circle(p, br * 1.7, Color(core, 0.3))          # halo
        draw_circle(p, br + 3.0, C_INK)
        draw_circle(p, br, violet)
        draw_circle(p, br * 0.5, core)
        mob_marks.bolt += 1
    var now: int = fx_now()
    for it in fx.items:
        if it.kind == "mob_physical":
            _claw_marks(it, BattleFx.age(it, now))
        elif it.kind == "mob_magic":
            _magic_burst(it, BattleFx.age(it, now))

# Physical: mob_attack.claws parallel slashes across the hero (across the line of the blow),
# orange with a dark outline and a gold core so they read over the white hit flash, drawn in
# over the first 30% of the mark, then held and faded.
func _claw_marks(it: Dictionary, a: float):
    var ma: Dictionary = flow.ui.mob_attack
    var c := scr(it.pos) + Vector2(0, -34)
    var dir := (c - scr(it.from) - Vector2(0, -34)).normalized()
    if dir == Vector2.ZERO:
        dir = Vector2.RIGHT
    var cut := dir.rotated(-PI * 0.3)          # the stroke runs across the line of the blow
    var side := cut.orthogonal()
    var size := float(ma.claw_px)
    var reach := size * minf(1.0, a / 0.3)
    var n := int(ma.claws)
    var fade := 1.0 - maxf(0.0, a - 0.6) / 0.4
    var w := float(ma.claw_width)
    for i in range(n):
        var o := side * w * 1.6 * (i - (n - 1) * 0.5)
        var p0 := c + o - cut * size * 0.5
        var p1 := p0 + cut * reach
        draw_line(p0, p1, Color(C_INK, 0.8 * fade), w + 4.0)
        draw_line(p0, p1, Color(Color(str(ma.physical_edge)), fade), w)
        draw_line(p0 + cut * 2.0, p1 - cut * 2.0, Color(Color(str(ma.physical)), fade), maxf(2.0, w * 0.4))
    mob_marks.physical += 1

# Magic: a violet disc on the ground and a thick violet ring opening round the hero (dark
# outline, light inner edge) with a pale four-point star in it.
func _magic_burst(it: Dictionary, a: float):
    var ma: Dictionary = flow.ui.mob_attack
    var violet := Color(str(ma.magic))
    var core := Color(str(ma.magic_core))
    var c := scr(it.pos) + Vector2(0, -30)
    var fade := 1.0 - maxf(0.0, a - 0.5) / 0.5
    var r := float(ma.burst_px) * (0.35 + 0.65 * minf(1.0, a / 0.5))
    _xf(scr(it.pos), Vector2(1, flow.sim.cfg.y_scale))
    draw_circle(Vector2.ZERO, r, Color(violet, 0.35 * fade))
    _xf0()
    draw_arc(c, r, 0, TAU, 40, Color(C_INK, 0.8 * fade), 10)
    draw_arc(c, r, 0, TAU, 40, Color(violet, fade), 6)
    draw_arc(c, r - 4.0, 0, TAU, 40, Color(core, fade), 2)
    draw_colored_polygon(Shapes.star(c, 22.0 * (1.0 - 0.4 * a) + 3.0), Color(C_INK, 0.7 * fade))
    draw_colored_polygon(Shapes.star(c, 22.0 * (1.0 - 0.4 * a)), Color(core, fade))
    mob_marks.magic += 1

# KES-C-37 decorative pixel effects (pixel_fx.gd); none in low effects mode. An effect whose
# ground point is inside a live enemy warning is dimmed so the red telegraph stays readable.
func _pixel_fx():
    fx_drawn = 0
    fx_dimmed = 0
    if flow.low_fx:
        return
    var sim = flow.sim
    var now: int = fx_now()
    var tells: Array = sim.warnings().filter(func(w): return w.shape != "spawn")
    for it in pfx.items:
        var k: int = pfx.frame(it, now)
        if k < 0:
            continue
        var a := float(it.a)
        for w in tells:
            if BattleSimRef.in_danger(w, it.pos):
                a = minf(a, float(art.cfg.fx.in_danger_alpha))
                fx_dimmed += 1
                break
        var at := scr(it.pos) + Vector2(0, it.dy)
        if art.draw_fx(self, it.id, at, k, it.s, Color(1, 1, 1, a)):
            fx_drawn += 1

# KES-C-50 pixel particles and shockwave rings (impact.gd); none in low effects mode. Squares
# of whole art pixels on the art-pixel grid; over a live enemy warning they are dimmed.
func _sparks():
    sparks_drawn = 0
    sparks_dimmed = 0
    if flow.low_fx:
        return
    var sim = flow.sim
    var k := float(art.scale)
    var ps = impact.sparks
    if ps.items.is_empty() and ps.rings.is_empty() and ps.stars.is_empty():
        return
    var tells: Array = sim.warnings().filter(func(w): return w.shape != "spawn")
    var boxes: Array = []
    for w in tells:
        boxes.append(_tell_box(w).grow(k))
    var dim := float(impact.cfg.particles.in_danger_alpha)
    for it in ps.rings:
        var t: float = impact.clock - float(it.t0)
        if t < 0.0 or t >= float(it.life):
            continue
        var ra: Vector2 = ps.ring_at(it, t)
        var a: float = ra.y * (dim if _in_tells(it.p, tells, boxes, scr(it.p)) else 1.0)
        var c := scr(it.p)
        var n := clampi(int(ra.x * 0.25), 16, 48)
        var pts := PackedVector2Array()
        for i in range(n + 1):
            var ang := TAU * i / n
            pts.append(ps.snap(c + Vector2(cos(ang) * ra.x, sin(ang) * ra.x * sim.cfg.y_scale)))
        draw_polyline(pts, Color(it.c, a), k * int(it.w))
        if int(it.w) > 1 and ra.x > 2 * k:
            # inner white edge for the wide rings: two layers
            for i in range(n + 1):
                var ang := TAU * i / n
                pts[i] = ps.snap(c + Vector2(cos(ang) * (ra.x - k * 2), sin(ang) * (ra.x - k * 2) * sim.cfg.y_scale))
            draw_polyline(pts, Color(1, 1, 1, a * 0.7), k)
        sparks_drawn += 1
    for it in ps.stars:
        var t: float = impact.clock - float(it.t0)
        if t < 0.0 or t >= float(it.life):
            continue
        var r: int = ps.star_at(it, t)
        if r <= 0:
            continue
        var a: float = dim if _in_tells(it.p, tells, boxes, scr(it.p)) else 1.0
        var c: Vector2 = ps.snap(scr(it.p) + Vector2(0, it.dy))
        var arm := Color(it.c, a)
        # Cross arms in the tier colour, a short diagonal X, a white core: all whole art pixels.
        draw_rect(Rect2(c - Vector2(r * k, 0), Vector2((2 * r + 1) * k, k)), arm)
        draw_rect(Rect2(c - Vector2(0, r * k), Vector2(k, (2 * r + 1) * k)), arm)
        if r >= 4:
            # big stars: a short diagonal X too
            var dg := (r / 2) * k
            draw_rect(Rect2(c + Vector2(-dg, -dg), Vector2(k, k)), arm)
            draw_rect(Rect2(c + Vector2(dg, -dg), Vector2(k, k)), arm)
            draw_rect(Rect2(c + Vector2(-dg, dg), Vector2(k, k)), arm)
            draw_rect(Rect2(c + Vector2(dg, dg), Vector2(k, k)), arm)
        draw_rect(Rect2(c - Vector2(k, k), Vector2(3 * k, 3 * k)), Color(1, 1, 1, a))
        sparks_drawn += 1
    var clock: float = impact.clock
    var any_tell := not tells.is_empty()
    for it in ps.items:
        var t: float = clock - float(it.t0)
        if t < 0.0 or t >= float(it.life):
            continue
        var base: Vector2 = scr(it.p)
        var off: Vector2 = ps.offset_at(it, t)
        var a: float = ps.alpha_at(it, t)
        if any_tell and _in_tells(it.p, tells, boxes, base):
            a = minf(a, dim)
            sparks_dimmed += 1
        var sz := k * int(it.s)
        var q: Vector2 = ps.snap(base + off)
        draw_rect(Rect2(q, Vector2(sz, sz)), Color(it.c, a))
        if it.trail:
            var back: Vector2 = ps.snap(base + ps.offset_at(it, maxf(0.0, t - 0.03)))
            if back != q:
                draw_rect(Rect2(back, Vector2(sz, sz)), Color(it.c, a * 0.5))
        sparks_drawn += 1

# Screen bounding box of a warning from its shape numbers (no polygon built).
func _tell_box(w: Dictionary) -> Rect2:
    match str(w.shape):
        "circle":
            var c := scr(w.center)
            var r := Vector2(float(w.radius), float(w.radius) * float(_cfg.y_scale))
            return Rect2(c - r, r * 2.0)
        "line":
            var hw := float(w.half_width)
            return Rect2(scr(w.from), Vector2.ZERO).expand(scr(w.to)).grow(hw)
    return Rect2(-Vector2.ONE * 4096, Vector2.ONE * 8192)

func _in_tells(p: Vector2, tells: Array, boxes: Array, at: Vector2) -> bool:
    for i in range(tells.size()):
        if boxes[i].has_point(at) and BattleSimRef.in_danger(tells[i], p):
            return true
    return false

# KES-C-32 fire patches lie on the ground: under the rally circle and every enemy telegraph.
func _upgrade_ground():
    var sim = flow.sim
    if not Upgrades.enabled(sim):
        return
    var now: int = sim.tick_count
    var burn_f: int = art.frame_at("fx.burn", now / float(sim.hz)) if art.has("fx.burn") else -1
    for b in sim.up.burns:
        _xf(scr(b.p), Vector2(1, sim.cfg.y_scale))
        # KES-C-50 low effects: the patch range as a still ring, no fill or flicker.
        var flick := 1.0 if flow.low_fx else 0.85 + 0.15 * sin(now * 0.5 + b.p.x)
        if not flow.low_fx:
            draw_circle(Vector2.ZERO, float(b.radius) * flick, Color(1, 0.35, 0.08, 0.16))
            decor_drawn += 1
        draw_arc(Vector2.ZERO, float(b.radius) * flick, 0, TAU, 32, Color(1, 0.6, 0.2, 0.5), 2)
        _xf0()
        if burn_f >= 0 and not flow.low_fx:
            # KES-C-37: pixel flames in the patch (decoration: low effects keeps the ring).
            var c := scr(b.p)
            var rx := float(b.radius) * 0.55
            for o in [Vector2.ZERO, Vector2(-rx, 0), Vector2(rx, 0)]:
                art.draw_fx(self, "fx.burn", c + Vector2(o.x, o.y), posmod(burn_f + int(o.x), art.items["fx.burn"].frames))

# KES-C-32 upgrade state above the units: falling meteors, orbit blades and hawks.
func _upgrade_state():
    var sim = flow.sim
    if not Upgrades.enabled(sim):
        return
    var now: int = sim.tick_count
    for x in sim.up.meteors:
        var t := clampf(float(now - int(x.start)) / maxf(1.0, int(x.land) - int(x.start)), 0.0, 1.0)
        var c := scr(x.p)
        _xf(c, Vector2(1, sim.cfg.y_scale))
        # KES-C-102: our skill hints are mint (design KES-C-94 section 10), never red or orange.
        draw_arc(Vector2.ZERO, float(x.radius), 0, TAU, 40, Color(C_MINT, 0.9), 3)
        draw_circle(Vector2.ZERO, float(x.radius) * t, Color(C_MINT, 0.16))
        _xf0()
        draw_circle(c + Vector2(0, -260 * (1.0 - t) - 20), 14, Color(1, 0.7, 0.3))
    var spin := Vector2.RIGHT.rotated(now * 0.5)
    for p in Upgrades.blades(sim):
        draw_colored_polygon(Shapes.kite(scr(p) + Vector2(0, -22), spin, 13), Color("e6e6ff"))
        draw_colored_polygon(Shapes.kite(scr(p) + Vector2(0, -22), spin, 6), Color("7b7bff"))
    for x in sim.up.spirits:
        var c := scr(x.p) + Vector2(0, -46)
        var flap := sin(now * 0.6) * 8.0
        draw_colored_polygon(PackedVector2Array([c + Vector2(-18, -flap), c, c + Vector2(18, -flap), c + Vector2(0, 8)]),
            Color("ffc8f0"))

func _zigzag(a: Vector2, b: Vector2, col: Color):
    var pts := PackedVector2Array([a])
    var n := (b - a).orthogonal().normalized()
    for i in range(1, 6):
        pts.append(a.lerp(b, i / 6.0) + n * (8.0 if i % 2 == 0 else -8.0))
    pts.append(b)
    draw_polyline(pts, col, 3)

# Over the units and effects: the red outline (dark under-stroke, KES-C-37) and the KES-C-65
# countdown front, a bright edge running out to the outline; it meets it on the last frame
# before the hit, and for the last final_sec the outline thickens. The same in both effect
# modes (warnings are never decoration).
func _layer_warn_outline():
    _pile_rings()
    var wc: Dictionary = flow.ui.warn
    var front_col := Color(str(wc.front_color))
    var final_ticks: int = flow.sim.ticks(float(wc.final_sec))
    warn_fronts = 0
    for w in flow.sim.warnings():
        if w.shape == "spawn":
            var c := scr(w.center)
            _xf(c, Vector2(1, flow.sim.cfg.y_scale))
            draw_arc(Vector2.ZERO, 30, 0, TAU * warn_progress(w), 32, Color("ffd166"), 4)
            _xf0()
            label(c + Vector2(-5, -36), "!", 28, Color("ffd166"))
            continue
        if w.shape == "circle" and w.has("from"):
            # Archer aim: dashed line from the bow to the locked spot.
            draw_dashed_line(scr(w.from) + Vector2(0, -24), scr(w.center), Color(1, 0.3, 0.2, 0.9),
                4 if w.get("volley", false) else 2, 12)
        # KES-C-37: a dark under-stroke keeps the red edge readable over bright effects.
        var poly := warn_poly(w)
        var edge := float(wc.final_width) if int(w.end_tick) - flow.sim.tick_count <= final_ticks else 3.0
        draw_polyline(closed(poly), Color(C_INK, 0.75), edge + 4.0, true)
        draw_polyline(closed(poly), Color(1, 0.2, 0.15, 0.95), edge, true)
        var t := warn_progress(w)
        if t > 0.02 and t < 1.0:
            var front := warn_front(w, warn_fill(w, poly, t))
            var parts: Array = [front]
            var hs := holes(w)
            if not hs.is_empty():
                parts = Shapes.cut(parts, hs)
            for part in parts:
                draw_polyline(part, Color(C_INK, 0.7), float(wc.front_width) + 4.0, true)
                draw_polyline(part, front_col, float(wc.front_width), true)
            warn_fronts += 1
        for hole in holes(w):
            var pulse := 0.6 + 0.4 * sin(flow.sim.tick_count * 0.3)
            draw_polyline(closed(hole), Color(C_MINT, pulse), 5, true)
        if w.get("volley", false):
            # Charged volley: second, inner outline so it reads apart from a normal shot.
            draw_polyline(closed(Shapes.scaled(warn_poly(w), 0.86)), Color(1, 0.85, 0.3, 0.95), 3, true)

var tails_drawn := 0       # KES-C-140: "▲name" tails drawn in the last frame (tests)
func _layer_numbers():
    _mob_attacks()      # KES-C-90: over the warning outlines, under the numbers
    tails_drawn = 0
    var now: int = fx_now()
    var count := 0
    for it in fx.items:
        if it.kind == "number":
            count += 1
    _busy_numbers = count > int(_num.busy)
    for it in fx.items:
        var a := BattleFx.age(it, now)
        var rise := Vector2(0, -50 - 40 * a)
        match it.kind:
            "number":
                _number(it, now)
            "banner":
                label(scr(it.pos) + Vector2(-80, -150 - 30 * a), it.text, 34 if it.evolve else 28, Color(Color(it.color), 1 - a * 0.7))
            "text":
                label(scr(it.pos) + rise + Vector2(-22, -20), it.text, 24, Color(Color(it.color), 1 - a))
                if it.has("tail"):
                    # KES-C-140: a picked-up item better for a fielded hero, "▲name" in green after its name.
                    var tw := font.get_string_size(str(it.text), HORIZONTAL_ALIGNMENT_LEFT, -1, fs(24)).x
                    label(scr(it.pos) + rise + Vector2(-22 + tw + 8, -20), str(it.tail), 24, Color(Color(it.tail_color), 1 - a))
                    tails_drawn += 1
            "coin":
                label(scr(it.pos) + Vector2(10, -40 - 40 * a), it.text, 20, Color(1, 0.85, 0.3, 1 - a))
            "team_hit":
                # KES-C-102 (design KES-C-94 section 10): an enemy hit on a hero in its school's
                # colour, "-" first, one size under our own numbers (they pop larger), with a dark
                # outline; a normal attack's (KES-C-90) to the side, a skill's above.
                var ma: Dictionary = flow.ui.mob_attack
                var col := school_color(str(it.get("school", "physical")))
                var tp := scr(it.pos) + (Vector2(16, -76 - 30 * a) if str(it.get("basic", "")) != "" else Vector2(-20, -90 - 30 * a))
                var tk := fs(int(ma.number_size))
                draw_string_outline(font, tp.round(), it.text, HORIZONTAL_ALIGNMENT_LEFT, -1, tk, 6, Color(C_INK, 1 - a))
                label(tp, it.text, int(ma.number_size), Color(col, 1 - a))

# KES-C-50 damage number: pops large for pop_sec (again when a hit merges into it), hops up
# and rebounds once while drifting to its side, then rises slowly and fades; whole art pixels,
# a dark drop shadow, a full dark outline on heavy and crit numbers (dark red for crits, which
# also get a suffix). Sizes from impact.json numbers. With more than numbers.busy numbers on
# screen the normal ones drop their shadow (fill rate on a full screen).
func _number(it: Dictionary, now: int):
    var n: Dictionary = _num
    var hz := float(flow.sim.hz)
    var t := float(now - int(it.t0)) / hz
    var tb := float(now - int(it.get("bump", it.t0))) / hz
    var crit: bool = it.get("crit", false)
    var heavy: bool = it.get("heavy", false)
    var pop: bool = tb < n.pop_sec
    var size: int = n.size
    var col: Color = n.normal
    if crit:
        size = n.crit_pop_size if pop else n.crit_size
        col = n.crit
    elif it.reduced:
        size = n.reduced_size
        col = n.reduced
    elif heavy:
        size = n.pop_size if pop else n.heavy_size
        col = n.heavy
    elif pop:
        size = n.pop_size
    # KES-C-102 (design KES-C-94 section 10): a hit with a school takes its colour (crits keep the
    # size, suffix and dark red outline; reduced hits stay grey).
    var sch := str(it.get("school", ""))
    if sch != "" and not it.reduced:
        col = school_color(sch)
    var hop: float = n.hop_sec
    var reb: float = n.rebound_sec
    var h := 0.0
    if t < hop:
        var u := t / hop
        h = n.hop_px * 4.0 * u * (1.0 - u)
    elif t < hop + reb:
        var u := (t - hop) / reb
        h = n.hop_px * n.rebound * 4.0 * u * (1.0 - u)
    var life := maxf(0.001, float(it.dur) / hz)
    var rest := clampf((t - hop - reb) / maxf(0.001, life - hop - reb), 0.0, 1.0)
    var drift: Array = n.drift_px
    var dx := float(drift[int(it.get("seq", 0)) % drift.size()]) * clampf(t / hop, 0.0, 1.0)
    var u_life := clampf(t / life, 0.0, 1.0)
    var fade_from: float = n.fade_from
    var a := 1.0 if u_life < fade_from else clampf(1.0 - (u_life - fade_from) / (1.0 - fade_from), 0.0, 1.0)
    var text: String = str(it.amount) + (n.crit_suffix if crit else "")
    var px_size := fs(size)
    # Width cached on the item until its text or size changes (shaping is the costly part).
    var key := "%s@%d" % [text, px_size]
    if it.get("_wk", "") != key:
        it._wk = key
        it._w = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px_size).x
    var k := float(art.scale)
    var base := scr(it.pos) + Vector2(dx - float(it._w) * 0.5, -50.0 - h - n.rise_px * rest)
    base = Vector2(roundf(base.x / k) * k, roundf(base.y / k) * k)
    var ink := Color(n.crit_outline if crit else n.outline, a)
    # Crit and heavy numbers: a full one-art-pixel outline; the many normal ones: a drop shadow
    # only (each pass is one more string per number on a full screen).
    for d in (n.ring if crit or heavy else ([] if _busy_numbers else n.shadow)):
        draw_string(font, base + d, text, HORIZONTAL_ALIGNMENT_LEFT, -1, px_size, ink)
    draw_string(font, base, text, HORIZONTAL_ALIGNMENT_LEFT, -1, px_size, Color(col, a))

# impact.json numbers, parsed once (colours, floats, the outline offsets).
func _number_style() -> Dictionary:
    var n: Dictionary = impact.cfg.numbers
    var o := float(n.outline_px)
    var d := {"ring": [Vector2(-o, 0), Vector2(o, 0), Vector2(0, -o), Vector2(0, o), Vector2(o, o)], "shadow": [Vector2(o, o)],
        "drift_px": n.drift_px, "crit_suffix": str(n.crit_suffix)}
    for key in ["busy", "size", "pop_size", "heavy_size", "crit_size", "crit_pop_size", "reduced_size"]:
        d[key] = int(n[key])
    for key in ["pop_sec", "hop_px", "hop_sec", "rebound", "rebound_sec", "rise_px", "fade_from"]:
        d[key] = float(n[key])
    for key in n.colors:
        d[key] = Color(str(n.colors[key]))
    return d

func _layer_hud():
    var h: Dictionary = flow.hud()
    var L: Dictionary = flow.ui.layout
    _drag_guide(h.guide)
    _bar_band(BattleFlow.rect(L.top_bar), false)
    # Wave progress: one segment per wave.
    var wr: Rect2 = BattleFlow.rect(L.waves)
    var n: int = h.waves.size()
    var gap := 6.0
    var seg_w := (wr.size.x - 150 - gap * (n - 1)) / n
    for i in range(n):
        var r := Rect2(wr.position.x + 150 + i * (seg_w + gap), wr.position.y + 8, seg_w, wr.size.y - 16)
        var col := Color("2d3f52")
        if h.waves[i] == "cleared":
            col = Color("f2c84b")
        elif h.waves[i] == "active":
            col = Color("7bead3")
        box(r, col)
    # KES-C-79: progress as icon + number (波次 / 击杀; a boss stage keeps "首领 n%").
    if h.wave_icon != "":
        icon(h.wave_icon, wr.position + Vector2(18, 20), Color.WHITE, 1)
    label(wr.position + Vector2(36 if h.wave_icon != "" else 0, 30), h.wave_label, 26, Color("7bead3"))
    # Shared HP with the temporary shield on top.
    var hr: Rect2 = BattleFlow.rect(L.hp)
    var bar := Rect2(hr.position + Vector2(150, 8), Vector2(hr.size.x - 150, hr.size.y - 16))
    # KES-C-37: the riveted bar frame around the shared HP, the heart icon at its left end.
    art.nine(self, "bar_frame", bar.grow(9))
    draw_rect(bar, Color("3a1e24"))
    var flash: bool = flow.sim.tick_count - fx.team_hit_tick < fx.ticks(flow.ui.fx.team_hit_sec)
    # KES-C-79 status bars: green is our HP (red is the enemy's).
    var ally := ui_color("bar", "ally")
    draw_rect(Rect2(bar.position, Vector2(bar.size.x * float(h.hp) / h.max_hp, bar.size.y)),
        ally.lightened(0.45) if flash else ally)
    if h.shield > 0:
        draw_rect(Rect2(bar.position, Vector2(bar.size.x * minf(1.0, float(h.shield) / h.max_hp), 6)), Color("bfe6ff"))
    icon("icon_heart", hr.position + Vector2(18, 20), Color.WHITE, 1)
    label(hr.position + Vector2(36, 30), flow.text("hp") % [h.hp, h.max_hp], 22)
    if h.shield > 0:
        dstr(bar.position + Vector2(0, 19), flow.text("shield") % h.shield, HORIZONTAL_ALIGNMENT_RIGHT,
            bar.size.x - 8, 18, Color("e8f6ff"))
    var tr: Rect2 = BattleFlow.rect(L.timer)
    # KES-C-66: battle time counting up; white while the time star is in reach, dim after.
    var tcol := Color.WHITE if h.star_ok else Color("8a93a3")
    icon("icon_clock", tr.position + Vector2(14, tr.size.y * 0.5), tcol, 1)
    center_label(Rect2(tr.position + Vector2(24, 0), tr.size - Vector2(24, 0)), h.timer, 40, tcol)
    # Pause button: two bars.
    var pr: Rect2 = BattleFlow.rect(L.pause)
    if not (art.nine(self, "button", pr) and icon("icon_pause", pr.get_center())):
        draw_rect(pr, C_BTN)
        draw_rect(pr, C_BTN_EDGE, false, 3)
        draw_rect(Rect2(pr.position + Vector2(30, 26), Vector2(12, 44)), Color.WHITE)
        draw_rect(Rect2(pr.position + Vector2(54, 26), Vector2(12, 44)), Color.WHITE)
    if h.next_wave:
        button(BattleFlow.rect(L.next_wave), flow.text("next_wave"), 30, "primary")
    if h.level_on:
        # KES-C-32 run level and XP toward the next one.
        var xr: Rect2 = BattleFlow.rect(L.xp_bar)
        draw_rect(xr.grow(3), C_INK)
        draw_rect(xr, Color("2d3f52"))
        draw_rect(Rect2(xr.position, Vector2(xr.size.x * clampf(float(h.xp) / maxf(1, h.xp_need), 0, 1), xr.size.y)), ui_color("bar", "xp"))
        dstr(Vector2(24, xr.end.y + 1), flow.text("level") % h.level, HORIZONTAL_ALIGNMENT_LEFT, 70, 18, Color("9fe8ff"))
    _boss_bar()
    _boons(h.get("boons", []))
    _hero_toasts(h.get("hero_toasts", []))
    for i in range(h.avatars.size()):
        _hero_chip(hero_chip_rect(i), h.avatars[i])
    _boss_banner()
    var now: int = fx_now()
    for it in fx.items:
        if it.kind == "flash" and not flow.low_fx:
            draw_rect(Rect2(0, 0, 720, 1280), Color(Color(it.color), 0.35 * (1.0 - BattleFx.age(it, now))))
    _huddle_guide(h.huddle_guide)
    _huddle_button(h.huddle)
    _stick()

# KES-C-132: one chip per shrine boon running: its name and seconds left in its colour, a bar that
# drains with the time left. The battle never stops for it.
var boons_drawn := 0
func _boons(list: Array):
    boons_drawn = 0
    for b in list:
        var r: Rect2 = b.rect
        var col := Color(str(b.color))
        box(r, Color(0.07, 0.1, 0.16, 0.85), col, 3.0)
        draw_rect(Rect2(r.position + Vector2(6, r.size.y - 9), Vector2((r.size.x - 12) * float(b.share), 4)), col)
        dstr(Vector2(r.position.x, r.position.y + r.size.y * 0.5 + 6), b.text, HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 22, col)
        boons_drawn += 1

# KES-C-132 本局拾取 under the chest: a strip with the coins and herbs picked up and one small card per
# item (its slot icon in its quality's rim; one sold over a full bag greyed and struck through), the sold
# line under it.
# Returns the height used.
var haul_drawn := false
var haul_sold_drawn := 0       # sold cells drawn struck through (tests)
func _haul_strip(r: Rect2, m: Dictionary) -> float:
    haul_drawn = true
    haul_sold_drawn = 0
    var h := r.size.y
    box(r, Color("1c3652"))
    var inner := box_inner(r)
    var tw := tag_width(m.title)
    _tag(Vector2(inner.position.x + 4, r.position.y + r.size.y * 0.5 - 15), m.title, "plain")
    var x := inner.position.x + tw + 16
    var cy := r.position.y + r.size.y * 0.5
    if m.empty:
        dstr(Vector2(x, cy + 9), m.empty_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 24, Color("8aa2b8"))
    else:
        if int(m.gold) > 0:
            icon("icon_gold", Vector2(x + 12, cy), Color.WHITE, 1)
            var gs: String = flow.text("plus") % int(m.gold)
            dstr(Vector2(x + 28, cy + 9), gs, HORIZONTAL_ALIGNMENT_LEFT, -1, 24, Color("ffd166"))
            x += 36 + font.get_string_size(gs, HORIZONTAL_ALIGNMENT_LEFT, -1, fs(24)).x + 8
        if int(m.herbs) > 0:
            var hs := "草药×%d" % int(m.herbs)
            dstr(Vector2(x, cy + 9), hs, HORIZONTAL_ALIGNMENT_LEFT, -1, 24, Color("7be37b"))
            x += font.get_string_size(hs, HORIZONTAL_ALIGNMENT_LEFT, -1, fs(24)).x + 12
        var n: int = m.items.size()
        var room := floori((inner.end.x - x) / 46.0)
        for i in range(mini(n, room)):
            var it: Dictionary = m.items[i]
            if i == room - 1 and n > room:
                dstr(Vector2(x, cy + 9), "+%d" % (n - i), HORIZONTAL_ALIGNMENT_LEFT, 40, 24, Color("ffe9a8"))
                break
            var cr := Rect2(Vector2(x, cy - 20), Vector2(40, 40))
            var sold: bool = it.to == "sold"
            draw_rect(cr, Color("10223a") if not sold else Color("2a2a30"))
            draw_rect(cr, kit_color(int(it.q)) if not sold else Color("6b6b75"), false, 3.0)
            icon(str(it.icon), cr.get_center(), Color.WHITE if not sold else Color(0.45, 0.45, 0.45), 1)
            if sold:
                # Sold over a full bag: greyed out and struck through (the line under the strip says how many, for how much).
                draw_line(cr.position + Vector2(4, 36), cr.position + Vector2(36, 4), Color("ffd166"), 3.0)
                haul_sold_drawn += 1
            elif it.get("better", false):
                _kit_view.better_badge(self, cr.position + Vector2(36, 4), 8.0)     # KES-C-137
            x += 46
    if m.sold_line != "":
        h += icon_row(Rect2(r.position.x, r.end.y + 2, r.size.x, 32), "", m.sold_line, 24, Color("ffd166")) + 2.0
    return h

# KES-C-140 the row under 本局拾取 (KitPages.wear_model): "▲ n 件比身上好" (the green triangle) and the
# 全部换上 button; after a press what it did (green) or why nothing moved (red).
var wear_drawn := {}           # the last row drawn: {line, button} (tests)
var wear_cy := 0.0             # where the view's rows stood when it was drawn (tests: the model's y)
func _wear_row(wm: Dictionary):
    var r: Rect2 = wm.rect
    var b: Rect2 = wm.button
    var side: bool = wm.side
    # The line: beside the chest over the button (side), else on the left of the row.
    var cy := r.position.y + 16.0 if side else r.position.y + r.size.y * 0.5
    var x := r.position.x + (0.0 if side else 8.0)
    var room := r.size.x if side else (b.position.x if b.size.x > 0.0 else r.end.x) - x - 8.0
    var col := Color("6fdc6f") if bool(wm.ok) else Color("ff9c8a")
    var s := str(wm.line)
    var badge: bool = int(wm.n) > 0 and bool(wm.ok) and s.begins_with("▲")
    if badge:
        s = s.substr(1).strip_edges()
    var k := fit(s, 24, room - (28.0 if badge else 0.0))
    var w := font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, k).x + (28.0 if badge else 0.0)
    if side:
        x += maxf(0.0, (r.size.x - w) * 0.5)
    if badge:
        _kit_view.better_badge(self, Vector2(x + 10, cy), 10.0)
        x += 28.0
    dstr(Vector2(x, cy + 9), s, HORIZONTAL_ALIGNMENT_LEFT, -1, k, col)
    if b.size.x > 0.0:
        button(b, str(wm.button_text), 26, "secondary")
    wear_drawn = {"line": str(wm.line), "button": b.size.x > 0.0, "side": side}

# KES-C-103 集合 button, from BattleFlow.huddle_model() (design 9.5: 可用 / 集合中 / 冷却 / 只剩一人).
func _huddle_button(m: Dictionary):
    huddle_drawn = ""
    if m.is_empty():
        return
    huddle_drawn = str(m.state)
    var c: Vector2 = m.center
    var r: float = m.radius
    var wood := ui_color("button", "secondary")
    var off := ui_color("button", "off")
    var lit: bool = m.state in ["ready", "active"]
    if m.state == "active":
        draw_arc(c, r + 9.0, 0, TAU, 72, Color.WHITE, 8.0, true)
    draw_circle(c, r + 2.0, C_INK)
    draw_circle(c, r, wood.lightened(0.25) if lit else off.darkened(0.15))
    var face := wood if lit else (off.darkened(0.45) if m.state == "cooldown" else off.darkened(0.25))
    draw_circle(c, r - 9.0, face)
    if m.state == "cooldown":
        # The cooldown gone so far, swept clockwise from 12 o'clock in a lighter grey.
        var a0 := -PI * 0.5
        var a1 := a0 + TAU * clampf(float(m.sweep), 0.0, 1.0)
        var pts := PackedVector2Array([c])
        var n := maxi(2, ceili(48.0 * (a1 - a0) / TAU))
        for i in range(n + 1):
            pts.append(c + Vector2.from_angle(lerpf(a0, a1, float(i) / n)) * (r - 9.0))
        if pts.size() >= 3:
            draw_colored_polygon(pts, Color(off.lightened(0.1), 0.85))
    var glyph := Color.WHITE if lit else Color(1, 1, 1, 0.28 if m.state == "cooldown" else 0.4)
    var g := c + Vector2(0, -r * 0.2)
    var tri := r * 0.18
    for d in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
        var tip: Vector2 = g + d * (r * 0.14)
        var base: Vector2 = g + d * (r * 0.14 + tri * 1.3)
        var n2 := Vector2(-d.y, d.x) * tri * 0.75
        draw_colored_polygon(PackedVector2Array([tip, base + n2, base - n2]), glyph)
    draw_circle(g, r * 0.07, glyph)
    if m.state == "cooldown":
        center_label(Rect2(c - Vector2(r, r), Vector2(r, r) * 2.0), str(m.left), 48, Color.WHITE)
    else:
        center_label(Rect2(c.x - r, c.y + r * 0.22, r * 2.0, r * 0.46), str(m.text), 24, glyph)

# KES-C-103 the one-time 集合 guide: everything dimmed but a round spotlight on the button with
# the select glow and the KES-C-80 fingertip, and one line in a bubble above it.
func _huddle_guide(m: Dictionary):
    if m.is_empty():
        return
    huddle_guide_drawn += 1
    var c: Vector2 = m.center
    var s: float = float(m.radius) + 12.0
    var dim := Color(C_INK, 0.72)
    var sq := Rect2(c - Vector2(s, s), Vector2(s, s) * 2.0)
    draw_rect(Rect2(0, 0, 720, sq.position.y), dim)
    draw_rect(Rect2(0, sq.end.y, 720, maxf(0.0, 1280.0 - sq.end.y)), dim)
    draw_rect(Rect2(0, sq.position.y, sq.position.x, sq.size.y), dim)
    draw_rect(Rect2(sq.end.x, sq.position.y, maxf(0.0, 720.0 - sq.end.x), sq.size.y), dim)
    # The square's four corners outside the circle: an arc and the corner point each.
    for q in range(4):
        var a0 := -PI * 0.5 + q * PI * 0.5
        var pts := PackedVector2Array()
        for i in range(13):
            pts.append(c + Vector2.from_angle(a0 + PI * 0.5 * i / 12.0) * s)
        pts.append(c + Vector2.from_angle(a0 + PI * 0.25) * s * sqrt(2.0))
        draw_colored_polygon(pts, dim)
    var glow := ui_color("edge", "select")
    draw_arc(c, s, 0, TAU, 72, glow, 6.0, true)
    var ph := float(Time.get_ticks_msec() % 1000) / 1000.0
    var f := c + Vector2(s * 0.45, s * 0.45)
    draw_circle(f, 16.0 + 16.0 * ph, Color(1, 1, 1, 0.5 * (1.0 - ph)))
    draw_circle(f, 13, C_INK)
    draw_circle(f, 10, Color.WHITE)
    var text: String = m.text
    var bw := clampf(font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs(30)).x + 56.0, 220.0, 680.0)
    var bh := 68.0
    var by := c.y - s - 30.0 - bh
    var bx := clampf(c.x - bw * 0.5, 20.0, 700.0 - bw)
    var br := Rect2(bx, by, bw, bh)
    var px := clampf(c.x, br.position.x + 24.0, br.end.x - 24.0)
    draw_colored_polygon(PackedVector2Array([Vector2(px - 14, br.end.y), Vector2(px + 14, br.end.y), Vector2(px, br.end.y + 18)]), glow)
    draw_rect(br, Color(C_INK, 0.94))
    draw_rect(br.grow(-1.5), glow, false, 3)
    _probe_frame("box", br, br.grow(-6))
    center_label(br.grow(-6), text, 30, glow)

# KES-C-64 floating stick while a stick finger is down: a thin ring at the press point and
# a knob where the finger is (kept inside the ring). Mostly transparent so the fight under
# it stays visible; nothing is drawn once the finger lifts.
func _stick():
    var m: Dictionary = flow.input.stick_model() if flow.overlay == "" else {}
    if m.is_empty():
        return
    stick_drawn += 1
    var o: Vector2 = m.origin
    var r: float = m.radius
    var kr := float(flow.ui.get("stick", {}).get("knob_px", 38))
    draw_circle(o, r, Color(C_INK, 0.18))
    draw_arc(o, r, 0, TAU, 64, Color(1, 1, 1, 0.45), 3, true)
    draw_circle(m.knob, kr, Color(1, 1, 1, 0.28))
    draw_arc(m.knob, kr, 0, TAU, 40, Color(1, 1, 1, 0.75), 3, true)

# KES-C-45: 0..1 once per second, for the guide hand.
# 0..1 blink from real time, for panels shown while the battle clock stands still.
func _ring() -> float:
    return 0.5 + 0.5 * sin(Time.get_ticks_msec() / 1000.0 * TAU)

func _pulse() -> float:
    var t: float = float(flow.sim.tick_count % flow.sim.hz) / flow.sim.hz
    return 1.0 - t

# KES-C-45 drag guide: a dashed arrow from the squad to the nearest enemy, a fingertip
# sliding along it and one line of text in a dark box above the squad.
# KES-C-116 hook: the screen offset of the field under the HUD (the dungeon view's camera), for HUD
# marks that point at ground spots.
func _hud_cam() -> Vector2:
    return Vector2.ZERO

func _drag_guide(g: Dictionary):
    if g.is_empty():
        return
    var a: Vector2 = scr(g.from) + _hud_cam()
    var b: Vector2 = scr(g.to) + _hud_cam()
    var col := Color("ffe08a")
    if a.distance_to(b) > 40:
        var dir := (b - a).normalized()
        var tip := b - dir * 40
        draw_dashed_line(a, tip, Color(col, 0.85), 6, 18)
        var n := Vector2(-dir.y, dir.x)
        draw_colored_polygon(PackedVector2Array([tip + dir * 26, tip + n * 18, tip - n * 18]), Color(col, 0.9))
        var t := 1.0 - _pulse()
        var f := a.lerp(tip, t)
        draw_circle(f, 26, Color(1, 1, 1, 0.25 + 0.35 * (1.0 - t)))
        draw_circle(f, 14, Color(1, 1, 1, 0.9))
    var tw := 520.0
    var y := clampf(a.y - 190, 240, 900)
    var r := Rect2(360 - tw * 0.5, y, tw, 64)
    draw_rect(r, Color(C_INK, 0.82))
    draw_rect(r, Color(col, 0.9), false, 3)
    center_label(r, str(g.text), 30, col)

# KES-C-37 top / bottom bar: the darkest palette colour with a wood rim (three art pixels)
# and a dark line on the field side.
func _bar_band(r: Rect2, top_edge: bool):
    var k := float(art.scale)
    draw_rect(r, C_INK if art.has("ui.panel") else C_BAR)
    if not art.has("ui.panel"):
        return
    var y := r.position.y if top_edge else r.end.y - 3 * k
    draw_rect(Rect2(r.position.x, y, r.size.x, 2 * k), C_WOOD)
    draw_rect(Rect2(r.position.x, y + (2 * k if top_edge else 0.0), r.size.x, k), Color("5a2e1e"))

# K05b: a wide HP bar for a boss on the field, under the top bar; blue during a rivet
# trial, gold while stunned, with a tick at the aftershock threshold.
func _boss_bar():
    var sim = flow.sim
    for m in sim.mobs:
        var u: Dictionary = sim.bcfg.units[m.unit]
        if not u.has("trial") or (m.id == sim.boss_id and not sim.boss_fight()):
            continue        # KES-C-116: the dungeon's boss bar from when it wakes
        var r: Rect2 = BattleFlow.rect(flow.ui.layout.boss_bar)
        draw_rect(r.grow(3), Color(0, 0, 0, 0.6))
        # KES-C-79: no skull here (the skull only means kills).
        art.nine(self, "bar_frame", r.grow(12))
        draw_rect(r, Color("3a1e24"))
        var col := Color("e2483d")
        if m.trial != null:
            col = C_RIVET
        elif m.stun > 0:
            col = C_STAR
        draw_rect(Rect2(r.position, Vector2(r.size.x * clampf(float(m.hp) / float(m.get("max_hp", u.hp)), 0.0, 1.0), r.size.y)), col)
        var name := str(flow.ui.unit_names.get(m.unit, m.unit))
        if m.has("phase"):
            # KES-C-31: a mark at each phase threshold; the label names the current phase.
            for i in range(1, sim.kit.phases.size()):
                var x: float = r.position.x + r.size.x * float(sim.kit.phases[i].below) - 2
                draw_rect(Rect2(x, r.position.y - 6, 4, 9), Color(1, 1, 1, 0.9))
                draw_rect(Rect2(x, r.end.y - 3, 4, 9), Color(1, 1, 1, 0.9))
            name += " · " + _phase_name(int(m.phase))
        elif u.has("aftershock"):
            draw_rect(Rect2(r.position.x + r.size.x * float(u.aftershock.below) - 1, r.position.y, 2, r.size.y),
                Color(1, 1, 1, 0.6))
        center_label(r, name, 18, Color.WHITE, -1)
        return

func _phase_color(i: int) -> Color:
    var cols: Array = flow.ui.boss.phase_colors
    return Color(str(cols[clampi(i, 0, cols.size() - 1)]))

func _phase_name(i: int) -> String:
    var names: Array = flow.ui.boss.phase_names
    return str(names[clampi(i, 0, names.size() - 1)])

# KES-C-129: a hero's level from kills, one line each under the top band (ui.json hero_toast),
# fading in and out; the battle does not stop for it.
func _hero_toasts(list: Array):
    var base: Rect2 = BattleFlow.rect(flow.ui.layout.hero_toast)
    for i in range(list.size()):
        var t: Dictionary = list[i]
        var a := clampf(minf(float(t.age) * 8.0, (1.0 - float(t.age)) * 4.0), 0.0, 1.0)
        var r := Rect2(base.position + Vector2(0, i * (base.size.y + 6) - 10.0 * float(t.age)), base.size)
        draw_rect(r, Color(C_INK, 0.72 * a))
        draw_rect(Rect2(r.position, Vector2(6, r.size.y)), Color(C_STAR, a))
        center_label(r, str(t.text), 26, Color(C_STAR.lightened(0.4), a))

# KES-C-31: a wide band across the field for banner_sec after a phase change, and
# "首领倒下" through the death show.
func _boss_banner():
    var sim = flow.sim
    var text := ""
    var col := Color.WHITE
    var k := 0.0
    if not sim.boss_death.is_empty():
        text = flow.text("boss_down")
        col = C_STAR
        k = clampf(float(sim.tick_count - sim.boss_death.start_tick) / maxf(1.0, sim.boss_death.end_tick - sim.boss_death.start_tick), 0, 1)
    else:
        var m = sim.find_mob(sim.boss_id)
        if m == null or not m.has("phase") or int(m.phase_tick) < 0:
            return
        var span: int = sim.ticks(float(sim.kit.banner_sec))
        if sim.tick_count - int(m.phase_tick) > span:
            return
        text = _phase_name(int(m.phase))
        col = _phase_color(int(m.phase)).lightened(0.45)
        k = float(sim.tick_count - int(m.phase_tick)) / span
    var a := clampf(minf(k * 6.0, (1.0 - k) * 4.0), 0.0, 1.0)
    var band := Rect2(0, 520, 720, 150)
    draw_rect(band, Color(0.05, 0.02, 0.02, 0.7 * a))
    draw_rect(Rect2(0, band.position.y, 720, 4), Color(col, a))
    draw_rect(Rect2(0, band.end.y - 4, 720, 4), Color(col, a))
    art.nine(self, "banner", Rect2(30, band.get_center().y - 48, 660, 96), Color(1, 1, 1, a))
    center_label(band, text, 60, Color(col, a))

# KES-C-31 death show: the boss flashes, sinks into the ground and fades while rings and
# debris spread from where it stood.
func _draw_boss_death(d: Dictionary):
    var sim = flow.sim
    var k := clampf(float(sim.tick_count - d.start_tick) / maxf(1.0, d.end_tick - d.start_tick), 0.0, 1.0)
    var f := scr(d.p)
    # KES-C-50: the rings and debris are pixel rings and chunks now (impact.gd boss_death);
    # low effects keeps only the boss sinking.
    var sink := clampf((k - 0.35) / 0.65, 0.0, 1.0)
    var alpha := 1.0 - sink
    var white: bool = k < 0.35 and int(sim.tick_count / 4.0) % 2 == 0 and not flow.low_fx
    var unit := str(d.get("unit", "ogre"))
    if mob_sprites.has(unit):
        # KES-C-37: the boss plays its down animation (whole pixels, no squash) and fades.
        var info: Dictionary = mob_sprites.down_info(unit, float(sim.tick_count - d.start_tick) / sim.hz,
            scr(sim.center).x > f.x, f)
        draw_texture_rect_region(info.texture, info.rect, info.region,
            Color(2.4, 2.4, 2.4, 1.0) if white else Color(1, 1, 1, alpha))
    else:
        var b := f + Vector2(0, -36 + 36 * sink)
        var body := Color.WHITE if white else Color(_phase_color(int(d.phase)), alpha)
        _xf(b, Vector2(1.0 + 0.3 * sink, 1.0 - 0.7 * sink))
        draw_circle(Vector2.ZERO, 38, Color(0.55, 0.08, 0.08, alpha))
        draw_circle(Vector2.ZERO, 33, body)
        _xf0()

# KES-C-89: hero i's chip in the top HUD band (layout hero_chips: left aid, lead, right aid).
func hero_chip_rect(i: int) -> Rect2:
    var hc: Dictionary = flow.ui.layout.hero_chips
    return Rect2(float(hc.x[i]), float(hc.y), float(hc.w), float(hc.h))

# KES-C-89 hero chip; KES-C-102 taller (design KES-C-94 9.4): a framed chip with the hero's bust
# and a gold level badge, the name ("试用" tag on a trial hero), its three skill icons in cast
# order (cooling down: dimmed with the whole seconds left; ready but short of mana: dimmed with
# 蓝; an empty slot dashed), the green HP bar with the shield on top and a thin blue mana bar
# under it. No skill ring any more (three skills each). The red hit flash, the gold return ring;
# downed: the bust darkens and the bar row says 倒下 (倒下 · 可扶起 with a gold ring while a
# revive is open). An empty slot: 空; a slot not unlocked yet: the lock.
func _hero_chip(bx: Rect2, a: Dictionary):
    var hc: Dictionary = flow.ui.layout.hero_chips
    var r := float(hc.r)
    draw_rect(bx, Color(C_INK, 0.9))
    draw_rect(bx.grow(-1.5), Color("33506d"), false, 3)
    var c := bx.position + Vector2(8 + r, 6 + r)
    if a.get("empty", false):
        draw_circle(c, r + 3, Color("1a2f47"))
        if a.get("locked", false):
            _lock(c, 1)        # KES-C-47: a slot not unlocked yet
        else:
            center_label(Rect2(c - Vector2(r, r), Vector2(r * 2, r * 2)), flow.text("slot_empty"), 18, Color("6f8aa5"))
        return
    draw_circle(c, r + 3, Color("1a2f47"))
    draw_arc(c, r + 2, 0, TAU, 40, Color("33506d"), 3)
    if not _chip_portrait(c, r, a.hero):
        draw_circle(c, r - 2, HERO_COLORS.get(a.hero, Color.WHITE).darkened(0.35))
        center_label(Rect2(c - Vector2(r, r), Vector2(r * 2, r * 2)), HERO_LETTER.get(a.hero, "?"), 22)
    if not a.down and impact.hero_hit_age(str(a.hero), fx_now()) < float(impact.cfg.hero_hit.tint_sec):
        # KES-C-65: the chip of the hero just hit flashes red around its rim.
        draw_arc(c, r + 2, 0, TAU, 40, Color(C_DANGER, 0.95), 4)
    if a.down:
        draw_circle(c, r, Color(C_INK, 0.62))
        if a.revivable:
            draw_arc(c, r + 2, 0, TAU, 40, Color(str(flow.ui.hero_bar.revive)), 3)
    if a.returning:
        draw_arc(c, r + 5, 0, TAU, 40, Color("ffc768"), 2)
    if a.has("level"):
        var lc := c + Vector2(-r * 0.72, r * 0.8)
        draw_circle(lc, 13, C_INK)
        draw_circle(lc, 11, Color("ffd166"))
        center_label(Rect2(lc - Vector2(11, 11), Vector2(22, 22)), str(int(a.level)), 12, Color("10233a"))
    var x0 := bx.position.x + float(hc.icon_x)
    var room := bx.end.x - x0 - 6
    var tw := 0.0
    if a.get("loan", false):
        tw = tag_width(flow.text("loan"))
        _tag(Vector2(bx.end.x - tw - 2, bx.position.y + 2), flow.text("loan"), "trial", float(hc.tag_h) - 4)
        tw += 4
    var name: String = flow.hero_names.get(a.hero, a.hero)
    var k := fit(name, 24, room - tw)
    dstr(Vector2(x0, bx.position.y + 4 + k * 0.86), name, HORIZONTAL_ALIGNMENT_LEFT, room - tw, k, Color("cfe3f5"))
    var isz := float(hc.icon)
    var skills: Array = a.get("skills", [])
    for i in range(int(a.get("slots", 3))):
        var ir := Rect2(x0 + i * (isz + float(hc.icon_gap)), bx.position.y + float(hc.icon_y), isz, isz)
        if i >= skills.size():
            _dashed(ir, Color("3a4656"))
            continue
        var sk: Dictionary = skills[i]
        var dim: bool = sk.cooling or sk.no_mana or a.down
        _skill_icon(ir, str(sk.glyph), str(sk.school), dim)
        if sk.cooling and not a.down:
            var t := str(int(sk.secs))
            var kk := fs(24)
            var p := Vector2(ir.position.x, ir.get_center().y + kk * 0.36).round()
            draw_string_outline(font, p, t, HORIZONTAL_ALIGNMENT_CENTER, ir.size.x, kk, 6, C_INK)
            dstr(p, t, HORIZONTAL_ALIGNMENT_CENTER, ir.size.x, 24, Color.WHITE)
        elif sk.no_mana and not a.down:
            var kk := fs(24)
            var p := Vector2(ir.position.x, ir.get_center().y + kk * 0.36).round()
            draw_string_outline(font, p, flow.text("chip_mana"), HORIZONTAL_ALIGNMENT_CENTER, ir.size.x, kk, 6, C_INK)
            dstr(p, flow.text("chip_mana"), HORIZONTAL_ALIGNMENT_CENTER, ir.size.x, 24, Color("6fb0ff"))
    var bar_y := bx.position.y + float(hc.icon_y) + isz + 6
    var hb := Rect2(bx.position.x + 8, bar_y, bx.size.x - 16, float(hc.bar_h))
    if a.down:
        var s: String = flow.text("hero_down_revive" if a.revivable else "hero_down")
        var col := Color(str(flow.ui.hero_bar.revive)) if a.revivable else Color("ff8a7a")
        # V-304: the font's own 12 px, so the line keeps to the bar's row.
        var kd := fit(s, int(hc.status_px), hb.size.x)
        dstr(Vector2(hb.position.x, hb.end.y + 2), s, HORIZONTAL_ALIGNMENT_LEFT, hb.size.x, kd, col)
        return
    draw_rect(hb.grow(2), C_INK)
    draw_rect(hb, Color("3a1e24"))
    draw_rect(Rect2(hb.position, Vector2(roundf(hb.size.x * clampf(float(a.hp) / maxf(1.0, a.max_hp), 0.0, 1.0)), hb.size.y)),
        Color(str(flow.ui.hero_bar.color)))
    if int(a.shield) > 0:
        draw_rect(Rect2(hb.position, Vector2(roundf(hb.size.x * minf(1.0, float(a.shield) / maxf(1.0, a.max_hp))), 3)),
            Color(str(flow.ui.hero_bar.shield)))
    if float(a.get("mana_max", 0.0)) > 0.0:
        var mb := Rect2(hb.position.x, hb.end.y + 2, hb.size.x, float(hc.mana_h))
        draw_rect(mb.grow(1), C_INK)
        draw_rect(mb, Color("1c2a4a"))
        draw_rect(Rect2(mb.position, Vector2(roundf(mb.size.x * clampf(float(a.mana) / float(a.mana_max), 0.0, 1.0)), mb.size.y)),
            Color(str(flow.ui.hero_bar.get("mana", "4f8fff"))))

# The upper body of the hero's south idle frame at 2x (hero_chips crop, art pixels inside the
# cell), centred in the chip's circle; false when the set is missing.
func _chip_portrait(c: Vector2, r: float, id: String) -> bool:
    if not sprites.has(id):
        return false
    var fr := Rect2(sprites.atlas(id).frame_rect("idle", "S", 0))
    var cr: Array = flow.ui.layout.hero_chips.crop
    var region := Rect2(fr.position + Vector2(cr[0], cr[1]), Vector2(cr[2], cr[3]))
    var size := region.size * 2.0
    draw_texture_rect_region(sprites.sets[id].tex.idle, Rect2((c - size * 0.5).round(), size), region)
    return true

func _layer_overlay():
    match flow.overlay:
        "":
            return
        "pause":
            _dim()
            var r: Rect2 = flow.layout("panel")
            panel(r)
            # KES-C-142: the stage under the title ("噩梦 1-2 突破盾墙" on a nightmare stage), above 继续.
            center_label(Rect2(r.position, Vector2(r.size.x, 100)), flow.text("pause"), 40, Color("ffc865"), 4.0)
            center_label(Rect2(r.position + Vector2(0, 74), Vector2(r.size.x, 28)), flow.stage_label(), 24, Color("cfe3f5"))
            var b: Dictionary = flow.ui.layout.panel_buttons
            # KES-C-79: 继续 is the main action; 重试 secondary; 退出 red (it asks first).
            button(BattleFlow.rect(b.resume), flow.text("resume"), 30, "primary")
            if b.has("control"):
                button(BattleFlow.rect(b.control), _control_text(), 30, "normal")
            button(BattleFlow.rect(b.lift), flow.text("lift_on") if flow.lift_mode else flow.text("lift_off"), 30, "normal")
            button(BattleFlow.rect(b.sfx), flow.text("sfx_on") if flow.sfx_on else flow.text("sfx_off"), 30, "normal")
            if b.has("fx"):
                button(BattleFlow.rect(b.fx), flow.text("fx_low") if flow.low_fx else flow.text("fx_full"), 30, "normal")
            button(BattleFlow.rect(b.retry), flow.text("retry"), 30, "secondary", "", Color.WHITE, "icon_retry")
            button(BattleFlow.rect(b.quit), flow.text("quit"), 30, "danger")
        "confirm":
            _dim()
            var r: Rect2 = flow.layout("panel")
            panel(r)
            center_label(Rect2(r.position + Vector2(0, 180), Vector2(r.size.x, 100)),
                flow.text("confirm_" + flow.confirm_action), 38, Color("ffc865"))
            center_label(Rect2(r.position + Vector2(0, 290), Vector2(r.size.x, 80)),
                flow.confirm_note(), 26)
            var b: Dictionary = flow.ui.layout.confirm_buttons
            button(BattleFlow.rect(b.yes), flow.text("yes"), 30, "danger")
            button(BattleFlow.rect(b.no), flow.text("no"), 30, "normal")
        "choice":
            _dim()
            var r := Rect2(40, 360, 640, 520)
            panel(r)
            center_label(Rect2(r.position + Vector2(0, 30), Vector2(r.size.x, 80)),
                flow.choice_title(), 32, Color("ffc865"))
            for o in flow.choice_model():
                var cr: Rect2 = BattleFlow.rect(flow.ui.layout.choice_cards[o.id])
                card(cr, Color("f2c84b"))
                center_label(Rect2(cr.position + Vector2(0, 30), Vector2(cr.size.x, 70)), o.title, 34, Color("ffd166"))
                dmstr(cr.position + Vector2(16, 160), o.desc, HORIZONTAL_ALIGNMENT_CENTER,
                    cr.size.x - 32, 26, -1, Color.WHITE)
        "levelup":
            _dim()
            _levelup_panel()
        "result":
            _dim()
            _result_panel()
            if flow.showing():
                show_view.draw(self, flow.show)     # KES-C-122: the gift's show over the result
        "map":
            _map()
        "prepare":
            _prepare_panel()
        "hero":
            _hero_panel()
        "bag":
            _kit_view.bag(self, flow.kit)        # KES-C-100 背包
        "market":
            _kit_view.market(self, flow.kit)     # KES-C-100 市场
        "workshop":
            _workshop_panel()
        "tree":
            _tree_panel()
        "tavern":
            _tavern_panel()
        "codex":
            _codex_panel()
        "home":
            _home()
        "settings":
            _home()
            _dim()
            ui_popup_from = ui_boxes.size()
            _settings_panel()
        "notice":
            if flow.after_notice == "home":
                _home()
            _dim()
            var r: Rect2 = flow.layout("notice_panel")
            panel(r)
            if flow.save_notice == "wiped":
                # KES-C-102 (design KES-C-94 9.6): "游戏大改版", "旧存档已重置" and 开始新档 only, in a gold rim.
                draw_rect(r.grow(-6), C_GOLD, false, 6)
                center_label(Rect2(r.position + Vector2(0, 60), Vector2(r.size.x, 70)), flow.text("wipe_title"), 48, Color("ffc865"))
                center_label(Rect2(r.position + Vector2(0, 150), Vector2(r.size.x, 60)), flow.text("wipe_line"), 30, Color.WHITE)
            else:
                dmstr(r.position + Vector2(40, 110), flow.notice_text(), HORIZONTAL_ALIGNMENT_CENTER,
                    r.size.x - 80, 32, -1, Color("ffc865"))
            button(flow.layout("notice_ok"), flow.notice_button(), 34, "primary")
    _intro_layer()

# KES-C-80 first-time intro (C-72 方案 A 引导: 页签发光 → 功能页聚光一步 → 点空白跳过): the page
# dimmed except the step's target, which gets the select glow and a pulsing fingertip, and the
# step's line in a bubble above or below it. A tap off the target skips (BattleFlow._intro_press).
func _intro_layer():
    ui_intro_from = ui_boxes.size()
    var m: Dictionary = flow.intro_model()
    if m.is_empty():
        return
    var t: Rect2 = m.rect
    var dim := Color(C_INK, 0.72)
    draw_rect(Rect2(0, 0, 720, t.position.y), dim)
    draw_rect(Rect2(0, t.end.y, 720, maxf(0.0, 1280.0 - t.end.y)), dim)
    draw_rect(Rect2(0, t.position.y, t.position.x, t.size.y), dim)
    draw_rect(Rect2(t.end.x, t.position.y, maxf(0.0, 720.0 - t.end.x), t.size.y), dim)
    var glow := ui_color("edge", "select")
    draw_rect(t.grow(3), glow, false, 6)
    # The fingertip on the target's lower right, a ring growing out of it once a second.
    var ph := float(Time.get_ticks_msec() % 1000) / 1000.0
    var f := t.position + t.size * Vector2(0.72, 0.72)
    draw_circle(f, 16.0 + 16.0 * ph, Color(1, 1, 1, 0.5 * (1.0 - ph)))
    draw_circle(f, 13, C_INK)
    draw_circle(f, 10, Color.WHITE)
    var text: String = m.text
    var bw := clampf(font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs(30)).x + 56.0, 220.0, 680.0)
    var bh := 68.0
    var above: bool = t.get_center().y > 640.0
    var by := clampf(t.position.y - 30.0 - bh if above else t.end.y + 30.0, 8.0, 1280.0 - bh - 8.0)
    var bx := clampf(t.get_center().x - bw * 0.5, 20.0, 700.0 - bw)
    var br := Rect2(bx, by, bw, bh)
    # The bubble's point toward the target.
    var px := clampf(t.get_center().x, br.position.x + 24.0, br.end.x - 24.0)
    var tip := PackedVector2Array([Vector2(px - 14, br.end.y), Vector2(px + 14, br.end.y), Vector2(px, br.end.y + 18)]) if above \
        else PackedVector2Array([Vector2(px - 14, br.position.y), Vector2(px + 14, br.position.y), Vector2(px, br.position.y - 18)])
    draw_colored_polygon(tip, glow)
    draw_rect(br, Color(C_INK, 0.94))
    draw_rect(br.grow(-1.5), glow, false, 3)
    _probe_frame("box", br, br.grow(-6))
    center_label(br.grow(-6), text, 30, glow)

func _levelup_panel():
    var m: Dictionary = flow.levelup_model()
    var r: Rect2 = flow.levelup_panel()
    panel(r)
    center_label(Rect2(r.position + Vector2(0, 20), Vector2(r.size.x, 80)), m.title, 34, Color("ffc865"))
    # KES-C-57: every line stays clear of the card's frame art: the name between the top corners
    # and the side tabs (the nine-slice seam about 240..267 px from the top, reaching ~50 px in),
    # the description below the tabs, at most five lines above the bottom corners of the 480 px
    # card. Rows and insets: ui.json levelup_text; tests/c57_text_fit.gd checks every description.
    var T: Dictionary = flow.ui.layout.levelup_text
    for c in m.cards:
        var cr: Rect2 = c.rect
        var col := Color(c.color)
        card(cr, Color("ffd166") if c.evolve else col, 6.0 if c.evolve else 3.0)
        var ic := cr.position + Vector2(cr.size.x * 0.5, float(T.icon_y))
        draw_circle(ic, 42, col.darkened(0.55))
        if c.evolve and art.has("fx.level_up"):
            art.draw_fx(self, "fx.level_up", ic + Vector2(0, 10), art.frame_at("fx.level_up", flow.sim.tick_count / float(flow.sim.hz)))
        if not icon(_upgrade_icon(c), ic, Color(col.lightened(0.35), 1.0)):
            draw_colored_polygon(Shapes.star(ic, 30 if c.evolve else 22), col)
        var ni := float(T.name_inset)
        if c.tag != "":
            center_label(Rect2(cr.position.x + ni, cr.position.y + float(T.tag_y), cr.size.x - 2.0 * ni, float(T.tag_h)), c.tag, 22,
                Color("ffd166") if c.evolve else Color("cfe3f5"))
        center_label(Rect2(cr.position.x + ni, cr.position.y + float(T.name_y), cr.size.x - 2.0 * ni, float(T.name_h)), c.name, 30,
            Color("ffd166") if c.evolve else Color.WHITE)
        var di := float(T.desc_inset)
        dmstr(Vector2(cr.position.x + di, cr.position.y + float(T.desc_y)), c.desc, HORIZONTAL_ALIGNMENT_CENTER,
            cr.size.x - 2.0 * di, int(T.desc_size), -1, Color("e8f6ff"))
    if m.owned_line != "":
        var pin := frame_inner("panel", r)       # KES-C-57: inside the wood rim, not on it
        dmstr(Vector2(pin.position.x, r.position.y + r.size.y - 100), m.owned_line, HORIZONTAL_ALIGNMENT_LEFT,
            pin.size.x, 22, 2, Color("cfe3f5"))

# KES-C-37: the icon for a level-up card (pixel_art.json upgrade_icons by upgrade id).
func _upgrade_icon(c: Dictionary) -> String:
    var icons: Dictionary = art.cfg.get("upgrade_icons", {})
    return str(icons.get(str(c.get("id", "")), icons.get("_default", "icon_attack")))

func _dim():
    draw_rect(Rect2(0, 0, 720, 1280), Color(0, 0, 0, 0.5))

func _result_panel():
    var m: Dictionary = flow.result_model()
    var r: Rect2 = BattleFlow.rect(flow.ui.layout.result_panel)
    panel(r)
    var win: bool = m.outcome == "victory"
    var x := r.position.x
    var y := r.position.y
    # KES-C-52: every line stays inside the wood frame (ix .. ix + iw).
    var inner := frame_inner("panel", r)
    var ix := inner.position.x
    var iw := inner.size.x
    art.nine(self, "banner", Rect2(x + 60, y + 18, r.size.x - 120, 96), Color.WHITE if win else Color(0.6, 0.6, 0.7))
    # KES-C-45: a defeat's reason is the big headline ("全队倒下", "主动退出"), "失败" moves to the line below.
    center_label(Rect2(x, y + 20, r.size.x, 90), m.headline, 64, Color("ffd166") if win else Color("ff6b5e"))
    var sub: String = "%s · %s" % [m.stage_label, m.reason_text] if win else flow.text("defeat_line") % m.stage_label
    center_label(Rect2(ix, y + 110, iw, 40), sub, 24, Color("cfe3f5"))
    # KES-C-79: time, HP left and kills as icon chips (a boss stage: the skull and 首领).
    var mins := floori(m.time / 60.0)
    var t := "%d:%04.1f" % [mins, m.time - mins * 60]
    var chips: Array = [["icon_clock", t], ["icon_heart", str(m.hp)],
        ["icon_skull", flow.text("boss_tag") if m.boss and win else ("%d/%d" % [m.kills, m.total] if m.total > 0 else str(m.kills))]]
    var widths: Array = chips.map(func(c): return maxf(150.0, _parts_width([{"icon": c[0]}, c[1]], fs(24), 1) + 34.0))
    var cx: float = x + (r.size.x - (float(widths[0]) + float(widths[1]) + float(widths[2]) + 16.0)) * 0.5
    for i in range(3):
        chip(Rect2(cx, y + 150, float(widths[i]), 48), chips[i][0], chips[i][1], Color.WHITE)
        cx += float(widths[i]) + 8.0
    draw_rect(Rect2(x + 42, y + 206, r.size.x - 84, 3), Color("5a2e1e"))
    var L: Dictionary = flow.ui.layout
    var C: Dictionary = L.result_cells
    # KES-C-80: before 关卡星章 opened the run is not rated: no star row, the rewards move up.
    var lift := 0.0 if m.rated else float(C.y) - (y + 226.0)
    if m.rated:
        # K05b: this run's three stars; an item only held from an earlier run stays dim gold.
        var sy: float = L.result_stars_y
        var keys := ["clear", "hp", "time"]
        for i in range(3):
            var k: String = keys[i]
            var c := Vector2(L.result_star_x[i], sy)
            _star(c, 30, m.stars[k], m.best[k])
            center_label(Rect2(c.x - 90, sy + 34, 180, 36), m.star_labels[k], 24,
                Color("ffe9a8") if m.stars[k] else Color("8aa2b8"))
        center_label(Rect2(x, sy + 72, r.size.x, 36), flow.text("best") % m.best_count, 24, Color("cfe3f5"))
        draw_rect(Rect2(x + 42, y + 354, r.size.x - 84, 3), Color("5a2e1e"))
    # Reward cells: icon and number (or item name), the item's quality rim, 首通 / 新 tags.
    var cells: Array = m.cells
    var per := int(C.per_row)
    var cy := float(C.y) - lift
    var kit_chest := {}
    if flow.kit_on():
        # KES-C-100 (design 11.5): coins, XP and tickets as small chips, then the chest (closed until
        # tapped; its items are already in the bag). KES-C-132: on a first clear whose 新功能 strip and
        # slot line fill the panel, 本局拾取 is one more chip (the bag and the items picked up).
        if m.get("haul", {}).get("chip", false):
            cells = cells + [{"icon": "icon_bag", "text": m.haul.chip_text, "q": -1, "tag": "", "gear": false}]
        _kit_view.reward_chips(self, cells, cy)
        kit_chest = flow.kit.chest_model(lift)
        _kit_view.chest_area(self, kit_chest)
        cy = (kit_chest.rect.end.y if not kit_chest.is_empty() else cy + 48.0) + 8.0
    else:
        for row in range(ceili(cells.size() / float(per))):
            var n := mini(per, cells.size() - row * per)
            var x0 := x + (r.size.x - n * float(C.w) - (n - 1) * float(C.gap)) * 0.5
            for j in range(n):
                var cell: Dictionary = cells[row * per + j]
                _reward_cell(Rect2(x0 + j * (float(C.w) + float(C.gap)), cy, float(C.w), float(C.h)), cell)
            cy += float(C.h) + float(C.gap)
        cy = maxf(cy + 4.0, float(C.y) - lift + float(C.h) + 12.0)
    haul_drawn = false
    # KES-C-130's elite items are among the receipt's finds: 本局拾取 lists them with what lay on the
    # ground (PM C-132#7), so their own 精英掉落 line (result_model finds_line) is not drawn as well.
    if not m.get("haul", {}).is_empty():
        if m.haul.get("chip", false):
            haul_drawn = true      # a first clear that also opened something: the haul is a reward chip
        else:
            cy += _haul_strip(Rect2(ix + 8, cy + 2, iw - 16, 56), m.haul) + 8.0
    wear_drawn = {}
    if flow.kit_on():
        var wm: Dictionary = flow.kit.wear_model(lift)
        if not wm.is_empty():
            _wear_row(wm)
            if not bool(wm.side):
                wear_cy = cy
                cy = wm.rect.end.y + 4.0
    var bottom: float = BattleFlow.rect(L.result_main).position.y - 4.0
    if not m.unlocks.items.is_empty():
        cy += _unlock_strip(Rect2(ix + 8, cy + 2, iw - 16, 60), m.unlocks) + 8.0
    if m.slot_line != "":
        cy += icon_row(Rect2(ix, cy, iw, 32), "", m.slot_line, 24, Color("7bead3")) + 4.0   # KES-C-47
    # KES-C-140: 受伤最多 and the hint give way when the 全部换上 row (or anything above) leaves no room above
    # the buttons.
    if m.worst_unit != "" and cy + 32.0 <= bottom:
        cy += icon_row(Rect2(ix, cy, iw, 32), "", flow.text("worst") % [m.worst_name, m.worst_damage], 24, Color("cfe3f5")) + 4.0
    if m.hint != "" and cy + 32.0 <= bottom:
        cy += icon_row(Rect2(ix, cy, iw, 32), "", m.hint, 24, Color("ffc865")) + 4.0
    if m.save_failed:
        icon_row(Rect2(ix, cy, iw, 32), "", flow.text("save_failed"), 24, Color("ff9c8a"))
    if m.trial:
        icon_row(Rect2(ix, cy, iw, 32), "", flow.text("trial_result"), 24, Color("ffc865"))
    # KES-C-79: one main button (下一关, else 重试), then 重试 and 回据点.
    var b: Dictionary = flow.result_buttons()
    if b.main_kind == "home":
        # KES-C-80: a feature with an intro opened, 回据点 leads (重试 and 下一关 under it).
        button(b.main, flow.result_intro_text(), 36, "primary", "", Color.WHITE, "icon_fort")
        button(b.retry, flow.text("retry"), 30, "normal", "", Color.WHITE, "icon_retry")
        if b.has("next"):
            button(b.next, flow.text("next_stage"), 30, "normal", "", Color.WHITE, "icon_stage")
        if flow.kit_on():
            _kit_view.popup(self, flow.kit)
        return
    if b.main_kind == "next":
        button(b.main, flow.text("next_stage"), 36, "primary", "", Color.WHITE, "icon_stage")
        button(b.retry, flow.text("retry"), 30, "normal", "", Color.WHITE, "icon_retry")
    else:
        button(b.main, flow.text("retry"), 36, "primary", "", Color.WHITE, "icon_retry")
    button(b.home, flow.text("to_home"), 30, "normal", "", Color.WHITE, "icon_fort")
    if flow.kit_on():
        _kit_view.popup(self, flow.kit)     # KES-C-100: a chest item's detail

# KES-C-80 新功能 strip on the result: the first feature's icon, the yellow 新功能 tag and the
# names of what this first clear opened; with 酒馆 a second line with the tickets saved up.
# Returns the height used.
func _unlock_strip(r: Rect2, u: Dictionary) -> float:
    var h := r.size.y + (36.0 if u.banked != "" else 0.0)
    var sr := Rect2(r.position, Vector2(r.size.x, h))
    box(sr, Color("1c3652"))
    var inner := box_inner(sr)
    icon(str(u.items[0].icon), Vector2(inner.position.x + 22, r.position.y + r.size.y * 0.5), Color.WHITE, 1)
    var tw := tag_width(flow.text("unlock_new"))
    _tag(Vector2(inner.position.x + 44, r.position.y + r.size.y * 0.5 - 15), flow.text("unlock_new"), "new")
    var lx := inner.position.x + 44 + tw + 10
    var line: String = u.line
    dstr(Vector2(lx, r.position.y + r.size.y * 0.5 + 9), line, HORIZONTAL_ALIGNMENT_LEFT, -1, fit(line, 24, inner.end.x - lx - 4), Color.WHITE)
    if u.banked != "":
        center_label(Rect2(inner.position.x, r.end.y - 10, inner.size.x, 36), u.banked, 24, Color("ffe9a8"))
    return h

# One reward: icon (2x) over its number or name; gear in its quality's rim, n copies as ×n.
func _reward_cell(r: Rect2, c: Dictionary):
    var rim := (kit_color(int(c.q)) if c.get("kit", false) else quality_color(int(c.q))) if int(c.q) >= 0 else (Color("ffd166") if c.gear else C_BTN_EDGE)
    box(r, Color("1c3652"), rim, 4.0 if c.gear else 3.0)
    icon(str(c.icon), r.position + Vector2(r.size.x * 0.5, 46), Color.WHITE, 2)
    var s: String = c.text
    dstr(Vector2(r.position.x, r.position.y + 96), s, HORIZONTAL_ALIGNMENT_CENTER, r.size.x, fit(s, 24, r.size.x - 20), Color.WHITE)
    if int(c.get("n", 1)) > 1:
        dstr(r.position + Vector2(0, 40), flow.text("times") % int(c.n), HORIZONTAL_ALIGNMENT_RIGHT, r.size.x - 14, 24, Color("ffe9a8"))
    if c.tag != "":
        _tag(r.position + Vector2(6, -10), c.tag, "new")

# KES-C-52: an optional pixel icon and a line of text centred together in r; the text gets the
# width the icon leaves, so the two never overlap. Too long for 24 px on one line, it wraps onto
# a second line (the icon centred on both), broken at a list separator when one fits;
# longer still, it shrinks a grid step at a time. Returns the height used: r.size.y, plus one
# line when wrapped.
const ICON_GAP := 6.0
const ROW_MIN := 24
const BREAKS := ["、", "，", " · "]
func icon_row(r: Rect2, icon_name: String, s: String, size: int, col: Color) -> float:
    var iw := icon_width(icon_name) if icon_name != "" else 0.0
    var room := r.size.x - (iw + ICON_GAP if iw > 0.0 else 0.0)
    var k := fit(s, size, room)
    var two: Array = []
    if font_grid > 0 and k < fs(ROW_MIN):
        two = split_two(s, room, fs(ROW_MIN))
        if not two.is_empty():
            k = fs(ROW_MIN)
    var lh := font.get_height(k) if not two.is_empty() else 0.0
    var tw := room if not two.is_empty() else font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, k).x
    var total := tw + (iw + ICON_GAP if iw > 0.0 else 0.0)
    var x0 := r.position.x + maxf(0.0, (r.size.x - total) * 0.5)
    if iw > 0.0:
        icon(icon_name, Vector2(x0 + iw * 0.5, r.position.y + (r.size.y + lh) * 0.5))
        x0 += iw + ICON_GAP
    var base := Vector2(x0, r.position.y + r.size.y * 0.5 + k * 0.36)
    if two.is_empty():
        dstr(base, s, HORIZONTAL_ALIGNMENT_LEFT, -1, k, col)
    elif two.size() == 2:
        dstr(base, two[0], HORIZONTAL_ALIGNMENT_CENTER, room, k, col)
        dstr(base + Vector2(0, lh), two[1], HORIZONTAL_ALIGNMENT_CENTER, room, k, col)
    else:
        dmstr(base, s, HORIZONTAL_ALIGNMENT_CENTER, room, k, 2, col)
    return r.size.y + lh

# Two lines of s at k px within width: [first, second] split at the separator nearest the
# middle whose halves both fit (the separator ends the first line; " · " is dropped), or
# [s] when only the font's own wrapping fits it in two lines, or [] when nothing does.
func split_two(s: String, width: float, k: int) -> Array:
    var best: Array = []
    var best_w := INF
    for sep in BREAKS:
        var at := s.find(sep)
        while at > 0:
            var a := s.substr(0, at + (0 if sep == " · " else sep.length()))
            var b := s.substr(at + sep.length())
            var wa := font.get_string_size(a, HORIZONTAL_ALIGNMENT_LEFT, -1, k).x
            var wb := font.get_string_size(b, HORIZONTAL_ALIGNMENT_LEFT, -1, k).x
            if wa <= width and wb <= width and maxf(wa, wb) < best_w:
                best = [a, b]
                best_w = maxf(wa, wb)
            at = s.find(sep, at + 1)
    if not best.is_empty():
        return best
    var m := font.get_multiline_string_size(s, HORIZONTAL_ALIGNMENT_CENTER, width, k)
    return [s] if roundi(m.y / font.get_height(k)) <= 2 else []

# Star icon: bright when earned now, dim gold when held from before, dark otherwise.
func _star(c: Vector2, r: float, now: bool, held: bool):
    # KES-C-37: the star icon (bright / dim gold / dark).
    if icon("icon_star", c, Color.WHITE if now else (Color(0.7, 0.6, 0.35) if held else Color(0.25, 0.25, 0.32))):
        return
    var poly := Shapes.star(c, r)
    if now:
        draw_colored_polygon(poly, C_STAR)
    elif held:
        draw_colored_polygon(poly, Color(C_STAR, 0.45))
    else:
        draw_colored_polygon(poly, Color("243a52"))
    draw_polyline(closed(poly), Color("ffe9a8") if now else Color("6f8aa4"), 2, true)

# K05b campaign map; KES-C-79 选关 (L1): the header, the chapter tab, one row per stage from
# the last at the top (flag, name, best stars, 首领 tag; the picked one in the select glow;
# a locked one dashed with its lock and "通关 1-4") and 出战 with the picked stage.
func _map():
    var m: Dictionary = flow.map_page()
    screen_bg()
    if m.nightmare:
        draw_rect(Rect2(Vector2.ZERO, Vector2(720, 1280)), NM_TINT)     # KES-C-142: the page goes dark red in 噩梦
    page_header(flow.text("map"), "icon_stage")
    _chapter_tabs(m.chapters)
    _map_modes(m.modes)
    for n in m.nodes:
        var r: Rect2 = n.rect
        if not n.unlocked:
            _dashed(r, NM_LOCKED if n.nightmare else ui_color("edge", "locked"))
            _lock(r.position + Vector2(56, r.size.y * 0.5))
            dstr(r.position + Vector2(108, 56), n.label, HORIZONTAL_ALIGNMENT_LEFT, -1, 36, Color("8aa2b8"))
            dstr(r.position + Vector2(108, 104), n.lock_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 24, Color("8aa2b8"))
        else:
            var fill := NM_FILL if n.nightmare else Color("1c3652")      # KES-C-142: dark red rows on 噩梦
            var edge := NM_EDGE if n.nightmare else C_BTN_EDGE
            box(r, fill, ui_color("edge", "select") if n.current else edge, 6.0 if n.current else 3.0)
            icon("icon_stage", r.position + Vector2(56, r.size.y * 0.5), Color.WHITE, 2)
            dstr(r.position + Vector2(108, 56), n.label, HORIZONTAL_ALIGNMENT_LEFT, -1, 36, Color.WHITE)
            var keys := ["clear", "hp", "time"]
            for k in range(3 if m.stars_on else 0):
                var at := r.position + Vector2(126 + k * 44, 100)
                if not icon("icon_star", at, Color.WHITE if n.stars[keys[k]] else Color(0.25, 0.25, 0.32), 2):
                    _star(at, 16, false, n.stars[keys[k]])
        if n.boss:
            _tag(r.position + Vector2(r.size.x - 96, 16), flow.text("boss_tag"), "boss")
        if n.nightmare:
            _cap_plate(r, str(n.cap_text), n.unlocked)
    button(flow.layout("map_go"), m.go, 36, ("danger" if m.nightmare else "primary") if m.can_go else "off")

# KES-C-142 噩梦 colours: the page tint, a nightmare stage row's fill and edge, a locked row's dashes.
const NM_TINT := Color(0.42, 0.04, 0.08, 0.38)
const NM_FILL := Color("3a1620")
const NM_EDGE := Color("b0464a")
const NM_LOCKED := Color("7a3a40")

# KES-C-142: the 普通 / 噩梦 switch under the chapter tabs (nothing while it is hidden): the side on show
# lit (噩梦 red), the other plain.
func _map_modes(modes: Array):
    for md in modes:
        var r: Rect2 = md.rect
        var kind := ("danger" if md.id == "nightmare" else "secondary") if md.on else "normal"
        button(r, str(md.text), 24, kind)

# KES-C-142: a nightmare stage row's drop level cap on its right ("Lv 11" after a small chest), under the
# 首领 tag of a boss stage.
func _cap_plate(r: Rect2, s: String, lit: bool):
    var k := 22
    var w := 44.0 + font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs(k)).x + 16.0
    var pr := Rect2(r.end.x - w - 16, r.position.y + r.size.y - 60, w, 44)
    box(pr, Color("2a1018"), NM_EDGE if lit else NM_LOCKED, 3.0)
    _kit_view.chest(self, Vector2(pr.position.x + 24, pr.get_center().y), 22.0, false, false, Color(0, 0, 0, 0))
    dstr(Vector2(pr.position.x + 44, pr.get_center().y + fs(k) * 0.36), s, HORIZONTAL_ALIGNMENT_LEFT, -1, k,
        Color("ffd8c0") if lit else Color("8aa2b8"))

# KES-C-74: one chip per chapter under the header, one line each. The chapter on show is the
# wood chip; another open one plain; a locked one grey with the padlock; one without stages
# yet grey with 下一轮开放 (each stage row shows its own stars).
func _chapter_tabs(tabs: Array):
    for c in tabs:
        var r: Rect2 = c.rect
        var kind := "secondary" if c.shown else ("normal" if c.open else "off")
        var inner := _btn_bg(r, kind)
        var parts: Array = []
        var col := Color.WHITE
        if c.locked:
            parts = [{"icon": "icon_lock"}, c.title]
            col = Color("8aa2b8")
        elif c.soon:
            parts = [c.title, c.name]
            col = Color("8aa2b8")
        else:
            parts = [c.title, c.name]
        parts_row(Rect2(r.position.x, inner.position.y, r.size.x, inner.size.y), parts, 24, col, c.shown, 2, inner.size.x)

# KES-C-47: the padlock icon centred on c (drawn shapes when the icon is missing).
func _lock(c: Vector2, k := 2):
    if icon("icon_lock", c, Color.WHITE, k):
        return
    draw_arc(c + Vector2(0, -14), 16, PI, TAU, 16, Color("8aa2b8"), 5)
    draw_rect(Rect2(c + Vector2(-22, -14), Vector2(44, 36)), Color("8aa2b8"))
    draw_circle(c + Vector2(0, 2), 5, Color("1c3045"))


# KES-C-79 据点 (L0, C-72 plan A): the top bar (level badge: the level popup; coins, tickets,
# scrap; 设置), the chapter card (选关, 出战's stage and its best stars), 队伍 with 编队, three
# hero cards (portrait, name, stars, its three slots with quality rims; the lead's card gold
# with a crown, a trial hero tagged, a locked slot dashed with the stage that opens it), 出战
# and the fixed tab bar.
func _home():
    var m: Dictionary = flow.home_model()
    screen_bg()
    _bar_band(flow.layout("home_bar"), false)
    # Level badge: XP icon, "Lv n" and the XP bar toward the next level (KES-C-80: from 1-1 on).
    if m.level_on:
        var lr: Rect2 = flow.layout("home_level")
        var lb := Rect2(lr.position + Vector2(0, 12), Vector2(lr.size.x, lr.size.y - 24))
        box(lb, Color("1c3652"))
        icon("icon_xp", lb.position + Vector2(36, lb.size.y * 0.5), Color.WHITE, 2)
        dstr(lb.position + Vector2(66, 34), m.level_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 24, Color("cfe3f5"))
        var xb := Rect2(lb.position + Vector2(66, 44), Vector2(lb.size.x - 84, 10))
        draw_rect(xb.grow(3), C_INK)
        draw_rect(xb, Color("2d3f52"))
        draw_rect(Rect2(xb.position, Vector2(xb.size.x * clampf(float(m.xp) / maxf(1.0, m.xp_need), 0.0, 1.0), xb.size.y)), ui_color("bar", "xp"))
    # KES-C-80: only the resources already open, packed against 设置.
    var slots: Array = flow.ui.layout.home_chips
    var shown: Array = m.chips.slice(0, slots.size())
    for i in range(shown.size()):
        chip(BattleFlow.rect(slots[slots.size() - shown.size() + i]), str(shown[i].icon), num(int(shown[i].n)))
    button(flow.layout("home_settings"), "", 24, "normal", "", Color.WHITE, "icon_settings")
    # Chapter card: the stage 出战 starts, its stars; tap: 选关.
    var cr: Rect2 = flow.layout("home_chapter")
    box(cr, Color("3a1e24"), Color("8c4a2c"), 4.0)
    var chw := _parts_width([{"icon": "icon_stage"}, m.chapter], fs(24), 1)
    parts_row(Rect2(cr.position.x + 20, cr.position.y + 10, chw, 44), [{"icon": "icon_stage"}, m.chapter], 24, Color("ffc865"), false, 1)
    var mw := _parts_width([m.map], fs(24), 1)
    dstr(Vector2(cr.end.x - 44 - mw, cr.position.y + 40), m.map, HORIZONTAL_ALIGNMENT_LEFT, -1, 24, Color("cfe3f5"))
    _chevron(Vector2(cr.end.x - 28, cr.position.y + 32))
    dstr(cr.position + Vector2(24, 106), m.go_label, HORIZONTAL_ALIGNMENT_LEFT, -1, 36, Color.WHITE)
    if m.stars_on:
        var gs: Dictionary = m.go_stars
        var lit := int(gs.get("clear", false)) + int(gs.get("hp", false)) + int(gs.get("time", false))
        star_icons(Vector2(cr.end.x - 72, cr.position.y + 94), lit, 3, 2, 40.0)
    # Team (KES-C-80: 编队 from 1-2 on, hero stars from 1-4 on).
    label(flow.layout("home_team_title").position + Vector2(0, 30), flow.text("home_team_title"), 24, Color("7bead3"))
    if m.team_on:
        var tb: Rect2 = flow.layout("home_team")
        button(tb, flow.text("home_team"), 24, "normal", "", Color.WHITE, "icon_team")
        if m.team_dot:
            red_dot(tb.position + Vector2(tb.size.x - 10, 10))
    for h in m.team:
        _home_card(h, int(m.star_max) if m.hero_star_on else 0)
    var go: Rect2 = flow.layout("home_go")
    button(go, "", 40, "primary")
    center_label(go, flow.text("home_go"), 48, Color.WHITE, -18)
    center_label(go, m.go_label, 24, Color("ffe9a8"), 34)
    tab_bar(m.tabs)

# One hero card on home.
func _home_card(h: Dictionary, star_max: int):
    var r: Rect2 = h.rect
    if h.locked:
        _dashed(r, ui_color("edge", "locked"))
        _lock(r.position + Vector2(r.size.x * 0.5, r.size.y * 0.42))
        center_label(Rect2(r.position + Vector2(0, r.size.y * 0.42 + 44), Vector2(r.size.x, 36)), h.lock_code, 24, Color("8aa2b8"))
        return
    box(r, Color("1c3652"), ui_color("edge", "lead") if h.lead else C_BTN_EDGE, 6.0 if h.lead else 3.0)
    if h.hero == "":
        center_label(Rect2(r.position + Vector2(0, 120), Vector2(r.size.x, 60)), h.name, 36, Color("6f8aa5"))
        return
    if h.lead:
        icon("icon_crown", r.position + Vector2(34, 30), Color.WHITE, 2)
    if h.loan:
        _tag(r.position + Vector2(r.size.x - 12 - tag_width(flow.text("loan")), 12), flow.text("loan"), "trial")
    if h.get("better", false):
        _kit_view.better_badge(self, r.position + Vector2(r.size.x - 22, 22))     # KES-C-137: better gear to put on
    _hero_icon(r.position + Vector2(r.size.x * 0.5, 120), h.hero, 48)
    center_label(Rect2(r.position + Vector2(8, 186), Vector2(r.size.x - 16, 40)), h.name, 24,
        ui_color("edge", "lead") if h.lead else Color.WHITE)
    if star_max > 0:
        star_icons(r.position + Vector2(r.size.x * 0.5, 240), int(h.star), star_max, 1, 22.0)
    if not h.slots.is_empty():
        _slot_cells(Rect2(r.position.x + 12, r.position.y + 276, r.size.x - 24, 72), h.slots)

# A hero's three slots as icon cells in a row inside r: rim in the worn copy's quality colour,
# an empty slot's icon dimmed.
func _slot_cells(r: Rect2, slots: Array):
    var n := slots.size()
    var w := minf(r.size.y, (r.size.x - 8.0 * (n - 1)) / maxf(1.0, n))
    var x := r.position.x + (r.size.x - (w * n + 8.0 * (n - 1))) * 0.5
    for sl in slots:
        var c := Rect2(Vector2(x, r.position.y + (r.size.y - w) * 0.5).round(), Vector2(w, w).round())
        var on: bool = sl.gear != ""
        # A slim rim (2 px ink, 3 px colour) so the 2x icon keeps its whole size inside.
        draw_rect(c, Color("172a3f"))
        draw_rect(c.grow(-1), C_INK, false, 2)
        draw_rect(c.grow(-3.5), quality_color(sl.q) if on and sl.q >= 0 else C_BEVEL, false, 3)
        _probe_frame("box", c, c.grow(-5))
        icon(str(flow.ui.slot_icons.get(sl.slot, "icon_chest")), c.get_center(), Color.WHITE if on else Color(0.3, 0.32, 0.4), 2)
        x += w + 8.0

# The fixed tab bar: icon (3x) over its name, the current tab lit, red dots. KES-C-80: a tab
# not open yet keeps its place and name, all grey, with a lock tag and the stage that opens it.
func tab_bar(tabs: Array):
    var band: Rect2 = flow.layout("home_tab_bar")
    _bar_band(band, true)
    for t in tabs:
        var r: Rect2 = t.rect
        if t.current:
            draw_rect(r.grow(-4), Color("1c3652"))
            draw_rect(Rect2(r.position.x + 4, r.position.y + 4, r.size.x - 8, 4), ui_color("edge", "select"))
        var c := r.position + Vector2(r.size.x * 0.5, 54)
        var off: bool = t.get("locked", false)
        icon(str(t.icon), c, Color(0.32, 0.34, 0.42) if off else Color.WHITE, 3)
        center_label(Rect2(r.position.x, r.position.y + 94, r.size.x, 36), t.label, 24,
            Color("5d7088") if off else (ui_color("edge", "select") if t.current else Color.WHITE))
        if off:
            lock_tag(Vector2(r.end.x - 4, r.position.y - 10), str(t.lock_code))
        elif t.dot:
            red_dot(c + Vector2(30, -26))

# KES-C-80 lock tag: a dark tag with the padlock (1x) and the stage code that opens something,
# its top right corner at p.
func lock_tag(p: Vector2, code: String):
    var k := fs(18)
    var w := 24.0 + 4.0 + font.get_string_size(code, HORIZONTAL_ALIGNMENT_LEFT, -1, k).x + 14.0
    var r := Rect2(Vector2(p.x - w, p.y).round(), Vector2(w, 30))
    draw_rect(r, Color(C_INK, 0.92))
    draw_rect(r.grow(-1.5), ui_color("edge", "locked"), false, 3)
    _probe_frame("tag", r, r.grow(-1))
    _lock(r.position + Vector2(16, 15), 1)
    dstr(Vector2(r.position.x + 30, r.position.y + 15 + k * 0.36), code, HORIZONTAL_ALIGNMENT_LEFT, -1, k, Color("cfe3f5"))

# A small ">" after 选关 (the pixel font has no chevron glyph).
func _chevron(c: Vector2):
    draw_line(c + Vector2(-5, -9), c + Vector2(4, 0), Color("cfe3f5"), 4)
    draw_line(c + Vector2(4, 0), c + Vector2(-5, 9), Color("cfe3f5"), 4)

# Grey dashed rim: something not open yet (colour group "edge").
func _dashed(r: Rect2, col: Color):
    draw_rect(r, Color(C_INK, 0.55))
    var pts := [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]
    for i in range(4):
        draw_dashed_line(pts[i], pts[(i + 1) % 4], col, 4, 14)

# KES-C-48 设置 (KES-C-79: an L3 popup): the pause panel's three switches, the version, the dev
# test pool in development builds, 关闭.
func _settings_panel():
    var r: Rect2 = flow.layout("settings_panel") if flow.ui.layout.has("settings_panel") else flow.layout("panel")
    panel(r)
    parts_row(Rect2(r.position, Vector2(r.size.x, 110)), [{"icon": "icon_settings"}, flow.text("settings_title")], 36, Color("ffc865"), false, 2)
    var b: Dictionary = flow.ui.layout.settings_buttons
    if b.has("control"):
        button(BattleFlow.rect(b.control), _control_text(), 30, "normal")
    button(BattleFlow.rect(b.lift), flow.text("lift_on") if flow.lift_mode else flow.text("lift_off"), 30, "normal")
    button(BattleFlow.rect(b.sfx), flow.text("sfx_on") if flow.sfx_on else flow.text("sfx_off"), 30, "normal")
    for kind in ["music", "sfx"]:
        _volume_row(kind)
    button(BattleFlow.rect(b.fx), flow.text("fx_low") if flow.low_fx else flow.text("fx_full"), 30, "normal")
    var last: Rect2 = BattleFlow.rect(b.fx)
    if b.has("huddle"):
        last = BattleFlow.rect(b.huddle)
        button(last, flow.text("huddle_left") if flow.huddle_side == "left" else flow.text("huddle_right"), 30, "normal")
    if flow.auto_sell_shown():         # KES-C-139 结算时自动卖 (关 / 白装 / 白蓝装)
        last = BattleFlow.rect(b.auto_sell)
        button(last, flow.auto_sell_text(), 30, "normal")
    center_label(Rect2(r.position.x, last.end.y + 16, r.size.x, 40), flow.version_line(), 24, Color("8aa2b8"))
    if flow.dev_tavern_available():
        button(BattleFlow.rect(b.dev), flow.text("dev_pool"), 24, "normal")
    button(BattleFlow.rect(b.back), flow.text("close"), 30, "normal")


# KES-C-120 a volume row of 设置: - and + buttons around the name, the level and a bar of
# ui.volume_max cells (lit up to the level; dimmed while the sound switch is off).
func _volume_row(kind: String):
    var b: Dictionary = flow.ui.layout.settings_buttons
    var bars: Dictionary = flow.ui.layout.get("settings_volume", {})
    if not (b.has(kind + "_down") and b.has(kind + "_up") and bars.has(kind)):
        return
    button(BattleFlow.rect(b[kind + "_down"]), "-", 36, "normal")
    button(BattleFlow.rect(b[kind + "_up"]), "+", 36, "normal")
    var r := BattleFlow.rect(bars[kind])
    var level: int = flow.volume(kind)
    var top := int(flow.ui.get("volume_max", 10))
    box(r, Color("13283f"))
    var dim := 1.0 if flow.sfx_on else 0.45
    center_label(Rect2(r.position.x, r.position.y + 6, r.size.x, 44), "%s %d" % [flow.text("volume_" + kind), level], 26,
        Color(Color("cfe3f5"), dim))
    var cells := Rect2(r.position.x + 14, r.position.y + 58, r.size.x - 28, 22)
    var w := cells.size.x / top
    for i in range(top):
        var c := Rect2(cells.position.x + i * w + 1, cells.position.y, w - 2, cells.size.y)
        draw_rect(c, Color(Color("7bead3"), dim) if i < level else Color("2a3d52"))

# KES-C-79 / KES-C-71 图鉴 (L1): the shared header, the count met, the detail of the selected
# entry (its sprite, name, 小怪 / 首领, stages, description, tip), the tiles below (sprite and
# name; not met yet: a dark silhouette and "？？？"; the selected tile outlined gold, a boss
# tile tagged).
func _codex_panel():
    var m: Dictionary = flow.bestiary_model()
    screen_bg()
    page_header(flow.text("tab_codex"), "icon_codex")
    center_label(flow.layout("bestiary_count"), m.count, 26, Color("7bead3"))
    var d: Dictionary = m.detail
    box(flow.layout("bestiary_detail"), Color("13283f"))
    if not d.is_empty():
        var pr: Rect2 = flow.layout("bestiary_portrait")
        box(pr, Color("172a3f"))
        beast_sprite(box_inner(pr), d.id, d.met, true)
        center_label(flow.layout("bestiary_name"), d.name, 36, Color("ffd166") if d.met else Color("8aa2b8"))
        var kr: Rect2 = flow.layout("bestiary_kind")
        if d.kind != "":
            center_label(kr, d.kind, 24, Color("f2c84b") if d.boss else Color("7bead3"))
        if d.where != "":
            center_label(flow.layout("bestiary_where"), d.where, 22, Color("cfe3f5"))
        var dr: Rect2 = flow.layout("bestiary_desc")
        dmstr(dr.position + Vector2(0, 26), d.desc, HORIZONTAL_ALIGNMENT_LEFT if d.met else HORIZONTAL_ALIGNMENT_CENTER,
            dr.size.x, 24, int(dr.size.y / 30.0), Color.WHITE if d.met else Color("8aa2b8"))
        if d.tip != "":
            var tp: Rect2 = flow.layout("bestiary_tip")
            box(tp, Color("1c3652"))
            var ti := box_inner(tp)
            dmstr(ti.position + Vector2(8, 28), d.tip, HORIZONTAL_ALIGNMENT_LEFT, ti.size.x - 16, 22, 2, Color("ffe9a8"))
    for t in m.tiles:
        var r: Rect2 = t.rect
        card(r, Color("f2c84b") if t.selected else Color(0, 0, 0, 0), 6.0)
        var inner := frame_inner("card", r)
        beast_sprite(Rect2(inner.position, Vector2(inner.size.x, inner.size.y - 44)), t.id, t.met, false)
        center_label(Rect2(inner.position.x, inner.end.y - 44, inner.size.x, 40), t.name, 24,
            Color.WHITE if t.met else Color("8aa2b8"))
        if t.boss and t.met:
            _tag(inner.position + Vector2(4, 4), flow.text("beast_boss"), "boss")

# The unit's idle sprite (W row, foot on the bottom middle of r) at the largest whole-number
# scale that fits r (twice the art scale at most), the idle animation playing in the detail
# panel only. Not met: the same shape in one dark colour.
# Without the sprite set: a question mark.
func beast_sprite(r: Rect2, unit: String, met: bool, animate: bool):
    if not mob_sprites.has(unit):
        center_label(r, "?", 64, Color("8aa2b8"))
        return
    var at = art.mobs[unit].atlas
    var cell: Vector2 = Vector2(at.cell())
    var k := clampi(int(floorf(minf(r.size.x / cell.x, r.size.y / cell.y))), 1, art.scale * 2)
    var t := float(Time.get_ticks_msec()) / 1000.0 if animate and met else 0.0
    var frame: int = at.frame_at("idle", t)
    var region := Rect2(at.frame_rect("idle", "W", frame))
    var size := region.size * k
    var pos := Vector2(r.get_center().x - size.x * 0.5, r.end.y - size.y).round()
    var mod := Color.WHITE if met else Color(0.04, 0.06, 0.1, 0.92)
    draw_texture_rect_region(art.mobs[unit].tex.idle, Rect2(pos, size), region, mod)
    if ui_probe:
        ui_boxes.append({"kind": "sprite", "name": unit, "rect": Rect2(pos, size), "met": met})

func _control_text() -> String:
    return flow.text("control_stick") if flow.control == RallyInput.STICK else flow.text("control_finger")

# K07 / K07b tavern (src/ui/tavern_view.gd): the formal tavern or the dev test pool.
func _tavern_panel():
    _tavern_view.draw(self, flow.tavern)

func tag_width(s: String) -> float:
    return maxf(57.0, font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs(18)).x + 16.0)

# Small corner tag. KES-C-79 colour group "remind": "trial" cyan (试用), "new" yellow (新,
# 首通); "boss" red (首领) and "plain" dark (a state such as 倒下) are not reminders.
func _tag(p: Vector2, s: String, kind := "plain", h := 30.0):
    var r := Rect2(p.round(), Vector2(tag_width(s), h))
    var fill := Color(C_INK, 0.9)
    var ink := Color.WHITE
    match kind:
        "trial":
            fill = ui_color("remind", "trial")
            ink = Color("10233a")
        "new":
            fill = ui_color("remind", "new")
            ink = Color("10233a")
        "boss":
            fill = Color("b4283a")
    draw_rect(r, fill)
    draw_rect(r.grow(-1.5), C_INK, false, 3)
    _probe_frame("tag", r, r.grow(-1))
    center_label(r, s, 18, ink)

func _hero_icon(c: Vector2, id: String, r: float):
    # KES-C-37: the hero's own sprite in a dark disc; big cards (tavern reveal) show it at
    # twice the art scale, so one art pixel is still a whole number of grid pixels.
    if sprites.has(id):
        draw_circle(c, r + 4, Color(C_INK, 0.85))
        portrait(c + Vector2(0, -r * 0.08), id, art.scale * (2 if r >= 80 else 1))
        return
    var col: Color = HERO_COLORS.get(id, Color.WHITE)
    draw_circle(c, r + 4, C_FRIEND)
    match id:
        "bruno":
            draw_rect(Rect2(c - Vector2(r, r) * 0.7, Vector2(r, r) * 1.4), col)
        "penny":
            draw_circle(c, r * 0.75, col)
        "nick":
            draw_colored_polygon(Shapes.regular(c, r * 0.9, 4, 0), col)
        "astra":
            _astra_body(c, r * 0.85, Vector2.RIGHT)
    center_label(Rect2(c - Vector2(r, r), Vector2(r * 2, r * 2)), HERO_LETTER.get(id, "?"), int(r * 0.7))

# K04 prepare screen: three slots in battle order (left aid, lead, right aid), the faction
# line, the last rejection, one card per selectable hero, back and start.
func _prepare_panel():
    var m: Dictionary = flow.prepare_model()
    var L: Dictionary = flow.ui.layout
    screen_bg()
    page_header(flow.text("prepare_title"), "icon_team")
    for sl in m.slots:
        var r: Rect2 = BattleFlow.rect(L.prepare_slots[sl.key])
        # KES-C-79 rims: the picked slot glows, the lead's slot is gold.
        card(r, ui_color("edge", "select") if sl.selected else (ui_color("edge", "lead") if sl.index == 0 and sl.hero != "" else Color(0, 0, 0, 0)), 6.0)
        center_label(Rect2(r.position + Vector2(0, 8), Vector2(r.size.x, 36)), sl.label, 26,
            Color("ffd166") if sl.index == 0 else Color("7bead3"))
        if sl.locked:
            # KES-C-47: padlock and the stage that opens the slot.
            _lock(r.position + Vector2(r.size.x * 0.5, 104))
            # KES-C-79 (规范 1 第 8 条): the lock and the stage code only.
            center_label(Rect2(r.position + Vector2(8, 140), Vector2(r.size.x - 16, 36)), sl.lock_code, 24, Color("8aa2b8"))
            continue
        if sl.hero == "":
            center_label(Rect2(r.position + Vector2(0, 80), Vector2(r.size.x, 60)), sl.name, 30, Color("6f8aa5"))
            continue
        _hero_icon(r.position + Vector2(r.size.x * 0.5, 104), sl.hero, 38)
        center_label(Rect2(r.position + Vector2(0, 150), Vector2(r.size.x, 36)), sl.name, 26)
        center_label(Rect2(r.position + Vector2(0, 188), Vector2(r.size.x, 32)), sl.skill, 22,
            Color("cfe3f5") if sl.triggers else Color("6f8aa5"))
        if not sl.triggers:
            center_label(Rect2(r.position + Vector2(0, 220), Vector2(r.size.x, 30)), flow.text("no_trigger"), 20, Color("ff9c8a"))
        if sl.loan:
            _tag(r.position + Vector2(8, 46), flow.text("loan"), "trial")
    center_label(BattleFlow.rect(L.prepare_faction), "  ".join(m.factions), 24, Color("7bead3"))
    if m.notice != "":
        center_label(BattleFlow.rect(L.prepare_notice), m.notice, 24, Color("ff9c8a"))
    for i in range(m.cards.size()):
        var cd: Dictionary = m.cards[i]
        var r: Rect2 = BattleFlow.rect(L.prepare_cards[i])
        box(r, Color("1c3652"), ui_color("edge", "lead") if cd.slot == 0 else C_BTN_EDGE, 4.0 if cd.slot == 0 else 3.0)
        # KES-C-61: the hero's star after the name and its own damage / HP bonus on the right of
        # the name row; the 借用 / 已上阵 tags moved under the icon to make room.
        _hero_icon(r.position + Vector2(62, 60), cd.hero, 40)
        var title: String = "%s %s · %s" % [" ".join([cd.name, cd.star_text].filter(func(x): return x != "")), cd.tier, cd.faction]
        label(r.position + Vector2(124, 34), title, 26)
        var bonus: String = "%s %s" % [cd.star_damage, cd.star_hp]
        var room: float = r.size.x - 138.0 - font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, fs(26)).x - 16.0
        dstr(r.position + Vector2(124, 34), bonus, HORIZONTAL_ALIGNMENT_RIGHT, r.size.x - 138.0, fit(bonus, 22, room), Color("ffe9a8"))
        # KES-C-79: 试用 on the portrait's corner; the slot it fights in under the portrait.
        if cd.loan:
            _tag(r.position + Vector2(6, 6), flow.text("loan"), "trial")
        if cd.slot >= 0:
            # The lead gets the crown (主将); an aid the slot it fills.
            if cd.slot == 0:
                icon("icon_crown", r.position + Vector2(34, 128), Color.WHITE, 2)
            else:
                _tag(r.position + Vector2(6, 112), flow.text("slot_" + BattleFlow.SLOT_KEYS[cd.slot]), "plain")
        # KES-C-57: three lines (阿斯特拉's 雷锤, 尼克's 破甲补雷 need them) inside the 150 high card.
        dmstr(r.position + Vector2(124, 64), cd.desc, HORIZONTAL_ALIGNMENT_LEFT,
            r.size.x - 140, 20, 3, Color("cfe3f5"))
    button(BattleFlow.rect(L.prepare_start), flow.text("start"), 36, "primary" if m.can_start else "off")

# Hero rarity in the quality colours (colour group "edge": 品质五色 = gear quality and hero
# rarity): SR blue, SSR purple, UR gold.
const TIER_Q := {"R": 1, "SR": 2, "SSR": 3, "UR": 4}
func tier_color(tier: String) -> Color:
    return quality_color(int(TIER_Q.get(tier, 0)))

# KES-C-60 hero page; KES-C-79 英雄 (L1); KES-C-102 0.4.0 (design KES-C-94 9.1): the header with
# coins and scrap, a card per hero the profile can field (rarity rim, class, bust, level, stars,
# a red dot while it has free talent points; the shown one lifted 2 px, lighter, a white
# triangle under it), the 概览 / 技能 / 装备 switch, the shown tab and at the bottom 工坊
# (secondary; 0.5.0 市场) and 技能天赋 with the free points (primary).
const C_TEAL := Color("7bead3")       # section titles
const C_DIM_TEXT := Color("8aa2b8")
func _hero_panel():
    var m: Dictionary = flow.hero_model()
    var L: Dictionary = flow.ui.layout
    screen_bg()
    var kit_on: bool = not m.get("kit", {}).is_empty()
    # KES-C-100: no scrap with the new gear.
    page_header(flow.text("tab_hero"), "icon_hero", [["icon_gold", num(m.coins)]] if kit_on else [["icon_gold", num(m.coins)], ["icon_scrap", num(m.scrap)]])
    var star_n := int(flow.data.progression.get("star_damage", []).size())
    for i in range(mini(m.tabs.size(), L.hero_tabs.size())):
        _hero_card(BattleFlow.rect(L.hero_tabs[i]), m.tabs[i], m.stars_on, star_n)
    for sg in m.segs:
        _seg_tab(sg.rect, sg.label, sg.selected)
    match str(m.seg):
        "overview":
            _hero_overview(m, star_n)
        "skills":
            _hero_skills(m.skills)
        "gear":
            if kit_on:
                _kit_view.doll(self, m.kit, m)     # KES-C-100: the paper doll (switch on)
            else:
                _hero_gear(m)
    if kit_on:
        # KES-C-100: 市场 in 工坊's place; on 装备 the green button is 背包 n/40.
        if not _kit_view.bottom(self, m, str(m.seg) == "gear"):
            _talent_button(m)
        _kit_view.popup(self, flow.kit)
        return
    var wr: Rect2 = flow.layout("hero_ws")
    if m.ws_open:
        button(wr, flow.text("workshop"), 30, "secondary", "", Color.WHITE, "icon_anvil")
    else:
        # KES-C-80: 工坊 opens with 1-5; grey until then, the lock tag says where.
        button(wr, flow.text("workshop"), 30, "off", "", Color.WHITE, "icon_anvil")
        lock_tag(Vector2(wr.end.x - 2, wr.position.y - 14), str(m.ws_code))
    _talent_button(m)

func _talent_button(m: Dictionary):
    var tr: Rect2 = flow.layout("hero_talent")
    var tin := _btn_bg(tr, "primary" if m.talent_open else "off")
    parts_row(tin, [m.talent_text, {"icon": "icon_talent_point"}, str(m.talent_free)] if m.talent_open else [m.talent_text],
        30, Color.WHITE, m.talent_open, 1)
    if not m.talent_open and str(m.talent_code) != "":
        lock_tag(Vector2(tr.end.x - 2, tr.position.y - 14), str(m.talent_code))

# The upper body of a hero's south idle frame (hero_chips crop) at k x, centred on c in a dark
# disc of radius r; the K03b shape when the sprite set is missing.
func _bust(c: Vector2, r: float, id: String, k := 2):
    draw_circle(c, r + 3, C_INK)
    draw_circle(c, r, Color("1a2f47"))
    if not sprites.has(id):
        _hero_icon(c, id, r * 0.8)
        return
    var fr := Rect2(sprites.atlas(id).frame_rect("idle", "S", 0))
    var cr: Array = flow.ui.layout.hero_chips.crop
    var region := Rect2(fr.position + Vector2(cr[0], cr[1]), Vector2(cr[2], cr[3]))
    var size := region.size * float(k)
    draw_texture_rect_region(sprites.sets[id].tex.idle, Rect2((c - size * 0.5).round(), size), region)

func _up_triangle(cx: float, y: float, col := Color.WHITE):
    draw_colored_polygon(PackedVector2Array([Vector2(cx - 12, y + 12), Vector2(cx + 12, y + 12), Vector2(cx, y)]), col)

# One hero card (design 9.1; selected: lifted, lighter, the white triangle; no yellow glow).
func _hero_card(r: Rect2, t: Dictionary, stars_on: bool, star_n: int):
    var q := r
    if t.selected:
        q.position.y -= 2
    box(q, Color("2b4d72") if t.selected else Color("1c3652"), tier_color(str(t.rarity)), 6.0)
    _bust(q.position + Vector2(q.size.x * 0.5, 40), 26, str(t.hero), 3)
    var tg := Rect2(q.position + Vector2(10, 10), Vector2(36, 36))
    draw_rect(tg, C_INK)
    draw_rect(tg.grow(-3), Color("10233a"))
    center_label(tg, str(t.cls_glyph), 24, Color.WHITE)
    center_label(Rect2(q.position.x, q.position.y + 70, q.size.x, 24), str(t.level_text), 24, Color.WHITE)
    if stars_on:
        star_icons(q.position + Vector2(q.size.x * 0.5, 108), int(t.star), star_n, 1, 20.0)
    if t.dot:
        red_dot(q.position + Vector2(q.size.x - 10, 10))
    if t.get("better", false):
        # KES-C-137: better gear to put on, a green triangle beside the talent dot (never on it).
        _kit_view.better_badge(self, q.position + Vector2(q.size.x - (40 if t.dot else 10), 10), 11.0)
    if t.loan:
        _tag(Vector2(q.end.x - 24 - tag_width(flow.text("loan")), q.position.y + 10), flow.text("loan"), "trial")
    if t.selected:
        _up_triangle(q.get_center().x, r.end.y + 2)

# A tab of the 概览 / 技能 / 装备 switch: the shown one mint-rimmed, lighter, lifted 2 px.
func _seg_tab(r: Rect2, s: String, sel: bool):
    var q := r
    if sel:
        q.position.y -= 2
    box(q, Color("1d5448") if sel else Color("13283f"), C_MINT if sel else C_BTN_EDGE, 6.0 if sel else 3.0)
    center_label(q, s, 30 if sel else 24, Color.WHITE if sel else Color("9fb4c8"))

# A small framed tag (rarity, class, school, shape) at p; returns its right edge.
func _chip_tag(p: Vector2, s: String, col: Color, h := 36.0) -> float:
    var w := font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs(24)).x + 20.0
    var r := Rect2(p.round(), Vector2(w, h))
    draw_rect(r, Color("10233a"))
    draw_rect(r.grow(-1.5), col, false, 3)
    _probe_frame("tag", r, r.grow(-1))
    center_label(r, s, 24, col)
    return r.end.x

func _hero_overview(m: Dictionary, star_n: int):
    var o: Dictionary = m.overview
    var L: Dictionary = flow.ui.layout
    var hr: Rect2 = BattleFlow.rect(L.hero_overview)
    box(hr, Color("13283f"))
    var x := hr.position.x + 20
    var y := hr.position.y
    var nk := fit(str(o.name), 36, 230)
    dstr(Vector2(x, y + 52), str(o.name), HORIZONTAL_ALIGNMENT_LEFT, -1, nk, Color("ffd166"))
    var nx := x + font.get_string_size(str(o.name), HORIZONTAL_ALIGNMENT_LEFT, -1, nk).x + 14
    nx = _chip_tag(Vector2(nx, y + 22), str(o.rarity), tier_color(str(o.rarity))) + 8
    _chip_tag(Vector2(nx, y + 22), "%s %s" % [o.cls_glyph, o.cls], Color("cfe3f5"))
    if m.stars_on:
        star_icons(Vector2(hr.end.x - 30 - 22 * (star_n - 1) * 0.5, y + 38), int(m.star), star_n, 1, 22.0)
        dstr(Vector2(hr.position.x, y + 76), flow.text("ov_shards") % str(m.shard), HORIZONTAL_ALIGNMENT_RIGHT, hr.size.x - 20, 24, C_DIM_TEXT)
    dstr(Vector2(x, y + 120), str(o.level_text), HORIZONTAL_ALIGNMENT_LEFT, -1, 30, Color.WHITE)
    var bar := Rect2(x + 120, y + 102, 300, 18)
    draw_rect(bar.grow(3), C_INK)
    draw_rect(bar, Color("2d3f52"))
    var k := 1.0 if o.maxed else clampf(float(o.xp) / maxf(1.0, float(o.need)), 0.0, 1.0)
    draw_rect(Rect2(bar.position, Vector2(roundf(bar.size.x * k), bar.size.y)), ui_color("bar", "xp"))
    dstr(Vector2(bar.end.x + 14, y + 120), str(o.xp_text), HORIZONTAL_ALIGNMENT_LEFT, -1, fit(str(o.xp_text), 24, hr.end.x - bar.end.x - 30), C_DIM_TEXT)
    # The ten numbers, two columns of five (dot in the stat's colour, name, value).
    var sb: Rect2 = BattleFlow.rect(L.hero_stats_box)
    box(sb, Color("13283f"))
    label(sb.position + Vector2(20, 38), flow.text("ov_stats"), 24, C_TEAL)
    var sr: Dictionary = L.hero_stat_rows
    for i in range(o.stats.size()):
        var st: Dictionary = o.stats[i]
        var rr := Rect2(float(sr.x[i % 2]), float(sr.y) + (i / 2) * (float(sr.h) + float(sr.gap)), float(sr.w), float(sr.h))
        box(rr, Color("10233a"))
        draw_circle(rr.position + Vector2(24, rr.size.y * 0.5), 9, C_INK)
        draw_circle(rr.position + Vector2(24, rr.size.y * 0.5), 7, Color(str(st.color)))
        dstr(rr.position + Vector2(44, rr.size.y * 0.5 + 9), str(st.label), HORIZONTAL_ALIGNMENT_LEFT, -1, 24, Color("cfe3f5"))
        dstr(rr.position + Vector2(0, rr.size.y * 0.5 + 9), str(st.value), HORIZONTAL_ALIGNMENT_RIGHT, rr.size.x - 16, 24, Color.WHITE)
    var tb: Rect2 = BattleFlow.rect(L.hero_talent_box)
    box(tb, Color("13283f"))
    label(tb.position + Vector2(20, 38), flow.text("ov_talent"), 24, C_TEAL)
    var ty := tb.position.y + 86
    var tx := tb.position.x + 20
    for part in [[flow.text("ov_spent"), str(o.spent), ""], [flow.text("ov_free"), str(o.free), "icon_talent_point"], [flow.text("ov_legend"), str(o.legend), ""]]:
        dstr(Vector2(tx, ty), part[0], HORIZONTAL_ALIGNMENT_LEFT, -1, 24, C_DIM_TEXT)
        var vx := tx + font.get_string_size(part[0], HORIZONTAL_ALIGNMENT_LEFT, -1, fs(24)).x + 14
        if part[2] != "":
            icon(part[2], Vector2(vx + 12, ty - 9), Color.WHITE, 1)
            vx += 30
        dstr(Vector2(vx, ty), part[1], HORIZONTAL_ALIGNMENT_LEFT, -1, 24, Color.WHITE)
        tx += 216

# A skill's icon square (placeholder until pixel icons): rimmed and lettered in its school's
# colour (buff skills gold); dim darkens it (cooling down or short of mana in battle).
func _skill_icon(r: Rect2, glyph: String, school: String, dim := false):
    var col := school_color(school) if school != "" else Color("ffd166")
    draw_rect(r, C_INK)
    draw_rect(r.grow(-2), Color("10233a"))
    draw_rect(r.grow(-3.5), col.darkened(0.5) if dim else col, false, 3)
    center_label(r, glyph, 24 if r.size.x < 60 else 36, col.darkened(0.55) if dim else col)
    if dim:
        draw_rect(r.grow(-2), Color(C_INK, 0.45))

func _hero_skills(k: Dictionary):
    var L: Dictionary = flow.ui.layout
    var br: Rect2 = BattleFlow.rect(L.hero_sk_box)
    box(br, Color("13283f"))
    label(br.position + Vector2(20, 30), flow.text("sk_slots"), 24, C_TEAL)
    for r in k.rows:
        _skill_slot(r, k.swap != "")
    var sp: Rect2 = BattleFlow.rect(L.hero_sk_spare_box)
    box(sp, Color("13283f"))
    label(sp.position + Vector2(20, 30), flow.text("sk_spare"), 24, C_TEAL)
    if k.spare.is_empty():
        dstr(sp.position + Vector2(20, 96), flow.text("sk_none"), HORIZONTAL_ALIGNMENT_LEFT, -1, 24, C_DIM_TEXT)
    for s in k.spare:
        var r: Rect2 = s.rect
        if not r.has_area():
            continue
        box(r, Color("10233a"), ui_color("edge", "select") if s.picked else C_BTN_EDGE, 6.0 if s.picked else 3.0)
        _skill_icon(Rect2(r.position + Vector2(16, 20), Vector2(56, 56)), str(s.glyph), str(s.school))
        dstr(r.position + Vector2(88, 58), "%s  %s" % [s.name, flow.text("sk_lv") % int(s.level)], HORIZONTAL_ALIGNMENT_LEFT, -1, 30, Color.WHITE)
        var b := Rect2(r.end.x - 156, r.position.y + 16, 140, 64)
        box(b, ui_color("button", "normal"), ui_color("edge", "select") if s.picked else C_BTN_EDGE, 6.0 if s.picked else 3.0)
        center_label(b, flow.text("sk_put"), 24, Color.WHITE)
    var dr: Rect2 = BattleFlow.rect(L.hero_sk_detail)
    box(dr, Color("13283f"))
    if not k.detail.is_empty():
        _skill_detail(dr, k.detail, flow.text("sk_lv") % int(k.detail.level), ["value", "target", "extra", "cond", "ms"], 5)

# One slot row: its handle, the gold order number, the icon, name and level, mana · cooldown on
# the right. Picked: lifted, lighter, the white triangle; a drag's landing row and, while 换上 waits,
# every row get the mint dashed frame.
func _skill_slot(r: Dictionary, picking: bool):
    var q: Rect2 = r.rect
    if r.selected and not picking:
        q.position.y -= 2
    if r.empty:
        _dashed(q, C_BTN_EDGE)
    else:
        box(q, Color("2b4d72") if r.selected else Color("10233a"), C_BTN_EDGE, 3.0)
    if r.dragging:
        draw_rect(q, Color(C_INK, 0.45))
    var cy := q.get_center().y
    for i in range(3):
        draw_rect(Rect2(q.position.x + 18, cy - 12 + i * 10, 30, 4), Color("8aa2b8") if not r.empty else Color("3a4656"))
    var nc := Vector2(q.position.x + 92, cy)
    draw_circle(nc, 20, C_INK)
    draw_circle(nc, 17, Color("ffd166"))
    center_label(Rect2(nc - Vector2(17, 17), Vector2(34, 34)), str(int(r.slot) + 1), 24, Color("10233a"))
    if r.empty:
        dstr(Vector2(q.position.x + 132, cy + 10), str(r.name), HORIZONTAL_ALIGNMENT_LEFT, -1, 24, C_DIM_TEXT)
    else:
        _skill_icon(Rect2(q.position.x + 126, cy - 30, 60, 60), str(r.glyph), str(r.school))
        dstr(Vector2(q.position.x + 202, cy - 4), str(r.name), HORIZONTAL_ALIGNMENT_LEFT, -1, 30, Color.WHITE)
        dstr(Vector2(q.position.x + 202, cy + 30), flow.text("sk_lv") % int(r.level), HORIZONTAL_ALIGNMENT_LEFT, -1, 24, Color("ffd166"))
        dstr(Vector2(q.position.x, cy + 10), str(r.cost), HORIZONTAL_ALIGNMENT_RIGHT, q.size.x - 20, 24, Color("9fb4c8"))
    if r.target or picking:
        _dashed_box(q.grow(3), C_MINT)
    if r.selected and not picking:
        _up_triangle(q.get_center().x, q.end.y - 14)

# A skill's card in r (hero page and tree detail): its icon square, name, school and shape tags,
# level on the right, then the lines of the kinds wanted, at most n (label grey, value white;
# the next milestone mint; a pair on the right half).
func _skill_detail(r: Rect2, d: Dictionary, level: String, kinds: Array, n: int, bad := "") -> void:
    _skill_icon(Rect2(r.position + Vector2(20, 20), Vector2(72, 72)), str(d.glyph), str(d.school))
    var x := r.position.x + 110
    dstr(Vector2(x, r.position.y + 54), str(d.name), HORIZONTAL_ALIGNMENT_LEFT, -1, fit(str(d.name), 36, 260), Color("ffd166"))
    var tx := x
    for t in ([d.school_name, d.shape] if str(d.school_name) != "" else [d.shape]):
        tx = _chip_tag(Vector2(tx, r.position.y + 66), str(t), school_color(str(d.school)) if t == d.school_name else Color("cfe3f5"), 32) + 8
    dstr(Vector2(r.position.x, r.position.y + 54), level, HORIZONTAL_ALIGNMENT_RIGHT, r.size.x - 20, fit(level, 30, 240), Color.WHITE)
    var y := r.position.y + 130
    var shown := 0
    var room := n - (1 if bad != "" else 0)
    for ln in d.lines:
        if not kinds.has(str(ln.kind)) or shown >= room:
            continue
        _detail_line(Vector2(r.position.x + 20, y), r.size.x - 40, ln)
        y += 36
        shown += 1
    if bad != "":
        dstr(Vector2(r.position.x + 20, y), bad, HORIZONTAL_ALIGNMENT_LEFT, -1, fit(bad, 24, r.size.x - 40), Color("ff7a6e"))

func _detail_line(p: Vector2, w: float, ln: Dictionary):
    var lw := 100.0
    var half := w * 0.62 if ln.has("pair") else w
    if str(ln.label) != "":
        dstr(p, str(ln.label), HORIZONTAL_ALIGNMENT_LEFT, -1, fit(str(ln.label), 24, lw - 8), C_DIM_TEXT)
    var vx := p.x + (lw if str(ln.label) != "" else 0.0)
    var vw := half - (vx - p.x) - 8
    dstr(Vector2(vx, p.y), str(ln.value), HORIZONTAL_ALIGNMENT_LEFT, -1, fit(str(ln.value), 24, vw), C_MINT if ln.get("accent", false) else Color("e8f6ff"))
    if ln.has("pair"):
        var pr: Dictionary = ln.pair
        var px := p.x + half + 8
        dstr(Vector2(px, p.y), str(pr.label), HORIZONTAL_ALIGNMENT_LEFT, -1, fit(str(pr.label), 24, 90), C_DIM_TEXT)
        var pv := px + font.get_string_size(str(pr.label), HORIZONTAL_ALIGNMENT_LEFT, -1, fit(str(pr.label), 24, 90)).x + 16
        dstr(Vector2(pv, p.y), str(pr.value), HORIZONTAL_ALIGNMENT_LEFT, -1, fit(str(pr.value), 24, p.x + w - pv), Color("e8f6ff"))

# 装备 (KES-C-79 until KES-C-100): worn slots, the bag, the detail area with its one action, the
# last result and 一键换装.
func _hero_gear(m: Dictionary):
    var L: Dictionary = flow.ui.layout
    for s in m.slots:
        var r: Rect2 = BattleFlow.rect(L.hero_slots[s.slot])
        var on: bool = s.gear != ""
        var foc: bool = on and m.cards.any(func(c): return c.focus and c.id == s.gear)
        var rim := quality_color(s.q) if on and s.q >= 0 else C_BTN_EDGE
        box(r, Color("1c3652"), ui_color("edge", "select") if foc else rim, 6.0 if foc else (4.0 if on and s.q >= 0 else 3.0))
        icon(str(flow.ui.slot_icons.get(s.slot, "icon_chest")), r.position + Vector2(44, r.size.y * 0.5), Color.WHITE if on else Color(0.3, 0.32, 0.4), 2)
        if on:
            var nm: String = s.base if s.base != "" else s.name     # KES-C-79: quality by colour only
            dstr(r.position + Vector2(80, r.size.y * 0.5 + 9), nm, HORIZONTAL_ALIGNMENT_LEFT, -1, fit(nm, 24, r.size.x - 96),
                quality_color(s.q) if s.q >= 0 else Color("ffd166"))
            icon("icon_check", r.position + Vector2(r.size.x - 22, 22), Color.WHITE, 1)
    label(BattleFlow.rect(L.hero_bag_title).position + Vector2(0, 30), flow.text("bag"), 24, C_TEAL)
    for i in range(mini(m.cards.size(), L.hero_bag.size())):
        _bag_cell(BattleFlow.rect(L.hero_bag[i]), m.cards[i])
    var dr: Rect2 = BattleFlow.rect(L.hero_detail)
    _dashed(dr, C_BTN_EDGE)
    if m.detail != "":
        var ar: Rect2 = flow.layout("hero_act")
        dmstr(dr.position + Vector2(16, 30), m.detail, HORIZONTAL_ALIGNMENT_LEFT, ar.position.x - dr.position.x - 28, 24, 5,
            quality_color(int(m.detail_q)) if int(m.detail_q) >= 0 else Color("cfe3f5"))
        var a: Dictionary = m.act
        if a.kind == "craft":
            var ain := _btn_bg(ar, "secondary" if a.can else "off")
            parts_row(ain, [a.text, {"icon": "icon_scrap"}, str(a.price)], 24, Color.WHITE, a.can, 1)
        elif a.kind != "":
            button(ar, a.text, 24, "normal")
    if m.notice != "":
        center_label(BattleFlow.rect(L.hero_notice), m.notice, 24, Color("9ff5a8") if m.notice_ok else Color("ff9c8a"))
    button(flow.layout("hero_auto"), flow.text("hero_auto"), 30, "normal")

# One bag cell: rim in the best spare copy's quality (picked: the select glow), slot icon, name,
# free copies per quality as coloured squares and counts, a tick when the shown hero wears it;
# a badge not won yet is dashed with its lock and stage.
func _bag_cell(r: Rect2, c: Dictionary):
    if c.locked:
        _dashed(r, ui_color("edge", "select") if c.focus else ui_color("edge", "locked"))
        _lock(r.position + Vector2(r.size.x * 0.5, 52))
        center_label(Rect2(r.position + Vector2(0, 88), Vector2(r.size.x, 32)), c.base, 24, Color("8aa2b8"))
        center_label(Rect2(r.position + Vector2(0, 118), Vector2(r.size.x, 28)), c.lock_code, 24, Color("8aa2b8"))
        return
    var has: bool = c.state != "none"
    var rim := quality_color(c.q) if has and c.q >= 0 else (Color("ffd166") if has else C_BTN_EDGE)
    box(r, Color("1c3652") if has else Color("172a3f"), ui_color("edge", "select") if c.focus else rim, 6.0 if c.focus else 4.0 if has else 3.0)
    var inner := box_inner(r)
    icon(str(c.icon), r.position + Vector2(r.size.x * 0.5, 38), Color.WHITE if has else Color(0.4, 0.42, 0.5), 2)
    center_label(Rect2(inner.position.x, r.position.y + 58, inner.size.x, 30), c.base, 24, Color.WHITE if has else Color("8aa2b8"))
    if c.mine:
        icon("icon_check", r.position + Vector2(r.size.x - 22, 22), Color.WHITE, 1)
    # Spare copies per quality: a quality-coloured square and the count, wrapped onto a
    # second row when one does not hold them.
    var k := fs(24)
    var rows: Array = [[]]
    var widths: Array = [0.0]
    for cn in c.counts:
        var w := 10.0 + 3.0 + font.get_string_size(str(cn.n), HORIZONTAL_ALIGNMENT_LEFT, -1, k).x
        var row: int = rows.size() - 1
        var add: float = w + (8.0 if not rows[row].is_empty() else 0.0)
        if not rows[row].is_empty() and widths[row] + add > inner.size.x:
            rows.append([])
            widths.append(0.0)
            row += 1
            add = w
        rows[row].append({"q": int(cn.q), "n": int(cn.n), "w": w})
        widths[row] += add
    for i in range(rows.size()):
        var x := inner.position.x + maxf(0.0, (inner.size.x - widths[i]) * 0.5)
        var base := r.position.y + 108.0 + i * 26.0
        for e in rows[i]:
            draw_rect(Rect2(x, base - 16, 10, 10).grow(1.5), C_INK)
            draw_rect(Rect2(x, base - 16, 10, 10), quality_color(e.q))
            dstr(Vector2(x + 13, base), str(e.n), HORIZONTAL_ALIGNMENT_LEFT, -1, k, Color.WHITE)
            x += e.w + 8.0

# C-33 quality colours (ui.json quality_colors, white .. gold).
# KES-C-99 the new gear's quality colours (ui.json kit_quality_colors: white, blue, yellow, green
# set, orange legend).
func kit_color(q: int) -> Color:
    var qc: Array = flow.ui.get("kit_quality_colors", [])
    return Color(str(qc[q])) if q >= 0 and q < qc.size() else Color.WHITE

func quality_color(q: int) -> Color:
    var qc: Array = flow.ui.get("quality_colors", [])
    return Color(str(qc[q])) if q >= 0 and q < qc.size() else Color.WHITE

# C-33 workshop; KES-C-79 工坊 (L2 of the hero page): the header with scrap, a grid of the four
# normal templates by five qualities (count per cell, the equipped copy and the selection
# outlined), the selected copy's effect and the one it merges into, the last result or
# rejection, 拆解 / 合成 (the scrap price in the button).
func _workshop_panel():
    var m: Dictionary = flow.workshop_model()
    var L: Dictionary = flow.ui.layout
    screen_bg()
    page_header(flow.text("workshop"), "icon_anvil", [["icon_scrap", num(flow.scrap())]])
    for c in m.cells:
        var r: Rect2 = c.rect
        var edge := C_BTN_EDGE
        if c.selected:
            edge = ui_color("edge", "select")
        elif c.count > 0:
            edge = quality_color(c.q)
        box(r, Color("1c3652") if c.count > 0 else Color("172a3f"), edge, 6.0 if c.selected else (4.0 if c.count > 0 else 2.0))
        var col := Color.WHITE if c.count > 0 else Color("6f8aa5")
        # KES-C-79: slot icon and name on top; below the quality as a coloured square (never as
        # "白／绿") and the count, a tick (已装备) when a hero wears one; rim in the quality colour.
        var inner := box_inner(r)
        parts_row(Rect2(inner.position.x, r.position.y + 12, inner.size.x, 40), [{"icon": c.icon, "mod": Color.WHITE if c.count > 0 else Color(0.45, 0.47, 0.55)}, c.base],
            24, col, false, 1, -1.0, 2.0)
        var cy := r.position.y + 78.0
        var cnt: String = c.count_text
        var k := fs(24)
        var w := 14.0 + 6.0 + font.get_string_size(cnt, HORIZONTAL_ALIGNMENT_LEFT, -1, k).x + (32.0 if c.equipped else 0.0)
        var x := r.position.x + (r.size.x - w) * 0.5
        draw_rect(Rect2(x, cy - 7, 14, 14).grow(1.5), C_INK)
        draw_rect(Rect2(x, cy - 7, 14, 14), quality_color(c.q))
        dstr(Vector2(x + 20, cy + 9), cnt, HORIZONTAL_ALIGNMENT_LEFT, -1, k, Color("9ff5a8") if c.mergeable else col)
        if c.equipped:
            icon("icon_check", Vector2(x + w - 12, cy), Color.WHITE, 1)
    var dy := BattleFlow.rect(L.ws_detail).position.y + 26
    for ln in m.detail_lines:
        dmstr(Vector2(BattleFlow.rect(L.ws_detail).position.x, dy), ln.s, HORIZONTAL_ALIGNMENT_LEFT, BattleFlow.rect(L.ws_detail).size.x, 24, 3,
            quality_color(int(ln.q)))
        dy += font.get_multiline_string_size(ln.s, HORIZONTAL_ALIGNMENT_LEFT, BattleFlow.rect(L.ws_detail).size.x, fs(24), 3, BRK).y + 8
    if m.notice != "":
        center_label(BattleFlow.rect(L.ws_notice), m.notice, 24, Color("9ff5a8") if m.notice_ok else Color("ff9c8a"))
    var dr: Rect2 = BattleFlow.rect(L.ws_dismantle)
    var din := _btn_bg(dr, "secondary" if m.can_dismantle else "off")
    var dp: Array = [flow.text("ws_dismantle")]
    if int(m.dismantle_gain) > 0:
        dp += [{"icon": "icon_scrap"}, "+%d" % int(m.dismantle_gain)]
    parts_row(din, dp, 30, Color.WHITE, m.can_dismantle, 1)
    var mr: Rect2 = BattleFlow.rect(L.ws_merge)
    var min_ := _btn_bg(mr, "primary" if m.can_merge else "off")
    var mp: Array = [flow.text("ws_merge")]
    if int(m.merge_fee) > 0:
        mp += [{"icon": "icon_scrap"}, str(m.merge_fee)]
    parts_row(min_, mp, 30, Color.WHITE, m.can_merge, 1)

# KES-C-101 damage number colours by school (design KES-C-94 section 10), also the bolts' orbs;
# KES-C-102 reads them from ui.json school_colors (this table is the fallback).
const SCHOOL_COLORS := {"physical": "ffd23f", "frost": "6cc8ff", "fire": "ff8a1f", "arcane": "b98cff", "nature": "62d36b", "heal": "3fe8b0"}

func school_color(s: String) -> Color:
    return Color(str(flow.ui.get("school_colors", {}).get(s, SCHOOL_COLORS.get(s, "ffffff"))))

func _dashed_ellipse(c: Vector2, r: float, col: Color):
    var n := 32
    for k in range(n):
        if k % 2 == 1:
            continue
        var a0 := TAU * k / n
        var a1 := TAU * (k + 1) / n
        draw_line(c + Vector2(cos(a0) * r, sin(a0) * r * flow.sim.cfg.y_scale),
            c + Vector2(cos(a1) * r, sin(a1) * r * flow.sim.cfg.y_scale), col, 3)

func _outline(pts: PackedVector2Array, col: Color, w: float):
    var loop := pts.duplicate()
    loop.append(pts[0])
    draw_polyline(loop, col, w)

func _dashed_poly(pts: PackedVector2Array, col: Color, w := 3.0, dash := 8.0):
    for i in range(pts.size()):
        draw_dashed_line(pts[i], pts[(i + 1) % pts.size()], col, w, dash)

func _dashed_box(r: Rect2, col: Color):
    _dashed_poly(PackedVector2Array([r.position, r.position + Vector2(r.size.x, 0), r.end, r.position + Vector2(0, r.size.y)]), col)

# KES-C-102 node colours (design KES-C-94 9.2; C-72 left the tree's colours to this card):
# [fill, rim, glyph]: lit (has points) mint rim on teal green, open (a point can go in) mint rim
# on dark, short (open but no free point) a dim mint rim, swap (its group's other choice is lit:
# grey with a slash, a tap switches), dark (not open: grey dashes), locked (another hero's: grey
# dashes and a lock). The selection lightens the fill and rims it white.
const TREE_LOOKS := {
    "lit": [Color("1f6e5e"), Color("62feda"), Color.WHITE], "open": [Color("10233a"), Color("62feda"), Color("62feda")],
    "short": [Color("10233a"), Color("3f9c8c"), Color("8fcfc2")], "swap": [Color("1e2733"), Color("6a7686"), Color("8a96a6")],
    "dark": [Color(0.06, 0.09, 0.13, 0.85), Color("4e5a6a"), Color("5e6a7a")], "locked": [Color(0.06, 0.09, 0.13, 0.85), Color("4e5a6a"), Color("5e6a7a")]}
const LINK_COLORS := {"lit": Color("62feda"), "open": Color("6f8fa8"), "dark": Color("4a5666")}
const C_GOLD := Color("f2c84b")

func _tree_look(st: String) -> String:
    match st:
        "full", "more", "lit_short":
            return "lit"
        "open", "short", "swap", "locked":
            return st
    return "dark"

# The outline of a node of this kind around c, w across: skill and passive squares (corners cut),
# enhance a circle, variant a diamond, key and legend octagons.
func _tree_shape(kind: String, c: Vector2, w: float) -> PackedVector2Array:
    var s := w * 0.5
    var pts := PackedVector2Array()
    match kind:
        "enhance":
            for k in range(24):
                pts.append(c + Vector2.RIGHT.rotated(TAU * k / 24.0) * s)
        "key", "legend":
            for k in range(8):
                pts.append(c + Vector2.RIGHT.rotated(TAU * (k + 0.5) / 8.0) * s / cos(PI / 8.0))
        "variant":
            for k in range(4):
                pts.append(c + Vector2.RIGHT.rotated(PI * 0.5 * k) * s)
        _:
            var e := maxf(3.0, s * 0.18)
            pts.append_array([c + Vector2(-s + e, -s), c + Vector2(s - e, -s), c + Vector2(s, -s + e), c + Vector2(s, s - e),
                c + Vector2(s - e, s), c + Vector2(-s + e, s), c + Vector2(-s, s - e), c + Vector2(-s, -s + e)])
    return pts

# KES-C-102 技能天赋 page (design KES-C-94 9.2 plan A 大树): the tree on its canvas (gold trunk with
# the hubs and their need, links, nodes with their names beside them), the mini map, the last
# result at the canvas bottom; over the canvas edges the header (返回, the hero's bust and
# "名字 · 职业" (a tap: the next hero), the free points, the red 重置) and the detail area with the
# page's one main button; the reset confirm (取消 / 重置) over everything while it is open.
func _tree_panel():
    var m: Dictionary = flow.tree_model()
    var L: Dictionary = flow.ui.layout
    screen_bg()
    var cv: Rect2 = m.canvas
    draw_rect(cv, Color(C_INK, 0.45))
    var s: float = m.scale
    for t in m.trunk:
        if t.lit:
            draw_line(t.from, t.to, C_INK, 12.0 * s + 4.0)
            draw_line(t.from, t.to, C_GOLD, 12.0 * s)
        else:
            draw_dashed_line(t.from, t.to, Color("6a5a2a"), 5.0 * s, 12.0)
    for l in m.links:
        var pts := PackedVector2Array(l.points)
        var col: Color = LINK_COLORS.get(str(l.state), LINK_COLORS.dark)
        for i in range(pts.size() - 1):
            if l.state == "dark":
                draw_dashed_line(pts[i], pts[i + 1], col, 3.0, 9.0)
            else:
                draw_line(pts[i], pts[i + 1], col, 5.0 if l.state == "lit" else 3.0)
    # Where nodes and their names are, so a hub's label goes where it covers none of them.
    var taken: Array = []
    for nd in m.nodes:
        var nr: Rect2 = nd.rect
        taken.append(Rect2(nr.position - Vector2(70.0 - nr.size.x * 0.5, 0) if m.names else nr.position,
            Vector2(140.0 if m.names else nr.size.x, nr.size.y + (44.0 if m.names else 12.0))).grow(4))
    for hb in m.hubs:
        var hc: Vector2 = hb.pos
        var d := 24.0 * s
        var dia := PackedVector2Array([hc + Vector2(0, -d), hc + Vector2(d, 0), hc + Vector2(0, d), hc + Vector2(-d, 0)])
        draw_colored_polygon(dia, Color("5a4510") if hb.lit else Color("2a3340"))
        _outline(dia, C_INK, 7)
        _outline(dia, C_GOLD if hb.lit else Color("6a7686"), 4)
        draw_circle(hc, 8.0 * s, Color("ffe08a") if hb.lit else Color("6a7686"))
        if not hb.lit and _canvas_clear(Rect2(hc + Vector2(d + 8, -d - 10), Vector2(20, 20)), m):
            _lock(hc + Vector2(d + 18, -d), 1)
        if not m.names:
            continue
        var tw := font.get_string_size(str(hb.text), HORIZONTAL_ALIGNMENT_LEFT, -1, fs(24)).x + 16.0
        var spots := [Vector2(-tw * 0.5, d + 10), Vector2(d + 40, -15), Vector2(-d - 14 - tw, -15), Vector2(16, d + 10),
            Vector2(-16 - tw, d + 10), Vector2(16, -d - 40), Vector2(-16 - tw, -d - 40)]
        var tr := Rect2(hc + spots[0], Vector2(tw, 30))
        for o in spots:
            var q := Rect2(hc + o, Vector2(tw, 30))
            if q.position.x >= 4 and q.end.x <= 716 and not taken.any(func(t): return t.intersects(q)):
                tr = q
                break
        taken.append(tr)
        if not _canvas_clear(tr, m):
            continue
        draw_rect(tr, Color(C_INK, 0.8))
        center_label(tr, str(hb.text), 24, Color("ffd166") if hb.lit else C_DIM_TEXT)
    for nd in m.nodes:
        _tree_node(nd, m)
    _tree_map(m.map)
    if str(m.notice) != "":
        var nr: Rect2 = BattleFlow.rect(L.tree_notice)
        draw_rect(nr, Color(C_INK, 0.85))
        center_label(nr, str(m.notice), 24, Color("9ff5a8") if m.notice_ok else Color("ff9c8a"))
    # Header and the lower area cover whatever of the tree reaches past the canvas.
    var bar: Rect2 = flow.layout("page_bar")
    draw_rect(Rect2(0, 0, 720, cv.position.y), Color("0d1a2a"))
    draw_rect(Rect2(0, cv.end.y, 720, 1280.0 - cv.end.y), Color("0d1a2a"))
    _bar_band(bar, false)
    button(flow.layout("page_back"), flow.text("back"), 24, "normal", "", Color.WHITE, "icon_back")
    var hr: Rect2 = flow.layout("tree_hero")
    _bust(hr.position + Vector2(32, hr.size.y * 0.5), 26, str(m.hero), 2)
    var hl: String = m.hero_line
    var hx := hr.position.x + 70
    dstr(Vector2(hx, hr.position.y + hr.size.y * 0.5 + 12), hl, HORIZONTAL_ALIGNMENT_LEFT, -1, fit(hl, 30, hr.end.x - hx - (20 if m.switch else 0)), Color("ffd166"))
    if m.switch:
        _chevron(Vector2(hr.end.x - 8, hr.get_center().y))
    chip(flow.layout("tree_points"), "icon_talent_point", str(m.free))
    button(flow.layout("page_side"), flow.text("reset"), 24, "danger" if m.can_reset else "off")
    var d: Dictionary = m.detail
    var dr: Rect2 = BattleFlow.rect(L.tree_detail)
    box(dr, Color("13283f"))
    if not d.is_empty():
        _tree_detail(dr, d)
        button(BattleFlow.rect(L.tree_act), str(d.button), 36, "primary" if d.look == "go" else "off")
    if m.confirm:
        # 重置 asks first (L3 popup, design 9.6): "重置天赋？", the hero and the points back, 取消 / 重置 (red).
        _dim()
        ui_popup_from = ui_boxes.size()
        var C: Dictionary = L.tree_confirm
        var r: Rect2 = BattleFlow.rect(C.box)
        panel(r)
        center_label(Rect2(r.position + Vector2(0, 40), Vector2(r.size.x, 70)), str(m.confirm_title), 38, Color("ffc865"))
        center_label(Rect2(r.position + Vector2(0, 120), Vector2(r.size.x, 60)), str(m.confirm_note), 30)
        button(BattleFlow.rect(C.no), flow.text("no"), 30, "normal")
        button(BattleFlow.rect(C.yes), flow.text("reset"), 30, "danger")

# One node (see TREE_LOOKS): the shape, its glyph inside, a skill's level as gold cells under it,
# the slash of a group's untaken choice, a lock on another hero's, the name under it while names
# show (tree_view.name_zoom), and the white rim of the selection.
# Text and icons go only where the canvas shows them whole, off the mini map and the notice line
# (whatever reaches past the canvas is covered by the header and the detail area).
func _canvas_clear(r: Rect2, m: Dictionary) -> bool:
    var cv: Rect2 = m.canvas
    if not cv.encloses(r) or r.intersects(flow.layout("tree_map")):
        return false
    return str(m.notice) == "" or not r.intersects(flow.layout("tree_notice"))

func _tree_node(nd: Dictionary, m: Dictionary):
    var names: bool = m.names
    var look: Array = TREE_LOOKS[_tree_look(str(nd.state))]
    var c: Vector2 = nd.center
    var w: float = nd.size
    var shape := _tree_shape(str(nd.kind), c, w)
    var fill: Color = look[0]
    if nd.focus:
        fill = fill.lightened(0.22)
    draw_colored_polygon(shape, fill)
    if nd.state in ["dark", "locked"] and not nd.focus:
        _dashed_poly(shape, look[1], 3.0, 7.0)
    else:
        _outline(shape, C_INK, 7)
        _outline(shape, Color.WHITE if nd.focus else look[1], 4)
    var g: String = nd.glyph
    if str(nd.kind) == "passive" and w < 44.0:
        g = ""        # "0/3" does not fit a node this small (zoomed out)
    if g != "" and _canvas_clear(Rect2(c - Vector2(w, w) * 0.5, Vector2(w, w)), m):
        var gcol: Color = look[2]
        if str(nd.kind) == "skill" and nd.lit:
            gcol = school_color(str(nd.school)) if str(nd.school) != "" else Color("ffd166")
        center_label(Rect2(c - Vector2(w, w) * 0.5, Vector2(w, w)), g, 36 if str(nd.kind) == "skill" and w >= 54 else 24, gcol)
    if nd.state == "swap":
        draw_line(c + Vector2(-w * 0.45, w * 0.45), c + Vector2(w * 0.45, -w * 0.45), Color("8a96a6"), 3)
    if nd.state == "locked" and _canvas_clear(Rect2(c - Vector2(w, w) * 0.5 - Vector2(10, 10), Vector2(20, 20)), m):
        _lock(c + Vector2(-w * 0.5, -w * 0.5), 1)
    var below := c.y + w * 0.5 + 4.0
    if int(nd.pips) > 0:
        var pw := maxf(6.0, w / 6.0)
        var x0 := c.x - (pw + 2.0) * int(nd.pips) * 0.5
        for i in range(int(nd.pips)):
            var q := Rect2(x0 + i * (pw + 2.0), below, pw, 6)
            draw_rect(q.grow(1), C_INK)
            draw_rect(q, C_GOLD if i < int(nd.rank) else Color("3a4656"))
        below += 10.0
    if names:
        var col := Color.WHITE if nd.lit else (C_DIM_TEXT if nd.state in ["dark", "locked", "swap"] else Color("cfe3f5"))
        var tw := font.get_string_size(str(nd.name), HORIZONTAL_ALIGNMENT_LEFT, -1, fs(24)).x
        var nr := Rect2(c.x - tw * 0.5 - 4, below, tw + 8, 28)
        if _canvas_clear(nr, m):
            draw_rect(nr, Color(C_INK, 0.55))
            center_label(nr, str(nd.name), 24, col)

# The mini map: the whole tree small (trunk, hubs, a dot per node) and the part on the canvas.
func _tree_map(mm: Dictionary):
    var r: Rect2 = mm.rect
    draw_rect(r, Color(C_INK, 0.85))
    draw_rect(r.grow(-1.5), C_BTN_EDGE, false, 3)
    if mm.trunk.size() == 2:
        draw_line(mm.trunk[0], mm.trunk[1], C_GOLD, 3)
    for dt in mm.dots:
        draw_rect(Rect2((dt.pos as Vector2) - Vector2(2, 2), Vector2(4, 4)), C_MINT if dt.lit else Color("5e6a7a"))
    for hb in mm.hubs:
        var hc: Vector2 = hb.pos
        draw_colored_polygon(PackedVector2Array([hc + Vector2(0, -6), hc + Vector2(6, 0), hc + Vector2(0, 6), hc + Vector2(-6, 0)]),
            C_GOLD if hb.lit else Color("6a7686"))
    var v: Rect2 = mm.view
    if v.has_area():
        draw_rect(v, Color.WHITE, false, 2)

# The selected node in the detail area: a skill as its card (value now -> next level, mana and
# cooldown, the next milestone with the variant chosen); another node its shape, name, kind tag,
# points now -> after the next one and what it does. The reason it cannot take a point in red.
func _tree_detail(dr: Rect2, d: Dictionary):
    var bad: String = str(d.extra) if d.extra_bad else ""
    if str(d.kind) == "skill":
        _skill_detail(dr, d, str(d.level), ["value", "cost", "ms"], 3, bad)
        if bad == "" and str(d.extra) != "":
            dstr(Vector2(dr.position.x, dr.position.y + 96), str(d.extra), HORIZONTAL_ALIGNMENT_RIGHT, dr.size.x - 20, 24, C_DIM_TEXT)
        return
    var look: Array = TREE_LOOKS[_tree_look(str(d.state))]
    var c := dr.position + Vector2(56, 56)
    var shape := _tree_shape(str(d.kind), c, 64)
    draw_colored_polygon(shape, look[0])
    _outline(shape, C_INK, 7)
    _outline(shape, look[1], 4)
    if str(d.glyph) != "":
        center_label(Rect2(c - Vector2(32, 32), Vector2(64, 64)), str(d.glyph), 24, look[2])
    var x := dr.position.x + 110
    dstr(Vector2(x, dr.position.y + 54), str(d.name), HORIZONTAL_ALIGNMENT_LEFT, -1, fit(str(d.name), 36, 300), Color("ffd166"))
    _chip_tag(Vector2(x, dr.position.y + 66), str(d.tag), Color("cfe3f5"), 32)
    dstr(Vector2(dr.position.x, dr.position.y + 54), str(d.level), HORIZONTAL_ALIGNMENT_RIGHT, dr.size.x - 20, fit(str(d.level), 30, 220), Color.WHITE)
    var lines := 2 if bad != "" or str(d.extra) != "" else 3
    dmstr(Vector2(dr.position.x + 20, dr.position.y + 136), str(d.desc), HORIZONTAL_ALIGNMENT_LEFT, dr.size.x - 40, 24, lines, Color("e8f6ff"))
    if str(d.extra) != "":
        dstr(Vector2(dr.position.x + 20, dr.end.y - 18), str(d.extra), HORIZONTAL_ALIGNMENT_LEFT, -1, fit(str(d.extra), 24, dr.size.x - 40),
            Color("ff7a6e") if d.extra_bad else C_DIM_TEXT)

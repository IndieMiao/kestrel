extends "res://src/ui/battle_view.gd"
# KES-C-107 (KES-C-116: the game's view, scenes/battle.tscn): the battle view over DungeonFlow. In a dungeon run the field
# layers (ground to numbers) are drawn through a camera that follows the rally point (dungeon.json
# view.camera_screen: where the rally point sits on screen; camera_lerp: how fast it catches up;
# kept inside the map, whole pixels); the HUD stays put. Only the enemies on screen are drawn.
# KES-C-111: the ground is pixel art baked
# once per map (see bake_ground); the minimap shows only the squad's surroundings and no enemies;
# the off-screen arrow toward the nearest enemy only with view.arrow; (view.perf_overlay) the
# enemies on screen and the mean frame time of the last second.
const DungeonFlow = preload("res://src/ui/dungeon_flow.gd")
const DungeonGen = preload("res://src/battle/dungeon_gen.gd")
const DungeonGround = preload("res://src/ui/dungeon_ground.gd")

var cam := Vector2.ZERO              # screen offset of the field layers
var _cam_run := -1                   # flow.runs the camera was placed for (snaps on a new run)
var _mini_tex: ImageTexture
var _mini_key := ""
var frame_ms := 0.0                  # mean frame time over the last second (perf overlay, report)
var _ft_acc := 0.0
var _ft_n := 0
var on_screen := 0                   # enemies drawn in the last frame
var arrow_drawn := 0                 # frames the off-screen arrow was drawn (tests)
var mini_drawn := 0                  # frames the minimap was drawn (tests)

# KES-C-116: scenes/battle.tscn is the game (the chapter's stages are dungeons); scenes/dungeon.tscn
# sets lab: the experiment's own stages, its seed line and the perf line.
@export var lab := false

func _new_flow():
    return DungeonFlow.new(Content.field_stages(Content.load_all()) if field_stages else {}, {}, settings_path, save_dir, lab)

func layers() -> Array:
    return DLAYERS if flow != null and flow.dungeon_sim() else LAYERS

func _hud_cam() -> Vector2:
    return cam.round() if flow != null and flow.dungeon_sim() else Vector2.ZERO

func dview() -> Dictionary:
    return flow.data.dungeon.view

# Wall-clock time between frames (not the engine's delta, which Movie Maker fixes).
var _ft_last := 0
func _process(delta):
    var now := Time.get_ticks_usec()
    if _ft_last > 0:
        _ft_acc += (now - _ft_last) / 1000000.0
        _ft_n += 1
    _ft_last = now
    if _ft_acc >= 1.0:
        frame_ms = 1000.0 * _ft_acc / _ft_n
        _ft_acc = 0.0
        _ft_n = 0
    super._process(delta)

func tick(delta: float):
    super.tick(delta)
    update_camera(delta)
    _amb_tick(delta)

# Camera toward the rally point (snaps at the start of a run), clamped to the map.
func update_camera(delta: float):
    if flow == null or not flow.dungeon_sim():
        cam = Vector2.ZERO
        flow.input.cam = cam
        return
    var want := camera_target()
    if _cam_run != flow.runs:
        _cam_run = flow.runs
        cam = want
    else:
        cam = cam.lerp(want, 1.0 - exp(-float(dview().camera_lerp) * delta))
    flow.input.cam = cam.round()

func camera_target() -> Vector2:
    var s = flow.sim
    var at: Array = dview().camera_screen
    var want: Vector2 = Vector2(float(at[0]), float(at[1])) - Ground.to_screen(s.cfg, s.center)
    var field: Rect2 = flow.layout("field")
    var top: float = Ground.to_screen(s.cfg, Vector2.ZERO).y
    var bottom: float = Ground.to_screen(s.cfg, s.size).y
    want.x = clampf(want.x, minf(0.0, 720.0 - s.size.x), 0.0)
    want.y = clampf(want.y, minf(0.0, field.end.y - bottom), maxf(0.0, field.position.y - top))
    return want

func _draw():
    if flow == null:
        return
    if not flow.dungeon_sim():
        super._draw()
        return
    _cfg = flow.sim.cfg
    draw_count += 1
    layer_log.clear()
    ui_boxes.clear()
    decor_drawn = 0
    on_screen = 0
    var c := cam.round()
    var shake: Vector2 = impact.shake(flow.low_fx) if _feel_live() else Vector2.ZERO
    shake += amb.quake_offset() if amb != null and _feel_live() else Vector2.ZERO
    for l in DLAYERS:
        layer_log.append(l)
        if l == "overlay":
            ui_overlay_from = ui_boxes.size()
        _shake = shake + c if DSHAKEN.has(l) else Vector2.ZERO
        draw_set_transform(_shake)
        var t0 := Time.get_ticks_usec()
        call("_layer_" + l)
        layer_us[l] = int(layer_us.get(l, 0)) + Time.get_ticks_usec() - t0
    _shake = Vector2.ZERO
    draw_set_transform(Vector2.ZERO)

func on_view(p: Vector2) -> bool:
    if not flow.dungeon_sim():
        return true
    var q := scr(p) + cam.round()
    var ok := q.x > -80 and q.x < 800 and q.y > 120 and q.y < 1400
    if ok and flow.fog_on() and not flow.run_fog().explored(p):
        ok = false          # KES-C-113: never seen: not drawn
        fogged += 1
    if ok:
        on_screen += 1
    return ok

# Ground rect on screen (for the minimap frame and the perf count).
func view_ground() -> Rect2:
    var s = flow.sim
    var field: Rect2 = flow.layout("field")
    var a := Ground.to_ground(s.cfg, field.position - cam.round(), 0.0)
    var b := Ground.to_ground(s.cfg, field.end - cam.round(), 0.0)
    return Rect2(a, b - a)

func _color(k: String) -> Color:
    return Color(str(dview().colors[k]))

# ---- KES-C-111 ground: the map baked once into one pixel-art image (src/ui/dungeon_ground.gd) ----
var _ground_tex: ImageTexture
var _ground_key := ""
var _props: Array = []          # [foot y, "prop", {id, foot}] standing scenery
var _art_tex := {}
var bake_ms := 0.0              # time the last bake took (report)

func dart() -> Dictionary:
    return flow.data.dungeon.art

func _art_texture(id: String) -> Texture2D:
    var path := DungeonGround.art_path(flow.data.dungeon, flow.theme, id)
    if not _art_tex.has(path):
        var img: Image = DungeonGround.art_img(flow.data.dungeon, id, flow.theme)
        _art_tex[path] = ImageTexture.create_from_image(img) if img != null else null
    return _art_tex[path]

func ground_texture() -> ImageTexture:
    var m: Dictionary = flow.sim.map
    var key := "%s/%d/%d/%s/%s" % [flow.stage_id, int(m.seed), m.grid.size(), flow.theme, flow.amb_on("canopy")]
    if key == _ground_key and _ground_tex != null:
        return _ground_tex
    var t0 := Time.get_ticks_usec()
    _ground_tex = ImageTexture.create_from_image(DungeonGround.bake(flow.data.dungeon, m, flow.theme, flow.amb_on("canopy")))
    _ground_key = key
    _props = DungeonGround.standing_props(m, flow.data.dungeon, flow.theme)
    bake_ms = (Time.get_ticks_usec() - t0) / 1000.0
    return _ground_tex

func _unit_extras(list: Array):
    if not flow.dungeon_sim():
        return
    ground_texture()
    _visible_props.clear()
    for it in _props:
        var q := scr(it[2].foot) + cam.round()
        if q.x > -120 and q.x < 840 and q.y > 100 and q.y < 1500:
            list.append(it)
            _visible_props.append(it)
    _loot_extras(list)

func _draw_extra(it: Array):
    match it[1]:
        "lprop":
            _draw_lprop(it[2])
            return
        "shrine":
            _draw_shrine(it[2])
            return
        "drop":
            _draw_drop(it[2])
            return
    if it[1] != "prop":
        return
    var tex := _art_texture(str(it[2].id))
    if tex == null:
        return
    var k := float(dart().scale)
    var size := Vector2(tex.get_width(), tex.get_height()) * k
    var f := scr(it[2].foot)
    var r := Rect2((f - Vector2(size.x * 0.5, size.y)).round(), size)
    var a := 1.0
    if size.y > 120.0:            # tall props only (trees, pillars): the low ones never hide anyone
        var pts := _occluder_points()
        if flow.amb_mode("occlude") == "outline":
            if covered_now(r, it[2].foot, pts, false):
                _outline_rects.append([r, it[2].foot])
        else:
            a = _smooth_alpha(it[2], r, pts)
    draw_texture_rect(tex, r, false, Color(1, 1, 1, a))
    props_drawn += 1

# KES-C-112: a tall prop over the rally point or a hero behind it (its foot further up) fades.
func _prop_alpha(r: Rect2, foot: Vector2) -> float:
    var pf: Dictionary = dart().get("prop_fade", {})
    if pf.is_empty():
        return 1.0
    var s = flow.sim
    var pts: Array = [s.center]
    for h in s.heroes:
        if not h.down:
            pts.append(h.p)
    for p in pts:
        if p.y < foot.y and r.grow(-6).has_point(scr(p) + Vector2(0, -30)):
            props_faded += 1
            return float(pf.alpha)
    return 1.0

var props_faded := 0            # props drawn faded (tests)
var props_drawn := 0            # standing props drawn (tests)

func _layer_ground():
    if not flow.dungeon_sim():
        super._layer_ground()
        return
    var m: Dictionary = flow.sim.map
    var c := cam.round()
    draw_rect(Rect2(-c, Vector2(720, 1280)), DungeonGround._col(flow.data.dungeon, "void", flow.theme))
    var tex := ground_texture()
    var k := float(dart().scale)
    var o := scr(Vector2.ZERO)
    draw_texture_rect(tex, Rect2(o, Vector2(tex.get_width(), tex.get_height()) * k), false)

func _layer_decals():
    if not flow.dungeon_sim():
        super._layer_decals()
        return
    _draw_rivet_zones()
    _draw_boss_dash()
    _upgrade_ground()

func _layer_hud():
    super._layer_hud()
    if flow.dungeon_sim() and flow.overlay in ["", "pause", "confirm", "levelup", "falling"]:
        if bool(dview().get("arrow", false)):
            _off_screen_arrow()
        _minimap()

func _minimap_tex(m: Dictionary) -> ImageTexture:
    var key := "%s/%d/%d" % [flow.stage_id, int(m.seed), m.grid.size()]
    if key == _mini_key and _mini_tex != null:
        return _mini_tex
    var img := Image.create(m.cols, m.rows, false, Image.FORMAT_RGBA8)
    img.fill(Color(0, 0, 0, 0))
    for y in range(m.rows):
        for x in range(m.cols):
            var v: int = m.grid[y * m.cols + x]
            if v == DungeonGen.FLOOR:
                img.set_pixel(x, y, Color("8a7f99"))
            elif v != DungeonGen.WALL:
                img.set_pixel(x, y, Color("4c4257"))
    _mini_tex = ImageTexture.create_from_image(img)
    _mini_key = key
    return _mini_tex

# KES-C-111: the minimap shows only the tiles round the squad (view.minimap_tiles, about two
# screens across), no enemies: the map's floor, the obstacles darker, the squad and the screen's
# frame. How many enemies are left is the HUD's 剩余 count.
func minimap_window() -> Rect2:
    var m: Dictionary = flow.sim.map
    var win: Array = dview().minimap_tiles
    var ct: Vector2 = flow.sim.center / float(m.tile)
    var size := Vector2(float(win[0]), float(win[1]))
    return Rect2(ct - size * 0.5, size)

func _minimap():
    var s = flow.sim
    var m: Dictionary = s.map
    var box_a: Array = dview().minimap
    var area := Rect2(box_a[0], box_a[1], box_a[2], box_a[3])
    var w := minimap_window()
    var k := minf(area.size.x / w.size.x, area.size.y / w.size.y)
    var size := w.size * k
    var r := Rect2(area.position + Vector2(area.size.x - size.x, 0), size)
    draw_rect(r.grow(6), Color(C_INK, float(dview().minimap_alpha)))
    var tex := _minimap_tex(m)
    if flow.fog_on():
        tex = _mini_fog_tex(m)        # KES-C-113: only the explored tiles
    var src := w.intersection(Rect2(Vector2.ZERO, Vector2(m.cols, m.rows)))
    if src.size.x > 0 and src.size.y > 0:
        var dst := Rect2(r.position + (src.position - w.position) * k, src.size * k)
        draw_texture_rect_region(tex, dst, src)
    var to := func(p: Vector2) -> Vector2: return r.position + (p / m.tile - w.position) * k
    var g := view_ground()
    var gr := Rect2(to.call(g.position), g.size / m.tile * k).intersection(r)
    draw_rect(gr, Color(1, 1, 1, 0.7), false, 2)
    # KES-C-113: red dots for the enemies in the window on explored cells (all of them without fog).
    var dc: Dictionary = dview().get("minimap_dot", {})
    var gw := Rect2(w.position * m.tile, w.size * m.tile)
    var shown: Array = flow.run_fog().dots(s.mobs, gw) if flow.fog_on() else s.mobs.filter(func(x): return gw.has_point(x.p))
    mini_dots = shown.size()
    for x in shown:
        var boss: bool = x.id == s.boss_id
        draw_circle(to.call(x.p), float(dc.get("radius", 3.0)) * (1.6 if boss else 1.0), Color(str(dc.get("boss" if boss else "color", "ff3b3b"))))
    draw_circle(to.call(s.center), 4.5, C_MINT)
    draw_rect(r.grow(6), Color(C_WOOD, 0.9), false, 3)
    if flow.lab:
        dstr(Vector2(r.position.x - 6, r.end.y + 30), flow.seed_label(), HORIZONTAL_ALIGNMENT_RIGHT, r.size.x + 12, 18, Color("cfc6d8"))
    # KES-C-111: the theme button (tap: the other art theme on the same map).
    var tb: Rect2 = flow.theme_rect()
    draw_rect(tb, Color(C_INK, 0.8))
    draw_rect(tb, Color(C_WOOD, 0.9), false, 3)
    dstr(Vector2(tb.position.x, tb.position.y + tb.size.y * 0.5 + 9), flow.theme_label(), HORIZONTAL_ALIGNMENT_CENTER, tb.size.x, 20, Color.WHITE)
    var ab: Rect2 = flow.ambience_rect()
    draw_rect(ab, Color(C_INK, 0.8))
    draw_rect(ab, Color(C_WOOD, 0.9), false, 3)
    dstr(Vector2(ab.position.x, ab.position.y + ab.size.y * 0.5 + 9), str(flow.data.dungeon.ambience.text.button), HORIZONTAL_ALIGNMENT_CENTER, ab.size.x, 20, Color.WHITE)
    mini_drawn += 1
    if flow.lab and bool(dview().get("perf_overlay", false)):
        dstr(Vector2(8, 1230), str(flow.data.dungeon.text.perf) % [on_screen, frame_ms], HORIZONTAL_ALIGNMENT_LEFT, 400, 18, Color(1, 1, 1, 0.7))

# With no enemy on screen: an arrow at the field's edge toward the nearest one.
func _off_screen_arrow():
    var s = flow.sim
    if s.mobs.is_empty() or on_screen > 0:
        return
    var best = null
    var bd := INF
    for x in s.mobs:
        var d: float = x.p.distance_to(s.center)
        if d < bd:
            bd = d
            best = x
    var from: Vector2 = scr(s.center) + cam.round()
    var to: Vector2 = scr(best.p) + cam.round()
    var dir := (to - from).normalized()
    var field: Rect2 = flow.layout("field").grow(-float(dview().arrow_margin))
    # Walk from the squad toward the enemy to the field's inset edge.
    var tmax := INF
    if dir.x > 0.001: tmax = minf(tmax, (field.end.x - from.x) / dir.x)
    if dir.x < -0.001: tmax = minf(tmax, (field.position.x - from.x) / dir.x)
    if dir.y > 0.001: tmax = minf(tmax, (field.end.y - from.y) / dir.y)
    if dir.y < -0.001: tmax = minf(tmax, (field.position.y - from.y) / dir.y)
    var tip := from + dir * maxf(0.0, tmax)
    var n := Vector2(-dir.y, dir.x)
    var col := Color("ff4d4d") if best.id != s.boss_id else Color("ff9f1c")
    var pts := PackedVector2Array([tip, tip - dir * 34 + n * 20, tip - dir * 22, tip - dir * 34 - n * 20])
    draw_colored_polygon(pts, Color(C_INK, 0.85))
    var inner := PackedVector2Array([tip - dir * 4, tip - dir * 30 + n * 14, tip - dir * 22, tip - dir * 30 - n * 14])
    draw_colored_polygon(inner, col)
    arrow_drawn += 1

# ---- KES-C-112 the boss's charge and leap ----

var dash_drawn := 0             # frames a charge or leap mark was drawn (tests)

# Under the units: the charge's chevrons running down its lane (the lane itself is the red warning)
# and the leap's dashed arc from the boss to the circle, with the boss's shadow sliding along it.
func _draw_boss_dash():
    var sim = flow.sim
    var m = sim.find_mob(sim.boss_id)
    if m == null or m.get("dash") == null:
        return
    var dsh: Dictionary = m.dash
    var col := Color(str(flow.ui.boss.move_color))
    var a := scr(dsh.from)
    var b := scr(dsh.to)
    var dir := (b - a).normalized() if a.distance_to(b) > 1.0 else Vector2.DOWN
    if dsh.kind == "charge":
        var step := 52.0
        var d := fmod(float(sim.tick_count) * 4.0, step)
        while d < a.distance_to(b) - 20.0:
            var q := a + dir * d
            draw_polyline(PackedVector2Array([q - dir.rotated(0.7) * 16, q, q - dir.rotated(-0.7) * 16]), Color(C_INK, 0.6), 8)
            draw_polyline(PackedVector2Array([q - dir.rotated(0.7) * 16, q, q - dir.rotated(-0.7) * 16]), col, 4)
            d += step
        if bool(dsh.wall):
            # Where it will hit the wall: a jagged mark at the lane's end.
            var n := Vector2(-dir.y, dir.x)
            draw_polyline(PackedVector2Array([b - n * 30, b + dir * 10 - n * 10, b - dir * 6, b + dir * 10 + n * 10, b + n * 30]), C_STAR, 4)
    else:
        var h := clampf(a.distance_to(b) * 0.35, 80.0, 260.0)
        var pts := PackedVector2Array()
        for i in range(25):
            var k := i / 24.0
            pts.append(a.lerp(b, k) + Vector2(0, -sin(PI * k) * h))
        for i in range(0, 24, 2):
            draw_line(pts[i], pts[i + 1], Color(C_INK, 0.55), 7)
            draw_line(pts[i], pts[i + 1], col, 3)
        if sim.tick_count >= int(dsh.go_tick):
            shadow(scr(m.p), 46.0, Color(0, 0, 0, 0.35))
    dash_drawn += 1

# The boss in the air (leap) is drawn lifted along the arc; its shadow stays on the ground.
func _draw_mob_sprite(m: Dictionary, alpha: float):
    var sim = flow.sim
    if m.get("dash") != null and m.dash.kind == "leap" and sim.tick_count >= int(m.dash.go_tick):
        var dsh: Dictionary = m.dash
        var k := clampf(float(sim.tick_count - int(dsh.go_tick)) / maxf(1.0, float(int(dsh.end_tick) - int(dsh.go_tick))), 0.0, 1.0)
        var h := clampf(scr(dsh.from).distance_to(scr(dsh.to)) * 0.35, 80.0, 260.0)
        var up: Dictionary = m.duplicate()
        up.p = m.p + Vector2(0, -sin(PI * k) * h / float(sim.cfg.y_scale))
        super._draw_mob_sprite(up, alpha)
        return
    super._draw_mob_sprite(m, alpha)

# ---- KES-C-113: fog of war, tree occlusion without flicker, light and atmosphere ----
const DungeonAmbience = preload("res://src/ui/dungeon_ambience.gd")
const WavLoop = preload("res://src/ui/wav_loop.gd")
const DLAYERS := ["ground", "amb_ground", "decals", "rally_circle", "danger_fill", "units", "xray", "skills",
    "amb_air", "fog", "amb_grade", "amb_light", "amb_vignette", "warn_outline", "numbers", "hud", "overlay"]
const DSHAKEN := ["ground", "amb_ground", "decals", "rally_circle", "danger_fill", "units", "xray", "skills",
    "amb_air", "fog", "amb_light", "warn_outline", "numbers"]

var amb = null                  # DungeonAmbience
var layer_us := {}              # CPU microseconds spent per layer since the run began (perf tool)
var fogged := 0                 # enemies skipped because their cell was never seen (tests)
var mini_dots := 0              # red dots on the minimap in the last frame (tests)
var fog_drawn := 0              # frames the fog was drawn (tests)
var _visible_props: Array = []
var _outline_rects: Array = []  # [rect, foot] of tall props covering a hero this frame (outline mode)
var outlines_drawn := 0         # hero outlines drawn over trees (tests)
var _fade := {}                 # prop key -> {a, cov, clear_t}
var _fdt := 0.0                 # real seconds of the last frame (fade timing)
var _fog_img: Image
var _fog_upload_ms := 0
var _fog_tex: ImageTexture
var _fog_for = null
var _mini_fog_img: Image
var _mini_fog_t: ImageTexture
var _mini_fog_for = null
var _amb_player: AudioStreamPlayer
var _amb_stream_theme := ""
var amb_playing := false        # the ambient loop is playing (tests)

var amb_us := 0                 # CPU microseconds in the ambience update (perf tool)

func _amb_tick(delta: float):
    var t0 := Time.get_ticks_usec()
    _amb_tick_inner(delta)
    amb_us += Time.get_ticks_usec() - t0

func _amb_tick_inner(delta: float):
    if not flow.dungeon_sim():
        _amb_sound(false)
        return
    if amb == null:
        amb = DungeonAmbience.new(self, flow.data.dungeon.ambience.fx)
    _cfg = flow.sim.cfg
    amb.setup(flow.sim, flow.theme)
    _fdt = delta if _feel_live() else 0.0
    amb.update(_fdt, flow.sim, last_events, Rect2(-cam.round(), Vector2(720, 1280)))
    _amb_sound(flow.overlay in ["", "falling", "levelup", "pause", "ambience"])

# KES-C-135 (from the KES-C-120 experiment): a dungeon run plays its theme's own stage / boss track (sfx.json music
# stage_<theme>, boss_<theme>; the plain scene when the theme has none).
func _music_theme() -> String:
    if flow == null or not flow.dungeon_sim():
        return ""
    return flow.theme

# The ambient loop of the run's theme (WAV, looped), only with the switch and the sound on.
func _amb_sound(want: bool):
    var sc: Dictionary = flow.data.dungeon.ambience.fx.get("sound", {}) if flow != null else {}
    # KES-C-135: only themes listed in sound have a loop (the dungeon; the jungle plays none)
    var key: String = flow.theme if flow != null else ""
    want = want and flow.amb_on("sound") and flow.sfx_on and sc.has(key)
    if not want:
        if _amb_player != null and _amb_player.playing:
            _amb_player.stop()
        amb_playing = false
        return
    if _amb_player == null:
        _amb_player = AudioStreamPlayer.new()
        add_child(_amb_player)
    if _amb_stream_theme != key:
        _amb_stream_theme = key
        var path := str(sc[key])
        var w: AudioStreamWAV = null
        if FileAccess.file_exists(path):
            w = AudioStreamWAV.load_from_buffer(FileAccess.get_file_as_bytes(path))
        _amb_player.stream = WavLoop.loop_whole(w)    # KES-C-117: no read past the data at the wrap
        _amb_player.volume_db = float(sc.get("db", -14.0))
        # KES-C-120: on the bus of sound.bus ("sfx": it follows the 音效 volume of 设置)
        var bus := str(buses.get(str(sc.get("bus", "music")), "Master"))
        if AudioServer.get_bus_index(bus) >= 0:
            _amb_player.bus = bus
        _amb_player.stop()
    if _amb_player.stream != null and not _amb_player.playing:
        _amb_player.play()
    amb_playing = _amb_player.stream != null

func _field_vis() -> Rect2:
    return Rect2(-cam.round(), Vector2(720, 1280))

func _ground_vis() -> Rect2:
    var f := _field_vis()
    var a := Ground.to_ground(_cfg, f.position, 0.0)
    var b := Ground.to_ground(_cfg, f.end, 0.0)
    return Rect2(a, b - a)

func _layer_amb_ground():
    if not flow.dungeon_sim() or amb == null:
        return
    amb.draw_ground(flow.sim, _field_vis(), _ground_vis(), _visible_props)

func _layer_amb_air():
    if not flow.dungeon_sim() or amb == null:
        return
    amb.draw_air(flow.sim, _field_vis())

func _layer_amb_grade():
    if not flow.dungeon_sim() or amb == null:
        return
    amb.draw_grade(flow.layout("field"))

func _layer_amb_light():
    if not flow.dungeon_sim() or amb == null:
        return
    var fog = flow.run_fog() if flow.fog_on() else null
    amb.draw_light(flow.sim, _ground_vis(), func(p): return fog == null or fog.explored(p))

func _layer_amb_vignette():
    if not flow.dungeon_sim() or amb == null:
        return
    amb.draw_vignette(flow.layout("field"))

# Soft shadows under the units too (the ambience switch); otherwise the battle's flat ellipse.
func shadow(f: Vector2, r: float, col := Color(0, 0, 0, 0.3)):
    if amb != null and flow.dungeon_sim() and flow.amb_on("shadows"):
        amb.soft_shadow(f + Vector2(4, 2), r * 1.25, r * 0.6, float(amb.fx("shadows").alpha) * 1.2)
        amb.flush()
        return
    super.shadow(f, r, col)

# ---- tree occlusion ----

func _occluder_points() -> Array:
    var s = flow.sim
    var pts: Array = [s.center]
    for h in s.heroes:
        if not h.down:
            pts.append(h.p)
    return pts

# A point hides behind the prop: further up than its foot, its body (30 px above the foot) inside
# the sprite. Entering uses the sprite inset by enter_inset; staying (sticky) the sprite grown by
# exit_grow and the foot line 20 lower, so a hero on the edge does not flip it every frame.
func covered_now(r: Rect2, foot: Vector2, pts: Array, sticky: bool) -> bool:
    var pf: Dictionary = dart().get("prop_fade", {})
    var box := r.grow(float(pf.get("exit_grow", 26)) if sticky else -float(pf.get("enter_inset", 6)))
    var line := foot.y + (20.0 if sticky else 0.0)
    for p in pts:
        if p.y < line and box.has_point(scr(p) + Vector2(0, -30)):
            return true
    return false

func _smooth_alpha(prop: Dictionary, r: Rect2, pts: Array) -> float:
    var pf: Dictionary = dart().get("prop_fade", {})
    if pf.is_empty():
        return 1.0
    var key := "%d,%d" % [int(prop.foot.x), int(prop.foot.y)]
    var st: Dictionary = _fade.get(key, {"a": 1.0, "cov": false, "clear_t": 0.0})
    var cov := covered_now(r, prop.foot, pts, bool(st.cov))
    if cov:
        st.clear_t = 0.0
    else:
        st.clear_t = float(st.clear_t) + _fdt
    st.cov = cov or (bool(st.cov) and float(st.clear_t) < float(pf.get("hold_sec", 0.35)))
    var lo := float(pf.alpha)
    var target := lo if bool(st.cov) else 1.0
    var rate := (1.0 - lo) / maxf(0.01, float(pf.get("fade_sec", 0.22)))
    st.a = move_toward(float(st.a), target, rate * _fdt)
    _fade[key] = st
    if float(st.a) < 0.999:
        props_faded += 1
    return float(st.a)

# Outline mode: the trees stay solid; every hero behind one is drawn over it as a light outline
# and a see-through fill (its sprite four times offset in the outline colour, then once tinted).
func _layer_xray():
    if not flow.dungeon_sim() or _outline_rects.is_empty():
        _outline_rects.clear()
        return
    var oc: Dictionary = dart().prop_fade.get("outline", {})
    var px := float(oc.get("px", 3))
    var line := Color(str(oc.get("color", "9be7ff")))
    var fill := Color(str(oc.get("fill", "3a6ea8")))
    var s = flow.sim
    for h in s.heroes:
        if h.down or not sprites.has(h.stats.id):
            continue
        var hidden := false
        for rr in _outline_rects:
            if covered_now(rr[0], rr[1], [h.p], false):
                hidden = true
        if not hidden:
            continue
        var d: Dictionary = sprites.draw_info(s, h, scr(h.p))
        var lc := Color(line.r * 9.0, line.g * 9.0, line.b * 9.0, float(oc.get("alpha", 0.85)))
        for o in [Vector2(px, 0), Vector2(-px, 0), Vector2(0, px), Vector2(0, -px)]:
            draw_texture_rect_region(d.texture, Rect2(d.rect.position + o, d.rect.size), d.region, lc)
        draw_texture_rect_region(d.texture, d.rect, d.region, Color(fill.r * 2.0, fill.g * 2.0, fill.b * 2.0, float(oc.get("fill_alpha", 0.45))))
        outlines_drawn += 1
    _outline_rects.clear()

# ---- fog of war ----

func _fog_texture():
    var fog = flow.run_fog()
    var fc: Dictionary = flow.data.dungeon.fog
    var colr := Color(str(fc.get("color", "05070a")))
    if _fog_for != fog or flow.fog_dirty or _fog_img == null:
        _fog_for = fog
        flow.fog_dirty = false
        _fog_img = Image.create(fog.cols, fog.rows, false, Image.FORMAT_RGBA8)
        _fog_img.fill(colr)
        for y in range(fog.rows):
            var row: int = y * fog.cols
            for x in range(fog.cols):
                if fog.seen[row + x] > 0:
                    _fog_img.set_pixel(x, y, Color(colr, 1.0 - fog.seen[row + x] / 255.0))
        _fog_tex = ImageTexture.create_from_image(_fog_img)
        flow.fog_changed.clear()
        _mini_fog_for = null
    elif not flow.fog_changed.is_empty() and Time.get_ticks_msec() - _fog_upload_ms >= int(fc.get("upload_ms", 100)):
        _fog_upload_ms = Time.get_ticks_msec()
        for c in flow.fog_changed:
            _fog_img.set_pixel(c.x, c.y, Color(colr, 1.0 - fog.seen[c.y * fog.cols + c.x] / 255.0))
            _mini_fog_mark(fog, c)
        flow.fog_changed.clear()
        _fog_tex.update(_fog_img)
    return _fog_tex

func _layer_fog():
    if not flow.dungeon_sim() or not flow.fog_on():
        return
    var fog = flow.run_fog()
    var fc: Dictionary = flow.data.dungeon.fog
    var s = flow.sim
    var tex = _fog_texture()
    var a := scr(Vector2.ZERO)
    var b := scr(Vector2(fog.cols, fog.rows) * fog.cell_size())
    draw_texture_rect(tex, Rect2(a, b - a), false)
    # explored but out of sight: dim everywhere but a soft ellipse round the rally point
    var c := scr(fog.center)
    var rx: float = fog.radius
    var ry: float = fog.radius * float(s.cfg.y_scale)
    var dim := Color(str(fc.get("color", "05070a")), float(fc.dim))
    var clear := Color(dim, 0.0)
    var soft := float(fc.soft)
    var far := 4000.0
    if amb == null:
        amb = DungeonAmbience.new(self, flow.data.dungeon.ambience.fx)
    amb.ring(c, rx * (1.0 - soft), ry * (1.0 - soft), rx, ry, clear, dim, 56)
    amb.ring(c, rx, ry, far, far, dim, dim, 56)
    amb.flush()
    fog_drawn += 1

# The minimap's floor, only on explored tiles (patched as the fog opens).
func _mini_fog_tex(m: Dictionary) -> ImageTexture:
    var fog = flow.run_fog()
    _fog_texture()
    if _mini_fog_for != fog or _mini_fog_img == null:
        _mini_fog_for = fog
        var base := _minimap_tex(m).get_image()
        _mini_fog_img = Image.create(m.cols, m.rows, false, Image.FORMAT_RGBA8)
        _mini_fog_img.fill(Color(0, 0, 0, 0))
        for y in range(m.rows):
            for x in range(m.cols):
                if fog.tile_explored(Vector2i(x, y)):
                    _mini_fog_img.set_pixel(x, y, base.get_pixel(x, y))
        _mini_fog_t = ImageTexture.create_from_image(_mini_fog_img)
        _mini_base = base
    elif _mini_dirty:
        _mini_fog_t.update(_mini_fog_img)
    _mini_dirty = false
    return _mini_fog_t

var _mini_base: Image
var _mini_dirty := false

func _mini_fog_mark(fog, c: Vector2i):
    if _mini_fog_img == null or _mini_base == null:
        return
    var t := Vector2i(c.x / fog.sub, c.y / fog.sub)
    if fog.tile_explored(t) and _mini_fog_img.get_pixel(t.x, t.y).a == 0.0 and _mini_base.get_pixel(t.x, t.y).a > 0.0:
        _mini_fog_img.set_pixel(t.x, t.y, _mini_base.get_pixel(t.x, t.y))
        _mini_dirty = true

# ---- the ambience switches panel (overlay "ambience") and the pause panel's button ----

func _layer_overlay():
    if flow.overlay == "ambience":
        _dim()
        _ambience_panel()
        return
    super._layer_overlay()
    if flow.overlay == "pause" and flow.dungeon_sim():
        button(flow.pause_ambience_rect(), str(flow.data.dungeon.ambience.text.pause_button), 30, "normal")

func _ambience_panel():
    var l: Dictionary = flow.ambience_layout()
    var t: Dictionary = flow.data.dungeon.ambience.text
    panel(l.panel)
    center_label(Rect2(l.panel.position + Vector2(0, 20), Vector2(l.panel.size.x, 60)), str(t.title), 38, Color("ffc865"))
    for hd in l.heads:
        dstr(Vector2(hd[1].position.x + 4, hd[1].position.y + 24), hd[0], HORIZONTAL_ALIGNMENT_LEFT, hd[1].size.x, 22, Color("8aa2b8"))
    for id in l.items:
        var on: bool = flow.amb_on(id) if flow.amb_mode(id) in ["true", "false"] else true
        button(l.items[id], flow.amb_label(id), 22, "primary" if on else "normal")
    button(l.all_on, str(t.all_on), 26, "normal")
    button(l.all_off, str(t.all_off), 26, "normal")
    button(l.close, str(t.close), 26, "secondary")

# ---- KES-C-132 props, shrines and loot on the ground (src/battle/dungeon_loot.gd) ----
var lprops_drawn := 0           # interactable props drawn in the last frame (tests)
var drops_drawn := 0            # drops on the ground drawn in the last frame (tests)
var shrines_drawn := 0          # shrines drawn in the last frame (tests)
const LOOT_GOLD := Color("ffd166")
const LOOT_HERB := Color("7be37b")

func _loot_extras(list: Array):
    lprops_drawn = 0
    drops_drawn = 0
    shrines_drawn = 0
    var s = flow.sim
    if not bool(s.get("props_on")):
        return
    for p in s.props:
        if _loot_seen(p.p):
            list.append([p.p.y, "lprop", p])
    for sh in s.shrines:
        if _loot_seen(sh.p):
            list.append([sh.p.y, "shrine", sh])
    for g in s.ground:
        if _loot_seen(g.p):
            list.append([g.p.y + 1.0, "drop", g])

# On screen and not under fog never explored (as on_view, without counting it as an enemy drawn).
func _loot_seen(p: Vector2) -> bool:
    var q := scr(p) + cam.round()
    if not (q.x > -80 and q.x < 800 and q.y > 120 and q.y < 1400):
        return false
    return not (flow.fog_on() and not flow.run_fog().explored(p))

# A soft glow ellipse round c (screen), rings fading out.
func _glow(c: Vector2, rx: float, ry: float, col: Color, a: float):
    for i in range(4):
        var k := 1.0 - i * 0.22
        var pts := PackedVector2Array()
        for j in range(20):
            var t := TAU * j / 20.0
            pts.append(c + Vector2(cos(t) * rx * k, sin(t) * ry * k))
        draw_colored_polygon(pts, Color(col, a * (0.25 + 0.2 * i)))

func _loot_sprite(id: String, foot: Vector2, mod := Color.WHITE, dx := 0.0) -> Rect2:
    var tex := _art_texture(id)
    if tex == null:
        return Rect2()
    var k := float(dart().scale)
    var size := Vector2(tex.get_width(), tex.get_height()) * k
    var r := Rect2((foot - Vector2(size.x * 0.5 - dx, size.y)).round(), size)
    draw_texture_rect(tex, r, false, mod)
    return r

func _draw_lprop(p: Dictionary):
    var s = flow.sim
    var now := int(s.tick_count)
    var foot := scr(p.p) + Vector2(0, 16)
    var dx := 0.0
    if int(p.get("hit_tick", -100)) > now - 10 and not p.open:
        dx = sin(float(now - int(p.hit_tick)) * 2.2) * 5.0          # it shakes when hit
    var id := "prop_%s%s" % [p.kind, "_open" if p.open else ""]
    if not p.open:
        # Closed: a faint warm glow under it says it can be opened (the locked chest's is gold).
        var pulse := 0.5 + 0.5 * sin(float(now) / 20.0 + float(p.id))
        _glow(foot + Vector2(0, -4), 46.0, 18.0, Color("ffe9a8") if not p.locked else LOOT_GOLD, 0.10 + 0.08 * pulse)
    var r := _loot_sprite(id, foot, Color(1, 1, 1, 0.8) if p.open else Color.WHITE, dx)
    if r.size == Vector2.ZERO:
        var col := Color("6b8f3a") if p.kind == "leaves" else (Color("c8962e") if p.kind == "chest" else Color("8c6a4a"))
        draw_rect(Rect2(foot - Vector2(26, 34), Vector2(52, 34)), col if not p.open else col.darkened(0.5))
        r = Rect2(foot - Vector2(26, 34), Vector2(52, 34))
    if not p.open and p.locked:
        icon("icon_lock", Vector2(r.get_center().x, r.position.y - 14), Color.WHITE, 2)
    elif not p.open and int(p.hits) > 0 and (now / 12 + int(p.id)) % 9 == 0:
        draw_circle(Vector2(r.end.x - 6, r.position.y + 6), 3.0, Color("fff7c8"))   # a twinkle now and then
    lprops_drawn += 1

func _draw_shrine(sh: Dictionary):
    var s = flow.sim
    var kd: Dictionary = s.pcfg.shrines.kinds[sh.kind]
    var col := Color(str(kd.get("color", "ffffff")))
    var foot := scr(sh.p) + Vector2(0, 18)
    var now := int(s.tick_count)
    if not sh.used:
        var pulse := 0.5 + 0.5 * sin(float(now) / 15.0)
        _glow(foot + Vector2(0, -6), 70.0, 28.0, col, 0.16 + 0.1 * pulse)
    var r := _loot_sprite("shrine", foot, Color.WHITE if not sh.used else Color(0.55, 0.55, 0.6))
    if r.size == Vector2.ZERO:
        r = Rect2(foot - Vector2(22, 90), Vector2(44, 90))
        draw_rect(r, Color("8a8a9a") if not sh.used else Color("4a4a55"))
    if not sh.used:
        # The crystal shines in the kind's colour; the kind's name floats over it.
        _glow(Vector2(r.get_center().x, r.position.y + r.size.y * 0.18), 22.0, 22.0, col, 0.35)
        var t := str(kd.name)
        dstr(Vector2(r.position.x - 40, r.position.y - 10), t, HORIZONTAL_ALIGNMENT_CENTER, r.size.x + 80, 24, col)
    shrines_drawn += 1

func _draw_drop(g: Dictionary):
    var s = flow.sim
    var now := int(s.tick_count)
    var delay: int = s.ticks(float(s.pcfg.pickup.delay_sec))
    var born := int(g.ready) - delay
    var k := clampf(float(now - born) / maxf(1.0, float(delay)), 0.0, 1.0)
    var at: Vector2 = scr((g.from as Vector2).lerp(g.p, k)) - Vector2(0, sin(k * PI) * 46.0)   # it pops out in an arc
    var bob := sin(float(now) / 12.0 + float(g.id)) * 3.0 if k >= 1.0 else 0.0
    var col := LOOT_GOLD
    match str(g.kind):
        "herb":
            col = LOOT_HERB
        "gear":
            col = kit_color(int(g.item.q))
    var pulse := 0.5 + 0.5 * sin(float(now) / 10.0 + float(g.id))
    _glow(at + Vector2(0, 6), 30.0, 12.0, col, 0.25 + 0.15 * pulse)
    if str(g.kind) == "gear" and int(g.item.q) >= 2:
        # Yellow and up: a beam of light, so a good drop is seen from afar.
        draw_rect(Rect2(at + Vector2(-5, -150), Vector2(10, 150)), Color(col, 0.22 + 0.1 * pulse))
        draw_rect(Rect2(at + Vector2(-2, -150), Vector2(4, 150)), Color(col.lightened(0.4), 0.35))
    var c := at + Vector2(0, -14 + bob)
    match str(g.kind):
        "gold":
            icon("icon_gold", c, Color.WHITE, 2)
        "herb":
            if _loot_sprite("herb", c + Vector2(0, 22), Color.WHITE).size == Vector2.ZERO:
                draw_circle(c, 10.0, LOOT_HERB)
        "gear":
            draw_rect(Rect2(c - Vector2(22, 22), Vector2(44, 44)), Color("1c3652"))
            draw_rect(Rect2(c - Vector2(22, 22), Vector2(44, 44)), col, false, 3.0)
            icon(str(flow.ui.get("kit_slot_icons", {}).get(str(g.item.slot), "icon_chest")), c, Color.WHITE, 1)
    drops_drawn += 1

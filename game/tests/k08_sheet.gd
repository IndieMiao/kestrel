extends SceneTree
# K08a evidence tool (not in check.py): composites hero sprites on the CPU, without a renderer
# or display, so machines with no Xvfb can still look at placement. Not a screenshot: enemies
# are plain discs, the ground is flat, there is no HUD; heroes use exactly the texture region
# and rect HeroSprites hands the battle view. A magenta dot marks each sim foot point.
#   godot --headless --path game --script res://tests/k08_sheet.gd -- <out dir>
# Writes battle.png (1-1 with the scripted finger at four moments: whole field at half size on
# top, full-size crop around the squad below) and turn.png
# (bruno reversing east to west, one cell per tick, plus every hero's eight idle rows).
const HeroSprites = preload("res://src/ui/hero_sprites.gd")
const BattleSim = preload("res://src/battle/battle_sim.gd")
const Ground = preload("res://src/battle/ground.gd")
const LevelUp = preload("res://tests/lib/levelup.gd")
const Finger = preload("res://tests/lib/scripted_finger.gd")
const SHOTS := [150, 420, 700, 1000]

var images := {}   # CanvasTexture -> Image

func _initialize():
    var args := OS.get_cmdline_user_args()
    if args.size() != 1:
        printerr("usage: -- <out dir>")
        quit(1)
        return
    DirAccess.make_dir_recursive_absolute(args[0])
    battle(args[0].path_join("battle.png"))
    turn(args[0].path_join("turn.png"))
    quit(0)

func img_of(tex: CanvasTexture) -> Image:
    if not images.has(tex):
        var im: Image = tex.diffuse_texture.get_image()
        im.convert(Image.FORMAT_RGBA8)
        images[tex] = im
    return images[tex]

func disc(im: Image, c: Vector2, r: float, col: Color, sy := 1.0):
    for y in range(int(c.y - r * sy) - 1, int(c.y + r * sy) + 2):
        for x in range(int(c.x - r) - 1, int(c.x + r) + 2):
            if x < 0 or y < 0 or x >= im.get_width() or y >= im.get_height():
                continue
            if Vector2((x - c.x) / r, (y - c.y) / (r * sy)).length_squared() <= 1.0:
                im.set_pixel(x, y, im.get_pixel(x, y).blend(col))

func ring(im: Image, c: Vector2, r: float, sy: float, col: Color):
    for k in range(720):
        var p := c + Vector2(cos(k * TAU / 720), sin(k * TAU / 720) * sy) * r
        for d in [Vector2.ZERO, Vector2(1, 0), Vector2(0, 1)]:
            var q: Vector2 = p + d
            if q.x >= 0 and q.y >= 0 and q.x < im.get_width() and q.y < im.get_height():
                im.set_pixelv(Vector2i(q), col)

func hero(im: Image, sp, sim, h: Dictionary, foot: Vector2, offset := Vector2.ZERO):
    var d: Dictionary = sp.draw_info(sim, h, foot)
    im.blend_rect(img_of(d.texture), Rect2i(d.region), Vector2i(d.rect.position + offset))
    disc(im, foot + offset, 2.0, Color.MAGENTA)
    return d

func frame(sim, sp) -> Image:
    var im := Image.create(720, 1280, false, Image.FORMAT_RGBA8)
    im.fill(Color("3e7b3a"))
    var cfg: Dictionary = sim.cfg
    ring(im, Ground.to_screen(cfg, sim.center), float(cfg.radius), float(cfg.y_scale), Color("62feda"))
    var units: Array = []
    for b in sim.barrels:
        if not b.done:
            units.append([b.p.y, "barrel", b])
    for m in sim.mobs:
        units.append([m.p.y, "mob", m])
    for h in sim.heroes:
        units.append([h.p.y, "hero", h])
    units.sort_custom(func(a, b): return a[0] < b[0])
    for u in units:
        var f := Ground.to_screen(cfg, u[2].p)
        match u[1]:
            "barrel":
                disc(im, f + Vector2(0, -18), 15, Color("8b5a2b"))
            "mob":
                var col: Color = {"guard": Color("6b4a3b"), "runner": Color("e69e2e"), "archer": Color("9450c8")}.get(u[2].unit, Color("9ec43a"))
                disc(im, f, 18, Color(0, 0, 0, 0.3), 0.5)
                disc(im, f + Vector2(0, -20), 16, col)
            "hero":
                disc(im, f, 20, Color(0, 0, 0, 0.3), 0.5)
                hero(im, sp, sim, u[2], f)
    return im

func battle(path: String):
    var sp = HeroSprites.new()
    var sim = BattleSim.new()
    sp.observe(sim, [])
    var sheet := Image.create(1440, 1280, false, Image.FORMAT_RGBA8)
    sheet.fill(Color("1e2a36"))
    var k := 0
    while sim.outcome == "" and k < SHOTS.size():
        LevelUp.sim(sim)   # KES-C-32 level-ups on the field stage
        Finger.active(sim)
        sim.step()
        sp.observe(sim, sim.drain_events())
        if sim.tick_count == SHOTS[k]:
            var full := frame(sim, sp)
            var im := full.duplicate()
            im.resize(360, 640, Image.INTERPOLATE_NEAREST)
            sheet.blit_rect(im, Rect2i(0, 0, 360, 640), Vector2i((k % 4) * 360, 0))
            var corner := Vector2i(Ground.to_screen(sim.cfg, sim.center)) - Vector2i(180, 320)
            corner = corner.clamp(Vector2i.ZERO, Vector2i(720 - 360, 1280 - 640))
            var crop := full.get_region(Rect2i(corner, Vector2i(360, 640)))
            sheet.blit_rect(crop, Rect2i(0, 0, 360, 640), Vector2i((k % 4) * 360, 640))
            var line := ""
            for h in sim.heroes:
                var d: Dictionary = sp.draw_info(sim, h, Ground.to_screen(sim.cfg, h.p))
                line += " %s=%s.%s#%d" % [h.stats.id, d.anim, d.dir, d.frame + 1]
            print("K08_SHEET tick=", sim.tick_count, line)
            k += 1
    sheet.save_png(path)
    print("K08_SHEET wrote ", path)

func turn(path: String):
    var sp = HeroSprites.new()
    var sheet := Image.create(1500, 560, false, Image.FORMAT_RGBA8)
    sheet.fill(Color("3e7b3a"))
    var s = load("res://tests/k08_sprites.gd").FakeSim.new()
    s.cfg = JSON.parse_string(FileAccess.get_file_as_string("res://data/follow.json"))
    var h := {"stats": {"id": "bruno", "windup": 0.1}, "p": Vector2(360, 900), "target": -1, "returning": false}
    s.heroes.append(h)
    sp.observe(s, [])
    for i in range(16):
        h.p += Vector2(6, 0)
        s.tick_count += 1
        sp.observe(s, [])
    var cells: Array = []
    for i in range(10):
        h.p += Vector2(-6, 0)
        s.tick_count += 1
        sp.observe(s, [])
        var d: Dictionary = hero(sheet, sp, s, h, Vector2(75 + i * 140, 110))
        cells.append(d.dir)
    print("K08_SHEET turn ", "->".join(cells))
    var row := 1
    for id in ["bruno", "penny", "nick", "astra"]:
        var at = sp.atlas(id)
        var im: Image = img_of(sp.sets[id].tex.idle)
        for i in range(8):
            var foot := Vector2(75 + i * 140, 110 + row * 105)
            sheet.blend_rect(im, at.frame_rect("idle", at.directions()[i], 0), Vector2i((foot - at.pivot()).round()))
            disc(sheet, foot, 2.0, Color.MAGENTA)
        row += 1
    sheet.save_png(path)
    print("K08_SHEET wrote ", path)

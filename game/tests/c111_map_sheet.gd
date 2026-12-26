extends SceneTree
# KES-C-111 evidence tool: whole-map pictures of the dungeon, one PNG per seed and stage kind (the
# no-boss maps in the jungle theme, the boss maps in the dungeon theme, as the stages start),
# drawn on the CPU (headless, no display) with the game's own ground bake (src/ui/dungeon_ground.gd)
# at 1 art pixel per art pixel (a tile is 20 x 14; the game shows it 3x), standing props stamped
# in. Marks: the start room's frame mint, the boss arena's orange, each enemy a dot in its unit's
# colour, the boss a big orange square, and a white frame one battle screen big (720 x 1065 px of
# field = 240 x 355 art px) at the start and at the biggest room for scale. Prints one line of
# facts per map (room sizes in tiles and in screens).
#   godot --headless --path game --script res://tests/c111_map_sheet.gd -- <out dir> <seed> [<seed> ...]
const DungeonGen = preload("res://src/battle/dungeon_gen.gd")
const DungeonGround = preload("res://src/ui/dungeon_ground.gd")
const Content = preload("res://src/battle/battle_content.gd")
const UNIT_COLORS := {"goblin": Color("5fd35f"), "guard": Color("4f8cff"), "archer": Color("d65fd6"), "runner": Color("ffd166")}

func _initialize():
    var args := OS.get_cmdline_user_args()
    var out: String = args[0] if args.size() > 0 else OS.get_user_data_dir()
    DirAccess.make_dir_recursive_absolute(out)
    var seeds: Array = []
    for k in range(1, args.size()):
        seeds.append(int(args[k]))
    if seeds.is_empty():
        seeds = [1, 2, 3]
    var d := Content.read("dungeon")
    var follow := Content.read("follow")
    var ys := float(follow.y_scale)
    var cw := int(d.art.cell_px[0])
    var ch := int(d.art.cell_px[1])
    var t: float = d.map.tile
    var screen := Vector2(720.0, 1065.0 / ys)              # ground units of one battle screen
    var screen_px := Vector2i(roundi(screen.x / t * cw), roundi(screen.y / t * ch))
    for boss in [false, true]:
        for seed in seeds:
            var m := DungeonGen.generate(d, seed, boss)
            var theme: String = "dungeon" if boss else "jungle"     # as the stages start
            var img := DungeonGround.bake(d, m, theme)
            DungeonGround.stamp_props(d, m, img, theme)
            var to := func(p: Vector2) -> Vector2i: return Vector2i(roundi(p.x / t * cw), roundi(p.y / t * ch))
            var frame := func(r: Rect2i, c: Color, w: int):
                for k in range(w):
                    var rr := r.grow(-k)
                    img.fill_rect(Rect2i(rr.position, Vector2i(rr.size.x, 1)), c)
                    img.fill_rect(Rect2i(Vector2i(rr.position.x, rr.end.y - 1), Vector2i(rr.size.x, 1)), c)
                    img.fill_rect(Rect2i(rr.position, Vector2i(1, rr.size.y)), c)
                    img.fill_rect(Rect2i(Vector2i(rr.end.x - 1, rr.position.y), Vector2i(1, rr.size.y)), c)
            var cell_rect := func(r: Rect2i) -> Rect2i: return Rect2i(r.position * Vector2i(cw, ch), r.size * Vector2i(cw, ch))
            frame.call(cell_rect.call(m.rooms[m.start]), Color("5ee0d0"), 3)
            if boss:
                frame.call(cell_rect.call(m.rooms[m.boss_room]), Color("ff9f1c"), 3)
                var b: Vector2i = to.call(DungeonGen.room_centre(m, m.boss_room))
                img.fill_rect(Rect2i(b - Vector2i(8, 8), Vector2i(16, 16)), Color("ff9f1c"))
            var mobs := 0
            for p in m.packs:
                for u in p.units:
                    var q: Vector2i = to.call(u[1])
                    img.fill_rect(Rect2i(q - Vector2i(3, 3), Vector2i(6, 6)), Color.BLACK)
                    img.fill_rect(Rect2i(q - Vector2i(2, 2), Vector2i(4, 4)), UNIT_COLORS.get(u[0], Color.RED))
                    mobs += 1
            var s: Vector2i = to.call(DungeonGen.room_centre(m, m.start))
            frame.call(Rect2i(s - screen_px / 2, screen_px), Color.WHITE, 2)
            # Sizes: normal rooms in tiles and in screens (width / one screen's width, height /
            # one screen's height, floor area / one screen's area).
            var sw := screen.x / t
            var sh := screen.y / t
            var parts: Array = []
            var big := 0
            for i in range(m.rooms.size()):
                var r: Rect2i = m.rooms[i]
                if r.get_area() > m.rooms[big].get_area() and i != m.boss_room:
                    big = i
                var fl := 0
                for y in range(r.position.y, r.end.y):
                    for x in range(r.position.x, r.end.x):
                        if m.grid[y * m.cols + x] != DungeonGen.WALL:
                            fl += 1
                parts.append("%s%dx%d(%.2fW %.2fH %.2fA)" % ["B:" if i == m.boss_room else "", r.size.x, r.size.y, r.size.x / sw, r.size.y / sh, fl / (sw * sh)])
            var bc: Vector2i = cell_rect.call(m.rooms[big]).get_center()
            frame.call(Rect2i(bc - screen_px / 2, screen_px), Color(1, 1, 1, 0.8), 2)
            var kinds := {}
            for o in m.obstacles:
                kinds[o.kind] = int(kinds.get(o.kind, 0)) + 1
            var name := "c111_map_%s_%s_seed%d.png" % ["boss" if boss else "noboss", theme, seed]
            img.save_png(out.path_join(name))
            print("C111_MAP %s seed=%d tiles=%dx%d px=%dx%d rooms=%d corridors=%d doors=%d packs=%d mobs=%d obstacles=%d %s tries=%d four_ways=%s connected=%s rooms: %s" % [
                "boss" if boss else "noboss", seed, m.cols, m.rows, img.get_width(), img.get_height(), m.rooms.size(), m.edges.size(),
                m.doors.size(), m.packs.size(), mobs, m.obstacles.size(), kinds, m.tries, m.four_ways, m.connected, " ".join(parts)])
    quit()

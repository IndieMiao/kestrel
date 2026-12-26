extends SceneTree
# KES-C-107 evidence tool: whole-map pictures of the dungeon generator, one PNG per seed, drawn on
# the CPU (headless, no display). 8 px per tile: floor grey, walls dark, the start room's frame
# mint, the boss room's orange, each enemy a dot in its unit's colour, the boss a big orange
# square; the white frame at the start is one battle screen (720 x 1065 px of field) for scale.
# Prints one line of facts per seed.
#   godot --headless --path game --script res://tests/c107_map_sheet.gd -- <out dir> <seed> [<seed> ...]
const DungeonGen = preload("res://src/battle/dungeon_gen.gd")
const Content = preload("res://src/battle/battle_content.gd")
const PX := 8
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
    for seed in seeds:
        var m := DungeonGen.generate(d, seed)
        var img := Image.create(m.cols * PX, m.rows * PX, false, Image.FORMAT_RGBA8)
        img.fill(Color("140c1c"))
        for y in range(m.rows):
            for x in range(m.cols):
                if m.grid[y * m.cols + x] == DungeonGen.FLOOR:
                    img.fill_rect(Rect2i(x * PX, y * PX, PX, PX), Color("8a7f99") if (x + y) % 2 == 0 else Color("7f748e"))
        _frame(img, Rect2i(m.rooms[m.start].position * PX, m.rooms[m.start].size * PX), Color("62feda"), 3)
        _frame(img, Rect2i(m.rooms[m.boss_room].position * PX, m.rooms[m.boss_room].size * PX), Color("ff9f1c"), 3)
        var n := 0
        for p in m.packs:
            for u in p.units:
                var q := Vector2i(Vector2(u[1]) / float(m.tile) * PX)
                img.fill_rect(Rect2i(q - Vector2i(3, 3), Vector2i(7, 7)), Color("140c1c"))
                img.fill_rect(Rect2i(q - Vector2i(2, 2), Vector2i(5, 5)), UNIT_COLORS.get(str(u[0]), Color.RED))
                n += 1
        var b := Vector2i(DungeonGen.room_centre(m, m.boss_room) / float(m.tile) * PX)
        img.fill_rect(Rect2i(b - Vector2i(7, 7), Vector2i(15, 15)), Color("ff9f1c"))
        # One screen of field round the start (720 ground wide, 1065 px / y_scale ground tall).
        var s: Vector2 = DungeonGen.room_centre(m, m.start)
        var sz: Vector2 = Vector2(720.0, 1065.0 / ys) / float(m.tile) * PX
        _frame(img, Rect2i(Vector2i(s / float(m.tile) * PX - sz * 0.5), Vector2i(sz)), Color(1, 1, 1, 0.9), 2)
        var path := out.path_join("c107_map_seed%d.png" % seed)
        img.save_png(path)
        var floor := 0
        for v in m.grid:
            floor += v
        print("C107_MAP seed=%d rooms=%d corridors=%d (tree %d) floor_tiles=%d packs=%d enemies=%d (+boss room: %d escorts + boss) four_ways=%s tries=%d size=%dx%d tiles (%dx%d ground) png=%s" % [
            seed, m.rooms.size(), m.edges.size(), m.tree_edges, floor, m.packs.size(), n,
            _escorts(d), m.four_ways, m.tries, m.cols, m.rows, m.cols * m.tile, m.rows * m.tile, path])
    quit()

func _escorts(d: Dictionary) -> int:
    var n := 0
    for k in d.boss.escort:
        n += int(d.boss.escort[k])
    return n

func _frame(img: Image, r: Rect2i, c: Color, w: int):
    img.fill_rect(Rect2i(r.position, Vector2i(r.size.x, w)), c)
    img.fill_rect(Rect2i(r.position + Vector2i(0, r.size.y - w), Vector2i(r.size.x, w)), c)
    img.fill_rect(Rect2i(r.position, Vector2i(w, r.size.y)), c)
    img.fill_rect(Rect2i(r.position + Vector2i(r.size.x - w, 0), Vector2i(w, r.size.y)), c)

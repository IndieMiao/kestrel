extends SceneTree
# KES-C-116 evidence tool (not in check.py): the chapter's five dungeon stages.
#   maps     one whole-map picture per stage (seed 1, its own art, drawn on the CPU with the game's
#            ground bake at 1 art pixel per art pixel, standing props stamped in), marks as
#            tests/c111_map_sheet.gd: the start room mint, the arena orange, each enemy a dot in its
#            unit's colour, the boss an orange square, the rivet tiles cyan. Headless is enough.
#   battle   (needs a display) each stage through scenes/battle.tscn (the game, not the lab) with
#            the team a player has on reaching it (tests/lib/hero_path.gd), the autopilot until a
#            fight is on (the boss stages: in the arena with the ogre awake), one screenshot; also
#            the home screen, the map, 1-1's drag guide at the start and the 1-1 result.
# Not a physical screen: Xvfb + Mesa llvmpipe.
#   godot --headless --path game --script res://tests/c116_shots.gd -- <out dir> maps
#   xvfb-run -a -s "-screen 0 720x1280x24" godot --path game --resolution 720x1280 \
#     --script res://tests/c116_shots.gd -- <out dir> battle
const DungeonSim = preload("res://src/battle/dungeon_sim.gd")
const DungeonGen = preload("res://src/battle/dungeon_gen.gd")
const DungeonGround = preload("res://src/ui/dungeon_ground.gd")
const Content = preload("res://src/battle/battle_content.gd")
const Unlocks = preload("res://src/meta/unlocks.gd")
const Profile = preload("res://src/meta/profile.gd")
const Pilot = preload("res://tests/lib/dungeon_pilot.gd")
const HeroPath = preload("res://tests/lib/hero_path.gd")
const Play = preload("res://tests/lib/c39_play.gd")
const PINE := ["pine_01", "pine_02", "pine_03", "pine_04", "pine_05"]
const UNIT_COLORS := {"goblin": Color("5fd35f"), "guard": Color("4f8cff"), "archer": Color("d65fd6"), "runner": Color("ffd166")}
const HZ := 60
var out := ""
var view
var f
var failures := 0

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    Unlocks.all_open = true
    run.call_deferred()

func run():
    var args := OS.get_cmdline_user_args()
    out = args[0] if args.size() > 0 else OS.get_user_data_dir()
    var what: String = args[1] if args.size() > 1 else "maps"
    DirAccess.make_dir_recursive_absolute(out)
    if what == "maps":
        maps()
    else:
        await battle()
    print("C116_SHOTS failures=", failures)
    quit(1 if failures else 0)

func maps():
    var c := Content.load_all()
    var d: Dictionary = c.dungeon
    var cw := int(d.art.cell_px[0])
    var ch := int(d.art.cell_px[1])
    for id in PINE:
        var s := DungeonSim.new(c, id, {"dungeon_seed": 1, "team": Play.stage_team(id), "seed": 1})
        s.step()
        var m: Dictionary = s.map
        var t: float = m.tile
        var theme := str(s.dstage.theme)
        var img := DungeonGround.bake(d, m, theme)
        DungeonGround.stamp_props(d, m, img, theme)
        var to := func(p: Vector2) -> Vector2i: return Vector2i(roundi(p.x / t * cw), roundi(p.y / t * ch))
        var frame := func(r: Rect2i, col: Color, w: int):
            var rr := Rect2i(r.position * Vector2i(cw, ch), r.size * Vector2i(cw, ch))
            for k in range(w):
                var q := rr.grow(-k)
                img.fill_rect(Rect2i(q.position, Vector2i(q.size.x, 1)), col)
                img.fill_rect(Rect2i(Vector2i(q.position.x, q.end.y - 1), Vector2i(q.size.x, 1)), col)
                img.fill_rect(Rect2i(q.position, Vector2i(1, q.size.y)), col)
                img.fill_rect(Rect2i(Vector2i(q.end.x - 1, q.position.y), Vector2i(1, q.size.y)), col)
        frame.call(m.rooms[m.start], Color("5ee0d0"), 3)
        if int(m.boss_room) >= 0:
            frame.call(m.rooms[m.boss_room], Color("ff9f1c"), 3)
            for rt in m.rivets:
                var q: Vector2i = to.call(DungeonGen.centre_of(m, rt))
                img.fill_rect(Rect2i(q - Vector2i(6, 6), Vector2i(12, 12)), Color("7fd8ff"))
        var kinds := {}
        for x in s.mobs:
            var q: Vector2i = to.call(x.p)
            if x.id == s.boss_id:
                img.fill_rect(Rect2i(q - Vector2i(9, 9), Vector2i(18, 18)), Color("ff9f1c"))
                continue
            img.fill_rect(Rect2i(q - Vector2i(3, 3), Vector2i(6, 6)), Color.BLACK)
            img.fill_rect(Rect2i(q - Vector2i(2, 2), Vector2i(4, 4)), UNIT_COLORS.get(str(x.unit), Color.RED))
            kinds[str(x.unit)] = int(kinds.get(str(x.unit), 0)) + 1
        var path := out.path_join("c116-map-%s.png" % id)
        img.save_png(path)
        print("C116_MAP %s %s theme=%s tiles=%dx%d rooms=%d enemies=%d %s boss=%s png=%dx%d" % [id, s.stage.name, theme, m.cols, m.rows,
            m.rooms.size(), s.total_mobs - (1 if s.boss_id >= 0 else 0), var_to_str(kinds).replace("\n", ""), s.boss_id >= 0, img.get_width(), img.get_height()])

func shot(name: String):
    view.queue_redraw()
    await process_frame
    await process_frame
    var img: Image = root.get_texture().get_image()
    img.save_png(out.path_join(name + ".png"))
    print("C116_SHOTS ", name, " overlay=", f.overlay, " stage=", f.stage_id, " theme=", f.theme, " left=", f.sim.mobs_left() if f.dungeon_sim() else -1)

func team_for(id: String):
    var lv: Dictionary = HeroPath.levels(f.data)[id]
    for h in lv:
        f.profile.heroes.owned[h] = HeroPath.spend(f.data, str(h), int(lv[h])).heroes.owned[h]
    var team: Dictionary = Play.stage_team(id, f.data)
    f.profile.team_slots = 1 + team.aids.filter(func(x): return x != null).size()
    f._roster_from_profile()
    f.roster.set_team(team)
    f.profile = Profile.with_team(f.profile, f.roster.team)

func battle():
    view = load("res://scenes/battle.tscn").instantiate()
    view.save_dir = ""
    view.settings_path = "user://c116_shots_settings.cfg"
    DirAccess.remove_absolute(view.settings_path)
    view.manual = true
    root.add_child(view)
    f = view.flow
    await shot("c116-home")
    f.open_map()
    await shot("c116-map-page")
    for id in PINE:
        team_for(id)
        f.next_seed = 1
        f.new_run(id)
        f.sim.opts["seed"] = 1
        f.sim.reset()
        var s = f.sim
        if id == "pine_01":
            for k in range(30):
                view.tick(1.0 / HZ)
            check(not f.guide_model().is_empty(), "1-1 before its first clear: the drag guide")
            await shot("c116-guide-pine_01")
        var n := 0
        var fight := 0
        while s.outcome == "" and n < 60 * 400:
            Pilot.steer(s, Pilot.goal_boss(f))
            view.tick(1.0 / HZ)
            Pilot.pick(f)
            n += 1
            if n % 2 == 0:
                await process_frame
            var on: bool = s.boss_fight() if s.boss_id >= 0 else s.mobs.any(func(m): return str(m.get("ai", "")) == "chase" and m.p.distance_to(s.center) < 400.0)
            fight = fight + 1 if on else 0
            if fight >= (HZ * 6 if s.boss_id >= 0 else HZ * 2):
                break
        check(s.outcome == "" and fight > 0, "%s: a fight on screen" % id)
        await shot("c116-battle-%s" % id)
        if id == "pine_01":
            while s.outcome == "" and n < 60 * 400:
                Pilot.steer(s, Pilot.goal_boss(f))
                view.tick(1.0 / HZ)
                Pilot.pick(f)
                n += 1
            view.tick(1.0 / HZ)
            await shot("c116-result-pine_01")
    DirAccess.remove_absolute(view.settings_path)

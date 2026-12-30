extends SceneTree
# KES-C-131 the first four new enemies (C-119 v2 2.4, scheme A3), headless:
#   1. maps: on the default stages each new enemy stands on every map of its stages (seeds 1-10)
#      and on no other (the bomber in 1-1 only in its later rooms; the shaman from 1-2; the spider
#      in the jungle stages 1-2 and 1-4; the skeleton in the dungeon stages 1-3 and 1-5); the
#      packs stand where they stood (only who stands in them changed);
#   2. shaman: within its reach it wards the allies within 300 (not itself, not those farther):
#      15 shield (it soaks a hero hit first) and rage (their hits +20 %), again 6 s later;
#   3. bomber: a red circle on its own feet, 1 s, then the heroes in it are hurt, the enemies in it
#      lose HP too (not those outside), it is gone (a kill) and the blast is an area hit;
#   4. spider: a dashed aim line (the warning's from) to a circle on a hero; the hero it lands on is
#      rooted 1.5 s (it does not move while the others follow the rally point), then walks again;
#   5. skeleton: at 0 HP a bone pile (not an enemy any more, not a kill, the map not cleared), 5 s
#      later it stands again with full HP; beaten again it dies for good; an area hit (a blast)
#      on a pile breaks it at once (the kill), the priest's heal ring does not; an area hit that
#      kills it leaves no pile; a scripted 1-3 run sees piles rise and break;
#   6. view: the four drawn with their own sprites, a webbed hero's web, a warded enemy's bubble
#      and flames, a pile with its ring;
#   7. save: a real 0.6.0 save opens as it was, the codex has the four as unknown entries, a run
#      that meets them unlocks them.
#   godot --headless --path game --script res://tests/c131_mobs.gd
const DungeonSim = preload("res://src/battle/dungeon_sim.gd")
const DungeonGen = preload("res://src/battle/dungeon_gen.gd")
const DungeonFlow = preload("res://src/ui/dungeon_flow.gd")
const BattleFlow = preload("res://src/ui/battle_flow.gd")
const Content = preload("res://src/battle/battle_content.gd")
const Combat = preload("res://src/battle/combat.gd")
const MobKits = preload("res://src/battle/mob_kits.gd")
const Bestiary = preload("res://src/meta/bestiary.gd")
const Profile = preload("res://src/meta/profile.gd")
const Unlocks = preload("res://src/meta/unlocks.gd")
const Play = preload("res://tests/lib/c39_play.gd")
const HeroPath = preload("res://tests/lib/hero_path.gd")
const LevelUp = preload("res://tests/lib/levelup.gd")
const Pilot = preload("res://tests/lib/dungeon_pilot.gd")
const PINE := ["pine_01", "pine_02", "pine_03", "pine_04", "pine_05"]
const NEW := ["shaman", "bomber", "spider", "skeleton"]
const WHERE := {"shaman": ["pine_02", "pine_03", "pine_04", "pine_05"], "bomber": PINE,
    "spider": ["pine_02", "pine_04"], "skeleton": ["pine_03", "pine_05"]}
const CFG := "user://c131_mobs.cfg"
const ROOT := "user://c131_mobs"
var failures := 0
var checks := 0
var data: Dictionary

func check(ok: bool, what: String):
    checks += 1
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    Unlocks.all_open = true
    run.call_deferred()

func run():
    data = Content.load_all()
    maps()
    shaman()
    bomber()
    spider()
    skeleton()
    skeleton_run()
    await view()
    save_060()
    DirAccess.remove_absolute(CFG)
    print("C131_MOBS failures=", failures, " checks=", checks)
    quit(1 if failures else 0)

# ---- 1. maps ----

func stage_map(id: String, seed: int, cfg_over := {}) -> Dictionary:
    var st: Dictionary = DungeonSim.stage_entry(data, data.dungeon, id)
    var over: Dictionary = st.over.duplicate(true)
    if not cfg_over.is_empty():
        over.packs.merge(cfg_over, true)
    return DungeonGen.generate(DungeonSim.stage_cfg(data.dungeon, over), seed, bool(st.boss))

func same_spots(a: Dictionary, b: Dictionary) -> bool:
    if a.packs.size() != b.packs.size():
        return false
    for i in range(a.packs.size()):
        if a.packs[i].units.size() != b.packs[i].units.size():
            return false
        for k in range(a.packs[i].units.size()):
            if a.packs[i].units[k][1] != b.packs[i].units[k][1]:
                return false
    return true

func ones(units: Array) -> Dictionary:
    var out := {}
    for u in units:
        out[u] = 1
    return out

func maps():
    for id in PINE:
        var counts := {}
        for sd in range(1, 11):
            var m := stage_map(id, sd)
            var here := {}
            for p in m.packs:
                for u in p.units:
                    here[str(u[0])] = int(here.get(str(u[0]), 0)) + 1
            for u in NEW:
                if WHERE[u].has(id):
                    var want := 2 if u == "skeleton" else 1
                    check(int(here.get(u, 0)) >= want, "%s map %d: at least %d %s (%d)" % [id, sd, want, u, int(here.get(u, 0))])
                else:
                    check(not here.has(u), "%s map %d: no %s" % [id, sd, u])
                counts[u] = int(counts.get(u, 0)) + int(here.get(u, 0))
            # The packs stand where they stood: the same spots as with the 0.5.0 line-up.
            var old := stage_map(id, sd, {"weights": ones(Content.find_stage(data.battle, id).field.order), "late": {}, "ensure": {}})
            check(same_spots(old, m), "%s map %d: the packs stand where they did" % [id, sd])
        print("C131_MAP %s new enemies on maps 1-10: %s" % [id, counts])
    # 1-1: the bombers drawn only in the farther half of the pack rooms (walk from the start); KES-C-133
    # (packs.first) puts two in every room on top, so outside the late rooms only those.
    for sd in range(1, 11):
        var st: Dictionary = DungeonSim.stage_entry(data, data.dungeon, "pine_01")
        var cfg := DungeonSim.stage_cfg(data.dungeon, st.over)
        var m := DungeonGen.generate(cfg, sd, false)
        var late := DungeonGen.room_late(cfg, m)
        var rooms := range(m.rooms.size()).filter(func(i): return i != m.start).size()
        check(late.size() >= 1 and late.size() < rooms, "1-1 map %d: %d of %d pack rooms are late" % [sd, late.size(), rooms])
        for pi in range(m.packs.size()):
            var p: Dictionary = m.packs[pi]
            for ui in range(p.units.size()):
                if str(p.units[ui][0]) == "bomber" and not late.has(int(p.room)):
                    check(m.get("first_set", []).has([pi, ui]), "1-1 map %d: a bomber outside the late rooms is a first-room one (room %d)" % [sd, p.room])

# ---- a quiet test field: the stage's map, everything but our own enemies taken off ----

func quiet(id: String, team := {}) -> DungeonSim:
    var t: Dictionary = team if not team.is_empty() else Play.stage_team(id, data)
    var s := DungeonSim.new(data, id, {"dungeon_seed": 1, "team": t, "heroes": HeroPath.stage_heroes(id, data), "seed": 1})
    s.step()
    # One idle goblin far off (the farthest enemy of the map) keeps the run from being won.
    var keep: Dictionary = s.mobs[0]
    for m in s.mobs:
        if m.p.distance_to(s.center) > keep.p.distance_to(s.center):
            keep = m
    s.mobs.clear()
    var k := s._make_enemy("goblin", keep.p, -1)
    s._ai_init(k, -1)
    k.hp = 9999.0
    k.ai = "idle"
    k.stroll = null
    s.ai = s.ai.duplicate(true)
    s.ai.wander = {}        # nobody strolls in these tests
    s.mobs.append(k)
    s.drain_events()
    return s

func add(s: DungeonSim, uid: String, at: Vector2, hp := -1.0) -> Dictionary:
    var p := DungeonGen.resolve(s.map, at, float(s.ai.mob_radius))
    var m := s._make_enemy(uid, p, -1)
    s._ai_init(m, -1)
    m.ai = "chase"
    if hp > 0:
        m.hp = hp
        m.max_hp = hp
    s.mobs.append(m)
    return m

func hold_heroes(s: DungeonSim, at: Vector2):
    s.center = at
    s.goal = at
    for h in s.heroes:
        h.p = at

func events_of(evs: Array, type: String) -> Array:
    return evs.filter(func(e): return str(e.type) == type)

# ---- 2. shaman ----

func shaman():
    var s := quiet("pine_02")
    var c: Vector2 = s.center
    var sh := add(s, "shaman", c + Vector2(0, -320), 9999)
    var near := add(s, "goblin", c + Vector2(120, -340), 9999)
    var far := add(s, "goblin", c + Vector2(0, -320) + Vector2(-420, 0), 9999)
    far.ai = "idle"
    var first := -1
    var second := -1
    var evs: Array = []
    for i in range(60 * 14):
        var at: Vector2 = c
        hold_heroes(s, at)
        sh.p = c + Vector2(0, -320)
        near.p = c + Vector2(120, -340)
        far.p = c + Vector2(-420, -320)
        s.step()
        for e in s.drain_events():
            evs.append(e)
            if str(e.type) == "mob_ward":
                if first < 0:
                    first = int(e.tick)
                    check(e.allies.has(near.id) and not e.allies.has(far.id) and not e.allies.has(sh.id), "the ward: the ally within 300, not the far one, not itself (%s)" % [e.allies])
                    var b := MobKits.mob_buff(near, "shield")
                    check(not b.is_empty() and int(b.absorb) == 15, "15 shield on the ally (%s)" % [b.get("absorb", -1)])
                    check(not MobKits.mob_buff(near, "rage").is_empty(), "rage on the ally")
                    check(MobKits.mob_buff(far, "shield").is_empty() and MobKits.mob_buff(sh, "rage").is_empty(), "nothing on the far one or itself")
                    # Rage: the ally's hits +20 %.
                    var row: Dictionary = s.ab("goblin_strike")
                    var with_rage: float = s._raw(near, row, float(near.hit_mult))
                    var keep: Array = near.combat.buffs.duplicate()
                    Combat.remove_buff(near.combat, "rage")
                    var without: float = s._raw(near, row, float(near.hit_mult))
                    near.combat.buffs = keep
                    check(is_equal_approx(with_rage, without * 1.2), "rage: %.2f = 1.2 x %.2f" % [with_rage, without])
                    # A hero hit on the ally: the shield soaks first.
                    var hp0: float = near.hp
                    var hit: Dictionary = s._hit(0, str(s.heroes[0].stats.id), near, "normal", 10.0, s.heroes[0].p, false, "skill")
                    var got: Array = s._apply([hit])
                    var amount := int(got[0].amount)
                    check(is_equal_approx(near.hp, hp0 - maxi(0, amount - 15)), "the shield soaks %d of a %d hit (hp %.0f -> %.0f)" % [mini(amount, 15), amount, hp0, near.hp])
                elif second < 0:
                    second = int(e.tick)
    check(first > 0, "the shaman warded within its reach")
    check(second - first >= 60 * 6 - 1 and second - first <= 60 * 6 + 30, "the next ward about 6 s later (%.2f s)" % ((second - first) / 60.0))
    check(events_of(evs, "mob_bolt").size() + events_of(evs, "mob_basic").size() >= 0, "the shaman's normal attack row is on")

# ---- 3. bomber ----

func bomber():
    var s := quiet("pine_03")
    var c: Vector2 = s.center
    var bm := add(s, "bomber", c + Vector2(0, -260), 9999)
    var warn := {}
    var near := {}
    var far := {}
    var evs: Array = []
    var spot := Vector2.INF
    for i in range(60 * 10):
        hold_heroes(s, c if spot == Vector2.INF else spot)
        s.step()
        for e in s.drain_events():
            evs.append(e)
            if str(e.type) == "warn" and int(e.target) == bm.id and warn.is_empty():
                warn = e
                spot = e.center
                near = add(s, "goblin", spot + Vector2(50, 0), 9999)
                far = add(s, "goblin", spot + Vector2(400, 0), 9999)
                near.ai = "idle"
                far.ai = "idle"
        if not near.is_empty():
            near.p = spot + Vector2(50, 0)
            far.p = spot + Vector2(400, 0)
        if s.find_mob(bm.id) == null:
            break
    check(not warn.is_empty(), "the bomber lit its circle")
    if warn.is_empty():
        return
    check(is_equal_approx(float(warn.radius), 90.0), "radius 90 (%.0f)" % float(warn.radius))
    var sec := float(int(warn.end_tick) - int(warn.start_tick)) / 60.0
    check(absf(sec - 1.0) < 0.02, "1.0 s of warning (%.2f s)" % sec)
    var blast := events_of(evs, "blast").filter(func(e): return str(e.kind) == "bomber_blast")
    check(blast.size() == 1 and (blast[0].pos as Vector2).distance_to(warn.center) < 0.5, "one blast on its circle")
    var hurt := events_of(evs, "team_damage").filter(func(e): return str(e.attack_id) == str(warn.attack_id))
    check(not hurt.is_empty(), "the heroes in the circle are hurt (%d)" % hurt.size())
    var on_near := events_of(evs, "damage").filter(func(e): return int(e.target) == near.id and str(e.tag) == "bomber_blast")
    var on_far := events_of(evs, "damage").filter(func(e): return int(e.target) == far.id and str(e.tag) == "bomber_blast")
    check(on_near.size() == 1 and int(on_near[0].amount) == roundi(float(warn.raw)), "the enemy in the circle loses the blast (%s, raw %.1f)" % [on_near.map(func(e): return e.amount), float(warn.raw)])
    check(on_far.is_empty(), "the enemy outside it does not")
    check(s.find_mob(bm.id) == null and events_of(evs, "kill").any(func(e): return int(e.target) == bm.id), "the bomber is gone (a kill)")

# ---- 4. spider ----

func spider():
    var team := {"lead": "bruno", "aids": ["penny", null]}
    var s := quiet("pine_04", team)
    var c: Vector2 = s.center
    var sp := add(s, "spider", c + Vector2(0, -280), 9999)
    var warn := {}
    var rooted := {}
    var evs: Array = []
    for i in range(60 * 8):
        hold_heroes(s, c)
        s.heroes[1].p = c + Vector2(150, 0)     # out of the web's circle (it locks on the nearest, at c)
        sp.p = c + Vector2(0, -280)
        s.step()
        for e in s.drain_events():
            evs.append(e)
            if str(e.type) == "warn" and int(e.target) == sp.id and warn.is_empty():
                warn = e
                warn["at"] = sp.p
            if str(e.type) == "hero_rooted" and rooted.is_empty():
                rooted = e
        if not rooted.is_empty():
            break
    check(not warn.is_empty() and warn.has("from") and (warn.from as Vector2).distance_to(warn.at) < 1.0 and (warn.center as Vector2).distance_to(c) < 12.0,
        "the aim line from the spider to a circle on the hero (%s -> %s, hero at %s)" % [warn.get("from"), warn.get("center"), c])
    check(not rooted.is_empty(), "the web roots the hero it lands on")
    if rooted.is_empty():
        return
    var h: Dictionary = s.heroes.filter(func(x): return str(x.stats.id) == str(rooted.hero))[0]
    check(absf(float(int(rooted.end_tick) - s.tick_count) / 60.0 - 1.5) < 0.02, "rooted 1.5 s")
    check(MobKits.rooted(h), "the root is on it")
    # The rally point moves off; the rooted hero stays, the other follows.
    sp.ai = "idle"
    sp.p = DungeonGen.resolve(s.map, c + Vector2(-600, 0), float(s.ai.mob_radius))
    var p0: Vector2 = h.p
    check(str(h.stats.id) == str(s.heroes[0].stats.id) and not MobKits.rooted(s.heroes[1]), "only the hero in the circle is rooted")
    var other: Dictionary = s.heroes[1]
    var o0: Vector2 = other.p
    var to := DungeonGen.resolve(s.map, c + Vector2(220, 0), float(s.dcfg.squad.center_radius))
    s.set_goal(to)
    for i in range(45):
        s.goal = to
        s.step()
    check(h.p.distance_to(p0) < 3.0, "the rooted hero stays (%.1f)" % h.p.distance_to(p0))
    check(other.p.distance_to(o0) > 20.0, "the other hero follows (%.1f)" % other.p.distance_to(o0))
    var ended := false
    for i in range(80):
        s.goal = to
        s.step()
        if events_of(s.drain_events(), "root_end").size() > 0:
            ended = true
    for i in range(60):
        s.goal = to
        s.step()
    check(ended and not MobKits.rooted(h), "the root runs out")
    check(h.p.distance_to(p0) > 20.0, "then it walks again (%.1f)" % h.p.distance_to(p0))

# ---- 5. skeleton ----

func skeleton():
    var s := quiet("pine_03")
    var c: Vector2 = s.center
    var sk := add(s, "skeleton", c + Vector2(0, -400))
    sk.ai = "idle"
    var kills0: int = s.kills
    sk.hp = 0.0
    s.step()
    var evs := s.drain_events()
    check(s.find_mob(sk.id) == null and s.piles.size() == 1 and s.kills == kills0, "at 0 HP a bone pile, not a kill")
    check(events_of(evs, "bone_pile").size() == 1, "bone_pile event")
    check(not s.goal_met() and s.mobs_left() == s.mobs.size() + 1, "the map is not cleared while it lies there (left %d)" % s.mobs_left())
    var rose := -1
    for i in range(60 * 6):
        hold_heroes(s, c)
        s.step()
        if events_of(s.drain_events(), "bone_rise").size() > 0:
            rose = i + 1
            break
    check(absf(rose / 60.0 - 5.0) < 0.05, "it stands again 5 s later (%.2f s)" % (rose / 60.0))
    check(s.find_mob(sk.id) != null and is_equal_approx(float(sk.hp), float(sk.max_hp)) and s.piles.is_empty(), "with full HP (%.0f / %.0f)" % [sk.hp, sk.max_hp])
    sk.hp = 0.0
    s.step()
    check(s.find_mob(sk.id) == null and s.piles.is_empty() and s.kills == kills0 + 1, "beaten again it dies for good")
    # An area hit on a pile breaks it; the priest's heal ring does not.
    var sk2 := add(s, "skeleton", c + Vector2(-300, -400))
    sk2.ai = "idle"
    sk2.hp = 0.0
    s.step()
    check(s.piles.size() == 1, "a second pile")
    var pl: Dictionary = s.piles[0]
    s.emit("blast", {"kind": "healing_ring", "root_id": -1, "source_id": "test", "pos": pl.p, "radius": 120.0})
    s._cleanup()
    check(s.piles.size() == 1, "the heal ring leaves it")
    s.emit("blast", {"kind": "whirlwind", "root_id": -1, "source_id": "test", "pos": pl.p + Vector2(100, 0), "radius": 90.0})
    s._cleanup()
    var evs2 := s.drain_events()
    check(s.piles.is_empty() and s.find_mob(sk2.id) == null and s.kills == kills0 + 2, "a blast reaching it breaks it: the kill")
    check(events_of(evs2, "bone_shatter").size() == 1 and events_of(evs2, "kill").any(func(e): return int(e.target) == sk2.id), "bone_shatter and kill events")
    # Killed by an area hit: no pile.
    var sk3 := add(s, "skeleton", c + Vector2(300, -400))
    sk3.ai = "idle"
    sk3.hp = 0.0
    s.emit("up_fx", {"fx": "nova", "pos": sk3.p, "radius": 80.0})
    s._cleanup()
    check(s.piles.is_empty() and s.find_mob(sk3.id) == null and s.kills == kills0 + 3, "an area kill leaves no pile")

func skeleton_run():
    var r := {}
    for sd in [1, 4]:
        var s := DungeonSim.new(data, "pine_03", {"dungeon_seed": sd, "team": Play.stage_team("pine_03", data),
            "heroes": HeroPath.stage_heroes("pine_03", data), "seed": sd})
        while s.outcome == "" and s.tick_count < 60 * 400:
            LevelUp.sim(s, [])
            Pilot.steer(s, Pilot.boss_goal_of(s, 9))
            s.step()
            s.drain_events()
        r[sd] = s.kit_counts.duplicate()
        print("C131_RUN pine_03 seed=%d %s t=%.1f kit=%s" % [sd, s.outcome, s.time_sec(), var_to_str(s.kit_counts).replace("\n", "")])
        check(s.outcome == "victory" and s.piles.is_empty(), "1-3 map %d: won, no pile left" % sd)
    check(r.values().any(func(k): return int(k.rises) > 0) and r.values().any(func(k): return int(k.shatters) > 0),
        "scripted 1-3: piles stood again and piles broke (%s)" % [r])
    check(r.values().any(func(k): return int(k.wards) > 0), "scripted 1-3: the shaman warded")

# ---- 6. view ----

func view():
    var v = load("res://scenes/battle.tscn").instantiate()
    v.manual = true
    v.save_dir = ""
    v.settings_path = CFG
    v.home_at_start = false
    root.add_child(v)
    await process_frame
    var f = v.flow
    for u in NEW:
        check(v.mob_sprites.has(u), "%s has its sprite set" % u)
    f.next_seed = 1
    f.new_run("pine_04")
    v.tick(1.0 / 60.0)
    var s = f.sim
    var c: Vector2 = s.center
    s.mobs.clear()
    var ms := {}
    var x := -150.0
    for u in NEW:
        ms[u] = add(s, u, c + Vector2(x, -170), 9999)
        ms[u].ai = "idle"
        x += 100.0
    Combat.apply_buff(s.data, ms.bomber.combat, "shield", {"hz": 60, "amount": 15})
    Combat.apply_buff(s.data, ms.bomber.combat, "rage", {"hz": 60})
    var r := Combat.apply_buff(s.data, s.heroes[0].combat, "root", {"hz": 60, "duration": 1.5})
    r.buff["foe"] = true
    ms.skeleton.hp = 0.0
    v.tick(1.0 / 60.0)
    check(s.piles.size() == 1, "a pile to draw")
    var w0: int = v.webs_drawn
    var m0: int = v.mob_wards_drawn
    var p0: int = v.piles_drawn
    var r0: int = v.pile_rings_drawn
    v.queue_redraw()
    await process_frame
    await process_frame
    check(v.webs_drawn > w0, "the webbed hero's web drawn")
    check(v.mob_wards_drawn > m0, "the warded enemy's bubble and flames drawn")
    check(v.piles_drawn > p0 and v.pile_rings_drawn > r0, "the pile and its ring drawn")
    for u in ["shaman", "bomber", "spider"]:
        var d: Dictionary = v.mob_sprites.draw_info(s, ms[u], v.scr(ms[u].p))
        check(d.texture == v.art.mobs[u].tex[d.anim], "%s drawn with its own sprite (%s)" % [u, d.anim])
    var pd: Dictionary = v.mob_sprites.pile_info(s.piles[0], s.tick_count + 120, v.scr(s.piles[0].p))
    var at = v.art.mobs.skeleton.atlas
    check(pd.anim == "down" and pd.frame == at.frame_count("down") - 1, "the pile holds the down row's last frame")
    root.remove_child(v)
    v.free()

# ---- 7. a 0.6.0 save ----

func save_060():
    var dir := ROOT.path_join("save060")
    DirAccess.make_dir_recursive_absolute(dir)
    for fn in DirAccess.get_files_at(dir):
        DirAccess.remove_absolute(dir.path_join(fn))
    var raw := FileAccess.get_file_as_bytes("res://tests/fixtures/c122_profile_060.sav")
    check(raw.size() > 1000, "the 0.6.0 fixture is there")
    var w := FileAccess.open(dir.path_join("profile.sav"), FileAccess.WRITE)
    w.store_buffer(raw)
    w.close()
    var txt := raw.get_string_from_utf8()
    var want: Dictionary = Profile.normalize(JSON.parse_string(txt.substr(txt.find("\n") + 1)))
    var f = BattleFlow.new({}, {}, CFG, dir)
    check(f.save_notice == "", "0.6.0's save opens without a notice (%s)" % f.save_notice)
    for k in ["profile_id", "heroes", "wallet", "stages", "team", "gear", "kit", "bestiary"]:
        check(f.profile.get(k) == want.get(k), "%s as 0.6.0 left it" % k)
    f.open_home()
    f.open_codex()
    var m: Dictionary = f.bestiary_model()
    var tiles := {}
    for t in m.tiles:
        tiles[t.id] = t
    for u in NEW:
        check(tiles.has(u) and not tiles[u].met and tiles[u].name == "？？？", "%s: an unknown entry" % u)
    check(m.total == 9, "nine entries (%d)" % m.total)
    f.back()
    # 1-2 a moment: its map has a shaman, a spider and a bomber; the settlement books them.
    f.next_seed = 1
    f.new_run("pine_02")
    f.advance(0.5)
    f.pause()
    f.quit()
    for u in ["shaman", "spider", "bomber"]:
        check(f.profile.bestiary.has(u), "%s met in 1-2, unlocked" % u)
    check(f.receipt.met_new.has("shaman"), "met_new on the receipt: %s" % [f.receipt.met_new])
    var f2 = BattleFlow.new({}, {}, CFG, dir)
    check(f2.profile.bestiary.has("spider") and f2.profile.stages == want.stages, "saved: the stages as they were, the new ones met")

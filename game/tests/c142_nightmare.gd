extends SceneTree
# KES-C-142 (B6, design KES-C-134 v2 section 8 plan N-A) 第一章噩梦 on the real content:
#   1. the twins: pine_01_nm .. pine_05_nm made from battle.json stages[].nightmare (numbers = the
#      normal stage's x the block, packs per room + 1, boss HP x 2.5, coins x 1.5, the props' gear on
#      the nightmare chest row), in no chapter; the normal stages exactly as battle.json has them;
#   2. rewards: drop level caps 11 .. 15, the nightmare chest row for chests, replays, elites and props,
#      first clear XP x 1.5, elites per stage (2 / 3 / 3 / 4 / 4, the new enemies may turn elite, not the
#      bomber; an elite skeleton rises as the same elite and drops once);
#   3. the flow: no 普通 / 噩梦 switch before 1-5 is won; its first clear opens 噩梦 (新功能 on the
#      result); the switch shows the twins in order (噩梦 1-1 open, the rest "通关 噩梦 1-x"), their caps,
#      出战 噩梦 1-1; a nightmare run books stars and first clear under its own ID, says 噩梦 on the
#      result and the pause panel, leads to 噩梦 1-2, and the map opens on 噩梦 after it;
#   4. save: a real 0.6.0 save (1-5 won) opens as it was with 噩梦 open, books a nightmare run and opens again;
#   5. the map (both modes) and the pause panel through the layout probe;
#   6. one 走位 run of 噩梦 1-1 with the heroes of a first 1-5 (tests/lib/hero_path.gd) is won.
#   godot --headless --path game --script res://tests/c142_nightmare.gd
const BattleFlow = preload("res://src/ui/battle_flow.gd")
const Content = preload("res://src/battle/battle_content.gd")
const Nightmare = preload("res://src/battle/nightmare.gd")
const DungeonSim = preload("res://src/battle/dungeon_sim.gd")
const Campaign = preload("res://src/meta/campaign.gd")
const Profile = preload("res://src/meta/profile.gd")
const SaveStore = preload("res://src/meta/save_store.gd")
const Gear = preload("res://src/meta/gear.gd")
const Heroes = preload("res://src/meta/heroes.gd")
const Unlocks = preload("res://src/meta/unlocks.gd")
const Bestiary = preload("res://src/meta/bestiary.gd")
const Showcase = preload("res://src/meta/showcase.gd")
const UiProbe = preload("res://tests/lib/ui_probe.gd")
const Rows = preload("res://tests/lib/c133_rows.gd")
const HeroPath = preload("res://tests/lib/hero_path.gd")
const ROOT := "user://c142_nightmare"
const CFG := "user://c142_nightmare/settings.cfg"
const PINE := ["pine_01", "pine_02", "pine_03", "pine_04", "pine_05"]
const NM := ["pine_01_nm", "pine_02_nm", "pine_03_nm", "pine_04_nm", "pine_05_nm"]
var failures := 0
var checks := 0
var data: Dictionary
var raw: Dictionary          # battle.json as written

func check(ok: bool, what: String):
    checks += 1
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    Showcase.off = true
    run.call_deferred()

func run():
    data = Content.load_all()
    raw = JSON.parse_string(FileAccess.get_file_as_string("res://data/battle.json"))
    wipe(ROOT)
    DirAccess.make_dir_recursive_absolute(ROOT)
    twins()
    rewards()
    elites()
    flow()
    save_060()
    await screens()
    scripted()
    wipe(ROOT)
    print("C142_NIGHTMARE failures=%d checks=%d" % [failures, checks])
    quit(1 if failures else 0)

func wipe(dir: String):
    if not DirAccess.dir_exists_absolute(dir):
        return
    for f in DirAccess.get_files_at(dir):
        DirAccess.remove_absolute(dir.path_join(f))
    for d in DirAccess.get_directories_at(dir):
        wipe(dir.path_join(d))
    DirAccess.remove_absolute(dir)

func fresh_dir(name: String) -> String:
    var d := ROOT.path_join(name)
    wipe(d)
    DirAccess.make_dir_recursive_absolute(d)
    return d

func row(battle: Dictionary, id: String) -> Dictionary:
    for s in battle.stages:
        if str(s.id) == id:
            return s
    return {}

# ---- 1. the twins ----

func twins():
    var ids: Array = data.battle.stages.map(func(s): return str(s.id))
    check(ids == PINE + NM, "the five nightmare stages after the five normal ones (%s)" % [ids])
    check(Campaign.stage_order(data.battle) == PINE, "the normal order has no nightmare stage")
    check(Campaign.chapters({"stages": data.battle.stages})[0].stages == PINE, "no chapters: still the normal stages only")
    for i in range(5):
        var n: Dictionary = row(data.battle, NM[i])
        var b: Dictionary = row(raw, PINE[i])
        var k: Dictionary = b.nightmare
        check(n.nightmare_of == PINE[i] and Nightmare.base_of(data, NM[i]) == PINE[i] and Nightmare.twin_of(data, PINE[i]) == NM[i]
            and Nightmare.normal_of(data, NM[i]) == PINE[i] and Nightmare.normal_of(data, PINE[i]) == PINE[i], "%s is %s's twin" % [NM[i], PINE[i]])
        check(n.name == b.name and n.goal == b.goal and str(n.reward) == "" and not n.has("nightmare"), "%s: same name and goal, no first clear badge" % NM[i])
        var ns: Dictionary = n.dungeon.scale
        var bs: Dictionary = b.dungeon.scale
        check(is_equal_approx(float(ns.hp), float(bs.hp) * float(k.hp)) and is_equal_approx(float(ns.hit), float(bs.hit) * float(k.hit))
            and is_equal_approx(float(ns.basic), float(bs.basic) * float(k.get("basic", k.hit))) and ns.basic_cd == bs.basic_cd,
            "%s: HP x%s, red circles and normal attacks x%s (%s)" % [NM[i], k.hp, k.hit, ns])
        check(int(n.dungeon.pay.kill) == roundi(float(b.dungeon.pay.kill) * 1.5) and int(n.dungeon.pay.win) == roundi(float(b.dungeon.pay.win) * 1.5),
            "%s: coins x 1.5 (%s)" % [NM[i], n.dungeon.pay])
        check(int(n.dungeon.packs.min) == int(b.dungeon.packs.min) + int(k.packs_min) and int(n.dungeon.packs.max) >= int(n.dungeon.packs.min)
            and n.dungeon.packs.weights == b.dungeon.packs.weights and n.dungeon.packs.size == b.dungeon.packs.size, "%s: one more pack a room at least, same packs" % NM[i])
        check(n.dungeon.map == b.dungeon.map and n.dungeon.theme == b.dungeon.theme and n.dungeon.star_time == b.dungeon.star_time, "%s: same map rules" % NM[i])
        check(n.dungeon.props.gear_odds == "nightmare", "%s: the props' gear on the nightmare row" % NM[i])
        if b.dungeon.has("boss"):
            check(int(n.dungeon.boss.hp) == roundi(float(b.dungeon.boss.hp) * float(k.boss_hp)) and n.dungeon.boss.kit == b.dungeon.boss.kit
                and is_equal_approx(float(n.dungeon.boss.hit), float(b.dungeon.boss.hit) * float(k.get("boss_hit", k.hit))), "%s: the boss x%s HP (%s)" % [NM[i], k.boss_hp, n.dungeon.boss])
        else:
            check(not n.dungeon.has("boss"), "%s: no boss" % NM[i])
        check(DungeonSim.is_dungeon_stage(data, NM[i]), "%s is played as a dungeon" % NM[i])
    # The normal stages are battle.json's rows as written (the nightmare block is the only addition).
    for id in PINE:
        var a: Dictionary = row(data.battle, id).duplicate(true)
        var b: Dictionary = row(raw, id).duplicate(true)
        check(a == b and not a.dungeon.has("props") or a.dungeon.get("props") == b.dungeon.get("props"), "%s unchanged" % id)
    # The bestiary lists the normal stages only.
    check(not Bestiary.stages_of("goblin", data).any(func(x): return str(x).ends_with("_nm")), "the codex names no nightmare stage")
    var g := Nightmare.gates(data, Campaign.chapters(data.battle), "pine_05")
    check(g == {"pine_01_nm": "pine_05", "pine_02_nm": "pine_01_nm", "pine_03_nm": "pine_02_nm", "pine_04_nm": "pine_03_nm", "pine_05_nm": "pine_04_nm"},
        "噩梦 1-1 after 1-5, each next one after the one before (%s)" % [g])
    var c := Campaign.new(PINE)
    c.gates = g
    for id in PINE:
        c.record(id, {"clear": true})
    check(c.unlocked("pine_01_nm") and not c.unlocked("pine_02_nm"), "1-5 won: 噩梦 1-1 open, 1-2 not")
    c.record("pine_01_nm", {"clear": true})
    check(c.unlocked("pine_02_nm") and not c.unlocked("pine_03_nm") and c.stars_of("pine_01").clear, "噩梦 1-1 won: 噩梦 1-2 open")

# ---- 2. rewards ----

func rewards():
    for i in range(5):
        check(Gear.stage_cap(data, NM[i]) == 11 + i and Gear.stage_chest(data, NM[i]) == "nightmare", "%s: drop cap %d, nightmare chest" % [NM[i], 11 + i])
        check(Gear.stage_cap(data, PINE[i]) == [2, 4, 6, 8, 10][i] and Gear.stage_chest(data, PINE[i]) == "", "%s: cap and chest as before" % PINE[i])
        check(Gear.is_boss_stage(data, NM[i]) == Gear.is_boss_stage(data, PINE[i]), "%s: boss stage as its stage" % NM[i])
        check(Heroes.stage_xp(data, NM[i], true, true) == roundi(Heroes.stage_xp(data, PINE[i], true, true) * 1.5)
            and Heroes.stage_xp(data, NM[i], true, false) == roundi(Heroes.stage_xp(data, NM[i], true, true) * 0.5), "%s: first clear XP x 1.5, a replay half" % NM[i])
    check(data.gear.chests.nightmare.odds == [0.35, 0.48, 0.14, 0.02, 0.01], "the nightmare chest row")
    # Chests and elite drops roll on the nightmare row: over many runs far more yellow or better than the normal row.
    var yellow := {"pine_02": 0, "pine_02_nm": 0}
    var elite_y := {"pine_02": 0, "pine_02_nm": 0}
    var levels := {}
    for st in yellow:
        for k in range(300):
            var b := Profile.fresh(data, SaveStore.load_config(), "p-c142")
            b.kit = Gear.fresh_gear()
            var ch := Gear.book_chest(b, "r%d" % k, st, true, false, ["bruno"], data)
            if not ch.items.is_empty() and int(ch.items[0].q) >= 2:
                yellow[st] += 1
            if not ch.items.is_empty():
                levels[int(ch.items[0].level)] = true
            var dr := Gear.book_drops(b, "e%d" % k, st, [{"key": "elite:1", "kind": "elite", "odds": "normal", "up": 0}], ["bruno"], data)
            if dr.size() == 1 and int(dr[0].q) >= 2:
                elite_y[st] += 1
    check(yellow.pine_02 < 30 and yellow.pine_02_nm > 30, "chests: yellow+ normal %d / 300, nightmare %d / 300" % [yellow.pine_02, yellow.pine_02_nm])
    check(elite_y.pine_02 < 30 and elite_y.pine_02_nm > 30, "elite drops: yellow+ normal %d / 300, nightmare %d / 300" % [elite_y.pine_02, elite_y.pine_02_nm])
    var lv: Array = levels.keys().filter(func(x): return x > 0)
    lv.sort()
    check(lv.has(12) and lv.min() >= 1, "噩梦 1-2 drops up to level 12 (%s)" % [lv])
    # A boss replay on 噩梦 1-3 rolls on the nightmare row too (the pity counted under its own ID).
    var y3 := 0
    for k in range(200):
        var b := Profile.fresh(data, SaveStore.load_config(), "p-c142r")
        b.kit = Gear.fresh_gear()
        var ch := Gear.book_chest(b, "rr%d" % k, "pine_03_nm", true, false, ["bruno"], data)
        if ch.kind == "replay" and int(ch.items[0].q) >= 2:
            y3 += 1
        if k == 0:
            check(b.kit.pity.has("pine_03_nm") and not b.kit.pity.has("pine_03"), "the replay pity counted under pine_03_nm (%s)" % [b.kit.pity])
    check(y3 > 15, "噩梦 1-3 replays: yellow+ %d / 200" % y3)

# ---- elites ----

func elites():
    var plans := {"pine_01_nm": [2, 2], "pine_02_nm": [2, 2, 2], "pine_03_nm": [2, 2, 2], "pine_04_nm": [2, 2, 2, 2], "pine_05_nm": [2, 2, 2, 3]}
    for id in plans:
        var p: Dictionary = data.elites.stages[id]
        check(p.affixes.map(func(x): return int(x)) == plans[id] and p.units.has("shaman") and p.units.has("spider") and p.units.has("skeleton") and not p.units.has("bomber"),
            "%s: elites %s, the new enemies may turn elite, not the bomber" % [id, plans[id]])
    check(int(data.elites.stages.pine_03_nm.get("escort", 0)) == 1 and int(data.elites.stages.pine_05_nm.get("escort", 0)) == 1, "a boss escort elite on 1-3 and 1-5")
    var seen := {}
    for sd in range(1, 9):
        for id in ["pine_02_nm", "pine_04_nm"]:
            var s := DungeonSim.new(data, id, {"dungeon_seed": sd, "team": data.follow.team, "seed": sd})
            s.step()
            check(s.elite_log.elites.size() == plans[id].size(), "%s seed %d: %d elites (%d)" % [id, sd, plans[id].size(), s.elite_log.elites.size()])
            for e in s.elite_log.elites:
                seen[str(e.unit)] = true
                check(e.unit != "bomber", "no bomber elite")
                check(e.affixes.size() == 2, "two affixes each")
    check(seen.has("shaman") or seen.has("spider") or seen.has("skeleton"), "a new enemy turned elite somewhere (%s)" % [seen.keys()])
    # An elite skeleton: falls to a bone pile, rises as the same elite, drops once when it is killed for good.
    var s := DungeonSim.new(data, "pine_03_nm", {"dungeon_seed": 2, "team": data.follow.team, "seed": 2,
        "elite_stage": {"affixes": [1], "units": ["skeleton"]}, "elite_affixes": [["armored"]]})
    s.step()
    var sk = null
    for m in s.mobs:
        if m.has("elite"):
            sk = m
    check(sk != null and sk.unit == "skeleton", "the skeleton is the elite")
    if sk != null:
        var max_hp: float = sk.max_hp
        var id: int = sk.id
        var rises := 0
        for k in range(6):
            var m = s.find_mob(id)
            if m == null:
                for t in range(60 * 10):      # a bone pile: wait for it to rise (the same mob dict comes back)
                    s.step()
                    if s.find_mob(id) != null:
                        rises += 1
                        break
                m = s.find_mob(id)
                if m == null:
                    break
                check(m.has("elite") and is_equal_approx(float(m.max_hp), max_hp), "the risen skeleton is still the elite")
            m.hp = 0.0
            s.step()
        check(rises >= 1 and s.find_mob(id) == null and s.elite_drops.size() == 1,
            "one elite drop for the skeleton (%d drops, rose %d times)" % [s.elite_drops.size(), rises])

# ---- 3. the flow ----

func win(f, id: String):
    f.new_run(id)
    f.sim.tick_count = 1200
    f.sim._finish("victory", "clear")
    f.step()

func flow():
    var dir := fresh_dir("flow")
    var f = BattleFlow.new({}, {}, CFG, dir)
    for id in ["pine_01", "pine_02", "pine_03", "pine_04"]:
        win(f, id)
    f.open_home()
    f.open_map()
    check(not f.nightmare_open() and f.mode_model().is_empty() and f.map_page().modes.is_empty(), "before 1-5: no 普通 / 噩梦 switch")
    check(f.map_model().map(func(n): return n.id) == PINE and f.map_model()[0].rect == Rect2(48, 800, 624, 132), "the map as before")
    check(f.press(Vector2(270, 272), 0) != "mode:nightmare", "nothing to tap there")
    win(f, "pine_05")
    check(f.receipt.unlocks.has("nightmare"), "1-5's first clear opens 噩梦 (%s)" % [f.receipt.unlocks])
    check(f.next_stage_id() == "", "1-5 leads to no nightmare stage")
    f.open_home()
    f.back()
    check(f.home_stage() == "pine_05", "出战 stays on the normal stages")
    f.open_map()
    check(f.nightmare_open() and f.map_mode == "" and f.mode_model().size() == 2, "the switch shows on 普通")
    var nodes: Array = f.map_model()
    check(nodes.map(func(n): return n.id) == PINE and not nodes[0].nightmare and nodes[0].cap_text == "", "普通: the normal rows without caps")
    check(nodes[0].rect.position.y >= f.layout("map_modes").end.y and f.layout("map_stages_modes").encloses(nodes[4].rect), "the rows below the switch")
    var md: Array = f.mode_model()
    check(f.press(md[1].rect.get_center(), 0) == "mode:nightmare" and f.map_mode == "nightmare", "tap 噩梦")
    nodes = f.map_model()
    check(nodes.map(func(n): return n.id) == NM, "噩梦: the five nightmare stages (%s)" % [nodes.map(func(n): return n.id)])
    check(nodes.map(func(n): return n.label) == ["1-1 冲出营道", "1-2 突破盾墙", "1-3 攻陷松林要塞", "1-4 夜袭伐木场", "1-5 食人魔王座"], "rows keep the plain names")
    check(nodes.map(func(n): return n.cap_text) == ["Lv 11", "Lv 12", "Lv 13", "Lv 14", "Lv 15"], "caps Lv 11 .. 15")
    check(nodes[0].unlocked and not nodes[1].unlocked and nodes[1].lock_text == "通关 噩梦 1-1" and nodes[4].lock_text == "通关 噩梦 1-4", "噩梦 1-1 open, the rest after the one before")
    check(nodes[2].boss and nodes[4].boss and not nodes[0].boss, "boss tags as on the normal stages")
    check(f.map_sel == "pine_01_nm" and f.map_page().go == "出战 噩梦 1-1" and f.map_page().can_go and f.map_page().nightmare, "出战 噩梦 1-1")
    var tabs: Array = f.chapter_model()
    check(tabs[0].stars == 0 and tabs[0].max_stars == 15 and tabs[0].open, "the chapter tab counts the nightmare stars (%d/%d)" % [tabs[0].stars, tabs[0].max_stars])
    check(f.press(nodes[1].rect.get_center(), 0) == "locked", "噩梦 1-2 locked")
    var p01: Dictionary = f.profile.stages.pine_01.duplicate(true)
    check(f.map_go() == "stage:pine_01_nm" and f.stage_id == "pine_01_nm" and f.dungeon_sim(), "出战 starts 噩梦 1-1 as a dungeon")
    check(f.stage_label() == "噩梦 1-1 冲出营道" and f.stage_code("pine_01_nm") == "噩梦 1-1", "噩梦 in the stage name")
    check(f.sim.dstage.pay.kill == 3 and is_equal_approx(float(f.sim.field.scale.hp), float(row(data.battle, "pine_01_nm").dungeon.scale.hp)), "the run plays the nightmare numbers")
    f.sim.tick_count = 1200
    f.sim._finish("victory", "clear")
    f.step()
    var rm: Dictionary = f.result_model()
    check(rm.stage_label == "噩梦 1-1 冲出营道" and rm.next == "pine_02_nm", "result: 噩梦 1-1, 下一关 噩梦 1-2")
    check(Profile.first_done(f.profile, "pine_01_nm") and bool(f.profile.stages.pine_01_nm.stars.clear), "first clear and stars under pine_01_nm")
    check(f.profile.stages.pine_01 == p01, "1-1's own record untouched")
    check(f.receipt.xp == Heroes.stage_xp(data, "pine_01_nm", true, true) and int(f.receipt.get("tickets", 0)) > 0, "first clear XP of 噩梦 1-1, tickets as usual")
    var finds: Array = f.receipt.get("drops", [])
    check(not finds.is_empty() and finds.all(func(r): return int(r.level) >= 9), "the chest's items at the nightmare level (%s)" % [finds.map(func(r): return r.level)])
    check(f.next_stage() and f.stage_id == "pine_02_nm", "下一关 goes to 噩梦 1-2")
    f.pause()
    f.quit()
    f.open_home()
    f.open_map()
    check(f.map_mode == "nightmare" and f.map_sel == "pine_02_nm", "after a nightmare run the map opens on 噩梦 (%s %s)" % [f.map_mode, f.map_sel])
    check(f.press(f.mode_model()[0].rect.get_center(), 0) == "mode:normal" and f.map_mode == "" and f.map_sel == "pine_05", "back to 普通")
    # A restart keeps it all.
    var f2 = BattleFlow.new({}, {}, CFG, dir)
    check(f2.campaign.cleared("pine_01_nm") and f2.campaign.unlocked("pine_02_nm") and not f2.campaign.unlocked("pine_03_nm"), "after a restart: 噩梦 1-1 won, 1-2 open")
    f2.open_home()
    f2.open_map()
    check(f2.nightmare_open() and f2.map_mode == "", "after a restart the map opens on 普通 (the last run was not a nightmare one)")

# ---- 4. the 0.6.0 save ----

func save_060():
    var dir := fresh_dir("save060")
    var bytes := FileAccess.get_file_as_bytes("res://tests/fixtures/c122_profile_060.sav")
    var w := FileAccess.open(dir.path_join("profile.sav"), FileAccess.WRITE)
    w.store_buffer(bytes)
    w.close()
    var txt := bytes.get_string_from_utf8()
    var want: Dictionary = Profile.normalize(JSON.parse_string(txt.substr(txt.find("\n") + 1)))
    var f = BattleFlow.new({}, {}, CFG, dir)
    check(f.save_notice == "", "0.6.0's save opens without a notice (%s)" % f.save_notice)
    for k in ["profile_id", "heroes", "wallet", "stages", "team", "team_slots", "gear", "kit"]:
        check(f.profile.get(k) == want.get(k), "%s as 0.6.0 left it" % k)
    check(f.nightmare_open() and f.campaign.unlocked("pine_01_nm"), "1-5 was won in 0.6.0: 噩梦 is open")
    f.next_seed = 1
    f.new_run("pine_01_nm")
    f.advance(0.5)
    f.pause()
    f.quit()
    var f2 = BattleFlow.new({}, {}, CFG, dir)
    check(f2.save_notice == "", "the save opens again after a nightmare run (%s)" % f2.save_notice)
    check(f2.profile.heroes.owned.keys() == f.profile.heroes.owned.keys() and f2.profile.stages.size() == want.stages.size() + 1
        and f2.profile.stages.has("pine_01_nm") and not f2.profile.stages.pine_01_nm.first, "the lost nightmare run is booked under its own ID, the rest kept")
    for id in PINE:
        check(f2.profile.stages[id] == want.stages[id], "%s's record kept" % id)

# ---- 5. screens ----

func frame(view):
    view.queue_redraw()
    await process_frame
    await process_frame

func screen(view, what: String):
    await frame(view)
    for bad in UiProbe.inside(view, 24, view.ui_overlay_from, 4):
        check(false, "%s: %s" % [what, bad])
    var kinds: Dictionary = UiProbe.button_kinds(view)
    check(int(kinds.get("primary", 0)) <= 1 and int(kinds.get("secondary", 0)) <= 2, "%s: one primary, at most two secondary (%s)" % [what, kinds])

func screens():
    Unlocks.all_open = true
    var view = load("res://scenes/battle.tscn").instantiate()
    view.manual = true
    view.save_dir = ""
    view.settings_path = CFG
    root.add_child(view)
    view.ui_probe = true
    var f = view.flow
    for id in PINE:
        win(f, id)
    f.open_home()
    f.open_map()
    await screen(view, "map 普通 with the switch")
    check(UiProbe.texts(view).has("普通") and UiProbe.texts(view).has("噩梦") and not UiProbe.texts(view).has("Lv 11"), "the switch, no caps on 普通")
    check(UiProbe.texts(view).has("1-1 冲出营道") and UiProbe.texts(view).has("1-5 食人魔王座") and UiProbe.texts(view).has("出战 1-5"), "普通: the stage rows drawn (%s)" % [UiProbe.texts(view)])
    f.set_map_mode("nightmare")
    await screen(view, "map 噩梦")
    var t: Array = UiProbe.texts(view)
    check(t.has("Lv 11") and t.has("Lv 15") and t.has("出战 噩梦 1-1") and t.has("通关 噩梦 1-1") and t.has("1-1 冲出营道") and t.has("1-5 食人魔王座"),
        "rows, caps, 出战 噩梦 1-1 and the lock line (%s)" % [t])
    check(int(UiProbe.button_kinds(view).get("danger", 0)) >= 2, "噩梦 lit red and 出战 red")
    f.map_go()
    f.pause()
    await screen(view, "pause on 噩梦 1-1")
    check(UiProbe.texts(view).has("噩梦 1-1 冲出营道"), "the pause panel says 噩梦 1-1")
    f.resume()
    f.sim.tick_count = 1200
    f.sim._finish("victory", "clear")
    f.step()
    f.overlay = "result"
    await screen(view, "result 噩梦 1-1")
    check(UiProbe.texts(view).any(func(x): return str(x).begins_with("噩梦 1-1 冲出营道")), "the result says 噩梦 1-1")
    view.free()
    Unlocks.all_open = false

# ---- 6. one scripted run ----

func scripted():
    var d := Content.load_all()
    var s := DungeonSim.new(d, "pine_01_nm", {"dungeon_seed": 1, "team": Rows.Play.stage_team("pine_05", d),
        "heroes": HeroPath.stage_heroes("pine_05", d), "seed": 1})
    while s.outcome == "" and s.tick_count < 60 * 600:
        Rows.Pilot.steer(s, Rows.goal(s, "active"))
        s.step()
        s.drain_events()
    check(s.outcome == "victory", "走位 wins 噩梦 1-1 seed 1 with the heroes of a first 1-5 (%s, %.0f s, %d/%d HP)" % [s.outcome, s.result().time, s.team_hp, s.max_hp])

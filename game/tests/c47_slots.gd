extends SceneTree
# KES-C-47 hero slots unlocked step by step, headless:
#   1. Rules: team.json slot_unlock (1-2 opens the left aid, 1-4 the right), TeamRules
#      open_count / fit / validate ("locked"), the shared HP base per fielded heroes.
#   2. Profile: a new profile fields Bruno alone (team_slots 1); the first 1-2 and 1-4 victories
#      open a slot each (receipt "slots"), a replay or a defeat opens nothing, slots never close.
#   3. Migration 5 -> 6: slots from the stages an old save has won, the team fitted into them;
#      heroes, gear, talents, tickets and the tavern untouched; a schema 5 file opens in the game.
#   4. Screens: the bottom row and the prepare screen show locked slots with "通关 1-2 解锁";
#      a locked slot cannot be filled; the result that opened a slot says so and 编队 (KES-C-79: on home) opens the
#      prepare screen on it; the tavern's 放入援军 says the slot is locked. Drawn by the battle
#      scene with the layout probe (KES-C-52): the lock texts and the slot line stay inside
#      their frames.
#   5. Scripted runs (no hand stands for a real player): Bruno alone clears 1-1 and 1-2 with
#      走位 and 普通走位, standing still and parking never do, random swiping rarely does; the
#      pair on 1-3 / 1-4 and the three on 1-5 as players reach them. Prints C47_* lines for
#      docs/plans/C-47.md.
#   godot --headless --path game --script res://tests/c47_slots.gd
const Unlocks = preload("res://src/meta/unlocks.gd")
const BattleFlow = preload("res://src/ui/battle_flow.gd")
const BattleSim = preload("res://src/battle/battle_sim.gd")
const Content = preload("res://src/battle/battle_content.gd")
const TeamRules = preload("res://src/meta/team_rules.gd")
const RosterState = preload("res://src/meta/roster_state.gd")
const Profile = preload("res://src/meta/profile.gd")
const SaveStore = preload("res://src/meta/save_store.gd")
const Tavern = preload("res://src/meta/tavern.gd")
const TavernFlow = preload("res://src/meta/tavern_flow.gd")
const Play = preload("res://tests/lib/c39_play.gd")
const ROOT := "user://c47_test"
const SEEDS := [1, 2, 3, 4, 5, 6]
const DELAYS := [0, 9, 18]
var failures := 0
var data: Dictionary
var cfg: Dictionary

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    Unlocks.all_open = true      # KES-C-80: every feature open, no intros (tests/c80_unlocks.gd checks the opening)
    run.call_deferred()

func run():
    data = Content.load_all()
    cfg = SaveStore.load_config()
    test_rules()
    test_profile()
    test_migration()
    test_flow()
    test_tavern()
    await test_view()
    test_runs()
    wipe(ROOT)
    print("C47_SLOTS failures=", failures)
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
    var d := ROOT.path_join("%s_%d" % [name, OS.get_process_id()])
    wipe(d)
    DirAccess.make_dir_recursive_absolute(d)
    return d

func team(lead, a = null, b = null) -> Dictionary:
    return {"lead": lead, "aids": [a, b]}

func won(ids: Array) -> Callable:
    return func(id): return ids.has(id)

# ---- 1. rules ----

func test_rules():
    check(TeamRules.unlock_stages(data) == ["", "pine_02", "pine_04"], "slot_unlock: lead from the start, 1-2, 1-4")
    check(TeamRules.open_count(data, won([])) == 1, "nothing won: the lead slot only")
    check(TeamRules.open_count(data, won(["pine_01"])) == 1, "1-1 opens nothing")
    check(TeamRules.open_count(data, won(["pine_01", "pine_02"])) == 2, "1-2 opens the second slot")
    check(TeamRules.open_count(data, won(["pine_01", "pine_02", "pine_03", "pine_04"])) == 3, "1-4 opens the third")
    check(TeamRules.fit(team("bruno", "penny", "nick"), 1) == team("bruno"), "fit into 1: the lead alone")
    check(TeamRules.fit(team("bruno", "penny", "nick"), 2) == team("bruno", "penny"), "fit into 2: the right aid leaves")
    check(TeamRules.fit(team("bruno", null, "nick"), 2) == team("bruno", "nick"), "fit into 2: a right aid moves left")
    check(TeamRules.fit(team("bruno", null, "nick"), 3) == team("bruno", "nick"), "fit into 3: aids packed left")
    var rs := RosterState.new(data)
    rs.open_slots = 1
    var r := TeamRules.validate(team("bruno", "penny"), rs, data)
    check(not r.ok and r.code == "locked" and r.hero == "penny", "a hero in a locked slot is refused")
    check(TeamRules.validate(team("bruno"), rs, data).ok, "the lead alone is fine")
    check(not rs.set_team(team("bruno", null, "nick")).ok and rs.team == TeamRules.from_slots(TeamRules.slots(data.follow.team)),
        "a refused team leaves the roster as it was")
    rs.open_slots = 2
    check(TeamRules.validate(team("bruno", "penny"), rs, data).ok and TeamRules.validate(team("bruno", null, "nick"), rs, data).code == "locked",
        "two slots: left aid fine, right aid locked")
    check(TeamRules.validate(team("bruno", "penny", "nick"), null, data).ok, "the battle sim checks no locks")
    # KES-C-59: no shared HP base any more; the team's HP is the fielded heroes' own bars.
    var hp := []
    for t in [team("bruno"), team("bruno", "penny"), team("bruno", "penny", "nick")]:
        hp.append(BattleSim.new(data, "pine_01", {"team": t}).max_hp)
    check(hp == [160, 260, 355] and not data.battle.has("team_hp_by_heroes"), "HP follows the fielded heroes (%s)" % [hp])

# ---- 2. profile ----

func run_of(stage: String, outcome: String) -> Dictionary:
    return {"stage": stage, "outcome": outcome, "gold": 10, "xp": 5, "stars": {"clear": outcome == "victory"}, "drops": []}

func test_profile():
    var b := Profile.fresh(data, cfg, "p-c47")
    check(b.schema == Profile.SCHEMA and b.team_slots == 1 and b.team == team("bruno"), "new profile: Bruno alone, one slot")
    check(Profile.check(b) == "", "new profile passes the check")
    var s := Profile.settle(b, "r1", run_of("pine_01", "victory"), "twin", cfg, data)
    check(s.body.team_slots == 1 and s.receipt.slots == 0, "1-1 first clear: no slot")
    s = Profile.settle(s.body, "r2", run_of("pine_02", "defeat"), "fuse", cfg, data)
    check(s.body.team_slots == 1 and s.receipt.slots == 0, "a 1-2 defeat opens nothing")
    s = Profile.settle(s.body, "r3", run_of("pine_02", "victory"), "fuse", cfg, data)
    check(s.body.team_slots == 2 and s.receipt.slots == 2, "1-2 first clear opens the second slot")
    check(s.body.team == team("bruno", "penny") and s.receipt.slot_hero == "penny", "the first fieldable hero not in the team joins it")
    var again := Profile.settle(s.body, "r3", run_of("pine_02", "victory"), "fuse", cfg, data)
    check(again.duplicate and again.receipt.slots == 2 and again.body.team_slots == 2, "the same run booked twice: same receipt")
    s = Profile.settle(s.body, "r4", run_of("pine_02", "victory"), "fuse", cfg, data)
    check(s.body.team_slots == 2 and s.receipt.slots == 0, "a 1-2 replay opens nothing more")
    var mine: Dictionary = s.body.duplicate(true)
    mine.heroes.owned["astra"] = {"stars": 1}
    s = Profile.settle(mine, "r5", run_of("pine_04", "victory"), "", cfg, data)
    check(s.body.team_slots == 3 and s.receipt.slots == 3, "1-4 first clear opens the third slot")
    check(s.body.team == team("bruno", "penny", "astra") and s.receipt.slot_hero == "astra", "an owned hero goes before a loaned one")
    var full: Dictionary = Profile.fresh(data, cfg, "p-full")
    full.team = team("bruno", "nick")
    full.stages["pine_02"] = {"stars": {"clear": true, "hp": false, "time": false}, "first": true}
    full.team_slots = 2
    full.heroes.loans = {}
    var none := Profile.settle(full, "r6", run_of("pine_04", "victory"), "", cfg, data)
    check(none.body.team_slots == 3 and none.receipt.slot_hero == "" and none.body.team == team("bruno", "nick"), "nobody left to field: the slot stays empty")
    var k6: Dictionary = s.body.duplicate(true)
    k6.stages.erase("pine_04")
    check(Profile.slot_count(k6, data) == 3, "slots never close (a stage record gone keeps them)")
    var bad: Dictionary = s.body.duplicate(true)
    bad.team_slots = 4
    check(Profile.check(bad) == "team_slots", "more than three slots is a damaged save")
    bad.team_slots = 0
    check(Profile.check(bad) == "team_slots", "no slot is a damaged save")
    var no_data := Profile.settle(Profile.fresh(data, cfg, "p"), "r9", run_of("pine_02", "victory"), "", cfg)
    check(no_data.body.team_slots == 1 and no_data.receipt.slots == 0, "settle without content books no slot (K06a callers)")

# ---- 3. migration ----

# A schema 5 body (C-33): the full follow.json team, no team_slots.
func v5_body(stages: Dictionary) -> Dictionary:
    var b := Profile.fresh(data, cfg, "p-v5")
    b.erase("team_slots")
    b.schema = 5
    b.rev = 21
    b.team = team("bruno", "penny", "nick")
    b.heroes = {"owned": {"bruno": {"stars": 1}, "astra": {"stars": 2}}, "loans": {"penny": "tutorial", "nick": "tutorial"}}
    b.gear = {"stock": {"twin": [1, 0, 0, 0, 0], "edge": [0, 2, 0, 0, 0]}, "equipped": {"weapon": "edge", "armor": "", "badge": "twin"}}
    b.wallet = {"coins": 777, "scrap": 13, "blue": 21}
    b.level = 4
    b.xp = 55
    b.talents = {"strike": 1, "cast": 1}
    b.talent_refund = 1
    b.tavern = {"pity": {"blue": {"miss_high": 2, "miss_ur": 30}}, "universal": {"SR": 0, "SSR": 1, "UR": 0}, "orders": [], "placed": []}
    b.stages = stages
    return b

func cleared(ids: Array) -> Dictionary:
    var st := {}
    for id in ids:
        st[id] = {"stars": {"clear": true, "hp": false, "time": false}, "first": true}
    return st

func test_migration():
    var cases := [
        [[], 1, team("bruno")],
        [["pine_01"], 1, team("bruno")],
        [["pine_01", "pine_02"], 2, team("bruno", "penny")],
        [["pine_01", "pine_02", "pine_03"], 2, team("bruno", "penny")],
        [["pine_01", "pine_02", "pine_03", "pine_04"], 3, team("bruno", "penny", "nick")],
        [["pine_01", "pine_02", "pine_03", "pine_04", "pine_05"], 3, team("bruno", "penny", "nick")],
    ]
    for c in cases:
        var v5 := v5_body(cleared(c[0]))
        var m := Profile.migrate(v5, data, "p")
        var b: Dictionary = m.body
        check(m.ok and m.from == 5 and b.schema == Profile.SCHEMA and b.team_slots == c[1] and b.team == c[2],
            "5 -> 6 with %s won: %d slots, team %s (got %s %s)" % [c[0], c[1], c[2], b.get("team_slots"), b.get("team")])
        # KES-C-60 (schema 7): the old slots go onto the lead, the stock stays as it was; KES-C-77
        # (schema 8): the old tree is kept aside (talents_v7), its refund points stay.
        check(b.heroes == v5.heroes and b.gear.stock == v5.gear.stock and b.gear.worn.bruno.weapon == {"id": "edge", "q": 1} and b.wallet == v5.wallet and b.talents_v7 == v5.talents
            and b.talent_refund == v5.talent_refund and b.tavern == v5.tavern and b.level == 4 and b.xp == 55 and b.stages == v5.stages,
            "5 -> 6 keeps heroes, gear, coins, tickets, talents, the tavern and the stages")
        check(Profile.check(b) == "", "migrated body passes the check")
    # A right aid alone moves left; a clear star without the first flag still counts as won.
    var v := v5_body({"pine_02": {"stars": {"clear": true, "hp": false, "time": false}, "first": false}})
    v.team = team("bruno", null, "nick")
    check(Profile.migrate(v, data, "p").body.team == team("bruno", "nick") and Profile.migrate(v, data, "p").body.team_slots == 2,
        "a won 1-2 (clear star) opens the slot, the right aid moves into it")
    var old := v5_body(cleared(["pine_01"]))
    old.stages["pine_02"] = {"stars": {"clear": false, "hp": false, "time": false}, "first": false}
    check(Profile.migrate(old, data, "p").body.team_slots == 1, "a 1-2 tried but not won opens nothing")
    # Older schemas go all the way (schema 4 without gear stock, 2 without levels).
    var v4 := v5_body(cleared(["pine_01", "pine_02"]))
    v4.schema = 4
    v4.gear = {"owned": ["twin"], "equipped": {"weapon": "", "armor": "", "badge": "twin"}}
    var m4 := Profile.migrate(v4, data, "p")
    check(m4.ok and m4.body.schema == Profile.SCHEMA and m4.body.team_slots == 2 and Profile.check(m4.body) == "", "4 -> 6: slots from the won stages")
    # On disk: the game opens a schema 5 file of a player who had won 1-1 to 1-3.
    var dir := fresh_dir("v5")
    var v5 := v5_body(cleared(["pine_01", "pine_02", "pine_03"]))
    var raw := SaveStore.new(dir).encode(v5)
    var w := FileAccess.open(dir.path_join("profile.sav"), FileAccess.WRITE)
    w.store_string(raw)
    w.close()
    var f = BattleFlow.new(data, {}, ROOT.path_join("settings.cfg"), dir)
    check(f.save_notice == "" and f.profile.schema == Profile.SCHEMA and f.profile.rev == 22 and f.profile.team_slots == 2, "the game opens the old file (rev 22, 2 slots)")
    check(f.roster.team == team("bruno", "penny") and f.sim.heroes.size() == 2, "first battle fields the fitted team")
    check(f.coins() == 777 and f.tickets() == 21 and f.profile.heroes.owned.has("astra") and f.profile.gear.stock.edge == [0, 2, 0, 0, 0]
        and f.profile.talents_v7 == v5.talents, "coins, tickets, heroes, gear and the old talents kept")
    check(FileAccess.get_file_as_string(dir.path_join("profile.schema5")) == raw, "original schema 5 file kept once")
    check(f.campaign.cleared("pine_03") and f.campaign.unlocked("pine_04"), "the map keeps the won stages")
    # Winning 1-4 in that game opens the third slot.
    f.new_run("pine_04")
    f.sim.team_hp = f.sim.max_hp
    f.sim._finish("victory", "clear")
    f.step()
    check(f.profile.team_slots == 3 and f.result_model().slot_line != "" and f.roster.open_slots == 3, "1-4 win opens the third slot")
    var g = BattleFlow.new(data, {}, ROOT.path_join("settings.cfg"), dir)
    check(g.profile.team_slots == 3 and g.save_notice == "", "the third slot survives a restart")
    wipe(dir)

# ---- 4. screens ----

func center(a: Array) -> Vector2:
    return Vector2(a[0] + a[2] * 0.5, a[1] + a[3] * 0.5)

func win(f):
    f.sim.team_hp = f.sim.max_hp
    f.sim._finish("victory", "clear")
    f.step()

func test_flow():
    var f = BattleFlow.new(data, {}, ROOT.path_join("settings.cfg"), "")
    check(f.roster.team == team("bruno") and f.roster.open_slots == 1 and f.sim.heroes.size() == 1, "new game: Bruno alone in 1-1")
    var av: Array = f.hud().avatars
    check(av.map(func(a): return a.hero) == ["", "bruno", ""] and av[0].locked and av[2].locked and not av[1].get("locked", false),
        "bottom row: both aid slots locked")
    win(f)
    check(f.result_model().slot_line == "" and f.profile.team_slots == 1, "1-1 win: no slot line")
    f.open_home()
    f.open_prepare()
    var m: Dictionary = f.prepare_model()
    check(m.slots[1].locked and m.slots[1].lock_text == "通关 1-2 解锁" and m.slots[2].lock_text == "通关 1-4 解锁"
        and not m.slots[0].locked and m.slots[0].lock_text == "", "prepare: aid slots locked with their stage")
    check(f.pick_slot == -1, "no slot picked when none just opened")
    check(f.press(center(f.ui.layout.prepare_slots.left), 1) == "locked" and f.notice == "通关 1-2 解锁" and f.pick_slot == -1,
        "tapping a locked slot says how it opens")
    check(f.tap_hero("penny") == "rejected" and f.notice == "空位通关 1-2 解锁，先点一个位置再换人" and f.draft == team("bruno"),
        "a hero with no open slot left is refused with the reason")
    check(f.tap_slot(0) == "slot:0" and f.tap_hero("astra") == "hero:astra" and f.draft == team("astra"), "the lead can still be swapped")
    check(f.tap_slot(0) == "slot:0" and f.tap_hero("bruno") == "hero:bruno", "and back")
    f.draft = team("bruno", "penny")
    check(f.start_team() == "rejected" and f.notice == "佩妮 所在的位置还没解锁" and f.roster.team == team("bruno"), "a locked team cannot start")
    f.overlay = "result"
    # 1-2 win opens the second slot: line, lit 换队, prepare opens on that slot.
    f.new_run("pine_02")
    win(f)
    var r: Dictionary = f.result_model()
    check(r.slot_line == "解锁第 2 个英雄位：佩妮 加入左援！回据点点「编队」调整" and f.profile.team_slots == 2 and f.roster.open_slots == 2,
        "1-2 first clear: the result says the second slot opened and who joined")
    check(f.roster.team == team("bruno", "penny") and f.profile.team == team("bruno", "penny"), "Penny is in the new slot")
    # KES-C-79: 回据点, 编队 has a red dot and opens on the new slot.
    check(f.press(f.result_buttons().home.get_center(), 1) == "home" and f.home_model().team_dot, "回据点: 编队 has the red dot")
    check(f.press(center(f.ui.layout.home_team), 1) == "team" and f.overlay == "prepare" and f.pick_slot == 1 and not f.home_model().team_dot,
        "编队 opens on the new slot, the dot goes")
    m = f.prepare_model()
    check(not m.slots[1].locked and m.slots[1].selected and m.slots[2].locked, "left slot open and picked, right still locked")
    check(f.tap_hero("nick") == "hero:nick" and f.draft == team("bruno", "nick"), "a tap puts another hero in the new slot")
    check(f.press(center(f.ui.layout.prepare_start), 1) == "start" and f.roster.team == team("bruno", "nick")
        and f.profile.team == team("bruno", "nick") and f.sim.heroes.size() == 2, "出战 fields the pair")
    av = f.hud().avatars
    check(av[0].hero == "nick" and av[2].locked, "bottom row: Nick left, right slot locked")
    # Replaying 1-2 opens nothing more: no line, prepare opens unpicked.
    win(f)
    check(f.result_model().slot_line == "", "a 1-2 replay: no slot line")
    f.open_home()
    f.open_prepare()
    check(f.pick_slot == -1, "prepare unpicked")
    f.overlay = "result"
    # 1-4 opens the right slot; the full team then plays.
    f.new_run("pine_04")
    win(f)
    check(f.result_model().slot_line == "解锁第 3 个英雄位：佩妮 加入右援！回据点点「编队」调整" and f.profile.team_slots == 3
        and f.roster.team == team("bruno", "nick", "penny"), "1-4 first clear opens the third slot, Penny joins")
    f.open_home()
    f.open_prepare()
    check(f.pick_slot == 2 and f.tap_hero("astra") == "hero:astra" and f.start_team() == "start"
        and f.roster.team == team("bruno", "nick", "astra") and f.sim.heroes.size() == 3, "the right slot changed: three heroes")
    # A tavern trial run (dev test pool) never shows locks or slot lines.
    f.trial = true
    check(not f.avatars().any(func(a): return a.get("locked", false)) and f.new_slot() == -1, "trial: no locks shown")
    f.trial = false

func frame(view):
    view.queue_redraw()
    await process_frame
    await process_frame

# Probe items (texts, icons) drawn over the overlay layer whose centre lies in r.
func items_in(view, r: Rect2) -> Array:
    return view.ui_boxes.slice(view.ui_overlay_from).filter(func(b): return b.kind != "frame" and r.has_point(b.rect.get_center()))

func test_view():
    var view = load("res://scenes/battle.tscn").instantiate()
    view.manual = true
    view.save_dir = ""
    view.settings_path = ROOT.path_join("view_settings.cfg")
    root.add_child(view)
    var f = view.flow
    view.ui_probe = true
    # KES-C-48 home: the team shows the two locked slots with their stage.
    check(f.overlay == "home", "the game opens on home")
    var hm: Array = f.home_model().team
    check(hm.map(func(h): return h.get("locked", false)) == [true, false, true] and hm[0].lock_text == "通关 1-2 解锁"
        and hm[2].lock_text == "通关 1-4 解锁", "home: aid slots locked with their stage")
    await frame(view)
    # KES-C-79: a locked card is dashed with the padlock and the stage code ("1-2").
    for key in ["left", "right"]:
        var r := BattleFlow.rect(f.ui.layout.home_heroes[key])
        var want: String = "1-2" if key == "left" else "1-4"
        var got: Array = items_in(view, r).filter(func(b): return b.kind == "text" and str(b.s) == want)
        check(got.size() == 1 and r.grow(-4).encloses(got[0].rect), "home: %s slot stage inside its card (%s)" % [key, got])
        check(items_in(view, r).any(func(b): return b.kind == "icon" and b.name == "icon_lock"), "home: %s slot padlock" % key)
    f.home_go()
    await frame(view)
    check(view.draw_count > 0 and f.overlay == "", "battle drawn with Bruno alone and two locked slots")
    win(f)
    f.open_home()
    f.open_prepare()
    await frame(view)
    for key in ["left", "right"]:
        var r := BattleFlow.rect(f.ui.layout.prepare_slots[key])
        var got := items_in(view, r)
        var want: String = "1-2" if key == "left" else "1-4"     # KES-C-79: the lock and the stage code
        var text: Array = got.filter(func(b): return b.kind == "text" and str(b.s) == want)
        var lock: Array = got.filter(func(b): return b.kind == "icon" and b.name == "icon_lock")
        check(text.size() == 1 and r.grow(-4).encloses(text[0].rect), "prepare: %s slot lock text inside its card (%s)" % [key, text])
        check(lock.size() == 1 and r.encloses(lock[0].rect), "prepare: %s slot padlock inside its card" % key)
    f.overlay = "result"
    f.new_run("pine_02")
    win(f)
    await frame(view)
    var panel := BattleFlow.rect(f.ui.layout.result_panel)
    var line: Array = view.ui_boxes.slice(view.ui_overlay_from).filter(func(b): return b.kind == "text" and str(b.s) == f.result_model().slot_line)
    check(line.size() == 1 and panel.encloses(line[0].rect) and line[0].rect.end.y < BattleFlow.rect(f.ui.layout.result_main).position.y,
        "result: the slot line inside the panel, above the buttons")
    f.press(f.result_buttons().home.get_center(), 1)
    f.press(f.layout("home_team").get_center(), 1)
    await frame(view)
    check(f.overlay == "prepare" and view.draw_count > 0, "prepare drawn with the new slot picked")
    view.free()

func test_tavern():
    var b := Profile.fresh(data, cfg, "p-tavern")
    b.heroes.owned["astra"] = {"stars": 1}
    var t = TavernFlow.new(data, Content.read("tavern"), {}, b, func(x): return {"ok": true, "body": x})
    t.order = {"items": [{"hero": "astra", "tier": "UR", "kind": "new"}]}
    t.detail_index = 0
    check(t.roster().open_slots == 1, "tavern roster takes the profile's slots")
    check(t.place("aid") == "locked" and t.notice == "援军位通关 1-2 后解锁" and t.body.team == team("bruno"), "放入援军 with no aid slot: locked")
    check(t.place("lead") == "placed_lead" and t.body.team == team("astra"), "替换主将 still works")
    var b2 := Profile.fresh(data, cfg, "p-tavern2")
    b2.heroes.owned["astra"] = {"stars": 1}
    b2.team_slots = 2
    b2.team = team("bruno", "penny")
    var t2 = TavernFlow.new(data, Content.read("tavern"), {}, b2, func(x): return {"ok": true, "body": x})
    t2.order = {"items": [{"hero": "astra", "tier": "UR", "kind": "new"}]}
    t2.detail_index = 0
    check(t2.place("aid") == "placed_aid" and t2.body.team == team("bruno", "astra"), "two slots, left full: the left aid is replaced")
    check(Tavern.place(team("bruno"), "astra", "aid", 2) == team("bruno", "astra"), "two slots, left empty: into the left")
    check(Tavern.place(team("bruno", "penny", "nick"), "astra", "aid") == team("bruno", "penny", "astra"), "three slots: right aid replaced as before")

# ---- 5. scripted runs ----

func rate(rows: Array) -> float:
    return float(rows.filter(func(r): return r.outcome == "victory").size()) / maxf(1.0, rows.size())

func mean(rows: Array, key: String) -> float:
    var xs := rows.filter(func(r): return r.outcome == "victory")
    var t := 0.0
    for r in xs:
        t += float(r[key]) if key != "hp" else float(r.hp) / float(r.max_hp)
    return t / maxf(1.0, xs.size())

func runs(stage: String, style: String, seeds: Array, delays: Array = [0], t: Dictionary = {}) -> Array:
    var out: Array = []
    for sd in seeds:
        for d in delays:
            var o := {"style": style, "seed": sd, "seen": d}
            if not t.is_empty():
                o["opts"] = {"team": t}
            out.append(Play.play(stage, o))
    return out

func line(stage: String, n: int, style: String, rows: Array):
    var lost := {}
    for r in rows:
        if r.outcome != "victory":
            lost[r.reason] = int(lost.get(r.reason, 0)) + 1
    print("C47_RUN %s heroes=%d %s wins=%d/%d avg_win_time=%.1fs avg_win_hp=%.0f%% avg_kills=%.1f losses=%s" % [stage, n, style,
        rows.filter(func(r): return r.outcome == "victory").size(), rows.size(), mean(rows, "time"), mean(rows, "hp") * 100,
        rows.reduce(func(a, r): return a + float(r.kills), 0.0) / maxf(1.0, rows.size()), lost])

func test_runs():
    for id in ["pine_01", "pine_02"]:
        var st: Dictionary = Content.find_stage(data.battle, id)
        check(Play.team_size(Play.stage_team(id, data)) == 1, "%s is reached with Bruno alone" % id)
        var still := runs(id, "still", [1])
        var park := runs(id, "park", [1])
        var rnd := runs(id, "random", SEEDS)
        var cas := runs(id, "casual", SEEDS)
        var act := runs(id, "active", [1, 2], DELAYS)
        for k in [["still", still], ["park", park], ["random", rnd], ["casual", cas], ["active", act]]:
            line(id, 1, k[0], k[1])
        check(rate(still) == 0.0 and rate(park) == 0.0, "%s alone: standing still and parking never clear" % id)
        check(rate(act) == 1.0, "%s alone: walking the squad clears it every time (%.2f)" % [id, rate(act)])
        check(rate(cas) >= 0.83, "%s alone: plain walking clears it (%.2f)" % [id, rate(cas)])
        check(rate(rnd) <= 0.34, "%s alone: random swiping rarely clears (%.2f)" % [id, rate(rnd)])
        check(mean(act, "time") < float(Play.JUDGE_SEC[id]) * 0.8, "%s alone: walking has time to spare (%.1f of %d s)" % [id, mean(act, "time"), int(Play.JUDGE_SEC[id])])
        # The same stage replayed with the full team once the slots are open: easier, as growth should be.
        var full := runs(id, "active", [1, 2], DELAYS, data.follow.team)
        line(id, 3, "active", full)
        check(mean(full, "time") < mean(act, "time"), "%s: three heroes clear it faster than one" % id)
    # Later stages with the team a player has on reaching them (pair on 1-3 / 1-4, three on 1-5).
    for id in ["pine_03", "pine_04", "pine_05"]:
        var t: Dictionary = Play.stage_team(id, data)
        var act := runs(id, "active", [1, 2], DELAYS)
        line(id, Play.team_size(t), "active", act)
        check(Play.team_size(t) == (3 if id == "pine_05" else 2), "%s is reached with %d heroes" % [id, Play.team_size(t)])
        check(rate(act) >= 0.5, "%s: the team a player has can clear it (%.2f)" % [id, rate(act)])

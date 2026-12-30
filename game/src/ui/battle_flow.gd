extends RefCounted
# K03b 1-1 flow: owns one BattleSim run plus its RallyInput, the HUD overlays and their
# touch routing. No Node access, so headless tests drive it with screen positions.
# K05a: the run's stage is stage_id; a victory offers "下一关" when ui.json stage_order has a
# later stage (1-1 -> 1-2). Retry replays the same stage.
# K05b: 1-3 joins stage_order; every result judges the three stage stars and records them
# in a session Campaign (best kept per item); "选关" on the result opens the campaign map,
# where a stage can be started once the stage before it has been won.
#
# Overlays: "" (fighting), "pause", "confirm" (retry or quit from pause), "choice"
# (wave 2 pick), "result", "map" (K05b stage select, opened from the result) and "prepare"
# (K04 team change before the next battle, opened from the result). Any overlay swallows
# touches that miss its buttons, so a press on a panel never moves the squad. The pause
# button wins even while another finger steers (docs/02). The view only draws
# hud()/result_model()/prepare_model()/map_model() and forwards input.
# The team cannot change during a battle; a new team starts a fresh run.
# K03d: the pause panel's sound toggle is kept in a ConfigFile (settings_path), so it
# survives a restart.
# K06a: the profile (team, coins, XP, first clears, best stars, settlement ledger) is kept
# by SaveStore under save_dir (BattleFlow.new(..., "") keeps it in memory for tests).
# Each run gets a run_id; the result books it once (Profile.settle), the first clear badge
# once per stage. Retry or quit from the pause panel settle the run as a defeat that keeps
# kill and wave gold, as the confirm text says. A failed write keeps the live state, shows
# a line on the result and is tried again before the next run. A damaged or newer save
# opens the "notice" overlay before the first battle.
# K06b: each run starts with the profile's loadout (equipped gear, talents, team level) and
# a loot seed from its run_id; the result books the drops. "成长" on the result opens the "grow" overlay: level up, forge,
# equip into the three slots, talent ranks and their reset. Every spend is one Progression
# transaction with its own request ID, applied and saved in one commit; a rejection keeps
# the profile and shows why. Changes apply from the next run.
# KES-C-99 (PM C-99#6): the new gear (design KES-C-95 v2, plan A) sits behind gear.json enabled,
# off by default; off, everything here is as before. On (kit_on()): no loot in battle, no badge,
# no forging, merging, dismantling or 工坊; a victory's chest is booked with the settlement, the
# result lists its items, the hero page's 装备 segment shows the kit (kit_gear_model(), at the end of this file).
# C-33: drops keep every copy (white), repeats included. "工坊" on the growth screen opens
# the "workshop" overlay: a grid of the four normal templates by the five qualities; tap a
# cell, then 合成 (three copies -> one a quality higher, scrap fee) or 拆解 (one copy ->
# scrap). Same transaction and save rules as the growth screen.
# KES-C-34: the grow overlay shows one card per talent wing; a card or "天赋树" opens the
# "tree" overlay (KES-C-79: from the 天赋 tab; the grow overlay is gone).
# KES-C-77 (plan A 三翼星盘, KES-C-73 design): the tree is the root 远征旗 and 24 nodes laid out
# as a net (ui.json tree_nodes); a tap selects a cell, the button under its description lights
# it or adds a rank; "重置" asks in a confirm box, then darkens the tree for coins (or free, the
# migration's free reset). Top: points spent / total and a bar, each wing's points by it.
# K07b (KES-C-35): the map's "酒馆" opens the formal tavern overlay ("tavern",
# src/meta/tavern_flow.gd with data/recruit.json) on this flow's profile: pulls spend the
# profile's recruitment tickets (earned by Profile.settle: victories, first clears, new stage
# stars), drawn heroes become owned and 替换主将 / 放入援军 changes the saved team. Every
# booked change is written with this flow's SaveStore (_tavern_commit) and the roster follows.
# K07: in development builds the map also has "测试池", the dev test pool
# (src/dev/dev_tavern.gd, loaded only if present; formal exports leave src/dev out, so the
# button is not there). It keeps its own test profile and never touches this flow's profile.
# Its "试玩" starts a trial run with the test team: same battle, but the result books nothing
# (no coins, XP, tickets, first clear, stars or unlocks) and offers no next stage.
# KES-C-32: on field stages a level-up opens the "levelup" overlay: three upgrade cards
# (levelup_model()); a card press picks it (press returns "pick:<id>") and the battle goes
# on, or the next queued level-up opens. Like every overlay it swallows other touches; the
# pause button and device back do nothing until a card is taken. hud() adds the run level
# and XP bar. KES-C-129: not on the chapter's dungeon stages (upgrades.json main_line false, so
# neither the panel nor the bar); there the kills level the heroes (src/battle/hero_xp.gd) and
# hud().hero_toasts holds a line per new level, the battle going on.
# KES-C-45: hud() carries the drag guide (guide_model(): on the first stage until it is
# first cleared, until the rally point has travelled drag_guide.drag_px, and again after
# idle_sec without moving). The result's headline names a defeat's reason in big type
# ("全队倒下", "主动退出"). KES-C-66: no time limit, so no last-seconds countdown; the top
# timer counts the battle time up (hud().timer) and star_ok says the time star is still in
# reach; the confirm panel's note says a quit or retry during the boss death show
# books the victory, as the sim does.
# KES-C-52: when the whole team falls (defeat, reason "hp") the run is booked at once but the
# result panel waits ui.json wipe_result_delay_sec of real time in the "falling" overlay, so
# the heroes' down animation plays out first. "falling" draws no panel and swallows every
# touch, back press and focus loss; time-outs, quitting and victories open the result at once.
# KES-C-47: the profile's team_slots limit the team (roster.open_slots). A locked slot on
# the prepare screen says which stage opens it ("通关 1-2 解锁") and the bottom row shows it
# locked; a result whose first clear opened a slot has slot_line (the hero Profile.settle put
# in it) and the 换队 button lit, and the prepare screen then opens with that slot picked.
# KES-C-48: the "home" overlay (home_model()): team, shared gear, level, coins and tickets,
# with 出战 (the first unlocked stage not yet won), 选关, 编队, 成长和装备, 天赋, 酒馆 and
# 设置 (the "settings" overlay: the pause panel's switches). The view opens it at start
# (open_home()); every result has 回主页, and device back on a result goes home as well. The
# map, prepare and grow screens return to where they were opened from (KES-C-79: replaced by
# one layer up, see below; the growth screen is gone).
# KES-C-60 each hero's own gear: the "hero" overlay (hero_model()) is the hero page, opened
# from a hero's gear on home or from a hero card on the growth screen. Tabs pick one of the
# heroes the profile can field; its three slots (tap: take off), the seven templates (tap:
# put on the best copy there is, a free one first, else taken off another hero; tap what it
# wears: take it off) and 一键换装 (Progression.auto_equip: free copies and those of heroes
# outside the team). Changes are saved at once and apply from the next run. Home shows each
# fielded hero's three slots under its card; the growth screen's gear cards only forge (tap
# once to read, again to forge another copy).
# KES-C-79 UI framework (C-72 plan A, docs/05 "KES-C-79"): four layers. L0 "home" (据点):
# resources, the chapter card (选关), the team (hero card: its hero page; 编队), 出战 and the
# fixed tab bar 英雄 / 天赋 / 据点 / 酒馆 / 图鉴. L1 pages, each with the same header (返回, icon
# and name, the resources the page spends): "map" (pick a stage, 出战), "hero" (stars, stats,
# three slots, the bag; the detail area's one action puts on, takes off or forges; 工坊 and
# 一键换装; replaces the growth screen), "tree" (KES-C-77's tree: a tap selects, the button
# under the description lights; 重置 in the header asks first), "tavern", "codex" and "prepare". L2: "workshop" (from the hero page) and the tavern's
# records. L3 popups: "level" (expedition level up, from the level badge), "settings" and
# the tree's reset confirm (tree_confirm, KES-C-77). 返回 and device back always go one layer up (L1 -> home, L2 -> its L1), never
# by where a page was opened from. The result has one main button (下一关, else 重试), 重试 and
# 回据点. A slot the result opened puts a red dot on 编队 until the prepare screen is opened.
# KES-C-71: the 图鉴 tab opens "codex" (bestiary_model()): one tile per data/bestiary.json
# entry, the enemies the profile has met (Profile bestiary) with their sprite and name, the
# others as a silhouette and "？？？"; tapping a tile shows it in the detail panel (sprite, name,
# 小怪 / 首领, the stages it appears in, description, how to beat it). 返回 and device back go home.
# KES-C-64 control: "stick" (floating joystick anywhere on the field, the default from ui.json
# control_default) or "finger" (K02 finger follow). The pause panel and 设置 both have the
# 操控 switch, saved in settings.cfg [input] control. key_dir(): arrow keys / WASD from the
# view move the rally point in either mode while no finger steers. Buttons and panels are
# tested before the field, so a press on them never opens the stick.
# KES-C-103 集合 (ui.json huddle, battle.json huddle): a round button in a lower corner of the
# battle (huddle_model()), shown once the profile has ui.json huddle.min_slots team slots open
# (first clear of 1-2) and in tavern trials. A press inside its circle never opens the stick:
# it calls the huddle ("huddle") or, on cooldown or with one hero standing, does nothing
# ("huddle_wait"). 设置 moves it to the lower left (settings.cfg [input] huddle_side). The first
# battle that shows it starts with the one-time guide (huddle_guide_model(): the screen dimmed
# but a spotlight on the button, 点这里队伍靠拢). The battle does not stop for it: the first press
# anywhere ends it and still does what it does (on the button: the huddle), else it ends after
# ui.json huddle.guide_sec of battle time; either way it is over for good (settings.cfg [guide]
# huddle).
const BattleSim = preload("res://src/battle/battle_sim.gd")
const DungeonSim = preload("res://src/battle/dungeon_sim.gd")   # KES-C-116 the chapter's dungeon stages
const Upgrades = preload("res://src/battle/upgrades.gd")
const RallyInput = preload("res://src/battle/rally_input.gd")
const Content = preload("res://src/battle/battle_content.gd")
const RosterState = preload("res://src/meta/roster_state.gd")
const TeamRules = preload("res://src/meta/team_rules.gd")
const Campaign = preload("res://src/meta/campaign.gd")
const Profile = preload("res://src/meta/profile.gd")
const SaveStore = preload("res://src/meta/save_store.gd")
const Progression = preload("res://src/meta/progression.gd")
const Gear = preload("res://src/meta/gear.gd")      # KES-C-99 new gear (behind gear.json enabled)
const TavernFlow = preload("res://src/meta/tavern_flow.gd")
const Bestiary = preload("res://src/meta/bestiary.gd")
const Unlocks = preload("res://src/meta/unlocks.gd")
const Heroes = preload("res://src/meta/heroes.gd")      # KES-C-101
const KitPages = preload("res://src/ui/kit_pages.gd")   # KES-C-100 gear screens (new gear on)
const Showcase = preload("res://src/meta/showcase.gd")  # KES-C-122: hero arrival show
const Nightmare = preload("res://src/battle/nightmare.gd")  # KES-C-142 噩梦
const SLOT_KEYS := ["lead", "left", "right"]
const SETTINGS_PATH := "user://settings.cfg"
const SAVE_DIR := "user://save"
const DEV_TAVERN_PATH := "res://src/dev/dev_tavern.gd"
const HUDDLE_SIDES := ["right", "left"]

var data: Dictionary
var ui: Dictionary
var sim
var input
var overlay := ""
var confirm_action := ""          # "retry" or "quit" while overlay == "confirm"
var lift_mode := true
var control := "stick"            # KES-C-64: "stick" | "finger", settings.cfg [input] control
var huddle_side := "right"        # KES-C-103: "right" | "left", settings.cfg [input] huddle_side
var huddle_seen := false          # KES-C-103: the one-time 集合 guide has run, settings.cfg [guide] huddle
var huddle_guide := -1            # ... battle ticks it has shown this run, -1 when it is not up
var sfx_on := true
var music_level := 10             # KES-C-120 设置 volumes 0..ui.volume_max, settings.cfg [audio] music_level / sfx_level
var sfx_level := 10
var low_fx := false               # KES-C-37 low effects mode (pause panel), settings.cfg [video] low_fx
var auto_sell := "off"            # KES-C-139 结算时自动卖: a gear.json bag.auto_sell mode, settings.cfg [gear] auto_sell
var settings_path := SETTINGS_PATH
var stage_id := ""
var store                         # SaveStore (K06a)
var profile := {}                 # live profile body; the file holds the last committed rev
var save_notice := ""             # "" | recovered | reset | newer | team, shown once at start
var save_dirty := false           # the live profile has changes the last write did not keep
var run_id := ""
var receipt := {}                 # this run's ledger entry once settled
var runs := 0
var team_damage_by_unit := {}     # unit id -> damage taken this run (after shield)
var hero_names := {}              # hero id -> display name (roster.json)
var heroes_info := {}             # hero id -> roster.json entry
var roster                        # RosterState: owned heroes, loans, current team
var draft := {}                   # team being edited on the prepare screen
var pick_slot := -1               # selected slot index on the prepare screen, -1 none
var notice := ""                  # last rejection reason shown on the prepare screen
var campaign                      # session stars and unlocks (K05b)
var grow_notice := ""             # last growth result or rejection reason (K06b)
var grow_notice_ok := true
var ws_sel := {}                  # C-33 workshop: selected {id, q} cell, {} for none
var tree_focus := ""              # tree cell whose description the tree panel shows (KES-C-77: tap selects)
var tree_confirm := false         # KES-C-77: the reset confirm box is open over the tree
var last_op := {}                 # last Progression result, for tests
var dev_tavern_path := DEV_TAVERN_PATH   # "" hides the dev test pool (as in a formal build)
var tavern = null                 # the tavern flow last opened: formal or dev test pool
var formal_tavern = null          # formal tavern flow once opened (K07b)
var dev_tavern = null             # dev test pool flow once opened (K07)
var trial := false                # this run is a tavern trial: nothing is booked
var trial_team := {}
var map_chapter := 0              # KES-C-74: index of the chapter the map shows
var hero_sel := ""                # KES-C-60 hero page: the hero whose gear is shown
var hero_focus := ""              # ... the template whose effect the page describes (KES-C-99 kit: an item's uid)
var hero_slot_sel := ""           # ... KES-C-99 kit: the slot the bag cells are filtered to ("" all)
var map_sel := ""                 # KES-C-79 stage the map has picked for 出战
var map_mode := ""                # KES-C-142: "" the normal stages, "nightmare" their nightmare twins
var team_hint := -1               # KES-C-79 the slot a result opened (red dot on 编队 until the prepare screen opens), -1 none
var beast_sel := ""               # KES-C-71 codex: the entry the detail panel shows
var after_notice := ""            # overlay under the start notice once it is closed ("" | "home")
var intro_id := ""                # KES-C-80 the first-time intro on screen ("" none); queued in profile.intros until it ends
var intro_step := 0               # ... its current step
var _result := {}
var guide_moved := 0.0            # KES-C-45: rally point travel this run (drag guide)
var guide_idle := 0               # ticks since the rally point last moved
var _guide_prev := Vector2.ZERO
var _guide_tick := 0
var falling_left := 0.0           # KES-C-52: seconds until the result panel shows after a wipe
var kit                           # KES-C-100 KitPages: the paper doll, bag, market and chest screens (new gear on)
var dungeon_seed := 1             # KES-C-116: map seed of the current (or last) dungeon run
var next_seed := 1                # ... the seed the next new dungeon run takes (settings.cfg [dungeon] next_seed)
var _keep_seed := false           # ... 重试 plays the same map again
var show = null                   # KES-C-122: the gift hero's show over the result (Showcase), null when none

static func load_ui(path := "res://data/ui.json") -> Dictionary:
    var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
    assert(parsed is Dictionary, "cannot parse " + path)
    return parsed

static func rect(a: Array) -> Rect2:
    return Rect2(a[0], a[1], a[2], a[3])

func _init(content: Dictionary = {}, ui_cfg: Dictionary = {}, settings := SETTINGS_PATH, save_dir := ""):
    data = content if not content.is_empty() else Content.load_all()
    ui = ui_cfg if not ui_cfg.is_empty() else load_ui()
    lift_mode = bool(ui.lift_default)
    settings_path = settings
    sfx_on = bool(_settings().get_value("audio", "sfx_on", bool(ui.sfx_default)))
    music_level = _level(_settings().get_value("audio", "music_level", ui.get("music_level_default", 10)))
    sfx_level = _level(_settings().get_value("audio", "sfx_level", ui.get("sfx_level_default", 10)))
    low_fx = bool(_settings().get_value("video", "low_fx", bool(ui.get("low_fx_default", false))))
    control = str(_settings().get_value("input", "control", str(ui.get("control_default", RallyInput.STICK))))
    if not control in RallyInput.MODES:
        control = str(ui.get("control_default", RallyInput.STICK))
    var hcfg: Dictionary = ui.get("huddle", {})
    huddle_side = str(_settings().get_value("input", "huddle_side", str(hcfg.get("side", "right"))))
    if not huddle_side in HUDDLE_SIDES:
        huddle_side = str(hcfg.get("side", "right"))
    huddle_seen = bool(_settings().get_value("guide", "huddle", false))
    auto_sell = str(_settings().get_value("gear", "auto_sell", Gear.auto_sell_default(data)))
    if not auto_sell in Gear.auto_sell_ids(data):
        auto_sell = Gear.auto_sell_default(data)
    stage_id = str(ui.stage)
    next_seed = int(_settings().get_value("dungeon", "next_seed", int(data.get("dungeon", {}).get("first_seed", 1))))
    dungeon_seed = next_seed
    kit = KitPages.new(self)
    for h in data.roster:
        hero_names[h.id] = h.name
        heroes_info[h.id] = h
    roster = RosterState.new(data)
    campaign = Campaign.new(stage_order())
    campaign.gates = nightmare_gates()
    store = SaveStore.new(save_dir)
    var opened: Dictionary = store.open_profile(data, new_id.bind("p"))
    profile = opened.body
    save_notice = str(opened.notice)
    _apply_profile()
    new_run()
    if save_notice != "":
        overlay = "notice"

static func new_id(prefix: String) -> String:
    return prefix + "-" + Crypto.new().generate_random_bytes(8).hex_encode()

# Roster, team and campaign stars from the profile. A saved team that no longer passes
# TeamRules (content changed) falls back to the default team and says so.
func _apply_profile():
    _roster_from_profile()
    if not roster.set_team(profile.team).ok:
        var r: Dictionary = roster.set_team(TeamRules.fit(profile.team, roster.open_slots))
        if not r.ok:
            r = roster.set_team(TeamRules.fit(data.team.start.get("team", data.follow.team), roster.open_slots))
        profile = Profile.with_team(profile, roster.team)
        if save_notice == "":
            save_notice = "team"
        if not r.ok:
            push_warning("default team is not valid for the saved heroes")
    for id in profile.stages:
        campaign.best[id] = Profile.stars(profile, id)

# Owned heroes, loans and open slots (KES-C-47) from the live profile.
func _roster_from_profile():
    roster.owned = profile.heroes.owned.duplicate(true)
    roster.loans = profile.heroes.loans.duplicate(true)
    roster.open_slots = int(profile.get("team_slots", TeamRules.MAX_SLOTS))

# Writes the live profile as the next rev. False keeps save_dirty for a later try.
func save() -> bool:
    var w: Dictionary = store.commit(profile)
    if w.ok:
        profile = w.body
        save_dirty = false
    else:
        save_dirty = true
    return w.ok

func coins() -> int:
    return int(profile.wallet.coins)

# KES-C-101: XP is each hero's own (Heroes); the old shared expedition XP is gone.
func hero_level(id: String) -> int:
    return Heroes.level(profile, id, data)

# Some owned hero has a free talent point (the 天赋 tab's red dot).
func points_waiting() -> bool:
    for id in tree_heroes():
        if Heroes.points_free(Heroes.entry(profile, str(id), data), data, str(id)) > 0:
            return true
    return false

# The skills a hero fights with, in slot (priority) order, as names.
func slot_names(id: String) -> Array:
    return Heroes.equipped(Heroes.entry(profile, id, data), data, id).map(func(sk): return skill_name(str(sk)))

func layout(key: String) -> Rect2:
    return rect(ui.layout[key])

func text(key: String) -> String:
    return str(ui.text[key])

# True while the profile has not yet booked the stage's first clear reward.
func first_clear_open(id := "") -> bool:
    return not Profile.first_done(profile, id if id != "" else stage_id)

# t: a tavern trial team ({} for a normal run with the profile's team).
func new_run(id := "", t: Dictionary = {}):
    if id != "":
        stage_id = id
    if save_dirty:
        save()
    trial = not t.is_empty()
    trial_team = t.duplicate(true)
    _next_map()
    run_id = new_id("trial" if trial else "run")
    receipt = {}
    kit.new_run()
    var team: Dictionary = trial_team if trial else roster.team
    # K06b: talents and level apply to every team, a trial one included; KES-C-60: each fielded
    # hero brings the gear it wears.
    var opts: Dictionary = Progression.loadout(profile, data)
    # KES-C-129: a trial books no XP, so its kills give none either.
    opts.merge({"first_clear": first_clear_open() and not trial, "team": team, "seed": hash(run_id), "hero_xp": not trial}, true)
    # KES-C-140: an elite's item is rolled at its death on the settlement's stream (Gear.roll_drop).
    opts.merge({"profile_id": str(profile.get("profile_id", "")), "run_id": run_id}, true)
    sim = _new_sim(opts)
    input = RallyInput.new(sim, layout("field"))
    input.set_lift_mode(lift_mode)
    input.set_stick(ui.get("stick", {}))
    input.set_control(control)
    overlay = ""
    confirm_action = ""
    falling_left = 0.0
    team_damage_by_unit = {}
    _result = {}
    guide_moved = 0.0
    guide_idle = 0
    _guide_prev = sim.center
    _guide_tick = sim.tick_count
    runs += 1
    huddle_guide = 0 if huddle_guide_due() else -1

# KES-C-107 hook: the run's sim. KES-C-116: a stage with a dungeon block (battle.json, the
# chapter's stages) or a dungeon.json stage is a DungeonSim on this run's map seed.
func _new_sim(opts: Dictionary):
    if is_dungeon(stage_id):
        opts["dungeon_seed"] = dungeon_seed
        return DungeonSim.new(data, stage_id, opts)
    return BattleSim.new(data, stage_id, opts)

# KES-C-116: stage id is played as a dungeon (random map, the whole map to clear).
func is_dungeon(id: String) -> bool:
    return data.has("dungeon") and DungeonSim.is_dungeon_stage(data, id)

func dungeon_sim() -> bool:
    return sim != null and sim.get("map") != null and not sim.map.is_empty()

# A new dungeon run takes the next seed (kept in settings.cfg [dungeon] next_seed, so a restart
# goes on from there): every run from home, the map, 下一关 a new map; 重试 the same one.
func _next_map():
    if not is_dungeon(stage_id):
        _keep_seed = false
        return
    if not _keep_seed:
        dungeon_seed = next_seed
        next_seed += 1
        var c := _settings()
        c.set_value("dungeon", "next_seed", next_seed)
        c.save(settings_path)
    _keep_seed = false

# ---- time ----

# Advances the battle by real seconds (whole 60 Hz ticks inside the sim) unless a panel
# is open. Returns the drained sim events for the view's effects.
func advance(seconds: float) -> Array:
    if overlay == "tavern":
        tavern.advance(seconds)
    if showing():
        show.advance(seconds)
    if overlay == "falling":
        _fall(seconds)
    if overlay != "":
        return []
    sim.advance(seconds)
    return _after_step()

# One logic tick; used by headless tests for exact stepping.
func step() -> Array:
    if overlay == "falling":
        _fall(1.0 / float(sim.hz))
    if showing():
        show.advance(1.0 / float(sim.hz))
    if overlay != "":
        return []
    sim.step()
    return _after_step()

func _after_step() -> Array:
    _track_guide()
    if huddle_guide >= 0:
        huddle_guide += 1
        if huddle_guide >= sim.ticks(float(huddle_cfg().get("guide_sec", 5.0))):
            end_huddle_guide()
    var ev: Array = sim.drain_events()
    for e in ev:
        if e.type == "team_damage":
            team_damage_by_unit[e.unit] = int(team_damage_by_unit.get(e.unit, 0)) + int(e.damage)
        elif e.type == "pickup" and str(e.kind) == "gear" and kit_on() and not trial:
            # KES-C-140 (design KES-C-134 v2 section 5, plan R-A): an item better for a fielded hero than what
            # it wears names that hero (the float text's green ▲); only shown, nothing of the run changes.
            var who: String = kit.pick_better(e.get("item", {}))
            if who != "":
                e["better"] = who
                e["better_name"] = str(hero_names.get(who, who))
    if sim.outcome != "":
        _open_result()
    elif sim.levelup_pending():
        overlay = "levelup"
        input.clear()
    elif sim.choice_pending:
        overlay = "choice"
        input.clear()
    return ev

# KES-C-52: real seconds the result waits after this run ended (0: show it now). Capped at
# WIPE_DELAY_MAX like tools/verify.py, so a bad ui.json value cannot hold the input for long.
const WIPE_DELAY_MAX := 3.0
func result_delay() -> float:
    if sim.outcome == "defeat" and sim.end_reason == "hp":
        return clampf(float(ui.get("wipe_result_delay_sec", 0.0)), 0.0, WIPE_DELAY_MAX)
    return 0.0

func _fall(seconds: float):
    falling_left -= seconds
    if falling_left <= 1e-6:
        falling_left = 0.0
        overlay = "result"

func _open_result():
    if overlay == "result" or overlay == "falling":
        return
    falling_left = result_delay()
    overlay = "falling" if falling_left > 0.0 else "result"
    confirm_action = ""
    input.clear()
    var before: Dictionary = campaign.stars_of(stage_id)
    _settle()
    _start_gift_show()
    var best: Dictionary = before if trial else campaign.record(stage_id, rated_stars())
    _result = _build_result()
    _result.merge({"best_before": before, "best": best, "best_count": Campaign.count(best)}, true)

# Books the finished run once (run_id) and writes the profile. Opening the result again,
# the map and back, or a replayed settle all read the same receipt.
func _settle() -> Dictionary:
    if not receipt.is_empty():
        return receipt
    if trial:
        receipt = {"run": run_id, "stage": stage_id, "outcome": str(sim.outcome), "coins": 0, "xp": 0, "first": "",
            "first_key": "", "drops": [], "scrap": 0, "trial": true, "rated": feature_open("stars"), "unlocks": []}
        return receipt
    var s: Dictionary = Profile.settle(profile, run_id, sim.result(), str(sim.stage.get("reward", "")), store.cfg, data,
        {"auto_sell": Gear.auto_sell_q(data, auto_sell)})      # KES-C-139 结算时自动卖 (settings.cfg)
    receipt = s.receipt
    if not s.duplicate:
        profile = s.body
        _roster_from_profile()             # KES-C-101: a gift (佩妮, 尼克) joins the roster first
        roster.set_team(profile.team)      # KES-C-47: a hero may have joined the new slot
        if new_slot() >= 0:
            team_hint = new_slot()
        var gift := str(receipt.get("gift", ""))
        if gift != "" and Showcase.on(data) and not Unlocks.all_open:
            # KES-C-122: the gift's one-time 编队 guide goes first; it starts on 编队 itself, so the
            # 编队 feature's own intro (1-2: 新功能：编队, the same button) is folded into it.
            Showcase.queue_guide(profile, gift, data, true)
            profile.intros = profile.intros.filter(func(x): return x != "team")
        save()
    return receipt

# ---- KES-C-122: the gift hero's show over the result ----

# A first clear that gave a hero (team.json gifts) plays its show over the result panel; the
# panel is under it all along (the result's sound and booking are unchanged).
func _start_gift_show():
    show = null
    var gift := str(receipt.get("gift", ""))
    if trial or gift == "" or not Showcase.on(data):
        return
    show = Showcase.new(Showcase.cfg_of(data))
    show.start([Showcase.entry(data, Content.read("tavern"), gift, {"kind": "new"}, "gift")])

func showing() -> bool:
    return show != null and show.active() and overlay in ["result", "falling"]

# A press while the show is up: 跳过 ends it, anything else ends the card or goes on.
func _show_press(p: Vector2) -> String:
    if show.rect("skip").has_point(p):
        show.skip_all()
        return "show_skip"
    return "show_" + show.tap()

# KES-C-80: this run's stars as booked: before 关卡星章 opened only the clear star counts.
func rated_stars() -> Dictionary:
    var s: Dictionary = sim.stars()
    if bool(receipt.get("rated", true)):
        return s
    return {"clear": bool(s.get("clear", false)), "hp": false, "time": false}

# KES-C-45 drag guide bookkeeping: how far the rally point has gone and how long it stood.
func _track_guide():
    var d: float = sim.center.distance_to(_guide_prev)
    var n: int = sim.tick_count - _guide_tick
    _guide_prev = sim.center
    _guide_tick = sim.tick_count
    guide_moved += d
    guide_idle = 0 if d > 0.5 else guide_idle + n

# The drag guide while it should show, else {}: a hand from the squad toward the nearest
# enemy with a short line of text. Only on drag_guide.stage before its first clear, not in
# a tavern trial.
func guide_model() -> Dictionary:
    var g: Dictionary = ui.get("drag_guide", {})
    if g.is_empty() or trial or sim == null or sim.outcome != "" or stage_id != str(g.stage) or not first_clear_open():
        return {}
    if guide_moved >= float(g.drag_px) and guide_idle < roundi(float(g.idle_sec) * sim.hz):
        return {}
    var to: Vector2 = sim.center + Vector2(0, -float(g.reach))
    var bd := INF
    for m in sim.mobs:
        if m.hp > 0 and m.p.distance_to(sim.center) < bd:
            bd = m.p.distance_to(sim.center)
            to = m.p
    if dungeon_sim() and bd < INF and not (bd <= float(g.reach) * 3.0 and sim.can_see(sim.center, to)):
        # KES-C-116: in a dungeon the nearest enemy may be rooms away (or in the fog): the hand only
        # shows the way toward it, reach long.
        to = sim.center + (to - sim.center).normalized() * float(g.reach)
    return {"from": sim.center, "to": to, "text": text("guide_stick" if control == RallyInput.STICK and ui.text.has("guide_stick") else "guide_drag"),
        "again": guide_moved >= float(g.drag_px)}

# The confirm panel's second line: what ending the run now books.
func confirm_note() -> String:
    if sim.boss_dying():
        return text("confirm_win")
    return text("confirm_keep") % kept_gold()

# Retry or quit from the pause panel: the run ends as a defeat keeping kill and wave gold
# (during a boss death show, the victory: BattleSim.quit_battle).
func _abandon():
    sim.resume()
    sim.quit_battle()
    sim.drain_events()
    _settle()

# ---- input ----

# Returns what handled the press: "pause", "resume", "retry", "quit", "confirm_retry",
# "confirm_quit", "cancel", "lift", "sfx", "next_wave", "choice:<id>", "rally", "map",
# "stage:<id>", "locked", "blocked" or "none"; KES-C-80: "intro_skip" (a first-time intro took
# the press, see _intro_press).
func press(p: Vector2, id: int) -> String:
    var intro := _intro_press(p)
    if intro != "":
        return intro
    match overlay:
        "falling":
            return "blocked"
        "result":
            if showing():
                return _show_press(p)
            if kit_on():
                # KES-C-100: the chest (tap: open; a card: its detail) and its popups come first.
                var kp: String = kit.press_result(p, result_lift())
                if kp != "":
                    return kp
            var buttons := result_buttons()
            var hit := ""
            for k in ["main", "next", "retry", "home"]:
                if hit == "" and buttons.has(k) and buttons[k].has_point(p):
                    hit = buttons.main_kind if k == "main" else k
            match hit:
                "next":
                    next_stage()
                    return "next"
                "retry":
                    retry()
                    return "retry"
                "home":
                    open_home()
                    return "home"
            return "blocked"
        "notice":
            if layout("notice_ok").has_point(p):
                close_notice()
                return "notice_ok"
            return "blocked"
        "home":
            return _press_home(p)
        "settings":
            return _press_settings(p)
        "codex":
            return _press_codex(p)
        "tavern":
            var what: String = tavern.press(p)
            if what == "close":
                overlay = "home"
            elif what == "trial" and tavern == dev_tavern:
                start_trial()
            return "tavern:" + what
        "map":
            if layout("page_back").has_point(p):
                overlay = "home"
                return "back"
            if layout("map_go").has_point(p):
                return map_go()
            for md in mode_model():         # KES-C-142 普通 / 噩梦
                if md.rect.has_point(p):
                    set_map_mode(str(md.id))
                    return "mode:" + ("nightmare" if md.id == "nightmare" else "normal")
            for c in chapter_model():
                if c.rect.has_point(p):
                    if c.soon:
                        return "soon"          # KES-C-74: 下一轮开放, cannot be entered
                    if not c.open:
                        return "locked"
                    map_chapter = c.index
                    return "chapter:%d" % c.index
            for n in map_model():
                if n.rect.has_point(p):
                    if not n.unlocked:
                        return "locked"
                    map_sel = n.id
                    return "select:" + n.id
            return "blocked"
        "prepare":
            return _press_prepare(p)
        "hero":
            return _press_hero(p, id)
        "bag":
            return kit.press_bag(p)          # KES-C-100 背包 (L2 of the hero page)
        "market":
            return kit.press_market(p)       # KES-C-100 市场 (L2 of the hero page)
        "levelup":
            var offer: Array = sim.up.offer
            var cards := levelup_rects()
            for i in range(mini(offer.size(), cards.size())):
                var up_id: String = offer[i]
                if cards[i].has_point(p) and sim.pick(up_id):
                    overlay = "levelup" if sim.levelup_pending() else ""
                    return "pick:" + up_id
            return "blocked"
        "workshop":
            return _press_workshop(p)
        "tree":
            return _press_tree(p, id)
        "choice":
            for key in ui.layout.choice_cards:
                if rect(ui.layout.choice_cards[key]).has_point(p) and sim.choose(key):
                    overlay = ""
                    return "choice:" + key
            return "blocked"
        "confirm":
            if rect(ui.layout.confirm_buttons.yes).has_point(p):
                var action := confirm_action
                if action == "retry":
                    retry()
                else:
                    quit()
                return action
            if rect(ui.layout.confirm_buttons.no).has_point(p):
                overlay = "pause"
                confirm_action = ""
                return "cancel"
            return "blocked"
        "pause":
            var b: Dictionary = ui.layout.panel_buttons
            if rect(b.resume).has_point(p) or layout("pause").has_point(p):
                resume()
                return "resume"
            if b.has("control") and rect(b.control).has_point(p):
                toggle_control()
                return "control"
            if rect(b.lift).has_point(p):
                set_lift_mode(not lift_mode)
                return "lift"
            if rect(b.sfx).has_point(p):
                set_sfx(not sfx_on)
                return "sfx"
            if b.has("fx") and rect(b.fx).has_point(p):
                set_low_fx(not low_fx)
                return "fx"
            if rect(b.retry).has_point(p):
                overlay = "confirm"
                confirm_action = "retry"
                return "confirm_retry"
            if rect(b.quit).has_point(p):
                overlay = "confirm"
                confirm_action = "quit"
                return "confirm_quit"
            return "blocked"
    if huddle_guide >= 0:
        end_huddle_guide()       # KES-C-103: any press ends the guide and goes on as usual
    if layout("pause").has_point(p):
        pause()
        return "pause"
    if layout("next_wave").has_point(p) and sim.can_call_next_wave():
        sim.call_next_wave()
        return "next_wave"
    if huddle_shown() and huddle_hit(p):
        return "huddle" if input.huddle() else "huddle_wait"
    if input.down(id, p):
        return "rally"
    return "none"

func move(id: int, p: Vector2):
    if overlay == "":
        input.move(id, p)
    elif overlay == "hero" and not slot_drag.is_empty() and int(slot_drag.id) == id:
        _drag_slot(p)          # KES-C-102: a skill slot dragged by its handle
    elif overlay == "tree":
        tree_move(id, p)       # KES-C-102: the tree canvas drags and pinches

func release(id: int, canceled := false):
    input.up(id, canceled)
    if not slot_drag.is_empty() and int(slot_drag.id) == id:
        var d := slot_drag
        slot_drag = {}
        if not canceled and overlay == "hero" and bool(d.moved) and int(d.to) != int(d.from):
            skill_move(int(d.from), int(d.to))
    if overlay == "tree" or not _tptr.is_empty():
        tree_release(id)

# KES-C-64: held arrow keys / WASD as a screen direction (the view calls this every tick).
# Ignored while a panel is open; the panel's input.clear() forgets the keys, so the next
# call after it closes moves the squad again if they are still held.
func key_dir(v: Vector2):
    if overlay == "":
        input.keys(v)

# Focus loss, phone call or app switch: drop the finger and pause.
func focus_lost():
    input.clear()
    if overlay == "":
        pause()

# Device back goes up one layer only; on a result it goes home (docs/05). KES-C-79: an L1
# page goes home, the workshop to the hero page, a popup closes.
func back() -> String:
    _intro_begin()
    if intro_id != "":
        # KES-C-80: back on an intro step skips the intro (and nothing else).
        var shown := not intro_model().is_empty()
        _intro_end()
        if shown:
            return "intro_skip"
    match overlay:
        "":
            if huddle_guide >= 0:
                end_huddle_guide()     # KES-C-103: device back also counts as having seen the guide
            pause()
            return "pause"
        "result":
            if showing():
                show.skip_all()      # KES-C-122: back skips the gift's show first
                return "show_skip"
            if kit_on() and kit.pop != "":
                kit.close()          # KES-C-100: back closes the chest item's detail first
                return "cancel"
            open_home()
            return "home"
        "bag", "market":
            if kit.pop != "":
                kit.close()
                return "cancel"
            return kit.back_to_hero()
        "tree":
            if tree_confirm:
                tree_confirm = false     # KES-C-77: back closes the reset confirm box first
                return "cancel"
            overlay = "home"
            return "back"
        "prepare", "map", "hero", "codex", "settings":
            if overlay == "hero" and kit_on() and kit.pop != "":
                kit.close()          # KES-C-100: a popup over the hero page closes first
                return "cancel"
            overlay = "home"
            return "back"
        "workshop":
            return close_workshop()
        "tavern":
            if tavern.back() == "close":
                overlay = "home"
            return "back"
        "notice":
            close_notice()
            return "notice_ok"
        "pause":
            resume()
            return "resume"
        "confirm":
            overlay = "pause"
            confirm_action = ""
            return "cancel"
    return "none"

func pause():
    if overlay != "":
        return
    overlay = "pause"
    input.clear()
    sim.pause()

func resume():
    if overlay != "pause":
        return
    overlay = ""
    sim.resume()

func set_lift_mode(on: bool):
    lift_mode = on
    input.set_lift_mode(on)

# KES-C-64: stick <-> finger follow, saved like the sound switch.
func set_control(mode: String):
    if not mode in RallyInput.MODES:
        return
    control = mode
    input.set_control(mode)
    var c := _settings()
    c.set_value("input", "control", mode)
    c.save(settings_path)

func toggle_control():
    set_control(RallyInput.FINGER if control == RallyInput.STICK else RallyInput.STICK)

# ---- KES-C-103 集合 button ----

func huddle_cfg() -> Dictionary:
    return ui.get("huddle", {})

# The button is on screen in this battle: the sim has 集合 and the profile has opened enough
# team slots (a tavern trial always shows it).
func huddle_shown() -> bool:
    var c := huddle_cfg()
    if c.is_empty() or sim == null or not sim.huddle_on():
        return false
    return trial or roster.open_slots >= int(c.get("min_slots", 2))

# Centre and radius of the button on the current side.
func huddle_center() -> Vector2:
    var c := huddle_cfg()
    var r := float(c.d) * 0.5
    var scr: Array = c.get("screen", [720, 1280])
    var x := float(c.margin_x) + r if huddle_side == "left" else float(scr[0]) - float(c.margin_x) - r
    return Vector2(x, float(scr[1]) - float(c.margin_bottom) - r)

func huddle_radius() -> float:
    return float(huddle_cfg().d) * 0.5

func huddle_rect() -> Rect2:
    var r := huddle_radius()
    return Rect2(huddle_center() - Vector2(r, r), Vector2(r, r) * 2.0)

func huddle_hit(p: Vector2) -> bool:
    return p.distance_to(huddle_center()) <= huddle_radius()

# What the view draws, {} while hidden: state "ready" (wood), "active" (gathering or holding:
# white ring), "cooldown" (grey, left whole seconds, sweep = share of the cooldown gone) or
# "alone" (grey: fewer than min_alive standing, or the run is over).
func huddle_model() -> Dictionary:
    if not huddle_shown() or overlay != "":
        return {}
    var block: String = sim.huddle_block()
    var state := "ready"
    if sim.huddling():
        state = "active"
    elif block in ["alone", "over", "off"]:
        state = "alone"
    elif block == "cooldown":
        state = "cooldown"
    var left: int = sim.huddle_cd_left()
    return {"center": huddle_center(), "radius": huddle_radius(), "state": state, "side": huddle_side,
        "left": ceili(float(left) / sim.hz), "sweep": 1.0 - float(left) / maxf(1.0, sim.huddle_cd_ticks()),
        "text": text("huddle")}

# The one-time guide: the button is shown, the guide is on in ui.json and has not run, not in a
# trial, and not with every feature forced open (Unlocks.all_open, the test seam that queues no intro).
func huddle_guide_due() -> bool:
    return bool(huddle_cfg().get("guide", false)) and not huddle_seen and not trial and not Unlocks.all_open \
        and huddle_shown()

func end_huddle_guide():
    huddle_guide = -1
    if huddle_seen:
        return
    huddle_seen = true
    var c := _settings()
    c.set_value("guide", "huddle", true)
    c.save(settings_path)

# The guide's spotlight, {} unless it shows (not under a panel; the battle runs on under it).
func huddle_guide_model() -> Dictionary:
    if huddle_guide < 0 or overlay != "" or sim.outcome != "":
        return {}
    return {"center": huddle_center(), "radius": huddle_radius(), "text": text("huddle_guide")}

func set_huddle_side(side: String):
    if not side in HUDDLE_SIDES:
        return
    huddle_side = side
    var c := _settings()
    c.set_value("input", "huddle_side", side)
    c.save(settings_path)

func toggle_huddle_side():
    set_huddle_side("left" if huddle_side == "right" else "right")

# ---- KES-C-139 结算时自动卖 (设置; settings.cfg [gear] auto_sell, not the save) ----

# The 设置 row shows with the new gear on.
func auto_sell_shown() -> bool:
    return kit_on() and ui.layout.settings_buttons.has("auto_sell") and not Gear.auto_sell_modes(data).is_empty()

func set_auto_sell(mode: String):
    if not mode in Gear.auto_sell_ids(data):
        return
    auto_sell = mode
    var c := _settings()
    c.set_value("gear", "auto_sell", mode)
    c.save(settings_path)

# 关 → 白装 → 白蓝装 → 关 (the table's order).
func cycle_auto_sell():
    var ids := Gear.auto_sell_ids(data)
    if ids.is_empty():
        return
    set_auto_sell(str(ids[(ids.find(auto_sell) + 1) % ids.size()]))

func auto_sell_text() -> String:
    return text("auto_sell") % text("auto_sell_" + auto_sell)

# Missing or unreadable settings file -> defaults; a failed save keeps the in-memory value.
func _settings() -> ConfigFile:
    var c := ConfigFile.new()
    if FileAccess.file_exists(settings_path):
        c.load(settings_path)
    return c

func set_sfx(on: bool):
    sfx_on = on
    var c := _settings()
    c.set_value("audio", "sfx_on", on)
    c.save(settings_path)

# KES-C-120: the music and sound volumes of 设置 (0 silent .. ui.volume_max), saved like the switch;
# the sound switch still silences both.
func _level(v) -> int:
    return clampi(int(v) if (v is int or v is float) else int(ui.get("volume_max", 10)), 0, int(ui.get("volume_max", 10)))

func set_volume(kind: String, level: int) -> int:
    level = _level(level)
    if kind == "music":
        music_level = level
    else:
        sfx_level = level
    var c := _settings()
    c.set_value("audio", kind + "_level", level)
    c.save(settings_path)
    return level

func volume(kind: String) -> int:
    return music_level if kind == "music" else sfx_level

# KES-C-37: low effects drops decorative effects and screen flashes; warnings, ranges and
# landing marks stay. Saved like the sound switch.
func set_low_fx(on: bool):
    low_fx = on
    var c := _settings()
    c.set_value("video", "low_fx", on)
    c.save(settings_path)

func retry():
    if sim.outcome == "":
        _abandon()
        if sim.outcome == "victory" and not trial:
            campaign.record(stage_id, rated_stars())   # KES-C-45: retry during the boss death show keeps the clear
    _keep_seed = true          # KES-C-116: the same map again
    new_run("", trial_team if trial else {})

# KES-C-74: every stage in play order, chapter after chapter (battle.json chapters).
func stage_order() -> Array:
    return Campaign.stage_order(data.battle)

# Stage after this one in stage_order(), offered only after a victory; "" otherwise. The last
# stage of a chapter leads to the first of the next one.
func next_stage_id() -> String:
    if sim.outcome != "victory" or trial:
        return ""
    if Nightmare.is_nightmare(data, stage_id):
        # KES-C-142: a nightmare stage leads to the next one of its own chain, never back to the normal ones.
        for id in campaign.gates:
            if str(campaign.gates[id]) == stage_id:
                return str(id)
        return ""
    var order: Array = stage_order()
    var i := order.find(stage_id)
    return str(order[i + 1]) if i >= 0 and i + 1 < order.size() else ""

func next_stage() -> bool:
    var id := next_stage_id()
    if id == "":
        return false
    new_run(id)
    return true

# Campaign map (stage select), opened from home (KES-C-79: the chapter card); it starts on
# home's 出战 stage.
func open_map() -> bool:
    if overlay != "home":
        return false
    overlay = "map"
    # KES-C-142: after a nightmare run the map opens on the nightmare stages.
    map_mode = "nightmare" if nightmare_open() and Nightmare.is_nightmare(data, stage_id) else ""
    map_sel = mode_stage(map_mode)
    map_chapter = maxi(0, Campaign.locate(data.battle, Nightmare.normal_of(data, map_sel))[0])   # KES-C-74: the chapter of 出战's stage
    input.clear()
    return true

# ---- KES-C-142 噩梦 (battle.json nightmare, src/battle/nightmare.gd) ----

# {nightmare stage: the stage whose clear unlocks it}: 噩梦 1-1 after the stage that opens the feature
# (unlocks.json nightmare, 1-5), each next one after the one before.
func nightmare_gates() -> Dictionary:
    return Nightmare.gates(data, Campaign.chapters(data.battle), Unlocks.stage_of(data, Nightmare.feature_id(data)))

# The 普通 / 噩梦 switch is shown: the feature is open, some stage has a nightmare twin and the first one
# is unlocked (the same thing in play: both wait for the first clear of 1-5).
func nightmare_open() -> bool:
    var f := Nightmare.feature_id(data)
    return f != "" and feature_open(f) and not campaign.gates.is_empty() and campaign.unlocked(str(campaign.gates.keys()[0]))

# The stages of a chapter as the map shows them in mode (the nightmare twins in 噩梦).
func mode_stages(chapter: Dictionary, mode: String) -> Array:
    return Nightmare.twins(data, chapter.stages) if mode == "nightmare" else chapter.stages

# The stage the map picks on entering mode: 出战's for the normal stages; in 噩梦, as 出战 does, the first
# unlocked one not yet won, and once all are won the last one played (else the last one).
func mode_stage(mode: String) -> String:
    if mode != "nightmare":
        return home_stage()
    var last := ""
    for c in Campaign.chapters(data.battle):
        for id in mode_stages(c, mode):
            if campaign.unlocked(id):
                last = id
                if not campaign.cleared(id):
                    return id
    if Nightmare.is_nightmare(data, stage_id) and campaign.unlocked(stage_id):
        return stage_id
    return last if last != "" else str(campaign.gates.keys()[0])

# The switch under the chapter tabs (ui.json layout map_modes: two halves), [] while it is hidden.
func mode_model() -> Array:
    if not nightmare_open():
        return []
    var r := layout("map_modes")
    var w := r.size.x * 0.5
    return [{"id": "", "text": text("mode_normal"), "on": map_mode == "", "rect": Rect2(r.position, Vector2(w, r.size.y))},
        {"id": "nightmare", "text": text("mode_nightmare"), "on": map_mode == "nightmare",
            "rect": Rect2(r.position + Vector2(w, 0), Vector2(w, r.size.y))}]

func set_map_mode(mode: String) -> bool:
    if mode == map_mode or (mode == "nightmare" and not nightmare_open()):
        return false
    map_mode = mode
    map_sel = mode_stage(mode)
    var at: int = Campaign.locate(data.battle, Nightmare.normal_of(data, map_sel))[0]
    if at >= 0:
        map_chapter = at
    return true

# 出战 on the map: the picked stage.
func map_go() -> String:
    if not campaign.unlocked(map_sel):
        return "locked"
    new_run(map_sel)
    return "stage:" + map_sel

# KES-C-79 result buttons: one main button ("next": 下一关 after a victory with a later stage,
# else "retry": 重试) and the smaller ones under it, 重试 (only when 下一关 is the main one)
# and 回据点. "retry" and "next" name the rect that does it whichever size it has.
# KES-C-80: a first clear that opened a feature with an intro makes 回据点 the main button
# ("home", its text from the intro: 回据点穿上徽记), with 重试 and 下一关 under it.
func result_buttons() -> Dictionary:
    var S: Dictionary = ui.layout.result_sub
    if result_intro() != "":
        if next_stage_id() != "":
            return {"main": layout("result_main"), "main_kind": "home", "home": layout("result_main"), "retry": rect(S.left), "next": rect(S.right)}
        return {"main": layout("result_main"), "main_kind": "home", "home": layout("result_main"), "retry": rect(S.mid)}
    if next_stage_id() != "":
        return {"main": layout("result_main"), "main_kind": "next", "next": layout("result_main"), "retry": rect(S.left), "home": rect(S.right)}
    return {"main": layout("result_main"), "main_kind": "retry", "retry": layout("result_main"), "home": rect(S.mid)}

# "1-2 突破盾墙": chapter number and the stage's place in it (battle.json chapters).
func stage_label(id := "") -> String:
    if id == "":
        id = stage_id
    var base := Nightmare.normal_of(data, id)
    if base != id:
        return text("nightmare_stage") % stage_label(base)     # KES-C-142: "噩梦 1-2 突破盾墙"
    var at: Array = Campaign.locate(data.battle, id)
    if at[0] < 0:
        return id      # chapters only list stages battle.json has (Campaign.chapters)
    return text("stage_label") % [at[0] + 1, at[1] + 1, str(Content.find_stage(data.battle, id).name)]

# Labels of the three stage stars: nobody down (KES-C-59; the key stays "hp"), time from the
# stage (sim.star_time).
func star_labels() -> Dictionary:
    return {"clear": text("star_clear"), "hp": text("star_hp"),
        "time": text("star_time") % roundi(sim.star_time())}

# One node per stage of the chapter on show (map_chapter): best stars, unlocked, cleared,
# button rect (map_node_rect: stacked from the bottom of map_stages, 1st stage lowest).
# KES-C-79: picked (the stage 出战 starts), boss stage, and for a locked one the stage that
# opens it ("通关 1-4", the stage before it in stage_order()).
func map_model() -> Array:
    var out: Array = []
    var all: Array = Campaign.chapters(data.battle)
    var ids: Array = mode_stages(all[clampi(map_chapter, 0, all.size() - 1)], map_mode)
    var order := stage_order()
    var nm := map_mode == "nightmare"
    for k in range(ids.size()):
        var id: String = ids[k]
        var i := order.find(id)
        var lock := ""
        if not campaign.unlocked(id):
            # KES-C-142: a nightmare stage names the stage its gate waits for ("通关 噩梦 1-1", 1-1's "通关 1-5").
            if campaign.gates.has(id):
                lock = text("stage_need") % stage_code(str(campaign.gates[id]))
            elif i > 0:
                lock = text("stage_need") % stage_code(str(order[i - 1]))
        # KES-C-142: in 噩梦 the rows keep the plain "1-2 突破盾墙" (the dark red frame says which) and
        # carry the stage's drop level cap (gear.json stages cap) for the small plate on the right.
        out.append({"id": id, "label": stage_label(Nightmare.normal_of(data, id)), "stars": campaign.stars_of(id),
            "count": Campaign.count(campaign.stars_of(id)), "unlocked": campaign.unlocked(id),
            "cleared": campaign.cleared(id), "current": id == map_sel, "boss": is_boss_stage(id), "lock_text": lock,
            "nightmare": nm, "cap": Gear.stage_cap(data, id) if nm else 0,
            "cap_text": text("nightmare_cap") % Gear.stage_cap(data, id) if nm else "",
            "rect": map_node_rect(k, ids.size())})
    return out

# KES-C-74: rect of stage k (0 = first) of a chapter of n stages: map_stage_h high with
# map_stage_gap between, from the bottom of map_stages up; shorter when n would not fit.
func map_node_rect(k: int, n: int) -> Rect2:
    var area := layout("map_stages_modes" if nightmare_open() else "map_stages")    # KES-C-142: below the switch
    var gap := float(ui.layout.map_stage_gap)
    var h := minf(float(ui.layout.map_stage_h), (area.size.y - gap * (n - 1)) / maxf(1.0, n))
    return Rect2(area.position.x, area.end.y - (k + 1) * h - k * gap, area.size.x, h)

# KES-C-74: one tab per chapter across map_chapters: "第一章" and its name, or 下一轮开放 for a
# chapter without stages yet. open: can be shown; soon: placeholder; locked: has stages but
# the chapter before is not won yet; shown: the one on screen.
func chapter_model() -> Array:
    var all: Array = Campaign.chapters(data.battle)
    var area := layout("map_chapters")
    var gap := float(ui.layout.map_chapter_gap)
    var w := (area.size.x - gap * (all.size() - 1)) / maxf(1.0, all.size())
    var out: Array = []
    var preview := feature_code(str(Unlocks.cfg(data).get("chapter2", {}).get("opens", "")))
    for i in range(all.size()):
        var c: Dictionary = all[i]
        var ids: Array = mode_stages(c, map_mode)      # KES-C-142: in 噩梦 the chapter's nightmare stages
        var soon: bool = ids.is_empty()
        var open: bool = not soon and campaign.unlocked(str(ids[0]))
        # KES-C-80: a chapter without stages says 下一轮开放 once its preview opened (unlocks.json
        # chapter2.opens, 1-5), before that the stage that opens the preview ("通关 1-5").
        var soon_name := text("chapter_soon") if preview == "" else text("stage_need") % preview
        out.append({"index": i, "id": c.id, "title": text("chapter_tab") % chapter_num(i),
            "name": soon_name if soon else c.name, "open": open,
            "soon": soon, "locked": not soon and not open, "shown": i == map_chapter,
            "stars": ids.reduce(func(a, id): return a + Campaign.count(campaign.stars_of(id)), 0),
            "max_stars": ids.size() * Campaign.KEYS.size(),
            "rect": Rect2(area.position.x + i * (w + gap), area.position.y, w, area.size.y)})
    return out

# "一", "二" ... for chapter index i (chapter_nums; past its end the number itself).
func chapter_num(i: int) -> String:
    var nums: String = text("chapter_nums")
    return nums[i] if i < nums.length() else str(i + 1)

# Title of the map: the name of the chapter on show.
func map_title() -> String:
    var all: Array = Campaign.chapters(data.battle)
    var c: Dictionary = all[clampi(map_chapter, 0, all.size() - 1)]
    return c.name if c.name != "" else text("map")

func is_boss_stage(id: String) -> bool:
    for st in data.battle.stages:
        if st.id == id:
            return st.get("goal", {}).has("boss")
    return false

# KES-C-79 map: the chapter tabs (KES-C-74) and 出战 with the picked stage.
func map_page() -> Dictionary:
    return {"chapters": chapter_model(), "nodes": map_model(), "modes": mode_model(), "nightmare": map_mode == "nightmare",
        "go": text("go_stage") % stage_code(map_sel), "can_go": campaign.unlocked(map_sel),
        "stars_on": feature_open("stars")}      # KES-C-80: stage stars once 关卡星章 is open

# ---- formal tavern (K07b) ----

# Opens the formal tavern from home (KES-C-79: its tab) on the live profile (tickets booked
# since the last visit included); closing it goes home.
func open_tavern() -> bool:
    if overlay != "home":
        return false
    if formal_tavern == null:
        formal_tavern = TavernFlow.new(data, Content.read("tavern"), {}, profile, _tavern_commit)
    else:
        formal_tavern.use(profile)
    tavern = formal_tavern
    overlay = "tavern"
    input.clear()
    return true

# The formal tavern's save: the booked body becomes the profile, written as the next rev,
# and the roster takes its heroes and team. A failed write changes nothing here (the tavern
# keeps its old body and says the pull was not made).
func _tavern_commit(b: Dictionary) -> Dictionary:
    var w: Dictionary = store.commit(b)
    if not w.ok:
        return w
    profile = w.body
    save_dirty = false
    _roster_from_profile()
    roster.set_team(profile.team)
    return w

func tickets() -> int:
    return int(profile.wallet.get(str(data.progression.recruit_tickets.ticket), 0))

# ---- dev test pool (K07, development builds only) ----

func dev_tavern_available() -> bool:
    return dev_tavern_path != "" and ResourceLoader.exists(dev_tavern_path)

# Opens the dev test pool from the settings popup (KES-C-79: development builds only); the
# test profile lives next to the formal one under the same save folder, in its own file (""
# keeps it in memory as well). Closing it goes home.
func open_dev_tavern() -> bool:
    if overlay != "settings" or not dev_tavern_available():
        return false
    if dev_tavern == null:
        dev_tavern = load(dev_tavern_path).new(data, store.dir, Content.read("tavern"), store.cfg)
    else:
        dev_tavern.state = "main"
    tavern = dev_tavern
    overlay = "tavern"
    input.clear()
    return true

# "试玩": the dev pool's test team in a trial run of its trial stage.
func start_trial() -> bool:
    if dev_tavern == null or tavern != dev_tavern:
        return false
    var t: Dictionary = dev_tavern.team()
    if not TeamRules.validate(t, dev_tavern.roster(), data).ok:
        return false
    new_run(str(dev_tavern.cfg.trial_stage), t)
    return true

# Voluntary exit settles as a defeat and shows the result.
func quit():
    _abandon()
    overlay = ""
    _open_result()

# Settings corner: the build's version (project.godot application/config/version).
func version_line() -> String:
    return text("map_version") % str(ProjectSettings.get_setting("application/config/version", ""))

func scrap() -> int:
    return int(profile.wallet.get("scrap", 0))

func notice_text() -> String:
    return text("save_" + save_notice) if save_notice != "" else ""

# The notice's one button: 开始新档 on the KES-C-101 wipe (design KES-C-94 9.6), else 知道了.
func notice_button() -> String:
    return text("notice_ok_" + save_notice) if ui.text.has("notice_ok_" + save_notice) else text("notice_ok")

func close_notice():
    overlay = after_notice
    after_notice = ""

# ---- home (KES-C-48; KES-C-79 据点 with the tab bar) ----

# Opens home from a result, a menu or the start of the game. A battle under way is never left
# this way (false); the start notice stays on top and home comes up once it is closed.
func open_home() -> bool:
    if overlay == "notice":
        after_notice = "home"
        return true
    if overlay in ["", "pause", "confirm", "choice", "levelup"] and sim.outcome == "" and sim.tick_count > 0:
        return false
    overlay = "home"
    confirm_action = ""
    input.clear()
    return true

# 出战: the first stage in stage_order() that is unlocked and not yet won, else the last one.
func home_stage() -> String:
    var order: Array = stage_order()
    for id in order:
        if campaign.unlocked(id) and not campaign.cleared(id):
            return str(id)
    return str(order[order.size() - 1])

func home_go() -> String:
    new_run(home_stage())
    return "go"

# Home taps: the level badge (popup), 设置, the chapter card (选关), 编队, a hero card (its hero
# page; an empty open slot: 编队; a locked one only says so), 出战 and the five tabs.
func _press_home(p: Vector2) -> String:
    var L: Dictionary = ui.layout
    if layout("home_go").has_point(p):
        return home_go()
    if layout("home_settings").has_point(p):
        overlay = "settings"
        return "settings"
    if layout("home_chapter").has_point(p):
        open_map()
        return "map"
    if layout("home_team").has_point(p) and feature_open("team"):
        open_prepare()
        return "team"
    var ids := TeamRules.slots(roster.team)
    for key in L.home_heroes:
        if rect(L.home_heroes[key]).has_point(p):
            var i := SLOT_KEYS.find(key)
            if not roster.slot_open(i):
                return "locked"
            if ids[i] == null:
                if not feature_open("team"):
                    return "locked"
                open_prepare(i)
                return "team"
            if not feature_open("hero"):
                return "locked"     # KES-C-80: the hero page opens with 1-1
            return open_hero(str(ids[i]))
    for key in L.home_tabs:
        if rect(L.home_tabs[key]).has_point(p):
            return open_tab(str(key))
    return "blocked"

# One of the five tabs: 英雄 (the lead's hero page), 天赋, 据点 (already here), 酒馆, 图鉴.
# KES-C-80: a tab not open yet does nothing ("locked").
func open_tab(key: String) -> String:
    if not tab_open(key):
        return "locked"
    match key:
        "hero":
            return open_hero(str(roster.team.lead))
        "talent":
            return open_tree()
        "tavern":
            return "tavern" if open_tavern() else "blocked"
        "codex":
            return open_codex()
    return "home"

# 图鉴 (KES-C-71): an L1 page with the shared header, the enemies met and not met.
func open_codex() -> String:
    if overlay != "home":
        return "blocked"
    overlay = "codex"
    _codex_pick()
    _dot_seen("codex")
    return "codex"

# 设置 popup: the pause panel's switches (finger lift, sound, effects), saved the same way;
# development builds add the dev test pool; 关闭.
func _press_settings(p: Vector2) -> String:
    var b: Dictionary = ui.layout.settings_buttons
    if b.has("control") and rect(b.control).has_point(p):
        toggle_control()
        return "control"
    if rect(b.lift).has_point(p):
        set_lift_mode(not lift_mode)
        return "lift"
    if rect(b.sfx).has_point(p):
        set_sfx(not sfx_on)
        return "sfx"
    for kind in ["music", "sfx"]:
        var v := _press_volume(kind, p)
        if v != "":
            return v
    if rect(b.fx).has_point(p):
        set_low_fx(not low_fx)
        return "fx"
    if b.has("huddle") and rect(b.huddle).has_point(p):
        toggle_huddle_side()
        return "huddle_side"
    if auto_sell_shown() and rect(b.auto_sell).has_point(p):
        cycle_auto_sell()
        return "auto_sell"
    if dev_tavern_available() and rect(b.dev).has_point(p):
        open_dev_tavern()
        return "dev_tavern"
    if rect(b.back).has_point(p):
        overlay = "home"
        return "back"
    return "blocked"

# KES-C-120: a volume row of 设置: - one step down, + one up, a tap on the bar sets the level
# under the finger (the left end silent). "" when p is not on the row.
func _press_volume(kind: String, p: Vector2) -> String:
    var b: Dictionary = ui.layout.settings_buttons
    var top := int(ui.get("volume_max", 10))
    if b.has(kind + "_down") and rect(b[kind + "_down"]).has_point(p):
        set_volume(kind, volume(kind) - 1)
        return kind + "_volume"
    if b.has(kind + "_up") and rect(b[kind + "_up"]).has_point(p):
        set_volume(kind, volume(kind) + 1)
        return kind + "_volume"
    var bars: Dictionary = ui.layout.get("settings_volume", {})
    if bars.has(kind) and rect(bars[kind]).has_point(p):
        var r := rect(bars[kind])
        set_volume(kind, roundi(clampf((p.x - r.position.x) / r.size.x, 0.0, 1.0) * top))
        return kind + "_volume"
    return ""

# ---- bestiary (KES-C-71) ----

# The detail panel starts on the entry shown last, else the first one met, else the first one.
func _codex_pick():
    var all := Bestiary.ids(data)
    if not all.has(beast_sel):
        beast_sel = ""
        for u in all:
            if Bestiary.has_met(profile, u):
                beast_sel = u
                break
        if beast_sel == "" and not all.is_empty():
            beast_sel = str(all[0])

func _press_codex(p: Vector2) -> String:
    if layout("page_back").has_point(p):
        overlay = "home"
        return "back"
    var tiles: Array = ui.layout.bestiary_tiles
    var all := Bestiary.ids(data)
    for i in range(mini(tiles.size(), all.size())):
        if rect(tiles[i]).has_point(p):
            beast_sel = str(all[i])
            return "beast:" + beast_sel
    return "blocked"

# One entry as the page shows it: met or not, name ("？？？" when not met), kind label, the
# stage codes it appears in, description and tip (both "" when not met but the unknown line).
func beast_entry(e: Dictionary) -> Dictionary:
    var id := str(e.id)
    var met := Bestiary.has_met(profile, id)
    var boss := str(e.get("kind", "mob")) == "boss"
    var out := {"id": id, "met": met, "boss": boss, "name": text("beast_unknown_name"), "kind": "", "where": "",
        "desc": text("beast_unknown"), "tip": ""}
    if met:
        var codes: Array = Bestiary.stages_of(id, data).map(func(st): return stage_code(st))
        out.merge({"name": str(ui.unit_names.get(id, id)), "kind": text("beast_boss" if boss else "beast_mob"),
            "where": text("beast_where") % "、".join(codes) if not codes.is_empty() else "",
            "desc": str(e.get("desc", "")),
            "tip": text("beast_tip") % str(ui.hints[id]) if ui.hints.has(id) else ""}, true)
    return out

# Tiles in data order with their rects (selected: the detail panel's), the count of entries
# met, and the detail of the selected one.
func bestiary_model() -> Dictionary:
    var tiles: Array = []
    var rects: Array = ui.layout.bestiary_tiles
    var detail := {}
    var es: Array = Bestiary.entries(data)
    for i in range(mini(rects.size(), es.size())):
        var t := beast_entry(es[i])
        t.merge({"rect": rect(rects[i]), "selected": t.id == beast_sel}, true)
        tiles.append(t)
        if t.selected:
            detail = t
    var c := Bestiary.count(profile, data)
    return {"tiles": tiles, "detail": detail, "count": text("beast_count") % [c.x, c.y], "met": c.x, "total": c.y}

# Red dots (docs/05 "红点只表示现在有事可做"): 天赋 while talent points are free; 编队 after a
# result opened a slot, until the prepare screen is opened. KES-C-80: only on open tabs; a
# feature whose intro is a dot (图鉴) has it on its tab until the page is first opened.
func dots() -> Dictionary:
    var d := {"talent": tab_open("talent") and points_waiting(), "team": team_hint >= 0}
    for id in profile.get("intros", []):
        var tab := str(Unlocks.intro(data, str(id)).get("dot", ""))
        if tab != "" and tab_open(tab):
            d[tab] = true
    return d

# Home: the level badge (level, XP toward the next), coins / tickets / scrap, the chapter card
# with 出战's stage and its best stars, the team in battle order (left aid, lead, right aid)
# with portrait, name, stars and its three slots (KES-C-60; icon and quality per slot), 出战,
# the tabs with their red dots. KES-C-80: what is not open yet does not show (level badge
# "level_on", tickets and scrap left out of "chips", 编队 "team_on", stage stars "stars_on",
# hero stars "hero_star_on"); a tab not open yet is "locked" with the stage code that opens it.
func home_model() -> Dictionary:
    var L: Dictionary = ui.layout
    var ids := TeamRules.slots(roster.team)
    var team: Array = []
    for i in [1, 0, 2]:
        var id = ids[i]
        var key: String = SLOT_KEYS[i]
        var h := {"key": key, "label": text("slot_" + key), "hero": "", "name": text("slot_empty"), "tier": "",
            "skill": "", "loan": false, "lead": false, "rect": rect(L.home_heroes[key]), "star": 0, "slots": [],
            "locked": not roster.slot_open(i), "lock_text": slot_lock_text(i), "lock_code": stage_code(TeamRules.unlock_stage(data, i)) if not roster.slot_open(i) else ""}
        if id != null:
            h.merge({"hero": id, "name": hero_names[id], "tier": str(heroes_info[id].tier),
                "skill": "、".join(slot_names(str(id))), "level": hero_level(str(id)),
                "loan": roster.status(id) not in ["owned", ""], "star": Progression.hero_star(profile, str(id), data),
                "slots": hero_slots(str(id)) if feature_open("hero") and not kit_on() else [],     # KES-C-80: gear from 1-1 on (KES-C-99: the kit's slots are on the hero page)
                "better": kit_on() and feature_open("hero") and kit.hero_better(str(id))}, true)      # KES-C-137: better gear to put on
        team.append(h)
    var go := home_stage()
    var tabs: Array = []
    var d := dots()
    for k in ui.tabs:
        tabs.append({"key": k, "label": text("tab_" + k), "icon": str(ui.tab_icons[k]), "rect": rect(L.home_tabs[k]),
            "current": k == "home", "dot": bool(d.get(k, false)), "locked": not tab_open(k),
            "lock_code": feature_code(Unlocks.tab_feature(data, k))})
    var chips: Array = [{"icon": "icon_gold", "n": coins()}]
    if feature_open("tavern"):
        chips.append({"icon": "icon_ticket", "n": tickets()})
    if feature_open("hero") and not kit_on():
        chips.append({"icon": "icon_scrap", "n": scrap()})      # KES-C-99: no scrap with the new gear
    # KES-C-101: no expedition level badge any more (level_on false); each hero has its own level.
    return {"coins": coins(), "tickets": tickets(), "scrap": scrap(), "chips": chips, "level_on": false,
        "team_on": feature_open("team"), "stars_on": feature_open("stars"), "hero_star_on": feature_open("hero_star"),
        "team": team, "team_dot": bool(d.team),
        "chapter": home_chapter(go), "map": text("home_map"),
        "go": go, "go_label": stage_label(go), "go_stars": campaign.stars_of(go), "star_max": Progression.max_star(data), "tabs": tabs}

# KES-C-74: home's chapter card, "第一章 · 松林要塞" for the chapter of stage id.
func home_chapter(id: String) -> String:
    var at: Array = Campaign.locate(data.battle, id)
    var all: Array = Campaign.chapters(data.battle)
    var c: Dictionary = all[maxi(0, at[0])]
    return text("home_chapter") % [chapter_num(maxi(0, at[0])), c.name if c.name != "" else text("map")]

# ---- KES-C-80 features opened stage by stage, first-time intros (data/unlocks.json) ----

func feature_open(id: String) -> bool:
    return Unlocks.is_open(profile, id, data)

# The stage code whose first clear opens the feature ("1-3"); "" once it is open.
func feature_code(id: String) -> String:
    return "" if id == "" or feature_open(id) else stage_code(Unlocks.stage_of(data, id))

func tab_open(key: String) -> bool:
    var id := Unlocks.tab_feature(data, key)
    return id == "" or feature_open(id)

# A dot intro (图鉴) is over once its page has been opened.
func _dot_seen(tab: String):
    for id in profile.get("intros", []):
        if str(Unlocks.intro(data, str(id)).get("dot", "")) == tab:
            _intro_done(str(id))
            return

# Takes one intro off the queue and saves. The formal tavern books on its own copy of the
# profile, so its copy loses the intro as well (a pull right after must not bring it back).
func _intro_done(id: String):
    profile.intros = profile.get("intros", []).filter(func(x): return x != id)
    if formal_tavern != null and formal_tavern.body.has("intros"):
        formal_tavern.body.intros = profile.intros.duplicate()
    save()

# The intro this run's first clear queued and that has not run yet ("" none): the result's
# main button goes home for it.
func result_intro() -> String:
    if trial or overlay not in ["result", "falling"]:
        return ""
    var g := "hero:" + str(receipt.get("gift", ""))
    if str(receipt.get("gift", "")) != "" and profile.get("intros", []).has(g):
        return g          # KES-C-122: 回据点编队 for the gift's guide
    for id in receipt.get("unlocks", []):
        if Unlocks.intro(data, str(id)).has("steps") and profile.get("intros", []).has(id):
            return str(id)
    return ""

func result_intro_text() -> String:
    return str(Unlocks.intro(data, result_intro()).get("result", text("to_home")))

# The features this result's settlement opened, for the 新功能 strip: [{id, name, icon}], and
# when 酒馆 is among them the tickets saved up so far (they were booked but not shown).
func result_unlocks() -> Dictionary:
    var items: Array = []
    var tavern_now := false
    for id in receipt.get("unlocks", []):
        var f := Unlocks.feature(data, str(id))
        if not f.is_empty():
            items.append({"id": str(id), "name": str(f.name), "icon": str(f.icon)})
        tavern_now = tavern_now or str(id) == "tavern"
    return {"items": items, "line": "、".join(items.map(func(x): return x.name)),
        "banked": text("unlock_banked") % tickets() if tavern_now else ""}

# Starts the oldest queued intro that has steps once home shows. Nothing is written: it stays
# queued until it ends (a restart before that shows it again).
func _intro_begin():
    if intro_id != "" or overlay != "home":
        return
    for id in profile.get("intros", []):
        if Unlocks.intro(data, str(id)).has("steps"):
            intro_id = str(id)
            intro_step = 0
            return

# Ends the intro on screen (done, skipped or left): it leaves the queue and is saved.
func _intro_end():
    if intro_id == "":
        return
    var gone := intro_id
    intro_id = ""
    intro_step = 0
    _intro_done(gone)

# The intro step to draw now: {id, text, rect, step, steps}, or {} when there is none or the
# step waits for another page. A step whose target is not on the page is passed over.
func intro_model() -> Dictionary:
    _intro_begin()
    if intro_id == "":
        return {}
    var steps: Array = Unlocks.intro(data, intro_id).get("steps", [])
    while intro_step < steps.size():
        var st: Dictionary = steps[intro_step]
        if str(st.at) != overlay:
            return {}
        var r := intro_target(str(st.target))
        if r.has_area():
            var t := str(st.text)
            var hero := Showcase.guide_hero(intro_id)
            if "%s" in t:
                t = t % hero_names.get(hero, hero)      # KES-C-122: the guide names its hero
            elif "%d" in t:
                t = t % tickets()
            return {"id": intro_id, "text": t, "rect": r, "step": intro_step, "steps": steps.size()}
        intro_step += 1
    return {}

# Where a step points (unlocks.json target): "tab:<key>", a ui.json layout key, "act" (the hero
# page's action for the picked item), "bag:<gear>", "card:free" (the first prepare card not in
# the team), "node:open" (the first talent cell that can be lit now), "tavern:<key>" (a button
# on the formal tavern's main screen). An empty rect when it is not on the page.
func intro_target(t: String) -> Rect2:
    var parts := t.split(":")
    var L: Dictionary = ui.layout
    match parts[0]:
        "tab":
            return rect(L.home_tabs[parts[1]]) if L.home_tabs.has(parts[1]) and tab_open(parts[1]) else Rect2()
        "act":
            if kit_on():
                return kit.intro_target("act")     # KES-C-100: the detail popup's 装备
            return layout("hero_act") if hero_seg == "gear" and hero_focus != "" and hero_action(hero_focus) != "" else Rect2()
        "kit", "pick":
            return kit.intro_target(t) if kit_on() else Rect2()     # KES-C-100 kit intro (unlocks.json kit)
        "bag":
            var i := Progression.gear_ids(data).find(parts[1])
            return rect(L.hero_bag[i]) if hero_seg == "gear" and i >= 0 and i < L.hero_bag.size() else Rect2()
        "seg":
            # KES-C-102: a tab of the hero page switch, until it is the shown one.
            return rect(L.hero_seg[parts[1]]) if L.hero_seg.has(parts[1]) and hero_seg != parts[1] else Rect2()
        "card":
            var team := TeamRules.slots(draft)
            for i in range(mini(selectable().size(), L.prepare_cards.size())):
                var id := str(selectable()[i])
                if not team.has(id) and roster.can_field(id):
                    return rect(L.prepare_cards[i])
            return Rect2()
        "node":
            var cv := layout("tree_canvas")
            for id in tree_ids():
                if tree_state(str(id)) == "open" and cv.encloses(tree_node_rect(str(id))):
                    return tree_node_rect(str(id))
            return Rect2()
        "tavern":
            if tavern != null and tavern == formal_tavern and tavern.state == "main":
                return tavern.layout(parts[1])
            return Rect2()
        "hero":
            return _guide_target(parts[1])
    return layout(t) if L.has(t) and L[t] is Array else Rect2()

# KES-C-122 编队 guide targets on the prepare screen, for the guide's hero: "slot" (its slot,
# when it is in the draft), "swap" (when it is not and no open slot is empty or picked: the slot
# to replace, the last open one), "card" (its card while it is not in the draft).
func _guide_target(what: String) -> Rect2:
    var hero := Showcase.guide_hero(intro_id)
    if hero == "" or overlay != "prepare":
        return Rect2()
    var L: Dictionary = ui.layout
    var ids := TeamRules.slots(draft)
    var at := ids.find(hero)
    match what:
        "slot":
            return rect(L.prepare_slots[SLOT_KEYS[at]]) if at >= 0 else Rect2()
        "swap":
            if at >= 0 or pick_slot >= 0:
                return Rect2()
            for i in range(SLOT_KEYS.size()):
                if roster.slot_open(i) and ids[i] == null:
                    return Rect2()
            for i in range(SLOT_KEYS.size() - 1, -1, -1):
                if roster.slot_open(i):
                    return rect(L.prepare_slots[SLOT_KEYS[i]])
            return Rect2()
        "card":
            var k := selectable().find(hero)
            return rect(L.prepare_cards[k]) if at < 0 and k >= 0 and k < L.prepare_cards.size() else Rect2()
    return Rect2()

# Before a press reaches the page (KES-C-72 方案 A 引导: 点中目标进下一步，点空白跳过): an intro
# whose step waits on another page was left there (it ends); a press on the step's target
# moves on (after the last step the intro ends) and goes on to the page as usual; a press
# anywhere else ends the whole intro and does nothing else ("intro_skip").
func _intro_press(p: Vector2) -> String:
    var m := intro_model()
    if intro_id == "":
        return ""
    if m.is_empty():
        _intro_end()
        return ""
    if m.rect.has_point(p):
        intro_step += 1
        if intro_step >= int(m.steps):
            _intro_end()
        return ""
    _intro_end()
    return "intro_skip"

# ---- expedition level popup (KES-C-79: from home's level badge; was on the growth screen) ----





# KES-C-101: the hero page's line by the name: class, level and XP toward the next level.
func hero_level_line(id: String) -> String:
    var e := Heroes.entry(profile, id, data)
    var cls := str(Heroes.cls(data, id).get("name", ""))
    if int(e.level) >= Heroes.max_level(data):
        return text("hero_level_max") % [cls, int(e.level)]
    return text("hero_level") % [cls, int(e.level), int(e.xp), Heroes.need(data, int(e.level))]

# A hero's prepare card line: its class and the skills it fights with.
func hero_desc(id: String) -> String:
    var names := slot_names(id)
    return text("hero_desc") % [str(Heroes.cls(data, id).get("name", "")), hero_level(id), "、".join(names)]

# ---- prepare screen (K04): pick lead and two aids from the selectable heroes ----

# slot: the slot to pick at once (an empty hero card on home), -1 none.
func open_prepare(slot := -1):
    if overlay != "home":
        return
    overlay = "prepare"
    draft = roster.team.duplicate(true)
    notice = ""
    # KES-C-47: right after a slot opened, that slot is picked so the next hero tap fills it
    # (KES-C-79: the first visit after that result, whatever ran since; the red dot on 编队
    # goes with it).
    pick_slot = team_hint if team_hint >= 0 else slot
    team_hint = -1

func selectable() -> Array:
    return data.team.selectable

func _press_prepare(p: Vector2) -> String:
    var L: Dictionary = ui.layout
    for i in range(SLOT_KEYS.size()):
        if rect(L.prepare_slots[SLOT_KEYS[i]]).has_point(p):
            return tap_slot(i)
    var cards: Array = L.prepare_cards
    for i in range(mini(cards.size(), selectable().size())):
        if rect(cards[i]).has_point(p):
            return tap_hero(str(selectable()[i]))
    if rect(L.prepare_start).has_point(p):
        return start_team()
    if layout("page_back").has_point(p):
        overlay = "home"
        return "back"
    return "blocked"

# First tap selects a slot, tapping it again deselects, tapping another slot swaps the two.
# A locked slot (KES-C-47) only says which stage opens it.
func tap_slot(i: int) -> String:
    notice = ""
    if not roster.slot_open(i):
        notice = slot_lock_text(i)
        return "locked"
    if pick_slot < 0:
        pick_slot = i
        return "slot:%d" % i
    if pick_slot == i:
        pick_slot = -1
        return "slot:none"
    var ids := TeamRules.slots(draft)
    var t = ids[pick_slot]
    ids[pick_slot] = ids[i]
    ids[i] = t
    draft = TeamRules.from_slots(ids)
    pick_slot = -1
    return "swap"

# Puts a hero into the selected slot (or the first empty one) and clears the selection.
# Tapping the hero already in that slot empties it. A hero already in another slot is
# refused with the reason; the draft and the selection stay as they were.
func tap_hero(id: String) -> String:
    var ids := TeamRules.slots(draft)
    var slot := pick_slot
    if slot < 0:
        slot = ids.find(null)
        if slot < 0 or not roster.slot_open(slot):
            # Every open slot is taken: pick one to replace (or a locked one says how it opens).
            notice = text("team_pick_slot") if slot < 0 else text("team_full") % slot_lock_text(slot)
            return "rejected"
    ids[slot] = null if ids[slot] == id else id
    var cand := TeamRules.from_slots(ids)
    var r := TeamRules.validate(cand, roster, data, false)
    if not r.ok:
        notice = reason_text(r)
        return "rejected"
    draft = cand
    notice = ""
    pick_slot = -1
    return "hero:" + id

# Fields the draft if the roster accepts it; otherwise shows why and changes nothing, then
# starts home's 出战 stage.
func start_team() -> String:
    var r: Dictionary = roster.set_team(draft)
    if not r.ok:
        notice = reason_text(r)
        return "rejected"
    profile = Profile.with_team(profile, roster.team)
    save()
    new_run(home_stage())
    return "start"

# KES-C-47: "通关 1-2 解锁" for a locked slot ("" for an open one).
func slot_lock_text(i: int) -> String:
    if roster.slot_open(i):
        return ""
    return text("slot_locked") % stage_code(TeamRules.unlock_stage(data, i))

# KES-C-47 result line for a slot this run opened ("" when none did): who joined it, if anyone.
func slot_line() -> String:
    var i := new_slot()
    if i < 0:
        return ""
    var hero := str(receipt.get("slot_hero", ""))
    if hero != "":
        return text("slot_join_line") % [i + 1, hero_names.get(hero, hero), text("slot_" + SLOT_KEYS[i])]
    return text("slot_open_line") % [i + 1, text("slot_" + SLOT_KEYS[i])]

# The index of the slot this run's result opened, -1 when none did.
func new_slot() -> int:
    var n := int(receipt.get("slots", 0))
    return n - 1 if n > 0 and not trial else -1

# "1-2": the chapter and stage number of a stage, as in stage_label.
func stage_code(id: String) -> String:
    var base := Nightmare.normal_of(data, id)
    if base != id:
        return text("nightmare_stage") % stage_code(base)      # KES-C-142: "噩梦 1-2"
    var at: Array = Campaign.locate(data.battle, id)
    return text("stage_code") % [at[0] + 1, at[1] + 1] if at[0] >= 0 else id

func reason_text(r: Dictionary) -> String:
    var t := text("team_err_" + str(r.code))
    return t % hero_names.get(r.hero, r.hero) if "%s" in t else t


func prepare_model() -> Dictionary:
    var ids := TeamRules.slots(draft)
    var slots: Array = []
    for i in range(ids.size()):
        var id = ids[i]
        slots.append({"index": i, "key": SLOT_KEYS[i], "label": text("slot_" + SLOT_KEYS[i]),
            "hero": "" if id == null else id, "name": text("slot_empty") if id == null else hero_names[id],
            "skill": "" if id == null else "、".join(slot_names(str(id))), "selected": pick_slot == i,
            "triggers": true,
            "loan": id != null and roster.status(id) not in ["owned", ""],
            "locked": not roster.slot_open(i), "lock_text": slot_lock_text(i),
            "lock_code": stage_code(TeamRules.unlock_stage(data, i)) if not roster.slot_open(i) else ""})
    var cards: Array = []
    var stars_on := feature_open("hero_star")      # KES-C-80: hero stars show from 1-4 on
    for id in selectable():
        var info: Dictionary = heroes_info[id]
        var f := str(info.faction)
        var sb := Progression.star_bonus(data, Progression.hero_star(profile, id, data))   # KES-C-61
        cards.append({"hero": id, "name": hero_names[id], "tier": str(info.tier),
            "faction": str(data.team.factions[f].name), "loan": roster.status(id) not in ["owned", ""],
            "slot": ids.find(id), "role": "", "skill": "、".join(slot_names(str(id))),
            "desc": hero_desc(str(id)), "star": sb.star, "star_text": text("hero_star") % sb.star if stars_on else "",
            "star_damage": text("star_damage") % sb.damage if stars_on else "", "star_hp": text("star_hp_bonus") % sb.hp if stars_on else ""})
    var lines: Array = []
    var fx := TeamRules.factions(draft, data)
    for f in fx.active:
        var cfg: Dictionary = data.team.factions[f]
        if TeamRules.faction_benefits(draft, data, f):
            lines.append(text("faction_pair") % [cfg.name, cfg.desc])
        else:
            lines.append(text("faction_none") % cfg.name)
    if fx.banner != "":
        lines.append(text("banner"))
    return {"slots": slots, "cards": cards, "factions": lines, "notice": notice,
        "can_start": TeamRules.validate(draft, roster, data).ok}

# ---- models for the view ----

# Ledger gold kept if the run ended now (kills and whole waves; never the win bonus).
func kept_gold() -> int:
    var g := 0
    for k in sim.ledger:
        if not str(k).begins_with("win") and str(k) != "end":
            g += int(sim.ledger[k])
    return g

func hud() -> Dictionary:
    var waves: Array = []
    var started := 0
    for w in sim.waves:
        var state := "pending"
        if w.cleared:
            state = "cleared"
        elif w.spawned:
            state = "active"
        if w.spawned:
            started += 1
        waves.append(state)
    # KES-C-66: battle time counted up (frozen at the goal during a boss death show).
    var run_ticks: int = sim.goal_tick if sim.goal_tick >= 0 else sim.fight_ticks()
    var elapsed: float = float(run_ticks) / sim.hz
    var secs := floori(elapsed + 0.0001)
    var wave_label: String = text("wave") % [maxi(1, started), sim.waves.size()]
    var wave_icon := "icon_wave"
    if not sim.field.is_empty():
        # KES-C-30 field stages: progress is kills toward the goal, or the boss's HP.
        if sim.goal_cfg.has("boss"):
            wave_label = text("goal_boss") % boss_percent()
            wave_icon = ""
        elif sim.goal_cfg.has("kills"):
            wave_label = text("goal_kills") % [sim.kills, int(sim.goal_cfg.kills)]
            wave_icon = "icon_skull"
        elif dungeon_sim():     # KES-C-116: the clear goal: enemies left on the map
            wave_label = str(data.dungeon.text.left) % sim.mobs_left()
            wave_icon = "icon_skull"
    return {
        "waves": waves, "wave_label": wave_label, "wave_icon": wave_icon,
        "hp": sim.team_hp, "max_hp": sim.max_hp, "shield": sim.shield,
        "time": elapsed, "timer": "%d:%02d" % [floori(secs / 60.0), secs % 60],
        "star_ok": run_ticks <= sim.ticks(sim.star_time()) or not bool(receipt.get("rated", feature_open("stars"))),
        "next_wave": overlay == "" and sim.can_call_next_wave(),
        "avatars": avatars(), "overlay": overlay,
        "guide": guide_model(),
        "huddle": huddle_model(), "huddle_guide": huddle_guide_model(),
        "level_on": Upgrades.enabled(sim), "level": int(sim.up.get("level", 1)),
        "xp": int(sim.up.get("xp", 0)), "xp_need": Upgrades.need(sim) if Upgrades.enabled(sim) else 0,
        "boons": boons_model(),
        "hero_toasts": hero_toasts(),
    }

# KES-C-132: the shrine boons running now, for the HUD chips under the top bar: [{kind, name, line,
# color, left (whole seconds), share (of the time left), rect}]. Empty off the dungeon or with none.
func boons_model() -> Array:
    if not dungeon_sim() or not sim.has_method("shrine_boons") or not overlay in ["", "pause", "confirm", "levelup", "falling"]:
        return []
    var L: Dictionary = ui.layout.get("boons", {"x": 24, "y": 196, "w": 196, "h": 44, "gap": 8})
    var out: Array = []
    for b in sim.shrine_boons():
        var i := out.size()
        b["left_s"] = ceili(float(b.left))
        b["share"] = clampf(float(b.left) / maxf(0.001, float(b.full)), 0.0, 1.0)
        b["text"] = text("boon") % [b.name, b.left_s]
        b["rect"] = Rect2(float(L.x), float(L.y) + i * (float(L.h) + float(L.gap)), float(L.w), float(L.h))
        out.append(b)
    return out

# KES-C-129: one line at the top for each hero level the kills gave in the last ui.json
# fx.hero_toast_sec of battle time ("布鲁诺 升到 4 级 · 天赋点 +1"), newest last; age 0..1. The
# battle goes on (sim ticks: the lines wait while a panel is open).
func hero_toasts() -> Array:
    var out: Array = []
    var span: int = sim.ticks(float(ui.fx.get("hero_toast_sec", 2.5)))
    for u in sim.hx.get("ups", []):
        var age: int = sim.tick_count - int(u.tick)
        if age < span:
            out.append({"hero": str(u.hero), "level": int(u.level), "age": float(age) / span,
                "text": text("hero_level_up") % [hero_names.get(str(u.hero), str(u.hero)), int(u.level), 1]})
    return out

# Goal boss HP left in whole percent (0 once it is down).
func boss_percent() -> int:
    for m in sim.mobs:
        if m.id == sim.boss_id:
            return ceili(100.0 * float(m.hp) / float(m.max_hp))
    return 0

# Hero chips in the top band (KES-C-89; was the bottom row): left assist, lead, right assist (docs/02). progress 0..1 fills the ring;
# pips counts a passive's hits toward its trigger. An empty aid slot shows hero "".
# loan marks a borrowed hero ("试用", docs/03); an empty slot still locked (KES-C-47) is "locked".
func avatars() -> Array:
    var order := [1, 0, 2]
    var out: Array = []
    for i in order:
        var h := {}
        for x in sim.heroes:
            if x.slot == i:
                h = x
        if h.is_empty():
            out.append({"hero": "", "index": i, "role": "assist", "progress": 0.0, "ready": false, "pips": -1,
                "pips_max": 0, "returning": false, "loan": false, "empty": true,
                "locked": not trial and not roster.slot_open(i)})
            continue
        var id: String = h.stats.id
        # KES-C-59: the hero's own HP and shield, down, and the revive count still open.
        var a := {"hero": id, "index": i, "role": "",
            "progress": 1.0, "ready": true, "pips": -1, "pips_max": 0, "returning": h.returning,
            "loan": trial or roster.status(id) not in ["owned", ""], "empty": false,
            "hp": int(h.hp), "max_hp": int(h.max_hp), "shield": int(h.shield), "down": bool(h.down),
            "revivable": sim.can_revive(h)}
        # KES-C-102 (design KES-C-94 9.4): the hero's level, its mana and each slotted skill in cast
        # order: its glyph and school, the whole seconds of cooldown left (dimmed with the number),
        # short of mana when ready but the mana is under its cost (dimmed with 蓝). progress / ready:
        # the first slot's cooldown (the old ring; tests).
        var c: Dictionary = h.combat
        var skills: Array = []
        for ab in c.slots:
            var full := maxi(1, roundi(float(ab.get("cooldown", 1.0)) * sim.hz))
            var left := maxi(0, int(c.ready.get(ab.id, 0)) - sim.tick_count)
            var cost := float(ab.get("mana_cost", 0.0)) * float(c.get("cost_mult", 1.0))
            skills.append({"id": str(ab.id), "glyph": skill_glyph(str(ab.id)), "school": str(ab.get("school", "")),
                "left": float(left) / sim.hz, "secs": ceili(float(left) / sim.hz), "cooling": left > 0,
                "no_mana": left == 0 and float(c.mana) < cost - 0.000001, "progress": 1.0 - float(mini(left, full)) / full})
        if not skills.is_empty():
            a.progress = skills[0].progress
            a.ready = not skills[0].cooling
        a.merge({"skills": skills, "slots": Heroes.slot_count(data), "mana": float(c.get("mana", 0.0)),
            "mana_max": float(c.get("mana_max", 0.0)), "level": int(h.get("lo", {}).get("level", 1))}, true)
        out.append(a)
    return out

func result_model() -> Dictionary:
    return _result

func _build_result() -> Dictionary:
    var r: Dictionary = sim.result()
    var total := 0
    for w in sim.stage.get("waves", []):
        for n in Content.wave_units(w).values():
            total += int(n)
    if not sim.field.is_empty():
        total = int(sim.goal_cfg.get("kills", 0))   # field: the kill goal (0: boss stage)
    if dungeon_sim():
        total = int(sim.total_mobs)                 # KES-C-116: every enemy on the map
    var kill_gold := 0
    var wave_gold := 0
    var win_gold := 0
    var end_gold := 0
    var elite_gold := 0
    var pick_gold := 0
    for k in sim.ledger:
        var g := int(sim.ledger[k])
        if str(k).begins_with("kill:"):
            kill_gold += g
        elif str(k).begins_with("wave:"):
            wave_gold += g
        elif str(k) == "end":
            end_gold += g
        elif str(k).begins_with("elite:"):
            elite_gold += g             # KES-C-130
        elif str(k).begins_with("pick:"):
            pick_gold += g              # KES-C-132: coins picked up from the ground
        else:
            win_gold += g
    var worst := ""
    var worst_dmg := 0
    for u in team_damage_by_unit:
        if int(team_damage_by_unit[u]) > worst_dmg:
            worst = u
            worst_dmg = int(team_damage_by_unit[u])
    var hint := ""
    if r.outcome == "defeat":
        hint = str(ui.hints.get(worst, "")) if r.reason == "hp" and worst != "" else ""
    var reason_text := text("reason_" + r.reason)
    var clear_id := Nightmare.normal_of(data, stage_id)     # KES-C-142: a nightmare stage says its stage's line
    if r.reason == "clear" and ui.get("stage_clear", {}).has(clear_id):
        reason_text = str(ui.stage_clear[clear_id])
    # The first clear shown is what the profile booked, not the run's own preview.
    var first := str(receipt.get("first", ""))
    var table := Progression.gear_table(data)
    var first_name: String = table[first].name if table.has(first) else ""
    # Drops as booked. C-33: every drop is a copy at its quality, a first copy marked new;
    # receipts booked before C-33 may still list a repeat dismantled into scrap.
    var drop_parts: Array = []
    for d in receipt.get("drops", []):
        if d.has("uid"):
            # KES-C-99: a chest item (new gear on): in the bag, the stash, or sold over a full stash.
            match str(d.get("to", "bag")):
                "stash":
                    drop_parts.append(text("drop_stash") % str(d.name))
                "sold":
                    drop_parts.append(text("drop_sold") % [str(d.name), int(d.get("coins", 0))])
                _:
                    drop_parts.append(str(d.name))
            continue
        var nm: String = table[d.gear].name if table.has(d.gear) else str(d.gear)
        if d.has("q"):
            nm = Progression.item_name(data, str(d.gear), int(d.q))
        if d.new:
            drop_parts.append(text("drop_new") % nm)
        elif int(d.get("scrap", 0)) > 0:
            drop_parts.append(text("drop_scrap") % [nm, int(d.scrap)])
        else:
            drop_parts.append(nm)
    # KES-C-130: the elites' items (booked on any outcome), named as the chest's are.
    var find_parts: Array = []
    for d in receipt.get("finds", []):
        match str(d.get("to", "bag")):
            "stash":
                find_parts.append(text("drop_stash") % str(d.name))
            "sold":
                find_parts.append(text("drop_sold") % [str(d.name), int(d.get("coins", 0))])
            _:
                find_parts.append(str(d.name))
    return {
        "finds": receipt.get("finds", []).duplicate(true),
        "finds_line": text("elite_finds") % "、".join(find_parts) if not find_parts.is_empty() else "",
        "outcome": r.outcome, "reason": r.reason, "title": text(r.outcome), "reason_text": reason_text,
        "headline": text("headline_" + r.reason) if r.outcome == "defeat" else text(r.outcome),
        "stage": stage_id, "stage_label": stage_label(), "next": next_stage_id(),
        "time": r.time, "hp": r.hp, "max_hp": sim.max_hp, "kills": r.kills, "total": total,
        "gold": int(receipt.get("coins", r.gold)), "kill_gold": kill_gold, "wave_gold": wave_gold, "win_gold": win_gold,
        "end_gold": end_gold, "elite_gold": elite_gold, "pick_gold": pick_gold, "xp": int(receipt.get("xp", r.xp)),
        "tickets": int(receipt.get("tickets", 0)),
        "first_clear": first, "first_clear_name": first_name,
        "run_id": run_id, "save_failed": save_dirty, "coins_total": coins(), "heroes_xp": receipt.get("heroes_xp", {}),
        "worst_unit": worst, "worst_damage": worst_dmg,
        "worst_name": str(ui.unit_names.get(worst, worst)), "hint": hint,
        "stars": r.stars, "star_labels": star_labels(), "trial": trial,
        "rated": bool(receipt.get("rated", true)), "unlocks": result_unlocks(),     # KES-C-80
        "drops": receipt.get("drops", []).duplicate(true), "scrap": int(receipt.get("scrap", 0)), "chest": str(receipt.get("chest", "")),
        "drops_line": text("drops") % "、".join(drop_parts) if not drop_parts.is_empty() else "",
        "slot_line": slot_line(),
        "star_row": star_rows(),
        "boss": not sim.field.is_empty() and (sim.goal_cfg.has("boss") or (dungeon_sim() and sim.boss_id >= 0)),
        "cells": result_cells(first, int(receipt.get("coins", r.gold)), int(receipt.get("xp", r.xp)), int(receipt.get("tickets", 0)),
            receipt.get("drops", []), int(receipt.get("scrap", 0))),
        "haul": haul_model(r),
    }

# KES-C-140: the result's 本局拾取 again (its better marks after 全部换上 put some on), and whether that save failed.
func refresh_haul():
    if not _result.is_empty() and sim != null:
        _result["haul"] = haul_model(sim.result())
        _result["save_failed"] = save_dirty

# KES-C-132 本局拾取 on the result: the run's own items as booked (the receipt's finds, Gear.book_drops:
# in the bag, the stash, or sold over a full stash; the elites' join them once KES-C-130 is in) and the
# coins and herbs picked up, {} off a dungeon with props. {title, gold
# (coins picked up), herbs, items [{name, q, slot, icon, to, coins, uid, better (KES-C-137)}], sold, sold_coins, sold_line,
# empty, chip / chip_text (a first clear's 新功能 strip and slot line fill the panel: one reward chip instead)}.
func haul_model(r: Dictionary) -> Dictionary:
    if not dungeon_sim() or (not bool(sim.get("props_on")) and receipt.get("finds", []).is_empty()):
        return {}       # KES-C-130: an elite's item still shows here on a map without props
    var h: Dictionary = r.get("haul", {})
    var items: Array = []
    # As booked (receipt finds: the ground's and, once KES-C-130 is in, the elites'), else (a tavern trial
    # books nothing) the sim's own haul.
    var picks: Array = receipt.get("finds", []) if receipt.has("finds") or not receipt.is_empty() and not bool(receipt.get("trial", false)) \
        else h.get("items", []).map(func(it): return {"name": str(it.name), "q": int(it.q), "slot": str(it.slot), "to": "bag", "coins": 0})
    var sold := 0
    var sold_coins := 0
    var auto := 0                       # KES-C-139: of them sold by 结算时自动卖 (the rest over a full bag)
    for d in picks:
        var to := str(d.get("to", "bag"))
        if to == "sold":
            sold += 1
            sold_coins += int(d.get("coins", 0))
            if bool(d.get("auto", false)):
                auto += 1
        # KES-C-137: better (green triangle) for a hero of the team while it is still loose.
        items.append({"name": str(d.name), "q": int(d.q), "slot": str(d.slot), "to": to, "coins": int(d.get("coins", 0)),
            "icon": str(ui.get("kit_slot_icons", {}).get(str(d.slot), "icon_chest")), "uid": str(d.get("uid", "")),
            "better": to != "sold" and kit_on() and not trial and str(d.get("uid", "")) != "" and kit.team_better(str(d.uid))})
    var gold := int(receipt.get("pick_gold", h.get("gold", 0)))
    var herbs := int(h.get("herbs", 0))
    # A first clear whose 新功能 strip or slot line fills the panel (with the chest) shows the haul as one
    # reward chip: the items picked up and, over a full bag, how many were sold for how many coins.
    var crowded: bool = r.outcome == "victory" and kit_on() and not str(receipt.get("chest", "")).is_empty() \
        and (not result_unlocks().get("items", []).is_empty() or slot_line() != "")
    var chip_text: String = text("haul_chip") % items.size() + (text("haul_chip_sold") % [sold, sold_coins] if sold > 0 else "")
    return {"title": text("haul_title"), "gold": gold, "herbs": herbs, "items": items, "sold": sold, "sold_coins": sold_coins,
        "chip": crowded, "chip_text": chip_text,
        "sold_line": sold_line(sold, auto, sold_coins), "auto_sold": auto,
        "empty": gold == 0 and herbs == 0 and items.is_empty(), "empty_text": text("haul_empty")}

# KES-C-139: 本局拾取's sold line: over a full bag, by 结算时自动卖, or both ("" when none sold).
func sold_line(sold: int, auto: int, coins: int) -> String:
    if sold <= 0:
        return ""
    if auto <= 0:
        return text("haul_sold") % [sold, coins]
    if auto >= sold:
        return text("haul_auto_sold") % [sold, coins]
    return text("haul_both_sold") % [auto, sold - auto, coins]

# KES-C-79 result rewards as a row of cells (icon + number or name): the first clear item
# (tag 首通), coins, XP, tickets, then the drops with one cell per template and quality
# (border in its quality colour, n copies, tag 新 for a first copy) and scrap from old receipts.
# At most result_cells per_row × rows cells. KES-C-80: tickets only once 酒馆 is open (before
# that they are booked but not shown).
func result_cells(first: String, gold: int, xp: int, tix: int, drops: Array, scrap_gain: int) -> Array:
    var cells: Array = []
    var table := Progression.gear_table(data)
    if table.has(first):
        cells.append({"icon": str(ui.slot_icons.get(str(table[first].slot), "icon_chest")), "text": str(table[first].name), "q": -1,
            "tag": text("first_tag"), "gear": true})
    cells.append({"icon": "icon_gold", "text": text("plus") % gold, "q": -1, "tag": "", "gear": false})
    if xp > 0:
        cells.append({"icon": "icon_xp", "text": text("plus") % xp, "q": -1, "tag": "", "gear": false})
    if tix > 0 and feature_open("tavern"):
        cells.append({"icon": "icon_ticket", "text": text("plus") % tix, "q": -1, "tag": "", "gear": false})
    var by := {}
    for d in drops:
        if d.has("uid"):
            continue          # KES-C-100: a chest item is on the chest's cards (kit.chest_model), not a cell
        var key := "%s|%d" % [d.gear, int(d.get("q", -1))]
        if not by.has(key):
            var g: Dictionary = table.get(str(d.gear), {"slot": "", "name": str(d.gear)})
            by[key] = {"icon": str(ui.slot_icons.get(str(g.slot), "icon_chest")), "text": str(g.name), "q": int(d.get("q", -1)),
                "n": 0, "tag": "", "gear": true}
            cells.append(by[key])
        by[key].n += 1
        if d.new:
            by[key].tag = text("levelup_new")
    if scrap_gain > 0:
        cells.append({"icon": "icon_scrap", "text": text("plus") % scrap_gain, "q": -1, "tag": "", "gear": false})
    var cap: int = int(ui.layout.result_cells.per_row) * int(ui.layout.result_cells.rows)
    return cells.slice(0, cap)

# KES-C-61: the star bonus each fielded hero fought with, in slot order: {hero, name, star,
# damage, hp} (whole percents). Empty outside a battle.
func star_rows() -> Array:
    var rows: Array = []
    if sim == null:
        return rows
    for id in TeamRules.slots(sim.team):
        if id != null:
            var sb := Progression.star_bonus(data, sim.hero_star(str(id)))
            sb.merge({"hero": str(id), "name": hero_names[id]}, true)
            rows.append(sb)
    return rows

# Wave choice panel title (timed-wave stages only; KES-C-32 field stages level up instead).
func choice_title() -> String:
    return text("choice_title") % int(sim.bcfg.wave_choice.after_wave)

func choice_model() -> Array:
    var o: Dictionary = sim.bcfg.wave_choice.options
    return [
        {"id": "rush", "title": text("rush"), "desc": text("rush_desc") % str(o.rush.attack_interval)},
        {"id": "regroup", "title": text("regroup"),
            "desc": text("regroup_desc") % [roundi(float(o.regroup.heal_ratio) * 100), int(o.regroup.shield)]},
    ]

# KES-C-77: the card rects for the open offer: three in a row, or (博闻) four in two rows on
# the taller levelup_panel4.
func levelup_rects() -> Array:
    var four: bool = sim.up.get("offer", []).size() > ui.layout.levelup_cards.size()
    return (ui.layout.levelup_cards4 if four else ui.layout.levelup_cards).map(func(a): return rect(a))

func levelup_panel() -> Rect2:
    return layout("levelup_panel4" if sim.up.get("offer", []).size() > ui.layout.levelup_cards.size() else "levelup_panel")

# KES-C-32 level-up panel: title, one card per offered upgrade (with its tap rect) and the
# upgrades already taken.
func levelup_model() -> Dictionary:
    var cards: Array = []
    var offer: Array = sim.up.get("offer", [])
    var rects := levelup_rects()
    for i in range(mini(offer.size(), rects.size())):
        var c: Dictionary = Upgrades.card(sim, offer[i])
        c["rect"] = rects[i]
        c["tag"] = text("levelup_evolve") if c.evolve else (text("levelup_new") if c.from == 0 and not c.fallback else
            (text("levelup_lv") % [c.from, c.to] if not c.fallback else ""))
        cards.append(c)
    var owned: Array = Upgrades.owned(sim)
    var parts: Array = owned.map(func(o): return "%s%s" % [o.name, "" if o.evolved else str(o.level)])
    return {"title": text("levelup_title") % int(sim.up.get("level", 1)), "cards": cards, "owned": owned,
        "owned_line": text("levelup_owned") % "、".join(parts) if not parts.is_empty() else ""}

# ---- spends (K06b; KES-C-79: forging on the hero page, the level in its popup) ----

func grow_craft(id: String) -> String:
    var r := Progression.craft(profile, new_id("req"), id, data)
    var nm: String = Progression.gear_table(data).get(id, {}).get("name", id)
    return _apply_op(r, "craft", text("grow_ok_craft") % [nm, int(r.receipt.get("scrap", 0))])


# Accepted: the new body becomes the profile and is saved (a failed write keeps it and
# retries before the next run, as for settlements). Rejected: nothing changes, the
# reason is shown.
func _apply_op(r: Dictionary, what: String, ok_text: String) -> String:
    last_op = r
    if not r.ok:
        grow_notice = op_reason(r)
        grow_notice_ok = false
        return "rejected"
    if not r.duplicate:
        profile = r.body
        save()
    grow_notice = ok_text
    grow_notice_ok = true
    return what

# ---- skill talent tree page (KES-C-101 rules; KES-C-102 the big tree, design KES-C-94 9.2 plan A) ----
#
# One hero's class tree (Heroes, data/talent_trees.json) at its big-tree coordinates on a canvas
# (ui.json tree_canvas) that drags up and down (sideways too once zoomed wider than the screen)
# and pinches to zoom (tree_view.zoom; a mouse wheel zooms on desktop). The mini map on the left
# (tree_map) shows the whole tree and the part in view; a press on it jumps there. The page opens
# on the highest lit hub. A press on a node selects it (nothing is spent): the detail area under
# the canvas shows it (a skill: its numbers now and at the next level, mana, cooldown, the next
# milestone, the variant chosen) and why it cannot take a point now; the one main button invests
# (学会 / 升级 / 点亮) or switches a group (改选, no cost). 重置 asks first (L3 popup: 取消 / 重置),
# then gives every point back for free (design 3). The header's portrait and name show the next
# owned hero. tree_hero: the hero shown; tree_scroll the tree y at the canvas centre line, tree_pan
# the sideways offset in screen px, tree_zoom on top of tree_view.base.
var tree_hero := ""
var tree_scroll := 0.0
var tree_pan := 0.0
var tree_zoom := 1.0
var _tptr := {}                # canvas pointers: id -> {start, last, moved}
var _pinch := {}               # {d0, z0, anchor (tree point)} while two pointers are down

func open_tree(hero := "") -> String:
    if overlay not in ["home", "hero"]:
        return "blocked"
    var ids := tree_heroes()
    if ids.is_empty():
        return "blocked"
    overlay = "tree"
    grow_notice = ""
    grow_notice_ok = true
    tree_confirm = false
    tree_hero = hero if ids.has(hero) else (str(roster.team.lead) if ids.has(str(roster.team.lead)) else str(ids[0]))
    tree_focus = ""
    for id in Heroes.tree_ids(data, tree_hero):
        if Heroes.block(tree_entry(), data, tree_hero, id).code == "":
            tree_focus = id
            break
    if tree_focus == "":
        tree_focus = Heroes.skill_node(data, tree_hero, Heroes.starter(data, tree_hero))
    tree_zoom = 1.0
    tree_pan = 0.0
    _tptr = {}
    _pinch = {}
    tree_home()
    return "tree"

# Owned heroes with a class, in team.json selectable order.
func tree_heroes() -> Array:
    return data.team.selectable.filter(func(id): return Heroes.owned(profile, str(id)) and Heroes.known(data, str(id)))

func tree_entry() -> Dictionary:
    return Heroes.entry(profile, tree_hero, data)

func tcfg() -> Dictionary:
    return ui.layout.tree_view

func tree_scale() -> float:
    return float(tcfg().base) * tree_zoom

func _trunk_x() -> float:
    return float(data.talent_trees.get("trunk_x", 360))

# Screen position of a big-tree point.
func tree_xy(pos) -> Vector2:
    var c := layout("tree_canvas")
    var s := tree_scale()
    return Vector2(float(tcfg().trunk_x) + tree_pan + (float(pos[0]) - _trunk_x()) * s,
        c.position.y + c.size.y * 0.5 + (float(pos[1]) - tree_scroll) * s)

# The big-tree point under screen position p.
func tree_at(p: Vector2) -> Vector2:
    var c := layout("tree_canvas")
    var s := tree_scale()
    return Vector2(_trunk_x() + (p.x - float(tcfg().trunk_x) - tree_pan) / s, tree_scroll + (p.y - c.position.y - c.size.y * 0.5) / s)

# The tree's extent in tree coordinates: x [min, max] and y [top, bottom], padded (tree_view.pad).
func tree_bounds() -> Rect2:
    var pad: Array = tcfg().pad
    var lo := Vector2(INF, INF)
    var hi := Vector2(-INF, -INF)
    var pts: Array = []
    for id in Heroes.tree_ids(data, tree_hero):
        pts.append(Heroes.node(data, id).pos)
    for h in Heroes.hubs(data):
        pts.append(h.pos)
    for q in pts:
        lo = Vector2(minf(lo.x, float(q[0])), minf(lo.y, float(q[1])))
        hi = Vector2(maxf(hi.x, float(q[0])), maxf(hi.y, float(q[1])))
    if pts.is_empty():
        return Rect2(0, 0, 720, 720)
    return Rect2(lo - Vector2(float(pad[0]), float(pad[1])), hi - lo + Vector2(float(pad[0]), float(pad[1])) * 2.0)

# Keeps the view on the tree: the canvas never scrolls past the padded tree (a tree shorter than
# the canvas sits in its middle), and sideways only as far as a zoomed tree is wider than the screen.
func _tree_clamp():
    var zr: Array = tcfg().zoom
    tree_zoom = clampf(tree_zoom, float(zr[0]), float(zr[1]))
    var c := layout("tree_canvas")
    var b := tree_bounds()
    var s := tree_scale()
    var half := c.size.y * 0.5 / s
    if b.size.y <= half * 2.0:
        tree_scroll = b.get_center().y
    else:
        tree_scroll = clampf(tree_scroll, b.position.y + half, b.end.y - half)
    var wide := maxf(0.0, (b.size.x * s - c.size.x) * 0.5)
    tree_pan = clampf(tree_pan, -wide, wide) if wide > 0.0 else 0.0

# The highest lit hub at tree_view.lit_at of the canvas height (its nodes above it in view).
func tree_home():
    var c := layout("tree_canvas")
    var e := tree_entry()
    var y := 0.0
    var found := false
    for h in Heroes.hubs(data):
        if Heroes.hub_lit(e, data, tree_hero, int(h.id)) and (not found or float(h.pos[1]) < y):
            y = float(h.pos[1])
            found = true
    tree_scroll = y - c.size.y * (float(tcfg().lit_at) - 0.5) / tree_scale()
    tree_pan = 0.0
    _tree_clamp()

func tree_node_size(id: String) -> float:
    return float(tcfg().sizes.get(str(Heroes.node(data, id).get("kind", "")), 52)) * tree_scale()

func tree_node_rect(id: String) -> Rect2:
    var c := tree_xy(Heroes.node(data, id).pos)
    var w := tree_node_size(id)
    return Rect2(c - Vector2(w, w) * 0.5, Vector2(w, w))

# A node's rect for taps: at least 64 px across, inside the canvas.
func _tap_rect(id: String) -> Rect2:
    var r := tree_node_rect(id)
    var g := maxf(0.0, (64.0 - r.size.x) * 0.5)
    return r.grow(g)

# Every node of the hero's tree (all hubs: the canvas shows them as it scrolls).
func tree_ids() -> Array:
    return Heroes.tree_ids(data, tree_hero)

# Node IDs with a part on the canvas now.
func tree_visible() -> Array:
    var c := layout("tree_canvas")
    return tree_ids().filter(func(id): return c.intersects(tree_node_rect(str(id))))

# The node under p ("" none).
func tree_hit(p: Vector2) -> String:
    if not layout("tree_canvas").has_point(p):
        return ""
    for id in tree_ids():
        if _tap_rect(str(id)).has_point(p):
            return str(id)
    return ""

func _press_tree(p: Vector2, id := -1) -> String:
    if tree_confirm:
        var C: Dictionary = ui.layout.tree_confirm
        if rect(C.yes).has_point(p):
            tree_confirm = false
            return tree_reset()
        if rect(C.no).has_point(p):
            tree_confirm = false
            return "cancel"
        return "blocked"
    # KES-C-79: 重置 is the header's red side button, 返回 the header's.
    if layout("page_back").has_point(p):
        overlay = "home"
        return "back"
    if layout("page_side").has_point(p):
        return tree_ask_reset()
    if layout("tree_hero").has_point(p):
        return tree_next_hero()
    if layout("tree_act").has_point(p):
        return tree_act()
    if layout("tree_map").has_point(p):
        return tree_map_jump(p)
    if layout("tree_canvas").has_point(p):
        _tptr[id] = {"start": p, "last": p, "moved": false}
        if _tptr.size() == 2:
            _pinch_begin()
            return "pinch"
        var hit := tree_hit(p)
        if hit != "" and _tptr.size() == 1:
            return tree_tap(hit)
        return "canvas"
    return "blocked"

# A canvas finger moved: one finger drags the tree (after tree_view.slop px), two pinch.
func tree_move(id: int, p: Vector2):
    if not _tptr.has(id):
        return
    var t: Dictionary = _tptr[id]
    var last: Vector2 = t.last
    t.last = p
    if not bool(t.moved) and p.distance_to(t.start) < float(tcfg().slop):
        return
    t.moved = true
    if _tptr.size() >= 2:
        if _pinch.is_empty():
            _pinch_begin()
        _pinch_update()
        return
    var s := tree_scale()
    tree_scroll -= (p.y - last.y) / s
    tree_pan += p.x - last.x
    _tree_clamp()

func tree_release(id: int):
    _tptr.erase(id)
    if _tptr.size() < 2:
        _pinch = {}

func _two() -> Array:
    var keys: Array = _tptr.keys()
    keys.sort()
    return [_tptr[keys[0]].last, _tptr[keys[1]].last]

func _pinch_begin():
    var ps := _two()
    _pinch = {"d0": maxf(1.0, (ps[0] as Vector2).distance_to(ps[1])), "z0": tree_zoom, "anchor": tree_at((ps[0] + ps[1]) * 0.5)}

# Zoom by the fingers' spread since the pinch began, the tree point first under their midpoint kept there.
func _pinch_update():
    var ps := _two()
    tree_zoom_at((ps[0] + ps[1]) * 0.5, float(_pinch.z0) * (ps[0] as Vector2).distance_to(ps[1]) / float(_pinch.d0), _pinch.anchor)

# Zoom to z (clamped) with tree point anchor (default: the one under p) at screen p.
func tree_zoom_at(p: Vector2, z: float, anchor = null):
    var a: Vector2 = anchor if anchor != null else tree_at(p)
    var zr: Array = tcfg().zoom
    tree_zoom = clampf(z, float(zr[0]), float(zr[1]))
    var c := layout("tree_canvas")
    var s := tree_scale()
    tree_scroll = a.y - (p.y - c.position.y - c.size.y * 0.5) / s
    tree_pan = p.x - float(tcfg().trunk_x) - (a.x - _trunk_x()) * s
    _tree_clamp()

# Desktop: the mouse wheel over the canvas zooms by tree_view.wheel a notch.
func tree_wheel(p: Vector2, notches: float) -> bool:
    if overlay != "tree" or tree_confirm or not layout("tree_canvas").has_point(p):
        return false
    tree_zoom_at(p, tree_zoom * pow(float(tcfg().wheel), notches))
    return true

# The mini map: the padded tree scaled uniformly into tree_map, centred. {rect, scale, origin}.
func _map_fit() -> Dictionary:
    var m := layout("tree_map")
    var b := tree_bounds()
    var k := minf((m.size.x - 8.0) / b.size.x, (m.size.y - 8.0) / b.size.y)
    var o := m.get_center() - b.get_center() * k
    return {"rect": m, "k": k, "o": o}

func _map_xy(pos, f: Dictionary) -> Vector2:
    return Vector2(float(pos[0]), float(pos[1])) * float(f.k) + (f.o as Vector2)

# A press on the mini map centres the canvas on that height of the tree.
func tree_map_jump(p: Vector2) -> String:
    var f := _map_fit()
    tree_scroll = (p.y - (f.o as Vector2).y) / float(f.k)
    _tree_clamp()
    return "map"

func tree_map_model() -> Dictionary:
    var f := _map_fit()
    var e := tree_entry()
    var c := layout("tree_canvas")
    var tl := tree_at(c.position)
    var br := tree_at(c.end)
    var hubs: Array = []
    for h in Heroes.hubs(data):
        hubs.append({"pos": _map_xy(h.pos, f), "lit": Heroes.hub_lit(e, data, tree_hero, int(h.id))})
    var dots: Array = []
    for id in tree_ids():
        dots.append({"pos": _map_xy(Heroes.node(data, id).pos, f), "lit": Heroes.rank(e, id) > 0})
    var v0 := _map_xy([tl.x, tl.y], f)
    var v1 := _map_xy([br.x, br.y], f)
    var m: Rect2 = f.rect
    var view := Rect2(v0, v1 - v0).intersection(m.grow(-2))
    var trunk: Array = []
    if not hubs.is_empty():
        trunk = [hubs[0].pos + Vector2(0, 60.0 * float(f.k)), hubs[hubs.size() - 1].pos]
    return {"rect": m, "hubs": hubs, "dots": dots, "view": view, "trunk": trunk}

func tree_next_hero() -> String:
    var ids := tree_heroes()
    if ids.size() < 2:
        return "blocked"
    var h := str(ids[(ids.find(tree_hero) + 1) % ids.size()])
    overlay = "home"
    open_tree(h)
    return "hero"

func tree_tap(id: String) -> String:
    if not Heroes.tree_ids(data, tree_hero).has(id):
        return "blocked"
    tree_focus = id
    grow_notice = ""
    return "focus"

# The main button: one point into the selected node (or its group switch); any other state is
# refused with the reason (nothing changes).
func tree_act() -> String:
    var nd := Heroes.node(data, tree_focus)
    if nd.is_empty():
        grow_notice = ""
        return "blocked"
    var r := Heroes.invest(profile, new_id("req"), tree_hero, tree_focus, data)
    var rk := int(r.receipt.get("rank", 0))
    var ok := text("tree_ok_switch") % str(nd.name) if str(r.receipt.get("switched", "")) != "" \
        else text("tree_ok_rank") % [str(nd.name), rk, int(nd.max)]
    return _apply_op(r, "unlock", ok)

# Select a node and act on it (tests, tools).
func tree_light(id: String) -> String:
    tree_tap(id)
    return tree_act()

# 重置 asks first (the confirm box names the points back); nothing spent is refused at once.
func tree_ask_reset() -> String:
    if Heroes.points_spent(tree_entry(), data, tree_hero) == 0:
        return tree_reset()
    tree_confirm = true
    return "confirm"

func tree_reset() -> String:
    var r := Heroes.reset(profile, new_id("req"), tree_hero, data)
    return _apply_op(r, "reset", text("tree_ok_reset") % int(r.receipt.get("refund", 0)))

# A node's state: full (every point in); more (has points, the next one can go in); lit_short
# (has points, no free point); open (empty, can take a point); swap (empty, its group's other
# choice is lit: a tap switches); short (empty, no free point); dark (hub not lit or a
# prerequisite short); locked (another hero's exclusive).
func tree_state(id: String) -> String:
    var e := tree_entry()
    var nd := Heroes.node(data, id)
    var rk := Heroes.rank(e, id)
    var why := str(Heroes.block(e, data, tree_hero, id).code)
    if rk >= int(nd.max):
        return "full"
    if rk > 0:
        return "more" if why == "" else "lit_short"
    match why:
        "":
            return "swap" if Heroes.sibling_lit(e, data, id) != "" else "open"
        "hero":
            return "locked"
        "points":
            return "short"
    return "dark"

const LIT_STATES := ["full", "more", "lit_short"]

func talent_icon(id: String) -> String:
    var icons: Dictionary = ui.get("talent_icons", {})
    return str(icons.get(id, icons.get("_" + str(Heroes.node(data, id).get("kind", "")), icons.get("_default", "icon_talent"))))

# What a node shows inside its shape: a skill its glyph, an enhance "+", a passive "points/max",
# a key or legend the first character of its name, a variant nothing (a small diamond).
func node_glyph(id: String) -> String:
    var nd := Heroes.node(data, id)
    match str(nd.get("kind", "")):
        "skill":
            return skill_glyph(str(nd.skill))
        "enhance":
            return "+"
        "passive":
            return "%d/%d" % [Heroes.rank(tree_entry(), id), int(nd.max)]
        "variant":
            return ""
    return str(nd.get("name", "")).left(1)

func tree_model() -> Dictionary:
    var e := tree_entry()
    var c := layout("tree_canvas")
    var s := tree_scale()
    var show := tree_visible()
    var nodes: Array = []
    for id in show:
        var nd := Heroes.node(data, id)
        var st := tree_state(id)
        var rk := Heroes.rank(e, id)
        nodes.append({"id": id, "name": str(nd.name), "kind": str(nd.kind), "state": st, "lit": LIT_STATES.has(st),
            "focus": tree_focus == id, "badge": "%d/%d" % [rk, int(nd.max)] if int(nd.max) > 1 else "",
            "rank": rk, "max": int(nd.max), "glyph": node_glyph(id), "pips": int(nd.max) if str(nd.kind) == "skill" else 0,
            "rect": tree_node_rect(id), "center": tree_node_rect(id).get_center(), "size": tree_node_size(id),
            "school": str(data.abilities.abilities.get(str(nd.get("skill", "")), {}).get("school", "")), "icon": talent_icon(id)})
    var hub_marks: Array = []
    for h in Heroes.hubs(data):
        var lit := Heroes.hub_lit(e, data, tree_hero, int(h.id))
        var hc := tree_xy(h.pos)
        var t := text("tree_hub") % [int(h.id), int(h.need)] if int(h.need) > 0 else text("tree_hub_first")
        hub_marks.append({"id": int(h.id), "pos": hc, "lit": lit, "text": t,
            "rect": Rect2(hc + Vector2(-150, 30 * s + 12), Vector2(300, 30))})
    # Links: a branch root hangs on its hub (out sideways by tree_view.hook, then up to the node);
    # every prerequisite links to its node. lit: both ends have points; open: the near end is
    # met (the node can be taken once points allow); dark: not yet.
    var links: Array = []
    for id in tree_ids():
        var nd := Heroes.node(data, id)
        var a := tree_node_rect(id).get_center()
        var reqs: Array = nd.get("req", [])
        var rk := Heroes.rank(e, id)
        if reqs.is_empty():
            for hm in hub_marks:
                if int(hm.id) == int(nd.hub):
                    var hp: Vector2 = hm.pos
                    var bend := hp + Vector2(signf(a.x - hp.x) * float(tcfg().hook) * s, 0)
                    links.append({"points": [hp, bend, a], "state": "lit" if rk > 0 else ("open" if hm.lit else "dark")})
        for r in reqs:
            var b := tree_node_rect(str(r[0])).get_center()
            var met := Heroes.rank(e, str(r[0])) >= int(r[1])
            links.append({"points": [b, a], "state": "lit" if rk > 0 and met else ("open" if met else "dark")})
    # The trunk: below the first hub, then hub to hub; a segment is gold once the hub above it is lit.
    var trunk: Array = []
    if not hub_marks.is_empty():
        trunk.append({"from": hub_marks[0].pos + Vector2(0, 90 * s), "to": hub_marks[0].pos, "lit": true})
    for k in range(hub_marks.size() - 1):
        trunk.append({"from": hub_marks[k].pos, "to": hub_marks[k + 1].pos, "lit": hub_marks[k + 1].lit})
    var spent := Heroes.points_spent(e, data, tree_hero)
    var total := Heroes.points_total(e)
    var cls := Heroes.cls(data, tree_hero)
    return {"title": text("tab_talent"), "free": Heroes.points_free(e, data, tree_hero), "spent": spent, "total": total,
        "hero": tree_hero, "hero_line": "%s · %s" % [hero_names.get(tree_hero, tree_hero), str(cls.get("name", ""))],
        "rarity": Heroes.rarity(data, tree_hero), "switch": tree_heroes().size() > 1,
        "points_line": text("tree_points") % [spent, total], "notice": grow_notice, "notice_ok": grow_notice_ok,
        "canvas": c, "scale": s, "zoom": tree_zoom, "names": tree_zoom >= float(tcfg().name_zoom),
        "nodes": nodes, "links": links, "trunk": trunk, "hubs": hub_marks, "map": tree_map_model(),
        "detail": tree_detail(), "can_reset": spent > 0, "confirm": tree_confirm, "confirm_title": text("tree_confirm"),
        "confirm_note": text("tree_confirm_note") % [hero_names.get(tree_hero, tree_hero), spent]}

const KIND_TEXT := {"skill": "tree_kind_skill", "enhance": "tree_kind_enhance", "variant": "tree_kind_variant",
    "passive": "tree_kind_passive", "key": "tree_kind_key", "legend": "tree_kind_legend"}

# The selected node for the detail area: name, kind tag (a skill: its school and shape), the rank
# now and after the next point, what it does (a skill: skill_card lines now -> next level, the next
# milestone, the variant chosen), why it cannot take a point and the main button.
func tree_detail() -> Dictionary:
    var nd := Heroes.node(data, tree_focus)
    if nd.is_empty():
        return {}
    var e := tree_entry()
    var st := tree_state(tree_focus)
    var rk := Heroes.rank(e, tree_focus)
    var mx := int(nd.max)
    var can := st in ["open", "more", "swap"]
    var kind := str(nd.kind)
    var tags: Array = [text(KIND_TEXT.get(kind, "tree_kind_passive"))]
    var lines: Array = []
    var level := text("tree_rank") % [rk, mx]
    var school := ""
    var school_name := ""
    var shape := ""
    if kind == "skill":
        var card := skill_card(tree_hero, str(nd.skill), can and rk > 0)
        tags = [card.school_name, card.shape] if card.school_name != "" else [card.shape]
        lines = card.lines
        school = card.school
        school_name = card.school_name
        shape = card.shape
        level = text("sk_lv_new") if rk == 0 else (text("sk_lv_up") % [rk, rk + 1] if can and rk < mx else text("sk_lv") % rk)
    else:
        lines.append({"label": "", "value": str(nd.get("desc", "")), "wrap": true})
        if can and mx > 1 and rk < mx:
            level = text("tree_rank_up") % [rk, mx, rk + 1, mx]
    var why: Dictionary = Heroes.block(e, data, tree_hero, tree_focus)
    var extra := ""
    var extra_bad := false
    if str(why.code) != "" and str(why.code) != "maxed":
        extra = op_reason({"code": "tree_" + str(why.code), "args": why.args})
        extra_bad = true
    elif nd.has("needs_skill") and not Heroes.equipped(e, data, tree_hero).has(str(nd.needs_skill)):
        extra = text("tree_needs_skill") % skill_name(str(nd.needs_skill))
        extra_bad = true
    elif kind == "skill" and rk > 0:
        var at := Heroes.clean_slots(e, data, tree_hero).find(str(nd.skill))
        extra = text("tree_slot") % (at + 1) if at >= 0 else text("tree_slot_none")
    var btn := ""
    var look := "off"
    match st:
        "open", "more":
            btn = text("tree_btn_learn") if kind == "skill" and rk == 0 else (text("tree_btn_up") if rk > 0 else text("tree_btn_light"))
            look = "go"
        "swap":
            btn = text("tree_btn_swap")
            look = "go"
        "full":
            btn = text("tree_btn_full")
        "short", "lit_short":
            btn = text("tree_btn_short")
        "locked":
            btn = text("tree_btn_locked")
        _:
            btn = text("tree_btn_dark")
    var desc := str(nd.get("desc", "")) if kind != "skill" else skill_line(tree_hero, str(nd.skill))
    return {"id": tree_focus, "name": str(nd.name), "kind": kind, "tag": tags[0], "tags": tags, "level": level,
        "meta": text("tree_meta") % [rk, mx], "desc": desc, "lines": lines, "school": school, "school_name": school_name, "shape": shape,
        "glyph": node_glyph(tree_focus),
        "extra": extra, "extra_bad": extra_bad, "state": st, "button": btn, "look": look,
        "cost": 0 if st == "swap" else 1, "icon": talent_icon(tree_focus)}

func skill_name(sk: String) -> String:
    return str(data.abilities.abilities.get(sk, {}).get("name", sk))

func skill_info(sk: String) -> Dictionary:
    return ui.get("skill_info", {}).get(sk, {})

# The character in a skill's icon square (ui.json skill_info glyph; placeholder for pixel icons).
func skill_glyph(sk: String) -> String:
    return str(skill_info(sk).get("glyph", skill_name(sk).left(1)))

# "{radius}" -> the row's number (whole numbers without decimals), "{buff_add%}" -> a whole percent.
func fill_row(t: String, row: Dictionary) -> String:
    var out := t
    var re := RegEx.create_from_string("\\{([a-z_]+)(%?)\\}")
    for m in re.search_all(t):
        var v := float(row.get(m.get_string(1), 0.0))
        out = out.replace(m.get_string(0), "%d%%" % roundi(v * 100.0) if m.get_string(2) == "%" else num_text(v))
    return out

static func num_text(v: float) -> String:
    if absf(v - roundf(v)) < 0.001:
        return str(roundi(v))
    return "%.1f" % v if absf(v * 10.0 - roundf(v * 10.0)) < 0.001 else "%.2f" % v

# The lit variant of a skill node's enhance ("" none).
func chosen_variant(hero: String, sn: String) -> String:
    var e := Heroes.entry(profile, hero, data)
    for id in Heroes.tree_ids(data, hero):
        var nd := Heroes.node(data, id)
        if str(nd.kind) != "variant" or Heroes.rank(e, id) == 0 or nd.get("req", []).is_empty():
            continue
        var up := Heroes.node(data, str(nd.req[0][0]))
        if not up.get("req", []).is_empty() and str(up.req[0][0]) == sn:
            return str(nd.name)
    return ""

# One class skill as the hero page and the tree's detail area show it (design KES-C-94 9.1, 9.2):
# school and shape, the level, and lines {kind, label, value, accent, pair}: value (base x level
# factor + attack or spell power; a buff skill its effect; with up the next level's after "→"),
# target, extra rows, cond, cost (mana, and the cooldown with gear as its pair), ms (the next
# milestone not reached, accent; or the last one, reached) with the chosen variant as its pair.
# An unlearned skill reads at level 1.
func skill_card(hero: String, sk: String, up := false) -> Dictionary:
    var lo := Heroes.loadout_of(profile, hero, data)
    var sn := Heroes.skill_node(data, hero, sk)
    var lv := Heroes.skill_level({"nodes": lo.nodes}, data, hero, sk)
    var mx := int(Heroes.node(data, sn).get("max", 5))
    var shown: Dictionary = lo.duplicate(true)
    if lv == 0:
        shown.nodes[sn] = 1
    var row := Heroes.skill_row(data, hero, sk, shown)
    var nxt := {}
    if up and lv > 0 and lv < mx:
        var n2: Dictionary = lo.duplicate(true)
        n2.nodes[sn] = lv + 1
        nxt = Heroes.skill_row(data, hero, sk, n2)
    var info := skill_info(sk)
    var school := str(row.get("school", ""))
    var lines: Array = []
    var eff := str(row.get("effect", ""))
    if info.has("effect"):
        var a := fill_row(str(info.effect), row)
        var b := fill_row(str(info.effect), nxt) if not nxt.is_empty() else a
        lines.append({"kind": "value", "label": text("sk_effect"), "value": a if a == b else "%s → %s" % [a, b]})
    elif eff in ["damage", "heal"]:
        var power := text("power_atk") if school == "physical" else text("power_spell")
        var base := num_text(float(row.get("base", 0)))
        var lm := "%.2f" % float(row.get("lm", 1.0))
        var v := text("sk_value") % [base, lm, power]
        if not nxt.is_empty():
            v = text("sk_value_up") % [base, lm, "%.2f" % float(nxt.get("lm", 1.0)), power]
        lines.append({"kind": "value", "label": text("sk_heal" if eff == "heal" else "sk_dmg"), "value": v})
    if info.has("target"):
        lines.append({"kind": "target", "label": text("sk_target"), "value": fill_row(str(info.target), row)})
    for x in info.get("extra", []):
        lines.append({"kind": "extra", "label": str(x[0]), "value": fill_row(str(x[1]), row)})
    if info.has("cond"):
        lines.append({"kind": "cond", "label": text("sk_cond"), "value": str(info.cond)})
    var cd := float(row.get("cooldown", 0)) * float(hero_stats(hero).mods.get("cd_mult", 1.0))
    var mana := roundi(float(row.get("mana_cost", 0)))
    lines.append({"kind": "cost", "label": text("sk_mana"), "value": str(mana),
        "pair": {"label": text("sk_cd"), "value": text("sk_secs") % num_text(cd)}})
    var ms: Dictionary = info.get("ms", {})
    var keys: Array = ms.keys()
    keys.sort_custom(func(a, b): return int(a) < int(b))
    var ml := {}
    for k in keys:
        if int(k) > lv:
            ml = {"kind": "ms", "label": text("sk_ms") % int(k), "value": str(ms[k]), "accent": true}
            break
    if ml.is_empty() and not keys.is_empty():
        var k = keys[keys.size() - 1]
        ml = {"kind": "ms", "label": text("sk_ms") % int(k), "value": str(ms[k]) + " · " + text("sk_reached")}
    var vn := chosen_variant(hero, sn)
    if not ml.is_empty():
        if vn != "":
            ml["pair"] = {"label": vn, "value": text("sk_chosen")}
        lines.append(ml)
    elif vn != "":
        lines.append({"kind": "ms", "label": vn, "value": text("sk_chosen")})
    var shape := "shape_single"
    if str(row.get("target", "")) == "team":
        shape = "shape_team"
    elif str(row.get("shape", "")) == "circle":
        shape = "shape_circle"
    elif str(row.get("target", "")) == "self":
        shape = "shape_self"
    var sname := str(data.combat.schools.get(school, {}).get("name", "")) if eff != "buff" else ""
    return {"id": sk, "name": skill_name(sk), "glyph": skill_glyph(sk), "school": school, "school_name": sname,
        "shape": text(shape), "level": lv, "max": mx, "lines": lines, "mana": mana, "cd": cd,
        "cost_line": text("sk_cost") % [mana, num_text(cd)]}

# A skill's row for the hero now: "蓝 20 · 冷却 6 秒 · 基础 18" (KES-C-102 draws the full detail).
func skill_line(hero: String, sk: String) -> String:
    var lo := Heroes.loadout_of(profile, hero, data)
    if Heroes.skill_level({"nodes": lo.nodes}, data, hero, sk) == 0:
        lo.nodes[Heroes.skill_node(data, hero, sk)] = 1
    var row := Heroes.skill_row(data, hero, sk, lo)
    return text("skill_line") % [skill_name(sk), int(row.level), roundi(float(row.get("mana_cost", 0))), float(row.get("cooldown", 0)),
        roundi(float(row.get("base", 0)))]

func op_reason(r: Dictionary) -> String:
    var args: Array = []
    for a in r.args:
        # KES-C-102: a hero ID (another hero's exclusive node) reads as the hero's name.
        args.append(stage_label(a) if a is String and data.battle.stages.any(func(x): return x.id == a) else (hero_names.get(a, a) if a is String else a))
    var t := text("grow_err_" + str(r.code))
    return t % args if t.count("%") > 0 else t

# KES-C-60: one hero's three slots in progression.json order: what it wears, the quality
# (-1 for a badge or an empty slot) and the name ("锋刃·蓝", a badge's own name), or "空".
func hero_slots(hero: String) -> Array:
    var out: Array = []
    for s in data.progression.slots:
        var it := Progression.slot_item(profile, hero, s, data)
        var id := str(it.get("id", ""))
        var q := int(it.get("q", -1)) if id != "" and Progression.normal_pool(data).has(id) else -1
        out.append({"slot": s, "label": text("slot_" + s), "gear": id, "q": q, "name": _gear_name(id, q),
            "base": str(Progression.gear_table(data)[id].name) if Progression.gear_table(data).has(id) else ""})
    return out

func _gear_name(id: String, q: int) -> String:
    var table := Progression.gear_table(data)
    if not table.has(id):
        return text("slot_empty")
    return Progression.item_name(data, id, q) if q >= 0 else str(table[id].name)

# KES-C-59: the current team's max HP added up (each hero's own, with these modifiers).
func team_max_hp(m: Dictionary) -> int:
    var ids: Array = TeamRules.slots(roster.team).filter(func(x): return x != null).map(func(x): return str(x))
    var n := 0
    var hp: Dictionary = BattleSim.hero_max_hp(data, ids, m, Progression.loadout(profile, data))
    for id in hp:
        n += int(hp[id])
    return n

# ---- hero page (KES-C-60 each hero's own gear; KES-C-102 0.4.0 page, design KES-C-94 9.1) ----
#
# Hero cards on top (rarity rim, class, level, stars, a red dot while talent points are free; the
# picked one lifts 2 px, lighter, a white triangle under it), then 概览 / 技能 / 装备:
#   概览 (overview): name, rarity, class, stars and shards, level and XP, the ten battle numbers,
#        the talent points spent and free and whether the legend hub is open;
#   技能 (skills): the three slots in auto-cast order; a slot row selects it (its numbers below),
#        its handle drags it to another place (the others close up); the learned skill not in a
#        slot is listed under them, a tap on it (换上) then on a slot puts it there;
#   装备 (gear): the KES-C-79 three slots, bag, detail action and 一键换装 until KES-C-100.
# Bottom: 工坊 (0.5.0: 市场) and 技能天赋 with the free points (the tree page of this hero).
const HERO_SEGS := ["overview", "skills", "gear"]
var hero_seg := "overview"
var skill_sel := 0             # slot whose numbers 技能 shows
var skill_swap := ""           # spare skill picked with 换上: the next slot tap puts it there
var slot_drag := {}            # {id (pointer), from, to, y0, moved} while a slot is dragged by its handle

# Heroes the page has cards for: team.json selectable, those the profile can field (owned or
# loaned), in that order.
func hero_ids() -> Array:
    return selectable().filter(func(id): return roster.can_field(str(id))).map(func(id): return str(id))

# From home (KES-C-79: a hero card or the 英雄 tab); hero "" or one without a card opens on the
# lead, on 概览. Back returns home.
func open_hero(hero := "") -> String:
    if overlay != "home":
        return "blocked"
    overlay = "hero"
    hero_sel = hero if hero_ids().has(hero) else str(roster.team.lead)
    hero_focus = ""
    hero_slot_sel = ""
    hero_seg = "overview"
    skill_sel = 0
    skill_swap = ""
    slot_drag = {}
    grow_notice = ""
    grow_notice_ok = true
    kit.reset()
    return "hero"

func _press_hero(p: Vector2, id := -1) -> String:
    var L: Dictionary = ui.layout
    if kit_on() and kit.pop != "":
        return kit.press_pop(p)       # KES-C-100: a popup over the page takes every press
    var ids := hero_ids()
    for i in range(mini(ids.size(), L.hero_tabs.size())):
        if rect(L.hero_tabs[i]).has_point(p):
            return hero_tab(ids[i])
    for k in HERO_SEGS:
        if rect(L.hero_seg[k]).has_point(p):
            return hero_segment(k)
    if layout("hero_talent").has_point(p):
        if kit_on() and hero_seg == "gear":
            return kit.open_bag()     # KES-C-100: on 装备 the green button is 背包 (design 11.1)
        return hero_talent()
    if layout("hero_ws").has_point(p):
        if kit_on():
            return kit.open_market()  # KES-C-100: 市场 in 工坊's place, open after 1-2
        return open_workshop() if feature_open("workshop") else "locked"
    if layout("page_back").has_point(p):
        overlay = "home"
        return "back"
    match hero_seg:
        "skills":
            return _press_skills(p, id)
        "gear":
            return kit.press_doll(p) if kit_on() else _press_gear(p)     # KES-C-100 paper doll
    return "blocked"

func hero_segment(k: String) -> String:
    if not HERO_SEGS.has(k):
        return "blocked"
    hero_seg = k
    skill_swap = ""
    slot_drag = {}
    grow_notice = ""
    kit.reset()
    return "seg:" + k

# 技能天赋: the tree page of the shown hero (KES-C-80: open with 1-1); back from it goes home.
func hero_talent() -> String:
    if not feature_open("talent"):
        return "locked"
    if not tree_heroes().has(hero_sel):
        return "blocked"
    return open_tree(hero_sel)

# KES-C-79 装备: a slot or a bag cell picks the item (the detail area shows it with its one
# action), the detail button does that action, 一键换装.
func _press_gear(p: Vector2) -> String:
    var L: Dictionary = ui.layout
    for slot in L.hero_slots:
        if rect(L.hero_slots[slot]).has_point(p):
            return hero_slot_pick(slot)
    var gear := Progression.gear_ids(data)
    for i in range(mini(gear.size(), L.hero_bag.size())):
        if rect(L.hero_bag[i]).has_point(p):
            return hero_pick(str(gear[i]))
    if hero_focus != "" and layout("hero_act").has_point(p):
        return hero_act()
    if layout("hero_auto").has_point(p):
        return hero_auto()
    return "blocked"

# The shown hero's slots, cleaned (unlearned skills empty).
func hero_skill_slots(hero := "") -> Array:
    var h := hero if hero != "" else hero_sel
    return Heroes.clean_slots(Heroes.entry(profile, h, data), data, h)

# Learned skills not in a slot, in class order.
func hero_spare(hero := "") -> Array:
    var h := hero if hero != "" else hero_sel
    var e := Heroes.entry(profile, h, data)
    var on := Heroes.equipped(e, data, h)
    return Heroes.learned(e, data, h).filter(func(sk): return not on.has(sk))

func _press_skills(p: Vector2, id: int) -> String:
    var rows: Array = ui.layout.hero_sk_rows
    var slots := hero_skill_slots()
    for i in range(rows.size()):
        var r := rect(rows[i])
        if not r.has_point(p):
            continue
        if skill_swap != "":
            return skill_put(i)
        skill_sel = i
        if p.x < r.position.x + float(ui.layout.hero_sk_handle) and slots[i] != null:
            slot_drag = {"id": id, "from": i, "to": i, "y0": p.y, "moved": false}
            return "drag"
        return "slot:%d" % i
    var spare := hero_spare()
    var srows: Array = ui.layout.hero_sk_spare
    for i in range(mini(spare.size(), srows.size())):
        if rect(srows[i]).has_point(p):
            skill_swap = "" if skill_swap == str(spare[i]) else str(spare[i])
            return "swap" if skill_swap != "" else "swap_off"
    if skill_swap != "":
        skill_swap = ""
        return "swap_off"
    return "blocked"

# 换上: the picked spare skill into slot i (what was there becomes the spare). Free, saved at once.
func skill_put(i: int) -> String:
    var sk := skill_swap
    skill_swap = ""
    if sk == "":
        return "blocked"
    var r := Heroes.set_slot(profile, hero_sel, i, sk, data)
    if not r.ok:
        grow_notice = op_reason(r)
        grow_notice_ok = false
        return "rejected"
    profile = r.body
    save()
    skill_sel = i
    return "put"

# Moves the skill in slot from to slot to; the ones between close up (a list drag, not a swap).
func skill_move(from: int, to: int) -> String:
    var s := hero_skill_slots()
    if from == to or from < 0 or to < 0 or from >= s.size() or to >= s.size() or s[from] == null:
        return "blocked"
    var sk := str(s[from])
    var body := profile
    var at := from
    var step := 1 if to > from else -1
    while at != to:
        var r := Heroes.set_slot(body, hero_sel, at + step, sk, data)
        if not r.ok:
            return "rejected"
        body = r.body
        at += step
    profile = body
    save()
    skill_sel = to
    return "moved"

# A dragged slot follows the finger: the row under it (clamped to the slots) is where it lands.
func _drag_slot(p: Vector2):
    var rows: Array = ui.layout.hero_sk_rows
    if absf(p.y - float(slot_drag.y0)) >= float(tcfg().slop):
        slot_drag.moved = true
    if not bool(slot_drag.moved):
        return
    var to := 0
    for i in range(rows.size()):
        if p.y >= rect(rows[i]).position.y:
            to = i
    slot_drag.to = to

# Picks a template (bag cell) for the detail area.
func hero_pick(id: String) -> String:
    hero_focus = id
    grow_notice = ""
    return "focus"

# Picks what the hero wears in a slot ("empty" when nothing).
func hero_slot_pick(slot: String) -> String:
    var it := Progression.slot_item(profile, hero_sel, slot, data)
    if it.is_empty():
        grow_notice = text("grow_slot_empty") % text("slot_" + slot)
        grow_notice_ok = false
        return "empty"
    return hero_pick(str(it.id))

# The detail area's one action for the picked template (KES-C-72 共用页面 1 第 5 条: "没有空闲件时
# 按钮变成锻造"): "unequip" (the hero wears it), "equip" (a free copy to put on), "craft" (no
# free copy and it can be forged; short of scrap it is still offered and says why), "equip"
# again when it cannot be forged but another hero wears one (take it off them), or "" (a badge
# before its first clear).
func hero_action(id: String) -> String:
    var table := Progression.gear_table(data)
    if not table.has(id):
        return ""
    if Progression.slot_item(profile, hero_sel, str(table[id].slot), data).get("id", "") == id:
        return "unequip"
    for q in range(Progression.quality_count(data)):
        if Progression.free_count(profile, id, q) > 0:
            return "equip"
    if Progression.craft_block(profile, data, id).code in ["", "scrap"]:
        return "craft"
    return "equip" if Progression.pick_quality(profile, hero_sel, id, data) >= 0 else ""

func hero_act() -> String:
    match hero_action(hero_focus):
        "unequip", "equip":
            return hero_gear_tap(hero_focus)
        "craft":
            return grow_craft(hero_focus)
    return "blocked"

func hero_tab(id: String) -> String:
    if not hero_ids().has(id):
        return "blocked"
    hero_sel = id
    hero_focus = ""
    skill_sel = 0
    skill_swap = ""
    slot_drag = {}
    grow_notice = ""
    kit.reset()
    return "tab:" + id

# A template card: the hero wears it -> take it off; otherwise put on the best copy there is
# (Progression.pick_quality: free first, else taken off another hero). Owning none says so.
func hero_gear_tap(id: String) -> String:
    hero_focus = id
    var table := Progression.gear_table(data)
    var slot := str(table[id].slot)
    if Progression.slot_item(profile, hero_sel, slot, data).get("id", "") == id:
        return hero_unequip(slot)
    var q := Progression.pick_quality(profile, hero_sel, id, data)
    if q < 0:
        grow_notice = text("grow_err_not_owned") % table[id].name
        grow_notice_ok = false
        return "rejected"
    var r := Progression.equip(profile, hero_sel, id, q, data)
    var nm := _gear_name(id, q if Progression.normal_pool(data).has(id) else -1)
    var who: String = hero_names.get(hero_sel, hero_sel)
    var from := str(r.receipt.get("from", ""))
    var ok := text("hero_ok_take") % [who, nm, hero_names.get(from, from)] if from != "" else text("hero_ok_equip") % [who, nm]
    return _apply_op(r, "equip", ok)

func hero_unequip(slot: String) -> String:
    var it := Progression.slot_item(profile, hero_sel, slot, data)
    if it.is_empty():
        grow_notice = text("grow_slot_empty") % text("slot_" + slot)
        grow_notice_ok = false
        return "empty"
    hero_focus = str(it.id)
    var nm := _gear_name(str(it.id), int(it.q) if Progression.normal_pool(data).has(str(it.id)) else -1)
    return _apply_op(Progression.unequip(profile, hero_sel, slot, data), "unequip",
        text("hero_ok_unequip") % [hero_names.get(hero_sel, hero_sel), nm])

# 一键换装 for the shown hero.
func hero_auto() -> String:
    var r := Progression.auto_equip(profile, hero_sel, data)
    var parts: Array = []
    for c in r.receipt.get("changes", []):
        parts.append(_gear_name(str(c.gear), int(c.q) if Progression.normal_pool(data).has(str(c.gear)) else -1))
    return _apply_op(r, "auto", text("hero_ok_auto") % [hero_names.get(hero_sel, hero_sel), "、".join(parts)])

# What the shown hero brings to battle: its max HP (level, stars, tree, its own plate) and the
# percentages its own gear adds.
func hero_stats(hero: String) -> Dictionary:
    var lo := Progression.loadout(profile, data)
    var t := {"lead": hero, "aids": [null, null]}
    var m := Progression.battle_mods(lo.gear, t, data)
    m["kit"] = BattleSim.kit_mods(data, lo.get("kit", {}), t)     # KES-C-99 (empty with the switch off)
    var hm: Dictionary = m.heroes.get(hero, Progression.hero_mods({}, data))
    return {"hp": int(BattleSim.hero_max_hp(data, [hero], m, lo)[hero]), "mods": hm}

# The ten numbers of 概览 (design 9.1) as {key, label, value, color}: max HP (level, stars, tree,
# its own gear), attack and spell power with the star's damage share (rounded), armor, crit, crit
# factor, mana a second and per normal hit (the mana plan's class share plus its own), attack
# speed, resist (the lowest of the four schools).
const STAT_COLORS := {"hp": "e8503c", "atk": "ffd23f", "spell": "b98cff", "armor": "a89aa6", "crit": "f2ece4",
    "crit_mult": "f2ece4", "regen": "5a8ae8", "on_hit": "5a8ae8", "speed": "a89aa6", "res": "a89aa6"}
func hero_numbers(hero: String) -> Array:
    var lo := Heroes.loadout_of(profile, hero, data)
    var st := Heroes.stats(data, hero, lo)
    if kit_on():
        Gear.apply_stats(st, Gear.hero_bonus(data, Gear.worn_items(profile, hero)))     # KES-C-99
    var dm := Progression.star_damage(data, int(lo.stars))
    var plan: Dictionary = data.combat.mana.plans[str(data.combat.mana.plan)]
    var role := str(Heroes.cls(data, hero).get("role", "caster"))
    var res := INF
    for k in ["res_frost", "res_fire", "res_arcane", "res_nature"]:
        res = minf(res, float(st.get(k, 0.0)))
    var vals := {"hp": str(int(hero_stats(hero).hp)), "atk": str(roundi(float(st.get("atk", 0)) * dm)),
        "spell": str(roundi(float(st.get("spell", 0)) * dm)), "armor": str(roundi(float(st.get("armor", 0)))),
        "crit": "%d%%" % roundi(float(st.get("crit", 0)) * 100.0), "crit_mult": "×%.1f" % float(st.get("crit_mult", 1.5)),
        "regen": num_text(float(st.get("mana_regen", 0.0)) + float(plan.regen.get(role, 0.0))),
        "on_hit": num_text(float(st.get("mana_on_hit", 0.0)) + float(plan.on_hit.get(role, 0.0))),
        "speed": "×%.1f" % float(st.get("atk_speed", 1.0)), "res": str(roundi(res))}
    var out: Array = []
    for k in ["hp", "atk", "spell", "armor", "crit", "crit_mult", "regen", "on_hit", "speed", "res"]:
        out.append({"key": k, "label": text("stat_" + k), "value": vals[k], "color": STAT_COLORS[k]})
    return out

# The legend hub (the last one) for 概览: the legend lit, else 可选 once the hub is lit, else 未开放.
func legend_line(hero: String) -> String:
    var e := Heroes.entry(profile, hero, data)
    var hs := Heroes.hubs(data)
    if hs.is_empty():
        return text("ov_legend_off")
    var top := int(hs[hs.size() - 1].id)
    for id in Heroes.tree_ids(data, hero):
        var nd := Heroes.node(data, id)
        if int(nd.hub) == top and Heroes.rank(e, id) > 0:
            return str(nd.name)
    return text("ov_legend_open") if Heroes.hub_lit(e, data, hero, top) else text("ov_legend_off")

func hero_overview(hero: String) -> Dictionary:
    var e := Heroes.entry(profile, hero, data)
    var cls := str(Heroes.cls(data, hero).get("name", ""))
    var maxed := int(e.level) >= Heroes.max_level(data)
    var need := Heroes.need(data, int(e.level))
    return {"name": hero_names.get(hero, hero), "rarity": Heroes.rarity(data, hero), "cls": cls, "cls_glyph": cls.left(1),
        "level": int(e.level), "xp": int(e.xp), "need": need, "maxed": maxed,
        "level_text": text("ov_level") % int(e.level), "xp_text": text("ov_xp_max") if maxed else text("ov_xp") % [int(e.xp), need],
        "stats": hero_numbers(hero), "spent": Heroes.points_spent(e, data, hero), "free": Heroes.points_free(e, data, hero),
        "legend": legend_line(hero)}

# 技能: the slot rows (skill, level, glyph, school, mana · cooldown; the picked one; the one dragged
# and where it would land), the spare skills (换上; the one picked for a slot), the picked slot's card.
func hero_skills_model(hero: String) -> Dictionary:
    var e := Heroes.entry(profile, hero, data)
    var slots := hero_skill_slots(hero)
    var L: Dictionary = ui.layout
    var rows: Array = []
    for i in range(slots.size()):
        var sk = slots[i]
        var r := {"slot": i, "skill": "", "name": text("sk_empty"), "level": 0, "glyph": "", "school": "", "cost": "",
            "selected": i == skill_sel, "empty": sk == null, "rect": rect(L.hero_sk_rows[i]) if i < L.hero_sk_rows.size() else Rect2(),
            "dragging": not slot_drag.is_empty() and int(slot_drag.from) == i and bool(slot_drag.moved),
            "target": skill_swap != "" or (not slot_drag.is_empty() and bool(slot_drag.moved) and int(slot_drag.to) == i and int(slot_drag.from) != i)}
        if sk != null:
            var card := skill_card(hero, str(sk))
            r.merge({"skill": str(sk), "name": card.name, "level": Heroes.skill_level(e, data, hero, str(sk)), "glyph": card.glyph,
                "school": card.school, "cost": card.cost_line}, true)
        rows.append(r)
    var spare: Array = []
    var sp := hero_spare(hero)
    for i in range(sp.size()):
        var sk := str(sp[i])
        spare.append({"skill": sk, "name": skill_name(sk), "level": Heroes.skill_level(e, data, hero, sk), "glyph": skill_glyph(sk),
            "school": str(data.abilities.abilities.get(sk, {}).get("school", "")), "picked": skill_swap == sk,
            "rect": rect(L.hero_sk_spare[i]) if i < L.hero_sk_spare.size() else Rect2()})
    var sel = slots[skill_sel] if skill_sel < slots.size() else null
    return {"rows": rows, "spare": spare, "swap": skill_swap, "detail": skill_card(hero, str(sel)) if sel != null else {},
        "drag": slot_drag.duplicate()}

func hero_model() -> Dictionary:
    var table := Progression.gear_table(data)
    var team := TeamRules.slots(roster.team)
    var tabs: Array = []
    for id in hero_ids():
        var i := team.find(id)
        var star := Progression.hero_star(profile, id, data)
        var he := Heroes.entry(profile, id, data)
        var cname := str(Heroes.cls(data, id).get("name", ""))
        tabs.append({"hero": id, "name": hero_names[id], "selected": id == hero_sel, "loan": roster.status(id) != "owned",
            "role": text("slot_" + SLOT_KEYS[i]) if i >= 0 else "", "worn": Progression.hero_gear(profile, id, data).size(),
            "star": star, "star_text": text("hero_star") % star, "lead": false, "level": int(he.level),
            "level_text": text("ov_level") % int(he.level), "cls_glyph": cname.left(1), "rarity": Heroes.rarity(data, id),
            # KES-C-102: a red dot while the hero has a free talent point (once 技能天赋 is open).
            "dot": tab_open("talent") and Heroes.owned(profile, id) and Heroes.points_free(he, data, id) > 0,
            # KES-C-137: a green triangle while 一键换装 has something better for the hero (apart from the dot).
            "better": kit_on() and kit.hero_better(id)})
    var cards: Array = []
    for id in Progression.gear_ids(data):
        var g: Dictionary = table[id]
        var normal := Progression.normal_pool(data).has(id)
        var on := Progression.slot_item(profile, hero_sel, str(g.slot), data)
        var mine: bool = on.get("id", "") == id
        var q := int(on.q) if mine else Progression.pick_quality(profile, hero_sel, id, data)
        var free := 0
        var others: Array = []
        # KES-C-62: free copies per quality ({q, n, text "白2"}), low to high, so 锋刃·蓝 with
        # one blue and two white spare reads "空闲 白2 蓝1" rather than "空闲 3 件".
        var counts: Array = []
        for k in range(Progression.quality_count(data)):
            var n := Progression.free_count(profile, id, k)
            free += n
            if n > 0 and normal:
                counts.append({"q": k, "n": n, "text": text("hero_free_q") % [Progression.quality_name(data, k), n]})
            for h in Progression.wearers(profile, id, k):
                if h != hero_sel and not others.has(h):
                    others.append(h)
        var state := "mine" if mine else ("free" if free > 0 else ("others" if not others.is_empty() else "none"))
        var head := ""
        match state:
            "mine":
                head = text("grow_equipped") if counts.is_empty() else text("hero_free_head")
            "free":
                head = text("hero_free_head") if normal else text("hero_free") % free
            "others":
                head = text("hero_worn_by") % "、".join(others.map(func(h): return hero_names.get(h, h)))
            _:
                head = text("hero_none")
        if state not in ["mine", "free"]:
            counts = []
        var line := " ".join([head] + counts.map(func(c): return c.text))
        # KES-C-79 bag cell: the slot's icon, the template's name, a badge not yet won locked with
        # the stage that gives it.
        var why := str(Progression.craft_block(profile, data, id).code)
        var locked: bool = state == "none" and why in ["badge", "locked"]
        var from := Progression.badge_stage(data, id) if why == "badge" else str(data.progression.craft_unlock_stage)
        cards.append({"id": id, "slot": g.slot, "slot_label": text("slot_" + g.slot), "q": q if normal and q >= 0 else -1,
            "name": _gear_name(id, q if normal else -1) if q >= 0 else str(g.name), "state": state, "line": line,
            "head": head, "counts": counts, "focus": hero_focus == id, "icon": str(ui.slot_icons.get(str(g.slot), "icon_chest")),
            "base": str(g.name), "mine": mine, "locked": locked, "lock_code": stage_code(from) if locked else ""})
    var st := hero_stats(hero_sel)
    var hm: Dictionary = st.mods
    var detail := ""
    var act := {"kind": "", "text": "", "price": 0, "can": false}
    var detail_q := -1
    if table.has(hero_focus):
        var fq := Progression.pick_quality(profile, hero_sel, hero_focus, data)
        var on := Progression.slot_item(profile, hero_sel, str(table[hero_focus].slot), data)
        if on.get("id", "") == hero_focus:
            fq = int(on.q)
        if fq >= 0 and Progression.normal_pool(data).has(hero_focus):
            # KES-C-79: the name without "·白"; the detail draws in the quality's colour.
            detail = "%s：%s" % [table[hero_focus].name, fx_text(hero_focus, fq)]
            detail_q = fq
        else:
            detail = "%s：%s" % [table[hero_focus].name, table[hero_focus].desc]
        # KES-C-79: the detail area's one action (穿上 / 卸下 / 锻造 with its scrap price).
        var k := hero_action(hero_focus)
        act = {"kind": k, "text": text(k) if k != "" else "", "price": Progression.craft_price(data, hero_focus) if k == "craft" else 0,
            "can": k in ["equip", "unequip"] or (k == "craft" and Progression.craft_block(profile, data, hero_focus).code == "")}
    # KES-C-62: the shown hero's star and the damage / max HP it adds (Progression.star_bonus,
    # the same numbers as the formation cards and the result screen; loaned heroes fight at 1).
    var sb := Progression.star_bonus(data, Progression.hero_star(profile, hero_sel, data))
    var stats_lines: Array = [text("hero_stats") % [int(st.hp), roundi(float(hm.normal_add) * 100), roundi(float(hm.skill_add) * 100)],
        text("hero_stats_2") % [float(hm.cd_mult), roundi(float(hm.speed_add) * 100)]]
    # KES-C-79 overview: rarity, the skill it fights with, shards toward the next star, the five
    # numbers as icon chips.
    var owned: Dictionary = profile.heroes.owned.get(hero_sel, {})
    var costs: Array = tavern_cfg().get("rank_up_cost", [])
    var shard := text("shard_full")
    if sb.star < Progression.max_star(data) and sb.star - 1 < costs.size():
        shard = "%d/%d" % [int(owned.get("shards", 0)), int(costs[sb.star - 1])]
    var chips: Array = [{"icon": "icon_heart", "text": str(int(st.hp))},
        {"icon": "icon_attack", "text": text("pct") % roundi(float(hm.normal_add) * 100)},
        {"icon": "icon_bolt", "text": text("pct") % roundi(float(hm.skill_add) * 100)},
        {"icon": "icon_cooldown", "text": text("mult") % float(hm.cd_mult)},
        {"icon": "icon_speed", "text": text("pct") % roundi(float(hm.speed_add) * 100)}]
    return {"hero": hero_sel, "name": hero_names.get(hero_sel, hero_sel), "tabs": tabs, "slots": hero_slots(hero_sel),
        "tier": str(heroes_info.get(hero_sel, {}).get("tier", "")), "lead": false,
        "skill": hero_level_line(hero_sel),
        "shard": shard, "chips": chips, "act": act, "detail_q": detail_q,
        "coins": coins(), "scrap": scrap(),
        "star": sb.star, "star_damage": sb.damage, "star_hp": sb.hp,
        "star_line": text("hero_star_line") % [text("hero_star") % sb.star, text("star_damage") % sb.damage, text("star_hp_bonus") % sb.hp],
        # KES-C-79: the same line after the star icon ("5 · 星级加成 ...").
        "star_text": text("hero_star_line") % ["%d" % sb.star, text("star_damage") % sb.damage, text("star_hp_bonus") % sb.hp],
        "cards": cards, "detail": detail, "notice": grow_notice, "notice_ok": grow_notice_ok,
        "stats": " · ".join(stats_lines), "stats_lines": stats_lines,
        # KES-C-80: hero stars and shards show once 英雄星级 is open; 工坊 is grey with its stage before.
        "stars_on": feature_open("hero_star"), "ws_open": feature_open("workshop") and not kit_on(), "ws_code": feature_code("workshop"),
        # KES-C-100: 市场 in 工坊's place (open after 1-2, grey with "1-2" before).
        "market": kit_on(), "market_open": kit.market_open() if kit_on() else false, "market_code": feature_code("market") if kit_on() else "",
        # KES-C-102: the 概览 / 技能 / 装备 switch and the two tabs of this card.
        "kit": kit.doll_model() if kit_on() else {},      # KES-C-100: the 装备 segment's paper doll (switch on)
        "seg": hero_seg, "segs": HERO_SEGS.map(func(k): return {"key": k, "label": text("seg_" + k), "rect": rect(ui.layout.hero_seg[k]), "selected": k == hero_seg}),
        "overview": hero_overview(hero_sel), "skills": hero_skills_model(hero_sel),
        "talent_open": feature_open("talent") and tree_heroes().has(hero_sel), "talent_code": feature_code("talent"),
        "talent_free": Heroes.points_free(Heroes.entry(profile, hero_sel, data), data, hero_sel), "talent_text": text("hero_talent_btn")}

# ---- workshop (C-33): merge three copies of one template and quality into one higher ----

# The effect of one template at quality q as a line ("普攻 +21%"; purple+ extras after
# "特效"), built from Progression.gear_fx_at and the fx_* texts.
func fx_text(id: String, q: int) -> String:
    var at := Progression.gear_fx_at(data, id, q)
    var parts: Array = []
    for k in at.base:
        parts.append(_fx_part(k, at.base[k]))
    var line := "，".join(parts)
    if not at.extra.is_empty():
        var ex: Array = []
        for k in at.extra:
            ex.append(_fx_part(k, at.extra[k]))
        line += text("fx_extra") % "，".join(ex)
    return line

func _fx_part(k: String, v) -> String:
    var t := text("fx_" + k)
    if Progression.MULT_KEYS.has(k):
        return t % float(v)
    if k in ["normal_add", "skill_add", "speed_add", "anchor_add", "hp_pct", "wave_heal_pct"]:
        return t % roundi(float(v) * 100)
    if k == "break_sec":
        return t % float(v)
    return t % roundi(float(v))

# tavern.json (star costs for the hero page's shards), read once.
var _tavern_cfg := {}
func tavern_cfg() -> Dictionary:
    if _tavern_cfg.is_empty():
        _tavern_cfg = Content.read("tavern")
    return _tavern_cfg

# The workshop is the hero page's L2 (KES-C-79); back returns there.
func open_workshop() -> String:
    if overlay != "hero" or kit_on():
        return "blocked" if overlay != "hero" else "locked"     # KES-C-99: no workshop with the new gear on
    overlay = "workshop"
    grow_notice = ""
    grow_notice_ok = true
    ws_sel = {}
    return "workshop"

# Workshop cells: one row per normal template, one column per quality (ui.json ws_cells
# row-major).
func ws_cells() -> Array:
    var out: Array = []
    var L: Dictionary = ui.layout
    var pool := Progression.normal_pool(data)
    var nq := Progression.quality_count(data)
    for r in range(pool.size()):
        for q in range(nq):
            var i := r * nq + q
            if i < L.ws_cells.size():
                out.append({"id": str(pool[r]), "q": q, "rect": rect(L.ws_cells[i])})
    return out

func _press_workshop(p: Vector2) -> String:
    for c in ws_cells():
        if c.rect.has_point(p):
            return ws_select(c.id, c.q)
    if layout("ws_merge").has_point(p):
        return ws_merge()
    if layout("ws_dismantle").has_point(p):
        return ws_dismantle()
    if layout("page_back").has_point(p):
        return close_workshop()
    return "blocked"

func close_workshop() -> String:
    overlay = "hero"
    grow_notice = ""
    grow_notice_ok = true
    return "back"

func ws_select(id: String, q: int) -> String:
    ws_sel = {"id": id, "q": q}
    grow_notice = ""
    return "select"

func ws_merge() -> String:
    if ws_sel.is_empty():
        grow_notice = text("ws_pick")
        grow_notice_ok = false
        return "rejected"
    var id := str(ws_sel.id)
    var q := int(ws_sel.q)
    var r := Progression.merge(profile, new_id("req"), id, q, data)
    var onto := str(r.receipt.get("onto", ""))
    var what := _apply_op(r, "merge", text("ws_ok_merge") % [int(r.receipt.get("used", 0)), Progression.item_name(data, id, q),
        Progression.item_name(data, id, q + 1), int(r.receipt.get("scrap", 0))]
        + (text("ws_ok_onto") % hero_names.get(onto, onto) if onto != "" else ""))
    if r.ok:
        ws_sel = {"id": id, "q": q + 1}
    return what

func ws_dismantle() -> String:
    if ws_sel.is_empty():
        grow_notice = text("ws_pick")
        grow_notice_ok = false
        return "rejected"
    var id := str(ws_sel.id)
    var q := int(ws_sel.q)
    var r := Progression.dismantle(profile, new_id("req"), id, q, data)
    return _apply_op(r, "dismantle", text("ws_ok_dismantle") % [Progression.item_name(data, id, q), int(r.receipt.get("gain", 0))])

func workshop_model() -> Dictionary:
    var p: Dictionary = data.progression
    var cells: Array = []
    for c in ws_cells():
        var n := Progression.count(profile, c.id, c.q)
        var used: bool = Progression.worn_count(profile, c.id, c.q) > 0     # KES-C-60: worn by a hero
        # KES-C-52: the cell shows the template name on its own line and "<quality> ×n" below.
        cells.append({"id": c.id, "q": c.q, "rect": c.rect, "name": Progression.item_name(data, c.id, c.q), "count": n,
            "base": str(Progression.gear_table(data)[c.id].name), "q_name": Progression.quality_name(data, c.q),
            "count_text": text("ws_count") % n, "mergeable": Progression.merge_block(profile, data, c.id, c.q).code == "",
            "equipped": used, "selected": not ws_sel.is_empty() and ws_sel.id == c.id and int(ws_sel.q) == c.q,
            "icon": str(ui.slot_icons.get(str(Progression.gear_table(data)[c.id].slot), "icon_chest"))})
    var detail := ""
    var can_merge := false
    var can_dismantle := false
    var merge_text := text("ws_merge")
    var merge_fee := 0
    # KES-C-79: the detail as lines in their quality's colour, the name without "·白" (quality
    # only by colour, KES-C-72 规范 2 第 5 条).
    var lines: Array = []
    var gain := 0
    if not ws_sel.is_empty():
        var sid := str(ws_sel.id)
        var sq := int(ws_sel.q)
        var base := str(Progression.gear_table(data)[sid].name)
        gain = Progression.salvage_value(profile, data, sq)
        lines.append({"s": "%s ×%d：%s" % [base, Progression.count(profile, sid, sq), fx_text(sid, sq)], "q": sq})
        if sq < Progression.max_quality(data):
            lines.append({"s": text("ws_next_q") % [int(p.merge_count), fx_text(sid, sq + 1)], "q": sq + 1})
        else:
            lines.append({"s": text("ws_top"), "q": sq})
    if not ws_sel.is_empty():
        var id := str(ws_sel.id)
        var q := int(ws_sel.q)
        detail = "%s ×%d：%s" % [Progression.item_name(data, id, q), Progression.count(profile, id, q), fx_text(id, q)]
        if q < Progression.max_quality(data):
            detail += "\n" + text("ws_next") % [int(p.merge_count), Progression.item_name(data, id, q + 1), fx_text(id, q + 1)]
            merge_text = text("ws_merge_cost") % Progression.merge_fee(data, q)
            merge_fee = Progression.merge_fee(data, q)
        else:
            detail += "\n" + text("ws_top")
        can_merge = Progression.merge_block(profile, data, id, q).code == ""
        can_dismantle = Progression.dismantle_block(profile, data, id, q).code == ""
    return {"info": text("ws_info") % scrap(), "cells": cells, "detail": detail, "can_merge": can_merge,
        "can_dismantle": can_dismantle, "merge_text": merge_text, "merge_fee": merge_fee, "detail_lines": lines, "dismantle_gain": gain,
        "dismantle_text": text("ws_dismantle_gain") % Progression.salvage_value(profile, data, int(ws_sel.q)) if not ws_sel.is_empty() else text("ws_dismantle"),
        "qualities": data.progression.qualities.map(func(x): return str(x[1])), "notice": grow_notice, "notice_ok": grow_notice_ok}

# ---- KES-C-99 / KES-C-100 new gear (gear.json enabled, on since KES-C-100) ----
# The 装备 segment's paper doll, 背包, 市场 and the result's chest are kit (src/ui/kit_pages.gd).

func kit_on() -> bool:
    return Gear.on(data)

# The result's rows move up by this much before 关卡星章 opened (no star row; KES-C-80), as the view draws them.
func result_lift() -> float:
    if bool(receipt.get("rated", true)):
        return 0.0
    return float(ui.layout.result_cells.y) - (float(ui.layout.result_panel[1]) + 226.0)

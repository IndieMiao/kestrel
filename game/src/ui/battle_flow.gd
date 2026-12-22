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
# C-33: drops keep every copy (white), repeats included. "工坊" on the growth screen opens
# the "workshop" overlay: a grid of the four normal templates by the five qualities; tap a
# cell, then 合成 (three copies -> one a quality higher, scrap fee) or 拆解 (one copy ->
# scrap). Same transaction and save rules as the growth screen.
# KES-C-34: the grow overlay shows one card per talent wing; a card or "天赋树" opens the
# "tree" overlay. Back returns to "grow".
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
# and XP bar.
# KES-C-45: hud() carries the drag guide (guide_model(): on the first stage until it is
# first cleared, until the rally point has travelled drag_guide.drag_px, and again after
# idle_sec without moving) and the last-seconds countdown (countdown, from
# countdown_sec). The result's headline names a defeat's reason in big type ("时间到",
# "全队倒下"); the confirm panel's note says a quit or retry during the boss death show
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
# map, prepare and grow screens return to where they were opened from (hub: "result" or
# "home"); the talent tree and the tavern likewise (tree_back, tavern_back).
# KES-C-60 each hero's own gear: the "hero" overlay (hero_model()) is the hero page, opened
# from a hero's gear on home or from a hero card on the growth screen. Tabs pick one of the
# heroes the profile can field; its three slots (tap: take off), the seven templates (tap:
# put on the best copy there is, a free one first, else taken off another hero; tap what it
# wears: take it off) and 一键换装 (Progression.auto_equip: free copies and those of heroes
# outside the team). Changes are saved at once and apply from the next run. Home shows each
# fielded hero's three slots under its card; the growth screen's gear cards only forge (tap
# once to read, again to forge another copy).
# KES-C-71: home's 图鉴 opens the "bestiary" overlay (bestiary_model()): one tile per
# data/bestiary.json entry, the enemies the profile has met (Profile bestiary) with their
# sprite and name, the others as a silhouette and "？？？"; tapping a tile shows it in the detail
# panel (sprite, name, 小怪 / 首领, the stages it appears in, description, how to beat it).
# Back and device back return home.
# KES-C-64 control: "stick" (floating joystick anywhere on the field, the default from ui.json
# control_default) or "finger" (K02 finger follow). The pause panel and 设置 both have the
# 操控 switch, saved in settings.cfg [input] control. key_dir(): arrow keys / WASD from the
# view move the rally point in either mode while no finger steers. Buttons and panels are
# tested before the field, so a press on them never opens the stick.
const BattleSim = preload("res://src/battle/battle_sim.gd")
const Upgrades = preload("res://src/battle/upgrades.gd")
const RallyInput = preload("res://src/battle/rally_input.gd")
const Content = preload("res://src/battle/battle_content.gd")
const RosterState = preload("res://src/meta/roster_state.gd")
const TeamRules = preload("res://src/meta/team_rules.gd")
const Campaign = preload("res://src/meta/campaign.gd")
const Profile = preload("res://src/meta/profile.gd")
const SaveStore = preload("res://src/meta/save_store.gd")
const Progression = preload("res://src/meta/progression.gd")
const TavernFlow = preload("res://src/meta/tavern_flow.gd")
const Bestiary = preload("res://src/meta/bestiary.gd")
const SLOT_KEYS := ["lead", "left", "right"]
const SETTINGS_PATH := "user://settings.cfg"
const SAVE_DIR := "user://save"
const DEV_TAVERN_PATH := "res://src/dev/dev_tavern.gd"

var data: Dictionary
var ui: Dictionary
var sim
var input
var overlay := ""
var confirm_action := ""          # "retry" or "quit" while overlay == "confirm"
var lift_mode := true
var control := "stick"            # KES-C-64: "stick" | "finger", settings.cfg [input] control
var sfx_on := true
var low_fx := false               # KES-C-37 low effects mode (pause panel), settings.cfg [video] low_fx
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
var grow_focus := ""              # gear or talent ID whose description the grow panel shows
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
var hub := "result"               # KES-C-48: where map, prepare and grow go back to ("result" | "home")
var tree_back := "grow"           # ... the talent tree ("grow" | "home")
var hero_back := "home"           # ... the hero page ("grow" | "home")
var hero_sel := ""                # KES-C-60 hero page: the hero whose gear is shown
var hero_focus := ""              # ... the template whose effect the page describes
var tavern_back := "map"          # ... the tavern ("map" | "home")
var beast_sel := ""               # KES-C-71 bestiary: the entry the detail panel shows
var after_notice := ""            # overlay under the start notice once it is closed ("" | "home")
var _result := {}
var guide_moved := 0.0            # KES-C-45: rally point travel this run (drag guide)
var guide_idle := 0               # ticks since the rally point last moved
var _guide_prev := Vector2.ZERO
var _guide_tick := 0
var falling_left := 0.0           # KES-C-52: seconds until the result panel shows after a wipe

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
    low_fx = bool(_settings().get_value("video", "low_fx", bool(ui.get("low_fx_default", false))))
    control = str(_settings().get_value("input", "control", str(ui.get("control_default", RallyInput.STICK))))
    if not control in RallyInput.MODES:
        control = str(ui.get("control_default", RallyInput.STICK))
    stage_id = str(ui.stage)
    for h in data.roster:
        hero_names[h.id] = h.name
        heroes_info[h.id] = h
    roster = RosterState.new(data)
    campaign = Campaign.new(ui.stage_order)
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

func xp_total() -> int:
    return int(profile.xp)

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
    run_id = new_id("trial" if trial else "run")
    receipt = {}
    var team: Dictionary = trial_team if trial else roster.team
    # K06b: talents and level apply to every team, a trial one included; KES-C-60: each fielded
    # hero brings the gear it wears.
    var opts: Dictionary = Progression.loadout(profile, data)
    opts.merge({"first_clear": first_clear_open() and not trial, "team": team, "seed": hash(run_id)}, true)
    sim = BattleSim.new(data, stage_id, opts)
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

# ---- time ----

# Advances the battle by real seconds (whole 60 Hz ticks inside the sim) unless a panel
# is open. Returns the drained sim events for the view's effects.
func advance(seconds: float) -> Array:
    if overlay == "tavern":
        tavern.advance(seconds)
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
    if overlay != "":
        return []
    sim.step()
    return _after_step()

func _after_step() -> Array:
    _track_guide()
    var ev: Array = sim.drain_events()
    for e in ev:
        if e.type == "team_damage":
            team_damage_by_unit[e.unit] = int(team_damage_by_unit.get(e.unit, 0)) + int(e.damage)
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
    var best: Dictionary = before if trial else campaign.record(stage_id, sim.stars())
    _result = _build_result()
    _result.merge({"best_before": before, "best": best, "best_count": Campaign.count(best)}, true)

# Books the finished run once (run_id) and writes the profile. Opening the result again,
# the map and back, or a replayed settle all read the same receipt.
func _settle() -> Dictionary:
    if not receipt.is_empty():
        return receipt
    if trial:
        receipt = {"run": run_id, "stage": stage_id, "outcome": str(sim.outcome), "coins": 0, "xp": 0, "first": "",
            "first_key": "", "drops": [], "scrap": 0, "trial": true}
        return receipt
    var s: Dictionary = Profile.settle(profile, run_id, sim.result(), str(sim.stage.get("reward", "")), store.cfg, data)
    receipt = s.receipt
    if not s.duplicate:
        profile = s.body
        roster.open_slots = int(profile.team_slots)
        roster.set_team(profile.team)      # KES-C-47: a hero may have joined the new slot
        save()
    return receipt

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
    return {"from": sim.center, "to": to, "text": text("guide_stick" if control == RallyInput.STICK and ui.text.has("guide_stick") else "guide_drag"),
        "again": guide_moved >= float(g.drag_px)}

# Seconds left shown big once countdown_sec or fewer remain (0 otherwise).
func countdown() -> int:
    var n := int(ui.get("countdown_sec", 0))
    if sim == null or sim.outcome != "" or n <= 0 or sim.boss_dying():
        return 0
    var left: float = float(sim.limit_ticks - sim.tick_count) / sim.hz
    var secs: int = int(ceil(left - 0.0001))
    return secs if secs > 0 and secs <= n else 0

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
# "stage:<id>", "locked", "blocked" or "none".
func press(p: Vector2, id: int) -> String:
    match overlay:
        "falling":
            return "blocked"
        "result":
            var buttons := result_buttons()
            if buttons.has("next") and buttons.next.has_point(p):
                next_stage()
                return "next"
            if buttons.retry.has_point(p):
                retry()
                return "retry"
            if buttons.map.has_point(p):
                open_map()
                return "map"
            if rect(ui.layout.result_team).has_point(p):
                open_prepare()
                return "team"
            if layout("result_grow").has_point(p):
                open_grow()
                return "grow"
            if layout("result_home").has_point(p):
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
        "bestiary":
            return _press_bestiary(p)
        "tavern":
            var what: String = tavern.press(p)
            if what == "close":
                overlay = tavern_back
            elif what == "trial" and tavern == dev_tavern:
                start_trial()
            return "tavern:" + what
        "map":
            if layout("map_back").has_point(p):
                overlay = hub
                return "back"
            if layout("map_tavern").has_point(p):
                open_tavern()
                return "tavern"
            if dev_tavern_available() and layout("map_dev_tavern").has_point(p):
                open_dev_tavern()
                return "dev_tavern"
            for n in map_model():
                if n.rect.has_point(p):
                    if not n.unlocked:
                        return "locked"
                    new_run(n.id)
                    return "stage:" + n.id
            return "blocked"
        "prepare":
            return _press_prepare(p)
        "grow":
            return _press_grow(p)
        "hero":
            return _press_hero(p)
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
            return _press_tree(p)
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
    if layout("pause").has_point(p):
        pause()
        return "pause"
    if layout("next_wave").has_point(p) and sim.can_call_next_wave():
        sim.call_next_wave()
        return "next_wave"
    if input.down(id, p):
        return "rally"
    return "none"

func move(id: int, p: Vector2):
    if overlay == "":
        input.move(id, p)

func release(id: int, canceled := false):
    input.up(id, canceled)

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

# Device back goes up one layer only; on a result it goes home (docs/05).
func back() -> String:
    match overlay:
        "":
            pause()
            return "pause"
        "result":
            open_home()
            return "home"
        "prepare", "map", "grow":
            overlay = hub
            return "back"
        "settings", "bestiary":
            overlay = "home"
            return "back"
        "workshop":
            return close_workshop()
        "tree":
            if tree_confirm:
                tree_confirm = false     # KES-C-77: back closes the reset confirm box first
                return "cancel"
            overlay = tree_back
            return "back"
        "hero":
            overlay = hero_back
            return "back"
        "tavern":
            if tavern.back() == "close":
                overlay = tavern_back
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
            campaign.record(stage_id, sim.stars())   # KES-C-45: retry during the boss death show keeps the clear
    new_run("", trial_team if trial else {})

# Stage after this one in ui.json stage_order, offered only after a victory; "" otherwise.
func next_stage_id() -> String:
    if sim.outcome != "victory" or trial:
        return ""
    var order: Array = ui.stage_order
    var i := order.find(stage_id)
    return str(order[i + 1]) if i >= 0 and i + 1 < order.size() else ""

func next_stage() -> bool:
    var id := next_stage_id()
    if id == "":
        return false
    new_run(id)
    return true

# Campaign map (stage select), opened from the result panel or the home screen.
func open_map() -> bool:
    if not _open_from_hub():
        return false
    overlay = "map"
    input.clear()
    return true

# KES-C-48: map, prepare and grow open from a result or from home and remember which.
func _open_from_hub() -> bool:
    if overlay not in ["result", "home"]:
        return false
    hub = overlay
    return true

# Result panel buttons: "重试" + "选关", or "重试" + "选关" + "下一关" after a victory with a
# later stage.
func result_buttons() -> Dictionary:
    if next_stage_id() != "":
        return {"retry": layout("result_retry_pair"), "map": layout("result_map_pair"), "next": layout("result_next")}
    return {"retry": layout("result_retry"), "map": layout("result_map")}

# "1-2 突破盾墙": chapter 1, stage index from battle.json order.
func stage_label(id := "") -> String:
    if id == "":
        id = stage_id
    var stages: Array = data.battle.stages
    for k in range(stages.size()):
        if stages[k].id == id:
            return text("stage_label") % [k + 1, str(stages[k].name)]
    return id

# Labels of the three stage stars: nobody down (KES-C-59; the key stays "hp"), time from the
# stage (sim.star_time).
func star_labels() -> Dictionary:
    return {"clear": text("star_clear"), "hp": text("star_hp"),
        "time": text("star_time") % roundi(sim.star_time())}

# One node per stage_order entry: best stars this session, unlocked, cleared, button rect.
func map_model() -> Array:
    var out: Array = []
    for id in ui.stage_order:
        out.append({"id": id, "label": stage_label(id), "stars": campaign.stars_of(id),
            "count": Campaign.count(campaign.stars_of(id)), "unlocked": campaign.unlocked(id),
            "cleared": campaign.cleared(id), "current": id == stage_id, "rect": rect(ui.layout.map_nodes[id])})
    return out

# ---- formal tavern (K07b) ----

# Opens the formal tavern from the map or home on the live profile (tickets booked since the
# last visit included); closing it goes back there.
func open_tavern() -> bool:
    if overlay not in ["map", "home"]:
        return false
    tavern_back = overlay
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

# Opens the dev test pool from the map; the test profile lives next to the formal one under
# the same save folder, in its own file ("" keeps it in memory as well).
func open_dev_tavern() -> bool:
    if overlay != "map" or not dev_tavern_available():
        return false
    if dev_tavern == null:
        dev_tavern = load(dev_tavern_path).new(data, store.dir, Content.read("tavern"), store.cfg)
    else:
        dev_tavern.state = "main"
    tavern_back = "map"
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

# Map footer: the profile's level, XP, coins and scrap.
func wallet_line() -> String:
    return text("map_wallet") % [Progression.level(profile), xp_total(), coins(), scrap()]

# Map corner: the build's version (project.godot application/config/version).
func version_line() -> String:
    return text("map_version") % str(ProjectSettings.get_setting("application/config/version", ""))

func scrap() -> int:
    return int(profile.wallet.get("scrap", 0))

func notice_text() -> String:
    return text("save_" + save_notice) if save_notice != "" else ""

func close_notice():
    overlay = after_notice
    after_notice = ""

# ---- home (KES-C-48) ----

# Opens home from a result, a menu or the start of the game. A battle under way is never left
# this way (false); the start notice stays on top and home comes up once it is closed.
func open_home() -> bool:
    if overlay == "notice":
        after_notice = "home"
        return true
    if overlay in ["", "pause", "confirm", "choice", "levelup"] and sim.outcome == "" and sim.tick_count > 0:
        return false
    overlay = "home"
    hub = "home"
    confirm_action = ""
    input.clear()
    return true

# 出战: the first stage in stage_order that is unlocked and not yet won, else the last one.
func home_stage() -> String:
    var order: Array = ui.stage_order
    for id in order:
        if campaign.unlocked(id) and not campaign.cleared(id):
            return str(id)
    return str(order[order.size() - 1])

func home_go() -> String:
    new_run(home_stage())
    return "go"

func _press_home(p: Vector2) -> String:
    var L: Dictionary = ui.layout
    if layout("home_go").has_point(p):
        return home_go()
    if layout("home_map").has_point(p):
        open_map()
        return "map"
    if layout("home_team").has_point(p) or L.home_heroes.values().any(func(r): return rect(r).has_point(p)):
        open_prepare()
        return "team"
    for key in L.home_gear:
        if rect(L.home_gear[key]).has_point(p):
            var id = TeamRules.slots(roster.team)[SLOT_KEYS.find(key)]
            return open_hero(str(id)) if id != null else "blocked"
    if layout("home_grow").has_point(p):
        open_grow()
        return "grow"
    if layout("home_talent").has_point(p):
        return open_tree()
    if layout("home_tavern").has_point(p):
        open_tavern()
        return "tavern"
    if layout("home_settings").has_point(p):
        overlay = "settings"
        return "settings"
    if ui.layout.has("home_bestiary") and layout("home_bestiary").has_point(p):
        return open_bestiary()
    return "blocked"

# 设置: the pause panel's switches (finger lift, sound, effects), saved the same way.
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
    if rect(b.fx).has_point(p):
        set_low_fx(not low_fx)
        return "fx"
    if rect(b.back).has_point(p):
        overlay = "home"
        return "back"
    return "blocked"

# ---- bestiary (KES-C-71) ----

# From home. The detail panel starts on the entry shown last, else the first one met, else
# the first one.
func open_bestiary() -> String:
    if overlay != "home":
        return "blocked"
    overlay = "bestiary"
    var all := Bestiary.ids(data)
    if not all.has(beast_sel):
        beast_sel = ""
        for u in all:
            if Bestiary.has_met(profile, u):
                beast_sel = u
                break
        if beast_sel == "" and not all.is_empty():
            beast_sel = str(all[0])
    return "bestiary"

func _press_bestiary(p: Vector2) -> String:
    if layout("bestiary_back").has_point(p):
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

# Home screen: the team in battle order (left aid, lead, right aid) with tap rects, each
# fielded hero's three gear slots under its card (KES-C-60), level, coins, tickets and the
# 出战 stage.
func home_model() -> Dictionary:
    var L: Dictionary = ui.layout
    var ids := TeamRules.slots(roster.team)
    var team: Array = []
    for i in [1, 0, 2]:
        var id = ids[i]
        var key: String = SLOT_KEYS[i]
        var h := {"key": key, "label": text("slot_" + key), "hero": "", "name": text("slot_empty"), "tier": "",
            "skill": "", "loan": false, "rect": rect(L.home_heroes[key]),
            "locked": not roster.slot_open(i), "lock_text": slot_lock_text(i)}    # KES-C-47
        if id != null:
            h.merge({"hero": id, "name": hero_names[id], "tier": str(heroes_info[id].tier),
                "skill": str(_skill_entry(id, "lead" if i == 0 else "assist").get("name", "")),
                "loan": roster.status(id) not in ["owned", ""]}, true)
        team.append(h)
    var gear: Array = []
    for h in team:
        gear.append({"key": h.key, "hero": h.hero, "rect": rect(L.home_gear[h.key]), "locked": h.locked,
            "slots": hero_slots(h.hero) if h.hero != "" else []})
    var go := home_stage()
    return {"level": Progression.level(profile), "coins": coins(), "tickets": tickets(), "team": team, "gear": gear,
        "go": go, "go_label": stage_label(go), "version": version_line()}

# ---- prepare screen (K04): pick lead and two aids from the selectable heroes ----

func open_prepare():
    if not _open_from_hub():
        return
    overlay = "prepare"
    draft = roster.team.duplicate(true)
    notice = ""
    # KES-C-47: right after a slot opened, that slot is picked so the next hero tap fills it.
    pick_slot = new_slot()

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
    if rect(L.prepare_back).has_point(p):
        overlay = hub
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

# Fields the draft if the roster accepts it; otherwise shows why and changes nothing. From a
# result it replays that stage, from home it starts home's 出战 stage.
func start_team() -> String:
    var r: Dictionary = roster.set_team(draft)
    if not r.ok:
        notice = reason_text(r)
        return "rejected"
    profile = Profile.with_team(profile, roster.team)
    save()
    new_run(home_stage() if hub == "home" else "")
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
    var stages: Array = data.battle.stages
    for k in range(stages.size()):
        if stages[k].id == id:
            return text("stage_code") % (k + 1)
    return id

func reason_text(r: Dictionary) -> String:
    var t := text("team_err_" + str(r.code))
    return t % hero_names.get(r.hero, r.hero) if "%s" in t else t

func _skill_entry(id, role: String) -> Dictionary:
    if id == null:
        return {}
    var sid = data.skills.heroes[id].get(role)
    return {} if sid == null else data.skills.skills[sid]

func prepare_model() -> Dictionary:
    var ids := TeamRules.slots(draft)
    var slots: Array = []
    for i in range(ids.size()):
        var id = ids[i]
        var role := "lead" if i == 0 else "assist"
        var sk := _skill_entry(id, role)
        slots.append({"index": i, "key": SLOT_KEYS[i], "label": text("slot_" + SLOT_KEYS[i]),
            "hero": "" if id == null else id, "name": text("slot_empty") if id == null else hero_names[id],
            "skill": str(sk.get("name", "")), "selected": pick_slot == i,
            "triggers": id == null or i == 0 or TeamRules.assist_triggers(draft, data, id),
            "loan": id != null and roster.status(id) not in ["owned", ""],
            "locked": not roster.slot_open(i), "lock_text": slot_lock_text(i)})
    var cards: Array = []
    var desc_key := "assist" if pick_slot > 0 else "lead"
    for id in selectable():
        var info: Dictionary = heroes_info[id]
        var f := str(info.faction)
        var sb := Progression.star_bonus(data, Progression.hero_star(profile, id, data))   # KES-C-61
        cards.append({"hero": id, "name": hero_names[id], "tier": str(info.tier),
            "faction": str(data.team.factions[f].name), "loan": roster.status(id) not in ["owned", ""],
            "slot": ids.find(id), "role": desc_key, "skill": str(_skill_entry(id, desc_key).get("name", "")),
            "desc": str(info[desc_key]), "star": sb.star, "star_text": text("hero_star") % sb.star,
            "star_damage": text("star_damage") % sb.damage, "star_hp": text("star_hp_bonus") % sb.hp})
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
    var left := maxf(0.0, float(sim.limit_ticks - sim.tick_count) / sim.hz)
    var secs := int(ceil(left - 0.0001))
    var wave_label: String = text("wave") % [maxi(1, started), sim.waves.size()]
    if not sim.field.is_empty():
        # KES-C-30 field stages: progress is kills toward the goal, or the boss's HP.
        if sim.goal_cfg.has("boss"):
            wave_label = text("goal_boss") % boss_percent()
        else:
            wave_label = text("goal_kills") % [sim.kills, int(sim.goal_cfg.kills)]
    return {
        "waves": waves, "wave_label": wave_label,
        "hp": sim.team_hp, "max_hp": sim.max_hp, "shield": sim.shield,
        "time_left": left, "timer": "%d:%02d" % [floori(secs / 60.0), secs % 60],
        "next_wave": overlay == "" and sim.can_call_next_wave(),
        "avatars": avatars(), "overlay": overlay,
        "guide": guide_model(), "countdown": countdown(),
        "level_on": Upgrades.enabled(sim), "level": int(sim.up.get("level", 1)),
        "xp": int(sim.up.get("xp", 0)), "xp_need": Upgrades.need(sim) if Upgrades.enabled(sim) else 0,
    }

# Goal boss HP left in whole percent (0 once it is down).
func boss_percent() -> int:
    for m in sim.mobs:
        if m.id == sim.boss_id:
            return ceili(100.0 * float(m.hp) / float(m.max_hp))
    return 0

# Bottom row: left assist, lead, right assist (docs/02). progress 0..1 fills the ring;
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
        var a := {"hero": id, "index": i, "role": "lead" if i == 0 else "assist",
            "progress": 1.0, "ready": true, "pips": -1, "pips_max": 0, "returning": h.returning,
            "loan": trial or roster.status(id) not in ["owned", ""], "empty": false,
            "hp": int(h.hp), "max_hp": int(h.max_hp), "shield": int(h.shield), "down": bool(h.down),
            "revivable": sim.can_revive(h)}
        if i == 0:
            var full: int = sim.lead_cd_full()
            a.progress = 1.0 - float(sim.lead_cd) / full
            a.ready = sim.lead_cd == 0
        else:
            for k in sim.assists:
                var s: Dictionary = sim.assists[k]
                if s.hero.stats.id != id:
                    continue
                var full: int = sim.assist_cd_full(s.skill)
                a.ready = s.cd == 0
                a.progress = 1.0 - float(s.cd) / full
                if s.skill.has("hits"):
                    a.pips_max = int(s.skill.hits)
                    a.pips = int(s.count)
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
    var kill_gold := 0
    var wave_gold := 0
    var win_gold := 0
    var end_gold := 0
    for k in sim.ledger:
        var g := int(sim.ledger[k])
        if str(k).begins_with("kill:"):
            kill_gold += g
        elif str(k).begins_with("wave:"):
            wave_gold += g
        elif str(k) == "end":
            end_gold += g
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
        hint = str(ui.hints.get(worst, "")) if r.reason == "hp" and worst != "" else (str(ui.hints.time) if r.reason == "time" else "")
    var reason_text := text("reason_" + r.reason)
    if r.reason == "clear" and ui.get("stage_clear", {}).has(stage_id):
        reason_text = str(ui.stage_clear[stage_id])
    # The first clear shown is what the profile booked, not the run's own preview.
    var first := str(receipt.get("first", ""))
    var table := Progression.gear_table(data)
    var first_name: String = table[first].name if table.has(first) else ""
    # Drops as booked. C-33: every drop is a copy at its quality, a first copy marked new;
    # receipts booked before C-33 may still list a repeat dismantled into scrap.
    var drop_parts: Array = []
    for d in receipt.get("drops", []):
        var nm: String = table[d.gear].name if table.has(d.gear) else str(d.gear)
        if d.has("q"):
            nm = Progression.item_name(data, str(d.gear), int(d.q))
        if d.new:
            drop_parts.append(text("drop_new") % nm)
        elif int(d.get("scrap", 0)) > 0:
            drop_parts.append(text("drop_scrap") % [nm, int(d.scrap)])
        else:
            drop_parts.append(nm)
    return {
        "outcome": r.outcome, "reason": r.reason, "title": text(r.outcome), "reason_text": reason_text,
        "headline": text("headline_" + r.reason) if r.outcome == "defeat" else text(r.outcome),
        "stage": stage_id, "stage_label": stage_label(), "next": next_stage_id(),
        "time": r.time, "hp": r.hp, "max_hp": sim.max_hp, "kills": r.kills, "total": total,
        "gold": int(receipt.get("coins", r.gold)), "kill_gold": kill_gold, "wave_gold": wave_gold, "win_gold": win_gold,
        "end_gold": end_gold, "xp": int(receipt.get("xp", r.xp)),
        "tickets": int(receipt.get("tickets", 0)),
        "first_clear": first, "first_clear_name": first_name,
        "run_id": run_id, "save_failed": save_dirty, "coins_total": coins(), "xp_total": xp_total(),
        "worst_unit": worst, "worst_damage": worst_dmg,
        "worst_name": str(ui.unit_names.get(worst, worst)), "hint": hint,
        "stars": r.stars, "star_labels": star_labels(), "trial": trial,
        "drops": receipt.get("drops", []).duplicate(true), "scrap": int(receipt.get("scrap", 0)),
        "drops_line": text("drops") % "、".join(drop_parts) if not drop_parts.is_empty() else "",
        "slot_line": slot_line(),
        "star_row": star_rows(),
    }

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

# ---- growth screen (K06b): level, forge, three gear slots, talents ----

func open_grow():
    if not _open_from_hub():
        return
    overlay = "grow"
    grow_notice = ""
    grow_notice_ok = true
    grow_focus = ""

func _press_grow(p: Vector2) -> String:
    var L: Dictionary = ui.layout
    for key in L.grow_heroes:
        if rect(L.grow_heroes[key]).has_point(p):
            var id = TeamRules.slots(roster.team)[SLOT_KEYS.find(key)]
            return open_hero(str(id)) if id != null else "empty"
    var ids := Progression.gear_ids(data)
    for i in range(mini(ids.size(), L.grow_gear.size())):
        if rect(L.grow_gear[i]).has_point(p):
            return grow_gear(str(ids[i]))
    var ws := Progression.wings(data)
    for i in range(mini(ws.size(), L.grow_branches.size())):
        if rect(L.grow_branches[i]).has_point(p):
            return open_tree(str(ws[i].id))
    if layout("grow_level").has_point(p):
        return grow_level_up()
    if layout("grow_ws").has_point(p):
        return open_workshop()
    if layout("grow_tree").has_point(p):
        return open_tree()
    if layout("grow_back").has_point(p):
        overlay = hub
        return "back"
    return "blocked"

# A gear card (KES-C-60: wearing is on the hero page): the first tap shows what it does, a tap
# on the card already shown forges one more copy.
func grow_gear(id: String) -> String:
    if grow_focus != id:
        grow_focus = id
        grow_notice = ""
        return "focus"
    return grow_craft(id)

func grow_craft(id: String) -> String:
    var r := Progression.craft(profile, new_id("req"), id, data)
    var nm: String = Progression.gear_table(data).get(id, {}).get("name", id)
    return _apply_op(r, "craft", text("grow_ok_craft") % [nm, int(r.receipt.get("scrap", 0))])

func grow_level_up() -> String:
    var r := Progression.level_up(profile, new_id("req"), data)
    return _apply_op(r, "level", text("grow_ok_level") % [int(r.receipt.get("level", 0)), int(r.receipt.get("xp", 0)),
        int(r.receipt.get("coins", 0))])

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

# ---- talent tree (KES-C-77 plan A 三翼星盘) ----

# From the grow panel or home (KES-C-48 天赋); wing "" or a wing ID (the focus goes to the
# first cell of that wing that can take a rank, else its first). Back returns to where it was
# opened. A profile the schema 8 migration marked (talent_notice) shows the redo banner once:
# the mark is removed and saved now.
func open_tree(wing := "") -> String:
    if overlay not in ["grow", "home"]:
        return "blocked"
    tree_back = overlay
    overlay = "tree"
    grow_notice = ""
    grow_notice_ok = true
    tree_confirm = false
    tree_focus = ""
    var ids: Array = Progression.talent_ids(data)
    for w in Progression.wings(data):
        if w.id == wing:
            ids = w.nodes
            tree_focus = str(w.nodes[0])
    for id in ids:
        if Progression.talent_block(profile, data, id).code == "":
            tree_focus = id
            break
    if tree_focus == "":
        tree_focus = Progression.root_id(data)
    if profile.has("talent_notice"):
        var n := int(profile.talent_notice)
        grow_notice = text("tree_redone_points") % n if n > 0 else text("tree_redone")
        profile.erase("talent_notice")
        save()
    return "tree"

func _press_tree(p: Vector2) -> String:
    var L: Dictionary = ui.layout
    if tree_confirm:
        if rect(L.confirm_buttons.yes).has_point(p):
            tree_confirm = false
            return tree_reset()
        if rect(L.confirm_buttons.no).has_point(p):
            tree_confirm = false
            return "cancel"
        return "blocked"
    for id in L.tree_nodes:
        if rect(L.tree_nodes[id]).has_point(p):
            return tree_tap(str(id))
    if layout("tree_act").has_point(p):
        return tree_act()
    if layout("tree_reset").has_point(p):
        return tree_ask_reset()
    if layout("tree_back").has_point(p):
        overlay = tree_back
        return "back"
    return "blocked"

# Cell IDs the screen draws: the root, then the talent nodes in progression.json order.
func tree_ids() -> Array:
    return [Progression.root_id(data)] + Progression.talent_ids(data)

# A tap only selects a cell (the description and the button below follow it); the button acts,
# so a stray tap never spends points (KES-C-73 section 7).
func tree_tap(id: String) -> String:
    if not tree_ids().has(id):
        return "blocked"
    tree_focus = id
    grow_notice = ""
    return "focus"

# The button under the description: lights the selected cell or gives it its next rank; any
# other state is refused with the reason (nothing changes).
func tree_act() -> String:
    var table := Progression.talent_table(data)
    if not table.has(tree_focus) or table[tree_focus].kind == "root":
        grow_notice = ""
        return "blocked"
    var r := Progression.unlock(profile, new_id("req"), tree_focus, data)
    var t: Dictionary = table[tree_focus]
    var rk := int(r.receipt.get("rank", 0))
    var ok := text("tree_ok_unlock") % [t.name, int(r.receipt.get("points", 0))] if rk <= 1 \
        else text("tree_ok_rank") % [t.name, rk, int(t.ranks), int(r.receipt.get("points", 0))]
    return _apply_op(r, "unlock", ok)

# Select a cell and act on it (tests, tools).
func tree_light(id: String) -> String:
    tree_tap(id)
    return tree_act()

# 重置 asks first (KES-C-73: the confirm box names the points back and the coins); nothing lit or
# too few coins is refused at once.
func tree_ask_reset() -> String:
    var price := Progression.reset_price(profile, data)
    if Progression.talent_ranks(profile, data).is_empty() or coins() < price:
        return tree_reset()
    tree_confirm = true
    return "confirm"

func tree_reset() -> String:
    var r := Progression.reset_talents(profile, new_id("req"), data)
    var ok := text("tree_ok_reset_free") % int(r.receipt.get("refund", 0)) if bool(r.receipt.get("free", false)) \
        else text("tree_ok_reset") % [int(r.receipt.get("refund", 0)), int(r.receipt.get("coins", 0))]
    return _apply_op(r, "reset", ok)

# A cell's state (KES-C-73 section 7): root; full (every rank lit); more (lit, the next rank
# affordable); lit_short (lit, too few points for the next rank); open (dark, can be lit);
# short (dark, linked to a lit cell, too few points); dark (no lit cell linked); locked (the
# other capstone of its pair is lit).
func tree_state(id: String) -> String:
    var t: Dictionary = Progression.talent_table(data)[id]
    if t.kind == "root":
        return "root"
    var rk := Progression.rank(profile, id)
    var why := str(Progression.talent_block(profile, data, id).code)
    if rk >= int(t.ranks):
        return "full"
    if rk > 0:
        return "more" if why == "" else "lit_short"
    match why:
        "":
            return "open"
        "pair":
            return "locked"
        "points":
            return "short"
    return "dark"

const LIT_STATES := ["root", "full", "more", "lit_short"]
const KIND_TEXT := {"root": "tree_kind_root", "stat": "tree_kind_stat", "mech": "tree_kind_mech", "cap": "tree_kind_cap",
    "link": "tree_kind_link"}

func talent_icon(id: String) -> String:
    var icons: Dictionary = ui.get("talent_icons", {})
    return str(icons.get(id, icons.get("_default", "icon_talent")))

func tree_model() -> Dictionary:
    var table := Progression.talent_table(data)
    var free := Progression.points_free(profile, data)
    var total := Progression.points_total(profile, data)
    var spent := Progression.points_spent(profile, data)
    var L: Dictionary = ui.layout
    var nodes: Array = []
    var states := {}
    for id in tree_ids():
        var t: Dictionary = table[id]
        var st := tree_state(id)
        states[id] = st
        var rk := Progression.rank(profile, id) if t.kind != "root" else 1
        nodes.append({"id": id, "name": t.name, "kind": t.kind, "wing": t.wing, "rank": rk, "ranks": int(t.ranks),
            "cost": int(t.cost), "state": st, "lit": LIT_STATES.has(st), "focus": tree_focus == id,
            "badge": "%d/%d" % [rk, int(t.ranks)] if t.kind != "root" else "", "rect": rect(L.tree_nodes[id]),
            "icon": talent_icon(id)})
    # Links: gold when both ends are lit, mint from a lit cell to one that can be lit now, else dark.
    var links: Array = []
    for l in data.progression.talent_tree.links:
        var a := str(l[0])
        var b := str(l[1])
        var st := "dark"
        if LIT_STATES.has(states[a]) and LIT_STATES.has(states[b]):
            st = "lit"
        elif (LIT_STATES.has(states[a]) and states[b] == "open") or (LIT_STATES.has(states[b]) and states[a] == "open"):
            st = "open"
        links.append({"a": a, "b": b, "state": st})
    var pairs: Array = []
    var tp: Array = data.progression.talent_tree.pairs
    for i in range(mini(tp.size(), L.tree_pairs.size())):
        pairs.append({"a": str(tp[i][0]), "b": str(tp[i][1]), "rect": rect(L.tree_pairs[i]), "text": text("tree_pair"),
            "locked": states[tp[i][0]] == "locked" or states[tp[i][1]] == "locked"})
    var wings: Array = []
    for w in Progression.wings(data):
        var pts := Progression.wing_points(profile, data, w.id)
        wings.append({"id": w.id, "name": w.name, "points": pts, "text": text("tree_wing") % [w.name, pts],
            "rect": rect(L.tree_wings[w.id])})
    var price := Progression.reset_price(profile, data)
    return {
        "spent": spent, "total": total, "free": free,
        "points_line": text("tree_points") % [spent, total], "free_line": text("tree_free") % free,
        "nodes": nodes, "links": links, "pairs": pairs, "wings": wings, "detail": tree_detail(),
        "notice": grow_notice, "notice_ok": grow_notice_ok,
        "reset_text": text("tree_reset_free") if price == 0 else text("tree_reset") % price,
        "can_reset": not Progression.talent_ranks(profile, data).is_empty() and coins() >= price,
        "confirm": tree_confirm, "confirm_title": text("tree_confirm"),
        "confirm_note": text("tree_confirm_free") % spent if price == 0 else text("tree_confirm_note") % [spent, price],
    }

# The selected cell for the panel under the tree: name, kind tag, ranks and price, what one rank
# does, the full effect (ranked cells) or the pair line (capstones), and the button's text and
# look ("go": it acts, "short": too few points, "off": nothing to do).
func tree_detail() -> Dictionary:
    var table := Progression.talent_table(data)
    if not table.has(tree_focus):
        return {}
    var t: Dictionary = table[tree_focus]
    var st := tree_state(tree_focus)
    var rk := Progression.rank(profile, tree_focus)
    var meta := text("tree_meta_root")
    if t.kind != "root":
        meta = (text("tree_meta_ranks") if int(t.ranks) > 1 else text("tree_meta_one")) % [rk, int(t.ranks), int(t.cost)]
    var extra := str(t.full)
    var extra_bad := false
    if t.pair != "":
        var other: String = table[t.pair].name
        extra = text("tree_pair_locked") % [other, other] if st == "locked" else text("tree_pair_with") % other
        extra_bad = st == "locked"
    var btn := ""
    var look := "off"
    match st:
        "open":
            btn = text("tree_btn_light") % int(t.cost)
            look = "go"
        "more":
            btn = text("tree_btn_rank") % int(t.cost)
            look = "go"
        "full":
            btn = text("tree_btn_full")
        "lit_short", "short":
            btn = text("tree_btn_short") % (int(t.cost) - Progression.points_free(profile, data))
            look = "short"
        "dark":
            btn = text("tree_btn_dark")
        "locked":
            btn = text("tree_btn_locked")
        "root":
            btn = text("tree_btn_root")
    return {"id": tree_focus, "name": t.name, "kind": t.kind, "tag": text(KIND_TEXT[t.kind]), "meta": meta,
        "desc": str(t.desc), "extra": extra, "extra_bad": extra_bad, "state": st, "button": btn, "look": look,
        "icon": talent_icon(tree_focus)}

func op_reason(r: Dictionary) -> String:
    var args: Array = []
    for a in r.args:
        args.append(stage_label(a) if a is String and data.battle.stages.any(func(x): return x.id == a) else a)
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
        out.append({"slot": s, "label": text("slot_" + s), "gear": id, "q": q, "name": _gear_name(id, q)})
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

func grow_model() -> Dictionary:
    var p: Dictionary = data.progression
    var lv := Progression.level(profile)
    var table := Progression.gear_table(data)
    var lo := Progression.loadout(profile, data)
    var m := Progression.battle_mods(lo.gear, lo.talents, roster.team, data)
    var level_coef := Progression.level_damage(data, lv)
    # KES-C-60: one card per fielded hero (tap: its hero page), in battle order.
    var heroes: Array = []
    var ids := TeamRules.slots(roster.team)
    for i in [1, 0, 2]:
        var key: String = SLOT_KEYS[i]
        var h := {"key": key, "label": text("slot_" + key), "hero": "", "name": text("slot_empty"), "line": ""}
        if ids[i] != null:
            var worn := Progression.hero_gear(profile, str(ids[i]), data).size()
            h.merge({"hero": str(ids[i]), "name": hero_names[ids[i]],
                "line": text("grow_hero_gear") % [worn, data.progression.slots.size()]}, true)
        heroes.append(h)
    var gear: Array = []
    for id in Progression.gear_ids(data):
        var g: Dictionary = table[id]
        var owned := Progression.owns(profile, id)
        var why := Progression.craft_block(profile, data, id)
        var state := "craft" if why.code in ["", "scrap"] else str(why.code)
        var action := text("grow_craft") % Progression.craft_price(data, id)
        match state:
            "badge":
                action = text("grow_badge_from") % stage_code(Progression.badge_stage(data, id))
            "locked":
                action = text("grow_locked") % stage_label(str(p.craft_unlock_stage))
        var bq := Progression.best_quality(profile, id)
        var copies := Progression.total(profile, id)
        gear.append({"id": id, "name": _gear_name(id, bq if Progression.normal_pool(data).has(id) else -1) if owned else g.name,
            "slot": g.slot, "slot_label": text("slot_" + g.slot) + (text("ws_count") % copies if copies > 0 else ""),
            "desc": g.desc, "q": bq, "copies": copies, "owned": owned, "state": state, "action": action,
            "focus": grow_focus == id})
    # KES-C-34 / KES-C-77: one card per talent wing (lit nodes, points, the capstone taken);
    # tap opens the tree on that wing.
    var branches: Array = []
    var ttable := Progression.talent_table(data)
    for w in Progression.wings(data):
        var n := 0
        var cap := ""
        for id in w.nodes:
            if Progression.lit(profile, id):
                n += 1
                if ttable[id].kind == "cap":
                    cap = str(ttable[id].name)
        var pts := Progression.wing_points(profile, data, w.id)
        branches.append({"id": w.id, "name": w.name, "lit": n, "size": w.nodes.size(), "points": pts,
            "line": text("grow_branch") % pts,
            "next_line": text("grow_branch_cap") % cap if cap != "" else text("grow_branch_nocap")})
    var focus_desc := ""
    if table.has(grow_focus):
        var fq := Progression.best_quality(profile, grow_focus)
        if fq >= 0 and Progression.normal_pool(data).has(grow_focus):
            focus_desc = "%s：%s" % [Progression.item_name(data, grow_focus, fq), fx_text(grow_focus, fq)]
        else:
            focus_desc = "%s：%s" % [table[grow_focus].name, table[grow_focus].desc]
    var maxed := lv >= int(p.max_level)
    return {
        "info": text("grow_info") % [lv, xp_total(), int(p.xp_per_level), coins(), scrap()],
        "stats": text("grow_stats") % [team_max_hp(m), roundi(float(m.normal_add) * 100),
            roundi(float(m.skill_add) * 100), roundi(float(m.speed_add) * 100), roundi(float(data.follow.radius) + float(m.radius_add) + float(m.heroes.get(str(roster.team.lead), {}).get("radius_add", 0.0))), level_coef,
            Progression.level_hp(data, lv)],
        "mods": m, "level": lv, "level_text": text("grow_level_max") if maxed else text("grow_level_up") % int(p.xp_per_level),
        # KES-C-39: the level's coin price on a second line ("" when free or maxed).
        "level_coins_text": "" if maxed or Progression.level_coins(profile, data) <= 0 else text("grow_level_coins") % Progression.level_coins(profile, data),
        "can_level": not maxed and xp_total() >= int(p.xp_per_level) and coins() >= Progression.level_coins(profile, data),
        "heroes": heroes, "gear": gear, "branches": branches, "detail": focus_desc,
        "notice": grow_notice, "notice_ok": grow_notice_ok,
        "points": Progression.points_free(profile, data),
        "tree_text": text("grow_tree") % Progression.points_free(profile, data),
        # KES-C-52: the 天赋树 button on two lines (name, free points) so neither runs over its rim.
        "tree_lines": [text("grow_tree_title"), text("grow_tree_points") % Progression.points_free(profile, data)],
    }

# ---- hero page (KES-C-60): each hero's own three slots ----

# Heroes the page has tabs for: team.json selectable, those the profile can field (owned or
# loaned), in that order.
func hero_ids() -> Array:
    return selectable().filter(func(id): return roster.can_field(str(id))).map(func(id): return str(id))

# From home (a hero's gear) or the growth screen (a hero card); hero "" or one without a tab
# opens on the lead. Back returns to where it was opened.
func open_hero(hero := "") -> String:
    if overlay not in ["grow", "home"]:
        return "blocked"
    hero_back = overlay
    overlay = "hero"
    hero_sel = hero if hero_ids().has(hero) else str(roster.team.lead)
    hero_focus = ""
    grow_notice = ""
    grow_notice_ok = true
    return "hero"

func _press_hero(p: Vector2) -> String:
    var L: Dictionary = ui.layout
    var ids := hero_ids()
    for i in range(mini(ids.size(), L.hero_tabs.size())):
        if rect(L.hero_tabs[i]).has_point(p):
            return hero_tab(ids[i])
    for slot in L.hero_slots:
        if rect(L.hero_slots[slot]).has_point(p):
            return hero_unequip(slot)
    var gear := Progression.gear_ids(data)
    for i in range(mini(gear.size(), L.hero_gear.size())):
        if rect(L.hero_gear[i]).has_point(p):
            return hero_gear_tap(str(gear[i]))
    if layout("hero_auto").has_point(p):
        return hero_auto()
    if layout("hero_back").has_point(p):
        overlay = hero_back
        return "back"
    return "blocked"

func hero_tab(id: String) -> String:
    if not hero_ids().has(id):
        return "blocked"
    hero_sel = id
    hero_focus = ""
    grow_notice = ""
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

# What the shown hero's gear does in battle with the current team: its max HP and the
# percentages its own gear adds (the talents are on the growth screen).
func hero_stats(hero: String) -> Dictionary:
    var lo := Progression.loadout(profile, data)
    var ids := TeamRules.slots(roster.team)
    var t: Dictionary = roster.team
    if not ids.has(hero):
        t = {"lead": hero, "aids": [null, null]}      # benched: as it would fight leading
    var m := Progression.battle_mods(lo.gear, lo.talents, t, data)
    var hm: Dictionary = m.heroes.get(hero, Progression.hero_mods({}, "", data))
    return {"hp": int(BattleSim.hero_max_hp(data, [hero], m, lo)[hero]), "mods": hm}

func hero_model() -> Dictionary:
    var table := Progression.gear_table(data)
    var team := TeamRules.slots(roster.team)
    var tabs: Array = []
    for id in hero_ids():
        var i := team.find(id)
        var star := Progression.hero_star(profile, id, data)
        tabs.append({"hero": id, "name": hero_names[id], "selected": id == hero_sel, "loan": roster.status(id) != "owned",
            "role": text("slot_" + SLOT_KEYS[i]) if i >= 0 else "", "worn": Progression.hero_gear(profile, id, data).size(),
            "star": star, "star_text": text("hero_star") % star})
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
        cards.append({"id": id, "slot": g.slot, "slot_label": text("slot_" + g.slot), "q": q if normal and q >= 0 else -1,
            "name": _gear_name(id, q if normal else -1) if q >= 0 else str(g.name), "state": state, "line": line,
            "head": head, "counts": counts, "focus": hero_focus == id})
    var st := hero_stats(hero_sel)
    var hm: Dictionary = st.mods
    var detail := ""
    if table.has(hero_focus):
        var fq := Progression.pick_quality(profile, hero_sel, hero_focus, data)
        var on := Progression.slot_item(profile, hero_sel, str(table[hero_focus].slot), data)
        if on.get("id", "") == hero_focus:
            fq = int(on.q)
        if fq >= 0 and Progression.normal_pool(data).has(hero_focus):
            detail = "%s：%s" % [Progression.item_name(data, hero_focus, fq), fx_text(hero_focus, fq)]
        else:
            detail = "%s：%s" % [table[hero_focus].name, table[hero_focus].desc]
    # KES-C-62: the shown hero's star and the damage / max HP it adds (Progression.star_bonus,
    # the same numbers as the formation cards and the result screen; loaned heroes fight at 1).
    var sb := Progression.star_bonus(data, Progression.hero_star(profile, hero_sel, data))
    var stats_lines: Array = [text("hero_stats") % [int(st.hp), roundi(float(hm.normal_add) * 100), roundi(float(hm.skill_add) * 100)],
        text("hero_stats_2") % [float(hm.cd_mult), roundi(float(hm.speed_add) * 100)]]
    return {"hero": hero_sel, "name": hero_names.get(hero_sel, hero_sel), "tabs": tabs, "slots": hero_slots(hero_sel),
        "star": sb.star, "star_damage": sb.damage, "star_hp": sb.hp,
        "star_line": text("hero_star_line") % [text("hero_star") % sb.star, text("star_damage") % sb.damage, text("star_hp_bonus") % sb.hp],
        "cards": cards, "detail": detail, "notice": grow_notice, "notice_ok": grow_notice_ok,
        "stats": " · ".join(stats_lines), "stats_lines": stats_lines}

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

func open_workshop() -> String:
    if overlay != "grow":
        return "blocked"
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
    if layout("ws_back").has_point(p):
        return close_workshop()
    return "blocked"

func close_workshop() -> String:
    overlay = "grow"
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
            "equipped": used, "selected": not ws_sel.is_empty() and ws_sel.id == c.id and int(ws_sel.q) == c.q})
    var detail := ""
    var can_merge := false
    var can_dismantle := false
    var merge_text := text("ws_merge")
    if not ws_sel.is_empty():
        var id := str(ws_sel.id)
        var q := int(ws_sel.q)
        detail = "%s ×%d：%s" % [Progression.item_name(data, id, q), Progression.count(profile, id, q), fx_text(id, q)]
        if q < Progression.max_quality(data):
            detail += "\n" + text("ws_next") % [int(p.merge_count), Progression.item_name(data, id, q + 1), fx_text(id, q + 1)]
            merge_text = text("ws_merge_cost") % Progression.merge_fee(data, q)
        else:
            detail += "\n" + text("ws_top")
        can_merge = Progression.merge_block(profile, data, id, q).code == ""
        can_dismantle = Progression.dismantle_block(profile, data, id, q).code == ""
    return {"info": text("ws_info") % scrap(), "cells": cells, "detail": detail, "can_merge": can_merge,
        "can_dismantle": can_dismantle, "merge_text": merge_text,
        "dismantle_text": text("ws_dismantle_gain") % Progression.salvage_value(profile, data, int(ws_sel.q)) if not ws_sel.is_empty() else text("ws_dismantle"),
        "qualities": data.progression.qualities.map(func(x): return str(x[1])), "notice": grow_notice, "notice_ok": grow_notice_ok}

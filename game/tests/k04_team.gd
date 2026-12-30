extends SceneTree
# K04 headless tests for formations: TeamRules validation and factions, RosterState
# (owned heroes kept apart from loans, grants booked once; KES-C-101: a new profile has no
# trial loans any more, the shipped start is Bruno alone), and the
# prepare screen in BattleFlow driven by screen taps (ECO-02 formation part: a refused
# team change leaves the state as it was and shows why). Also draws the prepare screen
# and a battle with every lead skill on the view to catch drawing errors.
#   godot --headless --path game --script res://tests/k04_team.gd
const Unlocks = preload("res://src/meta/unlocks.gd")
const Finger = preload("res://tests/lib/scripted_finger.gd")
const WaveContent = preload("res://tests/lib/wave_content.gd")  # KES-C-30: old timed-wave stages
const Slots = preload("res://tests/lib/slots.gd")
const BattleFlow = preload("res://src/ui/battle_flow.gd")
const Content = preload("res://src/battle/battle_content.gd")
const TeamRules = preload("res://src/meta/team_rules.gd")
const RosterState = preload("res://src/meta/roster_state.gd")
var failures := 0

func check(ok: bool, what: String):
    if not ok:
        failures += 1
        printerr("FAIL ", what)

func _initialize():
    Unlocks.all_open = true      # KES-C-80: every feature open, no intros (tests/c80_unlocks.gd checks the opening)
    run.call_deferred()

func run():
    test_validate()
    test_factions()
    test_roster_state()
    test_prepare_flow()
    test_prepare_rejects()
    test_prepare_model()
    test_avatars_for_team()
    await test_view_prepare_and_skills()
    print("K04_TEAM failures=", failures)
    quit(1 if failures else 0)

func team(lead, left = null, right = null) -> Dictionary:
    return {"lead": lead, "aids": [left, right]}

func center(a: Array) -> Vector2:
    return Vector2(a[0] + a[2] * 0.5, a[1] + a[3] * 0.5)

func to_result(f):
    f.press(center(f.ui.layout.pause), 1)
    f.press(center(f.ui.layout.panel_buttons.quit), 1)
    f.press(center(f.ui.layout.confirm_buttons.yes), 1)

func slot_pt(f, key: String) -> Vector2:
    return center(f.ui.layout.prepare_slots[key])

func card_pt(f, id: String) -> Vector2:
    return center(f.ui.layout.prepare_cards[f.selectable().find(id)])

# ---- rules ----

func test_validate():
    var d := WaveContent.load_all()
    var rs = RosterState.new(d)
    var ok := func(t, complete := true): return TeamRules.validate(t, rs, d, complete)
    check(ok.call(team("bruno", "penny", "nick")).ok, "default team valid")
    check(ok.call(team("astra", null, null)).ok, "lead alone valid (aids may be empty)")
    var r: Dictionary = ok.call(team("bruno", "bruno", "nick"))
    check(not r.ok and r.code == "duplicate" and r.hero == "bruno", "same hero twice refused: duplicate bruno")
    r = ok.call(team("nick", "penny", "penny"))
    check(not r.ok and r.code == "duplicate" and r.hero == "penny", "same aid twice refused")
    r = ok.call(team(null, "penny", "nick"))
    check(not r.ok and r.code == "lead_missing", "no lead refused before battle")
    check(ok.call(team(null, "penny", "nick"), false).ok, "no lead allowed while editing")
    r = ok.call({"lead": "bruno", "aids": ["penny", "nick", "astra"]})
    check(not r.ok and r.code == "too_many", "four heroes refused")
    r = ok.call(team("lance", "penny"))
    check(not r.ok and r.code == "unknown" and r.hero == "lance", "hero without battle data refused")
    var rs2 = RosterState.new(d, {"owned": {"bruno": {"stars": 1}}, "loans": {}}, team("bruno"))
    r = TeamRules.validate(team("bruno", "astra"), rs2, d)
    check(not r.ok and r.code == "unavailable" and r.hero == "astra", "not owned and not loaned refused")
    # KES-C-47: only the first open_slots slots may hold a hero; the order of checks keeps the
    # other reasons as they were.
    rs.open_slots = 1
    r = ok.call(team("bruno", "penny"))
    check(not r.ok and r.code == "locked" and r.hero == "penny", "aid in a locked slot refused: locked penny")
    check(ok.call(team("astra")).ok and not rs.set_team(team("bruno", "penny")).ok, "lead alone fine, a locked team never set")
    rs.open_slots = 2
    check(ok.call(team("bruno", "penny")).ok and ok.call(team("bruno", null, "nick")).code == "locked", "two slots: right aid still locked")
    rs.open_slots = 3

func test_factions():
    var d := WaveContent.load_all()
    var f := TeamRules.factions(team("bruno", "penny", "nick"), d)
    check(f.counts == {"wing": 2, "storm": 1} and f.active.keys() == ["wing"] and f.banner == "", "default team: wing pair")
    # KES-C-101: every back-side hit still breaks armor, so the wing pair always has a use; no
    # skill jumps or knocks back any more, so the storm and tusk pairs have none.
    check(TeamRules.faction_benefits(team("bruno", "penny", "nick"), d, "wing") and TeamRules.faction_benefits(team("penny", "bruno", "nick"), d, "wing"),
        "wing pair: armor break, whoever is first")
    var g := TeamRules.factions(team("bruno", "nick", "astra"), d)
    check(g.active.keys() == ["storm"], "Nick + Astra: storm pair")
    check(not TeamRules.faction_benefits(team("astra", "nick", "bruno"), d, "storm"), "storm pair: no jump skill any more")
    var h := TeamRules.factions(team("bruno", "penny", "astra"), d)
    check(h.active.keys() == ["wing"] and h.counts.storm == 1, "one storm hero: no storm pair")

func test_roster_state():
    var d := Content.load_all()
    var rs = RosterState.new(d)
    check(rs.owned_ids() == ["bruno"] and rs.owned_count() == 1 and rs.loans.is_empty(), "start: only Bruno owned, no trial loans")
    check(rs.status("penny") == "" and not rs.can_field("astra"), "Penny, Nick and Astra are not on loan any more")
    check(rs.team == team("bruno"), "start team: Bruno alone (team.json start)")
    var loaned = RosterState.new(d, {"owned": {"bruno": {"stars": 1}}, "loans": {"astra": "trial"}}, team("bruno"))
    check(loaned.can_field("astra") and not loaned.is_owned("astra"), "a loan (kept for old content) fields but is not owned")
    var before: Dictionary = rs.team.duplicate(true)
    var r: Dictionary = rs.set_team(team("bruno", "bruno"))
    check(not r.ok and r.code == "duplicate" and rs.team == before, "refused change leaves the team as it was")
    check(rs.grant_hero("penny", "grant:tavern_first:penny") and rs.is_owned("penny") and rs.status("penny") == "owned",
        "granting Penny makes her owned")
    r = rs.set_team(team("penny", "bruno", null))
    check(r.ok and rs.team == team("penny", "bruno", null), "valid change applied")
    check(rs.owned_count() == 2, "owned count 2")
    check(not rs.grant_hero("penny", "grant:tavern_first:penny") and rs.owned_count() == 2, "same grant_id booked once")
    check(not rs.grant_hero("lance", "grant:x"), "unknown hero cannot be granted")

# ---- prepare screen through screen taps ----

# KES-C-79: the prepare screen opens from home's 编队 (a result goes home first).
func to_prepare(f) -> String:
    if f.overlay == "result":
        f.press(f.result_buttons().home.get_center(), 1)
    return f.press(center(f.ui.layout.home_team), 1)

func test_prepare_flow():
    var f = BattleFlow.new(WaveContent.load_all())
    check(f.sim.team == team("bruno", "penny", "nick"), "boot fights with the default team")
    check(f.press(slot_pt(f, "lead"), 1) == "rally" and f.overlay == "", "during a battle the slot area is just battlefield")
    f.release(1)
    to_result(f)
    check(f.overlay == "result", "quit reaches the result")
    check(to_prepare(f) == "team" and f.overlay == "prepare", "result: 回据点, 编队 opens the prepare screen")
    check(f.draft == team("bruno", "penny", "nick") and f.pick_slot == -1, "draft starts from the current team")
    # Swap lead and left aid: Penny leads, Bruno moves left.
    check(f.press(slot_pt(f, "lead"), 1) == "slot:0" and f.pick_slot == 0, "tap lead slot selects it")
    check(f.press(slot_pt(f, "left"), 1) == "swap" and f.draft == team("penny", "bruno", "nick"), "tap left slot swaps")
    # Put Astra on the right instead of Nick.
    f.press(slot_pt(f, "right"), 1)
    check(f.press(card_pt(f, "astra"), 1) == "hero:astra" and f.draft == team("penny", "bruno", "astra"), "Astra into the right slot")
    check(f.roster.team == team("bruno", "penny", "nick"), "draft does not change the roster before 出战")
    var runs: int = f.runs
    check(f.press(center(f.ui.layout.prepare_start), 1) == "start" and f.overlay == "" and f.runs == runs + 1, "出战 starts a new run")
    check(f.sim.team == team("penny", "bruno", "astra") and f.roster.team == f.sim.team, "new run fields the chosen team")
    check(f.sim.lead.stats.id == "penny" and f.sim.heroes[0].combat.slots[0].id == "heal", "Penny first, with her 治疗术")
    # Retry keeps the team.
    to_result(f)
    f.press(f.result_buttons().main.get_center(), 1)
    check(f.sim.team == team("penny", "bruno", "astra"), "retry keeps the chosen team")
    # Back from prepare returns home (KES-C-79: one layer up) without changes.
    to_result(f)
    to_prepare(f)
    f.press(slot_pt(f, "left"), 1)
    f.press(card_pt(f, "nick"), 1)
    check(f.press(center(f.ui.layout.page_back), 1) == "back" and f.overlay == "home" and f.roster.team == team("penny", "bruno", "astra"),
        "返回 drops the draft")
    to_prepare(f)
    check(f.back() == "back" and f.overlay == "home", "device back leaves the prepare screen")

func test_prepare_rejects():
    var f = BattleFlow.new(WaveContent.load_all())
    to_result(f)
    to_prepare(f)
    var before: Dictionary = f.draft.duplicate(true)
    # Duplicate: put Penny (already left aid) into the right slot.
    f.press(slot_pt(f, "right"), 1)
    check(f.press(card_pt(f, "penny"), 1) == "rejected", "Penny twice refused")
    check(f.draft == before and f.notice == "佩妮 已在队伍中，不能重复编入", "draft unchanged, reason shown: " + f.notice)
    check(f.prepare_model().notice == f.notice, "model carries the reason")
    # Remove the lead by tapping Bruno on the lead slot, then 出战 is refused.
    f.press(slot_pt(f, "right"), 1)   # deselect
    f.press(slot_pt(f, "lead"), 1)
    check(f.press(card_pt(f, "bruno"), 1) == "hero:bruno" and f.draft.lead == null, "tap the hero in the slot empties it")
    check(not f.prepare_model().can_start, "no lead: start disabled in the model")
    var runs: int = f.runs
    check(f.press(center(f.ui.layout.prepare_start), 1) == "rejected" and f.notice == "需要一名主将", "出战 without a lead refused")
    check(f.runs == runs and f.overlay == "prepare" and f.roster.team == team("bruno", "penny", "nick"), "refusal keeps run and roster")
    # Full team, no slot picked: a hero card asks for a slot.
    var g = BattleFlow.new(WaveContent.load_all())
    to_result(g)
    to_prepare(g)
    check(g.press(card_pt(g, "astra"), 1) == "rejected" and g.notice == "先选一个位置" and g.draft == team("bruno", "penny", "nick"),
        "full team and no slot: asks for a slot")
    # Unavailable hero (not owned, no loan) via roster state.
    g.roster.owned.erase("astra")
    g.press(slot_pt(g, "left"), 1)
    check(g.press(card_pt(g, "astra"), 1) == "rejected" and g.notice == "阿斯特拉 未拥有，也不在试用中", "unowned, unloaned hero refused")
    # Empty aid slot is fine (left is still selected after the refusal).
    check(g.press(card_pt(g, "penny"), 1) == "hero:penny" and g.draft == team("bruno", null, "nick"), "left aid emptied")
    check(g.press(center(g.ui.layout.prepare_start), 1) == "start" and g.sim.heroes.size() == 2, "two-hero team fights")

func test_prepare_model():
    var f = BattleFlow.new(WaveContent.load_all())
    to_result(f)
    to_prepare(f)
    var m: Dictionary = f.prepare_model()
    check(m.slots.map(func(s): return s.hero) == ["bruno", "penny", "nick"], "slots lead, left, right")
    # KES-C-101: a slot and a card show the hero's skills in slot order (no lead skill or assist).
    check(m.slots[0].skill == "旋风斩" and m.slots[1].skill == "治疗术" and m.slots[2].skill == "火球", "slot shows the skills the hero fights with")
    check(not m.slots[1].loan and not m.slots[0].loan, "everyone owned (no trial tag)")
    check(m.cards.map(func(c): return c.hero) == ["bruno", "penny", "nick", "astra"], "four selectable heroes")
    check(m.cards[3].slot == -1 and m.cards[3].tier == "UR" and m.cards[3].faction == "风暴", "Astra card: UR storm, not in team")
    check(m.cards[0].desc == "战士 Lv1 · 旋风斩" and m.cards[1].desc == "祭祀 Lv1 · 治疗术", "cards: class, level and skills")
    check(m.factions == ["金翼：破甲 +1 秒"], "wing pair line: %s" % [m.factions])
    f.press(slot_pt(f, "right"), 1)
    m = f.prepare_model()
    check(m.slots[2].selected, "a slot picked")
    f.press(card_pt(f, "astra"), 1)
    m = f.prepare_model()
    check(m.slots[2].triggers and m.slots[2].skill == "火球", "Astra in the right slot with her 火球")
    check(m.factions == ["金翼：破甲 +1 秒"], "Nick out, Astra in: still wing pair only")
    f.press(slot_pt(f, "left"), 1)
    f.press(card_pt(f, "nick"), 1)
    m = f.prepare_model()
    check(m.factions == ["风暴：当前无受益技能"], "Nick + Astra as aids: storm pair without a jump skill: %s" % [m.factions])

func test_avatars_for_team():
    var f = BattleFlow.new(WaveContent.load_all())
    var a: Array = f.avatars()
    check(a.map(func(x): return x.hero) == ["penny", "bruno", "nick"] and not a[0].loan and not a[1].loan, "default avatars, nobody on loan")
    f.roster.set_team(team("astra", null, "bruno"))
    f.new_run()
    a = f.avatars()
    check(a.map(func(x): return x.hero) == ["", "astra", "bruno"] and a[0].empty and a[1].role == "", "empty left aid avatar, no lead role")
    check(a[1].pips_max == 0 and a[2].progress == 1.0 and a[2].ready, "rings: the first slot's cooldown, ready at the start")

# ---- view ----

func test_view_prepare_and_skills():
    var view = load("res://scenes/battle.tscn").instantiate()
    view.save_dir = ""   # K06a: in-memory profile, never the player's save
    view.manual = true
    root.add_child(view)
    var f = view.flow
    Slots.open_all(f)   # KES-C-47: all three slots, as before slot unlocks
    to_result(f)
    view.press(f.result_buttons().home.get_center(), 1)
    view.press(center(f.ui.layout.home_team), 1)
    var n: int = view.draw_count
    await process_frame
    check(view.draw_count > n and f.overlay == "prepare", "prepare screen drawn")
    view.press(slot_pt(f, "right"), 1)
    view.press(card_pt(f, "penny"), 1)      # rejected: duplicate
    n = view.draw_count
    await process_frame
    check(view.draw_count > n and f.notice != "", "prepare screen with a rejection drawn")
    for t in [team("penny", "astra", "bruno"), team("nick", "penny", "astra"), team("astra", null, "bruno")]:
        f.roster.set_team(t)
        # KES-C-131: the map fixed (the seed otherwise follows settings.cfg, i.e. whatever ran before in
        # the same user folder; on map 13 of 1-1 the first 15 s are all melee, before and after C-131).
        f.next_seed = 1
        f.new_run()
        view.fx.clear()
        var seen := {}
        for i in range(900):
            Finger.active(f.sim)    # KES-C-30: enemies stay put, the finger takes the squad to them
            view.tick(1.0 / 60.0)
            for it in view.fx.items:
                seen[it.kind] = true
            if f.sim.outcome != "":
                break
        n = view.draw_count
        await process_frame
        check(view.draw_count > n, "battle with %s lead drawn" % t.lead)
        check(seen.has("blast") or seen.has("ray"), "%s first: skill and attack effects shown (%s)" % [t.lead, seen.keys()])
    view.free()

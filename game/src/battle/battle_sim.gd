extends "res://src/battle/squad_sim.gd"
# K03 stage battle on top of the K02 squad simulation. Logic only, no Node or scene access.
#
# Adds stage waves, enemy AI with telegraphs, shared team HP, guard shields and armor
# break, powder barrels, the wave 2 choice, outcome and rewards (KES-C-66: no time limit;
# a run ends on the goal, the whole team down or a quit).
# K04: any formation of the four prototype heroes (options.team). KES-C-101 (design KES-C-94
# v2.1): the lead skills and assists are gone; every hero is one of three classes and casts its
# own three skill slots by priority under mana plan A (src/battle/hero_skills.gd: options.heroes
# {id: level, stars, tree points, slots}), its normal attack is its class row (attack or spell
# power, crits, projectiles for the casters) and its class stats (armor, level, rarity, tree
# passives) also take the enemy hits. Faction pairs apply their bonus once (wing break time).
# K05a archers (aim line, charged volley, back attacks); K05b the 1-3 ogre boss (rivet
# trial weak point, stun, aftershock) and stage stars (clear, HP, time).
# K06b: what each hero wears is turned into a modifier snapshot once, when the battle is created
# (Progression.battle_mods; KES-C-60: mods.heroes, one entry per fielded hero, read through
# hmod()): normal and skill damage, attack interval, skill cooldowns, max HP, speed, the
# milestone heal, skill range; only the first slot's boots and badges move the rally point. Loot
# rolls on its own random stream (seeded per run and per drop key), so it never changes the
# fight: each wave clear may drop one normal template, a victory adds win_random_gear more;
# result().drops lists them in order. KES-C-99 (gear.json enabled on): the new gear's bonus snapshot
# (options.kit {hero: [items]} -> mods.kit {hero: Gear.hero_bonus}, read through gear_of(): its
# stats join the hero's KES-C-93 stats, tag bonuses and set / legend rules are HeroSkills') and no
# loot in battle (the chest comes with the settlement, Gear.book_chest). KES-C-101: the team level and the KES-C-34 / KES-C-77
# talent trees (and their capstones and mechanics) are gone; each hero's skill tree is in its
# own stats, skill rows and rules.
# All numbers come from game/data (battle.json, classes.json, abilities.json, buffs.json,
# talent_trees.json, progression.json, follow.json, team.json, roster.json factions).
#
# KES-C-30 field mode (stage "field" + "goal"): enemies never move. They hold their
# spawn spot, telegraph only when a hero is in reach (melee hits who stands next to them,
# archers and the boss throw red-warned strikes from where they stand, runners thrust along
# their line without moving) and are replaced as they die: initial at the start, then one
# every respawn_sec while fewer than cap are alive, on grid spots away from the rally
# circle (clear_radius), so standing still runs dry and the squad has to go hunting. The
# stage's goal wins it: goal.kills kills, or the goal.boss unit killed. "waves" become kill
# milestones (field.milestones): each one reached pays wave gold, rolls wave loot, heals
# with a purple+ plate and the second one offers the wave choice. Without "field" the
# K03 timed waves below still run (mechanics tests build their own enemies that way).
#
# KES-C-31 boss kit (field.boss.kit -> battle.json boss_kits): the field boss casts a
# rotation of red-warned skills while a hero is within kit.reach: slam (circle on the
# nearest hero's foot), summon (a circle under every hero, minions climb out where they
# land), barrage (the whole field except a few safe circles) and sweep (a fan of lines from
# the boss toward the nearest hero); "trial" in the rotation is the K05b rivet trial, the
# weak point that breaks into a stun. Every skill locks its area when the warning starts and
# checks hero feet when it lands, so walking out (or into a safe circle) dodges it. Phases
# by HP ratio (kit.phases[i].below) swap the rotation, the rest between skills and skill
# overrides; crossing one cancels the boss's open warning (not a trial), the boss roars (the
# kit's on_phase row, its wind-up; KES-C-97) and the view shows a banner. The boss's death plays kit.death_sec of death show
# (the other enemies scatter, nothing spawns or hurts) before the victory; time and the
# time star count up to the killing blow.
#
# KES-C-51 boss walk (kit.move + field.boss.path): the kit boss starts on path[0] and, after
# every move.every casts (trial included), walks to the next path point in order (never
# toward a hero). It only sets off with no warning or trial open: move.tell seconds of
# "boss_move" hint (the view draws the route and the spot), then move.speed u/s to the spot
# ("boss_arrive"); it casts nothing on the way, so skill warnings are never cut or moved.
# A roar or frost pauses the walk. Field spawn spots within move.clear of the route are left
# out so the boss never walks through the rank and file.
#
# KES-C-67 cover (kit.cover): the field boss's whole-field warnings (barrage, the rivet trial's
# time-out) can be hidden from behind rocks. count rocks rise at random spots (their own random
# stream, seeded per run like the loot) ring[0]..ring[1] from the boss on the squad's side of
# it, inside area, never on a hero, the rally point, the boss's route, an enemy, a barrel or a
# rivet: hint_sec of "cover_warn" hint, then "cover_up". A whole-field warning locks the boss's
# spot and the rocks standing when it starts; a hero whose foot is in a rock or behind it (past
# the rock's centre on the line from the boss, at most shadow, in a strip widening by widen)
# is spared. When a whole-field attack lands the rocks crumble ("cover_break") and a new set
# is placed respawn_sec later; with on_arrive a new set also replaces the old one each time the
# walking boss reaches its next spot (KES-C-51), so the rocks stay around it. The boss holds a
# barrage until a set is standing. A phase may override cover settings (phases[i].cover, e.g.
# fewer rocks). Rocks do not block walking or any other hit.
#
# KES-C-39 per-stage tuning: field.scale {hp, hit} multiplies the HP and the hits of the
# stage's field enemies (boss summons included, the boss itself not: its HP is field.boss.hp
# and its skills come from its kit); stage "pay" {kill, wave, win} overrides the
# progression.json kill_gold, wave_gold and win_gold for that stage (KES-C-101: XP is
# progression.json hero_levels); field.boss.hit multiplies the boss's skill and trial hits.
#
# KES-C-45 field pace (_setup_pace, battle.json field_rules.pace): on field stages the enemies'
# rest and their warning times are stretched (KES-C-101: no longer the heroes', whose intervals
# and cooldowns are the class rows' own).
#
# KES-C-47 slot unlocks: a team may field one, two or three heroes.
#
# KES-C-90 enemy normal attacks (battle.json units[u].basic, field_rules.basic): on field stages
# a rank-and-file enemy with a basic entry also hits the nearest living hero within basic.range,
# with no red warning and no dodge, every basic.cd seconds (x the enemy_cd pace), apart from its
# warned skill. "physical" (melee) winds up for windup seconds ("mob_basic") and lands if that
# hero is still within range + field_rules.basic.slack; "magic" (ranged, casters) winds up, then
# looses a bolt ("mob_bolt", sim.bolts) that flies speed u/s to the hero it was aimed at and
# lands on arrival unless that hero is down by then. A mob winding up starts no skill and a mob
# with a warning, charge or trial open starts no normal attack; freezing cancels the wind-up.
# The hit goes through the same hurt path as a skill (shield, talents, thorns), its team_damage
# carries "basic": the kind. Hits scale by field.scale.basic (else field.scale.hit), the interval
# by field.scale.basic_cd. Bosses have no basic entry. Off the field (timed-wave fixtures) and
# with options.basic false: none.
#
# KES-C-59 one HP bar per hero (docs/design/heroes-growth-gear.html sections 3, 4, 7): each
# fielded hero has its own max HP (battle.json hero_hp, talents' hp_pct and, KES-C-60, its own
# plate on top), its own shield and its own HP. An enemy attack hurts every
# living hero whose foot is in the warned area once (attack_id per hero), so two heroes in one
# circle both lose HP. A hero at 0 HP is down: it lies where it fell, does not move, attack or
# cast (a downed lead stops the lead skill and so what the assists hear of it, a downed aid
# stops its assist), enemies no longer aim at it and warnings no longer hurt it. The battle
# is lost only when every fielded hero is down. Revive (battle.json revive): the rally point
# within radius of a downed hero for sec seconds in a row brings it back with ratio of its
# max HP, at most per_hero times a run. team_hp, max_hp and shield are the sums over the
# heroes (for the HUD, tests and tools; setting them spreads the value over the heroes).
#
# KES-C-32 in-run upgrades (src/battle/upgrades.gd, data/upgrades.json) on field stages:
# kills give run XP, every level-up pauses the battle with three upgrades to pick from
# (levelup_pending(), pick()); the milestone wave choice is gone there. options.upgrades
# false turns them off (mechanics tests that pin the KES-C-30 field numbers).
# KES-C-129: the chapter's dungeon stages (main_line()) have them only with upgrades.json
# main_line true (off by default; the cards, their code and data stay). There the kills give the
# fielded heroes their own XP instead (src/battle/hero_xp.gd, "hero_level" events, no pause).
#
# KES-C-97 skill and buff system (src/battle/combat.gd; data/abilities.json, buffs.json,
# combat.json): every enemy attack is a row of the skill table. A unit lists its warned skills
# in priority order (slots: the first whose cast_if holds and whose range reaches the nearest
# hero is cast when the attack cycle is ready; nothing fits: its normal attack, basic) and a
# boss kit maps its rotation names to rows (kit.skills), its phase roar (on_phase) and its
# passives (the 越战越急 timer stacking the boss_haste buff, whose cd_mult shortens the rest).
# Warned skills: shape circle (on the nearest hero, or one under every hero for all_enemies),
# line (the runner's thrust; with count, the boss's fan of lines), field (whole field,
# blocked_by_cover: rocks shelter) and same (an aftershock on its parent's spot, ratio of its
# hit). The rivet trial is the row with effect "trial": its buffs (ogre_trial_guard while it
# runs, ogre_down when both rivets break) carry the damage taken factors and the stun. Hits
# work out as Combat.outgoing() when the warning starts (base x level x the stage scale; mobs
# and bosses have no attack or spell power and never crit) and Combat.incoming() on the hero
# it lands on (resist and damage taken, rounded, at least 1); the heroes' own talents (taken
# multipliers, ward, last stand) and shields stay as they were and apply after that.
#
# KES-C-103 集合 (battle.json huddle, KES-C-94 design 9.5): huddle() sends every living hero at
# speed_mult x its speed to its place in a small triangle (spacing) at the rally point. Once all
# stand there (or after gather_max_sec) they hold for hold_sec, then go back to their slots. The
# rally point keeps moving with the stick meanwhile and the heroes keep its pace; they attack
# what is in reach but never chase. The cooldown (cooldown_sec) runs from the press; with fewer
# than min_alive heroes standing it cannot be used. It never raises a downed hero (revive is
# unchanged). Events: huddle_start, huddle_hold, huddle_end.
#
# Step order (docs/02 "伤害和反馈"): input -> spawn -> rally, enemy and hero movement
# -> barrel proximity -> timed attacks resolve in one batch -> assists dispatched once
# -> cleanup deaths and loot -> outcome. Last kill and team death on the same tick is a
# win; so is the tick where the clock runs out with the field already clear.
const Combat = preload("res://src/battle/combat.gd")
const Content = preload("res://src/battle/battle_content.gd")
const TeamRules = preload("res://src/meta/team_rules.gd")
const Progression = preload("res://src/meta/progression.gd")
const Gear = preload("res://src/meta/gear.gd")
const Upgrades = preload("res://src/battle/upgrades.gd")
const HeroSkills = preload("res://src/battle/hero_skills.gd")    # KES-C-101
const Heroes = preload("res://src/meta/heroes.gd")
const MobKits = preload("res://src/battle/mob_kits.gd")   # KES-C-131 shaman, bomber, spider, skeleton
const HeroXp = preload("res://src/battle/hero_xp.gd")     # KES-C-129
const Elites = preload("res://src/battle/elites.gd")    # KES-C-130

var data: Dictionary = {}
var bcfg: Dictionary = {}
const PACE_ENEMY := ["enemy_cd", "enemy_tell", "boss_rest", "boss_tell"]
var pace := {}              # KES-C-45 field pace factors (_setup_pace), empty off the field
var stage: Dictionary = {}
var opts: Dictionary = {}

# KES-C-59: per hero h.hp, h.max_hp, h.shield (all its temporary shield), h.timed ({amount,
# end_tick}, the expiring part, absorbed first), h.down, h.downs, h.revives, h.revive_hold.
var max_hp: int:
    get: return _sum("max_hp")
    set(v): _scale_max(v)
var team_hp: int:
    get: return _sum("hp")
    set(v): _spread_hp(v)
var shield: int:
    get: return _sum("shield")
    set(v): _spread_shield(v)
var revive := {}             # battle.json revive (empty or on false: a downed hero stays down)
var downs := 0               # heroes fallen this run (a revived hero that falls again counts again)
var met := {}                # KES-C-71: units that appeared on the field this run {unit: 1} (bestiary)
var waves: Array = []        # {index, at_tick, units, spawned, alive, cleared, has_guard}
var pending: Array = []      # enemies behind a spawn safety warning
var effects: Array = []      # delayed blasts: {tick, kind, center, radius, damage, source, root, tag, breaks}
var barrels: Array = []
var lead: Dictionary = {}    # the first slot's hero (upgrade effects start from it; KES-C-101: no lead skill)
var hero_bolts: Array = []   # KES-C-101 hero projectiles in flight (HeroSkills)
var hero_fx: Array = []      # ... storm spins, ring ticks, meteors, fire ground
var _pending_hero_hits: Array = []   # ... follow-up hits made while hits land (splash, chains, bounces)
var team := {}               # {lead, aids} fielded in this battle
var faction := {}            # TeamRules.factions(): counts, active pair bonuses, banner
var break_ticks := 0         # armor break length incl. the wing pair bonus
var gear := {}                # KES-C-60 what each fielded hero wears, {hero: {id: q}}
var mods := {}               # K06b Progression.battle_mods snapshot, fixed for the battle
var loot := {}               # drop key ("wave:<i>", "win:<k>") -> gear ID; each key rolls once
var attack_mult := 1.0
var choice_pending := false
var choice := ""
var paused := false
var outcome := ""            # "", "victory" or "defeat"
var end_reason := ""
var ledger := {}             # grant key -> gold; each key is granted once
var xp := 0
var first_clear_reward := ""
var clear_since := -1
var team_hits := {}          # enemy attack_id -> true once it has hurt the team
var thorn_hits: Array = []    # hits back at attackers (KES-C-101 反震, 盾墙·反击), applied with this tick's hits
var _next_id := 0
var _next_root := 0
var field := {}              # KES-C-30 stage "field" (empty: K03 timed waves)
var goal_cfg := {}           # stage "goal": {kills} or {boss}
var field_next := 0          # tick of the next respawn
var field_spawned := 0       # field enemies made so far (picks the next unit in order)
var field_cursor := 0        # next grid spot to try
var field_slots: Array = []  # Vector2 spawn spots
var boss_id := -1
var boss_dead := false
var kit := {}                # KES-C-31 boss kit of the field boss (empty: plain unit rules)
var boss_death := {}         # death show {p, unit, start_tick, end_tick} once the kit boss falls
var boss_path: Array = []    # KES-C-51 Vector2 points the kit boss walks between (empty: it stands)
var covers: Array = []       # KES-C-67 rocks: {id, p, radius, state ("hint" / "up"), start_tick, up_tick}
var cover_next := -1         # tick to place the next set of rocks (-1: none due)
var _cover_rng := RandomNumberGenerator.new()
var _cover_id := 0
var goal_tick := -1          # tick the stage goal was met (the fight time; the show runs after)
var basic_on := false        # KES-C-90 enemy normal attacks in this battle
var basic_rules := {}        # ... battle.json field_rules.basic
var bolts: Array = []        # ... magic bolts in flight: {attack_id, basic, mob, hero, from, start_tick, end_tick, damage}
var up := {}                 # KES-C-32 run upgrades state (Upgrades.reset)
var hx := {}                 # KES-C-129 hero XP from kills (HeroXp.reset)
var huddle_cfg := {}         # KES-C-103 battle.json huddle (empty or on false: no 集合)
var huddle_state := ""       # "" | "gather" | "hold"
var huddle_start := -1       # tick of the last press
var huddle_hold_end := -1    # tick the hold ends (while holding)
var huddle_cd_end := 0       # tick the cooldown ends
var huddle_count := 0        # presses that took effect this run
var huddle_offsets: Array = []   # Vector2 huddle place per slot index (lead, left, right)
var _abs := {}               # KES-C-97 resolved ability rows of this battle ("id@level")
var piles: Array = []        # KES-C-131 skeletons lying as bone piles: {mob, id, unit, p, start_tick, rise_tick, radius}
var kit_counts := {}         # KES-C-131 what the new enemies did this run (tests, report): wards, blasts, roots, piles...
var _cfg_base := {}          # follow config before upgrades changed radius or speed
var elite_drops: Array = []  # KES-C-130 drops of the elites killed: {key, kind, unit, odds, up} (the settlement rolls them)
var elite_fire: Array = []   # ... burning patches of the fire trails {p, radius, start_tick, end_tick, owner}
var elite_log := {}          # ... affix triggers, elites and their kill times (Elites.reset)

# content: Content.load_all() dictionary (or empty for the default). stage_id picks the stage.
# options: gear ({hero: {id: quality}}, KES-C-60; an Array of IDs is worn by the lead at the
# qualities in gear_q), talents ({id: rank}), first_clear (bool),
# level (int), stars ({hero ID: n}, KES-C-61; missing = 1 star), seed (int, loot stream), team ({lead, aids}; default follow.json
# "team"). The team must pass TeamRules.validate.
func _init(content: Dictionary = {}, stage_id := "pine_01", options := {}):
    data = content if not content.is_empty() else Content.load_all()
    bcfg = data.battle
    stage = Content.find_stage(bcfg, stage_id)
    opts = options
    team = TeamRules.from_slots(TeamRules.slots(opts.get("team", data.follow.team)))
    assert(TeamRules.validate(team, null, data).ok, "invalid team %s" % team)
    mods = Progression.battle_mods(opts.get("gear", {}), team, data, opts.get("gear_q", {}))
    mods["kit"] = kit_mods(data, opts.get("kit", {}), team)       # KES-C-99
    var fcfg: Dictionary = battle_follow(data.follow)
    var radius_add := float(hmod(team.lead, "radius_add", 0.0))
    var anchor_add := float(hmod(team.lead, "anchor_add", 0.0))
    if radius_add != 0.0 or anchor_add != 0.0:
        fcfg = fcfg.duplicate(true) if is_same(fcfg, data.follow) else fcfg   # never change the shared content
        fcfg.radius = float(fcfg.radius) + radius_add
        fcfg.anchor_speed = float(fcfg.anchor_speed) * (1.0 + anchor_add)
    super(fcfg)

# KES-C-89: follow.json with its "battle_map" (the battle screen's map size, projection and
# margins) merged over a copy; the squad lab uses follow.json as it is.
static func battle_follow(follow: Dictionary) -> Dictionary:
    if not follow.has("battle_map"):
        return follow
    var c := follow.duplicate(true)
    for k in follow.battle_map:
        if k != "note":
            c[k] = follow.battle_map[k]
    return c

# KES-C-99: {hero: Gear.hero_bonus} of the fielded heroes' new gear (options.kit {hero: [items]}).
static func kit_mods(content: Dictionary, kit, t: Dictionary) -> Dictionary:
    var out := {}
    if not (kit is Dictionary):
        return out
    for h in [t.get("lead")] + Array(t.get("aids", [])):
        if h is String and kit.get(h) is Array and not kit[h].is_empty():
            out[h] = Gear.hero_bonus(content, kit[h])
    return out

# KES-C-99: the new gear bonus of hero ({} when it wears none).
func gear_of(hero) -> Dictionary:
    return mods.get("kit", {}).get(str(hero), {})

# KES-C-138: the fielded heroes' team stat key of their new gear (寻宝 find, 拾取金币 gold_find), summed
# and capped (Gear.team_stat); 0 when nobody wears any.
func team_gear(key: String) -> float:
    return Gear.team_stat(data, mods.get("kit", {}).values(), key)

# KES-C-141: a legend rule that works for the whole team (寻宝者之戒 seeker, 神龛行者 shrine_walker) when a
# fielded hero wears it (Gear.team_rule), {} otherwise.
func team_rule(key: String) -> Dictionary:
    return Gear.team_rule(mods.get("kit", {}).values(), key)

# KES-C-60: one of hero's own gear modifiers (Progression.hero_mods), fallback when it has none.
func hmod(hero, key: String, fallback = 0.0):
    return mods.get("heroes", {}).get(str(hero), {}).get(key, fallback)

# Hero speed with the hero's own boots.
func hero_stats(id: String, slot_index: int) -> Dictionary:
    var s := super.hero_stats(id, slot_index)
    if not mods.is_empty():
        s.speed = float(s.speed) * (1.0 + float(hmod(id, "speed_add", 0.0)))
    return s

func lineup_ids() -> Array:
    return TeamRules.slots(team) if not team.is_empty() else super.lineup_ids()

func reset():
    _abs = {}
    var up_on: bool = not bcfg.is_empty() and stage.has("field") and bool(opts.get("upgrades", true)) \
        and data.has("upgrades") and (not main_line() or bool(data.upgrades.get("main_line", true)))
    if _cfg_base.is_empty():
        _cfg_base = cfg
    # Upgrades change the circle radius and speeds of this battle only: work on a copy.
    cfg = _cfg_base.duplicate(true) if up_on else _cfg_base
    super.reset()
    if bcfg.is_empty():
        return
    remaining = 0
    gear = mods.gear
    loot = {}
    revive = bcfg.get("revive", {})
    downs = 0
    hero_bolts = []
    hero_fx = []
    _pending_hero_hits = []
    for h in heroes:
        # KES-C-101: the hero's class, level, stars and tree (HeroSkills.setup) make its stats,
        # its max HP (with the hero's own plate) and its caster, which is also the target side
        # of enemy hits (armor, damage taken buffs).
        HeroSkills.setup(self, h)
        var top := HeroSkills.max_hp(self, str(h.stats.id))
        h.merge({"max_hp": top, "base_max": top, "hp": top, "shield": 0, "timed": [],
            "down": false, "downs": 0, "revives": 0, "revive_hold": 0, "regen_acc": 0.0}, true)
    waves.clear()
    field = stage.get("field", {})
    goal_cfg = stage.get("goal", {})
    field_next = 1
    field_spawned = 0
    field_cursor = 0
    boss_id = -1
    boss_dead = false
    met = {}
    boss_death = {}
    goal_tick = -1
    var bk := str(field.get("boss", {}).get("kit", ""))
    kit = bcfg.get("boss_kits", {}).get(bk, {}) if bk != "" else {}
    assert(bk == "" or not kit.is_empty(), "unknown boss kit " + bk)
    field_slots = Content.field_slots(bcfg) if not field.is_empty() else []
    boss_path = []
    if kit.has("move"):
        for q in field.boss.get("path", []):
            boss_path.append(pair(q))
        if boss_path.size() >= 2:
            field_slots = field_slots.filter(func(q): return path_dist(q) >= float(kit.move.clear))
        else:
            boss_path = []
    covers = []
    cover_next = -1
    _cover_id = 0
    _cover_rng.seed = hash("%d/%s/cover" % [int(opts.get("seed", 0)), str(stage.get("id", ""))])
    _setup_pace()
    basic_rules = bcfg.get("field_rules", {}).get("basic", {})
    basic_on = not field.is_empty() and bool(opts.get("basic", true)) and bool(basic_rules.get("on", false))
    bolts = []
    for i in range(field.get("milestones", []).size()):
        # Field mode: wave i is the i-th kill milestone (no timed spawn of its own).
        waves.append({"index": i, "at_tick": 0, "units": {}, "pattern": "field", "src": {}, "spawned": false,
            "alive": 0, "cleared": false, "kills": int(field.milestones[i]), "has_guard": false})
    for i in range(stage.get("waves", []).size()):
        var w: Dictionary = stage.waves[i]
        var all_units := Content.wave_units(w)
        waves.append({"index": i, "at_tick": roundi(float(w.at) * hz), "units": all_units,
            "pattern": w.pattern, "src": w, "spawned": false, "alive": 0, "cleared": false,
            "has_guard": int(all_units.get("guard", 0)) > 0})
    pending.clear()
    piles = []
    kit_counts = {"wards": 0, "blasts": 0, "blast_mob_hits": 0, "roots": 0, "piles": 0, "rises": 0, "shatters": 0}
    effects.clear()
    barrels.clear()
    for i in range(stage.barrels.size()):
        barrels.append({"id": i, "p": pair(stage.barrels[i]), "lit": false, "blast_tick": -1, "done": false})
    lead = heroes[0]
    faction = TeamRules.factions(team, data)
    var wing: Dictionary = faction.active.get("wing", {})
    break_ticks = ticks(float(bcfg.guard_time) + float(wing.get("break_sec", 0.0)))
    attack_mult = 1.0
    choice_pending = false
    choice = ""
    paused = false
    outcome = ""
    end_reason = ""
    ledger = {}
    xp = 0
    first_clear_reward = ""
    clear_since = -1
    team_hits = {}
    thorn_hits = []
    _next_id = 0
    _next_root = 0
    _huddle_reset()
    Upgrades.reset(self, up_on)
    HeroXp.reset(self)
    Elites.reset(self)

# KES-C-129: a stage of the main line (the chapter's dungeons, DungeonSim); the 0.5.0 field and
# the timed waves are not.
func main_line() -> bool:
    return false

# KES-C-129: the enemies a run kills to clear the stage (hero XP from kills is earned in step).
func kill_total() -> int:
    return int(goal_cfg.get("kills", 1))

# KES-C-101: max HP of each of the heroes ids at its level, stars and tree (grow.heroes {id:
# Heroes.loadout_of}; a hero missing there is a new one at grow.level and grow.stars[id]) with
# its own plate (m.heroes, KES-C-60) on top. Also used by the hero screens.
static func hero_max_hp(content: Dictionary, ids: Array, m: Dictionary, grow: Dictionary = {}) -> Dictionary:
    var out := {}
    for id in ids:
        var lo = grow.get("heroes", {}).get(str(id), null)
        if not (lo is Dictionary) or lo.is_empty():
            lo = Heroes.fresh_entry(content, str(id), int(grow.get("stars", {}).get(str(id), 1)))
            lo.level = int(grow.get("level", 1))
        var own := float(m.get("heroes", {}).get(str(id), {}).get("hp_pct", 0.0))
        var st := Heroes.stats(content, str(id), lo)
        Gear.apply_stats(st, m.get("kit", {}).get(str(id), {}))     # KES-C-99
        out[id] = Heroes.max_hp(st, own)
    return out

func living() -> Array:
    return heroes.filter(func(h): return not h.down)

func _sum(key: String) -> int:
    var n := 0
    for h in heroes:
        n += int(h.get(key, 0))
    return n

# Aggregate setters (tests and tools): max HP and HP spread over the heroes in proportion
# to their max HP. Any HP above 0 leaves every hero up with at least 1; 0 lays them all
# down (no events). A shield goes to every living hero in full.
func _scale_max(v: int):
    var old := max_hp
    for h in heroes:
        h.max_hp = maxi(1, roundi(float(v) * h.max_hp / maxf(1.0, old)))
        h.base_max = h.max_hp
        h.hp = mini(h.hp, h.max_hp)

func _spread_hp(v: int):
    if v > max_hp:
        _scale_max(v)
    var top := max_hp
    for h in heroes:
        h.hp = clampi(roundi(float(v) * h.max_hp / maxf(1.0, top)), 1, h.max_hp) if v > 0 else 0
        h.down = v <= 0

func _spread_shield(v: int):
    for h in heroes:
        h.shield = v if not h.down else 0
        h.timed = []

# KES-C-45 field pace: battle.json field_rules.pace, with the stage's field.pace on top:
# enemy_cd / boss_rest stretch the enemies' rest between attacks, enemy_tell / boss_tell their
# warning time (the hit lands when the warning fills). KES-C-101: the heroes' attack intervals
# and skill cooldowns are the class rows' own (design KES-C-94), no longer stretched. Off the
# field (timed waves, mechanics fixtures) and with options.pace false every factor is 1.
func _setup_pace():
    pace = {}
    if field.is_empty() or not bool(opts.get("pace", true)):
        return
    var p: Dictionary = bcfg.get("field_rules", {}).get("pace", {}).duplicate(true)
    p.merge(field.get("pace", {}), true)
    for k in PACE_ENEMY:
        pace[k] = float(p.get(k, 1.0))

func pace_of(k: String) -> float:
    return float(pace.get(k, 1.0))

func unit(m: Dictionary) -> Dictionary:
    return bcfg.units[m.unit]

func time_sec() -> float:
    return float(tick_count) / hz

func gold() -> int:
    var g := 0
    for k in ledger:
        g += int(ledger[k])
    return g

# Temporary shield on one hero; duration 0 never expires (only damage uses it up).
func add_shield(h: Dictionary, amount: int, duration_ticks := 0):
    if h.down or amount <= 0:
        return
    h.shield += amount
    if duration_ticks > 0:
        h.timed.append({"amount": amount, "end_tick": tick_count + duration_ticks})
        h.timed.sort_custom(func(a, b): return a.end_tick < b.end_tick)

# The same shield on every living hero ("全队护盾" is one each).
func shield_all(amount: int, duration_ticks := 0):
    for h in living():
        add_shield(h, amount, duration_ticks)

# Damage soaked by the shield comes out of the soonest-expiring part first.
func _consume_timed(h: Dictionary, absorbed: int):
    for t in h.timed:
        var take := mini(absorbed, int(t.amount))
        t.amount -= take
        absorbed -= take
    h.timed = h.timed.filter(func(t): return t.amount > 0)

func _expire_shields():
    for h in heroes:
        for t in h.timed.duplicate():
            if t.end_tick > tick_count:
                continue
            h.timed.erase(t)
            h.shield = maxi(0, h.shield - int(t.amount))
            emit("shield_end", {"hero": h.stats.id, "amount": int(t.amount), "shield": h.shield})

# Heal one living hero (never above its max); returns the HP gained.
func heal(h: Dictionary, amount: int) -> int:
    if h.down or amount <= 0:
        return 0
    var before: int = h.hp
    h.hp = mini(h.max_hp, h.hp + amount)
    return h.hp - before

# "全队回复": every living hero heals ratio of its own max HP. Returns the HP gained in all.
func heal_all_ratio(ratio: float) -> int:
    var n := 0
    for h in living():
        n += heal(h, roundi(h.max_hp * ratio))
    return n


# Living heroes by HP ratio, lowest first (ties: slot order).
func weakest() -> Array:
    var out := living()
    out.sort_custom(func(a, b):
        var ra: float = float(a.hp) / maxf(1.0, a.max_hp)
        var rb: float = float(b.hp) / maxf(1.0, b.max_hp)
        return ra < rb or (ra == rb and a.index < b.index))
    return out

# ---- KES-C-59: down and revive ----

func can_revive(h: Dictionary) -> bool:
    return h.down and bool(revive.get("on", false)) and int(h.revives) < int(revive.get("per_hero", 0))

func revive_ticks() -> int:
    return ticks(float(revive.get("sec", 2.0)))

# Where the rally point has to stand for a downed hero: its foot, pulled into the area the
# rally point can reach (center_margin), so a hero lying by the edge can still be revived.
func revive_spot(h: Dictionary) -> Vector2:
    return Ground.clamp_goal(cfg, h.p)

# The rally point within revive.radius of a downed hero's revive spot, tick after tick, raises
# it after sec. Leaving the radius starts the count over.
func _revive_tick():
    for h in heroes:
        if not can_revive(h):
            continue
        if center.distance_to(revive_spot(h)) <= float(revive.radius) + 0.001:
            h.revive_hold += 1
            if h.revive_hold == 1:
                emit("revive_start", {"hero": h.stats.id, "pos": h.p, "end_tick": tick_count + revive_ticks() - 1})
            if h.revive_hold >= revive_ticks():
                h.revives += 1
                raise_hero(h, float(revive.ratio), "rally")
        elif h.revive_hold > 0:
            h.revive_hold = 0
            emit("revive_cancel", {"hero": h.stats.id})

# Brings a downed hero back with ratio of its max HP (rally revive, or an upgrade: cause).
func raise_hero(h: Dictionary, ratio: float, cause: String):
    if not h.down:
        return
    h.down = false
    h.hp = clampi(roundi(h.max_hp * ratio), 1, h.max_hp)
    h.revive_hold = 0
    h.cd = 0
    h.returning = false
    emit("hero_revive", {"hero": h.stats.id, "hp": h.hp, "pos": h.p, "cause": cause})

func _fall(h: Dictionary, m: Dictionary, tell: Dictionary):
    h.down = true
    h.hp = 0
    h.shield = 0
    h.timed = []
    h.downs += 1
    downs += 1
    h.revive_hold = 0
    h.returning = false
    if h.windup > 0:
        emit("attack_cancel", {"hero": h.stats.id, "target": h.windup_target})
    h.windup = 0
    h.windup_target = NO_TARGET
    _drop_target(h, "down")
    var e := {"hero": h.stats.id, "pos": h.p, "unit": m.unit, "attack_id": tell.attack_id,
        "skill": str(tell.get("skill", "")), "revivable": can_revive(h)}
    if tell.has("basic"):
        e["basic"] = str(tell.basic)
    emit("hero_down", e)
    HeroSkills.on_fall(self, h)      # KES-C-101 复苏

# ---- KES-C-103 集合 ----

func _huddle_reset():
    huddle_cfg = bcfg.get("huddle", {})
    huddle_state = ""
    huddle_start = -1
    huddle_hold_end = -1
    huddle_cd_end = 0
    huddle_count = 0
    huddle_offsets = huddle_places(cfg.slots, float(huddle_cfg.get("spacing", 24.0)))

# Each slot's offset scaled down so the closest two places are spacing apart: the formation's
# own triangle, small (follow.json slots: lead 12 above, aids 14 to the sides and 7 below).
static func huddle_places(slots: Array, spacing: float) -> Array:
    var offs: Array = slots.map(func(sl): return Vector2(float(sl.offset[0]), float(sl.offset[1])))
    var near := INF
    for i in range(offs.size()):
        for j in range(i + 1, offs.size()):
            near = minf(near, offs[i].distance_to(offs[j]))
    var k := spacing / near if near > 0.001 and near < INF else 0.0
    return offs.map(func(o): return o * k)

func huddle_on() -> bool:
    return bool(huddle_cfg.get("on", false))

func huddling() -> bool:
    return huddle_state != ""

func huddle_speed_mult() -> float:
    return float(huddle_cfg.get("speed_mult", 1.0))

# While huddling: the hero's place in the small triangle at the rally point.
func slot_of(h: Dictionary) -> Vector2:
    if huddle_state != "" and int(h.slot) < huddle_offsets.size():
        return center + huddle_offsets[int(h.slot)]
    return super.slot_of(h)

func separation_radius() -> float:
    var sep := super.separation_radius()
    if huddle_state != "":
        return minf(sep, float(huddle_cfg.get("separation", sep)))
    return sep

func huddle_cd_ticks() -> int:
    return ticks(float(huddle_cfg.get("cooldown_sec", 8.0)))

# Ticks of cooldown left (0: ready as far as the cooldown goes).
func huddle_cd_left() -> int:
    return maxi(0, huddle_cd_end - tick_count)

# Why a press would do nothing now, "" when it would work: "off" (no 集合 in this battle),
# "over" (the run has ended), "active", "cooldown", "alone" (fewer than min_alive standing).
func huddle_block() -> String:
    if not huddle_on():
        return "off"
    if outcome != "":
        return "over"
    if living().size() < int(huddle_cfg.get("min_alive", 2)):
        return "alone"
    if huddle_state != "":
        return "active"
    if huddle_cd_left() > 0:
        return "cooldown"
    return ""

# The 集合 press: true when it took effect (the gather starts on the next step).
func huddle() -> bool:
    if huddle_block() != "" or paused:
        return false
    huddle_state = "gather"
    huddle_start = tick_count
    huddle_hold_end = -1
    huddle_cd_end = tick_count + huddle_cd_ticks()
    huddle_count += 1
    emit("huddle_start", {"pos": center, "cd_end": huddle_cd_end})
    return true

# Every living hero on its (edge-clamped) huddle place.
func huddle_arrived() -> bool:
    var tol := float(huddle_cfg.get("arrive_px", cfg.slot_settle))
    for h in heroes:
        if not h.down and h.p.distance_to(_clamp_hero(slot_of(h))) > tol + 0.001:
            return false
    return true

func _huddle_tick():
    if huddle_state == "gather":
        var late := tick_count - huddle_start >= ticks(float(huddle_cfg.get("gather_max_sec", 1.5)))
        if huddle_arrived() or late:
            huddle_state = "hold"
            huddle_hold_end = tick_count + ticks(float(huddle_cfg.get("hold_sec", 1.0)))
            emit("huddle_hold", {"pos": center, "late": late, "end_tick": huddle_hold_end})
    elif huddle_state == "hold" and tick_count >= huddle_hold_end:
        huddle_state = ""
        huddle_hold_end = -1
        emit("huddle_end", {"pos": center})

# ---- commands ----

func pause():
    paused = true
    release()

func resume():
    paused = false

# Wave 2 choice: "rush" (normal attack interval x0.85) or "regroup" (heal 25% + 25 shield).
func choose(option: String) -> bool:
    if not choice_pending or not bcfg.wave_choice.options.has(option):
        return false
    var o: Dictionary = bcfg.wave_choice.options[option]
    choice = option
    choice_pending = false
    if option == "rush":
        attack_mult = float(o.attack_interval)
    elif option == "regroup":
        heal_all_ratio(float(o.heal_ratio))
        shield_all(int(o.shield), ticks(o.shield_sec) if float(o.shield_sec) > 0 else 0)
    emit("choice", {"option": option, "hp": team_hp, "shield": shield})
    return true

# "下一波": field clear for rally_after_sec and the next wave more than next_wave_min_gap
# away. Later waves keep their relative gaps.
func can_call_next_wave() -> bool:
    if not field.is_empty():
        return false
    if outcome != "" or choice_pending or not mobs.is_empty() or not pending.is_empty():
        return false
    var w = _next_wave()
    if w == null or clear_since < 0 or tick_count - clear_since < ticks(bcfg.rally_after_sec):
        return false
    return w.at_tick - tick_count > ticks(bcfg.next_wave_min_gap)

func call_next_wave() -> bool:
    if not can_call_next_wave():
        return false
    var w = _next_wave()
    var shift: int = w.at_tick - (tick_count + 1)
    for x in waves:
        if not x.spawned:
            x.at_tick -= shift
    emit("next_wave", {"wave": w.index, "shift": shift})
    return true

# Voluntary exit counts as a defeat (confirmation is the UI's job), except during a boss
# death show, where the fight is already won.
func quit_battle():
    if outcome == "" and boss_dying():
        _finish("victory", "clear")    # KES-C-31: the boss is already down; skipping its show keeps the win
    elif outcome == "":
        _finish("defeat", "quit")

func _next_wave():
    for w in waves:
        if not w.spawned:
            return w
    return null

# ---- time ----

# KES-C-32: a level-up offer is open; the battle waits for pick().
func levelup_pending() -> bool:
    return not up.get("offer", []).is_empty()

func pick(id: String) -> bool:
    return Upgrades.pick(self, id)

func step():
    if outcome != "" or paused or choice_pending or levelup_pending():
        return
    tick_count += 1
    _spawn()
    var anchor: float = cfg.anchor_speed
    _steer(anchor)   # KES-C-64: a full stick moves at the same (boosted) speed
    center = center.move_toward(goal, anchor * dt)
    _move_mobs()
    HeroSkills.tick_buffs(self)      # KES-C-136: the heroes' buffs run out (KES-C-131: the web's root)
    Elites.tick(self)       # KES-C-130: fire trails, the heroes' elite chills
    for h in heroes:
        if not h.down and h.dash == null:
            # KES-C-101: blessing's move_pct; a charging warrior moves with its dash (HeroSkills).
            # KES-C-130: an elite's frost chill slows it.
            h.stats.speed = float(h.base_speed) * (1.0 + Upgrades.speed_add(self) + Combat.stat(data, h.combat, "move_pct")) * Elites.hero_move(h)
            if MobKits.rooted(h):
                h.stats.speed = 0.0     # KES-C-131: webbed, it stays where it is (and still fights)
            _think_and_move(h)
    apply_separation()
    _huddle_tick()
    _revive_tick()
    _barrel_proximity()
    _attacks()
    _cleanup()
    _outcome()

# ---- spawning ----

func _spawn():
    if not field.is_empty():
        _spawn_field()
        _cover_tick()
    for p in pending.duplicate():
        if tick_count >= p.activate_tick:
            pending.erase(p)
            mobs.append(p.enemy)
            emit("activate", {"target": p.enemy.id, "unit": p.enemy.unit})
    for w in waves:
        if w.spawned or tick_count < w.at_tick or w.pattern == "field":
            continue
        w.spawned = true
        emit("wave_start", {"wave": w.index})
        for entry in Content.layout(bcfg, w.src):
            var m := _make_enemy(entry[0], entry[1], w.index)
            w.alive += 1
            if _near_hero(m.p, bcfg.spawn_safe_dist):
                pending.append({"enemy": m, "activate_tick": tick_count + ticks(bcfg.spawn_safe_sec)})
                emit("spawn_warn", {"target": m.id, "unit": m.unit, "pos": m.p, "radius": float(bcfg.spawn_safe_dist),
                    "end_tick": tick_count + ticks(bcfg.spawn_safe_sec)})
            else:
                mobs.append(m)
            emit("spawn", {"target": m.id, "unit": m.unit, "wave": w.index, "pos": m.p})

# ---- KES-C-30 field spawning: static enemies kept at a density ----

func _spawn_field():
    if tick_count == 1:
        if not waves.is_empty():
            waves[0].spawned = true
            emit("wave_start", {"wave": 0})
        var b: Dictionary = field.get("boss", {})
        if not b.is_empty():
            var m := _make_enemy(str(b.unit), pair(b.pos), -1)
            m.hp = float(b.get("hp", bcfg.units[str(b.unit)].hp))   # field boss toughness of this stage
            m.max_hp = m.hp
            m.hit_mult = float(b.get("hit", 1.0))   # KES-C-39: the boss's own scale (field.scale is for the rank and file)
            m.combat = {"stats": Combat.stats(data, "boss", bcfg.units[str(b.unit)].get("stats", {})), "buffs": [], "side": "boss"}
            boss_id = m.id
            if not kit.is_empty():
                m.merge({"phase": 0, "rot": 0, "roar": 0, "casts": {}, "phase_tick": -1,
                    "move": null, "leg": 0, "since_move": 0, "haste": 0}, true)
            mobs.append(m)
            emit("spawn", {"target": m.id, "unit": m.unit, "wave": -1, "pos": m.p, "boss": true})
            if cover_on():
                _cover_place()      # KES-C-67: before the rank and file, which keep off the rocks
        for k in range(int(field.initial)):
            if not _field_one():
                break
        field_next = tick_count + ticks(float(field.respawn_sec))
        return
    if tick_count < field_next or boss_dead:
        return
    if _field_alive() < int(field.cap) and _field_one():
        field_next = tick_count + ticks(float(field.respawn_sec))

func _field_alive() -> int:
    var n := pending.size()
    for m in mobs:
        if m.id != boss_id:
            n += 1
    return n

# One enemy on the next free grid spot (scan from the cursor): no enemy within slot_gap,
# no hero within spawn_safe_dist, the rally point at least clear_radius away. Nothing free
# this tick: try again next tick.
func _field_one() -> bool:
    var rules: Dictionary = bcfg.field_rules
    var n := field_slots.size()
    for k in range(n):
        var i: int = (field_cursor + k) % n
        var p: Vector2 = field_slots[i]
        if p.distance_to(center) < float(rules.clear_radius) or _near_hero(p, float(bcfg.spawn_safe_dist)):
            continue
        if covers.any(func(c): return p.distance_to(c.p) < float(c.radius) + float(kit.cover.clear)):
            continue    # KES-C-67: not on a rock
        var taken := false
        for m in mobs:
            if m.p.distance_to(p) < float(rules.slot_gap):
                taken = true
                break
        if taken:
            continue
        field_cursor = (i + int(rules.stride)) % n
        var order: Array = field.order
        var uid: String = str(order[field_spawned % order.size()])
        field_spawned += 1
        var m := _make_enemy(uid, p, -1)
        mobs.append(m)
        emit("spawn", {"target": m.id, "unit": m.unit, "wave": -1, "pos": m.p})
        return true
    return false

func _make_enemy(uid: String, p: Vector2, wave: int) -> Dictionary:
    var u: Dictionary = bcfg.units[uid]
    var side := str(u.get("side", "mob"))
    var slots := slots_of(u)
    var m := {"id": _next_id, "unit": uid, "p": p, "hp": float(u.hp), "max_hp": float(u.hp), "wave": wave, "cd": 0,
        "tell": null, "charge": null, "facing": Vector2.DOWN, "face_lock": 0, "broken": 0,
        "shield": bool(u.get("shield", false)), "shots": 0, "trial": null, "stun": 0, "frozen": 0, "hit_mult": 1.0,
        "swing": null, "bcd": 0, "basic_mult": 1.0, "basic_cd": 1.0,
        # KES-C-97: combat stats and buffs (Combat), the warned skill of the attack cycle, passive timers.
        "combat": {"stats": Combat.stats(data, side, u.get("stats", {})), "buffs": [], "side": side},
        "ab": slots[-1] if not slots.is_empty() else {}, "timers": {}}
    if wave < 0 and not field.is_empty():
        # KES-C-39: the stage's field scale (the field boss resets its HP from field.boss.hp).
        var sc: Dictionary = field.get("scale", {})
        m.hp = float(u.hp) * float(sc.get("hp", 1.0))
        m.max_hp = m.hp
        m.hit_mult = float(sc.get("hit", 1.0))
        m.basic_mult = float(sc.get("basic", sc.get("hit", 1.0)))     # KES-C-90 normal attack hit and interval
        m.basic_cd = float(sc.get("basic_cd", 1.0))
    _next_id += 1
    return m

# ---- KES-C-97 a unit's abilities (the skill table rows it refers to) ----

# The row of ref ("id" or {id, level}) at its level, over on top (a boss phase); rows without
# overrides are worked out once per battle.
func ab(ref, over := {}) -> Dictionary:
    var id := Combat.ref_id(ref)
    var lv := Combat.ref_level(ref)
    if not over.is_empty():
        return Combat.ability(data, id, lv, over)
    var k := "%s@%d" % [id, lv]
    if not _abs.has(k):
        _abs[k] = Combat.ability(data, id, lv)
    return _abs[k]

# A unit's warned skills in priority order.
func slots_of(u: Dictionary) -> Array:
    return u.get("slots", []).map(func(r): return ab(r))

# Its normal attack row ({} without one).
func basic_of(u: Dictionary) -> Dictionary:
    return ab(u.basic) if u.has("basic") else {}

# How close an enemy needs the nearest hero to attack: the shortest range of its slots.
func reach_of(u: Dictionary) -> float:
    var r := INF
    for a in slots_of(u):
        r = minf(r, float(a.get("range", INF)))
    return r

# The first slot (the rivet trial first when the unit has one) for the unit's n-th warned cast
# with the nearest hero d away: cast_if (nth) holds and its range (none: the unit's reach) reaches.
func pick_slot(u: Dictionary, n: int, d: float) -> Dictionary:
    var cands := slots_of(u)
    if u.has("trial"):
        cands.push_front(ab(u.trial))
    var reach := reach_of(u)
    for a in cands:
        if Combat.nth_ok(a, n) and d <= float(a.get("range", reach)) + 0.001:
            return a
    return {}

# Steps 1-3 of an enemy hit: the row's base x its level x the stage scale (mobs and bosses have no
# attack or spell power and never crit). parent: the triggering hit's value (aftershock rows).
func _raw(m: Dictionary, a: Dictionary, scale: float, parent := 0.0) -> float:
    return float(Combat.outgoing(data, a, m.combat, {"scale": scale, "parent": parent})[0].value)

# Warning / swing fields for a hit of row a: its school, the raw value and the rounded preview.
func _hit_fields(m: Dictionary, a: Dictionary, scale: float, parent := 0.0) -> Dictionary:
    var raw := _raw(m, a, scale, parent)
    return {"ability": str(a.id), "school": str(a.get("school", "physical")), "raw": raw, "damage": Combat.preview(data, raw)}

# KES-C-90 label of a normal attack for the view and sound: "physical" or "magic" (any spell school).
static func basic_label(a: Dictionary) -> String:
    return "physical" if str(a.get("school", "physical")) == "physical" else "magic"

# Runner charge speed (the view follows the charge with it).
func charge_speed(m: Dictionary) -> float:
    return float(m.get("ab", {}).get("displace", {}).get("speed", 0.0))

# The passive timers of a kit boss (kit.passives, rows with event "timer"): from start_sec of
# battle time on, every every_sec puts the row's buffs on it once more.
func _passives(m: Dictionary):
    if m.id != boss_id or kit.is_empty():
        return
    for r in kit.get("passives", []):
        var a := ab(r)
        if str(a.get("event", "")) != "timer":
            continue
        var due := 0
        var clock := _passive_clock(m)
        if clock >= ticks(float(a.start_sec)):
            due = 1 + (clock - ticks(float(a.start_sec))) / ticks(float(a.every_sec))
        while int(m.timers.get(a.id, 0)) < due:
            m.timers[a.id] = int(m.timers.get(a.id, 0)) + 1
            for x in a.get("applies", []):
                Combat.apply_buff(data, m.combat, str(x.buff), {"hz": hz, "level": int(a.level), "source": m.id})

# KES-C-116: the boss fight is on (the view's boss track): a boss on the field. The dungeon's
# boss stands asleep in its arena from the start, so there it is from when it woke.
func boss_fight() -> bool:
    return boss_id >= 0

# KES-C-116 hook: the battle time (ticks) the boss's passive timers count; the dungeon's chapter
# kits count from when the boss woke (kit.timer_from "wake").
func _passive_clock(_m: Dictionary) -> int:
    return tick_count

# A mob's buffs count down (a frozen one's wait, as its stun did before KES-C-97); damage over
# time due this tick hurts it. m.stun mirrors the ticks left of its stun for the view and tests.
func _tick_mob_buffs(m: Dictionary):
    if m.combat.buffs.is_empty():
        return
    var r := Combat.tick_buffs(data, m.combat, hz)
    for d in r.dots:
        var x := Combat.incoming(data, float(d.value), str(d.school), m.combat)
        m.hp -= x.loss
        emit("damage", {"root_id": -1, "source_id": str(d.get("source", "")), "target": m.id, "target_id": m.id,
            "tag": "dot:" + str(d.buff), "amount": x.loss, "impact": m.p, "coef": 1.0, "broke": false, "hp": m.hp, "back": false,
            "school": str(d.school)})
        HeroSkills.dot_tick(self, d, int(x.loss))      # KES-C-101 自然之力
    m.stun = maxi(0, Combat.effect_left(m.combat, "stun"))

# Damage taken factor of a mob's buffs (1 without any).
func _taken(m: Dictionary) -> float:
    return 1.0 if m.combat.buffs.is_empty() else Combat.taken_factor(data, m.combat)

# KES-C-39: the stage's pay override (stage.pay[key]) or the progression.json value.
func pay(key: String, global_key: String) -> int:
    return int(stage.get("pay", {}).get(key, data.progression[global_key]))

func _near_hero(p: Vector2, r: float) -> bool:
    for h in heroes:
        if h.p.distance_to(p) < r:
            return true
    return false

# Nearest living hero (enemies never aim at a downed one; all down: the lead, for facing only).
func _nearest_hero(p: Vector2) -> Dictionary:
    var best: Dictionary = heroes[0]
    var bd := INF
    for h in living():
        var d: float = h.p.distance_squared_to(p)
        if d < bd:
            best = h
            bd = d
    return best

# The hero a rank-and-file enemy goes for: a living hero that taunted it (KES-C-101 盾墙 3 级),
# else the nearest one.
func _mob_target(m: Dictionary) -> Dictionary:
    var t := Combat.buff(m.combat, "taunt")
    if not t.is_empty():
        var h := HeroSkills.hero(self, str(t.source))
        if not h.is_empty() and not h.down:
            return h
    return _nearest_hero(m.p)

# ---- enemy AI: chase nearest hero, telegraph when in reach, stand during the tell ----

func _move_mobs():
    for m in mobs:
        _passives(m)        # KES-C-97: timers run on battle time, frozen or not
        if m.broken > 0:
            m.broken -= 1
            if m.broken == 0:
                emit("sunder_end", {"target": m.id})
        var u := unit(m)
        if m.frozen > 0:
            # KES-C-32 frost: no turning, no attacks; the cooldown waits too.
            m.frozen -= 1
            if m.frozen == 0:
                emit("thaw", {"target": m.id})
            continue
        if m.cd > 0:
            m.cd -= 1
        if m.bcd > 0:
            m.bcd -= 1
        var stunned: bool = m.stun > 0
        _tick_mob_buffs(m)
        if stunned:
            # K05b boss stun (KES-C-97: the ogre_down buff): no movement, no attacks; the attack
            # cycle restarts afterwards.
            if m.stun == 0:
                m.cd = _rest_ticks(m, false)    # KES-C-66: haste never brings the weak point sooner
                emit("stun_end", {"target": m.id, "unit": m.unit})
            continue
        if m.id == boss_id and not kit.is_empty():
            _boss_think(m)
            continue
        if m.tell != null or m.charge != null or m.trial != null or m.swing != null:
            continue
        var h := _mob_target(m)
        if not _mob_engaged(m, h):
            continue        # KES-C-107 hook: the dungeon's idle and returning enemies
        if m.has("elite") and Elites.think(self, m, h):
            continue        # KES-C-130: its frost circle went up this tick
        if m.shield:
            m.face_lock -= 1
            if m.face_lock <= 0 and h.p != m.p:
                m.facing = (h.p - m.p).normalized()
                m.face_lock = ticks(bcfg.guard_face_lock)
        elif u.has("face_lock"):
            # K05a archers: turn to the nearest hero, then hold that facing for face_lock.
            m.face_lock -= 1
            if m.face_lock <= 0 and h.p != m.p:
                m.facing = (h.p - m.p).normalized()
                m.face_lock = ticks(u.face_lock)
        var reach := reach_of(u)
        var d := _mob_walk(m, u, h, reach)
        # KES-C-97 priority: the first warned skill that fits, else the normal attack.
        var a := pick_slot(u, m.shots + 1, d) if d <= reach + 0.001 and m.cd == 0 else {}
        var b := basic_of(u)
        if not a.is_empty():
            if str(a.get("effect", "")) == "trial":
                _start_trial(m, a)
            elif MobKits.cast(self, m, a, h):
                pass        # KES-C-131: the shaman's ward
            else:
                _start_tell(m, a, h)
        elif basic_on and not b.is_empty() and m.bcd == 0 and not h.down and d <= float(b.range) + 0.001:
            _start_basic(m, b, h)

# KES-C-107 hooks. Whether an enemy acts on its target this tick (the dungeon: alerted, not
# going home) and its walk toward it, returning the distance it attacks from: off the field
# (timed waves) straight at the hero up to its reach; field enemies stand.
func _mob_engaged(_m: Dictionary, _h: Dictionary) -> bool:
    return true

func _mob_walk(m: Dictionary, u: Dictionary, h: Dictionary, reach: float) -> float:
    var d: float = m.p.distance_to(h.p)
    if d > reach and field.is_empty():
        m.p = _clamp_edge(m.p.move_toward(h.p, minf(float(u.speed) * dt, d - reach)))
        d = m.p.distance_to(h.p)
    return d

# ---- KES-C-90 enemy normal attacks ----

# Wind-up toward hero h; the attack cycle (cd) runs from here. b: the unit's basic row (KES-C-97).
func _start_basic(m: Dictionary, b: Dictionary, h: Dictionary):
    if m.has("elite"):
        Elites.on_attack(self, m)
    m.bcd = ticks(float(b.cooldown) * float(m.basic_cd) * pace_of("enemy_cd"))
    m.swing = {"attack_id": "%d:%d:basic" % [m.id, tick_count], "basic": basic_label(b), "hero": h,
        "start_tick": tick_count, "end_tick": tick_count + ticks(float(b.windup))}
    m.swing.merge(_hit_fields(m, b, float(m.basic_mult)))
    emit("mob_basic", {"target": m.id, "unit": m.unit, "kind": basic_label(b), "hero": h.stats.id, "attack_id": m.swing.attack_id,
        "from": m.p, "to": h.p, "end_tick": m.swing.end_tick})

# Freeze (or anything else that stops the enemy) drops the wind-up; the cooldown keeps running.
func cancel_basic(m: Dictionary):
    if m.get("swing") == null:
        return
    emit("mob_basic_cancel", {"target": m.id, "attack_id": m.swing.attack_id})
    m.swing = null

# The wind-up ends: a physical blow lands on its hero if still close enough, a magic bolt sets off.
func _release_basic(m: Dictionary, b: Dictionary):
    var sw: Dictionary = m.swing
    m.swing = null
    var h: Dictionary = sw.hero
    if str(b.get("delivery", "")) == "projectile":
        var dist: float = m.p.distance_to(h.p)
        var bolt := {"attack_id": sw.attack_id, "basic": sw.basic, "mob": m, "hero": h, "from": m.p, "start_tick": tick_count,
            "end_tick": tick_count + maxi(1, ceili(dist / float(b.speed) * hz)), "damage": sw.damage, "raw": sw.raw,
            "school": sw.school, "ability": sw.ability}
        bolts.append(bolt)
        emit("mob_bolt", {"target": m.id, "unit": m.unit, "hero": h.stats.id, "attack_id": sw.attack_id, "from": m.p,
            "to": h.p, "end_tick": bolt.end_tick})
        return
    if h.down or m.p.distance_to(h.p) > float(b.range) + float(basic_rules.get("slack", 0.0)) + 0.001:
        emit("mob_basic_miss", {"target": m.id, "attack_id": sw.attack_id, "hero": h.stats.id})
        return
    _strike(m, sw, [h])

# Bolts that arrive this tick hit the hero they were aimed at (none if it is down by then).
func _advance_bolts():
    for bolt in bolts.duplicate():
        if tick_count < int(bolt.end_tick):
            continue
        bolts.erase(bolt)
        var h: Dictionary = bolt.hero
        if h.down:
            emit("mob_basic_miss", {"target": bolt.mob.id, "attack_id": bolt.attack_id, "hero": h.stats.id})
            continue
        _strike(bolt.mob, bolt, [h])

# Where a bolt is now: from its start toward the hero (it follows the hero), for the view.
func bolt_pos(bolt: Dictionary) -> Vector2:
    var k := clampf(float(tick_count - int(bolt.start_tick)) / maxf(1.0, float(bolt.end_tick) - float(bolt.start_tick)), 0.0, 1.0)
    return (bolt.from as Vector2).lerp(bolt.hero.p, k)

# A warned skill (row a) toward hero h: circle on its foot or the line toward it, locked now.
func _start_tell(m: Dictionary, a: Dictionary, h: Dictionary):
    var u := unit(m)
    if m.has("elite"):
        Elites.on_attack(self, m)
    m.ab = a
    m.shots += 1
    var tell := {"attack_id": "%d:%d" % [m.id, tick_count], "shape": str(a.shape), "end_tick": tick_count + ticks(float(a.windup) * pace_of("enemy_tell")),
        "start_tick": tick_count}
    tell.merge(_hit_fields(m, a, float(m.hit_mult)))
    if a.shape == "line":
        var dir: Vector2 = (h.p - m.p).normalized() if h.p != m.p else m.facing
        tell.merge({"from": m.p, "dir": dir, "to": m.p + dir * float(a.length), "half_width": float(a.width) * 0.5})
    else:
        tell.merge({"center": MobKits.circle_at(m, a, h), "radius": float(a.radius)})   # KES-C-131: the bomber's on itself
    if a.has("tell_flag"):
        tell[str(a.tell_flag)] = true     # the archer's volley: drawn as a charged shot
    if u.get("aim", false):
        # K05a archer: aim line from the bow to the locked spot; the archer faces its shot
        # and keeps that facing for the whole tell plus face_lock after it. KES-C-97: the opening
        # shot and every third after it is the volley row (cast_if nth): longer tell, wider circle,
        # heavier hit.
        tell["from"] = m.p
        if h.p != m.p:
            m.facing = (h.p - m.p).normalized()
        m.face_lock = ticks(u.face_lock)
    _set_tell(m, tell)

func _set_tell(m: Dictionary, tell: Dictionary):
    m.tell = tell
    var e := {"target": m.id, "unit": m.unit}
    e.merge(tell)
    emit("warn", e)

# ---- K05b boss: rivet trial ----

# The rivet trial (KES-C-97: the unit's trial row, effect "trial"; cast_if nth first 2, every 3:
# its 2nd, 5th... warned cast) instead of a hammer: for duration seconds the boss stands, skips
# attacks and carries the row's applies (ogre_trial_guard: damage taken -70 %). Two rivets
# appear at fixed spots; the rally point (not the heroes) has to stay within rivet_radius of each
# for rivet_hold seconds in total, in any order. Both broken: the trial ends at once and the
# on_break buffs go on (ogre_down: stunned 3 s, damage taken +50 %, no boss control relief).
# Time out: the on_timeout row (a whole-field warning, rocks shelter), its hit to the team
# once. Either way the attack cycle restarts.
func _start_trial(m: Dictionary, a: Dictionary):
    m.shots += 1
    m.ab = a
    var rivets: Array = []
    var spots := trial_spots(a)
    for i in range(spots.size()):
        rivets.append({"id": i, "p": spots[i], "hold": 0, "broken": false})
    m.trial = {"id": "%d:%d:trial" % [m.id, tick_count], "start_tick": tick_count,
        "end_tick": tick_count + ticks(float(a.duration)), "rivets": rivets, "fail": null,
        "radius": float(a.rivet_radius), "hold": ticks(float(a.rivet_hold)), "ability": str(a.id)}
    _apply_all(m, a.get("applies", []), a)
    emit("trial_start", {"target": m.id, "unit": m.unit, "end_tick": m.trial.end_tick,
        "rivets": rivets.map(func(r): return r.p), "radius": float(a.rivet_radius)})

# KES-C-116 hook: where the trial row's rivets stand (the row's battle-map spots; the dungeon puts
# them on its arena's rivet tiles).
func trial_spots(a: Dictionary) -> Array:
    return a.get("rivets", []).map(func(q): return pair(q))

# Buffs a row puts on the enemy itself ("to": "self"; heroes take none yet).
func _apply_all(m: Dictionary, list: Array, a: Dictionary):
    for x in list:
        if str(x.get("to", "target")) == "self":
            Combat.apply_buff(data, m.combat, str(x.buff), {"hz": hz, "level": int(a.get("level", 1)), "source": m.id})

# The trial is over (broken or timed out): its own buffs come off.
func _end_trial(m: Dictionary, a: Dictionary):
    m.trial = null
    for x in a.get("applies", []):
        if str(x.get("to", "target")) == "self":
            Combat.remove_buff(m.combat, str(x.buff))

func _advance_trial(m: Dictionary):
    var tr: Dictionary = m.trial
    var t := ab(str(tr.ability))
    if tr.fail != null:
        if tick_count >= tr.fail.end_tick:
            # The whole field: every living hero (KES-C-67: but those behind cover).
            _resolve(m, tr.fail, living().filter(func(h): return in_danger(tr.fail, h.p)))
            _cover_crumble(tr.fail)
            m.tell = null
            _end_trial(m, t)
            m.cd = _rest_ticks(m, false)
            emit("trial_end", {"target": m.id, "unit": m.unit, "result": "timeout"})
        return
    var left := 0
    for r in tr.rivets:
        if not r.broken and center.distance_to(r.p) <= tr.radius + 0.001:
            r.hold += 1
            if r.hold >= tr.hold:
                r.broken = true
                emit("rivet_break", {"target": m.id, "rivet": r.id, "pos": r.p})
        if not r.broken:
            left += 1
    if left == 0:
        _end_trial(m, t)
        _apply_all(m, t.get("on_break", []), t)
        m.stun = maxi(0, Combat.effect_left(m.combat, "stun"))
        emit("trial_end", {"target": m.id, "unit": m.unit, "result": "broken"})
        emit("stun", {"target": m.id, "unit": m.unit, "end_tick": tick_count + m.stun})
    elif tick_count >= tr.end_tick:
        var f := ab(str(t.on_timeout))
        tr.fail = {"attack_id": tr.id + ":fail", "shape": str(f.shape), "start_tick": tick_count,
            "end_tick": tick_count + ticks(float(f.windup)), "trial": true}
        tr.fail.merge(_hit_fields(m, f, float(m.hit_mult)))
        if bool(f.get("blocked_by_cover", false)):
            tr.fail.merge(_cover_lock(m))
        _set_tell(m, tr.fail)

# ---- KES-C-31 boss kit: skill rotation, phases, death show ----

# Rest after an attack resolves: the boss kit's phase rest, else the unit's cooldown.
# hasted false (after a rivet trial or its stun): the kit boss rests without haste.
func _rest_ticks(m: Dictionary, hasted := true) -> int:
    if m.id == boss_id and not kit.is_empty():
        return ticks(float(_phase(m).rest) * pace_of("boss_rest") * (haste_mult() if hasted else 1.0))
    return _unit_cd(m)

# KES-C-66 boss haste, KES-C-97 as a buff: the kit's passive timer (boss_haste_timer: from 30 s
# of battle time, every 10 s) puts one more stack of boss_haste (越战越急, run-long, at most 7
# stacks, cd_mult -0.08 a stack, never below 0.5; level 2 on the 1-5 kit: 0.45) on the boss, and
# its cd_mult multiplies the rest after each attack skill. Warning times stay as they are, so
# each skill reads the same; only the gaps close. The rest after a rivet trial (broken or
# failed) is not hasted, so the weak point does not come round sooner because of it. No boss
# or no timer: level 0, factor 1.
func haste_level() -> int:
    var b = find_mob(boss_id)
    return Combat.stacks(b.combat, "boss_haste") if b != null and not kit.is_empty() else 0

func haste_mult() -> float:
    var b = find_mob(boss_id)
    if b == null or kit.is_empty() or Combat.buff(b.combat, "boss_haste").is_empty():
        return 1.0
    return Combat.stat(data, b.combat, "cd_mult")

# KES-C-45: an enemy's attack cooldown (KES-C-97: the cooldown of the warned skill it cast last)
# with the field pace.
func _unit_cd(m: Dictionary) -> int:
    return ticks(float(m.ab.get("cooldown", 0.0)) * pace_of("enemy_cd") * float(m.get("cd_mult", 1.0)))     # KES-C-130 frenzy

func _phase(m: Dictionary) -> Dictionary:
    return kit.phases[int(m.phase)]

# KES-C-97: the kit move's row (kit.skills[sid]) with the current phase's overrides on top.
func _kit_skill(m: Dictionary, sid: String) -> Dictionary:
    return ab(kit.skills[sid], _phase(m).get("skills", {}).get(sid, {}))

func _boss_think(m: Dictionary):
    var lv := haste_level()
    if lv > int(m.haste):
        m.haste = lv
        emit("boss_haste", {"target": m.id, "unit": m.unit, "pos": m.p, "level": lv, "mult": haste_mult()})
    if m.roar > 0:
        m.roar -= 1
        return
    if m.move != null:
        _boss_walk(m)
        return
    if m.tell != null or m.trial != null:
        return
    if not boss_path.is_empty() and int(m.since_move) >= int(kit.move.every):
        _boss_set_off(m)
        return
    var h := _nearest_hero(m.p)
    if h.p != m.p:
        m.facing = (h.p - m.p).normalized()
    if m.cd > 0 or m.p.distance_to(h.p) > float(kit.reach) + 0.001:
        return
    var rot: Array = _phase(m).rotation
    var sid := str(rot[int(m.rot) % rot.size()])
    var sk := _kit_skill(m, sid) if sid != "trial" else ab(unit(m).trial)
    if bool(sk.get("cast_if", {}).get("cover_ready", false)) and cover_on() and not covers_ready():
        # KES-C-67: a barrage waits for a standing set of rocks (placed now if none is due).
        if cover_next < 0 and covers.is_empty():
            _cover_place()
        return
    m.rot += 1
    m.since_move += 1
    if sid == "trial":
        _start_trial(m, sk)
        return
    _boss_cast(m, sid, sk, h)

# The kit boss opens the warning of kit move sid (row sk) toward hero h (KES-C-112: split out of
# _boss_think so the dungeon experiment can cast a move of its choice; unchanged).
func _boss_cast(m: Dictionary, sid: String, sk: Dictionary, h: Dictionary):
    var n := int(m.casts.get(sid, 0))
    m.casts[sid] = n + 1
    var tell := {"attack_id": "%d:%d:%s" % [m.id, tick_count, sid], "skill": sid, "start_tick": tick_count,
        "end_tick": tick_count + ticks(float(sk.windup) * pace_of("boss_tell")), "phase": int(m.phase)}
    tell.merge(_hit_fields(m, sk, float(m.hit_mult)))
    # KES-C-97: the area follows the row's shape and target.
    match str(sk.shape):
        "circle":
            if str(sk.target) == "all_enemies":
                var parts: Array = []      # one circle under every living hero (summon)
                for x in living():
                    parts.append({"shape": "circle", "center": x.p, "radius": float(sk.radius)})
                tell.merge({"shape": "multi", "parts": parts})
            else:
                tell.merge({"shape": "circle", "center": h.p, "radius": float(sk.radius)})     # on the nearest hero (slam)
        "field":
            var sets: Array = sk.get("safe_sets", [])
            var safe: Array = []
            for q in (sets[n % sets.size()] if not sets.is_empty() else []):
                safe.append({"center": pair(q), "radius": float(sk.safe_radius)})
            tell.merge({"shape": "field", "safe": safe})
            if bool(sk.get("blocked_by_cover", false)):
                tell.merge(_cover_lock(m))
        "line":
            # count lines spread_deg apart, fanned around the facing (the nearest hero): the sweep.
            var dir: Vector2 = m.facing
            var count := int(sk.get("count", 1))
            var parts: Array = []
            for k in range(count):
                var a := deg_to_rad(float(sk.get("spread_deg", 0.0))) * (k - (count - 1) * 0.5)
                var d := dir.rotated(a)
                parts.append({"shape": "line", "from": m.p, "dir": d, "to": m.p + d * float(sk.length),
                    "half_width": float(sk.width) * 0.5})
            tell.merge({"shape": "multi", "parts": parts})
        _:
            assert(false, "unknown boss skill shape %s (%s)" % [sk.shape, sid])
    _set_tell(m, tell)

# KES-C-51: the next path point in order (not toward a hero), after move.tell of hint.
func _boss_set_off(m: Dictionary):
    m.since_move = 0
    m.leg = (int(m.leg) + 1) % boss_path.size()
    var to: Vector2 = boss_path[m.leg]
    m.move = {"from": m.p, "to": to, "start_tick": tick_count,
        "go_tick": tick_count + ticks(float(kit.move.tell) * pace_of("boss_tell"))}
    emit("boss_move", {"target": m.id, "unit": m.unit, "from": m.p, "to": to, "end_tick": m.move.go_tick})

func _boss_walk(m: Dictionary):
    if tick_count < int(m.move.go_tick):
        return
    var to: Vector2 = m.move.to
    m.p = m.p.move_toward(to, float(kit.move.speed) * dt)
    if m.p.distance_to(to) < 0.001:
        m.p = to
        m.move = null
        emit("boss_arrive", {"target": m.id, "unit": m.unit, "pos": to})
        if cover_on() and bool(kit.cover.get("on_arrive", false)):
            _cover_refresh()

# Distance from p to the boss route (closed loop through boss_path).
func path_dist(p: Vector2) -> float:
    var best := INF
    for i in range(boss_path.size()):
        best = minf(best, _seg_dist(p, boss_path[i], boss_path[(i + 1) % boss_path.size()]))
    return best

# ---- KES-C-67 cover against whole-field attacks ----

func cover_on() -> bool:
    return not kit.is_empty() and kit.has("cover")

# Cover settings: the kit's, with the current phase's overrides on top.
func cover_cfg() -> Dictionary:
    var c: Dictionary = kit.cover.duplicate(true)
    var m = find_mob(boss_id)
    if m != null and m.has("phase"):
        c.merge(_phase(m).get("cover", {}), true)
    return c

# A set is standing: at least one rock, none still rising.
func covers_ready() -> bool:
    return not covers.is_empty() and covers.all(func(c): return c.state == "up")

func covers_up() -> Array:
    return covers.filter(func(c): return c.state == "up")

# True when foot p is in rock c or in its shelter seen from the boss spot b: behind the rock's
# centre (along the line from b through it) by at most c.far - |b - rock|, and off that line by
# at most the rock's radius plus c.widen per unit behind the centre (a widening strip).
static func covered(b: Vector2, c: Dictionary, p: Vector2) -> bool:
    var o: Vector2 = c.center
    var r := float(c.radius)
    if p.distance_to(o) <= r + 0.001:
        return true
    var d := b.distance_to(o)
    if d < 0.001:
        return false
    var u := (o - b) / d
    var along := (p - b).dot(u)
    if along < d or along > float(c.far) + 0.001:
        return false
    return absf((p - b).cross(u)) <= r + float(c.widen) * (along - d) + 0.001

# What a whole-field warning keeps: the boss spot and the standing rocks (fixed for the warning).
func _cover_lock(m: Dictionary) -> Dictionary:
    if not cover_on() or m.id != boss_id:
        return {}
    var shadow := float(cover_cfg().shadow)
    var widen := float(cover_cfg().widen)
    return {"cover_from": m.p, "covers": covers_up().map(func(c): return {"id": c.id, "center": c.p,
        "radius": float(c.radius), "far": m.p.distance_to(c.p) + shadow, "widen": widen})}

func _cover_tick():
    if not cover_on():
        return
    for c in covers:
        if c.state == "hint" and tick_count >= int(c.up_tick):
            c.state = "up"
            emit("cover_up", {"cover": c.id, "pos": c.p, "radius": float(c.radius)})
    if cover_next >= 0 and tick_count >= cover_next and boss_death.is_empty():
        cover_next = -1
        _cover_place()

# A whole-field attack with rocks locked in has landed: every rock crumbles, the next set
# comes respawn_sec later.
func _cover_crumble(tell: Dictionary):
    if tell.get("covers", []).is_empty():
        return
    for c in covers:
        emit("cover_break", {"cover": c.id, "pos": c.p, "radius": float(c.radius), "state": c.state})
    covers.clear()
    cover_next = tick_count + ticks(float(cover_cfg().respawn_sec))

# The boss has walked to a new spot: the rocks (standing or rising) crumble and a new set is
# placed around it at once, behind its hint.
func _cover_refresh():
    for c in covers:
        emit("cover_break", {"cover": c.id, "pos": c.p, "radius": float(c.radius), "state": c.state})
    covers.clear()
    cover_next = -1
    _cover_place()

# KES-C-116 hooks: a rock's spot inside the cover area (the battle map's area rect; the dungeon:
# its arena, on floor) and the rally point able to stand at hide.
func _cover_spot_ok(p: Vector2, _r: float, area: Array) -> bool:
    return not (p.x < float(area[0]) or p.y < float(area[1]) or p.x > float(area[2]) or p.y > float(area[3]))

func _cover_hide_ok(hide: Vector2) -> bool:
    return Ground.clamp_goal(cfg, hide) == hide

# A new set of count rocks at random spots (fewer when the field is too crowded), each behind
# hint_sec of warning. Spots: ring[0]..ring[1] from the boss, within spread_deg of the line from
# the boss to the rally point (between the boss and the squad; when tries spots there are not
# enough, any side for tries more), inside area, at least gap apart,
# with the rally point able to stand hide_depth behind the rock (inside center_margin),
# clear (plus the rock's radius) of every hero foot, the rally point, enemies (the boss's
# body and route included), barrels and rivets.
func _cover_place():
    var b = find_mob(boss_id)
    if b == null:
        return
    var cc := cover_cfg()
    var r := float(cc.radius)
    var clear := float(cc.clear)
    var area: Array = cc.area
    var keep: Array = []      # [point, radius] to stay clear of
    for h in heroes:
        keep.append([h.p, clear])
    keep.append([center, clear])
    for m in mobs:
        keep.append([m.p, clear])
    for p in pending:
        keep.append([p.enemy.p, clear])
    for x in barrels:
        if not x.done:
            keep.append([x.p, clear])
    var t: Dictionary = ab(unit(b).trial) if unit(b).has("trial") else {}      # KES-C-97: the trial row's rivets
    for q in (trial_spots(t) if not t.is_empty() else []):
        keep.append([q, clear + float(t.rivet_radius)])
    var face: float = (center - b.p).angle() if center != b.p else PI * 0.5   # toward the squad
    var placed: Array = []
    for k in range(int(cc.tries) * 2):
        if placed.size() >= int(cc.count):
            break
        # The squad's side first; when that is too crowded, any side for the rest of the tries.
        var spread := float(cc.spread_deg) if k < int(cc.tries) else 180.0
        var d := _cover_rng.randf_range(float(cc.ring[0]), float(cc.ring[1]))
        var a: float = face + deg_to_rad(_cover_rng.randf_range(-spread, spread))
        var p: Vector2 = b.p + Vector2.RIGHT.rotated(a) * d
        if not _cover_spot_ok(p, r, area):
            continue
        if not boss_path.is_empty() and path_dist(p) < r + clear:
            continue
        if keep.any(func(e): return p.distance_to(e[0]) < r + float(e[1])):
            continue
        if placed.any(func(q): return p.distance_to(q) < float(cc.gap)):
            continue
        var hide: Vector2 = p + (p - b.p).normalized() * (r + float(cc.hide_depth))
        if not _cover_hide_ok(hide):
            continue        # the rally point could not stand in the shelter
        placed.append(p)
    var hint := ticks(float(cc.hint_sec))
    for p in placed:
        _cover_id += 1
        var c := {"id": _cover_id, "p": p, "radius": r, "state": "hint", "start_tick": tick_count,
            "up_tick": tick_count + hint}
        covers.append(c)
        emit("cover_warn", {"cover": c.id, "pos": p, "radius": r, "end_tick": c.up_tick})

# True when ground point p is inside the warned area.
static func in_danger(w: Dictionary, p: Vector2) -> bool:
    match str(w.shape):
        "circle":
            return p.distance_to(w.center) <= float(w.radius)
        "line":
            return _seg_dist(p, w.from, w.to) <= float(w.half_width)
        "field":
            for z in w.get("safe", []):
                if p.distance_to(z.center) <= float(z.radius):
                    return false
            for c in w.get("covers", []):
                if covered(w.cover_from, c, p):
                    return false
            return true
        "multi":
            for part in w.parts:
                if in_danger(part, p):
                    return true
    return false

func _boss_resolve(m: Dictionary):
    var tell: Dictionary = m.tell
    var victims := living().filter(func(h): return in_danger(tell, h.p))
    var hit := not victims.is_empty()
    _resolve(m, tell, victims)
    m.tell = null
    var sid := str(tell.skill)
    var parts: Array = tell.parts if tell.shape == "multi" else ([tell] if tell.shape != "field" else [])
    emit("boss_" + sid, {"target": m.id, "unit": m.unit, "attack_id": tell.attack_id, "hit": hit,
        "pos": tell.get("center", m.p), "shape": tell.shape,
        "parts": parts.map(func(x): return {"shape": x.shape, "center": x.get("center", Vector2.ZERO),
            "radius": float(x.get("radius", 0.0)), "from": x.get("from", Vector2.ZERO), "to": x.get("to", Vector2.ZERO),
            "half_width": float(x.get("half_width", 0.0))})})
    var sk: Dictionary = _kit_skill(m, sid) if kit.skills.has(sid) else {}
    if sk.has("summon"):
        # KES-C-97 summon: count of the summon unit climb out of each landed area.
        for part in tell.parts:
            for k in range(int(sk.summon.get("count", 1))):
                var c := _clamp_edge(part.center)
                var x := _make_enemy(str(sk.summon.unit), c, -1)
                x["summoned"] = true        # KES-C-129: no hero XP for it
                mobs.append(x)
                emit("spawn", {"target": x.id, "unit": x.unit, "wave": -1, "pos": x.p, "summoned": true})
    _cover_crumble(tell)
    if sid == "aftershock":
        return      # the rest already runs from the slam it follows
    m.cd = _rest_ticks(m)
    if sid == "slam" and _phase(m).get("aftershock", false):
        # 砸地·余震: the kit's aftershock row on the slam's spot, ratio of the slam's hit.
        var a := _kit_skill(m, "aftershock")
        var after := {"attack_id": tell.attack_id + ":after", "skill": "aftershock", "shape": "circle",
            "center": tell.center, "radius": tell.radius, "start_tick": tick_count,
            "end_tick": tick_count + ticks(float(a.windup) * pace_of("boss_tell")), "aftershock": true, "phase": int(m.phase)}
        after.merge(_hit_fields(m, a, 1.0, float(tell.raw)))
        _set_tell(m, after)

# HP at or under a later phase's ratio: switch to the deepest such phase at once. The open
# warning (not a rivet trial) is called off, the boss roars and then opens the new rotation.
func _boss_phase_check():
    if kit.is_empty():
        return
    var m = find_mob(boss_id)
    if m == null or m.hp <= 0:
        return
    var next := int(m.phase)
    for i in range(int(m.phase) + 1, kit.phases.size()):
        if float(m.hp) <= float(m.max_hp) * float(kit.phases[i].below) + 0.000001:
            next = i
    if next == int(m.phase):
        return
    m.phase = next
    m.rot = 0
    m.phase_tick = tick_count
    if m.tell != null and m.trial == null:
        emit("boss_cancel", {"target": m.id, "attack_id": m.tell.attack_id})
        m.tell = null
    m.roar = ticks(float(ab(kit.on_phase).windup))     # KES-C-97: the phase's roar row (怒吼), cast on entering it
    m.cd = 0
    emit("boss_phase", {"target": m.id, "unit": m.unit, "phase": next, "end_tick": tick_count + ticks(float(kit.banner_sec))})

# The kit boss falls: death show for death_sec; every other enemy scatters (no kill, no
# gold), warnings and spawns stop, so nothing can hurt the team before the victory.
func _start_boss_death(m: Dictionary):
    boss_death = {"p": m.p, "unit": m.unit, "phase": int(m.get("phase", 0)), "start_tick": tick_count,
        "end_tick": tick_count + ticks(float(kit.death_sec))}
    emit("boss_death", {"target": m.id, "unit": m.unit, "pos": m.p, "end_tick": boss_death.end_tick})

# After this tick's kills are counted: the enemies still standing leave the field.
func _scatter():
    boss_death.scattered = true
    for i in range(mobs.size() - 1, -1, -1):
        var x: Dictionary = mobs[i]
        if x.hp <= 0:
            continue
        emit("scatter", {"target": x.id, "unit": x.unit, "pos": x.p})
        mobs.remove_at(i)
        for h in heroes:
            if h.target == x.id:
                _drop_target(h, "dead")
    for p in pending:
        emit("scatter", {"target": p.enemy.id, "unit": p.enemy.unit, "pos": p.enemy.p})
    pending.clear()
    bolts.clear()      # KES-C-90: nothing in flight hurts the team after the boss falls

# Active telegraphs for the view: copies of each enemy tell (fixed landing spots).
func warnings() -> Array:
    var out: Array = []
    for m in mobs:
        if m.tell != null:
            var w: Dictionary = m.tell.duplicate()
            w.merge({"enemy": m.id, "unit": m.unit}, true)
            if w.shape == "multi":
                # KES-C-31: one attack, several areas; each part is drawn like its own warning.
                for part in w.parts:
                    var pw: Dictionary = w.duplicate()
                    pw.erase("parts")
                    pw.merge(part, true)
                    out.append(pw)
            else:
                out.append(w)
    for p in pending:
        out.append({"shape": "spawn", "center": p.enemy.p, "radius": float(bcfg.spawn_safe_dist),
            "end_tick": p.activate_tick, "enemy": p.enemy.id, "unit": p.enemy.unit})
    return out

# ---- powder barrels ----

func _barrel_proximity():
    for b in barrels:
        if not b.lit and living().any(func(h): return h.p.distance_to(b.p) < float(bcfg.barrel.trigger) + 0.001):
            _ignite(b, "hero")

func barrel_radius() -> float:
    return float(bcfg.barrel.radius)

func _ignite(b: Dictionary, cause: String):
    if b.lit:
        return
    b.lit = true
    b.blast_tick = tick_count + ticks(bcfg.barrel.fuse)
    var root := _root()
    effects.append({"tick": b.blast_tick, "kind": "barrel", "barrel": b.id, "center": b.p,
        "radius": barrel_radius(), "damage": float(bcfg.barrel.damage),
        "source": "barrel", "root": root, "tag": "barrel", "breaks": true})
    emit("barrel_lit", {"barrel": b.id, "cause": cause, "pos": b.p, "end_tick": b.blast_tick,
        "radius": barrel_radius()})

func _ignite_in_circle(c: Vector2, r: float, cause: String):
    for b in barrels:
        if not b.lit and b.p.distance_to(c) <= r + float(bcfg.barrel.hit_radius):
            _ignite(b, cause)

func _ignite_on_segment(a: Vector2, b2: Vector2, half: float, cause: String):
    for b in barrels:
        if not b.lit and _seg_dist(b.p, a, b2) <= half + float(bcfg.barrel.hit_radius):
            _ignite(b, cause)

func _root() -> int:
    _next_root += 1
    return _next_root

static func _seg_dist(p: Vector2, a: Vector2, b: Vector2) -> float:
    return p.distance_to(Geometry2D.get_closest_point_to_segment(p, a, b))

# ---- attacks ----

# Hit request: {root, source, target, tag, base, from, ignore_front, breaks, impact, lead, kind}
func _hit(root: int, source: String, m: Dictionary, tag: String, base: float, from: Vector2,
        lead_direct := false, kind := "", ignore_front := false, breaks := false) -> Dictionary:
    return {"root": root, "source": source, "target": m.id, "tag": tag, "base": base, "from": from,
        "ignore_front": ignore_front, "breaks": breaks, "impact": m.p, "lead": lead_direct, "kind": kind,
        "mult": 1.0, "blast": false}

func _attacks():
    var hits: Array = []
    _normal_attacks(hits)
    HeroSkills.think(self, hits)          # KES-C-101: each hero's slots, by priority
    HeroSkills.advance_bolts(self, hits)
    HeroSkills.tick(self, hits)
    _due_effects(hits)
    _enemy_attacks()
    _advance_bolts()
    hits.append_array(thorn_hits)
    thorn_hits = []
    Upgrades.tick(self, hits)
    var applied := _apply(hits)
    while not _pending_hero_hits.is_empty():
        var more := _pending_hero_hits
        _pending_hero_hits = []
        applied.append_array(_apply(more))
    _apply(Upgrades.follow(self, applied))
    _expire_shields()
    _boss_phase_check()

func _normal_attacks(hits: Array):
    for h in heroes:
        if h.down or h.dash != null:
            continue
        if h.windup > 0:
            h.windup -= 1
            if h.windup == 0:
                var m = find_mob(h.windup_target)
                if m == null:
                    emit("attack_miss", {"hero": h.stats.id, "target": h.windup_target})
                else:
                    HeroSkills.normal(self, h, m, hits)     # KES-C-101: the class normal attack row
                h.windup_target = NO_TARGET
            continue
        if h.returning or h.target == NO_TARGET or h.cd > 0:
            continue
        var m = find_mob(h.target)
        if m == null or h.p.distance_to(m.p) > h.stats.range:
            continue
        h.cd = normal_cd(h)
        h.windup = ticks(h.stats.windup)
        h.windup_target = m.id
        emit("attack_start", {"hero": h.stats.id, "target": m.id})

# A hero's normal attack interval in ticks: its class row's cooldown over its attack speed
# (blessing, sprint), with the wave choice, its own gear and the upgrades.
func normal_cd(h: Dictionary) -> int:
    return ticks(float(h.stats.cd) / Combat.stat(data, h.combat, "atk_speed") * attack_mult
        * float(hmod(h.stats.id, "interval_mult", 1.0)) * Upgrades.interval_mult(self))

func _due_effects(hits: Array):
    for e in effects.duplicate():
        if e.tick > tick_count:
            continue
        effects.erase(e)
        if e.kind == "barrel":
            barrels[e.barrel].done = true
        emit("blast", {"kind": e.kind, "root_id": e.root, "source_id": e.source, "pos": e.center, "radius": e.radius})
        var from_lead: bool = e.get("lead", false)
        for m in mobs:
            if m.hp > 0 and m.p.distance_to(e.center) <= e.radius:
                var h := _hit(e.root, e.source, m, e.tag, e.damage, e.center, from_lead,
                    "skill" if from_lead else e.kind, e.breaks, e.breaks)
                h.blast = true
                hits.append(h)
        _ignite_in_circle(e.center, e.radius, e.kind)

# Enemy telegraphs resolve: an attack hurts the team at most once (attack_id dedup) if any
# hero foot is still inside the locked area.
func _enemy_attacks():
    for m in mobs:
        if m.hp <= 0:
            continue
        var u := unit(m)
        if m.swing != null:
            if tick_count >= int(m.swing.end_tick):
                _release_basic(m, basic_of(u))
            continue
        if m.trial != null:
            _advance_trial(m)
            continue
        if m.id == boss_id and not kit.is_empty():
            if m.tell != null and tick_count >= m.tell.end_tick:
                _boss_resolve(m)
            continue
        if m.charge != null:
            _advance_charge(m)
            continue
        if m.tell == null or tick_count < m.tell.end_tick:
            continue
        var tell: Dictionary = m.tell
        if tell.shape == "line" and not field.is_empty():
            # Field mode: the runner thrusts along its marked line and stays put.
            _resolve(m, tell, living().filter(func(h): return _seg_dist(h.p, tell.from, tell.to) <= tell.half_width))
            m.tell = null
            m.cd = _unit_cd(m)
            continue
        if tell.shape == "line":
            m.charge = {"left": float(m.ab.length), "prev": m.p}
            _advance_charge(m)
            continue
        _resolve(m, tell, living().filter(func(h): return h.p.distance_to(tell.center) <= tell.radius))
        m.tell = null
        if tell.get("aftershock", false):
            continue    # the cooldown already runs from the hammer it follows
        m.cd = _unit_cd(m)
        MobKits.after_resolve(self, m, m.ab, tell)     # KES-C-131: the bomber blows up
        if u.has("aftershock") and m.hp <= float(m.max_hp) * float(u.aftershock.below):
            # K05b: below half HP each hammer leaves an aftershock (KES-C-97: the unit's aftershock
            # row) on the same spot, ratio of the hammer's hit.
            var a := ab(u.aftershock.ability)
            var after := {"attack_id": tell.attack_id + ":after", "shape": "circle", "center": tell.center,
                "radius": tell.radius, "start_tick": tick_count, "end_tick": tick_count + ticks(float(a.windup) * pace_of("enemy_tell")),
                "aftershock": true}
            after.merge(_hit_fields(m, a, 1.0, float(tell.raw)))
            _set_tell(m, after)

# KES-C-97: the runner row's displace {dir: charge, speed}.
func _advance_charge(m: Dictionary):
    var tell: Dictionary = m.tell
    var step_len := minf(charge_speed(m) * dt, m.charge.left)
    var prev: Vector2 = m.p
    var nxt: Vector2 = m.p + tell.dir * step_len
    var clamped := _clamp_edge(nxt)
    var stopped := clamped != nxt
    m.p = clamped
    m.charge.left -= step_len
    _strike(m, tell, living().filter(func(h): return _seg_dist(h.p, prev, m.p) <= tell.half_width))
    if stopped or m.charge.left <= 0.001:
        _resolve(m, tell, [])
        m.charge = null
        m.tell = null
        m.cd = _unit_cd(m)

# An attack lands: every hero in victims is hurt once; nobody hit (and nobody hit before by
# this attack, a charge): a miss. Resolved once per attack_id.
func _resolve(m: Dictionary, tell: Dictionary, victims: Array):
    _strike(m, tell, victims)
    if not team_hits.has(tell.attack_id):
        team_hits[tell.attack_id] = true
        emit("enemy_miss", {"target": m.id, "attack_id": tell.attack_id})

# KES-C-59: each living victim once per attack (attack_id + hero), so one circle over two
# heroes hurts both.
func _strike(m: Dictionary, tell: Dictionary, victims: Array):
    for h in victims:
        var key := "%s/%s" % [tell.attack_id, h.stats.id]
        if h.down or team_hits.has(key):
            continue
        team_hits[key] = true
        team_hits[tell.attack_id] = true
        _hurt(h, m, tell)

# KES-C-97: the hit lands on h through Combat.incoming (h's resist and damage taken, rounded, at
# least 1); the heroes' talent factors below keep their own rounding, as before.
func _land(h: Dictionary, tell: Dictionary) -> int:
    if not tell.has("raw"):
        return int(tell.damage)     # a hand-made warning (tests): its damage as it is
    return int(Combat.incoming(data, float(tell.raw), str(tell.get("school", "physical")), h.combat, {"shields": false}).total)

func _hurt(h: Dictionary, m: Dictionary, tell: Dictionary):
    # KES-C-101: the hero's own tree on top (不屈, 法力护盾, 反震 and 盾墙·反击 on melee attackers).
    var dmg := HeroSkills.hurt(self, h, m, _land(h, tell))
    MobKits.on_hero_hit(self, h, m, tell)      # KES-C-131: the spider's web roots
    if dmg > 0:
        var before := int(h.hp)
        _lose(h, m, tell, dmg)
        HeroSkills.after_loss(self, h, before)
    Elites.on_hurt(self, h, tell)       # KES-C-130: the frost circle's chill
    Upgrades.on_team_hit(self, m)

# One hero loses amount to an enemy attack: its shield soaks first, then HP; at 0 it falls.
func _lose(h: Dictionary, m: Dictionary, tell: Dictionary, dmg: int):
    if h.down:
        return
    var absorbed := mini(int(h.shield), dmg)
    h.shield -= absorbed
    _consume_timed(h, absorbed)
    h.hp = maxi(0, int(h.hp) - (dmg - absorbed))
    var e := {"target": m.id, "attack_id": tell.attack_id, "hero": h.stats.id, "pos": h.p,
        "damage": dmg - absorbed, "absorbed": absorbed, "hp": h.hp, "max_hp": h.max_hp, "team_hp": team_hp,
        "unit": m.unit, "skill": str(tell.get("skill", "")), "school": str(tell.get("school", "physical"))}
    if tell.has("basic"):
        e["basic"] = str(tell.basic)     # KES-C-90: a normal attack, "physical" or "magic"
    emit("team_damage", e)
    if h.hp <= 0:
        _fall(h, m, tell)

# A boss: the field boss, or a unit with the K05b rivet trial.
func is_boss(m: Dictionary) -> bool:
    return m.id == boss_id or unit(m).has("trial")

# ---- damage ----

# For a hit a hero landed itself, that hero's own star (KES-C-61); KES-C-101: the team level is
# gone (each hero's level is in its attack and spell power). Upgrade hits (source "up:<id>") and
# barrels: 1.
func _level_coef(source := "") -> float:
    var h := HeroSkills.hero(self, source)
    return Progression.star_damage(data, int(h.lo.stars)) if not h.is_empty() else 1.0

func hero_star(id: String) -> int:
    var h := HeroSkills.hero(self, id)
    var n := int(h.lo.stars) if not h.is_empty() else int(opts.get("stars", {}).get(id, 1))
    return clampi(n, 1, Progression.max_star(data))

func _in_front(m: Dictionary, from: Vector2) -> bool:
    var v: Vector2 = from - m.p
    if v.length_squared() < 0.000001:
        return true
    return m.facing.dot(v.normalized()) >= cos(deg_to_rad(float(bcfg.guard_front_deg) * 0.5)) - 0.000001

# K05a back attack: the attack comes from inside the rear back_deg arc of the unit's facing.
func _from_back(m: Dictionary, from: Vector2, back_deg: float) -> bool:
    var v: Vector2 = from - m.p
    if v.length_squared() < 0.000001:
        return false
    return (-m.facing).dot(v.normalized()) >= cos(deg_to_rad(back_deg * 0.5)) - 0.000001

# Returns [coefficient, broke, back]. Front hits on a raised shield take guard_factor; a
# back-side hit, the return shield or a barrel breaks armor for guard_time at full damage;
# while broken every hit takes broken_multiplier. Only shield units can be broken.
# Units with back_bonus (K05a archers) take that multiplier from back-side hits instead.
# KES-C-97: every coefficient also carries the damage taken of the enemy's buffs (the K05b boss's
# ogre_trial_guard during the rivet trial, its ogre_down while stunned); 1 without buffs.
func _defense(m: Dictionary, from: Vector2, ignore_front: bool, force_break: bool) -> Array:
    var tf := _taken(m)
    if m.has("elite") or m.has("guard_by"):
        tf *= Elites.taken(self, m, from)       # KES-C-130 armored, guardian
    if not m.shield:
        var u := unit(m)
        if u.has("back_bonus") and _from_back(m, from, float(u.back_deg)):
            return [float(u.back_bonus) * tf, false, true]
        return [tf, false, false]
    var front := not ignore_front and _in_front(m, from)
    var qualifies := force_break or not front
    if m.broken > 0:
        if qualifies:
            m.broken = maxi(m.broken, break_ticks)
        return [float(bcfg.broken_multiplier) * tf, false, false]
    if not qualifies:
        return [float(bcfg.guard_factor) * tf, false, false]
    m.broken = break_ticks
    return [tf, true, false]

func _apply(hits: Array) -> Array:
    var out: Array = []
    var lcs := {}
    for hit in hits:
        var m = find_mob(hit.target)
        if m == null:
            continue
        var d := _defense(m, hit.from, hit.ignore_front, hit.breaks)
        # The hitting hero's own star (KES-C-61) scales hero damage only; barrels keep their
        # table value. K06b / KES-C-60: normal attacks (edge, upgrades) and skills (fuse, spring
        # extras) each add the hitter's gear percentages, then multiply. KES-C-32 "proc" hits
        # (ricochet, pierce, blast) derive from an amount already scaled. KES-C-101: a hero hit's
        # base is its steps 1-3 (attack or spell power, buffs, crit; HeroSkills.out).
        var src := str(hit.source)
        if not lcs.has(src):
            lcs[src] = _level_coef(src)
        var scale: float = 1.0 if src == "barrel" or hit.kind == "proc" else float(lcs[src]) * _mod_mult(hit)
        scale *= HeroSkills.pre_mult(self, m, hit)      # 冰火交融
        var amount := maxi(1, roundi(hit.base * scale * d[0] * float(hit.get("mult", 1.0)) * Upgrades.taken(self, m)))
        m.hp -= amount - MobKits.soak(m, amount, hit)     # KES-C-131: the shaman's shield soaks first
        (m as Dictionary)["last_src"] = str(hit.source)     # KES-C-59: who landed the last hit (kill heals)
        var r: Dictionary = hit.duplicate()
        r.merge({"amount": amount, "broke": d[1], "coef": d[0], "back": d[2]}, true)
        out.append(r)
        Upgrades.record(self, r)
        var de := {"root_id": hit.root, "source_id": hit.source, "target": m.id, "target_id": m.id,
            "tag": hit.tag, "amount": amount, "impact": hit.impact, "coef": d[0], "broke": d[1], "hp": m.hp,
            "back": d[2]}
        if hit.get("crit", false):
            de["crit"] = true
        if hit.has("on") and not hit.on.is_empty() and hit.on.has("school"):
            de["school"] = str(hit.on.school)
        elif hit.has("on") and bool(hit.on.get("normal", false)):
            # KES-C-102: a hero's normal attack names its school too (only the number's colour uses it).
            var hh := HeroSkills.hero(self, src)
            if not hh.is_empty():
                de["school"] = str(hh.get("basic", {}).get("school", "physical"))
        emit("damage", de)
        if d[1]:
            emit("sunder", {"target": m.id, "source_id": hit.source, "root_id": hit.root})
        if d[2]:
            _back_hit(m)
        HeroSkills.landed(self, m, r, out)      # KES-C-101: burn, chill, poison, stun, root, chains
    return out

# KES-C-60: the percentages of the gear the hit's source wears (and the upgrades' for normal attacks).
func _mod_mult(hit: Dictionary) -> float:
    if hit.kind == "normal":
        return 1.0 + float(hmod(hit.source, "normal_add", 0.0)) + Upgrades.normal_add(self)
    return 1.0 + float(hmod(hit.source, "skill_add", 0.0))

# K05a: a back-side hit on a charging volley cancels it (no damage); the cooldown restarts
# as if the shot had resolved.
func _back_hit(m: Dictionary):
    if m.hp <= 0 or m.tell == null or str(m.ab.get("interrupt", "")) != "back":
        return      # KES-C-97: only a row with interrupt "back" (the volley) breaks off
    emit("interrupt", {"target": m.id, "attack_id": m.tell.attack_id, "unit": m.unit})
    m.tell = null
    m.cd = _unit_cd(m)

# Nearest living enemy to p within r, not in visited; with circle_r < INF only enemies
# within circle_r of circle_c count. Ties by lowest ID.
func _nearest_enemy_not(p: Vector2, r: float, visited: Dictionary, circle_c := Vector2.ZERO, circle_r := INF):
    var best = null
    var bd := INF
    for m in mobs:
        if m.hp <= 0 or visited.has(m.id):
            continue
        if circle_r < INF and m.p.distance_to(circle_c) > circle_r:
            continue
        var d: float = m.p.distance_to(p)
        if d <= r and (d < bd or (d == bd and m.id < best.id)):
            best = m
            bd = d
    return best

func _nearest_enemy(p: Vector2, r: float, exclude: int):
    var best = null
    var bd := INF
    for m in mobs:
        if m.id == exclude or m.hp <= 0:
            continue
        var d: float = m.p.distance_to(p)
        if d <= r and (d < bd or (d == bd and m.id < best.id)):
            best = m
            bd = d
    return best

# ---- cleanup, loot, outcome ----

func _cleanup():
    MobKits.cleanup(self)       # KES-C-131: skeletons to bone piles, piles broken or standing again
    for i in range(mobs.size() - 1, -1, -1):
        var m: Dictionary = mobs[i]
        if m.hp > 0:
            continue
        kills += 1
        _grant("kill:%d" % m.id, Elites.kill_pay(self, m, pay("kill", "kill_gold")))
        emit("kill", {"target": m.id, "unit": m.unit, "wave": m.wave})
        Elites.on_kill(self, m)     # KES-C-130: an elite's gold and drop
        Upgrades.on_kill(self, m)
        HeroXp.on_kill(self, m)
        HeroSkills.on_kill(self, m)     # KES-C-138: 击杀回血 of the hero that felled it
        mobs.remove_at(i)
        for h in heroes:
            if h.target == m.id:
                _drop_target(h, "dead")
        if m.id == boss_id:
            boss_dead = true
            goal_tick = tick_count
            if not kit.is_empty():
                _start_boss_death(m)
        if m.wave < 0:
            # Field mode: milestones count kills, in order.
            for w in waves:
                if not w.cleared and w.pattern == "field" and kills >= int(w.kills):
                    _clear_wave(w)
            continue
        var w: Dictionary = waves[m.wave]
        w.alive -= 1
        if w.alive == 0 and not w.cleared:
            _clear_wave(w)
    if not boss_death.is_empty() and not boss_death.get("scattered", false):
        _scatter()
    if mobs.is_empty() and pending.is_empty() and piles.is_empty():
        if clear_since < 0:
            clear_since = tick_count
    else:
        clear_since = -1

func _clear_wave(w: Dictionary):
    w.cleared = true
    _grant("wave:%d" % w.index, pay("wave", "wave_gold"))
    emit("wave_clear", {"wave": w.index})
    _roll_loot("wave:%d" % w.index)
    var own := heroes.any(func(h): return float(hmod(h.stats.id, "wave_heal_pct", 0.0)) > 0.0)
    if own and w.index + 1 < waves.size() and team_hp > 0:
        # The plate's purple+ extra (KES-C-60: the wearer's own wave_heal_pct): heal after every
        # milestone but the last.
        var n := 0
        for h in living():
            n += heal(h, roundi(h.max_hp * float(hmod(h.stats.id, "wave_heal_pct", 0.0))))
        emit("heal", {"amount": n, "hp": team_hp, "wave": w.index})
    # KES-C-32: on field stages level-ups replace the milestone choice.
    if w.index + 1 == int(bcfg.wave_choice.after_wave) and choice == "" and w.pattern != "field" and boss_death.is_empty():
        choice_pending = true
    if w.pattern == "field" and w.index + 1 < waves.size():
        waves[w.index + 1].spawned = true      # the next milestone is now the one in play
        emit("wave_start", {"wave": w.index + 1})

# Loot stream: one RandomNumberGenerator per drop key, seeded from the run seed and the
# key, so a drop does not depend on what else happened (or in which order). Waves drop with
# gear_drop_per_wave; "win:<k>" always drops. Normal templates only, equally likely.
func _roll_loot(key: String):
    if loot.has(key) or Gear.on(data):
        return      # KES-C-99: with the new gear on, gear comes from the settlement's chest
    var pool := Progression.normal_pool(data)
    var rng := RandomNumberGenerator.new()
    rng.seed = hash("%d/%s/%s" % [int(opts.get("seed", 0)), str(stage.id), key])
    if key.begins_with("wave:") and rng.randf() >= float(data.progression.gear_drop_per_wave):
        return
    if pool.is_empty():
        return
    var id: String = pool[rng.randi_range(0, pool.size() - 1)]
    loot[key] = id
    emit("loot", {"key": key, "gear": id, "pos": center})

func drops() -> Array:
    return loot.values()

func _grant(key: String, amount: int):
    if ledger.has(key):
        return
    ledger[key] = amount

# Field mode goal reached: enough kills, or the goal boss down.
func goal_met() -> bool:
    if goal_cfg.has("boss"):
        return boss_dead
    return goal_cfg.has("kills") and kills >= int(goal_cfg.kills)

# KES-C-31: true while the kit boss's death show runs (the victory follows it).
func boss_dying() -> bool:
    return not boss_death.is_empty() and outcome == "" and tick_count < int(boss_death.end_tick)

func _outcome():
    if not field.is_empty():
        if goal_met() and goal_tick < 0:
            goal_tick = tick_count
        if boss_dying():
            return
        if goal_met():
            _finish("victory", "clear")
        elif living().is_empty():
            _finish("defeat", "hp")      # KES-C-59: every fielded hero is down
        else:
            Upgrades.check_level(self)
        return
    var all_spawned := waves.all(func(w): return w.spawned)
    if all_spawned and mobs.is_empty() and pending.is_empty() and piles.is_empty():
        _finish("victory", "clear")
    elif living().is_empty():
        _finish("defeat", "hp")
    elif choice_pending:
        emit("choice_offer", {"wave": int(bcfg.wave_choice.after_wave) - 1,
            "options": bcfg.wave_choice.options.keys()})

func _finish(result: String, reason: String):
    if outcome != "":
        return
    outcome = result
    end_reason = reason
    choice_pending = false
    if not up.is_empty():
        up.offer = []
        up.queue = 0
    release()
    if result == "defeat" and reason != "quit" and not field.is_empty():
        # KES-C-30: a fought-out loss still pays a little (never for quitting).
        _grant("end", int(data.progression.defeat_gold))
    # KES-C-101: XP each fielded hero earns (before the catch-up the profile adds): the stage's
    # first clear XP on its first victory, a share on replays, a share of the progress on a loss.
    # KES-C-129: a defeat never books less than the kills already gave (HeroXp.booked).
    xp = HeroXp.booked(self, Heroes.stage_xp(data, str(stage.id), result == "victory", bool(opts.get("first_clear", false)), progress()),
        result == "victory")
    if result == "victory":
        _grant("win", pay("win", "win_gold"))
        for k in range(int(data.progression.win_random_gear)):
            _roll_loot("win:%d" % k)
        if opts.get("first_clear", false):
            first_clear_reward = str(stage.reward)
    emit("battle_end", {"result": result, "reason": reason, "hp": team_hp, "gold": gold(), "xp": xp})

# K05b stage stars (docs/03): cleared, nobody down (KES-C-59: the "hp" star is 无人倒下, a
# revived hero has been down), battle time at or under time_sec. Each is judged on its own;
# a defeat (or an unfinished run) gets none. The key stays "hp" (saves keep their stars).
func stars() -> Dictionary:
    var win := outcome == "victory"
    return {"clear": win, "hp": win and downs == 0, "time": win and fight_ticks() <= ticks(star_time())}

# Battle time: up to the tick the goal was met (a boss death show runs after it).
func fight_ticks() -> int:
    return goal_tick if goal_tick >= 0 and outcome == "victory" else tick_count

# Time star threshold: the stage's own star_time (KES-C-30 field stages) or stage_stars.time_sec.
func star_time() -> float:
    return float(stage.get("star_time", data.progression.stage_stars.time_sec))

# KES-C-71: every enemy that comes onto the field (field, wave, boss, summons) goes into met.
func emit(type: String, d := {}):
    if type == "spawn" and str(d.get("unit", "")) != "":
        met[str(d.unit)] = 1
    super.emit(type, d)

# How far the run got toward its goal (0..1): kills of the kill goal, the boss's HP taken, the
# waves cleared off the field.
func progress() -> float:
    if outcome == "victory":
        return 1.0
    if goal_cfg.has("kills"):
        return clampf(float(kills) / maxf(1.0, float(goal_cfg.kills)), 0.0, 1.0)
    if goal_cfg.has("boss"):
        if boss_dead:
            return 1.0
        for m in mobs:
            if m.id == boss_id:
                return clampf(1.0 - float(m.hp) / maxf(1.0, float(m.max_hp)), 0.0, 1.0)
        return 0.0
    return float(waves.filter(func(w): return w.cleared).size()) / maxf(1.0, float(waves.size()))

func result() -> Dictionary:
    return {"stage": stage.id, "met": met.keys(), "team": team.duplicate(true), "outcome": outcome, "reason": end_reason, "ticks": fight_ticks(),
        "time": float(fight_ticks()) / hz, "hp": team_hp, "kills": kills, "gold": gold(), "xp": xp, "progress": progress(),
        "waves_cleared": waves.filter(func(w): return w.cleared).size(), "first_clear": first_clear_reward,
        "choice": choice, "stars": stars(), "drops": drops(), "level": int(up.get("level", 1)),
        "upgrades": up.get("stacks", {}).duplicate(), "picks": up.get("picks", []).map(func(x): return x.pick),
        "max_hp": max_hp, "downs": downs, "kit": kit_counts.duplicate(), "kill_xp": int(hx.get("got", 0)), "hero_ups": hx.get("ups", []).duplicate(true),
        "heroes": heroes.map(func(h): return {"id": h.stats.id, "hp": h.hp,
            "max_hp": h.max_hp, "downs": h.downs, "revives": h.revives, "casts": int(h.casts)}),
        # KES-C-130: the elites' drops (booked by the settlement), their gold and the affix report.
        "elite_drops": elite_drops.duplicate(true), "elite_gold": Elites.gold(self), "elites": elite_log.duplicate(true)}

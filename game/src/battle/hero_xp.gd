extends RefCounted
# KES-C-129 (KES-C-119 plan A, A1) hero XP from kills on the chapter's dungeon stages. Logic only,
# no Node access; the state is s.hx (like Upgrades keeps s.up), so a run replays the same.
#
# The run's XP is still the stage XP of 0.6.0 (Heroes.stage_xp, progression.json hero_levels):
# pool is what a victory of this run books (first clear or replay). kill_share of it is earned on
# the way, in step with the map: after k kills of the map's total enemies the run has earned
# floor(kill_share x pool x min(1, k / total)) (s.hx.got, before the catch-up). Summoned enemies
# (m.summoned: the boss's summons, KES-C-130's summoning elites) give none and do not count in k,
# so standing by a summoner earns nothing (PM, C-129#14). The settlement
# books the run's XP as before, so a victory books exactly 0.6.0's amount (the rest of the pool
# comes with it); a defeat books 0.6.0's share of the progress, but never less than got (what
# the heroes already earned stays theirs).
#
# Each fielded hero the profile owns (options.heroes, Progression.loadout: level and xp) is
# followed: its XP is its start XP + got x its catch-up (hero_levels.catch_up when it is below
# the highest owned hero's level, as Heroes.book_xp does), and each level it passes emits
# "hero_level" {hero, level, points: 1}. Nothing pauses and nothing in the battle changes: the
# hero keeps the level it came in with, its new talent point is spent back home.
# On: a main-line stage (s.main_line(), the chapter's dungeons), hero_levels.kill_share > 0 and
# options.hero_xp not false (tavern trials book nothing, so they pass false).
const Heroes = preload("res://src/meta/heroes.gd")

static func enabled(s) -> bool:
    return bool(s.hx.get("on", false))

static func share(data: Dictionary) -> float:
    return clampf(float(Heroes.levels_cfg(data).get("kill_share", 0.0)), 0.0, 1.0)

static func reset(s):
    var on: bool = s.main_line() and bool(s.opts.get("hero_xp", true)) and share(s.data) > 0.0
    var pool := Heroes.stage_xp(s.data, str(s.stage.get("id", "")), true, bool(s.opts.get("first_clear", false)))
    var heroes := {}
    var owned: Dictionary = s.opts.get("heroes", {})
    var top := 1
    for id in owned:
        top = maxi(top, int(owned[id].get("level", 1)))
    var catch_up := float(Heroes.levels_cfg(s.data).get("catch_up", 2.0))
    for id in s.lineup_ids():
        if id == null or not owned.has(str(id)):
            continue
        var lo: Dictionary = owned[str(id)]
        heroes[str(id)] = {"level": int(lo.get("level", 1)), "xp": int(lo.get("xp", 0)),
            "mult": catch_up if int(lo.get("level", 1)) < top else 1.0, "now": int(lo.get("level", 1))}
    s.hx = {"on": on and pool > 0, "pool": pool, "share": share(s.data), "got": 0, "kills": 0, "heroes": heroes, "ups": []}

# KES-C-129: a summoned enemy gives no hero XP.
static func counts(m: Dictionary) -> bool:
    return not bool(m.get("summoned", false))

# After the kill of m (BattleSim._cleanup): the run's earned XP follows the kills, levels are announced.
static func on_kill(s, m: Dictionary):
    if not enabled(s) or not counts(m):
        return
    s.hx.kills = int(s.hx.kills) + 1
    var total := maxi(1, int(s.kill_total()))
    var frac := minf(1.0, float(s.hx.kills) / float(total))
    var got := floori(float(s.hx.share) * float(s.hx.pool) * frac + 0.0001)
    if got <= int(s.hx.got):
        return
    s.hx.got = got
    for id in s.hx.heroes:
        var h: Dictionary = s.hx.heroes[id]
        var e := {"level": int(h.level), "xp": int(h.xp)}
        Heroes.add_xp(e, roundi(got * float(h.mult)), s.data)
        while int(h.now) < int(e.level):
            h.now = int(h.now) + 1
            s.hx.ups.append({"hero": id, "level": int(h.now), "tick": s.tick_count})
            s.emit("hero_level", {"hero": id, "level": int(h.now), "points": 1})

# The XP the run books on each fielded hero before the catch-up (BattleSim._finish): 0.6.0's
# stage XP, a defeat at least what the kills already gave.
static func booked(s, stage_xp: int, win: bool) -> int:
    if win or not enabled(s):
        return stage_xp
    return maxi(stage_xp, int(s.hx.got))

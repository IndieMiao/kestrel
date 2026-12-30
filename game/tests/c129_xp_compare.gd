extends SceneTree
# engine-tests: skip KES-C-129 report tool: the hero XP a won run books, for docs/plans/C-129.md.
# Each chapter stage as a first clear, from the team and levels a player has on first reaching it
# (tests/lib/hero_path.gd, tests/lib/c39_play.gd stage_team), through the game's own flow (a profile
# in memory) and the dungeon autopilot; a 三选一 offer (0.6.0) takes the first card. Prints one
# C129_XP line per run: outcome, time, the XP the ledger booked per hero (catch-up included), the
# XP the kills gave on the way and the levels they announced (none on 0.6.0). Run it on this build
# and on a 0.6.0 tree (copy this file into its game/tests) and compare the booked XP of the wins.
#   SEEDS=1,2,3,4 godot --headless --path game --script res://tests/c129_xp_compare.gd
const DungeonFlow = preload("res://src/ui/dungeon_flow.gd")
const Heroes = preload("res://src/meta/heroes.gd")
const Profile = preload("res://src/meta/profile.gd")
const Unlocks = preload("res://src/meta/unlocks.gd")
const Pilot = preload("res://tests/lib/dungeon_pilot.gd")
const HeroPath = preload("res://tests/lib/hero_path.gd")
const Play = preload("res://tests/lib/c39_play.gd")
const PINE := ["pine_01", "pine_02", "pine_03", "pine_04", "pine_05"]

func _initialize():
    Unlocks.all_open = true
    var seeds: Array = [1, 2, 3, 4]
    if OS.get_environment("SEEDS") != "":
        seeds = Array(OS.get_environment("SEEDS").split(",")).map(func(x): return int(x))
    var levels := HeroPath.levels()
    for id in PINE:
        for sd in seeds:
            var f := DungeonFlow.new({}, {}, "user://c129_compare.cfg", "", false)
            for h in levels[id]:
                f.profile.heroes.owned[h] = HeroPath.spend(f.data, str(h), int(levels[id][h])).heroes.owned[h]
            var team: Dictionary = Play.stage_team(id, f.data)
            f.profile.team_slots = levels[id].size()
            f._roster_from_profile()
            f.roster.set_team(team)
            f.profile = Profile.with_team(f.profile, f.roster.team)
            f.next_seed = sd
            f.new_run(id)
            f.sim.opts["seed"] = sd
            f.sim.reset()
            var picks := 0
            var n := 0
            while f.sim.outcome == "" and n < 60 * 600:
                Pilot.steer(f.sim, Pilot.goal_boss(f))
                f.step()
                if Pilot.pick(f):
                    picks += 1
                n += 1
            f.step()
            var e: Dictionary = f.profile.ledger[-1]
            var r: Dictionary = f.sim.result()
            var booked := {}
            for h in e.get("heroes_xp", {}):
                booked[h] = int(e.heroes_xp[h].xp)
            print("C129_XP %s seed=%d %s t=%.0f first=%s xp=%d booked=%s kill_xp=%d ups=%d picks=%d" % [id, sd, e.outcome, r.time,
                str(e.first != "" or Profile.first_done(f.profile, id)), int(e.xp), JSON.stringify(booked), int(r.get("kill_xp", 0)),
                r.get("hero_ups", []).size(), picks])
    quit(0)

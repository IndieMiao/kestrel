extends SceneTree
# KES-C-60 report tool (not in check.py; numbers for docs/plans/C-60.md): the five stages with
# the KES-C-39 走位 finger (tests/lib/c39_play.gd, 2 seeds x reaction 0 / 0.15 / 0.3 s), the
# team a player has on reaching each stage, three loadouts:
#   fresh   新档：level 1, no gear, no talents
#   lead    成长后（主将一套）：the C-39 growth reference (level 8, 7 talent points) with blue
#           锋刃, blue 重甲 and 感应线圈 on the lead only, where the schema 7 migration puts an
#           old team set
#   each    成长后（每人一套）：the same on the lead, and each aid in the team a white 锋刃, a
#           white 重甲 and the badge that suits it (Penny 引信, Nick 双翼, Astra 双翼)
# and the drops a victory brings (milestones x gear_drop_per_wave + win_random_gear).
#   godot --headless --path game --script res://tests/c60_runs.gd
const Content = preload("res://src/battle/battle_content.gd")
const Play = preload("res://tests/lib/c39_play.gd")
const STAGES := ["pine_01", "pine_02", "pine_03", "pine_04", "pine_05"]
const SEEDS := [1, 2]
const DELAYS := [0, 9, 18]
const TALENTS := {"strike": 1, "cast": 1, "sunder": 1, "haste": 1, "vigor": 1, "rescue": 1}
const AID_BADGE := {"penny": "fuse", "nick": "twin", "astra": "twin", "bruno": "twin"}

func _initialize():
    var data := Content.load_all()
    var p: Dictionary = data.progression
    for id in STAGES:
        var st := Content.find_stage(data.battle, id)
        var t: Dictionary = Play.stage_team(id)
        var lead_gear := {"edge": 2, "plate": 2, "coil": 0}
        var each := {str(t.lead): lead_gear}
        for a in t.aids:
            if a != null:
                each[str(a)] = {"edge": 0, "plate": 0, AID_BADGE[a]: 0}
        var sets := {"fresh": {}, "lead": {"level": 8, "talents": TALENTS, "gear": {str(t.lead): lead_gear}},
            "each": {"level": 8, "talents": TALENTS, "gear": each}}
        for name in sets:
            var rows: Array = []
            for sd in SEEDS:
                for d in DELAYS:
                    rows.append(Play.play(id, {"style": "active", "seed": sd, "seen": d, "opts": sets[name]}))
            var wins := rows.filter(func(r): return r.outcome == "victory")
            var avg := func(key: String) -> float:
                var tot := 0.0
                for r in wins:
                    tot += float(r[key]) if key != "hp_ratio" else float(r.hp) / float(r.max_hp)
                return tot / maxf(1.0, wins.size())
            var downs := 0
            for r in rows:
                downs += int(r.get("downs", 0))
            print("C60_RUN %s %s team=%s wins=%d/%d avg_win_time=%.1fs avg_win_hp=%.0f%% downs=%d" % [id, name,
                "+".join(([t.lead] + Array(t.aids)).filter(func(x): return x != null)), wins.size(), rows.size(),
                avg.call("time"), avg.call("hp_ratio") * 100, downs])
        var ms: int = st.get("field", {}).get("milestones", []).size()
        print("C60_DROPS %s milestones=%d per_win=%.2f" % [id, ms, ms * float(p.gear_drop_per_wave) + int(p.win_random_gear)])
    quit()

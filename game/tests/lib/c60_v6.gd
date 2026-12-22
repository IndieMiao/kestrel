extends RefCounted
# KES-C-60 test helper: schema 6 profile bodies (one set of three slots for the whole team,
# gear.equipped {slot: id}) for the migration tests (c60_gear.gd) and the kill writer
# (c60_writer.gd). Four heroes owned, 1-1 to 1-4 won, coins, scrap, tickets, level, talents.
const Profile = preload("res://src/meta/profile.gd")

static func body(data: Dictionary, cfg: Dictionary, stock: Dictionary, equipped, team: Dictionary) -> Dictionary:
    var b := Profile.fresh(data, cfg, "p-v6")
    b.schema = 6
    b.rev = 9
    b.gear = {"stock": stock.duplicate(true), "equipped": equipped.duplicate() if equipped is Dictionary else equipped}
    b.team = team.duplicate(true)
    b.team_slots = 3
    for id in ["bruno", "penny", "nick", "astra"]:
        b.heroes.owned[id] = {"stars": 2 if id == "penny" else 1}
    b.heroes.loans = {}
    b.wallet = {"coins": 777, "scrap": 41, "blue": 13}
    b.level = 6
    b.xp = 55
    b.talents = {"strike": 1, "vigor": 1}
    b.talent_refund = 1
    for id in ["pine_01", "pine_02", "pine_03", "pine_04"]:
        b.stages[id] = {"stars": {"clear": true, "hp": true, "time": false}, "first": true}
    return b

# Several copies of the set's templates: two white and a blue 锋刃, three green 重甲.
static func copies() -> Dictionary:
    return {"edge": [2, 0, 1, 0, 0], "plate": [0, 3, 0, 0, 0], "twin": [1, 0, 0, 0, 0], "fuse": [1, 0, 0, 0, 0]}

static func full_set() -> Dictionary:
    return {"weapon": "edge", "armor": "plate", "badge": "twin"}

static func team3() -> Dictionary:
    return {"lead": "bruno", "aids": ["penny", "nick"]}

# What copies() and full_set() on team3() migrate to.
static func copies_worn() -> Dictionary:
    return {"bruno": {"weapon": {"id": "edge", "q": 2}, "armor": {"id": "plate", "q": 1}, "badge": {"id": "twin", "q": 0}},
        "penny": {"weapon": {"id": "edge", "q": 0}, "armor": {"id": "plate", "q": 1}},
        "nick": {"weapon": {"id": "edge", "q": 0}, "armor": {"id": "plate", "q": 1}}}

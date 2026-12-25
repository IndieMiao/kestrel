extends RefCounted
# KES-C-30: battle content with the old K03-K05b timed-wave stages (tests/fixtures/
# wave_stages.json) in place of the shipped field stages. Mechanics tests and recorded
# replays that need enemies to walk in on a schedule run on this; the shipped gameplay
# (static enemies, respawning field, kill or boss goal) is covered by c30_field.gd and the
# flow tests.
# KES-C-47: those tests predate slot unlocks and field the full follow.json team, so this
# content opens every slot from the start (start team = follow.json team) unless
# keep_slots is true; tests/c47_slots.gd covers the shipped unlocks.
# KES-C-89: the timed-wave stages were laid out on the K02 map (gate rows up to its top edge,
# 1380 deep, the old 140 px band) and keep it: follow.json battle_map (the shipped battle
# screen's taller map and edge margins) is left out here.
const Content = preload("res://src/battle/battle_content.gd")

static func load_all(keep_slots := false) -> Dictionary:
    var c: Dictionary = Content.load_all().duplicate(true)
    var f = JSON.parse_string(FileAccess.get_file_as_string("res://tests/fixtures/wave_stages.json"))
    c.battle.stages = f.stages
    c.follow.erase("battle_map")
    if not keep_slots:
        open_slots(c)
    return c

# Every slot open from the start and the follow.json team as the start team (in place).
# KES-C-101: the tutorial and trial loans that used to field Penny, Nick and Astra are gone, so
# every selectable hero starts owned here (1 star, level 1).
static func open_slots(c: Dictionary) -> Dictionary:
    c.team.slot_unlock = ["", "", ""]
    c.team.start.team = c.follow.team.duplicate(true)
    for id in c.team.selectable:
        if not c.team.start.owned.has(id):
            c.team.start.owned[id] = {"stars": 1}
    return c

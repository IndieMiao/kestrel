extends RefCounted
# KES-C-30: battle content with the old K03-K05b timed-wave stages (tests/fixtures/
# wave_stages.json) in place of the shipped field stages. Mechanics tests and recorded
# replays that need enemies to walk in on a schedule run on this; the shipped gameplay
# (static enemies, respawning field, kill or boss goal) is covered by c30_field.gd and the
# flow tests.
const Content = preload("res://src/battle/battle_content.gd")

static func load_all() -> Dictionary:
    var c: Dictionary = Content.load_all().duplicate(true)
    var f = JSON.parse_string(FileAccess.get_file_as_string("res://tests/fixtures/wave_stages.json"))
    c.battle.stages = f.stages
    return c

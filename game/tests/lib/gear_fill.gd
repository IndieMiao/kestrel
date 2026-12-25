extends RefCounted
# KES-C-99: a bag of rolled items for the screenshot tools that used to set the old gear stock
# (c52 / c60 / c62 / c79 shots): n items over the eight slots and five qualities at level, then
# 一键换装 for the given heroes. Deterministic (seed).
const Gear = preload("res://src/meta/gear.gd")

static func fill(f, n: int, level := 6, heroes: Array = [], seed := 99):
    var rng := RandomNumberGenerator.new()
    rng.seed = seed
    for i in range(n):
        Gear.give(f.profile, Gear.roll_item(rng, f.data, {"level": level, "q": i % 5, "slot": f.data.gear.slots[i % 8]}), f.data)
    for h in heroes:
        f.profile = Gear.auto_equip(f.profile, str(h), f.data).body

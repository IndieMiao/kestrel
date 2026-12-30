extends RefCounted
# KES-C-80 功能按关开放 (C-72 plan A, data/unlocks.json): each feature opens on the first clear
# of its stage; a feature the table does not name is open from a new profile on. Whether a
# feature is open is read from the profile's won stages (first clear booked or the clear star
# held), so an old profile has every feature of the stages it already won. Pure logic on the
# content (Content.load_all: data.unlocks) and a profile body; content without the table opens
# everything.
# all_open: a test seam like SaveStore.fault, never set by the game. Engine tests whose subject
# is not the opening itself (menus, growth, saves on a new profile) set it, so every feature is
# open and no intro is queued; tests/c80_unlocks.gd checks the real table.
static var all_open := false
const Gear = preload("res://src/meta/gear.gd")

static func cfg(data: Dictionary) -> Dictionary:
    return data.get("unlocks", {})

# KES-C-100: with the new gear on (Gear.on) the table's "kit" block applies: the features in
# kit.drop are gone (工坊), kit.features join right after the feature they name in "after" (市场
# after 关卡星章, both on 1-2) and kit.intros replace the intros of the same feature (英雄: put on the
# chest's item instead of the badge). Off, the table is used as written.
static func features(data: Dictionary) -> Array:
    var all: Array = cfg(data).get("features", [])
    var kit: Dictionary = cfg(data).get("kit", {})
    if kit.is_empty() or not Gear.on(data):
        return all
    var drop: Array = kit.get("drop", [])
    var out: Array = all.filter(func(f): return not drop.has(str(f.id)))
    for f in kit.get("features", []):
        var at := -1
        for i in range(out.size()):
            if str(out[i].id) == str(f.get("after", "")):
                at = i
        var row: Dictionary = f.duplicate()
        row.erase("after")
        if at < 0:
            out.append(row)
        else:
            out.insert(at + 1, row)
    return out

static func won(b: Dictionary, stage_id: String) -> bool:
    var e = b.get("stages", {}).get(stage_id)
    return e is Dictionary and (bool(e.get("first", false)) or (e.get("stars") is Dictionary and bool(e.stars.get("clear", false))))

static func feature(data: Dictionary, id: String) -> Dictionary:
    for f in features(data):
        if str(f.id) == id:
            return f
    return {}

# The stage whose first clear opens the feature ("" when it is open from the start).
static func stage_of(data: Dictionary, id: String) -> String:
    return str(feature(data, id).get("stage", ""))

static func is_open(b: Dictionary, id: String, data: Dictionary) -> bool:
    if all_open:
        return true
    var s := stage_of(data, id)
    return s == "" or won(b, s)

# Open features in table order.
static func open_ids(b: Dictionary, data: Dictionary) -> Array:
    if all_open:
        return features(data).map(func(f): return str(f.id))
    return features(data).filter(func(f): return won(b, str(f.stage))).map(func(f): return str(f.id))

# Features open in after and not in before, in table order (what one settlement opened).
static func opened(before: Dictionary, after: Dictionary, data: Dictionary) -> Array:
    var was := open_ids(before, data)
    return open_ids(after, data).filter(func(id): return not was.has(id))

# The feature a home tab needs ("" for a tab that is always open).
static func tab_feature(data: Dictionary, tab: String) -> String:
    return str(cfg(data).get("tabs", {}).get(tab, ""))

static func intro(data: Dictionary, id: String) -> Dictionary:
    # KES-C-122: "hero:<id>" is the one-time 编队 guide after a new hero (data/showcase.json
    # guide; its "%s" is the hero's name, filled in by the flow).
    if id.begins_with("hero:"):
        var sc: Dictionary = data.get("showcase", {})
        return sc.get("guide", {}) if bool(sc.get("enabled", false)) else {}
    if Gear.on(data):
        var kit: Dictionary = cfg(data).get("kit", {})
        if kit.get("intros", {}).has(id):
            return kit.intros[id]
        if kit.get("drop", []).has(id):
            return {}         # 工坊's intro goes with it
    return cfg(data).get("intros", {}).get(id, {})

# Of the given features, those with a first-time intro (steps or a tab dot), in order.
static func with_intro(ids: Array, data: Dictionary) -> Array:
    return ids.filter(func(id): return not intro(data, str(id)).is_empty())

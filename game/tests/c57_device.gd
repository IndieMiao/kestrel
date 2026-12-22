extends Node
# KES-C-57 evidence harness (not in check.py, not in any shipped preset): shows the screens
# whose text used to be cut on Android, one after the other, so a device or an emulator can be
# screenshotted on each. tools/device_text_shots.py builds a scratch debug APK whose main scene
# is this node and takes `adb exec-out screencap` on every "C57_DEVICE shot=<name>" log line.
# On a desktop (Xvfb) tests/c57_shots.gd runs the same screens and saves the viewport instead.
#
# Screens: three level-up offers with the longest descriptions (evolutions included) and an
# owned line, the formation page with the lead and the assist descriptions of every hero, and
# the hero page (KES-C-79: it replaced the growth page; names kept) with an item description.
const Slots = preload("res://tests/lib/slots.gd")

const HOLD_SEC := 4.0          # each screen stays this long (the screencap needs ~1 s)

# [name, [[upgrade id, level it shows (4 = evolution)] x3], owned stacks]
const OFFERS := [
    ["levelup_long", [["blast", 4], ["meteor", 1], ["frost", 4]], {"haste": 1}],
    ["levelup_report", [["vigor", 1], ["frost", 1], ["swift", 1]], {}],
    ["levelup_more", [["meteor", 4], ["burn", 2], ["thorns", 4]], {"haste": 2, "edge": 4, "wide": 3, "pulse": 1, "orbit": 2}],
]

var view
var f
var manual_steps := false      # tests/c57_shots.gd moves on with step() instead of the clock
var names: Array = []
var _queue: Array = []
var _t := 0.0
var _current := ""

func _ready():
    view = load("res://scenes/battle.tscn").instantiate()
    view.manual = true
    view.home_at_start = false
    view.save_dir = ""                              # never touches a real profile
    view.settings_path = "user://c57_device_settings.cfg"
    add_child(view)
    f = view.flow
    Slots.open_all(f)                               # every slot open: the assist page exists
    for o in OFFERS:
        _queue.append(["levelup", o])
    _queue.append(["prepare", -1])
    _queue.append(["prepare", 1])
    _queue.append(["grow", ""])
    _queue.append(["grow", "twin"])
    for q in _queue:
        names.append(_name(q))
    _next()

func _name(q: Array) -> String:
    match q[0]:
        "levelup":
            return q[1][0]
        "prepare":
            return "prepare_lead" if q[1] < 0 else "prepare_assist"
        _:
            return "grow" if q[1] == "" else "grow_detail"

func _next():
    if _queue.is_empty():
        _current = ""
        print("C57_DEVICE done")
        return
    var q: Array = _queue.pop_front()
    show_screen(q)
    _current = _name(q)
    _t = 0.0
    print("C57_DEVICE shot=", _current)

func show_screen(q: Array):
    f.overlay = ""
    match q[0]:
        "levelup":
            var o: Array = q[1]
            var stacks := {}
            var offer: Array = []
            for pick in o[1]:
                offer.append(pick[0])
                stacks[pick[0]] = int(pick[1]) - 1
            for id in o[2]:
                stacks[id] = int(o[2][id])
            f.sim.up.stacks = stacks
            f.sim.up.offer = offer
            f.sim.up.level = 5
            f.overlay = "levelup"
        "prepare":
            f.open_home()
            f.open_prepare()
            f.pick_slot = int(q[1])
        "grow":
            f.open_home()
            f.open_hero("bruno")
            f.hero_focus = str(q[1])
    view.queue_redraw()

func step():
    _next()

func _process(delta):
    if _current == "" or manual_steps:
        return
    _t += delta
    if _t >= HOLD_SEC:
        _next()

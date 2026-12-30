extends RefCounted
# K03d synthesized cue sounds, KES-C-38 recorded clips, KES-C-69 layered clips and mixing. A cue
# plays the clip listed in data/audio_clips.json when there is one, else the tone built at
# runtime from data/sfx.json segments (sine / square / triangle / saw / noise with a pitch sweep
# and a short attack then squared fade); a cue with neither stays silent. Clips: KES-C-69 WAVs
# built by tools/sfx_mix.py (every sound effect), ElevenLabs MP3s (importer="keep", decoded
# from their bytes; the fallback when a cue has no WAV) and the KES-C-49 music loops (.res).
# View-only: picks cues from sim events and never feeds back into the simulation. The view
# owns the AudioStreamPlayers and the buses (setup_buses).
#
# Cues come from sim events (events, and unit_events for one unit's events, e.g. the boss),
# UI actions (ui: click, choice, gold, draw) and the result panel (results). KES-C-69: an
# events entry is a cue name or {by, map, else, flag}: the event field `by` picks the cue from
# `map` (else when unlisted), a true field named in `flag` wins first (a crit hit). replaces
# drops cues from a batch that has the replacing cue (a shield break eats that batch's hit).
# A batch plays at most max_per_batch cues, highest priority first; a cue waits gap_sec after
# it played and holds at most max_live voices at once (limits, default_limit): hits within
# 80 ms merge (docs/05), several heroes hit at once give one or two hurt sounds, not a pile.
# variants rotates a cue over several clips and pitch over a few small pitch steps (voice()),
# so repeated hits do not sound like one sample machine-gunned. KES-C-65: the solo cues (hurt)
# play on a player of their own (a new one restarts it, never stacks) and cue_gain_db lifts a
# cue over the levelled clips; merge_ticks() is a cue's gap in ticks. KES-C-49: music names one
# looping track per scene (stage, boss, home); a track is a QOA AudioStreamWAV resource (.res)
# cut by tools/elevenlabs.py loop, looping sample-accurately, and its clip gain_db evens the
# tracks out. music_scene() picks the scene from the flow overlay (music_overlays) and whether
# the run has a boss.
const WAVES := ["sine", "square", "triangle", "saw", "noise"]
const LOG_MAX := 256
const WavLoop = preload("res://src/ui/wav_loop.gd")

var cfg: Dictionary
var hz := 60
var enabled := true
var played: Array = []          # [tick, cue] of cues handed to the view, oldest first
var clips := {}                 # cue -> {file, sha256, bytes, sec, loop} from audio_clips.json
var problems: Array = []        # clips that are listed but cannot be used (missing, wrong hash, bad MP3)
var _streams := {}
var _gap_until := {}            # cue -> first tick it may play again (limits gap_sec)
var _live := {}                 # cue -> end ticks of its voices still sounding
var _turn := {}                 # cue -> voices handed out (variant and pitch rotation)

static func load_cfg(path := "res://data/sfx.json") -> Dictionary:
    var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
    assert(parsed is Dictionary, "cannot parse " + path)
    return parsed

# c.clips (a Dictionary) overrides the clips file, so tests can point a cue at a fixture.
func _init(c: Dictionary = {}, tick_hz := 60):
    cfg = c if not c.is_empty() else load_cfg()
    hz = tick_hz
    if cfg.has("clips"):
        clips = cfg.clips.duplicate(true)
    elif str(cfg.get("clips_path", "")) != "" and FileAccess.file_exists(cfg.clips_path):
        var parsed = JSON.parse_string(FileAccess.get_file_as_string(cfg.clips_path))
        if parsed is Dictionary and parsed.get("clips") is Dictionary:
            clips = parsed.clips
        else:
            problems.append("cannot parse " + str(cfg.clips_path))

# "clip", "synth" or "" (silent) for a cue.
func source(id: String) -> String:
    if id == "":
        return ""
    id = pick(id)
    if clips.has(id):
        stream(id)              # an unusable clip drops out of clips here
    if clips.has(id):
        return "clip"
    return "synth" if cfg.sounds.has(id) else ""

func has_sound(id: String) -> bool:
    return source(id) != ""

func clear():
    played.clear()
    _gap_until.clear()
    _live.clear()
    _turn.clear()

# KES-C-65: merge window of a cue in ticks (its limits gap_sec; 0: every batch may play it).
func merge_ticks(id: String) -> int:
    return roundi(float(limits(id).get("gap_sec", 0.0)) * hz)

# KES-C-65: extra gain of a cue (cue_gain_db), 0 by default.
func gain_db(id: String) -> float:
    return float(cfg.get("cue_gain_db", {}).get(id, 0.0))

func is_solo(id: String) -> bool:
    return id in cfg.get("solo", [])

func ids() -> Array:
    return cfg.sounds.keys()

func stream(id: String) -> AudioStream:
    id = pick(id)
    if not _streams.has(id):
        var clip = _clip(id) if clips.has(id) else null
        if clip != null:
            _streams[id] = clip
            return clip
        clips.erase(id)     # unusable clip (see problems): fall back to the tone from now on
        if not cfg.sounds.has(id):
            return null
        var s := AudioStreamWAV.new()
        s.format = AudioStreamWAV.FORMAT_16_BITS
        s.mix_rate = int(cfg.mix_rate)
        s.stereo = false
        s.data = pcm16(synth(cfg.sounds[id], int(cfg.mix_rate), float(cfg.attack_sec)))
        _streams[id] = s
    return _streams[id]

# The recorded clip of a cue, or null (logged in problems) when its file is missing, its
# bytes differ from the recorded hash or they do not decode as MP3 (or, for a .res music loop,
# do not load as a looping AudioStreamWAV).
func _clip(id: String):
    var c: Dictionary = clips[id]
    var path := str(c.get("file", ""))
    if not FileAccess.file_exists(path):
        problems.append("%s: missing %s" % [id, path])
        return null
    if c.has("sha256") and FileAccess.get_sha256(path) != str(c.sha256):
        problems.append("%s: %s does not match its sha256" % [id, path])
        return null
    if path.get_extension() == "wav":
        var raw := FileAccess.get_file_as_bytes(path)
        var w: AudioStreamWAV = null
        if raw.size() > 44 and raw.slice(0, 4).get_string_from_ascii() == "RIFF" and raw.slice(8, 12).get_string_from_ascii() == "WAVE":
            w = AudioStreamWAV.load_from_buffer(raw)
        if w == null or w.get_length() <= 0.0:
            problems.append("%s: %s is not a usable WAV" % [id, path])
            return null
        return WavLoop.clamp_end(w)    # KES-C-117: a smpl loop chunk ending at the frame count
    if path.get_extension() == "res":
        var w = ResourceLoader.load(path, "AudioStreamWAV")
        if not (w is AudioStreamWAV) or w.get_length() <= 0.0 or (bool(c.get("loop", false)) and w.loop_mode == AudioStreamWAV.LOOP_DISABLED):
            problems.append("%s: %s is not a usable AudioStreamWAV" % [id, path])
            return null
        return WavLoop.clamp_end(w)    # KES-C-117: a loop saved ending at the frame count
    var bytes := FileAccess.get_file_as_bytes(path)
    # Check the MPEG frame sync / ID3 tag first: the decoder logs an engine error on junk.
    var looks_mp3 := bytes.size() > 4 and ((bytes[0] == 0xFF and (bytes[1] & 0xE0) == 0xE0)
        or bytes.slice(0, 3).get_string_from_ascii() == "ID3")
    var m := AudioStreamMP3.new()
    if looks_mp3:
        m.data = bytes
    if not looks_mp3 or m.get_length() <= 0.0:
        problems.append("%s: %s does not decode as MP3" % [id, path])
        return null
    m.loop = bool(c.get("loop", false))
    return m

# The cue a sim event raises: the unit's own mapping first (boss skills), then the event's.
func event_cue(e: Dictionary) -> String:
    var t := str(e.get("type", ""))
    var per: Dictionary = cfg.get("unit_events", {}).get(str(e.get("unit", "")), {})
    if per.has(t):
        return str(per[t])
    return resolve(cfg.events.get(t, ""), e)

# KES-C-69: an events entry is a cue name or {by, map, else, flag}.
static func resolve(v, e: Dictionary) -> String:
    if v is Dictionary:
        for k in v.get("flag", {}):
            if bool(e.get(k, false)):
                return str(v.flag[k])
        var key := str(e.get(str(v.get("by", "")), ""))
        var m: Dictionary = v.get("map", {})
        return str(m[key]) if m.has(key) else str(v.get("else", ""))
    return str(v)

# Every cue name a config can raise: event entries (strings, or map / else / flag values),
# unit_events, results and ui; variant clips are listed under their cue.
static func named(c: Dictionary) -> Array:
    var out: Array = []
    var add := func(id):
        if str(id) != "" and not out.has(str(id)):
            out.append(str(id))
    for v in c.get("events", {}).values():
        if v is Dictionary:
            for id in v.get("map", {}).values() + v.get("flag", {}).values() + [v.get("else", "")]:
                add.call(id)
        else:
            add.call(v)
    for per in c.get("unit_events", {}).values():
        for id in per.values():
            add.call(id)
    for id in c.get("results", {}).values() + c.get("ui", {}).values():
        add.call(id)
    return out

func limits(id: String) -> Dictionary:
    var d: Dictionary = cfg.get("default_limit", {"gap_sec": 0.0, "max_live": 99})
    return cfg.get("limits", {}).get(id, d)

func _rank(id: String) -> int:
    var order: Array = cfg.get("priority", [])
    var i := order.find(id)
    return i if i >= 0 else order.size()

# Cues to play for one batch of sim events (empty while disabled): one per cue, replaced cues
# dropped, highest priority first, at most max_per_batch, each held back by its limits.
func cues(events: Array) -> Array:
    var out: Array = []
    if not enabled or events.is_empty():
        return out
    var cand: Array = []
    var tick := int(events[0].get("tick", 0))
    for e in events:
        var id: String = event_cue(e)
        if id == "" or cand.has(id) or not has_sound(id):
            continue
        cand.append(id)
    var rep: Dictionary = cfg.get("replaces", {})
    for id in cand.duplicate():
        for r in rep.get(id, []):
            cand.erase(r)
    var order: Array = []
    for i in range(cand.size()):
        order.append([_rank(cand[i]), i, cand[i]])
    order.sort()
    var cap := int(cfg.get("max_per_batch", 99))
    for row in order:
        if out.size() >= cap:
            break
        var id: String = row[2]
        if admit(id, tick):
            out.append(id)
    return out

# KES-C-69: whether a cue may start at tick under its limits; records it when it may.
func admit(id: String, tick: int) -> bool:
    var lim := limits(id)
    if tick < int(_gap_until.get(id, -100000)):
        return false
    var live: Array = _live.get(id, []).filter(func(t): return t > tick)
    if live.size() >= int(lim.get("max_live", 99)):
        _live[id] = live
        return false
    _gap_until[id] = tick + roundi(float(lim.get("gap_sec", 0.0)) * hz)
    var s := stream(id)
    live.append(tick + maxi(1, ceili((s.get_length() if s != null else 0.0) * hz)))
    _live[id] = live
    _log(tick, id)
    return true

# The clip a cue plays next: its current variant (sfx.json variants) when it has any that
# sounds, else the cue itself. Does not advance the rotation (voice() does).
func pick(id: String) -> String:
    var vs: Array = cfg.get("variants", {}).get(id, [])
    if vs.is_empty():
        return id
    var n := int(_turn.get(id, 0))
    for k in range(vs.size()):
        var v := str(vs[(n + k) % vs.size()])
        if clips.has(v) or cfg.sounds.has(v):
            return v
    return id

# What the view needs to start a cue: {stream, volume_db, pitch, clip}; advances the cue's
# variant and pitch rotation. volume_db: the sfx volume plus the clip's own gain_db (KES-C-69
# WAVs are levelled already: 0), or clip_volume_db for an old recorded MP3 without one, plus
# the cue's cue_gain_db (KES-C-65).
func voice(id: String) -> Dictionary:
    var clip := pick(id)
    var s := stream(clip)
    var n := int(_turn.get(id, 0))
    _turn[id] = n + 1
    var steps: Array = cfg.get("pitch", {}).get(id, [])
    var gain := 0.0
    if clips.has(clip):
        if clips[clip].has("gain_db"):
            gain = float(clips[clip].gain_db)
        elif s is AudioStreamMP3:
            gain = float(cfg.get("clip_volume_db", 0))
    return {"stream": s, "volume_db": float(cfg.volume_db) + gain + gain_db(id),
        "pitch": float(steps[n % steps.size()]) if not steps.is_empty() else 1.0, "clip": clip}

# KES-C-69: the Sfx and Music buses (sfx.json buses), each feeding Master, with a hard limiter
# on Sfx and on Master so overlapping voices never pass the ceiling. Idempotent.
static func setup_buses(c: Dictionary) -> Dictionary:
    var b: Dictionary = c.get("buses", {})
    var names := {"sfx": str(b.get("sfx", "Master")), "music": str(b.get("music", "Master"))}
    for key in ["sfx", "music"]:
        var nm: String = names[key]
        if AudioServer.get_bus_index(nm) < 0:
            AudioServer.add_bus()
            var i := AudioServer.bus_count - 1
            AudioServer.set_bus_name(i, nm)
            AudioServer.set_bus_send(i, "Master")
    _limit(AudioServer.get_bus_index(names.sfx), b.get("sfx_limit_db", null))
    _limit(AudioServer.get_bus_index("Master"), b.get("master_limit_db", null))
    return names

static func _limit(bus: int, ceiling):
    if bus < 0 or ceiling == null:
        return
    for k in range(AudioServer.get_bus_effect_count(bus)):
        var fx := AudioServer.get_bus_effect(bus, k)
        if fx is AudioEffectHardLimiter:
            fx.ceiling_db = float(ceiling)
            return
    var lim := AudioEffectHardLimiter.new()
    lim.ceiling_db = float(ceiling)
    AudioServer.add_bus_effect(bus, lim)

func result_cue(outcome: String, tick: int) -> String:
    var id: String = cfg.results.get(outcome, "")
    if not enabled or not has_sound(id):
        return ""
    _log(tick, id)
    return id

# Cue of a UI action ("click", "choice", "gold", "draw"), "" when disabled or silent.
func ui_cue(action: String, tick: int) -> String:
    var id := str(cfg.get("ui", {}).get(action, ""))
    if not enabled or not has_sound(id):
        return ""
    _log(tick, id)
    return id

# The looping track for a scene ("stage", "boss", "home"), or null when there is no recorded
# clip for it.
func music(scene: String) -> AudioStream:
    var id := str(cfg.get("music", {}).get(scene, ""))
    if id == "" or not clips.has(id):
        return null
    var s := stream(id)
    return s if clips.has(id) else null

# Extra gain of a scene's track (clip gain_db from tools/elevenlabs.py loop), 0 without one.
func music_gain_db(scene: String) -> float:
    var id := str(cfg.get("music", {}).get(scene, ""))
    return float(clips.get(id, {}).get("gain_db", 0.0))

# KES-C-49: the music scene for a flow overlay: "home" on the map and menu overlays, "boss" in
# a battle once its boss is on the field, "stage" in any other battle, "" (no music) elsewhere
# (the result panel plays its jingle). KES-C-120: a battle in an art theme takes "stage_<theme>"
# / "boss_<theme>" when sfx.json music has that scene (jungle and dungeon stages), else the plain one.
func music_scene(overlay: String, has_boss: bool, theme := "") -> String:
    var by: Dictionary = cfg.get("music_overlays", {})
    if overlay in by.get("battle", []):
        var scene := "boss" if has_boss else "stage"
        return scene + "_" + theme if theme != "" and cfg.get("music", {}).has(scene + "_" + theme) else scene
    if overlay in by.get("home", []):
        return "home"
    return ""

# KES-C-120: the bus gain of a volume level (settings 0..10, sfx.json volume_levels_db; 0 mutes).
static func level_db(c: Dictionary, level: int) -> float:
    var steps: Array = c.get("volume_levels_db", [])
    if steps.is_empty():
        return 0.0
    return float(steps[clampi(level, 0, steps.size() - 1)])

# KES-C-120: the music and sound volumes of 设置 on the Music and Sfx buses (setup_buses names),
# level 0 mutes the bus.
static func set_bus_levels(c: Dictionary, names: Dictionary, music_level: int, sfx_level: int):
    for pair in [[names.get("music", ""), music_level], [names.get("sfx", ""), sfx_level]]:
        var i := AudioServer.get_bus_index(str(pair[0]))
        if i <= 0:          # no bus of its own (Master): leave the master volume alone
            continue
        AudioServer.set_bus_volume_db(i, level_db(c, int(pair[1])))
        AudioServer.set_bus_mute(i, int(pair[1]) <= 0)

func _log(tick: int, id: String):
    played.append([tick, id])
    if played.size() > LOG_MAX:
        played.pop_front()

# Mono samples in [-1, 1]. Segment: {wave, f0, f1 (Hz, exponential sweep), at, sec, gain}.
static func synth(segments: Array, mix_rate: int, attack: float) -> PackedFloat32Array:
    var end := 0.0
    for s in segments:
        end = maxf(end, float(s.at) + float(s.sec))
    var out := PackedFloat32Array()
    out.resize(ceili(end * mix_rate))
    out.fill(0.0)
    for k in range(segments.size()):
        var s: Dictionary = segments[k]
        var start := roundi(float(s.at) * mix_rate)
        var n := roundi(float(s.sec) * mix_rate)
        var f0 := maxf(1.0, float(s.f0))
        var ratio := maxf(1.0, float(s.f1)) / f0
        var rnd := 0x2545F491 + 7919 * k          # fixed noise seed: same bytes every build
        var phase := 0.0
        for i in range(n):
            var t := float(i) / mix_rate
            var u := float(i) / n
            phase += f0 * pow(ratio, u) / mix_rate
            var p := phase - floorf(phase)
            var v := 0.0
            match str(s.wave):
                "sine": v = sin(TAU * p)
                "square": v = 1.0 if p < 0.5 else -1.0
                "triangle": v = 4.0 * absf(p - 0.5) - 1.0
                "saw": v = 2.0 * p - 1.0
                "noise":
                    rnd = (rnd * 1103515245 + 12345) & 0x7FFFFFFF
                    v = float(rnd) / 0x3FFFFFFF - 1.0
            var env := t / attack if t < attack else pow(1.0 - u, 2.0)
            var j := start + i
            if j < out.size():
                out[j] += v * env * float(s.gain)
    for i in range(out.size()):
        out[i] = clampf(out[i], -1.0, 1.0)
    return out

static func pcm16(samples: PackedFloat32Array) -> PackedByteArray:
    var b := PackedByteArray()
    b.resize(samples.size() * 2)
    for i in range(samples.size()):
        b.encode_s16(i * 2, roundi(samples[i] * 32767.0))
    return b

extends RefCounted
# K03d synthesized cue sounds, KES-C-38 recorded clips. A cue plays the ElevenLabs original
# listed in data/audio_clips.json (MP3 shipped as an importer="keep" file, decoded from its
# bytes) when there is one, else the tone built at runtime from data/sfx.json segments (sine /
# square / triangle / saw / noise with a pitch sweep and a short attack then squared fade); a
# cue with neither stays silent. View-only: picks cues from sim events and never feeds back
# into the simulation. The view owns the AudioStreamPlayers.
#
# Cues come from sim events (events, and unit_events for one unit's events, e.g. the boss),
# UI actions (ui: click, choice, gold, draw) and the result panel (results). A sunder in a
# batch replaces that batch's hit; hits within hit_merge_sec of the last played hit merge into
# it (docs/05: 80 ms). KES-C-65: any cue in merge_sec (hurt) merges the same way, so several
# heroes hit together or one after another play one hurt; the view plays the solo cues on a
# player of their own (a new one restarts it, never stacks) at volume + gain_db(cue).
# KES-C-49: music names one looping track per scene (stage, boss, home); a
# track is a QOA AudioStreamWAV resource (.res) cut by tools/elevenlabs.py loop, looping
# sample-accurately, and its clip gain_db evens the tracks out. music_scene() picks the scene
# from the flow overlay (music_overlays) and whether the run has a boss.
const WAVES := ["sine", "square", "triangle", "saw", "noise"]
const LOG_MAX := 256

var cfg: Dictionary
var hz := 60
var enabled := true
var played: Array = []          # [tick, cue] of cues handed to the view, oldest first
var clips := {}                 # cue -> {file, sha256, bytes, sec, loop} from audio_clips.json
var problems: Array = []        # clips that are listed but cannot be used (missing, wrong hash, bad MP3)
var _streams := {}
var _last := {}                 # cue -> tick it last played (merge windows)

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
    if clips.has(id):
        stream(id)              # an unusable clip drops out of clips here
    if clips.has(id):
        return "clip"
    return "synth" if cfg.sounds.has(id) else ""

func has_sound(id: String) -> bool:
    return source(id) != ""

func clear():
    played.clear()
    _last.clear()

# Merge window of a cue in ticks (0: every batch may play it).
func merge_ticks(id: String) -> int:
    var sec := float(cfg.hit_merge_sec) if id == "hit" else float(cfg.get("merge_sec", {}).get(id, 0.0))
    return roundi(sec * hz)

# KES-C-65: extra gain of a cue (cue_gain_db), 0 by default.
func gain_db(id: String) -> float:
    return float(cfg.get("cue_gain_db", {}).get(id, 0.0))

func is_solo(id: String) -> bool:
    return id in cfg.get("solo", [])

func ids() -> Array:
    return cfg.sounds.keys()

func stream(id: String) -> AudioStream:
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
    if path.get_extension() == "res":
        var w = ResourceLoader.load(path, "AudioStreamWAV")
        if not (w is AudioStreamWAV) or w.get_length() <= 0.0 or (bool(c.get("loop", false)) and w.loop_mode == AudioStreamWAV.LOOP_DISABLED):
            problems.append("%s: %s is not a usable AudioStreamWAV" % [id, path])
            return null
        return w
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
    return str(cfg.events.get(t, ""))

# Cues to play for one batch of sim events (empty while disabled).
func cues(events: Array) -> Array:
    var out: Array = []
    if not enabled:
        return out
    var broke := events.any(func(e): return str(e.type) == "sunder")
    for e in events:
        var id: String = event_cue(e)
        if id == "" or out.has(id) or not has_sound(id):
            continue
        if id == "hit" and broke:
            continue
        var w := merge_ticks(id)
        if w > 0:
            if int(e.tick) - int(_last.get(id, -100000)) < w:
                continue
            _last[id] = int(e.tick)
        out.append(id)
        _log(int(e.tick), id)
    return out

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
# (the result panel plays its jingle).
func music_scene(overlay: String, has_boss: bool) -> String:
    var by: Dictionary = cfg.get("music_overlays", {})
    if overlay in by.get("battle", []):
        return "boss" if has_boss else "stage"
    if overlay in by.get("home", []):
        return "home"
    return ""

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

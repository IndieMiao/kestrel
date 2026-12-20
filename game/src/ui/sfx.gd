extends RefCounted
# K03d synthesized cue sounds. Every cue is built at runtime from data/sfx.json tone
# segments (sine / square / triangle / saw / noise with a pitch sweep and a short attack
# then squared fade), so no audio files ship. View-only: picks cues from sim events and
# never feeds back into the simulation. The view owns the AudioStreamPlayers.
#
# Cues: hit (damage), hurt (team_damage), shield_break (sunder), wave_start, victory and
# defeat (result panel). A sunder in a batch replaces that batch's hit; hits within
# hit_merge_sec of the last played hit merge into it (docs/05: 80 ms).
const WAVES := ["sine", "square", "triangle", "saw", "noise"]
const LOG_MAX := 256

var cfg: Dictionary
var hz := 60
var enabled := true
var played: Array = []          # [tick, cue] of cues handed to the view, oldest first
var _streams := {}
var _last_hit := -100000

static func load_cfg(path := "res://data/sfx.json") -> Dictionary:
    var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
    assert(parsed is Dictionary, "cannot parse " + path)
    return parsed

func _init(c: Dictionary = {}, tick_hz := 60):
    cfg = c if not c.is_empty() else load_cfg()
    hz = tick_hz

func clear():
    played.clear()
    _last_hit = -100000

func ids() -> Array:
    return cfg.sounds.keys()

func stream(id: String) -> AudioStreamWAV:
    if not _streams.has(id):
        var s := AudioStreamWAV.new()
        s.format = AudioStreamWAV.FORMAT_16_BITS
        s.mix_rate = int(cfg.mix_rate)
        s.stereo = false
        s.data = pcm16(synth(cfg.sounds[id], int(cfg.mix_rate), float(cfg.attack_sec)))
        _streams[id] = s
    return _streams[id]

# Cues to play for one batch of sim events (empty while disabled).
func cues(events: Array) -> Array:
    var out: Array = []
    if not enabled:
        return out
    var map: Dictionary = cfg.events
    var broke := events.any(func(e): return str(e.type) == "sunder")
    for e in events:
        var id: String = map.get(str(e.type), "")
        if id == "" or out.has(id):
            continue
        if id == "hit":
            if broke or int(e.tick) - _last_hit < roundi(float(cfg.hit_merge_sec) * hz):
                continue
            _last_hit = int(e.tick)
        out.append(id)
        _log(int(e.tick), id)
    return out

func result_cue(outcome: String, tick: int) -> String:
    var id: String = cfg.results.get(outcome, "")
    if not enabled or id == "":
        return ""
    _log(tick, id)
    return id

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

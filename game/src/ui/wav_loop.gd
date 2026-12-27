# KES-C-117: the one place a forward loop over a whole AudioStreamWAV is set.
# Godot's WAV mixer interpolates towards the frame after its position, so near the wrap it reads
# the sample at index loop_end. A loop ending at the frame count (loop_end = frames, 0.6.0) read
# one frame past the sample data at every wrap. On desktop those bytes are usually mapped
# (garbage, inaudible); on Android the allocator ends a large buffer at a guard page, so the audio
# thread died with SIGSEGV each time the 16 s ambient loop wrapped (KES-C-115 device check;
# measured and reproduced on Linux in docs/plans/C-117.md).
# PCM loops get PAD_FRAMES copies of their first frames appended after the loop end: every read
# near the wrap stays inside the data and hears the loop start, so the seam is exact and the loop
# still plays every frame of the clip. Compressed loops (QOA music) end at frames - 1.
extends RefCounted

# Frames appended after a PCM loop's end (the mixer was measured to read 1 frame past it).
const PAD_FRAMES := 32

# Sample frames in the stream's data (exact for PCM, from the length for compressed formats).
static func frames(w: AudioStreamWAV) -> int:
    var bpf := _bytes_per_frame(w)
    if bpf > 0:
        return w.data.size() / bpf
    return roundi(w.get_length() * w.mix_rate)

static func _bytes_per_frame(w: AudioStreamWAV) -> int:
    var ch := 2 if w.stereo else 1
    match w.format:
        AudioStreamWAV.FORMAT_8_BITS:
            return ch
        AudioStreamWAV.FORMAT_16_BITS:
            return 2 * ch
    return 0

# The largest loop_end the mixer can wrap at without reading past the data.
static func last_end(w: AudioStreamWAV) -> int:
    return maxi(0, frames(w) - 1)

# Loop the whole stream forward. PCM: 0 .. frames, with the first PAD_FRAMES frames copied after
# the end; compressed: 0 .. frames - 1. Once per freshly loaded stream (it grows PCM data).
static func loop_whole(w: AudioStreamWAV) -> AudioStreamWAV:
    if w == null:
        return null
    var n := frames(w)
    var bpf := _bytes_per_frame(w)
    w.loop_mode = AudioStreamWAV.LOOP_FORWARD
    w.loop_begin = 0
    if bpf > 0 and n > 0:
        var d := w.data
        d.append_array(d.slice(0, mini(PAD_FRAMES, n) * bpf))
        w.data = d
        w.loop_end = n
    else:
        w.loop_end = maxi(0, n - 1)
    return w

# Pull a looping stream's end (e.g. a .res saved with loop_end = frames) back to frames - 1.
static func clamp_end(w: AudioStreamWAV) -> AudioStreamWAV:
    if w != null and w.loop_mode != AudioStreamWAV.LOOP_DISABLED and w.loop_end > last_end(w):
        w.loop_end = last_end(w)
    return w

# Empty when the stream does not loop or its loop stays inside the data, else why not.
static func problem(w: AudioStreamWAV) -> String:
    if w == null or w.loop_mode == AudioStreamWAV.LOOP_DISABLED:
        return ""
    if w.loop_end > last_end(w):
        return "loop_end %d reads past the data (%d frames, last usable end %d)" % [w.loop_end, frames(w), last_end(w)]
    if w.loop_begin < 0 or w.loop_begin >= w.loop_end:
        return "loop %d..%d is empty" % [w.loop_begin, w.loop_end]
    return ""

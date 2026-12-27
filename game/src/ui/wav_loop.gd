# KES-C-117: the one place a forward loop over a whole AudioStreamWAV is set.
# Godot's WAV mixer reads the frame after the play position to interpolate, so a loop ending at
# the frame count (loop_end = frames) reads one frame past the sample data at every wrap. On
# desktop that byte is usually mapped (garbage, inaudible); on Android the allocator ends a large
# buffer at a guard page, so the audio thread died with SIGSEGV each time the 16 s ambient loop
# wrapped (KES-C-115 device check). The last usable loop end is frames - 1, the same end Godot's
# importer picks for edit/loop_end = -1.
extends RefCounted

# Sample frames in the stream's data (exact for PCM, from the length for compressed formats).
static func frames(w: AudioStreamWAV) -> int:
    var ch := 2 if w.stereo else 1
    match w.format:
        AudioStreamWAV.FORMAT_8_BITS:
            return w.data.size() / ch
        AudioStreamWAV.FORMAT_16_BITS:
            return w.data.size() / (2 * ch)
    return roundi(w.get_length() * w.mix_rate)

# The largest loop_end the mixer can wrap at without reading past the data.
static func last_end(w: AudioStreamWAV) -> int:
    return maxi(0, frames(w) - 1)

# Loop the whole stream forward: 0 .. frames - 1.
static func loop_whole(w: AudioStreamWAV) -> AudioStreamWAV:
    if w == null:
        return null
    w.loop_mode = AudioStreamWAV.LOOP_FORWARD
    w.loop_begin = 0
    w.loop_end = last_end(w)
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

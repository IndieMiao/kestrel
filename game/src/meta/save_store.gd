extends RefCounted
# K06a SaveStore (docs/07 持久化与异常): the versioned profile file under user://save.
#
# File: one header line "KESTREL-SAVE <sha256 of body> <body bytes>", then the body JSON.
# Schema 1 files (docs/07 example) are plain JSON without the header and are migrated.
#
# Commit, in order (SAVE-01):
#   1. write <file>.tmp with the new body (rev + 1), close it;
#   2. read <file>.tmp back and verify header, checksum and rev; otherwise drop it and fail;
#   3. copy the current <file>.sav to <file>.bak (the previous complete version);
#   4. rename <file>.tmp over <file>.sav (atomic replace on one file system).
# KES-C-99: a schema 11 file is converted (Profile.migrate: old gear and scrap into coins) and
# committed at once (migrated_from 11).
# KES-C-101 (design KES-C-94 section 8, C-94#37): a file of an older schema is not read. Opening
# renames it beside the save as <file>.<ext>.old-v<schema> (a number added when that name is
# taken), so it stays on the device and the game never reads it again, and starts a new profile
# with notice "wiped" (the 游戏大改版 box), committed at once so the box shows once.
# A kill at any point leaves at least one complete file: before 2 the old .sav is intact
# and a half written .tmp fails its checksum; after 2 the .tmp is a complete new version.
# Opening reads .sav, .tmp and .bak, keeps the complete ones and takes the highest rev, so
# the state is either the one before the commit or the one after it, never a mix. A
# complete .tmp is promoted (step 3-4 finished). A damaged .sav is moved aside to
# <file>.bad-<n> (never deleted, never silently reset) and the player is told.
#
# dir "" keeps everything in memory (tests, and a profile from a newer build that must not
# be overwritten). fault names a step to stop at without cleaning up, the way a killed
# process would: "tmp_partial" (half the bytes written), "tmp_written", "backup_copied";
# "write_fail" reports a write error (disk full) and takes the normal failure path.
const Profile = preload("res://src/meta/profile.gd")
const CONFIG_PATH := "res://data/save.json"

var cfg: Dictionary
var dir := ""
var fault := ""
var read_only := false    # set when the file on disk is from a newer schema
var last_error := ""
var notes: Array = []     # what open_profile() did, for tests and the STATUS record

static func load_config(path := CONFIG_PATH) -> Dictionary:
    var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
    assert(parsed is Dictionary, "cannot parse " + path)
    return parsed

func _init(save_dir := "", config: Dictionary = {}):
    cfg = config if not config.is_empty() else load_config()
    dir = save_dir

func path(ext: String) -> String:
    return dir.path_join(str(cfg.file) + "." + ext)

func main_path() -> String:
    return path("sav")

# ---- encoding ----

func encode(body: Dictionary) -> String:
    var text := JSON.stringify(body, " ", true)
    return "%s %s %d\n%s" % [cfg.magic, text.sha256_text(), text.to_utf8_buffer().size(), text]

# Returns {ok, body, code, legacy}: code "" | "missing" | "header" | "size" | "checksum" | "json".
func decode(raw: String) -> Dictionary:
    var nl := raw.find("\n")
    var head := raw.substr(0, nl) if nl >= 0 else raw
    if not head.begins_with(str(cfg.magic) + " "):
        # Schema 1: plain JSON, no checksum.
        var old = _parse(raw)
        if old is Dictionary and (old.get("schema") is float) and int(old.schema) < Profile.SCHEMA:
            return {"ok": true, "body": old, "code": "", "legacy": true}
        return {"ok": false, "body": {}, "code": "header", "legacy": false}
    var parts := head.split(" ")
    if parts.size() != 3 or nl < 0:
        return {"ok": false, "body": {}, "code": "header", "legacy": false}
    var text := raw.substr(nl + 1)
    if text.to_utf8_buffer().size() != int(parts[2]):
        return {"ok": false, "body": {}, "code": "size", "legacy": false}
    if text.sha256_text() != parts[1]:
        return {"ok": false, "body": {}, "code": "checksum", "legacy": false}
    var parsed = _parse(text)
    if not (parsed is Dictionary):
        return {"ok": false, "body": {}, "code": "json", "legacy": false}
    return {"ok": true, "body": parsed, "code": "", "legacy": false}

# JSON.parse_string prints an engine error on bad input; a damaged save is expected input.
static func _parse(text: String):
    var j := JSON.new()
    return j.data if j.parse(text) == OK else null

func read_file(p: String) -> Dictionary:
    if not FileAccess.file_exists(p):
        return {"ok": false, "body": {}, "code": "missing", "legacy": false}
    var f := FileAccess.open(p, FileAccess.READ)
    if f == null:
        return {"ok": false, "body": {}, "code": "open", "legacy": false}
    var raw := f.get_as_text()
    f.close()
    return decode(raw)

# ---- load ----

# open_profile returns {body, source, notice, migrated_from}:
#   source "main" | "tmp" | "backup" | "new" | "memory"
#   notice "" | "wiped" (KES-C-101: only files of an older schema, kept aside, new profile) |
#          "recovered" (damaged file, older complete copy used) | "reset" (nothing
#          readable, damaged files kept aside, new profile) | "newer" (file from a newer
#          build, kept untouched, this session is not saved) | "team" (saved team no
#          longer valid, default team used).
# data is Content.load_all(); new_id makes the profile_id of a new or migrated profile.
# repair false only reads (no promote, no quarantine, no write).
func open_profile(data: Dictionary, new_id: Callable, repair := true) -> Dictionary:
    notes = []
    read_only = false
    if dir == "":
        return {"body": Profile.fresh(data, cfg, new_id.call()), "source": "memory", "notice": "", "migrated_from": 0}
    DirAccess.make_dir_recursive_absolute(dir)
    var found := []         # {source, path, body, legacy}
    var damaged := []       # paths that exist but cannot be used
    var old := []           # KES-C-101: files of an older schema {source, path, from}
    var newer := false
    for c in [["main", main_path()], ["tmp", path("tmp")], ["backup", path("bak")]]:
        var r := read_file(c[1])
        if r.code == "missing":
            continue
        if not r.ok:
            notes.append("%s unreadable: %s" % [c[0], r.code])
            damaged.append({"source": c[0], "path": c[1]})
            continue
        var m := Profile.migrate(r.body, data, new_id.call())
        if not m.ok:
            notes.append("%s schema: %s" % [c[0], m.code])
            if m.code == "old":
                old.append({"source": c[0], "path": c[1], "from": int(m.from)})
                continue
            if m.code == "newer":
                newer = true
            else:
                damaged.append({"source": c[0], "path": c[1]})
            continue
        var bad := Profile.check(m.body)
        if bad != "":
            notes.append("%s field: %s" % [c[0], bad])
            damaged.append({"source": c[0], "path": c[1]})
            continue
        found.append({"source": c[0], "path": c[1], "body": Profile.normalize(m.body), "from": int(m.from),
            "legacy": r.legacy})
    if newer:
        # Never overwrite or move a newer build's file; play this session unsaved.
        read_only = true
        return {"body": Profile.fresh(data, cfg, new_id.call()), "source": "memory", "notice": "newer", "migrated_from": 0}
    if repair:
        for o in old:
            _keep_old(o)
    var main_damaged := damaged.any(func(d): return d.source == "main")
    if found.is_empty() and not old.is_empty():
        var fresh := Profile.fresh(data, cfg, new_id.call())
        if repair:
            for d in damaged:
                if d.source == "tmp":
                    DirAccess.remove_absolute(d.path)
                else:
                    _quarantine(d.path)
            var cw := commit(fresh)
            if cw.ok:
                fresh = cw.body
        return {"body": fresh, "source": "new", "notice": "wiped", "migrated_from": int(old[0].from)}
    if found.is_empty():
        # A half written .tmp alone is a first commit killed before it finished (K06b
        # kill test): nothing was ever committed, so it is dropped, not called damage.
        var notice := ""
        var real: Array = damaged.filter(func(d): return d.source != "tmp")
        if repair:
            for d in damaged:
                if d.source == "tmp" and real.is_empty():
                    DirAccess.remove_absolute(d.path)
        if not real.is_empty():
            notice = "reset"
            if repair:
                for d in damaged:
                    _quarantine(d.path)
        var body := Profile.fresh(data, cfg, new_id.call())
        if repair and notice != "":
            var w := commit(body)
            if w.ok:
                body = w.body
        return {"body": body, "source": "new", "notice": notice, "migrated_from": 0}
    found.sort_custom(func(a, b): return int(a.body.rev) > int(b.body.rev) \
        or (int(a.body.rev) == int(b.body.rev) and _rank(a.source) < _rank(b.source)))
    var best: Dictionary = found[0]
    var body: Dictionary = best.body
    notes.append("using %s rev %d" % [best.source, int(body.rev)])
    if repair:
        for d in damaged:
            if d.source == "main" or d.source == "backup":
                _quarantine(d.path)
            else:
                DirAccess.remove_absolute(d.path)     # a half written .tmp is expected after a kill
        if best.source != "main":
            _promote(best)
        if best.source != "tmp" and FileAccess.file_exists(path("tmp")):
            DirAccess.remove_absolute(path("tmp"))
    var notice := "recovered" if main_damaged else ""
    var from := int(best.get("from", Profile.SCHEMA))
    if from < Profile.SCHEMA:
        # KES-C-99: a schema 11 file converted (old gear and scrap into coins) is written back at
        # once, so the conversion happens once and the old file is the .bak of this commit.
        notes.append("converted from schema %d" % from)
        if repair:
            var cw := commit(body)
            if cw.ok:
                body = cw.body
        return {"body": body, "source": best.source, "notice": notice, "migrated_from": from}
    return {"body": body, "source": best.source, "notice": notice, "migrated_from": 0}

# KES-C-101: an older schema's file renamed aside (see the header), never overwritten.
func _keep_old(o: Dictionary):
    var to := "%s.old-v%d" % [o.path, int(o.from)]
    var n := 1
    while FileAccess.file_exists(to):
        n += 1
        to = "%s.old-v%d-%d" % [o.path, int(o.from), n]
    if DirAccess.rename_absolute(o.path, to) == OK:
        notes.append("kept old %s as %s" % [o.path.get_file(), to.get_file()])

static func _rank(source: String) -> int:
    return ["main", "tmp", "backup"].find(source)

# Finishes an interrupted commit (complete .tmp) or restores the backup as the main file.
func _promote(best: Dictionary):
    if best.source == "tmp":
        if FileAccess.file_exists(main_path()) and read_file(main_path()).ok:
            DirAccess.copy_absolute(main_path(), path("bak"))
        DirAccess.rename_absolute(path("tmp"), main_path())
    else:
        DirAccess.copy_absolute(best.path, path("tmp"))
        DirAccess.rename_absolute(path("tmp"), main_path())
    notes.append("promoted " + best.source)

func _quarantine(p: String):
    var n := 1
    while FileAccess.file_exists("%s.bad-%d" % [p, n]):
        n += 1
    DirAccess.rename_absolute(p, "%s.bad-%d" % [p, n])
    notes.append("kept aside %s.bad-%d" % [p.get_file(), n])

# ---- commit ----

# Writes body as the next rev. Returns {ok, body (with the new rev), error}. On failure the
# file on disk is unchanged and the caller keeps its old state.
func commit(body: Dictionary) -> Dictionary:
    var n: Dictionary = body.duplicate(true)
    n.rev = int(body.get("rev", 0)) + 1
    last_error = ""
    if dir == "" or read_only:
        return {"ok": true, "body": n, "error": ""}
    DirAccess.make_dir_recursive_absolute(dir)
    var raw := encode(n)
    var tmp := path("tmp")
    var f := FileAccess.open(tmp, FileAccess.WRITE)
    if f == null:
        return _fail("open " + error_string(FileAccess.get_open_error()))
    if fault == "tmp_partial":
        var bytes := raw.to_utf8_buffer()
        f.store_buffer(bytes.slice(0, bytes.size() / 2))
        f.close()
        return {"ok": false, "body": n, "error": "fault", "crashed": true}
    f.store_string(raw)
    var werr := f.get_error() if fault != "write_fail" else ERR_FILE_CANT_WRITE
    f.close()
    if werr != OK:
        DirAccess.remove_absolute(tmp)
        return _fail("write " + error_string(werr))
    if fault == "tmp_written":
        return {"ok": false, "body": n, "error": "fault", "crashed": true}
    var back := read_file(tmp)
    if not back.ok or int(back.body.get("rev", -1)) != n.rev:
        DirAccess.remove_absolute(tmp)
        return _fail("verify " + str(back.code))
    var main := main_path()
    if FileAccess.file_exists(main):
        var cerr := DirAccess.copy_absolute(main, path("bak"))
        if cerr != OK:
            DirAccess.remove_absolute(tmp)
            return _fail("backup " + error_string(cerr))
    if fault == "backup_copied":
        return {"ok": false, "body": n, "error": "fault", "crashed": true}
    var rerr := DirAccess.rename_absolute(tmp, main)
    if rerr != OK:
        DirAccess.remove_absolute(tmp)
        return _fail("rename " + error_string(rerr))
    return {"ok": true, "body": n, "error": ""}

func _fail(e: String) -> Dictionary:
    last_error = e
    push_warning("save failed: " + e)
    return {"ok": false, "body": {}, "error": e}

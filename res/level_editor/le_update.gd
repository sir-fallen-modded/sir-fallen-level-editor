extends Node
# CUSTOM BUILD: game updates from Frogorian's level server (v0.2.1).
#
# The level select asks the server for the latest release (GET /api/update)
# and, when it is newer than this copy, shows an "Update" button. Updating:
#   1. the release's manifest must be signed with Frogorian's release key (the
#      private half never leaves his PC; PUBLIC_KEY below is the other half),
#      or nothing happens. Whoever runs or breaks into the server can't send
#      code this way.
#   2. every file the release lists is compared with this copy's (SHA-256);
#      only the ones that differ are downloaded, into
#      _update_backups/<release>/incoming/, and each is checked against the
#      manifest. A copy that skipped releases catches up in one go.
#   3. the files about to be replaced or deleted are copied to
#      _update_backups/<release>/old/, then the new ones are put in place and
#      the files the release no longer has are deleted. If anything fails, what
#      was done is undone from the backups.
#   4. le_release.json records the release this copy is now; the game asks to
#      be closed, so Godot loads the new version when the project is opened.
#
# Only runs on a copy run from the project folder in Godot (the "editor"
# feature) and never on Frogorian's own working copy (DEV_COPY.txt there), which is
# newer than any release. Levels, settings and usernames live in user:// and
# are never touched. The release tool is mod-release-tools/ on Frogorian's PC.

const Online = preload("res://level_editor/le_online.gd")

const RECORD := "res://le_release.json"
const DEV_MARK := "res://DEV_COPY.txt"
const BACKUPS := "res://_update_backups"
const FORMAT := 1

const PUBLIC_KEY := """-----BEGIN PUBLIC KEY-----
MIIBojANBgkqhkiG9w0BAQEFAAOCAY8AMIIBigKCAYEAvj3aNHo1X9LcPGTpZ8oO
TZIN0qysMrk/UjfGWi4tkMvV8N+4iEVzS5Ggdn2+23+nuc+8/CjKoJVO5mev5Uo/
21SpHDoW4ODpEb4kjkL9O0YqaRkWM4mPIHekGdSLbt9bIT7VS5Hm7XWQ6pV878eb
ar8svEaG9R+dP5XMwQRuKtNPRqQfmnY58ImY0b5+N8985Z+roH2k8ljNHsRQ4/Sc
ffxmcHIp4IE/Djh4nYnzwaDg8k3vG8Oqrlz0ZkhqTgap7qAvxR54GLsc+qMm57J1
TlYnQPwcAf3aypKNZGlX6MyfvYoDXAfAwdensgfxD/iUtYkiK1W7/5w9DscFKuI/
WOeCEtSvP1BU7OSF12yFGe4I1VCXSg3QoURd1o7EXE/CzkXwggDCenNQn79d9MuW
nRHST5a+qj1GWKzPGrK/zvkoa4gBO7IK7GUBr3ILiBksAfFZTCgelWdf7mtJmRMO
KkFO6pmkx1BZatwV1WPL3ZQ/974qrM8RXawan7Okrq3zAgMBAAE=
-----END PUBLIC KEY-----"""

const GREEN := Color(0.2, 0.62, 0.32)
const SLATE := Color(0.2, 0.23, 0.31)
const GOLD := Color(1.0, 0.82, 0.3)
const RED := Color(0.72, 0.22, 0.22)
const TEXT := Color(0.75, 0.8, 0.9)

# a newer release than this copy is on the server (its label, e.g. "0.2.1")
signal available(label: String)
signal checked    # CUSTOM BUILD (0.3): the server's version is known (Online.server_version)

var ui = null                   # the level select (its _popup / _btn / _lbl)
var manifest: Dictionary = {}   # the verified manifest of the server's release
var _http_check: HTTPRequest
var _http_blob: HTTPRequest
var _state := ""                # "", "hash", "download", "apply", "done"
var _paths: Array = []          # every file of the release, being compared
var _hash_i := 0
var _todo: Array = []           # files to replace or add
var _deletes: Array = []        # files to delete
var _blobs: Array = []          # [sha, size] still to download
var _blob_i := 0
var _bytes_total := 0
var _bytes_done := 0
var _bar: ProgressBar = null
var _msg: Label = null


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(false)
	_http_check = HTTPRequest.new()
	_http_check.timeout = 20.0
	_http_check.request_completed.connect(_on_check_done)
	add_child(_http_check)
	_http_blob = HTTPRequest.new()
	_http_blob.use_threads = true
	_http_blob.request_completed.connect(_on_blob_done)
	add_child(_http_blob)


# Why this copy can't update itself, or "" when it can.
static func blocked() -> String:
	if not OS.has_feature("editor"):
		return "exported"
	if FileAccess.file_exists(ProjectSettings.globalize_path(DEV_MARK)):
		return "dev copy"
	return ""


# What le_release.json says about this copy ({} for a copy from before updates).
static func record() -> Dictionary:
	var p := ProjectSettings.globalize_path(RECORD)
	if not FileAccess.file_exists(p):
		return {}
	var d = JSON.parse_string(FileAccess.get_file_as_string(p))
	return d if d is Dictionary else {}


# This copy's version (CUSTOM BUILD 0.2.4: the game's own EDITOR_VERSION, the
# same number the release tool puts on a release).
static func this_label() -> String:
	return Online.EDITOR_VERSION


func busy() -> bool:
	return _state != "" and _state != "done"


# CUSTOM BUILD (0.2.2): a release can be required (the release tool's
# default; "required" in the signed manifest). Then the update window opens by
# itself as the level select opens, and only Update or Back to game get past
# it: everyone who uses the level editor is on the server's version. When the
# server can't be reached nothing is known, so nothing is blocked.
func required() -> bool:
	return not manifest.is_empty() and bool(manifest.get("required", false))


# Whether Esc must leave the level select's popups alone: an update is
# running or done, or a required one is waiting.
func holds_popup() -> bool:
	return busy() or _state == "done" or required()


func _abs(rel: String) -> String:
	return ProjectSettings.globalize_path("res://" + rel)


func _backup_dir() -> String:
	return ProjectSettings.globalize_path(BACKUPS) + "/%d" % int(manifest.get("release", 0))


# ---- is there an update? ----

func check() -> void:
	# Mod build: updates come from the Sir Fallen Mod Manager, not from here.
	return
	# CUSTOM BUILD (0.3): a copy that can't update itself (Frogorian's working copy)
	# still asks, only to learn the server's version (see _on_check_done)
	var base := Online.base_url(Online.SERVER)
	if base == "":
		return
	_http_check.cancel_request()
	_http_check.request(base + "/api/update", Online.key_headers())


func _on_check_done(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	# nothing published, an older server or no internet: say nothing
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		return
	var data = JSON.parse_string(body.get_string_from_utf8())
	if not (data is Dictionary) or not (data.get("manifest") is String) or not (data.get("sig") is String):
		return
	var m := _verified(str(data["manifest"]), str(data["sig"]))
	if m.is_empty():
		push_warning("Level editor update: the server's update isn't signed with the release key; ignored.")
		return
	# CUSTOM BUILD (0.3): the version on the server decides whether this copy
	# may use online features (Online.online_allowed)
	Online.remember_server_version(str(m.get("version", "")))
	checked.emit()
	if blocked() != "":
		return    # (it isn't offered the update)
	# CUSTOM BUILD (0.2.4): newer means a higher version than this copy's
	# (EDITOR_VERSION). Releases also carry an internal counter ("release"),
	# which copies from before 0.2.4 compared instead.
	# CUSTOM BUILD (0.3): a test copy (release tool "test": le_release.json
	# says so) is offered the real release of its own version too
	var cmp := Online.compare_versions(str(m.get("version", "0")), Online.EDITOR_VERSION)
	if cmp < 0 or (cmp == 0 and not bool(record().get("test", false))):
		return
	manifest = m
	available.emit(str(m.get("version", "?")))
	if required():
		ask()


# The manifest, if it is signed with the release key and well formed; else {}.
func _verified(text: String, sig_b64: String) -> Dictionary:
	var key := CryptoKey.new()
	if key.load_from_string(PUBLIC_KEY, true) != OK:
		return {}
	var sig := Marshalls.base64_to_raw(sig_b64)
	if sig.is_empty():
		return {}
	var crypto := Crypto.new()
	if not crypto.verify(HashingContext.HASH_SHA256, text.sha256_buffer(), sig, key):
		return {}
	var m = JSON.parse_string(text)
	if not (m is Dictionary) or int(m.get("format", 0)) != FORMAT or not (m.get("files") is Dictionary):
		return {}
	for p in m["files"].keys():
		var f = m["files"][p]
		if not _safe(str(p)) or not (f is Dictionary) or str(f.get("sha", "")).length() != 64:
			return {}
	if not (m.get("removed", []) is Array):
		return {}
	return m


# A path the updater may write or delete: inside the project, and not the
# updater's own record, backups or Godot's cache.
func _safe(rel: String) -> bool:
	if rel == "" or rel.begins_with("/") or rel.contains("\\") or rel.contains(":"):
		return false
	var parts := rel.split("/")
	for p in parts:
		if p == "" or p == "." or p == "..":
			return false
	if parts[0] in [".godot", "_update_backups", ".git"]:
		return false
	return not (rel in ["le_release.json", "DEV_COPY.txt"])


# ---- the update window ----

func ask() -> void:
	if manifest.is_empty() or busy():
		return
	var vb: VBoxContainer = ui._popup(GOLD)
	_widen(vb)
	var have := this_label()
	var label := str(manifest.get("version", "?"))
	if required():
		ui._popup_text(vb, "A new version is available: %s" % label,
			("This copy is %s. " % have if have != "" else "") + "Update to keep using the level editor and public levels. Only the files that changed are downloaded; your levels, settings and username aren't touched.")
	else:
		ui._popup_text(vb, "Update to %s" % label,
			("This copy is %s. " % have if have != "" else "") + "Only the files that changed are downloaded. Your levels, settings and username aren't touched.")
	var notes := str(manifest.get("notes", "")).strip_edges()
	if notes != "":
		var sc := ScrollContainer.new()
		sc.custom_minimum_size = Vector2(0, 260)
		sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		vb.add_child(sc)
		var nl: Label = ui._lbl(_tidy(notes), 16, TEXT)
		nl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sc.add_child(nl)
	var tip: Label = ui._lbl("Close any other copies of the game first. After updating, the game asks to be closed so the new version loads.", 16, TEXT)
	tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(tip)
	if not required():
		ui._popup_buttons(vb, "Update", _begin, GREEN)
		return
	# required: no Cancel (and no Esc, see holds_popup); the rest of the game
	# stays open through Back to game
	var hb := HBoxContainer.new()
	hb.alignment = BoxContainer.ALIGNMENT_CENTER
	hb.add_theme_constant_override("separation", 20)
	vb.add_child(hb)
	var back: Button = ui._btn("Back to game", _go_back, SLATE)
	_back_btn = back
	back.custom_minimum_size = Vector2(190, 48)
	hb.add_child(back)
	var go: Button = ui._btn("Update", _begin, GREEN)
	go.custom_minimum_size = Vector2(190, 48)
	hb.add_child(go)


# The CHANGELOG section as plain text for the window: no markdown marks, the
# lines it wraps at 78 characters joined again (the label wraps them to fit),
# and a blank line before each heading.
func _tidy(notes: String) -> String:
	var out: Array = []
	for raw in notes.split("\n"):
		var l: String = str(raw).replace("**", "").replace("`", "")
		if l.strip_edges() == "":
			continue
		if l.begins_with("### "):
			if not out.is_empty():
				out.append("")
			out.append(l.substr(4))
		elif l.begins_with("  ") and not out.is_empty() and str(out[out.size() - 1]) != "":
			out[out.size() - 1] = str(out[out.size() - 1]) + " " + l.strip_edges()
		else:
			out.append(l)
	return "\n".join(PackedStringArray(out))


func _widen(vb: VBoxContainer) -> void:

	var panel := vb.get_parent() as Control
	if panel != null:
		panel.offset_left = -420
		panel.offset_right = 420
		panel.offset_top = -300
		panel.offset_bottom = 300


func _progress(head: String, can_cancel: bool) -> void:
	var vb: VBoxContainer = ui._popup(GREEN)
	ui._popup_text(vb, head, "")
	_bar = ProgressBar.new()
	_bar.min_value = 0.0
	_bar.max_value = 100.0
	_bar.custom_minimum_size = Vector2(0, 28)
	vb.add_child(_bar)
	_msg = ui._lbl("", 16, TEXT)
	_msg.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_msg.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(_msg)
	if can_cancel:
		var cancel: Button = ui._btn("Cancel", _cancel, SLATE)
		cancel.custom_minimum_size = Vector2(160, 44)
		cancel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		vb.add_child(cancel)


func _cancel() -> void:
	_http_blob.cancel_request()
	_state = ""
	set_process(false)
	ui._close_confirm()
	# what already downloaded stays in incoming/, so trying again goes on from there
	if required():
		ask()


func _fail(why: String) -> void:
	_http_blob.cancel_request()
	_state = ""
	set_process(false)
	var vb: VBoxContainer = ui._popup(RED)
	ui._popup_text(vb, "Update failed", why)
	var ok: Button = ui._btn("OK", _after_fail, SLATE)
	ok.custom_minimum_size = Vector2(170, 48)
	ok.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	vb.add_child(ok)


var _back_btn: Button = null


func _go_back() -> void:
	if _back_btn != null and is_instance_valid(_back_btn):
		_back_btn.text = "Loading..."
		_back_btn.disabled = true
	ui._on_back()


func _after_fail() -> void:
	ui._close_confirm()
	if required():
		ask()


# ---- 1: compare this copy's files with the release ----


func _begin() -> void:
	_paths = manifest["files"].keys()
	_paths.sort()
	_hash_i = 0
	_todo = []
	_deletes = []
	_state = "hash"
	_progress("Checking your files", true)
	set_process(true)


func _process(_delta: float) -> void:
	if _state == "hash":
		_hash_step()
	elif _state == "download":
		_show_download()


func _hash_step() -> void:
	var t0 := Time.get_ticks_msec()
	while _hash_i < _paths.size() and Time.get_ticks_msec() - t0 < 12:
		var rel: String = _paths[_hash_i]
		var p := _abs(rel)
		if not FileAccess.file_exists(p) or FileAccess.get_sha256(p) != str(manifest["files"][rel]["sha"]):
			_todo.append(rel)
		_hash_i += 1
	if _bar != null and is_instance_valid(_bar):
		_bar.value = 100.0 * float(_hash_i) / float(maxi(1, _paths.size()))
		_msg.text = "%d of %d files" % [_hash_i, _paths.size()]
	if _hash_i < _paths.size():
		return
	# what to delete: files an older release had that this one doesn't
	var gone := {}
	for rel in manifest.get("removed", []):
		gone[str(rel)] = true
	for rel in record().get("files", []):
		gone[str(rel)] = true
	for rel in gone.keys():
		if not manifest["files"].has(rel) and _safe(rel) and FileAccess.file_exists(_abs(rel)):
			_deletes.append(rel)
	_start_download()


# ---- 2: download what differs ----

func _start_download() -> void:
	var seen := {}
	_blobs = []
	_bytes_total = 0
	_bytes_done = 0
	var inc := _backup_dir() + "/incoming"
	DirAccess.make_dir_recursive_absolute(inc)
	# Godot must not import (or run) anything in the backups
	var ignore := ProjectSettings.globalize_path(BACKUPS) + "/.gdignore"
	if not FileAccess.file_exists(ignore):
		var f := FileAccess.open(ignore, FileAccess.WRITE)
		if f != null:
			f.store_string("Backups and downloads of the game updater; Godot leaves this folder alone.\n")
			f.close()
	for rel in _todo:
		var sha := str(manifest["files"][rel]["sha"])
		if seen.has(sha):
			continue
		seen[sha] = true
		var size := int(manifest["files"][rel].get("size", 0))
		var have := inc + "/" + sha
		# downloaded by an earlier try that was cancelled
		if FileAccess.file_exists(have) and FileAccess.get_sha256(have) == sha:
			continue
		_blobs.append([sha, size])
		_bytes_total += size
	_blob_i = 0
	_state = "download"
	_next_blob()


func _next_blob() -> void:
	if _state != "download":
		return
	if _blob_i >= _blobs.size():
		_state = "apply"
		_progress("Installing the update", false)
		_msg.text = "Don't close the game."
		_bar.value = 100.0
		# a frame for the window to show before the (blocking) copying
		get_tree().create_timer(0.1, true).timeout.connect(_apply)
		return
	var sha: String = _blobs[_blob_i][0]
	_http_blob.download_file = _backup_dir() + "/incoming/" + sha + ".part"
	var err := _http_blob.request(Online.base_url(Online.SERVER) + "/api/update/blob/" + sha, Online.key_headers())
	if err != OK:
		_fail("Couldn't reach the level server (error %d). Try again later." % err)


func _show_download() -> void:
	if _bar == null or not is_instance_valid(_bar):
		return
	var got: int = _bytes_done + maxi(0, _http_blob.get_downloaded_bytes())
	_bar.value = 100.0 * float(got) / float(maxi(1, _bytes_total))
	_msg.text = "File %d of %d   (%.1f of %.1f MB)" % [mini(_blob_i + 1, _blobs.size()), _blobs.size(), got / 1048576.0, _bytes_total / 1048576.0]



func _on_blob_done(result: int, code: int, _headers: PackedStringArray, _body: PackedByteArray) -> void:
	if _state != "download":
		return
	var sha: String = _blobs[_blob_i][0]
	var part := _backup_dir() + "/incoming/" + sha + ".part"
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		DirAccess.remove_absolute(part)
		_fail("A file didn't download (%s). Try again: what already downloaded is kept." % ("error %d" % result if result != HTTPRequest.RESULT_SUCCESS else "the server answered %d" % code))
		return
	if FileAccess.get_sha256(part) != sha:
		DirAccess.remove_absolute(part)
		_fail("A downloaded file didn't match the update, so nothing was changed. Try again.")
		return
	DirAccess.remove_absolute(part.trim_suffix(".part"))   # a damaged leftover from an earlier try
	DirAccess.rename_absolute(part, part.trim_suffix(".part"))
	_bytes_done += int(_blobs[_blob_i][1])
	_blob_i += 1
	_next_blob()


# ---- 3: put it in place ----

func _apply() -> void:
	if _state != "apply":
		return
	var inc := _backup_dir() + "/incoming/"
	var old := _backup_dir() + "/old/"
	var done: Array = []      # [path, backup or ""], in the order they were done
	var problem := ""
	for rel in _todo:
		var dst := _abs(rel)
		var sha := str(manifest["files"][rel]["sha"])
		var bak := ""
		if FileAccess.file_exists(dst):
			bak = old + rel
			DirAccess.make_dir_recursive_absolute(bak.get_base_dir())
			if DirAccess.copy_absolute(dst, bak) != OK:
				problem = "couldn't back up " + rel
				break
		DirAccess.make_dir_recursive_absolute(dst.get_base_dir())
		var err := DirAccess.copy_absolute(inc + sha, dst)
		done.append([dst, bak])
		if err != OK or FileAccess.get_sha256(dst) != sha:
			problem = "couldn't write " + rel + " (is it open in another program?)"
			break
	if problem == "":
		for rel in _deletes:
			var dst := _abs(rel)
			var bak: String = old + rel
			DirAccess.make_dir_recursive_absolute(bak.get_base_dir())
			if DirAccess.copy_absolute(dst, bak) != OK:
				problem = "couldn't back up " + rel
				break
			if DirAccess.remove_absolute(dst) != OK:
				problem = "couldn't delete " + rel
				break
			done.append([dst, bak])
	if problem == "" and not _write_record():
		problem = "couldn't write le_release.json"
	if problem != "":
		_undo(done)
		_fail("The update %s, so everything was put back the way it was. Close other programs that might have the game's files open and try again." % problem)
		return
	_clear_incoming()
	_state = "done"
	set_process(false)
	var vb: VBoxContainer = ui._popup(GREEN)
	ui._popup_text(vb, "Updated to %s" % str(manifest.get("version", "?")),
		"Close the game, then close Godot and open the project again, so the new version loads. (The old files are in _update_backups.)")
	var q: Button = ui._btn("Close the game", _quit, GREEN)
	q.custom_minimum_size = Vector2(220, 48)
	q.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	vb.add_child(q)


func _undo(done: Array) -> void:
	for i in range(done.size() - 1, -1, -1):
		var dst: String = done[i][0]
		var bak: String = done[i][1]
		if bak != "":
			DirAccess.copy_absolute(bak, dst)
		else:
			DirAccess.remove_absolute(dst)


func _write_record() -> bool:
	var files: Array = manifest["files"].keys()
	files.sort()
	var rec := {
		"version": manifest.get("version", ""),
		"label": manifest.get("version", ""),
		"release": int(manifest.get("release", 0)),
		"files": files,
	}
	var f := FileAccess.open(ProjectSettings.globalize_path(RECORD), FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(rec, " "))
	f.close()
	return true


func _clear_incoming() -> void:
	var inc := _backup_dir() + "/incoming"
	var d := DirAccess.open(inc)
	if d == null:
		return
	for n in d.get_files():
		DirAccess.remove_absolute(inc + "/" + n)
	DirAccess.remove_absolute(inc)


func _quit() -> void:
	get_tree().quit()

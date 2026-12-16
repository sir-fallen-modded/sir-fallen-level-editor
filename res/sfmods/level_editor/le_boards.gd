extends Node
## Level Editor: leaderboards of levels made with the editor (autoload
## SFLevelEditorBoards). Mod API's GlobalSteam extension hands every board this
## claims to here, so none of them ever reaches Steam:
##
##   custom_dl_<id>...  a level from the level server: its board is on the
##                      server, by level-editor username (as in the standalone
##                      editor; the code is its steam.gd's _le_* part)
##   any other custom_  your own levels: best time per board, on this PC
##                      (user://local_scores.json, the standalone's file)
##
## A run with the TAS, practice mode or dev mode on at ANY point since the level
## loaded is never sent to the server (ModAPI.run_assisted()).

const LeOnline = preload("res://level_editor/le_online.gd")
const LOCAL_PATH := "user://local_scores.json"

var _posting := {}       # board -> true while a time is being sent
var _after_post := {}    # board -> reads waiting for that send to land
var _local := {}


func _ready() -> void:
	ModAPI.register_board_provider(self)
	# Public version: the pause menu's "Level Editor" button (SPEC 3.6). Mod API's
	# pause menu link has the way in (_on_level_editor_button_pressed), which
	# closes the pause menu itself.
	ModAPI.add_pause_button("level_editor", "Level Editor", _open_level_editor, 1)
	_load_local()


func _open_level_editor(menu) -> void:
	if menu != null and menu.has_method("_on_level_editor_button_pressed"):
		menu._on_level_editor_button_pressed()


func claims(board: String) -> bool:
	return board.begins_with("custom")


func _server_board(board: String) -> bool:
	return LeOnline.is_server_board(board)


func _gs():
	return get_node("/root/GlobalSteam")


func _me() -> int:
	return int(_gs().get("logged_in_id"))


# --- what Mod API's GlobalSteam extension calls ---------------------------------

func request_board(board: String) -> void:
	if _server_board(board):
		_get(board, "board")
	else:
		_emit.call_deferred(board, "board", _local_rows(board))


func download(board: String) -> void:
	if _server_board(board):
		_get(board, "results")
	else:
		_emit.call_deferred(board, "results", _local_rows(board))


func upload(board: String, ms: int) -> void:
	_add_local(board, ms)
	if _server_board(board):
		_post(board, ms)


# --- level server --------------------------------------------------------------

func _get(board: String, kind: String) -> void:
	if _posting.has(board):
		var waiting: Array = _after_post.get(board, [])
		waiting.append(kind)
		_after_post[board] = waiting
		return
	var cfg: Dictionary = LeOnline.load_cfg()
	var base: String = LeOnline.base_url(str(cfg.get("server", "")))
	if base == "":
		_emit.call_deferred(board, kind, [])
		return
	var h := HTTPRequest.new()
	h.timeout = 15.0
	add_child(h)
	h.request_completed.connect(_got.bind(h, board, kind, str(cfg.get("username", ""))))
	if h.request(base + "/api/scores/" + board.uri_encode(), LeOnline.key_headers()) != OK:
		h.queue_free()
		_emit.call_deferred(board, kind, [])


func _got(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray, h: Node, board: String, kind: String, me_name: String) -> void:
	h.queue_free()
	var rows := []
	if result == HTTPRequest.RESULT_SUCCESS and code == 200:
		var data = JSON.parse_string(body.get_string_from_utf8())
		if data is Dictionary and data.get("scores") is Array:
			var next_id := 1
			var rank := 0
			for r in data["scores"]:
				if not (r is Dictionary):
					continue
				rank += 1
				var pname := str(r.get("name", "?"))
				# Your own row gets your Steam id, so the leaderboard's "this is
				# you" highlight works; everyone else gets a small made-up id
				# with their username registered for it.
				var sid := _me()
				if me_name == "" or pname != me_name:
					sid = next_id
					next_id += 1
					ModAPI.register_name(sid, pname)
				rows.append({"score": int(r.get("ms", 0)), "steam_id": sid, "details": [], "global_rank": rank})
	_emit(board, kind, rows)


func _post(board: String, ms: int) -> void:
	if ModAPI.run_assisted():
		print("[LevelEditor] not sending %s: TAS, practice or teleport mode was on in this run" % board)
		return
	var cfg: Dictionary = LeOnline.load_cfg()
	var base: String = LeOnline.base_url(str(cfg.get("server", "")))
	if base == "" or not LeOnline.has_username(cfg):
		return
	var h := HTTPRequest.new()
	h.timeout = 15.0
	add_child(h)
	_posting[board] = true
	h.request_completed.connect(_posted.bind(h, board))
	if h.request(base + "/api/scores", LeOnline.auth_headers(cfg), HTTPClient.METHOD_POST, JSON.stringify({"board": board, "ms": ms})) != OK:
		h.queue_free()
		_posting.erase(board)


func _posted(_result: int, _code: int, _headers: PackedStringArray, _body: PackedByteArray, h: Node, board: String) -> void:
	h.queue_free()
	_posting.erase(board)
	var waiting: Array = _after_post.get(board, [])
	_after_post.erase(board)
	for kind in waiting:
		_get(board, str(kind))


func _emit(board: String, kind: String, rows: Array) -> void:
	var gs = _gs()
	if kind == "board":
		gs.board_result.emit(board, rows)
	else:
		gs.received_results.emit(rows)


# --- this PC ------------------------------------------------------------------

func _local_rows(board: String) -> Array:
	var rows := []
	var rank := 0
	for e in _local.get(board, []):
		if not (e is Dictionary):
			continue
		rank += 1
		rows.append({"score": int(e.get("time_ms", 0)), "steam_id": _me(), "details": [], "global_rank": rank})
	return rows


func _add_local(board: String, ms: int) -> void:
	var list: Array = _local.get(board, [])
	var who := "me"
	for e in list:
		if e is Dictionary and str(e.get("name", "")) in [who, "Player"]:
			if ms < int(e.get("time_ms", 999999999)):
				e["time_ms"] = ms
				e["date"] = Time.get_date_string_from_system()
				_save_local()
			return
	list.append({"name": who, "time_ms": ms, "date": Time.get_date_string_from_system()})
	list.sort_custom(func(a, b): return int(a.get("time_ms", 0)) < int(b.get("time_ms", 0)))
	_local[board] = list
	_save_local()


func _load_local() -> void:
	if not FileAccess.file_exists(LOCAL_PATH):
		return
	var data = JSON.parse_string(FileAccess.get_file_as_string(LOCAL_PATH))
	if data is Dictionary:
		_local = data


func _save_local() -> void:
	var f := FileAccess.open(LOCAL_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(_local, "\t"))
		f.close()

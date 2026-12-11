extends Control
# CUSTOM BUILD: level select screen for the level editor.
#
# Its own full screen (pause menu -> Level Editor lands here): a card per level
# with a screenshot, Play and Edit, tabs (CUSTOM BUILD 0.3.1: My levels, Art Studio,
# Main game levels, Online), and
# your knight in the bottom corner with a button that opens the game's wardrobe.
#
# Names come from le_thumbs.gd, which reads the .tscn files as text. A level's
# screenshot is taken once, from a script-less preview of it in a hidden
# viewport (so no level script runs), and cached until the level file changes.

const Thumbs = preload("res://level_editor/le_thumbs.gd")
const Online = preload("res://level_editor/le_online.gd")
const Updater = preload("res://level_editor/le_update.gd")   # CUSTOM BUILD: game updates (0.2.1)
const LEVEL_DIR := "user://le_levels/"
const GAME_DIR := "res://levels"
const EDITOR_SCENE := "res://level_editor/level_editor.tscn"
const EDITOR_SCRIPT := "res://level_editor/level_editor.gd"
const HOME_SCENE := "res://levels/level_1.tscn"
const WARDROBE_SCENE := "res://ui/wardrobe.tscn"
const COSMETICS := "res://cosmetic_resources/cosmetics.tres"
const CARD_W := 340.0
const SHOT_H := 191.0
const GREEN := Color(0.2, 0.62, 0.32)
const BLUE := Color(0.2, 0.42, 0.78)
const RED := Color(0.72, 0.22, 0.22)
const GOLD := Color(1.0, 0.82, 0.3)
const SLATE := Color(0.2, 0.23, 0.31)

var tab := 0                    # TAB_*: 0 = my levels, 1 = main game levels, 2 = online, 3 = Art Studio
# CUSTOM BUILD (0.3.1): the tabs, by number, and their order in the bar
const TAB_MINE := 0
const TAB_GAME := 1
const TAB_ONLINE := 2
const TAB_ART := 3
const TAB_NAMES := ["My levels", "Main game levels", "Online", "Art Studio"]
const TAB_ORDER := [TAB_MINE, TAB_ART, TAB_GAME, TAB_ONLINE]
const TAB_SEARCH := ["search my levels", "search the main game's levels", "search online levels or makers", "search my art"]
const Studio = preload("res://level_editor/le_art_studio.gd")
var grid_scroll: ScrollContainer
var body_box: VBoxContainer
var studio = null               # le_art_studio.gd, made the first time its tab opens
var folder := ""                # open folder: one of yours, or a base-game group ("" = none)
var tab_btns: Array = []
var grid: GridContainer
var search: LineEdit
var info_lbl: Label
var skin_rect: TextureRect
var skin_lbl: Label
var user_lbl: Label
var user_btn: Button
var back_btn: Button
var wd_root: Control = null
var wardrobe: Control = null
var _queue: Array = []          # [scene path, TextureRect] screenshots still to take
var _busy := false
var _gap := 0.0
var _hud_was_hidden := false
var confirm_root: Control = null  # the "Delete this level?" box, while it is open
var _dest := ""                 # where "Back to game" goes; loaded in the background
var _dest_threaded := false     # _dest is being loaded on another thread
var _leaving := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().paused = false
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	Input.set_default_cursor_shape(Input.CURSOR_ARROW)
	GlobalTimer.timer_on = false
	_hud_was_hidden = SFCore.hud_hidden
	Engine.set_meta("le_playtest", "")
	Engine.set_meta("le_untitled", false)
	Thumbs.migrate_old_levels()
	_build()
	# coming back from a public level opens the Online tab again
	var start_tab := int(Engine.get_meta("le_select_tab")) if Engine.has_meta("le_select_tab") else 0
	Engine.set_meta("le_select_tab", 0)
	_set_tab(start_tab)
	_refresh_skin()
	_refresh_user()
	# The shared list is fetched as the screen opens, ready for the Browse tab.
	if _base() != "":
		_refresh_online()
	# CUSTOM BUILD: is there a newer release of the game on the server? (the
	# Update button in the header shows when there is; see le_update.gd)
	_updater = Updater.new()
	_updater.ui = self
	_updater.available.connect(_on_update_available)
	_updater.checked.connect(_on_server_checked)
	add_child(_updater)
	_updater.check()
	# "Back to game" used to load the whole tower when pressed. Start loading it
	# now, on another thread, so it is ready (or nearly) by the time it is wanted.
	_dest = str(Engine.get_meta("le_return", ""))
	if _dest == "" or not ResourceLoader.exists(_dest) or _dest.get_file().begins_with("_"):
		_dest = HOME_SCENE
	# Not for your own levels (small, quick to load), and never while the same
	# file is also loaded on the main thread: see _load_level.
	if not _dest.begins_with("user://"):
		_dest_threaded = ResourceLoader.load_threaded_request(_dest) == OK


func _exit_tree() -> void:
	SFCore.hud_hidden = _hud_was_hidden


func _process(delta: float) -> void:
	SFCore.hud_hidden = true
	_update_dl_progress()
	if _leaving and _busy:
		return
	if _leaving:
		if not _dest_threaded:
			_leaving = false
			get_tree().paused = false
			get_tree().change_scene_to_file(_dest)
			return
		var st := ResourceLoader.load_threaded_get_status(_dest)
		if st == ResourceLoader.THREAD_LOAD_LOADED:
			_leaving = false
			var ps = ResourceLoader.load_threaded_get(_dest)
			get_tree().paused = false
			if ps is PackedScene:
				get_tree().change_scene_to_packed(ps)
			else:
				get_tree().change_scene_to_file(_dest)
		elif st != ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			_leaving = false
			get_tree().paused = false
			get_tree().change_scene_to_file(_dest)
		return
	# One screenshot at a time, with a breather between, so the screen stays usable.
	_gap -= delta
	if not _busy and _gap <= 0.0 and not _queue.is_empty():
		_run_job(_queue.pop_front())


func _input(event) -> void:
	if confirm_root != null and event.is_action_pressed("pause"):
		get_viewport().set_input_as_handled()
		# CUSTOM BUILD: the game update's windows close only through their buttons
		if _updater != null and _updater.holds_popup():
			return
		# Esc on the download box cancels the download, not just the box
		if _dl_bar != null and is_instance_valid(_dl_bar):
			_cancel_download()
		elif not _details_e.is_empty():
			_close_social()    # CUSTOM BUILD (0.3.1): a level's details window
		else:
			_close_confirm()
		return
	if wd_root != null and wd_root.visible and event.is_action_pressed("pause"):
		get_viewport().set_input_as_handled()
		_close_wardrobe()


# =====================================================================
# UI
# =====================================================================

func _place(c: Control, al: float, at: float, ar: float, ab: float, ol: float, ot: float, o_r: float, ob: float) -> void:
	c.anchor_left = al
	c.anchor_top = at
	c.anchor_right = ar
	c.anchor_bottom = ab
	c.offset_left = ol
	c.offset_top = ot
	c.offset_right = o_r
	c.offset_bottom = ob


func _flat(col: Color, radius: int, border: Color, bw: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.set_corner_radius_all(radius)
	sb.set_border_width_all(bw)
	sb.border_color = border
	# Light specks showed on rounded corners: the anti-aliased edge of a
	# see-through border, after the game scales its 1920x1080 picture to the
	# window. Borders are mixed into an opaque colour and corners drawn hard.
	if border.a < 1.0:
		sb.border_color = col.lerp(Color(border.r, border.g, border.b, 1.0), border.a)
	sb.anti_aliasing = false
	sb.set_content_margin_all(8)
	sb.corner_detail = 12
	return sb


# A solid, coloured button: lighter under the mouse, darker when pressed.
func _paint(b: Button, col: Color) -> void:
	b.add_theme_stylebox_override("normal", _flat(col, 8, Color(0, 0, 0, 0), 0))
	b.add_theme_stylebox_override("hover", _flat(col.lightened(0.18), 8, Color(1, 1, 1, 0.5), 2))
	b.add_theme_stylebox_override("pressed", _flat(col.darkened(0.2), 8, GOLD, 2))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	for nm in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color"]:
		b.add_theme_color_override(nm, Color(1, 1, 1))


func _btn(text: String, cb: Callable, col := SLATE) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(cb)
	_paint(b, col)
	return b


func _lbl(text: String, size: int, color := Color(0.85, 0.9, 1.0)) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _build() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 150    # above every game overlay; see level_editor.gd
	add_child(layer)
	var root := Control.new()
	_place(root, 0, 0, 1, 1, 0, 0, 0, 0)
	var th := Theme.new()
	th.default_font_size = 20
	# Square-cornered, opaque boxes in place of the engine's rounded ones (see _flat).
	th.set_stylebox("normal", "LineEdit", _flat(Color(0.05, 0.06, 0.09), 6, Color(0.25, 0.28, 0.36), 1))
	th.set_stylebox("focus", "LineEdit", _flat(Color(0.05, 0.06, 0.09), 6, GOLD, 1))
	th.set_stylebox("panel", "PanelContainer", _flat(Color(0.1, 0.12, 0.18), 8, Color(0, 0, 0, 0), 0))
	th.set_stylebox("panel", "PopupMenu", _flat(Color(0.1, 0.12, 0.18), 4, Color(0.3, 0.33, 0.42), 1))
	th.set_stylebox("panel", "TooltipPanel", _flat(Color(0.1, 0.12, 0.18), 4, Color(0.3, 0.33, 0.42), 1))
	root.theme = th
	layer.add_child(root)
	var bg := ColorRect.new()
	bg.color = Color(0.055, 0.065, 0.1)
	_place(bg, 0, 0, 1, 1, 0, 0, 0, 0)
	root.add_child(bg)

	# ---- header: title, tabs, search, back ----
	var head := PanelContainer.new()
	_place(head, 0, 0, 1, 0, 0, 0, 0, 84)
	var hs := _flat(Color(0.1, 0.12, 0.2), 0, GOLD, 0)
	hs.border_width_bottom = 3
	hs.set_content_margin_all(14)
	head.add_theme_stylebox_override("panel", hs)
	root.add_child(head)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 12)
	head.add_child(top)
	top.add_child(_lbl("LEVEL EDITOR", 34, GOLD))
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(24, 0)
	top.add_child(gap)
	# CUSTOM BUILD (0.3.1): your things first, then everyone's; "Base game"
	# is "Main game levels" and "Browse" is "Online". tab_btns is by tab
	# number (TAB_*), not by place in the bar.
	tab_btns.resize(TAB_NAMES.size())
	for i in TAB_ORDER:
		var tb := _btn(str(TAB_NAMES[i]), _set_tab.bind(i))
		_tab_look(tb)
		tb.custom_minimum_size = Vector2(170, 0)
		tab_btns[i] = tb
		top.add_child(tb)
	search = LineEdit.new()
	search.placeholder_text = "search levels"
	search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	search.text_changed.connect(_on_search)
	top.add_child(search)
	# CUSTOM BUILD: shown when a newer release of the game is on the server
	update_btn = _btn("Update", _on_update_pressed, GREEN)
	update_btn.custom_minimum_size = Vector2(190, 0)
	update_btn.visible = false
	top.add_child(update_btn)
	back_btn = _btn("Back to game", _on_back)
	back_btn.custom_minimum_size = Vector2(190, 0)
	top.add_child(back_btn)

	# ---- cards ----
	var body := VBoxContainer.new()
	_place(body, 0, 0, 1, 1, 24, 104, -24, -108)
	body.add_theme_constant_override("separation", 12)
	root.add_child(body)
	_build_browse_bar(body)
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	body.add_child(sc)
	grid_scroll = sc
	body_box = body
	grid = GridContainer.new()
	grid.columns = 5
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 14)
	sc.add_child(grid)

	# ---- bottom corner: your knight ----
	var skin := PanelContainer.new()
	# as wide as its contents (the username), no wider
	_place(skin, 0, 1, 0, 1, 24, -108, 24, -16)
	skin.add_theme_stylebox_override("panel", _flat(Color(0.1, 0.12, 0.2), 10, Color(1, 1, 1, 0.12), 1))
	root.add_child(skin)
	var sh := HBoxContainer.new()
	sh.add_theme_constant_override("separation", 10)
	skin.add_child(sh)
	skin_rect = TextureRect.new()
	skin_rect.custom_minimum_size = Vector2(60, 60)
	skin_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	skin_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	skin_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	sh.add_child(skin_rect)
	var names_box := VBoxContainer.new()
	names_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	names_box.alignment = BoxContainer.ALIGNMENT_CENTER
	sh.add_child(names_box)
	user_lbl = _lbl("", 22, GOLD)
	names_box.add_child(user_lbl)
	skin_lbl = _lbl("", 17, Color(0.8, 0.85, 0.95))
	skin_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	names_box.add_child(skin_lbl)
	user_btn = _btn("Set username", _ask_username.bind(Callable()), GREEN)
	user_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sh.add_child(user_btn)
	var cs := _btn("Change skin", _open_wardrobe, BLUE)
	cs.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sh.add_child(cs)
	info_lbl = _lbl("", 18, Color(1, 0.6, 0.5))
	_place(info_lbl, 0, 1, 1, 1, 560, -108, -24, -16)
	# messages start just right of the knight box, however wide its name makes it
	skin.resized.connect(func(): info_lbl.offset_left = skin.position.x + skin.size.x + 24.0)
	info_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	root.add_child(info_lbl)

	# ---- wardrobe overlay (built on first use) ----
	wd_root = Control.new()
	_place(wd_root, 0, 0, 1, 1, 0, 0, 0, 0)
	wd_root.visible = false
	root.add_child(wd_root)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.8)
	_place(dim, 0, 0, 1, 1, 0, 0, 0, 0)
	wd_root.add_child(dim)


# CUSTOM BUILD: game updates (le_update.gd)
var _updater = null    # le_update.gd (untyped: its own methods are called)
var update_btn: Button


func _on_update_available(label: String) -> void:
	update_btn.text = "Update to %s" % label
	update_btn.tooltip_text = "A newer version of the game is out. Click to see what's new and update."
	update_btn.visible = true


func _on_update_pressed() -> void:
	_updater.ask()


func _set_tab(i: int) -> void:
	tab = i
	folder = ""
	for k in tab_btns.size():
		tab_btns[k].set_pressed_no_signal(k == i)
	browse_bar.visible = (i == TAB_ONLINE)
	# CUSTOM BUILD (0.3.1): the search box says what it searches; the Art
	# Studio takes the place of the cards
	search.placeholder_text = str(TAB_SEARCH[i])
	grid_scroll.visible = i != TAB_ART
	if i == TAB_ART:
		_open_studio_tab()
	elif studio != null:
		studio.visible = false
	_fill()


# A tab button: gold while it's the open one (tabs and the Online sort buttons).
func _tab_look(b: Button) -> void:
	b.toggle_mode = true
	b.add_theme_stylebox_override("pressed", _flat(GOLD.darkened(0.1), 8, Color(1, 1, 1, 0.6), 2))
	b.add_theme_color_override("font_pressed_color", Color(0.1, 0.08, 0.02))
	b.add_theme_color_override("font_hover_pressed_color", Color(0.1, 0.08, 0.02))


func _on_search(t: String) -> void:
	if tab == TAB_ART:
		if studio != null:
			studio.set_search(t)
		return
	_fill()


# ---- CUSTOM BUILD (0.3.1): the Art Studio tab (le_art_studio.gd) ----

func _open_studio_tab() -> void:
	if studio == null:
		studio = Studio.new()
		studio.setup(wd_root.get_parent(), false)
		studio.size_flags_vertical = Control.SIZE_EXPAND_FILL
		studio.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		studio.note.connect(_on_studio_note)
		body_box.add_child(studio)
	studio.visible = true
	studio.set_search(search.text)
	studio.refresh()


func _on_studio_note(msg: String, _secs: float) -> void:
	info_lbl.remove_theme_color_override("font_color")
	info_lbl.text = msg


func _scan(dir: String, out: Array) -> void:
	var da := DirAccess.open(dir)
	if da == null:
		return
	# Mod build: in the exported game a scene is listed as x.tscn.remap (Core's ExportCompat).
	for f in preload("res://sfmods/core/export_compat.gd").scene_files(da):
		if f.ends_with(".tscn"):
			out.append(dir.path_join(f))
	for sub in da.get_directories():
		if not sub.begins_with(".") and sub != "custom":
			_scan(dir.path_join(sub), out)


# Base-game scenes that are real levels: the ones whose root has a level_name.
func _game_levels() -> Array:
	var cached = (Engine.get_meta("le_game_levels") if Engine.has_meta("le_game_levels") else null)
	if cached is Array:
		return cached
	var paths := []
	_scan(GAME_DIR, paths)
	var out := []
	for p in paths:
		var nm := Thumbs.level_name(p)
		if nm != "":
			out.append([p, nm])
	out.sort_custom(func(a, b): return str(a[1]).naturalnocasecmp_to(str(b[1])) < 0)
	Engine.set_meta("le_game_levels", out)
	return out


func _game_levels_in(group: String) -> Array:
	var out := []
	for e in _game_levels():
		if Thumbs.game_group(str(e[0]), str(e[1])) == group:
			out.append(e)
	return out


# What the grid shows. Searching looks through every folder at once; otherwise
# you see the folders first, then the levels in the open folder.
func _fill() -> void:
	_queue.clear()
	for c in grid.get_children():
		grid.remove_child(c)
		c.queue_free()
	if tab == TAB_ART:
		return
	if tab == TAB_ONLINE:
		_fill_browse()
		return
	var f := search.text.strip_edges().to_lower()
	if f != "":
		var all := Thumbs.all_custom_levels() if tab == 0 else _game_levels()
		var shown := 0
		for e in all:
			if str(e[1]).to_lower().contains(f):
				grid.add_child(_card(str(e[0]), str(e[1])))
				shown += 1
		if shown == 0:
			grid.add_child(_lbl("No levels match.", 22, Color(0.6, 0.65, 0.75)))
		return
	if folder != "":
		grid.add_child(_back_card())
	if tab == 0:
		grid.add_child(_new_card("New level", _on_new))
		if folder == "":
			for d in Thumbs.custom_folders():
				grid.add_child(_folder_card(str(d), Thumbs.custom_levels_in(str(d)).size(), true))
		for e in Thumbs.custom_levels_in(folder):
			grid.add_child(_card(str(e[0]), str(e[1])))
	else:
		if folder == "":
			for g in Thumbs.GAME_GROUPS:
				var n := _game_levels_in(str(g)).size()
				if n > 0:
					grid.add_child(_folder_card(str(g), n, false))
		else:
			for e in _game_levels_in(folder):
				grid.add_child(_card(str(e[0]), str(e[1])))


func _open_folder(fname: String) -> void:
	folder = fname
	_fill()


func _card_button(normal: Color, edge: Color) -> Button:
	var b := Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(CARD_W + 16, SHOT_H + 110)
	b.add_theme_stylebox_override("normal", _flat(normal, 10, edge, 3))
	b.add_theme_stylebox_override("hover", _flat(normal.lightened(0.1), 10, edge.lightened(0.3), 3))
	b.add_theme_stylebox_override("pressed", _flat(normal.darkened(0.2), 10, GOLD, 3))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	var vb := VBoxContainer.new()
	_place(vb, 0, 0, 1, 1, 0, 0, 0, 0)
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(vb)
	return b


func _centered(parent: Control, text: String, size: int, col: Color) -> void:
	var l := _lbl(text, size, col)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.clip_text = true
	parent.get_child(0).add_child(l)


# A card the same shape as a level, with a big plus.
func _new_card(text: String, cb: Callable) -> Control:
	var b := _card_button(Color(0.1, 0.16, 0.13), GREEN)
	b.pressed.connect(cb)
	_centered(b, "+", 120, GREEN.lightened(0.35))
	_centered(b, text, 24, Color(1, 1, 1))
	return b


func _back_card() -> Control:
	var b := _card_button(Color(0.12, 0.13, 0.18), SLATE.lightened(0.2))
	b.pressed.connect(_open_folder.bind(""))
	_centered(b, "<", 110, Color(0.75, 0.8, 0.9))
	_centered(b, "Back", 24, Color(1, 1, 1))
	return b


# A folder: open it by clicking. Your own folders can also be deleted.
func _folder_card(fname: String, count: int, mine: bool) -> Control:
	var pc := PanelContainer.new()
	pc.custom_minimum_size = Vector2(CARD_W + 16, 0)
	pc.add_theme_stylebox_override("panel", _flat(Color(0.11, 0.13, 0.2), 10, Color(0, 0, 0, 0), 0))
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 8)
	pc.add_child(vb)
	var face := Button.new()
	face.focus_mode = Control.FOCUS_NONE
	face.custom_minimum_size = Vector2(CARD_W, SHOT_H)
	var tone := Color(0.42, 0.33, 0.12)
	face.add_theme_stylebox_override("normal", _flat(tone, 8, GOLD.darkened(0.2), 2))
	face.add_theme_stylebox_override("hover", _flat(tone.lightened(0.12), 8, GOLD, 2))
	face.add_theme_stylebox_override("pressed", _flat(tone.darkened(0.2), 8, GOLD, 2))
	face.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	face.pressed.connect(_open_folder.bind(fname))
	vb.add_child(face)
	var inner := VBoxContainer.new()
	_place(inner, 0, 0, 1, 1, 0, 0, 0, 0)
	inner.alignment = BoxContainer.ALIGNMENT_CENTER
	inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	face.add_child(inner)
	var t := _lbl(fname, 30, Color(1, 0.95, 0.8))
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.clip_text = true
	inner.add_child(t)
	var c := _lbl("%d level%s" % [count, "" if count == 1 else "s"], 20, Color(1, 0.88, 0.6))
	c.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	inner.add_child(c)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 6)
	vb.add_child(hb)
	var open := _btn("Open", _open_folder.bind(fname), BLUE)
	open.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(open)
	if mine:
		var del := _btn("Delete", _ask_delete_folder.bind(fname, count), RED)
		del.custom_minimum_size = Vector2(108, 0)
		hb.add_child(del)
	return pc


# "Move" on one of your levels: a menu of your folders.
func _move_button(path: String) -> MenuButton:
	var mb := MenuButton.new()
	mb.text = "Move"
	mb.flat = false
	mb.focus_mode = Control.FOCUS_NONE
	mb.add_theme_stylebox_override("normal", _flat(SLATE, 8, Color(0, 0, 0, 0), 0))
	mb.add_theme_stylebox_override("hover", _flat(SLATE.lightened(0.18), 8, Color(1, 1, 1, 0.5), 2))
	mb.add_theme_stylebox_override("pressed", _flat(SLATE.darkened(0.2), 8, GOLD, 2))
	var pop := mb.get_popup()
	var here := path.trim_prefix(LEVEL_DIR).get_base_dir()
	var targets := []
	if here != "":
		pop.add_item("My levels (no folder)", targets.size())
		targets.append("")
	for d in Thumbs.custom_folders():
		if str(d) != here:
			pop.add_item(str(d), targets.size())
			targets.append(str(d))
	if targets.is_empty():
		pop.add_item("(no folders)", 999)
		pop.set_item_disabled(pop.item_count - 1, true)
	pop.id_pressed.connect(_move_level.bind(path, targets))
	return mb


func _move_level(id: int, path: String, targets: Array) -> void:
	if id < 0 or id >= targets.size() or not path.begins_with(LEVEL_DIR):
		return
	var to := str(targets[id])
	var dest := (LEVEL_DIR if to == "" else LEVEL_DIR + to + "/") + path.get_file()
	if FileAccess.file_exists(dest):
		info_lbl.text = "There is already a level called %s there." % path.get_file().get_basename()
		return
	var err := DirAccess.rename_absolute(ProjectSettings.globalize_path(path), ProjectSettings.globalize_path(dest))
	if err != OK:
		info_lbl.text = "Could not move the level (error %d)." % err
		return
	info_lbl.text = ""
	_fill.call_deferred()


# ---- pop-up boxes ----

# A box in the middle of the screen over a dimmed background. Returns the
# VBoxContainer to fill.
func _popup(edge: Color, w := 600.0, h := 260.0) -> VBoxContainer:
	_close_confirm()
	var host: Control = wd_root.get_parent()
	confirm_root = Control.new()
	_place(confirm_root, 0, 0, 1, 1, 0, 0, 0, 0)
	confirm_root.mouse_filter = Control.MOUSE_FILTER_STOP
	host.add_child(confirm_root)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.7)
	_place(dim, 0, 0, 1, 1, 0, 0, 0, 0)
	confirm_root.add_child(dim)
	var panel := PanelContainer.new()
	# CUSTOM BUILD (0.3.1): any size (the details window is big), and it
	# stays centred when its contents need more room
	_place(panel, 0.5, 0.5, 0.5, 0.5, -w * 0.5, -h * 0.5, w * 0.5, h * 0.5)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	var ps := _flat(Color(0.11, 0.13, 0.2), 12, edge, 3)
	ps.set_content_margin_all(24)
	panel.add_theme_stylebox_override("panel", ps)
	confirm_root.add_child(panel)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 16)
	panel.add_child(vb)
	return vb


func _popup_text(vb: VBoxContainer, head_text: String, sub_text: String) -> void:
	var head := _lbl(head_text, 26, Color(1, 1, 1))
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	head.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(head)
	if sub_text != "":
		var sub := _lbl(sub_text, 18, Color(0.75, 0.8, 0.9))
		sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		vb.add_child(sub)


func _popup_buttons(vb: VBoxContainer, yes_text: String, yes_cb: Callable, yes_col: Color) -> void:
	var hb := HBoxContainer.new()
	hb.alignment = BoxContainer.ALIGNMENT_CENTER
	hb.add_theme_constant_override("separation", 20)
	vb.add_child(hb)
	var cancel := _btn("Cancel", _close_confirm)
	cancel.custom_minimum_size = Vector2(170, 48)
	hb.add_child(cancel)
	var yes := _btn(yes_text, yes_cb, yes_col)
	yes.custom_minimum_size = Vector2(170, 48)
	hb.add_child(yes)


func _close_confirm() -> void:
	if confirm_root != null and is_instance_valid(confirm_root):
		confirm_root.queue_free()
	confirm_root = null


# Delete asks first.
func _ask_delete(path: String, title: String) -> void:
	var vb := _popup(RED)
	_popup_text(vb, "Delete \"%s\"?" % title, "This can't be undone.")
	_popup_buttons(vb, "Delete", _do_delete.bind(path), RED)


func _do_delete(path: String) -> void:
	_close_confirm()
	if path.begins_with(LEVEL_DIR):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	_fill()


func _ask_new_folder() -> void:
	var vb := _popup(GREEN)
	_popup_text(vb, "New folder", "")
	var le := LineEdit.new()
	le.placeholder_text = "folder name"
	le.max_length = 40
	vb.add_child(le)
	le.text_submitted.connect(func(t): _make_folder(t))
	_popup_buttons(vb, "Create", func(): _make_folder(le.text), GREEN)
	le.grab_focus.call_deferred()


# Folder names keep letters, numbers, spaces, - and _.
func _make_folder(raw: String) -> void:
	var nm := ""
	for ch in raw.strip_edges():
		if (ch >= "a" and ch <= "z") or (ch >= "A" and ch <= "Z") or (ch >= "0" and ch <= "9") or ch == " " or ch == "-" or ch == "_":
			nm += ch
	nm = nm.strip_edges().lstrip("_")
	if nm == "" or Thumbs.NOT_FOLDERS.has(nm.to_lower()):
		info_lbl.text = "Type a folder name (letters, numbers, spaces)."
		return
	_close_confirm()
	get_viewport().gui_release_focus()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(LEVEL_DIR + nm))
	info_lbl.text = ""
	_fill()


# Deleting a folder keeps its levels: they move back to the top of My levels.
func _ask_delete_folder(fname: String, count: int) -> void:
	var vb := _popup(RED)
	var sub := "It's empty." if count == 0 else "Its %d level%s move back to My levels." % [count, "" if count == 1 else "s"]
	_popup_text(vb, "Delete folder \"%s\"?" % fname, sub)
	_popup_buttons(vb, "Delete", _do_delete_folder.bind(fname), RED)


func _do_delete_folder(fname: String) -> void:
	_close_confirm()
	var dir := LEVEL_DIR + fname + "/"
	if fname == "" or Thumbs.NOT_FOLDERS.has(fname) or not dir.begins_with(LEVEL_DIR):
		return
	var stuck := 0
	for e in Thumbs.custom_levels_in(fname):
		var src := str(e[0])
		var dest := LEVEL_DIR + src.get_file()
		if FileAccess.file_exists(dest):
			stuck += 1
			continue
		DirAccess.rename_absolute(ProjectSettings.globalize_path(src), ProjectSettings.globalize_path(dest))
	if stuck > 0:
		info_lbl.text = "%d level%s kept the folder: My levels already has one with the same file name." % [stuck, "" if stuck == 1 else "s"]
	elif DirAccess.remove_absolute(ProjectSettings.globalize_path(dir)) != OK:
		info_lbl.text = "The folder has other files in it, so it was left in place."
	_fill()


func _card(path: String, title: String) -> Control:
	var pc := PanelContainer.new()
	pc.custom_minimum_size = Vector2(CARD_W + 16, 0)
	pc.add_theme_stylebox_override("panel", _flat(Color(0.11, 0.13, 0.2), 10, Color(0, 0, 0, 0), 0))
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 8)
	pc.add_child(vb)
	var frame := ColorRect.new()
	frame.color = Color(0.04, 0.05, 0.08)
	frame.custom_minimum_size = Vector2(CARD_W, SHOT_H)
	vb.add_child(frame)
	var tr := TextureRect.new()
	_place(tr, 0, 0, 1, 1, 0, 0, 0, 0)
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	# The shot is bigger than the card; smooth scaling keeps the pixel art from
	# breaking up the way nearest-neighbour shrinking did.
	tr.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(tr)
	var tex = Thumbs.load_cached(path)
	if tex != null:
		tr.texture = tex
	else:
		_queue.append([path, tr])
	var tl := _lbl(title, 22, Color(1, 1, 1))
	tl.clip_text = true
	tl.tooltip_text = title
	vb.add_child(tl)
	# CUSTOM BUILD (0.3): credit for art someone else made (automatic)
	var ab := Thumbs.art_by(path)
	if ab != "":
		var abl := _lbl("Art by " + ab, 16, GOLD)
		abl.clip_text = true
		abl.tooltip_text = "Art by " + ab
		vb.add_child(abl)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 6)
	vb.add_child(hb)
	var play := _btn("Play", _on_play.bind(path), GREEN)
	play.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(play)
	var edit := _btn("Edit" if tab == TAB_MINE else "Edit a copy", _on_edit.bind(path), BLUE)
	edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(edit)
	if tab == TAB_MINE:
		# a second row for the rest
		var hb2 := HBoxContainer.new()
		hb2.add_theme_constant_override("separation", 6)
		vb.add_child(hb2)
		# CUSTOM BUILD (0.3.1): "Share online" (was "Upload"); a level
		# that's shared says so, and its button updates the online copy
		var shared := _is_shared(path)
		var up := _btn("Update online" if shared else "Share online", _upload_level.bind(path), Color(0.45, 0.3, 0.7))
		up.tooltip_text = "Put your changes in the online copy" if shared else "Let everyone play it, in Online"
		up.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if shared:
			vb.add_child(_lbl("Shared online", 16, Color(0.55, 1, 0.6)))
			vb.move_child(vb.get_child(vb.get_child_count() - 1), tl.get_index() + 1)
		hb2.add_child(up)
		var del := _btn("Delete", _ask_delete.bind(path, title), RED)
		del.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hb2.add_child(del)
	return pc


func _noop() -> void:
	pass


# =====================================================================
# screenshots
# =====================================================================

func _run_job(job: Array) -> void:
	_busy = true
	var img = await _shoot(str(job[0]))
	_busy = false
	_gap = 0.05
	if img is Image and not img.is_empty():
		Thumbs.save_shot(str(job[0]), img)
		if is_instance_valid(job[1]):
			img.generate_mipmaps()
			job[1].texture = ImageTexture.create_from_image(img)


func _armor() -> Variant:
	var id := str(Stats.save_data.get("equiped_armor", "default"))
	if id == "":
		id = "default"
	var cos = load(COSMETICS)
	if cos == null:
		return null
	for armor in cos["armors"]:
		if str(armor["armor_id"]) == id:
			return armor
	return null


# A picture of what the game camera would show: at the photo spot the level's
# author chose in the editor, or at the knight's spawn. The level is never put
# in the tree; what is drawn is a copy of it with every script stripped.
# Loading a level for its screenshot. If that same file is the "Back to game"
# level being loaded on another thread, loading it here as well can deadlock
# the engine (it froze the game opening this screen from inside a level), so
# wait for that load and use its result instead.
func _load_level(path: String) -> Variant:
	if _dest_threaded and path == _dest:
		while ResourceLoader.load_threaded_get_status(_dest) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			await get_tree().process_frame
		if ResourceLoader.load_threaded_get_status(_dest) == ResourceLoader.THREAD_LOAD_LOADED:
			var got = ResourceLoader.load_threaded_get(_dest)
			# taken: Back to game now loads it the ordinary way (it's cached)
			_dest_threaded = false
			return got
	return load(path)


func _shoot(path: String) -> Variant:
	if not ResourceLoader.exists(path):
		return null
	var ps = await _load_level(path)
	if not (ps is PackedScene):
		return null
	var model = ps.instantiate()
	if model == null:
		return null
	var view = model.duplicate(0)
	if view == null or not (view is CanvasItem):
		model.free()
		if view != null:
			view.free()
		return null
	var pl = Thumbs.find_player(model)
	var skin = null
	var armor = _armor()
	if armor != null:
		skin = armor["armor_texture"]
	Thumbs.fixup_tree(model, view, pl, skin, Utils.color_blind_mode)
	var pl_path := NodePath("")
	if pl != null:
		pl_path = model.get_path_to(pl)
	var lim = null
	var cl = model.get_node_or_null("camera_limits")
	if cl is Control:
		lim = Rect2(cl.position, cl.size)
	var photo = (model.get_meta("le_photo") if model.has_meta("le_photo") else null)
	model.free()
	Thumbs.sanitize(view)
	view.process_mode = Node.PROCESS_MODE_DISABLED
	var sv := SubViewport.new()
	# A whole-number zoom (3x the game camera's 320x180), so every game pixel
	# becomes an even 3x3 block instead of an uneven smear.
	sv.size = Vector2i(960, 540)
	sv.disable_3d = true
	sv.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST
	sv.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(sv)
	sv.add_child(view)
	# The knight is left out of the picture.
	var pv = view.get_node_or_null(pl_path) if pl_path != NodePath("") else null
	if pv is CanvasItem:
		pv.visible = false
	var spot := Vector2.ZERO
	if photo is Vector2:
		spot = photo
	else:
		if pv is Node2D:
			# the knight's origin is at their feet; look a little above them
			spot = pv.global_position + Vector2(0, -24)
		spot = Thumbs.shot_center(spot, lim)
	var c := Camera2D.new()
	sv.add_child(c)
	c.position = spot.round()
	c.zoom = Vector2(sv.size) / Thumbs.SHOT_SIZE
	c.make_current()
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img: Image = sv.get_texture().get_image()
	sv.queue_free()
	return img


# =====================================================================
# actions
# =====================================================================

func _go(scene: String) -> void:
	# CUSTOM BUILD (0.2.6): a big level takes a moment to open; say so first
	# (two frames, so the message is on screen before the loading holds it)
	_show_loading(scene)
	await get_tree().process_frame
	await get_tree().process_frame
	# let a screenshot that is being taken finish first
	_queue.clear()
	while _busy:
		await get_tree().process_frame
	get_tree().paused = false
	# A cached public level may have just been refetched (its author updated
	# it): load the file afresh rather than an older copy held in memory.
	if scene.begins_with(Online.CACHE_DIR):
		var ps = ResourceLoader.load(scene, "", ResourceLoader.CACHE_MODE_REPLACE)
		if ps is PackedScene:
			get_tree().change_scene_to_packed(ps)
			return
	get_tree().change_scene_to_file(scene)


# CUSTOM BUILD (0.2.6): "Loading <level>..." over the whole screen, which
# also stops a second click while the level opens. It stays up until the
# level (or the editor) is on screen: the screen isn't redrawn while it loads.
func _show_loading(scene: String) -> void:
	var host: Control = wd_root.get_parent()
	if host == null or host.has_node("le_loading"):
		return
	var what := ""
	if scene == EDITOR_SCENE:
		var lp := str(Engine.get_meta("le_open")) if Engine.has_meta("le_open") else ""
		what = Thumbs.level_name(lp) if lp != "" else "a new level"
		if what == "":
			what = lp.get_file().get_basename()
		what = "Opening " + what + " in the editor..."
	else:
		what = Thumbs.level_name(scene)
		if what == "":
			what = scene.get_file().get_basename()
		what = "Loading " + what + "..."
	var root := Control.new()
	root.name = "le_loading"
	_place(root, 0, 0, 1, 1, 0, 0, 0, 0)
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	host.add_child(root)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.75)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_place(dim, 0, 0, 1, 1, 0, 0, 0, 0)
	root.add_child(dim)
	var panel := PanelContainer.new()
	_place(panel, 0.5, 0.5, 0.5, 0.5, -320, -70, 320, 70)
	var ps := _flat(Color(0.11, 0.13, 0.2), 12, GOLD, 3)
	ps.set_content_margin_all(24)
	panel.add_theme_stylebox_override("panel", ps)
	root.add_child(panel)
	var vb := VBoxContainer.new()
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_theme_constant_override("separation", 8)
	panel.add_child(vb)
	var head := _lbl(what, 26, Color(1, 1, 1))
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	head.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(head)


func _open_editor() -> void:
	# If the editor script doesn't compile, stay here and say so instead of
	# switching to a scene with no script (a black screen).
	var scr = load(EDITOR_SCRIPT)
	if scr == null or not scr.can_instantiate():
		info_lbl.text = "The editor failed to load. See the log for the script error."
		return
	_go(EDITOR_SCENE)


func _on_new() -> void:
	Engine.set_meta("le_open", "")
	Engine.set_meta("le_new", true)
	Engine.set_meta("le_folder", folder if tab == 0 else "")
	_open_editor()


func _on_edit(path: String) -> void:
	Engine.set_meta("le_open", path)
	Engine.set_meta("le_new", false)
	Engine.set_meta("le_folder", folder if tab == 0 else "")
	_open_editor()


func _on_play(path: String) -> void:
	# Levels from the server count toward its leaderboard, which goes by username.
	if path.begins_with(Online.CACHE_DIR) and not _need_username(_on_play.bind(path)):
		return
	# CUSTOM BUILD: one question at most before playing: the first level
	# launched after the editor was updated gets a heads-up
	# (Online.seen_version), and a public level made with another version of
	# the editor a warning; when both apply they share one window.
	var first := Online.seen_version() != Online.EDITOR_VERSION
	var note := ""
	if path.begins_with(Online.CACHE_DIR) and not _ver_ok.has(path):
		note = Online.version_note(FileAccess.get_file_as_string(path))
	if first or note != "":
		var updated := "This copy is now level editor version %s." % Online.version_text(Online.EDITOR_VERSION)
		var vb := _popup(GOLD)
		if note != "":
			_popup_text(vb, "Different editor version", (updated + " " if first else "") + note)
		else:
			_popup_text(vb, "Level editor updated", updated + " Levels and the editor may behave differently than they did before.")
		_popup_buttons(vb, "Play anyway" if note != "" else "Got it", _ack_play.bind(path), GREEN)
		return
	# For your own levels the pause menu then offers "Back to Editor".
	Engine.set_meta("le_playtest", path if path.begins_with(LEVEL_DIR) else "")
	_go(path)


var _ver_ok := {}    # public levels whose version warning was clicked through


func _ack_play(path: String) -> void:
	_close_confirm()
	Online.set_seen_version()
	_ver_ok[path] = true
	_on_play(path)





# =====================================================================
# Browse: levels shared on the level server (level_server/ on the Pi)
# =====================================================================
#
# The list is fetched when this screen opens and when you press Refresh.
# Downloading checks the level (Online.scene_problem) before anything is
# written, gives it its own level id, and keeps it in the cache (user://le_cache/).

var browse_bar: Control
var browse_status: Label
var online_levels: Array = []      # [{id, name, author, uploaded, size, thumb}]
var _online_loaded := false        # Mod build: the server's list has arrived
var _online_cfg: Dictionary = {}
var _http_list: HTTPRequest
var _http_thumb: HTTPRequest
var _http_dl: HTTPRequest
var _http_up: HTTPRequest
var _thumb_jobs: Array = []        # [server id, TextureRect]
var _thumb_busy := ""              # id of the picture being fetched
var _dl_busy := ""                 # id of the level being downloaded
var _up_busy := ""                 # path of the level being uploaded
var _del_busy := ""                # id of your upload being deleted
var _http_del: HTTPRequest


func _build_browse_bar(parent: Control) -> void:
	_online_cfg = Online.load_cfg()
	var pc := PanelContainer.new()
	pc.add_theme_stylebox_override("panel", _flat(Color(0.1, 0.12, 0.2), 10, Color(0, 0, 0, 0), 0))
	pc.visible = false
	parent.add_child(pc)
	browse_bar = pc
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 10)
	pc.add_child(hb)
	# CUSTOM BUILD (0.3.1): the order, and only your own uploads
	hb.add_child(_lbl("Sort:", 18, Color(0.75, 0.8, 0.9)))
	for s in [["new", "Newest"], ["old", "Oldest"], ["liked", "Most liked"]]:
		var sb := _btn(str(s[1]), _set_sort.bind(str(s[0])))
		_tab_look(sb)
		sb.custom_minimum_size = Vector2(130, 0)
		sb.set_pressed_no_signal(str(s[0]) == _sort)
		_sort_btns[str(s[0])] = sb
		hb.add_child(sb)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(16, 0)
	hb.add_child(gap)
	_mine_btn = _btn("My uploads", _toggle_mine_only)
	_tab_look(_mine_btn)
	_mine_btn.custom_minimum_size = Vector2(150, 0)
	hb.add_child(_mine_btn)
	hb.add_child(_btn("Refresh", _refresh_online, BLUE))
	browse_status = _lbl("", 18, Color(0.75, 0.8, 0.9))
	browse_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	browse_status.clip_text = true
	hb.add_child(browse_status)
	_http_list = _new_http(_on_list_done)
	_http_thumb = _new_http(_on_thumb_done)
	_http_dl = _new_http(_on_download_done)
	_http_up = _new_http(_on_upload_done)
	_http_del = _new_http(_on_unshare_done)


func _new_http(cb: Callable) -> HTTPRequest:
	var h := HTTPRequest.new()
	h.timeout = 20.0
	h.request_completed.connect(cb)
	add_child(h)
	return h



func _base() -> String:
	return Online.base_url(str(_online_cfg.get("server", "")))


# CUSTOM BUILD (0.3): once the update check knows the server's version,
# online features are on (or stay off, for a test version newer than it)
func _on_server_checked() -> void:
	var was := _base()
	_online_cfg = Online.load_cfg()
	if _base() != was or _base() == "":
		_refresh_user()
		_refresh_online()


func _refresh_online() -> void:
	if _base() == "":
		var why := Online.online_note()
		browse_status.text = why if why != "" else "The level server isn't set up in this copy of the editor."
		return
	_http_list.cancel_request()
	var err := _http_list.request(_base() + "/api/levels", Online.key_headers())
	browse_status.text = "Loading..." if err == OK else "Could not reach the server (error %d)." % err


func _on_list_done(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		browse_status.text = "Could not reach the server (%s)." % _why(result, code)
		return
	var data = JSON.parse_string(body.get_string_from_utf8())
	if not (data is Dictionary) or not (data.get("levels") is Array):
		browse_status.text = "The server sent something unexpected."
		return
	online_levels = []
	for e in data["levels"]:
		if e is Dictionary and str(e.get("id", "")).length() == 12:
			online_levels.append(e)
	browse_status.text = "%d level%s online" % [online_levels.size(), "" if online_levels.size() == 1 else "s"]
	# Mod build: the list is known now; uploads of levels no longer on the server are forgotten
	_online_loaded = true
	var alive := {}
	for e in online_levels:
		alive[str(e.get("id", ""))] = true
	Online.forget_uploads_not_in(alive)
	# (CUSTOM BUILD 0.3.1: My levels too, for which are "Shared online")
	if tab == TAB_ONLINE or tab == TAB_MINE:
		_fill()


func _why(result: int, code: int) -> String:
	if result == HTTPRequest.RESULT_SUCCESS:
		return "it answered %d" % code
	match result:
		HTTPRequest.RESULT_CANT_CONNECT, HTTPRequest.RESULT_CANT_RESOLVE:
			return "is the internet on here, and is the Pi on?"
		HTTPRequest.RESULT_TIMEOUT:
			return "it took too long to answer"
	return "error %d" % result


func _fill_browse() -> void:
	_thumb_jobs.clear()
	if online_levels.is_empty():
		var msg := "No levels online yet." if _base() != "" and browse_status.text.ends_with("online") else "Press Refresh to see the levels online."
		grid.add_child(_lbl(msg, 22, Color(0.6, 0.65, 0.75)))
		return
	var f := search.text.strip_edges().to_lower()
	var shown := 0
	# CUSTOM BUILD (0.3.1): in the order picked, and only yours with My uploads
	var list := online_levels.duplicate()
	if _mine_only:
		list = list.filter(_is_mine_online)
		if list.is_empty():
			var msg := "Levels you share show up here." if Online.has_username(_online_cfg) else "Set a username and share a level from My levels: it shows up here."
			grid.add_child(_lbl(msg, 22, Color(0.6, 0.65, 0.75)))
			return
	match _sort:
		"old":
			list.sort_custom(func(a, b): return int(a.get("uploaded", 0)) < int(b.get("uploaded", 0)))
		"liked":
			list.sort_custom(_more_liked)
		_:
			list.sort_custom(func(a, b): return int(a.get("uploaded", 0)) > int(b.get("uploaded", 0)))
	for e in list:
		var nm := str(e.get("name", ""))
		var who := str(e.get("author", ""))
		if f != "" and not nm.to_lower().contains(f) and not who.to_lower().contains(f):
			continue
		grid.add_child(_online_card(e))
		shown += 1
	if shown == 0:
		grid.add_child(_lbl("No levels match.", 22, Color(0.6, 0.65, 0.75)))
	_next_thumb()


func _online_card(e: Dictionary) -> Control:
	var lid := str(e["id"])
	var nm := str(e.get("name", "Untitled"))
	var pc := PanelContainer.new()
	pc.custom_minimum_size = Vector2(CARD_W + 16, 0)
	pc.add_theme_stylebox_override("panel", _flat(Color(0.11, 0.13, 0.2), 10, Color(0, 0, 0, 0), 0))
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	pc.add_child(vb)
	var frame := ColorRect.new()
	frame.color = Color(0.04, 0.05, 0.08)
	frame.custom_minimum_size = Vector2(CARD_W, SHOT_H)
	vb.add_child(frame)
	var tr := TextureRect.new()
	_place(tr, 0, 0, 1, 1, 0, 0, 0, 0)
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	tr.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(tr)
	var cached := ProjectSettings.globalize_path(Online.thumb_path(lid))
	if FileAccess.file_exists(cached):
		tr.texture = _tex_from_png_file(cached)
	elif bool(e.get("thumb", false)):
		_thumb_jobs.append([lid, tr])
	var tl := _lbl(nm, 22, Color(1, 1, 1))
	tl.clip_text = true
	vb.add_child(tl)
	var by := _lbl("%s   %s" % [str(e.get("author", "Someone")), Online.date_text(int(e.get("uploaded", 0)))], 16, Color(0.7, 0.75, 0.85))
	by.clip_text = true
	vb.add_child(by)
	# CUSTOM BUILD (0.3): credit for art the author didn't make (from the
	# downloaded copy, once there is one)
	var dl := Online.downloaded(lid)
	if dl != "":
		var ab := Thumbs.art_by(dl)
		if ab != "":
			var abl := _lbl("Art by " + ab, 16, GOLD)
			abl.clip_text = true
			vb.add_child(abl)
	# a level its author has updated says so
	if e.has("updated"):
		var up := _lbl("Updated %s" % Online.date_text(int(e["updated"])), 16, GOLD)
		vb.add_child(up)
	# CUSTOM BUILD (0.3.1): the counts as numbers, and only Play and Details
	# on the card; the picture opens the details too (_show_details: Edit a
	# copy, the leaderboard, likes and comments, Delete on your own)
	var stats := _lbl("Likes %d    Dislikes %d    Comments %d" % [int(e.get("likes", 0)), int(e.get("dislikes", 0)), int(e.get("comments", 0))], 16, Color(0.8, 0.85, 0.95))
	stats.clip_text = true
	vb.add_child(stats)
	var open := Button.new()
	open.focus_mode = Control.FOCUS_NONE
	open.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	open.tooltip_text = "Details, leaderboard and comments"
	open.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	open.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	open.add_theme_stylebox_override("hover", _flat(Color(1, 1, 1, 0.06), 0, GOLD, 2))
	open.add_theme_stylebox_override("pressed", _flat(Color(1, 1, 1, 0.1), 0, GOLD, 2))
	_place(open, 0, 0, 1, 1, 0, 0, 0, 0)
	open.pressed.connect(_show_details.bind(e))
	frame.add_child(open)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 6)
	vb.add_child(hb)
	# Play fetches the level into the cache when it isn't there or its author
	# has updated it, then plays it.
	var busy := _dl_busy == lid
	var play := _btn("Loading..." if busy else "Play", _play_public.bind(e), GREEN)
	play.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	play.disabled = _dl_busy != ""
	hb.add_child(play)
	var more := _btn("Details", _show_details.bind(e), SLATE)
	more.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(more)
	return pc


# CUSTOM BUILD (0.3.1): a level on the server that you shared.
func _is_mine_online(e) -> bool:
	return Online.has_username(_online_cfg) and str(e.get("author", "")).to_lower() == str(_online_cfg["username"]).to_lower()


# One of your levels that is shared online (as far as this copy knows).
func _is_shared(path: String) -> bool:
	var sid := Online.upload_id(path)
	if sid == "":
		return false
	if not _online_loaded:    # Mod build: was online_levels.is_empty() (an empty server isn't "not loaded yet")
		return true
	return online_levels.any(func(x): return str(x.get("id", "")) == sid)


# ---- CUSTOM BUILD (0.3.1): Online's sort buttons and My uploads ----

var _sort := "new"                 # new / old / liked
var _sort_btns := {}
var _mine_only := false
var _mine_btn: Button


func _set_sort(which: String) -> void:
	_sort = which
	for k in _sort_btns.keys():
		_sort_btns[k].set_pressed_no_signal(k == which)
	_fill()


func _toggle_mine_only() -> void:
	_mine_only = not _mine_only
	_mine_btn.set_pressed_no_signal(_mine_only)
	_fill()


# Most likes first; the newer of two with as many.
func _more_liked(a, b) -> bool:
	var la := int(a.get("likes", 0))
	var lb := int(b.get("likes", 0))
	if la != lb:
		return la > lb
	return int(a.get("uploaded", 0)) > int(b.get("uploaded", 0))


# ---- CUSTOM BUILD (0.3.1): a level's details window ----
#
# Clicking an Online card (or its Details button) opens it: the picture, who
# made it and when, Play, Edit a copy, the leaderboard and, on your own,
# Delete; likes, dislikes and comments on the right (_draw_social).

var _details_e: Dictionary = {}


func _show_details(e: Dictionary) -> void:
	if _base() == "":
		return
	_details_e = e
	_social_e = e
	_social_data = {}
	var lid := str(e["id"])
	var root := _popup(BLUE, 1240.0, 680.0)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 24)
	hb.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(hb)
	var left := VBoxContainer.new()
	left.custom_minimum_size = Vector2(560, 0)
	left.add_theme_constant_override("separation", 8)
	hb.add_child(left)
	var frame := ColorRect.new()
	frame.color = Color(0.04, 0.05, 0.08)
	frame.custom_minimum_size = Vector2(560, 315)
	left.add_child(frame)
	var tr := TextureRect.new()
	_place(tr, 0, 0, 1, 1, 0, 0, 0, 0)
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	tr.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	frame.add_child(tr)
	var cached := ProjectSettings.globalize_path(Online.thumb_path(lid))
	if FileAccess.file_exists(cached):
		tr.texture = _tex_from_png_file(cached)
	var title := _lbl(str(e.get("name", "Untitled")), 28, Color(1, 1, 1))
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	left.add_child(title)
	left.add_child(_lbl("by %s, %s" % [str(e.get("author", "Someone")), Online.date_text(int(e.get("uploaded", 0)))], 18, Color(0.75, 0.8, 0.9)))
	if e.has("updated"):
		left.add_child(_lbl("Updated %s" % Online.date_text(int(e["updated"])), 18, GOLD))
	var dl := Online.downloaded(lid)
	if dl != "":
		var ab := Thumbs.art_by(dl)
		if ab != "":
			left.add_child(_lbl("Art by " + ab, 18, GOLD))
	var gap := Control.new()
	gap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_child(gap)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	left.add_child(row)
	var specs := [["Play", _play_public.bind(e), GREEN], ["Edit a copy", _edit_public.bind(e), BLUE], ["Leaderboard", _show_times.bind(e), SLATE]]
	if _is_mine_online(e):
		specs.append(["Delete", _ask_unshare.bind(e), RED])
	for s in specs:
		var b := _btn(str(s[0]), s[1], s[2])
		b.custom_minimum_size = Vector2(0, 48)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.disabled = _dl_busy != "" or (str(s[0]) == "Delete" and _del_busy != "")
		row.add_child(b)
	var close := _btn("Close", _close_social, SLATE)
	close.custom_minimum_size = Vector2(0, 44)
	left.add_child(close)
	# likes and comments, filled in when the server answers
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 12)
	hb.add_child(right)
	right.add_child(_lbl("LIKES AND COMMENTS", 20, GOLD))
	right.add_child(_lbl("Loading...", 18, Color(0.75, 0.8, 0.9)))
	_social_box = right
	var hs := Online.key_headers()
	hs.append("X-User: " + str(_online_cfg.get("username", "")))
	_social_request("/social", hs, HTTPClient.METHOD_GET, "")


func _tex_from_png_file(abs_path: String) -> Variant:
	var img := Image.load_from_file(abs_path)
	if img == null or img.is_empty():
		return null
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


func _next_thumb() -> void:
	if _thumb_busy != "" or _thumb_jobs.is_empty() or _base() == "":
		return
	var job = _thumb_jobs[0]
	_thumb_busy = str(job[0])
	if _http_thumb.request(_base() + "/api/levels/%s/thumb" % _thumb_busy, Online.key_headers()) != OK:
		_thumb_busy = ""
		_thumb_jobs.pop_front()


func _on_thumb_done(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	var lid := _thumb_busy
	_thumb_busy = ""
	var job = null
	if not _thumb_jobs.is_empty() and str(_thumb_jobs[0][0]) == lid:
		job = _thumb_jobs.pop_front()
	if result == HTTPRequest.RESULT_SUCCESS and code == 200 and body.size() > 8:
		var img := Image.new()
		if img.load_png_from_buffer(body) == OK:
			DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(Online.THUMB_DIR))
			img.save_png(ProjectSettings.globalize_path(Online.thumb_path(lid)))
			if job != null and is_instance_valid(job[1]):
				img.generate_mipmaps()
				job[1].texture = ImageTexture.create_from_image(img)
	_next_thumb()


var _after_dl := ""               # "play" / "edit": what to do when the fetch lands


# A cached copy that is as new as the public one, or "".
func _cached_current(e: Dictionary) -> String:
	var lid := str(e["id"])
	var have := Online.downloaded(lid)
	if have != "" and Online.downloaded_version(lid) >= int(e.get("version", 1)):
		return have
	return ""


func _play_public(e: Dictionary) -> void:
	var have := _cached_current(e)
	if have != "":
		_on_play(have)
	else:
		_download(e, "play")


func _edit_public(e: Dictionary) -> void:
	if _cached_current(e) != "":
		_copy_to_mine(e)
	else:
		_download(e, "edit")


# Editing a public level edits a copy of your own, in My levels, with an id of
# its own. Uploading that copy makes a new public level; it never replaces the
# original (which may not even be yours).
func _copy_to_mine(e: Dictionary) -> void:
	var src := Online.downloaded(str(e["id"]))
	var text := FileAccess.get_file_as_string(src) if src != "" else ""
	if text == "":
		browse_status.text = "Could not read the level."
		return
	var base := Online.slug(str(e.get("name", "level")))
	var path := LEVEL_DIR + base + ".tscn"
	var n := 2
	while FileAccess.file_exists(path):
		path = LEVEL_DIR + "%s_%d.tscn" % [base, n]
		n += 1
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(LEVEL_DIR))
	var fa := FileAccess.open(ProjectSettings.globalize_path(path), FileAccess.WRITE)
	if fa == null:
		browse_status.text = "Could not make your copy (error %d)." % FileAccess.get_open_error()
		return
	fa.store_string(Online.retag_id(text, "custom_" + path.get_file().get_basename()))
	fa.close()
	_on_edit(path)


func _download(e: Dictionary, after := "") -> void:
	if _dl_busy != "" or _base() == "":
		return
	if not _need_username(_download.bind(e, after)):
		return
	_after_dl = after
	_dl_busy = str(e["id"])
	if _http_dl.request(_base() + "/api/levels/" + _dl_busy, Online.key_headers()) != OK:
		_dl_busy = ""
		browse_status.text = "Could not start the download."
		return
	browse_status.text = "Downloading %s..." % str(e.get("name", ""))
	_fill()
	_show_dl_progress(str(e.get("name", "")))


# ---- the download box: shown while Play or Edit fetches a level first ----

var _dl_bar: ProgressBar = null
var _dl_size: Label = null


func _show_dl_progress(level_name: String) -> void:
	var vb := _popup(GREEN)
	_popup_text(vb, "Downloading \"%s\"" % level_name, "")
	_dl_bar = ProgressBar.new()
	_dl_bar.min_value = 0.0
	_dl_bar.max_value = 100.0
	_dl_bar.custom_minimum_size = Vector2(0, 28)
	_dl_bar.show_percentage = true
	vb.add_child(_dl_bar)
	_dl_size = _lbl("", 16, Color(0.75, 0.8, 0.9))
	_dl_size.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(_dl_size)
	var cancel := _btn("Cancel", _cancel_download, SLATE)
	cancel.custom_minimum_size = Vector2(160, 44)
	cancel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	vb.add_child(cancel)


# called every frame from _process while a download is running
func _update_dl_progress() -> void:
	if _dl_bar == null or not is_instance_valid(_dl_bar) or _dl_busy == "":
		return
	var got := _http_dl.get_downloaded_bytes()
	var total := _http_dl.get_body_size()
	if total > 0:
		_dl_bar.value = 100.0 * float(got) / float(total)
		_dl_size.text = "%d of %d KB" % [got / 1024, total / 1024]
	else:
		_dl_size.text = "%d KB" % (got / 1024)


func _cancel_download() -> void:
	_http_dl.cancel_request()
	_dl_busy = ""
	_after_dl = ""
	_close_dl_progress()
	browse_status.text = "Download cancelled."
	_fill()


func _close_dl_progress() -> void:
	if _dl_bar != null and is_instance_valid(_dl_bar):
		_close_confirm()
	_dl_bar = null
	_dl_size = null


func _on_download_done(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	var lid := _dl_busy
	_dl_busy = ""
	var after := _after_dl
	_after_dl = ""
	_close_dl_progress()
	var entry := {}
	for e in online_levels:
		if str(e["id"]) == lid:
			entry = e
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		browse_status.text = "Download failed (%s)." % _why(result, code)
		_fill()
		return
	var text := body.get_string_from_utf8()
	var problem := Online.scene_problem(text)
	if problem != "":
		browse_status.text = "Not downloaded: %s." % problem
		_fill()
		return
	# an update goes over the copy you already have
	var path := Online.downloaded(lid)
	if path == "":
		path = Online.download_path(str(entry.get("name", "level")), lid)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path.get_base_dir()))
	var fa := FileAccess.open(ProjectSettings.globalize_path(path), FileAccess.WRITE)
	if fa == null:
		browse_status.text = "Could not save the level (error %d)." % FileAccess.get_open_error()
		_fill()
		return
	fa.store_string(Online.retag(text, lid))
	fa.close()
	Online.set_downloaded_version(lid, int(entry.get("version", 1)))
	browse_status.text = ""
	# CUSTOM BUILD: the cards are drawn again first: they were last drawn
	# while the download was running (Play / Edit greyed, "Loading..."), and
	# a question before playing that was cancelled left them that way
	_fill()
	if after == "play":
		_on_play(path)
		return
	if after == "edit":
		_copy_to_mine(entry)
		return


# ---- taking down one of your uploads (Delete on your own Browse card) ----

func _ask_unshare(e: Dictionary) -> void:
	var vb := _popup(RED)
	_popup_text(vb, "Delete \"%s\" from Online?" % str(e.get("name", "")),
		"It's removed for everyone, along with its leaderboard. Your own level in My levels stays.")
	_popup_buttons(vb, "Delete", _unshare.bind(str(e["id"])), RED)


func _unshare(lid: String) -> void:
	_close_confirm()
	if _del_busy != "" or _base() == "" or not Online.has_username(_online_cfg):
		return
	_del_busy = lid
	var err := _http_del.request(_base() + "/api/levels/" + lid, Online.auth_headers(_online_cfg), HTTPClient.METHOD_DELETE)
	if err != OK:
		_del_busy = ""
		browse_status.text = "Could not start the delete (error %d)." % err
		return
	browse_status.text = "Deleting..."
	_fill()


func _on_unshare_done(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	var lid := _del_busy
	_del_busy = ""
	if result == HTTPRequest.RESULT_SUCCESS and (code == 200 or code == 404):
		# 404: it was already gone. Either way it's off the list now, and
		# (CUSTOM BUILD) uploading that file again makes a new public level
		Online.forget_upload(lid)
		var kept := []
		for e in online_levels:
			if str(e["id"]) != lid:
				kept.append(e)
		online_levels = kept
		browse_status.text = "Deleted from Online."
		_fill()
		return
	var data = JSON.parse_string(body.get_string_from_utf8()) if body.size() > 0 else null
	if data is Dictionary and data.has("error"):
		var msg := str(data["error"])
		browse_status.text = "Not deleted: %s." % msg
	else:
		browse_status.text = "Not deleted (%s)." % _why(result, code)
	_fill()


# ---- your username ----
#
# Claimed on the level server (Online has the details). Uploading,
# downloading and playing a level from the server all need one.
# CUSTOM BUILD: it can be changed ("Change name"): the server moves your
# uploads and times to the new name and frees the old one.

var _http_user: HTTPRequest
var _user_err: Label = null
var _user_then: Callable = Callable()


func _refresh_user() -> void:
	if user_lbl == null:
		return
	if Online.has_username(_online_cfg):
		user_lbl.text = str(_online_cfg["username"])
		user_btn.text = "Change name"
	else:
		user_lbl.text = "No username"
		user_btn.text = "Set username"
	user_btn.visible = true


# True if you have one. If not, asks for one and returns false; `then` runs
# once it is set (e.g. the download you were starting).
func _need_username(then: Callable) -> bool:
	if Online.has_username(_online_cfg):
		return true
	_ask_username(then)
	return false


func _ask_username(then: Callable) -> void:
	_user_then = then
	if _base() == "":
		info_lbl.text = "The level server isn't set up in this copy of the editor."
		return
	var vb := _popup(GREEN)
	var renaming := Online.has_username(_online_cfg)
	if renaming:
		_popup_text(vb, "Change your username", "Your uploads and leaderboard times move to the new name, and \"%s\" becomes free for anyone." % str(_online_cfg["username"]))
	else:
		_popup_text(vb, "Pick a username", "It's shown on your uploads and leaderboard times. You can change it later.")
	var le := LineEdit.new()
	le.placeholder_text = "3 to 16 letters, numbers, _ or -"
	le.max_length = 16
	vb.add_child(le)
	_user_err = _lbl("", 17, Color(1, 0.6, 0.5))
	_user_err.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(_user_err)
	le.text_submitted.connect(func(t): _claim_username(t))
	_popup_buttons(vb, "Change it" if renaming else "Claim it", func(): _claim_username(le.text), GREEN)
	le.grab_focus.call_deferred()


func _claim_username(raw: String) -> void:
	var nm := raw.strip_edges()
	if not Online.valid_username(nm):
		_user_err.text = "Use 3 to 16 letters, numbers, _ or -."
		return
	if _http_user == null:
		_http_user = _new_http(_on_user_done)
	_http_user.cancel_request()
	var err: int
	if Online.has_username(_online_cfg):
		if nm == str(_online_cfg["username"]):
			_close_confirm()
			return
		var hs := Online.auth_headers(_online_cfg)
		err = _http_user.request(_base() + "/api/users/rename", hs, HTTPClient.METHOD_POST, JSON.stringify({"name": nm}))
	else:
		err = _http_user.request(_base() + "/api/users", PackedStringArray(["Content-Type: application/json", "X-Game-Key: " + Online.GAME_KEY]),
			HTTPClient.METHOD_POST, JSON.stringify({"name": nm}))
	_user_err.text = "Checking..." if err == OK else "Could not reach the server (error %d)." % err


func _on_user_done(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	var data = JSON.parse_string(body.get_string_from_utf8()) if body.size() > 0 else null
	# (a new name keeps the same token)
	var ok: bool = result == HTTPRequest.RESULT_SUCCESS and data is Dictionary and data.has("name") and \
		((code == 201 and data.has("token")) or code == 200)
	if ok:
		_online_cfg["username"] = str(data["name"])
		if data.has("token"):
			_online_cfg["token"] = str(data["token"])
		Online.save_cfg(_online_cfg)
		if code == 200:
			_refresh_online()

		_close_confirm()
		get_viewport().gui_release_focus()
		_refresh_user()
		var then := _user_then
		_user_then = Callable()
		if then.is_valid():
			then.call()
		return
	var msg := "Could not reach the server (%s)." % _why(result, code)
	if data is Dictionary and data.has("error"):
		msg = str(data["error"])
		msg = msg.substr(0, 1).to_upper() + msg.substr(1) + "."
	if _user_err != null and is_instance_valid(_user_err):
		_user_err.text = msg
	else:
		info_lbl.text = msg


# ---- upload (a level card's Upload button) ----

var _up_replace := ""              # server id being updated by the upload in progress
var _up_wipe := true               # CUSTOM BUILD: an update starts a fresh leaderboard



func _upload_level(path: String) -> void:
	if _up_busy != "":
		info_lbl.text = "Already sharing a level; wait for it to finish."
		return
	if _base() == "":
		info_lbl.text = "The level server isn't set up in this copy of the editor."
		return
	if not _need_username(_upload_level.bind(path)):
		return
	# Uploaded this file before? Then offer to update that public level.
	var prev := Online.upload_id(path)
	# CUSTOM BUILD: ...unless it is no longer public (deleted, here or from
	# another computer): then it's a new upload
	if prev != "" and not online_levels.is_empty() and not online_levels.any(func(x): return str(x.get("id", "")) == prev):
		Online.forget_upload(prev)
		prev = ""
	if prev != "":
		var vb := _popup(BLUE)
		_popup_text(vb, "Update your online copy?",
			"Or share it as a separate new level.")
		# CUSTOM BUILD: a small fix can keep the leaderboard as it is
		_up_wipe = true
		var wipe := CheckButton.new()
		wipe.text = "Start a fresh leaderboard (the old one is kept as the previous version's)"
		wipe.button_pressed = true
		wipe.focus_mode = Control.FOCUS_NONE
		wipe.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		wipe.add_theme_font_size_override("font_size", 17)
		wipe.toggled.connect(func(on): _up_wipe = on)
		vb.add_child(wipe)
		var hb := HBoxContainer.new()
		hb.alignment = BoxContainer.ALIGNMENT_CENTER
		hb.add_theme_constant_override("separation", 16)
		vb.add_child(hb)
		var specs := [["Cancel", _close_confirm, SLATE], ["Share as new", _send_upload.bind(path, ""), SLATE]]
		specs.append(["Update", _send_upload.bind(path, prev), GREEN])
		for spec in specs:
			var b := _btn(str(spec[0]), spec[1], spec[2])
			b.custom_minimum_size = Vector2(150, 48)
			hb.add_child(b)
		return
	_send_upload(path, "")


func _send_upload(path: String, replace: String) -> void:
	_close_confirm()
	var text := FileAccess.get_file_as_string(path)
	if text == "":
		info_lbl.text = "Could not read that level."
		return
	var problem := Online.scene_problem(text)
	if problem != "":
		info_lbl.text = "Can't share this level: %s." % problem
		return
	# CUSTOM BUILD: the server refuses a level file over its cap (SCENE_CAP) by closing the
	# connection, which shows up as "error 4". An older level with a picture
	# background keeps the picture as raw pixels until it is saved again.
	if text.length() > Online.SCENE_CAP:
		info_lbl.add_theme_color_override("font_color", Color(1, 0.6, 0.5))
		info_lbl.text = "This level file is %.1f MB; the limit is %.1f MB. If it has a picture background, open it in the editor and Save: that shrinks it." % [text.length() / 1048576.0, Online.SCENE_CAP / 1048576.0]
		return

	var nm := Thumbs.level_name(path)
	if nm == "":
		nm = path.get_file().get_basename().capitalize()
	var req := {"name": nm, "scene": text}
	if replace != "":
		req["replace"] = replace
		if not _up_wipe:
			req["keep_times"] = true
	var shot := ProjectSettings.globalize_path(Thumbs.cache_path(path))
	if FileAccess.file_exists(shot):
		req["thumb"] = Marshalls.raw_to_base64(FileAccess.get_file_as_bytes(shot))
	var err := _http_up.request(_base() + "/api/levels", Online.auth_headers(_online_cfg), HTTPClient.METHOD_POST, JSON.stringify(req))
	if err != OK:
		info_lbl.text = "Could not start sharing it (error %d)." % err
		return
	_up_busy = path
	_up_replace = replace
	info_lbl.remove_theme_color_override("font_color")
	info_lbl.text = ("Updating the online copy of %s..." if replace != "" else "Sharing %s...") % nm


func _on_upload_done(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	var path := _up_busy
	var replace := _up_replace
	_up_busy = ""
	_up_replace = ""
	var data = JSON.parse_string(body.get_string_from_utf8()) if body.size() > 0 else null
	if result == HTTPRequest.RESULT_SUCCESS and (code == 201 or code == 200):
		if data is Dictionary and data.has("id"):
			Online.set_upload_id(path, str(data["id"]))
		info_lbl.add_theme_color_override("font_color", Color(0.55, 1, 0.6))
		info_lbl.text = "Updated. The online copy is the new version." if replace != "" else "Shared. Everyone can see it in Online now."
		_refresh_online()
		return
	# The public copy was deleted since: upload it as a new level instead.
	if replace != "" and code == 404:
		_send_upload(path, "")
		return
	info_lbl.add_theme_color_override("font_color", Color(1, 0.6, 0.5))
	if data is Dictionary and data.has("error"):
		info_lbl.text = "Not shared: %s." % str(data["error"])
	else:
		info_lbl.text = "Sharing failed (%s)." % _why(result, code)


# ---- CUSTOM BUILD: likes, dislikes and comments on public levels ----
#
# Everyone sees the counts. With a username you can like or dislike a level
# once (press the other one to change your mind, the same one again to take
# it back) and write comments; you can delete your own comments, and the
# level's author can delete any on their level. The level server keeps them
# (social.json, see level_server/server.py).

var _http_social: HTTPRequest
var _social_box: VBoxContainer = null
var _social_e: Dictionary = {}
var _social_data: Dictionary = {}
# (CUSTOM BUILD 0.3.1: shown on the right of a level's details window,
# _show_details, instead of a window of their own)


func _social_request(tail: String, hs: PackedStringArray, method: int, body: String) -> void:
	if _http_social == null:
		_http_social = _new_http(_on_social_done)
	_http_social.cancel_request()
	var err := _http_social.request(_base() + "/api/levels/%s%s" % [str(_social_e["id"]), tail], hs, method, body)
	if err != OK:
		_social_note("Could not reach the server (error %d)." % err)


func _social_note(msg: String) -> void:
	if _social_box != null and is_instance_valid(_social_box) and _social_box.get_child_count() > 1:
		var last = _social_box.get_child(1)
		if last is Label:
			last.text = msg
			return
	info_lbl.text = msg


func _on_social_done(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if _social_box == null or not is_instance_valid(_social_box):
		return
	var data = JSON.parse_string(body.get_string_from_utf8()) if body.size() > 0 else null
	if result == HTTPRequest.RESULT_SUCCESS and (code == 200 or code == 201) and data is Dictionary and data.has("likes"):
		_social_data = data
		# the card's numbers follow
		_social_e["likes"] = int(data.get("likes", 0))
		_social_e["dislikes"] = int(data.get("dislikes", 0))
		_social_e["comments"] = (data.get("comments", []) as Array).size()
		_draw_social()
		return
	var msg := "Could not reach the server (%s)." % _why(result, code)
	if data is Dictionary and data.has("error"):
		msg = str(data["error"])
		msg = msg.substr(0, 1).to_upper() + msg.substr(1) + "."
	if _social_data.is_empty():
		_social_note(msg)
	else:
		_draw_social(msg)


func _draw_social(note := "") -> void:
	var vb := _social_box
	for c in vb.get_children():
		vb.remove_child(c)
		c.queue_free()
	# (CUSTOM BUILD 0.3.1: the right side of the details window, which has
	# the level's name and the Close button itself)
	vb.add_child(_lbl("LIKES AND COMMENTS", 20, GOLD))
	var mine := int(_social_data.get("mine", 0))
	var votes := HBoxContainer.new()
	votes.alignment = BoxContainer.ALIGNMENT_CENTER
	votes.add_theme_constant_override("separation", 16)
	vb.add_child(votes)
	var like := _btn("Like  %d" % int(_social_data.get("likes", 0)), _social_vote.bind(1), GREEN if mine == 1 else SLATE)
	var dislike := _btn("Dislike  %d" % int(_social_data.get("dislikes", 0)), _social_vote.bind(-1), RED if mine == -1 else SLATE)
	for b in [like, dislike]:
		b.custom_minimum_size = Vector2(170, 44)
		votes.add_child(b)
	if note != "":
		var nl := _lbl(note, 16, Color(1, 0.6, 0.5))
		nl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		vb.add_child(nl)
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(0, 240)
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vb.add_child(sc)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 8)
	sc.add_child(list)
	var comments: Array = _social_data.get("comments", [])
	if comments.is_empty():
		list.add_child(_lbl("No comments yet.", 18, Color(0.7, 0.75, 0.85)))
	var me := str(_online_cfg.get("username", "")).to_lower()
	var author_me: bool = me != "" and str(_social_e.get("author", "")).to_lower() == me
	for i in range(comments.size() - 1, -1, -1):    # newest first
		var c: Dictionary = comments[i]
		var top := HBoxContainer.new()
		top.add_theme_constant_override("separation", 6)
		var icon = _skin_icon(str(c.get("skin", "")))
		if icon != null:
			var ir := TextureRect.new()
			ir.texture = icon
			ir.custom_minimum_size = Vector2(32, 32)
			ir.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			ir.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			ir.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
			top.add_child(ir)
		var who := _lbl("%s   %s" % [str(c.get("name", "?")), Online.date_text(int(c.get("at", 0)))], 16, GOLD)
		who.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		top.add_child(who)
		if me != "" and (str(c.get("name", "")).to_lower() == me or author_me):
			var x := _btn("Delete", _social_delete.bind(str(c.get("id", ""))), RED)
			x.add_theme_font_size_override("font_size", 14)
			top.add_child(x)
		list.add_child(top)
		var txt := _lbl(str(c.get("text", "")), 18, Color(0.92, 0.94, 1))
		txt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		txt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		list.add_child(txt)
	var post := HBoxContainer.new()
	post.add_theme_constant_override("separation", 8)
	vb.add_child(post)
	var le := LineEdit.new()
	le.placeholder_text = "Write a comment"
	le.max_length = 300
	le.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	le.text_submitted.connect(func(t): _social_post(t))
	post.add_child(le)
	post.add_child(_btn("Post", func(): _social_post(le.text), GREEN))


# The front-facing first frame of a skin's sheet (as in the corner up top), by
# its armour id; null for an unknown one (comments from before skins were
# sent, or a skin this copy doesn't have).
var _skin_icons := {}


func _skin_icon(id: String) -> Variant:
	if id == "":
		return null
	if _skin_icons.has(id):
		return _skin_icons[id]
	var tex = null
	var cos = load(COSMETICS)
	if cos != null:
		for armor in cos["armors"]:
			if str(armor["armor_id"]) == id and armor["armor_texture"] is Texture2D:
				var sheet: Texture2D = armor["armor_texture"]
				var at := AtlasTexture.new()
				at.atlas = sheet
				at.region = Rect2(Vector2.ZERO, Vector2(sheet.get_size()) / Vector2(6, 7))
				tex = at
	_skin_icons[id] = tex
	return tex


func _close_social() -> void:
	_details_e = {}
	_close_confirm()
	get_viewport().gui_release_focus()
	_fill()    # the cards show the new counts


# Pressing your current vote again takes it back.
func _social_vote(v: int) -> void:
	if not _need_username(_show_details.bind(_social_e)):
		return
	var nv := 0 if int(_social_data.get("mine", 0)) == v else v
	_social_request("/vote", Online.auth_headers(_online_cfg), HTTPClient.METHOD_POST, JSON.stringify({"vote": nv}))


func _social_post(text: String) -> void:
	if text.strip_edges() == "":
		return
	if not _need_username(_show_details.bind(_social_e)):
		return
	# (with the skin you wear, shown beside the comment)
	var skin := str(Stats.save_data.get("equiped_armor", "default"))
	_social_request("/comments", Online.auth_headers(_online_cfg), HTTPClient.METHOD_POST, JSON.stringify({"text": text, "skin": skin}))


func _social_delete(cid: String) -> void:
	if cid == "":
		return
	_social_request("/comments/" + cid, Online.auth_headers(_online_cfg), HTTPClient.METHOD_DELETE, "")


# ---- a public level's leaderboards: the live one and older versions' ----


var _http_times: HTTPRequest
var _times_data: Dictionary = {}
var _times_box: VBoxContainer = null


func _show_times(e: Dictionary) -> void:
	if _base() == "":
		return
	if _http_times == null:
		_http_times = _new_http(_on_times_done)
	_http_times.cancel_request()
	_times_data = {}
	var vb := _popup(BLUE)
	_popup_text(vb, str(e.get("name", "")), "Loading the leaderboard...")
	_times_box = vb
	_http_times.request(_base() + "/api/levels/%s/times" % str(e["id"]), Online.key_headers())


func _on_times_done(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if _times_box == null or not is_instance_valid(_times_box):
		return
	var data = JSON.parse_string(body.get_string_from_utf8()) if body.size() > 0 else null
	if result != HTTPRequest.RESULT_SUCCESS or code != 200 or not (data is Dictionary):
		_times_box.get_child(_times_box.get_child_count() - 1).text = "Could not load the leaderboard (%s)." % _why(result, code)
		return
	_times_data = data
	_times_tab(-1)


# Shows one version's leaderboard: -1 = the live one, else an index into
# "previous" (newest first). A tab per version along the top.
func _times_tab(which: int) -> void:
	var vb := _times_box
	if vb == null or not is_instance_valid(vb):
		return
	var title := str((vb.get_child(0) as Label).text)
	for c in vb.get_children():
		vb.remove_child(c)
		c.queue_free()
	var head := _lbl(title, 26, Color(1, 1, 1))
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(head)
	var tabs := HFlowContainer.new()
	tabs.alignment = FlowContainer.ALIGNMENT_CENTER
	vb.add_child(tabs)
	var previous: Array = _times_data.get("previous", [])
	# tabs only for a level that has been updated (there's something to pick)
	tabs.visible = not previous.is_empty()
	var cur := _btn("Version %d (now)" % int(_times_data.get("version", 1)), _times_tab.bind(-1), GOLD.darkened(0.3) if which == -1 else SLATE)
	tabs.add_child(cur)
	for i in previous.size():
		var p = previous[i]
		var t := _btn("Version %d" % int(p.get("version", 1)), _times_tab.bind(i), GOLD.darkened(0.3) if which == i else SLATE)
		tabs.add_child(t)
	var boards: Dictionary = _times_data.get("current", {}) if which < 0 else previous[which].get("boards", {})
	if which >= 0:
		var note := _lbl("Times from before the update of %s." % Online.date_text(int(previous[which].get("until", 0))), 16, Color(0.75, 0.8, 0.9))
		note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		vb.add_child(note)
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(0, 260)
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vb.add_child(sc)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(list)
	if boards.is_empty():
		list.add_child(_lbl("No times yet.", 18, Color(0.7, 0.75, 0.85)))
	var names := boards.keys()
	names.sort()
	for b in names:
		list.add_child(_lbl(Online.board_mode(str(b)), 20, GOLD))
		var rank := 0
		for r in boards[b]:
			rank += 1
			var row := HBoxContainer.new()
			var who := _lbl("%d. %s" % [rank, str(r.get("name", "?"))], 18, Color(1, 1, 1))
			who.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(who)
			row.add_child(_lbl(str(Utils.format_time(float(r.get("ms", 0)) / 1000.0)), 18, Color(0.85, 0.9, 1)))
			list.add_child(row)
	# CUSTOM BUILD (0.3.1): opened from a level's details: Back goes there
	var close: Button = _btn("Back", _show_details.bind(_details_e), SLATE) if not _details_e.is_empty() else _btn("Close", _close_confirm, SLATE)
	close.custom_minimum_size = Vector2(160, 44)
	close.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	vb.add_child(close)


func _on_back() -> void:
	if _leaving:
		return
	_queue.clear()
	back_btn.text = "Loading..."
	back_btn.disabled = true
	_leaving = true    # _process() switches scene as soon as the load is done


# =====================================================================
# skin
# =====================================================================

func _refresh_skin() -> void:
	skin_lbl.text = ""
	skin_rect.texture = null
	var armor = _armor()
	if armor == null:
		return
	# "Frog Armor" -> "Frog"
	var shown := str(armor["armor_name"]).strip_edges()
	if shown.to_lower().ends_with(" armor"):
		shown = shown.substr(0, shown.length() - 6)
	if shown == "":
		shown = str(armor["armor_id"]).capitalize()
	skin_lbl.text = shown
	var sheet = armor["armor_texture"]
	if sheet is Texture2D:
		# The sheet is 6 x 7 frames; the first frame faces the camera.
		var fs := Vector2(sheet.get_size()) / Vector2(6, 7)
		var at := AtlasTexture.new()
		at.atlas = sheet
		at.region = Rect2(Vector2.ZERO, fs)
		skin_rect.texture = at


func _open_wardrobe() -> void:
	if wardrobe == null:
		var ps = load(WARDROBE_SCENE)
		if not (ps is PackedScene):
			info_lbl.text = "Could not open the wardrobe."
			return
		wardrobe = ps.instantiate()
		wd_root.add_child(wardrobe)
		var close := _btn("Done", _close_wardrobe, GREEN)
		_place(close, 1, 0, 1, 0, -220, 24, -24, 80)
		wd_root.add_child(close)
	wd_root.visible = true
	wardrobe.show()
	if wardrobe.has_method("focus"):
		wardrobe.focus()


func _close_wardrobe() -> void:
	if wardrobe != null:
		wardrobe.hide()
	wd_root.visible = false
	get_viewport().gui_release_focus()
	# The wardrobe changes Stats in memory; write it the way the game does.
	SaveAndLoad.update_save_data()
	_refresh_skin()
	_refresh_user()

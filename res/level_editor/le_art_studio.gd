extends Control
# CUSTOM BUILD (0.3.1): the Art Studio, where art is made, edited and kept.
#
# One screen used in two places: the Art Studio tab of the level editor's
# menu screen (level_select.gd), and over a level in the editor (the Art
# panel's "Art Studio" button, level_editor.gd), where it can also put a
# piece into the level ("Use in level").
#
# Left: buttons that make new art (the Blocks, Decorations and Objects, spikes first in Objects:
# recolour windows, which used to live in the editor) and your library
# (le_art.gd): your own art first, then art from levels you've played.
# Right: the piece you picked, with Edit (your own art: saves its next
# version), Edit a copy, Rename, Delete, and which of your levels use it,
# with a button that updates them to its newest version.
#
# Windows (the painter, recolours, questions) open over the whole screen,
# in modal_parent. The host forwards nothing: keys are taken in _input.

const Art = preload("res://level_editor/le_art.gd")
const Painter = preload("res://level_editor/le_painter.gd")
const Thumbs = preload("res://level_editor/le_thumbs.gd")
const LeOnline = preload("res://level_editor/le_online.gd")
const Names = preload("res://level_editor/le_names.gd")    # style, object and spike names
const DECOR_SHEET := "res://assets/art/tilesets/scatter.png"
const PAINT_MAX := 256
const ART_KINDS := [["", "All kinds"], ["blocks", "Block styles"], ["image", "Decorations"], ["object", "Objects"], ["spikes", "Spike skins"], ["recolour", "Recolors"]]
const ART_KIND_NAMES := {"image": "Decoration", "blocks": "Block style", "object": "Object", "recolour": "Recolor", "spikes": "Spike skin"}
# picture frames for paintings: [outline, frame, light edge, dark edge]
const FRAMES := [["Grey frame", "1e1e1e", "707070", "8c8c8c", "4c4c4c"], ["Wood frame", "1f140a", "6b4a2b", "8a6238", "4a3119"],
	["Gold frame", "2a1f05", "c9a227", "e8c955", "8f7216"]]
const RC_TITLES := {"decoration": ["RECOLOR A DECORATION", "A copy of one of your decorations in other colors."],
	"blocks": ["RECOLOR A BLOCK STYLE", "It keeps joining up and its slopes."],
	"spikes": ["RECOLOR SPIKES", "A spike skin in other colors; the hitbox stays the game's."],
	"objects": ["RECOLOR AN OBJECT", "One of the game's objects in other colors. It works exactly as before."]}
const GREEN := Color(0.2, 0.58, 0.3)
const BLUE := Color(0.22, 0.42, 0.75)
const RED := Color(0.7, 0.24, 0.24)
const GOLD := Color(1.0, 0.82, 0.3)
const SLATE := Color(0.2, 0.23, 0.32)
const PURPLE := Color(0.46, 0.3, 0.68)    # (CUSTOM BUILD 0.3.1: Recolour buttons)

signal use_art(id: String)                       # in the editor: place this piece
signal piece_updated(piece: String, new_id: String)   # a piece has a new version (or levels were updated to it)
signal library_changed
signal closed                                    # in the editor: "Back to level" / Esc
signal note(msg: String, secs: float)

var in_editor := false
var modal_parent: Control = null     # where windows open (the whole screen)
var current_level := ""              # in the editor: the open level (updated there, not on disk)

var modal: Control = null
var confirm: Control = null
var insp: VBoxContainer = null       # where _row puts its rows
var _theme: Theme
var _search := ""
var _picked := ""                    # the library id shown on the right
var kind_opt: OptionButton
var groups: VBoxContainer
var details: VBoxContainer
var info_lbl: Label
var search_edit: LineEdit = null
var _menu: PopupMenu
var _menu_id := ""
var _icons := {}
var _painter = null                  # the open pixel painter
var _painter_as := {}                # what its picture becomes: {kind, base, piece, v, orig}
var _dialog: FileDialog = null
var _dialog_cb := Callable()
var _rc := {}                        # the recolour being made
var _rc_preview: TextureRect = null
var _pending := {}
static var _bases_cache = null      # the game's block styles to start from (worked out once)


# ---- set up ----

# editor_mode: shown over a level (Use in level, Back to level, its own search).
func setup(parent: Control, editor_mode: bool, level_path := "") -> void:
	modal_parent = parent
	in_editor = editor_mode
	current_level = level_path


func _ready() -> void:
	_theme = _make_theme()
	theme = _theme
	var hb := HBoxContainer.new()
	_place(hb, 0, 0, 1, 1, 0, 0, 0, 0)
	hb.add_theme_constant_override("separation", 14)
	add_child(hb)
	var left := _vbox()
	left.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_theme_constant_override("separation", 10)
	hb.add_child(left)

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 8)
	left.add_child(top)
	if in_editor:
		var title := _head("ART STUDIO")
		title.clip_text = false    # (a clipped label in a row would get no width)
		top.add_child(title)
		var g := Control.new()
		g.custom_minimum_size = Vector2(12, 0)
		top.add_child(g)
	# (CUSTOM BUILD 0.3.1: Blocks, Decorations, Objects (spikes are in Objects), and bigger;
	# inside the editor, where the top row also has the search and Back to
	# level, on a row of their own)
	var make_row := top
	if in_editor:
		make_row = HBoxContainer.new()
		make_row.add_theme_constant_override("separation", 8)
		left.add_child(make_row)
	make_row.add_child(_lbl("Make new:"))
	# (spikes are the first entry in Objects)
	for b in [["+  Blocks", _show_block_style, "A block style of your own"],
			["+  Decorations", _show_decoration_menu, "Pictures that decorate a level"],
			["+  Objects", _show_object_menu, "Spikes or one of the game's objects drawn your way, or in other colors"]]:
		var bt := _btn(str(b[0]), b[1], str(b[2]))
		bt.custom_minimum_size = Vector2(170, 52)
		bt.add_theme_font_size_override("font_size", 21)
		_paint(bt, GREEN)    # (CUSTOM BUILD 0.3.1: stands out from the rest)
		make_row.add_child(bt)
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(gap)
	kind_opt = OptionButton.new()
	kind_opt.focus_mode = Control.FOCUS_NONE
	for k in ART_KINDS:
		kind_opt.add_item(str(k[1]))
	kind_opt.custom_minimum_size = Vector2(190, 0)
	kind_opt.item_selected.connect(func(_i): _refresh_list())
	top.add_child(kind_opt)
	if in_editor:
		search_edit = LineEdit.new()
		search_edit.placeholder_text = "search my art"
		search_edit.custom_minimum_size = Vector2(220, 0)
		search_edit.text_changed.connect(set_search)
		top.add_child(search_edit)
		var back := _btn("Back to level", func(): closed.emit(), "Esc")
		_paint(back, BLUE)
		back.custom_minimum_size = Vector2(160, 38)
		top.add_child(back)

	var lp := PanelContainer.new()
	lp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	lp.add_theme_stylebox_override("panel", _flat(Color(0.08, 0.095, 0.14), 8, Color(1, 1, 1, 0.06), 1))
	left.add_child(lp)
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	lp.add_child(sc)
	groups = _vbox()
	groups.add_theme_constant_override("separation", 8)
	sc.add_child(groups)
	info_lbl = _hint("")
	left.add_child(info_lbl)

	var side := PanelContainer.new()
	side.custom_minimum_size = Vector2(460, 0)
	side.add_theme_stylebox_override("panel", _flat(Color(0.1, 0.12, 0.18), 8, Color(1, 1, 1, 0.08), 1))
	hb.add_child(side)
	var ss := ScrollContainer.new()
	ss.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	side.add_child(ss)
	var mc := MarginContainer.new()
	mc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for s in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		mc.add_theme_constant_override(s, 8)
	ss.add_child(mc)
	details = _vbox()
	details.add_theme_constant_override("separation", 10)
	mc.add_child(details)

	_menu = PopupMenu.new()
	_menu.id_pressed.connect(_on_menu)
	add_child(_menu)
	refresh()
	# the block styles' list, worked out now (after this frame) so the Blocks
	# button opens at once
	_block_bases.call_deferred()


func set_search(t: String) -> void:
	_search = t.strip_edges().to_lower()
	_refresh_list()


# Show this piece on the right (e.g. "Edit in Art Studio" on placed art).
func pick(id: String) -> void:
	var lid := id
	if not Art.index().has(lid):
		var e = Art.extra.get(id)
		lid = Art.lib_id_of_piece(Art.piece_of(id, e))
	_picked = lid
	refresh()


func refresh() -> void:
	if groups == null:
		return
	_refresh_list()
	_show_details()


func _author() -> String:
	return str(LeOnline.load_cfg().get("username", ""))


func _note(msg: String, secs := 4.0) -> void:
	note.emit(msg, secs)


# ---- keys ----

func _input(event) -> void:
	if not (event is InputEventKey):
		return
	if not is_visible_in_tree() and modal == null and confirm == null:
		return
	var fo := get_viewport().gui_get_focus_owner()
	var typing := fo is LineEdit or fo is TextEdit
	if event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		if confirm != null:
			get_viewport().set_input_as_handled()
			_close_confirm()
		elif _painter != null and is_instance_valid(_painter):
			# in the painter Esc only puts the selection down (Back closes
			# it), so a drawing isn't lost by accident
			get_viewport().set_input_as_handled()
			_painter.key(event)
		elif modal != null:
			get_viewport().set_input_as_handled()
			_close_modal()
		elif in_editor:
			get_viewport().set_input_as_handled()
			closed.emit()
		return
	if _painter != null and is_instance_valid(_painter) and modal != null and confirm == null:
		if not typing:
			get_viewport().set_input_as_handled()
			_painter.key(event)
		return
	# over a level, the level's keys wait until the studio is closed
	if in_editor and not typing:
		get_viewport().set_input_as_handled()


# ---- the library ----

func _icon(id: String) -> Variant:
	if _icons.has(id):
		return _icons[id]
	var e = Art.lib_entry(id)
	var ic = Art.icon_of(id, e)
	if ic == null and e is Dictionary and str(e.get("kind")) == "blocks":
		var img = Art.decode_image(str(e.get("img", "")))
		if img != null:
			ic = ImageTexture.create_from_image(img)
	_icons[id] = ic
	return ic


func _refresh_list() -> void:
	if groups == null:
		return
	for c in groups.get_children():
		groups.remove_child(c)
		c.queue_free()
	var want := str(ART_KINDS[maxi(0, kind_opt.selected)][0])
	var idx := Art.index()
	var mine := []
	var by_level := {}
	var levels := []
	for id in idx.keys():
		var e = idx[id]
		if not (e is Dictionary) or (want != "" and str(e.get("kind")) != want):
			continue
		if _search != "" and not str(e.get("name", "")).to_lower().contains(_search) and not str(e.get("author", "")).to_lower().contains(_search):
			continue
		if bool(e.get("mine", false)):
			mine.append(str(id))
			continue
		var from = e.get("from", {})
		var key := str(from.get("level", "a level")) if from is Dictionary else "a level"
		if not by_level.has(key):
			by_level[key] = []
			levels.append(key)
		by_level[key].append(str(id))
	mine.sort_custom(func(a, b): return int(idx[a].get("added", 0)) > int(idx[b].get("added", 0)))
	_group("MY ART", mine, idx, "")
	levels.sort()
	for lvl in levels:
		_group("FROM " + str(lvl).to_upper(), by_level[lvl], idx, str(lvl))
	info_lbl.text = "Library: %d pieces, %.0f KB. Click a piece to see it; right-click for more.%s" % [idx.size(), Art.lib_bytes() / 1024.0,
		"  Double-click puts it in the level." if in_editor else ""]


func _group(title: String, ids: Array, idx: Dictionary, level_key: String) -> void:
	var hb := HBoxContainer.new()
	var hl := _head(title)
	hl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(hl)
	if level_key != "" and not ids.is_empty():
		var del := _btn("Delete all", _confirm.bind("Delete all %d pieces from %s from your art? Levels that use them keep them." % [ids.size(), level_key], "Delete", _delete_many.bind(ids)))
		_paint(del, RED)
		hb.add_child(del)
	groups.add_child(hb)
	if ids.is_empty():
		var msg := "Nothing yet. Make something with the buttons at the top."
		if _search != "" or kind_opt.selected > 0:
			msg = "Nothing matches."
		groups.add_child(_hint(msg))
		return
	var il := ItemList.new()
	il.focus_mode = Control.FOCUS_NONE
	il.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	il.fixed_icon_size = Vector2i(72, 72)
	il.icon_mode = ItemList.ICON_MODE_TOP
	il.max_columns = 0
	il.same_column_width = true
	il.fixed_column_width = 136
	il.max_text_lines = 2
	il.auto_height = true
	il.allow_rmb_select = true
	il.add_theme_font_size_override("font_size", 15)
	for id in ids:
		var e: Dictionary = idx[id]
		var v := Art.version_of(e)
		var i := il.add_item(str(e.get("name", "Art")) + ("  v%d" % v if v > 1 else ""), _icon(id))
		il.set_item_metadata(i, id)
		var who := str(e.get("author", ""))
		il.set_item_tooltip(i, "%s%s" % [ART_KIND_NAMES.get(str(e.get("kind")), "Art"), (" by " + who) if who != "" else ""])
		if id == _picked:
			il.select(i)
	il.item_clicked.connect(_on_clicked.bind(il))
	il.item_activated.connect(func(i): _on_activated(str(il.get_item_metadata(i))))
	groups.add_child(il)


func _on_clicked(i: int, _at: Vector2, button: int, il: ItemList) -> void:
	var id := str(il.get_item_metadata(i))
	_picked = id
	for c in groups.get_children():
		if c is ItemList and c != il:
			c.deselect_all()
	_show_details()
	if button == MOUSE_BUTTON_RIGHT:
		_menu_id = id
		_menu.clear()
		if in_editor:
			_menu.add_item("Use in level", 0)
		if Art.is_mine(id):
			_menu.add_item("Edit", 1)
		_menu.add_item("Edit a copy", 2)
		_menu.add_item("Rename...", 3)
		_menu.add_item("Delete from my art", 4)
		_menu.popup(Rect2i(Vector2i(get_viewport().get_mouse_position()), Vector2i(1, 1)))


func _on_activated(id: String) -> void:
	if in_editor:
		use_art.emit(id)
	elif Art.is_mine(id):
		_edit(id, false)


func _on_menu(which: int) -> void:
	var id := _menu_id
	match which:
		0:
			use_art.emit(id)
		1:
			_edit(id, false)
		2:
			_edit(id, true)
		3:
			_ask_rename(id)
		4:
			_ask_delete(id)


func _ask_rename(id: String) -> void:
	var e = Art.index().get(id)
	_prompt("Rename this art", str(e.get("name", "")) if e is Dictionary else "", _rename.bind(id))


func _rename(t: String, id: String) -> void:
	Art.lib_rename(id, t)
	_icons.erase(id)
	refresh()
	library_changed.emit()


func _ask_delete(id: String) -> void:
	_confirm("Delete this art from your library? Levels that use it keep it.", "Delete", _delete_many.bind([id]))


func _delete_many(ids: Array) -> void:
	for id in ids:
		Art.lib_delete(str(id))
		_icons.erase(str(id))
		if str(id) == _picked:
			_picked = ""
	refresh()
	library_changed.emit()


# ---- the piece picked ----

func _show_details() -> void:
	if details == null:
		return
	for c in details.get_children():
		details.remove_child(c)
		c.queue_free()
	var idx := Art.index()
	if _picked == "" or not idx.has(_picked):
		_picked = ""
		details.add_child(_head("ART STUDIO"))
		details.add_child(_hint("Click a piece of art to see it here, or make a new one with the buttons at the top."))
		details.add_child(_hint("Your art lives here, outside any level. Edit your own and it gets a new version; your levels that use it can be updated to it."))
		details.add_child(_hint("A level keeps its own copy of the art it uses, so a level you share always looks right."))
		return
	var e: Dictionary = idx[_picked]
	var mine := bool(e.get("mine", false))
	var frame := PanelContainer.new()
	frame.add_theme_stylebox_override("panel", _flat(Color(0.05, 0.06, 0.09), 6, Color(1, 1, 1, 0.06), 1))
	details.add_child(frame)
	var tr := TextureRect.new()
	tr.texture = _big_picture(_picked)
	tr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.custom_minimum_size = Vector2(0, 240)
	frame.add_child(tr)
	var nm := _head(str(e.get("name", "Art")))
	nm.add_theme_font_size_override("font_size", 24)
	nm.clip_text = false
	nm.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	details.add_child(nm)
	var v := Art.version_of(e)
	details.add_child(_lbl("%s, version %d" % [ART_KIND_NAMES.get(str(e.get("kind")), "Art"), v]))
	var who := str(e.get("author", ""))
	if who != "":
		details.add_child(_lbl("Made by " + who, Color(0.85, 0.9, 1)))
	if str(e.get("orig", "")) != "":
		details.add_child(_hint("A copy of art by %s, who is credited too." % str(e["orig"])))
	var from = e.get("from", {})
	if not mine and from is Dictionary and str(from.get("level", "")) != "":
		details.add_child(_hint("From the level \"%s\"." % str(from["level"])))
	if e.has("updated"):
		details.add_child(_hint("Updated %s." % LeOnline.date_text(int(e["updated"]))))

	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", 6)
	row.add_theme_constant_override("v_separation", 6)
	details.add_child(row)
	if in_editor:
		var use := _btn("Use in level", func(): use_art.emit(_picked), "Double-click does this too")
		_paint(use, GREEN)
		row.add_child(use)
	if mine:
		var ed := _btn("Edit", _edit.bind(_picked, false), "Saves version %d of this piece" % (v + 1))
		_paint(ed, BLUE)
		row.add_child(ed)
	row.add_child(_btn("Edit a copy", _edit.bind(_picked, true), "A new piece of your own, made from this one"))
	row.add_child(_btn("Rename...", _ask_rename.bind(_picked)))
	var del := _btn("Delete", _ask_delete.bind(_picked))
	_paint(del, RED)
	row.add_child(del)
	if not mine:
		details.add_child(_hint("Someone else's art: use it as it is, or edit a copy of your own (they're credited)."))
	details.add_child(HSeparator.new())
	_show_uses(e, v)


# The library picture, big: a block style or a recolour as a block of it.
func _big_picture(id: String) -> Variant:
	var e = Art.lib_entry(id)
	if e is Dictionary and str(e.get("kind")) in ["image", "spikes"]:
		return Art.texture_of(id, e)
	return _icon(id)


# Which of your levels use the picked piece, and which version.
func _show_uses(e: Dictionary, newest: int) -> void:
	details.add_child(_head("USED IN MY LEVELS"))
	var piece := Art.piece_of(_picked, e)
	var stale := {}     # path -> old id
	var any := false
	for lv in Thumbs.all_custom_levels():
		var path := str(lv[0])
		var u := Art.level_file_uses(path)
		if not u.has(piece):
			continue
		any = true
		var lv_v := int(u[piece][1])
		var old := lv_v < newest and str(u[piece][0]) != _picked
		var open_now := in_editor and path == current_level
		var text := "%s: version %d" % [str(lv[1]), lv_v]
		if old:
			text += " (older)"
		if open_now:
			text += " (open now; as last saved)"
		var l := _lbl(text, Color(1, 0.8, 0.55) if old else Color(0.75, 0.95, 0.78))
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		details.add_child(l)
		if old:
			stale[path] = str(u[piece][0])
	if not any:
		details.add_child(_hint("None of your saved levels use it yet."))
		return
	if not stale.is_empty():
		var b := _btn("Update %d level%s to version %d" % [stale.size(), "" if stale.size() == 1 else "s", newest], _confirm.bind(
			"Update %d of your levels to version %d of this art? Copies you've shared online change when you share them again." % [stale.size(), newest],
			"Update", _update_levels.bind(stale)))
		_paint(b, GREEN)
		details.add_child(b)
	else:
		details.add_child(_hint("All of them have the newest version."))


func _update_levels(stale: Dictionary) -> void:
	var n := 0
	for path in stale.keys():
		if in_editor and str(path) == current_level:
			# the level open in the editor is updated there (and saved with it)
			n += 1
			continue
		if Art.update_level_file(str(path), {str(stale[path]): _picked}):
			n += 1
	var e = Art.index().get(_picked)
	piece_updated.emit(Art.piece_of(_picked, e), _picked)
	_note("Updated %d level%s." % [n, "" if n == 1 else "s"], 3.0)
	_show_details()


# ---- editing ----

# as_copy: a new piece of your own; else (your own art) its next version.
func _edit(id: String, as_copy: bool) -> void:
	var e = Art.lib_entry(id)
	if not (e is Dictionary):
		_note("That art is missing from your library.")
		return
	if not as_copy and not Art.is_mine(id):
		return
	var kind := str(e.get("kind"))
	var orig := str(e.get("orig", ""))
	var who := str(e.get("author", ""))
	var me := _author()
	var as_kind := {"kind": kind, "base": str(e.get("base", ""))}
	var title := ""
	var nm := str(e.get("name", "Art"))
	if as_copy:
		as_kind["piece"] = ""
		as_kind["v"] = 1
		as_kind["orig"] = orig if orig != "" else (who if who != "" and who.to_lower() != me.to_lower() else "")
		title = "EDIT A COPY: " + nm.to_upper()
		nm += " (copy)"
	else:
		as_kind["piece"] = Art.piece_of(id, e)
		as_kind["v"] = Art.version_of(e) + 1
		as_kind["orig"] = orig
		as_kind["author"] = who
		title = "EDIT %s (SAVES VERSION %d)" % [nm.to_upper(), int(as_kind["v"])]
	if kind == "recolour":
		_show_recolour(_rc_category(str(e.get("base", ""))), {"base": str(e.get("base", "")), "recipe": Art.recipe_of(e), "name": nm, "as": as_kind})
		return
	var img = Art.decode_image(str(e.get("img", "")))
	if img == null:
		_note("Could not open that art.")
		return
	# CUSTOM BUILD (0.3.2): a decoration opens on a canvas with room around it
	if kind == "image":
		img = _on_canvas(img)
	_open_painter(img, title, nm, as_kind)


func _rc_category(base: String) -> String:
	if base.begins_with("terrain:"):
		return "blocks"
	if base.begins_with("spikes:"):
		return "spikes"
	if base.begins_with("art:"):
		return "decoration"
	return "objects"


# Into the library (yours), picked on the right.
func _add_art(r: Array) -> void:
	var id := str(r[0])
	var e: Dictionary = r[1]
	var edited := Art.version_of(e) > 1 and Art.lib_id_of_piece(Art.piece_of(id, e)) != ""
	Art.lib_add(id, e, {})
	_icons.erase(id)
	_picked = id
	refresh()
	library_changed.emit()
	if edited:
		piece_updated.emit(Art.piece_of(id, e), id)
		_note("Saved version %d of %s." % [Art.version_of(e), str(e.get("name", ""))], 3.0)
	else:
		_note("Added to your art: %s." % str(e.get("name", "")), 3.0)


# An entry made from what a window made: a new piece, a copy, or a version.
func _entry(kind: String, nm: String, img: Image, base: String, as_kind: Dictionary) -> Array:
	var who := str(as_kind.get("author", ""))
	if who == "":
		who = _author()
	var r := Art.make_image_entry(kind, nm, who, img, base, str(as_kind.get("piece", "")), int(as_kind.get("v", 1)))
	if str(as_kind.get("orig", "")) != "":
		r[1]["orig"] = str(as_kind["orig"])
	# CUSTOM BUILD (0.3.1): an object keeps where each of its pictures is on
	# the sheet, and which frame is its icon
	if kind == "object":
		var sh = Art.object_sheet(base.substr(7))
		if sh is Dictionary:
			r[1]["layout"] = sh["layout"]
			if not (sh["used"] as Array).is_empty():
				var fr: Rect2i = sh["used"][0]
				r[1]["frame"] = [fr.position.x, fr.position.y, fr.size.x, fr.size.y]
	return r


# ---- files ----

func _file(file_mode: int, filters: Array, default_name: String, cb: Callable) -> void:
	if _dialog == null:
		_dialog = FileDialog.new()
		_dialog.access = FileDialog.ACCESS_FILESYSTEM
		_dialog.use_native_dialog = true
		_dialog.file_selected.connect(_on_dialog_file)
		add_child(_dialog)
	_dialog.file_mode = file_mode
	_dialog.filters = PackedStringArray(filters)
	_dialog.current_file = default_name
	_dialog_cb = cb
	_dialog.popup_centered(Vector2i(1000, 700))


func _on_dialog_file(path: String) -> void:
	if _dialog_cb.is_valid():
		_dialog_cb.call(path)


func _save_png(path: String, img: Image) -> void:
	var p := path if path.get_extension().to_lower() == "png" else path + ".png"
	if img.save_png(p) == OK:
		_note("Saved %s (%d x %d)." % [p.get_file(), img.get_width(), img.get_height()], 4.0)
	else:
		_note("Could not save %s." % p)


func _load_picture(path: String) -> Variant:
	var img := Image.load_from_file(path)
	if img == null or img.is_empty():
		_note("Could not read that picture.")
		return null
	img.convert(Image.FORMAT_RGBA8)
	return img


func _slug(s: String) -> String:
	var out := ""
	for ch in s.strip_edges().to_lower():
		if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9") or ch == "_" or ch == "-":
			out += ch
		elif ch == " ":
			out += "_"
	return out.lstrip("_")


# ---- decorations ----

func _show_decoration_menu() -> void:
	_close_modal()
	var shell := _modal_shell(Vector2(620, 340))
	modal = shell[0]
	var vb: VBoxContainer = shell[1]
	vb.add_child(_head("DECORATIONS"))
	var rc := _btn("Recolor a decoration...", _show_recolour.bind("decoration"))
	rc.disabled = _rc_bases("decoration").is_empty()
	rc.tooltip_text = "" if not rc.disabled else "Import or draw a decoration first."
	_top_actions(vb, [_btn("Draw decoration", _draw_new), rc])
	vb.add_child(_hint("Pictures to decorate a level. They're looks only: the knight goes straight through them."))
	_modal_bottom_files(vb, [_btn("Import decoration...", _import), _btn("Export decorations sheet...", _export_decorations)])


func _export_decorations() -> void:
	var t = load(DECOR_SHEET) if ResourceLoader.exists(DECOR_SHEET) else null
	if not (t is Texture2D):
		_note("Could not find the decorations sheet.")
		return
	var img: Image = t.get_image()
	if img == null:
		return
	img = img.duplicate()
	if img.is_compressed():
		img.decompress()
	_file(FileDialog.FILE_MODE_SAVE_FILE, ["*.png ; PNG pictures"], "decorations_sheet.png", _save_png.bind(img))


func _import() -> void:
	_file(FileDialog.FILE_MODE_OPEN_FILE, ["*.png, *.webp, *.jpg, *.jpeg ; Pictures"], "", _on_import_file)


func _on_import_file(path: String) -> void:
	var img = _load_picture(path)
	if img == null:
		return
	if img.get_width() > Art.MAX_SIDE or img.get_height() > Art.MAX_SIDE:
		_note("That picture is %d x %d; the most is %d x %d. Make it smaller first." % [img.get_width(), img.get_height(), Art.MAX_SIDE, Art.MAX_SIDE], 6.0)
		return
	_close_modal()
	var shell := _modal_shell(Vector2(700, 640))
	modal = shell[0]
	var vb: VBoxContainer = shell[1]
	vb.add_child(_head("IMPORT A DECORATION  (%d x %d)" % [img.get_width(), img.get_height()]))
	var tr := TextureRect.new()
	tr.texture = ImageTexture.create_from_image(img)
	tr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.custom_minimum_size = Vector2(0, 320)
	tr.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_child(tr)
	var le := LineEdit.new()
	le.text = path.get_file().get_basename()
	insp = vb
	_row("Name", le)
	var labels := ["Decoration (as it is)"]
	var vals := [-1]
	for i in FRAMES.size():
		labels.append("Painting: " + str(FRAMES[i][0]))
		vals.append(i)
	_pending = {"frame": -1}
	_row("Use as", _choice(labels, vals, -1, func(v): _pending["frame"] = int(v)))
	insp = null
	vb.add_child(_hint("Pixel art stays sharp. Decorations and paintings are looks only: the knight goes straight through them."))
	_modal_bottom(vb, [_btn("Add to my art", func(): _finish_import(img, le.text)), _btn("Cancel", _close_modal)])


func _finish_import(img: Image, nm: String) -> void:
	var fr := int(_pending.get("frame", -1))
	var pic := img
	if fr >= 0:
		pic = _framed(img, fr)
	_close_modal()
	var art_name := nm.strip_edges() if nm.strip_edges() != "" else "Picture"
	_add_art(_entry("image", art_name, pic, "", {}))


# A picture in a frame like the game's paintings: a dark outline, a frame
# lit on its top and left, and a dark line around the picture.
func _framed(img: Image, style: int) -> Image:
	var st: Array = FRAMES[clampi(style, 0, FRAMES.size() - 1)]
	var b := 3
	var w := img.get_width() + b * 2
	var h := img.get_height() + b * 2
	var out := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var outline := Color.html(str(st[1]))
	var frame := Color.html(str(st[2]))
	var light := Color.html(str(st[3]))
	var dark := Color.html(str(st[4]))
	for y in h:
		for x in w:
			var d := mini(mini(x, y), mini(w - 1 - x, h - 1 - y))
			if d >= b:
				continue
			var c := frame
			if d == 0:
				c = outline
			elif d == 1:
				c = dark if (x == w - 2 or y == h - 2) else light
			elif d == 2:
				c = outline.lerp(frame, 0.35)
			out.set_pixel(x, y, c)
	out.blit_rect(img, Rect2i(Vector2i.ZERO, img.get_size()), Vector2i(b, b))
	return out


# ---- the pixel painter ----

# CUSTOM BUILD (0.3.2): a new decoration starts on a roomy canvas, with no
# size to pick first: the painter's "Bigger canvas" doubles it, and saving
# trims it to what's drawn (_trim_drawing). (0.3.2 had size sliders for a
# while, and before that a typed "32 x 32".)
# Mod build (friends test, 2026-12-10): 2 x 2 blocks; it grows by itself
# when drawing reaches its edge (le_painter.gd _grow_at_edge).
const CANVAS := 32


func _draw_new() -> void:
	var img := Image.create(CANVAS, CANVAS, false, Image.FORMAT_RGBA8)
	_open_painter(img, "NEW DECORATION", "My drawing", {"kind": "image"})


# A decoration of yours on a canvas to edit it on: in the middle, with room
# around it (128 x 128, or 256 x 256 for a big one; never smaller than it).
func _on_canvas(img: Image) -> Image:
	var side := CANVAS if img.get_width() <= CANVAS - 16 and img.get_height() <= CANVAS - 16 else PAINT_MAX
	var w := maxi(side, img.get_width())
	var h := maxi(side, img.get_height())
	var out := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var src := img.duplicate()
	if src.is_compressed():
		src.decompress()
	src.convert(Image.FORMAT_RGBA8)
	out.blit_rect(src, Rect2i(Vector2i.ZERO, src.get_size()), Vector2i((w - src.get_width()) / 2, (h - src.get_height()) / 2))
	return out


# A drawing cut down to what's drawn on it, rounded up to even sizes (a
# decoration is placed by its middle; an odd size would put that between
# pixels). null when nothing is drawn.
func _trim_drawing(img: Image) -> Variant:
	var u := img.get_used_rect()
	if u.size == Vector2i.ZERO:
		return null
	var w := u.size.x + (u.size.x % 2)
	var h := u.size.y + (u.size.y % 2)
	var out := Image.create(w, h, false, Image.FORMAT_RGBA8)
	out.blit_rect(img, u, Vector2i.ZERO)
	return out


func _open_painter(img: Image, title: String, default_name: String, as_kind: Dictionary) -> void:
	_close_modal()
	var shell := _modal_shell(Vector2(1500, 1000))
	modal = shell[0]
	var vb: VBoxContainer = shell[1]
	vb.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var p = Painter.new()
	vb.add_child(p)
	# a block style's sheet shows which tiles count, and the game's own
	var guide := {}
	if str(as_kind.get("kind")) == "blocks":
		var base := str(as_kind.get("base", ""))
		guide = {"used": Art.used_tiles(base), "reference": Art.full_template(base)}
	# CUSTOM BUILD (0.3.1): an object: every picture it has, frames in gold
	# boxes, its hitboxes (H) and the names of its pictures
	if str(as_kind.get("kind")) == "object":
		var sh = Art.object_sheet(str(as_kind.get("base", "")).substr(7))
		if sh is Dictionary:
			guide = {"used": sh["used"], "reference": sh["reference"], "hitboxes": sh["hitboxes"], "labels": sh["labels"], "fit": true, "plain_h": sh["plain_h"]}
	# CUSTOM BUILD (0.3.2): a decoration: a canvas (Bigger canvas; trimmed
	# when saved, see _on_painter_saved)
	if str(as_kind.get("kind")) == "image":
		guide = {"canvas": true}
	# a spike skin: the spikes' hitbox too (H)
	if str(as_kind.get("kind")) == "spikes":
		guide = {"hitboxes": Art.spike_hitboxes(img.get_size())}
	p.setup(img, title, default_name, guide)
	p.saved.connect(_on_painter_saved)
	# CUSTOM BUILD (0.3.1): its Back goes to the window it was opened from
	# (editing a piece of your art: back to the library)
	var back: Callable = _close_modal
	if not as_kind.has("piece"):
		match str(as_kind.get("kind")):
			"image":
				back = _show_decoration_menu
			"blocks":
				back = _show_block_style
			"object":
				back = _show_object_menu
			"spikes":
				back = _show_spike_skin
	p.closed.connect(back)
	_painter = p
	_painter_as = as_kind


func _on_painter_saved(img: Image, nm: String) -> void:
	var as_kind := _painter_as
	# CUSTOM BUILD (0.3.2): a decoration is saved at the size of what's drawn
	if str(as_kind.get("kind", "image")) == "image":
		var cut = _trim_drawing(img)
		if cut == null:
			_note("Draw something first: the canvas is empty.")
			return
		img = cut
	_close_modal()
	_add_art(_entry(str(as_kind.get("kind", "image")), nm, img, str(as_kind.get("base", "")), as_kind))


# ---- recolours ----

# What a recolour can start from, by menu: "decoration" (your own
# decorations), "blocks", "spikes" or "objects". [[label, base], ...]
func _rc_bases(category: String) -> Array:
	var out := []
	match category:
		"decoration":
			var idx := Art.index()
			for id in idx.keys():
				if idx[id] is Dictionary and str(idx[id].get("kind")) == "image":
					out.append([str(idx[id].get("name", "Decoration")), "art:" + str(id)])
		"blocks":
			for b in _block_bases():
				out.append([str(b[0]), "terrain:" + str(b[1])])
		"spikes":
			var names: Array = Names.SPIKE_NAMES
			for i in names.size():
				out.append([str(names[i]), "spikes:%d" % i])
		"objects":
			for o in _objects():
				out.append([str(o[0]), "object:" + str(o[1])])
	return out


# The game's objects that can be recoloured: [[label, scene], ...], in the
# editor's palette order.
func _objects() -> Array:
	var found := []
	_scan_tscn("res://items", found)
	found.sort()
	var first: Array = Names.PALETTE_FIRST
	var hidden: Array = Names.PALETTE_HIDDEN
	var names: Dictionary = Names.PALETTE_NAMES
	var order := []
	for want in first:
		for p in found:
			if str(p).get_file().get_basename() == str(want):
				order.append(p)
	for p in found:
		var b := str(p).get_file().get_basename()
		if not first.has(b) and not hidden.has(b):
			order.append(p)
	var out := []
	for p in order:
		var b := str(p).get_file().get_basename()
		if b == "spikes":
			continue
		out.append([str(names.get(p, names.get(b, b.capitalize()))), str(p)])
	return out


func _scan_tscn(dir: String, out: Array) -> void:
	var da := DirAccess.open(dir)
	if da == null:
		return
	# Mod build: in the exported game a scene is listed as x.tscn.remap (Mod API's ExportCompat).
	for f in preload("res://sfmods/modapi/export_compat.gd").scene_files(da):
		if f.ends_with(".tscn"):
			out.append(dir.path_join(f))
	for sub in da.get_directories():
		if not sub.begins_with(".") and sub != "custom":
			_scan_tscn(dir.path_join(sub), out)


func _spike_image(i: int) -> Variant:
	var sc = load("res://items/spikes.gd")
	var arr = preload("res://sfmods/modapi/export_compat.gd").script_constants(sc).get("sprites") if sc != null else null   # Mod build: Mod API extends spikes.gd
	if not (arr is Array) or i < 0 or i >= arr.size() or not (arr[i] is Texture2D):
		return null
	var img: Image = arr[i].get_image()
	if img == null:
		return null
	img = img.duplicate()
	if img.is_compressed():
		img.decompress()
	img.convert(Image.FORMAT_RGBA8)
	return img


func _rc_base_image(base: String) -> Variant:
	if base.begins_with("terrain:"):
		return Art.style_icon_image(base.substr(8))
	if base.begins_with("spikes:"):
		return _spike_image(int(base.substr(7)))
	if base.begins_with("object:"):
		return Art.object_image(base.substr(7))
	if base.begins_with("art:"):
		var e = Art.lib_entry(base.substr(4))
		return Art.decode_image(str(e.get("img", ""))) if e is Dictionary else null
	return null


# preset (editing a recolour): {base, recipe, name, as}; its base is fixed.
func _show_recolour(category: String, preset := {}) -> void:
	var bases := _rc_bases(category)
	if not preset.is_empty():
		var label := str(preset["base"])
		for b in bases:
			if str(b[1]) == str(preset["base"]):
				label = str(b[0])
		bases = [[label, str(preset["base"])]]
	if bases.is_empty():
		_note("Nothing to recolor here yet.")
		return
	var r: Dictionary = preset.get("recipe", {})
	_rc = {"base": str(bases[0][1]), "hue": float(r.get("hue", 0.0)), "sat": float(r.get("sat", 1.0)), "bright": float(r.get("bright", 1.0)),
		"tint": str(r.get("tint", "ffffff")), "tint_amt": float(r.get("tint_amt", 0.0)), "as": preset.get("as", {})}
	# (CUSTOM BUILD 0.3.1: from the Objects window: the object picked there)
	if category == "objects" and preset.is_empty() and _obj_pick != "":
		for b in bases:
			if str(b[1]) == "object:" + _obj_pick:
				_rc["base"] = str(b[1])
	_close_modal()
	var shell := _modal_shell(Vector2(700, 720))
	modal = shell[0]
	var vb: VBoxContainer = shell[1]
	var tt: Array = RC_TITLES.get(category, ["RECOLOR", ""])
	var as_kind: Dictionary = _rc["as"]
	if int(as_kind.get("v", 1)) > 1:
		vb.add_child(_head("EDIT %s (SAVES VERSION %d)" % [str(preset.get("name", "")).to_upper(), int(as_kind["v"])]))
	else:
		vb.add_child(_head(str(tt[0])))
	vb.add_child(_hint(str(tt[1])))
	_rc_preview = TextureRect.new()
	_rc_preview.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_rc_preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_rc_preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_rc_preview.custom_minimum_size = Vector2(0, 200)
	vb.add_child(_rc_preview)
	insp = vb
	var labels := []
	var vals := []
	for b in bases:
		labels.append(b[0])
		vals.append(b[1])
	_row("Recolor", _choice(labels, vals, _rc["base"], _rc_set.bind("base")))
	_row("Hue (turn the colors)", _rc_slider(-180.0, 180.0, 1.0, "hue", 1.0, "°"))
	_row("Saturation", _rc_slider(0.0, 2.0, 0.01, "sat", 100.0, "%"))
	_row("Brightness", _rc_slider(0.0, 2.0, 0.01, "bright", 100.0, "%"))
	var cp := ColorPickerButton.new()
	cp.focus_mode = Control.FOCUS_NONE
	cp.color = Color.html(str(_rc["tint"]))
	cp.custom_minimum_size = Vector2(60, 28)
	cp.color_changed.connect(_rc_set_tint)
	_row("Tint color", cp)
	_row("Tint strength", _rc_slider(0.0, 1.0, 0.01, "tint_amt", 100.0, "%"))
	var le := LineEdit.new()
	le.text = str(preset.get("name", "My recolor"))
	_row("Name", le)
	insp = null
	# Back: to the menu it was opened from (Objects and edits have none)
	var back: Callable = _close_modal
	if preset.is_empty():
		match category:
			"decoration":
				back = _show_decoration_menu
			"blocks":
				back = _show_block_style
			"spikes":
				back = _show_spike_skin
			"objects":
				back = _show_object_menu    # CUSTOM BUILD (0.3.1)
	var ok := "Save" if int(as_kind.get("v", 1)) > 1 else "Add to my art"
	_modal_bottom(vb, [_btn(ok, func(): _finish_recolour(le.text)), _btn("Back" if back != _close_modal else "Close", back)])
	_rc_update()


# CUSTOM BUILD (0.3.1): a slider with its number beside it, which follows
# the slider and can be typed in. The number is the value times `mult`
# (saturation, brightness and tint strength show as %).
func _rc_slider(lo: float, hi: float, step: float, key: String, mult := 1.0, suffix := "") -> Control:
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 8)
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.value = float(_rc.get(key, 0.0))
	s.custom_minimum_size = Vector2(200, 24)
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	s.focus_mode = Control.FOCUS_NONE
	var sp := SpinBox.new()
	sp.min_value = lo * mult
	sp.max_value = hi * mult
	sp.step = step * mult
	sp.value = s.value * mult
	sp.suffix = suffix
	sp.select_all_on_focus = true
	sp.custom_minimum_size = Vector2(110, 0)
	# (each sets the other; a range only signals a real change, so it stops)
	var on_slide := func(v):
		sp.value = float(v) * mult
		_rc_set(v, key)
	var on_type := func(v):
		s.value = float(v) / mult
	s.value_changed.connect(on_slide)
	sp.value_changed.connect(on_type)
	hb.add_child(s)
	hb.add_child(sp)
	return hb


func _rc_set(v, key: String) -> void:
	_rc[key] = str(v) if key == "base" else float(v)
	_rc_update()


func _rc_set_tint(c: Color) -> void:
	_rc["tint"] = c.to_html(false)
	_rc_update()


func _rc_recipe() -> Dictionary:
	return {"hue": float(_rc.get("hue", 0.0)), "sat": float(_rc.get("sat", 1.0)), "bright": float(_rc.get("bright", 1.0)),
		"tint": str(_rc.get("tint", "ffffff")), "tint_amt": float(_rc.get("tint_amt", 0.0))}


func _rc_update() -> void:
	if _rc_preview == null or not is_instance_valid(_rc_preview):
		return
	var img = _rc_base_image(str(_rc.get("base", "")))
	_rc_preview.texture = ImageTexture.create_from_image(Art.recolour_image(img, _rc_recipe())) if img != null else null


func _finish_recolour(nm: String) -> void:
	var base := str(_rc.get("base", ""))
	var as_kind: Dictionary = _rc.get("as", {})
	var art_name := nm.strip_edges() if nm.strip_edges() != "" else "My recolor"
	_close_modal()
	if base.begins_with("spikes:"):
		# a spike skin is a picture: the spike recoloured
		var img = _spike_image(int(base.substr(7)))
		if img == null:
			return
		_add_art(_entry("spikes", art_name, Art.recolour_image(img, _rc_recipe()), base, {}))
		return
	if base.begins_with("art:"):
		# a decoration of yours, recoloured: a new decoration
		var pic = _rc_base_image(base)
		if pic == null:
			return
		_add_art(_entry("image", art_name, Art.recolour_image(pic, _rc_recipe()), "", {}))
		return
	var who := str(as_kind.get("author", ""))
	if who == "":
		who = _author()
	var r := Art.make_recolour_entry(art_name, who, base, _rc_recipe(), str(as_kind.get("piece", "")), int(as_kind.get("v", 1)))
	if str(as_kind.get("orig", "")) != "":
		r[1]["orig"] = str(as_kind["orig"])
	_add_art(r)


# ---- block styles of your own ----

# The game's block styles a style of your own can start from: [[label, terrain name], ...]
# (Finding each style on the sheet looks at every tile, so it is done once
# and kept; the studio does it just after it opens, see _ready.)
func _block_bases() -> Array:
	if _bases_cache is Array:
		return _bases_cache
	var ts = load(Art.GROUND_TS)
	if not (ts is TileSet):
		return []
	var info: Dictionary = Names.TERRAIN_INFO
	var rows := []
	for s in ts.get_terrain_sets_count():
		for t in ts.get_terrains_count(s):
			var raw := str(ts.get_terrain_name(s, t))
			var inf: Array = info.get(raw, [raw.capitalize(), false, 100])
			if bool(inf[1]) or Art.style_region(ts, raw).is_empty():
				continue
			rows.append([str(inf[0]), raw, int(inf[2])])
	rows.sort_custom(func(a, b): return int(a[2]) < int(b[2]))
	# CUSTOM BUILD (0.3.2): Grey Brick right after Dirt (the two most used)
	var gi := -1
	var di := -1
	for i in rows.size():
		if str(rows[i][1]) == "Terrain 0":
			gi = i
		elif str(rows[i][1]) == "dirt":
			di = i
	if gi > di and di >= 0:
		var grey = rows[gi]
		rows.remove_at(gi)
		rows.insert(di + 1, grey)
	var out := []
	for r in rows:
		out.append([r[0], r[1]])
	_bases_cache = out
	return out


func _show_block_style() -> void:
	var bases := _block_bases()
	if bases.is_empty():
		_note("Could not find the game's block styles.")
		return
	_pending = {"base": str(bases[0][1])}
	_close_modal()
	var shell := _modal_shell(Vector2(760, 560))
	modal = shell[0]
	var vb: VBoxContainer = shell[1]
	vb.add_child(_head("BLOCKS"))
	_top_actions(vb, [_btn("Draw tilemap", _block_draw), _btn("Recolor a block style...", _show_recolour.bind("blocks"))])
	vb.add_child(_hint("Draw a tile sheet and it becomes a block style: it joins up, has slopes and plays exactly like the style it starts from."))
	insp = vb
	var labels := []
	var vals := []
	for b in bases:
		labels.append(b[0])
		vals.append(b[1])
	var sizes := _lbl("")
	_row("Start from", _choice(labels, vals, _pending["base"], _block_set_base.bind(sizes)))
	insp = null
	vb.add_child(sizes)
	_block_sizes(sizes)
	vb.add_child(_hint("Full tilemap template: every tile of the style (the greyed-out parts aren't used). Small tilemap template: just the corners, edges, middle, inner corners and slopes; the editor builds the rest."))
	_modal_bottom_files(vb, [_btn("Import a tilemap...", func(): _file(FileDialog.FILE_MODE_OPEN_FILE, ["*.png, *.webp ; Tilemaps"], "", _on_block_sheet)),
		_btn("Export full template...", _block_save_template.bind(false)),
		_btn("Export small template...", _block_save_template.bind(true))])


func _block_set_base(v, sizes: Label) -> void:
	_pending["base"] = str(v)
	_block_sizes(sizes)


func _block_sizes(l: Label) -> void:
	# (the size of the style's part of the sheet: no need to copy the picture)
	var ts = load(Art.GROUND_TS)
	var reg: Array = Art.style_region(ts, str(_pending.get("base", ""))) if ts is TileSet else []
	if reg.is_empty():
		l.text = ""
		return
	var rr: Rect2i = reg[1]
	var full := rr.size
	l.text = "Sheet sizes for this style: full %d x %d px, small %d x %d px." % [full.x, full.y, Art.SMALL_SIZE.x, Art.SMALL_SIZE.y]


func _block_save_template(small: bool) -> void:
	var base := str(_pending.get("base", ""))
	# (the full one with the parts of the sheet that aren't used hatched over)
	var img = Art.small_template(base) if small else Art.marked_template(base)
	if img == null:
		_note("Could not make that template.")
		return
	_file(FileDialog.FILE_MODE_SAVE_FILE, ["*.png ; PNG pictures"], "%s_%s_template.png" % [_slug(base), "small" if small else "full"], _save_png.bind(img))


func _block_draw() -> void:
	var base := str(_pending.get("base", ""))
	var img = Art.full_template(base)
	if img == null:
		return
	_open_painter(img, "BLOCK STYLE FROM " + base.to_upper(), "My blocks", {"kind": "blocks", "base": base})


func _on_block_sheet(path: String) -> void:
	var img = _load_picture(path)
	if img == null:
		return
	var base := str(_pending.get("base", ""))
	var full = Art.full_template(base)
	if full == null:
		return
	var sheet = null
	if img.get_size() == full.get_size():
		sheet = img
	elif img.get_size() == Art.SMALL_SIZE:
		sheet = Art.build_from_small(base, img)
	else:
		_note("That sheet is %d x %d. For this style it must be %d x %d (full) or %d x %d (small)." % [img.get_width(), img.get_height(), full.get_width(), full.get_height(), Art.SMALL_SIZE.x, Art.SMALL_SIZE.y], 8.0)
		return
	if sheet == null:
		_note("Could not build the block style from that sheet.")
		return
	_block_preview(sheet, base, path.get_file().get_basename())


# The style on a test shape (corners, a hole, a pillar, a slope) before it is added.
func _block_preview(sheet: Image, base: String, nm: String) -> void:
	var r := _entry("blocks", nm, sheet, base, {})
	var ts = Art.tileset_of(str(r[0]), r[1])
	_close_modal()
	var shell := _modal_shell(Vector2(760, 620))
	modal = shell[0]
	var vb: VBoxContainer = shell[1]
	vb.add_child(_head("YOUR BLOCK STYLE"))
	if ts == null:
		vb.add_child(_hint("Could not build it from that sheet."))
	else:
		var svc := SubViewportContainer.new()
		svc.stretch = true
		svc.custom_minimum_size = Vector2(640, 320)
		svc.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		var sv := SubViewport.new()
		sv.size = Vector2i(640, 320)
		sv.transparent_bg = false
		svc.add_child(sv)
		var bgc := ColorRect.new()
		bgc.color = Color(0.25, 0.3, 0.4)
		bgc.size = Vector2(640, 320)
		sv.add_child(bgc)
		var tm := TileMap.new()
		tm.tile_set = ts
		tm.scale = Vector2(2, 2)
		sv.add_child(tm)
		var ids := Art.terrain_ids(ts, base)
		var cells: Array[Vector2i] = []
		for x in range(1, 19):
			for y in range(6, 10):
				if not (x >= 8 and x <= 9 and y == 6):
					cells.append(Vector2i(x, y))
		for y in range(2, 6):
			cells.append(Vector2i(14, y))
		for x in range(3, 6):
			for y in range(2, 4):
				cells.append(Vector2i(x, y))
		tm.set_cells_terrain_connect(0, cells, ids.x, ids.y)
		if Art.SLOPES.has(base):
			var sl: Array = Art.SLOPES[base]
			tm.set_cell(0, Vector2i(17, 5), int(sl[0]), Vector2i(sl[1]) + Vector2i(1, 0), TileSetAtlasSource.TRANSFORM_FLIP_H)
		vb.add_child(svc)
	var le := LineEdit.new()
	le.text = nm
	insp = vb
	_row("Name", le)
	insp = null
	var add := _btn("Add to my art", _block_add.bind(le, sheet, base))
	add.disabled = ts == null
	_modal_bottom(vb, [add, _btn("Cancel", _close_modal)])


func _block_add(le: LineEdit, sheet: Image, base: String) -> void:
	var nn := le.text.strip_edges() if le.text.strip_edges() != "" else "My blocks"
	_close_modal()
	_add_art(_entry("blocks", nn, sheet, base, {}))


# ---- CUSTOM BUILD (0.3.1): objects of your own ----

var _obj_pick := ""
const SPIKES_PICK := "le:spikes"    # (the Objects window's first entry: spike skins)


func _show_object_menu() -> void:
	var objs := _objects()
	if objs.is_empty():
		_note("Could not find the game's objects.")
		return
	# CUSTOM BUILD (0.3.1): spikes are the first entry here (they had a
	# window of their own); picking them shows the spike skin controls
	var vals := [SPIKES_PICK]
	var labels := ["Spikes"]
	for o in objs:
		labels.append(o[0])
		vals.append(o[1])
	if not vals.has(_obj_pick):
		_obj_pick = str(vals[0])
	_close_modal()
	var shell := _modal_shell(Vector2(760, 470))
	modal = shell[0]
	var vb: VBoxContainer = shell[1]
	vb.add_child(_head("OBJECTS"))
	var spikes := _obj_pick == SPIKES_PICK
	if spikes:
		_top_actions(vb, [_btn("Draw spikes", _spike_draw), _btn("Recolor spikes...", _show_recolour.bind("spikes"))])
	else:
		_top_actions(vb, [_btn("Draw object", _object_draw), _btn("Recolor an object...", _show_recolour.bind("objects"))])
	if spikes:
		vb.add_child(_hint("Spikes that look the way you draw them. Only the look changes: the hitbox stays the game's, and colorblind mode leaves them as drawn. Draw them pointing up; they turn with the spikes."))
	else:
		vb.add_child(_hint("Draw one of the game's objects your way. Only its look changes: its hitbox and what it does stay the game's."))
		vb.add_child(_hint("Every picture the object has is on one sheet (its animation frames in gold boxes, its other looks under it, e.g. a spring's colors as it wears out). What you leave as it is stays the game's. H in the painter shows the hitboxes; Themes shows the looks it has through a setting (Halloween, Christmas, a platform's styles, the finish's Akamaru), if it has any."))
	# (switching between spikes and an object rebuilds the window)
	var on_pick := func(v):
		var was_spikes: bool = _obj_pick == SPIKES_PICK
		_obj_pick = str(v)
		if was_spikes != (_obj_pick == SPIKES_PICK):
			_show_object_menu.call_deferred()
	insp = vb
	_row("Start from", _choice(labels, vals, _obj_pick, on_pick))
	if spikes:
		_pending = {"type": 0}
		var names: Array = Names.SPIKE_NAMES
		_row("Style", _choice(names, range(names.size()), 0, func(v): _pending["type"] = int(v)))
	insp = null
	if spikes:
		_modal_bottom_files(vb, [_btn("Import spikes...", func(): _file(FileDialog.FILE_MODE_OPEN_FILE, ["*.png, *.webp ; Pictures"], "", _on_spike_file)),
			_btn("Export spike template...", _spike_template)])
		return
	_modal_bottom_files(vb, [_btn("Import object sheet...", func(): _file(FileDialog.FILE_MODE_OPEN_FILE, ["*.png, *.webp ; Pictures"], "", _on_object_file)),
		_btn("Export object sheet...", _object_export)])


func _object_name(pick: String) -> String:
	for o in _objects():
		if str(o[1]) == pick:
			return str(o[0])
	return pick.get_file().get_basename().capitalize()


func _object_sheet_or_note(pick: String) -> Variant:
	var sh = Art.object_sheet(pick)
	if not (sh is Dictionary):
		_note("%s has no pictures to draw." % _object_name(pick))
		return null
	return sh


func _object_as(pick: String) -> Dictionary:
	return {"kind": "object", "base": "object:" + pick}


func _object_draw() -> void:
	var sh = _object_sheet_or_note(_obj_pick)
	if sh == null:
		return
	var nm := _object_name(_obj_pick)
	_open_painter(sh["img"], "OBJECT: " + nm.to_upper(), "My " + nm.to_lower(), _object_as(_obj_pick))


func _object_export() -> void:
	var sh = _object_sheet_or_note(_obj_pick)
	if sh != null:
		_file(FileDialog.FILE_MODE_SAVE_FILE, ["*.png ; PNG pictures"], "%s_sheet.png" % _slug(_object_name(_obj_pick)), _save_png.bind(sh["img"]))


func _on_object_file(path: String) -> void:
	var img = _load_picture(path)
	if img == null:
		return
	var sh = _object_sheet_or_note(_obj_pick)
	if sh == null:
		return
	var want: Vector2i = (sh["img"] as Image).get_size()
	if img.get_size() != want:
		_note("That sheet is %d x %d; for %s it must be %d x %d, like its exported sheet." % [img.get_width(), img.get_height(), _object_name(_obj_pick), want.x, want.y], 7.0)
		return
	_close_modal()
	var as_kind := _object_as(_obj_pick)
	_add_art(_entry("object", path.get_file().get_basename(), img, str(as_kind["base"]), as_kind))


# ---- spike skins ----

# (CUSTOM BUILD 0.3.1: the Objects window with Spikes picked; spikes used
# to have a window of their own)
func _show_spike_skin() -> void:
	_obj_pick = SPIKES_PICK
	_show_object_menu()


func _spike_template() -> void:
	var img = _spike_image(int(_pending.get("type", 0)))
	if img != null:
		_file(FileDialog.FILE_MODE_SAVE_FILE, ["*.png ; PNG pictures"], "spike_template.png", _save_png.bind(img))


func _spike_draw() -> void:
	var t := int(_pending.get("type", 0))
	var img = _spike_image(t)
	if img != null:
		_open_painter(img, "SPIKE SKIN", "My spikes", {"kind": "spikes", "base": "spikes:%d" % t})


func _on_spike_file(path: String) -> void:
	var img = _load_picture(path)
	if img == null:
		return
	var t := int(_pending.get("type", 0))
	var base_img = _spike_image(t)
	if base_img != null and img.get_size() != base_img.get_size():
		_note("That picture is %d x %d; a spike skin is %d x %d, like the game's spikes." % [img.get_width(), img.get_height(), base_img.get_width(), base_img.get_height()], 6.0)
		return
	_close_modal()
	_add_art(_entry("spikes", path.get_file().get_basename(), img, "spikes:%d" % t, {}))


# ---- windows ----

func _modal_shell(sz: Vector2) -> Array:
	var root := Control.new()
	_place(root, 0, 0, 1, 1, 0, 0, 0, 0)
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	root.theme = _theme
	var bg := ColorRect.new()
	bg.color = Color(0, 0, 0, 0.72)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_place(bg, 0, 0, 1, 1, 0, 0, 0, 0)
	root.add_child(bg)
	var panel := PanelContainer.new()
	# never bigger than the window, so it stays centred and its buttons on screen
	var room := get_viewport().get_visible_rect().size - Vector2(60, 60)
	sz = Vector2(minf(sz.x, room.x), minf(sz.y, room.y))
	_place(panel, 0.5, 0.5, 0.5, 0.5, -sz.x * 0.5, -sz.y * 0.5, sz.x * 0.5, sz.y * 0.5)
	root.add_child(panel)
	var mc := MarginContainer.new()
	for side in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		mc.add_theme_constant_override(side, 14)
	panel.add_child(mc)
	var vb := _vbox()
	vb.add_theme_constant_override("separation", 8)
	mc.add_child(vb)
	(modal_parent if modal_parent != null else self).add_child(root)
	return [root, vb]


# The buttons at the foot of a window (a gap above them takes the room left).
func _modal_bottom(vb: VBoxContainer, buttons: Array) -> void:
	var gap := Control.new()
	gap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_child(gap)
	var hb := HBoxContainer.new()
	hb.alignment = BoxContainer.ALIGNMENT_CENTER
	hb.add_theme_constant_override("separation", 30)
	for b in buttons:
		if b is Button and b.custom_minimum_size.x < 140.0:
			b.custom_minimum_size.x = 140.0
		hb.add_child(b)
	vb.add_child(hb)


# CUSTOM BUILD (0.3.1): the Blocks, Decorations and Objects windows have
# their main buttons (draw, recolour) big along the top, and the file ones
# (import, export) in the bottom corner, beside Close.
func _top_actions(vb: VBoxContainer, buttons: Array) -> void:
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 12)
	for i in buttons.size():
		var b: Button = buttons[i]
		b.custom_minimum_size = Vector2(maxf(b.custom_minimum_size.x, 230.0), 46.0)
		b.add_theme_font_size_override("font_size", 18)
		_paint(b, BLUE if i == 0 else PURPLE)
		hb.add_child(b)
	vb.add_child(hb)


func _modal_bottom_files(vb: VBoxContainer, files: Array) -> void:
	var gap := Control.new()
	gap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_child(gap)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 8)
	for b in files:
		hb.add_child(b)
	var push := Control.new()
	push.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(push)
	var close := _btn("Close", _close_modal)
	close.custom_minimum_size.x = 140.0
	hb.add_child(close)
	vb.add_child(hb)


func _close_modal() -> void:
	if modal != null and is_instance_valid(modal):
		modal.queue_free()
	modal = null
	_painter = null
	_rc_preview = null
	insp = null


func has_window() -> bool:
	return modal != null or confirm != null


func _close_confirm() -> void:
	if confirm != null and is_instance_valid(confirm):
		confirm.queue_free()
	confirm = null


func _confirm(msg: String, yes_text: String, on_yes: Callable) -> void:
	_close_confirm()
	var shell := _modal_shell(Vector2(620, 190))
	confirm = shell[0]
	var vb: VBoxContainer = shell[1]
	var l := _lbl(msg, Color(1, 0.95, 0.7))
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_child(l)
	var hb := HBoxContainer.new()
	hb.alignment = BoxContainer.ALIGNMENT_CENTER
	hb.add_theme_constant_override("separation", 30)
	hb.add_child(_btn(yes_text, _on_confirm_yes.bind(on_yes)))
	hb.add_child(_btn("Cancel", _close_confirm))
	vb.add_child(hb)


func _on_confirm_yes(on_yes: Callable) -> void:
	_close_confirm()
	on_yes.call()


# Ask for a line of text, then call on_ok(text).
func _prompt(title: String, initial: String, on_ok: Callable) -> void:
	_close_modal()
	var shell := _modal_shell(Vector2(620, 200))
	modal = shell[0]
	var vb: VBoxContainer = shell[1]
	vb.add_child(_lbl(title, Color(1, 0.95, 0.7)))
	var le := LineEdit.new()
	le.text = initial
	vb.add_child(le)
	var hb := HBoxContainer.new()
	hb.alignment = BoxContainer.ALIGNMENT_CENTER
	hb.add_theme_constant_override("separation", 30)
	hb.add_child(_btn("OK", func(): _prompt_done(le.text, on_ok)))
	hb.add_child(_btn("Cancel", _close_modal))
	vb.add_child(hb)
	le.text_submitted.connect(func(t): _prompt_done(t, on_ok))
	le.grab_focus()


func _prompt_done(text: String, on_ok: Callable) -> void:
	_close_modal()
	get_viewport().gui_release_focus()
	on_ok.call(text)


# ---- small UI helpers (the editor's look) ----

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
	if border.a < 1.0:
		sb.border_color = col.lerp(Color(border.r, border.g, border.b, 1.0), border.a)
	sb.anti_aliasing = false
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	return sb


func _paint(b: Button, col: Color) -> void:
	b.add_theme_stylebox_override("normal", _flat(col, 6, Color(0, 0, 0, 0), 0))
	b.add_theme_stylebox_override("hover", _flat(col.lightened(0.15), 6, Color(1, 1, 1, 0.45), 1))
	b.add_theme_stylebox_override("pressed", _flat(col.darkened(0.15), 6, GOLD, 2))
	b.add_theme_stylebox_override("hover_pressed", _flat(col, 6, GOLD, 2))
	b.add_theme_stylebox_override("disabled", _flat(col.darkened(0.4), 6, Color(0, 0, 0, 0), 0))


func _btn(text: String, cb: Callable, tip := "") -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.tooltip_text = tip
	b.pressed.connect(cb)
	return b


func _lbl(text: String, color := Color(0.8, 0.88, 1.0)) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _hint(text: String) -> Label:
	var l := _lbl(text, Color(0.62, 0.68, 0.78))
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size", 15)
	return l


func _head(text: String) -> Label:
	var l := _lbl(text, Color(1, 0.85, 0.35))
	l.add_theme_font_size_override("font_size", 20)
	l.clip_text = true
	return l


func _vbox() -> VBoxContainer:
	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override("separation", 6)
	return vb


func _row(label: String, editor: Control) -> void:
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 8)
	var l := _lbl(label)
	l.add_theme_font_size_override("font_size", 16)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.custom_minimum_size = Vector2(120, 0)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.size_flags_stretch_ratio = 1.0
	hb.add_child(l)
	editor.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	editor.size_flags_stretch_ratio = 2.0
	hb.add_child(editor)
	insp.add_child(hb)


# A dropdown: labels shown, values stored.
func _choice(labels: Array, values: Array, current, cb: Callable) -> OptionButton:
	var ob := OptionButton.new()
	ob.focus_mode = Control.FOCUS_NONE
	ob.clip_text = true
	ob.fit_to_longest_item = false
	var vals := values.duplicate()
	var found := 0
	for i in labels.size():
		ob.add_item(str(labels[i]))
		if typeof(vals[i]) == typeof(current) and vals[i] == current:
			found = i
	if labels.size() > 0:
		ob.select(found)
	ob.item_selected.connect(func(i): cb.call(vals[i]))
	return ob


func _make_theme() -> Theme:
	var th := Theme.new()
	th.default_font_size = 18
	th.set_stylebox("normal", "Button", _flat(SLATE, 6, Color(0, 0, 0, 0), 0))
	th.set_stylebox("hover", "Button", _flat(SLATE.lightened(0.15), 6, Color(1, 1, 1, 0.4), 1))
	th.set_stylebox("pressed", "Button", _flat(Color(0.45, 0.36, 0.12), 6, GOLD, 2))
	th.set_stylebox("hover_pressed", "Button", _flat(Color(0.52, 0.42, 0.15), 6, GOLD, 2))
	th.set_stylebox("disabled", "Button", _flat(SLATE.darkened(0.4), 6, Color(0, 0, 0, 0), 0))
	th.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	th.set_color("font_pressed_color", "Button", Color(1, 0.95, 0.75))
	th.set_color("font_hover_pressed_color", "Button", Color(1, 0.95, 0.75))
	for t in ["OptionButton", "MenuButton"]:
		th.set_stylebox("normal", t, _flat(Color(0.16, 0.19, 0.27), 6, Color(1, 1, 1, 0.12), 1))
		th.set_stylebox("hover", t, _flat(Color(0.22, 0.26, 0.36), 6, Color(1, 1, 1, 0.35), 1))
		th.set_stylebox("pressed", t, _flat(Color(0.22, 0.26, 0.36), 6, GOLD, 1))
		th.set_stylebox("focus", t, StyleBoxEmpty.new())
	th.set_stylebox("normal", "LineEdit", _flat(Color(0.05, 0.06, 0.09), 4, Color(0.25, 0.28, 0.36), 1))
	th.set_stylebox("focus", "LineEdit", _flat(Color(0.05, 0.06, 0.09), 4, GOLD, 1))
	th.set_stylebox("read_only", "LineEdit", _flat(Color(0.08, 0.09, 0.12), 4, Color(0.2, 0.22, 0.28), 1))
	th.set_stylebox("panel", "PopupMenu", _flat(Color(0.1, 0.12, 0.18), 4, Color(0.3, 0.33, 0.42), 1))
	th.set_stylebox("hover", "PopupMenu", _flat(Color(0.4, 0.32, 0.1), 3, GOLD, 0))
	th.set_stylebox("panel", "PanelContainer", _flat(Color(0.1, 0.12, 0.18), 6, Color(0.3, 0.33, 0.42), 1))
	th.set_stylebox("panel", "TooltipPanel", _flat(Color(0.1, 0.12, 0.18), 4, Color(0.3, 0.33, 0.42), 1))
	th.set_stylebox("panel", "ItemList", _flat(Color(0.05, 0.06, 0.09), 6, Color(1, 1, 1, 0.06), 1))
	th.set_stylebox("selected", "ItemList", _flat(Color(0.4, 0.32, 0.1, 0.8), 4, GOLD, 2))
	th.set_stylebox("selected_focus", "ItemList", _flat(Color(0.4, 0.32, 0.1, 0.8), 4, GOLD, 2))
	th.set_stylebox("hovered", "ItemList", _flat(Color(1, 1, 1, 0.08), 4, Color(0, 0, 0, 0), 0))
	return th

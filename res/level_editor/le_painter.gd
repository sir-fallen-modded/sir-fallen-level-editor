extends VBoxContainer
# CUSTOM BUILD (0.3): the level editor's pixel painter (Art > Decoration >
# Draw, Blocks > Draw tilemap, Spikes > Draw it here, or "Edit a copy" on a
# piece of art). It saves into My art (the editor decides as what, from what
# was opened: a decoration, a block style's tilemap or a spike skin).
#
# Tools (CUSTOM BUILD 0.3.1: also the number keys 1 to 7, in this order, as
# 1 is Select in the editor): select (V), pencil (B), eraser (E, or hold the
# right mouse button), fill (G, kept inside one gold box), colour picker (I),
# line (L), rectangle (T); turn the selection a quarter turn (R), mirror left / right
# (M), grid, undo (Ctrl+Z), redo (Ctrl+Y). The view: the mouse wheel zooms
# at the cursor, WASD / the arrow keys or the middle mouse button move
# around, - / + zoom at the middle. The colours along the top: greys, twelve
# hues in three shades, browns and skin tones, then the game's own (the most
# used on its tile sheets).
#
# Select (every drawing starts with it): drag a box to select pixels (a box
# with nothing drawn in it goes away), or
# click a gold box (a block style's tile) to select its drawn pixels. Drag
# the selection to move it (it leaves the pixels empty behind it); a drag
# inside a whole selected tile makes a new box instead. Ctrl+C copies,
# Ctrl+X cuts, Ctrl+V pastes at the cursor (a whole tile lands exactly on
# the tile under the cursor), then it can be dragged. Delete clears it;
# Enter or Esc puts it down.
#
# A block style's tilemap (guide "used" and "reference"): only the tiles the
# game uses for the style have gold frames and take paint; the rest of the
# sheet is greyed out (it belongs to other things, so drawing there would do
# nothing). A selection stays inside its tile. The game's own tilemap is
# beside the drawing, at the same zoom, marked REFERENCE, when "Toggle
# reference" is on (it starts off).

signal saved(img: Image, art_name: String)
signal closed

const SHEETS := ["res://assets/art/tilesets/tower_tiles.png", "res://assets/art/tilesets/scatter.png"]
const UNDO_MAX := 60
const PAN_SPEED := 700.0
const BLOCK_ZOOM := 4.0            # where a block style's tilemap opens
const START_ZOOM := 5.0            # the most anything else opens at (CUSTOM BUILD 0.3.1)
const CANVAS_ZOOM := 10.0          # Mod build: a decoration's canvas (small now) opens bigger, block lines showing
const REF_GAP := 32.0
# CUSTOM BUILD (0.3.1): the tools, in the order of their buttons and number
# keys (1 to 7): [tool, name, letter key]
const TOOLS := [["select", "Select", "V"], ["pencil", "Pencil", "B"], ["eraser", "Eraser", "E"], ["fill", "Fill", "G"],
	["pick", "Pick color", "I"], ["line", "Line", "L"], ["rect", "Rectangle", "T"]]
const NUMBER_KEYS := [KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6, KEY_7]
const PAD_KEYS := [KEY_KP_1, KEY_KP_2, KEY_KP_3, KEY_KP_4, KEY_KP_5, KEY_KP_6, KEY_KP_7]

var img: Image
var tex: ImageTexture
var zoom := 8.0
var pan := Vector2.ZERO           # where the picture's top-left corner is, in the view
var color := Color(0, 0, 0, 1)
var tool := "pencil"
var mirror := false
var grid := true
var undo_stack: Array = []
var redo_stack: Array = []
var view: Control                 # the drawing area: the picture (and the reference beside it)
var name_edit: LineEdit
var info: Label
var picker: ColorPickerButton
var tool_btns := {}
var mirror_btn: Button
var grid_btn: Button
var _down := false
var _start := Vector2i(-1, -1)
var _last := Vector2i(-1, -1)
var _before: Image = null         # the picture when a stroke began (shapes draw on a copy of it)
var _orig: Image = null           # Mod build: the picture as opened (Back asks to save when it differs)
var _erasing := false             # the right mouse button is down: erase
var _panning := false             # the middle mouse button is down: move the view
var _mouse := Vector2.ZERO        # the mouse, in the view
var _user_view := false           # zoomed or moved by hand: no more fitting
# a block style's tilemap
var _used: Array = []             # [Rect2i] tiles that take paint
var _mask: Image = null           # white where paint goes
var _grey_tex: ImageTexture = null
var _ref_tex: ImageTexture = null
var _show_ref := false            # the reference tilemap beside the drawing (Toggle reference)
# CUSTOM BUILD (0.3.1): an object's hitboxes over each of its frames ([points, closed,
# solid] in pixels), the names of its pictures ([pixel, name]), and whether
# the view is fitted (objects) rather than opened at BLOCK_ZOOM (tilemaps)
var _hits: Array = []
var _show_hits := false
var _labels: Array = []
var _fit_view := false
var hits_btn: Button = null
# an object's themes: rows of the sheet from _plain_h down, shown
# (and paintable) only with "Themes" on; 0: the sheet has none
var _plain_h := 0
var _show_themes := false
var themes_btn: Button = null
# CUSTOM BUILD (0.3.2): a decoration's canvas: roomy, made bigger with
# "Bigger canvas" (up to CANVAS_MAX), and trimmed to what's drawn when
# saved (le_art_studio.gd _trim_drawing)
const CANVAS_MAX := 256
var _canvas := false
var canvas_btn: Button = null
# (colours of their own: the frames are gold, the selection cyan)
const HIT_SOLID := Color(1, 0.2, 0.25, 1.0)
const HIT_AREA := Color(0.25, 1, 0.35, 1.0)
# the selection
var _sel := Rect2i()              # its box (size 0: nothing selected)
var _sel_px: Image = null         # which pixels of the box it takes (white), null: all
var _sel_box := Rect2i()          # the tile (or the whole picture) it stays in
var _float: Image = null          # lifted or pasted pixels, not put down yet
var _float_tex: ImageTexture = null
var _drag_sel := false
var _grab := Vector2i.ZERO
var _boxing := false
var _clip: Image = null           # what Ctrl+C copied
var _clip_tile := false           # the copy is one whole tile

static var _game_colors: Array = []


func setup(image: Image, title: String, default_name: String, guide := {}) -> void:
	img = image.duplicate()
	if img.get_format() != Image.FORMAT_RGBA8:
		img.convert(Image.FORMAT_RGBA8)
	_orig = img.duplicate()    # Mod build: Back asks to save when the drawing differs
	tex = ImageTexture.create_from_image(img)
	_set_guide(guide)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 6)

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 8)
	top.add_child(_label(title, Color(1, 0.85, 0.35), 20))
	top.add_child(_label("Name", Color(0.8, 0.88, 1), 16))
	name_edit = LineEdit.new()
	name_edit.text = default_name
	name_edit.custom_minimum_size = Vector2(220, 0)
	name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(name_edit)
	info = _label("", Color(0.62, 0.68, 0.78), 15)
	top.add_child(info)
	add_child(top)

	var tools := HFlowContainer.new()
	# CUSTOM BUILD (0.3.1): numbered 1 to 7 (the number keys pick them, as
	# 1 is Select in the editor); the letter keys still work too
	for i in TOOLS.size():
		var t: Array = TOOLS[i]
		var b := _button("%d %s" % [i + 1, str(t[1])], _set_tool.bind(str(t[0])))
		b.tooltip_text = "Key: %d or %s" % [i + 1, str(t[2])]
		b.toggle_mode = true
		tool_btns[t[0]] = b
		tools.add_child(b)
	mirror_btn = _button("Mirror (M)", _toggle_mirror)
	mirror_btn.toggle_mode = true
	tools.add_child(mirror_btn)
	grid_btn = _button("Grid", _toggle_grid)
	grid_btn.toggle_mode = true
	grid_btn.button_pressed = true
	tools.add_child(grid_btn)
	tools.add_child(_button("Undo", _undo))
	tools.add_child(_button("Redo", _redo))
	tools.add_child(_button("Zoom -", _zoom_middle.bind(0.5)))
	tools.add_child(_button("Zoom +", _zoom_middle.bind(2.0)))
	# CUSTOM BUILD (0.3.1): an object's hitboxes (H)
	if not _hits.is_empty():
		hits_btn = _button("Hitboxes (H)", _toggle_hits)
		hits_btn.tooltip_text = "Shows the object's hitboxes over each frame: red is solid, green is where it reacts to the knight. They stay as they are whatever you draw."
		hits_btn.toggle_mode = true
		tools.add_child(hits_btn)
	# CUSTOM BUILD (0.3.1): an object's themes (Halloween, Christmas, a moving
	# platform's styles, the finish's Akamaru; see le_art.gd _theme_of), hidden
	# until this is on (they stay a setting of the object in the editor)
	if _plain_h > 0:
		themes_btn = _button("Themes", _toggle_themes)
		themes_btn.tooltip_text = "Shows the object's other looks under its own (Halloween, Christmas, a platform's styles ...), to draw them too. Which one a placed object shows is still its own setting in the editor."
		themes_btn.toggle_mode = true
		tools.add_child(themes_btn)
	if _canvas:
		# Mod build (friends test, 2026-12-10): Expand / Shrink by a block on
		# every side, instead of "Bigger canvas" (see _canvas_step)
		canvas_btn = _button("Expand", _canvas_step.bind(1))
		canvas_btn.tooltip_text = "One more block of room on every side. What you drew there before shrinking comes back."
		tools.add_child(canvas_btn)
		shrink_btn = _button("Shrink", _canvas_step.bind(-1))
		shrink_btn.tooltip_text = "One block less on every side. What's drawn there is left out of the drawing (and saved without it); Expand brings it back."
		tools.add_child(shrink_btn)
		_update_canvas_btns()
	if _ref_tex != null:
		var ob := _button("Toggle reference", _toggle_ref)
		ob.tooltip_text = "Shows or hides the game's own tilemap beside your drawing."
		ob.toggle_mode = true
		tools.add_child(ob)
	add_child(tools)
	if _canvas:
		# Mod build: what the yellow boxes are, and that the canvas grows by itself
		add_child(_label("Each yellow box is one block in the game (16 x 16 pixels).", Color(1, 0.85, 0.35), 14))

	var pal := HFlowContainer.new()
	pal.add_theme_constant_override("h_separation", 2)
	pal.add_theme_constant_override("v_separation", 2)
	picker = ColorPickerButton.new()
	picker.custom_minimum_size = Vector2(44, 24)
	picker.color = color
	picker.focus_mode = Control.FOCUS_NONE
	picker.color_changed.connect(_pick_swatch)
	pal.add_child(picker)
	for c in game_colors():
		pal.add_child(_swatch(c))
	add_child(pal)

	view = Control.new()
	view.clip_contents = true
	view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	view.custom_minimum_size = Vector2(200, 200)
	view.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	view.mouse_filter = Control.MOUSE_FILTER_STOP
	view.focus_mode = Control.FOCUS_NONE
	view.draw.connect(_draw_view)
	view.gui_input.connect(_on_view_input)
	view.resized.connect(_on_view_resized)
	add_child(view)

	var bottom := HBoxContainer.new()
	bottom.alignment = BoxContainer.ALIGNMENT_CENTER
	bottom.add_theme_constant_override("separation", 30)
	var save := _button("Save to My art", _save)
	save.custom_minimum_size = Vector2(200, 0)
	bottom.add_child(save)
	bottom.add_child(_button("Back", _cancel))    # (CUSTOM BUILD 0.3.1: was Cancel; back to the window it came from)
	add_child(bottom)
	# every drawing starts with Select
	_set_tool("select")
	_update_info()


# ---- a block style's tilemap: which tiles count ----

func _set_guide(guide: Dictionary) -> void:
	# CUSTOM BUILD (0.3.1): objects
	_hits = guide.get("hitboxes", [])
	_labels = guide.get("labels", [])
	_fit_view = bool(guide.get("fit", false))
	_plain_h = int(guide.get("plain_h", 0))
	_canvas = bool(guide.get("canvas", false))    # CUSTOM BUILD (0.3.2)
	var used = guide.get("used", [])
	if not (used is Array) or used.is_empty():
		return
	_used = used
	_mask = Image.create(img.get_width(), img.get_height(), false, Image.FORMAT_L8)
	for r in _used:
		_mask.fill_rect(r, Color.WHITE)
	# a grey, hatched sheet over what isn't used
	var grey := Image.create(img.get_width(), img.get_height(), false, Image.FORMAT_RGBA8)
	for y in img.get_height():
		for x in img.get_width():
			if _mask.get_pixel(x, y).r < 0.5:
				var on: bool = ((x + y) / 3) % 2 == 0
				# solid: nothing of what is under it shows (it isn't used)
				grey.set_pixel(x, y, Color(0.2, 0.2, 0.24, 1.0) if on else Color(0.27, 0.27, 0.31, 1.0))
	_grey_tex = ImageTexture.create_from_image(grey)
	var ref = guide.get("reference")
	if ref is Image:
		_ref_tex = ImageTexture.create_from_image(ref)


func _toggle_ref() -> void:
	_show_ref = not _show_ref
	if not _user_view:
		_fit()    # (room for it, or the drawing alone, bigger)
	view.queue_redraw()


# The game's own tilemap is beside the drawing (off until switched on).
func _ref_shown() -> bool:
	return _show_ref and _ref_tex != null


func _can_paint(p: Vector2i) -> bool:
	return _inside(p) and (_mask == null or _mask.get_pixelv(p).r > 0.5)


# The tile (a gold box) under p; without tiles, the whole picture. Size 0: none.
func _box_at(p: Vector2i) -> Rect2i:
	if not _inside(p):
		return Rect2i()
	if _used.is_empty():
		return Rect2i(Vector2i.ZERO, img.get_size())
	for r in _used:
		if r.has_point(p):
			return r
	return Rect2i()


# ---- the view ----

# Fitted to the view until it is zoomed or moved by hand (the window takes a
# few frames to reach its size, so fitting only once left it small, in a
# corner).
func _on_view_resized() -> void:
	if not _user_view and view.size.x > 10.0 and view.size.y > 10.0:
		_fit()


# The picture (and its reference) as big as fits, in the middle.
func _fit() -> void:
	var n := 2.0 if _ref_shown() else 1.0
	var gap := REF_GAP if _ref_shown() else 0.0
	var w := float(img.get_width())
	var h := float(_vis_h())    # (CUSTOM BUILD 0.3.1: without hidden themes)
	# CUSTOM BUILD (0.3.1): at most START_ZOOM, so a small picture opens about
	# the size it is in the game instead of filling the window (zoom in with
	# the wheel or Zoom +); a bigger one still opens smaller, to fit
	zoom = clampf(floorf(minf((view.size.x - gap - 40.0) / (w * n), (view.size.y - 60.0) / h)), 1.0, CANVAS_ZOOM if _canvas else START_ZOOM)
	# a block style's tilemap opens at zoom 4: about the size it is in the
	# game, without the pixel grid (which shows from zoom 6)
	if not _used.is_empty() and not _fit_view:
		zoom = BLOCK_ZOOM
	var content := Vector2(w * zoom * n + gap, h * zoom)
	pan = ((view.size - content) * 0.5).floor()
	_update_info()
	view.queue_redraw()


func _zoom_at(f: float, at: Vector2) -> void:
	var nz := clampf(zoom * f, 1.0, 64.0)
	if is_equal_approx(nz, zoom):
		return
	_user_view = true
	pan = at - (at - pan) * (nz / zoom)
	zoom = nz
	_update_info()
	view.queue_redraw()


func _zoom_middle(f: float) -> void:
	_zoom_at(f, view.size * 0.5)


func _process(delta: float) -> void:
	if view == null or not is_visible_in_tree() or name_edit.has_focus():
		return
	var d := Vector2.ZERO
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		d.x += 1.0
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		d.x -= 1.0
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		d.y += 1.0
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		d.y -= 1.0
	if d != Vector2.ZERO and not Input.is_key_pressed(KEY_CTRL):
		_user_view = true
		pan += d * PAN_SPEED * delta
		view.queue_redraw()


func _update_info() -> void:
	if info != null:
		info.text = "%d x %d   zoom %d" % [img.get_width(), img.get_height(), int(zoom)]
		# CUSTOM BUILD (0.3.2): on a canvas, the size it will save at
		if _canvas:
			var u := img.get_used_rect()
			info.text = ("canvas %d x %d   drawing %d x %d   zoom %d" % [img.get_width(), img.get_height(), u.size.x, u.size.y, int(zoom)]) if u.size != Vector2i.ZERO else ("canvas %d x %d   (nothing drawn yet)   zoom %d" % [img.get_width(), img.get_height(), int(zoom)])


func _pixel_at(pos: Vector2) -> Vector2i:
	return Vector2i(floori((pos.x - pan.x) / zoom), floori((pos.y - pan.y) / zoom))


# ---- small helpers (the painter builds its own UI) ----

func _label(text: String, col: Color, px: int) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_color_override("font_color", col)
	l.add_theme_font_size_override("font_size", px)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return l


func _button(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(cb)
	return b


func _swatch(c: Color) -> Button:
	var b := Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(22, 22)
	b.tooltip_text = "#" + c.to_html(false)
	var sb := StyleBoxFlat.new()
	sb.bg_color = c
	sb.border_color = Color(1, 1, 1, 0.25)
	sb.set_border_width_all(1)
	for st in ["normal", "hover", "pressed", "hover_pressed"]:
		b.add_theme_stylebox_override(st, sb)
	b.pressed.connect(_pick_swatch.bind(c))
	return b


func _pick_swatch(c: Color) -> void:
	color = c
	if picker != null and picker.color != c:
		picker.color = c


# The game's own colours: the most used on its tile sheets.
static func game_colors() -> Array:
	if not _game_colors.is_empty():
		return _game_colors
	var counts := {}
	for p in SHEETS:
		var t = load(p) if ResourceLoader.exists(p) else null
		if not (t is Texture2D):
			continue
		var im: Image = t.get_image()
		if im == null:
			continue
		if im.is_compressed():
			im.decompress()
		for y in range(0, im.get_height(), 2):
			for x in range(0, im.get_width(), 2):
				var c := im.get_pixel(x, y)
				if c.a < 0.99:
					continue
				var hx := c.to_html(false)
				counts[hx] = int(counts.get(hx, 0)) + 1
	# a wide spread to start from: black to white, twelve hues each light,
	# middle and dark, browns and skin tones; then the game's own most used
	for i in 8:
		_game_colors.append(Color.from_hsv(0.0, 0.0, float(i) / 7.0))
	for shade in [[0.45, 1.0], [0.85, 0.9], [0.9, 0.5]]:
		for h in 12:
			_game_colors.append(Color.from_hsv(float(h) / 12.0, float(shade[0]), float(shade[1])))
	for hx in ["5b3a1e", "8b5a2b", "c08a4f", "f2d2a9", "e0ac69", "8d5524", "3b2219"]:
		_game_colors.append(Color.html(hx))
	var keys := counts.keys()
	keys.sort_custom(func(a, b): return int(counts[a]) > int(counts[b]))
	for i in mini(32, keys.size()):
		_game_colors.append(Color.html(str(keys[i])))
	return _game_colors


# ---- tools ----

func _set_tool(t: String) -> void:
	if t != "select":
		_put_down()
	tool = t
	for k in tool_btns:
		tool_btns[k].set_pressed_no_signal(k == t)
	if view != null:
		view.queue_redraw()


func _toggle_mirror() -> void:
	mirror = not mirror
	mirror_btn.set_pressed_no_signal(mirror)


func _vis_h() -> int:
	if _plain_h <= 0 or _show_themes:
		return img.get_height()
	return mini(_plain_h, img.get_height())


func _toggle_themes() -> void:
	_put_down()    # (a selection down there is put down before it hides)
	_show_themes = not _show_themes
	if themes_btn != null:
		themes_btn.set_pressed_no_signal(_show_themes)
	if not _user_view:
		_fit()
	view.queue_redraw()


func _toggle_hits() -> void:
	if _hits.is_empty():
		return
	_show_hits = not _show_hits
	if hits_btn != null:
		hits_btn.set_pressed_no_signal(_show_hits)
	view.queue_redraw()


func _toggle_grid() -> void:
	grid = not grid
	grid_btn.set_pressed_no_signal(grid)
	view.queue_redraw()


func _changed() -> void:
	# CUSTOM BUILD (0.3.2): undo / redo across "Bigger canvas" changes the
	# picture's size, which a texture can't follow: a new one, refitted
	if Vector2i(tex.get_size()) != img.get_size():
		tex = ImageTexture.create_from_image(img)
		_user_view = false
		_fit()
		if canvas_btn != null:
			_update_canvas_btns()    # Mod build: Expand / Shrink
	else:
		tex.update(img)
	_update_info()
	view.queue_redraw()


# CUSTOM BUILD (0.3.2): the canvas twice as big (up to CANVAS_MAX), the
# drawing in the middle of it. One undo step.
func _grow_canvas() -> void:
	_put_down()
	_clear_sel()
	var nw := mini(img.get_width() * 2, CANVAS_MAX)
	var nh := mini(img.get_height() * 2, CANVAS_MAX)
	if nw == img.get_width() and nh == img.get_height():
		return
	_push_undo()
	var big := Image.create(nw, nh, false, Image.FORMAT_RGBA8)
	big.blit_rect(img, Rect2i(Vector2i.ZERO, img.get_size()), Vector2i((nw - img.get_width()) / 2, (nh - img.get_height()) / 2))
	img = big
	_changed()


# Mod build (friends test, 2026-12-10): Expand / Shrink a decoration's canvas
# by one block (16 px) on every side, the drawing in the middle. Everything
# drawn is also kept in _store, a CANVAS_MAX canvas the visible one is the
# middle of: Shrink leaves the outer pixels out of the drawing (saving right
# after doesn't have them), Expand brings back what was drawn there. (For as
# long as the painter is open: a saved decoration is trimmed to what's drawn.)
const CANVAS_STEP := 16
var _store: Image = null
var shrink_btn: Button = null


func _canvas_step(dir: int) -> void:
	_put_down()
	_clear_sel()
	var nw := img.get_width() + 2 * CANVAS_STEP * dir
	var nh := img.get_height() + 2 * CANVAS_STEP * dir
	if nw < CANVAS_STEP or nh < CANVAS_STEP or nw > CANVAS_MAX or nh > CANVAS_MAX:
		return
	_push_undo()
	_keep_in_store()
	img = _store.get_region(Rect2i(_store_at(nw, nh), Vector2i(nw, nh)))
	_changed()
	_update_canvas_btns()


# Where a canvas of this size sits in the middle of _store.
func _store_at(w: int, h: int) -> Vector2i:
	return Vector2i((CANVAS_MAX - w) / 2, (CANVAS_MAX - h) / 2)


# The visible canvas into _store (erased pixels too: they're erased there as well).
func _keep_in_store() -> void:
	if _store == null:
		_store = Image.create(CANVAS_MAX, CANVAS_MAX, false, Image.FORMAT_RGBA8)
	_store.blit_rect(img, Rect2i(Vector2i.ZERO, img.get_size()), _store_at(img.get_width(), img.get_height()))


func _update_canvas_btns() -> void:
	if canvas_btn != null:
		canvas_btn.disabled = img.get_width() + 2 * CANVAS_STEP > CANVAS_MAX or img.get_height() + 2 * CANVAS_STEP > CANVAS_MAX
	if shrink_btn != null:
		shrink_btn.disabled = img.get_width() - 2 * CANVAS_STEP < CANVAS_STEP or img.get_height() - 2 * CANVAS_STEP < CANVAS_STEP


func _push_undo() -> void:
	undo_stack.append(img.duplicate())
	if undo_stack.size() > UNDO_MAX:
		undo_stack.pop_front()
	redo_stack.clear()


func _undo() -> void:
	# a selection being moved goes back where it came from with the picture
	_float = null
	_clear_sel()
	if undo_stack.is_empty():
		view.queue_redraw()
		return
	redo_stack.append(img.duplicate())
	img = undo_stack.pop_back()
	_changed()


func _redo() -> void:
	_put_down()
	if redo_stack.is_empty():
		return
	undo_stack.append(img.duplicate())
	img = redo_stack.pop_back()
	_changed()


func _inside(p: Vector2i) -> bool:
	return p.x >= 0 and p.y >= 0 and p.x < img.get_width() and p.y < _vis_h()


func _plot(p: Vector2i, c: Color) -> void:
	if _can_paint(p):
		img.set_pixelv(p, c)
	if mirror:
		var m := Vector2i(img.get_width() - 1 - p.x, p.y)
		if _can_paint(m):
			img.set_pixelv(m, c)


func _line(a: Vector2i, b: Vector2i, c: Color) -> void:
	var d := b - a
	var n := maxi(absi(d.x), absi(d.y))
	if n == 0:
		_plot(a, c)
		return
	for i in n + 1:
		var t := float(i) / float(n)
		_plot(Vector2i(roundi(lerpf(a.x, b.x, t)), roundi(lerpf(a.y, b.y, t))), c)


func _rect(a: Vector2i, b: Vector2i, c: Color) -> void:
	var lo := Vector2i(mini(a.x, b.x), mini(a.y, b.y))
	var hi := Vector2i(maxi(a.x, b.x), maxi(a.y, b.y))
	_line(lo, Vector2i(hi.x, lo.y), c)
	_line(Vector2i(hi.x, lo.y), hi, c)
	_line(hi, Vector2i(lo.x, hi.y), c)
	_line(Vector2i(lo.x, hi.y), lo, c)


func _fill(p: Vector2i, c: Color) -> void:
	if not _can_paint(p):
		return
	var target := img.get_pixelv(p)
	if target.is_equal_approx(c):
		return
	# it stays inside the tile (gold box) it started in
	var box := _box_at(p)
	if box.size == Vector2i.ZERO:
		return
	var todo: Array[Vector2i] = [p]
	while not todo.is_empty():
		var q: Vector2i = todo.pop_back()
		if not box.has_point(q):
			continue
		if not img.get_pixelv(q).is_equal_approx(target) or not _can_paint(q):
			continue
		img.set_pixelv(q, c)
		todo.append(Vector2i(q.x + 1, q.y))
		todo.append(Vector2i(q.x - 1, q.y))
		todo.append(Vector2i(q.x, q.y + 1))
		todo.append(Vector2i(q.x, q.y - 1))


func _paint_color() -> Color:
	return Color(0, 0, 0, 0) if (tool == "eraser" or _erasing) else color


# What a stroke does: the tool, or erasing freehand with the right button.
func _stroke_tool() -> String:
	return "eraser" if _erasing else tool


func _on_view_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton:
		if ev.pressed and ev.button_index == MOUSE_BUTTON_WHEEL_UP:
			_zoom_at(1.25, ev.position)
			view.accept_event()
			return
		if ev.pressed and ev.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_zoom_at(0.8, ev.position)
			view.accept_event()
			return
		if ev.button_index == MOUSE_BUTTON_MIDDLE:
			_panning = ev.pressed
			return
		var p := _pixel_at(ev.position)
		# the right button erases, whatever the tool
		if ev.button_index == MOUSE_BUTTON_RIGHT:
			if ev.pressed and not _down and not _drag_sel and not _boxing:
				_put_down()
				_erasing = true
				_begin(p)
			elif not ev.pressed and _erasing:
				_end(p)
				_erasing = false
			return
		if ev.button_index != MOUSE_BUTTON_LEFT or _erasing:
			return
		if tool == "select":
			if ev.pressed:
				_sel_press(p)
			else:
				_sel_release(p)
		elif ev.pressed:
			_begin(p)
		else:
			_end(p)
	elif ev is InputEventMouseMotion:
		_mouse = ev.position
		if _panning:
			_user_view = true
			pan += ev.relative
			view.queue_redraw()
			return
		var hp := _pixel_at(ev.position)
		if _drag_sel or _boxing:
			_sel_motion(hp)
		elif _down:
			_move(hp)
		elif tool == "select" or _ref_tex != null:
			view.queue_redraw()    # (the tile under the mouse is framed)


func _begin(p: Vector2i) -> void:
	if _stroke_tool() == "pick":
		if _inside(p):
			_pick_swatch(img.get_pixelv(p))
		return
	_push_undo()
	_down = true
	_start = p
	_last = p
	_before = img.duplicate()
	match _stroke_tool():
		"pencil", "eraser":
			_plot(p, _paint_color())
		"fill":
			_fill(p, color)
			_down = false
	_changed()


func _move(p: Vector2i) -> void:
	if p == _last:
		return
	match _stroke_tool():
		"pencil", "eraser":
			_line(_last, p, _paint_color())
		"line":
			img.copy_from(_before)
			_line(_start, p, color)
		"rect":
			img.copy_from(_before)
			_rect(_start, p, color)
	_last = p
	_changed()


func _end(p: Vector2i) -> void:
	if not _down:
		return
	_move(p)
	_down = false
	_before = null


# ---- the selection ----

func _has_sel() -> bool:
	return _sel.size.x > 0 and _sel.size.y > 0


func _taken(x: int, y: int) -> bool:
	return _sel_px == null or _sel_px.get_pixel(x, y).r > 0.5


func _clear_sel() -> void:
	_sel = Rect2i()
	_sel_px = null
	_float = null
	_float_tex = null
	_drag_sel = false
	_boxing = false
	if view != null:
		view.queue_redraw()


# Lifted or pasted pixels go down where they are (only where paint goes).
func _put_down() -> void:
	if _float != null:
		for y in _float.get_height():
			for x in _float.get_width():
				var c := _float.get_pixel(x, y)
				var at := _sel.position + Vector2i(x, y)
				if c.a > 0.0 and _can_paint(at):
					img.set_pixelv(at, c)
		_float = null
		_float_tex = null
		_changed()
	_clear_sel()


# Take the selected pixels off the picture, to move them.
func _lift() -> void:
	_push_undo()
	_float = Image.create(_sel.size.x, _sel.size.y, false, Image.FORMAT_RGBA8)
	for y in _sel.size.y:
		for x in _sel.size.x:
			if _taken(x, y):
				var at := _sel.position + Vector2i(x, y)
				_float.set_pixel(x, y, img.get_pixelv(at))
				if _can_paint(at):
					img.set_pixelv(at, Color(0, 0, 0, 0))
	_sel_px = null
	_float_tex = ImageTexture.create_from_image(_float)
	_changed()


func _sel_press(p: Vector2i) -> void:
	# inside the selection: drag it (a whole tile can't move within itself,
	# so there a drag makes a new box instead)
	if _has_sel() and _sel.has_point(p) and not (_float == null and _sel == _sel_box and not _used.is_empty()):
		if _float == null:
			_lift()
		_drag_sel = true
		_grab = p - _sel.position
		return
	_put_down()
	var box := _box_at(p)
	if box.size == Vector2i.ZERO:
		return
	_boxing = true
	_start = p
	_sel_box = box
	_sel = Rect2i(p, Vector2i.ONE)
	view.queue_redraw()


func _sel_motion(p: Vector2i) -> void:
	if _drag_sel:
		# a selection stays inside its tile
		var np := p - _grab
		np.x = clampi(np.x, _sel_box.position.x, maxi(_sel_box.position.x, _sel_box.end.x - _sel.size.x))
		np.y = clampi(np.y, _sel_box.position.y, maxi(_sel_box.position.y, _sel_box.end.y - _sel.size.y))
		_sel.position = np
	elif _boxing:
		var a := _start
		var b := Vector2i(clampi(p.x, _sel_box.position.x, _sel_box.end.x - 1), clampi(p.y, _sel_box.position.y, _sel_box.end.y - 1))
		var lo := Vector2i(mini(a.x, b.x), mini(a.y, b.y))
		var hi := Vector2i(maxi(a.x, b.x), maxi(a.y, b.y)) + Vector2i.ONE
		_sel = Rect2i(lo, hi - lo)
	view.queue_redraw()


func _sel_release(p: Vector2i) -> void:
	if _drag_sel:
		_drag_sel = false
		return
	if not _boxing:
		return
	_boxing = false
	if _sel.size == Vector2i.ONE and p == _start:
		# a click: a tile's drawn pixels (in a picture without tiles: nothing)
		if _used.is_empty():
			_clear_sel()
		else:
			_select_drawn(_sel_box)
	elif not _any_drawn(_sel):
		# CUSTOM BUILD (0.3.1): a box with nothing drawn in it isn't kept
		# (there would be nothing to move, copy or delete)
		_clear_sel()
	view.queue_redraw()


# Any drawn (not see-through) pixel in a box of the picture.
func _any_drawn(box: Rect2i) -> bool:
	var r := box.intersection(Rect2i(Vector2i.ZERO, img.get_size()))
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			if img.get_pixel(x, y).a > 0.0:
				return true
	return false


# The drawn (not see-through) pixels of a tile.
func _select_drawn(box: Rect2i) -> void:
	var m := Image.create(box.size.x, box.size.y, false, Image.FORMAT_L8)
	var any := false
	for y in box.size.y:
		for x in box.size.x:
			if img.get_pixelv(box.position + Vector2i(x, y)).a > 0.0:
				m.set_pixel(x, y, Color.WHITE)
				any = true
	if not any:
		_clear_sel()
		return
	_sel = box
	_sel_px = m
	_sel_box = box


func _copy() -> void:
	if not _has_sel():
		return
	if _float != null:
		_clip = _float.duplicate()
	else:
		_clip = Image.create(_sel.size.x, _sel.size.y, false, Image.FORMAT_RGBA8)
		for y in _sel.size.y:
			for x in _sel.size.x:
				if _taken(x, y):
					_clip.set_pixel(x, y, img.get_pixelv(_sel.position + Vector2i(x, y)))
	_clip_tile = not _used.is_empty() and _sel == _sel_box


func _delete_sel() -> void:
	if not _has_sel():
		return
	if _float == null:
		_push_undo()
		for y in _sel.size.y:
			for x in _sel.size.x:
				var at := _sel.position + Vector2i(x, y)
				if _taken(x, y) and _can_paint(at):
					img.set_pixelv(at, Color(0, 0, 0, 0))
		_changed()
	_float = null
	_clear_sel()


# R: the selection turned a quarter turn clockwise about its middle, kept in
# its tile (a selection that wouldn't fit turned stays as it is).
func _rotate_sel() -> void:
	if not _has_sel():
		return
	if _sel.size.y > _sel_box.size.x or _sel.size.x > _sel_box.size.y:
		return
	if _float == null:
		_lift()
	_float.rotate_90(CLOCKWISE)
	var mid := _sel.position + _sel.size / 2
	var nsz := _float.get_size()
	var at := mid - nsz / 2
	at.x = clampi(at.x, _sel_box.position.x, _sel_box.end.x - nsz.x)
	at.y = clampi(at.y, _sel_box.position.y, _sel_box.end.y - nsz.y)
	_sel = Rect2i(at, nsz)
	_float_tex = ImageTexture.create_from_image(_float)
	view.queue_redraw()


# Pasted at the cursor, straight away, and still movable. A whole tile lands
# exactly on the tile under the cursor; anything else in the tile there.
func _paste() -> void:
	if _clip == null:
		return
	_put_down()
	var p := _pixel_at(_mouse)
	var box := _box_at(p)
	if box.size == Vector2i.ZERO:
		return
	var piece: Image = _clip.duplicate()
	if piece.get_width() > box.size.x or piece.get_height() > box.size.y:
		piece = piece.get_region(Rect2i(0, 0, mini(piece.get_width(), box.size.x), mini(piece.get_height(), box.size.y)))
	var at := p - piece.get_size() / 2
	if _clip_tile and piece.get_size() == box.size:
		at = box.position
	at.x = clampi(at.x, box.position.x, box.end.x - piece.get_width())
	at.y = clampi(at.y, box.position.y, box.end.y - piece.get_height())
	_push_undo()
	_float = piece
	_float_tex = ImageTexture.create_from_image(_float)
	_sel = Rect2i(at, piece.get_size())
	_sel_px = null
	_sel_box = box
	view.queue_redraw()


# ---- drawing the view ----

func _draw_sheet(at: Vector2, t: Texture2D, is_ref: bool) -> void:
	# (CUSTOM BUILD 0.3.1: down to _vis_h: hidden themes aren't drawn)
	var vh := _vis_h()
	var sz := Vector2(img.get_width(), vh) * zoom
	# a checkerboard behind see-through pixels, where it shows
	var cell := maxf(zoom, 8.0)
	var vis := Rect2(Vector2.ZERO, view.size).intersection(Rect2(at, sz))
	if vis.size.x > 0.0 and vis.size.y > 0.0:
		var x0 := floorf((vis.position.x - at.x) / cell)
		var y0 := floorf((vis.position.y - at.y) / cell)
		var cy := y0
		while at.y + cy * cell < vis.end.y:
			var cx := x0
			while at.x + cx * cell < vis.end.x:
				var r := Rect2(at + Vector2(cx, cy) * cell, Vector2(cell, cell)).intersection(Rect2(at, sz))
				var c := Color(0.32, 0.32, 0.36) if int(cx + cy) % 2 == 0 else Color(0.24, 0.24, 0.28)
				view.draw_rect(r, c)
				cx += 1.0
			cy += 1.0
	view.draw_texture_rect_region(t, Rect2(at, sz), Rect2(0, 0, img.get_width(), vh))
	if not is_ref and _float_tex != null:
		view.draw_texture_rect(_float_tex, Rect2(at + Vector2(_sel.position) * zoom, Vector2(_sel.size) * zoom), false)
	if grid and zoom >= 6.0:
		var gc := Color(0, 0, 0, 0.25)
		for gx in img.get_width() + 1:
			view.draw_line(at + Vector2(gx * zoom, 0), at + Vector2(gx * zoom, sz.y), gc, 1.0)
		for gy in vh + 1:
			view.draw_line(at + Vector2(0, gy * zoom), at + Vector2(sz.x, gy * zoom), gc, 1.0)
	if _grey_tex != null:
		view.draw_texture_rect_region(_grey_tex, Rect2(at, sz), Rect2(0, 0, img.get_width(), vh))
		for r in _used:
			if r.position.y >= vh:
				continue
			view.draw_rect(Rect2(at + Vector2(r.position) * zoom, Vector2(r.size) * zoom), Color(1, 0.85, 0.2, 0.8), false, 1.0)
	elif grid and zoom >= 6.0:
		# every 16 pixels (a block) a stronger line
		var bc := Color(1, 0.85, 0.2, 0.35)
		for gx in range(0, img.get_width() + 1, 16):
			view.draw_line(at + Vector2(gx * zoom, 0), at + Vector2(gx * zoom, sz.y), bc, 1.0)
		for gy in range(0, vh + 1, 16):
			view.draw_line(at + Vector2(0, gy * zoom), at + Vector2(sz.x, gy * zoom), bc, 1.0)
	# CUSTOM BUILD (0.3.1): the names of an object's pictures, above each,
	# and its hitboxes (H)
	for lb in _labels:
		if int(lb[0].y) >= vh:
			continue
		view.draw_string(ThemeDB.fallback_font, at + Vector2(lb[0]) * zoom + Vector2(0, -3), str(lb[1]), HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(1, 0.85, 0.35, 0.9))
	if _show_hits and not is_ref:
		for hb2 in _hits:
			if hb2[0].size() > 0 and hb2[0][0].y >= vh:
				continue
			var pts := PackedVector2Array()
			for pt in hb2[0]:
				pts.append(at + pt * zoom)
			if bool(hb2[1]) and pts.size() > 2:
				pts.append(pts[0])
			if pts.size() > 1:
				view.draw_polyline(pts, HIT_SOLID if bool(hb2[2]) else HIT_AREA, 2.0)
	# the tile under the mouse, in both (faint white; the selection is cyan)
	if not _used.is_empty():
		var hb := _box_at(_pixel_at(_mouse))
		if hb.size != Vector2i.ZERO and not (_has_sel() and hb == _sel):
			view.draw_rect(Rect2(at + Vector2(hb.position) * zoom, Vector2(hb.size) * zoom), Color(1, 1, 1, 0.45), false, 1.0)


func _draw_view() -> void:
	view.draw_rect(Rect2(Vector2.ZERO, view.size), Color(0.08, 0.09, 0.12))
	_draw_sheet(pan, tex, false)
	if _ref_shown():
		var rp := pan + Vector2(img.get_width() * zoom + REF_GAP, 0)
		_draw_sheet(rp, _ref_tex, true)
		view.draw_string(ThemeDB.fallback_font, rp + Vector2(0, -8), "REFERENCE", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(1, 0.85, 0.35))
	# the selection: tinted, in a thick dashed cyan box (drawn last, over
	# everything else)
	if _has_sel():
		var r := Rect2(pan + Vector2(_sel.position) * zoom, Vector2(_sel.size) * zoom)
		view.draw_rect(r, Color(0.2, 0.9, 1, 0.14))
		var cs := [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]
		for i in 4:
			view.draw_line(cs[i], cs[(i + 1) % 4], Color(0, 0, 0, 0.8), 4.0)
			view.draw_dashed_line(cs[i], cs[(i + 1) % 4], Color(0.3, 0.95, 1), 3.0, 6.0)


# Keys from the editor while the painter is open.
func key(ev: InputEventKey) -> void:
	if not ev.pressed or ev.echo:
		return
	if name_edit.has_focus():
		return
	if ev.ctrl_pressed:
		match ev.keycode:
			KEY_Z:
				_undo()
			KEY_Y:
				_redo()
			KEY_C:
				_copy()
			KEY_X:
				_copy()
				_delete_sel()
			KEY_V:
				_paste()
		return
	# CUSTOM BUILD (0.3.1): 1 to 7 (or the number pad) pick the tools in
	# the order of their buttons
	var n := NUMBER_KEYS.find(ev.keycode)
	if n < 0:
		n = PAD_KEYS.find(ev.keycode)
	if n >= 0:
		_set_tool(str(TOOLS[n][0]))
		return
	match ev.keycode:
		KEY_V:
			_set_tool("select")
		KEY_B:
			_set_tool("pencil")
		KEY_E:
			_set_tool("eraser")
		KEY_G:
			_set_tool("fill")
		KEY_I:
			_set_tool("pick")
		KEY_L:
			_set_tool("line")
		KEY_T:
			_set_tool("rect")
		KEY_R:
			_rotate_sel()
		KEY_M:
			_toggle_mirror()
		KEY_H:
			_toggle_hits()    # CUSTOM BUILD (0.3.1), as H in the editor
		KEY_DELETE, KEY_BACKSPACE:
			_delete_sel()
		KEY_ENTER, KEY_KP_ENTER, KEY_ESCAPE:
			_put_down()
		KEY_MINUS:
			_zoom_middle(0.5)
		KEY_EQUAL, KEY_PLUS:
			_zoom_middle(2.0)


func _cancel() -> void:
	# Mod build (friends test, 2026-12-10): unsaved drawing? ask first
	if _orig != null and (_orig.get_size() != img.get_size() or _orig.get_data() != img.get_data()):
		_ask_save_before_back()
		return
	closed.emit()


func _ask_save_before_back() -> void:
	var d := ConfirmationDialog.new()
	d.title = "Unsaved drawing"
	d.dialog_text = "Save your drawing before going back?"
	d.ok_button_text = "Save"
	d.cancel_button_text = "Cancel"
	d.add_button("Don't save", true, "discard")
	d.confirmed.connect(func():
		d.queue_free()
		_save())
	d.canceled.connect(d.queue_free)
	d.custom_action.connect(func(_a):
		d.queue_free()
		closed.emit())
	add_child(d)
	d.popup_centered()


func _save() -> void:
	_put_down()
	var nm := name_edit.text.strip_edges()
	if nm == "":
		nm = "My drawing"
	saved.emit(img.duplicate(), nm)

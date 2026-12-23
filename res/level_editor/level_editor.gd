extends Node2D
# CUSTOM BUILD: in-game level editor. See CUSTOM_BUILD.md section 10.
#
# How it works
# ------------
# A level is a normal Godot scene. The editor instantiates that scene but never
# adds it to the tree -- that off-tree copy is the "model". Because it is never
# in the tree, no level script ever gets _ready()/_process(), so nothing here
# can start a run, touch Stats, or autosave.
#
# What you see is the "view": a duplicate of the model with every script
# stripped (Node.duplicate(0)) and process disabled. Object edits are applied to
# both; tile edits are painted on the view and copied to the model on save.
# Saving packs the model with PackedScene.pack() into user://le_levels/.
# Game levels are only ever opened as copies; this script never writes outside
# user://le_levels/.

const Thumbs = preload("res://level_editor/le_thumbs.gd")
const LeOnline = preload("res://level_editor/le_online.gd")
const Art = preload("res://level_editor/le_art.gd")    # CUSTOM BUILD (0.3): custom art
const Studio = preload("res://level_editor/le_art_studio.gd")    # CUSTOM BUILD (0.3.1): the Art Studio
const Names = preload("res://level_editor/le_names.gd")    # CUSTOM BUILD (0.3.1): shared names
const LEVEL_DIR := "user://le_levels/"
const PRESET_DIR := "user://le_levels/presets/"
const PLAYTEST_PATH := "user://le_levels/_playtest.tscn"
const TEMPLATE_SCENE := "res://level_editor/le_template.tscn"   # the fork's C-10, now the editor's own copy
const HOME_SCENE := "res://levels/level_1.tscn"
const SELECT_SCENE := "res://level_editor/level_select.tscn"
const GAME_LEVEL_DIR := "res://levels"
const PALETTE_DIRS := ["res://items"]
const BARRIER := "le:barrier"    # palette entry for the editor's invisible wall (no wall jumps)
const INVISIBLE_BLOCK := "le:block"    # the same, but an ordinary wall (meta le_block)
const BACKGROUNDS := [
	["Empty", ""],
	["Castle 1", "res://assets/art/backgrounds/castle_1_background.png"],
	["Castle 2", "res://assets/art/backgrounds/castle_2_background.png"],
	["Christmas", "res://assets/art/backgrounds/christmas_background.png"],
	["Grey Stone", "res://assets/art/backgrounds/menu_1.png"],
]
# CUSTOM BUILD (0.3.1): the palette order and names are in le_names.gd
const PALETTE_FIRST = Names.PALETTE_FIRST
const PALETTE_NAMES = Names.PALETTE_NAMES
const GRAVITY := "le:gravity"    # palette entry for a gravity changer
# CUSTOM BUILD (0.2.6): placing Player Spawn moves the level's one spawn there
const SPAWN := "le:spawn"
const GRAVITY_SCRIPT := "res://level_editor/le_gravity_zone.gd"
# CUSTOM BUILD (0.3): darkness boxes and camera rooms (see le_runtime.gd)
const DARKNESS := "le:darkness"
const DARK_SCRIPT := "res://level_editor/le_darkness_zone.gd"
const ROOM := "le:room"
const DARK_GAME := 83.0    # the game's own darkness, in %
const GRAV_VALUES := ["fall_gravity", "wall_slide_speed"]
# What may turn, and how (see _rot_kind). Platforms only turn by quarters.
# CUSTOM BUILD: the start line turns too (about its own middle, see
# _keep_line_mid)
const NO_ROTATE := ["air_recovery", "leaderboard"]
const QUARTER_TURN := ["moving_platform", "moving_slope_platform", "moving_spike_platform_a",
	"moving_spike_platform_b", "moving_spike_slope_platform", "oneway_platform"]
# Moving platforms (their path is drawn and has handles).
const MOVERS := ["moving_platform", "moving_slope_platform", "moving_spike_platform_a",
	"moving_spike_platform_b", "moving_spike_slope_platform",
	# CUSTOM BUILD (0.3.2): a spring with Moving on (spring.gd; see _moves)
	"spring"]
const PALETTE_HIDDEN = Names.PALETTE_HIDDEN    # CUSTOM BUILD (0.3.1): see le_names.gd
# Direct children of the level root that LevelBase needs; deleting them breaks the level.
const PROTECTED := ["player", "Camera2D", "camera_limits", "ui", "checkpoints"]
# [signal, method on the level root, scene basename ("" = any scene with that signal)]
const WIRE_RULES := [
	["activate_checkpoint", "_on_checkpoint_activate_checkpoint", ""],
	["body_entered", "_on_challenge_finish_body_entered", "challenge_finish"],
	["start_timer", "_on_start_zone_start_timer", "start_zone"],
]
# Exported values that are plumbing, not level design.
const HIDDEN_PROPS := ["level_id", "save_group", "blind_hide_nodes", "player_path", "debug", "day_offset",
	"music_fade_db", "spawn_point",
	# "Usable": every lever, teleporter and leaderboard in a custom level works
	"unlocked",
	# CUSTOM BUILD: the default gravity is chosen in Settings
	"space_gravity",
	# CUSTOM BUILD (0.3): darkness is a number in Settings (le_darkness)
	"player_blind"]
# CUSTOM BUILD (0.3): whole-number settings kept within these bounds
const INT_RANGES := {"darkness": [0, 100], "light_size": [25, 400]}
const PROP_LABELS := {
	"level_name": "Level name", "main_music": "Music", "distance": "Path size", "player_blind": "Darkness around player",
	"space_gravity": "Start with low gravity", "location": "Goes to", "gravity_mode": "Gravity",
	"custom_values": "Use these values", "fall_gravity": "Gravity strength", "wall_slide_speed": "Wall slide speed",
	"phase_time": "Speed", "phase_offset": "Start offset (0 to 1)", "texture_index": "Style",
	"max_health": "Bounces before breaking", "bounce": "Bounce strength", "infinite": "Never breaks",
	"unlocked": "Usable", "active": "Starts lit", "rotation_degrees": "Rotation",
	# CUSTOM BUILD: jump orb kinds (items/air_recovery.gd)
	"respawn_mode": "Comes back", "respawn_time": "Seconds to come back",
	"le_speed": "Speed (loops a minute)",
	"show_in_game": "Show in game", "jumpable_balls": "Cannonballs can be jumped on (blue)", "medallion_freeze_time": "Seconds the clock stays frozen", "fuse_seconds": "Seconds until it explodes (0 = at once)",

	"shoot_every": "Seconds between shots", "ball_speed": "Ball speed",
	"shoot_min": "Shortest time between shots", "shoot_max": "Longest time between shots",
	"speed_min": "Slowest ball speed", "speed_max": "Fastest ball speed",
	# CUSTOM BUILD (0.3): darkness boxes
	"darkness": "Darkness (%)", "light_size": "Light size (%)", "fade": "Fade in and out",
}
const SPIKE_NAMES = Names.SPIKE_NAMES    # CUSTOM BUILD (0.3.1): see le_names.gd
const PLATFORM_NAMES := ["Brick", "Space", "Black", "Lava", "Halloween"]
const TERRAIN_INFO = Names.TERRAIN_INFO    # CUSTOM BUILD (0.3.1): see le_names.gd
# CUSTOM BUILD: slopes. The game's tile sheets have a 45 degree slope pair next
# to most block styles: terrain name -> [tile source, the "/" tile]; the "\"
# tile is the one to its right. Slope tiles belong to no terrain, so blocks
# around them don't join up with them (the same as in the game's own levels).
const SLOPES := {
	"dirt": [6, Vector2i(11, 0)], "dead_grass": [6, Vector2i(24, 0)], "Terrain 0": [6, Vector2i(11, 5)],
	"hell_castle 2": [6, Vector2i(11, 7)], "arcane_brick": [6, Vector2i(11, 9)], "fall": [6, Vector2i(11, 11)],
	"halloween": [6, Vector2i(18, 5)], "underground_stone": [6, Vector2i(18, 10)], "space": [6, Vector2i(11, 17)],
	"frost_castle": [6, Vector2i(18, 15)], "black": [6, Vector2i(11, 20)], "sand": [6, Vector2i(11, 22)],
	"lava": [6, Vector2i(11, 24)], "snow": [6, Vector2i(24, 25)],
	"dirt_knight": [10, Vector2i(11, 0)], "castle_knight": [10, Vector2i(11, 5)],
}
const ATLAS_SCALE := 2.0
const UNDO_LIMIT := 200
const PANEL_MIN := 200.0
const PANEL_MAX := 760.0
const STATUS_H := 26.0
# The game camera shows 1920x1080 at zoom 6. A camera area smaller than that
# does not work in the game, so the editor never makes one.
const MIN_CAM := Vector2(320, 180)
const SNAPS := [16.0, 8.0, 4.0, 2.0, 1.0, 0.5]    # CUSTOM BUILD: 0.5 px too
const COSMETICS := "res://cosmetic_resources/cosmetics.tres"
const BAR_H := 56.0
const TILE := 16.0
const FLIP_H := TileSetAtlasSource.TRANSFORM_FLIP_H
const FLIP_V := TileSetAtlasSource.TRANSFORM_FLIP_V
const TRANSPOSE := TileSetAtlasSource.TRANSFORM_TRANSPOSE

enum Mode { SELECT, TERRAIN, PLACE, TILE, PRESET, ERASE }

# ---- level state ----
var model: Node = null
var view: Node = null
var m2v: Dictionary = {}          # model node -> view node (root-owned nodes only)
var level_path := ""              # where Save writes ("" = never saved)
var source_path := ""
var dirty := false
var save_dir := LEVEL_DIR          # folder Save As writes into (always under LEVEL_DIR)

# ---- editing state ----
var mode: int = Mode.SELECT
var sel: Array = []               # selected objects (model nodes)
var tsel: Dictionary = {}         # selected blocks: [tile node, layer, cell] -> true
var snap := 8.0
var panning := false
var drag := ""                    # "", move, box, paint, erase, rect_paint, rect_erase, limits, eraser
var drag_start := Vector2.ZERO
var drag_ref := Vector2.ZERO
var drag_delta := Vector2.ZERO
var drag_cell := Vector2i.ZERO
var drag_orig: Array = []         # [[node, position], ...]
var drag_edge := ""
var drag_limits := Rect2()
var undo_stack: Array = []
var redo_stack: Array = []
var _grp_depth := 0
var _grp: Array = []
var _erase_infos: Array = []
var _hold_nodes: Array = []
var _hold_olds: Array = []
var _hold_pos: Array = []
var _multi_nodes: Array = []      # selected objects of one kind whose settings are shown together


var _hold_proto := false
var pick_dest_for: Node = null    # teleporter waiting for a click on its destination
var pick_link_for: Node = null    # lever waiting for a click on the door it should work
var pick_photo := false           # waiting for a click on the thumbnail photo spot
var prev_mode: int = Mode.SELECT  # the tool to go back to when the eraser is switched off
var drag_node: Node = null        # moving platform whose path handle is being dragged
var drag_axis := 0                # 0 = its sideways handle, 1 = its up/down handle
var drag_old = null
var clip: Dictionary = {}         # Ctrl+C: {root, tiles, size}, same shape as a preset
var left_w := 350.0
var right_w := 350.0
var quick: Node = null            # the level instance running during quick Play
var _quick_was: Dictionary = {}   # what to put back when quick Play stops
var play_blocker: Control
var play_lbl: Label

# ---- tiles ----
var tile_targets: Array = []      # [{node, layer, label, kind}]  kind: 0 ground, 1 background, 2 other
var target_idx := 0
var brush_source := -1
var brush_atlas := Vector2i(-1, -1)
var brush_alt := 0
var brush_xform := 0
var terrain_list: Array = []      # [[terrain_set, terrain, label, is_background, order, icon]]
var terrain_shown: Array = []     # indexes into terrain_list for the open tab
var terrain_idx := 0
var terrain_tab := 0              # 0 blocks, 1 background
var terrain_picked := false       # a block has been chosen since the tool was opened
var rect_mode := false            # T: dragging blocks fills a rectangle instead of painting a trail
var rect_btn: Button
var slope_mode := false           # X: Terrain paints the block style's slope instead of blocks
var slope_rot := 0                # which corner is solid: 0 bottom right, 1 bottom left, 2 top left, 3 top right
var slope_btn: Button
var palette_filter: LineEdit
var _tile_dirty: Dictionary = {}  # model tile node -> true (view has unsynced paint)
var _stroke: Dictionary = {}      # [node, layer, cell] -> [source, atlas, alt] before the stroke
var _pn = null                    # tile node being painted
var _pl := 0                      # its layer
var _last_cell := Vector2i.ZERO

# ---- placing ----
var palette: Array = []
var place_proto: Node = null      # off-tree object whose copies get placed
var place_parent: Node = null
var ghost: Node = null
var preset: Dictionary = {}       # {name, path, root, tiles, size}
var preset_terrain := -1          # index into terrain_list, -1 = keep the preset's blocks

# ---- nodes ----
var cam: Camera2D
var world: Node2D
var overlay: Node2D
var ui_root: Control
var ui_panels: Array = []
var title_lbl: Label
var status_lbl: Label
var toast_lbl: Label
var _toast_t := 0.0
var mode_btns: Array = []
var mode_boxes: Array = []
var target_opt: OptionButton
var source_opt: OptionButton
var atlas_ctl: Control
var terrain_ui: ItemList
var terrain_tab_btns: Array = []
var palette_ui: ItemList
var preset_ui: ItemList
var outliner_list: VBoxContainer
var outliner_filter: LineEdit
var insp: VBoxContainer
var modal: Control = null
var confirm: Control = null
var file_dialog: FileDialog = null
var _hud_was_hidden := false
var _dev_mode_was = false
var _previewing_music := false
var _icon_cache: Dictionary = {}
var _terrain_icon_cache: Dictionary = {}
var _specials_stale := true
var _teleporters: Array = []
var _start_zones: Array = []
var _levers: Array = []
var _movers: Array = []           # moving platforms (anything with a path)
var _barriers: Array = []         # the editor's invisible walls
var _gravs: Array = []            # gravity changers
var _darks: Array = []            # CUSTOM BUILD (0.3): darkness boxes
var _skin = null                  # the equipped armour sheet, drawn on the player spawn
var snap_opt: OptionButton
var left_panel: Control
var right_panel: Control
var left_grip: Control
var right_grip: Control
var erase_btn: Button
var _icon_lists: Array = []       # [ItemList, columns, is on the left panel]
var _cursor := Input.CURSOR_ARROW
var _spawn_cfg := false          # Player Spawn: settings shown?
var _grav_cfg := false           # Gravity changer: its numbers shown?
var _paste_box := -1             # left panel kept open while pasting (-1: none)
var drag_box_old: Array = []     # [shape size, position] of a box being resized
var _lifted: Array = []           # [tile node, layer, cell, value] of blocks being dragged
var _lift_pending := false        # blocks selected for a drag that has not moved yet
var _quick_boxes: Array = []      # barriers and gravity changers of the level in quick Play
var _quick_hits: Array = []       # [node, kind] whose hitboxes H shows in quick Play
var _show_hitboxes := false       # H: draw spike, spring, orb and knight hitboxes
var drag_rel := Rect2()            # picture box of the first dragged object, around its origin
var drag_rel_full := Rect2()       # the same with whole frames (see _snap_obj)
var _stamp_keys: Dictionary = {}  # spots already given a spike in this drag


# =====================================================================
# lifecycle
# =====================================================================

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().paused = false
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	GlobalTimer.timer_on = false
	_hud_was_hidden = ModAPI.hud_hidden
	_dev_mode_was = Stats.dev_mode
	# Public version: the editor is a full-screen mod screen (SPEC 3.6). Modes
	# (practice mode, the TAS) stand down their keys while it is open; it no
	# longer switches Practice off itself.
	ModAPI.begin_exclusive("level_editor")
	# Coming back from playing a level: its music must not carry on in here.
	for tw in Sounds.sound_tween_array:
		if tw != null and tw.is_valid():
			tw.kill()
	Sounds.stop_album()
	Sounds.stop_music()
	_skin = _load_skin()
	_load_snap()
	Thumbs.migrate_old_levels()
	_build_world()
	_scan_palette()
	_build_ui()
	var want := str(Engine.get_meta("le_open", ""))
	var untitled := bool(Engine.get_meta("le_untitled", false))
	var fresh := bool(Engine.get_meta("le_new", false))
	Engine.set_meta("le_open", "")
	Engine.set_meta("le_new", false)
	Engine.set_meta("le_untitled", false)
	# Where Save As puts a level: next to the one you opened, or in the folder
	# that was open on the level select screen.
	var folder := str(Engine.get_meta("le_folder")) if Engine.has_meta("le_folder") else ""
	if folder != "" and DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(LEVEL_DIR + folder)):
		save_dir = LEVEL_DIR + folder + "/"
	Engine.set_meta("le_playtest", "")
	if fresh:
		_open_scene(TEMPLATE_SCENE, true)
	elif want != "" and ResourceLoader.exists(want):
		if _open_scene(want):
			if untitled:
				level_path = ""
				dirty = true
			var saved = (Engine.get_meta("le_cam") if Engine.has_meta("le_cam") else null)
			if saved is Array and saved.size() == 3 and str(saved[0]) == want:
				cam.position = saved[1]
				cam.zoom = saved[2]
	_set_mode(Mode.SELECT)
	_refresh_all_ui()
	if model == null:
		# Nothing to edit: the level select screen is where levels are chosen.
		get_tree().change_scene_to_file.call_deferred(SELECT_SCENE)


func _exit_tree() -> void:
	ModAPI.hud_hidden = _hud_was_hidden
	ModAPI.end_exclusive("level_editor")
	# Teleport (dev) mode is the game's Stats.dev_mode: put it back as it was.
	Stats.dev_mode = _dev_mode_was
	Input.set_default_cursor_shape(Input.CURSOR_ARROW)
	_free_clip()
	if _previewing_music:
		Sounds.stop_music()
	if quick != null:
		# Leaving mid-test. The level is our child and goes with us; the preview
		# was taken out of the tree for the test, so it has to be freed by hand.
		quick = null
		GlobalTimer.timer_on = false
		GhostRecorder.discard()
		_clear_runs("custom__quick")
		if view != null and is_instance_valid(view) and view.get_parent() == null:
			view.free()
	_free_proto()
	_free_preset()
	if model != null and is_instance_valid(model):
		model.free()
	model = null


func _build_world() -> void:
	world = Node2D.new()
	world.name = "world"
	add_child(world)
	overlay = Node2D.new()
	overlay.name = "overlay"
	overlay.z_as_relative = false
	overlay.z_index = 4000
	overlay.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	# Layer 2 only: _shoot() photographs layer 1, so the grid, selection boxes
	# and other editor marks stay out of preset pictures.
	overlay.visibility_layer = 2
	add_child(overlay)
	overlay.draw.connect(_draw_overlay)
	# CUSTOM BUILD: the knight's trail from quick Play (see _trail_add): a
	# line, or with H on the band its hurt box swept. The band is drawn solid
	# inside a CanvasGroup that is see-through as a whole, so where the band
	# crosses itself it doesn't get darker.
	trail_line = Node2D.new()
	trail_line.name = "trail_line"
	trail_line.z_as_relative = false
	trail_line.z_index = 3000
	trail_line.visibility_layer = 2
	trail_line.draw.connect(_draw_trail_line)
	add_child(trail_line)
	trail_band = CanvasGroup.new()
	trail_band.name = "trail_band"
	trail_band.z_as_relative = false
	trail_band.z_index = 3000
	trail_band.visibility_layer = 2
	trail_band.self_modulate = Color(1, 1, 1, 0.35)
	add_child(trail_band)
	trail_band_draw = Node2D.new()
	trail_band_draw.visibility_layer = 2
	trail_band_draw.draw.connect(_draw_trail_band)
	trail_band.add_child(trail_band_draw)
	cam = Camera2D.new()
	cam.zoom = Vector2(3, 3)
	add_child(cam)
	cam.make_current()


func _process(delta: float) -> void:
	# The TAS / FPS / practice HUD has no use here. Forced every frame because H
	ModAPI.hud_hidden = true
	# (The backtick key is quick Play here: Practice ignores its keys while the
	# editor is open, ModAPI.begin_exclusive in _ready.)
	if _bad_t > 0.0:
		_bad_t -= delta
		overlay.queue_redraw()
	# CUSTOM BUILD (0.3): a refused room, red for a moment
	if _room_flash_t > 0.0:
		_room_flash_t -= delta
		overlay.queue_redraw()
	if _toast_t > 0.0:
		_toast_t -= delta

		if _toast_t <= 0.0:
			toast_lbl.visible = false
	if quick != null:
		_quick_tick()
		return
	# the size bar is worked out once things have been still for a moment
	if _size_stale and model != null and drag == "" and modal == null:
		_size_wait += delta
		# CUSTOM BUILD: measuring a big level holds the game up for a moment, so
		# it waits ten times as long as the last measuring took (a small level
		# still after 1.2 s); a save measures it for free (_write_scene)
		if _size_wait > maxf(1.2, _size_cost * 10.0):
			var t0 := Time.get_ticks_usec()
			_measure_size()
			_size_cost = (Time.get_ticks_usec() - t0) / 1000000.0
	# (a trail's line keeps the same width on screen at any zoom)
	if not _trail.is_empty() or _trail_cur.size() > 0:
		trail_line.queue_redraw()
	# The knight hides the mouse pointer while it runs (quick Play), and nothing
	# in here would bring it back.
	if Input.mouse_mode != Input.MOUSE_MODE_VISIBLE:
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	_update_cursor()
	_next_icon_job()
	var free_keys: bool = modal == null and confirm == null and get_viewport().gui_get_focus_owner() == null
	var turn := 0.0
	if free_keys and model != null:
		if not Input.is_key_pressed(KEY_CTRL):
			var pan := Vector2.ZERO
			if Input.is_key_pressed(KEY_A):
				pan.x -= 1
			if Input.is_key_pressed(KEY_D):
				pan.x += 1
			if Input.is_key_pressed(KEY_W):
				pan.y -= 1
			if Input.is_key_pressed(KEY_S):
				pan.y += 1
			if pan != Vector2.ZERO:
				cam.position += pan.normalized() * 900.0 * delta / cam.zoom.x
			if Input.is_key_pressed(KEY_E):
				turn += 1.0
			if Input.is_key_pressed(KEY_Q):
				turn -= 1.0
		# A mouse release over a panel never reaches _unhandled_input.
		if drag != "" and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) and not Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
			_finish_drag()
		if panning and not Input.is_mouse_button_pressed(MOUSE_BUTTON_MIDDLE) and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
			panning = false
	_hold_rotate(turn * deg_to_rad(120.0) * delta)
	# while something is being dragged or turned, its numbers on the right follow
	if drag != "" or not _hold_nodes.is_empty():
		_refresh_live()
	if ghost != null and is_instance_valid(ghost) and ghost is Node2D:
		if mode == Mode.PRESET:
			ghost.global_position = _preset_origin(_mouse_world())
		else:
			if place_proto != null and is_instance_valid(place_proto) and place_proto is Node2D:
				ghost.rotation = place_proto.rotation
			ghost.global_position = _snap_obj(_mouse_world(), _ghost_rel(), _ghost_rel(false))
	if _specials_stale and model != null:
		_scan_specials()
	_update_status()
	overlay.queue_redraw()


# The mouse pointer says what a drag would do: resize arrows on the camera
# frame's edges, a hand on a moving platform's path handles.
func _update_cursor() -> void:
	var want := Input.CURSOR_ARROW
	if model != null and modal == null and confirm == null:
		if drag == "limits":
			want = Input.CURSOR_HSIZE if (drag_edge == "l" or drag_edge == "r") else Input.CURSOR_VSIZE
		elif drag == "room":
			want = Input.CURSOR_MOVE
		elif drag == "boxsize":
			want = _edge_cursor(drag_edge)
		elif drag == "arrival":
			want = Input.CURSOR_MOVE
		elif drag == "startline":
			want = Input.CURSOR_VSIZE
		elif drag == "oneway":
			want = _oneway_cursor(drag_node)
		elif drag == "orbit":
			want = Input.CURSOR_DRAG
		elif drag == "" and mode == Mode.SELECT and not panning and not _mouse_over_ui():
			var mp := _mouse_world()
			var bxe := _box_handle_at(mp)
			var rh := _room_handle_at(mp)
			if not rh.is_empty():
				want = Input.CURSOR_HSIZE if (rh[1] == "l" or rh[1] == "r") else Input.CURSOR_VSIZE
			elif _room_tab_at(mp) != null:
				want = Input.CURSOR_MOVE
			elif not bxe.is_empty():
				want = _edge_cursor(str(bxe[1]))
			elif _arrival_at(mp) != null:
				want = Input.CURSOR_MOVE
			elif not _startline_handle_at(mp).is_empty():
				want = Input.CURSOR_VSIZE
			elif not _oneway_handle_at(mp).is_empty():
				want = _oneway_cursor(_oneway_handle_at(mp)[0])
			elif not _orbit_handle_at(mp).is_empty():
				want = Input.CURSOR_POINTING_HAND
			elif _limits_edge_at(mp) != "":
				want = Input.CURSOR_MOVE    # a room's edge moves the room
	if want != _cursor:
		_cursor = want
		Input.set_default_cursor_shape(want)


func _load_skin() -> Variant:
	var id := str(Stats.save_data.get("equiped_armor", "default"))
	if id == "":
		id = "default"
	var cos = load(COSMETICS)
	if cos == null:
		return null
	var found = null
	var fallback = null
	for armor in cos["armors"]:
		if str(armor["armor_id"]) == id:
			found = armor["armor_texture"]
		if str(armor["armor_id"]) == "default":
			fallback = armor["armor_texture"]
	# CUSTOM BUILD (0.2.6): a skin you can't see (Full Blind Fallen) shows as
	# the default one in the editor, so the spawn stays visible
	if found is Texture2D and _skin_is_blank(found):
		return fallback
	return found


func _skin_is_blank(tex: Texture2D) -> bool:
	var img: Image = tex.get_image()
	if img == null:
		return false
	if img.is_compressed():
		img = img.duplicate()
		img.decompress()
	var fw := int(img.get_width() / 6.0)
	var fh := int(img.get_height() / 7.0)
	for y in fh:
		for x in fw:
			if img.get_pixel(x, y).a > 0.1:
				return false
	return true


# Q / E held: smooth rotation of what is being placed, or of the selection.
func _hold_rotate(a: float) -> void:
	if a != 0.0:
		if mode == Mode.PLACE and place_proto != null and is_instance_valid(place_proto) and place_proto is Node2D and _rot_kind(place_proto) == "free":
			place_proto.rotation = fposmod(place_proto.rotation + a, TAU)
			_hold_proto = true
		elif mode == Mode.SELECT and drag == "":
			if _hold_nodes.is_empty():
				for m in sel:
					if m is Node2D and is_instance_valid(m) and _rot_kind(m) == "free":
						_hold_nodes.append(m)
						_hold_olds.append(m.rotation)
						_hold_pos.append(m.position)
			_geo_changed()    # CUSTOM BUILD: turning (see _pickables)
			for m in _hold_nodes:
				var c0 := _rect_of(m).get_center()
				m.rotation = fposmod(m.rotation + a, TAU)
				var v = _view_of(m)
				if v != null:
					v.rotation = m.rotation
				_keep_line_mid(m, c0)
		return
	if _hold_proto:
		_hold_proto = false
		_rebuild_inspector()
	if not _hold_nodes.is_empty():
		var nodes := _hold_nodes
		var olds := _hold_olds
		var old_pos := _hold_pos
		_hold_nodes = []
		_hold_olds = []
		_hold_pos = []
		var news := []
		var new_pos := []
		for m in nodes:
			news.append(m.rotation)
			new_pos.append(m.position)
		_begin_group()
		_push_undo(_apply_many.bind(nodes, "rotation", olds, true), _apply_many.bind(nodes, "rotation", news, true))
		# (a start line also moves, to turn about its middle)
		_push_undo(_apply_many.bind(nodes, "position", old_pos, true), _apply_many.bind(nodes, "position", new_pos, true))
		_end_group()
		_mark_dirty()
		_rebuild_inspector()


func _mouse_world() -> Vector2:
	var vp := get_viewport()
	return cam.position + (vp.get_mouse_position() - vp.get_visible_rect().size * 0.5) / cam.zoom.x


func _snap_to(p: Vector2, step: float) -> Vector2:
	if step > 0.0 and not is_equal_approx(step, 1.0):
		return (p / step).round() * step
	return p.round()


func _snap_pos(p: Vector2) -> Vector2:
	if Input.is_key_pressed(KEY_CTRL):
		return p.round()
	return _snap_to(p, snap)


# Snapping an object. At 8 and 16 px its picture lines up with the block grid,
# not its origin: `rel` is the picture's drawn box relative to the origin,
# `full` the same with whole frames. Along an axis where the origin sits at
# an edge of the picture (a spike or the finish flag stands on its base), the
# origin goes on a grid line, so things on the ground stay on it. Otherwise
# the picture is centred so it covers whole blocks: one smaller than a block
# is centred on a block, a 32 px platform covers two.
# CUSTOM BUILD (2026-12-22): centred, not its near edge on a grid line (with
# drawn boxes, the near edge left small things off centre).
func _snap_obj(p: Vector2, rel: Rect2, full := Rect2()) -> Vector2:
	if Input.is_key_pressed(KEY_CTRL):
		return p.round()
	if snap < 8.0 or rel.size.x <= 0.0 or rel.size.y <= 0.0:
		return _snap_to(p, snap)
	var out := p
	for axis in 2:
		var lo: float = rel.position[axis]
		var hi: float = rel.end[axis]
		var on_edge := absf(lo) <= 3.0 or absf(hi) <= 3.0
		if full.size.x > 0.0 and full.size.y > 0.0:
			on_edge = on_edge or absf(full.position[axis]) <= 3.0 or absf(full.end[axis]) <= 3.0
		if on_edge:
			out[axis] = roundf(p[axis] / snap) * snap
		else:
			var mid := (lo + hi) * 0.5
			var blocks := maxi(1, roundi((hi - lo) / TILE))
			var base := TILE * 0.5 if blocks % 2 == 1 else 0.0
			out[axis] = roundf((p[axis] + mid - base) / snap) * snap + base - mid
	return out


# A node's picture box relative to its own origin (for _snap_obj).
func _rel_rect(v, drawn := true) -> Rect2:
	if not (v is Node2D) or not v.is_inside_tree():
		return Rect2()
	var acc := [Rect2(), false, Rect2(), false]
	_acc_rect(v, acc, 0, Transform2D.IDENTITY, drawn)
	var r: Rect2 = acc[0] if acc[1] else (acc[2] if acc[3] else Rect2())
	r.position -= v.global_position
	return r


func _grid_cell(p: Vector2) -> Vector2i:
	return Vector2i(floori(p.x / TILE), floori(p.y / TILE))


# =====================================================================
# model / view
# =====================================================================

func _instantiate(ps: PackedScene, main: bool) -> Node:
	# Edit states only exist in editor builds. They make PackedScene.pack() write
	# instanced scenes back as compact instances, the way the Godot editor does.
	if OS.has_feature("editor"):
		if main:
			return ps.instantiate(PackedScene.GEN_EDIT_STATE_MAIN)
		return ps.instantiate(PackedScene.GEN_EDIT_STATE_INSTANCE)
	return ps.instantiate()


func _open_scene(path: String, as_template := false) -> bool:
	var ps = load(path)
	if not (ps is PackedScene):
		_toast("Could not load " + path)
		return false
	var inst = _instantiate(ps, true)
	if inst == null:
		_toast("Could not instantiate " + path)
		return false
	# CUSTOM BUILD: repair links between objects of one kind (checkpoints) and
	# make the level's own mp3, if it has one, playable
	Thumbs.drop_cross_links(inst)
	Thumbs.register_music(inst)
	_close_level()
	model = inst
	source_path = path
	if path.begins_with(LEVEL_DIR) and path != PLAYTEST_PATH:
		level_path = path
		save_dir = path.get_base_dir() + "/"
	_mark_overridden_instances(path)
	# CUSTOM BUILD: every editor level has the game's spike tile layer
	_ensure_spike_tiles()
	spike_paint = false
	if as_template:
		_strip_template()
		_ensure_spike_tiles()    # (stripping empties "spikes")
	_rebuild_view_all()
	_single_block_walls()
	_frame_level()
	_refresh_all_ui()
	_reskin_all()
	if not as_template and level_path == "" and path != PLAYTEST_PATH:
		_toast("Opened a copy of %s. Save As to keep it." % path.get_file())
	# CUSTOM BUILD (0.3.1): newer versions of this level's art? (asks)
	if not as_template:
		call_deferred("_check_old_art")
	return true


# CUSTOM BUILD: every camera room's side walls are columns of single blocks
# (one can be taken out to make a doorway). Long walls (room 1 of the
# template and of levels from before) are split when the level opens. Not an
# undo step, and the level doesn't count as changed for it: played as it is,
# a long wall stops the knight just the same.
func _single_block_walls() -> void:
	var was := dirty
	var any := false
	for room in _rooms():
		if _has_long_walls(room):
			_split_room_walls(room)
			any = true
	if any:
		undo_stack.clear()
		redo_stack.clear()
		dirty = was
		_update_title()


func _close_level() -> void:
	sel = []
	tsel = {}
	_clear_ghost()
	_free_proto()
	_free_preset()
	pick_dest_for = null
	pick_link_for = null
	drag = ""
	_ghost_move = false    # CUSTOM BUILD: big drag box (see GHOST_MOVE_MIN)
	undo_stack.clear()
	redo_stack.clear()
	_grp_depth = 0
	_grp = []
	m2v.clear()
	_tile_dirty.clear()
	_stroke = {}
	_geo_changed()    # CUSTOM BUILD: kept boxes and lists belong to the level
	_size_cost = 0.0
	_pick_list = []
	_rect_cache.clear()
	_sel_draw = []
	_sel_draw_of = null
	_tsel_box_of = null
	tile_targets.clear()
	_specials_stale = true
	if view != null and is_instance_valid(view):
		view.free()
	view = null
	if model != null and is_instance_valid(model):
		model.free()
	model = null
	level_path = ""
	source_path = ""
	dirty = false


# Instance children that a scene overrides (e.g. player/camera_follow's
# remote_path, in 66 levels) are only written back by pack() when the instance
# is flagged "editable children". Most game scenes carry the override without
# the flag, so flag every instance that has one, or the override is lost on save.
func _mark_overridden_instances(path: String) -> void:
	# Mod build: the game's own scenes are binary in the exported game, so the
	# overrides come from the scene's SceneState instead of its text.
	if path.begins_with("res://"):
		for par in preload("res://sfmods/modapi/export_compat.gd").override_parents(path):
			var a0 = model.get_node_or_null(NodePath(par))
			while a0 != null and a0 != model:
				if a0.owner == model and str(a0.scene_file_path) != "":
					model.set_editable_instance(a0, true)
					break
				a0 = a0.get_parent()
		var pl0 = _find_player()
		if pl0 != null and pl0.owner == model and str(pl0.scene_file_path) != "":
			model.set_editable_instance(pl0, true)
		return
	var f := FileAccess.open(path, FileAccess.READ)
	if f != null:
		while not f.eof_reached():
			var line := f.get_line()
			if not line.begins_with("[node name=\""):
				continue
			if line.contains(" type=\"") or line.contains(" instance=") or line.contains(" instance_placeholder="):
				continue
			var par := Thumbs.attr(line, "parent")
			if par == "":
				continue
			var a = model.get_node_or_null(NodePath(par))
			while a != null and a != model:
				if a.owner == model and str(a.scene_file_path) != "":
					model.set_editable_instance(a, true)
					break
				a = a.get_parent()
		f.close()
	var pl = _find_player()
	if pl != null and pl.owner == model and str(pl.scene_file_path) != "":
		model.set_editable_instance(pl, true)


func _strip_template() -> void:
	for c in model.get_children():
		if c is TileMap or c is TileMapLayer:
			c.clear()
	# CUSTOM BUILD: the new level's teleporter goes back to the level editor
	for tp in model.find_children("*", "", true, false):
		if str(tp.scene_file_path).get_file().get_basename() == "teleporter" and tp.get("location") is String:
			tp.set("location", SELECT_SCENE)

	for nm in ["spikes", "checkpoints"]:
		var box = model.get_node_or_null(nm)
		if box != null:
			for c in box.get_children():
				box.remove_child(c)
				c.free()
	var tm = model.get_node_or_null("TileMap")
	if tm is TileMap and tm.tile_set != null:
		var cells: Array[Vector2i] = []
		for x in range(-24, 24):
			for y in range(0, 4):
				cells.append(Vector2i(x, y))
		# Starter floor is dirt, looked up by name so it survives tileset changes.
		var ids := _terrain_ids(tm.tile_set, "dirt")
		tm.set_cells_terrain_connect(0, cells, ids.x, ids.y)
		if tm.get_cell_source_id(0, Vector2i(0, 0)) < 0:
			# Terrain produced nothing: fall back to the first tile that has collision.
			var solid := _first_solid_tile(tm.tile_set)
			if solid[0] >= 0:
				for c in cells:
					tm.set_cell(0, c, solid[0], solid[1], 0)
		# CUSTOM BUILD: grass tips along the floor's grass top (see GRASS_TIPS)
		for x in range(-24, 24):
			var top := Vector2i(x, 0)
			var tip = _tip_of(tm.tile_set, _tm_get(tm, 0, top))
			if tip != null and tm.get_cell_source_id(0, top + Vector2i(0, -1)) < 0:
				tm.set_cell(0, top + Vector2i(0, -1), int(tip[0]), tip[1], 0)
	var fin = model.get_node_or_null("challenge_finish")
	if fin is Node2D:
		fin.position = Vector2(296, 0)
	# The race menu is something you add if you want one, not part of a new level.
	var race = model.get_node_or_null("items/race_item")
	if race != null:
		race.get_parent().remove_child(race)
		race.free()
	# A new level starts with an invisible wall down each side of the camera area.
	if model.get_node_or_null("camera_limits") is Control:
		for role in ["l", "r"]:
			var wall := _new_barrier(Vector2(TILE, TILE), role)
			model.add_child(wall, true)
			_own_tree(wall, model)
		_fit_barriers()
	if "level_name" in model:
		model.set("level_name", "My Level")
	source_path = ""
	level_path = ""
	dirty = true


func _terrain_ids(ts: TileSet, raw_name: String) -> Vector2i:
	for s in ts.get_terrain_sets_count():
		for t in ts.get_terrains_count(s):
			if str(ts.get_terrain_name(s, t)) == raw_name:
				return Vector2i(s, t)
	return Vector2i(0, 0)


func _first_solid_tile(ts: TileSet) -> Array:
	if ts.get_physics_layers_count() > 0:
		for i in ts.get_source_count():
			var id: int = ts.get_source_id(i)
			var src = ts.get_source(id)
			if src is TileSetAtlasSource:
				for t in src.get_tiles_count():
					var coords: Vector2i = src.get_tile_id(t)
					var td = src.get_tile_data(coords, 0)
					if td != null and td.get_collision_polygons_count(0) > 0:
						return [id, coords]
	return [-1, Vector2i(-1, -1)]


func _rebuild_view_all() -> void:
	if view != null and is_instance_valid(view):
		view.free()
	m2v.clear()
	view = model.duplicate(0)
	if view == null:
		# Should not happen; keep the editor usable (the level just won't draw).
		view = Node2D.new()
		_toast("Could not build the preview of this level.", 8.0)
	_map_views(model, view)
	_sanitize_view(view)
	view.process_mode = Node.PROCESS_MODE_DISABLED
	world.add_child(view)
	for m in m2v.keys():
		_fixup_view(m)
	_scan_tile_targets()
	_specials_stale = true


func _map_views(m: Node, v: Node) -> void:
	_geo_changed()    # CUSTOM BUILD: see _pickables
	m2v[m] = v
	var vkids := v.get_children()
	var i := 0
	for mc in m.get_children():
		if mc.owner == model:
			var vc: Node = null
			if i < vkids.size() and vkids[i].name == mc.name:
				vc = vkids[i]
			else:
				for k in vkids:
					if k.name == mc.name:
						vc = k
						break
			if vc != null:
				_map_views(mc, vc)
		i += 1


# Stripping and dressing a script-less copy lives in le_thumbs.gd, which the
# level select screen uses too for its screenshots.
func _is_sanitized(n) -> bool:
	return Thumbs.is_sanitized(n)


func _sanitize_view(n: Node) -> void:
	Thumbs.sanitize(n)


func _fixup_pair(m: Node, v: Node) -> void:
	# The whole object, so things inside it (the spikes on a spike platform)
	# get their style and colourblind art too.
	Thumbs.fixup_tree(m, v, _find_player(), _skin, Utils.color_blind_mode)


func _view_of(m) -> Variant:
	if m == null:
		return null
	var v = m2v.get(m)
	if v != null and is_instance_valid(v):
		return v
	return null


func _fixup_view(m: Node) -> void:
	if m == model or not is_instance_valid(m):
		return
	var v = _view_of(m)
	if v != null:
		_fixup_pair(m, v)


func _collect_owned(n: Node, out: Array) -> void:
	out.append(n)
	for c in n.get_children():
		if c.owner == model:
			_collect_owned(c, out)


# Rebuild one object's view from the model (after a property change).
func _refresh_view(m: Node) -> void:
	_geo_changed()    # CUSTOM BUILD: see _pickables
	if m == model or m.get_parent() == null:
		return
	var vp = _view_of(m.get_parent())
	if vp == null:
		return
	var owned := []
	_collect_owned(m, owned)
	for o in owned:
		if _tile_dirty.has(o):
			_sync_tile_node(o)
	var old = _view_of(m)
	var idx := -1
	if old != null:
		idx = old.get_index()
		old.get_parent().remove_child(old)
		old.free()
	for o in owned:
		m2v.erase(o)
	var v = m.duplicate(0)
	if v == null:
		return
	if _is_sanitized(v):
		v.free()
		return
	_map_views(m, v)
	_sanitize_view(v)
	vp.add_child(v)
	if idx >= 0:
		vp.move_child(v, mini(idx, vp.get_child_count() - 1))
	for o in owned:
		_fixup_view(o)


func _find_player() -> Variant:
	if model == null:
		return null
	var pp = model.get("player_path")
	if pp is NodePath and pp != NodePath("") and model.has_node(pp):
		return model.get_node(pp)
	for nm in ["player_and_start/player", "player_fools_2025", "player"]:
		var p = model.get_node_or_null(nm)
		if p != null:
			return p
	return null


func _frame_level() -> void:
	var v = _view_of(_find_player())
	if v is Node2D:
		cam.position = v.global_position
	else:
		cam.position = Vector2.ZERO
	cam.zoom = Vector2(3, 3)


func _base_of(m) -> String:
	return str(m.scene_file_path).get_file().get_basename()


# "spikes12" -> "Spikes 12", "challenge_finish" -> "Challenge Finish"
func _nice_name(m) -> String:
	var raw := str(m.name)
	var out := ""
	for i in raw.length():
		var ch := raw[i]
		if i > 0 and ch >= "0" and ch <= "9" and not (raw[i - 1] >= "0" and raw[i - 1] <= "9") and raw[i - 1] != "_":
			out += " "
		out += ch
	return out.capitalize()


func _scan_specials() -> void:
	_specials_stale = false
	_teleporters = []
	_start_zones = []
	_levers = []
	_movers = []
	_barriers = []
	_gravs = []
	_darks = []
	for m in m2v.keys():
		if m == model or not is_instance_valid(m) or _view_of(m) == null:
			continue
		if _moves(m):    # (CUSTOM BUILD 0.3.2: a spring only with Moving on)
			_movers.append(m)
		if _is_grav(m):
			_gravs.append(m)
		if _is_dark(m):
			_darks.append(m)
		if m.has_meta("le_barrier"):
			_barriers.append(m)
		elif _base_of(m) == "start_zone":
			_start_zones.append(m)
		elif _base_of(m) == "lever" or m.has_meta("le_doors"):
			_levers.append(m)
		elif m.get("location") is String:
			_teleporters.append(m)


# =====================================================================
# picking and bounds
# =====================================================================

func _has_obj_child(m: Node) -> bool:
	for c in m.get_children():
		if c.owner == model:
			return true
	return false


# Objects you can click: leaves of the level, not tile layers or folders.
func _is_thing(m) -> bool:
	if m == model or not is_instance_valid(m):
		return false
	if m is TileMap or m is TileMapLayer:
		return false
	# The race spawn always sits on the player spawn (see _sync_race_spawn).
	if m.is_in_group("race_spawn"):
		return false
	# A wall or trigger made in the level is one thing; its shape is part of it.
	if (m is CollisionShape2D or m is CollisionPolygon2D) and m.get_parent() is CollisionObject2D:
		return false
	if str(m.scene_file_path) == "":
		if _has_obj_child(m) and not (m is CollisionObject2D):
			return false
		# an empty folder ("spikes", "checkpoints", "items"): nothing to click
		if m.get_script() == null and (m.get_class() == "Node2D" or m.get_class() == "Node"):
			return false
	return true


# CUSTOM BUILD: big levels. The list of things you can click and their boxes
# are kept between clicks (a tower has thousands; working them all out on
# every click, and on every mouse move while erasing, was slow) and worked
# out again after anything changes: _geo_changed() is called by every edit
# (_mark_dirty), undo, selection, view rebuild and drag that moves or resizes
# things. Something taken away in between (erasing while dragging) is still
# in the list, so callers skip what is no longer in the level (_still_here).
var _geo_gen := 0
var _pick_gen := -1
var _pick_list: Array = []
var _rect_gen := -1
var _rect_cache: Dictionary = {}
# CUSTOM BUILD: the drawn (not see-through) part of each picture, by picture
# and frame: see _drawn_rect
var _drawn_cache: Dictionary = {}


func _geo_changed() -> void:
	_geo_gen += 1


func _still_here(m) -> bool:
	return is_instance_valid(m) and m2v.has(m)


func _rect_cached(m) -> Rect2:
	if _rect_gen != _geo_gen:
		_rect_cache.clear()
		_rect_gen = _geo_gen
	if _rect_cache.has(m):
		return _rect_cache[m]
	var r := _rect_of(m)
	_rect_cache[m] = r
	return r


func _pickables() -> Array:
	if _pick_gen == _geo_gen:
		return _pick_list
	var out := []
	for m in m2v.keys():
		if not _is_thing(m):
			continue
		var v = _view_of(m)
		if v == null or not (v is Node2D) or not v.is_visible_in_tree():
			continue
		out.append(m)
	_pick_list = out
	_pick_gen = _geo_gen
	return out


# acc = [sprite rect, has sprite, collision rect, has collision]
# inv: puts the boxes in another space (an object's own, for _obox)
# drawn: only the drawn pixels (false: whole frames, as before 2026-12-22)
func _acc_rect(n, acc: Array, depth: int, inv := Transform2D.IDENTITY, drawn := true) -> void:
	var r = null
	var slot := 0
	if n is Sprite2D:
		if n.texture != null and n.visible:
			r = (inv * n.get_global_transform()) * (_sprite_drawn_rect(n) if drawn else n.get_rect())
	elif n is AnimatedSprite2D:
		var sf = n.sprite_frames
		if sf != null and n.visible and sf.has_animation(n.animation) and sf.get_frame_count(n.animation) > 0:
			# CUSTOM BUILD: all the animation's frames together, so the box
			# (and snapping, which uses it) doesn't change as it plays: the
			# finish flag's drawn part changes size as it waves
			var ar := Rect2()
			var have := false
			for i in sf.get_frame_count(n.animation):
				var tex = sf.get_frame_texture(n.animation, i)
				if tex == null:
					continue
				var sz: Vector2 = tex.get_size()
				var off: Vector2 = n.offset
				if n.centered:
					off -= sz * 0.5
				var used := _drawn_rect(tex, Rect2(Vector2.ZERO, sz)) if drawn else Rect2(Vector2.ZERO, sz)
				if n.flip_h:
					used.position.x = sz.x - used.end.x
				if n.flip_v:
					used.position.y = sz.y - used.end.y
				var fr := Rect2(off + used.position, used.size)
				ar = ar.merge(fr) if have else fr
				have = true
			if have:
				r = (inv * n.get_global_transform()) * ar
	elif n is Control:
		r = inv * n.get_global_rect()
	elif n is CollisionShape2D:
		slot = 2
		if n.shape != null:
			r = (inv * n.get_global_transform()) * n.shape.get_rect()
	elif n is CollisionPolygon2D:
		slot = 2
		var pts: PackedVector2Array = n.polygon
		if pts.size() > 0:
			var pr := Rect2(pts[0], Vector2.ZERO)
			for p in pts:
				pr = pr.expand(p)
			r = (inv * n.get_global_transform()) * pr
	if r != null:
		if acc[slot + 1]:
			acc[slot] = acc[slot].merge(r)
		else:
			acc[slot] = r
			acc[slot + 1] = true
	if depth < 6:
		for c in n.get_children():
			_acc_rect(c, acc, depth + 1, inv, drawn)


# Where the start line is drawn: the edge of the start box facing the player.
# CUSTOM BUILD: the box can be turned, so this works in the box's own space:
# [one end, the other end (both in the world), x, top, bottom (the box's own
# space)], or [] when the box has no shape.
# CUSTOM BUILD: the Timer Start line is part of its object: the left edge of
# the start box in the box's own space, so it only moves when the object is
# moved, stretched or turned (never with the spawn). start_zone.gd uses the
# same edge.
func _start_line(m) -> Array:
	var v = _view_of(m)
	if not (v is Node2D):
		return []
	# the box's own left edge (meta "le_side" = 1: its right edge, kept for
	# levels saved while the side followed the spawn)
	var side := 1 if int(m.get_meta("le_side", -1)) > 0 else -1
	return _start_line_of(v, side)


func _start_line_of(z: Node2D, side: int) -> Array:
	var cs = z.get_node_or_null("CollisionShape2D")
	if not (cs is CollisionShape2D) or not (cs.shape is RectangleShape2D):
		return []
	var sz: Vector2 = cs.shape.size
	var r: Rect2 = cs.transform * Rect2(-sz * 0.5, sz)
	var xf: Transform2D = z.get_global_transform()
	var x := r.end.x if side > 0 else r.position.x
	return [xf * Vector2(x, r.position.y), xf * Vector2(x, r.end.y), x, r.position.y, r.end.y]


# CUSTOM BUILD: Q / E turn things about their origin; a start line's origin
# is the middle of its big box, so it is moved back to keep the line's middle
# (c0, from before the turn) where it was.
func _keep_line_mid(m, c0: Vector2) -> void:
	if _base_of(m) != "start_zone":
		return
	var c1 := _rect_of(m).get_center()
	m.position = m.position + _local_delta(m, c0 - c1)
	var v = _view_of(m)
	if v != null:
		v.position = m.position


func _draw_start_line(a: Vector2, b: Vector2, w: float) -> void:
	var gc := Color(0.35, 1, 0.45, 0.95)
	overlay.draw_line(a, b, gc, w * 3.0)
	var top := a if a.y <= b.y else b
	_draw_label(top + Vector2(5, 3) * w, "TIMER START", gc, 16)


# CUSTOM BUILD: the part of a picture (the area src of tex) with drawn
# pixels, in src's own pixels; all of src when nothing is drawn or the
# picture can't be read. Spike pictures are 16 px squares with the spike in
# a strip along one edge: the whole square made a spiked platform's box a
# block too big.
func _drawn_rect(tex: Texture2D, src: Rect2) -> Rect2:
	var key := "%d %s" % [tex.get_instance_id(), src]
	if _drawn_cache.has(key):
		return _drawn_cache[key]
	var out := Rect2(Vector2.ZERO, src.size)
	var img: Image = tex.get_image()
	if img != null and not img.is_empty():
		if img.is_compressed():
			img.decompress()
		var sub := Rect2i(src)
		if sub.position != Vector2i.ZERO or sub.size != img.get_size():
			sub = sub.intersection(Rect2i(Vector2i.ZERO, img.get_size()))
			img = img.get_region(sub) if sub.has_area() else null
		if img != null:
			var used := img.get_used_rect()
			if used.has_area():
				out = Rect2(used)
	_drawn_cache[key] = out
	return out


# A Sprite2D's drawn part in its own space (get_rect() is its whole frame).
func _sprite_drawn_rect(n: Sprite2D) -> Rect2:
	var full: Rect2 = n.get_rect()
	var src := Rect2(Vector2.ZERO, n.texture.get_size())
	if n.region_enabled:
		src = n.region_rect
	var fs := Vector2(src.size.x / maxi(n.hframes, 1), src.size.y / maxi(n.vframes, 1))
	var fc: Vector2i = n.frame_coords
	src = Rect2(src.position + Vector2(fc.x * fs.x, fc.y * fs.y), fs)
	if not full.size.is_equal_approx(src.size):
		return full
	var used := _drawn_rect(n.texture, src)
	if n.flip_h:
		used.position.x = src.size.x - used.end.x
	if n.flip_v:
		used.position.y = src.size.y - used.end.y
	return Rect2(full.position + used.position, used.size)


# The box drawn around an object: its sprites if it has any (collision shapes
# and lights would push the box off-centre), otherwise its collision shapes.
func _rect_of(m) -> Rect2:
	var v = _view_of(m)
	if v == null:
		return Rect2()
	if _base_of(m) == "start_zone":
		var ln := _start_line(m)
		if ln.size() == 5:
			return Rect2(ln[0], Vector2.ZERO).expand(ln[1]).grow(4.0)
	# CUSTOM BUILD: barriers and gravity changers are exactly their box (the
	# size you set), however big
	if _is_box(m):
		return _rect_of_barrier(m)
	# CUSTOM BUILD (0.3): a camera room is its box
	if _is_room(m):
		return _room_rect(m)
	var acc := [Rect2(), false, Rect2(), false]
	_acc_rect(v, acc, 0)
	var r := Rect2()
	if acc[1]:
		r = acc[0]
	elif acc[3]:
		r = acc[2]
	else:
		var p := Vector2.ZERO
		if v is Node2D or v is Control:
			p = v.global_position
		r = Rect2(p - Vector2(8, 8), Vector2(16, 16))
	# CUSTOM BUILD: tiny things (a lone spike is about 16 x 5 drawn) stay at
	# least 8 px each way, so they're still easy to click
	if r.size.x < 8.0:
		r = r.grow_individual(4.0 - r.size.x * 0.5, 0, 4.0 - r.size.x * 0.5, 0)
	if r.size.y < 8.0:
		r = r.grow_individual(0, 4.0 - r.size.y * 0.5, 0, 4.0 - r.size.y * 0.5)
	return r


# A turned object's picture box in its own space: [its transform, the box],
# or [] for an object that isn't turned (its upright box, _rect_of, is exact).
func _obox(m) -> Array:
	var v = _view_of(m)
	if not (v is Node2D) or _is_box(m) or _base_of(m) == "start_zone":
		return []
	if absf(wrapf(v.global_rotation, -PI, PI)) < 0.01:
		return []
	var xf: Transform2D = v.get_global_transform()
	var acc := [Rect2(), false, Rect2(), false]
	_acc_rect(v, acc, 0, xf.affine_inverse())
	var r: Rect2 = acc[0] if acc[1] else (acc[2] if acc[3] else Rect2())
	if r.size.x <= 0.0 or r.size.y <= 0.0:
		return []
	return [xf, r]


# What a click at pos picks. Of the objects under it, the smallest wins; when
# several of about the same size overlap (spikes packed close together), the
# one whose middle is nearest the click wins. With no overlap, anything under
# the cursor is picked as before.
# CUSTOM BUILD (0.3.2): whether one of the object's shown pictures has a
# drawn (not see-through) pixel at pos. An animated picture counts all over.
func _drawn_under(m, pos: Vector2) -> bool:
	var v = _view_of(m)
	if not (v is CanvasItem):
		return false
	var todo: Array = [v]
	while not todo.is_empty():
		var n = todo.pop_back()
		if n is CanvasItem and not n.is_visible_in_tree():
			continue
		if n is Sprite2D and n.texture != null:
			var lp: Vector2 = n.get_global_transform().affine_inverse() * pos
			if n.get_rect().has_point(lp) and n.is_pixel_opaque(lp):
				return true
		elif n is AnimatedSprite2D and n.sprite_frames != null and n.sprite_frames.has_animation(n.animation):
			var t = n.sprite_frames.get_frame_texture(n.animation, n.frame)
			if t is Texture2D:
				var sz: Vector2 = t.get_size()
				var lp2: Vector2 = n.get_global_transform().affine_inverse() * pos - n.offset
				var r := Rect2(-sz * 0.5 if n.centered else Vector2.ZERO, sz)
				if r.has_point(lp2):
					return true
		for c in n.get_children():
			todo.append(c)
	return false


func _pick(pos: Vector2) -> Variant:
	var hits := []
	for m in _pickables():
		if not _still_here(m):
			continue
		var r := _rect_cached(m)
		if not r.has_point(pos):
			continue
		var ob := _obox(m)
		if not ob.is_empty() and not ob[1].grow(1.0).has_point(ob[0].affine_inverse() * pos):
			continue
		hits.append([m, r.get_area(), r.get_center().distance_to(pos)])
	if hits.is_empty():
		return null
	# CUSTOM BUILD (0.3.2): of those, the ones with a drawn pixel right under
	# the cursor win (a spike's picture is a mostly see-through square, so
	# spikes packed together overlap; the one you can see there is the one)
	if hits.size() > 1:
		var exact := []
		for h in hits:
			if _drawn_under(h[0], pos):
				exact.append(h)
		if not exact.is_empty():
			hits = exact
	var smallest := INF
	for h in hits:
		smallest = minf(smallest, float(h[1]))
	var best = null
	var best_d := INF
	for h in hits:
		if float(h[1]) <= smallest * 2.0 and float(h[2]) < best_d:
			best = h[0]
			best_d = float(h[2])
	return best


func _set_sel(objs: Array, tiles := {}) -> void:
	if objs.size() != 1 or sel.size() != 1 or objs[0] != sel[0]:
		_spawn_cfg = false
		_grav_cfg = false
	sel = objs
	tsel = tiles
	_rebuild_inspector()


func _toggle_spawn_cfg() -> void:
	_spawn_cfg = not _spawn_cfg
	_rebuild_inspector()


func _focus_on(m) -> void:
	if _view_of(m) != null:
		cam.position = _rect_of(m).get_center()


# =====================================================================
# undo
# =====================================================================

func _push_undo(undo_cb: Callable, redo_cb: Callable) -> void:
	if _grp_depth > 0:
		_grp.append([undo_cb, redo_cb])
		return
	undo_stack.append([undo_cb, redo_cb])
	if undo_stack.size() > UNDO_LIMIT:
		undo_stack.pop_front()
	redo_stack.clear()


# Several edits that undo as one step.
func _begin_group() -> void:
	if _grp_depth == 0:
		_grp = []
	_grp_depth += 1


func _end_group() -> void:
	_grp_depth = maxi(0, _grp_depth - 1)
	if _grp_depth == 0 and not _grp.is_empty():
		var items := _grp
		_grp = []
		_push_undo(_run_group.bind(items, true), _run_group.bind(items, false))


func _run_group(items: Array, undoing: bool) -> void:
	if undoing:
		for i in range(items.size() - 1, -1, -1):
			items[i][0].call()
	else:
		for it in items:
			it[1].call()


func _undo() -> void:
	if drag != "" or undo_stack.is_empty():
		return
	var e = undo_stack.pop_back()
	e[0].call()
	redo_stack.append(e)
	_after_history()


func _redo() -> void:
	if drag != "" or redo_stack.is_empty():
		return
	var e = redo_stack.pop_back()
	e[1].call()
	undo_stack.append(e)
	_after_history()


func _after_history() -> void:
	_geo_changed()    # CUSTOM BUILD: see _pickables
	var keep := []
	for m in sel:
		if is_instance_valid(m) and m.get_parent() != null:
			keep.append(m)
	sel = keep
	tsel = {}
	_rebuild_inspector()


func _mark_dirty() -> void:
	_geo_changed()    # CUSTOM BUILD: see _pickables
	dirty = true
	_size_stale = true
	_size_wait = 0.0
	_update_title()


# =====================================================================
# object edits
# =====================================================================

func _apply_many(nodes: Array, prop: String, vals: Array, rebuild: bool) -> void:
	for i in nodes.size():
		var n = nodes[i]
		if not is_instance_valid(n):
			continue
		n.set(prop, vals[i])
		if n == model:
			continue
		if prop == "position":
			var v = _view_of(n)
			if v != null:
				v.position = vals[i]
		else:
			_refresh_view(n)
	if prop == "moving":
		_specials_stale = true    # CUSTOM BUILD (0.3.2): its path comes and goes (_moves)
	if prop == "position":
		_after_move(nodes)
	_mark_dirty()
	if rebuild:
		_rebuild_inspector()


func _change_many(nodes: Array, prop: String, news: Array, rebuild: bool) -> void:
	var olds := []
	for n in nodes:
		olds.append(n.get(prop))
	_apply_many(nodes, prop, news, rebuild)
	_push_undo(_apply_many.bind(nodes, prop, olds, true), _apply_many.bind(nodes, prop, news, true))


# Called by settings widgets.
func _set_prop(n, prop: String, val) -> void:
	if n == null or not is_instance_valid(n):
		return
	# CUSTOM BUILD: with objects of one kind selected, a setting is set on all
	if _multi_nodes.size() > 1 and _multi_nodes.has(n) and n != place_proto:
		var nodes := []
		var news := []
		for m in _multi_nodes:
			if is_instance_valid(m) and m.get_parent() != null and typeof(m.get(prop)) == typeof(val) and m.get(prop) != val:
				nodes.append(m)
				news.append(val)
		if not nodes.is_empty():
			_change_many(nodes, prop, news, false)
		return
	var old = n.get(prop)
	if typeof(old) == typeof(val) and old == val:
		return
	if n == place_proto:
		# Not in the level yet: just change it and show it on the outline.
		n.set(prop, val)
		_make_ghost()
		return
	_change_many([n], prop, [val], false)


# The level reads its spawn from spawn_point and starts the camera on the player.
func _after_move(nodes: Array) -> void:
	var pl = _find_player()
	if pl == null or not nodes.has(pl):
		return
	var v = _view_of(pl)
	var gp: Vector2 = pl.position
	if v is Node2D:
		gp = v.global_position
	if "spawn_point" in model:
		model.set("spawn_point", gp)
	var c = model.get_node_or_null("Camera2D")
	if c is Node2D:
		c.position = gp


# The race spawn (levels with a race menu have one) is not a separate thing in
# the editor: it is put on the player spawn whenever the level is written.
func _sync_race_spawn() -> void:
	var pv = _view_of(_find_player())
	if not (pv is Node2D):
		return
	var gp: Vector2 = pv.global_position
	for m in m2v.keys():
		if not is_instance_valid(m) or not (m is Node2D) or not m.is_in_group("race_spawn"):
			continue
		var parent_view = _view_of(m.get_parent())
		var lp := gp
		if parent_view is CanvasItem:
			lp = parent_view.get_global_transform().affine_inverse() * gp
		m.position = lp
		var mv = _view_of(m)
		if mv != null:
			mv.position = lp


func _local_delta(m: Node, d: Vector2) -> Vector2:
	var vp = _view_of(m.get_parent())
	if vp is CanvasItem:
		return vp.get_global_transform().affine_inverse().basis_xform(d)
	return d


# CUSTOM BUILD: index, when given, is the node's place among its siblings,
# worked out by the caller before a run of detaches (asking each node again
# after every removal makes the engine recount the whole folder each time).
func _detach(m: Node, index := -1) -> Dictionary:
	var info := {"node": m, "parent": m.get_parent(), "index": index if index >= 0 else m.get_index(), "owned": [], "views": {}}
	_collect_owned(m, info["owned"])
	for o in info["owned"]:
		if _tile_dirty.has(o):
			_sync_tile_node(o)
		if m2v.has(o):
			info["views"][o] = m2v[o]
			m2v.erase(o)
	var v = info["views"].get(m)
	if v != null and is_instance_valid(v) and v.get_parent() != null:
		v.get_parent().remove_child(v)
	m.get_parent().remove_child(m)
	sel.erase(m)
	return info


func _attach(info: Dictionary) -> void:
	_geo_changed()    # CUSTOM BUILD: see _pickables
	var p: Node = info["parent"]
	var m: Node = info["node"]
	if not is_instance_valid(p) or not is_instance_valid(m) or m.get_parent() != null:
		return
	p.add_child(m)
	p.move_child(m, mini(int(info["index"]), p.get_child_count() - 1))
	for o in info["owned"]:
		o.owner = model
	for o in info["views"]:
		m2v[o] = info["views"][o]
	var v = info["views"].get(m)
	var vp = _view_of(p)
	if v != null and is_instance_valid(v) and vp != null and v.get_parent() == null:
		vp.add_child(v)


func _detach_all(infos: Array) -> void:
	# CUSTOM BUILD: every place is read before anything is taken off (see
	# _detach). That is right when, within each folder, the list goes from the
	# last child to the first, which is how _delete_sel makes it; for any other
	# list (placing, pasting) each node is asked as it goes, as before.
	var places := []
	var descending := true
	var last := {}    # parent -> index of its previous node in the list
	for info in infos:
		var n: Node = info["node"]
		var at := -1
		if is_instance_valid(n) and n.get_parent() != null:
			at = n.get_index()
			var par: Node = n.get_parent()
			if last.has(par) and int(last[par]) <= at:
				descending = false
			last[par] = at
		places.append(at)
	for i in infos.size():
		var info: Dictionary = infos[i]
		var n: Node = info["node"]
		if is_instance_valid(n) and n.get_parent() != null:
			info.merge(_detach(n, int(places[i]) if descending else -1), true)
	_structure_changed()


func _attach_all(infos: Array) -> void:
	for i in range(infos.size() - 1, -1, -1):
		_attach(infos[i])
	_structure_changed()


func _structure_changed() -> void:
	_scan_tile_targets()
	_refresh_tile_ui()
	_specials_stale = true
	if mode == Mode.SELECT:
		_rebuild_outliner()
	_mark_dirty()


func _deletable(m: Node) -> bool:
	if m == model or not is_instance_valid(m) or m.get_parent() == null:
		return false
	if m.get_parent() == model and PROTECTED.has(str(m.name)):
		return false
	if m == _find_player():
		return false
	# One start line and one leaderboard per level: they move, but are never
	# deleted or copied.
	if _base_of(m) == "start_zone" or _base_of(m) == "leaderboard":
		return false
	return true


func _delete_sel() -> void:
	if sel.is_empty() and tsel.is_empty():
		return
	_begin_group()
	# CUSTOM BUILD (0.3): a camera room goes with its walls (shared ones stay
	# for the room beside it)
	for m in sel.duplicate():
		if _is_room(m) and str(m.name) != "camera_limits":
			sel.erase(m)
			_delete_room(m)
	if not tsel.is_empty():
		_begin_stroke()
		# CUSTOM BUILD: a big selection of blocks goes in one go (see
		# _erase_tiles_bulk); a small one block by block, as before
		if tsel.size() > BULK_TILES:
			_erase_tiles_bulk(tsel.keys())
		else:
			for k in tsel.keys():
				_erase_tile(k[0], k[1], k[2])
		_end_stroke()
		tsel = {}
	# CUSTOM BUILD: big selections. Which objects are inside another selected
	# one is looked up in a set (each object's parents, not every pair), and
	# the selection is emptied first so _detach doesn't search it each time.
	var todo := sel.duplicate()
	sel = []
	var chosen := {}
	for m in todo:
		if is_instance_valid(m):
			chosen[m] = true
	var by_parent := {}    # parent -> [[child index, node], ...]
	var parents := []
	var queued := {}
	var blocked := 0
	for m in todo:
		if is_instance_valid(m):
			# (one node in the selection twice goes once)
			if queued.has(m):
				continue
			queued[m] = true
			var nested := false
			var p = m.get_parent()
			while p != null:
				if chosen.has(p):
					nested = true
					break
				p = p.get_parent()
			if nested:
				continue
		if _deletable(m):
			var par: Node = m.get_parent()
			if not by_parent.has(par):
				by_parent[par] = []
				parents.append(par)
			by_parent[par].append([m.get_index(), m])
		else:
			blocked += 1
	if blocked > 0:
		_toast("The player spawn, start line, leaderboard and camera area can't be deleted.")
	# Each folder's children are taken off last first, with the places they had
	# before anything went (worked out above, in one pass): undo puts them back
	# first first (_attach_all goes backwards), so each lands where it was.
	var infos := []
	for par in parents:
		var kids: Array = by_parent[par]
		kids.sort_custom(func(a, b): return int(a[0]) > int(b[0]))
		for e in kids:
			infos.append(_detach(e[1], int(e[0])))
	if not infos.is_empty():
		_push_undo(_attach_all.bind(infos), _detach_all.bind(infos))
		_structure_changed()
	sel = []
	_end_group()
	_rebuild_inspector()


# CUSTOM BUILD: deleting a big selection of blocks. Erasing them one at a time
# (_erase_tile) runs the engine's terrain matching once per block, which took
# minutes for half a tower. Here the blocks with nothing left beside them are
# simply cleared; only the ones at the edge of the selection (next to a block
# that stays) go through terrain matching, once per terrain set, so the
# blocks around the hole get their edges just as with _erase_tile. Used above
# BULK_TILES blocks only, so small deletes work exactly as before.
const BULK_TILES := 200
const AROUND8 := [Vector2i(-1, -1), Vector2i(0, -1), Vector2i(1, -1), Vector2i(-1, 0),
	Vector2i(1, 0), Vector2i(-1, 1), Vector2i(0, 1), Vector2i(1, 1)]


func _erase_tiles_bulk(keys: Array) -> void:
	var groups := {}    # [node, layer] -> {cell: true}
	for k in keys:
		var g := [k[0], k[1]]
		if not groups.has(g):
			groups[g] = {}
		groups[g][k[2]] = true
	for g in groups.keys():
		var node = g[0]
		var layer: int = g[1]
		var tv = _view_of(node)
		if tv == null:
			continue
		var cells: Dictionary = groups[g]
		# the blocks next to one that stays; the rest are cleared at once
		var edge := []
		for cv in cells.keys():
			var c: Vector2i = cv
			_touch(node, layer, c)
			# (a selected cell that is already empty: nothing to do, as in
			# _erase_tile)
			if not _tm_has(tv, layer, c):
				continue
			var at_edge := false
			for o in AROUND8:
				var n: Vector2i = c + o
				if not cells.has(n) and _tm_has(tv, layer, n):
					at_edge = true
					break
			if at_edge:
				edge.append(c)
			else:
				_tm_set(tv, layer, c, -1, Vector2i(-1, -1), -1)
		# the edge blocks, as _erase_tile does them: blocks of a terrain through
		# terrain matching (all of one set together), the rest (slopes, single
		# tiles) cleared and their neighbours joined up again afterwards
		var by_set := {}    # terrain set -> Array[Vector2i]
		var plain := []
		for c in edge:
			var td = _tm_data(tv, layer, c)
			if td != null and td.terrain_set >= 0 and td.terrain >= 0:
				_touch_around(node, layer, c)
				if not by_set.has(td.terrain_set):
					by_set[td.terrain_set] = [] as Array[Vector2i]
				by_set[td.terrain_set].append(c)
			else:
				for dx in range(-2, 3):
					for dy in range(-2, 3):
						_touch(node, layer, c + Vector2i(dx, dy))
				plain.append(c)
		for tset in by_set.keys():
			var tcells: Array[Vector2i] = by_set[tset]
			_tm_terrain(tv, layer, tcells, int(tset), -1)
		for c in edge:
			_tm_set(tv, layer, c, -1, Vector2i(-1, -1), -1)
		var rejoin := {}    # Vector2i(terrain set, terrain) -> {cell: true}
		for c in plain:
			for o in AROUND8:
				var n: Vector2i = c + o
				if cells.has(n):
					continue
				var nd = _tm_data(tv, layer, n)
				if nd != null and nd.terrain_set >= 0 and nd.terrain >= 0:
					var rk := Vector2i(nd.terrain_set, nd.terrain)
					if not rejoin.has(rk):
						rejoin[rk] = {}
					rejoin[rk][n] = true
		for rk in rejoin.keys():
			var rcells: Array[Vector2i] = []
			rcells.assign(rejoin[rk].keys())
			_tm_terrain(tv, layer, rcells, rk.x, rk.y)


# A duplicated node's own children come back with no owner; PackedScene only
# saves nodes owned by the scene root.
func _own_tree(n: Node, owner_node: Node) -> void:
	n.owner = owner_node
	for c in n.get_children():
		if c.owner == null:
			_own_tree(c, owner_node)


# ---- barriers: invisible walls ----
#
# A barrier is a plain StaticBody2D with a rectangle shape, made by the editor
# (no scene file) and marked with the meta "le_barrier". The game draws nothing
# for it; the editor draws it hatched. The two that keep the knight inside the
# camera area carry the role "l" / "r" and follow the area when it is resized.
# One that has been deleted is simply not there to follow.

func _new_barrier(size: Vector2, role: String) -> StaticBody2D:
	var b := StaticBody2D.new()
	b.name = "barrier"
	b.set_meta("le_barrier", role)
	var cs := CollisionShape2D.new()
	cs.name = "CollisionShape2D"
	var sh := RectangleShape2D.new()
	sh.size = size
	cs.shape = sh
	b.add_child(cs)
	return b


# A copied node shares its shape with the original; give it its own, or
# resizing one barrier would resize them all.
func _unique_shapes(n: Node) -> void:
	if _is_box(n):
		var cs = n.get_node_or_null("CollisionShape2D")
		if cs is CollisionShape2D and cs.shape != null:
			cs.shape = cs.shape.duplicate()


func _barrier_rect(role: String, lim: Rect2) -> Rect2:
	# taller than the area, so the knight can't jump over the top of it
	var top := lim.position.y - 256.0
	var h := lim.size.y + 256.0
	if role == "l":
		return Rect2(lim.position.x - TILE, top, TILE, h)
	return Rect2(lim.end.x, top, TILE, h)


func _barrier_size(b) -> Vector2:
	var cs = b.get_node_or_null("CollisionShape2D")
	if cs is CollisionShape2D and cs.shape is RectangleShape2D:
		return cs.shape.size
	return Vector2(TILE, TILE)


func _shape_barrier(b: Node, r: Rect2) -> void:
	var cs = b.get_node_or_null("CollisionShape2D")
	if cs is CollisionShape2D and cs.shape is RectangleShape2D:
		cs.shape.size = r.size
	b.position = r.get_center()
	var v = _view_of(b)
	if v != null:
		v.position = b.position


# CUSTOM BUILD (0.3): the camera area's walls are room 1's walls (see
# "camera rooms"), which may be shared with a room beside it.
func _fit_barriers() -> void:
	var cl = model.get_node_or_null("camera_limits")
	if cl is Control:
		_fit_walls(cl)


func _add_side_barriers() -> void:
	var cl = model.get_node_or_null("camera_limits")
	if cl is Control:
		_add_room_walls(cl)


func _set_barrier_size(b, size: Vector2) -> void:
	if not is_instance_valid(b):
		return
	var cs = b.get_node_or_null("CollisionShape2D")
	if cs is CollisionShape2D and cs.shape is RectangleShape2D:
		cs.shape.size = Vector2(maxf(1.0, size.x), maxf(1.0, size.y))
	if b != place_proto:
		_mark_dirty()


func _change_barrier_size(b, size: Vector2) -> void:
	var old := _barrier_size(b)
	if old == size:
		return
	_set_barrier_size(b, size)
	if b != place_proto:
		_push_undo(_set_barrier_size.bind(b, old), _set_barrier_size.bind(b, size))


func _on_barrier_w(x: float, b) -> void:
	_change_barrier_size(b, Vector2(x, _barrier_size(b).y))


func _on_barrier_h(y: float, b) -> void:
	_change_barrier_size(b, Vector2(_barrier_size(b).x, y))


# ---- resizing a box (barrier or gravity changer) by its edges ----

# [box, "l" / "r" / "t" / "b"] for the box edge under the cursor, or []. Any
# point along an edge counts, on any barrier or gravity changer (selected ones
# first); the nearest edge wins.
func _box_handle_at(pos: Vector2) -> Array:
	# The side barriers share an edge with the camera area; there the camera
	# area wins (and the barriers follow it).
	if not _room_edge_at(pos).is_empty():
		return []
	var tol := 6.0 / cam.zoom.x
	var boxes: Array = []
	for m in sel:
		if _is_box(m):
			boxes.append(m)
	for m in _barriers + _gravs + _darks:
		if not boxes.has(m):
			boxes.append(m)
	var best: Array = []
	var best_d := tol
	for m in boxes:
		if not is_instance_valid(m) or m.get_parent() == null or _view_of(m) == null:
			continue
		var r := _rect_of_barrier(m)
		var in_y := pos.y > r.position.y - tol and pos.y < r.end.y + tol
		var in_x := pos.x > r.position.x - tol and pos.x < r.end.x + tol
		# the nearest side edge and the nearest top/bottom edge; near both is a
		# corner, which drags both ("lt", "rb", ...)
		var xe := ""
		var xd := tol + 1.0
		if in_y:
			var dl := absf(pos.x - r.position.x)
			var dr := absf(pos.x - r.end.x)
			xe = "l" if dl <= dr else "r"
			xd = minf(dl, dr)
		var ye := ""
		var yd := tol + 1.0
		if in_x:
			var dt := absf(pos.y - r.position.y)
			var db := absf(pos.y - r.end.y)
			ye = "t" if dt <= db else "b"
			yd = minf(dt, db)
		var edge := (xe if xd <= tol else "") + (ye if yd <= tol else "")
		if edge != "" and minf(xd, yd) <= best_d:
			best_d = minf(xd, yd)
			best = [m, edge]
	return best


# The resize pointer for an edge ("l", "t", ...) or a corner ("lt", "rb", ...).
func _edge_cursor(edge: String) -> Input.CursorShape:
	if edge.length() == 2:
		# top-left / bottom-right is a "\" diagonal, the other corners "/"
		return Input.CURSOR_FDIAGSIZE if (edge == "lt" or edge == "rb") else Input.CURSOR_BDIAGSIZE
	return Input.CURSOR_HSIZE if (edge == "l" or edge == "r") else Input.CURSOR_VSIZE


func _begin_box_drag(h: Array) -> void:
	drag = "boxsize"
	drag_node = h[0]
	drag_edge = str(h[1])
	drag_limits = _rect_of_barrier(drag_node)
	drag_box_old = [_barrier_size(drag_node), drag_node.position]
	# grabbing an edge of an unselected box selects it, so its size shows
	if not (sel.size() == 1 and sel[0] == drag_node):
		_set_sel([drag_node])


func _apply_box(m, size: Vector2, pos: Vector2) -> void:
	if not is_instance_valid(m):
		return
	var cs = m.get_node_or_null("CollisionShape2D")
	if cs is CollisionShape2D and cs.shape is RectangleShape2D:
		cs.shape.size = size
	m.position = pos
	var v = _view_of(m)
	if v != null:
		v.position = pos
	_mark_dirty()


func _drag_box_to(pos: Vector2) -> void:
	var m = drag_node
	if m == null or not is_instance_valid(m):
		return
	var p := _snap_pos(pos)
	var lo := drag_limits.position
	var hi := drag_limits.end
	var least := 4.0
	# an edge moves one side; a corner ("lt", "rb", ...) moves two
	if drag_edge.contains("l"):
		lo.x = minf(p.x, hi.x - least)
	if drag_edge.contains("r"):
		hi.x = maxf(p.x, lo.x + least)
	if drag_edge.contains("t"):
		lo.y = minf(p.y, hi.y - least)
	if drag_edge.contains("b"):
		hi.y = maxf(p.y, lo.y + least)
	var r := Rect2(lo, hi - lo)
	var np: Vector2 = drag_box_old[1] + _local_delta(m, r.get_center() - drag_limits.get_center())
	_apply_box(m, r.size, np)


func _finish_box_drag() -> void:
	var m = drag_node
	drag_node = null
	if m == null or not is_instance_valid(m) or drag_box_old.size() != 2:
		return
	var size := _barrier_size(m)
	var pos: Vector2 = m.position
	if size == drag_box_old[0] and pos == drag_box_old[1]:
		return
	_push_undo(_apply_box.bind(m, drag_box_old[0], drag_box_old[1]), _apply_box.bind(m, size, pos))
	_rebuild_inspector()


# ---- copy and paste ----
#
# Ctrl+C keeps the selection (blocks and objects) in memory in the same shape a
# preset has; Ctrl+V picks it up like a preset: it follows the mouse, R turns
# it, F mirrors it, a click puts it down.

func _free_clip() -> void:
	if clip.has("root") and is_instance_valid(clip["root"]):
		clip["root"].free()
	clip = {}


# The selection as a preset: {root, tiles, size}, or {} when there is nothing
# in it that can be copied. root is off-tree and the caller's to free.
func _build_group(root_name: String) -> Dictionary:
	if sel.is_empty() and tsel.is_empty():
		return {}
	var origin := Vector2.ZERO
	var tiles := []
	var size := Vector2i.ONE
	if not tsel.is_empty():
		var b := _tsel_bounds()
		size = b.size
		origin = Vector2(b.position) * TILE
		var marks = _hidden_marks(false)
		var mv = _view_of(marks) if marks != null else null
		for k in tsel:
			var v := _tm_get(_view_of(k[0]), k[1], k[2])
			var c: Vector2i = k[2] - b.position
			var entry := [_kind_of(k[0], k[1]), c.x, c.y, v[0], v[1], v[2]]
			# CUSTOM BUILD: a hidden wall stays one in the copy (a 7th field;
			# copies and presets from before have 6)
			if mv != null and int(_tm_get(mv, 0, k[2])[0]) >= 0:
				entry.append(true)
			tiles.append(entry)
	else:
		var r := Rect2()
		var first := true
		for m in sel:
			if not _deletable(m) or _view_of(m) == null:
				continue
			if first:
				r = _rect_of(m)
				first = false
			else:
				r = r.merge(_rect_of(m))
		origin = (r.position / TILE).floor() * TILE
		size = Vector2i(((r.end - origin) / TILE).ceil()).max(Vector2i.ONE)
	var root := Node2D.new()
	root.name = root_name
	root.set_meta("le_tiles", tiles)
	root.set_meta("le_size", size)
	for m in sel:
		if not _deletable(m) or _view_of(m) == null:
			continue
		# CUSTOM BUILD (0.3): camera rooms aren't copied (they can't overlap)
		if _is_room(m):
			continue
		# 14 = groups + scripts + instancing, but not signal connections: those
		# point at this level and are rebuilt when the copy is placed.
		var dup: Node = m.duplicate(14)
		# CUSTOM BUILD (0.3): a copy of a room's wall is a plain barrier
		if dup.has_meta("le_wall") or str(dup.get_meta("le_barrier", "")) in ["l", "r", "wall"]:
			dup.remove_meta("le_wall")
			dup.remove_meta("le_wall_block")
			dup.set_meta("le_barrier", "")
		root.add_child(dup)
		_own_tree(dup, root)
		var mv = _view_of(m)
		if dup is Node2D and mv is Node2D:
			dup.position = mv.global_position - origin
			dup.rotation = mv.global_rotation
	if tiles.is_empty() and root.get_child_count() == 0:
		root.free()
		return {}
	return {"root": root, "tiles": tiles, "size": size, "origin": origin}


func _copy_sel() -> bool:
	var g := _build_group("copy")
	if g.is_empty():
		_toast("Nothing here can be copied.")
		return false
	_free_clip()
	clip = g
	return true


func _paste() -> void:
	if not clip.has("root") or not is_instance_valid(clip["root"]):
		_toast("Nothing copied yet. Select something and press Ctrl+C.")
		return
	var keep := _box_for(mode) if mode != Mode.PRESET else _box_for(Mode.PRESET)
	_paste_box = keep
	_set_mode(Mode.PRESET)
	_clear_ghost()
	_free_preset()
	preset = {"name": "Copy", "path": "", "root": clip["root"].duplicate(), "tiles": clip["tiles"].duplicate(true), "size": clip["size"]}
	preset_ui.deselect_all()
	_make_ghost()
	_rebuild_inspector()


func _copy_and_paste() -> void:
	if _copy_sel():
		_paste()


# CUSTOM BUILD: the game's own spike tiles (tilesets/spike_tileset.tres): the
# close-set spike rows, spike walls and 45 degree spike lines its levels use
# for angled spikes, in a TileMap "spike_tiles" under "spikes" (as in the
# game's levels). They hurt like spikes (their collision is on the spikes'
# layer). Painted from the Tilemap section ("Spike Tiles" layer).
const SPIKE_TILESET := "res://tilesets/spike_tileset.tres"


func _ensure_spike_tiles() -> void:
	if model == null or not ResourceLoader.exists(SPIKE_TILESET):
		return
	var box = model.get_node_or_null("spikes")
	if box == null:
		box = Node2D.new()
		box.name = "spikes"
		model.add_child(box)
		box.owner = model
	if box.get_node_or_null("spike_tiles") != null:
		return
	var tm := TileMap.new()
	tm.name = "spike_tiles"
	tm.tile_set = load(SPIKE_TILESET)
	box.add_child(tm)
	tm.owner = model


# CUSTOM BUILD: M: with one object or one block selected, open the list it
# comes from with it picked (objects: the Objects list, ready to place more;
# blocks: its block style, slope or single tile).
func _open_in_menu() -> void:
	if sel.size() == 1 and tsel.is_empty():
		var m = sel[0]
		var path := str(m.scene_file_path)
		if m.has_meta("le_barrier"):
			path = INVISIBLE_BLOCK if bool(m.get_meta("le_block", false)) else BARRIER
		elif _is_grav(m):
			path = GRAVITY
		elif _is_dark(m):
			path = DARKNESS
		elif _is_room(m):
			path = ROOM
		elif m == _find_player():
			path = SPAWN
		if path == "" or not palette.has(path):
			_toast("That one isn't in the Objects list.", 2.0)
			return
		_art_panel = false
		_set_mode(Mode.PLACE)
		if palette_filter != null and palette_filter.text != "":
			palette_filter.text = ""
			_rebuild_palette_list("")
		_start_place(path)
		for i in palette_ui.item_count:
			if str(palette_ui.get_item_metadata(i)) == path:
				palette_ui.select(i)
				palette_ui.ensure_current_is_visible()
		return
	if sel.is_empty() and tsel.size() == 1:
		var k: Array = tsel.keys()[0]
		var tv = _view_of(k[0])
		if tv == null:
			return
		var g := _tm_get(tv, k[1], k[2])
		var pti := _slope_part_terrain(int(g[0]), Vector2i(g[1]))
		var td = _tm_data(tv, k[1], k[2])
		var want := -1
		var slope := false
		if pti >= 0:
			want = pti
			slope = true
		elif td != null and td.terrain_set >= 0 and td.terrain >= 0:
			# CUSTOM BUILD (0.3): on an art layer, that art; else the game's style
			var aid := str(k[0].get_meta("le_art_id", "")) if k[0] is Node else ""
			for i in terrain_list.size():
				var tl_aid := str(terrain_list[i][7]) if terrain_list[i].size() > 7 else ""
				if int(terrain_list[i][0]) == td.terrain_set and int(terrain_list[i][1]) == td.terrain and tl_aid == aid:
					want = i
		if want >= 0:
			_set_sel([])
			terrain_idx = want
			terrain_picked = true
			_set_mode(Mode.TERRAIN)
			_set_terrain_tab(2 if slope else (1 if bool(terrain_list[want][3]) else 0))
			return
		_set_sel([])
		_eyedrop(_cell_rect(tv, k[2]).get_center())
		return
	_toast("Select one object or one block first.", 2.0)


func _container_for(path: String) -> Node:
	if path != "":
		for m in m2v.keys():
			if is_instance_valid(m) and m != model and str(m.scene_file_path) == path and m.get_parent() != null:
				return m.get_parent()
	var base := path.get_file().get_basename()
	var want := "items"
	if base == "checkpoint":
		want = "checkpoints"
	elif base.contains("spike"):
		want = "spikes"
	var c = model.get_node_or_null(want)
	if c == null:
		var box := Node2D.new()
		box.name = want
		model.add_child(box)
		box.owner = model
		_refresh_view(box)
		c = box
	return c


# Hook a freshly placed object up to the level script the same way its
# siblings are, so e.g. a new checkpoint actually sets the respawn point.
func _wire(inst: Node) -> void:
	var sp := str(inst.scene_file_path)
	if sp == "":
		return
	var sib = null
	for m in m2v.keys():
		if m != inst and m != model and is_instance_valid(m) and str(m.scene_file_path) == sp and m.get_parent() != null:
			sib = m
			break
	if sib != null:
		for s in sib.get_signal_list():
			var sig := str(s["name"])
			for c in sib.get_signal_connection_list(sig):
				var cb: Callable = c["callable"]
				if cb.is_custom() or (int(c["flags"]) & CONNECT_PERSIST) == 0:
					continue
				var tgt = cb.get_object()
				if tgt == null or not (tgt is Node):
					continue
				if tgt != model and tgt.owner != model:
					continue
				# not another object's own handler (a second checkpoint's
				# body_entered ended up calling the first one's)
				if tgt == sib or sib.is_ancestor_of(tgt):
					continue
				var ncb := Callable(tgt, cb.get_method())
				if not inst.is_connected(sig, ncb):
					inst.connect(sig, ncb, CONNECT_PERSIST)
		return
	var base := sp.get_file().get_basename()
	for r in WIRE_RULES:
		if inst.has_signal(r[0]) and model.has_method(r[1]) and (r[2] == "" or r[2] == base):
			var rcb := Callable(model, r[1])
			if not inst.is_connected(r[0], rcb):
				inst.connect(r[0], rcb, CONNECT_PERSIST)


# Put a new node into the level at a world position. Returns the undo info.
func _insert(inst: Node, parent: Node, pos: Vector2) -> Dictionary:
	_unique_shapes(inst)
	# signs and campfires carry changes on parts of their own scene
	var keep_sign := _base_of(inst) == "sign" or _base_of(inst) == "campfire"
	parent.add_child(inst, true)
	_own_tree(inst, model)
	# a sign's text lives on its label, saved only with "editable children"
	if keep_sign:
		model.set_editable_instance(inst, true)
	_wire(inst)
	var lp := pos
	var vp = _view_of(parent)
	if vp is CanvasItem:
		lp = vp.get_global_transform().affine_inverse() * pos
	if inst is Node2D or inst is Control:
		inst.position = lp
	_refresh_view(inst)
	return {"node": inst}


func _ghost_rel(drawn := true) -> Rect2:
	if ghost != null and is_instance_valid(ghost):
		return _rel_rect(ghost, drawn)
	return Rect2()


# Is there a solid block in this grid square?
func _solid_at(cell: Vector2i) -> bool:
	var at := Vector2(cell) * TILE + Vector2(TILE, TILE) * 0.5
	for t in tile_targets:
		if t["kind"] != 0:
			continue
		var tv = _view_of(t["node"])
		if tv == null:
			continue
		var g := _tm_get(tv, t["layer"], _cell_in(tv, at))
		# CUSTOM BUILD (0.3.2): grass tips aren't a block (a dragged spike
		# replaces them, see _stamp_at)
		if int(g[0]) >= 0 and not _is_tip(g):
			return true
	return false


# CUSTOM BUILD (0.3.2): the grass tips in a square, taken away (a spike
# dragged into it replaces them; undone with the drag).
func _clear_tips_at(cell: Vector2i) -> void:
	var at := Vector2(cell) * TILE + Vector2(TILE, TILE) * 0.5
	for t in tile_targets:
		if t["kind"] != 0:
			continue
		var tv = _view_of(t["node"])
		if tv == null:
			continue
		var tc := _cell_in(tv, at)
		var old := _tm_get(tv, t["layer"], tc)
		if not _is_tip(old):
			continue
		_tm_set(tv, t["layer"], tc, -1, Vector2i(-1, -1), -1)
		_mark_tiles(t["node"], t["layer"])
		var entries := [[t["node"], t["layer"], tc, old, _tm_get(tv, t["layer"], tc)]]
		_mark_dirty()
		_push_undo(_apply_cells.bind(entries, 3), _apply_cells.bind(entries, 4))


# Dragging spikes: at any grid snap, a spike dragged over an empty square next
# to a block sits on that block's surface (on top, underneath, or on a side,
# turned to point away from it), one per block; anywhere else the drag lays
# none. The first spike, where the click landed, goes there like any click.
func _stamp_at(pos: Vector2, surface := true) -> void:
	if place_proto == null or not is_instance_valid(place_proto) or not (place_proto is Node2D):
		return
	if not surface:
		_stamp_one(_snap_obj(pos, _ghost_rel(), _ghost_rel(false)), place_proto.rotation)
		return
	# While dragging (at any grid snap), a spike only goes where it can sit on
	# a block, and on every block face the square touches (a square in a nook
	# gets one on the floor and one on the wall). A square in the air, inside
	# a block, or touching a block only at a corner gets none. Clicking still
	# places a spike anywhere.
	var c := _grid_cell(pos)
	if _solid_at(c):
		return
	var mid := Vector2(c) * TILE + Vector2(TILE, TILE) * 0.5
	# [block beside it, turn, where the spike's base goes]
	var sides := [
		[Vector2i(0, 1), 0.0, Vector2(mid.x, (c.y + 1) * TILE)],
		[Vector2i(0, -1), PI, Vector2(mid.x, c.y * TILE)],
		[Vector2i(-1, 0), PI * 0.5, Vector2(c.x * TILE, mid.y)],
		[Vector2i(1, 0), PI * 1.5, Vector2((c.x + 1) * TILE, mid.y)],
	]
	var placed := false
	for s in sides:
		if _solid_at(c + s[0]):
			_stamp_one(s[2], s[1])
			placed = true
	if placed:
		_clear_tips_at(c)    # CUSTOM BUILD (0.3.2): spikes replace grass tips


# ---- CUSTOM BUILD: barriers laid by dragging ----
# The first goes where the click landed; the drag adds one at every step of
# the barrier's own size from there (gaps filled when the mouse moves fast),
# each a barrier of its own.

var _bp_first := Vector2.ZERO    # where the drag's first barrier went
var _bp_last := Vector2i.ZERO    # the step the drag reached last


func _proto_is_barrier() -> bool:
	return place_proto != null and is_instance_valid(place_proto) and place_proto.has_meta("le_barrier") \
		and str(place_proto.get_meta("le_barrier")) == "" and not bool(place_proto.get_meta("le_block", false))


func _barrier_step() -> Vector2:
	var sz := _barrier_size(place_proto)
	return Vector2(maxf(1.0, sz.x), maxf(1.0, sz.y))


func _barrier_paint_to(pos: Vector2) -> void:
	var k := Vector2i(((pos - _bp_first) / _barrier_step()).round())
	var d := k - _bp_last
	var n := maxi(absi(d.x), absi(d.y))
	for i in range(1, n + 1):
		_barrier_one(_bp_last + Vector2i((Vector2(d) * float(i) / float(n)).round()))
	_bp_last = k


func _barrier_one(step: Vector2i) -> void:
	var key := "%d,%d" % [step.x, step.y]
	if _stamp_keys.has(key):
		return
	_stamp_keys[key] = true
	_place_at(_bp_first + Vector2(step) * _barrier_step())


# One spike of a drag, unless that spot already got one.
func _stamp_one(spot: Vector2, rot: float) -> void:
	var key := "%d,%d,%d" % [roundi(spot.x), roundi(spot.y), posmod(roundi(rad_to_deg(rot)), 360)]
	if _stamp_keys.has(key):
		return
	_stamp_keys[key] = true
	var keep: float = place_proto.rotation
	place_proto.rotation = rot
	_place_at(spot)
	place_proto.rotation = keep


# ---- CUSTOM BUILD: spike paint (P) ----
#
# With spikes picked and paint on, dragging lays a spike every 4 px along the
# cursor's path, lying along it (base along the path, tip to the left of the
# way you move; Shift flips it), turned to the nearest degree. A click without
# a drag places one like usual.

const SPIKE_STEP := 2.0
const SPIKE_GAP := 12.0
var spike_paint := false
var _sp_last := Vector2.ZERO
var _sp_placed := 0
var _sp_pts: Array = []
var _sp_start := Vector2.ZERO    # where the drag began (Shift: straight line)


func _proto_is_spikes() -> bool:
	return place_proto != null and is_instance_valid(place_proto) and str(place_proto.scene_file_path).get_file().get_basename() == "spikes"


func _toggle_spike_paint() -> void:
	spike_paint = not spike_paint
	_toast("Spike paint on: drag to lay spikes that point the way you move" if spike_paint else "Spike paint off", 2.0)
	_rebuild_inspector()


func _spike_paint_to(pos: Vector2) -> void:
	if not _proto_is_spikes() or not (place_proto is Node2D):
		return
	# CUSTOM BUILD: while dragging, the stroke is recorded every 2 px and shown
	# as a dense line of see-through spikes; nothing is placed yet (see
	# _finish_spike_paint)
	# CUSTOM BUILD: Shift: a straight line from where the drag began to the
	# cursor, redrawn (and turned) as the cursor moves
	if Input.is_key_pressed(KEY_SHIFT):
		_sp_pts = []
		var ld := pos - _sp_start
		var flip := PI if Input.is_key_pressed(KEY_ALT) else 0.0
		if ld.length() >= SPIKE_STEP:
			var ang := deg_to_rad(snappedf(rad_to_deg(ld.angle() + flip), 1.0))
			for i in int(ld.length() / SPIKE_STEP) + 1:
				_sp_pts.append([_sp_start + ld.normalized() * SPIKE_STEP * i, ang])
		_sp_last = pos
		overlay.queue_redraw()
		return
	var d := pos - _sp_last
	if d.length() < SPIKE_STEP:
		return
	while d.length() >= SPIKE_STEP:
		var nxt := _sp_last + d.normalized() * SPIKE_STEP
		# lying along the path (its base follows the cursor: upright spikes
		# for a sideways stroke, sideways ones for an up/down stroke), the tip
		# on the left of the way you move (Shift: the right), turned to the
		# nearest degree along the last 8 px of path
		var from: Vector2 = _sp_pts[maxi(0, _sp_pts.size() - 4)][0] if not _sp_pts.is_empty() else _sp_last
		var along := nxt - from
		var turn := rad_to_deg(along.angle()) + (180.0 if Input.is_key_pressed(KEY_ALT) else 0.0)
		_sp_pts.append([nxt, deg_to_rad(snappedf(turn, 1.0))])
		_sp_last = nxt
		d = pos - _sp_last
	overlay.queue_redraw()


# On release: the stroke becomes spikes laid edge to edge along it, one per
# hitbox width (the spike's hitbox is 14 px wide at its base; 12 px apart so
# curves stay covered), each turned the way the stroke ran there. A stroke of
# hundreds of 2 px steps becomes a few dozen spikes with the same shape.
func _finish_spike_paint(pos: Vector2) -> void:
	if not _proto_is_spikes():
		return
	if _sp_pts.is_empty():
		_place_at(_snap_obj(pos, _ghost_rel(), _ghost_rel(false)))
		return
	var gap := SPIKE_GAP * maxf(0.1, absf(place_proto.scale.x))
	var keep: float = place_proto.rotation
	var since := gap    # so the first point gets one
	var prev: Vector2 = _sp_pts[0][0]
	for i in _sp_pts.size():
		var p: Vector2 = _sp_pts[i][0]
		since += p.distance_to(prev)
		prev = p
		if since < gap:
			continue
		since = 0.0
		# the angle around this spot: the stroke 6 px either side
		var a: Vector2 = _sp_pts[maxi(0, i - 3)][0]
		var b: Vector2 = _sp_pts[mini(_sp_pts.size() - 1, i + 3)][0]
		var turn: float = _sp_pts[i][1]
		if a.distance_to(b) > 0.5:
			var flip := absf(angle_difference(turn, (b - a).angle())) > PI * 0.5
			turn = (b - a).angle() + (PI if flip else 0.0)
		place_proto.rotation = deg_to_rad(snappedf(rad_to_deg(turn), 1.0))
		_place_at(p.round())
		_sp_placed += 1
	place_proto.rotation = keep
	_sp_pts = []
	overlay.queue_redraw()


# The see-through spikes of a stroke being drawn.
func _draw_spike_stroke() -> void:
	if _sp_pts.is_empty() or ghost == null or not is_instance_valid(ghost):
		return
	var spr = ghost.get_node_or_null("Sprite2D")
	if not (spr is Sprite2D) or spr.texture == null:
		return
	var tex: Texture2D = spr.texture
	var sz := tex.get_size()
	var sc: Vector2 = place_proto.scale if place_proto is Node2D else Vector2.ONE
	for e in _sp_pts:
		overlay.draw_set_transform(e[0], float(e[1]), sc)
		overlay.draw_texture_rect(tex, Rect2(spr.position - sz * 0.5, sz), false, Color(1, 1, 1, 0.45))
	overlay.draw_set_transform_matrix(Transform2D.IDENTITY)


func _place_at(pos: Vector2) -> void:
	if place_proto == null or not is_instance_valid(place_proto):
		_toast("Pick an object from the list first.")
		return
	var inst: Node = place_proto.duplicate()
	var parent: Node = null
	if place_parent != null and is_instance_valid(place_parent) and (place_parent == model or model.is_ancestor_of(place_parent)):
		parent = place_parent
	else:
		parent = _container_for(str(inst.scene_file_path))
	var infos := [_insert(inst, parent, pos)]
	_push_undo(_detach_all.bind(infos), _attach_all.bind(infos))
	_structure_changed()


# CUSTOM BUILD (0.2.6): Player Spawn from the Objects list: a level has one
# spawn, so placing it moves that one here (one undo step), instead of
# dragging it all the way across a big level.
func _place_spawn(pos: Vector2) -> void:
	var pl = _find_player()
	if pl == null:
		return
	var at := _snap_obj(pos, _ghost_rel(), _ghost_rel(false))
	var lp := at
	var vp = _view_of(pl.get_parent())
	if vp is CanvasItem:
		lp = vp.get_global_transform().affine_inverse() * at
	if pl.position == lp:
		return
	_change_many([pl], "position", [lp], true)
	_toast("Player spawn moved here.", 1.5)


func _clear_ghost() -> void:
	if ghost != null and is_instance_valid(ghost):
		ghost.free()
	ghost = null


func _free_proto() -> void:
	# CUSTOM BUILD: a text box in the panel being edited for this object (a
	# sign's text) saves when it loses focus; let it do that now, while the
	# object still exists. Freeing the object first left that save pointing
	# at a freed object: a script error, which stops the game where it runs
	# from the Godot editor (switching from Sign to Checkpoint "froze" it).
	var fo = get_viewport().gui_get_focus_owner()
	if fo != null and insp != null and insp.is_ancestor_of(fo):
		fo.release_focus()
	if place_proto != null and is_instance_valid(place_proto) and place_proto.get_parent() == null:
		place_proto.free()
	place_proto = null
	place_parent = null


# The see-through outline that follows the mouse: a script-less copy of what
# will be placed, so it always shows the same settings and rotation.
func _make_ghost() -> void:
	_clear_ghost()
	var src: Node = null
	if mode == Mode.PRESET:
		if preset.has("root"):
			src = preset["root"]
	elif place_proto != null and is_instance_valid(place_proto):
		src = place_proto
	if src == null:
		return
	var g = src.duplicate(0)
	if g == null:
		return
	if _is_sanitized(g) or not (g is CanvasItem):
		g.free()
		return
	_sanitize_view(g)
	if mode == Mode.PRESET:
		var kids_m := src.get_children()
		var kids_g: Array = g.get_children()
		for i in mini(kids_m.size(), kids_g.size()):
			_fixup_pair(kids_m[i], kids_g[i])
	else:
		_fixup_pair(src, g)
	g.process_mode = Node.PROCESS_MODE_DISABLED
	g.modulate = Color(1, 1, 1, 0.6)
	world.add_child(g)
	ghost = g


func _start_place(path: String) -> void:
	_free_proto()
	if path == INVISIBLE_BLOCK:
		place_proto = _new_barrier(Vector2(TILE, TILE), "")
		place_proto.set_meta("le_block", true)
		place_proto.name = "invisible_block"
		_make_ghost()
		_rebuild_inspector()
		return
	if path == BARRIER:
		place_proto = _new_barrier(Vector2(TILE, TILE), "")
		_make_ghost()
		_rebuild_inspector()
		return
	if path == GRAVITY:
		place_proto = _new_gravity_box()
		_make_ghost()
		_rebuild_inspector()
		return
	# CUSTOM BUILD (0.3)
	if path == DARKNESS:
		place_proto = _new_darkness_box()
		_make_ghost()
		_rebuild_inspector()
		return
	if path == ROOM:
		# no outline object: the room's box is drawn where it would go
		place_proto = _new_room()
		_rebuild_inspector()
		return
	# CUSTOM BUILD (0.2.6): the outline is the spawn's own picture of the knight
	if path == SPAWN:
		var pl = _find_player()
		var pv = _view_of(pl) if pl != null else null
		if pv == null:
			_toast("This level has no player spawn.")
			return
		var g := Node2D.new()
		g.name = "player_spawn"
		g.set_meta("le_spawn", true)
		var psp = pv.get_node_or_null("sprite")
		if psp is Sprite2D:
			g.add_child(psp.duplicate(0))
		place_proto = g
		_make_ghost()
		_rebuild_inspector()
		return
	var ps = load(path)
	if not (ps is PackedScene):
		_toast("Could not load " + path)
		return
	place_proto = _instantiate(ps, false)
	# A campfire placed in a custom level is just a fire to look at: it opens
	# no menu (not usable) and has no sign (its sign is part of the campfire
	# scene, so it is hidden; signs are their own object).
	# CUSTOM BUILD (0.3.2): a well placed with the editor is just the well,
	# without the patch of see-through ground under it (well.gd, le_thumbs.gd)
	if path.get_file().get_basename() == "well":
		place_proto.set_meta("le_well_only", true)
	if path.get_file().get_basename() == "campfire":
		place_proto.set("unlocked", false)
		var cs = place_proto.get_node_or_null("slope_sign")
		if cs is CanvasItem:
			cs.visible = false
	# A moving platform that goes nowhere is no use: start it with a short
	# sideways path, which the handles then reshape.
	if _moves(place_proto) and place_proto.get("distance") == Vector2.ZERO:
		place_proto.set("distance", Vector2(48, 0))
	# Editor-placed moving platforms start where they are put, on their path
	# (moving_platform.gd / moving_slope_platform.gd read this).
	if MOVERS.has(path.get_file().get_basename()):
		place_proto.set_meta("le_on_path", true)
	# CUSTOM BUILD: a new teleporter goes back to the level editor screen
	if path.get_file().get_basename() == "teleporter" and place_proto.get("location") is String:
		place_proto.set("location", SELECT_SCENE)
	_make_ghost()
	_rebuild_inspector()


# "Place copies": click in the level to drop copies of an object, settings and all.
func _start_stamp(n: Node) -> void:
	if not is_instance_valid(n) or n.get_parent() == null:
		return
	var parent := n.get_parent()
	_set_mode(Mode.PLACE)
	_free_proto()
	place_proto = n.duplicate()
	place_parent = parent
	_make_ghost()
	_rebuild_inspector()
	_toast("Click to place copies. Right-click or Esc to stop.")


# The next quarter turn after `rot`. Q / E can leave any angle; R then snaps to
# 0 / 90 / 180 / 270 instead of carrying the odd angle along.
# CUSTOM BUILD: R turns spikes by eighths (45 degrees), everything else by
# quarters.
func _next_turn(m, rot: float) -> float:
	if m != null and is_instance_valid(m) and _base_of(m) == "spikes":
		var e := PI * 0.25
		return fposmod((floorf(fposmod(rot, TAU) / e + 0.001) + 1.0) * e, TAU)
	return _next_quarter(rot)


func _next_quarter(rot: float) -> float:
	var q := PI * 0.5
	return fposmod((floorf(fposmod(rot, TAU) / q + 0.001) + 1.0) * q, TAU)


# R. One object turns a quarter about the middle of its picture, so a spike
# stays in its square and points a new way. A group (several objects, or any
# blocks) turns as one rigid piece: everything keeps its place in the group.
func _rotate_sel() -> void:
	if sel.is_empty() and tsel.is_empty():
		return
	var group: bool = sel.size() > 1 or not tsel.is_empty()
	var use_tiles: bool = not tsel.is_empty()
	var origin := Vector2.ZERO
	var height := 0.0
	var center := Vector2.ZERO
	if use_tiles:
		# the same turn the blocks make: about the top-left of their bounds
		var b := _tsel_bounds()
		origin = Vector2(b.position) * TILE
		height = b.size.y * TILE
	elif group:
		var r := Rect2()
		var first := true
		for m in sel:
			if _view_of(m) == null:
				continue
			if first:
				r = _rect_of(m)
				first = false
			else:
				r = r.merge(_rect_of(m))
		# on the half-block lattice, so pieces that sat on the grid stay on it
		center = (r.get_center() / (TILE * 0.5)).round() * (TILE * 0.5)
	_begin_group()
	if use_tiles:
		_rotate_tiles()
	var nodes := []
	var old_rot := []
	var new_rot := []
	var old_pos := []
	var new_pos := []
	for m in sel:
		var v = _view_of(m)
		if not (m is Node2D) or v == null or (not group and _rot_kind(m) == "none"):
			continue
		nodes.append(m)
		old_rot.append(m.rotation)
		old_pos.append(m.position)
		if group:
			var g: Vector2 = v.global_position
			var ng := Vector2.ZERO
			if use_tiles:
				var rel := g - origin
				ng = origin + Vector2(height - rel.y, rel.x)
			else:
				ng = center + Vector2(center.y - g.y, g.x - center.x)
			# things that don't turn (orbs, the leaderboard) still move with the group
			if _rot_kind(m) != "none":
				m.rotation = fposmod(m.rotation + PI * 0.5, TAU)
			m.position = m.position + _local_delta(m, ng - g)
			_refresh_view(m)
		elif _rot_kind(m) == "quarter":
			# platforms turn about their own origin: same place, same path
			m.rotation = _next_quarter(m.rotation)
			_refresh_view(m)
		else:
			var c0 := _rect_of(m).get_center()
			m.rotation = _next_turn(m, m.rotation)
			_refresh_view(m)
			var c1 := _rect_of(m).get_center()
			m.position = m.position + _local_delta(m, c0 - c1)
			var v2 = _view_of(m)
			if v2 != null:
				v2.position = m.position
		new_rot.append(m.rotation)
		new_pos.append(m.position)
	if not nodes.is_empty():
		_push_undo(_apply_many.bind(nodes, "rotation", old_rot, true), _apply_many.bind(nodes, "rotation", new_rot, true))
		_push_undo(_apply_many.bind(nodes, "position", old_pos, true), _apply_many.bind(nodes, "position", new_pos, true))
		_after_move(nodes)
		_mark_dirty()
	_end_group()
	_rebuild_inspector()


# ---- start line height ----
#
# The start line is the edge of the start zone's box. Its ends have handles:
# dragging one stretches the zone up or down (its scale.y), with the other end
# staying where it is.

var _sl_line: Array = []          # [x, top, bottom] when the drag began


# [start zone, "t" or "b"] for the handle under the cursor, or [].
func _startline_handle_at(pos: Vector2) -> Array:
	var tol := 8.0 / cam.zoom.x
	for sz in _start_zones:
		if not is_instance_valid(sz) or sz.get_parent() == null:
			continue
		var ln := _start_line(sz)
		if ln.size() != 5:
			continue
		if pos.distance_to(ln[0]) <= tol:
			return [sz, "t"]
		if pos.distance_to(ln[1]) <= tol:
			return [sz, "b"]
	return []


func _begin_startline_drag(grip: Array) -> void:
	drag = "startline"
	drag_node = grip[0]
	drag_edge = str(grip[1])
	var v0 = _view_of(drag_node)
	var g0: Transform2D = v0.get_global_transform() if v0 is Node2D else Transform2D.IDENTITY
	drag_old = [drag_node.scale, drag_node.position, g0]
	_sl_line = _start_line(drag_node)


func _drag_startline_to(pos: Vector2) -> void:
	var m = drag_node
	if m == null or not is_instance_valid(m) or _sl_line.size() != 5:
		return
	var v = _view_of(m)
	if not (v is Node2D):
		return
	# CUSTOM BUILD: in the box's own space, so a turned line stretches along
	# itself; the end not being dragged stays where it is.
	var g0: Transform2D = drag_old[2]
	var top: float = _sl_line[3]
	var bottom: float = _sl_line[4]
	var old_h := bottom - top
	if old_h <= 0.0:
		return
	var least := TILE / maxf(0.001, absf(g0.get_scale().y))
	var y: float = (g0.affine_inverse() * _snap_pos(pos)).y
	var s := 1.0
	var anchor := bottom
	if drag_edge == "t":
		s = (bottom - minf(y, bottom - least)) / old_h
	else:
		s = (maxf(y, top + least) - top) / old_h
		anchor = top
	var sc := Vector2(drag_old[0].x, drag_old[0].y * s)
	var np: Vector2 = drag_old[1] + _local_delta(m, g0.basis_xform(Vector2(0, (1.0 - s) * anchor)))
	m.scale = sc
	m.position = np
	v.scale = sc
	v.position = np


func _finish_startline_drag() -> void:
	var m = drag_node
	drag_node = null
	if m == null or not is_instance_valid(m):
		return
	var olds: Array = drag_old
	if m.scale == olds[0] and m.position == olds[1]:
		return
	_begin_group()
	_push_undo(_apply_many.bind([m], "scale", [olds[0]], true), _apply_many.bind([m], "scale", [m.scale], true))
	_push_undo(_apply_many.bind([m], "position", [olds[1]], true), _apply_many.bind([m], "position", [m.position], true))
	_end_group()
	_mark_dirty()
	_rebuild_inspector()


# ---- CUSTOM BUILD: one-way platforms longer than 32 px ----
#
# The length is the meta "le_len" (see oneway_platform.gd). Dragging an end
# handle stretches the platform from the other end, in steps of 8 px; it
# works the same when the platform is turned.

func _is_oneway(m) -> bool:
	return m != null and is_instance_valid(m) and _base_of(m) == "oneway_platform"


func _oneway_len(m) -> float:
	return float(m.get_meta("le_len", 32.0))


# Its two ends in the world: [left, right] in its own space.
func _oneway_ends(m) -> Array:
	var v = _view_of(m)
	if not (v is Node2D):
		return []
	var xf: Transform2D = v.get_global_transform()
	var h := _oneway_len(m) * 0.5
	return [xf * Vector2(-h, 4), xf * Vector2(h, 4)]


func _oneway_handle_at(pos: Vector2) -> Array:
	if mode != Mode.SELECT or sel.size() != 1 or not _is_oneway(sel[0]):
		return []
	var ends := _oneway_ends(sel[0])
	if ends.size() != 2:
		return []
	var tol := 8.0 / cam.zoom.x
	if pos.distance_to(ends[0]) <= tol:
		return [sel[0], "l"]
	if pos.distance_to(ends[1]) <= tol:
		return [sel[0], "r"]
	return []


func _oneway_cursor(m) -> Input.CursorShape:
	if m != null and is_instance_valid(m) and m is Node2D and absf(sin(m.rotation)) > 0.5:
		return Input.CURSOR_VSIZE
	return Input.CURSOR_HSIZE


func _begin_oneway_drag(h: Array) -> void:
	drag = "oneway"
	drag_node = h[0]
	drag_edge = str(h[1])
	var v = _view_of(drag_node)
	var xf: Transform2D = v.get_global_transform() if v is Node2D else Transform2D.IDENTITY
	drag_old = [_oneway_len(drag_node), drag_node.position, xf]


func _drag_oneway_to(pos: Vector2) -> void:
	var m = drag_node
	if not _is_oneway(m) or not (drag_old is Array) or drag_old.size() != 3:
		return
	var l0: float = drag_old[0]
	var xf: Transform2D = drag_old[2]
	var lx: float = (xf.affine_inverse() * pos).x
	var right := drag_edge == "r"
	var fixed := -l0 * 0.5 if right else l0 * 0.5
	var length := maxf(16.0, snappedf((lx - fixed) if right else (fixed - lx), 8.0))
	var cx := fixed + (length * 0.5 if right else -length * 0.5)
	_set_oneway(m, length, drag_old[1] + _local_delta(m, xf.basis_xform(Vector2(cx, 0))))


func _finish_oneway_drag() -> void:
	var m = drag_node
	drag_node = null
	if not _is_oneway(m) or not (drag_old is Array) or drag_old.size() != 3:
		return
	var l1 := _oneway_len(m)
	var p1: Vector2 = m.position
	if l1 == float(drag_old[0]) and p1 == drag_old[1]:
		return
	_push_undo(_set_oneway.bind(m, float(drag_old[0]), drag_old[1]), _set_oneway.bind(m, l1, p1))
	_mark_dirty()
	_rebuild_inspector()


func _set_oneway(m, length: float, pos: Vector2) -> void:
	if not is_instance_valid(m):
		return
	if is_equal_approx(length, 32.0) and m.has_meta("le_len"):
		m.remove_meta("le_len")
	else:
		m.set_meta("le_len", length)
	m.position = pos
	if m != place_proto:
		_refresh_view(m)
		_mark_dirty()
	else:
		_make_ghost()


# From the panel: stretched about its middle.
func _change_oneway(m, length: float, pos: Vector2) -> void:
	var l0 := _oneway_len(m)
	var p0: Vector2 = m.position
	if is_equal_approx(l0, length):
		return
	_set_oneway(m, length, pos)
	if m != place_proto:
		_push_undo(_set_oneway.bind(m, l0, p0), _set_oneway.bind(m, length, pos))


# ---- moving platforms: the path and its handles ----

#
# A moving platform swings sideways by distance.x and up and down by
# distance.y around the middle of its path (a flat path is distance.y = 0).
# One placed with the editor carries the meta "le_on_path": it sits ON its
# path, where it starts, and the game works the middle out from there (see
# moving_platform.gd). Older ones sit in the middle. Turning a platform never
# changes its path.
#
# When one is selected its path is drawn with two handles: orange for the
# sideways swing, on the far side from the platform, blue for up/down, and
# purple for the start offset (which tilts the loop).

# Whether an object moves along a path: it has one (distance, phase_time),
# and, if it has a Moving switch (a spring, CUSTOM BUILD 0.3.2), that's on.
func _moves(m) -> bool:
	if m == null or not is_instance_valid(m):
		return false
	if not (m.get("distance") is Vector2) or m.get("phase_time") == null:
		return false
	var mv = m.get("moving")
	return not (mv is bool and not mv)


# A spring's Moving switch (CUSTOM BUILD 0.3.2): switched on, a spring with
# no path yet gets a short sideways one, as a new moving platform does, and
# sits on its path where it is.
func _set_moving(on: bool, n) -> void:
	if not is_instance_valid(n):
		return
	if on:
		n.set_meta("le_on_path", true)
	if on and n.get("distance") == Vector2.ZERO:
		if n == place_proto:
			n.set("distance", Vector2(48, 0))
		else:
			_begin_group()
			_set_prop(n, "distance", Vector2(48, 0))
			_set_prop(n, "moving", on)
			_end_group()
			_specials_stale = true
			_rebuild_inspector.call_deferred()
			return
	_set_prop(n, "moving", on)
	_specials_stale = true
	_rebuild_inspector.call_deferred()


func _path_point(m, t: float) -> Vector2:
	var d: Vector2 = m.get("distance")
	var off := float(m.get("phase_offset")) if m.get("phase_offset") != null else 0.0
	return Vector2(cos(TAU * (t + off)) * d.x, sin(TAU * t) * d.y)


func _mover_pos(m) -> Vector2:
	if m == place_proto and ghost is Node2D:
		return ghost.global_position
	var v = _view_of(m)
	return v.global_position if v is Node2D else Vector2.ZERO


# The middle of the path.
func _path_center(m) -> Vector2:
	var p := _mover_pos(m)
	if m.has_meta("le_on_path"):
		p -= _path_point(m, 0.0)
	return p


# [k, s]: the platform starts at middle + k * distance.x; the sideways handle
# sits at middle + s * distance.x, on the other side from it.
func _mover_ks(m) -> Array:
	if not m.has_meta("le_on_path"):
		return [0.0, 1.0]
	var off := float(m.get("phase_offset")) if m.get("phase_offset") != null else 0.0
	var k := cos(TAU * off)
	return [k, -1.0 if k >= 0.0 else 1.0]


# How far a handle with no travel sticks out: past the platform's own picture.
func _stub(m, axis: int) -> float:
	var r := _rect_of(m) if _view_of(m) != null else Rect2(Vector2.ZERO, Vector2(32, 16))
	return (r.size.x if axis == 0 else r.size.y) * 0.5 + 10.0


# Where the two handles sit: [sideways, up/down].
func _orbit_handles(m) -> Array:
	var d = m.get("distance")
	if not (d is Vector2):
		return []
	var p := _mover_pos(m)
	var c := _path_center(m)
	var ks := _mover_ks(m)
	var s: float = ks[1]
	var h := Vector2(c.x + s * d.x, c.y)
	if absf(h.x - p.x) < _stub(m, 0):
		h = Vector2(p.x + s * _stub(m, 0), p.y)
	var vv := Vector2(c.x, c.y + d.y)
	if absf(d.y) < _stub(m, 1):
		vv = Vector2(c.x, p.y + _stub(m, 1))
	# Start offset: only means something on a real loop. Its handle sits an
	# eighth of the way round, between the sideways and the up/down handles,
	# so it never lands on either of them.
	if absf(d.x) < 1.0 or absf(d.y) < 1.0:
		return [h, vv]
	var oh := c + _path_point(m, 0.125)
	if oh.distance_to(p) < _stub(m, 1):
		oh = c + _path_point(m, 0.625)
	return [h, vv, oh]


# [platform, 0 / 1 / 2] for the handle under the cursor, or [].
func _orbit_handle_at(pos: Vector2) -> Array:
	var tol := 9.0 / cam.zoom.x
	for m in sel:
		if not _movers.has(m) or not is_instance_valid(m):
			continue
		# a click on the platform itself always moves the platform
		if _rect_of(m).has_point(pos):
			continue
		var h := _orbit_handles(m)
		for i in h.size():
			if pos.distance_to(h[i]) <= tol:
				return [m, i]
	return []


func _drag_orbit_to(pos: Vector2) -> void:
	if drag_node == null or not is_instance_valid(drag_node):
		return
	var m = drag_node
	var p := _mover_pos(m)
	var q := _snap_pos(pos)
	var d: Vector2 = m.get("distance")
	if drag_axis == 2:
		# a full turn of the offset per four path-widths of mouse travel
		var span := 4.0 * maxf(absf(d.x), 24.0)
		var off := fposmod(float(drag_old[0]) + (pos.x - float(drag_old[1])) / span, 1.0)
		m.set("phase_offset", snappedf(off, 0.05) if not Input.is_key_pressed(KEY_CTRL) else off)
		return
	if drag_axis == 0:
		var ks := _mover_ks(m)
		var dx: float = (p.x - q.x) / (float(ks[0]) - float(ks[1]))
		d.x = 0.0 if absf(dx) < 4.0 else dx
	else:
		var dy: float = q.y - p.y
		d.y = 0.0 if absf(dy) < 4.0 else dy
	m.set("distance", d)


# ---- camera area and background ----

func _limits_rect() -> Variant:
	var cl = model.get_node_or_null("camera_limits")
	if cl is Control:
		return Rect2(cl.position, cl.size)
	return null


func _set_limits(r: Rect2) -> void:
	var cl = model.get_node_or_null("camera_limits")
	if cl is Control:
		_set_room_rect(cl, r)


func _change_limits(r: Rect2) -> void:
	var cl = model.get_node_or_null("camera_limits")
	if cl is Control:
		_change_room_rect(cl, r)


# ---- CUSTOM BUILD (0.3): camera rooms ----
#
# The level's camera area (camera_limits) is room 1; more rooms are Controls
# at the level's top with meta "le_room", placed from the Objects list
# ("Camera Room"). Every room is a camera area exactly like the first: at
# least one screen big (MIN_CAM), a barrier wall on its left and right, 256 px
# taller than it, and no wall along the top; falling out of its bottom kills
# the knight unless there is a room further down (le_runtime.gd, which also
# moves the camera from room to room in the game).
#
# Rooms never overlap: a room dragged or resized onto another goes back and
# flashes red. Two rooms side by side that touch or are one block apart share
# one wall. A wall knows which room sides it stands for (meta "le_wall":
# [[room name, "l" or "r"], ...]); camera area walls from before 0.3 have only
# their role ("l" / "r") and stand for room 1.
#
# In the editor a room is picked by the tab on its top-left corner ("ROOM 2"):
# click to see its settings, drag to move it. Its edges resize it.

var _room_flash := Rect2()
var _room_flash_t := 0.0


func _is_room(n) -> bool:
	if n == null or not is_instance_valid(n) or not (n is Control):
		return false
	if n == place_proto:
		return n.has_meta("le_room")
	if model == null or n.get_parent() != model:
		return false
	return str(n.name) == "camera_limits" or n.has_meta("le_room")


func _rooms() -> Array:
	var out := []
	if model == null:
		return out
	var cl = model.get_node_or_null("camera_limits")
	if cl is Control:
		out.append(cl)
	for c in model.get_children():
		if c is Control and c != cl and c.has_meta("le_room") and c.owner == model:
			out.append(c)
	return out


func _room_rect(room) -> Rect2:
	return Rect2(room.position, room.size)


func _new_room() -> Control:
	var c := Control.new()
	c.name = "camera_room"
	c.set_meta("le_room", true)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.size = MIN_CAM
	return c


# A room this box would overlap (touching is fine), or null.
func _room_overlap(r: Rect2, skip) -> Variant:
	for o in _rooms():
		if o != skip and r.intersects(_room_rect(o)):
			return o
	return null


func _flash_room(r: Rect2) -> void:
	_room_flash = r
	_room_flash_t = 1.5


func _set_room_rect(room, r: Rect2) -> void:
	if room == null or not is_instance_valid(room):
		return
	# a room's own block walls go up and down with its top (blocks you took
	# out stay out); shared ones stay put until the drag ends (_rewall_room)
	var dy: float = r.position.y - room.position.y
	room.position = r.position
	room.size = r.size
	var v = _view_of(room)
	if v is Control:
		v.position = r.position
		v.size = r.size
	if dy != 0.0:
		for side in ["l", "r"]:
			for grp in _wall_groups(room, side):
				if _is_block_wall(grp[0]) and _wall_pairs(grp[0]).size() == 1:
					for b in grp:
						b.position.y += dy
						var bv = _view_of(b)
						if bv is Node2D:
							bv.position = b.position
	_fit_background()
	_fit_walls(room)
	_mark_dirty()


# Move or resize a room as one undo step. Refused (and flashed red) when it
# would overlap another room.
func _change_room_rect(room, r: Rect2) -> bool:
	if room == null or not is_instance_valid(room):
		return false
	r.size = r.size.max(MIN_CAM)
	var old := _room_rect(room)
	if old == r:
		return true
	if _room_overlap(r, room) != null:
		_flash_room(r)
		_toast("Camera rooms can't overlap.", 3.0)
		return false
	_begin_group()
	_set_room_rect(room, r)
	_push_undo(_set_room_rect.bind(room, old), _set_room_rect.bind(room, r))
	_rewall_room(room, old)
	_end_group()
	return true


# After a drag of a room's edge or tab: kept, or put back when it overlaps.
func _finish_room_drag() -> void:
	var room = drag_node
	drag_node = null
	if room == null or not is_instance_valid(room):
		return
	var now := _room_rect(room)
	if now != drag_limits:
		if _room_overlap(now, room) != null:
			_set_room_rect(room, drag_limits)
			_flash_room(now)
			_toast("Camera rooms can't overlap, so it went back.", 3.0)
		else:
			_begin_group()
			_push_undo(_set_room_rect.bind(room, drag_limits), _set_room_rect.bind(room, now))
			_rewall_room(room, drag_limits)
			_end_group()
	_rebuild_inspector()


func _drag_room_to(pos: Vector2) -> void:
	if drag_node == null or not is_instance_valid(drag_node):
		return
	var np := _snap_to(drag_limits.position + (pos - drag_start), TILE)
	_set_room_rect(drag_node, Rect2(np, drag_limits.size))


# The tab on a room's top-left corner, just above it (screen-sized).
func _room_tab_rect(room) -> Rect2:
	var r := _room_rect(room)
	var w := 1.0 / cam.zoom.x
	return Rect2(r.position + Vector2(0, -24.0 * w), Vector2(86.0, 16.0) * w)


func _room_tab_at(pos: Vector2) -> Variant:
	if model == null:
		return null
	for room in _rooms():
		if _room_tab_rect(room).has_point(pos):
			return room
	return null


# Click on a free spot with Camera Room picked: a one-screen room there.
func _place_room(pos: Vector2) -> void:
	var size: Vector2 = place_proto.size if _is_room(place_proto) else MIN_CAM
	var r := Rect2(_snap_to(pos - size * 0.5, TILE), size)
	if _room_overlap(r, null) != null:
		_flash_room(r)
		_toast("Camera rooms can't overlap. Put it beside the others (touching is fine).", 3.0)
		return
	var room := _new_room()
	_begin_group()
	var info := _insert(room, model, r.position)
	room.size = r.size
	var v = _view_of(room)
	if v is Control:
		v.size = r.size
	_push_undo(_detach_all.bind([info]), _attach_all.bind([info]))
	for side in ["l", "r"]:
		_wall_up(room, side)
	_end_group()
	_structure_changed()
	_fit_background()
	_toast("Room %d. Drag its edge to move it, the squares to size it." % _rooms().size(), 3.0)


func _delete_room(room) -> void:
	if not _is_room(room) or str(room.name) == "camera_limits":
		return
	_begin_group()
	for side in ["l", "r"]:
		for grp in _wall_groups(room, side):
			var names := []
			for pr in _wall_pairs(grp[0]):
				if pr[0] != room:
					names.append([str(pr[0].name), pr[1]])
			if names.is_empty():
				_remove_walls(grp)
			else:
				# a shared wall stays for the room beside it, as tall as that room
				_change_group_pairs(grp, names)
				if _is_block_wall(grp[0]):
					_trim_rows(grp, _wall_span(_wall_pairs(grp[0])))
	var info := _detach(room)
	_push_undo(_attach_all.bind([info]), _detach_all.bind([info]))
	_end_group()
	sel.erase(room)
	_structure_changed()
	_fit_background()
	_rebuild_inspector()


# ---- the rooms' side walls ----

func _walls() -> Array:
	var out := []
	if model == null:
		return out
	for c in model.get_children():
		if c.owner == model and c.has_meta("le_barrier") and (c.has_meta("le_wall") or str(c.get_meta("le_barrier")) in ["l", "r"]):
			out.append(c)
	return out


# [[room, side], ...] a wall stands for.
func _wall_pairs(b) -> Array:
	var out := []
	if b.has_meta("le_wall"):
		for e in b.get_meta("le_wall"):
			if e is Array and e.size() >= 2:
				var rn = model.get_node_or_null(NodePath(str(e[0])))
				if _is_room(rn):
					out.append([rn, str(e[1])])
	else:
		var role := str(b.get_meta("le_barrier", ""))
		var cl = model.get_node_or_null("camera_limits")
		if (role == "l" or role == "r") and cl is Control:
			out.append([cl, role])
	return out


func _pairs_names(b) -> Array:
	var out := []
	for pr in _wall_pairs(b):
		out.append([str(pr[0].name), pr[1]])
	return out


func _walls_of(room, side: String) -> Array:
	var out := []
	for w in _walls():
		for pr in _wall_pairs(w):
			if pr[0] == room and pr[1] == side:
				out.append(w)
				break
	return out


# CUSTOM BUILD (0.3): walls are columns of single blocks (meta
# le_wall_block), so one block can be taken out to let the knight through
# from one room to the next. A block keeps its height; its column follows
# the side of the first room it stands for. Long walls (camera areas from
# before) still work, and "Make side walls single blocks" in the room's
# settings turns them into blocks.
func _is_block_wall(b) -> bool:
	return b != null and is_instance_valid(b) and b.has_meta("le_wall_block")


# The left edge of a wall's column.
func _wall_x(pairs: Array) -> float:
	return _barrier_rect(pairs[0][1], _room_rect(pairs[0][0])).position.x


# The rows of blocks (y / TILE) a wall with these room sides covers: from 256
# px above the highest room's top to the lowest room's bottom. over_room /
# over_rect: as if that room had that box (where it was before a move).
func _wall_span(pairs: Array, over_room = null, over_rect := Rect2()) -> Vector2i:
	var out := Vector2i(0, -1)
	var first := true
	for pr in pairs:
		var rr: Rect2 = over_rect if pr[0] == over_room else _room_rect(pr[0])
		var a := floori((rr.position.y - 256.0) / TILE)
		var b := ceili(rr.end.y / TILE) - 1
		out = Vector2i(a, b) if first else Vector2i(mini(out.x, a), maxi(out.y, b))
		first = false
	return out


# The walls of a room's side, one list per wall (all the blocks of a block
# wall together).
func _wall_groups(room, side: String) -> Array:
	var by := {}
	var order := []
	for w in _walls_of(room, side):
		var k := str(w.get_meta("le_wall", "")) if _is_block_wall(w) else "long:%d" % w.get_instance_id()
		if not by.has(k):
			by[k] = []
			order.append(k)
		by[k].append(w)
	var out := []
	for k in order:
		out.append(by[k])
	return out


func _change_group_pairs(grp: Array, names: Array) -> void:
	for b in grp:
		if is_instance_valid(b):
			_change_wall_pairs(b, names)


func _remove_walls(grp: Array) -> void:
	var infos := []
	for b in grp:
		if is_instance_valid(b) and b.get_parent() != null:
			infos.append(_detach(b))
	if not infos.is_empty():
		_push_undo(_attach_all.bind(infos), _detach_all.bind(infos))
		_structure_changed()


# Take away a block wall's blocks outside these rows.
func _trim_rows(grp: Array, span: Vector2i) -> void:
	var gone := []
	for b in grp:
		if is_instance_valid(b) and b.get_parent() != null:
			var row := floori(b.position.y / TILE)
			if row < span.x or row > span.y:
				gone.append(b)
	_remove_walls(gone)


# New blocks for the rows of span that aren't in skip (one undo step).
func _add_rows(names: Array, x: float, span: Vector2i, skip: Vector2i) -> void:
	var infos := []
	for row in range(span.x, span.y + 1):
		if row >= skip.x and row <= skip.y:
			continue
		var b := _new_barrier(Vector2(TILE, TILE), "wall")
		b.set_meta("le_wall", names.duplicate(true))
		b.set_meta("le_wall_block", true)
		infos.append(_insert(b, model, Vector2(x + TILE * 0.5, row * TILE + TILE * 0.5)))
	if not infos.is_empty():
		_push_undo(_detach_all.bind(infos), _attach_all.bind(infos))
		_structure_changed()


# A room's long walls (from before) as single blocks, with the same reach.
func _split_room_walls(room) -> void:
	_begin_group()
	for side in ["l", "r"]:
		for grp in _wall_groups(room, side):
			if _is_block_wall(grp[0]):
				continue
			var pairs := _wall_pairs(grp[0])
			var names := _pairs_names(grp[0])
			_remove_walls(grp)
			_add_rows(names, _wall_x(pairs), _wall_span(pairs), Vector2i(1, 0))
	_end_group()
	_rebuild_inspector()


func _has_long_walls(room) -> bool:
	for side in ["l", "r"]:
		for w in _walls_of(room, side):
			if not _is_block_wall(w):
				return true
	return false


# A wall's box: the side of the first room it stands for, as tall as all of
# them together (a block: its own block in that column).
func _wall_rect_of(b) -> Variant:
	var pairs := _wall_pairs(b)
	if pairs.is_empty():
		return null
	if _is_block_wall(b):
		return Rect2(_wall_x(pairs), floori(b.position.y / TILE) * TILE, TILE, TILE)
	var r := _barrier_rect(pairs[0][1], _room_rect(pairs[0][0]))
	for i in range(1, pairs.size()):
		var o := _barrier_rect(pairs[i][1], _room_rect(pairs[i][0]))
		var top := minf(r.position.y, o.position.y)
		var bot := maxf(r.end.y, o.end.y)
		r = Rect2(r.position.x, top, r.size.x, bot - top)
	return r


func _fit_walls(room) -> void:
	for w in _walls():
		for pr in _wall_pairs(w):
			if pr[0] == room:
				var r = _wall_rect_of(w)
				if r != null:
					_shape_barrier(w, r)
				break


func _set_wall_pairs(b, names: Array) -> void:
	if not is_instance_valid(b):
		return
	b.set_meta("le_wall", names)
	var r = _wall_rect_of(b)
	if r != null:
		_shape_barrier(b, r)
	_mark_dirty()


func _restore_wall_pairs(b, names: Array, had: bool) -> void:
	if not is_instance_valid(b):
		return
	if had:
		b.set_meta("le_wall", names)
	elif b.has_meta("le_wall"):
		b.remove_meta("le_wall")
	var r = _wall_rect_of(b)
	if r != null:
		_shape_barrier(b, r)
	_mark_dirty()


func _change_wall_pairs(b, names: Array) -> void:
	var had: bool = b.has_meta("le_wall")
	var old := _pairs_names(b)
	_set_wall_pairs(b, names)
	_push_undo(_restore_wall_pairs.bind(b, old, had), _set_wall_pairs.bind(b, names))


func _make_wall(room, side: String) -> void:
	var pairs := [[room, side]]
	_add_rows([[str(room.name), side]], _wall_x(pairs), _wall_span(pairs), Vector2i(1, 0))


# The room beside `room` on `side` (touching, or at most one block apart, and
# level with it somewhere) as [room, its side facing this one], or [].
func _neighbour(room, side: String) -> Array:
	var r := _room_rect(room)
	for o in _rooms():
		if o == room:
			continue
		var orr := _room_rect(o)
		if orr.end.y <= r.position.y or orr.position.y >= r.end.y:
			continue
		if side == "l":
			var gl := r.position.x - orr.end.x
			if gl >= 0.0 and gl <= TILE:
				return [o, "r"]
		else:
			var gr := orr.position.x - r.end.x
			if gr >= 0.0 and gr <= TILE:
				return [o, "l"]
	return []


# A side without a wall gets one: the wall of the room beside it, when there
# is one (shared), or its own.
func _wall_up(room, side: String) -> void:
	if not _walls_of(room, side).is_empty():
		return
	var nb := _neighbour(room, side)
	if not nb.is_empty():
		var theirs := _wall_groups(nb[0], nb[1])
		if not theirs.is_empty():
			var grp: Array = theirs[0]
			var names := _pairs_names(grp[0])
			names.append([str(room.name), side])
			if _is_block_wall(grp[0]):
				# their wall, made as tall as both rooms together
				var before := _wall_span(_wall_pairs(grp[0]))
				_change_group_pairs(grp, names)
				var np := _wall_pairs(grp[0])
				_add_rows(names, _wall_x(np), _wall_span(np), before)
			else:
				_change_wall_pairs(grp[0], names)
			return
	_make_wall(room, side)


func _add_room_walls(room) -> void:
	_begin_group()
	for side in ["l", "r"]:
		_wall_up(room, side)
	_end_group()
	_structure_changed()
	_rebuild_inspector()


# After a room moved or changed size (old_rect: its box before):
# - a wall it shared with a room that is no longer beside it is split in two;
# - its own wall next to another room's wall becomes one shared wall;
# - a block wall gets blocks for rows it newly covers and loses the ones it no
#   longer does. Blocks you took out (and walls you deleted) stay out.
func _rewall_room(room, old_rect: Rect2) -> void:
	var dy: float = room.position.y - old_rect.position.y
	for side in ["l", "r"]:
		var nb := _neighbour(room, side)
		for grp in _wall_groups(room, side):
			var pairs := _wall_pairs(grp[0])
			var still := true
			for pr in pairs:
				if pr[0] != room and (nb.is_empty() or pr[0] != nb[0]):
					still = false
			if pairs.size() >= 2 and not still:
				var names := []
				for pr in pairs:
					if not (pr[0] == room and pr[1] == side):
						names.append([str(pr[0].name), pr[1]])
				_change_group_pairs(grp, names)
				if _is_block_wall(grp[0]):
					_trim_rows(grp, _wall_span(_wall_pairs(grp[0])))
				_make_wall(room, side)
				continue
			if not _is_block_wall(grp[0]):
				continue
			# rows covered before (a room's own wall moved with its top) and now
			var before := _wall_span(pairs, room, old_rect)
			if pairs.size() == 1:
				var shift := roundi(dy / TILE)
				before += Vector2i(shift, shift)
			var now := _wall_span(pairs)
			var keep_names := _pairs_names(grp[0])
			_trim_rows(grp, now)
			_add_rows(keep_names, _wall_x(pairs), now, before)
		if nb.is_empty():
			continue
		var own := _wall_groups(room, side)
		var theirs := _wall_groups(nb[0], nb[1])
		if own.size() != 1 or theirs.is_empty():
			continue
		var mine: Array = own[0]
		var their: Array = theirs[0]
		if their[0] in mine or _wall_pairs(mine[0]).size() != 1:
			continue
		_remove_walls(mine)
		var tn := _pairs_names(their[0])
		tn.append([str(room.name), side])
		if _is_block_wall(their[0]):
			var t_before := _wall_span(_wall_pairs(their[0]))
			_change_group_pairs(their, tn)
			var tp := _wall_pairs(their[0])
			_add_rows(tn, _wall_x(tp), _wall_span(tp), t_before)
		else:
			_change_wall_pairs(their[0], tn)
	_fit_walls(room)


# [room, "l" / "r" / "t" / "b"] for a room's edge under pos, or [].
func _room_edge_at(pos: Vector2) -> Array:
	if model == null:
		return []
	var tol := 7.0 / cam.zoom.x
	for room in _rooms():
		var r := _room_rect(room)
		if pos.y > r.position.y - tol and pos.y < r.end.y + tol:
			if absf(pos.x - r.position.x) < tol:
				return [room, "l"]
			if absf(pos.x - r.end.x) < tol:
				return [room, "r"]
		if pos.x > r.position.x - tol and pos.x < r.end.x + tol:
			if absf(pos.y - r.position.y) < tol:
				return [room, "t"]
			if absf(pos.y - r.end.y) < tol:
				return [room, "b"]
	return []


# All the rooms together (the background covers them).
func _rooms_rect() -> Variant:
	var out = null
	for room in _rooms():
		out = _room_rect(room) if out == null else out.merge(_room_rect(room))
	return out


# The backdrop always covers the camera rooms plus a margin, whatever picture it is.
func _fit_background() -> void:
	var r = _rooms_rect()
	var bg = model.get_node_or_null("background")
	if r == null or not (bg is TextureRect):
		return
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	bg.position = r.position - Vector2(64, 64)
	bg.size = r.size + Vector2(128, 128)
	_refresh_view(bg)


# [room, "l" / "r" / "t" / "b"] for the square handle in the middle of a
# room's side under pos, or []: dragging one resizes that side.
func _room_handle_at(pos: Vector2) -> Array:
	if model == null:
		return []
	var half := 8.0 / cam.zoom.x
	for room in _rooms():
		var r := _room_rect(room)
		var mid := r.get_center()
		var spots := {"l": Vector2(r.position.x, mid.y), "r": Vector2(r.end.x, mid.y),
			"t": Vector2(mid.x, r.position.y), "b": Vector2(mid.x, r.end.y)}
		for side in spots:
			var hp: Vector2 = spots[side]
			if absf(pos.x - hp.x) <= half and absf(pos.y - hp.y) <= half:
				return [room, side]
	return []


func _limits_edge_at(pos: Vector2) -> String:
	var e := _room_edge_at(pos)
	return "" if e.is_empty() else str(e[1])


# CUSTOM BUILD (0.3): any room's edge (drag_node is the room)
func _drag_limits_to(pos: Vector2) -> void:
	var p := _snap_to(pos, TILE)
	var lo := drag_limits.position
	var hi := drag_limits.end
	match drag_edge:
		"l":
			lo.x = minf(p.x, hi.x - MIN_CAM.x)
		"r":
			hi.x = maxf(p.x, lo.x + MIN_CAM.x)
		"t":
			lo.y = minf(p.y, hi.y - MIN_CAM.y)
		"b":
			hi.y = maxf(p.y, lo.y + MIN_CAM.y)
	if drag_node != null and is_instance_valid(drag_node):
		_set_room_rect(drag_node, Rect2(lo, hi - lo))


func _fit_bounds() -> void:
	var r := Rect2()
	var has := false
	var seen := {}
	for t in tile_targets:
		var node = t["node"]
		if seen.has(node):
			continue
		seen[node] = true
		var tv = _view_of(node)
		if tv == null or tv.tile_set == null:
			continue
		var ur: Rect2i = tv.get_used_rect()
		if ur.size.x <= 0 or ur.size.y <= 0:
			continue
		var ts := Vector2(tv.tile_set.tile_size)
		var gr: Rect2 = tv.get_global_transform() * Rect2(Vector2(ur.position) * ts, Vector2(ur.size) * ts)
		if has:
			r = r.merge(gr)
		else:
			r = gr
			has = true
	if not has:
		_toast("No terrain placed yet.")
		return
	# The knight and the finish belong in the picture too.
	for extra in [_find_player(), model.get_node_or_null("challenge_finish")]:
		if extra != null and _view_of(extra) != null:
			r = r.merge(_rect_of(extra))
	var lo := (r.position / TILE).floor() * TILE
	var hi := (r.end / TILE).ceil() * TILE
	r = Rect2(lo, hi - lo)
	# Never smaller than one screen (see MIN_CAM). A level that is only a floor
	# grows upwards, where the knight is; a narrow one grows evenly sideways.
	if r.size.y < MIN_CAM.y:
		var grow_y := ceilf((MIN_CAM.y - r.size.y) / TILE) * TILE
		r.position.y -= grow_y
		r.size.y += grow_y
	if r.size.x < MIN_CAM.x:
		var grow_x := ceilf((MIN_CAM.x - r.size.x) / TILE * 0.5) * TILE
		r.position.x -= grow_x
		r.size.x += grow_x * 2.0
	_change_limits(r)


func _under_parallax(n: Node) -> bool:
	var a := n.get_parent()
	while a != null:
		if a is ParallaxBackground or a is ParallaxLayer:
			return true
		a = a.get_parent()
	return false


func _set_background(tex) -> void:
	var bg = model.get_node_or_null("background")
	if not (bg is TextureRect):
		_toast("This level has no background picture to change.")
		return
	# CUSTOM BUILD: the saved picture data belongs to the old picture (a new
	# one gets its own when saved)
	if bg.has_meta("le_bg_img"):
		bg.remove_meta("le_bg_img")
	_change_many([bg], "texture", [tex], true)
	_fit_background()


func _pick_background_file() -> void:
	if file_dialog == null:
		file_dialog = FileDialog.new()
		file_dialog.access = FileDialog.ACCESS_FILESYSTEM
		file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
		file_dialog.use_native_dialog = true
		file_dialog.filters = PackedStringArray(["*.png, *.jpg, *.jpeg, *.webp ; Pictures"])
		file_dialog.file_selected.connect(_on_background_file)
		ui_root.add_child(file_dialog)
	file_dialog.popup_centered(Vector2i(1000, 700))


# The picture is stored inside the level file, so the level still works if the
# original file moves. Big pictures make the level file big.
func _on_background_file(path: String) -> void:
	var img := Image.load_from_file(path)
	if img == null or img.is_empty():
		_toast("Could not read that picture.")
		return
	# CUSTOM BUILD: no bigger than 1920 px across: the game shows 1920 x 1080
	# at most, and a bigger picture only makes the level file bigger
	var longest := maxi(img.get_width(), img.get_height())
	if longest > 1920:
		var k := 1920.0 / float(longest)
		img.resize(maxi(1, roundi(img.get_width() * k)), maxi(1, roundi(img.get_height() * k)), Image.INTERPOLATE_LANCZOS)
	_set_background(ImageTexture.create_from_image(img))



# =====================================================================
# tiles
# =====================================================================

func _scan_tile_targets() -> void:
	var prev = _cur_target()
	tile_targets.clear()
	if model == null:
		return
	var nodes := []
	_collect_owned(model, nodes)
	for n in nodes:
		var nv = _view_of(n)
		# (CUSTOM BUILD 0.3.1: not the hidden wall marks, which aren't painted on)
		if n == model or nv == null or _under_parallax(nv) or str(n.name).contains("nav") or n.has_meta("le_hidden_marks"):
			continue
		var p := str(model.get_path_to(n))
		if n is TileMap:
			for l in n.get_layers_count():
				var ln := str(n.get_layer_name(l))
				var kind := 2
				if ln.contains("background") and not ln.contains("far"):
					kind = 1
				elif ln == "ground" or (ln == "" and l == 0 and p == "TileMap"):
					kind = 0
				if ln == "":
					ln = "layer %d" % l
				var shown := ln.capitalize()
				if p != "TileMap":
					shown = "%s: %s" % [p.get_file().capitalize(), shown]
				tile_targets.append({"node": n, "layer": l, "label": shown, "kind": kind})
		elif n is TileMapLayer:
			var nm := str(n.name)
			var kind2 := 2
			if nm.contains("background") and not nm.contains("far"):
				kind2 = 1
			elif nm == "tile_map_layer":
				kind2 = 0
			tile_targets.append({"node": n, "layer": -1, "label": nm.capitalize(), "kind": kind2})
	target_idx = 0
	if prev != null:
		for i in tile_targets.size():
			if tile_targets[i]["node"] == prev["node"] and tile_targets[i]["layer"] == prev["layer"]:
				target_idx = i


func _cur_target() -> Variant:
	if target_idx >= 0 and target_idx < tile_targets.size():
		return tile_targets[target_idx]
	return null


# The layer blocks (kind 0) or background blocks (kind 1) belong on.
func _target_of_kind(kind: int) -> Variant:
	for t in tile_targets:
		if t["kind"] == kind:
			return t
	for t in tile_targets:
		if t["kind"] == 0:
			return t
	return _cur_target()


func _kind_of(node, layer: int) -> int:
	for t in tile_targets:
		if t["node"] == node and t["layer"] == layer:
			return t["kind"]
	return 2


# Where painting goes right now: terrain picks the layer for you.
func _paint_target() -> Variant:
	if mode == Mode.TERRAIN and not terrain_list.is_empty():
		# CUSTOM BUILD (0.3): a block style of your own has a layer of its own
		var tr = terrain_list[terrain_idx]
		if tr.size() > 7 and str(tr[7]) != "":
			return _art_target(str(tr[7]))
		return _target_of_kind(1 if terrain_list[terrain_idx][3] else 0)
	return _cur_target()


func _paint_view() -> Variant:
	var t = _paint_target()
	if t == null:
		return null
	return _view_of(t["node"])


func _cur_tileset() -> Variant:
	var t = _cur_target()
	if t == null:
		return null
	var tv = _view_of(t["node"])
	if tv == null:
		return null
	return tv.tile_set


func _cur_source() -> Variant:
	var ts = _cur_tileset()
	if ts == null or brush_source < 0 or not ts.has_source(brush_source):
		return null
	var src = ts.get_source(brush_source)
	if src is TileSetAtlasSource and src.texture != null:
		return src
	return null


func _cell_in(tv, pos: Vector2) -> Vector2i:
	return tv.local_to_map(tv.to_local(pos))


func _cell_rect(tv, cell: Vector2i) -> Rect2:
	var ts := Vector2(tv.tile_set.tile_size)
	var c: Vector2 = tv.to_global(tv.map_to_local(cell))
	return Rect2(c - ts * 0.5, ts)


func _tm_get(tm, layer: int, cell: Vector2i) -> Array:
	if tm is TileMap:
		return [tm.get_cell_source_id(layer, cell), tm.get_cell_atlas_coords(layer, cell), tm.get_cell_alternative_tile(layer, cell)]
	return [tm.get_cell_source_id(cell), tm.get_cell_atlas_coords(cell), tm.get_cell_alternative_tile(cell)]


# CUSTOM BUILD: whether a cell has a tile (without building _tm_get's array)
func _tm_has(tm, layer: int, cell: Vector2i) -> bool:
	if tm is TileMap:
		return tm.get_cell_source_id(layer, cell) >= 0
	return tm.get_cell_source_id(cell) >= 0


func _tm_set(tm, layer: int, cell: Vector2i, src: int, atlas: Vector2i, alt: int) -> void:
	if tm is TileMap:
		if src < 0:
			tm.erase_cell(layer, cell)
		else:
			tm.set_cell(layer, cell, src, atlas, alt)
	else:
		if src < 0:
			tm.erase_cell(cell)
		else:
			tm.set_cell(cell, src, atlas, alt)


func _tm_data(tm, layer: int, cell: Vector2i) -> Variant:
	var d = tm.get_cell_tile_data(layer, cell) if tm is TileMap else tm.get_cell_tile_data(cell)
	if d == null:
		# CUSTOM BUILD: a flipped or turned block is the same block underneath:
		# look it up without its flip flags (see _terrain_fit)
		var t := _tm_get(tm, layer, cell)
		if int(t[0]) >= 0 and (int(t[2]) & XFORM) != 0 and tm.tile_set != null and tm.tile_set.has_source(int(t[0])):
			var src = tm.tile_set.get_source(int(t[0]))
			if src is TileSetAtlasSource and src.has_tile(t[1]) and src.has_alternative_tile(t[1], int(t[2]) & 4095):
				d = src.get_tile_data(t[1], int(t[2]) & 4095)
	return d


func _tm_terrain(tm, layer: int, cells: Array[Vector2i], tset: int, terrain: int) -> void:
	# CUSTOM BUILD: next to flipped or turned blocks the editor matches the
	# edges itself (Godot reads those blocks' edges as if they weren't flipped)
	if _flips_near(tm, layer, cells, tset):
		_terrain_fit(tm, layer, cells, tset, terrain)
	else:
		if tm is TileMap:
			tm.set_cells_terrain_connect(layer, cells, tset, terrain)
		else:
			tm.set_cells_terrain_connect(cells, tset, terrain)
		# CUSTOM BUILD: cells erased this way are empty from here on (every
		# caller empties them next anyway), so _fit_grassy_around sees them gone
		if terrain < 0:
			for c in cells:
				_tm_set(tm, layer, c, -1, Vector2i(-1, -1), -1)
	# CUSTOM BUILD: grassy ground beside a block of another kind loses its
	# grass edge on that side (Godot's painting only looks at one kind)
	_fit_grassy_around(tm, layer, cells)


func _tm_used(tm, layer: int) -> Array:
	if tm is TileMap:
		return tm.get_used_cells(layer)
	return tm.get_used_cells()


# Copy the painted view tilemap back onto the model, cell by cell.
func _sync_tile_node(m) -> void:
	# CUSTOM BUILD: only the layers painted on are copied (_mark_tiles)
	var layers = _tile_dirty.get(m)
	_tile_dirty.erase(m)
	var v = _view_of(m)
	if v == null or not is_instance_valid(m):
		return
	if m is TileMap:
		for l in m.get_layers_count():
			if layers is Dictionary and not layers.has(l):
				continue
			_copy_layer(v, m, l)
	elif m is TileMapLayer:
		_copy_layer(v, m, -1)


# CUSTOM BUILD: the view's tile node has unsynced paint on this layer (-1 for a
# TileMapLayer). Every change to the view's tiles goes through a stroke or an
# undo step, and each of those works on one layer at a time.
func _mark_tiles(node, layer: int) -> void:
	var d = _tile_dirty.get(node)
	if not (d is Dictionary):
		d = {}
		_tile_dirty[node] = d
	d[layer] = true


# CUSTOM BUILD: one layer of the view copied onto the model (layer -1: a
# TileMapLayer). A big layer goes across in one go as a tile pattern instead
# of cell by cell (a tower has tens of thousands of blocks per layer, copied on
# every measuring of the size bar, every save and every quick Play); the
# result is checked, and if it doesn't match it is done cell by cell as before.
var _pattern_copy_ok := true


func _copy_layer(v, m, l: int) -> void:
	var cells = v.get_used_cells(l) if l >= 0 else v.get_used_cells()
	if l >= 0:
		m.clear_layer(l)
	else:
		m.clear()
	if cells.is_empty():
		return
	if _pattern_copy_ok and cells.size() > 64 and v.tile_set != null and v.tile_set.tile_shape == TileSet.TILE_SHAPE_SQUARE:
		var lo: Vector2i = cells[0]
		for c in cells:
			lo = lo.min(c)
		var pat = v.get_pattern(l, cells) if l >= 0 else v.get_pattern(cells)
		if pat is TileMapPattern:
			if l >= 0:
				m.set_pattern(l, lo, pat)
			else:
				m.set_pattern(lo, pat)
			if _layer_matches(v, m, l, cells):
				return
			# not the same: never use the shortcut again this session
			push_warning("Level editor: tile pattern copy did not match; copying cell by cell.")
			_pattern_copy_ok = false
			if l >= 0:
				m.clear_layer(l)
			else:
				m.clear()
	for c in cells:
		if l >= 0:
			m.set_cell(l, c, v.get_cell_source_id(l, c), v.get_cell_atlas_coords(l, c), v.get_cell_alternative_tile(l, c))
		else:
			m.set_cell(c, v.get_cell_source_id(c), v.get_cell_atlas_coords(c), v.get_cell_alternative_tile(c))


# The same number of tiles, and the same tile in 64 cells spread over the list.
func _layer_matches(v, m, l: int, cells: Array) -> bool:
	var got = m.get_used_cells(l) if l >= 0 else m.get_used_cells()
	if got.size() != cells.size():
		return false
	var step := maxi(1, int(cells.size() / 64.0))
	var i := 0
	while i < cells.size():
		var c: Vector2i = cells[i]
		if _tm_get(v, l, c) != _tm_get(m, l, c):
			return false
		i += step
	var last: Vector2i = cells[cells.size() - 1]
	return _tm_get(v, l, last) == _tm_get(m, l, last)


# ---- strokes: any run of tile changes that undoes as one step ----

func _begin_stroke() -> void:
	_stroke = {}


func _touch(node, layer: int, cell: Vector2i) -> void:
	var k := [node, layer, cell]
	if not _stroke.has(k):
		var tv = _view_of(node)
		if tv != null:
			_stroke[k] = _tm_get(tv, layer, cell)


func _touch_around(node, layer: int, cell: Vector2i) -> void:
	for dx in range(-1, 2):
		for dy in range(-1, 2):
			_touch(node, layer, cell + Vector2i(dx, dy))


func _end_stroke() -> void:
	if _stroke.is_empty():
		return
	# CUSTOM BUILD: blocks and slopes in and around what the stroke changed
	# are joined up again (see _reskin_slopes), as part of the same undo step
	var areas := {}    # [node, layer] -> Rect2i of touched cells
	for k in _stroke.keys():
		var key := [k[0], k[1]]
		var cell: Vector2i = k[2]
		if areas.has(key):
			areas[key] = areas[key].expand(cell)
		else:
			areas[key] = Rect2i(cell, Vector2i.ZERO)
	for key in areas.keys():
		var a: Rect2i = areas[key].grow(4)
		if a.size.x * a.size.y <= 40000:
			var look := []
			for x in range(a.position.x, a.end.x + 1):
				for y in range(a.position.y, a.end.y + 1):
					look.append(Vector2i(x, y))
			_reskin_cells(key[0], key[1], look)
	# CUSTOM BUILD: grass tips on the grass tops the stroke made or uncovered,
	# and off the ones it covered or took away (see GRASS_TIPS)
	var touched := {}    # [node, layer] -> cells the stroke touched
	for k in _stroke.keys():
		var key := [k[0], k[1]]
		if not touched.has(key):
			touched[key] = []
		touched[key].append(k[2])
	for key in touched.keys():
		_update_tips(key[0], key[1], touched[key])
	# CUSTOM BUILD (0.3.1): hidden wall marks go with their blocks
	_drop_lone_marks()
	var entries := []
	for k in _stroke.keys():
		var tv = _view_of(k[0])
		if tv == null:
			continue
		var nv := _tm_get(tv, k[1], k[2])
		if nv != _stroke[k]:
			entries.append([k[0], k[1], k[2], _stroke[k], nv])
			_mark_tiles(k[0], k[1])
	_stroke = {}
	if entries.is_empty():
		return
	_mark_dirty()
	_push_undo(_apply_cells.bind(entries, 3), _apply_cells.bind(entries, 4))


# CUSTOM BUILD: grass tips. The game puts a strip of grass tips (a single
# tile, no hitbox, drawn in front of the blocks) in the empty cell on top of
# most grass tops: dirt 4,001 of 6,386 open tops in its levels, snow 1,762 of
# 2,535. The editor does the same while you edit: when a stroke ends (painting,
# erasing, rectangles, deleting, moving, turning), every grassy block it
# touched (or the one under a cell it touched) whose top is grass and has an
# empty cell above gets the tips of its style there, and tips whose block
# under them is gone, or no longer has a grass top, are taken away. All part
# of the stroke's undo step. Levels are not filled in when opened, so the
# game's own bare tops stay bare. Only unflipped blocks and tips: the game's
# only flipped grass is Titan Tower : Upside Down, whose tips are left alone.
# terrain name -> [tile source, the tips tile] (each just left of the style's
# slope on the sheet). Knight Dirt has no tips on its sheet.
const GRASS_TIPS = Names.GRASS_TIPS    # CUSTOM BUILD (0.3.2): in le_names.gd (the game's hidden walls use it too)


# The tips for the block at `c` ([source, atlas]), or null: an unflipped
# block of a style with tips, whose top is grass.
func _tip_for(tv, layer: int, c: Vector2i) -> Variant:
	return _tip_of(tv.tile_set, _tm_get(tv, layer, c))


# The same for a tile given as [source, atlas, alternative] (from _tm_get,
# or what a cell held before the stroke).
func _tip_of(ts: TileSet, t: Array) -> Variant:
	if ts == null or int(t[0]) < 0 or (int(t[2]) & XFORM) != 0 or not ts.has_source(int(t[0])):
		return null
	var bsrc = ts.get_source(int(t[0]))
	if not (bsrc is TileSetAtlasSource) or not bsrc.has_tile(t[1]) or not bsrc.has_alternative_tile(t[1], int(t[2])):
		return null
	var d = bsrc.get_tile_data(t[1], int(t[2]))
	if d == null or d.terrain_set < 0 or d.terrain < 0:
		return null
	var tip = GRASS_TIPS.get(str(ts.get_terrain_name(d.terrain_set, d.terrain)))
	if tip == null or d.get_terrain_peering_bit(TileSet.CELL_NEIGHBOR_TOP_SIDE) == d.terrain:
		return null
	if not ts.has_source(int(tip[0])):
		return null
	var src = ts.get_source(int(tip[0]))
	if not (src is TileSetAtlasSource) or not src.has_tile(tip[1]):
		return null
	return tip


# Whether `t` (from _tm_get) is unflipped grass tips of any style.
func _is_tip(t: Array) -> bool:
	if int(t[0]) < 0 or (int(t[2]) & XFORM) != 0:
		return false
	for k in GRASS_TIPS:
		var tip: Array = GRASS_TIPS[k]
		if int(t[0]) == int(tip[0]) and Vector2i(t[1]) == Vector2i(tip[1]):
			return true
	return false


func _update_tips(node, layer: int, cells: Array) -> void:
	var tv = _view_of(node)
	if tv == null or tv.tile_set == null:
		return
	var look := {}
	for c in cells:
		look[c] = true
		look[c + Vector2i(0, 1)] = true
		look[c + Vector2i(0, -1)] = true
	# tips whose block under them lost its grass top (or is gone) go, and
	# tips over another style become that style's
	for x in look.keys():
		var t := _tm_get(tv, layer, x)
		if not _is_tip(t):
			continue
		var want = _tip_for(tv, layer, x + Vector2i(0, 1))
		if want == null:
			_touch(node, layer, x)
			_tm_set(tv, layer, x, -1, Vector2i(-1, -1), -1)
		elif int(want[0]) != int(t[0]) or Vector2i(want[1]) != Vector2i(t[1]):
			_touch(node, layer, x)
			_tm_set(tv, layer, x, int(want[0]), want[1], 0)
	# new grass tops with an empty cell above get tips. New: the block is
	# new or its top only now became grass, or the cell above it was only
	# now cleared. A grass top the stroke merely touched (a neighbour redone)
	# keeps what it had, so the game's own bare tops stay bare.
	for x in look.keys():
		var tip = _tip_for(tv, layer, x)
		if tip == null:
			continue
		var up: Vector2i = x + Vector2i(0, -1)
		if int(_tm_get(tv, layer, up)[0]) >= 0:
			continue
		var kx := [node, layer, x]
		var k := [node, layer, up]
		var grew: bool = _stroke.has(kx) and _tip_of(tv.tile_set, _stroke[kx]) == null
		var uncovered: bool = _stroke.has(k) and int(_stroke[k][0]) >= 0 and not _is_tip(_stroke[k])
		if not (grew or uncovered):
			continue
		_touch(node, layer, up)
		_tm_set(tv, layer, up, int(tip[0]), tip[1], 0)


func _apply_cells(entries: Array, which: int) -> void:
	for e in entries:
		var tv = _view_of(e[0])
		if tv == null:
			continue
		var val = e[which]
		_tm_set(tv, e[1], e[2], val[0], val[1], val[2])
		_mark_tiles(e[0], e[1])
	_mark_dirty()


# Remove one block. If it belongs to a terrain, the blocks around it get their
# edges redone, the same as when it was painted.
func _erase_tile(node, layer: int, cell: Vector2i) -> void:
	var tv = _view_of(node)
	if tv == null:
		return
	var td = _tm_data(tv, layer, cell)
	if td != null and td.terrain_set >= 0 and td.terrain >= 0:
		var tset: int = td.terrain_set
		_touch_around(node, layer, cell)
		var cells: Array[Vector2i] = [cell]
		_tm_terrain(tv, layer, cells, tset, -1)
	else:
		for dx in range(-2, 3):
			for dy in range(-2, 3):
				_touch(node, layer, cell + Vector2i(dx, dy))
	var had_tile: bool = _tm_get(tv, layer, cell)[0] >= 0
	if had_tile:
		_tm_set(tv, layer, cell, -1, Vector2i(-1, -1), -1)
		# a slope (or any single tile) taken away: the blocks beside it get
		# their edges back
		if td == null or td.terrain_set < 0 or td.terrain < 0:
			_reconnect_around(tv, layer, cell)
	# CUSTOM BUILD: the grass tips on top of an erased block go with it straight
	# away, not only when the stroke ends (see _update_tips)
	var up := cell + Vector2i(0, -1)
	if _is_tip(_tm_get(tv, layer, up)) and _tip_for(tv, layer, cell) == null:
		_touch(node, layer, up)
		_tm_set(tv, layer, up, -1, Vector2i(-1, -1), -1)


# CUSTOM BUILD: blocks next to slopes. A slope tile (and the tile under one)
# belongs to no terrain, so when blocks are painted or redone they treat it
# as empty and grow grass edges against it, which the game's own levels don't
# have. This turns every slope part within `radius` of `center` into a plain
# block of its style for a moment, joins the blocks around them to those, and
# puts the slope parts back. It also swaps an old notched "/" tile for the
# mirrored "\" one (see _slope_tile).
func _reskin_slopes(node, layer: int, center: Vector2i, radius: int) -> void:
	var cells: Array = []
	for dx in range(-radius, radius + 1):
		for dy in range(-radius, radius + 1):
			cells.append(center + Vector2i(dx, dy))
	_reskin_cells(node, layer, cells)


# The same for a list of cells (only the slope parts among them count).
func _reskin_cells(node, layer: int, look: Array) -> void:
	var tv = _view_of(node)
	if tv == null or terrain_list.is_empty() or tv.tile_set == null:
		return
	# the slope parts among the cells
	var part_at := {}    # cell -> [[source, atlas, alt], terrain_list index]
	for cv in look:
		var c: Vector2i = cv
		if part_at.has(c):
			continue
		var t := _tm_get(tv, layer, c)
		if int(t[0]) < 0:
			continue
		var ti := _slope_part_terrain(int(t[0]), Vector2i(t[1]))
		if ti >= 0:
			part_at[c] = [t, ti]
	if part_at.is_empty():
		return
	var fit := {}    # cells whose block picture is worked out again
	for c in part_at.keys():
		var t: Array = part_at[c][0]
		var ti: int = part_at[c][1]
		var info = SLOPES.get(str(terrain_list[ti][6]))
		if info == null:
			continue
		var at: Vector2i = t[1]
		var alt := int(t[2])
		for ddx in range(-2, 3):
			for ddy in range(-2, 3):
				fit[c + Vector2i(ddx, ddy)] = true
		# an old notched "/" tile becomes the mirrored "\" one (_slope_tile)
		if at == Vector2i(info[1]):
			_touch(node, layer, c)
			_tm_set(tv, layer, c, int(t[0]), at + Vector2i(1, 0), alt ^ FLIP_H)
			continue
		# An "under the slope" tile only belongs inside a hill: under a slope
		# tile, with something beside it on its solid side and something
		# under it. Anywhere else it becomes a block of its style, which has
		# the grass edges that tile has no picture for.
		if at == Vector2i(info[1]) + Vector2i(0, 1) or at == Vector2i(info[1]) + Vector2i(1, 1):
			var right: bool = ((alt & FLIP_H) != 0) == (at == Vector2i(info[1]) + Vector2i(1, 1))
			var up := Vector2i(0, 1) if (alt & FLIP_V) != 0 else Vector2i(0, -1)
			var above: Vector2i = c + up
			var slope_above := false
			if part_at.has(above):
				var pa: Vector2i = part_at[above][0][1]
				slope_above = pa == Vector2i(info[1]) or pa == Vector2i(info[1]) + Vector2i(1, 0)
			if not slope_above or int(_tm_get(tv, layer, c + Vector2i(1 if right else -1, 0))[0]) < 0 or int(_tm_get(tv, layer, c - up)[0]) < 0:
				var any = _style_tiles(tv.tile_set, int(terrain_list[ti][0]), int(terrain_list[ti][1]))
				if not any.is_empty():
					_touch(node, layer, c)
					_tm_set(tv, layer, c, int(any[0][0]), any[0][1], 0)
	# every block near the slopes gets the picture whose edges match its
	# neighbours exactly (slopes count as solid ground)
	for c in fit.keys():
		_fit_block(node, tv, layer, c)


# The picture a block should have: its grass / edge sides are exactly the
# sides with nothing solid beyond them (a slope, or the tile under one, of the
# same style counts as solid). Corners count only when both sides next to
# them are solid (the 47-tile layout of the game's grassy blocks). A block
# that already has a matching picture keeps it.
func _fit_block(node, tv, layer: int, c: Vector2i) -> void:
	var pick = _fit_pick(tv, layer, c, -1, false)
	if pick == null:
		return
	_touch(node, layer, c)
	_tm_set(tv, layer, c, int(pick[0]), pick[1], int(pick[2]))


# CUSTOM BUILD: the picture for the block at `c` (see _fit_block):
# [source, atlas, alternative with flip flags], or null to leave it as it is.
# A flipped or turned block (Titan Tower : Upside Down stores nearly every
# block turned upside down) is judged by its edges as drawn, and keeps its
# flip, so the new picture matches the blocks around it; only when no picture
# fits with that flip is an unflipped one used. Unflipped blocks are fitted
# exactly as before. `only_set` >= 0 leaves blocks of other terrain sets
# alone; `pick_any` chooses among equally good pictures at random (as
# Godot's terrain painting does) instead of the first.
func _fit_pick(tv, layer: int, c: Vector2i, only_set: int, pick_any: bool, fresh := false) -> Variant:
	var cur := _tm_get(tv, layer, c)
	if int(cur[0]) < 0:
		return null
	var td = _tm_data(tv, layer, c)
	if td == null or td.terrain_set < 0 or td.terrain < 0:
		return null
	if only_set >= 0 and td.terrain_set != only_set:
		return null
	var flags := int(cur[2]) & XFORM
	var want := _wanted_edges(tv, layer, c, td.terrain_set, td.terrain)
	var best := []
	var best_score := -1
	var best_flags := flags
	for fv in ([flags] if flags == 0 else [flags, 0]):
		var f := int(fv)
		if f != flags and best_score >= want.size():
			break
		for e in _style_tiles_xf(tv.tile_set, td.terrain_set, td.terrain, f):
			var score := _sig_score(e[2], want)
			if score > best_score:
				best_score = score
				best = [e]
				best_flags = f
			elif score == best_score and f == best_flags:
				best.append(e)
	if best.is_empty():
		return null
	# the current picture already fits as well: keep it (no random re-roll)
	if not fresh:
		var cur_sig = _tile_sig(tv.tile_set, int(cur[0]), cur[1], int(cur[2]) & 4095, td.terrain_set, td.terrain)
		if cur_sig is Array and _sig_score(_sig_xf(cur_sig, flags), want) >= best_score:
			return null
	var chosen: Array = best.pick_random() if pick_any else best[0]
	return [int(chosen[0]), chosen[1], best_flags]


# _style_tiles with each tile's edges as drawn with `flags` (kept, like
# _style_tiles; flags 0 is _style_tiles itself).
var _style_xf_cache := {}


func _style_tiles_xf(ts: TileSet, tset: int, terrain: int, flags: int) -> Array:
	if flags == 0:
		return _style_tiles(ts, tset, terrain)
	var key := "%d:%d:%d:%d" % [ts.get_instance_id(), tset, terrain, flags]
	if not _style_xf_cache.has(key):
		var out := []
		for e in _style_tiles(ts, tset, terrain):
			out.append([e[0], e[1], _sig_xf(e[2], flags)])
		_style_xf_cache[key] = out
	return _style_xf_cache[key]


func _sig_score(sig: Array, want: Array) -> int:
	var s := 0
	for i in want.size():
		if sig[i] == want[i]:
			s += 1
	return s


# ---- CUSTOM BUILD: flipped and turned blocks ----
# A block can be drawn flipped or turned (flags on its tile, set by turning
# a selection with R, mirroring a preset, or by the game's own Titan Tower :
# Upside Down, whose blocks are nearly all turned upside down). Godot's
# terrain painting (set_cells_terrain_connect) reads such a block's edges as
# if it weren't flipped, so painting or erasing next to one redrew the blocks
# around with their grass on the wrong sides. Where flipped blocks are
# involved, _tm_terrain uses _terrain_fit instead, which does the same job
# (the painted blocks and the blocks around them get the pictures whose edges
# match their neighbours) with the flips taken into account. Anywhere else
# Godot's painting is used as before.
const XFORM := FLIP_H | FLIP_V | TRANSPOSE
const ALL_OFFS := [Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(0, -1),
	Vector2i(1, 1), Vector2i(-1, 1), Vector2i(-1, -1), Vector2i(1, -1)]    # SIDE_OFFS, then CORNER_OFFS
const AROUND9 := [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(0, -1),
	Vector2i(1, 1), Vector2i(-1, 1), Vector2i(-1, -1), Vector2i(1, -1)]    # the cell and ALL_OFFS


# Where a direction in the tile's own picture ends up when the tile is drawn
# with `flags` (turned over first, then flipped, as Godot draws it).
func _xf_off(o: Vector2i, flags: int) -> Vector2i:
	if flags & TRANSPOSE:
		o = Vector2i(o.y, o.x)
	if flags & FLIP_H:
		o.x = -o.x
	if flags & FLIP_V:
		o.y = -o.y
	return o


# A tile's edges (_tile_sig) as they look when it is drawn with `flags`.
func _sig_xf(sig: Array, flags: int) -> Array:
	if (flags & XFORM) == 0:
		return sig
	var out := sig.duplicate()
	for i in sig.size():
		out[ALL_OFFS.find(_xf_off(ALL_OFFS[i], flags))] = sig[i]
	return out


# The flip flags of the blocks of terrain set `tset` in and around `cells`:
# {flags: count}, those around (not among `cells`) counted in "around".
func _flip_counts(tv, layer: int, cells: Array, tset: int) -> Dictionary:
	var mine := {}
	for c in cells:
		mine[c] = true
	var around := {}
	var inside := {}
	var seen := {}
	for c in cells:
		for o in AROUND9:
			var n: Vector2i = c + o
			if seen.has(n) or (o != Vector2i.ZERO and mine.has(n)):
				continue
			seen[n] = true
			var t := _tm_get(tv, layer, n)
			if int(t[0]) < 0:
				continue
			var d = _tm_data(tv, layer, n)
			if d == null or d.terrain_set != tset or d.terrain < 0:
				continue
			var f := int(t[2]) & XFORM
			var into: Dictionary = inside if mine.has(n) else around
			into[f] = int(into.get(f, 0)) + 1
	return {"around": around, "inside": inside}


func _flips_near(tv, layer: int, cells: Array, tset: int) -> bool:
	if tv == null or tv.tile_set == null:
		return false
	var fc := _flip_counts(tv, layer, cells, tset)
	for k in ["around", "inside"]:
		for f in fc[k].keys():
			if int(f) != 0:
				return true
	return false


# set_cells_terrain_connect, with flips taken into account (see above).
# terrain >= 0: the cells become blocks of that terrain, drawn with the flip
# most of the blocks around them have, and they and the blocks around them
# get matching pictures. terrain -1: the cells are emptied and the blocks
# around them get their edges back. Only blocks of terrain set `tset` change.
func _terrain_fit(tv, layer: int, cells: Array, tset: int, terrain: int) -> void:
	var fc := _flip_counts(tv, layer, cells, tset)
	var counts: Dictionary = fc["around"] if not fc["around"].is_empty() else fc["inside"]
	var flags := 0
	var most := 0
	for f in counts.keys():
		if int(counts[f]) > most:
			most = int(counts[f])
			flags = int(f)
	var fresh := {}
	var fit := {}
	for c in cells:
		if terrain < 0:
			_tm_set(tv, layer, c, -1, Vector2i(-1, -1), -1)
		else:
			var d = _tm_data(tv, layer, c)
			if d == null or d.terrain_set != tset or d.terrain != terrain:
				var any := _style_tiles(tv.tile_set, tset, terrain)
				if any.is_empty():
					continue
				_tm_set(tv, layer, c, int(any[0][0]), any[0][1], flags)
				fresh[c] = true
		for o in AROUND9:
			fit[c + o] = true
	for c in fit.keys():
		var pick = _fit_pick(tv, layer, c, tset, true, fresh.has(c))
		if pick != null:
			_tm_set(tv, layer, c, int(pick[0]), pick[1], int(pick[2]))


# CUSTOM BUILD: grassy ground (dirt, snow, dead grass, the knight's dirt) has
# no grass edge where it touches a block of another kind: in the game's own
# levels a side of dirt against bricks, castle or stone is plain dirt (1,477
# of 1,478 such sides), while bricks, castle and stone keep their own edges
# against dirt (1,470 of 1,478). Told apart by the terrain's name in the tile
# set; backgrounds don't count.
var _grassy_cache := {}


func _grassy(ts: TileSet, tset: int, terrain: int) -> bool:
	if ts == null or tset < 0 or terrain < 0 or tset >= ts.get_terrain_sets_count() or terrain >= ts.get_terrains_count(tset):
		return false
	var key := "%d:%d:%d" % [ts.get_instance_id(), tset, terrain]
	if not _grassy_cache.has(key):
		var nm := ts.get_terrain_name(tset, terrain).to_lower()
		_grassy_cache[key] = (nm.contains("dirt") or nm.contains("snow") or nm.contains("grass")) and not nm.contains("background")
	return _grassy_cache[key]


# After painting or erasing `cells`: the grassy blocks among them and around
# them get the picture that fits, counting blocks of other kinds as solid
# (_solid_for). A block that already fits keeps its picture, so where only
# one kind of block is involved nothing changes.
func _fit_grassy_around(tv, layer: int, cells: Array) -> void:
	if tv == null or tv.tile_set == null:
		return
	var seen := {}
	for c in cells:
		for o in AROUND9:
			var n: Vector2i = c + o
			if seen.has(n):
				continue
			seen[n] = true
			var d = _tm_data(tv, layer, n)
			if d == null or not _grassy(tv.tile_set, d.terrain_set, d.terrain):
				continue
			var pick = _fit_pick(tv, layer, n, -1, true)
			if pick != null:
				_tm_set(tv, layer, n, int(pick[0]), pick[1], int(pick[2]))


const SIDE_BITS := [TileSet.CELL_NEIGHBOR_RIGHT_SIDE, TileSet.CELL_NEIGHBOR_BOTTOM_SIDE,
	TileSet.CELL_NEIGHBOR_LEFT_SIDE, TileSet.CELL_NEIGHBOR_TOP_SIDE]
const SIDE_OFFS := [Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(0, -1)]
const CORNER_BITS := [TileSet.CELL_NEIGHBOR_BOTTOM_RIGHT_CORNER, TileSet.CELL_NEIGHBOR_BOTTOM_LEFT_CORNER,
	TileSet.CELL_NEIGHBOR_TOP_LEFT_CORNER, TileSet.CELL_NEIGHBOR_TOP_RIGHT_CORNER]
const CORNER_OFFS := [Vector2i(1, 1), Vector2i(-1, 1), Vector2i(-1, -1), Vector2i(1, -1)]
# the two sides beside each corner (indexes into SIDE_BITS)
const CORNER_SIDES := [[0, 1], [2, 1], [2, 3], [0, 3]]


func _solid_for(tv, layer: int, c: Vector2i, tset: int, terrain: int) -> bool:
	var t := _tm_get(tv, layer, c)
	if int(t[0]) < 0:
		return false
	var d = _tm_data(tv, layer, c)
	if d != null and d.terrain_set == tset and d.terrain == terrain:
		return true
	# CUSTOM BUILD: grassy ground has no edge against a block of another kind
	# (see _grassy)
	if d != null and d.terrain_set >= 0 and d.terrain >= 0 and _grassy(tv.tile_set, tset, terrain):
		return true
	var ti := _slope_part_terrain(int(t[0]), Vector2i(t[1]))
	return ti >= 0 and int(terrain_list[ti][0]) == tset and int(terrain_list[ti][1]) == terrain


# [sides..., corners...] as true (solid) / false, for the terrain set's mode.
func _wanted_edges(tv, layer: int, c: Vector2i, tset: int, terrain: int) -> Array:
	var sides := []
	for o in SIDE_OFFS:
		sides.append(_solid_for(tv, layer, c + o, tset, terrain))
	var out := sides.duplicate()
	if tv.tile_set.get_terrain_set_mode(tset) == TileSet.TERRAIN_MODE_MATCH_CORNERS_AND_SIDES:
		for i in 4:
			var cs: Array = CORNER_SIDES[i]
			out.append(bool(sides[cs[0]]) and bool(sides[cs[1]]) and _solid_for(tv, layer, c + CORNER_OFFS[i], tset, terrain))
	return out


var _style_cache := {}    # "tileset id:set:terrain" -> [[source, atlas, signature], ...]


func _style_tiles(ts: TileSet, tset: int, terrain: int) -> Array:
	var key := "%d:%d:%d" % [ts.get_instance_id(), tset, terrain]
	if _style_cache.has(key):
		return _style_cache[key]
	var out := []
	for i in ts.get_source_count():
		var sid := ts.get_source_id(i)
		var src = ts.get_source(sid)
		if not (src is TileSetAtlasSource):
			continue
		for k in src.get_tiles_count():
			var at: Vector2i = src.get_tile_id(k)
			var sig = _tile_sig(ts, sid, at, 0, tset, terrain)
			if sig is Array:
				out.append([sid, at, sig])
	_style_cache[key] = out
	return out


# A tile's edges in the same layout as _wanted_edges, or null when the tile
# isn't of that terrain.
func _tile_sig(ts: TileSet, sid: int, at: Vector2i, alt: int, tset: int, terrain: int) -> Variant:
	if not ts.has_source(sid):
		return null
	var src = ts.get_source(sid)
	if not (src is TileSetAtlasSource) or not src.has_tile(at) or not src.has_alternative_tile(at, alt):
		return null
	var d = src.get_tile_data(at, alt)
	if d == null or d.terrain_set != tset or d.terrain != terrain:
		return null
	var sig := []
	for b in SIDE_BITS:
		sig.append(d.get_terrain_peering_bit(b) == terrain)
	if ts.get_terrain_set_mode(tset) == TileSet.TERRAIN_MODE_MATCH_CORNERS_AND_SIDES:
		for b in CORNER_BITS:
			sig.append(d.get_terrain_peering_bit(b) == terrain)
	return sig


# CUSTOM BUILD: Settings > "Check block edges": counts the blocks next to
# slopes whose picture doesn't match their neighbours (the same rule as
# _fit_block) and outlines them in red for a few seconds; "Fix" refits them.
var _bad_blocks: Array = []
var _bad_t := 0.0


func _check_block_edges(fix: bool) -> void:
	_close_modal()
	_bad_blocks = []
	var fixed := 0
	for t in tile_targets:
		if t["kind"] != 0:
			continue
		var tv = _view_of(t["node"])
		if tv == null:
			continue
		var near := {}
		for c in _tm_used(tv, t["layer"]):
			var g := _tm_get(tv, t["layer"], c)
			if _slope_part_terrain(int(g[0]), Vector2i(g[1])) >= 0:
				for dx in range(-2, 3):
					for dy in range(-2, 3):
						near[c + Vector2i(dx, dy)] = true
		if fix and not near.is_empty():
			_begin_stroke()
			_reskin_cells(t["node"], t["layer"], near.keys())
			fixed += _stroke.size()
			_end_stroke()
		for c in near.keys():
			var td = _tm_data(tv, t["layer"], c)
			if td == null or td.terrain_set < 0 or td.terrain < 0:
				continue
			var cur := _tm_get(tv, t["layer"], c)
			var sig = _tile_sig(tv.tile_set, int(cur[0]), cur[1], int(cur[2]) & 4095, td.terrain_set, td.terrain)
			# CUSTOM BUILD: a flipped block judged by its edges as drawn (_sig_xf)
			if sig is Array and _sig_xf(sig, int(cur[2]) & XFORM) != _wanted_edges(tv, t["layer"], c, td.terrain_set, td.terrain):
				_bad_blocks.append(_cell_rect(tv, c))
	_bad_t = 6.0
	if _bad_blocks.is_empty():
		_toast("All blocks next to slopes match their neighbours." if not fix else "Fixed. All blocks next to slopes match their neighbours.", 4.0)
	else:
		_toast("%d block(s) next to slopes don't match their neighbours (outlined in red)." % _bad_blocks.size(), 6.0)
	overlay.queue_redraw()


func _same_shape(tv, layer: int, c: Vector2i, old: Array) -> bool:
	var nd = _tm_data(tv, layer, c)
	if nd == null or int(old[0]) < 0 or not tv.tile_set.has_source(int(old[0])):
		return false
	var src = tv.tile_set.get_source(int(old[0]))
	if not (src is TileSetAtlasSource) or not src.has_tile(old[1]):
		return false
	var od = src.get_tile_data(old[1], int(old[2]) & 4095)
	if od == null or od.terrain_set != nd.terrain_set or od.terrain != nd.terrain or od.terrain < 0:
		return false
	for bit in 16:
		if od.is_valid_terrain_peering_bit(bit) and od.get_terrain_peering_bit(bit) != nd.get_terrain_peering_bit(bit):
			return false
	return true



# CUSTOM BUILD: on opening a level, every slope in it is joined up with its
# blocks (and old notched tiles swapped), so levels made before this look
# right too. Not an undo step; saved with the next Save.
func _reskin_all() -> void:
	for t in tile_targets:
		if t["kind"] != 0:
			continue
		var tv = _view_of(t["node"])
		if tv == null:
			continue
		var look := []
		for c in _tm_used(tv, t["layer"]):
			var g := _tm_get(tv, t["layer"], c)
			if _slope_part_terrain(int(g[0]), Vector2i(g[1])) >= 0:
				for dx in range(-2, 3):
					for dy in range(-2, 3):
						look.append(c + Vector2i(dx, dy))
		if look.is_empty():
			continue
		_reskin_cells(t["node"], t["layer"], look)
		_mark_tiles(t["node"], t["layer"])
	_stroke = {}


# The terrain_list index of the block style a slope tile (or the tile under
# a slope) belongs to, or -1.
func _slope_part_terrain(src: int, at: Vector2i) -> int:
	for i in terrain_list.size():
		var tr = terrain_list[i]
		if tr.size() < 7 or bool(tr[3]):
			continue
		var info = SLOPES.get(str(tr[6]))
		if info == null or int(info[0]) != src:
			continue
		var b: Vector2i = info[1]
		if at == b or at == b + Vector2i(1, 0) or at == b + Vector2i(0, 1) or at == b + Vector2i(1, 1):
			return i
	return -1


func _paint_cell(cell: Vector2i, erase: bool) -> void:
	var tv = _view_of(_pn)
	if tv == null:
		return
	# CUSTOM BUILD (0.3.2): hidden walls that are hidden are locked
	if _locked_hidden_wall(_pn, _pl, cell):
		return
	if mode == Mode.TERRAIN:
		if erase:
			_erase_tile(_pn, _pl, cell)
			# CUSTOM BUILD (0.3.2): its hidden wall mark goes as it goes (not
			# when the stroke ends)
			if not _hidden_block_at(cell):
				_set_hidden_mark(cell, false)
		elif slope_mode:
			# CUSTOM BUILD: slope snap (K): an unturned slope put into a nook
			# turns so its two flat sides lie against the two blocks
			var keep_rot := slope_rot
			var snap_r := _slope_snap_rot(tv, cell)
			if snap_r >= 0:
				slope_rot = snap_r
			var sl = _slope_tile(terrain_idx)
			if sl != null:
				for dx in range(-2, 3):
					for dy in range(-2, 3):
						_touch(_pn, _pl, cell + Vector2i(dx, dy))
				_erase_tile(_pn, _pl, cell)
				# (the blocks around are fitted to it when the stroke ends,
				# see _reskin_cells)
				_tm_set(tv, _pl, cell, sl[0], sl[1], sl[2])
				_slope_fillers(tv, cell, sl)
				_set_hidden_mark(cell, hidden_mode)    # CUSTOM BUILD (0.3.1)
			slope_rot = keep_rot
		elif not terrain_list.is_empty():
			_touch_around(_pn, _pl, cell)
			var tr = terrain_list[terrain_idx]
			var cells: Array[Vector2i] = [cell]
			_tm_terrain(tv, _pl, cells, tr[0], tr[1])
			# CUSTOM BUILD: grass tips show up as you paint, not only when the
			# stroke ends (see _update_tips)
			var near := []
			for o in AROUND9:
				near.append(cell + o)
			_update_tips(_pn, _pl, near)
			# CUSTOM BUILD (0.3.1): a hidden wall, or a block that no longer is one
			if not bool(tr[3]):
				_set_hidden_mark(cell, hidden_mode)
	else:
		_touch(_pn, _pl, cell)
		if erase:
			_tm_set(tv, _pl, cell, -1, Vector2i(-1, -1), -1)
			if not _hidden_block_at(cell):
				_set_hidden_mark(cell, false)    # CUSTOM BUILD (0.3.2), as above
		elif brush_source >= 0 and brush_multi.size() > 1:
			# CUSTOM BUILD: several tiles picked: stamp the whole group, once
			# per group-sized step from where the stroke began
			var mn := _multi_min()
			var gs := _multi_size()
			if posmod(cell.x - _brush_origin.x, gs.x) == 0 and posmod(cell.y - _brush_origin.y, gs.y) == 0:
				for t in brush_multi:
					var c2: Vector2i = cell + (Vector2i(t) - mn)
					_touch(_pn, _pl, c2)
					_tm_set(tv, _pl, c2, brush_source, t, 0)
		elif brush_source >= 0 and brush_atlas != Vector2i(-1, -1):
			_tm_set(tv, _pl, cell, brush_source, brush_atlas, brush_alt | brush_xform)


# CUSTOM BUILD: how the game builds a slope: a run of slope tiles going up
# the hill one row per column, and beside each slope tile on its solid side,
# under the next slope tile up, the style's "under the slope" tile (the one
# below the slope tile on the tile sheet, e.g. dirt (11,1) for (11,0)), whose
# grass edge carries the slope's on. That cell is solid all the way, so the
# slope's surface has no block corner sticking into it. Placed (over a block
# or an empty cell) where this slope has a slope next to it up or down the
# hill.
func _slope_fillers(tv, cell: Vector2i, sl: Array) -> void:
	var dx := 1 if (slope_rot == 0 or slope_rot == 3) else -1
	var dy := -1 if slope_rot <= 1 else 1
	var filler := [int(sl[0]), Vector2i(sl[1]) + Vector2i(0, 1), int(sl[2])]
	var src = tv.tile_set.get_source(filler[0]) if tv.tile_set.has_source(filler[0]) else null
	if not (src is TileSetAtlasSource) or not src.has_tile(filler[1]):
		return
	if _same_tile(tv, cell + Vector2i(dx, dy), sl):
		_put_filler(tv, cell + Vector2i(dx, 0), filler)
	if _same_tile(tv, cell - Vector2i(dx, dy), sl):
		_put_filler(tv, cell + Vector2i(0, -dy), filler)


func _same_tile(tv, c: Vector2i, t: Array) -> bool:
	var have := _tm_get(tv, _pl, c)
	return int(have[0]) == int(t[0]) and Vector2i(have[1]) == Vector2i(t[1]) and int(have[2]) == int(t[2])


func _put_filler(tv, c: Vector2i, filler: Array) -> void:
	var have := _tm_get(tv, _pl, c)
	if int(have[0]) >= 0:
		var td = _tm_data(tv, _pl, c)
		if td == null or td.terrain_set < 0 or td.terrain < 0:
			return    # another slope, or a single tile: left alone
	_touch(_pn, _pl, c)
	_tm_set(tv, _pl, c, filler[0], filler[1], filler[2])


# CUSTOM BUILD: slope snap. With it on (K) and the slope not turned (R), a
# slope painted into a cell with blocks on two sides that meet at a corner
# (below and right, below and left, above and left, above and right) turns so
# its flat sides lie against them. -1: no snap here.
var slope_snap := true


func _slope_snap_rot(tv, cell: Vector2i) -> int:
	if not slope_snap or slope_rot != 0:
		return -1
	var below := int(_tm_get(tv, _pl, cell + Vector2i(0, 1))[0]) >= 0
	var above := int(_tm_get(tv, _pl, cell + Vector2i(0, -1))[0]) >= 0
	var left := int(_tm_get(tv, _pl, cell + Vector2i(-1, 0))[0]) >= 0
	var right := int(_tm_get(tv, _pl, cell + Vector2i(1, 0))[0]) >= 0
	if below and right and not left and not above:
		return 0
	if below and left and not right and not above:
		return 1
	if above and left and not right and not below:
		return 2
	if above and right and not left and not below:
		return 3
	# CUSTOM BUILD: one wall: a flat side against it, the right way up where
	# that is possible
	if right and not left and not above and not below:
		return 0
	if left and not right and not above and not below:
		return 1
	if above and not below and not left and not right:
		return 3
	return -1


func _toggle_slope_snap() -> void:
	slope_snap = not slope_snap
	_toast("Slope snap on: a slope put into a nook turns to fit it" if slope_snap else "Slope snap off", 2.0)


# CUSTOM BUILD: the terrain blocks next to `cell` are connected again.
func _reconnect_around(tv, layer: int, cell: Vector2i) -> void:
	var groups := {}
	for dx in range(-1, 2):
		for dy in range(-1, 2):
			if dx == 0 and dy == 0:
				continue
			var c := cell + Vector2i(dx, dy)
			var td = _tm_data(tv, layer, c)
			if td != null and td.terrain_set >= 0 and td.terrain >= 0:
				var k := Vector2i(td.terrain_set, td.terrain)
				if not groups.has(k):
					groups[k] = [] as Array[Vector2i]
				groups[k].append(c)
	for k in groups.keys():
		var cells: Array[Vector2i] = groups[k]
		_tm_terrain(tv, layer, cells, k.x, k.y)


func _paint_line(a: Vector2i, b: Vector2i, erase: bool) -> void:

	var n := maxi(absi(b.x - a.x), absi(b.y - a.y))
	if n == 0:
		_paint_cell(b, erase)
		return
	for i in range(1, n + 1):
		var t := float(i) / float(n)
		_paint_cell(Vector2i(roundi(lerpf(a.x, b.x, t)), roundi(lerpf(a.y, b.y, t))), erase)


func _paint_rect(a: Vector2i, b: Vector2i, erase: bool) -> void:
	var x0 := mini(a.x, b.x)
	var x1 := maxi(a.x, b.x)
	var y0 := mini(a.y, b.y)
	var y1 := maxi(a.y, b.y)
	_brush_origin = Vector2i(x0, y0)
	if (x1 - x0 + 1) * (y1 - y0 + 1) > 40000:
		_toast("Rectangle too large (max 40,000 blocks).")
		return
	var tv = _view_of(_pn)
	if tv == null:
		return
	_begin_stroke()
	if mode == Mode.TERRAIN and not erase and not slope_mode and not terrain_list.is_empty():
		var cells: Array[Vector2i] = []
		for x in range(x0 - 1, x1 + 2):
			for y in range(y0 - 1, y1 + 2):
				_touch(_pn, _pl, Vector2i(x, y))
		for x in range(x0, x1 + 1):
			for y in range(y0, y1 + 1):
				cells.append(Vector2i(x, y))
		var tr = terrain_list[terrain_idx]
		_tm_terrain(tv, _pl, cells, tr[0], tr[1])

	else:
		for x in range(x0, x1 + 1):
			for y in range(y0, y1 + 1):
				_paint_cell(Vector2i(x, y), erase)
	_end_stroke()


func _start_paint() -> bool:
	var t = _paint_target()
	if t == null or _view_of(t["node"]) == null:
		_toast("This level has no block layer to paint on.")
		return false
	_pn = t["node"]
	_pl = t["layer"]
	# CUSTOM BUILD (0.3.1): hidden walls need their marks layer
	if _painting_hidden():
		_hidden_marks(true)
	return true


# ---- CUSTOM BUILD (0.3.1): hidden walls ----
#
# Blocks the knight walks through, which fade away while he is inside them
# (like the secret passages in Enigma Escape). Painted with any block style
# with "Hidden wall" on (N) in Terrain > Blocks: the block goes where blocks
# always go, so it joins up with the blocks around it, and its cell gets a
# mark on a layer of its own (a TileMap with meta le_hidden_marks, hidden,
# one tile per marked cell). Marks are part of the stroke, so one undo step;
# painting a normal block over a hidden one takes the mark away, and a mark
# whose block is gone (erased, deleted, moved) goes at the end of the stroke
# (_drop_lone_marks). The editor shows marked blocks hatched in purple. In
# the game le_runtime.gd lifts the marked blocks out into see-through layers
# with no collision, one per patch, that fade while the knight is in them.

var hidden_mode := false
var hidden_btn: Button = null


func _painting_hidden() -> bool:
	if mode != Mode.TERRAIN or terrain_list.is_empty() or terrain_idx >= terrain_list.size():
		return false
	return hidden_mode and not bool(terrain_list[terrain_idx][3])


func _toggle_hidden_mode() -> void:
	hidden_mode = not hidden_mode
	_show_hidden_mode()
	_toast("Hidden wall on" if hidden_mode else "Hidden wall off", 1.5)


func _hidden_mode_off() -> void:
	if hidden_mode:
		hidden_mode = false
		_show_hidden_mode()


func _show_hidden_mode() -> void:
	if hidden_btn == null:
		return
	hidden_btn.text = "Hidden wall: on (N)" if hidden_mode else "Hidden wall: off (N)"
	_paint(hidden_btn, Color(0.5, 0.3, 0.7) if hidden_mode else SLATE)
	if hidden_show_btn != null:
		hidden_show_btn.text = "Hidden walls: shown (Shift+N)" if hidden_shown else "Hidden walls: hidden (Shift+N)"
		_paint(hidden_show_btn, SLATE if hidden_shown else Color(0.5, 0.3, 0.7))


# CUSTOM BUILD (0.3.2): hidden walls can be hidden in the editor (Shift+N),
# to see and edit what's behind them. Hidden, they're see-through, outlined
# in purple, and locked: painting, erasing, picking and box-selecting blocks
# leave them alone (_locked_hidden_wall). Only the editor's view changes
# (_apply_hidden_view); the level is the same.
var hidden_shown := true
var hidden_show_btn: Button = null
var _hid_key := ""
var _hid_mv = null    # the marks layer's view (see _locked_hidden_wall)


func _toggle_hidden_shown() -> void:
	hidden_shown = not hidden_shown
	_show_hidden_mode()
	_apply_hidden_view()
	if overlay != null:
		overlay.queue_redraw()
	_toast("Hidden walls shown" if hidden_shown else "Hidden walls hidden: see-through and locked, so you can edit what's behind them", 2.5)


# A hidden wall block at this cell of this layer while they're hidden.
func _locked_hidden_wall(node, layer: int, cell: Vector2i) -> bool:
	if hidden_shown:
		return false
	# (the marks' view as the overlay last drew it: this runs per cell)
	if _hid_mv == null or not is_instance_valid(_hid_mv):
		var marks = _hidden_marks(false)
		_hid_mv = _view_of(marks) if marks != null else null
	var mv = _hid_mv
	if mv == null or not is_instance_valid(mv) or int(_tm_get(mv, 0, cell)[0]) < 0:
		return false
	var tv = _view_of(node)
	if tv == null or tv.tile_set == null or tv.tile_set.get_physics_layers_count() == 0:
		return false
	var d = _tm_data(tv, layer, cell)
	return d != null and d.get_collision_polygons_count(0) > 0


# The scripts for the editor's (script-less) copy of a tile layer that draw
# the given cells see-through: {layer: {cell: true}} on a TileMap, {cell:
# true} on a TileMapLayer. Public version: real files (they were made at run
# time from text, which a mod may not do): le_hide_map.gd, le_hide_layer.gd,
# set in _apply_hidden_view.


# Makes the hidden wall blocks see-through in the editor's view (or shows
# them again); redone when the marks or the view change (_draw_hidden_marks).
func _apply_hidden_view() -> void:
	var cells := []
	var marks = _hidden_marks(false)
	var mv = _view_of(marks) if marks != null else null
	if not hidden_shown and mv != null:
		cells = mv.get_used_cells(0)
	var per_view := {}    # view -> {layer: {cell: true}}
	for t in tile_targets:
		var tv = _view_of(t["node"])
		if tv == null or t["node"] == marks:
			continue
		if not per_view.has(tv):
			per_view[tv] = {}
		if tv.tile_set == null or tv.tile_set.get_physics_layers_count() == 0:
			continue
		var lay := int(t["layer"])
		for c in cells:
			var d = _tm_data(tv, lay, c)
			if d != null and d.get_collision_polygons_count(0) > 0:
				if not per_view[tv].has(lay):
					per_view[tv][lay] = {}
				per_view[tv][lay][c] = true
				# (and its grass tips, as in the game)
				var up: Vector2i = c + Vector2i(0, -1)
				if _is_tip(_tm_get(tv, lay, up)):
					per_view[tv][lay][up] = true
	for tv in per_view.keys():
		var want: Dictionary = per_view[tv]
		if tv.get_script() == null:
			if want.is_empty():
				continue
			if tv is TileMap:
				tv.set_script(preload("res://level_editor/le_hide_map.gd"))
			else:
				tv.set_script(preload("res://level_editor/le_hide_layer.gd"))
		if tv is TileMap:
			tv.set("le_hide", want)
		else:
			var flat := {}
			for lay in want.keys():
				flat.merge(want[lay])
			tv.set("le_hide", flat)
		tv.notify_runtime_tile_data_update()
	_hid_key = _hidden_view_key()


func _hidden_view_key() -> String:
	if hidden_shown:
		return "shown"
	var marks = _hidden_marks(false)
	var mv = _view_of(marks) if marks != null else null
	var ids := []
	for t in tile_targets:
		var tv = _view_of(t["node"])
		if tv != null:
			ids.append(tv.get_instance_id())
	return "%d|%d" % [(mv.get_used_cells(0).hash() if mv != null else 0), ids.hash()]


# The marks layer, made (one undo step) when create is true.
func _hidden_marks(create: bool) -> Variant:
	if model == null:
		return null
	for c in model.get_children():
		if c is TileMap and c.owner == model and c.has_meta("le_hidden_marks"):
			return c
	if not create:
		return null
	var gt = _target_of_kind(0)
	if gt == null or not (gt["node"] is TileMap):
		return null
	var base_tm: TileMap = gt["node"]
	var nt := TileMap.new()
	nt.name = "hidden_walls"
	nt.tile_set = base_tm.tile_set
	nt.visible = false
	nt.set_meta("le_hidden_marks", true)
	var info := _insert(nt, model, base_tm.position)
	_push_undo(_detach_all.bind([info]), _attach_all.bind([info]))
	_structure_changed()
	return nt


# The tile a mark is: any tile of no block style and no hitbox.
var _marker := []


func _marker_tile(ts: TileSet) -> Array:
	if not _marker.is_empty():
		return _marker
	for i in ts.get_source_count():
		var sid := ts.get_source_id(i)
		var src = ts.get_source(sid)
		if not (src is TileSetAtlasSource):
			continue
		for k in src.get_tiles_count():
			var at: Vector2i = src.get_tile_id(k)
			var d: TileData = src.get_tile_data(at, 0)
			if d != null and d.terrain_set < 0 and (ts.get_physics_layers_count() == 0 or d.get_collision_polygons_count(0) == 0):
				_marker = [sid, at]
				return _marker
	return []


func _set_hidden_mark(cell: Vector2i, on: bool) -> void:
	var marks = _hidden_marks(false)
	if marks == null:
		return
	var mv = _view_of(marks)
	if mv == null or mv.tile_set == null:
		return
	var have: bool = int(_tm_get(mv, 0, cell)[0]) >= 0
	if have == on:
		return
	_touch(marks, 0, cell)
	if on:
		var mk := _marker_tile(mv.tile_set)
		if not mk.is_empty():
			_tm_set(mv, 0, cell, int(mk[0]), mk[1], 0)
	else:
		_tm_set(mv, 0, cell, -1, Vector2i(-1, -1), -1)


# A block with a hitbox at a cell, on any layer.
func _hidden_block_at(cell: Vector2i) -> bool:
	for t in tile_targets:
		var tv = _view_of(t["node"])
		if tv == null or tv.tile_set == null or tv.tile_set.get_physics_layers_count() == 0:
			continue
		var d = _tm_data(tv, t["layer"], cell)
		if d != null and d.get_collision_polygons_count(0) > 0:
			return true
	return false


# Marks whose block the stroke took away go too (part of the stroke).
func _drop_lone_marks() -> void:
	var marks = _hidden_marks(false)
	if marks == null:
		return
	var mv = _view_of(marks)
	if mv == null:
		return
	for k in _stroke.keys():
		if k[0] == marks:
			continue
		var cell: Vector2i = k[2]
		if int(_tm_get(mv, 0, cell)[0]) >= 0 and not _hidden_block_at(cell):
			_touch(marks, 0, cell)
			_tm_set(mv, 0, cell, -1, Vector2i(-1, -1), -1)


# A block just put at cell (moved, turned or pasted; part of the stroke):
# hidden gets it a hidden wall mark; a plain block with a hitbox takes the
# mark away (as painting one there does).
func _mark_for_block(tv, layer: int, cell: Vector2i, hidden: bool) -> void:
	if hidden:
		if _hidden_marks(true) != null:
			_set_hidden_mark(cell, true)
		return
	if _hidden_marks(false) == null or tv == null or tv.tile_set == null:
		return
	var d = _tm_data(tv, layer, cell)
	if d != null and tv.tile_set.get_physics_layers_count() > 0 and d.get_collision_polygons_count(0) > 0:
		_set_hidden_mark(cell, false)


# Cells of the blocks being dragged ({cell: true}): their hidden wall marks
# are drawn where the blocks are going (the marks move on release, in
# _remap_tiles).
func _lifted_cells() -> Dictionary:
	var out := {}
	if drag == "move":
		for e in _lifted:
			out[e[2]] = true
	return out


# lifted_pass: only the marks of blocks being dragged, drawn after (over)
# the dragged blocks; otherwise every other mark.
func _draw_hidden_marks(w: float, lifted_pass := false) -> void:
	var marks = _hidden_marks(false)
	var mv = _view_of(marks) if marks != null else null
	# CUSTOM BUILD (0.3.2): hidden ones see-through (when the marks or the
	# view changed), and just outlined
	_hid_mv = mv
	if _hidden_view_key() != _hid_key:
		_apply_hidden_view()
	if mv == null or mv.tile_set == null:
		return
	if not hidden_shown:
		var line := Color(0.88, 0.65, 1.0, 0.55)
		var held := _lifted_cells()
		for c in mv.get_used_cells(0):
			if held.has(c) != lifted_pass:
				continue
			var hr := _cell_rect(mv, c)
			if held.has(c):
				hr.position += drag_delta
			overlay.draw_rect(hr, line, false, w)
		return
	var fill := Color(0.75, 0.45, 1.0, 0.3)
	var edge := Color(0.88, 0.65, 1.0, 0.9)
	var lifted := _lifted_cells()
	for c in mv.get_used_cells(0):
		if lifted.has(c) != lifted_pass:
			continue
		var r := _cell_rect(mv, c)
		if lifted.has(c):
			r.position += drag_delta    # being dragged: drawn with its block
		overlay.draw_rect(r, fill, true)
		overlay.draw_line(r.position, r.end, edge, w)
		overlay.draw_line(Vector2(r.position.x, r.end.y), Vector2(r.end.x, r.position.y), edge, w)
		overlay.draw_rect(r, edge, false, w)


# The block under the cursor on any layer, ground first: [node, layer, cell] or null.
func _tile_hit(pos: Vector2) -> Variant:
	for t in tile_targets:
		var tv = _view_of(t["node"])
		if tv == null:
			continue
		var c := _cell_in(tv, pos)
		if _tm_get(tv, t["layer"], c)[0] >= 0 and not _locked_hidden_wall(t["node"], t["layer"], c):
			return [t["node"], t["layer"], c]
	return null


func _tiles_in(box: Rect2) -> Dictionary:
	var out := {}
	for t in tile_targets:
		var tv = _view_of(t["node"])
		if tv == null:
			continue
		var a := _cell_in(tv, box.position)
		var b := _cell_in(tv, box.end)
		var lo := Vector2i(mini(a.x, b.x), mini(a.y, b.y))
		var hi := Vector2i(maxi(a.x, b.x), maxi(a.y, b.y))
		if (hi.x - lo.x + 1) * (hi.y - lo.y + 1) <= 20000:
			for x in range(lo.x, hi.x + 1):
				for y in range(lo.y, hi.y + 1):
					if _tm_get(tv, t["layer"], Vector2i(x, y))[0] >= 0 and not _locked_hidden_wall(t["node"], t["layer"], Vector2i(x, y)):
						out[[t["node"], t["layer"], Vector2i(x, y)]] = true
		else:
			for c in _tm_used(tv, t["layer"]):
				if c.x >= lo.x and c.x <= hi.x and c.y >= lo.y and c.y <= hi.y and not _locked_hidden_wall(t["node"], t["layer"], c):
					out[[t["node"], t["layer"], c]] = true
	return out


func _tsel_bounds() -> Rect2i:
	var lo := Vector2i(1000000, 1000000)
	var hi := Vector2i(-1000000, -1000000)
	for k in tsel:
		var c: Vector2i = k[2]
		lo = lo.min(c)
		hi = hi.max(c)
	return Rect2i(lo, hi - lo + Vector2i(1, 1))


# Lift the selected blocks and put them back through `where`, which maps an
# old cell and its tile flags to [new cell, new flags].
func _remap_tiles(where: Callable) -> void:
	var keys := tsel.keys()
	if keys.is_empty():
		return
	var vals := []
	for k in keys:
		vals.append(_tm_get(_view_of(k[0]), k[1], k[2]))
	# Hidden wall marks go with their blocks: old cell -> new cell of each
	# marked cell the selection covers (worked out before anything moves).
	var marks = _hidden_marks(false)
	var mv = _view_of(marks) if marks != null else null
	var mark_moves := {}
	if mv != null:
		for i in keys.size():
			var mc: Vector2i = keys[i][2]
			if not mark_moves.has(mc) and int(_tm_get(mv, 0, mc)[0]) >= 0:
				mark_moves[mc] = where.call(mc, int(vals[i][2]))[0]
	_begin_stroke()
	for k in keys:
		_touch(k[0], k[1], k[2])
		_tm_set(_view_of(k[0]), k[1], k[2], -1, Vector2i(-1, -1), -1)
	for mc in mark_moves:
		_set_hidden_mark(mc, false)
	var marked := {}
	for mc in mark_moves:
		marked[mark_moves[mc]] = true
	var nsel := {}
	for i in keys.size():
		var k = keys[i]
		var to: Array = where.call(k[2], int(vals[i][2]))
		var tv = _view_of(k[0])
		_touch(k[0], k[1], to[0])
		_tm_set(tv, k[1], to[0], vals[i][0], vals[i][1], to[1])
		nsel[[k[0], k[1], to[0]]] = true
		if mv != null:
			_mark_for_block(tv, k[1], to[0], marked.has(to[0]))
	_end_stroke()
	tsel = nsel


func _shifted(c: Vector2i, alt: int, dc: Vector2i) -> Array:
	return [c + dc, alt]


func _shift_tiles(dc: Vector2i) -> void:
	if dc != Vector2i.ZERO:
		_remap_tiles(_shifted.bind(dc))


# Quarter turn clockwise about the group's top-left. A tile's flags are
# (transpose, flip_h, flip_v); turning it clockwise gives
# (not transpose, not flip_v, flip_h).
func _turn_flags(alt: int) -> int:
	var out: int = alt & 4095
	if (alt & TRANSPOSE) == 0:
		out |= TRANSPOSE
	if (alt & FLIP_V) == 0:
		out |= FLIP_H
	if (alt & FLIP_H) != 0:
		out |= FLIP_V
	return out


func _turned(c: Vector2i, alt: int, b: Rect2i) -> Array:
	var rel := c - b.position
	return [b.position + Vector2i(b.size.y - 1 - rel.y, rel.x), _turn_flags(alt)]


func _rotate_tiles() -> void:
	_remap_tiles(_turned.bind(_tsel_bounds()))


# Repaint the selected blocks as another terrain (used on placed presets).
func _retile_selection(idx: int) -> void:
	if idx < 0 or idx >= terrain_list.size() or tsel.is_empty():
		return
	var tr = terrain_list[idx]
	var groups := {}
	for k in tsel:
		var g := [k[0], k[1]]
		if not groups.has(g):
			groups[g] = []
		groups[g].append(k[2])
	_begin_stroke()
	for g in groups:
		var tv = _view_of(g[0])
		if tv == null:
			continue
		var cells: Array[Vector2i] = []
		for c in groups[g]:
			_touch_around(g[0], g[1], c)
			cells.append(c)
		_tm_terrain(tv, g[1], cells, tr[0], tr[1])
	_end_stroke()
	_rebuild_inspector()


# Pick the tile under the cursor, looking through every layer (current one first).
func _eyedrop(pos: Vector2) -> void:
	var order := []
	if _cur_target() != null:
		order.append(target_idx)
	for i in tile_targets.size():
		if i != target_idx:
			order.append(i)
	for i in order:
		var t = tile_targets[i]
		var tv = _view_of(t["node"])
		if tv == null:
			continue
		var v := _tm_get(tv, t["layer"], _cell_in(tv, pos))
		if v[0] < 0:
			continue
		target_idx = i
		# (the spike tiles are picked from the tile sheet box, see _spike_mode)
		_spike_mode = i == _spike_target_idx()
		if not _spike_mode:
			_layer_idx = i
		brush_source = v[0]
		brush_atlas = v[1]
		brush_multi = []
		brush_anchor = brush_atlas
		brush_alt = int(v[2]) & 4095
		brush_xform = int(v[2]) & (FLIP_H | FLIP_V | TRANSPOSE)
		if mode != Mode.TILE:
			_set_mode(Mode.TILE)
		_refresh_tile_ui()
		return
	_toast("No block here.")


func _rotate_brush() -> void:
	var order := [0, TRANSPOSE | FLIP_H, FLIP_H | FLIP_V, TRANSPOSE | FLIP_V]
	var i := order.find(brush_xform)
	brush_xform = order[(i + 1) % 4]


# =====================================================================
# presets: a saved group of blocks and objects you can drop anywhere
# =====================================================================

func _list_presets() -> Array:
	var out := []
	var da := DirAccess.open(PRESET_DIR)
	if da != null:
		for f in da.get_files():
			if f.ends_with(".tscn"):
				out.append(PRESET_DIR + f)
	out.sort()
	return out


func _free_preset() -> void:
	if preset.has("root") and is_instance_valid(preset["root"]):
		preset["root"].free()
	preset = {}
	preset_terrain = -1


func _preset_png(path: String) -> String:
	return path.get_basename() + ".png"


# A picture of part of the level as the game would draw it: no grid, no
# selection boxes (the overlay is on a layer this viewport does not show).
# Takes a frame, so callers await it. Returns an Image, or null.
func _shoot(rect: Rect2, max_px: int) -> Variant:
	if rect.size.x <= 0.0 or rect.size.y <= 0.0:
		return null
	var k := minf(float(max_px) / maxf(rect.size.x, rect.size.y), 4.0)
	var px := Vector2i(maxi(8, int(rect.size.x * k)), maxi(8, int(rect.size.y * k)))
	# CUSTOM BUILD (0.3.2): hidden walls hidden in the editor are in the
	# picture all the same (in the game they look like any block)
	var was_hidden := not hidden_shown
	if was_hidden:
		hidden_shown = true
		_apply_hidden_view()
	var sv := SubViewport.new()
	sv.size = px
	sv.disable_3d = true
	sv.transparent_bg = true
	sv.world_2d = get_viewport().world_2d
	sv.canvas_cull_mask = 1
	sv.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST
	sv.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(sv)
	var c := Camera2D.new()
	sv.add_child(c)
	c.position = rect.get_center()
	c.zoom = Vector2(px) / rect.size
	c.make_current()
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img: Image = sv.get_texture().get_image()
	sv.queue_free()
	if was_hidden:
		hidden_shown = false
		_apply_hidden_view()
	return img


func _save_preset(shown_name: String) -> void:
	var slug := _slug(shown_name)
	if slug == "":
		_toast("Type a name for the preset.")
		return
	var g := _build_group(slug)
	if g.is_empty():
		_toast("Select some blocks or objects first.")
		return
	var root: Node = g["root"]
	var ps := PackedScene.new()
	var err := ps.pack(root)
	root.free()
	if err != OK:
		_toast("Could not save the preset (error %d)." % err)
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(PRESET_DIR))
	var path := PRESET_DIR + slug + ".tscn"
	err = ResourceSaver.save(ps, path)
	if err != OK:
		_toast("Could not write %s (error %d)." % [path, err])
		return
	# Public version: the next load(path) gets the file just written. Read back
	# into the cache (CACHE_MODE_REPLACE) instead of take_over_path, which a mod
	# may not use.
	ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_REPLACE)
	# its picture for the preset list
	var origin: Vector2 = g["origin"]
	var img = await _shoot(Rect2(origin, Vector2(g["size"]) * TILE).grow(2.0), 192)
	if img is Image and not img.is_empty():
		img.save_png(ProjectSettings.globalize_path(_preset_png(path)))
	_toast("Saved preset \"%s\". Find it under 4 Presets." % shown_name)
	_refresh_presets()


func _choose_preset(path: String) -> void:
	_free_preset()
	_clear_ghost()
	var ps = load(path)
	if not (ps is PackedScene):
		_toast("Could not load that preset.")
		return
	var root = ps.instantiate()
	if root == null:
		return
	var tiles = root.get_meta("le_tiles", [])
	var size = root.get_meta("le_size", Vector2i(1, 1))
	if not (tiles is Array):
		tiles = []
	if not (size is Vector2i):
		size = Vector2i(1, 1)
	preset = {"name": path.get_file().get_basename().capitalize(), "path": path, "root": root, "tiles": tiles.duplicate(true), "size": size}
	_make_ghost()
	_rebuild_inspector()


func _delete_preset() -> void:
	if not preset.has("path") or str(preset["path"]) == "":
		return
	var path := str(preset["path"])
	_free_preset()
	_clear_ghost()
	if path.begins_with(PRESET_DIR):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
		var png := ProjectSettings.globalize_path(_preset_png(path))
		if FileAccess.file_exists(png):
			DirAccess.remove_absolute(png)
	_refresh_presets()
	_rebuild_inspector()


# Where a preset's top-left goes for a mouse position: blocks only fit the
# block grid; a group of objects alone follows the grid snap like any object.
# CUSTOM BUILD: the cursor holds the middle of a preset or paste, not its
# top-left corner.
func _preset_origin(pos: Vector2) -> Vector2:
	var half := Vector2.ZERO
	if preset.has("size"):
		half = Vector2(preset["size"]) * TILE * 0.5
	if preset.has("tiles") and preset["tiles"].is_empty():
		return _snap_pos(pos - half)
	return Vector2(_grid_cell(pos - half + Vector2(TILE, TILE) * 0.5)) * TILE


# R while holding a preset (or a paste): a quarter turn clockwise, done to the
# preset itself, so the outline shows exactly what a click will place.
func _preset_turn() -> void:
	if not preset.has("root"):
		return
	var size: Vector2i = preset["size"]
	var h := float(size.y) * TILE
	for e in preset["tiles"]:
		var x := int(e[1])
		var y := int(e[2])
		e[1] = size.y - 1 - y
		e[2] = x
		e[5] = _turn_flags(int(e[5]))
	for c in preset["root"].get_children():
		if c is Node2D:
			var p: Vector2 = c.position
			c.position = Vector2(h - p.y, p.x)
			c.rotation = fposmod(c.rotation + PI * 0.5, TAU)
	preset["size"] = Vector2i(size.y, size.x)
	_make_ghost()


# F while holding a preset: mirror it left to right. Objects swap sides and
# lean the other way; one that is lopsided in itself keeps its own shape.
func _preset_mirror() -> void:
	if not preset.has("root"):
		return
	var size: Vector2i = preset["size"]
	var w := float(size.x) * TILE
	for e in preset["tiles"]:
		e[1] = size.x - 1 - int(e[1])
		e[5] = int(e[5]) ^ FLIP_H
	for c in preset["root"].get_children():
		if c is Node2D:
			c.position = Vector2(w - c.position.x, c.position.y)
			c.rotation = fposmod(-c.rotation, TAU)
	_make_ghost()


func _place_preset(pos: Vector2) -> void:
	if not preset.has("root"):
		_toast("Pick a preset from the list first.")
		return
	var origin := _preset_origin(pos)
	_begin_group()
	var nsel := {}
	_begin_stroke()
	var by_target := {}
	var pasted := []    # [view, layer, cell, hidden wall]
	for e in preset["tiles"]:
		var t = _target_of_kind(int(e[0]))
		if t == null:
			continue
		var tv = _view_of(t["node"])
		if tv == null:
			continue
		var c := _cell_in(tv, origin + Vector2(8, 8)) + Vector2i(int(e[1]), int(e[2]))
		nsel[[t["node"], t["layer"], c]] = true
		pasted.append([tv, t["layer"], c, e.size() > 6 and bool(e[6])])
		if preset_terrain >= 0 and int(e[0]) == 0:
			var g := [t["node"], t["layer"]]
			if not by_target.has(g):
				by_target[g] = []
			by_target[g].append(c)
		else:
			_touch(t["node"], t["layer"], c)
			_tm_set(tv, t["layer"], c, int(e[3]), e[4], int(e[5]))
	if preset_terrain >= 0 and preset_terrain < terrain_list.size():
		var tr = terrain_list[preset_terrain]
		for g in by_target:
			var cells: Array[Vector2i] = []
			for c in by_target[g]:
				_touch_around(g[0], g[1], c)
				cells.append(c)
			_tm_terrain(_view_of(g[0]), g[1], cells, tr[0], tr[1])
	for pe in pasted:
		_mark_for_block(pe[0], pe[1], pe[2], pe[3])
	_end_stroke()
	var infos := []
	var placed := []
	for src in preset["root"].get_children():
		var inst: Node = src.duplicate()
		var rel := Vector2.ZERO
		if src is Node2D:
			rel = src.position
		infos.append(_insert(inst, _container_for(str(inst.scene_file_path)), origin + rel))
		placed.append(inst)
	if not infos.is_empty():
		_push_undo(_detach_all.bind(infos), _attach_all.bind(infos))
		_structure_changed()
	_end_group()
	# Mod build: keep holding the preset, its menu open, to place it again (Frogorian's
	# friends test, 2026-12-10). It used to switch to Select with the pieces
	# selected; Esc or another tool still lets go.


# =====================================================================
# input
# =====================================================================

func _mouse_over_ui() -> bool:
	var mp := get_viewport().get_mouse_position()
	for p in ui_panels:
		if p.visible and p.get_global_rect().has_point(mp):
			return true
	return false


func _input(event) -> void:
	if quick != null:
		# Quick Play: the game gets every key; only Esc is ours. The wheel still
		# zooms (the camera stays on the knight), and moving the mouse shows the
		# pointer again, as it does in the game.
		if event is InputEventMouseButton:
			if event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_UP:
				_zoom_center(1.15)
			elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				_zoom_center(1.0 / 1.15)
			elif event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
				# CUSTOM BUILD: the same view as Play and Save (this branch
				# takes every mouse button, so the check has to be in here)
				_toggle_game_view()
		elif event is InputEventMouseMotion:
			Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
		elif event is InputEventKey and event.pressed and not event.echo and (event.keycode == KEY_ESCAPE or event.keycode == KEY_QUOTELEFT):
			get_viewport().set_input_as_handled()
			_stop_quick("")
		elif event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_C:
			get_viewport().set_input_as_handled()
			_trail_clear()
		elif event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_H:
			# hitboxes work while playing too (the game's own H, the TAS
			# overlay, is off in the editor anyway)
			get_viewport().set_input_as_handled()
			_toggle_hitboxes()
		return
	# Keys are handled here, before the game's autoloads see them, and swallowed.
	# Several autoloads listen for keys in _input (the screenshot key is Z, and an
	# action match ignores Ctrl, so Ctrl+Z took a screenshot with a white flash on
	# every undo). A focused text field or an open dialog keeps the keyboard.
	if not (event is InputEventKey):
		return
	# CUSTOM BUILD: Esc closes an open window (Controls, Settings, a question)
	if event.pressed and not event.echo and event.keycode == KEY_ESCAPE and (modal != null or confirm != null):
		get_viewport().set_input_as_handled()
		# (CUSTOM BUILD 0.3.1: the Art Studio and its painter take their own
		# keys first, in le_art_studio.gd _input)
		if confirm != null:
			_close_confirm()
		elif studio != null:
			_close_studio()
		else:
			_close_modal()
		return
	if model == null or modal != null or confirm != null:
		return
	if get_viewport().gui_get_focus_owner() != null:
		return
	get_viewport().set_input_as_handled()
	if event.pressed:
		_on_key(event)


func _zoom_center(factor: float) -> void:
	_set_game_view(false)
	var z := clampf(cam.zoom.x * factor, 0.25, 12.0)
	cam.zoom = Vector2(z, z)


# ---- CUSTOM BUILD: the game's camera in quick Play (right click) ----
# The game shows 320 x 180 of the level (1920 x 1080 at zoom 6), kept inside
# the camera area; this sets the editor's camera the same. The wheel, or
# stopping, goes back to the free view.

var _game_view := false


func _toggle_game_view() -> void:
	_set_game_view(not _game_view)


func _set_game_view(on: bool) -> void:
	_game_view = on
	if on and quick != null and is_instance_valid(quick):
		var z: float = get_viewport().get_visible_rect().size.x / 320.0
		cam.zoom = Vector2(z, z)
		_game_view_limits()
		return
	_game_view = false
	cam.limit_left = -10000000
	cam.limit_top = -10000000
	cam.limit_right = 10000000
	cam.limit_bottom = 10000000


# CUSTOM BUILD (0.3): the game camera's box is the camera room the knight is
# in (le_runtime.gd), kept up to date while playing (_quick_tick).
func _game_view_limits() -> void:
	if quick == null or not is_instance_valid(quick):
		return
	var cl = quick.get("camera_limits")
	var rt = quick.get_node_or_null("le_runtime")
	if rt != null:
		var rr = rt.get("room")
		if rr != null and is_instance_valid(rr) and rr is Control:
			cl = rr
	if cl is Control:
		cam.limit_left = int(cl.global_position.x)
		cam.limit_top = int(cl.global_position.y)
		cam.limit_right = int(cl.global_position.x + cl.size.x)
		cam.limit_bottom = int(cl.global_position.y + cl.size.y)


func _unhandled_input(event) -> void:
	if modal != null or confirm != null or model == null or quick != null:
		return
	if event is InputEventMouseButton:
		# A wheel tick at the end of a list, or a click another layer let through,
		# must not zoom or paint the level underneath a panel.
		if event.pressed and _mouse_over_ui():
			return
		_on_mouse_button(event)
	elif event is InputEventMouseMotion:
		_on_mouse_motion(event)


func _zoom(factor: float) -> void:
	var before := _mouse_world()
	var z := clampf(cam.zoom.x * factor, 0.25, 12.0)
	cam.zoom = Vector2(z, z)
	var vp := get_viewport()
	cam.position = before - (vp.get_mouse_position() - vp.get_visible_rect().size * 0.5) / z


func _on_mouse_button(ev) -> void:
	var pos := _mouse_world()
	match ev.button_index:
		MOUSE_BUTTON_WHEEL_UP:
			if ev.pressed:
				_zoom(1.15)
		MOUSE_BUTTON_WHEEL_DOWN:
			if ev.pressed:
				_zoom(1.0 / 1.15)
		MOUSE_BUTTON_MIDDLE:
			panning = ev.pressed
		MOUSE_BUTTON_LEFT:
			if ev.pressed:
				get_viewport().gui_release_focus()
				if Input.is_key_pressed(KEY_SPACE):
					panning = true
				elif drag == "":
					_left_down(pos, ev)
			else:
				panning = false
				_finish_drag()
		MOUSE_BUTTON_RIGHT:
			if ev.pressed:
				if drag == "":
					_right_down(pos, ev)
			else:
				_finish_drag()


func _select_click(pos: Vector2, shift: bool) -> void:
	# CUSTOM BUILD (0.3): a camera room's square handle (the middle of a
	# side) resizes that side; its tab or its edge picks it and moves it
	var rh := _room_handle_at(pos)
	if not rh.is_empty():
		if not (sel.size() == 1 and sel[0] == rh[0]):
			_set_sel([rh[0]])
		drag = "limits"
		drag_node = rh[0]
		drag_edge = str(rh[1])
		drag_limits = _room_rect(rh[0])
		return
	var rtab = _room_tab_at(pos)
	if rtab != null:
		if not (sel.size() == 1 and sel[0] == rtab):
			_set_sel([rtab])
		drag = "room"
		drag_node = rtab
		drag_start = pos
		drag_limits = _room_rect(rtab)
		return
	var bxh := _box_handle_at(pos)
	if not bxh.is_empty():
		_begin_box_drag(bxh)
		return
	# a teleporter's arrival box: select the teleporter and drag the box
	var arr = _arrival_at(pos)
	if arr != null:
		if not (sel.size() == 1 and sel[0] == arr):
			_set_sel([arr])
		drag = "arrival"
		drag_node = arr
		drag_old = arr.get("location")
		return
	var sl := _startline_handle_at(pos)
	if not sl.is_empty():
		_begin_startline_drag(sl)
		return
	var owh := _oneway_handle_at(pos)
	if not owh.is_empty():
		_begin_oneway_drag(owh)
		return
	var grip := _orbit_handle_at(pos)
	if not grip.is_empty():
		drag = "orbit"
		drag_node = grip[0]
		drag_axis = grip[1]
		# the start-offset handle steps with the mouse; remember where it began
		drag_old = [float(drag_node.get("phase_offset")), pos.x] if drag_axis == 2 else drag_node.get("distance")
		return
	# CUSTOM BUILD (0.3): any camera room's edge picks the room and moves it
	var re := _room_edge_at(pos)
	if not re.is_empty():
		if not (sel.size() == 1 and sel[0] == re[0]):
			_set_sel([re[0]])
		drag = "room"
		drag_node = re[0]
		drag_start = pos
		drag_limits = _room_rect(re[0])
		return
	var hit = _pick(pos)
	var tile = null
	if hit == null:
		tile = _tile_hit(pos)
	if hit == null and tile == null:
		if not shift and not (sel.is_empty() and tsel.is_empty()):
			_set_sel([])
		drag = "box"
		drag_start = pos
		return
	if shift:
		var s := sel.duplicate()
		var ts := tsel.duplicate()
		if hit != null:
			if s.has(hit):
				s.erase(hit)
			else:
				s.append(hit)
		elif ts.has(tile):
			ts.erase(tile)
		else:
			ts[tile] = true
		_set_sel(s, ts)
		return
	var already := false
	if hit != null:
		already = sel.has(hit)
	else:
		already = tsel.has(tile)
	if not already:
		if hit != null:
			_set_sel([hit])
		else:
			var one := {}
			one[tile] = true
			_set_sel([], one)
	_begin_move(pos)


func _left_down(pos: Vector2, ev) -> void:
	if pick_link_for != null:
		_finish_pick_link(pos)
		return
	if pick_photo:
		_finish_pick_photo(pos)
		return
	if pick_dest_for != null:
		_finish_pick_dest(pos)
		return
	match mode:
		Mode.SELECT:
			_select_click(pos, ev.shift_pressed)
		Mode.TERRAIN, Mode.TILE:
			if mode == Mode.TILE and ev.ctrl_pressed:
				_eyedrop(pos)
				return
			if (mode == Mode.TERRAIN and not terrain_picked) or (mode == Mode.TILE and brush_atlas == Vector2i(-1, -1)):
				_toast("Pick a block on the left first.", 1.5)
				return
			if not _start_paint():
				return
			var cell := _cell_in(_view_of(_pn), pos)
			# rectangle mode (T) fills the box you drag; Shift does the other one
			if ev.shift_pressed != rect_mode:
				drag = "rect_paint"
				drag_cell = cell
			else:
				drag = "paint"
				_begin_stroke()
				_last_cell = cell
				_brush_origin = cell
				_paint_cell(cell, false)
		Mode.PLACE:
			# spikes can be laid in a row by dragging, like blocks (one undo step)
			if spike_paint and _proto_is_spikes():
				drag = "spikepaint"
				_sp_last = pos
				_sp_start = pos
				_sp_placed = 0
				_sp_pts = []
				_begin_group()
			elif _proto_is_barrier():
				# CUSTOM BUILD: barriers are laid in a row by dragging, one
				# barrier per step (one undo step)
				drag = "barrierpaint"
				_stamp_keys = {}
				_begin_group()
				_bp_first = _snap_obj(pos, _ghost_rel(), _ghost_rel(false))
				_bp_last = Vector2i.ZERO
				_barrier_one(Vector2i.ZERO)
			elif place_proto != null and is_instance_valid(place_proto) and str(place_proto.scene_file_path).get_file().get_basename() == "spikes":
				drag = "stamp"
				_stamp_keys = {}
				_begin_group()
				_stamp_at(pos, false)
			elif _is_room(place_proto):
				_place_room(pos)    # CUSTOM BUILD (0.3)
			elif place_proto != null and is_instance_valid(place_proto) and place_proto.has_meta("le_spawn"):
				_place_spawn(pos)    # CUSTOM BUILD (0.2.6)
			else:
				_place_at(_snap_obj(pos, _ghost_rel(), _ghost_rel(false)))
		Mode.PRESET:
			_place_preset(pos)
		Mode.ERASE:
			_start_eraser(pos)


# Right button: erase. While painting terrain or tiles it erases on the layer
# being painted (Shift+drag clears a rectangle); everywhere else it rubs out
# whatever is under the cursor, blocks and objects alike.
func _right_down(pos: Vector2, ev) -> void:
	if pick_dest_for != null or pick_link_for != null or pick_photo:
		pick_dest_for = null
		pick_link_for = null
		pick_photo = false
		_toast("Cancelled.")
		return
	if mode == Mode.TERRAIN or mode == Mode.TILE:
		if not _start_paint():
			return
		var cell := _cell_in(_view_of(_pn), pos)
		if ev.shift_pressed != rect_mode:
			drag = "rect_erase"
			drag_cell = cell
		else:
			drag = "erase"
			# CUSTOM BUILD: objects go too, as with right-click anywhere else
			_begin_group()
			_begin_stroke()
			_erase_infos = []
			_last_cell = cell
			_paint_cell(cell, true)
			_erase_obj_at(pos)
		return
	_start_eraser(pos)


func _start_eraser(pos: Vector2) -> void:
	drag = "eraser"
	tsel = {}
	_begin_group()
	_begin_stroke()
	_erase_infos = []
	_erase_at(pos)


# The eraser button: on, then off again back to the tool you were using.
func _toggle_eraser() -> void:
	if mode == Mode.ERASE:
		_set_mode(prev_mode)
	else:
		_set_mode(Mode.ERASE)


# Eraser: removes the block under the cursor (whichever layer has one) and any
# object under it.
func _erase_at(pos: Vector2) -> void:
	var k = _tile_hit(pos)
	if k != null:
		_erase_tile(k[0], k[1], k[2])
	_erase_obj_at(pos)


func _erase_obj_at(pos: Vector2) -> void:
	var hit = _pick(pos)
	if hit != null and _deletable(hit):
		_erase_infos.append(_detach(hit))


# CUSTOM BUILD: a rectangle erased with blocks takes the objects whose middle
# is inside it as well.
func _erase_objs_in(r: Rect2) -> void:
	var infos := []
	for m in _pickables():
		if _still_here(m) and _deletable(m) and r.has_point(_rect_cached(m).get_center()):
			infos.append(_detach(m))
	if not infos.is_empty():
		_push_undo(_attach_all.bind(infos), _detach_all.bind(infos))
		_structure_changed()


func _begin_move(pos: Vector2) -> void:
	drag_orig = []
	for m in sel:
		if (m is Node2D or m is Control) and _view_of(m) != null:
			drag_orig.append([m, m.position])
	if drag_orig.is_empty() and tsel.is_empty():
		return
	drag = "move"
	drag_start = pos
	drag_delta = Vector2.ZERO
	if not drag_orig.is_empty():
		drag_ref = _view_of(drag_orig[0][0]).global_position
		drag_rel = _rel_rect(_view_of(drag_orig[0][0]))
		drag_rel_full = _rel_rect(_view_of(drag_orig[0][0]), false)
	else:
		drag_ref = Vector2(_grid_cell(pos)) * TILE
	# Blocks follow the cursor: once the drag really moves (see
	# _on_mouse_motion) they are taken off the map and drawn under the mouse
	# (_draw_overlay); _finish_drag puts them back and moves them. Not undoable
	# on its own; the move is.
	_lifted = []
	_lift_pending = not tsel.is_empty()
	# CUSTOM BUILD: a big selection is dragged as one box (see GHOST_MOVE_MIN)
	_ghost_move = drag_orig.size() + tsel.size() > GHOST_MOVE_MIN
	if _ghost_move:
		_lift_pending = false
		_ghost_box = _ghost_bounds()


# CUSTOM BUILD: dragging more than GHOST_MOVE_MIN objects and blocks together
# moved every object and drew every lifted block on every mouse movement,
# which crawled in big levels. Such a drag leaves everything where it is,
# shows only a box round the whole selection under the mouse, and moves it
# all in one go when the mouse is let go (same snapping, same single undo
# step). Smaller drags work as before.
const GHOST_MOVE_MIN := 300
var _ghost_move := false
var _ghost_box := Rect2()


func _ghost_bounds() -> Rect2:
	var out := Rect2()
	var first := true
	for e in drag_orig:
		var r := _rect_cached(e[0])
		out = r if first else out.merge(r)
		first = false
	if not tsel.is_empty():
		var tb := Rect2()
		var tok := false
		# the outline the selection drawing keeps for this many blocks, if it
		# is up to date
		if _tsel_box_ok and _tsel_box_gen == _geo_gen and is_same(_tsel_box_of, tsel) and _tsel_box_n == tsel.size():
			tb = _tsel_box
			tok = true
		else:
			for k in tsel:
				var btv = _view_of(k[0])
				if btv == null or btv.tile_set == null:
					continue
				var br := _cell_rect(btv, k[2])
				tb = tb.merge(br) if tok else br
				tok = true
		if tok:
			out = tb if first else out.merge(tb)
	return out


func _lift_tiles() -> void:
	_lifted = []
	for k in tsel:
		var tv = _view_of(k[0])
		if tv == null:
			continue
		var val := _tm_get(tv, k[1], k[2])
		if int(val[0]) < 0:
			continue
		_lifted.append([k[0], k[1], k[2], val])
		_tm_set(tv, k[1], k[2], -1, Vector2i(-1, -1), -1)


func _put_back_lifted() -> void:
	for e in _lifted:
		var tv = _view_of(e[0])
		if tv != null:
			var val: Array = e[3]
			_tm_set(tv, e[1], e[2], int(val[0]), val[1], int(val[2]))
	_lifted = []
	_lift_pending = false


# Puts the dragged objects where the drag has got to (the old body of the
# "move" drag in _on_mouse_motion, shared with a big drag's release).
func _move_dragged() -> void:
	for e in drag_orig:
		var m: Node = e[0]
		var p: Vector2 = e[1] + _local_delta(m, drag_delta)
		m.position = p
		var v = _view_of(m)
		if v != null:
			v.position = p


func _on_mouse_motion(ev) -> void:
	if panning:
		cam.position -= ev.relative / cam.zoom.x
		return
	var pos := _mouse_world()
	# CUSTOM BUILD: these drags reshape things as the mouse moves (see
	# _pickables). A move is drawn from the boxes it started with (_draw_sel_cached).
	if drag in ["boxsize", "arrival", "startline", "oneway", "orbit", "limits", "room"]:
		_geo_changed()
	match drag:
		"move":
			var raw := drag_ref + (pos - drag_start)
			if tsel.is_empty():
				drag_delta = _snap_obj(raw, drag_rel, drag_rel_full) - drag_ref
			else:
				# Blocks only sit on the tile grid, so a group with blocks moves by whole tiles.
				drag_delta = ((raw - drag_ref) / TILE).round() * TILE
				# lift the blocks only once they really move, so a plain click
				# on a block doesn't make it flicker
				if _lift_pending and drag_delta != Vector2.ZERO:
					_lift_pending = false
					_lift_tiles()
			# CUSTOM BUILD: a big drag only moves its box (moved on release)
			if not _ghost_move:
				_move_dragged()
		"paint", "erase":
			var tv = _view_of(_pn)
			if tv != null:
				var cell := _cell_in(tv, pos)
				if cell != _last_cell:
					_paint_line(_last_cell, cell, drag == "erase")
					_last_cell = cell
			if drag == "erase":
				_erase_obj_at(pos)
		"boxsize":
			_drag_box_to(pos)
		"stamp":
			_stamp_at(pos)
		"barrierpaint":
			_barrier_paint_to(pos)
		"spikepaint":
			_spike_paint_to(pos)
		"arrival":
			_drag_arrival_to(pos)
		"startline":
			_drag_startline_to(pos)
		"oneway":
			_drag_oneway_to(pos)
		"orbit":
			_drag_orbit_to(pos)
		"limits":
			_drag_limits_to(pos)
		"room":
			_drag_room_to(pos)
		"eraser":
			_erase_at(pos)


func _finish_drag() -> void:
	var kind := drag
	drag = ""
	# CUSTOM BUILD: a drag may have moved or resized things (see _pickables);
	# a box selection changes nothing
	if kind != "box":
		_geo_changed()
	var pos := _mouse_world()
	match kind:
		"move":
			# CUSTOM BUILD: a big drag moves everything only now, where its box was let go
			if _ghost_move:
				_ghost_move = false
				_move_dragged()
			var nodes := []
			var olds := []
			var news := []
			var moved := false
			for e in drag_orig:
				var m: Node = e[0]
				nodes.append(m)
				olds.append(e[1])
				news.append(m.position)
				if m.position != e[1]:
					moved = true
			drag_orig = []
			var dc := Vector2i((drag_delta / TILE).round())
			drag_delta = Vector2.ZERO
			_begin_group()
			if moved:
				_push_undo(_apply_many.bind(nodes, "position", olds, true), _apply_many.bind(nodes, "position", news, true))
				_after_move(nodes)
				_mark_dirty()
			# put the lifted blocks back where they were, then move them as one
			# undoable step
			_put_back_lifted()
			if not tsel.is_empty():
				_shift_tiles(dc)
			_end_group()
			_rebuild_inspector()
		"box":
			var box := Rect2(drag_start, pos - drag_start).abs()
			if box.size.x > 2.0 or box.size.y > 2.0:
				var s := []
				var ts := {}
				if Input.is_key_pressed(KEY_SHIFT):
					s = sel.duplicate()
					ts = tsel.duplicate()
				# CUSTOM BUILD: what is already in looked up in a set (s.has
				# searched the whole list for each object), boxes from the cache
				var in_s := {}
				for m in s:
					in_s[m] = true
				for m in _pickables():
					if in_s.has(m) or not _still_here(m):
						continue
					if box.intersects(_rect_cached(m)):
						s.append(m)
						in_s[m] = true
				ts.merge(_tiles_in(box))
				_set_sel(s, ts)
		"paint", "erase":
			_end_stroke()
			if kind == "erase":
				if not _erase_infos.is_empty():
					var infos := _erase_infos
					_erase_infos = []
					_push_undo(_attach_all.bind(infos), _detach_all.bind(infos))
					_structure_changed()
				_end_group()
		"rect_paint", "rect_erase":
			var tv = _view_of(_pn)
			if tv != null:
				var c1 := _cell_in(tv, pos)
				if kind == "rect_erase":
					_begin_group()
					_paint_rect(drag_cell, c1, true)
					_erase_objs_in(_cell_rect(tv, drag_cell).merge(_cell_rect(tv, c1)))
					_end_group()
				else:
					_paint_rect(drag_cell, c1, false)

		"boxsize":
			_finish_box_drag()
		"stamp", "barrierpaint":
			_end_group()
		"spikepaint":
			_finish_spike_paint(pos)
			_end_group()
		"arrival":
			_finish_arrival_drag()
		"startline":
			_finish_startline_drag()
		"oneway":
			_finish_oneway_drag()
		"orbit":
			var pn := drag_node
			drag_node = null
			var prop := "phase_offset" if drag_axis == 2 else "distance"
			var was = drag_old[0] if drag_axis == 2 else drag_old
			if pn != null and is_instance_valid(pn) and pn.get(prop) != was:
				_push_undo(_apply_many.bind([pn], prop, [was], true), _apply_many.bind([pn], prop, [pn.get(prop)], true))
				_mark_dirty()
			_rebuild_inspector()
		# CUSTOM BUILD (0.3): any camera room, resized or moved
		"limits", "room":
			_finish_room_drag()
		"eraser":
			_end_stroke()
			if not _erase_infos.is_empty():
				var infos := _erase_infos
				_erase_infos = []
				_push_undo(_attach_all.bind(infos), _detach_all.bind(infos))
				_structure_changed()
			_end_group()
			_rebuild_inspector()


func _nudge(d: Vector2) -> void:
	if sel.is_empty() and tsel.is_empty():
		return
	var step := d
	if not tsel.is_empty():
		step = d.sign() * TILE
	# CUSTOM BUILD (0.3): a camera room moves by whole blocks, with its walls,
	# and not onto another room
	if sel.size() == 1 and tsel.is_empty() and _is_room(sel[0]):
		var rr := _room_rect(sel[0])
		_change_room_rect(sel[0], Rect2(rr.position + d.sign() * TILE, rr.size))
		_rebuild_inspector()
		return
	_begin_group()
	var nodes := []
	var news := []
	for m in sel:
		if _is_room(m):
			continue
		if m is Node2D or m is Control:
			nodes.append(m)
			news.append(m.position + _local_delta(m, step))
	if not nodes.is_empty():
		_change_many(nodes, "position", news, true)
	if not tsel.is_empty():
		_shift_tiles(Vector2i(step / TILE))
	_end_group()


func _cancel_picks() -> bool:
	if pick_dest_for == null and pick_link_for == null and not pick_photo:
		return false
	pick_dest_for = null
	pick_link_for = null
	pick_photo = false
	_toast("Cancelled.")
	return true


# G: the next grid snap size, round and round.
# Tab: the next object, block or preset in the open list (Shift+Tab: the one
# before). Starts at the first one when nothing is picked. Not for single tiles.
func _tab_list(back: bool) -> void:
	var il: ItemList = null
	match mode:
		Mode.PLACE:
			il = palette_ui
		Mode.TERRAIN:
			il = terrain_ui
		Mode.PRESET:
			il = preset_ui
		_:
			return
	if il == null or il.item_count == 0:
		return
	var cur := -1
	var picked := il.get_selected_items()
	if not picked.is_empty() and (mode != Mode.TERRAIN or terrain_picked):
		cur = picked[0]
	var nxt := 0
	if cur >= 0:
		nxt = posmod(cur + (-1 if back else 1), il.item_count)
	elif back:
		nxt = il.item_count - 1
	il.select(nxt)
	il.ensure_current_is_visible()
	match mode:
		Mode.PLACE:
			_on_palette_clicked(nxt, Vector2.ZERO, MOUSE_BUTTON_LEFT)
		Mode.TERRAIN:
			_on_terrain_clicked(nxt, Vector2.ZERO, MOUSE_BUTTON_LEFT)
		Mode.PRESET:
			_on_preset_clicked(nxt, Vector2.ZERO, MOUSE_BUTTON_LEFT)


func _cycle_snap() -> void:
	var i := (_snap_index() + 1) % SNAPS.size()
	_set_snap(float(SNAPS[i]))
	if snap_opt != null:
		snap_opt.select(i)
	_toast("Grid snap: %s px" % _snap_text(snap), 1.2)


# The grid snap is remembered between visits (your editor settings, not the
# level's).
func _load_snap() -> void:
	var s := float(_setting("snap", 8.0))
	for v in SNAPS:
		if is_equal_approx(float(v), s):
			snap = float(v)


func _set_snap(s: float) -> void:
	snap = s
	_set_setting("snap", s)


func _snap_index() -> int:
	for i in SNAPS.size():
		if is_equal_approx(float(SNAPS[i]), snap):
			return i
	return 0


func _snap_text(s: float) -> String:
	return str(int(s)) if is_equal_approx(s, roundf(s)) else str(s)


# B: swap the paint between a block and the background that goes with it
# (Dirt <-> Dirt background). Opens Terrain on the right tab. Does nothing when
# there is no matching one.
# CUSTOM BUILD: B always flips between the Blocks and Background tabs (from
# the Slope tab too), carrying the picked style over when it has a match;
# with no match (or nothing picked) it just opens the other tab.
func _swap_block_background() -> void:
	var to_bg := terrain_tab != 1
	var found := -1
	if terrain_picked and terrain_idx >= 0 and terrain_idx < terrain_list.size():
		var cur = terrain_list[terrain_idx]
		for i in terrain_list.size():
			var tr = terrain_list[i]
			if str(tr[2]) == str(cur[2]) and bool(tr[3]) == to_bg:
				found = i
	if mode != Mode.TERRAIN:
		_set_mode(Mode.TERRAIN)
	if found >= 0:
		terrain_idx = found
		terrain_picked = true
	else:
		terrain_picked = false
	_set_terrain_tab(1 if to_bg else 0)
	atlas_ctl.queue_redraw()


func _on_key(ev) -> void:
	var ctrl: bool = ev.ctrl_pressed
	# CUSTOM BUILD: arrows move by the grid snap (Shift: a whole block)
	var step := TILE if ev.shift_pressed else snap
	match ev.keycode:
		KEY_Z:
			if ctrl and ev.shift_pressed:
				_redo()
			elif ctrl:
				_undo()
		KEY_Y:
			if ctrl:
				_redo()
		KEY_S:
			if ctrl and not ev.echo:
				_save_pressed()
		KEY_X:
			if ev.echo:
				return
			if ctrl:
				# CUSTOM BUILD: cut = copy, then delete
				if _copy_sel():
					_delete_sel()
					_toast("Cut. Ctrl+V to paste.", 1.5)
			else:
				_toggle_slope()
		KEY_P:
			if not ev.echo and not ctrl:
				_toggle_spike_paint()
		KEY_K:
			if not ev.echo and not ctrl:
				_toggle_slope_snap()
		KEY_N:
			# CUSTOM BUILD (0.3.1): hidden walls; Shift+N (0.3.2) hides them
			if not ev.echo and not ctrl and ev.shift_pressed:
				_toggle_hidden_shown()
			elif not ev.echo and not ctrl:
				_toggle_hidden_mode()
		KEY_C:
			if ctrl and not ev.echo and _copy_sel():
				_toast("Copied. Ctrl+V to paste.", 1.5)
			elif not ctrl and not ev.echo:
				# CUSTOM BUILD: clear the quick Play trail from the screen
				_trail_clear()
				_toast("Trail cleared", 1.0)
		KEY_M:
			if not ev.echo and not ctrl:
				_open_in_menu()
		KEY_V:
			if ev.echo:
				return
			if ctrl:
				_paste()
			elif mode == Mode.TILE:
				brush_xform ^= FLIP_V
		KEY_D:
			if ctrl and not ev.echo:
				_copy_and_paste()
		KEY_DELETE, KEY_BACKSPACE:
			if not ev.echo:
				_delete_sel()
		KEY_ESCAPE:
			if ev.echo:
				return
			if _cancel_picks():
				return
			if mode != Mode.SELECT:
				_set_mode(Mode.SELECT)
			elif not (sel.is_empty() and tsel.is_empty()):
				_set_sel([])
		KEY_1:
			_art_panel = false
			_set_mode(Mode.SELECT)
		KEY_2:
			_art_panel = false
			if mode != Mode.TILE:
				_set_mode(Mode.TERRAIN)
		KEY_3:
			_art_panel = false
			_set_mode(Mode.PLACE)
		KEY_4:
			_art_panel = false
			_paste_box = -1
			_set_mode(Mode.PRESET)
		KEY_5:
			_on_mode_btn(4)    # CUSTOM BUILD (0.3): Art
		KEY_H:
			if not ev.echo and not ctrl:
				_toggle_hitboxes()
		KEY_T:
			if not ev.echo and not ctrl:
				_toggle_rect_mode()
		KEY_TAB:
			if not ctrl:
				_tab_list(ev.shift_pressed)
		KEY_G:
			if not ev.echo and not ctrl:
				_cycle_snap()
		KEY_B:
			if not ev.echo and not ctrl:
				_swap_block_background()
		KEY_R:
			if ev.echo or ctrl:
				return
			if mode == Mode.TILE:
				_rotate_brush()
			elif mode == Mode.TERRAIN and slope_mode:
				slope_rot = (slope_rot + 1) % 4
			elif mode == Mode.PLACE:
				if place_proto != null and is_instance_valid(place_proto) and place_proto is Node2D and _rot_kind(place_proto) != "none":
					place_proto.rotation = _next_turn(place_proto, place_proto.rotation)
					_rebuild_inspector()
			elif mode == Mode.PRESET:
				_preset_turn()
			elif mode == Mode.SELECT:
				_rotate_sel()
		KEY_F:
			if ev.echo or ctrl:
				return
			if mode == Mode.TILE:
				brush_xform ^= FLIP_H
			elif mode == Mode.PRESET:
				_preset_mirror()
		KEY_I:
			if not ev.echo and not tile_targets.is_empty():
				_eyedrop(_mouse_world())
		KEY_F5, KEY_QUOTELEFT:
			if not ev.echo:
				_quick_play()
		KEY_F6:
			if not ev.echo:
				_play_pressed()
		KEY_LEFT:
			_nudge(Vector2(-step, 0))
		KEY_RIGHT:
			_nudge(Vector2(step, 0))
		KEY_UP:
			_nudge(Vector2(0, -step))
		KEY_DOWN:
			_nudge(Vector2(0, step))


# ---- levers and the doors they work ----
#
# A lever keeps its links on itself as metadata, which the level file saves:
# "le_doors" (paths from the level root) and "le_toggle" (can be pressed
# again). LevelBase._le_lever_pressed() reads them when the level is played.

func _door_paths(lv) -> Array:
	var raw = lv.get_meta("le_doors", [])
	if raw is Array:
		return raw
	return []


# The linked objects that still exist.
func _linked(lv) -> Array:
	var out := []
	for p in _door_paths(lv):
		var d = model.get_node_or_null(NodePath(str(p)))
		if d != null:
			out.append(d)
	return out


func _set_links(lv, paths: Array) -> void:
	if not is_instance_valid(lv):
		return
	lv.set_meta("le_doors", paths.duplicate())
	_specials_stale = true
	if lv != place_proto:
		_mark_dirty()
	_rebuild_inspector()


func _change_links(lv, paths: Array) -> void:
	var old := _door_paths(lv).duplicate()
	_set_links(lv, paths)
	if lv != place_proto:
		_push_undo(_set_links.bind(lv, old), _set_links.bind(lv, paths.duplicate()))


func _start_pick_link(lv: Node) -> void:
	pick_link_for = lv
	_toast("Click the door this lever should open. Esc cancels.", 8.0)


func _finish_pick_link(pos: Vector2) -> void:
	var lv := pick_link_for
	pick_link_for = null
	if lv == null or not is_instance_valid(lv):
		return
	var d = _pick(pos)
	if d == null or d == lv:
		_toast("Nothing there to link. Click directly on a door.")
		return
	if _base_of(d) != "door":
		_toast("Levers only open doors. Click a door.")
		return
	var path := str(model.get_path_to(d))
	var paths := _door_paths(lv).duplicate()
	if paths.has(path):
		_toast("Already linked.")
		return
	paths.append(path)
	_change_links(lv, paths)
	_toast("Linked to %s." % _nice_name(d))


func _unlink(lv, path: String) -> void:
	var paths := _door_paths(lv).duplicate()
	paths.erase(path)
	_change_links(lv, paths)


func _set_lever_toggle(on: bool, lv) -> void:
	if is_instance_valid(lv):
		lv.set_meta("le_toggle", on)
		if lv != place_proto:
			_mark_dirty()


func _lever_rows(lv: Node) -> void:
	insp.add_child(HSeparator.new())
	insp.add_child(_lbl("Works these doors"))
	var paths := _door_paths(lv)
	if paths.is_empty():
		insp.add_child(_hint("Not linked to anything yet, so pressing it does nothing."))
	for p in paths:
		var path := str(p)
		var d = model.get_node_or_null(NodePath(path))
		var hb := HBoxContainer.new()
		var name_btn := _btn(_nice_name(d) if d != null else "(deleted)", _on_outliner_pick.bind(d), "Show this door")
		name_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		name_btn.disabled = d == null or lv == place_proto
		hb.add_child(name_btn)
		hb.add_child(_btn("Unlink", _unlink.bind(lv, path)))
		insp.add_child(hb)
	insp.add_child(_btn("Link a door: click it in the level...", _start_pick_link.bind(lv)))
	_row("Can be pressed again", _toggle(bool(lv.get_meta("le_toggle", true)), _set_lever_toggle.bind(lv)))


# ---- teleporter destinations ----

func _start_pick_dest(n: Node) -> void:
	pick_dest_for = n
	_toast("Click the square the teleporter should send the player to. Esc cancels.", 8.0)


func _finish_pick_dest(pos: Vector2) -> void:
	var n := pick_dest_for
	pick_dest_for = null
	if n == null or not is_instance_valid(n):
		return
	# The player's origin is at their feet: bottom-middle of the clicked square.
	var c := _grid_cell(pos)
	var dest := Vector2(c.x * TILE + TILE * 0.5, (c.y + 1) * TILE)
	_set_prop(n, "location", "pos:%d,%d" % [int(dest.x), int(dest.y)])
	_rebuild_inspector()
	_toast("Destination set.")


# The arrival box of a teleporter that sends the player somewhere in this
# level: the square the knight lands on (its feet at the bottom middle).
func _arrival_rect(dest: Vector2) -> Rect2:
	return Rect2(dest + Vector2(-6, -16), Vector2(12, 16))


# The teleporter whose (shown) arrival box is under the cursor, or null.
func _arrival_at(pos: Vector2) -> Variant:
	for tp in _teleporters:
		if not is_instance_valid(tp) or tp.get_parent() == null or not bool(tp.get_meta("le_show_dest", true)):
			continue
		var dest = _dest_of(tp)
		if dest != null and _arrival_rect(dest).grow(2.0 / cam.zoom.x).has_point(pos):
			return tp
	return null


# Dragging an arrival box moves it square by square, like placing it.
func _drag_arrival_to(pos: Vector2) -> void:
	if drag_node == null or not is_instance_valid(drag_node):
		return
	var c := _grid_cell(pos)
	var dest := Vector2(c.x * TILE + TILE * 0.5, (c.y + 1) * TILE)
	drag_node.set("location", "pos:%d,%d" % [int(dest.x), int(dest.y)])


func _finish_arrival_drag() -> void:
	var tp = drag_node
	drag_node = null
	if tp == null or not is_instance_valid(tp) or tp.get("location") == drag_old:
		return
	_push_undo(_apply_many.bind([tp], "location", [drag_old], true), _apply_many.bind([tp], "location", [tp.get("location")], true))
	_mark_dirty()
	_rebuild_inspector()


func _dest_of(n) -> Variant:
	var loc = n.get("location")
	if loc is String and loc.begins_with("pos:"):
		var parts: PackedStringArray = loc.substr(4).split(",")
		if parts.size() >= 2:
			return Vector2(float(parts[0]), float(parts[1]))
	return null


# =====================================================================
# overlay
# =====================================================================

func _draw_overlay() -> void:
	if quick != null:
		# Quick Play: barriers and gravity changers stay visible, so you can see
		# where the walls and gravity changes are.
		if is_instance_valid(quick):
			var qw := 1.0 / cam.zoom.x
			for c in _quick_boxes:
				if not is_instance_valid(c):
					continue
				var cs = c.get_node_or_null("CollisionShape2D")
				if cs is CollisionShape2D and cs.shape is RectangleShape2D:
					var bs: Vector2 = cs.shape.size
					var br := Rect2(c.global_position - bs * 0.5, bs)
					if c.has_meta("le_barrier"):
						_draw_barrier(br, qw, bool(c.get_meta("le_block", false)))
					elif _is_dark(c):
						_draw_dark_box(br, c, qw)
					else:
						_draw_grav_box(br, c, qw)
			# CUSTOM BUILD: the start line, as in the editor
			if _quick_line.size() == 5:
				_draw_start_line(_quick_line[0], _quick_line[1], qw)
			if _show_hitboxes:
				_draw_tile_hitboxes(_quick_tms, qw)
				_draw_hitboxes(_quick_hits, qw)
		return
	var z := cam.zoom.x
	var w := 1.0 / z
	var vs := get_viewport().get_visible_rect().size / z
	var tl := cam.position - vs * 0.5
	if z >= 1.5:
		var line := Color(1, 1, 1, 0.06)
		var x := floorf(tl.x / TILE) * TILE
		while x < tl.x + vs.x:
			overlay.draw_line(Vector2(x, tl.y), Vector2(x, tl.y + vs.y), line, w)
			x += TILE
		var y := floorf(tl.y / TILE) * TILE
		while y < tl.y + vs.y:
			overlay.draw_line(Vector2(tl.x, y), Vector2(tl.x + vs.x, y), line, w)
			y += TILE
	if model == null:
		return
	_draw_hidden_marks(w)    # CUSTOM BUILD (0.3.1): hidden walls, hatched
	var cyan := Color(0.2, 0.9, 1)
	# camera area, with a handle on each edge
	# CUSTOM BUILD (0.3): every camera room, each with a numbered tab
	var all_rooms := _rooms()
	var yel := Color(1, 0.85, 0.2, 0.9)
	for ri in all_rooms.size():
		var room = all_rooms[ri]
		var cr := _room_rect(room)
		overlay.draw_rect(cr, yel, false, w * 2.0)
		var hs := Vector2(10, 10) * w
		var mid := cr.get_center()
		for hp in [Vector2(cr.position.x, mid.y), Vector2(cr.end.x, mid.y), Vector2(mid.x, cr.position.y), Vector2(mid.x, cr.end.y)]:
			overlay.draw_rect(Rect2(hp - hs * 0.5, hs), yel)
		_draw_room_tab(room, ri + 1, all_rooms.size(), w)
	if _room_flash_t > 0.0:
		overlay.draw_rect(_room_flash, Color(1, 0.2, 0.2, 0.15 * minf(1.0, _room_flash_t)))
		overlay.draw_rect(_room_flash, Color(1, 0.25, 0.25, minf(1.0, _room_flash_t)), false, w * 3.0)
	# gravity changers: tinted boxes, labelled with what they switch to
	for gz in _gravs:
		if not is_instance_valid(gz) or gz.get_parent() == null or _view_of(gz) == null:
			continue
		_draw_grav_box(_rect_of_barrier(gz), gz, w)
	# CUSTOM BUILD (0.3): darkness boxes
	for dz in _darks:
		if not is_instance_valid(dz) or dz.get_parent() == null or _view_of(dz) == null:
			continue
		_draw_dark_box(_rect_of_barrier(dz), dz, w)
	# barriers: invisible in the game, striped here
	for b in _barriers:
		if not is_instance_valid(b) or b.get_parent() == null or _view_of(b) == null:
			continue
		_draw_barrier(_rect_of_barrier(b), w, bool(b.get_meta("le_block", false)))
	if _show_hitboxes and mode == Mode.PLACE and ghost != null and is_instance_valid(ghost) and place_proto != null:
		# CUSTOM BUILD: the outline being placed shows its hitbox too
		var gb := _base_of(place_proto)
		if HIT_COLORS.has(gb):
			_draw_hitboxes([[ghost, gb]], w)
	if _show_hitboxes:
		var tvs := []
		for t in tile_targets:
			var tv = _view_of(t["node"])
			if tv != null and not tvs.has(tv):
				tvs.append(tv)
		_draw_tile_hitboxes(tvs, w)
		_draw_hitboxes(_editor_hitbox_targets(), w)
	# the camera area's line again, over the side barriers that share its edge,
	# so it's clear which edge drags the camera area
	for room in all_rooms:
		overlay.draw_rect(_room_rect(room), Color(1, 0.85, 0.2, 0.95), false, w * 2.0)
		if sel.has(room):
			overlay.draw_rect(_room_rect(room).grow(3.0 * w), Color(0.2, 0.9, 1, 0.9), false, w * 2.0)
	# start line: the timer starts when the player crosses it
	for sz in _start_zones:
		if not is_instance_valid(sz) or sz.get_parent() == null:
			continue
		var ln := _start_line(sz)
		if ln.size() == 5:
			_draw_start_line(ln[0], ln[1], w)
			if mode == Mode.SELECT:
				var gc := Color(0.35, 1, 0.45, 0.95)
				var hsz := Vector2(8, 8) * w
				for he in [ln[0], ln[1]]:
					overlay.draw_rect(Rect2(he - hsz * 0.5, hsz), gc)
	# CUSTOM BUILD: a selected one-way platform has a handle at each end
	if mode == Mode.SELECT and sel.size() == 1 and _is_oneway(sel[0]):
		var oc := Color(1, 0.6, 0.2, 0.95)
		var osz := Vector2(8, 8) * w
		for oe in _oneway_ends(sel[0]):
			overlay.draw_rect(Rect2(oe - osz * 0.5, osz), oc)
	# CUSTOM BUILD: blocks the edge check found wrong, for a few seconds
	if _bad_t > 0.0:
		for br in _bad_blocks:
			overlay.draw_rect(br, Color(1, 0.2, 0.2, 0.9), false, w * 2.0)
	# CUSTOM BUILD: a spike paint stroke in progress
	if drag == "spikepaint":
		_draw_spike_stroke()
	# teleporters that send the player somewhere in this level

	for tp in _teleporters:
		if not is_instance_valid(tp) or tp.get_parent() == null or not bool(tp.get_meta("le_show_dest", true)):
			continue
		var dest = _dest_of(tp)
		var tpv = _view_of(tp)
		if dest != null and tpv is Node2D:
			var pc := Color(1, 0.4, 1, 0.9)
			overlay.draw_dashed_line(tpv.global_position, dest, pc, w * 2.0, 6.0)
			var arect := _arrival_rect(dest)
			if sel.has(tp):
				overlay.draw_rect(arect, Color(pc.r, pc.g, pc.b, 0.25))
			overlay.draw_rect(arect, pc, false, w * 2.0)
	# levers: a line to each door they work
	for lv in _levers:
		if not is_instance_valid(lv) or lv.get_parent() == null:
			continue
		var lvv = _view_of(lv)
		if not (lvv is Node2D):
			continue
		var oc := Color(1, 0.65, 0.15, 0.9)
		for d in _linked(lv):
			if _view_of(d) != null:
				var dr := _rect_of(d)
				overlay.draw_dashed_line(lvv.global_position + Vector2(0, -8), dr.get_center(), oc, w * 2.0, 5.0)
				overlay.draw_rect(dr.grow(1.0), oc, false, w * 2.0)
	# thumbnail photo spot, while the level settings are open
	var photo = _photo_center()
	# shown only by its switch in Level settings, whatever is selected
	if photo != null and not pick_photo and bool(model.get_meta("le_photo_shown", false)):
		var pr := Rect2(photo - Thumbs.SHOT_SIZE * 0.5, Thumbs.SHOT_SIZE)
		overlay.draw_rect(pr, Color(0.6, 0.85, 1, 0.6), false, w * 2.0)
		_draw_label(pr.position + Vector2(4, 3) * w, "PHOTO", Color(0.6, 0.85, 1, 0.9), 15)
	# selection
	var shift := Vector2.ZERO
	# CUSTOM BUILD: a big drag leaves the selection drawn where it is
	if drag == "move" and not _ghost_move:
		shift = drag_delta
	# CUSTOM BUILD: a big selection is drawn from boxes kept between frames
	# (_draw_sel_cached); a small one as before, worked out every frame
	if sel.size() > SEL_CACHE_MIN and _hold_nodes.is_empty() and (drag == "" or drag == "move" or drag == "box"):
		_draw_sel_cached(cyan, w)
	else:
		for m in sel:
			if not is_instance_valid(m) or _view_of(m) == null:
				continue
			_draw_sel_box(m, cyan, w)
			if _movers.has(m):
				_draw_path(m, w, true)
	# blocks being dragged: lifted off the map, drawn under the cursor
	for e in _lifted:
		var ltv = _view_of(e[0])
		if ltv == null or ltv.tile_set == null:
			continue
		var val: Array = e[3]
		if not ltv.tile_set.has_source(int(val[0])):
			continue
		var lsrc = ltv.tile_set.get_source(int(val[0]))
		if lsrc is TileSetAtlasSource and lsrc.texture != null and lsrc.has_tile(val[1]):
			var lr := _cell_rect(ltv, e[2])
			lr.position += shift
			_draw_tile(lsrc.texture, lr, Rect2(lsrc.get_tile_texture_region(val[1])), int(val[2]), Color(1, 1, 1, 1))
	if not _lifted.is_empty():
		_draw_hidden_marks(w, true)    # their hidden wall marks, over them
	if tsel.size() > 4000:
		# CUSTOM BUILD: this many blocks are drawn as their outline only (as
		# before), and the outline is worked out once per selection, not every
		# frame
		if not (_tsel_box_gen == _geo_gen and is_same(_tsel_box_of, tsel) and _tsel_box_n == tsel.size()):
			_tsel_box_of = tsel
			_tsel_box_n = tsel.size()
			_tsel_box_gen = _geo_gen
			_tsel_box_ok = false
			for k in tsel:
				var btv = _view_of(k[0])
				if btv == null or btv.tile_set == null:
					continue
				var br := _cell_rect(btv, k[2])
				if _tsel_box_ok:
					_tsel_box = _tsel_box.merge(br)
				else:
					_tsel_box = br
					_tsel_box_ok = true
		if _tsel_box_ok:
			overlay.draw_rect(Rect2(_tsel_box.position + shift, _tsel_box.size).grow(1.0), cyan, false, w * 2.0)
	elif not tsel.is_empty():
		var fill := Color(0.2, 0.9, 1, 0.28)
		var whole := Rect2()
		var first := true
		for k in tsel:
			var ktv = _view_of(k[0])
			if ktv == null or ktv.tile_set == null:
				continue
			var kr := _cell_rect(ktv, k[2])
			kr.position += shift
			if tsel.size() <= 4000:
				overlay.draw_rect(kr, fill)
			if first:
				whole = kr
				first = false
			else:
				whole = whole.merge(kr)
		if not first:
			overlay.draw_rect(whole.grow(1.0), cyan, false, w * 2.0)
	# CUSTOM BUILD: a big drag shows only its box, where it would land
	if drag == "move" and _ghost_move:
		var gb := Rect2(_ghost_box.position + drag_delta, _ghost_box.size).grow(1.0)
		overlay.draw_rect(gb, Color(0.2, 0.9, 1, 0.18))
		overlay.draw_rect(gb, Color(0.2, 0.9, 1, 0.95), false, w * 3.0)
	var mp := _mouse_world()
	if drag == "box":
		overlay.draw_rect(Rect2(drag_start, mp - drag_start).abs(), Color(0.2, 0.9, 1, 0.8), false, w)
	var over_ui: bool = drag == "" and _mouse_over_ui()
	if over_ui:
		return
	var here := Rect2(Vector2(_grid_cell(mp)) * TILE, Vector2(TILE, TILE))
	if pick_link_for != null:
		var aim = _pick(mp)
		if aim != null and aim != pick_link_for and _base_of(aim) == "door":
			overlay.draw_rect(_rect_of(aim).grow(2.0), Color(1, 0.65, 0.15), false, w * 3.0)
	elif pick_dest_for != null:
		overlay.draw_rect(here, Color(1, 0.4, 1), false, w * 3.0)
	elif pick_photo:
		var shot := Rect2(mp.round() - Thumbs.SHOT_SIZE * 0.5, Thumbs.SHOT_SIZE)
		overlay.draw_rect(shot, Color(0.6, 0.85, 1, 0.12))
		overlay.draw_rect(shot, Color(0.6, 0.85, 1, 0.95), false, w * 2.0)
	elif mode == Mode.TILE or mode == Mode.TERRAIN:
		_draw_brush(mp, w)
	elif mode == Mode.ERASE:
		overlay.draw_rect(here, Color(1, 0.3, 0.3, 0.9), false, w * 2.0)
	elif mode == Mode.PRESET and preset.has("root"):
		_draw_preset(_preset_origin(mp), w, cyan)
	elif mode == Mode.PLACE and _is_room(place_proto):
		# CUSTOM BUILD (0.3): where a new camera room would go; red if it would overlap
		var nsz: Vector2 = place_proto.size
		var nr := Rect2(_snap_to(mp - nsz * 0.5, TILE), nsz)
		var ok := _room_overlap(nr, null) == null
		var nc := Color(1, 0.85, 0.2) if ok else Color(1, 0.3, 0.3)
		overlay.draw_rect(nr, Color(nc.r, nc.g, nc.b, 0.08))
		overlay.draw_rect(nr, Color(nc.r, nc.g, nc.b, 0.8), false, w * 2.0)
		_draw_label(nr.position + Vector2(4, 3) * w, "NEW ROOM" if ok else "OVERLAPS A ROOM", nc, 14)
	elif mode == Mode.PLACE and place_proto != null and is_instance_valid(place_proto) and ghost is Node2D:
		if place_proto.has_meta("le_barrier"):
			var bs := _barrier_size(place_proto)
			_draw_barrier(Rect2(ghost.global_position - bs * 0.5, bs), w, bool(place_proto.get_meta("le_block", false)))
		elif _is_grav(place_proto):
			var gs := _barrier_size(place_proto)
			_draw_grav_box(Rect2(ghost.global_position - gs * 0.5, gs), place_proto, w)
		elif _is_dark(place_proto):
			var ds := _barrier_size(place_proto)
			_draw_dark_box(Rect2(ghost.global_position - ds * 0.5, ds), place_proto, w)
		elif _moves(place_proto):
			_draw_orbit(_path_center(place_proto), place_proto, w, false)


# ---- hitboxes (H) ----
#
# The shapes that hurt, bounce or refill: spikes (red; also the spikes on
# spike platforms), springs (green), air recovery orbs (blue), and the knight's
# body, stomp and hurt boxes (yellow).

const HIT_COLORS := {"spikes": Color(1, 0.3, 0.3), "spring": Color(0.4, 1, 0.45),
	"air_recovery": Color(0.4, 0.8, 1), "player": Color(1, 0.9, 0.2)}


# [node, kind] for everything whose hitboxes are shown. `root` is the level
# (the editor's preview, or the level running in quick Play).
func _hitbox_targets(root: Node, player) -> Array:
	var out := []
	if player != null and is_instance_valid(player):
		out.append([player, "player"])
	for n in root.find_children("*", "", true, false):
		var base := str(n.scene_file_path).get_file().get_basename()
		if base == "spikes" or base == "spring" or base == "air_recovery":
			out.append([n, base])
	return out


# Moving platforms: run the loop the other way (moving_platform.gd reads it).
func _set_reverse(on: bool, n) -> void:
	if not is_instance_valid(n):
		return
	var old := bool(n.get_meta("le_reverse", false))
	if old == on:
		return
	_apply_reverse(n, on)
	if n != place_proto:
		_push_undo(_apply_reverse.bind(n, old), _apply_reverse.bind(n, on))


# CUSTOM BUILD: spikes on a moving platform's faces (meta le_spike_faces: an
# Array of "1", "2", "s"; the spikes come from Thumbs.add_face_spikes, in the
# view here and on the real platform in the game).
func _spike_face_rows(n) -> void:
	var faces: Dictionary = Thumbs.SPIKE_FACES[_base_of(n)]
	var on = n.get_meta("le_spike_faces", [])
	for f in ["1", "2", "s"]:
		if faces.has(f):
			_row("Spikes on slope" if f == "s" else "Spikes on side " + f,
				_toggle(on is Array and on.has(f), _set_spike_face.bind(n, f)))


func _set_spike_face(on: bool, n, face: String) -> void:
	if not is_instance_valid(n):
		return
	var cur = n.get_meta("le_spike_faces", [])
	var old: Array = (cur as Array).duplicate() if cur is Array else []
	var now := old.duplicate()
	if on and not now.has(face):
		now.append(face)
	elif not on:
		now.erase(face)
	if now == old:
		return
	_apply_spike_faces(n, now)
	if n != place_proto:
		_push_undo(_apply_spike_faces.bind(n, old), _apply_spike_faces.bind(n, now))


func _apply_spike_faces(n, faces: Array) -> void:
	if not is_instance_valid(n):
		return
	if faces.is_empty():
		if n.has_meta("le_spike_faces"):
			n.remove_meta("le_spike_faces")
	else:
		n.set_meta("le_spike_faces", faces.duplicate())
	if n == place_proto:
		_make_ghost()
	else:
		_refresh_view(n)
		_mark_dirty()


func _apply_reverse(n, on: bool) -> void:
	if not is_instance_valid(n):
		return
	n.set_meta("le_reverse", on)
	if n != place_proto:
		_mark_dirty()


# Mod build: springs. On (the default) a sideways launch lifts max speed to
# the launch speed; off (meta le_no_speed) the extra speed fades in the air.
func _set_spring_speed(on: bool, n) -> void:
	if not is_instance_valid(n):
		return
	var old := not bool(n.get_meta("le_no_speed", false))
	if old == on:
		return
	_apply_spring_speed(n, on)
	if n != place_proto:
		_push_undo(_apply_spring_speed.bind(n, old), _apply_spring_speed.bind(n, on))


func _apply_spring_speed(n, on: bool) -> void:
	if not is_instance_valid(n):
		return
	if on:
		if n.has_meta("le_no_speed"):
			n.remove_meta("le_no_speed")
	else:
		n.set_meta("le_no_speed", true)
	if n != place_proto:
		_mark_dirty()


# T / the button in the terrain panel: how dragging paints blocks.
func _toggle_rect_mode() -> void:
	rect_mode = not rect_mode
	_show_rect_mode()
	_toast("Drag fills a rectangle" if rect_mode else "Drag paints a trail", 1.2)


func _show_rect_mode() -> void:
	if rect_btn == null:
		return
	rect_btn.text = "Drag: fill rectangle (T)" if rect_mode else "Drag: paint trail (T)"
	_paint(rect_btn, BLUE if rect_mode else SLATE)


func _toggle_hitboxes() -> void:
	_show_hitboxes = not _show_hitboxes
	_toast("Hitboxes shown" if _show_hitboxes else "Hitboxes hidden", 1.0)
	overlay.queue_redraw()
	trail_line.queue_redraw()
	trail_band_draw.queue_redraw()


# ---- CUSTOM BUILD: block hitboxes (H) ----
#
# The collision shape of every block on screen, outlined, so you can see
# where a block can be touched (a spike on a block doesn't reach its edges).
# Turned and flipped blocks are drawn turned and flipped. Nothing is drawn
# when so far out that there would be too many.

const BLOCK_HIT_COLOR := Color(0.75, 0.88, 1.0, 0.85)

func _draw_tile_hitboxes(tms: Array, w: float) -> void:
	var vs := get_viewport().get_visible_rect().size / cam.zoom.x
	var vr := Rect2(cam.position - vs * 0.5, vs)
	for tm in tms:
		if not is_instance_valid(tm) or not tm.is_inside_tree() or tm.tile_set == null:
			continue
		var ts: TileSet = tm.tile_set
		var nphys := ts.get_physics_layers_count()
		if nphys == 0:
			continue
		var xf: Transform2D = tm.get_global_transform()
		var inv := xf.affine_inverse()
		var a: Vector2i = tm.local_to_map(inv * vr.position)
		var b: Vector2i = tm.local_to_map(inv * vr.end)
		var x0 := mini(a.x, b.x) - 1
		var x1 := maxi(a.x, b.x) + 1
		var y0 := mini(a.y, b.y) - 1
		var y1 := maxi(a.y, b.y) + 1
		if (x1 - x0 + 1) * (y1 - y0 + 1) > 20000:
			continue
		var layers: int = tm.get_layers_count() if tm is TileMap else 1
		for l in layers:
			for y in range(y0, y1 + 1):
				for x in range(x0, x1 + 1):
					var c := Vector2i(x, y)
					var td = _tm_data(tm, l, c)
					if td == null:
						continue
					var alt: int = tm.get_cell_alternative_tile(l, c) if tm is TileMap else tm.get_cell_alternative_tile(c)
					var mid: Vector2 = tm.map_to_local(c)
					for pl in nphys:
						for k in td.get_collision_polygons_count(pl):
							var pts: PackedVector2Array = td.get_collision_polygon_points(pl, k)
							if pts.size() < 2:
								continue
							var ring := PackedVector2Array()
							for q in pts:
								var t: Vector2 = q
								if alt & TRANSPOSE:
									t = Vector2(t.y, t.x)
								if alt & FLIP_H:
									t.x = -t.x
								if alt & FLIP_V:
									t.y = -t.y
								ring.append(xf * (mid + t))
							ring.append(ring[0])
							overlay.draw_polyline(ring, BLOCK_HIT_COLOR, w)


# ---- CUSTOM BUILD: the knight's trail in quick Play ----
#
# Recorded every frame of a quick Play: where the middle of the knight's hurt
# box went (a respawn or teleport starts a new piece of line), and for each
# step the shape that box swept. Kept after quick Play stops, so the editor
# shows where the knight went, until the next quick Play starts a new one.
# Settings can turn it off.

const TRAIL_MAX := 40000
const TRAIL_JUMP := 48.0
var trail_line: Node2D
var trail_band: CanvasGroup
var trail_band_draw: Node2D
var _trail: Array = []                        # finished pieces of line
var _trail_cur := PackedVector2Array()        # the piece being drawn now
var _trail_hulls: Array = []                  # [PackedVector2Array] swept shapes
var _trail_last = null                        # [middle, hurt box points] of the last sample
var _trail_n := 0
var _quick_line: Array = []                   # the start line while playing (see _start_line)
var _quick_tms: Array = []                    # the playing level's tilemaps (block hitboxes)


func _trail_clear() -> void:
	_trail = []
	_trail_cur = PackedVector2Array()
	_trail_hulls = []
	_trail_last = null
	_trail_n = 0
	trail_line.queue_redraw()
	trail_band_draw.queue_redraw()


func _trail_add(p: Node2D) -> void:
	if not bool(_setting("trail", true)) or _trail_n >= TRAIL_MAX:
		return
	var pts := PackedVector2Array()
	var at := p.global_position
	var hb = p.get_node_or_null("hurt_box/collision2")
	if hb is CollisionPolygon2D:
		var xf: Transform2D = hb.get_global_transform()
		for q in hb.polygon:
			pts.append(xf * q)
		at = xf.origin
	if _trail_last != null and at.distance_to(_trail_last[0]) < 0.5:
		return
	if _trail_last == null or at.distance_to(_trail_last[0]) > TRAIL_JUMP:
		if _trail_cur.size() > 0:
			_trail.append(_trail_cur)
		_trail_cur = PackedVector2Array()
		if pts.size() >= 3:
			_trail_hulls.append(_hull(pts))
	elif pts.size() >= 3 and _trail_last[1].size() >= 3:
		_trail_hulls.append(_hull(_trail_last[1] + pts))
	_trail_cur.append(at)
	_trail_last = [at, pts]
	_trail_n += 1
	if _show_hitboxes:
		trail_band_draw.queue_redraw()
	else:
		trail_line.queue_redraw()


# Convex hull without the repeated last point (draw_colored_polygon wants an
# open ring).
func _hull(pts: PackedVector2Array) -> PackedVector2Array:
	var h := Geometry2D.convex_hull(pts)
	if h.size() > 1 and h[0] == h[h.size() - 1]:
		h.remove_at(h.size() - 1)
	return h


func _draw_trail_line() -> void:
	if _show_hitboxes or not bool(_setting("trail", true)):
		return
	var w := 2.0 / maxf(0.01, cam.zoom.x)
	var col := Color(0.3, 1.0, 0.4, 0.9)
	for seg in _trail + [_trail_cur]:
		if seg.size() >= 2:
			trail_line.draw_polyline(seg, col, w)


func _draw_trail_band() -> void:
	if not _show_hitboxes or not bool(_setting("trail", true)):
		return
	var col := Color(0.3, 1.0, 0.4)
	for h in _trail_hulls:
		if h.size() >= 3:
			trail_band_draw.draw_colored_polygon(h, col)


# ---- CUSTOM BUILD: your own editor settings (user://le_settings.cfg) ----
# Not part of any level.


const SETTINGS_FILE := "user://le_settings.cfg"
var _settings = null


func _setting(key: String, def) -> Variant:
	if _settings == null:
		_settings = {}
		var cf := ConfigFile.new()
		if cf.load(SETTINGS_FILE) == OK and cf.has_section("play"):
			for k in cf.get_section_keys("play"):
				_settings[k] = cf.get_value("play", k)
	return _settings.get(key, def)


func _set_setting(key: String, val) -> void:
	_setting(key, val)
	_settings[key] = val
	var cf := ConfigFile.new()
	for k in _settings.keys():
		cf.set_value("play", k, _settings[k])
	cf.save(SETTINGS_FILE)
	trail_line.queue_redraw()
	trail_band_draw.queue_redraw()


func _show_settings() -> void:
	_close_modal()
	var shell := _modal_shell(Vector2(660, 600))
	modal = shell[0]
	var vb: VBoxContainer = shell[1]
	vb.add_child(_head("SETTINGS  (level editor version %s)" % LeOnline.version_text(LeOnline.EDITOR_VERSION)))
	var sc := _scroll(300)
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var inner := _vbox()
	inner.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(inner)
	vb.add_child(sc)
	_settings_row(inner, "Player trail in quick Play", "trail",
		"A green line where the knight went (with H: the space its hurt box swept). Stays in the editor until the next quick Play. C clears it, in quick Play too.")
	# CUSTOM BUILD (0.2.1): whether a death starts the trail again
	_settings_row(inner, "Clear the trail when the knight dies", "trail_death_clear",
		"On: each life draws its own line. Off: the lines of every attempt stay until you press C or start quick Play again.")
	if model != null:
		inner.add_child(HSeparator.new())
		_level_setup_rows(inner)
	var close := _btn("Close", _close_modal)
	close.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	close.custom_minimum_size = Vector2(160, 0)
	vb.add_child(close)


func _settings_row(vb: VBoxContainer, label: String, key: String, hint: String) -> void:
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 12)
	var l := _lbl(label)
	l.add_theme_font_size_override("font_size", 18)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(l)
	hb.add_child(_toggle(bool(_setting(key, true)), func(on): _set_setting(key, on)))
	vb.add_child(hb)
	var h := _hint(hint)
	vb.add_child(h)


# The editor's version: found on the level (whose nodes know which scene they
# are), drawn from their previews.
func _editor_hitbox_targets() -> Array:
	var out := []
	for t in _hitbox_targets(model, _find_player()):
		var v = _view_for_any(t[0])
		if v != null:
			out.append([v, t[1]])
	return out


# The preview of any node of the level, including parts inside an object's
# own scene (which _view_of doesn't map): found from the nearest mapped
# ancestor.
func _view_for_any(n) -> Variant:
	var a = n
	while a != null and a != model:
		var va = _view_of(a)
		if va != null:
			return va if a == n else va.get_node_or_null(a.get_path_to(n))
		a = a.get_parent()
	return null


func _draw_hitboxes(targets: Array, w: float) -> void:
	for t in targets:
		var n = t[0]
		if not is_instance_valid(n) or not n.is_inside_tree():
			continue
		var col: Color = HIT_COLORS.get(str(t[1]), Color.WHITE)
		var fill := Color(col.r, col.g, col.b, 0.3)
		var shapes: Array = [n]
		shapes.append_array(n.find_children("*", "", true, false))
		for c in shapes:
			if not (c is CollisionShape2D or c is CollisionPolygon2D) or c.disabled:
				continue
			# the knight: only its body and the boxes that touch spikes and springs
			if str(t[1]) == "player" and c.get_parent() != n and not (str(c.get_parent().name) in ["hurt_box", "hit_box"]):
				continue
			overlay.draw_set_transform_matrix(c.get_global_transform())
			if c is CollisionShape2D and c.shape != null:
				c.shape.draw(overlay.get_canvas_item(), fill)
			elif c is CollisionPolygon2D and c.polygon.size() >= 3:
				overlay.draw_colored_polygon(c.polygon, fill)
				var ring: PackedVector2Array = c.polygon.duplicate()
				ring.append(c.polygon[0])
				overlay.draw_polyline(ring, col, w)
			overlay.draw_set_transform_matrix(Transform2D.IDENTITY)


# CUSTOM BUILD: big selections (thousands of objects and blocks, e.g. half of
# a tower) made every frame slow, because every frame worked out every
# selected object's box and every selected block's square again. Selections
# of more than SEL_CACHE_MIN objects keep their boxes until the selection or
# anything in the level changes (_geo_changed); while they are dragged, the
# boxes are drawn moved by the drag. Turning with Q / E and the other drags
# work them out every frame, as before.
const SEL_CACHE_MIN := 100
var _sel_draw: Array = []        # [[node, _obox, _rect_of (when no _obox), moving platform], ...]
var _sel_draw_gen := -1
var _sel_draw_of = null          # the sel they belong to
var _sel_draw_n := 0
var _sel_draw_delta := Vector2.ZERO    # drag_delta when they were worked out
var _tsel_box := Rect2()         # the outline round more than 4000 selected blocks
var _tsel_box_ok := false
var _tsel_box_of = null          # the tsel it belongs to
var _tsel_box_n := 0
var _tsel_box_gen := -1


func _draw_sel_cached(col: Color, w: float) -> void:
	var now := drag_delta if drag == "move" and not _ghost_move else Vector2.ZERO
	if _sel_draw_gen != _geo_gen or not is_same(_sel_draw_of, sel) or _sel_draw_n != sel.size():
		_sel_draw_of = sel
		_sel_draw_n = sel.size()
		_sel_draw = []
		for m in sel:
			if not is_instance_valid(m) or _view_of(m) == null:
				continue
			var ob := _obox(m)
			_sel_draw.append([m, ob, _rect_of(m) if ob.is_empty() else Rect2(), _movers.has(m)])
		_sel_draw_gen = _geo_gen
		_sel_draw_delta = now
	var off: Vector2 = now - _sel_draw_delta
	for e in _sel_draw:
		var m = e[0]
		if not _still_here(m):
			continue
		var ob: Array = e[1]
		if ob.is_empty():
			var r: Rect2 = e[2]
			overlay.draw_rect(Rect2(r.position + off, r.size).grow(1.0), col, false, w * 2.0)
		else:
			_draw_obox(Transform2D(ob[0].x, ob[0].y, ob[0].origin + off), ob[1], col, w)
		if e[3]:
			_draw_path(m, w, true)


func _draw_obox(xf: Transform2D, box: Rect2, col: Color, w: float) -> void:
	var g := 1.0 / maxf(0.01, xf.get_scale().x)
	var r := box.grow(g)
	var pts := PackedVector2Array([xf * r.position, xf * Vector2(r.end.x, r.position.y), xf * r.end,
		xf * Vector2(r.position.x, r.end.y), xf * r.position])
	overlay.draw_polyline(pts, col, w * 2.0)


# The box around a selected object: turned with it when it is turned, so it
# hugs and centres on the picture; otherwise its upright box.
func _draw_sel_box(m, col: Color, w: float) -> void:
	var ob := _obox(m)
	if ob.is_empty():
		overlay.draw_rect(_rect_of(m).grow(1.0), col, false, w * 2.0)
		return
	var xf: Transform2D = ob[0]
	var r: Rect2 = ob[1]
	var g := 1.0 / maxf(0.01, xf.get_scale().x)
	r = r.grow(g)
	var pts := PackedVector2Array([xf * r.position, xf * Vector2(r.end.x, r.position.y), xf * r.end,
		xf * Vector2(r.position.x, r.end.y), xf * r.position])
	overlay.draw_polyline(pts, col, w * 2.0)


# Text drawn at screen resolution: the overlay lives in the zoomed world, so
# a plain draw_string there is a tiny font blown up into big pixels.
func _draw_label(at: Vector2, text: String, col: Color, px: int) -> void:
	var z := cam.zoom.x
	# Full size from the normal zoom (3) in; zoomed further out the text
	# shrinks with everything else, and is left out once too small to read.
	px = roundi(px * minf(1.0, z / 3.0))
	if px < 7:
		return
	var font := ThemeDB.fallback_font
	overlay.draw_set_transform(at, 0.0, Vector2.ONE / z)
	overlay.draw_string_outline(font, Vector2(0, px), text, HORIZONTAL_ALIGNMENT_LEFT, -1, px, 4, Color(0, 0, 0, 0.8))
	overlay.draw_string(font, Vector2(0, px), text, HORIZONTAL_ALIGNMENT_LEFT, -1, px, col)
	overlay.draw_set_transform(Vector2.ZERO)


func _rect_of_barrier(b) -> Rect2:
	var v = _view_of(b)
	var s := _barrier_size(b)
	var c: Vector2 = v.global_position if v is Node2D else Vector2.ZERO
	return Rect2(c - s * 0.5, s)


# A gravity changer: a faint tint, an outline and the name of its gravity.
# CUSTOM BUILD: red when it is stronger than the level's default gravity, blue
# when weaker, grey when the same (as "Show in game" draws it).
func _draw_grav_box(r: Rect2, g, w: float) -> void:
	var gv := _grav_vals(g)
	var base: float = _level_default_vals()[0]
	var gcol := Color(0.75, 0.75, 0.8)
	if gv[0] > base + 0.01:
		gcol = Color(1.0, 0.4, 0.4)
	elif gv[0] < base - 0.01:
		gcol = Color(0.45, 0.65, 1.0)
	overlay.draw_rect(r, Color(gcol.r, gcol.g, gcol.b, 0.06))
	overlay.draw_rect(r, Color(gcol.r, gcol.g, gcol.b, 0.7), false, w * 2.0)
	_draw_label(r.position + Vector2(4, 3) * w, _grav_name(g).to_upper() + " GRAVITY", Color(gcol.r, gcol.g, gcol.b, 0.85), 14)


# CUSTOM BUILD (0.3): a darkness box: dark, with its darkness and light size
func _draw_dark_box(r: Rect2, d, w: float) -> void:
	var dk := clampf(float(d.get("darkness")), 0.0, 100.0)
	var col := Color(0.62, 0.55, 1.0)
	overlay.draw_rect(r, Color(0.02, 0.02, 0.08, 0.12 + 0.35 * dk / 100.0))
	overlay.draw_rect(r, Color(col.r, col.g, col.b, 0.75), false, w * 2.0)
	var txt := "DARKNESS %d%%" % roundi(dk)
	var ls := int(d.get("light_size"))
	if ls != 100:
		txt += "  LIGHT %d%%" % ls
	_draw_label(r.position + Vector2(4, 3) * w, txt, Color(col.r, col.g, col.b, 0.9), 14)


# CUSTOM BUILD (0.3): a camera room's tab (click to pick, drag to move)
func _draw_room_tab(room, number: int, count: int, w: float) -> void:
	var tr := _room_tab_rect(room)
	var picked := sel.has(room)
	overlay.draw_rect(tr, Color(0.2, 0.9, 1, 0.9) if picked else Color(1, 0.85, 0.2, 0.85))
	var label := ("ROOM %d" % number) if count > 1 else "CAMERA"
	var extra := ""
	if room.has_meta("le_darkness") or room.has_meta("le_music") or room.has_meta("le_music_mp3") or room.has_meta("le_cam_speed"):
		extra = " *"
	_draw_label(tr.position + Vector2(5, 0) * w, label + extra, Color(1, 1, 1), 13)


# ---- CUSTOM BUILD: gravity choices ----
#
# A level has Normal (300 / 150 wall slide), Low (150 / 75) and its own named
# gravities (root meta "le_gravities": name -> [gravity, wall slide]); its
# default is one of them (Settings; LevelBase.le_default_values). A gravity
# changer picks one too, and keeps the numbers (le_gravity_zone.gd); editing
# its numbers makes it "Custom".

const GRAV_NORMAL := [300.0, 150.0]
const GRAV_LOW := [150.0, 75.0]


func _gravities() -> Dictionary:
	var g = model.get_meta("le_gravities", {}) if model != null else {}
	return g.duplicate(true) if g is Dictionary else {}


func _level_default_vals() -> Array:
	if model != null and model.has_method("le_default_values"):
		return model.le_default_values()
	return GRAV_NORMAL


func _grav_vals(g) -> Array:
	if g != null and g.has_method("values"):
		var v: Array = g.values()
		return [float(v[0]), float(v[1])]
	return GRAV_LOW if int(g.get("gravity_mode")) == 1 else GRAV_NORMAL


func _grav_name(g) -> String:
	var p := str(g.get("preset"))
	if p != "" and _gravities().has(p):
		return p
	var v := _grav_vals(g)
	if is_equal_approx(v[0], GRAV_NORMAL[0]) and is_equal_approx(v[1], GRAV_NORMAL[1]):
		return "Normal"
	if is_equal_approx(v[0], GRAV_LOW[0]) and is_equal_approx(v[1], GRAV_LOW[1]):
		return "Low"
	return "Custom"


# The choices as [labels, keys]: "normal", "low", "p:<name>".
func _grav_choices() -> Array:
	var labels := ["Normal", "Low"]
	var keys := ["normal", "low"]
	var all := _gravities()
	var names := all.keys()
	names.sort()
	for nm in names:
		labels.append("%s (%d)" % [nm, roundi(float(all[nm][0]))])
		keys.append("p:" + str(nm))
	return [labels, keys]


func _grav_key_vals(key: String) -> Array:
	if key == "low":
		return GRAV_LOW
	if key.begins_with("p:"):
		var all := _gravities()
		var nm := key.substr(2)
		if all.has(nm):
			return [float(all[nm][0]), float(all[nm][1])]
	return GRAV_NORMAL


func _grav_choice_row(n: Node) -> void:
	var ch := _grav_choices()
	var labels: Array = ch[0]
	var keys: Array = ch[1]
	var nm := _grav_name(n)
	var cur := "normal"
	if nm == "Low":
		cur = "low"
	elif nm == "Custom":
		labels.append("Custom")
		keys.append("custom")
		cur = "custom"
	elif nm != "Normal":
		cur = "p:" + nm
	_row("gravity_mode", _choice(labels, keys, cur, _set_grav_choice.bind(n)))
	var v := _grav_vals(n)
	var gs := _spin(v[0], 10.0, _set_grav_number.bind(n, "fall_gravity"), true)
	var ws := _spin(v[1], 5.0, _set_grav_number.bind(n, "wall_slide_speed"), true)
	_row("fall_gravity", gs)
	_row("wall_slide_speed", ws)


func _set_grav_choice(key, n) -> void:
	var k := str(key)
	if k == "custom" or not is_instance_valid(n):
		return
	var v := _grav_key_vals(k)
	_begin_group()
	_set_prop(n, "values_set", true)
	_set_prop(n, "preset", k.substr(2) if k.begins_with("p:") else "")
	_set_prop(n, "gravity_mode", 1 if float(v[0]) < 300.0 else 0)
	_set_prop(n, "fall_gravity", float(v[0]))
	_set_prop(n, "wall_slide_speed", float(v[1]))
	_end_group()
	_rebuild_inspector.call_deferred()


# Typing a number: the changer is "Custom" from then on.
func _set_grav_number(x, n, prop: String) -> void:
	if not is_instance_valid(n):
		return
	var keep := _grav_vals(n)
	_begin_group()
	_set_prop(n, "values_set", true)
	_set_prop(n, "preset", "")
	# the other number stays what it was (an old changer may not have had it)
	# (gravity can go below 0: it pulls the knight up)
	_set_prop(n, "fall_gravity", float(x) if prop == "fall_gravity" else float(keep[0]))
	_set_prop(n, "wall_slide_speed", maxf(0.0, float(x)) if prop == "wall_slide_speed" else float(keep[1]))
	_end_group()
	_rebuild_inspector.call_deferred()


# ---- the level's default gravity and its own named gravities (Settings) ----

func _level_gravity_rows(box: VBoxContainer) -> void:
	box.add_child(_head("GRAVITY"))
	var ch := _grav_choices()
	var cur := "low" if bool(model.get("space_gravity")) else "normal"
	var dn := str(model.get_meta("le_default_gravity", ""))
	if dn != "" and _gravities().has(dn):
		cur = "p:" + dn
	_row("Default gravity", _choice(ch[0], ch[1], cur, _set_default_gravity))
	var all := _gravities()
	var names := all.keys()
	names.sort()
	if not names.is_empty():
		box.add_child(_lbl("Your gravities (gravity, wall slide speed)"))
	for nm in names:
		var hb := HBoxContainer.new()
		hb.add_theme_constant_override("separation", 6)
		var le := LineEdit.new()
		le.text = str(nm)
		le.custom_minimum_size = Vector2(150, 0)
		le.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		le.text_submitted.connect(func(t): _rename_gravity(str(nm), t))
		le.focus_exited.connect(func(): _rename_gravity(str(nm), le.text))
		hb.add_child(le)
		hb.add_child(_spin(float(all[nm][0]), 10.0, _set_gravity_value.bind(str(nm), 0), true))
		hb.add_child(_spin(float(all[nm][1]), 5.0, _set_gravity_value.bind(str(nm), 1), true))
		var del := _btn("X", _delete_gravity.bind(str(nm)))
		_paint(del, RED)
		hb.add_child(del)
		box.add_child(hb)
	box.add_child(_btn("Add a gravity of your own", _add_gravity))


func _set_cam_speed(x) -> void:
	var v := maxf(0.0, float(x))
	if is_equal_approx(v, 5.0):
		if model.has_meta("le_cam_speed"):
			model.remove_meta("le_cam_speed")
	else:
		model.set_meta("le_cam_speed", v)
	_mark_dirty()


func _set_reset_time(on: bool) -> void:

	if on:
		model.set_meta("le_reset_time", true)
	elif model.has_meta("le_reset_time"):
		model.remove_meta("le_reset_time")
	_mark_dirty()


func _set_double_jump(on: bool) -> void:
	if on:
		if model.has_meta("le_no_double_jump"):
			model.remove_meta("le_no_double_jump")
	else:
		model.set_meta("le_no_double_jump", true)
	_mark_dirty()


func _set_default_gravity(key) -> void:
	var k := str(key)
	var v := _grav_key_vals(k)
	model.set("space_gravity", k == "low" or (k.begins_with("p:") and float(v[0]) < 300.0))
	if k.begins_with("p:"):
		model.set_meta("le_default_gravity", k.substr(2))
	elif model.has_meta("le_default_gravity"):
		model.remove_meta("le_default_gravity")
	_mark_dirty()
	overlay.queue_redraw()


func _store_gravities(all: Dictionary) -> void:
	if all.is_empty():
		if model.has_meta("le_gravities"):
			model.remove_meta("le_gravities")
	else:
		model.set_meta("le_gravities", all)
	_mark_dirty()
	overlay.queue_redraw()


func _add_gravity() -> void:
	var all := _gravities()
	var i := 1
	while all.has("Gravity %d" % i):
		i += 1
	all["Gravity %d" % i] = [200.0, 100.0]
	_store_gravities(all)
	_show_settings.call_deferred()


func _set_gravity_value(x, nm: String, idx: int) -> void:
	var all := _gravities()
	if not all.has(nm):
		return
	var v: Array = all[nm]
	v[idx] = float(x) if idx == 0 else maxf(0.0, float(x))    # (gravity may be negative)
	all[nm] = v
	_store_gravities(all)
	# changers using it take the new numbers
	for g in _gravs:
		if is_instance_valid(g) and str(g.get("preset")) == nm:
			g.set("fall_gravity", float(v[0]))
			g.set("wall_slide_speed", float(v[1]))


func _rename_gravity(old: String, new_name: String) -> void:
	var nn := new_name.strip_edges()
	var all := _gravities()
	if nn == "" or nn == old or not all.has(old) or all.has(nn) or nn in ["Normal", "Low", "Custom"]:
		return
	all[nn] = all[old]
	all.erase(old)
	_store_gravities(all)
	for g in _gravs:
		if is_instance_valid(g) and str(g.get("preset")) == old:
			g.set("preset", nn)
	if str(model.get_meta("le_default_gravity", "")) == old:
		model.set_meta("le_default_gravity", nn)
	_show_settings.call_deferred()


# Changers that used it keep its numbers (and become "Custom"); a default that
# used it goes back to Normal or Low.
func _delete_gravity(nm: String) -> void:
	var all := _gravities()
	all.erase(nm)
	_store_gravities(all)
	for g in _gravs:
		if is_instance_valid(g) and str(g.get("preset")) == nm:
			g.set("preset", "")
	if str(model.get_meta("le_default_gravity", "")) == nm:
		model.remove_meta("le_default_gravity")
	_show_settings.call_deferred()


# Barriers are red and striped; invisible blocks (block = true) are a pale
# blue box with a dashed edge.
func _draw_barrier(r: Rect2, w: float, block := false) -> void:
	if block:
		var pale := Color(0.7, 0.8, 1.0)
		overlay.draw_rect(r, Color(pale.r, pale.g, pale.b, 0.12))
		var corners := [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]
		for i in 4:
			overlay.draw_dashed_line(corners[i], corners[(i + 1) % 4], pale, w * 2.0, 3.0)
		return
	var red := Color(1, 0.3, 0.3)
	overlay.draw_rect(r, Color(1, 0.3, 0.3, 0.14))
	# diagonal stripes, clipped to the box
	var step := 8.0
	var d := -r.size.y
	while d < r.size.x:
		var a := Vector2(r.position.x + d, r.end.y)
		var b := Vector2(r.position.x + d + r.size.y, r.position.y)
		# clip the segment a->b (slope -1) to the rectangle
		if a.x < r.position.x:
			a = Vector2(r.position.x, a.y - (r.position.x - a.x))
		if b.x > r.end.x:
			b = Vector2(r.end.x, b.y + (b.x - r.end.x))
		if a.x < b.x:
			overlay.draw_line(a, b, Color(1, 0.3, 0.3, 0.45), w)
		d += step
	overlay.draw_rect(r, red, false, w * 2.0)


# A moving platform's path: the loop it travels, a dot where it starts, and
# (when it is selected) the two handles that stretch it.
func _draw_path(m, w: float, handles: bool) -> void:
	var v = _view_of(m)
	if v is Node2D:
		_draw_orbit(_path_center(m), m, w, handles)


func _draw_orbit(center: Vector2, m, w: float, handles: bool) -> void:
	var d = m.get("distance")
	if not (d is Vector2):
		return
	var col := Color(1, 0.6, 0.15, 0.9)
	var n := 48
	var prev := center + _path_point(m, 0.0)
	for i in range(1, n + 1):
		var p := center + _path_point(m, float(i) / n)
		overlay.draw_line(prev, p, col, w * 2.0)
		prev = p
	overlay.draw_circle(center + _path_point(m, 0.0), 3.0 * w, col)
	# little arrows along the path, pointing the way the platform travels
	var rev := bool(m.get_meta("le_reverse", false))
	for k in 4:
		var t: float = 0.125 + 0.25 * k
		var at := center + _path_point(m, t)
		var dir := _path_point(m, t + 0.01) - _path_point(m, t - 0.01)
		if dir.length() < 0.001:
			continue
		dir = dir.normalized() * (-1.0 if rev else 1.0)
		var back := -dir * 5.0 * w
		overlay.draw_line(at, at + back.rotated(0.5), col, w * 2.0)
		overlay.draw_line(at, at + back.rotated(-0.5), col, w * 2.0)
	if not handles:
		return
	var hs := _orbit_handles(m)
	for i in hs.size():
		var hp: Vector2 = hs[i]
		overlay.draw_line(center, hp, Color(1, 0.6, 0.15, 0.5), w)
		overlay.draw_circle(hp, 6.0 * w, Color(0.1, 0.1, 0.1, 0.9))
		var hcol := Color(1, 0.75, 0.3) if i == 0 else (Color(0.4, 0.85, 1) if i == 1 else Color(0.85, 0.5, 1))
		overlay.draw_circle(hp, 4.5 * w, hcol)


func _draw_brush(mp: Vector2, w: float) -> void:
	var tv = _paint_view()
	if tv == null or tv.tile_set == null:
		return
	var cell := _cell_in(tv, mp)
	var a := cell
	if drag == "rect_paint" or drag == "rect_erase":
		a = drag_cell
	var hov := _cell_rect(tv, Vector2i(mini(a.x, cell.x), mini(a.y, cell.y))).merge(_cell_rect(tv, Vector2i(maxi(a.x, cell.x), maxi(a.y, cell.y))))
	var col := Color(1, 1, 1, 0.9)
	if drag == "erase" or drag == "rect_erase":
		col = Color(1, 0.3, 0.3, 0.9)
	if drag == "":
		# what a click would paint
		if mode == Mode.TILE:
			var bsrc = _cur_source()
			if bsrc != null and brush_multi.size() > 1:
				var mn := _multi_min()
				for t in brush_multi:
					var cr: Rect2 = _cell_rect(tv, cell + (Vector2i(t) - mn))
					if bsrc.has_tile(t):
						_draw_tile(bsrc.texture, cr, Rect2(bsrc.get_tile_texture_region(t)), 0, Color(1, 1, 1, 0.55))
				var gs := _multi_size()
				hov = _cell_rect(tv, cell).merge(_cell_rect(tv, cell + gs - Vector2i.ONE))
			elif bsrc != null and bsrc.has_tile(brush_atlas):
				# CUSTOM BUILD: a picture bigger than one cell is shown at its
				# real size, where the tilemap will draw it (centred on the
				# cell, moved by the tile's texture origin)
				var reg := Rect2(bsrc.get_tile_texture_region(brush_atlas))
				var cell_sz := hov.size
				if drag == "" and (reg.size.x > cell_sz.x + 0.5 or reg.size.y > cell_sz.y + 0.5):
					var tdat = bsrc.get_tile_data(brush_atlas, 0)
					var org := Vector2(tdat.texture_origin) if tdat != null else Vector2.ZERO
					# Mod build: turned 90 degrees by R (transposed), the picture is as wide as it was tall
					var psz := Vector2(reg.size.y, reg.size.x) if (brush_xform & TRANSPOSE) != 0 else reg.size
					hov = Rect2(hov.get_center() - psz * 0.5 - org, psz)
				_draw_tile(bsrc.texture, hov, reg, brush_xform, Color(1, 1, 1, 0.55))
		elif slope_mode:
			var keep_rot := slope_rot
			var snr := _slope_snap_rot(tv, cell)
			if snr >= 0:
				slope_rot = snr
			var sl = _slope_tile(terrain_idx) if terrain_picked else null
			slope_rot = keep_rot
			if sl != null:
				var ssrc = tv.tile_set.get_source(sl[0])
				_draw_tile(ssrc.texture, hov, Rect2(ssrc.get_tile_texture_region(sl[1])), sl[2], Color(1, 1, 1, 0.55))
		elif terrain_picked and not terrain_list.is_empty() and terrain_list[terrain_idx][5] is AtlasTexture:
			var ic: AtlasTexture = terrain_list[terrain_idx][5]
			overlay.draw_texture_rect_region(ic.atlas, hov, ic.region, Color(1, 1, 1, 0.55))
	overlay.draw_rect(hov, col, false, w * 2.0)


# One tile picture with its flip / turn flags, the way the tilemap draws it.
# CUSTOM BUILD: flipped by a mirroring transform about the cell's middle. A
# rectangle with a negative width (the old way) was drawn one cell over, so
# a mirrored slope's preview sat a block to the right of the cursor.
func _draw_tile(tex: Texture2D, r: Rect2, src: Rect2, flags: int, mod: Color) -> void:
	var sx := -1.0 if (flags & FLIP_H) != 0 else 1.0
	var sy := -1.0 if (flags & FLIP_V) != 0 else 1.0
	overlay.draw_set_transform(r.get_center(), 0.0, Vector2(sx, sy))
	# Mod build: a transposed picture is drawn with its size swapped (Godot swaps it
	# back), so a non-square one fills r like the tilemap draws it, not shifted
	var t := (flags & TRANSPOSE) != 0
	overlay.draw_texture_rect_region(tex, Rect2(-r.size * 0.5, Vector2(r.size.y, r.size.x) if t else r.size), src, mod, t)
	overlay.draw_set_transform_matrix(Transform2D.IDENTITY)


func _draw_preset(origin: Vector2, w: float, col: Color) -> void:
	var ts = _cur_tileset()
	var one := Vector2(TILE, TILE)
	var swap: Variant = null
	if preset_terrain >= 0 and preset_terrain < terrain_list.size() and terrain_list[preset_terrain][5] is AtlasTexture:
		swap = terrain_list[preset_terrain][5]
	for e in preset["tiles"]:
		var at := origin + Vector2(int(e[1]), int(e[2])) * TILE
		if swap != null and int(e[0]) == 0:
			overlay.draw_texture_rect_region(swap.atlas, Rect2(at, one), swap.region, Color(1, 1, 1, 0.6))
			continue
		var drawn := false
		if ts != null and ts.has_source(int(e[3])):
			var src = ts.get_source(int(e[3]))
			if src is TileSetAtlasSource and src.texture != null and src.has_tile(e[4]):
				_draw_tile(src.texture, Rect2(at, one), Rect2(src.get_tile_texture_region(e[4])), int(e[5]), Color(1, 1, 1, 0.6))
				drawn = true
		if not drawn:
			overlay.draw_rect(Rect2(at, one), Color(1, 1, 1, 0.3))
	var size: Vector2i = preset["size"]
	overlay.draw_rect(Rect2(origin, Vector2(size) * TILE), col, false, w * 2.0)


# =====================================================================
# save / play / files
# =====================================================================

func _slug(s: String) -> String:
	var out := ""
	for ch in s.strip_edges().to_lower():
		if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9") or ch == "_" or ch == "-":
			out += ch
		elif ch == " ":
			out += "_"
	return out.lstrip("_")


func _count_nodes(n: Node) -> int:
	var c := 1
	for k in n.get_children():
		c += _count_nodes(k)
	return c


func _is_main_tower() -> bool:
	var sc = model.get_script()
	return sc != null and str(sc.resource_path).ends_with("levels/level.gd")


func _save_pressed() -> void:
	if model == null:
		return
	if level_path == "":
		# Named in Level settings already? Then the first Save uses that name
		# instead of asking for one.
		var nm := str(model.get("level_name")) if "level_name" in model else ""
		if nm.strip_edges() != "" and nm != "My Level" and _slug(nm) != "":
			_save_as_named(nm)
		else:
			_show_save_as()
	else:
		_save_to(level_path, "")


# Pack the model and write it. Returns "" on success, or what went wrong.
# `note` collects warnings about the saved file.
# CUSTOM BUILD: the level as it is saved (and measured, see _measure_size):
# a picture you chose as the background goes into the file as compressed
# picture data, not raw pixels (Thumbs.bg_texture); the editor version it was
# saved with goes in (shown to players of an older or newer copy), and no
# stale mp3. Returns [PackedScene, error].
func _pack_level() -> Array:
	model.set_meta("le_version", LeOnline.EDITOR_VERSION)
	# CUSTOM BUILD (0.3): only the art the level uses goes in, and who made it
	Art.prune(model, _art_author())
	if model.has_meta("le_music_mp3") and not str(model.get("main_music")).begins_with("le_mp3_"):
		model.remove_meta("le_music_mp3")
	var bg = model.get_node_or_null("background")
	var bg_tex = null
	if bg is TextureRect and bg.texture is ImageTexture:
		var data := Thumbs.bg_encode(bg.texture)
		if data != "":
			bg_tex = bg.texture
			bg.set_meta("le_bg_img", data)
			bg.texture = null
	var ps := PackedScene.new()
	var err := ps.pack(model)
	if bg_tex != null:
		bg.texture = bg_tex
	return [ps, err]


# ---- CUSTOM BUILD: the size bar at the bottom ----
# The level file's size against the server's cap (LeOnline.SCENE_CAP). Worked
# out by saving the level to a scratch file a moment after the last change.

var size_bar: ProgressBar
var size_lbl: Label
var _size_stale := true
var _size_wait := 0.0
var _size_bytes := 0
var _size_cost := 0.0    # CUSTOM BUILD: seconds the last measuring took


func _measure_size() -> void:
	_size_stale = false
	_size_wait = 0.0
	if model == null or size_bar == null:
		return
	for m in _tile_dirty.keys():
		_sync_tile_node(m)
	var packed := _pack_level()
	if int(packed[1]) != OK:
		return
	var probe := "user://le_size_probe.tscn"
	if ResourceSaver.save(packed[0], probe) != OK:
		return
	var f := FileAccess.open(probe, FileAccess.READ)
	if f != null:
		_size_bytes = int(f.get_length())
		f.close()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(probe))
	_show_size()


func _show_size() -> void:
	var cap := float(LeOnline.SCENE_CAP)
	var frac := clampf(float(_size_bytes) / cap, 0.0, 1.0)
	size_bar.value = frac * 100.0
	size_lbl.text = "Level size %.2f / %.1f MB" % [_size_bytes / 1048576.0, cap / 1048576.0]
	var col := Color(0.3, 0.8, 0.4)
	if frac >= 1.0:
		col = Color(0.9, 0.25, 0.25)
	elif frac >= 0.8:
		col = Color(0.95, 0.65, 0.2)
	size_bar.add_theme_stylebox_override("fill", _flat(col, 3, Color(0, 0, 0, 0), 0))
	size_lbl.add_theme_color_override("font_color", col.lightened(0.25) if frac >= 0.8 else Color(0.7, 0.75, 0.85))


func _write_scene(path: String, note: Array) -> String:
	if drag != "":
		_finish_drag()
	_sync_race_spawn()
	for m in _tile_dirty.keys():
		_sync_tile_node(m)
	var packed := _pack_level()
	var ps: PackedScene = packed[0]
	var err: int = packed[1]
	if err != OK:
		return "could not pack the level (error %d)" % err
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(LEVEL_DIR))
	err = ResourceSaver.save(ps, path)
	if err != OK:
		return "could not write %s (error %d)" % [path, err]
	# CUSTOM BUILD: the size bar from the file just written (the level is now
	# exactly that file), so it needn't be measured again
	var sf := FileAccess.open(path, FileAccess.READ)
	if sf != null:
		_size_bytes = int(sf.get_length())
		sf.close()
		_size_stale = false
		_size_wait = 0.0
		if size_bar != null:
			_show_size()
	# Public version: read the file back into the cache (CACHE_MODE_REPLACE), so
	# the next load(path) gets it, and check that copy (take_over_path, which a
	# mod may not use, checked the packed scene in memory instead).
	var back = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_REPLACE)
	var chk = back.instantiate() if back is PackedScene else null
	if chk == null:
		note.append("WARNING: the saved level did not load back")
	else:
		var a := _count_nodes(chk)
		var b := _count_nodes(model)
		var cam_ok := true
		var pl = _find_player()
		if pl != null:
			var want = pl.get_node_or_null("camera_follow")
			var got = chk.get_node_or_null(str(model.get_path_to(pl)) + "/camera_follow")
			if want != null and str(want.get("remote_path")) != "":
				cam_ok = got != null and str(got.get("remote_path")) == str(want.get("remote_path"))
		chk.free()
		if a != b:
			note.append("WARNING: saved %d parts, expected %d" % [a, b])
		elif not cam_ok:
			note.append("WARNING: the camera link to the player was not saved; the camera will not follow")
	var warn := _validate()
	if warn != "":
		note.append(warn)
	return ""


func _save_to(path: String, display_name: String) -> bool:
	if model == null or not path.begins_with(LEVEL_DIR):
		return false
	var slug := path.get_file().get_basename()
	if path != level_path:
		# A copy must not share the original's best times and saved run.
		if "level_id" in model and not _is_main_tower():
			# levels in different folders can share a file name; not an id
			var rel := path.trim_prefix(LEVEL_DIR).get_basename().replace("/", "__")
			model.set("level_id", "custom_" + rel)
		if display_name != "" and "level_name" in model:
			model.set("level_name", display_name)
		model.name = slug
	var note := []
	var problem := _write_scene(path, note)
	if problem != "":
		_toast("Save failed: " + problem, 8.0)
		return false
	model.scene_file_path = path
	level_path = path
	source_path = path
	dirty = false
	_update_title()
	var msg := "Saved."
	for n in note:
		msg += "\n" + str(n)
	_toast(msg, 2.0 if note.is_empty() else 7.0)
	_rebuild_inspector()
	return true


func _validate() -> String:
	if not ("level_id" in model):
		return ""
	var missing := []
	for nm in ["Camera2D", "camera_limits", "ui", "checkpoints"]:
		if not model.has_node(nm):
			missing.append(nm)
	if _find_player() == null:
		missing.append("player")
	if missing.is_empty():
		return ""
	return "Level is missing: " + ", ".join(missing) + ". It will not run."


func _clear_runs(level_id) -> void:
	if level_id == null or str(level_id) == "":
		return
	var runs = Stats.save_data.get("level_runs", null)
	if not (runs is Dictionary):
		return
	var id := str(level_id)
	for k in runs.keys():
		var key := str(k)
		if key == id or key.begins_with(id + "_normal") or key.begins_with(id + "_hard"):
			runs.erase(k)


# ---- quick Play: test the level right here, Geometry Dash style ----
#
# The level is packed in memory and run as a child of this scene, in place of
# the preview. LevelBase.le_embedded keeps it from changing the current scene,
# opening the pause menu or saving anything. The editor camera stays in charge
# and follows the knight at whatever zoom you had.

func _quick_play() -> void:
	if model == null or quick != null:
		return
	var sc = model.get_script()
	var sp := ""
	if sc != null:
		sp = str(sc.resource_path)
	# CUSTOM BUILD (0.2.6): copies of Titan Tower : Upside Down too. Its script
	# only adds the two towers' camera limits, darkness and low gravity on top
	# of LevelBase, and never saves or changes scene itself. (The real Titan
	# Tower, level.gd, saves its run every second and can reload the scene, so
	# it stays out.)
	if not ((sp.ends_with("challenges/challenge.gd") or sp.ends_with("sub_levels/challenge.gd")) or sp.ends_with("levels/level_base.gd") or sp.ends_with("upside_down/upside_down_tower.gd")):
		_toast("Quick Play only works for standard levels. Use Play and Save for this one.", 6.0)
		return
	if _find_player() == null:
		_toast("This level has no knight to play as.")
		return
	_set_mode(Mode.SELECT)
	_geo_changed()    # CUSTOM BUILD: the preview goes away (see _pickables)
	if _previewing_music:
		Sounds.stop_music()
		_previewing_music = false
	_sync_race_spawn()
	for m in _tile_dirty.keys():
		_sync_tile_node(m)
	var ps := PackedScene.new()
	var err := ps.pack(model)
	if err != OK:
		_toast("Could not start the level (error %d)." % err)
		return
	var inst = ps.instantiate()
	if inst == null:
		_toast("Could not start the level.")
		return
	inst.set("le_embedded", true)
	# Its own id, so nothing it touches belongs to the real level.
	inst.set("level_id", "custom__quick")
	# This scene always processes; the level must still freeze when the game
	# pauses the tree (death and respawn fades do).
	inst.process_mode = Node.PROCESS_MODE_PAUSABLE
	if inst.has_signal("le_quick_exit"):
		inst.connect("le_quick_exit", _on_quick_exit)
	_clear_runs("custom__quick")
	_quick_was = {"cam": cam.position, "level": Stats.current_challenge_level, "name": Stats.current_challenge_level_name}
	_set_sel([])
	# CUSTOM BUILD: a new run, a new trail; and the start line stays drawn
	_trail_clear()
	_quick_line = []
	for sz in _start_zones:
		if is_instance_valid(sz) and sz.get_parent() != null:
			_quick_line = _start_line(sz)
			break
	# Take the preview out of the tree, not just out of sight: its copies of the
	# blocks, spikes and platforms still have collision shapes, and the knight
	# would run into those as well as the real ones.
	if view != null and is_instance_valid(view) and view.get_parent() != null:
		view.get_parent().remove_child(view)
	quick = inst
	# its barriers and gravity changers, drawn on top while playing
	_quick_boxes = []
	for c in inst.find_children("*", "Area2D", true, false) + inst.find_children("*", "StaticBody2D", true, false):
		if c.has_meta("le_barrier") or c.is_in_group("le_gravity_zone") or (c.get_script() != null and str(c.get_script().resource_path) == GRAVITY_SCRIPT) or _is_dark(c):
			_quick_boxes.append(c)
	world.add_child(inst)
	# (the knight is known once the level is ready, which add_child did)
	_quick_hits = _hitbox_targets(inst, inst.get("player"))
	# CUSTOM BUILD: the trail starts again when the knight dies
	var qp = inst.get("player")
	if qp != null and is_instance_valid(qp) and qp.has_signal("respawn"):
		qp.respawn.connect(_on_quick_death)
	_quick_tms = []
	for t in inst.find_children("*", "TileMap", true, false) + inst.find_children("*", "TileMapLayer", true, false):
		_quick_tms.append(t)
	cam.make_current()
	# No speedrun timer or level title in a quick test.
	for path in ["ui/global_timer", "ui/level_label"]:
		var hud = inst.get_node_or_null(path)
		if hud is CanvasItem:
			hud.visible = false
	_show_play_ui(true)


func _show_play_ui(on: bool) -> void:
	for p in ui_panels:
		p.modulate = Color(1, 1, 1, 0.4) if on else Color(1, 1, 1, 1)
	play_blocker.visible = on
	play_lbl.visible = on
	if on:
		toast_lbl.visible = false
	overlay.queue_redraw()


# Every frame during quick Play: keep our camera current and on the knight.
# CUSTOM BUILD: the trail goes when the screen has faded out after a death
# (the level fades for Stats.transition_time before moving the knight back).
func _on_quick_death() -> void:
	# CUSTOM BUILD (0.2.1): unless that is switched off in Settings
	if not bool(_setting("trail_death_clear", true)):
		return
	get_tree().create_timer(maxf(0.05, float(Stats.transition_time))).timeout.connect(_trail_clear)



func _quick_tick() -> void:
	if not is_instance_valid(quick):
		_stop_quick("")
		return
	overlay.queue_redraw()
	if not cam.is_current():
		cam.make_current()
	var p = quick.get("player")
	if _game_view:
		_game_view_limits()
	if p != null and is_instance_valid(p) and p is Node2D:
		cam.position = p.global_position
		_trail_add(p)
		# CUSTOM BUILD: the status bar shows the knight's position
		if status_lbl != null:
			status_lbl.text = "knight  x %d   y %d" % [roundi(p.global_position.x), roundi(p.global_position.y)]


func _on_quick_exit(reason) -> void:
	# The level calls this from inside its own physics step; finish up afterwards.
	_after_quick_exit.call_deferred(str(reason))


func _after_quick_exit(reason: String) -> void:
	if quick == null:
		return
	if reason == "finish":
		_stop_quick("Finished in %s." % str(Utils.format_time(GlobalTimer.time)))
	elif reason == "restart":
		_stop_quick("")
		_quick_play.call_deferred()
	else:
		_stop_quick("That teleporter leaves the level, so quick Play stopped. Play and Save follows it.")


func _stop_quick(msg: String) -> void:
	if quick == null:
		return
	_set_game_view(false)
	# CUSTOM BUILD: cannonballs still flying go too, wherever they ended up
	get_tree().call_group("le_cannon_ball", "queue_free")
	var q := quick
	quick = null
	if is_instance_valid(q):
		q.queue_free()
	# The game pauses the tree during death fades; never leave it paused.
	get_tree().paused = false
	# Quick Play never starts the level's music; make sure nothing carries on.
	Sounds.stop_music()
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	GlobalTimer.timer_on = false
	# The start zone may have begun recording a ghost of a knight that is now gone.
	GhostRecorder.discard()
	_clear_runs("custom__quick")
	var cd = Stats.save_data.get("challenge_data", null)
	if cd is Dictionary:
		cd.erase("custom__quick")
	if _quick_was.has("cam"):
		cam.position = _quick_was["cam"]
		Stats.current_challenge_level = _quick_was["level"]
		Stats.current_challenge_level_name = _quick_was["name"]
	cam.make_current()
	if view != null and is_instance_valid(view) and view.get_parent() == null:
		world.add_child(view)
	_geo_changed()    # CUSTOM BUILD: the preview is back (see _pickables)
	_show_play_ui(false)
	if msg != "":
		_toast(msg)


# Play and Save needs no name: an unsaved level is written to a scratch file
# and comes back as "not saved yet" when you return.
func _name_then_play(display_name: String) -> void:
	_save_as_named(display_name)
	if level_path != "" and not dirty:
		_play_pressed()


func _ack_version_play() -> void:

	LeOnline.set_seen_version()
	_play_pressed()


func _play_pressed() -> void:

	if model == null or quick != null:
		return
	# CUSTOM BUILD: the first launch after an editor update says so
	if LeOnline.seen_version() != LeOnline.EDITOR_VERSION:
		_confirm("The level editor was updated to version %s. Levels and the editor may behave differently than they did before." % LeOnline.version_text(LeOnline.EDITOR_VERSION), "Play", _ack_version_play)
		return
	# CUSTOM BUILD: a level that was never saved gets a name and is saved
	# first (then it plays)
	if level_path == "":
		var nm := str(model.get("level_name")) if "level_name" in model else ""
		if nm.strip_edges() != "" and nm != "My Level" and _slug(nm) != "":
			_name_then_play(nm)
		else:
			_prompt("Name your level to play it", nm if nm != "My Level" else "", _name_then_play)
		return
	var path := level_path
	var untitled := level_path == ""
	if untitled:
		path = PLAYTEST_PATH
		if "level_id" in model and not _is_main_tower():
			model.set("level_id", "custom__playtest")
		var note := []
		var problem := _write_scene(path, note)
		if problem != "":
			_toast("Could not start the level: " + problem, 8.0)
			return
	elif dirty and not _save_to(level_path, ""):
		return
	# Start from the level's spawn, not from a run saved by an earlier test.
	_clear_runs(model.get("level_id"))
	Engine.set_meta("le_open", path)
	Engine.set_meta("le_untitled", untitled)
	Engine.set_meta("le_playtest", path)
	Engine.set_meta("le_cam", [path, cam.position, cam.zoom])
	_go(path)


func _go(scene: String) -> void:
	if _previewing_music:
		Sounds.stop_music()
		_previewing_music = false
	get_tree().paused = false
	get_tree().change_scene_to_file(scene)


func _go_select() -> void:
	Engine.set_meta("le_open", "")
	_go(SELECT_SCENE)


# CUSTOM BUILD: leaving with unsaved changes offers Save and leave too.
func _guard_dirty(action: Callable) -> void:
	if dirty and model != null:
		_confirm("You have unsaved changes.", "Leave without saving", action)
		if confirm != null and is_instance_valid(confirm):
			var row = confirm.find_children("*", "HBoxContainer", true, false)
			if not row.is_empty():
				var sb := _btn("Save and leave", _save_and_leave.bind(action))
				_paint(sb, GREEN)
				row[row.size() - 1].add_child(sb)
				row[row.size() - 1].move_child(sb, 0)
	else:
		action.call()


func _save_and_leave(action: Callable) -> void:
	_close_confirm()
	_save_pressed()
	# a level that has never been saved and has no name asks for one first:
	# then it stays here, and Exit works once it is saved
	if not dirty:
		action.call()
	elif level_path == "":
		_toast("Name your level to save it, then press Exit again.", 4.0)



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


func _scan_palette() -> void:
	var found := []
	for d in PALETTE_DIRS:
		_scan_tscn(d, found)
	found.sort()
	palette.clear()
	for want in PALETTE_FIRST:
		if str(want).begins_with("le:"):
			palette.append(want)
			continue
		for p in found:
			if str(p).get_file().get_basename() == want:
				palette.append(p)
	for p in found:
		var base := str(p).get_file().get_basename()
		if not PALETTE_FIRST.has(base) and not PALETTE_HIDDEN.has(base):
			palette.append(p)


# [[label, scene path, menu group]] for the teleporter "Goes to" menu.
# Titan Tower is not in it; the menu has its own entry for that.
func _level_choices() -> Array:
	var out := []
	for e in Thumbs.all_custom_levels():
		out.append([str(e[1]), str(e[0]), "Custom levels"])
	var games = (Engine.get_meta("le_game_levels") if Engine.has_meta("le_game_levels") else null)
	if not (games is Array):
		var paths := []
		_scan_tscn(GAME_LEVEL_DIR, paths)
		games = []
		for p in paths:
			var gn := Thumbs.level_name(str(p))
			if gn != "":
				games.append([p, gn])
		games.sort_custom(func(a, b): return str(a[1]).naturalnocasecmp_to(str(b[1])) < 0)
		Engine.set_meta("le_game_levels", games)
	for e in games:
		if str(e[0]) != HOME_SCENE:
			out.append([str(e[1]), str(e[0]), _tp_group_of(str(e[0]), str(e[1]))])
	return out


# =====================================================================
# UI
# =====================================================================

const GREEN := Color(0.2, 0.58, 0.3)
const BLUE := Color(0.22, 0.42, 0.75)
const RED := Color(0.7, 0.24, 0.24)
const GOLD := Color(1.0, 0.82, 0.3)
const SLATE := Color(0.2, 0.23, 0.32)
const BAR_BG := Color(0.13, 0.17, 0.3)
const PANEL_BG := Color(0.075, 0.085, 0.12)

var _grip_drag := ""


func _place_ctl(c: Control, al: float, at: float, ar: float, ab: float, ol: float, ot: float, o_r: float, ob: float) -> void:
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
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	return sb


# A solid coloured button: lighter under the mouse, outlined in gold when on.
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


func _scroll(min_h: float) -> ScrollContainer:
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(0, min_h)
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	return sc


func _vbox() -> VBoxContainer:
	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override("separation", 6)
	return vb


# A list of pictures. With a column width it is a grid that fits as many
# columns as the panel is wide (so it reflows when the panel is resized).
func _icon_list(col_w: int, icon: int) -> ItemList:
	var il := ItemList.new()
	il.focus_mode = Control.FOCUS_NONE
	il.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	il.fixed_icon_size = Vector2i(icon, icon)
	il.custom_minimum_size = Vector2(0, 160)
	il.size_flags_vertical = Control.SIZE_EXPAND_FILL
	il.add_theme_font_size_override("font_size", 15)
	if col_w > 0:
		il.icon_mode = ItemList.ICON_MODE_TOP
		il.max_columns = 0
		il.same_column_width = true
		il.fixed_column_width = col_w
		# Long names wrap onto a second line instead of being cut mid-word.
		il.max_text_lines = 2
	return il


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
	# The engine's own boxes are rounded and anti-aliased too; replace them.
	th.set_stylebox("normal", "LineEdit", _flat(Color(0.05, 0.06, 0.09), 4, Color(0.25, 0.28, 0.36), 1))
	th.set_stylebox("focus", "LineEdit", _flat(Color(0.05, 0.06, 0.09), 4, GOLD, 1))
	th.set_stylebox("read_only", "LineEdit", _flat(Color(0.08, 0.09, 0.12), 4, Color(0.2, 0.22, 0.28), 1))
	th.set_stylebox("panel", "PopupMenu", _flat(Color(0.1, 0.12, 0.18), 4, Color(0.3, 0.33, 0.42), 1))
	th.set_stylebox("hover", "PopupMenu", _flat(Color(0.4, 0.32, 0.1), 3, GOLD, 0))
	th.set_stylebox("panel", "PanelContainer", _flat(Color(0.1, 0.12, 0.18), 6, Color(0.3, 0.33, 0.42), 1))
	th.set_stylebox("panel", "TooltipPanel", _flat(Color(0.1, 0.12, 0.18), 4, Color(0.3, 0.33, 0.42), 1))
	th.set_stylebox("panel", "ItemList",_flat(Color(0.05, 0.06, 0.09), 6, Color(1, 1, 1, 0.06), 1))
	th.set_stylebox("selected", "ItemList", _flat(Color(0.4, 0.32, 0.1, 0.8), 4, GOLD, 2))
	th.set_stylebox("selected_focus", "ItemList", _flat(Color(0.4, 0.32, 0.1, 0.8), 4, GOLD, 2))
	th.set_stylebox("hovered", "ItemList", _flat(Color(1, 1, 1, 0.08), 4, Color(0, 0, 0, 0), 0))
	return th


func _panel_box(col: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.set_content_margin_all(8)
	return sb


func _build_ui() -> void:
	var layer := CanvasLayer.new()
	# Above every game overlay (TAS HUD is 100, the dev console 128, stickers 60)
	# so nothing the game draws can sit over these panels and take their clicks.
	# The sticker menu keeps an invisible click-blocking strip across the top.
	layer.layer = 150
	add_child(layer)
	ui_root = Control.new()
	_place_ctl(ui_root, 0, 0, 1, 1, 0, 0, 0, 0)
	ui_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui_root.theme = _make_theme()
	layer.add_child(ui_root)

	# ---- left panel ----
	left_panel = PanelContainer.new()
	left_panel.add_theme_stylebox_override("panel", _panel_box(PANEL_BG))
	ui_root.add_child(left_panel)
	ui_panels.append(left_panel)
	var lv := _vbox()
	left_panel.add_child(lv)
	for i in 5:    # CUSTOM BUILD (0.3): a fifth, Art
		var box := _vbox()
		box.size_flags_vertical = Control.SIZE_EXPAND_FILL
		box.visible = false
		mode_boxes.append(box)
		lv.add_child(box)
	# CUSTOM BUILD: Settings next to Controls
	var help_row := HBoxContainer.new()
	var cbtn := _btn("Controls", _show_controls)
	cbtn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	help_row.add_child(cbtn)
	var sbtn := _btn("Settings", _show_settings)
	sbtn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	help_row.add_child(sbtn)
	lv.add_child(help_row)


	# select
	var sel_box: VBoxContainer = mode_boxes[0]
	sel_box.add_child(_head("IN THIS LEVEL"))
	outliner_filter = LineEdit.new()
	outliner_filter.placeholder_text = "search"
	outliner_filter.text_changed.connect(_on_outliner_filter)
	sel_box.add_child(outliner_filter)
	var osc := _scroll(200)
	outliner_list = _vbox()
	outliner_list.add_theme_constant_override("separation", 3)
	osc.add_child(outliner_list)
	sel_box.add_child(osc)

	# terrain: blocks / background, and below them the single tiles
	var ter_box: VBoxContainer = mode_boxes[1]
	var tabs := HBoxContainer.new()
	var tab_names := ["Blocks", "Background (B)", "Slope (X)"]
	for i in tab_names.size():
		var tbtn := _btn(tab_names[i], _set_terrain_tab.bind(i))
		tbtn.toggle_mode = true
		tbtn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		terrain_tab_btns.append(tbtn)
		tabs.add_child(tbtn)
	ter_box.add_child(tabs)
	# how a drag paints: a trail under the cursor, or a filled rectangle (T)
	# (CUSTOM BUILD: under the Slope tab)
	rect_btn = _btn("", _toggle_rect_mode)
	ter_box.add_child(rect_btn)
	_show_rect_mode()
	# CUSTOM BUILD (0.3.1): hidden walls (N)
	hidden_btn = _btn("", _toggle_hidden_mode, "Blocks you paint can be walked through, and fade away while the knight is inside them (like Enigma Escape's secret passages). Any block style.")
	ter_box.add_child(hidden_btn)
	# CUSTOM BUILD (0.3.2): hide them, to edit what's behind (Shift+N)
	hidden_show_btn = _btn("", _toggle_hidden_shown, "Hides the hidden walls in the editor (see-through, outlined in purple) and locks them, so you can paint, erase and pick what's behind them without touching them. The level doesn't change.")
	ter_box.add_child(hidden_show_btn)
	_show_hidden_mode()
	terrain_ui = _icon_list(96, 40)
	terrain_ui.size_flags_stretch_ratio = 1.0
	terrain_ui.item_clicked.connect(_on_terrain_clicked)
	terrain_ui.allow_rmb_select = true
	# Blocks above, single tiles below, with a bar between them to drag.
	var split := VSplitContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	ter_box.add_child(split)
	split.add_child(terrain_ui)
	var tile_head := PanelContainer.new()
	tile_head.add_theme_stylebox_override("panel", _flat(Color(0.12, 0.14, 0.22), 6, Color(1, 1, 1, 0.08), 1))
	var tvb := _vbox()
	tile_head.add_child(tvb)
	tile_head.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tile_head.size_flags_stretch_ratio = 1.2
	split.add_child(tile_head)
	tvb.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tvb.add_child(_head("TILEMAP"))
	# CUSTOM BUILD: which box is which
	var trl := HBoxContainer.new()
	for tx in ["Layer it goes on", "Tile sheet"]:
		var tl := _lbl(tx, Color(0.7, 0.75, 0.85))
		tl.add_theme_font_size_override("font_size", 14)
		tl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		trl.add_child(tl)
	tvb.add_child(trl)
	var trow := HBoxContainer.new()
	target_opt = OptionButton.new()
	target_opt.focus_mode = Control.FOCUS_NONE
	target_opt.clip_text = true
	target_opt.fit_to_longest_item = false
	target_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	target_opt.item_selected.connect(_on_target_selected)
	trow.add_child(target_opt)
	source_opt = OptionButton.new()
	source_opt.focus_mode = Control.FOCUS_NONE
	source_opt.clip_text = true
	source_opt.fit_to_longest_item = false
	source_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	source_opt.item_selected.connect(_on_source_selected)
	trow.add_child(source_opt)
	tvb.add_child(trow)
	var asc := _scroll(120)
	asc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	atlas_ctl = Control.new()
	atlas_ctl.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	atlas_ctl.draw.connect(_draw_atlas)
	atlas_ctl.gui_input.connect(_on_atlas_input)
	asc.add_child(atlas_ctl)
	tvb.add_child(asc)

	# objects
	var obj_box: VBoxContainer = mode_boxes[2]
	var pf := LineEdit.new()
	pf.placeholder_text = "search objects"
	pf.text_changed.connect(_rebuild_palette_list)
	obj_box.add_child(pf)
	palette_filter = pf
	palette_ui = _icon_list(104, 48)
	palette_ui.item_clicked.connect(_on_palette_clicked)
	palette_ui.allow_rmb_select = true
	obj_box.add_child(palette_ui)

	# presets
	var pre_box: VBoxContainer = mode_boxes[3]
	pre_box.add_child(_head("YOUR PRESETS"))
	preset_ui = _icon_list(140, 112)
	preset_ui.item_clicked.connect(_on_preset_clicked)
	pre_box.add_child(preset_ui)
	pre_box.add_child(_hint("To make one: in Select, drag a box around some blocks and objects, then press \"Save as preset\" on the right. Click a preset, then click in the level to place it. R turns it, F mirrors it."))

	# CUSTOM BUILD (0.3): My art
	_build_art_box(mode_boxes[4])

	# ---- right panel (settings) ----
	right_panel = PanelContainer.new()
	right_panel.add_theme_stylebox_override("panel", _panel_box(PANEL_BG))
	# If its contents ever need more room than it has, grow to the left (into
	# the level), never off the right edge of the screen.
	right_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	ui_root.add_child(right_panel)
	ui_panels.append(right_panel)
	var rsc := _scroll(200)
	right_panel.add_child(rsc)
	insp = _vbox()
	rsc.add_child(insp)

	# ---- drag handles to make the side panels wider or narrower ----
	left_grip = _grip("l")
	right_grip = _grip("r")

	# ---- top bar: its own colour, with a gold line under it ----
	var bar := PanelContainer.new()
	_place_ctl(bar, 0, 0, 1, 0, 0, 0, 0, BAR_H)
	var bs := _panel_box(BAR_BG)
	bs.content_margin_top = 6
	bs.content_margin_bottom = 6
	bs.border_width_bottom = 3
	bs.border_color = GOLD
	bar.add_theme_stylebox_override("panel", bs)
	ui_root.add_child(bar)
	ui_panels.append(bar)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 6)
	bar.add_child(hb)
	var exit_btn := _btn("Exit", _on_levels_pressed)
	_paint(exit_btn, RED)
	hb.add_child(exit_btn)
	hb.add_child(_btn("Save", _save_pressed))
	hb.add_child(_btn("Save As", _show_save_as))
	var qp := _btn("Play", _quick_play)
	_paint(qp, GREEN)
	hb.add_child(qp)
	var ps := _btn("Play and Save", _play_pressed)
	_paint(ps, GREEN.darkened(0.25))
	hb.add_child(ps)
	hb.add_child(VSeparator.new())
	hb.add_child(_btn("Undo", _undo))
	hb.add_child(_btn("Redo", _redo))
	erase_btn = _btn("Erase", _toggle_eraser)
	erase_btn.toggle_mode = true
	_paint(erase_btn, Color(0.42, 0.2, 0.22))
	hb.add_child(erase_btn)
	hb.add_child(VSeparator.new())
	var names := ["1 Select", "2 Terrain", "3 Objects", "4 Presets", "5 Art"]
	for i in names.size():
		var mb := _btn(names[i], _on_mode_btn.bind(i))
		mb.toggle_mode = true
		mode_btns.append(mb)
		hb.add_child(mb)
	hb.add_child(VSeparator.new())
	hb.add_child(_lbl("Snap"))
	snap_opt = OptionButton.new()
	snap_opt.focus_mode = Control.FOCUS_NONE
	for si in SNAPS.size():
		snap_opt.add_item("%s px" % _snap_text(float(SNAPS[si])), si)
	snap_opt.select(_snap_index())
	snap_opt.item_selected.connect(func(i): _set_snap(float(SNAPS[snap_opt.get_item_id(i)])))
	hb.add_child(snap_opt)
	hb.add_child(VSeparator.new())
	title_lbl = _lbl("", Color(1, 0.92, 0.65))
	title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_lbl.clip_text = true
	hb.add_child(title_lbl)

	# ---- status bar: small, just where the mouse is ----
	var sbar := PanelContainer.new()
	_place_ctl(sbar, 0, 1, 1, 1, 0, -STATUS_H, 0, 0)
	var ss := _panel_box(Color(0.05, 0.055, 0.08))
	ss.content_margin_top = 2
	ss.content_margin_bottom = 2
	sbar.add_theme_stylebox_override("panel", ss)
	ui_root.add_child(sbar)
	ui_panels.append(sbar)
	status_lbl = _lbl("", Color(0.7, 0.75, 0.85))
	status_lbl.add_theme_font_size_override("font_size", 14)
	status_lbl.clip_text = true
	status_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var srow := HBoxContainer.new()
	srow.add_theme_constant_override("separation", 10)
	sbar.add_child(srow)
	srow.add_child(status_lbl)
	size_lbl = _lbl("", Color(0.7, 0.75, 0.85))
	size_lbl.add_theme_font_size_override("font_size", 14)
	srow.add_child(size_lbl)
	size_bar = ProgressBar.new()
	size_bar.show_percentage = false
	size_bar.custom_minimum_size = Vector2(220, 12)
	size_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	size_bar.tooltip_text = "How big the level file is, against the most the level server accepts. Bigger levels can't be shared online."
	size_bar.add_theme_stylebox_override("background", _flat(Color(0.12, 0.14, 0.2), 3, Color(1, 1, 1, 0.12), 1))
	srow.add_child(size_bar)

	toast_lbl = Label.new()
	toast_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	toast_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	toast_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	toast_lbl.add_theme_font_size_override("font_size", 22)
	toast_lbl.add_theme_color_override("font_color", Color(1, 0.95, 0.6))
	toast_lbl.add_theme_color_override("font_outline_color", Color.BLACK)
	toast_lbl.add_theme_constant_override("outline_size", 8)
	toast_lbl.visible = false
	ui_root.add_child(toast_lbl)
	# Quick Play: an invisible sheet over the whole UI so nothing can be clicked,
	# and a reminder of how to get back.
	play_blocker = Control.new()
	_place_ctl(play_blocker, 0, 0, 1, 1, 0, 0, 0, 0)
	play_blocker.mouse_filter = Control.MOUSE_FILTER_STOP
	play_blocker.visible = false
	ui_root.add_child(play_blocker)
	play_lbl = Label.new()
	play_lbl.text = "PLAYING  -  Esc or ` to go back to editing"
	play_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	play_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	play_lbl.add_theme_font_size_override("font_size", 24)
	play_lbl.add_theme_color_override("font_color", Color(0.5, 1, 0.6))
	play_lbl.add_theme_color_override("font_outline_color", Color.BLACK)
	play_lbl.add_theme_constant_override("outline_size", 8)
	play_lbl.visible = false
	ui_root.add_child(play_lbl)
	_apply_panel_widths()
	left_panel.minimum_size_changed.connect(_on_panel_min_changed)
	right_panel.minimum_size_changed.connect(_on_panel_min_changed)
	_rebuild_palette_list("")


func _grip(side: String) -> Control:
	var g := ColorRect.new()
	g.color = Color(1, 1, 1, 0.07)
	g.mouse_default_cursor_shape = Control.CURSOR_HSIZE
	g.mouse_filter = Control.MOUSE_FILTER_STOP
	g.gui_input.connect(_on_grip_input.bind(side, g))
	g.mouse_entered.connect(func(): g.color = Color(1, 0.82, 0.3, 0.5))
	g.mouse_exited.connect(func(): g.color = Color(1, 1, 1, 0.07))
	ui_root.add_child(g)
	ui_panels.append(g)
	return g


func _on_grip_input(ev, side: String, _g: Control) -> void:
	if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT:
		_grip_drag = side if ev.pressed else ""
	elif ev is InputEventMouseMotion and _grip_drag == side:
		var x := get_viewport().get_mouse_position().x
		var vw := get_viewport().get_visible_rect().size.x
		if side == "l":
			left_w = clampf(x, PANEL_MIN, minf(PANEL_MAX, vw - right_w - 200.0))
		else:
			right_w = clampf(vw - x, PANEL_MIN, minf(PANEL_MAX, vw - left_w - 200.0))
		_apply_panel_widths()


# At most once per frame. A deferred call here re-queued itself whenever the
# re-layout changed a panel's minimum size again (wrapping labels and button
# rows can do that), and Godot runs deferred calls until none are left, so
# the game could hang inside one frame. Waiting a frame can't loop.
var _panel_fix_queued := false
func _on_panel_min_changed() -> void:
	if _panel_fix_queued:
		return
	_panel_fix_queued = true
	await get_tree().process_frame
	_panel_fix_queued = false
	if is_instance_valid(left_panel) and is_instance_valid(right_panel):
		_apply_panel_widths()


func _apply_panel_widths() -> void:
	# A panel can't be narrower than what is in it; keep the numbers (and the
	# drag handles) where the panels really are, so nothing spills off screen.
	left_w = maxf(left_w, left_panel.get_combined_minimum_size().x)
	right_w = maxf(right_w, right_panel.get_combined_minimum_size().x)
	_place_ctl(left_panel, 0, 0, 0, 1, 0, BAR_H, left_w, -STATUS_H)
	_place_ctl(right_panel, 1, 0, 1, 1, -right_w, BAR_H, 0, -STATUS_H)
	_place_ctl(left_grip, 0, 0, 0, 1, left_w - 3, BAR_H, left_w + 3, -STATUS_H)
	_place_ctl(right_grip, 1, 0, 1, 1, -right_w - 3, BAR_H, -right_w + 3, -STATUS_H)
	_place_ctl(toast_lbl, 0, 0, 1, 0, left_w + 20, BAR_H + 12, -right_w - 20, BAR_H + 90)
	_place_ctl(play_lbl, 0, 1, 1, 1, left_w + 20, -96, -right_w - 20, -44)


const CONTROLS := [
	["Left click", "Select / paint / place"],
	["Right click", "Erase"],
	["Drag on empty space", "Select a group"],
	["Shift + click / drag", "Add to selection; fill a rectangle"],
	["Middle drag, WASD", "Move the view"],
	["Mouse wheel", "Zoom"],
	["1  2  3  4  5", "Select, Terrain, Objects, Presets, Art (your own pictures, block styles, recolors and spike skins)"],
	["R", "Turn a quarter"],
	["Q / E (hold)", "Turn smoothly"],
	["F", "Mirror a preset; flip a tile"],
	["V", "Flip a tile upside down"],
	["B", "Swap block <-> its background"],
	["X", "Blocks <-> slopes of the same style (R turns a slope)"],
	["K", "Slope snap on / off (an unturned slope turns to fit a nook)"],
	["N", "Hidden wall on / off: blocks you paint can be walked through and fade while the knight is inside (any block style)"],
	["Shift+N", "Hidden walls shown / hidden: hidden, they are see-through and locked, to edit what's behind them"],
	["M", "With one thing selected: open its list with it picked"],
	["C", "Clear the trail (also while playing)"],
	["Right click (while playing)", "The game's own camera view, on / off"],
	["P", "Spike paint: drag with spikes picked to lay a line of spikes along your stroke (Shift: a straight line; Alt: tips the other side)"],

	["Right click a list item", "Favourite it (moves it to the top)"],
	["G", "Next grid snap size"],
	["H", "Show / hide hitboxes (also while playing)"],
	["T", "Blocks: paint freely / fill a rectangle you drag (Shift does the other)"],
	["Tab (Shift+Tab)", "Next (previous) object, block or preset in the list"],
	["Ctrl + C / Ctrl + V", "Copy / paste"],
	["Ctrl + X", "Cut (copy, then delete)"],
	["Ctrl + D", "Duplicate"],
	["Del", "Delete selection"],
	["Arrows (Shift)", "Nudge by the grid snap (a whole block)"],

	["Ctrl (while dragging)", "Ignore the grid snap"],
	["Ctrl + click, I", "Pick the tile under the mouse"],
	["Ctrl + Z / Ctrl + Y", "Undo / redo"],
	["Ctrl + S", "Save"],
	["` (or F5)", "Play here (` or Esc to stop)"],
	["F6", "Play and Save"],
	["Esc", "Back to Select / clear selection"],
]


func _show_controls() -> void:
	_close_modal()
	var shell := _modal_shell(Vector2(820, 640))
	modal = shell[0]
	var vb: VBoxContainer = shell[1]
	# CUSTOM BUILD: a fixed size, the list scrolls, Esc or Close closes it
	var csc := _scroll(200)
	csc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	csc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vb.add_child(_head("CONTROLS  (level editor version %s)" % LeOnline.version_text(LeOnline.EDITOR_VERSION)))
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 24)
	grid.add_theme_constant_override("v_separation", 4)
	grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	for row in CONTROLS:
		var k := _lbl(str(row[0]), GOLD)
		k.add_theme_font_size_override("font_size", 17)
		grid.add_child(k)
		var d := _lbl(str(row[1]), Color(0.9, 0.92, 1))
		d.add_theme_font_size_override("font_size", 17)
		d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		d.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(d)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	csc.add_child(grid)
	vb.add_child(csc)
	var close := _btn("Close", _close_modal)
	close.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	close.custom_minimum_size = Vector2(160, 0)
	vb.add_child(close)


func _toast(msg: String, secs := 4.0) -> void:
	print("[level editor] ", msg)
	if toast_lbl == null:
		return
	toast_lbl.text = msg
	toast_lbl.visible = true
	_toast_t = secs


func _update_title() -> void:
	if title_lbl == null:
		return
	if model == null:
		title_lbl.text = ""
		return
	var t := "Unsaved level"
	if "level_name" in model:
		t = str(model.get("level_name"))
	if level_path == "":
		t += "  (not saved yet)"
	elif dirty:
		t += "  *"
	title_lbl.text = t


func _update_status() -> void:
	if status_lbl == null or model == null:
		return
	var mp := _mouse_world()
	var s := "x %d   y %d      zoom %.1f" % [roundi(mp.x), roundi(mp.y), cam.zoom.x]
	if pick_link_for != null:
		s += "      click the door this lever should work"
	elif pick_dest_for != null:
		s += "      click where the teleporter should lead"
	elif pick_photo:
		s += "      click where the thumbnail photo should be taken"
	elif not sel.is_empty() or not tsel.is_empty():
		var parts := []
		if not sel.is_empty():
			parts.append("%d object%s" % [sel.size(), "" if sel.size() == 1 else "s"])
		if not tsel.is_empty():
			parts.append("%d block%s" % [tsel.size(), "" if tsel.size() == 1 else "s"])
		s += "      " + ", ".join(parts) + " selected"
	status_lbl.text = s


# Which box on the left a tool shows. Terrain and single tiles share one; the
# eraser keeps whatever was open.
func _box_for(m: int) -> int:
	# CUSTOM BUILD (0.3): the Art panel stays open while its art is placed
	if _art_panel and (m == Mode.SELECT or m == Mode.PLACE):
		return 4
	match m:
		Mode.SELECT:
			return 0
		Mode.TERRAIN, Mode.TILE:
			return 1
		Mode.PLACE:
			return 2
		Mode.PRESET:
			# a paste uses the preset tool but keeps the panel you had open
			return _paste_box if _paste_box >= 0 else 3
		Mode.ERASE:
			if prev_mode != Mode.ERASE:
				return _box_for(prev_mode)
	return 0


func _on_mode_btn(i: int) -> void:
	_paste_box = -1
	# CUSTOM BUILD (0.3): 5 is the Art panel (with the Select tool until art is picked)
	_art_panel = i == 4
	if _art_panel:
		_set_mode(Mode.SELECT)
		_refresh_art_list()
		return
	var want: int = [Mode.SELECT, Mode.TERRAIN, Mode.PLACE, Mode.PRESET][i]
	if want == Mode.TERRAIN and mode == Mode.TILE:
		want = Mode.TILE
	_set_mode(want)


func _set_mode(m: int) -> void:
	if drag != "":
		_finish_drag()
	pick_dest_for = null
	pick_link_for = null
	pick_photo = false
	if m != Mode.PRESET:
		_paste_box = -1
	if m == Mode.ERASE and mode != Mode.ERASE:
		prev_mode = mode
	_clear_ghost()
	# The eraser is a quick detour: what you were placing is kept for when you
	# switch it off again.
	if m != Mode.PLACE and m != Mode.ERASE:
		_free_proto()
	if m != Mode.PRESET and m != Mode.ERASE:
		_free_preset()
	# Leaving the block tools for anything but the eraser puts the chosen
	# block (or tile) down, so coming back starts with nothing picked.
	if m != Mode.TERRAIN and m != Mode.TILE and m != Mode.ERASE:
		terrain_picked = false
		brush_atlas = Vector2i(-1, -1)
	# Hidden wall (N) is for the next blocks you paint: another tool puts it
	# off (the eraser, a quick detour, keeps it)
	if m != Mode.TERRAIN and m != Mode.ERASE:
		_hidden_mode_off()
	mode = m
	if m == Mode.PLACE or m == Mode.PRESET:
		_make_ghost()
	if mode_boxes.is_empty():
		return
	var box := _box_for(m)
	for i in mode_boxes.size():
		mode_boxes[i].visible = (i == box)
		mode_btns[i].set_pressed_no_signal(i == box and m != Mode.ERASE)
	erase_btn.set_pressed_no_signal(m == Mode.ERASE)
	if m != Mode.PLACE and m != Mode.ERASE:
		palette_ui.deselect_all()
	if m != Mode.PRESET and m != Mode.ERASE:
		preset_ui.deselect_all()
	if m == Mode.SELECT:
		_rebuild_outliner()
	elif m == Mode.PRESET:
		_refresh_presets()
	elif m == Mode.TERRAIN or m == Mode.TILE:
		_fill_terrain_list()
		atlas_ctl.queue_redraw()
	_rebuild_inspector()


func _refresh_all_ui() -> void:
	_update_title()
	_refresh_tile_ui()
	_rebuild_inspector()
	if mode == Mode.SELECT:
		_rebuild_outliner()


# CUSTOM BUILD: the layer box lists the layers to paint on; the spike tiles
# (a layer of their own with their own tile sheet) are picked in the tile
# sheet box instead, which then greys the layer box. _layer_idx is the layer
# chosen in the layer box; target_idx is what is painted on.
const SPIKE_ITEM := 1 << 20
var _layer_idx := 0
var _spike_mode := false


func _spike_target_idx() -> int:
	for i in tile_targets.size():
		var nd = tile_targets[i]["node"]
		if is_instance_valid(nd) and str(nd.name) == "spike_tiles":
			return i
	return -1


func _refresh_tile_ui() -> void:
	if target_opt == null:
		return
	target_opt.clear()
	var sp := _spike_target_idx()
	for i in tile_targets.size():
		if i != sp:
			target_opt.add_item(tile_targets[i]["label"], i)
	if _layer_idx < 0 or _layer_idx >= tile_targets.size() or _layer_idx == sp:
		_layer_idx = 0 if sp != 0 else (1 if tile_targets.size() > 1 else 0)
	if _spike_mode and sp < 0:
		_spike_mode = false
	target_idx = sp if _spike_mode else _layer_idx
	if target_opt.item_count > 0:
		var li := target_opt.get_item_index(_layer_idx)
		if li >= 0:
			target_opt.select(li)
	target_opt.disabled = _spike_mode
	_refresh_sources()


func _refresh_sources() -> void:
	source_opt.clear()
	# the layer's sheets (the spike tiles' own sheet is shown as one more)
	var ts = null
	if _layer_idx >= 0 and _layer_idx < tile_targets.size():
		var lv = _view_of(tile_targets[_layer_idx]["node"])
		if lv != null:
			ts = lv.tile_set
	if ts == null:
		terrain_list = []
		terrain_ui.clear()
		atlas_ctl.queue_redraw()
		return
	var pick := -1
	var rows := []    # [name, id]: Decorations and the spike tiles first
	for i in ts.get_source_count():
		var id: int = ts.get_source_id(i)
		var src = ts.get_source(id)
		if src is TileSetAtlasSource and src.texture != null:
			var sname: String = src.texture.resource_path.get_file().get_basename().capitalize()
			if sname == "Scatter":
				sname = "Decorations"
				rows.push_front([sname, id])
			else:
				rows.append([sname, id])
	if _spike_target_idx() >= 0:
		rows.insert(mini(1, rows.size()) if (not rows.is_empty() and rows[0][0] == "Decorations") else 0, ["Spike Tiles", SPIKE_ITEM])
	for r in rows:
		source_opt.add_item(str(r[0]), int(r[1]))
		if (_spike_mode and int(r[1]) == SPIKE_ITEM) or (not _spike_mode and int(r[1]) == brush_source):
			pick = source_opt.item_count - 1
	if pick < 0 and source_opt.item_count > 0:
		pick = 0
		var first := source_opt.get_item_id(0)
		if first == SPIKE_ITEM:
			_on_source_selected(0)
			return
		brush_source = first
		brush_atlas = Vector2i(-1, -1)
		brush_alt = 0
	if pick >= 0:
		source_opt.select(pick)
	# a long list scrolls instead of running off the screen
	source_opt.get_popup().max_size = Vector2i(0, 420)
	_build_terrain_list()
	_resize_atlas()


func _terrain_before(a: Array, b: Array) -> bool:
	if a[3] != b[3]:
		return not a[3]
	return a[4] < b[4]


# Terrains come from the ground layer's tileset, renamed and sorted by
# TERRAIN_INFO (Dirt first), split into solid Blocks and Background.
func _build_terrain_list() -> void:
	var prev_label := ""
	var prev_bg := false
	if terrain_idx >= 0 and terrain_idx < terrain_list.size():
		prev_label = str(terrain_list[terrain_idx][2])
		prev_bg = bool(terrain_list[terrain_idx][3])
	terrain_list = []
	var ts = null
	var gt = _target_of_kind(0)
	if gt != null:
		var gv = _view_of(gt["node"])
		if gv != null:
			ts = gv.tile_set
	if ts != null:
		for s in ts.get_terrain_sets_count():
			for t in ts.get_terrains_count(s):
				var raw := str(ts.get_terrain_name(s, t))
				var info: Array = TERRAIN_INFO.get(raw, [raw.capitalize(), false, 100])
				terrain_list.append([s, t, info[0], info[1], info[2], _terrain_icon(ts, s, t), raw])
		terrain_list.sort_custom(_terrain_before)
		# CUSTOM BUILD (0.3): block styles of your own (My art) after the
		# game's: [.., base terrain name, art id]
		var idx := Art.index()
		for aid in idx.keys():
			var base := _art_base_terrain(idx[aid])
			if base == "":
				continue
			var ids := Art.terrain_ids(ts, base)
			if ids.x < 0:
				continue
			terrain_list.append([ids.x, ids.y, "Art: " + str(idx[aid].get("name", "")), false, 900, _art_icon(str(aid)), base, str(aid)])
	terrain_idx = 0
	for i in terrain_list.size():
		if prev_label != "" and str(terrain_list[i][2]) == prev_label and bool(terrain_list[i][3]) == prev_bg:
			terrain_idx = i
	_fill_terrain_list()


# The open tab's terrains. The one being painted with is only highlighted when
# it is on this tab: opening the other tab does not change your paint.
func _fill_terrain_list() -> void:
	if terrain_ui == null:
		return
	terrain_ui.clear()
	terrain_shown = []
	for i in terrain_tab_btns.size():
		terrain_tab_btns[i].set_pressed_no_signal(i == terrain_tab)
	# CUSTOM BUILD: in slope mode only the styles that have a slope, shown as
	# their slope; favourites (right-click) first.
	var favs := []
	var rest := []
	for i in terrain_list.size():
		var tr = terrain_list[i]
		var tab_of := 1 if tr[3] else 0
		if tab_of != (1 if terrain_tab == 1 else 0):
			continue
		if slope_mode and _slope_tile(i) == null:
			continue
		if _is_fav(_terrain_fav_key(i)):
			favs.append(i)
		else:
			rest.append(i)
	for i in favs + rest:
		var tr = terrain_list[i]
		var icon = _slope_icon(i) if slope_mode else tr[5]
		var row := terrain_ui.add_item(str(tr[2]), icon)
		terrain_ui.set_item_tooltip(row, "Right-click: favourite (moves it to the top)")
		if favs.has(i):
			_mark_fav_row(terrain_ui, row)
		terrain_shown.append(i)
		if i == terrain_idx and mode == Mode.TERRAIN and terrain_picked:
			terrain_ui.select(row)


func _set_terrain_tab(i: int) -> void:
	if i != terrain_tab:
		_hidden_mode_off()    # another tab: Hidden wall (N) off
	terrain_tab = i
	# the third tab paints slopes of the chosen block style (X)
	slope_mode = i == 2
	if slope_mode and terrain_picked and _slope_tile(terrain_idx) == null:
		terrain_picked = false
	_fill_terrain_list()


# ---- CUSTOM BUILD: slopes (X switches, R turns them by quarters) ----

func _ground_tileset() -> Variant:
	var gt = _target_of_kind(0)
	if gt == null:
		return null
	var gv = _view_of(gt["node"])
	if gv == null:
		return null
	return gv.tile_set


# [source, atlas coords, flip flags] of the slope of terrain_list[idx] the way
# it is turned now, or null when that style has no slope.
func _slope_tile(idx: int) -> Variant:
	if idx < 0 or idx >= terrain_list.size() or terrain_list[idx].size() < 7 or bool(terrain_list[idx][3]):
		return null
	var info = SLOPES.get(str(terrain_list[idx][6]))
	var ts = _ground_tileset()
	if info == null or ts == null or not ts.has_source(int(info[0])):
		return null
	var src = ts.get_source(int(info[0]))
	# Always the "\" tile, mirrored for "/". The sheet's own "/" tile has a
	# 1 px notch at its low corner (its collision starts at x -7): the game
	# only uses it at the foot of a slope, and mid-slope that notch leaves the
	# corner of the block underneath sticking 1 px into the slope, where the
	# knight's slide stops. The game's own slopes use the mirrored "\" tile.
	var right := slope_rot == 0 or slope_rot == 3
	var at: Vector2i = info[1] + Vector2i(1, 0)
	if not (src is TileSetAtlasSource) or not src.has_tile(at):
		return null
	var flags := (FLIP_H if right else 0) | (FLIP_V if slope_rot >= 2 else 0)
	return [int(info[0]), at, flags]


func _slope_icon(idx: int) -> Variant:
	var info = SLOPES.get(str(terrain_list[idx][6]))
	var ts = _ground_tileset()
	if info == null or ts == null or not ts.has_source(int(info[0])):
		return terrain_list[idx][5]
	var src = ts.get_source(int(info[0]))
	var at := AtlasTexture.new()
	at.atlas = src.texture
	at.region = Rect2(src.get_tile_texture_region(info[1]))
	return at


func _toggle_slope() -> void:
	if mode != Mode.TERRAIN:
		_set_mode(Mode.TERRAIN)
	_set_terrain_tab(0 if slope_mode else 2)


# ---- CUSTOM BUILD: favourites. Right-click a block style or an object to
# move it to the top of its list; kept in user://le_favorites.cfg. ----

const FAV_FILE := "user://le_favorites.cfg"
var _favs = null    # Dictionary once loaded: key -> true


func _load_favs() -> void:
	if _favs != null:
		return
	_favs = {}
	var cf := ConfigFile.new()
	if cf.load(FAV_FILE) == OK:
		for k in cf.get_value("favorites", "keys", []):
			_favs[str(k)] = true


func _is_fav(key: String) -> bool:
	_load_favs()
	return _favs.has(key)


func _toggle_fav(key: String) -> void:
	_load_favs()
	if _favs.has(key):
		_favs.erase(key)
	else:
		_favs[key] = true
	var cf := ConfigFile.new()
	cf.set_value("favorites", "keys", _favs.keys())
	cf.save(FAV_FILE)


func _terrain_fav_key(idx: int) -> String:
	var tr = terrain_list[idx]
	if tr.size() > 7 and str(tr[7]) != "":
		return "a:" + str(tr[7])    # CUSTOM BUILD (0.3): art of your own
	return "t:%s:%d" % [str(tr[6]) if tr.size() > 6 else str(tr[2]), 1 if tr[3] else 0]


func _mark_fav_row(il: ItemList, row: int) -> void:
	il.set_item_custom_fg_color(row, GOLD)
	il.set_item_custom_bg_color(row, Color(1.0, 0.82, 0.3, 0.12))


func _on_terrain_clicked(row: int, _at: Vector2, button: int) -> void:
	if row < 0 or row >= terrain_shown.size():
		return
	if button == MOUSE_BUTTON_RIGHT:
		_toggle_fav(_terrain_fav_key(terrain_shown[row]))
		_fill_terrain_list()
		return
	if button != MOUSE_BUTTON_LEFT:
		return
	terrain_idx = terrain_shown[row]
	terrain_picked = true
	if mode != Mode.TERRAIN:
		_set_mode(Mode.TERRAIN)
	else:
		_fill_terrain_list()
	atlas_ctl.queue_redraw()


func _resize_atlas() -> void:
	var src = _cur_source()
	if src != null:
		atlas_ctl.custom_minimum_size = Vector2(src.texture.get_size()) * ATLAS_SCALE
	else:
		atlas_ctl.custom_minimum_size = Vector2.ZERO
	atlas_ctl.queue_redraw()


# CUSTOM BUILD: picking a tile sheet also picks the layer it is usually
# painted on (the layer box can still be changed afterwards): Decorations ->
# the scatter layer, background and house sheets -> the background layer, block sheets
# -> the ground layer.
func _default_layer_for(sheet: String) -> void:
	var s := sheet.to_lower()
	var want := -1
	for k in tile_targets.size():
		var t = tile_targets[k]
		if k == _spike_target_idx():
			continue
		var lname := str(t["label"]).to_lower()
		if s == "decorations":
			if lname.ends_with("scatter"):
				want = k
				break
		elif s.contains("background") or s.contains("house"):
			if int(t["kind"]) == 1:
				want = k
				break
		elif int(t["kind"]) == 0:
			want = k
			break
	if want < 0 or want == _layer_idx:
		return
	_layer_idx = want
	target_idx = want
	var li := target_opt.get_item_index(want)
	if li >= 0:
		target_opt.select(li)


func _on_target_selected(i: int) -> void:

	_layer_idx = target_opt.get_item_id(i)
	_spike_mode = false
	target_idx = _layer_idx
	target_opt.disabled = false
	_refresh_sources()


func _on_source_selected(i: int) -> void:
	var id := source_opt.get_item_id(i)
	if id == SPIKE_ITEM:
		_spike_mode = true
		target_idx = _spike_target_idx()
		target_opt.disabled = true
		var sts = _cur_tileset()
		brush_source = sts.get_source_id(0) if sts != null and sts.get_source_count() > 0 else 0
	else:
		if _spike_mode:
			_spike_mode = false
			target_idx = _layer_idx
			target_opt.disabled = false
		brush_source = id
		_default_layer_for(source_opt.get_item_text(i))
	brush_atlas = Vector2i(-1, -1)
	brush_multi = []
	brush_alt = 0
	_resize_atlas()


func _draw_atlas() -> void:
	var src = _cur_source()
	if src == null:
		return
	var sz := Vector2(src.texture.get_size()) * ATLAS_SCALE
	atlas_ctl.draw_rect(Rect2(Vector2.ZERO, sz), Color(0.1, 0.1, 0.13))
	atlas_ctl.draw_texture_rect(src.texture, Rect2(Vector2.ZERO, sz), false)
	if mode == Mode.TILE:
		for t in (brush_multi if brush_multi.size() > 1 else [brush_atlas]):
			if src.has_tile(t):
				var r: Rect2i = src.get_tile_texture_region(t)
				atlas_ctl.draw_rect(Rect2(Vector2(r.position) * ATLAS_SCALE, Vector2(r.size) * ATLAS_SCALE), GOLD, false, 2.0)


# Picking a single tile switches painting to it; the block lists lose their
# highlight until you pick a block again.
# CUSTOM BUILD: several tiles picked at once (Shift / Ctrl+click on the sheet)
var brush_multi: Array = []        # their atlas coords; empty = one tile (brush_atlas)
var brush_anchor := Vector2i(-1, -1)
var _brush_origin := Vector2i.ZERO # where a stroke began: groups repeat from there


func _multi_min() -> Vector2i:
	var mn := Vector2i(1 << 20, 1 << 20)
	for t in brush_multi:
		mn = Vector2i(mini(mn.x, t.x), mini(mn.y, t.y))
	return mn


func _multi_size() -> Vector2i:
	var mn := _multi_min()
	var mx := mn
	for t in brush_multi:
		mx = Vector2i(maxi(mx.x, t.x), maxi(mx.y, t.y))
	return mx - mn + Vector2i.ONE


func _on_atlas_input(ev) -> void:
	if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
		var src = _cur_source()
		if src == null:
			return
		var px: Vector2 = ev.position / ATLAS_SCALE
		var step: Vector2i = src.texture_region_size + src.separation
		if step.x <= 0 or step.y <= 0:
			return
		var c := Vector2i(floori((px.x - src.margins.x) / step.x), floori((px.y - src.margins.y) / step.y))
		var base: Vector2i = src.get_tile_at_coords(c)
		if base != Vector2i(-1, -1):
			# CUSTOM BUILD: Shift+click picks every tile in the rectangle from
			# the last tile clicked to this one; Ctrl+click adds or removes one
			# tile. Painting then stamps them all together, as laid out here.
			var had := brush_atlas != Vector2i(-1, -1) and mode == Mode.TILE
			if ev.shift_pressed and had:
				var a0: Vector2i = brush_anchor
				brush_multi = []
				for x in range(mini(a0.x, base.x), maxi(a0.x, base.x) + 1):
					for y in range(mini(a0.y, base.y), maxi(a0.y, base.y) + 1):
						var tc := Vector2i(x, y)
						if src.has_tile(tc):
							brush_multi.append(tc)
			elif ev.ctrl_pressed and had:
				if brush_multi.is_empty():
					brush_multi = [brush_atlas]
				if brush_multi.has(base):
					if brush_multi.size() > 1:
						brush_multi.erase(base)
				else:
					brush_multi.append(base)
			else:
				brush_multi = []
				brush_anchor = base
			if brush_multi.size() > 1:
				brush_xform = 0
			brush_atlas = base if brush_multi.is_empty() else brush_multi[0]
			brush_alt = 0
			if mode != Mode.TILE:
				_set_mode(Mode.TILE)
			terrain_ui.deselect_all()
			atlas_ctl.queue_redraw()


func _palette_label(p: String) -> String:
	if p == INVISIBLE_BLOCK:
		return "Invisible Block"
	if p == BARRIER:
		return "Barrier"
	if p == GRAVITY:
		return "Gravity Changer"
	if PALETTE_NAMES.has(p):
		return str(PALETTE_NAMES[p])
	var base := p.get_file().get_basename()
	if PALETTE_NAMES.has(base):
		return str(PALETTE_NAMES[base])
	return base.capitalize()


func _rebuild_palette_list(filter: String) -> void:
	if palette_ui == null:
		return
	palette_ui.clear()
	var f := filter.strip_edges().to_lower()
	# CUSTOM BUILD: favourites (right-click) first
	var favs := []
	var rest := []
	for path in palette:
		if _is_fav("o:" + str(path)):
			favs.append(path)
		else:
			rest.append(path)
	for path in favs + rest:
		var p: String = path
		var label := _palette_label(p)
		if f != "" and not label.to_lower().contains(f):
			continue
		var i := palette_ui.add_item(label, _icon_for(p))
		palette_ui.set_item_metadata(i, p)
		palette_ui.set_item_tooltip_enabled(i, false)
		if favs.has(path):
			_mark_fav_row(palette_ui, i)
		if not _rendered.has(p) and not _icon_jobs.has(p) and _needs_render(p):
			_icon_jobs.append(p)


# Pictures for the objects list that a single sprite can't show: objects built
# from other objects (spikes on a spike platform), and spikes in colourblind
# mode. Each is drawn once from a script-less copy, one per frame, and swapped
# into the list.
var _icon_jobs: Array = []
var _icon_busy := false
var _rendered: Dictionary = {}


func _needs_render(path: String) -> bool:
	if path.begins_with("le:"):
		return false
	if path.get_file().get_basename() == "spikes":
		return bool(Utils.color_blind_mode)
	var ps = load(path)
	if ps is PackedScene:
		var st = ps.get_state()
		for i in range(1, st.get_node_count()):
			if st.get_node_instance(i) != null:
				return true
	return false


func _next_icon_job() -> void:
	if _icon_busy or _icon_jobs.is_empty():
		return
	_icon_busy = true
	var p := str(_icon_jobs.pop_front())
	var tex = await _render_icon(p)
	_icon_busy = false
	_rendered[p] = true
	if tex != null:
		_icon_cache[p] = tex
		if palette_ui != null:
			for i in palette_ui.item_count:
				if str(palette_ui.get_item_metadata(i)) == p:
					palette_ui.set_item_icon(i, tex)


func _render_icon(path: String) -> Variant:
	var ps = load(path)
	if not (ps is PackedScene):
		return null
	var m = ps.instantiate()
	if m == null:
		return null
	var v = m.duplicate(0)
	if v == null or not (v is CanvasItem):
		m.free()
		if v != null:
			v.free()
		return null
	Thumbs.sanitize(v)
	Thumbs.fixup_tree(m, v, null, _skin, bool(Utils.color_blind_mode))
	m.free()
	v.process_mode = Node.PROCESS_MODE_DISABLED
	var sv := SubViewport.new()
	sv.size = Vector2i(96, 96)
	sv.transparent_bg = true
	sv.disable_3d = true
	sv.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST
	sv.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(sv)
	sv.add_child(v)
	var acc := [Rect2(), false, Rect2(), false]
	_acc_rect(v, acc, 0)
	var r: Rect2 = acc[0] if acc[1] else Rect2(-8, -8, 16, 16)
	var c := Camera2D.new()
	sv.add_child(c)
	c.position = r.get_center().round()
	var z := maxf(1.0, floorf(88.0 / maxf(1.0, maxf(r.size.x, r.size.y))))
	c.zoom = Vector2(z, z)
	c.make_current()
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img: Image = sv.get_texture().get_image()
	sv.queue_free()
	if img == null or img.is_empty():
		return null
	# just the drawn part, so it fills its slot in the list like the others
	var used := img.get_used_rect()
	if used.size.x > 0 and used.size.y > 0:
		img = img.get_region(used)
	return ImageTexture.create_from_image(img)


func _on_palette_clicked(i: int, _at: Vector2, button: int) -> void:
	if button == MOUSE_BUTTON_LEFT:
		_start_place(str(palette_ui.get_item_metadata(i)))
	elif button == MOUSE_BUTTON_RIGHT:
		# CUSTOM BUILD: favourite / unfavourite
		_toggle_fav("o:" + str(palette_ui.get_item_metadata(i)))
		_rebuild_palette_list(palette_filter.text if palette_filter != null else "")


func _refresh_presets() -> void:
	if preset_ui == null:
		return
	preset_ui.clear()
	for path in _list_presets():
		var p: String = path
		var tex: Texture2D = null
		var png := ProjectSettings.globalize_path(_preset_png(p))
		if FileAccess.file_exists(png):
			var img := Image.load_from_file(png)
			if img != null and not img.is_empty():
				tex = ImageTexture.create_from_image(img)
		var i := preset_ui.add_item(p.get_file().get_basename().capitalize(), tex)
		preset_ui.set_item_metadata(i, p)
		preset_ui.set_item_tooltip_enabled(i, false)
		if preset.has("path") and str(preset["path"]) == p:
			preset_ui.select(i)


func _on_preset_clicked(i: int, _at: Vector2, button: int) -> void:
	if button == MOUSE_BUTTON_LEFT:
		_choose_preset(str(preset_ui.get_item_metadata(i)))


# Thumbnail for a scene, read from its packed data: the first visible sprite.
# Nothing is instantiated, so no script runs.
func _icon_for(path: String) -> Variant:
	if _icon_cache.has(path):
		return _icon_cache[path]
	if path == INVISIBLE_BLOCK:
		# grey with a dotted edge, the way invisible blocks are drawn in the level
		var ib := Image.create(16, 16, false, Image.FORMAT_RGBA8)
		for y in 16:
			for x in 16:
				var rim := (x == 0 or y == 0 or x == 15 or y == 15) and (x + y) % 4 < 2
				ib.set_pixel(x, y, Color(0.85, 0.9, 1.0) if rim else Color(0.6, 0.7, 0.85, 0.35))
		var it := ImageTexture.create_from_image(ib)
		_icon_cache[path] = it
		return it
	if path == BARRIER:
		# red and white stripes, the way barriers are drawn in the level
		var img := Image.create(16, 16, false, Image.FORMAT_RGBA8)
		for y in 16:
			for x in 16:
				img.set_pixel(x, y, Color(0.95, 0.3, 0.3) if ((x + y) / 4) % 2 == 0 else Color(1, 1, 1, 0.85))
		var bt := ImageTexture.create_from_image(img)
		_icon_cache[path] = bt
		return bt
	if path == SPAWN:
		# CUSTOM BUILD (0.2.6): the knight in the skin you wear (_skin)
		if _skin is Texture2D:
			var st := AtlasTexture.new()
			st.atlas = _skin
			st.region = Rect2(Vector2.ZERO, Vector2(_skin.get_size()) / Vector2(6, 7))
			_icon_cache[path] = st
			return st
		return null
	if path == GRAVITY:
		# a blue box with an arrow pointing up
		var gi := Image.create(16, 16, false, Image.FORMAT_RGBA8)
		for y in 16:
			for x in 16:
				var edge := x == 0 or y == 0 or x == 15 or y == 15
				var arrow := (x >= 7 and x <= 8 and y >= 4 and y <= 12) or (y >= 3 and y <= 6 and absi(x * 2 - 15) <= (y - 2) * 2)
				gi.set_pixel(x, y, Color(0.45, 0.75, 1.0) if edge or arrow else Color(0.3, 0.55, 1.0, 0.35))
		var gt := ImageTexture.create_from_image(gi)
		_icon_cache[path] = gt
		return gt
	# CUSTOM BUILD (0.3)
	if path == DARKNESS:
		# a dark box with a small light in the middle
		var di := Image.create(16, 16, false, Image.FORMAT_RGBA8)
		for y in 16:
			for x in 16:
				var edge := x == 0 or y == 0 or x == 15 or y == 15
				var d := Vector2(x - 7.5, y - 7.5).length()
				var c := Color(0.6, 0.55, 0.95) if edge else Color(0.05, 0.05, 0.12, 0.9)
				if not edge and d < 3.2:
					c = Color(0.95, 0.85, 0.5, 1.0 - d / 4.0)
				di.set_pixel(x, y, c)
		var dt := ImageTexture.create_from_image(di)
		_icon_cache[path] = dt
		return dt
	if path == ROOM:
		# a yellow frame, the way camera rooms are drawn in the level
		var ri := Image.create(16, 16, false, Image.FORMAT_RGBA8)
		for y in 16:
			for x in 16:
				var rim := x <= 1 or y <= 3 or x >= 14 or y >= 12
				var tab := y <= 3 and x <= 7
				ri.set_pixel(x, y, Color(1, 0.85, 0.2) if tab else (Color(1, 0.85, 0.2, 0.75) if rim else Color(1, 0.85, 0.2, 0.08)))
		var rt := ImageTexture.create_from_image(ri)
		_icon_cache[path] = rt
		return rt
	var tex: Variant = null
	var ps = load(path)
	if ps is PackedScene:
		var st = ps.get_state()
		for n in st.get_node_count():
			var type := str(st.get_node_type(n))
			if type != "Sprite2D" and type != "AnimatedSprite2D" and type != "TextureRect":
				continue
			var nm := str(st.get_node_name(n))
			if nm == "blind_obscure" or nm == "interact_icon":
				continue
			var props := {}
			for k in st.get_node_property_count(n):
				props[str(st.get_node_property_name(n, k))] = st.get_node_property_value(n, k)
			if props.get("visible", true) == false:
				continue
			tex = _icon_from_props(type, props)
			if tex != null:
				break
	_icon_cache[path] = tex
	return tex


func _icon_from_props(type: String, props: Dictionary) -> Variant:
	if type == "AnimatedSprite2D":
		var sf = props.get("sprite_frames")
		if not (sf is SpriteFrames):
			return null
		var anim = props.get("animation", &"default")
		if not sf.has_animation(anim):
			var names = sf.get_animation_names()
			if names.is_empty():
				return null
			anim = names[0]
		if sf.get_frame_count(anim) == 0:
			return null
		return sf.get_frame_texture(anim, 0)
	var t = props.get("texture")
	if not (t is Texture2D):
		return null
	var region: Variant = null
	if props.get("region_enabled", false) == true and props.get("region_rect") is Rect2:
		region = props.get("region_rect")
	else:
		var hf := maxi(1, int(props.get("hframes", 1)))
		var vf := maxi(1, int(props.get("vframes", 1)))
		if hf > 1 or vf > 1:
			var fs := Vector2(t.get_size()) / Vector2(hf, vf)
			var fr := int(props.get("frame", 0))
			region = Rect2(Vector2(fr % hf, fr / hf) * fs, fs)
	if region == null:
		return t
	var at := AtlasTexture.new()
	at.atlas = t
	at.region = region
	return at


# Terrains with grass on top: their picture is a top-edge tile, so it is clear
# that painting them gives a grassy surface, not plain brown dirt.
const GRASS_TERRAINS := ["dirt", "snow", "dead_grass", "dirt_knight", "underground_stone", "space"]


# A tile that is the top surface of a block of its terrain: nothing of its own
# terrain above it, its own terrain left, right and below.
func _is_top_tile(td) -> bool:
	var t: int = td.terrain
	var above := [TileSet.CELL_NEIGHBOR_TOP_SIDE, TileSet.CELL_NEIGHBOR_TOP_LEFT_CORNER, TileSet.CELL_NEIGHBOR_TOP_RIGHT_CORNER]
	var around := [TileSet.CELL_NEIGHBOR_LEFT_SIDE, TileSet.CELL_NEIGHBOR_RIGHT_SIDE, TileSet.CELL_NEIGHBOR_BOTTOM_SIDE,
		TileSet.CELL_NEIGHBOR_BOTTOM_LEFT_CORNER, TileSet.CELL_NEIGHBOR_BOTTOM_RIGHT_CORNER]
	if not td.is_valid_terrain_peering_bit(TileSet.CELL_NEIGHBOR_TOP_SIDE):
		return false
	for b in above:
		if td.is_valid_terrain_peering_bit(b) and td.get_terrain_peering_bit(b) == t:
			return false
	for b in around:
		if td.is_valid_terrain_peering_bit(b) and td.get_terrain_peering_bit(b) != t:
			return false
	return true


# One tile per terrain to show in lists, preferring a "middle" tile (every
# side is the same terrain) over an edge piece.
func _terrain_icon(ts, tset: int, terrain: int) -> Variant:
	var id: int = ts.get_instance_id()
	if not _terrain_icon_cache.has(id):
		var found := {}
		for i in ts.get_source_count():
			var src = ts.get_source(ts.get_source_id(i))
			if not (src is TileSetAtlasSource) or src.texture == null:
				continue
			for k in src.get_tiles_count():
				var coords: Vector2i = src.get_tile_id(k)
				var td = src.get_tile_data(coords, 0)
				if td == null or td.terrain_set < 0 or td.terrain < 0:
					continue
				var key := Vector2i(td.terrain_set, td.terrain)
				var center := true
				for bit in 16:
					if not td.has_method("is_valid_terrain_peering_bit"):
						center = false
						break
					if td.is_valid_terrain_peering_bit(bit) and td.get_terrain_peering_bit(bit) != td.terrain:
						center = false
						break
				var tkey := Vector2i(-1 - td.terrain_set, td.terrain)
				if not found.has(tkey) and _is_top_tile(td):
					var tat := AtlasTexture.new()
					tat.atlas = src.texture
					tat.region = Rect2(src.get_tile_texture_region(coords))
					found[tkey] = [tat, true]
				if not found.has(key) or (center and not found[key][1]):
					var at := AtlasTexture.new()
					at.atlas = src.texture
					at.region = Rect2(src.get_tile_texture_region(coords))
					found[key] = [at, center]
		_terrain_icon_cache[id] = found
	var hit = _terrain_icon_cache[id].get(Vector2i(tset, terrain))
	# grassy terrains show their top surface (kept under a key of their own)
	if GRASS_TERRAINS.has(str(ts.get_terrain_name(tset, terrain))):
		var top = _terrain_icon_cache[id].get(Vector2i(-1 - tset, terrain))
		if top != null:
			hit = top
	if hit == null:
		return null
	return hit[0]


func _on_outliner_filter(_t: String) -> void:
	_rebuild_outliner()


func _title_of(n) -> String:
	# CUSTOM BUILD (0.3): camera rooms are numbered; with one, it is the camera area
	if _is_room(n):
		var rs := _rooms()
		if rs.size() <= 1:
			return "Camera Area"
		return "Room %d" % (rs.find(n) + 1)
	if n == _find_player():
		return "Player Spawn"
	# CUSTOM BUILD (0.3): a picture of your own goes by its name
	if n is Sprite2D and n.has_meta("le_art_id"):
		var ae = Art.entry_for(n)
		return str(ae.get("name", "Art")) if ae is Dictionary else "Art"
	var base := _base_of(n)
	if base == "start_zone":
		return "Timer Start"
	var shown := ""
	if n.has_meta("le_barrier"):
		shown = "Invisible Block" if bool(n.get_meta("le_block", false)) else "Barrier"
	elif _is_grav(n):
		shown = "Gravity Changer"
	elif _is_dark(n):
		shown = "Darkness Box"
	elif PALETTE_NAMES.has(base):
		shown = str(PALETTE_NAMES[base])
	if shown == "":
		return _nice_name(n)
	# keep the number Godot gave a second copy: "race_item2" -> "Race Menu 2"
	var raw := str(n.name)
	var i := raw.length()
	while i > 0 and raw[i - 1] >= "0" and raw[i - 1] <= "9":
		i -= 1
	if i < raw.length():
		shown += " " + raw.substr(i)
	return shown


# The list on the left in Select: real things only, by plain name. Tile layers
# and the folders objects are grouped in are left out.
func _rebuild_outliner() -> void:
	if outliner_list == null:
		return
	for c in outliner_list.get_children():
		outliner_list.remove_child(c)
		c.queue_free()
	if model == null:
		return
	var f := outliner_filter.text.strip_edges().to_lower()
	var nodes := []
	_collect_owned(model, nodes)
	var shown := 0
	var total := 0
	for n in nodes:
		if not _is_thing(n) or _view_of(n) == null:
			continue
		var label := _title_of(n)
		if f != "" and not label.to_lower().contains(f):
			continue
		total += 1
		if shown >= 250:
			continue
		var b := _btn(label, _on_outliner_pick.bind(n))
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.clip_text = true
		outliner_list.add_child(b)
		shown += 1
	if total > shown:
		outliner_list.add_child(_hint("...and %d more. Type to search." % (total - shown)))


func _on_outliner_pick(n) -> void:
	if not is_instance_valid(n) or n.get_parent() == null:
		return
	_set_sel([n])
	_focus_on(n)


# ---- settings panel ----

# A number field: type a value, or step it with - / +. (The engine's SpinBox
# also changes its value when you drag on its arrows, faster the further you
# drag, so values ran away. These only ever move by `step`.)
# Number fields that follow their object while it is dragged or turned:
# [LineEdit, getter]. Filled by the settings panel, emptied when it rebuilds.
var _live: Array = []


func _live_add(spin: Control, getter: Callable) -> void:
	var le = spin.get_child(1) if spin.get_child_count() > 1 else null
	if le is LineEdit:
		_live.append([le, getter])


func _refresh_live() -> void:
	for e in _live:
		var le = e[0]
		if not is_instance_valid(le) or le.has_focus():
			continue
		var v = e[1].call()
		if v is float or v is int:
			le.text = _num_text(float(v), float(le.get_meta("le_step", 1.0)), bool(le.get_meta("le_decimal", false)))


func _spin(val: float, step: float, cb: Callable, decimal := false) -> Control:
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 2)
	hb.size_flags_horizontal = Control.SIZE_SHRINK_END
	hb.set_meta("le_compact", true)
	var le := LineEdit.new()
	le.custom_minimum_size = Vector2(52, 0)
	# A decimal value always shows its decimals ("5.0"), so it's clear that
	# fractions are allowed.
	le.set_meta("le_decimal", decimal)
	le.set_meta("le_step", step)
	le.text = _num_text(val, step, decimal)
	le.text_submitted.connect(_spin_typed.bind(le, step, cb))
	le.focus_exited.connect(_spin_left.bind(le, step, cb))
	var minus := _btn("-", _spin_step.bind(le, -step, step, cb))
	var plus := _btn("+", _spin_step.bind(le, step, step, cb))
	for b in [minus, plus]:
		b.custom_minimum_size = Vector2(24, 0)
	hb.add_child(minus)
	hb.add_child(le)
	hb.add_child(plus)
	return hb


func _num_text(v: float, step: float, decimal := false) -> String:
	var places := 0
	var s := step
	while s < 1.0 and places < 4:
		s *= 10.0
		places += 1
	if decimal:
		places = maxi(places, 1)
	elif places == 0 and is_equal_approx(v, roundf(v)):
		return str(int(roundf(v)))
	else:
		places = maxi(places, 2)
	return ("%." + str(places) + "f") % v


func _spin_step(le: LineEdit, delta: float, step: float, cb: Callable) -> void:
	var v := snappedf(float(le.text) + delta, step)
	le.text = _num_text(v, step, bool(le.get_meta("le_decimal", false)))
	cb.call(v)


func _spin_typed(t: String, le: LineEdit, step: float, cb: Callable) -> void:
	if not t.strip_edges().is_valid_float():
		return
	var v := float(t)
	le.text = _num_text(v, step, bool(le.get_meta("le_decimal", false)))
	get_viewport().gui_release_focus()
	cb.call(v)


func _spin_left(le: LineEdit, step: float, cb: Callable) -> void:
	if is_instance_valid(le) and le.text.strip_edges().is_valid_float():
		cb.call(float(le.text))


# How far - / + move a value. Whole numbers unless the value lives in a small range.
# Numbers that may not go below 0.
const NON_NEGATIVE := ["fuse_seconds", "respawn_time", "shoot_every", "ball_speed", "medallion_freeze_time",
	"shoot_min", "shoot_max", "speed_min", "speed_max"]
const STEPS := {"phase_offset": 0.05, "scale": 0.1, "respawn_time": 0.1, "shoot_every": 0.5, "ball_speed": 5.0,
	"shoot_min": 0.5, "shoot_max": 0.5, "speed_min": 5.0, "speed_max": 5.0}


func _step_for(prop: String, fallback: float) -> float:
	return float(STEPS.get(prop, fallback))


# A labelled setting. The label takes most of the spare width, so it stays on
# one line while there is room; squeeze the panel and it wraps (between words,
# never inside one) while the field keeps the width it needs.
func _row(label: String, editor: Control) -> void:
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 8)
	var text := str(PROP_LABELS.get(label, label.capitalize()))
	var l := _lbl(text)
	l.add_theme_font_size_override("font_size", 16)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var widest := 0.0
	for word in text.split(" ", false):
		widest = maxf(widest, ThemeDB.fallback_font.get_string_size(word, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x)
	l.custom_minimum_size = Vector2(ceilf(widest) + 2.0, 0)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.size_flags_stretch_ratio = 3.0
	hb.add_child(l)
	if editor.has_meta("le_compact"):
		# number fields only take the room their digits need
		editor.size_flags_horizontal = Control.SIZE_SHRINK_END
	elif editor is OptionButton or editor is MenuButton or editor.has_meta("le_wide"):
		# a dropdown shows more of its choice the wider it is: give it the room
		editor.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		editor.size_flags_stretch_ratio = 3.0
		l.size_flags_stretch_ratio = 1.0
	else:
		editor.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		editor.size_flags_stretch_ratio = 1.0
	hb.add_child(editor)
	insp.add_child(hb)


func _paint_toggle(b: Button, on: bool) -> void:
	b.text = "Yes" if on else "No"
	var col := Color(0.45, 1.0, 0.55) if on else Color(1.0, 0.6, 0.55)
	for nm in ["font_color", "font_pressed_color", "font_hover_color", "font_hover_pressed_color"]:
		b.add_theme_color_override(nm, col)


func _on_toggle(on: bool, b: Button, cb: Callable) -> void:
	_paint_toggle(b, on)
	cb.call(on)


# A Yes / No switch you can actually see on the dark panel.
func _toggle(on: bool, cb: Callable) -> Button:
	var b := Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.toggle_mode = true
	b.button_pressed = on
	_paint_toggle(b, on)
	b.toggled.connect(_on_toggle.bind(b, cb))
	return b


# A dropdown: labels shown, values stored. `icons` is optional.
func _choice(labels: Array, values: Array, current, cb: Callable, icons := []) -> OptionButton:
	var ob := OptionButton.new()
	ob.focus_mode = Control.FOCUS_NONE
	ob.clip_text = true
	ob.fit_to_longest_item = false
	var vals := values.duplicate()
	var found := -1
	for i in labels.size():
		if i < icons.size() and icons[i] is Texture2D:
			ob.add_icon_item(icons[i], str(labels[i]))
		else:
			ob.add_item(str(labels[i]))
		if typeof(vals[i]) == typeof(current) and vals[i] == current:
			found = i
	if found < 0:
		ob.add_item("(other) " + str(current))
		vals.append(current)
		found = ob.item_count - 1
	ob.select(found)
	ob.item_selected.connect(func(i): cb.call(vals[i]))
	return ob


func _commit_text(n, prop: String, t: String, as_name: bool) -> void:
	if not is_instance_valid(n):
		return
	if as_name:
		if t.strip_edges() == "":
			return
		_set_prop(n, prop, StringName(t))
	else:
		_set_prop(n, prop, t)
	if prop == "level_name":
		_update_title()


func _add_prop_row(n: Node, prop: String, label: String, step: float) -> void:
	var val = n.get(prop)
	match typeof(val):
		TYPE_BOOL:
			_row(label, _toggle(val, func(on): _set_prop(n, prop, on)))
		TYPE_INT:
			# CUSTOM BUILD (0.3): some whole numbers have bounds (INT_RANGES)
			if INT_RANGES.has(prop):
				var lim: Array = INT_RANGES[prop]
				var on_num := func(x):
					_set_prop(n, prop, clampi(roundi(float(x)), int(lim[0]), int(lim[1])))
					_rebuild_inspector.call_deferred()
				_row(label, _spin(val, 5.0, on_num))
			else:
				_row(label, _spin(val, 1.0, func(x): _set_prop(n, prop, int(x))))
		TYPE_FLOAT:
			# CUSTOM BUILD: some numbers can't be negative
			var fs: Control
			if NON_NEGATIVE.has(prop):
				fs = _spin(val, _step_for(prop, step), _set_nonneg.bind(n, prop), true)
			else:
				fs = _spin(val, _step_for(prop, step), func(x): _set_prop(n, prop, float(x)), prop != "rotation_degrees")
			_live_add(fs, func(): return n.get(prop))
			_row(label, fs)
		TYPE_STRING, TYPE_STRING_NAME:
			var le := LineEdit.new()
			le.text = str(val)
			# CUSTOM BUILD (0.2.6): a text box takes the row's room, like a
			# dropdown (see _row), so a level name fits instead of being cut off
			le.set_meta("le_wide", true)
			var as_name := typeof(val) == TYPE_STRING_NAME
			le.text_submitted.connect(func(t): _commit_text(n, prop, t, as_name))
			le.focus_exited.connect(func(): _commit_text(n, prop, le.text, as_name))
			_row(label, le)
		TYPE_VECTOR2:
			var hb := HBoxContainer.new()
			hb.set_meta("le_compact", true)
			var sx := _spin(val.x, _step_for(prop, step), func(x): _set_prop(n, prop, Vector2(x, n.get(prop).y)))
			var sy := _spin(val.y, _step_for(prop, step), func(y): _set_prop(n, prop, Vector2(n.get(prop).x, y)))
			_live_add(sx, func(): return n.get(prop).x)
			_live_add(sy, func(): return n.get(prop).y)
			hb.add_child(sx)
			hb.add_child(sy)
			_row(label, hb)
		TYPE_COLOR:
			var cp := ColorPickerButton.new()
			cp.focus_mode = Control.FOCUS_NONE
			cp.color = val
			cp.custom_minimum_size = Vector2(60, 28)
			cp.popup_closed.connect(func(): _set_prop(n, prop, cp.color))
			_row(label, cp)
		_:
			pass


# Small drawn icons (the game font has no play / stop symbols).
func _icon_tex(kind: String) -> Texture2D:
	var key := "icon:" + kind
	if _icon_cache.has(key):
		return _icon_cache[key]
	var img := Image.create(20, 20, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var white := Color(1, 1, 1)
	for y in 20:
		for x in 20:
			var on := false
			if kind == "play":
				# a triangle pointing right
				on = x >= 5 and x <= 16 and absf(y - 9.5) <= (16 - x) * 0.55
			elif kind == "stop":
				on = x >= 5 and x <= 14 and y >= 5 and y <= 14
			elif kind == "folder":
				# a tab on the top left and the folder's body, with a line
				# across for the flap
				on = (x >= 2 and x <= 8 and y >= 4 and y <= 6) or (x >= 2 and x <= 17 and y >= 6 and y <= 16)
				if y == 9 and x >= 3 and x <= 16:
					on = false

			if on:
				img.set_pixel(x, y, white)
	var tex := ImageTexture.create_from_image(img)
	_icon_cache[key] = tex
	return tex


func _music_row(n: Node, prop: String) -> void:
	# CUSTOM BUILD (0.3): other mp3s registered (camera rooms' own) aren't the
	# level's: only its own is listed
	var keys: Array = []
	for k in Sounds.music.keys():
		if not str(k).begins_with("le_mp3_") or str(k) == str(n.get(prop)):
			keys.append(k)
	keys.sort()
	var labels := []
	for k in keys:
		labels.append("Your mp3" if str(k).begins_with("le_mp3_") else str(k).capitalize())
	var hb := HBoxContainer.new()
	hb.set_meta("le_wide", true)    # a dropdown: give it the row's room (see _row)
	var ob := _choice(labels, keys, n.get(prop), func(v): _set_prop(n, prop, v))
	ob.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(ob)
	# CUSTOM BUILD: your own mp3 (kept inside the level, so it travels with it)
	if n == model:
		var mb := _btn("", _pick_mp3)
		mb.icon = _icon_tex("folder")
		mb.tooltip_text = "Use your own mp3"
		mb.custom_minimum_size = Vector2(40, 0)
		hb.add_child(mb)
	var pb := _btn("", _toggle_music_preview.bind(n, prop))
	pb.icon = _icon_tex("stop" if _previewing_music else "play")
	pb.custom_minimum_size = Vector2(40, 0)
	_paint(pb, RED if _previewing_music else GREEN)
	hb.add_child(pb)
	_row(prop, hb)


# ---- CUSTOM BUILD: your own music ----
# An mp3 up to Thumbs.MP3_MAX (10 MB) is stored in the
# level file itself (root meta le_music_mp3) so players get it with the level.
# The level server limits a level file to LeOnline.SCENE_CAP (20 MB).

var mp3_dialog: FileDialog = null
var _mp3_target = null    # CUSTOM BUILD (0.3): a camera room picking its own mp3; null = the level


func _pick_mp3(target = null) -> void:
	_mp3_target = target
	if mp3_dialog == null:
		mp3_dialog = FileDialog.new()
		mp3_dialog.access = FileDialog.ACCESS_FILESYSTEM
		mp3_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
		mp3_dialog.use_native_dialog = true
		mp3_dialog.filters = PackedStringArray(["*.mp3 ; MP3 music"])
		mp3_dialog.file_selected.connect(_on_mp3_file)
		ui_root.add_child(mp3_dialog)
	mp3_dialog.popup_centered(Vector2i(1000, 700))


func _on_mp3_file(path: String) -> void:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		_toast("Could not read that file.")
		return
	var size := f.get_length()
	if size > Thumbs.MP3_MAX:
		_toast("That mp3 is %.1f MB; the limit is %.1f MB. Use a shorter or lower quality one." % [size / 1048576.0, Thumbs.MP3_MAX / 1048576.0], 8.0)
		return
	var raw := f.get_buffer(size)
	var test := AudioStreamMP3.new()
	test.data = raw
	if test.get_length() <= 0.0:
		_toast("That isn't a usable mp3 file.")
		return
	if _previewing_music:
		Sounds.stop_music()
		_previewing_music = false
	# CUSTOM BUILD (0.3): a camera room's own mp3
	if _mp3_target != null and is_instance_valid(_mp3_target) and _is_room(_mp3_target):
		var room = _mp3_target
		var rb64 := Marshalls.raw_to_base64(raw)
		if Thumbs.register_mp3(rb64) == "":
			_toast("Could not use that mp3.")
			return
		_begin_group()
		_set_meta_undo(room, "le_music_mp3", rb64)
		_set_meta_undo(room, "le_music", null)
		_end_group()
		_rebuild_inspector()
		_toast("Your mp3 plays in %s (%.1f MB)." % [_title_of(room), size / 1048576.0], 4.0)
		return
	model.set_meta("le_music_mp3", Marshalls.raw_to_base64(raw))
	var key := Thumbs.register_music(model)
	if key == "":
		_toast("Could not use that mp3.")
		return
	_set_prop(model, "main_music", key)
	_mark_dirty()
	_rebuild_inspector()
	_toast("Your mp3 is the level's music (%.1f MB)." % (size / 1048576.0), 4.0)


func _toggle_music_preview(n: Node, prop: String) -> void:
	if _previewing_music:
		Sounds.stop_music()
		_previewing_music = false
	else:
		var track = n.get(prop)
		if Sounds.music.has(track):
			Sounds.load_starting_music([track], 1, -10)
			_previewing_music = true
	_rebuild_inspector()


# ---- teleporter destinations ----

const TP_GROUPS := ["Challenge levels", "Custom levels", "Training levels", "Secret levels", "Expert levels",
	"Halloween", "Christmas", "Misc"]


func _tp_group_of(path: String, shown: String) -> String:
	return Thumbs.game_group(path, shown)


func _tp_label(loc: String) -> String:
	if loc.begins_with("pos:"):
		return "Custom coordinates"
	if loc == SELECT_SCENE:
		return "Level editor screen"
	if loc == HOME_SCENE:
		return "Titan Tower"
	if loc == "":
		return "(nowhere)"
	for c in _level_choices():
		if str(c[1]) == loc:
			return str(c[0])
	return loc.get_file().get_basename().capitalize()


# "Goes to": a menu with custom coordinates in this level, Titan Tower,
# Phoenixheart, and a sub-menu per kind of level.
func _location_row(n: Node) -> void:
	var cur := str(n.get("location"))
	# CUSTOM BUILD: first choose where: a spot in this level, or another level
	var here := cur.begins_with("pos:")
	var seg := HBoxContainer.new()
	var b1 := _btn("A spot in this level", _start_pick_dest.bind(n))
	var b2 := _btn("Another level", _tp_to_level.bind(n))
	for b in [b1, b2]:
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		seg.add_child(b)
	_paint(b1, BLUE if here else SLATE)
	_paint(b2, SLATE if here else BLUE)
	insp.add_child(seg)
	if here:
		insp.add_child(_hint("Sends the knight to a spot in this level (%s). Click \"A spot in this level\" to pick a new one." % cur.substr(4)))
		_row("Show arrival in editor", _toggle(bool(n.get_meta("le_show_dest", true)), _set_show_dest.bind(n)))
		return
	var mb := MenuButton.new()
	mb.text = _tp_label(cur)
	mb.flat = false
	mb.focus_mode = Control.FOCUS_NONE
	mb.clip_text = true
	mb.alignment = HORIZONTAL_ALIGNMENT_LEFT
	var pop := mb.get_popup()
	var values := []
	# CUSTOM BUILD: back to the level editor's level select (new teleporters'
	# default)
	pop.add_item("Level editor screen", values.size())
	values.append(SELECT_SCENE)
	pop.add_item("Titan Tower", values.size())
	values.append(HOME_SCENE)
	# Phoenixheart is part of the same tower scene; the game puts you back
	# where your tower run was.
	pop.add_item("Phoenixheart", values.size())
	values.append(HOME_SCENE)
	pop.add_separator()
	var subs := {}
	for g in TP_GROUPS:
		subs[g] = PopupMenu.new()
	for c in _level_choices():
		var g := str(c[2])
		if subs.has(g):
			subs[g].add_item(str(c[0]), values.size())
			values.append(str(c[1]))
	for g in TP_GROUPS:
		var sp: PopupMenu = subs[g]
		if sp.item_count == 0:
			sp.free()
			continue
		sp.id_pressed.connect(_on_location_id.bind(values, n))
		pop.add_submenu_node_item(g, sp)
	pop.id_pressed.connect(_on_location_id.bind(values, n))
	_row("location", mb)


func _tp_to_level(n) -> void:
	if is_instance_valid(n) and str(n.get("location")).begins_with("pos:"):
		_set_prop(n, "location", HOME_SCENE)
		_rebuild_inspector.call_deferred()


func _on_location_id(id: int, values: Array, n) -> void:
	if id < 0 or id >= values.size() or not is_instance_valid(n):
		return
	var v := str(values[id])
	if v == "pick":
		_start_pick_dest(n)
	else:
		_set_prop(n, "location", v)
		_rebuild_inspector.call_deferred()


func _set_show_dest(on: bool, n) -> void:
	if is_instance_valid(n):
		n.set_meta("le_show_dest", on)
		if n != place_proto:
			_mark_dirty()


func _set_nonneg(x, n: Node, prop: String) -> void:
	var fv := maxf(0.0, float(x))
	_set_prop(n, prop, fv)
	if fv != float(x):
		_rebuild_inspector.call_deferred()


# Turning custom timing on starts from the game's own fuse, so the number

# shown is where you'd begin; 0 is an instant explosion.
func _set_fuse_custom(on: bool, n) -> void:
	if not is_instance_valid(n):
		return
	_set_prop(n, "custom_fuse", on)
	if on and n.has_method("game_fuse"):
		_set_prop(n, "fuse_seconds", snappedf(float(n.game_fuse()), 0.1))
	_rebuild_inspector.call_deferred()


func _set_ctl_enabled(c: Node, on: bool) -> void:
	if c is LineEdit:
		c.editable = on
	if c is Button:
		c.disabled = not on
	if c is Control:
		c.modulate = Color(1, 1, 1, 1) if on else Color(1, 1, 1, 0.4)
	for k in c.get_children():
		_set_ctl_enabled(k, on)


func _set_int(v, n: Node, prop: String) -> void:
	_set_prop(n, prop, int(v))


func _set_any(v, n: Node, prop: String) -> void:
	_set_prop(n, prop, v)


# A cannon's "Random" switch and its numbers. Random (the property at 0, as
# the game does it): the range it picks from; off: the one number, starting
# halfway along that range.
func _cannon_rows(n: Node, nm: String) -> void:
	var timing := nm == "shoot_every"
	var lo := "shoot_min" if timing else "speed_min"
	var hi := "shoot_max" if timing else "speed_max"
	var step := _step_for(nm, 1.0)
	var rnd := float(n.get(nm)) <= 0.0
	var flip := func(on: bool) -> void:
		var mid := (float(n.get(lo)) + float(n.get(hi))) * 0.5
		_set_prop(n, nm, 0.0 if on else maxf(step, snappedf(mid, step)))
		_rebuild_inspector.call_deferred()
	_row("Random time between shots" if timing else "Random ball speed", _toggle(rnd, flip))
	if not rnd:
		_row(nm, _spin(float(n.get(nm)), step, _set_nonneg.bind(n, nm), timing))
		return
	for k in [lo, hi]:
		if timing:
			_row(k, _spin(float(n.get(k)), step, _set_nonneg.bind(n, k), true))
		else:
			_row(k, _spin(float(n.get(k)), step, func(x): _set_prop(n, k, maxi(0, roundi(float(x))))))


# How many different looks a moving platform's "textures" holds (up to the
# names in PLATFORM_NAMES).
func _platform_looks(n: Node) -> int:
	var texs = n.get("textures")
	if not (texs is Array):
		return PLATFORM_NAMES.size()
	var seen := {}
	var count := 0
	for i in mini(texs.size(), PLATFORM_NAMES.size()):
		if not seen.has(texs[i]):
			seen[texs[i]] = true
			count = i + 1
	return count


# One row per value the object's script exposes, as the friendliest widget for it.
func _script_rows(n: Node) -> void:
	var script_path := ""
	var sc = n.get_script()
	if sc != null:
		script_path = str(sc.resource_path)
	var is_tp: bool = n.get("location") is String
	var is_grav := _is_grav(n)
	for p in n.get_property_list():
		var u: int = p["usage"]
		if (u & PROPERTY_USAGE_SCRIPT_VARIABLE) == 0 or (u & PROPERTY_USAGE_EDITOR) == 0 or (u & PROPERTY_USAGE_STORAGE) == 0:
			continue
		var nm := str(p["name"])
		var val = n.get(nm)
		if HIDDEN_PROPS.has(nm):
			continue
		# CUSTOM BUILD (0.3.2): a spring's path only with Moving on
		if n.get("moving") is bool and not n.get("moving") and nm in ["distance", "phase_time", "phase_offset"]:
			continue
		# a gravity changer's numbers go under its size (see below)
		if is_grav and (GRAV_VALUES.has(nm) or nm in ["custom_values", "values_set", "preset"]):
			continue
		# CUSTOM BUILD: its Gravity is a choice of Normal, Low and the level's
		# own named gravities, with its numbers right under it
		if is_grav and nm == "gravity_mode":
			if _multi_nodes.size() > 1:
				_grav_choice_row(n)    # (several selected: no size rows)
			continue
		if nm == "type" and val is String:
			continue    # an interactable's kind ("teleporter", "lever"): not a setting
		# CUSTOM BUILD (0.2.6): a bed only bounces in editor levels (bed.gd):
		# it never breaks, and has no level to send the knight to
		if _base_of(n) == "bed" and nm in ["max_health", "infinite", "bed_level", "bed_texture"]:
			continue
		if is_tp and nm == "unlocked":
			continue    # every teleporter works
		if nm == "respawn_time" and int(n.get("respawn_mode")) != 2:
			continue    # only a timer orb has a time
		if _multi_nodes.size() > 1 and (nm == "main_music" or nm == "location"):
			continue    # (music and destinations are set one at a time)
		# CUSTOM BUILD: a lava block's own fuse: a switch, and its number
		# (greyed while the switch is off)
		if nm == "custom_fuse":
			continue    # (old levels only; the number alone is the setting now)
		# CUSTOM BUILD: a cannon's shots and ball speed: random between two
		# numbers (the game's own to start with) or one fixed number
		if nm in ["shoot_min", "shoot_max", "speed_min", "speed_max"]:
			continue
		# CUSTOM BUILD: a cannon is turned round with R; its own Reverse
		# Direction shows only where an older level has it on, to turn it off
		if nm == "reversed_direction" and _base_of(n) == "cannon" and not bool(val):
			continue
		if nm == "shoot_every" or nm == "ball_speed":
			_cannon_rows(n, nm)
			continue
		if nm == "fuse_seconds":
			# CUSTOM BUILD: starts at the game's 0.5 s; set to the hundredth
			var fz := _spin(float(val), 0.01, _set_nonneg.bind(n, "fuse_seconds"), true)
			_row("fuse_seconds", fz)
			continue
		if nm == "main_music":
			_music_row(n, nm)
		elif nm == "location" and val is String:
			_location_row(n)
		elif nm == "type" and val is int and script_path.ends_with("spikes.gd"):
			_row("Style", _choice(SPIKE_NAMES, range(SPIKE_NAMES.size()), val, _set_int.bind(n, nm)))
		elif nm == "texture_index" and val is int:
			# CUSTOM BUILD: only the looks the platform has (the slope platform
			# has one, twice: no Style row; a bigger index left it without a
			# picture in the game)
			var looks := _platform_looks(n)
			if looks > 1:
				_row(nm, _choice(PLATFORM_NAMES.slice(0, looks), range(looks), mini(val, looks - 1), _set_int.bind(n, nm)))
		elif nm == "moving" and val is bool:
			# CUSTOM BUILD (0.3.2): a spring's Moving switch (its path rows come and go)
			_row("Moving", _toggle(val, _set_moving.bind(n)))
		elif nm == "akamaru" and val is bool:
			# CUSTOM BUILD (0.3.1): the finish is the flag or Akamaru (challenge_finish.gd)
			_row("Look", _choice(["Flag", "Akamaru"], [false, true], val, _set_any.bind(n, nm)))
		elif nm == "phase_time" and (val is float or val is int):
			# CUSTOM BUILD: a moving platform's phase_time is seconds per loop,
			# so a bigger number was slower. Shown as loops a minute instead
			# (the default 6 s is 10; 6000 is the old 0.01 s).
			var sp := _spin(60.0 / maxf(0.0001, float(val)), 1.0, func(x): _set_prop(n, nm, 60.0 / clampf(float(x), 0.01, 60000.0)), true)
			_live_add(sp, func(): return 60.0 / maxf(0.0001, float(n.get(nm))))
			_row("le_speed", sp)
		elif int(p["hint"]) == PROPERTY_HINT_ENUM and (val is int or val is String):

			var labels := []
			var values := []
			var parts: PackedStringArray = str(p["hint_string"]).split(",")
			for i in parts.size():
				var bits: PackedStringArray = parts[i].split(":")
				labels.append(bits[0].strip_edges())
				if val is String:
					values.append(bits[0].strip_edges())
				elif bits.size() > 1:
					values.append(int(bits[1]))
				else:
					values.append(i)
			var on_pick := _set_any.bind(n, nm)
			if nm == "respawn_mode":
				# the time row comes and goes with the kind of orb
				on_pick = func(v):
					_set_any(v, n, nm)
					_rebuild_inspector.call_deferred()
			_row(nm, _choice(labels, values, val, on_pick))
		else:
			_add_prop_row(n, nm, nm, 1.0)
	if _multi_nodes.size() > 1:
		# several at once: just the plain settings
		return
	if _base_of(n) == "lever":
		_lever_rows(n)
	if _base_of(n) == "spring":
		# Mod build: turned sideways, a spring's launch lifts max speed (on, as
		# before) or fades with air drag (off: Mod API's player, _le_spring_drag)
		_row("Sideways launch raises max speed", _toggle(not bool(n.get_meta("le_no_speed", false)), _set_spring_speed.bind(n)))
	if MOVERS.has(_base_of(n)) and _moves(n):
		_row("Reverse direction", _toggle(bool(n.get_meta("le_reverse", false)), _set_reverse.bind(n)))
	if Thumbs.SPIKE_FACES.has(_base_of(n)):
		_spike_face_rows(n)
	if _base_of(n) == "door":
		_door_rows(n)
	if _base_of(n) == "sign":
		_sign_rows(n)
	if _is_oneway(n):
		var lrow := _spin(_oneway_len(n), 8.0, func(x): _change_oneway(n, maxf(16.0, snappedf(float(x), 8.0)), n.position))
		_live_add(lrow, func(): return _oneway_len(n))
		_row("Length (px)", lrow)
	if _is_box(n):
		var sz := _barrier_size(n)
		var wrow := _spin(sz.x, 1.0, _on_barrier_w.bind(n))
		var hrow := _spin(sz.y, 1.0, _on_barrier_h.bind(n))
		_live_add(wrow, func(): return _barrier_size(n).x)
		_live_add(hrow, func(): return _barrier_size(n).y)
		_row("Width", wrow)
		_row("Height", hrow)
	# CUSTOM BUILD: a gravity changer's gravity and its numbers go last
	if is_grav:
		_grav_choice_row(n)



# Dropdown of block terrains with their pictures. `first` is the label of the
# "no change" entry (value -1).
func _terrain_choice(current: int, cb: Callable, first: String) -> OptionButton:
	var labels := [first]
	var values := [-1]
	var icons := [null]
	for i in terrain_list.size():
		if terrain_list[i][3]:
			continue
		# CUSTOM BUILD (0.3): art styles live on layers of their own, so they
		# aren't offered for changing blocks on the ground layer
		if terrain_list[i].size() > 7 and str(terrain_list[i][7]) != "":
			continue
		labels.append(terrain_list[i][2])
		values.append(i)
		icons.append(terrain_list[i][5])
	return _choice(labels, values, current, cb, icons)


func _set_preset_terrain(v) -> void:
	preset_terrain = int(v)


func _on_retile(v) -> void:
	_retile_selection(int(v))


func _background_row() -> void:
	var bg = model.get_node_or_null("background")
	if not (bg is TextureRect):
		return
	var labels := []
	var values := []
	var cur := ""
	if bg.texture != null:
		cur = str(bg.texture.resource_path)
		if cur == "":
			cur = "custom"
			labels.append("Your picture")
			values.append("custom")
	for b in BACKGROUNDS:
		labels.append(b[0])
		values.append(b[1])
	labels.append("Choose a picture file...")
	values.append("file")
	_row("Background", _choice(labels, values, cur, _on_background_chosen))


func _on_background_chosen(v) -> void:
	var s := str(v)
	if s == "file":
		_pick_background_file()
		_rebuild_inspector()
	elif s == "":
		_set_background(null)
	elif s != "custom":
		_set_background(load(s))


# ---- thumbnail photo spot ----
#
# The level select screen shows a screenshot of each level, taken at the spot
# stored here (meta "le_photo": the middle of the shot), or at the spawn.

func _photo_center() -> Variant:
	var p = (model.get_meta("le_photo") if model.has_meta("le_photo") else null)
	if p is Vector2:
		return p
	return null


func _set_photo(p) -> void:
	if p == null:
		if model.has_meta("le_photo"):
			model.remove_meta("le_photo")
	else:
		model.set_meta("le_photo", p)
	_mark_dirty()
	_rebuild_inspector()


func _change_photo(p) -> void:
	var old = _photo_center()
	_set_photo(p)
	_push_undo(_set_photo.bind(old), _set_photo.bind(p))


func _start_pick_photo() -> void:
	_set_sel([])
	pick_photo = true
	_toast("Click where the thumbnail photo should be taken. Esc cancels.", 6.0)


func _finish_pick_photo(pos: Vector2) -> void:
	pick_photo = false
	# a spot just chosen is shown; its switch in Level settings hides it again
	model.set_meta("le_photo_shown", true)
	_change_photo(pos.round())
	_toast("Photo spot set.", 1.5)


# Editor-only: shows or hides the photo frame (kept in the level file).
func _set_photo_shown(on: bool) -> void:
	model.set_meta("le_photo_shown", on)
	_mark_dirty()


func _reset_photo() -> void:
	_change_photo(null)


func _head(text: String) -> Label:
	var l := _lbl(text, Color(1, 0.85, 0.35))
	l.add_theme_font_size_override("font_size", 20)
	l.clip_text = true
	return l


func _rebuild_inspector() -> void:
	if insp == null:
		return
	_live = []
	_multi_nodes = []
	for c in insp.get_children():
		insp.remove_child(c)
		c.queue_free()
	if model == null:
		return
	var live := []
	for m in sel:
		if is_instance_valid(m) and m.get_parent() != null:
			live.append(m)
	sel = live

	# about to place an object: set it up before it goes down
	if mode == Mode.PLACE:
		if place_proto == null or not is_instance_valid(place_proto):
			insp.add_child(_head("OBJECTS"))
			insp.add_child(_hint("Pick an object on the left."))
			return
		insp.add_child(_head("PLACING: " + _proto_title().to_upper()))
		if _is_room(place_proto):
			insp.add_child(_hint("Click a free spot to add a camera room one screen big. Rooms can touch but not overlap; rooms side by side share a wall. The camera jumps to a room when the knight walks into it."))
			return
		if _is_dark(place_proto):
			insp.add_child(_hint("Inside the box the screen goes dark around the knight. Leaving it goes back to the room's darkness."))
		if place_proto.has_meta("le_art_id"):
			_art_rows(place_proto)    # CUSTOM BUILD (0.3)
		if place_proto.has_meta("le_spawn"):
			insp.add_child(_hint("Click to move the level's player spawn there. There is only ever one."))
			return
		if _proto_is_spikes():
			var spb := _btn("Spike paint: ON (P)" if spike_paint else "Spike paint: off (P)", _toggle_spike_paint)
			_paint(spb, BLUE if spike_paint else SLATE)
			insp.add_child(spb)

		if place_proto is Node2D:
			_rotation_row(place_proto)
		_script_rows(place_proto)
		return

	if mode == Mode.PRESET:
		if not preset.has("root"):
			insp.add_child(_head("PRESETS"))
			insp.add_child(_hint("Pick a preset on the left."))
			return
		insp.add_child(_head(str(preset["name"]).to_upper()))
		var solid := 0
		for e in preset["tiles"]:
			if int(e[0]) == 0:
				solid += 1
		insp.add_child(_hint("%d blocks, %d objects. R turns it, F mirrors it." % [preset["tiles"].size(), preset["root"].get_child_count()]))
		if solid > 0:
			_row("Blocks", _terrain_choice(preset_terrain, _set_preset_terrain, "Keep as saved"))
		if str(preset.get("path", "")) != "":
			var pdel := _btn("Delete this preset", _delete_preset)
			_paint(pdel, RED)
			insp.add_child(pdel)
		return

	# a group, or any blocks
	if sel.size() > 1 or not tsel.is_empty():
		insp.add_child(_head("SELECTION"))
		insp.add_child(_hint("%d objects, %d blocks" % [sel.size(), tsel.size()]))
		insp.add_child(_btn("Turn a quarter (R)", _rotate_sel))
		var hb := HFlowContainer.new()
		hb.add_child(_btn("Copy (Ctrl+C)", _copy_sel))
		hb.add_child(_btn("Duplicate (Ctrl+D)", _copy_and_paste))
		for b in hb.get_children():
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		insp.add_child(hb)
		var gdel := _btn("Delete (Del)", _delete_sel)
		_paint(gdel, RED)
		insp.add_child(gdel)
		insp.add_child(_btn("Save as preset...", _prompt.bind("Name this preset", "", _save_preset)))
		# CUSTOM BUILD: all of one kind: their settings, set for all at once
		if tsel.is_empty() and _same_kind(sel):
			insp.add_child(HSeparator.new())
			insp.add_child(_head("ALL %d: %s" % [sel.size(), _title_of(sel[0]).to_upper()]))
			_multi_nodes = sel.duplicate()
			_script_rows(sel[0])
		if not tsel.is_empty():
			insp.add_child(HSeparator.new())
			_row("Change blocks to", _terrain_choice(-1, _on_retile, "Choose a block type..."))
		return

	if sel.size() == 1 and _is_room(sel[0]):
		_room_rows(sel[0])    # CUSTOM BUILD (0.3)
		return

	if sel.size() == 1:
		var n: Node = sel[0]
		insp.add_child(_head(_title_of(n).to_upper()))
		if _deletable(n):
			var ob := HFlowContainer.new()
			ob.add_child(_btn("Duplicate", _copy_and_paste))
			ob.add_child(_btn("Place copies", _start_stamp.bind(n)))
			var odel := _btn("Delete", _delete_sel)
			_paint(odel, RED)
			ob.add_child(odel)
			for b in ob.get_children():
				b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			insp.add_child(ob)
		if n is Node2D:
			_add_prop_row(n, "position", "position", 1.0)
			_rotation_row(n)
			if _rot_kind(n) == "free" and _base_of(n) != "sign":
				_add_prop_row(n, "scale", "scale", 0.1)
		elif n is Control:
			_add_prop_row(n, "position", "position", 1.0)
			_add_prop_row(n, "size", "size", 1.0)
		if n.has_meta("le_art_id"):
			_art_rows(n)    # CUSTOM BUILD (0.3)
		if n == _find_player():
			# The knight has a long list of tuning values. Keep them out of
			# the way until asked for.
			var tb := _btn("Hide player settings" if _spawn_cfg else "Show player settings", _toggle_spawn_cfg)
			insp.add_child(tb)
			if not _spawn_cfg:
				return
		_script_rows(n)
		return

	# nothing selected: the level itself
	insp.add_child(_head("LEVEL SETTINGS"))
	_script_rows(model)
	# CUSTOM BUILD: background, camera and thumbnail photo are in Settings
	insp.add_child(HSeparator.new())
	insp.add_child(_btn("Background, camera, photo...", _show_settings))


# CUSTOM BUILD: the level's setup rows, built into the Settings window (the
# row helpers add to `insp`, so it is pointed at the window while they run).
func _level_setup_rows(box: VBoxContainer) -> void:
	var keep := insp
	insp = box
	_level_gravity_rows(box)
	box.add_child(HSeparator.new())
	# CUSTOM BUILD (0.3): the level's darkness (le_runtime.gd)
	box.add_child(_head("DARKNESS"))
	_row("Default darkness (%)", _spin(_level_darkness(), 5.0, _set_level_darkness))
	box.add_child(_hint("0 is none; the game's own dark sections are about 83. Camera rooms and Darkness Boxes (Objects) can change it in places."))
	box.add_child(HSeparator.new())
	# CUSTOM BUILD: Ctrl+R and the clock (LevelBase.prep_reset_time_keep)
	_row("Ctrl+R restarts the timer the first time through", _toggle(bool(model.get_meta("le_reset_time", false)), _set_reset_time))
	box.add_child(_hint("Off: as in the game, Ctrl+R keeps the clock running until you have finished the level once."))
	# CUSTOM BUILD: how fast the camera follows the knight (the camera's
	# position_smoothing_speed; the game's is 5)
	var cspd := _spin(float(model.get_meta("le_cam_speed", 5.0)), 0.5, _set_cam_speed, true)
	_row("Camera follow speed", cspd)
	box.add_child(_hint("Higher keeps up with a fast knight. 5 is the game's own; 0 locks the camera to the knight."))
	# CUSTOM BUILD: the level's double jump (player.le_no_double_jump)
	_row("Double jump", _toggle(not bool(model.get_meta("le_no_double_jump", false)), _set_double_jump))
	box.add_child(_hint("Off: the knight has only its first jump; jump orbs still give one more."))
	box.add_child(HSeparator.new())
	# CUSTOM BUILD: the check for blocks next to slopes (_check_block_edges)
	box.add_child(_lbl("Blocks next to slopes"))
	var chk := HBoxContainer.new()
	var b1 := _btn("Check", _check_block_edges.bind(false))
	var b2 := _btn("Fix", _check_block_edges.bind(true))
	for b in [b1, b2]:
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		chk.add_child(b)
	box.add_child(chk)
	box.add_child(HSeparator.new())
	box.add_child(_head("LEVEL"))
	_background_row()
	box.add_child(HSeparator.new())
	box.add_child(_lbl("Camera"))
	box.add_child(_btn("Fit camera to placed terrain" if _rooms().size() <= 1 else "Fit room 1 to placed terrain", func(): _close_modal(); _fit_bounds()))
	var cl0 = model.get_node_or_null("camera_limits")
	if cl0 is Control and (_walls_of(cl0, "l").is_empty() or _walls_of(cl0, "r").is_empty()):
		box.add_child(_btn("Add side barriers", func(): _close_modal(); _add_side_barriers()))
	box.add_child(HSeparator.new())
	box.add_child(_lbl("Thumbnail photo"))
	var ph := HFlowContainer.new()
	ph.add_child(_btn("Choose spot...", func(): _close_modal(); _start_pick_photo()))
	if _photo_center() != null:
		ph.add_child(_btn("Use spawn", func(): _close_modal(); _reset_photo()))
	for b in ph.get_children():
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_child(ph)
	if _photo_center() != null:
		_row("Show photo frame in editor", _toggle(bool(model.get_meta("le_photo_shown", false)), _set_photo_shown))
	insp = keep


# ---- CUSTOM BUILD (0.3): darkness and camera room settings ----

# A meta changed as one undo step (val null: taken off).
func _apply_meta(n, key: String, val) -> void:
	if n == null or not is_instance_valid(n):
		return
	if val == null:
		if n.has_meta(key):
			n.remove_meta(key)
	else:
		n.set_meta(key, val)
	_mark_dirty()
	overlay.queue_redraw()


func _set_meta_undo(n, key: String, val) -> void:
	if n == null or not is_instance_valid(n):
		return
	var old = n.get_meta(key) if n.has_meta(key) else null
	if typeof(old) == typeof(val) and old == val:
		return
	_apply_meta(n, key, val)
	_push_undo(_apply_meta.bind(n, key, old), _apply_meta.bind(n, key, val))


# The level's default darkness, 0-100. Levels from before 0.3 had only the
# on / off "Darkness around player" (player_blind), which is the game's 83.
func _level_darkness() -> float:
	if model.has_meta("le_darkness"):
		return clampf(float(model.get_meta("le_darkness")), 0.0, 100.0)
	return DARK_GAME if bool(model.get("player_blind")) else 0.0


func _set_level_darkness(x) -> void:
	var v := clampf(roundf(float(x)), 0.0, 100.0)
	_begin_group()
	if bool(model.get("player_blind")):
		_set_prop(model, "player_blind", false)
	_set_meta_undo(model, "le_darkness", v if v > 0.0 else null)
	_end_group()


func _room_rows(room) -> void:
	var first := str(room.name) == "camera_limits"
	insp.add_child(_head(_title_of(room).to_upper()))
	var r := _room_rect(room)
	var pos_hb := HBoxContainer.new()
	pos_hb.set_meta("le_compact", true)
	var sx := _spin(r.position.x, TILE, func(x): _room_field(room, "x", x))
	var sy := _spin(r.position.y, TILE, func(y): _room_field(room, "y", y))
	_live_add(sx, func(): return room.position.x)
	_live_add(sy, func(): return room.position.y)
	pos_hb.add_child(sx)
	pos_hb.add_child(sy)
	_row("position", pos_hb)
	var size_hb := HBoxContainer.new()
	size_hb.set_meta("le_compact", true)
	var sw := _spin(r.size.x, TILE, func(x): _room_field(room, "w", x))
	var sh := _spin(r.size.y, TILE, func(y): _room_field(room, "h", y))
	_live_add(sw, func(): return room.size.x)
	_live_add(sh, func(): return room.size.y)
	size_hb.add_child(sw)
	size_hb.add_child(sh)
	_row("size", size_hb)
	insp.add_child(HSeparator.new())
	# camera follow speed
	var own_spd: bool = room.has_meta("le_cam_speed")
	_row("Own camera follow speed", _toggle(own_spd, func(on): _set_meta_undo(room, "le_cam_speed", float(model.get_meta("le_cam_speed", 5.0)) if on else null); _rebuild_inspector.call_deferred()))
	if own_spd:
		_row("Camera follow speed", _spin(float(room.get_meta("le_cam_speed")), 0.5, func(x): _set_meta_undo(room, "le_cam_speed", maxf(0.0, float(x))), true))
	# darkness
	var own_dark: bool = room.has_meta("le_darkness")
	_row("Own darkness", _toggle(own_dark, func(on): _set_meta_undo(room, "le_darkness", _level_darkness() if on else null); _rebuild_inspector.call_deferred()))
	if own_dark:
		_row("Darkness (%)", _spin(float(room.get_meta("le_darkness")), 5.0, func(x): _set_meta_undo(room, "le_darkness", clampf(roundf(float(x)), 0.0, 100.0))))
	# music
	_room_music_row(room)
	# walls
	if _walls_of(room, "l").is_empty() or _walls_of(room, "r").is_empty():
		insp.add_child(HSeparator.new())
		insp.add_child(_btn("Add side walls", _add_room_walls.bind(room)))
	if not first:
		insp.add_child(HSeparator.new())
		var del := _btn("Delete this room (Del)", _delete_room.bind(room))
		_paint(del, RED)
		insp.add_child(del)


# A number typed in a room's position or size: snapped to the block grid,
# refused when it would overlap another room.
func _room_field(room, which: String, x) -> void:
	if room == null or not is_instance_valid(room):
		return
	var v := snappedf(float(x), TILE)
	var r := _room_rect(room)
	match which:
		"x":
			r.position.x = v
		"y":
			r.position.y = v
		"w":
			r.size.x = maxf(v, MIN_CAM.x)
		"h":
			r.size.y = maxf(v, MIN_CAM.y)
	_change_room_rect(room, r)
	_rebuild_inspector.call_deferred()


func _room_track_key(room) -> String:
	if room.has_meta("le_music_mp3"):
		var k := Thumbs.register_mp3(str(room.get_meta("le_music_mp3")))
		if k != "":
			return k
	if room.has_meta("le_music"):
		return str(room.get_meta("le_music"))
	return str(model.get("main_music"))


func _room_music_row(room) -> void:
	var keys := []
	for k in Sounds.music.keys():
		if not str(k).begins_with("le_mp3_"):
			keys.append(str(k))
	keys.sort()
	var labels := ["Same as the level"]
	var vals := [""]
	for k in keys:
		labels.append(str(k).capitalize())
		vals.append(k)
	var cur := ""
	if room.has_meta("le_music_mp3"):
		labels.append("This room's mp3")
		vals.append("mp3")
		cur = "mp3"
	elif room.has_meta("le_music"):
		cur = str(room.get_meta("le_music"))
	var hb := HBoxContainer.new()
	hb.set_meta("le_wide", true)
	var ob := _choice(labels, vals, cur, _set_room_music.bind(room))
	ob.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(ob)
	var mb := _btn("", _pick_mp3.bind(room))
	mb.icon = _icon_tex("folder")
	mb.tooltip_text = "Use your own mp3 in this room"
	mb.custom_minimum_size = Vector2(40, 0)
	hb.add_child(mb)
	var pb := _btn("", _toggle_room_preview.bind(room))
	pb.icon = _icon_tex("stop" if _previewing_music else "play")
	pb.custom_minimum_size = Vector2(40, 0)
	_paint(pb, RED if _previewing_music else GREEN)
	hb.add_child(pb)
	_row("Music", hb)


func _set_room_music(v, room) -> void:
	var k := str(v)
	if k == "mp3" or not is_instance_valid(room):
		return
	_begin_group()
	_set_meta_undo(room, "le_music", null if k == "" else k)
	_set_meta_undo(room, "le_music_mp3", null)
	_end_group()
	_rebuild_inspector.call_deferred()


func _toggle_room_preview(room) -> void:
	if _previewing_music:
		Sounds.stop_music()
		_previewing_music = false
	else:
		var t := _room_track_key(room)
		if Sounds.music.has(t):
			Sounds.load_starting_music([t], 1, -10)
			_previewing_music = true
	_rebuild_inspector()


# Selected objects that are all the same kind (and may have their settings
# edited together).
func _same_kind(nodes: Array) -> bool:
	if nodes.size() < 2:
		return false
	var key0 := ""
	for m in nodes:
		if not is_instance_valid(m) or m == _find_player():
			return false
		var key := str(m.scene_file_path)
		if key == "":
			key = "gravity" if _is_grav(m) else ("darkness" if _is_dark(m) else ("barrier" if m.has_meta("le_barrier") else ""))
		if key == "" or (key0 != "" and key != key0):
			return false
		key0 = key
	return true


# ---- how things may turn ----

# "none": no rotation (air recovery orbs, the leaderboard, boxes, the knight,
# the start line); "quarter": 0 / 90 / 180 / 270 only (platforms); "free".
func _rot_kind(n) -> String:
	if n == null or not is_instance_valid(n):
		return "none"
	if _is_box(n) or _is_room(n) or n == _find_player():
		return "none"
	var base := _base_of(n)
	if NO_ROTATE.has(base):
		return "none"
	if QUARTER_TURN.has(base):
		return "quarter"
	return "free"


func _rotation_row(n: Node) -> void:
	match _rot_kind(n):
		"quarter":
			var cur := int(posmod(roundi(n.rotation_degrees / 90.0) * 90, 360))
			_row("rotation_degrees", _choice(["0", "90", "180", "270"], [0, 90, 180, 270], cur, _set_quarter.bind(n)))
		"free":
			_add_prop_row(n, "rotation_degrees", "rotation_degrees", 1.0)


func _set_quarter(v, n: Node) -> void:
	_set_prop(n, "rotation_degrees", float(v))


# ---- doors, signs, gravity changers ----

# Which levers open this door, by name, or "No lever linked".
func _door_rows(d: Node) -> void:
	var path := str(model.get_path_to(d)) if d != place_proto else ""
	var by := []
	if path != "":
		for m in m2v.keys():
			if is_instance_valid(m) and m.get_parent() != null and m.has_meta("le_doors") and _door_paths(m).has(path):
				by.append(m)
	if by.is_empty():
		insp.add_child(_hint("No lever linked. Select a lever and use \"Link a door\" to open this door with it."))
		return
	for lv in by:
		var b := _btn("Opened by %s" % _nice_name(lv), _on_outliner_pick.bind(lv))
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		insp.add_child(b)


func _sign_label(n) -> Variant:
	var l = n.get_node_or_null("Label")
	return l if l is Label else null


# A sign is a picture with a small Label on it (items/sign.tscn: the label is
# 314 x 172 at scale 0.07). Its text wraps; making the sign wider or taller
# scales the picture and gives the label more room, while the label is scaled
# back down so the letters stay the same size. All of it is saved on the
# sign's own label, so the sign is marked "editable children".
const SIGN_LABEL_SIZE := Vector2(314, 172)
const SIGN_LABEL_SCALE := 0.07
const SIGN_FONT_SIZES := [45, 65, 90]
const SIGN_FONT_NAMES := ["Small", "Normal", "Large"]


func _sign_rows(n: Node) -> void:
	var l = _sign_label(n)
	if l == null:
		return
	insp.add_child(_lbl("Text"))
	var te := TextEdit.new()
	te.text = l.text
	te.custom_minimum_size = Vector2(0, 90)
	te.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	te.focus_exited.connect(_sign_text_left.bind(te, n))
	insp.add_child(te)
	var st := _sign_state(n)
	_row("Text size", _choice(SIGN_FONT_NAMES, SIGN_FONT_SIZES, int(st["font"]), _on_sign_font.bind(n)))
	_row("Sign width", _spin(st["scale"].x, 0.25, _on_sign_w.bind(n), true))
	_row("Sign height", _spin(st["scale"].y, 0.25, _on_sign_h.bind(n), true))


func _sign_state(n) -> Dictionary:
	var l = _sign_label(n)
	var fs := 65
	var t := ""
	if l != null:
		fs = l.get_theme_font_size("font_size")
		t = l.text
	return {"text": t, "font": fs, "scale": n.scale}


func _set_sign_state(n, st: Dictionary) -> void:
	if not is_instance_valid(n):
		return
	var l = _sign_label(n)
	if l == null:
		return
	var sc: Vector2 = st["scale"]
	sc = Vector2(maxf(0.25, sc.x), maxf(0.25, sc.y))
	n.scale = sc
	l.text = str(st["text"])
	l.add_theme_font_size_override("font_size", int(st["font"]))
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.scale = Vector2(SIGN_LABEL_SCALE / sc.x, SIGN_LABEL_SCALE / sc.y)
	l.size = SIGN_LABEL_SIZE * sc
	if n != place_proto and n.owner == model:
		model.set_editable_instance(n, true)
		_refresh_view(n)
		_mark_dirty()
	else:
		_make_ghost()


func _sign_text_left(te: TextEdit, n) -> void:
	if is_instance_valid(n) and is_instance_valid(te):
		_change_sign(n, _sign_state(n).merged({"text": te.text}, true))


func _change_sign(n, st: Dictionary) -> void:

	if not is_instance_valid(n):
		return
	var old := _sign_state(n)
	if old == st:
		return
	_set_sign_state(n, st)
	if n != place_proto:
		_push_undo(_set_sign_state.bind(n, old), _set_sign_state.bind(n, st))


func _on_sign_font(v, n) -> void:
	_change_sign(n, _sign_state(n).merged({"font": int(v)}, true))


func _on_sign_w(x: float, n) -> void:
	var st := _sign_state(n)
	_change_sign(n, st.merged({"scale": Vector2(x, st["scale"].y)}, true))


func _on_sign_h(y: float, n) -> void:
	var st := _sign_state(n)
	_change_sign(n, st.merged({"scale": Vector2(st["scale"].x, y)}, true))


func _is_grav(n) -> bool:
	if n == null or not is_instance_valid(n):
		return false
	var sc = n.get_script()
	return sc != null and str(sc.resource_path) == GRAVITY_SCRIPT


# CUSTOM BUILD (0.3): a darkness box (le_darkness_zone.gd)
func _is_dark(n) -> bool:
	if n == null or not is_instance_valid(n):
		return false
	var sc = n.get_script()
	return sc != null and str(sc.resource_path) == DARK_SCRIPT


# Boxes you size by hand: barriers, gravity changers and darkness boxes.
func _is_box(n) -> bool:
	return n != null and is_instance_valid(n) and (n.has_meta("le_barrier") or _is_grav(n) or _is_dark(n))


func _new_darkness_box() -> Area2D:
	var a := Area2D.new()
	a.name = "darkness_box"
	a.set_script(load(DARK_SCRIPT))
	var cs := CollisionShape2D.new()
	cs.name = "CollisionShape2D"
	var sh := RectangleShape2D.new()
	sh.size = Vector2(96, 96)
	cs.shape = sh
	a.add_child(cs)
	return a


func _toggle_grav_cfg() -> void:
	_grav_cfg = not _grav_cfg
	_rebuild_inspector()


func _new_gravity_box() -> Area2D:
	var a := Area2D.new()
	a.name = "gravity_changer"
	a.set_script(load(GRAVITY_SCRIPT))
	# CUSTOM BUILD: new ones are shown in the game (red / blue box)
	a.set("show_in_game", true)

	var cs := CollisionShape2D.new()
	cs.name = "CollisionShape2D"
	var sh := RectangleShape2D.new()
	sh.size = Vector2(64, 64)
	cs.shape = sh
	a.add_child(cs)
	return a


func _proto_title() -> String:
	if place_proto.has_meta("le_barrier"):
		return "Invisible Block" if bool(place_proto.get_meta("le_block", false)) else "Barrier"
	if _is_grav(place_proto):
		return "Gravity Changer"
	if _is_dark(place_proto):
		return "Darkness Box"
	if _is_room(place_proto):
		return "Camera Room"
	if place_proto is Sprite2D and place_proto.has_meta("le_art_id"):
		var ae = Art.entry_for(place_proto)
		return str(ae.get("name", "Art")) if ae is Dictionary else "Art"
	if place_proto.has_meta("le_spawn"):
		return "Player Spawn"
	var base := str(place_proto.scene_file_path).get_file().get_basename()
	if PALETTE_NAMES.has(base):
		return str(PALETTE_NAMES[base])
	return base.capitalize()


# =====================================================================
# CUSTOM BUILD (0.3): My art (le_art.gd, le_art_studio.gd)
# =====================================================================
#
# The Art panel (5) lists your library: your own art and art from levels you
# have played, grouped by level. Clicking a piece uses it: a picture or a
# spike skin is placed like an object (the Art panel stays open), a block
# style of your own is painted with like any block style (it is also in the
# Terrain > Blocks list, after the game's styles). Placing art copies it into
# the level (root meta le_art); saving keeps only the art the level uses.
# CUSTOM BUILD (0.3.1): art is made and edited in the Art Studio (its button
# here, _open_studio), not in the editor itself.

const SPIKES_SCENE := "res://items/spikes.tscn"

var _art_panel := false
var art_kind_opt: OptionButton
var art_groups: VBoxContainer
var art_info: Label
var _art_menu: PopupMenu
var _art_menu_id := ""
var _art_icons := {}


func _build_art_box(box: VBoxContainer) -> void:
	# CUSTOM BUILD (0.3.1): the Art Studio button (making and editing art),
	# then your library to place from
	var st := _btn("Art Studio", _open_studio.bind(""), "Make, edit and manage your art")
	_paint(st, BLUE)
	st.custom_minimum_size = Vector2(0, 40)
	st.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_child(st)
	box.add_child(_hint("Make new art or edit yours there; click art below to place it."))
	box.add_child(HSeparator.new())
	box.add_child(_head("MY ART"))
	art_kind_opt = OptionButton.new()
	art_kind_opt.focus_mode = Control.FOCUS_NONE
	for k in Studio.ART_KINDS:
		art_kind_opt.add_item(str(k[1]))
	art_kind_opt.item_selected.connect(func(_i): _refresh_art_list())
	box.add_child(art_kind_opt)
	var sc := _scroll(200)
	art_groups = _vbox()
	sc.add_child(art_groups)
	box.add_child(sc)
	art_info = _hint("")
	box.add_child(art_info)
	_art_menu = PopupMenu.new()
	_art_menu.id_pressed.connect(_on_art_menu)
	box.add_child(_art_menu)


func _art_author() -> String:
	return str(LeOnline.load_cfg().get("username", ""))


func _art_icon(id: String) -> Variant:
	if _art_icons.has(id):
		return _art_icons[id]
	var e = Art.lib_entry(id)
	if e == null:
		e = Art.extra.get(id)
	var ic = Art.icon_of(id, e)
	if ic == null and e is Dictionary and str(e.get("kind")) == "blocks":
		var img = Art.decode_image(str(e.get("img", "")))
		if img != null:
			ic = ImageTexture.create_from_image(img)
	_art_icons[id] = ic
	return ic


func _refresh_art_list() -> void:
	if art_groups == null:
		return
	for c in art_groups.get_children():
		art_groups.remove_child(c)
		c.queue_free()
	var want := str(Studio.ART_KINDS[maxi(0, art_kind_opt.selected)][0])
	var idx := Art.index()
	var mine := []
	var by_level := {}
	var levels := []
	for id in idx.keys():
		var e = idx[id]
		if not (e is Dictionary) or (want != "" and str(e.get("kind")) != want):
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
	_art_group("", mine, idx, "")
	levels.sort()
	for lvl in levels:
		_art_group("FROM " + str(lvl).to_upper(), by_level[lvl], idx, str(lvl))
	art_info.text = "Library: %d pieces, %.0f KB" % [idx.size(), Art.lib_bytes() / 1024.0]


func _art_group(title: String, ids: Array, idx: Dictionary, level_key: String) -> void:
	# (your own art comes first, under MY ART itself; art from levels you
	# played has a heading per level)
	if title != "":
		var hb := HBoxContainer.new()
		var hl := _lbl(title, GOLD)
		hl.clip_text = true
		hl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hb.add_child(hl)
		if level_key != "" and not ids.is_empty():
			var del := _btn("Delete all", _confirm.bind("Delete all %d pieces from %s from your library? Levels that use them keep them." % [ids.size(), level_key], "Delete", _art_delete_many.bind(ids)))
			_paint(del, RED)
			hb.add_child(del)
		art_groups.add_child(hb)
	if ids.is_empty():
		art_groups.add_child(_hint("Nothing yet." if level_key == "" else "Nothing of this kind."))
		return
	var il := _icon_list(104, 48)
	il.auto_height = true
	il.custom_minimum_size = Vector2(0, 0)
	il.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	il.allow_rmb_select = true
	for id in ids:
		var e: Dictionary = idx[id]
		var i := il.add_item(str(e.get("name", "Art")), _art_icon(id))
		il.set_item_metadata(i, id)
		var who := str(e.get("author", ""))
		il.set_item_tooltip(i, "%s%s" % [Studio.ART_KIND_NAMES.get(str(e.get("kind")), "Art"), (" by " + who) if who != "" else ""])
	il.item_clicked.connect(_on_art_clicked.bind(il))
	art_groups.add_child(il)


func _on_art_clicked(i: int, _at: Vector2, button: int, il: ItemList) -> void:
	var id := str(il.get_item_metadata(i))
	if button == MOUSE_BUTTON_RIGHT:
		_art_menu_id = id
		_art_menu.clear()
		_art_menu.add_item("Use it", 0)
		_art_menu.add_item("Open in Art Studio", 1)    # CUSTOM BUILD (0.3.1)
		_art_menu.add_item("Rename...", 2)
		_art_menu.add_item("Delete from my library", 3)
		_art_menu.popup(Rect2i(Vector2i(get_viewport().get_mouse_position()), Vector2i(1, 1)))
		return
	if button == MOUSE_BUTTON_LEFT:
		_use_art(id)


func _on_art_menu(which: int) -> void:
	var id := _art_menu_id
	match which:
		0:
			_use_art(id)
		1:
			_open_studio(id)
		2:
			var e = Art.index().get(id)
			_prompt("Rename this art", str(e.get("name", "")) if e is Dictionary else "", _art_rename.bind(id))
		3:
			_confirm("Delete this art from your library? Levels that use it keep it.", "Delete", _art_delete_many.bind([id]))


func _art_rename(t: String, id: String) -> void:
	Art.lib_rename(id, t)
	_art_icons.erase(id)
	_refresh_art_list()
	_build_terrain_list()


func _art_delete_many(ids: Array) -> void:
	for id in ids:
		Art.lib_delete(str(id))
		_art_icons.erase(str(id))
	_refresh_art_list()
	_build_terrain_list()


func _use_art(id: String) -> void:
	if model == null:
		return
	var e = Art.lib_entry(id)
	if e == null:
		e = Art.extra.get(id)
	if not (e is Dictionary):
		_toast("That art is missing from your library.")
		return
	Art.extra[id] = e
	Art.add_to_level(model, id, e)
	match str(e.get("kind")):
		"image":
			_start_place_art(id)
		"spikes":
			_start_place_with_art(SPIKES_SCENE, id)
		"object":
			# CUSTOM BUILD (0.3.1): an object of your own is placed like the object
			_start_place_with_art(str(e.get("base", "")).substr(7), id)
		"blocks":
			_paint_with_art(id)
		"recolour":
			var base := str(e.get("base", ""))
			if base.begins_with("terrain:"):
				_paint_with_art(id)
			elif base.begins_with("object:"):
				_start_place_with_art(base.substr(7), id)


func _start_place_art(id: String) -> void:
	_art_panel = true
	_set_mode(Mode.PLACE)
	_free_proto()
	var s := Sprite2D.new()
	s.name = "art"
	s.set_meta("le_art_id", id)
	s.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	s.z_index = -1
	place_proto = s
	_make_ghost()
	_rebuild_inspector()


func _start_place_with_art(path: String, id: String) -> void:
	if not ResourceLoader.exists(path):
		_toast("That object isn't in this copy of the game.")
		return
	_art_panel = true
	_set_mode(Mode.PLACE)
	_start_place(path)
	if place_proto != null and is_instance_valid(place_proto):
		place_proto.set_meta("le_art_id", id)
		_make_ghost()
		_rebuild_inspector()


func _paint_with_art(id: String) -> void:
	_art_panel = false
	_build_terrain_list()
	for i in terrain_list.size():
		if terrain_list[i].size() > 7 and str(terrain_list[i][7]) == id:
			terrain_idx = i
			terrain_picked = true
			slope_mode = false
			_set_mode(Mode.TERRAIN)
			_set_terrain_tab(0)
			_toast("Painting with %s. It joins up and has slopes like the style it's made from." % str(terrain_list[i][2]), 3.0)
			return
	_toast("That block style is made from a style this level doesn't have.")


# The block style an art entry paints as (a terrain name), or "".
func _art_base_terrain(e) -> String:
	if not (e is Dictionary):
		return ""
	var base := str(e.get("base", ""))
	if str(e.get("kind")) == "blocks":
		return base
	if str(e.get("kind")) == "recolour" and base.begins_with("terrain:"):
		return base.substr(8)
	return ""


func _art_tilemap(id: String) -> Variant:
	if model == null:
		return null
	for c in model.get_children():
		if (c is TileMap or c is TileMapLayer) and c.owner == model and str(c.get_meta("le_art_id", "")) == id:
			return c
	return null


# The tile layer a block style of your own is painted into: one TileMap per
# style, made the first time it is used (one undo step).
func _art_target(id: String) -> Variant:
	var tm = _art_tilemap(id)
	if tm == null:
		var gt = _target_of_kind(0)
		if gt == null or not (gt["node"] is TileMap):
			return null
		var base_tm: TileMap = gt["node"]
		var e = Art.extra.get(id)
		if e == null:
			e = Art.lib_entry(id)
		if not (e is Dictionary):
			return null
		Art.add_to_level(model, id, e)
		var nt := TileMap.new()
		nt.name = "art_" + id.substr(0, 8)
		nt.tile_set = base_tm.tile_set
		nt.z_index = base_tm.z_index
		nt.set_layer_name(0, "art")
		nt.set_meta("le_art_id", id)
		var info := _insert(nt, model, Vector2.ZERO)
		_push_undo(_detach_all.bind([info]), _attach_all.bind([info]))
		_structure_changed()
		tm = nt
	for t in tile_targets:
		if t["node"] == tm:
			return t
	return null


# Placed art's own settings (a picture's layer and flips), and a way to edit it.
func _art_rows(n: Node) -> void:
	var e = Art.entry_for(n)
	if not (e is Dictionary):
		return
	var who := str(e.get("author", ""))
	# CUSTOM BUILD (0.3.1): which version, and editing goes through the Art Studio
	var v := Art.version_of(e)
	insp.add_child(_hint("%s: %s%s%s" % [Studio.ART_KIND_NAMES.get(str(e.get("kind")), "Art"), str(e.get("name", "")),
		(", version %d" % v) if v > 1 else "", (" by " + who) if who != "" else ""]))
	if n is Sprite2D:
		_row("In front of the knight", _toggle(int(n.z_index) > 1, func(on): _set_prop(n, "z_index", 3 if on else -1)))
		_row("Mirror sideways", _toggle(bool(n.flip_h), func(on): _set_prop(n, "flip_h", on)))
		_row("Mirror upside down", _toggle(bool(n.flip_v), func(on): _set_prop(n, "flip_v", on)))
	insp.add_child(_btn("Edit in Art Studio", _open_studio.bind(str(n.get_meta("le_art_id")))))


# ---- CUSTOM BUILD (0.3.1): the Art Studio over the level ----
#
# The Art Studio (le_art_studio.gd) opens over the level as a window: art is
# made and edited there, and "Use in level" places a piece. Editing a piece
# this level uses updates the level's copies at once (one undo step); so does
# "Update ... levels" there. Opening a level whose art the library has a
# newer version of asks first (_check_old_art).

var studio = null    # le_art_studio.gd, while it is open


func _open_studio(pick_id := "") -> void:
	if model == null:
		return
	_close_modal()
	var root := Control.new()
	_place_ctl(root, 0, 0, 1, 1, 0, 0, 0, 0)
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	var bg := ColorRect.new()
	bg.color = Color(0.055, 0.065, 0.1)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_place_ctl(bg, 0, 0, 1, 1, 0, 0, 0, 0)
	root.add_child(bg)
	var s = Studio.new()
	s.setup(root, true, level_path)
	_place_ctl(s, 0, 0, 1, 1, 24, 20, -24, -20)
	root.add_child(s)
	ui_root.add_child(root)
	if toast_lbl != null:
		toast_lbl.move_to_front()
	modal = root
	studio = s
	s.use_art.connect(_on_studio_use)
	s.piece_updated.connect(_on_piece_updated)
	s.library_changed.connect(_on_library_changed)
	s.closed.connect(_close_studio)
	s.note.connect(_toast)
	if pick_id != "":
		s.pick(pick_id)


func _close_studio() -> void:
	studio = null
	_close_modal()
	_on_library_changed()


func _on_studio_use(id: String) -> void:
	_close_studio()
	_use_art(id)


func _on_library_changed() -> void:
	_art_icons.clear()
	_refresh_art_list()
	_build_terrain_list()


# A piece got a new version (or levels were updated to it): this level's
# copies of that piece follow at once.
func _on_piece_updated(piece: String, new_id: String) -> void:
	if model == null:
		return
	var swap := {}
	var a := Art.level_art(model)
	var used := Art.used_ids(model)
	for id in a.keys():
		if str(id) != new_id and used.has(str(id)) and Art.piece_of(str(id), a[id]) == piece:
			swap[str(id)] = new_id
	if swap.is_empty():
		return
	_swap_art_undoable(swap)
	var e = Art.lib_entry(new_id)
	_toast("This level now uses version %d of %s." % [Art.version_of(e), str(e.get("name", "")) if e is Dictionary else "it"], 4.0)


func _swap_art_undoable(swap: Dictionary) -> void:
	var back := {}
	for old in swap.keys():
		back[str(swap[old])] = str(old)
		# (the old version stays at hand for Ctrl+Z, even after a save drops it)
		var oe = Art.level_art(model).get(old)
		if oe is Dictionary:
			Art.extra[str(old)] = oe
	_swap_art(swap)
	_push_undo(_swap_art.bind(back), _swap_art.bind(swap))
	_mark_dirty()


# Point every node using an old art id at the new one ({old id: new id}).
func _swap_art(swap: Dictionary) -> void:
	if model == null:
		return
	for want in swap.values():
		var e = Art.level_art(model).get(str(want))
		if e == null:
			e = Art.extra.get(str(want))
		if e == null:
			e = Art.lib_entry(str(want))
		if e is Dictionary:
			Art.extra[str(want)] = e
			Art.add_to_level(model, str(want), e)
	for m in model.find_children("*", "", true, false):
		if m.has_meta("le_art_id") and swap.has(str(m.get_meta("le_art_id"))):
			var nid := str(swap[str(m.get_meta("le_art_id"))])
			m.set_meta("le_art_id", nid)
			var v = _view_of(m)
			if v != null:
				v.set_meta("le_art_id", nid)
			_fixup_view(m)
	_rebuild_inspector()


# Opening a level: art the library has a newer version of? Ask (once per
# set of pieces until the game is closed).
func _check_old_art() -> void:
	if model == null or modal != null:
		return
	var swap := Art.outdated(model)
	if swap.is_empty():
		return
	var key := ",".join(PackedStringArray(swap.keys()))
	var kept: Dictionary = Engine.get_meta("le_old_art_kept", {})
	if kept.has(key):
		return
	var names := []
	for old in swap.keys():
		var e = Art.index().get(swap[old])
		if e is Dictionary:
			names.append("%s (version %d)" % [str(e.get("name", "")), Art.version_of(e)])
	_confirm("Your art has newer versions of art this level uses: %s. Update this level to them? (Ctrl+Z undoes it.)" % ", ".join(names),
		"Update", _update_old_art.bind(swap))
	kept[key] = true
	Engine.set_meta("le_old_art_kept", kept)


func _update_old_art(swap: Dictionary) -> void:
	_swap_art_undoable(swap)
	_toast("Updated the art to its newest version.", 3.0)


# ---- modals ----

func _modal_shell(sz: Vector2) -> Array:
	var root := Control.new()
	_place_ctl(root, 0, 0, 1, 1, 0, 0, 0, 0)
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	var bg := ColorRect.new()
	bg.color = Color(0, 0, 0, 0.72)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_place_ctl(bg, 0, 0, 1, 1, 0, 0, 0, 0)
	root.add_child(bg)
	var panel := PanelContainer.new()
	# CUSTOM BUILD: never bigger than the window, so it stays centred and its
	# Close button stays on screen
	var room := get_viewport().get_visible_rect().size - Vector2(60, 60)
	sz = Vector2(minf(sz.x, room.x), minf(sz.y, room.y))
	_place_ctl(panel, 0.5, 0.5, 0.5, 0.5, -sz.x * 0.5, -sz.y * 0.5, sz.x * 0.5, sz.y * 0.5)
	root.add_child(panel)
	var mc := MarginContainer.new()
	for side in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		mc.add_theme_constant_override(side, 14)
	panel.add_child(mc)
	var vb := _vbox()
	vb.add_theme_constant_override("separation", 8)
	mc.add_child(vb)
	ui_root.add_child(root)
	return [root, vb]


func _close_modal() -> void:
	if modal != null and is_instance_valid(modal):
		modal.queue_free()
	modal = null
	studio = null    # CUSTOM BUILD (0.3.1): the Art Studio is one of these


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


func _on_levels_pressed() -> void:
	_guard_dirty(_go_select)


func _show_save_as() -> void:
	if model == null:
		return
	var initial := ""
	if "level_name" in model:
		initial = str(model.get("level_name"))
	_prompt("Name your level", initial, _save_as_named)


func _save_as_named(display_name: String) -> void:
	var shown := display_name.strip_edges()
	if shown == "":
		_toast("Type a name.")
		return
	# CUSTOM BUILD: a name can have any characters; only the file name is
	# limited to letters, numbers, _ and - (a name with none of those gets a
	# file name of its own)
	var slug := _slug(shown)
	if slug == "":
		slug = "level_%d" % (absi(shown.hash()) % 100000)

	var path := save_dir + slug + ".tscn"
	if path != level_path and FileAccess.file_exists(path):
		_confirm("A level called \"%s\" already exists. Replace it?" % shown, "Replace", _save_to.bind(path, shown))
		return
	_save_to(path, shown)

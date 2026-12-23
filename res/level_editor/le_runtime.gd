extends Node
# CUSTOM BUILD (0.3): what a level made with the level editor does while it is
# played, on top of the game's own level script. LevelBase adds one (named
# "le_runtime") to every editor level, in the game and in quick Play; game
# levels never get one.
#
# Camera rooms: a level has one or more rooms. Room 1 is the level's
# camera_limits box; more rooms are Controls at the top of the level with meta
# "le_room" (the editor's Camera Rooms). The camera is held inside the room
# the knight is in, and moves to another room only when the knight walks
# into it, at once (the main game snaps the camera's limits to the next room
# the same way, level.gd change_camera_limits). Walking out of a room into a
# gap keeps the old room's camera. At the start, or after a respawn outside
# every room, the nearest room is used.
#
# Falling out of the bottom of the room kills the knight (as falling out of
# the camera area always did), unless there is a room further down below
# them: then they fall on until they reach it.
#
# A room's own settings are metas on it; a missing one means the level's:
#   le_cam_speed  camera follow speed (the level's is root meta le_cam_speed)
#   le_darkness   0-100 (the level's is root meta le_darkness)
#   le_music      a track of the game's (Sounds.music key)
#   le_music_mp3  the room's own mp3 (base64), which wins over le_music
# Changing room to one with other music cuts straight to it, from the start.
#
# Darkness: the screen goes dark around the knight, drawn like the game's own
# dark sections (assets/art/characters/blind_mode.png on the knight, ~83%).
# What counts, most specific first: the darkness box the knight entered last
# and is still in (le_darkness_zone.gd), the room's darkness, the level's
# default (0 unless set; levels from before 0.3 with player_blind on are 83).
# The game's Blind mode makes it at least 83 everywhere. Drawn by a node of
# our own on the knight ("le_darkness"), not blind_obscure, so the hole of
# light can be made smaller or bigger (a darkness box's light size) without
# uncovering the edges of the screen.

const Thumbs = preload("res://level_editor/le_thumbs.gd")
const Names = preload("res://level_editor/le_names.gd")    # CUSTOM BUILD (0.3.2): GRASS_TIPS
const DARK_GAME := 83.0
const FADE_TIME := 0.3
const FALL_MARGIN := 24.0
const DARK_TEX := "res://assets/art/characters/blind_mode.png"

var level: Node = null
var rooms: Array = []          # [Control], room 1 first
var room: Control = null       # the room the camera is in
var _boxes: Array = []         # darkness boxes the knight is in, last entered last
var _dark := -1.0              # darkness shown (0-100); -1 = nothing shown yet
var _light := 1.0              # size of the hole of light (1 = the game's)
var _tween: Tween = null
var _track := ""               # the music playing
var _dark_node: Node2D = null


func setup(lv: Node) -> void:
	level = lv
	name = "le_runtime"
	add_to_group("le_runtime")
	rooms = []
	var cl = lv.get_node_or_null("camera_limits")
	if cl is Control:
		rooms.append(cl)
	for c in lv.get_children():
		if c is Control and c != cl and c.has_meta("le_room"):
			rooms.append(c)
			c.hide()
	_track = str(lv.get("main_music"))
	_setup_hidden(lv)    # CUSTOM BUILD (0.3.1)
	# moving platforms with spikes on some faces (Thumbs.add_face_spikes)
	var movers := lv.find_children("*", "AnimatableBody2D", true, false)
	for n in movers:
		if n.has_meta("le_spike_faces"):
			Thumbs.add_face_spikes(n, n)
		# A style its platform doesn't have (the editor used to offer all five
		# for the slope platform, which has one) left it without a picture:
		# show its first look instead.
		var texs = n.get("textures")
		var ti = n.get("texture_index")
		var spr = n.get_node_or_null("sprite")
		if texs is Array and not texs.is_empty() and ti is int and (ti < 0 or ti >= texs.size()) and spr is Sprite2D:
			n.set("texture_index", 0)
			spr.texture = texs[0]
	# A moving wall (a moving platform turned on its side, a moving slope's
	# upright side) carries the knight along while he's on it, the way a
	# moving floor does: he stays on the wall instead of bumping on and off it
	# as it moves away, and still slides down it. Godot's CharacterBody2D
	# platform_wall_layers, which the game leaves at 0; editor levels only,
	# and only the layers moving bodies are on.
	var pl = lv.get("player")
	if pl is CharacterBody2D:
		var layers := 0
		for n in movers:
			layers |= int(n.collision_layer)
		pl.platform_wall_layers = layers


# ---- rooms ----

static func rect_of(r: Control) -> Rect2:
	return Rect2(r.global_position, r.size)


func _player() -> Variant:
	if level == null or not is_instance_valid(level):
		return null
	var p = level.get("player")
	if p is Node2D and is_instance_valid(p):
		return p
	return null


func room_at(pos: Vector2) -> Variant:
	for r in rooms:
		if is_instance_valid(r) and rect_of(r).has_point(pos):
			return r
	return null


func nearest_room(pos: Vector2) -> Variant:
	var best = null
	var best_d := INF
	for r in rooms:
		if not is_instance_valid(r):
			continue
		var rr := rect_of(r)
		var cp := Vector2(clampf(pos.x, rr.position.x, rr.end.x), clampf(pos.y, rr.position.y, rr.end.y))
		var d := cp.distance_squared_to(pos)
		if d < best_d:
			best_d = d
			best = r
	return best


func _physics_process(_delta: float) -> void:
	var p = _player()
	if p == null:
		return
	_check_hidden(p)    # CUSTOM BUILD (0.3.1): hidden walls
	if rooms.is_empty():
		return
	var pos: Vector2 = p.global_position
	if room == null or not is_instance_valid(room):
		var first = room_at(pos)
		_enter_room(first if first != null else nearest_room(pos))
		return
	var here = room_at(pos)
	if here != null and here != room:
		_enter_room(here)


func _enter_room(r) -> void:
	if r == null:
		return
	room = r
	var cam = level.get("camera_2d")
	if cam is Camera2D:
		var rr := rect_of(r)
		cam.limit_left = int(rr.position.x)
		cam.limit_top = int(rr.position.y)
		cam.limit_right = int(rr.end.x)
		cam.limit_bottom = int(rr.end.y)
		var spd := cam_speed(r)
		cam.position_smoothing_speed = spd if spd > 0.0 else 1000.0
		# a cut, not a slide: the view is in the new room at once
		cam.reset_smoothing()
	_apply_darkness(false)
	_play_room_music()


func cam_speed(r) -> float:
	if r != null and is_instance_valid(r) and r.has_meta("le_cam_speed"):
		return maxf(0.0, float(r.get_meta("le_cam_speed")))
	return maxf(0.0, float(level.get_meta("le_cam_speed", 5.0)))


# Whether the knight has fallen out of the level: below the bottom of their
# room, in no room, and with no room further down to fall into.
func fell_out() -> bool:
	var p = _player()
	if p == null or room == null or not is_instance_valid(room):
		return false
	var pos: Vector2 = p.global_position
	if pos.y <= rect_of(room).end.y + FALL_MARGIN:
		return false
	if room_at(pos) != null:
		return false
	for r in rooms:
		if not is_instance_valid(r):
			continue
		var o := rect_of(r)
		if o.end.y > pos.y and pos.x >= o.position.x and pos.x <= o.end.x:
			return false
	return true


# After a respawn (or a teleport) the knight is somewhere new: the room is
# picked again, and the darkness boxes they are in are found again.
func on_respawn() -> void:
	room = null
	_boxes = []
	_apply_darkness(false)
	_refind_boxes()


func _refind_boxes() -> void:
	await get_tree().physics_frame
	await get_tree().physics_frame
	var p = _player()
	if p == null:
		return
	for b in get_tree().get_nodes_in_group("le_darkness_zone"):
		if is_instance_valid(b) and level.is_ancestor_of(b) and b.overlaps_body(p) and not _boxes.has(b):
			_boxes.append(b)
	_apply_darkness(false)


# ---- music ----

func room_track(r) -> String:
	if r != null and is_instance_valid(r):
		if r.has_meta("le_music_mp3"):
			var key := Thumbs.register_mp3(str(r.get_meta("le_music_mp3")))
			if key != "":
				return key
		if r.has_meta("le_music") and Sounds.music.has(str(r.get_meta("le_music"))):
			return str(r.get_meta("le_music"))
	return str(level.get("main_music"))


func _play_room_music() -> void:
	# quick Play in the editor runs without music (LevelBase)
	if bool(level.get("le_embedded")):
		return
	var t := room_track(room)
	if t == _track or not Sounds.music.has(t):
		return
	_track = t
	Sounds.load_starting_music([t], 1, float(level.get("music_fade_db")))


# ---- darkness ----

func level_darkness() -> float:
	if level.has_meta("le_darkness"):
		return clampf(float(level.get_meta("le_darkness")), 0.0, 100.0)
	return DARK_GAME if bool(level.get("player_blind")) else 0.0


func room_darkness(r) -> float:
	if r != null and is_instance_valid(r) and r.has_meta("le_darkness"):
		return clampf(float(r.get_meta("le_darkness")), 0.0, 100.0)
	return level_darkness()


func box_entered(b: Node) -> void:
	_boxes.erase(b)
	_boxes.append(b)
	_apply_darkness(bool(b.get("fade")))


func box_exited(b: Node) -> void:
	var was_top: bool = not _boxes.is_empty() and _boxes.back() == b
	_boxes.erase(b)
	if was_top:
		_apply_darkness(bool(b.get("fade")))


# [darkness 0-100, light size] wanted now
func _wanted() -> Array:
	for i in range(_boxes.size() - 1, -1, -1):
		var b = _boxes[i]
		if is_instance_valid(b):
			return [clampf(float(b.get("darkness")), 0.0, 100.0), clampf(float(b.get("light_size")), 25.0, 400.0) / 100.0]
	return [room_darkness(room), 1.0]


# The game's Ctrl+R / Blind mode switch puts blind_obscure back; ours rules.
func reapply() -> void:
	_dark = -1.0
	_apply_darkness(false)


func _apply_darkness(fade: bool) -> void:
	var dn := _darkness_node()
	if dn == null:
		return
	var w := _wanted()
	var d: float = w[0]
	var l: float = w[1]
	if bool(Stats.save_data.get("blind_mode", false)):
		d = maxf(d, DARK_GAME)
	var p = _player()
	var bo = p.get_node_or_null("blind_obscure") if p != null else null
	if bo is CanvasItem:
		bo.visible = false
	if is_equal_approx(d, _dark) and is_equal_approx(l, _light):
		return
	var was := _dark
	_dark = d
	_light = l
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = null
	var a := d / 100.0
	var sc := Vector2(l, l)
	if not fade or was < 0.0:
		dn.modulate.a = a
		dn.scale = sc
		dn.visible = a > 0.001
		return
	if not dn.visible:
		dn.modulate.a = 0.0
		dn.visible = true
	_tween = create_tween()
	_tween.set_parallel(true)
	_tween.tween_property(dn, "modulate:a", a, FADE_TIME)
	_tween.tween_property(dn, "scale", sc, FADE_TIME)
	_tween.chain().tween_callback(_hide_if_clear)


func _hide_if_clear() -> void:
	if _dark_node != null and is_instance_valid(_dark_node):
		_dark_node.visible = _dark_node.modulate.a > 0.001


# The dark picture with a hole of light, on the knight, plus black all round
# it, so a smaller hole (scaled down) still covers the whole screen.
func _darkness_node() -> Node2D:
	if _dark_node != null and is_instance_valid(_dark_node):
		return _dark_node
	var p = _player()
	if p == null:
		return null
	var root := Node2D.new()
	root.name = "le_darkness"
	root.z_index = 1000
	root.position = Vector2(0, -8)
	root.visible = false
	var tex = load(DARK_TEX)
	var half := Vector2(384, 244)
	if tex is Texture2D:
		var s := Sprite2D.new()
		s.texture = tex
		root.add_child(s)
		half = tex.get_size() * 0.5
	var far := 6000.0
	for r in [Rect2(-far, -far, far * 2.0, far - half.y), Rect2(-far, half.y, far * 2.0, far - half.y),
			Rect2(-far, -half.y, far - half.x, half.y * 2.0), Rect2(half.x, -half.y, far - half.x, half.y * 2.0)]:
		var cr := ColorRect.new()
		cr.color = Color(0, 0, 0, 1)
		cr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cr.position = r.position
		cr.size = r.size
		root.add_child(cr)
	p.add_child(root)
	_dark_node = root
	return root


# ---- CUSTOM BUILD (0.3.1): hidden walls ----
#
# The editor marks hidden walls on a TileMap of their own (meta
# le_hidden_marks, see level_editor.gd "hidden walls"): the blocks themselves
# are ordinary blocks in the level's layers, so they look joined up with the
# blocks around them. Here every marked block is taken out of its layer and
# put, with exactly the same picture, into a layer with no collision, one per
# patch (marked blocks that touch side by side), drawn in front of the knight
# (z 100, like the game's own hidden walls in Enigma Escape, items/house.gd).
# A patch fades out while the knight is inside one of its blocks and back in
# when he leaves, as the game's does.

const HIDDEN_Z := 100
const HIDDEN_FADE := 0.25
var _patches: Array = []       # [{layers: [TileMapLayer], cells: {Vector2i: true}, ref: TileMapLayer, inside: bool}]


func _setup_hidden(lv: Node) -> void:
	var marks = null
	for c in lv.get_children():
		if c is TileMap and c.has_meta("le_hidden_marks"):
			marks = c
	if marks == null:
		return
	var marked: Array = marks.get_used_cells(0)
	var ref_xf: Transform2D = marks.global_transform
	var ref_ts: TileSet = marks.tile_set
	marks.get_parent().remove_child(marks)
	marks.queue_free()
	if marked.is_empty() or ref_ts == null:
		return
	var maps := []
	for c in lv.get_children():
		if c is TileMap:
			maps.append(c)
	# the block (with a hitbox) at each marked cell: [map, layer, cell, source, atlas, alt]
	var found := {}
	var half := Vector2(ref_ts.tile_size) * 0.5
	for cell in marked:
		var world: Vector2 = ref_xf * (Vector2(cell) * Vector2(ref_ts.tile_size) + half)
		for tm in maps:
			if tm.tile_set == null or tm.tile_set.get_physics_layers_count() == 0:
				continue
			var tc: Vector2i = tm.local_to_map(tm.to_local(world))
			for l in tm.get_layers_count():
				var td = tm.get_cell_tile_data(l, tc)
				if td == null or td.get_collision_polygons_count(0) == 0:
					continue
				found[cell] = [tm, l, tc, tm.get_cell_source_id(l, tc), tm.get_cell_atlas_coords(l, tc), tm.get_cell_alternative_tile(l, tc)]
				break
			if found.has(cell):
				break
	# patches: marked blocks touching side by side
	var left := found.duplicate()
	while not left.is_empty():
		var start: Vector2i = left.keys()[0]
		var group := {}
		var todo := [start]
		left.erase(start)
		while not todo.is_empty():
			var c: Vector2i = todo.pop_back()
			group[c] = true
			for o in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var n: Vector2i = c + o
				if left.has(n):
					left.erase(n)
					todo.append(n)
		_make_patch(lv, group, found)


func _make_patch(lv: Node, group: Dictionary, found: Dictionary) -> void:
	var layers := {}    # source TileMap -> its see-through copy for this patch
	var cells := {}     # cells of the patch, in the first layer's grid
	var ref: TileMapLayer = null
	for cell in group.keys():
		var f: Array = found[cell]
		var tm: TileMap = f[0]
		if not layers.has(tm):
			var tl := TileMapLayer.new()
			tl.name = "le_hidden_wall"
			tl.tile_set = tm.tile_set
			tl.collision_enabled = false
			tl.transform = tm.transform
			tl.z_index = HIDDEN_Z
			lv.add_child(tl)
			layers[tm] = tl
			if ref == null:
				ref = tl
		var tl2: TileMapLayer = layers[tm]
		tl2.set_cell(f[2], int(f[3]), f[4], int(f[5]))
		tm.erase_cell(int(f[1]), f[2])
		cells[ref.local_to_map(ref.to_local(tm.to_global(tm.map_to_local(f[2]))))] = true
		# CUSTOM BUILD (0.3.2): the grass tips on top of it fade with it (they
		# are a tile of their own in the square above; not part of the patch's
		# area, so walking on top doesn't fade it)
		var up: Vector2i = f[2] + Vector2i(0, -1)
		for l in tm.get_layers_count():
			if _is_grass_tip(tm.get_cell_source_id(l, up), tm.get_cell_atlas_coords(l, up), tm.get_cell_alternative_tile(l, up)):
				tl2.set_cell(up, tm.get_cell_source_id(l, up), tm.get_cell_atlas_coords(l, up), tm.get_cell_alternative_tile(l, up))
				tm.erase_cell(l, up)
				break
	_patches.append({"layers": layers.values(), "cells": cells, "ref": ref, "inside": false})


# Unflipped grass tips of any style (as the editor's _is_tip).
func _is_grass_tip(src: int, at: Vector2i, alt: int) -> bool:
	if src < 0 or alt != 0:
		return false
	for k in Names.GRASS_TIPS:
		var tip: Array = Names.GRASS_TIPS[k]
		if src == int(tip[0]) and at == Vector2i(tip[1]):
			return true
	return false


# The knight's body (about 6 x 12 px above his feet), at a few points.
const BODY_PTS := [Vector2(-2.5, -1), Vector2(2.5, -1), Vector2(-2.5, -6), Vector2(2.5, -6), Vector2(-2.5, -11), Vector2(2.5, -11)]


func _check_hidden(p: Node2D) -> void:
	if _patches.is_empty():
		return
	var xf := p.global_transform
	for patch in _patches:
		var ref: TileMapLayer = patch["ref"]
		if ref == null or not is_instance_valid(ref):
			continue
		var inside := false
		for pt in BODY_PTS:
			if patch["cells"].has(ref.local_to_map(ref.to_local(xf * pt))):
				inside = true
				break
		if inside == bool(patch["inside"]):
			continue
		patch["inside"] = inside
		for tl in patch["layers"]:
			if is_instance_valid(tl):
				var tw: Tween = tl.create_tween()
				tw.tween_property(tl, "modulate:a", 0.0 if inside else 1.0, HIDDEN_FADE)

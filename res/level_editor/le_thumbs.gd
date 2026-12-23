extends RefCounted
# CUSTOM BUILD: names, cached thumbnails and script-less previews of level
# scenes (level editor).
#
# Names are read from the .tscn as plain text. Thumbnails are screenshots the
# level select screen takes of a script-less preview; they are cached as PNGs
# in a dot-folder, which Godot does not import.

const DIR := "user://le_levels/.thumbs/"


static func attr(line: String, key: String) -> String:
	var i := line.find(" " + key + "=\"")
	if i < 0:
		return ""
	i += key.length() + 3
	var j := line.find("\"", i)
	if j > i:
		return line.substr(i, j - i)
	return ""


# The level's in-game name: level_name on the scene's root node.
static func level_name(scene: String) -> String:
	# Mod build: the game's scenes are binary in the exported game (Mod API's ExportCompat).
	if scene.begins_with("res://"):
		return preload("res://sfmods/modapi/export_compat.gd").level_name(scene)
	var out := ""
	var f := FileAccess.open(scene, FileAccess.READ)
	if f == null:
		return out
	var nodes := 0
	var lines := 0
	while not f.eof_reached() and lines < 4000:
		var line := f.get_line()
		lines += 1
		if line.begins_with("[node "):
			nodes += 1
			if nodes > 1:
				break
		elif nodes == 1 and line.begins_with("level_name = \""):
			# CUSTOM BUILD: the name as typed (the scene file escapes quotes
			# and backslashes)
			out = line.substr(14).trim_suffix("\"").c_unescape()
			break

	f.close()
	return out


# CUSTOM BUILD (0.3): who made the art in a level that isn't its maker's own
# (root meta le_art_by, written on save; see le_art.gd prune), as "A, B", or "".
static func art_by(scene: String) -> String:
	var f := FileAccess.open(scene, FileAccess.READ)
	if f == null:
		return ""
	var nodes := 0
	var lines := 0
	var out := ""
	while not f.eof_reached() and lines < 4000:
		var line := f.get_line()
		lines += 1
		if line.begins_with("[node "):
			nodes += 1
			if nodes > 1:
				break
		elif nodes == 1 and line.begins_with("metadata/le_art_by = "):
			# Public version: JSON, not str_to_var (an Array of names)
			var v = JSON.parse_string(line.substr(21))
			if v is Array:
				var names := []
				for n in v:
					names.append(str(n))
				out = ", ".join(names)
			break
	f.close()
	return out


static func cache_path(scene: String) -> String:
	return DIR + "shot2_" + scene.md5_text() + "_" + str(FileAccess.get_modified_time(scene)) + ".png"


static func load_cached(scene: String) -> Variant:
	var p := ProjectSettings.globalize_path(cache_path(scene))
	if not FileAccess.file_exists(p):
		return null
	var img := Image.load_from_file(p)
	if img == null or img.is_empty():
		return null
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


# ---------------------------------------------------------------------
# Script-less previews (shared by the editor and the level select screen)
# ---------------------------------------------------------------------

const SHOT_SIZE := Vector2(320, 180)    # what the game camera sees: 1920x1080 at zoom 6


# Things that must not exist in a preview: they would draw over the screen,
# steal the camera, play audio, or run animations.
static func is_sanitized(n) -> bool:
	if n is ParallaxBackground:
		return false
	return n is CanvasLayer or n is Camera2D or n is AudioStreamPlayer or n is AudioStreamPlayer2D \
		or n is AnimationPlayer or n is AnimationTree or n is CanvasModulate or n is Timer \
		or n is RemoteTransform2D


static func sanitize(n: Node) -> void:
	# A moving platform is an AnimatableBody2D, which by default only shows a
	# new position after a physics step. A preview never gets one, so it would
	# stay drawn where it was made while its real position changed.
	if n is AnimatableBody2D:
		n.sync_to_physics = false
	# A level's Controls (the camera-area panel, the background picture) would
	# otherwise sit under the mouse and impose their own arrow pointer over
	# the editor's resize pointers.
	if n is Control:
		n.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for c in n.get_children():
		if is_sanitized(c):
			n.remove_child(c)
			c.free()
		else:
			if c is GPUParticles2D or c is CPUParticles2D:
				c.emitting = false
			sanitize(c)


# A preview has no scripts, so looks that a script sets in _ready() are redone
# here. m is the real (scripted, off-tree) node, v its script-less copy.
# skin: the equipped armour sheet for the knight (or null). colorblind: the
# game's colourblind setting, which turns spikes white.
static func fixup(m: Node, v: Node, is_player: bool, skin, colorblind: bool) -> void:
	# CUSTOM BUILD: a background saved as picture data (see bg_texture)
	if m is TextureRect and m.has_meta("le_bg_img"):
		restore_background(m)
		if v is TextureRect:
			v.texture = m.texture
		return
	if is_player:
		for c in v.get_children():
			if c is CanvasItem:
				c.visible = (str(c.name) == "sprite")
		var ps = v.get_node_or_null("sprite")
		if ps != null:
			for c in ps.get_children():
				if c is CanvasItem:
					c.visible = false
			if ps is Sprite2D and skin is Texture2D:
				ps.texture = skin
		return
	var spr = v.get_node_or_null("Sprite2D")
	var low = v.get_node_or_null("sprite")
	var kind = m.get("type")
	var arr = m.get("sprites")
	var sc = m.get_script()
	if not (arr is Array) and sc != null:
		# "sprites" is a script constant on spikes and springs.
		arr = preload("res://sfmods/modapi/export_compat.gd").script_constants(sc).get("sprites")   # Mod build: Mod API extends spikes.gd
	# spikes: texture picked by "type"
	if spr is Sprite2D and kind is int and arr is Array and kind >= 0 and kind < arr.size() and arr[kind] is Texture2D:
		spr.texture = arr[kind]
		if colorblind:
			var cb = m.get("color_blind_tiny_sprite") if kind == 9 else m.get("color_blind_sprite")
			if cb is Texture2D:
				spr.texture = cb
	# springs: texture picked by health
	var mh = m.get("max_health")
	if spr is Sprite2D and mh is int and arr is Array and not (kind is int) and arr.size() > 0:
		var si: int = clampi(mh - 1, 0, mini(2, arr.size() - 1))
		if arr[si] is Texture2D:
			spr.texture = arr[si]
	# moving platforms: texture picked by "texture_index"
	var ti = m.get("texture_index")
	var texs = m.get("textures")
	if low is Sprite2D and ti is int and texs is Array and ti >= 0 and ti < texs.size() and texs[ti] is Texture2D:
		low.texture = texs[ti]
	# CUSTOM BUILD: cannons: the normal or ice frame and the facing
	# (cannon.gd _ready)
	var ct = m.get("cannon_type")
	if low is Sprite2D and ct is int and low.hframes * low.vframes > ct:
		low.frame = ct
		low.flip_h = bool(m.get("reversed_direction"))
	# one-way platforms: texture picked by "platform_type"; a stretched one
	# (meta le_len, see oneway_platform.gd) is drawn by that script's
	# le_draw_long and gets its longer collision box (hitboxes, selection)
	var pt = m.get("platform_type")
	if spr is Sprite2D and pt is int and texs is Array and pt >= 0 and pt < texs.size() and texs[pt] is Texture2D:
		spr.texture = texs[pt]
		var sc2 = m.get_script()
		if m.has_meta("le_len") and float(m.get_meta("le_len")) != 32.0 and v is CanvasItem and sc2 != null:
			var length := float(m.get_meta("le_len"))
			var tex: Texture2D = texs[pt]
			spr.visible = false
			var cs = v.get_node_or_null("CollisionShape2D")
			if cs is CollisionShape2D and cs.shape is RectangleShape2D:
				cs.shape = cs.shape.duplicate()
				cs.shape.size = Vector2(length, cs.shape.size.y)
			v.draw.connect(func(): sc2.le_draw_long(v, tex, length))
			v.queue_redraw()
	# CUSTOM BUILD (0.2.6): a bed's portal (bed.gd hides it until it opens;
	# in editor levels it never does)
	if m.get("bed_level") != null:
		var bed_tp = v.get_node_or_null("teleporter")
		if bed_tp is CanvasItem:
			bed_tp.visible = false
	# seasonal variants (checkpoints, springs)
	var seasonal := false
	for nm in ["halloween", "christmas"]:
		var flag = m.get(nm)
		var alt_sprite = v.get_node_or_null(nm + "_sprite")
		if flag is bool and alt_sprite is CanvasItem:
			alt_sprite.visible = flag
			if flag:
				seasonal = true
	if seasonal:
		if spr is CanvasItem:
			spr.visible = false
		if low is CanvasItem:
			low.visible = false
	# CUSTOM BUILD (0.3.2): a well placed with the editor is just the well
	# (well.gd): no ground under it in the preview either
	if m.has_meta("le_well_only"):
		var wg = v.get_node_or_null("well_ground")
		if wg != null:
			wg.get_parent().remove_child(wg)
			wg.free()
	# CUSTOM BUILD (0.3.1): a finish set to Akamaru (challenge_finish.gd), in
	# the dog you have equipped unless it has art of your own
	var ak = m.get("akamaru")
	var dog = v.get_node_or_null("akamaru_sprite")
	if ak is bool and dog is Sprite2D:
		dog.visible = ak
		var flag_spr = v.get_node_or_null("AnimatedSprite2D")
		if flag_spr is CanvasItem:
			flag_spr.visible = not ak
		if ak and not m.has_meta("le_art_id"):
			var e = Stats["save_data"].get("equiped_akamaru", "default")
			var dt = DogCosmetics.new().texture_for(str(e) if str(e) != "" else "default")
			if dt is Texture2D:
				dog.texture = dt
	# CUSTOM BUILD (0.3): custom art (pictures, spike skins, block styles and
	# recolours of your own; see le_art.gd), on the preview only
	if m.has_meta("le_art_id"):
		var art = load("res://level_editor/le_art.gd")
		art.apply(v, str(m.get_meta("le_art_id")), art.entry_for(m))


# CUSTOM BUILD: a background picture chosen in the editor is saved in the
# level as compressed picture data (WebP, base64) in the background's meta
# "le_bg_img", not as an ImageTexture, which Godot writes out as raw pixels in
# text: a 1920x1080 picture became ~25 MB of numbers to parse on every load.
# The editor writes it (_write_scene); this turns it back into a texture, for
# previews (fixup) and the game (LevelBase). Kept per picture, so loading a
# level again doesn't decode it again.
static var _bg_cache := {}    # hash of the data -> ImageTexture
static var _bg_data := {}     # texture instance id -> its data (no re-encoding on save)


static func bg_texture(b64: String) -> Variant:
	var key := b64.hash()
	if _bg_cache.has(key):
		return _bg_cache[key]
	var raw := Marshalls.base64_to_raw(b64)
	var img := Image.new()
	if img.load_webp_from_buffer(raw) != OK and img.load_png_from_buffer(raw) != OK:
		return null
	var tex := ImageTexture.create_from_image(img)
	if _bg_cache.size() > 6:
		_bg_cache.clear()
	_bg_cache[key] = tex
	_bg_data[tex.get_instance_id()] = b64
	return tex


# The data for a picture: lossless WebP, or lossy (still sharp) when that is
# over 1.5 MB, so a shared level stays under the level server's limit.
static func bg_encode(tex: Texture2D) -> String:
	var id := tex.get_instance_id()
	if _bg_data.has(id):
		return _bg_data[id]
	var img := tex.get_image()
	if img == null or img.is_empty():
		return ""
	var raw := img.save_webp_to_buffer(false)
	if raw.size() > 1536 * 1024:
		raw = img.save_webp_to_buffer(true, 0.9)
	var b64 := Marshalls.raw_to_base64(raw)
	_bg_data[id] = b64
	return b64


static func restore_background(bg) -> void:
	if bg is TextureRect and bg.texture == null and bg.has_meta("le_bg_img"):
		bg.texture = bg_texture(str(bg.get_meta("le_bg_img")))


# fixup() for a whole tree: m and v have the same shape (v = m.duplicate(0)).
static func fixup_tree(m: Node, v: Node, player, skin, colorblind: bool) -> void:
	fixup(m, v, m == player, skin, colorblind)
	if m == player:
		return
	# Matched by name, not position: the copy may have had children stripped.
	for mc in m.get_children():
		var vc = v.get_node_or_null(NodePath(str(mc.name)))
		if vc != null:
			fixup_tree(mc, vc, player, skin, colorblind)
	add_face_spikes(m, v, colorblind)


# CUSTOM BUILD: spikes on a moving platform's faces (meta le_spike_faces, set
# in the level editor: an Array of "1", "2" and, on the slope platform, "s").
# The game's spike platforms are a moving platform with spikes on it; these
# make the same out of the plain ones. Unturned, the flat platform's side 1
# is its top and side 2 its bottom; the slope platform's side 1 is its bottom,
# side 2 its upright side and "s" its slope, covered from end to end. Real
# spikes in the game (le_runtime.gd), drawn copies in the editor's view and
# the thumbnails (fixup_tree). A spike's origin is the middle of its base.
const SPIKE_SCENE := "res://items/spikes.tscn"
const SPIKE_TYPE := {"moving_platform": 1, "moving_slope_platform": 2}    # the game's spike platforms' looks
const SPIKE_FACES := {
	# 32 x 8, from y -8 to 0
	"moving_platform": {"1": [[Vector2(-8, -8), 0.0], [Vector2(8, -8), 0.0]],
		"2": [[Vector2(-8, 0), PI], [Vector2(8, 0), PI]]},
	# the triangle (-16, 0), (16, 0), (16, -32)
	"moving_slope_platform": {"1": [[Vector2(-8, 0), PI], [Vector2(8, 0), PI]],
		"2": [[Vector2(16, -8), PI * 0.5], [Vector2(16, -24), PI * 0.5]],
		"s": []},
}


# [position, rotation] of every spike for these faces.
static func spike_spots(base: String, faces: Array) -> Array:
	var out := []
	var all: Dictionary = SPIKE_FACES.get(base, {})
	for f in ["1", "2", "s"]:
		if not faces.has(f) or not all.has(f):
			continue
		if f == "s":
			# the slope, (-16, 0) to (16, -32): three spikes 16 wide covering
			# it tip to tip, the end ones flush with the corners, the middle one
			# overlapping them. Frogorian's hand-placed layout (test3): the
			# knight can still stand on the top tip and wall jump off the
			# corners.
			# They sit 1 px out from the slope: a spike's hit box reaches 2.1 px
			# from its base, and a knight sliding down a 45 degree slope keeps
			# his hurt box about 2.2 px off it, so spikes right on the line
			# never touched him. 1 px out they overlap him by about 0.8 px.
			# The end ones sit 10 px from the tips (2 px in from flush): their
			# hit boxes (14 x 2, turned) then end exactly at the tips' lines
			# (x -16, y -32), so going straight up past the bottom tip or
			# straight left off the top tip is safe; flush, they stuck out
			# 1.4 px past both.
			var a := Vector2(-16, 0)
			var b := Vector2(16, -32)
			var length := a.distance_to(b)
			var out_dir := Vector2(-1, -1).normalized()
			for d in [10.0, length * 0.5, length - 10.0]:
				out.append([a + (b - a) * (d / length) + out_dir, -PI * 0.25])
		else:
			out.append_array(all[f])
	return out


static func add_face_spikes(m: Node, target: Node, colorblind := false) -> void:
	for c in target.get_children():
		if c.has_meta("le_face_spike"):
			target.remove_child(c)
			c.queue_free()
	var base := str(m.scene_file_path).get_file().get_basename()
	var faces = m.get_meta("le_spike_faces", [])
	if not SPIKE_FACES.has(base) or not (faces is Array) or faces.is_empty():
		return
	var ps = load(SPIKE_SCENE)
	if not (ps is PackedScene):
		return
	var spots := spike_spots(base, faces)
	for i in spots.size():
		var s: Node2D = ps.instantiate()
		s.set("type", SPIKE_TYPE[base])
		var put: Node2D = s
		if m != target:
			# a preview: a script-less copy, with the look the script would give it
			put = s.duplicate(0)
			fixup(s, put, false, null, colorblind)
			sanitize(put)
			s.free()
		put.name = "le_face_spike_%d" % i
		put.set_meta("le_face_spike", true)
		put.position = spots[i][0]
		put.rotation = spots[i][1]
		target.add_child(put)


# CUSTOM BUILD: signal links an object got to another object of its own kind
# (a placed checkpoint wired to the first checkpoint's own handlers: when the
# knight touched the second one, the first one lit up again and took the
# respawn point back). Removed from a loaded level, in the game and the
# editor, so levels saved with them are repaired.
static func drop_cross_links(root: Node) -> void:
	var nodes := root.find_children("*", "", true, false)
	nodes.append(root)
	for n in nodes:
		var sp := str(n.scene_file_path)
		if sp == "":
			continue
		for s in n.get_signal_list():
			var sig := str(s["name"])
			for c in n.get_signal_connection_list(sig):
				var cb: Callable = c["callable"]
				if cb.is_custom():
					continue
				var t = cb.get_object()
				if t is Node and t != n and str(t.scene_file_path) == sp:
					n.disconnect(sig, cb)


# CUSTOM BUILD: a level's own music, an mp3 kept inside the level (root meta
# "le_music_mp3", base64; at most MP3_MAX bytes before encoding). Registered
# with the game's music list under a key of its own, which is what the
# level's "main_music" then holds. Returns that key ("" when there is none).
const MP3_MAX := 10 * 1024 * 1024

static func register_music(root: Node) -> String:
	if not root.has_meta("le_music_mp3"):
		return ""
	return register_mp3(str(root.get_meta("le_music_mp3")))


# CUSTOM BUILD (0.3): any mp3 kept in a level (the level's own, or a camera
# room's: meta le_music_mp3 on the room), registered the same way.
static func register_mp3(b64: String) -> String:
	if b64 == "":
		return ""
	var key := "le_mp3_%d" % b64.hash()
	if not Sounds.music.has(key):
		var raw := Marshalls.base64_to_raw(b64)
		if raw.size() == 0 or raw.size() > MP3_MAX:
			return ""
		var s := AudioStreamMP3.new()
		s.data = raw
		s.loop = true
		Sounds.music[key] = s
	return key


static func find_player(root: Node) -> Variant:

	var pp = root.get("player_path")
	if pp is NodePath and pp != NodePath("") and root.has_node(pp):
		return root.get_node(pp)
	for nm in ["player_and_start/player", "player_fools_2025", "player"]:
		var p = root.get_node_or_null(nm)
		if p != null:
			return p
	return null


# The middle of a 320x180 shot that looks at `spot` without leaving the camera
# area `lim` (when the area is big enough to hold it).
static func shot_center(spot: Vector2, lim) -> Vector2:
	var c := spot
	if lim is Rect2:
		var half := SHOT_SIZE * 0.5
		if lim.size.x >= SHOT_SIZE.x:
			c.x = clampf(c.x, lim.position.x + half.x, lim.end.x - half.x)
		else:
			c.x = lim.get_center().x
		if lim.size.y >= SHOT_SIZE.y:
			c.y = clampf(c.y, lim.position.y + half.y, lim.end.y - half.y)
		else:
			c.y = lim.get_center().y
	return c


static func save_shot(scene: String, img: Image) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DIR))
	img.save_png(ProjectSettings.globalize_path(cache_path(scene)))


# ---------------------------------------------------------------------
# Your levels and their folders
# ---------------------------------------------------------------------

const LEVEL_DIR := "user://le_levels/"
# Folders under user://le_levels/ that are the editor's own, not yours.
const NOT_FOLDERS := ["presets"]
const GAME_GROUPS := ["Challenge levels", "Training levels", "Secret levels", "Expert levels",
	"Halloween", "Christmas", "Misc"]


# Your folders, A-Z: names of the sub-folders of user://le_levels/.
static func custom_folders() -> Array:
	var out := []
	var da := DirAccess.open(LEVEL_DIR)
	if da != null:
		for d in da.get_directories():
			if not d.begins_with(".") and not d.begins_with("_") and not NOT_FOLDERS.has(d):
				out.append(d)
	out.sort_custom(func(a, b): return str(a).naturalnocasecmp_to(str(b)) < 0)
	return out


# [[path, name]] for the levels in one folder ("" = the top of My levels), A-Z.
# Files starting with "_" are the editor's own (e.g. the unnamed playtest).
static func custom_levels_in(folder: String) -> Array:
	var dir := LEVEL_DIR if folder == "" else LEVEL_DIR + folder + "/"
	var out := []
	var da := DirAccess.open(dir)
	if da != null:
		for f in da.get_files():
			if f.ends_with(".tscn") and not f.begins_with("_"):
				var nm := level_name(dir + f)
				out.append([dir + f, nm if nm != "" else f.get_basename().capitalize()])
	out.sort_custom(func(a, b): return str(a[1]).naturalnocasecmp_to(str(b[1])) < 0)
	return out


# Every level of yours, in every folder.
static func all_custom_levels() -> Array:
	var out := custom_levels_in("")
	for d in custom_folders():
		out.append_array(custom_levels_in(str(d)))
	return out


# Which folder a game level goes in, by where it lives or the prefix of its
# name: C- challenge, T- / TT- training, S- secret, E- expert.
static func game_group(path: String, shown: String) -> String:
	if path.contains("halloween"):
		return "Halloween"
	if path.contains("christmas"):
		return "Christmas"
	var pre := shown.get_slice(":", 0).strip_edges()
	if pre.begins_with("C-"):
		return "Challenge levels"
	if pre.begins_with("T-") or pre.begins_with("TT-"):
		return "Training levels"
	if pre.begins_with("S-"):
		return "Secret levels"
	if pre.begins_with("E-"):
		return "Expert levels"
	return "Misc"


# ---------------------------------------------------------------------
# Moving out of the project folder
# ---------------------------------------------------------------------
#
# Levels used to live in res://custom_levels/, inside the project. The project
# folder is what gets zipped and handed to friends, so nothing personal may be
# saved there; levels now live in user://le_levels/ (%APPDATA%\SirFallenLevelEditor\).
# The first time the new folder is needed, levels and presets found in the old
# one are copied over. Nothing is deleted from the old folder. The old online
# settings file is not copied: it was never used for a username.

const OLD_LEVEL_DIR := "res://custom_levels/"


static func migrate_old_levels() -> void:
	var new_abs := ProjectSettings.globalize_path(LEVEL_DIR)
	if DirAccess.dir_exists_absolute(new_abs):
		return
	DirAccess.make_dir_recursive_absolute(new_abs)
	# CUSTOM BUILD: levels live in the app's own data folder only. The old
	# step that copied levels out of the project folder (res://custom_levels)
	# is gone, so a level left in a copy of the project is never picked up by
	# the next person who runs it.



static func _copy_levels(src: String, dst: String, depth: int) -> void:
	var da := DirAccess.open(src)
	if da == null or depth > 3:
		return
	DirAccess.make_dir_recursive_absolute(dst)
	for f in da.get_files():
		# "_" files are scratch (the unnamed playtest); "." files are settings
		if f.begins_with("_") or f.begins_with("."):
			continue
		if f.ends_with(".tscn") or f.ends_with(".png"):
			DirAccess.copy_absolute(src.path_join(f), dst.path_join(f))
	for d in da.get_directories():
		# .thumbs is a cache and gets rebuilt
		if not d.begins_with("."):
			_copy_levels(src.path_join(d), dst.path_join(d), depth + 1)

extends RefCounted
# CUSTOM BUILD: sharing levels through Frogorian's own level server (level editor
# Browse tab). See level_server/README.md for the server.
#
# This is the only place the level editor talks to the network, and only to the
# level server the Sir Fallen Mod Manager uses. Nothing here touches Steam.

# Public version: the level server is the mod manager's server, from the launch
# file (ModAPI.server_url(), SPEC 3.1): the live edition's is the server on
# Frogorian's Pi, the next edition's is a local test server (http://127.0.0.1:8790).
# "" (no server, or an old launch file) = online features are off. The live
# server only answers requests that carry GAME_KEY; a local one needs no key.
static func server_url() -> String:
	return ModAPI.server_url()

# Mod build: its own key. The Pi refuses the standalone editor's old key, so
# everyone plays through the Sir Fallen Mod Manager.
const GAME_KEY := "e44f8645724b614719d174fa7cbf6585"
const CFG := "user://le_online.cfg"    # your username + its token

# The version of this copy of the level editor, and of the game release it is
# part of: the release tool (mod-release-tools) reads it from here, so the
# game, its levels, the update window and the Pi all say the same thing.
# Change it only when Frogorian says a version is going out (see CHANGELOG.md).
# Every level saved here carries it (root meta "le_version"), and playing a
# public level made with a different version shows a warning first.
# CUSTOM BUILD (0.2.3): a string ("0.2.3"); it was a number up to 0.2.2
# (0.1, 0.2), which old levels still carry. Small batches count up the last
# part (0.2.1, 0.2.2, ...); 0.3, 0.4 ... are for big changes, 1.0 is the full
# release. Levels from before versions existed count as 0.
const EDITOR_VERSION := "1.1.1"
# Mod build: levels made with the 0.3 editors (0.3, 0.3.1, 0.3.2: the
# friends test) play the same here, so they get no warning.
const PLAYS_SAME_FROM := "0.3"

# The biggest level file the server accepts (its MAX_SCENE in level_server/
# server.py: change both together). The editor's size bar and the upload
# check go by this.
const SCENE_CAP := 20 * 1024 * 1024

# The version of the editor this player last launched a level with (the first
# launch after an update shows a warning, see level_select.gd).
const SEEN := "user://le_seen_version.cfg"
const DOWNLOAD_FOLDER := "Downloaded"             # under user://le_levels/
const THUMB_DIR := "user://le_levels/.thumbs/"

# Resource types that carry code of their own (same list as the server's).
const CODE_TYPES := ["GDScript", "CSharpScript", "Script", "GDExtension", "NativeScript",
	"VisualScript", "JavaScriptBridge", "JavaScriptObject"]
# The characters Python's str.splitlines() breaks lines at, besides "\n"
# (the server reads levels with it): CR, VT, FF, FS, GS, RS, NEL, LS, PS.
const SPLITLINES_BREAKS := [0x0d, 0x0b, 0x0c, 0x1c, 0x1d, 0x1e, 0x85, 0x2028, 0x2029]
# res:// folders a level may not point into: the editor's saved levels and
# editor add-ons. The server's _NOT_GAME also lists the mod loader's folders
# (mods' own files, resource packs, the loader itself); scene_problem refuses
# every top folder whose name starts with "sf" instead (the game has none, and
# mods may not write the loader's folder name, not even in a string).
const NOT_GAME := ["res://custom_levels", "res://addons"]
# The kinds of object a level may have (a [node] line's type=, a
# [sub_resource]'s type=): the server's NODE_TYPES and SUB_RESOURCE_TYPES,
# change them together. What the game's own levels and items use and what this
# editor writes; anything else is refused, so a level can't bring in objects
# that reach outside the game (HTTPRequest) or call functions by name
# (AnimationPlayer's method tracks). Nodes made from a game scene (instance=)
# have no type= and are the game's own.
const NODE_TYPES := ["Node", "Node2D", "Marker2D", "Label", "RichTextLabel", "Sprite2D",
	"AnimatedSprite2D", "CollisionShape2D", "CollisionPolygon2D", "Area2D", "StaticBody2D",
	"AnimatableBody2D", "RigidBody2D", "CharacterBody2D", "TileMap", "TileMapLayer",
	"TextureRect", "ColorRect", "Panel", "Control", "HBoxContainer", "VBoxContainer",
	"CenterContainer", "MarginContainer", "Timer", "ParallaxBackground", "ParallaxLayer",
	"Parallax2D", "PointLight2D", "VisibleOnScreenNotifier2D", "RemoteTransform2D",
	"RayCast2D", "GPUParticles2D", "CPUParticles2D", "Camera2D", "AudioStreamPlayer",
	"AudioStreamPlayer2D", "CanvasLayer", "NavigationAgent2D", "Polygon2D", "Line2D",
	"Path2D", "PathFollow2D"]
const SUB_RESOURCE_TYPES := ["RectangleShape2D", "CircleShape2D", "CapsuleShape2D",
	"ConvexPolygonShape2D", "ConcavePolygonShape2D", "SegmentShape2D", "SeparationRayShape2D",
	"WorldBoundaryShape2D", "AtlasTexture", "ImageTexture", "Image", "SpriteFrames", "TileSet",
	"TileSetAtlasSource", "TileMapPattern", "PhysicsMaterial", "Gradient", "GradientTexture1D",
	"GradientTexture2D", "Curve", "CurveTexture", "CanvasItemMaterial",
	"ParticleProcessMaterial", "StyleBoxFlat", "StyleBoxEmpty", "StyleBoxTexture",
	"LabelSettings", "OccluderPolygon2D"]
# A [node] line the check can read (the server's _PLAIN_NODE): one line, only
# the attributes Godot 4.7 writes for a node, in their plain forms, each at
# most once.
const _STR := "\"[^\"\\\\\\x00-\\x1f]*\""
const _NODE_ATTR := "(name|type|parent|index|owner) *= *(" + _STR + ")" \
	+ "|(unique_id) *= *(-?[0-9]+)" \
	+ "|(instance) *= *(ExtResource\\( *" + _STR + " *\\))" \
	+ "|(groups) *= *(\\[(?: *" + _STR + "(?: *, *" + _STR + ")*)? *\\])" \
	+ "|(node_paths) *= *(PackedStringArray\\((?: *" + _STR + "(?: *, *" + _STR + ")*)? *\\))"


static func load_cfg() -> Dictionary:
	var out := {"username": "", "token": ""}
	var cf := ConfigFile.new()
	if cf.load(ProjectSettings.globalize_path(CFG)) == OK:
		for k in out.keys():
			out[k] = str(cf.get_value("online", k, ""))
	# CUSTOM BUILD (0.3): no server for a copy newer than the server's release
	# (a test version): Browse, uploads, downloads, likes, comments and
	# leaderboard times all go by this, so none of them reach the server
	out["server"] = server_url() if online_allowed() else ""
	return out


# ---- CUSTOM BUILD (0.3): test versions stay off the server ----
#
# A copy whose version is newer than the release on the server (a test build
# of the next version, handed to a friend to try) must not upload, download
# or post anything: its levels could break the released version's. The
# server's version comes from the update check (le_update.gd, which only
# reads the signed release notice), and is kept in SERVER_VER so the game
# knows it before checking again. Until the server has been asked once,
# online features wait.
# (Mod build: always allowed, see online_allowed. Public version: the update
# check, le_update.gd, is gone: the mod manager keeps the mod up to date.)
const SERVER_VER := "user://le_server_version.cfg"


static func server_version() -> String:
	var cf := ConfigFile.new()
	if cf.load(ProjectSettings.globalize_path(SERVER_VER)) == OK:
		return str(cf.get_value("server", "version", ""))
	return ""


static func remember_server_version(v: String) -> void:
	if v == "" or v == server_version():
		return
	var cf := ConfigFile.new()
	cf.set_value("server", "version", v)
	cf.save(ProjectSettings.globalize_path(SERVER_VER))


static func online_allowed() -> bool:
	# Mod build: always current (the mod manager keeps it up to date).
	return true
	var sv := server_version()
	return sv != "" and compare_versions(EDITOR_VERSION, sv) <= 0


# Why online features are off ("" when they aren't).
static func online_note() -> String:
	# Mod build: online is never switched off for being out of date.
	return ""
	var sv := server_version()
	if sv == "":
		return "Checking the level server..."
	if compare_versions(EDITOR_VERSION, sv) > 0:
		return "This is test version %s, newer than the level server's %s, so online features are off." % [version_text(EDITOR_VERSION), version_text(sv)]
	return ""


# The editor version a level file was saved with, as text ("0" when it doesn't
# say; the whole-number versions 1 and 2 from the first builds count as 0 too).
# Levels from 0.2.3 on store a string (le_version = "0.2.3"), older ones a
# number (le_version = 0.2); both read the same way.
static func level_version(text: String) -> String:
	var key := "metadata/le_version = "
	var i := text.find(key)
	if i < 0:
		return "0"
	var v := text.substr(i + key.length(), 24).split("\n")[0].strip_edges().trim_prefix("\"").trim_suffix("\"")
	if v == "" or not v.contains("."):
		return "0"
	return v


static func version_text(v: String) -> String:
	return v if v != "" else "0"


# -1, 0 or 1 as version a is older than, the same as or newer than b
# ("0.2" = "0.2.0" < "0.2.3" < "0.3").
static func compare_versions(a: String, b: String) -> int:
	var pa := a.split(".")
	var pb := b.split(".")
	for k in maxi(pa.size(), pb.size()):
		var x: int = pa[k].to_int() if k < pa.size() else 0
		var y: int = pb[k].to_int() if k < pb.size() else 0
		if x != y:
			return -1 if x < y else 1
	return 0


# "" when the level matches this copy, else what to tell the player.
static func version_note(text: String) -> String:
	var v := level_version(text)
	var c := compare_versions(v, EDITOR_VERSION)
	if c < 0 and compare_versions(v, PLAYS_SAME_FROM) < 0:
		return "This level was made with an older version of the level editor (version %s; this copy is version %s). Parts of it may not work properly." % [version_text(v), version_text(EDITOR_VERSION)]
	if c > 0:
		return "This level was made with a newer version of the level editor (version %s; this copy is version %s). Update the game: parts of it may not work here." % [version_text(v), version_text(EDITOR_VERSION)]
	return ""


# The editor version this player last launched a level with ("" for none; one
# stored as a number by an older copy reads as its text, which never matches
# a string version, so the first launch after updating still says so).
static func seen_version() -> String:
	var cf := ConfigFile.new()
	if cf.load(ProjectSettings.globalize_path(SEEN)) == OK:
		var v = cf.get_value("seen", "version", "")
		return v if v is String else ""
	return ""



static func set_seen_version() -> void:
	var cf := ConfigFile.new()
	cf.set_value("seen", "version", EDITOR_VERSION)
	cf.save(ProjectSettings.globalize_path(SEEN))



static func save_cfg(cfg: Dictionary) -> void:

	var cf := ConfigFile.new()
	for k in ["username", "token"]:
		cf.set_value("online", k, str(cfg.get(k, "")))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://"))
	cf.save(ProjectSettings.globalize_path(CFG))


# "pi:8790" -> "http://pi:8790", trailing slashes dropped.
static func base_url(server: String) -> String:
	var s := server.strip_edges().trim_suffix("/")
	if s == "":
		return ""
	if not (s.begins_with("http://") or s.begins_with("https://")):
		s = "http://" + s
	return s


# Why this level can't be used, or "" if it's fine. A level is a Godot scene,
# and a scene can bring code with it. The game's own scripts are trusted;
# built-in scripts, script-like resources and files from outside the game are
# not. The server runs the same check on upload; this runs it again on
# download, because the server is only as trustworthy as whoever can reach it.
#
# Public version: the server's check (sf-level-server/server.py,
# scene_problem), step for step. Godot 4.7 reads a scene one character at a
# time, not line by line: every code up to 32 counts as a space, ";" starts a
# comment, a "[" starts a tag anywhere a property may start (its name may
# come after spaces, control characters or a comment), and strings may use
# escapes. So the check:
#  1. runs the line-by-line check: a line that starts with a resource tag must
#     be plain name="value" pairs, the way Godot writes them; a tag anywhere
#     else on a line is refused, and so is script/source. (Godot also reads
#     tags split over lines, escaped values, &"GDScript" and repeated names;
#     those could hide a script, and the editor never writes them.)
#  2. reads the text the way Godot does and refuses: a resource tag after
#     other text, control characters or a comment; script/source written with
#     escapes or spaces; Resource("path") and Object(Type, ...) outside
#     strings (they load any file, or build any object, a script included);
#     strings that never end; NUL characters; files in what the mod loader
#     mounts (any res:// top folder whose name starts with "sf": mods' own
#     files, resource packs, the loader itself).
# On top of the server's check, this one also refuses files this copy of the
# game doesn't have, and an ext_resource whose uid the game knows and names a
# file the check would refuse (Godot loads the uid's file, not path=).
static func scene_problem(text: String) -> String:
	if not text.begins_with("[gd_scene"):
		return "it isn't a Godot scene"
	if RegEx.create_from_string("\\x00").search(text) != null:
		return "it has a character the check can't read"
	# script/source, even with spaces or control characters inside (Godot
	# drops those from a property name written without quotes)
	var source := RegEx.create_from_string(_spaced("script/source"))
	if source.search(text) != null:
		return "it contains a built-in script"
	# A resource tag the check can read: plain name="value" pairs on one line,
	# spaces only, no escapes, no control characters.
	var plain := RegEx.create_from_string("\\A\\[ *(ext_resource|sub_resource)((?: +[A-Za-z0-9_]+ *= *\"[^\"\\\\\\x00-\\x1f]*\")*) *\\]\\z")
	var attr_re := RegEx.create_from_string("([A-Za-z0-9_]+) *= *\"([^\"]*)\"")
	var problem := _line_problem(text, plain, attr_re)
	if problem != "":
		return problem
	return _token_problem(text, plain, attr_re, source)


# Step 1 (the server's _line_problem).
static func _line_problem(text: String, plain: RegEx, attr_re: RegEx) -> String:
	# a resource tag at the start of a line; codes up to 32 count as spaces
	var tag_start := RegEx.create_from_string("\\A\\[[\\x00-\\x20]*(?:ext_resource|sub_resource)(?![A-Za-z0-9_])")
	var tag_any := RegEx.create_from_string("\\[[\\x00-\\x20]*(?:ext_resource|sub_resource)(?![A-Za-z0-9_])")
	# the server splits lines with Python's splitlines(): these break a line too
	for c in SPLITLINES_BREAKS:
		text = text.replace(char(c), "\n")
	for raw in text.split("\n"):
		var line: String = raw.strip_edges()
		if line == "[" or tag_start.search(line) != null:
			var problem := _tag_problem(line, plain, attr_re)
			if problem != "":
				return problem
		elif tag_any.search(line) != null:
			return "it has a resource line the check can't read"
		elif line.contains("script/source"):
			return "it contains a built-in script"
	return ""


# Step 2 (the rest of the server's scene_problem): read the text the way
# Godot's tokenizer does. Only strings, comments, tags and words that end in
# Resource or Object matter, so it jumps from one to the next.
static func _token_problem(text: String, plain: RegEx, attr_re: RegEx, source: RegEx) -> String:
	# A word counts if it only ends in Resource or Object: Godot reads
	# "1eResource" as the number 1e and then Resource.
	var next := RegEx.create_from_string("[\"\\[;]|(?<![A-Za-z0-9_])[A-Za-z0-9_]*?(?:Resource|Object)(?![A-Za-z0-9_])")
	var stops := RegEx.create_from_string("[\"\\\\]")
	var word := RegEx.create_from_string("[A-Za-z0-9_]+")
	var n := text.length()
	var i := 0
	while true:
		var m := next.search(text, i)
		if m == null:
			return ""
		i = m.get_start()
		var c := text.unicode_at(i)
		if c == 59:  # ";": a comment, to the end of the line
			var nl := text.find("\n", i)
			if nl < 0:
				return ""
			i = nl + 1
		elif c == 34:  # a string
			var got := _read_string(text, i, stops)
			if got.is_empty():
				return "it has a string the check can't read"
			i = int(got[0])
			if source.search(str(got[1])) != null:
				return "it contains a built-in script"
		elif c == 91:  # "[": a tag, if a tag's name comes next
			var j := _skip_space(text, i + 1)
			var w := word.search(text, j)
			var tag := w.get_string() if w != null and w.get_start() == j else ""
			if tag == "ext_resource" or tag == "sub_resource" or tag == "node":
				# A tag the loader acts on: it must be its whole line, plain.
				var start := 0 if i == 0 else text.rfind("\n", i - 1) + 1
				if text.substr(start, i - start).replace(" ", "").replace("\t", "") != "":
					return "it has a resource line the check can't read"
				if text.substr(i + 1, j - i - 1).replace(" ", "") != "":
					return "it has a resource line the check can't read"
				var stop := text.find("\n", i)
				if stop < 0:
					stop = n
				var line := text.substr(i, stop - i).rstrip(" \t\r")
				var problem := _tag_problem(line, plain, attr_re)
				if problem != "":
					return problem
				i += line.length()
			else:
				i += 1
		else:  # a word that ends in Resource or Object
			var wd := m.get_string()
			i = m.get_end()
			if wd != "ExtResource" and wd != "SubResource":
				var k := _skip_space(text, i)
				if k < n and text.unicode_at(k) == 40:  # "("
					if wd.ends_with("Object"):
						return "it makes an object from the level's text"
					return "it loads a file by its path"
	return ""


# Why this resource tag (one whole line) is refused, or "" (the server's
# _tag_problem, plus the checks only this copy of the game can do).
static func _tag_problem(line: String, plain: RegEx, attr_re: RegEx) -> String:
	if RegEx.create_from_string("\\A\\[ *node(?![A-Za-z0-9_])").search(line) != null:
		return _node_problem(line)
	var m := plain.search(line)
	if m == null:
		return "it has a resource line the check can't read"
	var kind := m.get_string(1)
	var pairs := attr_re.search_all(m.get_string(2))
	var attrs := {}
	for pm in pairs:
		attrs[pm.get_string(1)] = pm.get_string(2)
	if attrs.size() != pairs.size():
		return "it has a resource line the check can't read"
	var type := str(attrs.get("type", ""))
	if kind == "sub_resource":
		if CODE_TYPES.has(type):
			return "it contains a built-in script"
		if not SUB_RESOURCE_TYPES.has(type):
			return "it has a kind of object levels can't have (%s)" % type
		return ""
	if type == "GDExtension" or type == "CSharpScript":
		return "it refers to native code"
	var path := str(attrs.get("path", ""))
	var problem := _path_problem(path, type)
	if problem != "":
		return problem
	# Godot loads a uid it knows from the uid's path, not from path=. That
	# path gets the same checks. It may differ from path= in a level saved
	# before the game moved a file (DESIGN.md "Old levels and moved game
	# files": levels/challenges/challenge.gd is now levels/sub_levels/): the
	# uid then names the file's new place, which is fine.
	var load_path := path
	if attrs.has("uid"):
		var id := ResourceUID.text_to_id(str(attrs["uid"]))
		if id != ResourceUID.INVALID_ID and ResourceUID.has_id(id):
			load_path = ResourceUID.get_id_path(id)
			if load_path != path:
				problem = _path_problem(load_path, type)
				if problem != "":
					return "its uid points to another file than %s, and %s" % [path, problem.trim_prefix("it ")]
	if not ResourceLoader.exists(load_path):
		return "it needs a file this copy of the game doesn't have (%s)" % load_path
	return ""


# Why this [node] line (one whole line) is refused, or "" (the server's
# _node_problem).
static func _node_problem(line: String) -> String:
	var plain := RegEx.create_from_string("\\A\\[ *node((?: +(?:" + _NODE_ATTR + "))*) *\\]\\z")
	var m := plain.search(line)
	if m == null:
		return "it has a node line the check can't read"
	var attrs := {}
	for a in RegEx.create_from_string(_NODE_ATTR).search_all(m.get_string(1)):
		for k in [1, 3, 5, 7, 9]:
			if a.get_start(k) >= 0:
				var key := a.get_string(k)
				if attrs.has(key):
					return "it has a node line the check can't read"
				attrs[key] = a.get_string(k + 1)
				break
	var type := str(attrs.get("type", "\"\"")).substr(1).trim_suffix("\"")
	if type != "" and not NODE_TYPES.has(type):
		return "it has a kind of object levels can't have (%s)" % type
	return ""


# Why a level may not load this res:// path (path= of an ext_resource, or the
# path its uid names), or "".
static func _path_problem(path: String, type: String) -> String:
	if not path.begins_with("res://"):
		return "it refers to a file outside the game"
	if path.begins_with("res://sfmods/"):
		return "it refers to a mod's own file (%s)" % path
	if path.contains(".."):
		return "it refers to a file that isn't part of the game"
	for folder in NOT_GAME:
		if path.begins_with(folder):
			return "it refers to a file that isn't part of the game"
	# what the mod loader mounts: res://sfmods/, res://sfpacks/ and its own folder
	var rest := path.substr(6)
	if rest.contains("/") and rest.get_slice("/", 0).to_lower().begins_with("sf"):
		return "it refers to a file that isn't part of the game"
	if type == "Script" and not path.ends_with(".gd"):
		return "it refers to an unknown kind of script"
	return ""


# The index of the next character Godot reads as part of a word or sign:
# codes up to 32 and ";" comments are skipped (the server's _skip_space).
static func _skip_space(text: String, i: int) -> int:
	var n := text.length()
	while i < n:
		var c := text.unicode_at(i)
		if c <= 32:
			i += 1
		elif c == 59:  # ";": a comment, to the end of the line
			var nl := text.find("\n", i)
			i = n if nl < 0 else nl + 1
		else:
			break
	return i


# Read the string whose opening quote is at i, the way Godot's tokenizer does
# (the server's _read_string). Returns [the index after its closing quote, its
# text with the escapes decoded], or [] if it never ends or has an escape
# Godot refuses. The text is "" when there are no escapes (the plain text was
# already checked). Only script/source is looked for in it, so decoded
# characters up to code 32 are left out and ones past "~" become "#".
static func _read_string(text: String, i: int, stops: RegEx) -> Array:
	var n := text.length()
	var parts := PackedStringArray()
	var escaped := false
	i += 1
	while true:
		var m := stops.search(text, i)
		if m == null:
			return []
		var at := m.get_start()
		if text.unicode_at(at) == 34:  # the closing quote
			if not escaped:
				return [at + 1, ""]
			parts.append(text.substr(i, at - i))
			return [at + 1, "".join(parts)]
		# a backslash
		escaped = true
		parts.append(text.substr(i, at - i))
		if at + 1 >= n:
			return []
		var e := text.unicode_at(at + 1)
		i = at + 2
		if e == 117 or e == 85:  # \u: 4 hex digits, \U: 6
			var width := 4 if e == 117 else 6
			var digits := text.substr(i, width)
			if digits.length() != width or not _is_hex(digits):
				return []
			parts.append(_decoded(mini(digits.hex_to_int(), 0x10FFFF)))
			i += width
		elif not [98, 116, 110, 102, 114].has(e):  # \b \t \n \f \r are spaces
			parts.append(_decoded(e))
	return []


static func _decoded(code: int) -> String:
	if code <= 32:
		return ""
	if code >= 127:
		return "#"
	return char(code)


static func _is_hex(s: String) -> bool:
	for k in s.length():
		if not "0123456789abcdefABCDEF".contains(s[k]):
			return false
	return true


# A regex for word with any run of codes 0-32 between its letters.
static func _spaced(word: String) -> String:
	var letters := PackedStringArray()
	for k in word.length():
		letters.append(word[k])
	return "[\\x00-\\x20]*".join(letters)


# The level's text as it is shared: without the animations of objects made
# from the game's scenes. The exported game saves every part of the player
# (its parts are "editable children"), its AnimationPlayers too, and levels
# can't have animations (scene_problem). player.tscn has the same ones, so
# the level plays the same without them. If anything else in the level uses
# one, the text comes back as it was, for scene_problem to refuse.
static func without_animations(text: String) -> String:
	var tag := RegEx.create_from_string("\\A\\[(gd_scene|ext_resource|sub_resource|node|connection|editable) ")
	var anim := RegEx.create_from_string("\\A\\[sub_resource type=\"(?:Animation|AnimationLibrary)\" id=\"([^\"]+)\"\\]")
	var out := PackedStringArray()
	var part := PackedStringArray()    # one tag's line and the lines under it
	var gone := PackedStringArray()    # ids of the animations left out
	var lines := text.split("\n")
	for i in lines.size() + 1:
		if i < lines.size() and tag.search(lines[i]) == null:
			part.append(lines[i])
			continue
		if not part.is_empty():
			var m := anim.search(part[0])
			if m != null:
				gone.append(m.get_string(1))
			elif not _is_animation_part(part):
				out.append_array(part)
		if i < lines.size():
			part = PackedStringArray([lines[i]])
	if gone.is_empty():
		return text
	var res := "\n".join(out)
	for id in gone:
		if res.contains("SubResource(\"%s\")" % id):
			return text
	return res


# Is this [node] a game scene's own AnimationPlayer (no type or instance: the
# level only sets values on it)?
static func _is_animation_part(part: PackedStringArray) -> bool:
	if not part[0].begins_with("[node ") or part[0].contains(" type=\"") or part[0].contains(" instance="):
		return false
	for k in range(1, part.size()):
		if part[k].begins_with("libraries/") or part[k].begins_with("libraries = "):
			return true
	return false


# Give a level a different id (the root's level_id), so its best times and
# saved run never mix with another level's. Public levels in the cache get
# "custom_dl_<server id>" (their leaderboard on the server goes by it).
static func retag(text: String, server_id: String) -> String:
	return retag_id(text, "custom_dl_%s" % server_id)


static func retag_id(text: String, new_id: String) -> String:
	var lines := text.split("\n")
	var nodes := 0
	for i in lines.size():
		if lines[i].begins_with("[node "):
			nodes += 1
			if nodes > 1:
				break
		elif nodes == 1 and lines[i].begins_with("level_id = \""):
			lines[i] = "level_id = \"%s\"" % new_id
			break
	return "\n".join(lines)


static func slug(s: String) -> String:
	var out := ""
	for ch in s.strip_edges().to_lower():
		if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9"):
			out += ch
		elif ch == " " or ch == "_" or ch == "-":
			out += "_"
	out = out.strip_edges().lstrip("_")
	return out.substr(0, 40) if out != "" else "level"


# Public levels are kept in a cache, not in My levels: played from the Browse
# tab, refetched when their author updates them. (Editing one makes a copy of
# your own in My levels instead; see level_select.gd _edit_public.)
const CACHE_DIR := "user://le_cache/"


static func download_path(_name: String, server_id: String) -> String:
	return CACHE_DIR + server_id + ".tscn"


# The cached copy of a public level, or "" if it isn't cached.
static func downloaded(server_id: String) -> String:
	var p := CACHE_DIR + server_id + ".tscn"
	return p if FileAccess.file_exists(p) else ""


static func thumb_path(server_id: String) -> String:
	return THUMB_DIR + "online_%s.png" % server_id


# ---- your username ----
#
# Claimed once on the server (first come, first served) and kept here with the
# secret token the server hands back. Uploads and leaderboard times carry both,
# so nobody else can post as you. The editor offers no way to change it.

static func has_username(cfg: Dictionary) -> bool:
	return str(cfg.get("username", "")) != "" and str(cfg.get("token", "")) != ""


static func auth_headers(cfg: Dictionary) -> PackedStringArray:
	var h := PackedStringArray(["Content-Type: application/json", "X-Game-Key: " + GAME_KEY])
	h.append("X-User: " + str(cfg.get("username", "")))
	h.append("X-Token: " + str(cfg.get("token", "")))
	return h


static func valid_username(s: String) -> bool:
	if s.length() < 3 or s.length() > 16:
		return false
	for ch in s:
		if not ((ch >= "a" and ch <= "z") or (ch >= "A" and ch <= "Z") or (ch >= "0" and ch <= "9") or ch == "_" or ch == "-"):
			return false
	return true


# A downloaded level's leaderboard lives on the server. Its board name is the
# level's id ("custom_dl_<server id>") plus the game's mode suffix.
static func is_server_board(board: String) -> bool:
	return board.begins_with("custom_dl_")


# Unix time -> "11/20/2026", in this computer's time zone.
static func date_text(unix: int) -> String:
	var bias := int(Time.get_time_zone_from_system().get("bias", 0))
	var d := Time.get_date_dict_from_unix_time(unix + bias * 60)
	return "%02d/%02d/%04d" % [int(d["month"]), int(d["day"]), int(d["year"])]


# Headers for a plain read (the list, a picture, a level, a leaderboard).
static func key_headers() -> PackedStringArray:
	return PackedStringArray(["X-Game-Key: " + GAME_KEY])


# ---- updates ----
#
# Which of your level files you have uploaded, and as which server level, so
# Upload on the same file again offers to update it. And which version of each
# downloaded level you have, so a newer one shows "Get update". Both are kept
# outside the project (user://), like everything else that is yours.
const UPLOADS_CFG := "user://le_uploads.cfg"
const DOWNLOADS_CFG := "user://le_downloads.cfg"


static func _cfg_get(file: String, section: String, key: String, fallback):
	var cf := ConfigFile.new()
	if cf.load(ProjectSettings.globalize_path(file)) != OK:
		return fallback
	return cf.get_value(section, key, fallback)


static func _cfg_set(file: String, section: String, key: String, value) -> void:
	var cf := ConfigFile.new()
	cf.load(ProjectSettings.globalize_path(file))
	cf.set_value(section, key, value)
	cf.save(ProjectSettings.globalize_path(file))


static func upload_id(path: String) -> String:
	return str(_cfg_get(UPLOADS_CFG, "uploads", path.md5_text(), ""))


static func set_upload_id(path: String, server_id: String) -> void:
	_cfg_set(UPLOADS_CFG, "uploads", path.md5_text(), server_id)


# CUSTOM BUILD: a public level that was deleted: no file of yours updates it
# any more (the next upload is a new public level).
static func forget_upload(server_id: String) -> void:
	var cf := ConfigFile.new()
	if cf.load(ProjectSettings.globalize_path(UPLOADS_CFG)) != OK or not cf.has_section("uploads"):
		return
	var changed := false
	for k in cf.get_section_keys("uploads"):
		if str(cf.get_value("uploads", k, "")) == server_id:
			cf.erase_section_key("uploads", k)
			changed = true
	if changed:
		cf.save(ProjectSettings.globalize_path(UPLOADS_CFG))



# Mod build (friends test, 2026-12-10): with the server's full list in hand,
# uploads whose level isn't on it any more (deleted online) are forgotten, so
# My levels stops showing "Shared online" for them, even before the list loads.
static func forget_uploads_not_in(alive: Dictionary) -> void:
	var cf := ConfigFile.new()
	if cf.load(ProjectSettings.globalize_path(UPLOADS_CFG)) != OK or not cf.has_section("uploads"):
		return
	var changed := false
	for k in cf.get_section_keys("uploads"):
		if not alive.has(str(cf.get_value("uploads", k, ""))):
			cf.erase_section_key("uploads", k)
			changed = true
	if changed:
		cf.save(ProjectSettings.globalize_path(UPLOADS_CFG))


static func downloaded_version(server_id: String) -> int:
	return int(_cfg_get(DOWNLOADS_CFG, "versions", server_id, 1))


static func set_downloaded_version(server_id: String, version: int) -> void:
	_cfg_set(DOWNLOADS_CFG, "versions", server_id, version)


# "custom_dl_ab12cd34ef56_normal_blind" -> "Normal Blind"
static func board_mode(board: String) -> String:
	var parts := board.split("_", false)
	if parts.size() <= 3:
		return "Normal"
	return " ".join(parts.slice(3)).capitalize()

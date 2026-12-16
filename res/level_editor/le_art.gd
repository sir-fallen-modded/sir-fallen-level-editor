extends RefCounted
# CUSTOM BUILD (0.3): custom art for levels made with the level editor.
#
# Kinds of art (an entry is a Dictionary; "kind" says which):
#   image     a picture (imported, drawn in the pixel painter, a recoloured
#             decoration or a painting with its frame drawn on): placed as a
#             Sprite2D "art" with meta le_art_id
#   blocks    a block style of your own: the tile sheet region of one of the
#             game's styles ("base" = its terrain name), painted over. Placed
#             by painting into a TileMap of its own (meta le_art_id) whose
#             tile set is the game's with that region of the sheet swapped in,
#             so it joins up, has slopes and plays exactly like the base style
#   recolour  a recipe, not a picture: "base" = "terrain:<name>" (a block
#             style: its own TileMap, drawn through le_recolour.gdshader) or
#             "object:<scene path>" (an object, drawn the same way)
#   spikes    a spike skin: the picture spikes (items/spikes.tscn) show
#             instead of their own; the hitbox stays the game's
#   object    (CUSTOM BUILD 0.3.1) one of the game's objects drawn your way:
#             every picture it has on one sheet ("objects of your own")
#
# Art is looks only: collision, hurt boxes and how blocks join stay the
# game's. It travels inside the level: the root meta "le_art" maps an art id
# to its entry, and only art the level uses is kept there (prune, on save).
# Pictures are lossless WebP, base64 ("img"). An id is the SHA-256 of the
# kind, base and picture (or recipe), so the same art is stored once.
#
# Nodes in the editor's model never hold the made textures or tile sets
# (they'd be saved as raw pixels): only the preview (Thumbs.fixup -> apply)
# and the running level (LevelBase -> restore) do.
#
# CUSTOM BUILD (0.3.1): every piece has versions (see "pieces and
# versions"); made and managed in the Art Studio (le_art_studio.gd).
#
# Your library: user://custom_art/ (index.json plus one picture per id).
# Art of your own goes in as "Mine"; art in a level you play (not quick Play)
# is copied in as "From levels I've played", with the level it came from.

const LIB_DIR := "user://custom_art/"
const INDEX := "user://custom_art/index.json"
const SHADER := "res://level_editor/le_recolour.gdshader"
const GROUND_TS := "res://tilesets/tileset.tres"
const MAX_SIDE := 1024
# where each grassy style's tip and each style's slope are on its sheet
# (the same as GRASS_TIPS / SLOPES in level_editor.gd)
const TIPS := {"dirt": [6, Vector2i(10, 0)], "snow": [6, Vector2i(23, 25)], "dead_grass": [6, Vector2i(23, 0)]}
const SLOPES := {
	"dirt": [6, Vector2i(11, 0)], "dead_grass": [6, Vector2i(24, 0)], "Terrain 0": [6, Vector2i(11, 5)],
	"hell_castle 2": [6, Vector2i(11, 7)], "arcane_brick": [6, Vector2i(11, 9)], "fall": [6, Vector2i(11, 11)],
	"halloween": [6, Vector2i(18, 5)], "underground_stone": [6, Vector2i(18, 10)], "space": [6, Vector2i(11, 17)],
	"frost_castle": [6, Vector2i(18, 15)], "black": [6, Vector2i(11, 20)], "sand": [6, Vector2i(11, 22)],
	"lava": [6, Vector2i(11, 24)], "snow": [6, Vector2i(24, 25)],
	"dirt_knight": [10, Vector2i(11, 0)], "castle_knight": [10, Vector2i(11, 5)],
}
# the small block template: a 3x3 block (corners, edges, middle), 2x2 inner
# corners beside it, and the two slope tiles under those
const SMALL_SIZE := Vector2i(80, 48)

# Art the editor is using that isn't in a level yet (what is being placed).
static var extra := {}
static var _tex_cache := {}      # id -> Texture2D
static var _ts_cache := {}       # id -> TileSet
static var _mat_cache := {}      # id -> ShaderMaterial
static var _index = null         # the library's index, once read


# ---- ids, pictures ----

static func id_for(kind: String, base: String, data: PackedByteArray) -> String:
	var hc := HashingContext.new()
	hc.start(HashingContext.HASH_SHA256)
	hc.update((kind + "|" + base + "|").to_utf8_buffer())
	hc.update(data)
	return hc.finish().hex_encode()


static func encode_image(img: Image) -> String:
	var copy: Image = img.duplicate()
	if copy.get_format() != Image.FORMAT_RGBA8:
		copy.convert(Image.FORMAT_RGBA8)
	return Marshalls.raw_to_base64(copy.save_webp_to_buffer(false))


static func decode_image(b64: String) -> Variant:
	if b64 == "":
		return null
	var raw := Marshalls.base64_to_raw(b64)
	var img := Image.new()
	if img.load_webp_from_buffer(raw) != OK and img.load_png_from_buffer(raw) != OK:
		return null
	if img.get_format() != Image.FORMAT_RGBA8:
		img.convert(Image.FORMAT_RGBA8)
	return img


# A new entry for a picture: [id, entry].
# CUSTOM BUILD (0.3.1): piece / v make it a version of a piece (see
# "pieces and versions" below); piece "" starts a new piece at version 1.
static func make_image_entry(kind: String, name: String, author: String, img: Image, base := "", piece := "", v := 1) -> Array:
	if piece == "":
		piece = new_piece_id()
	var b64 := encode_image(img)
	var id := id_for(kind, base + "|" + piece, Marshalls.base64_to_raw(b64))
	var e := {"kind": kind, "name": name, "author": author, "img": b64, "w": img.get_width(), "h": img.get_height(), "piece": piece, "v": v}
	if base != "":
		e["base"] = base
	return [id, e]


static func make_recolour_entry(name: String, author: String, base: String, recipe: Dictionary, piece := "", v := 1) -> Array:
	if piece == "":
		piece = new_piece_id()
	var id := id_for("recolour", base + "|" + piece, JSON.stringify(recipe, "", true).to_utf8_buffer())
	return [id, {"kind": "recolour", "name": name, "author": author, "base": base, "recipe": recipe, "piece": piece, "v": v}]


# ---- CUSTOM BUILD (0.3.1): pieces and versions ----
#
# A piece of art keeps one piece id ("piece", made once) through all its
# versions ("v": 1, 2, 3 ...). Each version has its own id (the hash above),
# which is what nodes point at, so a level keeps the version it was made
# with until it is updated. Art from before 0.3.1 has neither: it is
# version 1 of a piece whose piece id is its own id.
# "orig" names whoever made the art a copy was made from (Edit a copy), so
# "Art by" still credits them.

static func new_piece_id() -> String:
	return Crypto.new().generate_random_bytes(8).hex_encode()


static func piece_of(id: String, e) -> String:
	if e is Dictionary and str(e.get("piece", "")) != "":
		return str(e["piece"])
	return id


static func version_of(e) -> int:
	return maxi(1, int(e.get("v", 1))) if e is Dictionary else 1


# The library id holding a piece (its newest version there), or "".
static func lib_id_of_piece(piece: String) -> String:
	var idx := index()
	if idx.has(piece) and piece_of(piece, idx[piece]) == piece:
		return piece
	for id in idx.keys():
		if piece_of(str(id), idx[id]) == piece:
			return str(id)
	return ""


# The library id of a newer version of this art, or "" when the library
# has none newer.
static func newer_in_library(id: String, e) -> String:
	var lid := lib_id_of_piece(piece_of(id, e))
	if lid == "" or lid == id:
		return ""
	return lid if version_of(index()[lid]) > version_of(e) else ""


# Art in a level that the library has a newer version of: {old id: new id}.
static func outdated(root: Node) -> Dictionary:
	var out := {}
	var a := level_art(root)
	var used := used_ids(root)
	for id in a.keys():
		if not used.has(str(id)):
			continue
		var nid := newer_in_library(str(id), a[id])
		if nid != "":
			out[str(id)] = nid
	return out


# Who may edit a library piece in place: its maker (art of your own).
static func is_mine(id: String) -> bool:
	var e = index().get(id)
	return e is Dictionary and bool(e.get("mine", false))


static func texture_of(id: String, e) -> Variant:
	if _tex_cache.has(id):
		return _tex_cache[id]
	if not (e is Dictionary):
		return null
	var img = decode_image(str(e.get("img", "")))
	if img == null:
		return null
	var tex := ImageTexture.create_from_image(img)
	_tex_cache[id] = tex
	return tex


# A small picture for lists.
static func icon_of(id: String, e) -> Variant:
	if not (e is Dictionary):
		return null
	if str(e.get("kind")) == "recolour":
		return recolour_icon(e)
	# CUSTOM BUILD (0.3.1): an object of your own shows its first frame
	if str(e.get("kind")) == "object":
		var oimg = decode_image(str(e.get("img", "")))
		var fr = e.get("frame", [])
		if oimg != null and fr is Array and fr.size() == 4:
			var r := Rect2i(int(fr[0]), int(fr[1]), int(fr[2]), int(fr[3]))
			if Rect2i(Vector2i.ZERO, oimg.get_size()).encloses(r):
				return ImageTexture.create_from_image(oimg.get_region(r))
	# CUSTOM BUILD (0.3): a block style of your own shows a 3 x 3 block of it,
	# as a recolour does, not its whole sheet
	if str(e.get("kind")) == "blocks":
		var own = decode_image(str(e.get("img", "")))
		var small = small_template(str(e.get("base", "")), own)
		if small is Image:
			var block: Image = small.get_region(Rect2i(0, 0, 48, 48))
			if not block.is_invisible():
				return ImageTexture.create_from_image(block)
	return texture_of(id, e)


# CUSTOM BUILD (0.3): the tiles of a style's sheet region that the game uses
# (its blocks, its slope pair, the tiles under the slope and its grass tip),
# as pixel boxes in the region. Everything else in the region belongs to
# other things on the sheet: drawing there changes nothing.
static func used_tiles(name: String) -> Array:
	var ts: TileSet = load(GROUND_TS)
	var ids := terrain_ids(ts, name)
	var reg := style_region(ts, name)
	if reg.is_empty():
		return []
	var src: TileSetAtlasSource = ts.get_source(int(reg[0]))
	var origin: Vector2i = reg[1].position
	var out := []
	for ti in src.get_tiles_count():
		var at: Vector2i = src.get_tile_id(ti)
		var td: TileData = src.get_tile_data(at, 0)
		if td != null and td.terrain_set == ids.x and td.terrain == ids.y:
			var r: Rect2i = src.get_tile_texture_region(at)
			out.append(Rect2i(r.position - origin, r.size))
	var extra := []
	if SLOPES.has(name) and int(SLOPES[name][0]) == int(reg[0]):
		var sl: Vector2i = SLOPES[name][1]
		extra += [sl, sl + Vector2i(1, 0), sl + Vector2i(0, 1), sl + Vector2i(1, 1)]
	if TIPS.has(name) and int(TIPS[name][0]) == int(reg[0]):
		extra.append(TIPS[name][1])
	for at in extra:
		if src.has_tile(at):
			var r2: Rect2i = src.get_tile_texture_region(at)
			out.append(Rect2i(r2.position - origin, r2.size))
	return out


# The full template as exported: the style's own tiles, and a grey hatch over
# everything in its part of the sheet that isn't used (drawing there changes
# nothing, so the picture shows it).
static func marked_template(name: String) -> Variant:
	var tmpl = full_template(name)
	if not (tmpl is Image):
		return null
	var img: Image = tmpl
	var used := used_tiles(name)
	var mask := Image.create(img.get_width(), img.get_height(), false, Image.FORMAT_L8)
	for r in used:
		mask.fill_rect(r, Color.WHITE)
	for y in img.get_height():
		for x in img.get_width():
			if mask.get_pixel(x, y).r < 0.5:
				var on: bool = ((x + y) / 3) % 2 == 0
				img.set_pixel(x, y, Color(0.42, 0.42, 0.46, 1.0) if on else Color(0.3, 0.3, 0.33, 1.0))
	return img


# ---- the level's art ----

# The level's art entries (root meta le_art).
static func level_art(root: Node) -> Dictionary:
	if root == null:
		return {}
	var a = root.get_meta("le_art", {})
	return a if a is Dictionary else {}


static func add_to_level(root: Node, id: String, e: Dictionary) -> void:
	var a := level_art(root).duplicate()
	if a.has(id):
		return
	var clean := e.duplicate(true)
	clean.erase("from")
	clean.erase("mine")
	clean.erase("added")
	clean.erase("updated")
	a[id] = clean
	root.set_meta("le_art", a)


# The entry for a node: from the level it is in, or what the editor is placing.
static func entry_for(n: Node) -> Variant:
	if n == null or not n.has_meta("le_art_id"):
		return null
	var id := str(n.get_meta("le_art_id"))
	var root := n
	while root.owner != null:
		root = root.owner
	var a := level_art(root)
	if a.has(id):
		return a[id]
	return extra.get(id)


# Every art id the level's nodes use.
static func used_ids(root: Node) -> Dictionary:
	var out := {}
	for n in root.find_children("*", "", true, false):
		if n.has_meta("le_art_id"):
			out[str(n.get_meta("le_art_id"))] = true
	return out


# Keep only the art the level uses, and who made the art that isn't the
# level maker's own (root meta le_art_by, for "Art by ...").
static func prune(root: Node, maker: String) -> void:
	var used := used_ids(root)
	var a := level_art(root)
	var keep := {}
	var by := []
	for id in a.keys():
		if used.has(str(id)):
			keep[id] = a[id]
			# (CUSTOM BUILD 0.3.1: and whoever a copy was made from)
			for who in [str(a[id].get("author", "")), str(a[id].get("orig", ""))]:
				if who != "" and who.to_lower() != maker.to_lower() and not by.has(who):
					by.append(who)
	if keep.is_empty():
		if root.has_meta("le_art"):
			root.remove_meta("le_art")
	else:
		root.set_meta("le_art", keep)
	by.sort()
	if by.is_empty():
		if root.has_meta("le_art_by"):
			root.remove_meta("le_art_by")
	else:
		root.set_meta("le_art_by", by)


# The running level (game or quick Play): every node with art gets it.
static func restore(root: Node) -> void:
	var a := level_art(root)
	if a.is_empty():
		return
	for n in root.find_children("*", "", true, false):
		if n.has_meta("le_art_id"):
			var id := str(n.get_meta("le_art_id"))
			apply(n, id, a.get(id))


# Put a piece of art on a node (a running one, or the editor's preview).
static func apply(n: Node, id: String, e) -> void:
	if not (e is Dictionary):
		return
	var kind := str(e.get("kind", ""))
	match kind:
		"image":
			if n is Sprite2D:
				n.texture = texture_of(id, e)
				n.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		"spikes":
			var tex = texture_of(id, e)
			if "le_skin" in n:
				n.set("le_skin", tex)
			var sp = n.get_node_or_null("Sprite2D")
			if sp is Sprite2D and tex != null:
				sp.texture = tex
		"blocks":
			if n is TileMap or n is TileMapLayer:
				var ts = tileset_of(id, e)
				if ts != null:
					n.tile_set = ts
		"object":
			apply_object(n, id, e)    # CUSTOM BUILD (0.3.1)
		"recolour":
			if n is CanvasItem:
				n.material = material_of(id, e)
				if not (n is TileMap or n is TileMapLayer):
					for c in n.find_children("*", "CanvasItem", true, false):
						c.use_parent_material = true


# ---- recolours ----

static func recipe_of(e: Dictionary) -> Dictionary:
	var r = e.get("recipe", {})
	return r if r is Dictionary else {}


static func material_of(id: String, e: Dictionary) -> ShaderMaterial:
	if _mat_cache.has(id):
		return _mat_cache[id]
	var m := ShaderMaterial.new()
	m.shader = load(SHADER)
	var r := recipe_of(e)
	m.set_shader_parameter("hue_shift", float(r.get("hue", 0.0)) / 360.0)
	m.set_shader_parameter("saturation", float(r.get("sat", 1.0)))
	m.set_shader_parameter("brightness", float(r.get("bright", 1.0)))
	m.set_shader_parameter("tint", Color.html(str(r.get("tint", "ffffff"))))
	m.set_shader_parameter("tint_amount", float(r.get("tint_amt", 0.0)))
	_mat_cache[id] = m
	return m


# The shader's sums, for pictures made from a recolour (icons, spike skins,
# decorations).
static func recolour_color(c: Color, r: Dictionary) -> Color:
	if c.a <= 0.0:
		return c
	var h := fposmod(c.h + float(r.get("hue", 0.0)) / 360.0, 1.0)
	var s := clampf(c.s * float(r.get("sat", 1.0)), 0.0, 1.0)
	var v := clampf(c.v * float(r.get("bright", 1.0)), 0.0, 1.0)
	var out := Color.from_hsv(h, s, v, c.a)
	var t := Color.html(str(r.get("tint", "ffffff")))
	var amt := float(r.get("tint_amt", 0.0))
	return Color(lerpf(out.r, out.r * t.r, amt), lerpf(out.g, out.g * t.g, amt), lerpf(out.b, out.b * t.b, amt), c.a)


static func recolour_image(img: Image, r: Dictionary) -> Image:
	var out: Image = img.duplicate()
	if out.get_format() != Image.FORMAT_RGBA8:
		out.convert(Image.FORMAT_RGBA8)
	for y in out.get_height():
		for x in out.get_width():
			out.set_pixel(x, y, recolour_color(out.get_pixel(x, y), r))
	return out


static func recolour_icon(e: Dictionary) -> Variant:
	var base := str(e.get("base", ""))
	var src = null
	if base.begins_with("terrain:"):
		src = style_icon_image(base.substr(8))
	elif base.begins_with("object:"):
		src = object_image(base.substr(7))
	if src == null:
		return null
	return ImageTexture.create_from_image(recolour_image(src, recipe_of(e)))


# A picture of an object (its first sprite), for icons and recolours.
static func object_image(path: String) -> Variant:
	var ps = load(path) if ResourceLoader.exists(path) else null
	if not (ps is PackedScene):
		return null
	var st = ps.get_state()
	for i in st.get_node_count():
		# CUSTOM BUILD (0.3.1): an animated object (the teleporter, jump orbs,
		# lava ...) shows its first animation's first frame
		if str(st.get_node_type(i)) == "AnimatedSprite2D":
			for k in st.get_node_property_count(i):
				if str(st.get_node_property_name(i, k)) == "sprite_frames":
					var fimg = _first_frame(st.get_node_property_value(i, k))
					if fimg != null:
						return fimg
			continue
		if str(st.get_node_type(i)) != "Sprite2D":
			continue
		var tex = null
		var region := Rect2()
		var hf := 1
		var vf := 1
		for k in st.get_node_property_count(i):
			var pn := str(st.get_node_property_name(i, k))
			var pv = st.get_node_property_value(i, k)
			if pn == "texture":
				tex = pv
			elif pn == "region_rect":
				region = pv
			elif pn == "hframes":
				hf = int(pv)
			elif pn == "vframes":
				vf = int(pv)
		if tex is Texture2D:
			var img: Image = tex.get_image()
			if img == null:
				continue
			if img.is_compressed():
				img.decompress()
			if region.size.x > 0.0:
				img = img.get_region(Rect2i(region))
			elif hf > 1 or vf > 1:
				img = img.get_region(Rect2i(0, 0, img.get_width() / hf, img.get_height() / vf))
			img.convert(Image.FORMAT_RGBA8)
			return img
	return null


static func _first_frame(sf) -> Variant:
	if not (sf is SpriteFrames):
		return null
	var names: PackedStringArray = sf.get_animation_names()
	if names.is_empty():
		return null
	var anim := "default" if sf.has_animation("default") else names[0]
	if sf.get_frame_count(anim) == 0:
		return null
	var t = sf.get_frame_texture(anim, 0)
	if not (t is Texture2D):
		return null
	var img: Image = t.get_image()
	if img == null:
		return null
	img = img.duplicate()
	if img.is_compressed():
		img.decompress()
	img.convert(Image.FORMAT_RGBA8)
	return img


# ---- block styles of your own ----

# [source id, (terrain set, terrain)] of a terrain by name in the game's tile set.
static func terrain_ids(ts: TileSet, name: String) -> Vector2i:
	for s in ts.get_terrain_sets_count():
		for t in ts.get_terrains_count(s):
			if str(ts.get_terrain_name(s, t)) == name:
				return Vector2i(s, t)
	return Vector2i(-1, -1)


# The part of the tile sheet a style's tiles are on: [source id, pixel rect],
# or [] when the style isn't on one sheet. Its blocks, its slope pair, the
# tiles under the slope and its grass tip.
static var _region_cache := {}


static func style_region(ts: TileSet, name: String) -> Array:
	var ck := "%s:%s" % [ts.resource_path if ts.resource_path != "" else str(ts.get_instance_id()), name]
	if _region_cache.has(ck):
		return _region_cache[ck]
	var out := _style_region(ts, name)
	_region_cache[ck] = out
	return out


static func _style_region(ts: TileSet, name: String) -> Array:
	var ids := terrain_ids(ts, name)
	if ids.x < 0:
		return []
	var src_id := -1
	var r := Rect2i()
	var has := false
	for si in ts.get_source_count():
		var sid := ts.get_source_id(si)
		var src = ts.get_source(sid)
		if not (src is TileSetAtlasSource):
			continue
		for ti in src.get_tiles_count():
			var at: Vector2i = src.get_tile_id(ti)
			var td: TileData = src.get_tile_data(at, 0)
			if td == null or td.terrain_set != ids.x or td.terrain != ids.y:
				continue
			if src_id >= 0 and sid != src_id:
				continue
			src_id = sid
			var tr: Rect2i = src.get_tile_texture_region(at)
			r = tr if not has else r.merge(tr)
			has = true
	if not has:
		return []
	var src2: TileSetAtlasSource = ts.get_source(src_id)
	var extra_tiles := []
	if SLOPES.has(name) and int(SLOPES[name][0]) == src_id:
		var sl: Vector2i = SLOPES[name][1]
		extra_tiles += [sl, sl + Vector2i(1, 0), sl + Vector2i(0, 1), sl + Vector2i(1, 1)]
	if TIPS.has(name) and int(TIPS[name][0]) == src_id:
		extra_tiles.append(TIPS[name][1])
	for at in extra_tiles:
		if src2.has_tile(at):
			r = r.merge(src2.get_tile_texture_region(at))
	return [src_id, r]


static func sheet_image(ts: TileSet, src_id: int) -> Variant:
	if not ts.has_source(src_id):
		return null
	var src = ts.get_source(src_id)
	if not (src is TileSetAtlasSource) or src.texture == null:
		return null
	var img: Image = src.texture.get_image()
	if img == null:
		return null
	img = img.duplicate()
	if img.is_compressed():
		img.decompress()
	img.convert(Image.FORMAT_RGBA8)
	return img


# The game's own tiles of a style: the full template.
static func full_template(name: String) -> Variant:
	var ts: TileSet = load(GROUND_TS)
	var reg := style_region(ts, name)
	if reg.is_empty():
		return null
	var sheet = sheet_image(ts, int(reg[0]))
	if sheet == null:
		return null
	return sheet.get_region(reg[1])


# A small picture of a style. CUSTOM BUILD (0.3): a 3 x 3 block (its corners,
# edges and middle, as in the small template), so a recolour shows the
# grass on top of dirt as well as the dirt; a single middle block when the
# style hasn't got those tiles.
static func style_icon_image(name: String) -> Variant:
	var small = small_template(name)
	if small is Image:
		var block: Image = small.get_region(Rect2i(0, 0, 48, 48))
		if not block.is_invisible():
			return block
	var ts: TileSet = load(GROUND_TS)
	var ids := terrain_ids(ts, name)
	var reg := style_region(ts, name)
	if reg.is_empty():
		return null
	var sheet = sheet_image(ts, int(reg[0]))
	var src: TileSetAtlasSource = ts.get_source(int(reg[0]))
	for ti in src.get_tiles_count():
		var at: Vector2i = src.get_tile_id(ti)
		var td: TileData = src.get_tile_data(at, 0)
		if td != null and td.terrain_set == ids.x and td.terrain == ids.y and _bits(td, ids.y, ts.get_terrain_set_mode(ids.x)) == [true, true, true, true, true, true, true, true]:
			return sheet.get_region(src.get_tile_texture_region(at))
	return sheet.get_region(Rect2i(reg[1].position, Vector2i(16, 16)))


# [right, bottom, left, top, bottom-right, bottom-left, top-left, top-right]:
# which neighbours a tile joins. A style that only matches sides counts a
# corner as joined when both its sides are.
static func _bits(td: TileData, terrain: int, mode: int) -> Array:
	var sides := [TileSet.CELL_NEIGHBOR_RIGHT_SIDE, TileSet.CELL_NEIGHBOR_BOTTOM_SIDE, TileSet.CELL_NEIGHBOR_LEFT_SIDE, TileSet.CELL_NEIGHBOR_TOP_SIDE]
	var corners := [TileSet.CELL_NEIGHBOR_BOTTOM_RIGHT_CORNER, TileSet.CELL_NEIGHBOR_BOTTOM_LEFT_CORNER, TileSet.CELL_NEIGHBOR_TOP_LEFT_CORNER, TileSet.CELL_NEIGHBOR_TOP_RIGHT_CORNER]
	var out := []
	for s in sides:
		out.append(td.get_terrain_peering_bit(s) == terrain)
	var pairs := [[0, 1], [2, 1], [2, 3], [0, 3]]
	for i in 4:
		if mode == TileSet.TERRAIN_MODE_MATCH_SIDES:
			out.append(out[pairs[i][0]] and out[pairs[i][1]])
		else:
			out.append(td.get_terrain_peering_bit(corners[i]) == terrain)
	return out


# The small template made from the game's own tiles of a style, or (own_region:
# a block style of your own's part of the sheet) from yours.
static func small_template(name: String, own_region = null) -> Variant:
	var ts: TileSet = load(GROUND_TS)
	var ids := terrain_ids(ts, name)
	var reg := style_region(ts, name)
	if reg.is_empty():
		return null
	var sheet = sheet_image(ts, int(reg[0]))
	if sheet == null:
		return null
	if own_region is Image and own_region.get_size() == reg[1].size:
		sheet.blit_rect(own_region, Rect2i(Vector2i.ZERO, reg[1].size), reg[1].position)
	var src: TileSetAtlasSource = ts.get_source(int(reg[0]))
	var mode := ts.get_terrain_set_mode(ids.x)
	var out := Image.create(SMALL_SIZE.x, SMALL_SIZE.y, false, Image.FORMAT_RGBA8)
	# which tile of the style fits each spot: [x, y, wanted bits]
	var T := true
	var F := false
	var spots := [
		[0, 0, [T, T, F, F, T, F, F, F]], [16, 0, [T, T, T, F, T, T, F, F]], [32, 0, [F, T, T, F, F, T, F, F]],
		[0, 16, [T, T, F, T, T, F, F, T]], [16, 16, [T, T, T, T, T, T, T, T]], [32, 16, [F, T, T, T, F, T, T, F]],
		[0, 32, [T, F, F, T, F, F, F, T]], [16, 32, [T, F, T, T, F, F, T, T]], [32, 32, [F, F, T, T, F, F, T, F]],
		# inner corners: all joined but one corner
		[48, 0, [T, T, T, T, T, T, F, T]], [64, 0, [T, T, T, T, T, T, T, F]],
		[48, 16, [T, T, T, T, T, F, T, T]], [64, 16, [T, T, T, T, F, T, T, T]],
	]
	for sp in spots:
		var at = _find_tile(src, ids, mode, sp[2])
		if at != null:
			out.blit_rect(sheet, src.get_tile_texture_region(at), Vector2i(sp[0], sp[1]))
	if SLOPES.has(name) and int(SLOPES[name][0]) == int(reg[0]):
		var sl: Vector2i = SLOPES[name][1]
		for k in 2:
			var sat := sl + Vector2i(k, 0)
			if src.has_tile(sat):
				out.blit_rect(sheet, src.get_tile_texture_region(sat), Vector2i(48 + 16 * k, 32))
	return out


static func _find_tile(src: TileSetAtlasSource, ids: Vector2i, mode: int, want: Array) -> Variant:
	for ti in src.get_tiles_count():
		var at: Vector2i = src.get_tile_id(ti)
		var td: TileData = src.get_tile_data(at, 0)
		if td != null and td.terrain_set == ids.x and td.terrain == ids.y and _bits(td, ids.y, mode) == want:
			return at
	return null


# A full region built from a small template: every tile of the style made of
# four quarters, each from the piece its two sides and corner call for; the
# slopes from the strip; anything else (the grass tip) stays the game's.
static func build_from_small(name: String, small: Image) -> Variant:
	var ts: TileSet = load(GROUND_TS)
	var ids := terrain_ids(ts, name)
	var reg := style_region(ts, name)
	if reg.is_empty():
		return null
	var sheet = sheet_image(ts, int(reg[0]))
	var src: TileSetAtlasSource = ts.get_source(int(reg[0]))
	var mode := ts.get_terrain_set_mode(ids.x)
	var rr: Rect2i = reg[1]
	var out: Image = sheet.get_region(rr)
	if small.get_format() != Image.FORMAT_RGBA8:
		small.convert(Image.FORMAT_RGBA8)
	for ti in src.get_tiles_count():
		var at: Vector2i = src.get_tile_id(ti)
		var td: TileData = src.get_tile_data(at, 0)
		if td == null or td.terrain_set != ids.x or td.terrain != ids.y:
			continue
		var b := _bits(td, ids.y, mode)
		var dst: Vector2i = src.get_tile_texture_region(at).position - rr.position
		# quarters: [qx, qy, side h index, side v index, corner index]
		for q in [[0, 0, 2, 3, 6], [1, 0, 0, 3, 7], [0, 1, 2, 1, 5], [1, 1, 0, 1, 4]]:
			var qx: int = q[0]
			var qy: int = q[1]
			var h: bool = b[q[2]]
			var v: bool = b[q[3]]
			var c: bool = b[q[4]]
			var from := Vector2i.ZERO
			if h and v and not c:
				from = Vector2i(48 + qx * 24, qy * 24)
			else:
				var col := 1 if h else (0 if qx == 0 else 2)
				var row := 1 if v else (0 if qy == 0 else 2)
				from = Vector2i(col * 16 + qx * 8, row * 16 + qy * 8)
			out.blit_rect(small, Rect2i(from, Vector2i(8, 8)), dst + Vector2i(qx * 8, qy * 8))
	if SLOPES.has(name) and int(SLOPES[name][0]) == int(reg[0]):
		var sl: Vector2i = SLOPES[name][1]
		for k in 2:
			var sat := sl + Vector2i(k, 0)
			if src.has_tile(sat):
				out.blit_rect(small, Rect2i(48 + 16 * k, 32, 16, 16), src.get_tile_texture_region(sat).position - rr.position)
			# the tile under each slope tile: a middle block
			var under := sl + Vector2i(k, 1)
			if src.has_tile(under):
				out.blit_rect(small, Rect2i(16, 16, 16, 16), src.get_tile_texture_region(under).position - rr.position)
	return out


# The game's tile set with a style's part of the sheet swapped for the art's.
# A copy of its own (loaded fresh), so the game's tiles never change.
static func tileset_of(id: String, e: Dictionary) -> Variant:
	if _ts_cache.has(id):
		return _ts_cache[id]
	var name := str(e.get("base", ""))
	var img = decode_image(str(e.get("img", "")))
	if img == null:
		return null
	var ts = ResourceLoader.load(GROUND_TS, "", ResourceLoader.CACHE_MODE_IGNORE)
	if not (ts is TileSet):
		return null
	var reg := style_region(ts, name)
	if reg.is_empty():
		return null
	var rr: Rect2i = reg[1]
	if img.get_width() != rr.size.x or img.get_height() != rr.size.y:
		return null
	var sheet = sheet_image(ts, int(reg[0]))
	if sheet == null:
		return null
	sheet.blit_rect(img, Rect2i(Vector2i.ZERO, rr.size), rr.position)
	var src: TileSetAtlasSource = ts.get_source(int(reg[0]))
	src.texture = ImageTexture.create_from_image(sheet)
	_ts_cache[id] = ts
	return ts


# ---- the library ----

static func _abs(p: String) -> String:
	return ProjectSettings.globalize_path(p)


static func index() -> Dictionary:
	if _index != null:
		return _index
	_index = {}
	var f := FileAccess.open(INDEX, FileAccess.READ)
	if f != null:
		var d = JSON.parse_string(f.get_as_text())
		if d is Dictionary:
			_index = d
	return _index


static func _save_index() -> void:
	DirAccess.make_dir_recursive_absolute(_abs(LIB_DIR))
	var f := FileAccess.open(INDEX, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(index(), "\t"))


# The full entry (with its picture) for a library id, or null.
static func lib_entry(id: String) -> Variant:
	var meta = index().get(id)
	if not (meta is Dictionary):
		return null
	var e: Dictionary = meta.duplicate(true)
	if str(e.get("kind")) != "recolour":
		var f := FileAccess.open(LIB_DIR + id + ".webp", FileAccess.READ)
		if f == null:
			return null
		e["img"] = Marshalls.raw_to_base64(f.get_buffer(f.get_length()))
	return e


# Put art in the library. from: {} for your own, or {level, level_id, maker}.
static func lib_add(id: String, e: Dictionary, from: Dictionary) -> void:
	var idx := index()
	if idx.has(id):
		# yours stays yours; a level's copy doesn't move it
		if from.is_empty() and not bool(idx[id].get("mine", false)):
			idx[id]["mine"] = true
			idx[id].erase("from")
			_save_index()
		return
	# CUSTOM BUILD (0.3.1): one entry per piece, its newest version: a newer
	# one takes the old one's place (keeping whose it is, where it came from
	# and, for someone else's, its name here); an older one is left out
	var keep := {}
	var old := lib_id_of_piece(piece_of(id, e))
	if old != "":
		if version_of(e) <= version_of(idx[old]):
			return
		keep = idx[old].duplicate(true)
		lib_delete(old)
		idx = index()
	DirAccess.make_dir_recursive_absolute(_abs(LIB_DIR))
	var meta := e.duplicate(true)
	if meta.has("img"):
		var f := FileAccess.open(LIB_DIR + id + ".webp", FileAccess.WRITE)
		if f == null:
			return
		f.store_buffer(Marshalls.base64_to_raw(str(meta["img"])))
		meta.erase("img")
	meta["mine"] = from.is_empty()
	if not from.is_empty():
		meta["from"] = from
	meta["added"] = int(Time.get_unix_time_from_system())
	if not keep.is_empty():
		meta["added"] = int(keep.get("added", meta["added"]))
		meta["updated"] = int(Time.get_unix_time_from_system())
		if bool(keep.get("mine", false)):
			meta["mine"] = true
			meta.erase("from")
		elif keep.has("from"):
			meta["from"] = keep["from"]
		# someone else's newer version keeps the name you gave it here
		if not from.is_empty():
			meta["name"] = str(keep.get("name", meta.get("name", "")))
	idx[id] = meta
	_save_index()


static func lib_rename(id: String, new_name: String) -> void:
	var idx := index()
	if idx.has(id) and new_name.strip_edges() != "":
		idx[id]["name"] = new_name.strip_edges()
		_save_index()


static func lib_delete(id: String) -> void:
	var idx := index()
	if not idx.has(id):
		return
	idx.erase(id)
	_save_index()
	var p := _abs(LIB_DIR + id + ".webp")
	if FileAccess.file_exists(p):
		DirAccess.remove_absolute(p)
	_tex_cache.erase(id)


# Bytes the library takes on disk.
static func lib_bytes() -> int:
	var total := 0
	var d := DirAccess.open(LIB_DIR)
	if d == null:
		return 0
	for fn in d.get_files():
		var f := FileAccess.open(LIB_DIR + fn, FileAccess.READ)
		if f != null:
			total += int(f.get_length())
	return total


# A level being played (not quick Play): its art goes into your library.
static func collect(root: Node) -> void:
	var a := level_art(root)
	if a.is_empty():
		return
	var from := {"level": str(root.get("level_name")), "level_id": str(root.get("level_id"))}
	for id in a.keys():
		if not index().has(str(id)) and a[id] is Dictionary:
			lib_add(str(id), a[id], from)


# ---- CUSTOM BUILD (0.3.1): art in level files, read and updated as text ----
#
# The Art Studio lists which of your levels use a piece and can update them
# to its newest version. That reads and patches the .tscn text (the root's
# metadata/le_art block and the nodes' metadata/le_art_id lines): no level
# is loaded or run for it.

const _ART_KEY := "metadata/le_art = "
const _ID_KEY := "metadata/le_art_id = "
static var _uses_cache := {}     # path -> [modified time, uses]


# [first line, line after the last] of the root's art block, or [].
# The block's own lines start with " (a key) or } (a closing brace);
# property lines never do.
static func _art_block(lines: PackedStringArray) -> Array:
	var nodes := 0
	for i in lines.size():
		var line := lines[i]
		if line.begins_with("[node "):
			nodes += 1
			if nodes > 1:
				return []
		elif nodes == 1 and line.begins_with(_ART_KEY):
			var j := i + 1
			if not line.strip_edges().ends_with("}"):
				while j < lines.size() and (lines[j].begins_with("\"") or lines[j].begins_with("}")):
					j += 1
			return [i, j]
	return []


# Public version: read as JSON, not with str_to_var (which can make objects, so
# a mod may not use it). Godot writes this block (a Dictionary of strings,
# numbers, bools, arrays and dictionaries, the same as the library's JSON
# index) in a form JSON reads; anything else in it makes it unreadable (null),
# and the level is left alone.
static func _block_dict(lines: PackedStringArray, b: Array) -> Variant:
	var src := "\n".join(lines.slice(int(b[0]), int(b[1])))
	var v = JSON.parse_string(src.substr(_ART_KEY.length()))
	return _whole_numbers(v) if v is Dictionary else null


# JSON reads every number as a float; the block's counts (w, h, v) were ints.
# Whole numbers go back to ints, so a rewritten block reads as Godot wrote it.
static func _whole_numbers(v: Variant) -> Variant:
	if v is Dictionary:
		for k in v.keys():
			v[k] = _whole_numbers(v[k])
	elif v is Array:
		for i in v.size():
			v[i] = _whole_numbers(v[i])
	elif v is float and is_finite(v) and v == floorf(v) and absf(v) < 9007199254740992.0:
		return int(v)
	return v


# The art a level file holds: {id: entry}.
static func level_file_art(path: String) -> Dictionary:
	var text := FileAccess.get_file_as_string(path)
	if text == "":
		return {}
	var lines := text.split("\n")
	var b := _art_block(lines)
	if b.is_empty():
		return {}
	var a = _block_dict(lines, b)
	return a if a is Dictionary else {}


# What pieces a level file uses: {piece: [id, version]}. Remembered until the
# file changes.
static func level_file_uses(path: String) -> Dictionary:
	var mt := FileAccess.get_modified_time(path)
	var c = _uses_cache.get(path)
	if c is Array and int(c[0]) == mt:
		return c[1]
	var out := {}
	var a := level_file_art(path)
	for id in a.keys():
		out[piece_of(str(id), a[id])] = [str(id), version_of(a[id])]
	_uses_cache[path] = [mt, out]
	return out


# Swap art in a level file for other versions from the library
# ({old id: new id}). True when the file was changed.
static func update_level_file(path: String, swap: Dictionary) -> bool:
	var text := FileAccess.get_file_as_string(path)
	if text == "":
		return false
	var lines := text.split("\n")
	var b := _art_block(lines)
	if b.is_empty():
		return false
	var a = _block_dict(lines, b)
	if not (a is Dictionary):
		return false
	var done := {}
	for old in swap.keys():
		var nid := str(swap[old])
		if not a.has(str(old)):
			continue
		var e = lib_entry(nid)
		if not (e is Dictionary):
			continue
		for k in ["from", "mine", "added", "updated"]:
			e.erase(k)
		a.erase(str(old))
		a[nid] = e
		done[str(old)] = nid
	if done.is_empty():
		return false
	var out := PackedStringArray()
	for i in range(0, int(b[0])):
		out.append(lines[i])
	out.append(_ART_KEY + var_to_str(a))
	for i in range(int(b[1]), lines.size()):
		var line := lines[i]
		if line.begins_with(_ID_KEY):
			var cur := line.substr(_ID_KEY.length()).strip_edges().trim_prefix("\"").trim_suffix("\"")
			if done.has(cur):
				line = _ID_KEY + "\"%s\"" % str(done[cur])
		out.append(line)
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string("\n".join(out))
	f.close()
	_uses_cache.erase(path)
	return true


# ---- CUSTOM BUILD (0.3.1): objects of your own ----
#
# Kind "object": an object (base "object:<scene>") drawn your way. Only its
# pictures change: hitboxes, sounds and what it does stay the game's. Its
# entry holds every picture the object can show stacked on one sheet ("img",
# made by object_sheet: the scene's Sprite2D textures and the sheets its
# AnimatedSprite2D frames come from, then other looks its script can switch
# to, e.g. a spring's colours as it wears out or a platform's styles) and
# "layout": [[game picture path, x, y, w, h], ...] where each one is on it.
# Placed, every picture of the object whose path is in the layout shows your
# part of the sheet instead (apply_object); a running object gets a small
# watcher (le_skin_watch.gd) so a picture its script swaps in later is
# swapped too. Objects inside the object (a spike platform's spikes) keep
# their own looks.

const OBJ_GAP := 8               # px between the pictures on an object's sheet
static var _obj_sheets := {}     # scene path -> object_sheet result
static var _obj_maps := {}       # art id -> {game picture path: ImageTexture}
static var _obj_frames := {}     # "art id:SpriteFrames id" -> swapped SpriteFrames


static func _tex_image(t: Texture2D) -> Variant:
	if t == null:
		return null
	var img: Image = t.get_image()
	if img == null:
		return null
	img = img.duplicate()
	if img.is_compressed():
		img.decompress()
	img.convert(Image.FORMAT_RGBA8)
	return img


# The object's own nodes (not those of objects inside it), with where each
# is in the object: [[node, Transform2D], ...].
static func _own_nodes(root: Node) -> Array:
	var out := []
	var todo := [[root, Transform2D.IDENTITY]]
	while not todo.is_empty():
		var it: Array = todo.pop_front()
		var n = it[0]
		var xf: Transform2D = it[1]
		out.append(it)
		for c in n.get_children():
			if c.scene_file_path != "" and c != root:
				continue
			var cx: Transform2D = xf * c.transform if c is Node2D else xf
			todo.append([c, cx])
	return out


# CUSTOM BUILD (0.3.1): the spikes' hitboxes over a spike skin picture of
# this size, for the painter's Hitboxes (H) button: [[points, closed, solid]]
# like object_sheet's. The picture is the spikes' Sprite2D (centred).
static func spike_hitboxes(size: Vector2i) -> Array:
	var ps = load("res://items/spikes.tscn")
	if not (ps is PackedScene):
		return []
	var inst = ps.instantiate()
	if not (inst is Node):
		return []
	var spr_xf := Transform2D.IDENTITY
	var shapes := []
	for it in _own_nodes(inst):
		var n = it[0]
		var xf: Transform2D = it[1]
		if n is Sprite2D and n.get_parent() == inst:
			spr_xf = xf
		elif n is CollisionShape2D and n.shape != null:
			var sp := _shape_poly(n.shape, xf)
			if not sp.is_empty():
				shapes.append([sp[0], sp[1], not (n.get_parent() is Area2D)])
		elif n is CollisionPolygon2D and n.polygon.size() > 1:
			shapes.append([xf * n.polygon, true, not (n.get_parent() is Area2D)])
	inst.free()
	# (the game's spikes hurt with two shapes on their hit_box area: a 14 x 2
	# box, hidden in Godot's editor but not turned off, and a trapezoid; both
	# are shown. They only kill when the knight's own hurt box, a small 4 px
	# wide shape in his middle, touches them, so his body can hang over them.)
	var inv := spr_xf.affine_inverse()
	var origin := Vector2(size) * 0.5
	var out := []
	for sh in shapes:
		var pts := PackedVector2Array()
		for pt in sh[0]:
			pts.append(origin + inv * pt)
		out.append([pts, sh[1], sh[2]])
	return out


# A shape as a polygon in the object's space: [points, closed].
static func _shape_poly(shape, xf: Transform2D) -> Array:
	var pts := PackedVector2Array()
	if shape is RectangleShape2D:
		var h: Vector2 = shape.size * 0.5
		pts = PackedVector2Array([Vector2(-h.x, -h.y), Vector2(h.x, -h.y), Vector2(h.x, h.y), Vector2(-h.x, h.y)])
	elif shape is CircleShape2D:
		for i in 24:
			pts.append(Vector2.from_angle(TAU * i / 24.0) * shape.radius)
	elif shape is CapsuleShape2D:
		var r: float = shape.radius
		var half := maxf(0.0, shape.height * 0.5 - r)
		for i in 13:
			pts.append(Vector2(0, -half) + Vector2.from_angle(PI + PI * i / 12.0) * r)
		for i in 13:
			pts.append(Vector2(0, half) + Vector2.from_angle(PI * i / 12.0) * r)
	elif shape is SegmentShape2D:
		return [xf * PackedVector2Array([shape.a, shape.b]), false]
	elif shape is ConvexPolygonShape2D:
		pts = shape.points
	elif shape is ConcavePolygonShape2D:
		return [xf * shape.segments, false]
	else:
		return []
	return [xf * pts, true]


# Everything the painter needs to draw an object, or null when it has no
# pictures: {img, layout, used, reference, hitboxes, labels}.
static func object_sheet(path: String) -> Variant:
	if _obj_sheets.has(path):
		return _obj_sheets[path]
	var ps = load(path) if ResourceLoader.exists(path) else null
	if not (ps is PackedScene):
		return null
	var inst = ps.instantiate()
	if not (inst is Node):
		return null
	var nodes := _own_nodes(inst)
	var sheets := []        # [game picture path, Texture2D, theme ("" = the plain look)]
	var frames := {}        # path -> {Rect2i: true} (the parts that are drawn)
	var users := {}         # path -> [[node xf, frame size, centered, offset], ...] (for hitboxes)
	var shapes := []        # [points, closed, solid] in the object's space
	for it in nodes:
		var n = it[0]
		var xf: Transform2D = it[1]
		if n is Sprite2D and n.texture != null and n.texture.resource_path != "":
			var p := str(n.texture.resource_path)
			_add_sheet(sheets, frames, p, n.texture, _theme_of(n, inst))
			var ts := Vector2i(n.texture.get_size())
			var fr := []
			if n.region_enabled:
				fr.append(Rect2i(n.region_rect))
			else:
				var fw: int = ts.x / maxi(1, n.hframes)
				var fh: int = ts.y / maxi(1, n.vframes)
				for fy in maxi(1, n.vframes):
					for fx in maxi(1, n.hframes):
						fr.append(Rect2i(fx * fw, fy * fh, fw, fh))
			for r in fr:
				frames[p][r] = true
			if not users.has(p):
				users[p] = []
			users[p].append([xf, fr, n.centered, n.offset])
		elif n is AnimatedSprite2D and n.sprite_frames != null:
			var sf: SpriteFrames = n.sprite_frames
			for an in sf.get_animation_names():
				# (an animation named after one of the object's switches is
				# that theme's: the checkpoint's "halloween" sparkle)
				var theme := _theme_of(n, inst)
				if theme == "" and _switches(inst).has(str(an)):
					theme = str(an)
				for i in sf.get_frame_count(an):
					var t = sf.get_frame_texture(an, i)
					var src = t.atlas if t is AtlasTexture else t
					if not (src is Texture2D) or src.resource_path == "":
						continue
					var p2 := str(src.resource_path)
					_add_sheet(sheets, frames, p2, src, theme)
					var r2 := Rect2i(t.region) if t is AtlasTexture else Rect2i(Vector2i.ZERO, src.get_size())
					frames[p2][r2] = true
					if not users.has(p2):
						users[p2] = []
					users[p2].append([xf, [r2], n.centered, n.offset])
		elif n is CollisionShape2D and n.shape != null:
			var sp := _shape_poly(n.shape, xf)
			if not sp.is_empty():
				shapes.append([sp[0], sp[1], not (n.get_parent() is Area2D)])
		elif n is CollisionPolygon2D and n.polygon.size() > 1:
			shapes.append([xf * n.polygon, true, not (n.get_parent() is Area2D)])
	# other looks the object's script can switch to (its texture constants
	# and variables): laid out like the picture of the same size. A list of
	# them on an object with a style setting (a moving platform's Brick,
	# Space, Lava ... by its texture_index) is its themes; a list it goes
	# through by itself (a spring's colours as it wears out) is its plain look.
	var extra := []
	var sc = inst.get_script()
	if sc is Script:
		for v in preload("res://sfmods/modapi/export_compat.gd").script_constants(sc).values():   # Mod build: through Mod API's extensions
			extra.append(v)
	for pr in inst.get_property_list():
		if int(pr.get("usage", 0)) & PROPERTY_USAGE_SCRIPT_VARIABLE:
			extra.append(inst.get(str(pr["name"])))
	var styled := _has_style_setting(inst)
	for v in extra:
		var list: Array = v if v is Array else [v]
		var group := "Theme" if v is Array and styled else ""
		for t in list:
			if not (t is Texture2D) or t is AtlasTexture or str(t.resource_path) == "" or frames.has(str(t.resource_path)):
				continue
			var p3 := str(t.resource_path)
			var like := ""
			for q in users.keys():
				if Vector2i(_sheet_tex(sheets, q).get_size()) == Vector2i(t.get_size()):
					like = q
					break
			if like == "":
				continue    # (a picture of something else, e.g. an icon)
			_add_sheet(sheets, frames, p3, t, group)
			for r in frames[like].keys():
				frames[p3][r] = true
			users[p3] = users[like]
	inst.free()
	if sheets.is_empty():
		_obj_sheets[path] = null
		return null
	# the plain look first, then the themes (the painter shows those only
	# when asked: its "Themes" button)
	var ordered := []
	for s in sheets:
		if str(s[2]) == "":
			ordered.append(s)
	for s in sheets:
		if str(s[2]) != "":
			ordered.append(s)
	# stacked, with a gap (and room for a name) between them
	var w := 0
	var h := OBJ_GAP
	var imgs := []
	for s in ordered:
		var im = _tex_image(s[1])
		imgs.append(im)
		if im != null:
			w = maxi(w, im.get_width())
			h += im.get_height() + OBJ_GAP
	var out := Image.create(maxi(1, w), maxi(1, h), false, Image.FORMAT_RGBA8)
	var layout := []
	var used := []
	var labels := []
	var hits := []
	var plain_h := 0    # how much of the sheet is the plain look (0: all of it)
	var y := OBJ_GAP
	for i in ordered.size():
		var im2 = imgs[i]
		if im2 == null:
			continue
		var p4 := str(ordered[i][0])
		var theme2 := str(ordered[i][2])
		if theme2 != "" and plain_h == 0 and y > OBJ_GAP:
			plain_h = y - OBJ_GAP + 2
		out.blit_rect(im2, Rect2i(Vector2i.ZERO, im2.get_size()), Vector2i(0, y))
		layout.append([p4, 0, y, im2.get_width(), im2.get_height()])
		labels.append([Vector2i(0, y), (theme2.capitalize() + ": " if theme2 != "" else "") + p4.get_file().get_basename()])
		for r in frames[p4].keys():
			used.append(Rect2i(r.position + Vector2i(0, y), r.size))
		# the hitboxes over every frame, where they are on that picture
		for u in users.get(p4, []):
			var inv: Transform2D = u[0].affine_inverse()
			for r in u[1]:
				var fr2: Rect2i = r
				var origin: Vector2 = Vector2(fr2.position + Vector2i(0, y)) + (Vector2(fr2.size) * 0.5 if u[2] else Vector2.ZERO) - Vector2(u[3])
				for sh in shapes:
					var pts := PackedVector2Array()
					for pt in sh[0]:
						pts.append(origin + inv * pt)
					hits.append([pts, sh[1], sh[2]])
		y += im2.get_height() + OBJ_GAP
	var res := {"img": out, "layout": layout, "used": used, "reference": out.duplicate(), "hitboxes": hits, "labels": labels, "plain_h": plain_h}
	_obj_sheets[path] = res
	return res


# Themes: the looks an object shows only because of one of its settings.
# - a switch (an exported true/false, e.g. "halloween") with a node named
#   after it ("halloween_sprite") shown instead of its own picture: a
#   spring's pumpkin, a checkpoint's Halloween and Christmas flags, the
#   finish's Akamaru; and an AnimatedSprite2D animation named after the
#   switch (the checkpoint's Halloween sparkle)
# - a list of pictures picked by a style setting (see _has_style_setting):
#   a moving platform's Space, Black, Lava and Halloween pictures
# They are on the object's sheet after its plain look, hidden in the painter
# until its "Themes" button is on; which one shows stays the object's own
# setting in the editor.


# The theme a node's pictures belong to ("" = the plain look).
static func _theme_of(n: Node, root: Node) -> String:
	var sw := _switches(root)
	var c := n
	while c != null and c != root:
		var nm := str(c.name)
		if nm.ends_with("_sprite") and sw.has(nm.trim_suffix("_sprite")):
			return nm.trim_suffix("_sprite")
		c = c.get_parent()
	return ""


# The object's switches: the names of its exported true/false settings.
static func _switches(root: Node) -> Array:
	var out := []
	for pr in root.get_property_list():
		var u := int(pr.get("usage", 0))
		if (u & PROPERTY_USAGE_SCRIPT_VARIABLE) and (u & PROPERTY_USAGE_EDITOR) and root.get(str(pr["name"])) is bool:
			out.append(str(pr["name"]))
	return out


# Whether the object has a style setting: an exported whole number named
# "type", "..._type" or "..._index" (texture_index, platform_type).
static func _has_style_setting(root: Node) -> bool:
	for pr in root.get_property_list():
		var u := int(pr.get("usage", 0))
		var nm := str(pr["name"])
		if not ((u & PROPERTY_USAGE_SCRIPT_VARIABLE) and (u & PROPERTY_USAGE_EDITOR)):
			continue
		if root.get(nm) is int and (nm == "type" or nm.ends_with("_type") or nm.ends_with("_index")):
			return true
	return false


static func _add_sheet(sheets: Array, frames: Dictionary, p: String, t: Texture2D, theme: String) -> void:
	if frames.has(p):
		return
	frames[p] = {}
	sheets.append([p, t, theme])


static func _sheet_tex(sheets: Array, p: String) -> Texture2D:
	for s in sheets:
		if str(s[0]) == p:
			return s[1]
	return null


# The game's pictures an object of yours replaces: {path: ImageTexture}.
static func object_map(id: String, e: Dictionary) -> Dictionary:
	if _obj_maps.has(id):
		return _obj_maps[id]
	var out := {}
	var img = decode_image(str(e.get("img", "")))
	if img != null:
		for l in e.get("layout", []):
			var r := Rect2i(int(l[1]), int(l[2]), int(l[3]), int(l[4]))
			if Rect2i(Vector2i.ZERO, img.get_size()).encloses(r):
				out[str(l[0])] = ImageTexture.create_from_image(img.get_region(r))
	_obj_maps[id] = out
	return out


# Put an object of yours on a placed object (running, or the editor's preview).
static func apply_object(n: Node, id: String, e: Dictionary) -> void:
	var map := object_map(id, e)
	if map.is_empty():
		return
	for it in _own_nodes(n):
		skin_node(it[0], id, map)
	# a running object can swap its pictures later (a spring as it wears out)
	if n.get_script() != null and n.get_node_or_null("le_skin_watch") == null:
		var w = load("res://level_editor/le_skin_watch.gd").new()
		w.name = "le_skin_watch"
		w.setup(n, id, map)
		n.add_child(w)


static func skin_node(c, id: String, map: Dictionary) -> void:
	if c is Sprite2D and c.texture != null and map.has(c.texture.resource_path):
		c.texture = map[c.texture.resource_path]
	elif c is AnimatedSprite2D and c.sprite_frames != null:
		var key := "%s:%d" % [id, c.sprite_frames.get_instance_id()]
		var sf = _obj_frames.get(key)
		if sf == null:
			sf = _swapped_frames(c.sprite_frames, map)
			_obj_frames[key] = sf
			_obj_frames["%s:%d" % [id, sf.get_instance_id()]] = sf
		if sf != c.sprite_frames:
			var anim: StringName = c.animation
			var fr: int = c.frame
			var playing: bool = c.is_playing()
			c.sprite_frames = sf
			if sf.has_animation(anim):
				c.animation = anim
				c.frame = fr
				if playing:
					c.play(anim)


static func _swapped_frames(sf: SpriteFrames, map: Dictionary) -> SpriteFrames:
	var out: SpriteFrames = sf.duplicate()
	for an in out.get_animation_names():
		for i in out.get_frame_count(an):
			var t = out.get_frame_texture(an, i)
			var dur := out.get_frame_duration(an, i)
			if t is AtlasTexture and t.atlas != null and map.has(t.atlas.resource_path):
				var at := AtlasTexture.new()
				at.atlas = map[t.atlas.resource_path]
				at.region = t.region
				at.margin = t.margin
				out.set_frame(an, i, at, dur)
			elif t is Texture2D and map.has(t.resource_path):
				out.set_frame(an, i, map[t.resource_path], dur)
	return out

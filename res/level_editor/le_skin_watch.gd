extends Node
# CUSTOM BUILD (0.3.1): keeps an object of your own (le_art.gd, kind
# "object") looking your way while it runs. Some objects swap their pictures
# as they go (a spring changes colour as it wears out, a platform picks its
# style when it starts); each frame this puts your picture back on any of the
# object's own sprites that shows one of the game's pictures you replaced.
# Only on running objects (the editor's preview has no scripts to swap them).

const Art = preload("res://level_editor/le_art.gd")

var obj: Node = null
var art_id := ""
var map: Dictionary = {}
var _nodes: Array = []


func setup(o: Node, id: String, m: Dictionary) -> void:
	obj = o
	art_id = id
	map = m
	_nodes = []
	for it in Art._own_nodes(o):
		if it[0] is Sprite2D or it[0] is AnimatedSprite2D:
			_nodes.append(it[0])


func _process(_delta: float) -> void:
	for c in _nodes:
		if not is_instance_valid(c):
			continue
		if c is Sprite2D:
			if c.texture != null and c.texture.resource_path != "" and map.has(c.texture.resource_path):
				c.texture = map[c.texture.resource_path]
		else:
			Art.skin_node(c, art_id, map)

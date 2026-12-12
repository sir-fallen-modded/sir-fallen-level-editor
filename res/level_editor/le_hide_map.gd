extends TileMap
# The level editor's view of a TileMap layer while hidden wall blocks are
# hidden: the cells in le_hide ({layer: {cell: true}}) draw see-through.
# Only the editor's view gets this script, never the level (_apply_hidden_view
# in level_editor.gd). It was made at run time from text until the public
# version; a real file instead, so the mod brings no code made on the fly.

var le_hide := {}


func _use_tile_data_runtime_update(layer: int, coords: Vector2i) -> bool:
	return le_hide.has(layer) and le_hide[layer].has(coords)


func _tile_data_runtime_update(_layer: int, _coords: Vector2i, tile_data: TileData) -> void:
	tile_data.modulate.a = 0.0

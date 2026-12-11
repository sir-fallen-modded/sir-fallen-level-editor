extends Area2D
# CUSTOM BUILD (0.3): "Darkness Box" placed with the level editor.
#
# While the knight is inside it, the screen is dark around them, the way the
# game's own dark sections look (le_runtime.gd draws it). Leaving it goes back
# to the room's darkness (or the level's). Overlapping boxes: the one entered
# last wins, as with gravity changers.

@export_range(0, 100) var darkness: int = 83        # % (the game's dark sections are about 83)
@export_range(25, 400) var light_size: int = 100    # % of the game's hole of light round the knight
@export var fade := true                            # fade in and out (0.3 s) instead of at once
# A faint dark box with its edge drawn while playing. Off by default: the
# darkness is the point.
@export var show_in_game := false

const PLAYER_LAYER := 2


func _ready() -> void:
	collision_layer = 0
	collision_mask = PLAYER_LAYER
	monitoring = true
	monitorable = false
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)
	# le_runtime.gd finds the boxes the knight is in after a respawn
	add_to_group("le_darkness_zone")
	if show_in_game:
		z_index = -1
		queue_redraw()


func _draw() -> void:
	if not show_in_game:
		return
	var cs = get_node_or_null("CollisionShape2D")
	if not (cs is CollisionShape2D) or not (cs.shape is RectangleShape2D):
		return
	var size: Vector2 = cs.shape.size
	var r := Rect2(cs.position - size * 0.5, size)
	draw_rect(r, Color(0.05, 0.05, 0.12, 0.25))
	draw_rect(r, Color(0.55, 0.5, 0.9, 0.35), false, 1.0)


func _runtime() -> Variant:
	var n := get_parent()
	while n != null:
		var rt = n.get_node_or_null("le_runtime")
		if rt != null:
			return rt
		n = n.get_parent()
	return null


func _on_body_entered(body) -> void:
	if not body.is_in_group("player"):
		return
	var rt = _runtime()
	if rt != null:
		rt.box_entered(self)


func _on_body_exited(body) -> void:
	if not body.is_in_group("player"):
		return
	var rt = _runtime()
	if rt != null:
		rt.box_exited(self)

extends Area2D
# CUSTOM BUILD: "Gravity changer" placed with the level editor.
#
# A box; while the knight is inside it, the knight has this box's gravity
# (fall_gravity) and wall-slide speed. Leaving the box puts gravity back to the
# level's default (LevelBase.le_reset_gravity), unless the knight is still
# inside another changer, which then applies.
#
# The editor sets the numbers from the box's "Gravity" choice: Normal (300 /
# 150), Low (150 / 75), or one of the level's own named gravities (preset), and
# marks them with values_set. Boxes from older levels have values_set off and
# go by gravity_mode (or their numbers, when those were changed).

@export_enum("Normal", "Low") var gravity_mode: int = 1
@export var custom_values := false    # (old levels only)
# (not "gravity": Area2D already has a property by that name)
@export var fall_gravity := 150.0
@export var wall_slide_speed := 75.0
@export var values_set := false
@export var preset := ""              # name of the level's own gravity it uses, if any
# Shown in the game as a faint box: red with down arrows when its gravity is
# stronger than the level's default, blue with up arrows when it is weaker,
# nothing when it is the same. Set per changer in the editor ("Show in game").
@export var show_in_game := false

const PLAYER_LAYER := 2
const NORMAL := [300.0, 150.0]
const LOW := [150.0, 75.0]


func _ready() -> void:
	collision_layer = 0
	collision_mask = PLAYER_LAYER
	monitoring = true
	monitorable = false
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)
	# LevelBase._le_regravity finds changers through this group after a respawn.
	add_to_group("le_gravity_zone")
	if show_in_game:
		z_index = -1
		queue_redraw()


# [gravity, wall slide speed] this changer gives.
func values() -> Array:
	if is_custom():
		return [fall_gravity, wall_slide_speed]
	return LOW if gravity_mode == 1 else NORMAL


func _draw() -> void:
	if not show_in_game:
		return
	var cs = get_node_or_null("CollisionShape2D")
	if not (cs is CollisionShape2D) or not (cs.shape is RectangleShape2D):
		return
	var base: float = _level_default()[0]
	var g: float = values()[0]
	if is_equal_approx(g, base):
		return
	var strong := g > base
	var col := Color(1.0, 0.3, 0.3) if strong else Color(0.35, 0.6, 1.0)
	var size: Vector2 = cs.shape.size
	var r := Rect2(cs.position - size * 0.5, size)
	draw_rect(r, Color(col.r, col.g, col.b, 0.07))
	draw_rect(r, Color(col.r, col.g, col.b, 0.22), false, 1.0)
	# arrows evenly spread, about one per 40 x 40 px: red ones point down
	# (stronger gravity), blue ones up (weaker)
	var nx := maxi(1, int(size.x / 40.0))
	var ny := maxi(1, int(size.y / 40.0))
	var step := Vector2(size.x / nx, size.y / ny)
	var dir := 1.0 if strong else -1.0
	var ac := Color(col.r, col.g, col.b, 0.3)
	for ix in nx:
		for iy in ny:
			var p := r.position + Vector2((ix + 0.5) * step.x, (iy + 0.5) * step.y)
			draw_line(p + Vector2(0, -5.0 * dir), p + Vector2(0, 4.0 * dir), ac, 1.0)
			draw_line(p + Vector2(-3, 1.0 * dir), p + Vector2(0, 4.0 * dir), ac, 1.0)
			draw_line(p + Vector2(3, 1.0 * dir), p + Vector2(0, 4.0 * dir), ac, 1.0)


func _on_body_entered(body) -> void:
	if body.is_in_group("player"):
		apply_to(body)


func _on_body_exited(body) -> void:
	if not body.is_in_group("player") or not body.has_method("apply_space"):
		return
	# still inside another changer? that one rules
	for z in get_tree().get_nodes_in_group("le_gravity_zone"):
		if z != self and is_instance_valid(z) and z.has_method("apply_to") and z.overlaps_body(body):
			z.apply_to(body)
			return
	var lv = _level()
	if lv != null and lv.has_method("le_reset_gravity"):
		lv.le_reset_gravity(body)
	else:
		body.apply_space(lv != null and bool(lv.get("space_gravity")))


func apply_to(body) -> void:
	if not body.has_method("apply_space"):
		return
	var v := values()
	body.apply_space(float(v[0]) < 300.0)
	body.gravity = float(v[0])
	body.wall_slide_speed = float(v[1])


# Its own numbers count when the editor set them, or (old levels) when they
# were switched on or changed from the defaults.
func is_custom() -> bool:
	return values_set or custom_values or not is_equal_approx(fall_gravity, 150.0) or not is_equal_approx(wall_slide_speed, 75.0)


# The level this box is in: the nearest ancestor with LevelBase's
# space_gravity. The level may be run inside the editor (quick Play), so this
# doesn't use the current scene.
func _level() -> Variant:
	var n := get_parent()
	while n != null:
		if "space_gravity" in n:
			return n
		n = n.get_parent()
	return null


func _level_default() -> Array:
	var lv = _level()
	if lv != null and lv.has_method("le_default_values"):
		return lv.le_default_values()
	return LOW if (lv != null and bool(lv.get("space_gravity"))) else NORMAL

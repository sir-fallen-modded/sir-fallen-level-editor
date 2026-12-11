extends Area2D
# CUSTOM BUILD: the top of a jumpable cannonball (see cannon_ball.gd). The
# knight's feet bounce off it the way they bounce off a spring
# (player._on_hit_box_area_entered reads bounce / max_health / health and
# calls hit()); the ball itself is not used up.

var bounce = 200
var max_health = 1
var health = 1


func hit(_damage) -> void:
	pass

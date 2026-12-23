extends RefCounted
# CUSTOM BUILD (0.3.1): names and lists both the level editor and the Art
# Studio use (block styles, spikes, the object palette). They lived in
# level_editor.gd; the Art Studio on the menu screen read them from there,
# which loaded and compiled the whole editor script on the first click of
# its Blocks button. level_editor.gd keeps its old names for them.

# Level-building pieces first, in this order; everything else after, A-Z.
# CUSTOM BUILD (0.3): the finish much lower, and levers, doors, the wardrobe
# and the race menu after the moving platforms
const PALETTE_FIRST := ["le:spawn", "spikes", "spring", "checkpoint", "air_recovery", "sign", "teleporter",
	"le:barrier", "le:block", "le:gravity", "le:darkness", "le:room",
	"moving_platform", "moving_slope_platform",
	"lever", "door", "wood_door", "wardrobe", "race_item",
	"oneway_platform", "drop_through_platform",
	"ice_block", "ice_slope", "breakable_block", "falling_block", "sand_block",
	"exploding_lava_block", "lava", "cannon", "time_medallion", "challenge_finish"]
const PALETTE_NAMES := {"race_item": "Race Menu", "le:barrier": "Barrier", "le:block": "Invisible Block", "le:gravity": "Gravity Changer",
	"le:darkness": "Darkness Box", "le:room": "Camera Room",
	"le:spawn": "Player Spawn", "challenge_finish": "Level Finish", "air_recovery": "Jump Orb",
	"moving_spike_platform_a": "Moving Spike Platform"}    # (old levels' only: see PALETTE_HIDDEN)

# Pieces other objects spawn at runtime, or that only make sense online.
const PALETTE_HIDDEN := ["broken_toilet_1", "broken_toilet_2", "broken_toilet_3", "cannon_ball", "projectile",
	"hit_box", "hurt_box", "chat_icon", "enemy_stats", "lava_sound", "multiplayer_portal",
	"private_portal", "private_portal_pickup", "party_item", "sir_down_well", "egg", "aura_pickup",
	# a spike platform turned upside down is the same as the "B" one
	"moving_spike_platform_b",
	# CUSTOM BUILD: the spike platforms; a Moving Platform or Moving Slope
	# Platform has spike switches for each face instead (le_thumbs.gd
	# SPIKE_FACES). Levels that have them keep them.
	"moving_spike_platform_a", "moving_spike_slope_platform",
	# not useful in a custom level, or not working in one (doors other than the
	# plain door don't open with levers)
	"campfire_particles_pickup", "house", "challenge_door", "crypt_door", "lava_door", "crown_block",
	"basketball_court",
	# every level has exactly one start line and one leaderboard; they can be
	# moved but not added or deleted
	"leaderboard",
	"start_zone",
	# CUSTOM BUILD (0.3.1): the main levels' Akamaru finish; the Level Finish
	# has a Look setting for him instead (its finish.gd needs a main level)
	"finish",
	# CUSTOM BUILD (0.3.2): the moving pumpkin spring; a spring has Moving and
	# Halloween switches instead
	"pumpkin_spring"]

# Grass tips (level_editor.gd, "grass tips"): terrain name -> [tile source,
# the tips tile]. (CUSTOM BUILD 0.3.2: here, as le_runtime.gd's hidden walls
# take a hidden grass block's tips with it.)
const GRASS_TIPS := {
	"dirt": [6, Vector2i(10, 0)], "snow": [6, Vector2i(23, 25)], "dead_grass": [6, Vector2i(23, 0)],
}

const SPIKE_NAMES :=["Forest", "Stone", "Space", "Rust", "Lava", "Sand", "Knight Forest", "Knight",
	"Candy Corn", "Candy Corn (small)", "Frost"]

# Tileset terrain name -> [name shown, is background, sort order]. Whether a
# terrain is solid was read off the tileset: solid ones have collision shapes.
const TERRAIN_INFO := {
	# blocks: Dirt, then Grey Brick (the two most used), then the rest of the
	# natural ground, then the other bricks
	"dirt": ["Dirt", false, 0], "Terrain 0": ["Grey Brick", false, 1], "snow": ["Snow", false, 2],
	"dead_grass": ["Dead Grass", false, 3], "dirt_knight": ["Knight Dirt", false, 4],
	"underground_stone": ["Stone", false, 5], "space": ["Space Rock", false, 6], "hell_castle 2": ["Red Brick", false, 11],
	"arcane_brick": ["Purple Brick", false, 12], "sand": ["Yellow Brick", false, 13], "lava": ["Lava Brick", false, 14],
	"black": ["Black Brick", false, 15], "frost_castle": ["Frost Brick", false, 16], "fall": ["Autumn Brick", false, 17],
	"halloween": ["Halloween Brick", false, 18], "castle_knight": ["Knight Brick", false, 19],
	"dirt_background": ["Dirt", true, 0], "background": ["Grey Brick", true, 1], "snow_background": ["Snow", true, 2],
	"dirt_knight_background": ["Knight Dirt", true, 4], "stone_background": ["Stone", true, 5], "background_hell": ["Red Brick", true, 11],
	"arcane_background": ["Purple Brick", true, 12], "sand_castle_background": ["Yellow Brick", true, 13],
	"lava_castle_background": ["Lava Brick", true, 14], "black_castle": ["Black Brick", true, 15],
	"frost_background": ["Frost Brick", true, 16], "castle_knight_background": ["Knight Brick", true, 19],
	"house": ["House", true, 20], "hidden_wall": ["Hidden Wall", true, 21],
}

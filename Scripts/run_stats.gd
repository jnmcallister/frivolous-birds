# Collects the stats of one run: per-player score, how long each bird was alive,
# and how many times each bird revived its teammate.
#
# This is a plain RefCounted object (no scene, no autoload). game_manager.gd creates
# a fresh one in start_game(), forwards events to it, and ticks it every frame.
# It tracks in both game modes, but only NORMAL mode displays it.

class_name RunStats
extends RefCounted

# Pipes passed by each bird (not affected by the cheating taunt penalty)
var score_p1: int = 0
var score_p2: int = 0

# Cumulative time each bird was alive (pauses while dead, resumes after a revive)
var alive_time_p1: float = 0.0
var alive_time_p2: float = 0.0

# Revives credited to the bird that COLLECTED the heart.
# revives_p1 = times the red bird revived the green bird, and vice versa.
var revives_p1: int = 0
var revives_p2: int = 0

# Time during which at least one bird was alive (the "total" time)
var run_time: float = 0.0

# Current alive state of each bird
var p1_alive: bool = true
var p2_alive: bool = true


# Advances the clocks. Called every frame while the game is being played.
# delta is the time-scaled frame time, so the short death freezes barely add any time.
func tick(delta: float) -> void:
	if p1_alive:
		alive_time_p1 += delta
	if p2_alive:
		alive_time_p2 += delta
	if p1_alive or p2_alive:
		run_time += delta


# Records one pipe passed by a bird
func add_score(is_player_1: bool) -> void:
	if is_player_1:
		score_p1 += 1
	else:
		score_p2 += 1


# Records that a bird died (its alive clock stops)
func on_player_died(is_player_1: bool) -> void:
	if is_player_1:
		p1_alive = false
	else:
		p2_alive = false


# Records a revive. The revived bird's clock restarts, and the OTHER bird
# (the one that touched the heart) gets the credit.
func on_revive(revived_is_player_1: bool) -> void:
	if revived_is_player_1:
		p1_alive = true
		revives_p2 += 1
	else:
		p2_alive = true
		revives_p1 += 1

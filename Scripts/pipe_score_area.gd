extends Area2D

# Emitted when a bird passes through the gap.
# The bird is passed along so the game manager can credit the right player.
signal score_increment(body: Node2D)

func _on_body_entered(body: Node2D) -> void:
	score_increment.emit(body)

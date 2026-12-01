# One sign of the stats grid. The same scene is used for header signs, stat symbol
# signs (icon mode) and value signs (text mode).
#
# This is a @tool script so changing "mode" in the inspector shows or hides the
# right child live in the editor. It only toggles two visible flags. If it ever
# misbehaves, delete the @tool line and hide the unused child by hand instead.

@tool
class_name StatSign
extends Control

enum Mode {
	ICON, # Shows the Icon child (header and symbol signs)
	TEXT  # Shows the Value child (value signs)
}

@export var mode: Mode = Mode.TEXT:
	set(value):
		mode = value
		_apply_mode()

# Texture shown in icon mode. Leave empty to keep the Icon node's own texture.
@export var icon_texture: Texture2D:
	set(value):
		icon_texture = value
		# The setter can run while the scene loads, before the children exist
		if is_node_ready():
			icon.texture = value

@onready var icon: TextureRect = $Icon
@onready var value_label: Label = $Value

# Tween that scales the value label (kept so it can be cancelled)
var grow_tween: Tween


func _ready() -> void:
	# Apply the exported icon texture if one was set
	if icon_texture:
		icon.texture = icon_texture
	
	# Keep the label's pivot at its center so scaling grows it evenly in every direction
	value_label.resized.connect(_update_pivot)
	_update_pivot()
	_apply_mode()


# Shows the child that matches the current mode
func _apply_mode() -> void:
	# The setter can run while the scene loads, before the children exist
	if not is_node_ready():
		return
	icon.visible = mode == Mode.ICON
	value_label.visible = mode == Mode.TEXT


# Puts the label's scale pivot at its center
func _update_pivot() -> void:
	value_label.pivot_offset = value_label.size / 2.0


# Sets the number shown on a value sign
func set_text_value(new_text: String) -> void:
	value_label.text = new_text


# Grows the text (not the sign) to target_scale with a small overshoot.
# Used to highlight the player with the higher stat.
func grow_text(target_scale: float, duration: float) -> void:
	_kill_grow_tween()
	grow_tween = create_tween()
	grow_tween.tween_property(value_label, "scale", Vector2.ONE * target_scale, duration) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


# Puts the text back to its normal size
func reset_text_scale() -> void:
	_kill_grow_tween()
	value_label.scale = Vector2.ONE


# Stops a running grow tween so it cannot fight a new one
func _kill_grow_tween() -> void:
	if grow_tween and grow_tween.is_valid():
		grow_tween.kill()

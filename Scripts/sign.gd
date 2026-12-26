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

# Tweens used by the winner highlight (kept so they can be cancelled)
var grow_tween: Tween
var wobble_tween: Tween

# Font color the label has in the scene, restored when the highlight is reset
var base_font_color: Color


func _ready() -> void:
	# Apply the exported icon texture if one was set
	if icon_texture:
		icon.texture = icon_texture
	
	# Remember the label's normal color so the highlight can be undone
	base_font_color = value_label.get_theme_color("font_color")
	
	# Keep the label's pivot at its center so scaling and rotating happen around the middle of the text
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


# Puts the label's pivot (used for scale and rotation) at its center
func _update_pivot() -> void:
	value_label.pivot_offset = value_label.size / 2.0


# Sets the number shown on a value sign
func set_text_value(new_text: String) -> void:
	value_label.text = new_text


# Highlights the text of the player with the higher stat:
#   - grows the text (not the sign) to target_scale with a small overshoot
#   - turns it the given color
#   - rotates it back and forth by wobble_degrees with a smooth in/out curve.
#     wobble_period is the seconds for one full back-and-forth.
# The wobble keeps going until reset_text() is called or the scene is reloaded.
func highlight_text(target_scale: float, grow_time: float, color: Color, wobble_degrees: float, wobble_period: float) -> void:
	_kill_tweens()
	
	# Change the color
	value_label.add_theme_color_override("font_color", color)
	
	# Grow
	grow_tween = create_tween()
	grow_tween.tween_property(value_label, "scale", Vector2.ONE * target_scale, grow_time) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	
	# Wobble: swing to +degrees, then -degrees, forever. Each swing takes half a period.
	# The first swing starts from 0 and the rest go between the two extremes,
	# so the motion never jumps.
	var half_period: float = maxf(wobble_period, 0.01) / 2.0
	wobble_tween = create_tween().set_loops()
	wobble_tween.tween_property(value_label, "rotation_degrees", wobble_degrees, half_period) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	wobble_tween.tween_property(value_label, "rotation_degrees", -wobble_degrees, half_period) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


# Puts the text back to its normal size, rotation and color
func reset_text() -> void:
	_kill_tweens()
	value_label.scale = Vector2.ONE
	value_label.rotation_degrees = 0.0
	value_label.add_theme_color_override("font_color", base_font_color)


# Stops running highlight tweens so they cannot fight a new one
func _kill_tweens() -> void:
	if grow_tween and grow_tween.is_valid():
		grow_tween.kill()
	if wobble_tween and wobble_tween.is_valid():
		wobble_tween.kill()

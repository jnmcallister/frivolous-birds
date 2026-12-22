// Blends a sprite toward solid white while keeping its transparency.
// Used by player.gd to flash a bird while it is immune after respawning.
// (modulate cannot do this, because it multiplies colors and so cannot make them whiter.)
shader_type canvas_item;

// 0.0 = normal colors, 1.0 = solid white silhouette
uniform float flash_amount : hint_range(0.0, 1.0) = 0.0;

void fragment()
{
	// COLOR already holds the texture color times modulate.
	// Only RGB is changed, so transparent pixels stay transparent.
	COLOR.rgb = mix(COLOR.rgb, vec3(1.0), flash_amount);
}

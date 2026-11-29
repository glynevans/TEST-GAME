shader_type spatial;
// Draws the player only where something is in front of them, as a
// translucent cyan silhouette, so you never lose them behind a building,
// without making the building itself see-through.
// Writing ALPHA puts this in the transparent pass, which runs after every
// solid object, so the inverted depth test sees the finished scene.
render_mode unshaded, depth_test_inverted, depth_draw_never, cull_back, shadows_disabled, blend_mix;

uniform vec3 tint : source_color = vec3(0.45, 0.95, 1.0);

void fragment() {
	ALBEDO = tint;
	ALPHA = 0.65;
}

shader_type spatial;
// Draws the player only where something is in front of them, as a
// translucent cyan silhouette, so you never lose them behind a building,
// without making the building itself see-through.
// Writing ALPHA puts this in the transparent pass, which runs after every
// solid object, so the inverted depth test sees the finished scene.
// The silhouette is nudged towards the camera by `self_margin` so the
// player's own overlapping voxels (backpack behind the body, hands in
// front of the hoodie) don't count as "something in front".
render_mode unshaded, depth_test_inverted, depth_draw_never, cull_back, shadows_disabled, blend_mix;

uniform vec3 tint : source_color = vec3(0.45, 0.95, 1.0);
uniform float self_margin = 0.7;

void vertex() {
	vec4 view_pos = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	view_pos.z += self_margin;
	POSITION = PROJECTION_MATRIX * view_pos;
}

void fragment() {
	ALBEDO = tint;
	ALPHA = 0.65;
}

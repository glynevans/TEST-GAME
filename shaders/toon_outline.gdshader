shader_type spatial;
// Inverted-hull outline for the box meshes used everywhere in the prototype.
// sign(VERTEX) pushes each corner outward by the same amount, which keeps
// the line an even width on boxes (vertex normals would split at corners).
render_mode unshaded, cull_front, shadows_disabled;

#include "res://shaders/xray.gdshaderinc"

uniform vec4 outline_color : source_color = vec4(0.09, 0.06, 0.13, 1.0);
uniform float outline_width = 0.07;

varying vec3 world_pos;

void vertex() {
	VERTEX += sign(VERTEX) * outline_width;
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	xray_discard(world_pos, FRAGCOORD.xy);
	ALBEDO = outline_color.rgb;
}

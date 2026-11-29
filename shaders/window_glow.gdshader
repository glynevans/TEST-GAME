shader_type spatial;
// Windows and neon strips drawn through a MultiMesh: colour comes from the
// per-instance colour, alpha channel doubles as glow strength.
render_mode unshaded, cull_back, shadows_disabled;

#include "res://shaders/xray.gdshaderinc"

uniform float glow_energy = 2.2;

varying vec3 world_pos;
varying vec4 inst_color;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	inst_color = COLOR;
}

void fragment() {
	xray_discard(world_pos, FRAGCOORD.xy);
	// Unshaded output above 1.0 is what the glow pass picks up.
	ALBEDO = inst_color.rgb * (1.0 + inst_color.a * glow_energy);
}

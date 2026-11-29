shader_type spatial;
// One material for every solid in the game (WebGL-friendly).
// Vertex data carries the look:
//   COLOR.rgb  albedo        COLOR.a  glow (0 = none, 1 = strong)
//   UV, UV2.x  outline push direction (used by toon_outline)
//   UV2.y      1 = never x-ray (ground, roads)
render_mode specular_disabled, cull_back;

#include "res://shaders/xray.gdshaderinc"

uniform float shadow_tint = 0.45;
uniform float glow_energy = 3.0;

varying vec3 world_pos;
varying float no_xray;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	no_xray = UV2.y;
}

void fragment() {
	if (no_xray < 0.5) {
		xray_discard(world_pos, FRAGCOORD.xy);
	}
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 1.0;
	EMISSION = COLOR.rgb * COLOR.a * glow_energy;
}

void light() {
	float ndl = dot(NORMAL, LIGHT);
	float lit = smoothstep(0.0, 0.06, ndl);
	float shadow = smoothstep(0.15, 0.75, ATTENUATION);
	float band = mix(shadow_tint, 1.0, lit * shadow);
	DIFFUSE_LIGHT += LIGHT_COLOR / PI * band * 0.8;
}

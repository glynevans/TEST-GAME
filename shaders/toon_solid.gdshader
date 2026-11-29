shader_type spatial;
// Flat-colour toon shading: two hard light bands, crisp shadow edge,
// colour per object through instance uniforms so one material is shared.
render_mode specular_disabled, cull_back;

#include "res://shaders/xray.gdshaderinc"

instance uniform vec4 albedo : source_color = vec4(1.0);
instance uniform vec4 emission : source_color = vec4(0.0, 0.0, 0.0, 1.0);
instance uniform float emission_energy = 0.0;
uniform float shadow_tint = 0.45;

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	xray_discard(world_pos, FRAGCOORD.xy);
	ALBEDO = albedo.rgb;
	ROUGHNESS = 1.0;
	EMISSION = emission.rgb * emission_energy;
}

void light() {
	float ndl = dot(NORMAL, LIGHT);
	float lit = smoothstep(0.0, 0.06, ndl);
	float shadow = smoothstep(0.15, 0.75, ATTENUATION);
	float band = mix(shadow_tint, 1.0, lit * shadow);
	DIFFUSE_LIGHT += LIGHT_COLOR / PI * band * 0.55;
}

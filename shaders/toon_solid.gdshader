shader_type spatial;
// One material for every solid in the game (WebGL-friendly).
// Vertex data carries the look:
//   COLOR.rgb  albedo        COLOR.a  glow (0 = none, 1 = strong)
//   UV, UV2.x  box corner direction (outline push; also gives fitted UVs)
//   UV2.y      detail tile number, + 0.5 if the box never x-rays
// Detail tiles come from a 512x512 pixel-art atlas (8x8 tiles of 64 px):
//   tiles 0-31 repeat across the surface (1 tile = 4 m, 16 px per metre)
//   tiles 32-63 stretch to fit each face of the box (windows, doors, posters)
render_mode specular_disabled, cull_back;

#include "res://shaders/xray.gdshaderinc"
#include "res://shaders/scan.gdshaderinc"

uniform sampler2D atlas : source_color, filter_nearest, repeat_disable;
uniform float shadow_tint = 0.45;
uniform float glow_energy = 3.0;

varying vec3 world_pos;
varying vec3 local_pos;
varying vec3 local_normal;
varying vec3 corner;
varying flat float tile;
varying flat float no_xray;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	local_pos = VERTEX;
	local_normal = NORMAL;
	corner = vec3(UV.x, UV.y, UV2.x);
	tile = floor(UV2.y + 0.01);
	no_xray = step(0.25, fract(UV2.y + 0.01));
}

vec2 face_uv(vec3 p, vec3 n) {
	vec3 a = abs(n);
	if (a.x > a.y && a.x > a.z) {
		return vec2(n.x > 0.0 ? -p.z : p.z, -p.y);
	} else if (a.y > a.z) {
		return vec2(p.x, n.y > 0.0 ? p.z : -p.z);
	}
	return vec2(n.z > 0.0 ? p.x : -p.x, -p.y);
}

vec3 detail() {
	if (tile < 0.5) {
		return vec3(1.0);
	}
	vec2 uv;
	if (tile < 31.5) {
		uv = fract(face_uv(local_pos, local_normal) * 0.25);
	} else {
		// Corner directions run -1..1 across each face: map to 0..1.
		uv = face_uv(corner, local_normal) * 0.5 + 0.5;
	}
	uv = clamp(uv, 0.008, 0.992);
	vec2 cell = vec2(mod(tile, 8.0), floor(tile / 8.0));
	return texture(atlas, (cell + uv) / 8.0).rgb;
}

void fragment() {
	float mode = scan_mode(world_pos);
	if (mode > 1.5) {
		discard;
	}
	if (no_xray < 0.5) {
		xray_discard(world_pos, FRAGCOORD.xy);
	}
	ALBEDO = COLOR.rgb * detail();
	ROUGHNESS = 1.0;
	EMISSION = ALBEDO * COLOR.a * glow_energy;
	if (mode > 0.5) {
		// Ghost wall: keep ~1 pixel in 6, tinted cyan, so rooms show through.
		if (bayer4(FRAGCOORD.xy) > 0.17) {
			discard;
		}
		ALBEDO = mix(ALBEDO, SCAN_CYAN, 0.7);
		EMISSION = SCAN_CYAN * 0.6;
	}
}

void light() {
	float ndl = dot(NORMAL, LIGHT);
	float lit = smoothstep(0.0, 0.06, ndl);
	float shadow = smoothstep(0.15, 0.75, ATTENUATION);
	float band = mix(shadow_tint, 1.0, lit * shadow);
	DIFFUSE_LIGHT += LIGHT_COLOR / PI * band * 0.8;
}

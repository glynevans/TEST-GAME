// Shared "x-ray" cut-out: anything between the camera and the player is
// dithered away, so a rotating isometric camera never loses the player
// behind a building. Works for the orthographic camera because every
// view ray is parallel to view_dir.

uniform vec3 focus_pos = vec3(0.0);
uniform vec3 view_dir = vec3(0.0, -0.7, -0.7);
uniform float xray_radius = 4.0;
uniform bool xray_enabled = true;

float xray_amount(vec3 world_p) {
	if (!xray_enabled) {
		return 0.0;
	}
	vec3 v = world_p - focus_pos;
	// Positive when the fragment is on the camera's side of the player.
	float toward_cam = dot(v, -view_dir);
	if (toward_cam < 1.5) {
		return 0.0;
	}
	vec3 perp = v + view_dir * toward_cam;
	float d = length(perp);
	return 1.0 - smoothstep(xray_radius * 0.6, xray_radius, d);
}

// 4x4 Bayer dither so the cut-out edge reads as a stylised pixel fade.
float bayer4(vec2 frag) {
	ivec2 p = ivec2(mod(frag, 4.0));
	int idx = p.x + p.y * 4;
	float m[16] = float[16](0.0, 8.0, 2.0, 10.0, 12.0, 4.0, 14.0, 6.0,
		3.0, 11.0, 1.0, 9.0, 15.0, 7.0, 13.0, 5.0);
	return (m[idx] + 0.5) / 16.0;
}

void xray_discard(vec3 world_p, vec2 frag) {
	float a = xray_amount(world_p);
	if (a > 0.0 && a >= bayer4(frag)) {
		discard;
	}
}

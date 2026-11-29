// Scanner "doll's house" view for building exteriors.
// While the scanner is open, building walls inside the scan radius turn into
// dithered cyan ghosts, and everything above the scanned floor is cut away,
// so you look down into the interior rooms.

uniform bool is_building = false;
uniform bool scan_active = false;
uniform vec3 scan_center = vec3(0.0);
uniform float scan_radius = 20.0;
uniform float cut_height = 4.0;

const vec3 SCAN_CYAN = vec3(0.35, 0.95, 1.0);

// Single buildings shown open regardless of the scanner: one you're inside,
// or one whose smart glass you cleared. Rect = world (min x, min z, max x, max z).
uniform vec4 reveal_rects[4];
uniform float reveal_cuts[4];
uniform int reveal_count = 0;

// 0 = draw normally, 1 = ghost, 2 = cut away
float scan_mode(vec3 p) {
	if (!is_building) {
		return 0.0;
	}
	for (int i = 0; i < reveal_count; i++) {
		vec4 r = reveal_rects[i];
		if (p.x > r.x && p.x < r.z && p.z > r.y && p.z < r.w) {
			return p.y > reveal_cuts[i] ? 2.0 : 1.0;
		}
	}
	if (!scan_active) {
		return 0.0;
	}
	if (length(p.xz - scan_center.xz) > scan_radius) {
		return 0.0;
	}
	return p.y > cut_height ? 2.0 : 1.0;
}

// Cyan rim where the scan sphere meets a building.
float scan_rim(vec3 p) {
	float d = length(p.xz - scan_center.xz);
	return 1.0 - smoothstep(0.0, 0.6, abs(d - scan_radius));
}

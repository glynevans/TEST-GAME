shader_type spatial;
// Inverted-hull outline. Each box corner stores its outward direction in
// UV / UV2.x, so outlines stay an even width even after boxes are merged
// into one big mesh.
render_mode unshaded, cull_front, shadows_disabled;

#include "res://shaders/xray.gdshaderinc"

uniform vec4 outline_color : source_color = vec4(0.09, 0.06, 0.13, 1.0);
uniform float outline_width = 0.07;

varying vec3 world_pos;
varying flat float no_xray;

void vertex() {
	VERTEX += vec3(UV.x, UV.y, UV2.x) * outline_width;
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	no_xray = step(0.25, fract(UV2.y + 0.01));
}

void fragment() {
	if (no_xray < 0.5) {
		xray_discard(world_pos, FRAGCOORD.xy);
	}
	ALBEDO = outline_color.rgb;
}

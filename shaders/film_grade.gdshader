shader_type canvas_item;
// Full-screen "film" pass: teal shadows / warm highlights grade, a gentle
// S-curve, vignette, animated grain and a touch of chromatic fringing at
// the edges. Cheap enough for phones (fringing is off there).

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform float grain = 0.045;
uniform float vignette = 0.55;
uniform float fringe = 0.0011;
uniform vec3 shadow_tint = vec3(0.00, 0.035, 0.07);
uniform vec3 highlight_tint = vec3(1.06, 0.98, 0.88);
uniform float contrast = 1.12;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 c = uv - 0.5;
	float edge = dot(c, c);
	vec3 col;
	if (fringe > 0.0) {
		vec2 off = c * edge * fringe * 40.0;
		col.r = texture(screen_tex, uv + off).r;
		col.g = texture(screen_tex, uv).g;
		col.b = texture(screen_tex, uv - off).b;
	} else {
		col = texture(screen_tex, uv).rgb;
	}
	// Grade: lift the shadows toward teal, warm the highlights.
	float luma = dot(col, vec3(0.299, 0.587, 0.114));
	col = col + shadow_tint * (1.0 - smoothstep(0.0, 0.45, luma));
	col = mix(col, col * highlight_tint, smoothstep(0.4, 1.0, luma));
	// Gentle S-curve around mid grey.
	col = (col - 0.5) * contrast + 0.5;
	// Vignette.
	col *= 1.0 - vignette * smoothstep(0.08, 0.55, edge);
	// Grain.
	float n = hash(uv * vec2(1920.0, 1080.0) + fract(TIME * 13.7) * 91.0) - 0.5;
	col += n * grain;
	COLOR = vec4(clamp(col, 0.0, 1.0), 1.0);
}

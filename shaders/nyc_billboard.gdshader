shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, unshaded;

// Lightweight Times Square-style emissive billboard shader (zero dynamic lights).
instance uniform vec3 color_a : source_color = vec3(1.0, 0.16, 0.62);
instance uniform vec3 color_b : source_color = vec3(0.15, 0.92, 1.0);
instance uniform float seed_phase = 0.0;

void fragment() {
	float t = TIME * 1.4 + seed_phase;
	float band = smoothstep(-0.3, 0.3, sin(UV.y * 18.0 - t * 2.5));
	float frame = step(0.05, UV.x) * step(UV.x, 0.95) * step(0.08, UV.y) * step(UV.y, 0.92);
	float pulse = 0.85 + 0.25 * sin(t + UV.x * 6.0);
	float scan = 0.90 + 0.10 * sin(UV.y * 64.0);
	vec3 col = mix(color_a, color_b, band) * pulse * scan;
	ALBEDO = mix(vec3(0.08, 0.09, 0.12), col, frame);
}

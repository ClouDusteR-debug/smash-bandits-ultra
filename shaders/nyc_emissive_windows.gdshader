shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, specular_schlick_ggx;

// Mobile-light NYC dusk skyscraper window shader:
// Zero dynamic lights, zero SSR/screen texture; per-building seed & tint via instance uniforms.
uniform vec3 wall_base_color : source_color = vec3(0.16, 0.17, 0.21);
uniform float bay_width = 2.6;
uniform float floor_height = 3.5;
uniform float lit_density = 0.56;
uniform float emission_strength = 1.65;
uniform float sky_reflection = 0.26;

instance uniform vec3 building_tint = vec3(1.0);
instance uniform float seed_offset = 0.0;

varying vec3 v_world_pos;
varying vec3 v_world_normal;

float hash21(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453123);
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

void fragment() {
	vec3 an = abs(v_world_normal);
	bool is_wall = an.y < 0.5;
	vec3 base_col = wall_base_color * building_tint;

	if (!is_wall) {
		ALBEDO = base_col * 0.72;
		ROUGHNESS = 0.92;
		METALLIC = 0.05;
		EMISSION = vec3(0.0);
	} else {
		float horiz = an.x > 0.5 ? v_world_pos.z : v_world_pos.x;
		vec2 grid = vec2(horiz / bay_width, v_world_pos.y / floor_height);
		vec2 cell = fract(grid);
		vec2 cid = floor(grid) + vec2(seed_offset * 13.7, seed_offset * 7.3);

		// Crisp architectural mullions & floor spandrels.
		float pane = smoothstep(0.10, 0.16, cell.x) * (1.0 - smoothstep(0.84, 0.90, cell.x))
			* smoothstep(0.15, 0.21, cell.y) * (1.0 - smoothstep(0.86, 0.92, cell.y));
		float lobby = 1.0 - smoothstep(3.6, 4.4, v_world_pos.y);

		float r1 = hash21(cid);
		float r2 = hash21(cid + vec2(19.3, 41.7));
		float is_lit = step(1.0 - lit_density, r1) * pane;
		// Ground-floor storefronts mostly lit warm.
		is_lit = max(is_lit, lobby * pane * 0.82);

		vec3 warm_amber = vec3(1.0, 0.72, 0.34);
		vec3 soft_white = vec3(0.95, 0.92, 0.85);
		vec3 cool_cyan = vec3(0.38, 0.82, 1.0);
		vec3 win_glow = mix(warm_amber, soft_white, smoothstep(0.35, 0.75, r2));
		win_glow = mix(win_glow, cool_cyan, smoothstep(0.82, 0.96, r2));

		float fresnel = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), 3.0);
		vec3 dark_glass = mix(vec3(0.05, 0.07, 0.11), vec3(0.28, 0.34, 0.52), fresnel * sky_reflection);

		ALBEDO = mix(base_col, mix(dark_glass, win_glow * 0.45, is_lit), pane);
		ROUGHNESS = mix(0.88, 0.12, pane);
		METALLIC = mix(0.08, 0.58, pane);
		EMISSION = win_glow * is_lit * emission_strength * (0.65 + 0.45 * lobby);
	}
}

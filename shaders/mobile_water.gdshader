shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, specular_schlick_ggx;

// Lightweight mobile water shader: dual-scrolling normal map, Fresnel sky tint, simple shoreline foam.
// NO SSR, NO hint_screen_texture, NO heavy vertex displacement.
uniform sampler2D normal_map : hint_normal, repeat_enable;
uniform vec3 deep_color : source_color = vec3(0.04, 0.20, 0.42);
uniform vec3 shallow_color : source_color = vec3(0.08, 0.48, 0.64);
uniform vec3 sky_tint : source_color = vec3(0.62, 0.80, 0.96);
uniform vec3 foam_color : source_color = vec3(0.92, 0.96, 0.99);
uniform float shore_z = -145.5;
uniform float uv_scale = 0.032;

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 uv1 = world_pos.xz * uv_scale + vec2(TIME * 0.022, TIME * 0.014);
	vec2 uv2 = world_pos.xz * (uv_scale * 1.65) + vec2(-TIME * 0.016, TIME * 0.025);
	vec3 n1 = texture(normal_map, uv1).rgb * 2.0 - 1.0;
	vec3 n2 = texture(normal_map, uv2).rgb * 2.0 - 1.0;
	NORMAL_MAP = normalize(vec3((n1.xy + n2.xy) * 0.5, 1.0)) * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = 0.72;

	float dist_shore = abs(world_pos.z - shore_z);
	float shallow = clamp(1.0 - dist_shore / 65.0, 0.0, 1.0);
	vec3 base_col = mix(deep_color, shallow_color, shallow);

	// Two-band animated surf foam along the seawall edge.
	float wave = sin(world_pos.x * 0.14 + TIME * 1.8) * 1.1 + cos(world_pos.x * 0.07 - TIME * 1.1) * 0.6;
	float foam_edge = smoothstep(4.2, 0.4, dist_shore + wave) * 0.78;
	float foam_wash = smoothstep(9.0, 3.0, dist_shore + wave * 1.4) * 0.22;
	float foam = clamp(foam_edge + foam_wash, 0.0, 0.85);

	// Lightweight Fresnel sky reflection + sun glint aligned with DirectionalLight3D over the bay.
	float fresnel = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), 3.0);
	vec3 sun_dir = normalize(vec3(0.50, 0.50, -0.71));
	vec3 ripple_n = normalize(vec3((n1.xy + n2.xy) * 0.45, 1.0));
	vec3 half_v = normalize(sun_dir + normalize(VIEW));
	float sun_glint = pow(max(dot(ripple_n, half_v), 0.0), 72.0);
	float sun_sheen = pow(max(dot(ripple_n, half_v), 0.0), 14.0) * 0.18;
	vec3 final_col = mix(base_col, sky_tint, fresnel * 0.52) + vec3(1.0, 0.90, 0.68) * (sun_glint * 0.75 + sun_sheen);
	ALBEDO = mix(final_col, foam_color, foam);
	ROUGHNESS = 0.12;
	METALLIC = 0.18;
}

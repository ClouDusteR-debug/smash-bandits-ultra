shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, specular_schlick_ggx;

// Lightweight mobile car paint + recolorable full-body tattoo/livery shader.
// Projects liveries in VisualPivot-local space so ALL cars map symmetrically!
uniform vec4 base_color : source_color = vec4(0.94, 0.95, 0.96, 1.0);
uniform float metallic_val : hint_range(0.0, 1.0) = 0.12;
uniform float roughness_val : hint_range(0.0, 1.0) = 0.55;
uniform float clearcoat_val : hint_range(0.0, 1.0) = 0.25;
uniform sampler2D tattoo_texture : source_color, filter_linear_mipmap, repeat_disable;
uniform vec4 tattoo_color : source_color = vec4(0.91, 0.27, 0.24, 1.0);
uniform float has_tattoo = 0.0;
uniform vec3 sky_sheen_color : source_color = vec3(0.92, 0.90, 0.86);
uniform mat4 car_world_to_local = mat4(1.0);
uniform float body_half_w = 1.02;
uniform float body_half_l = 2.38;

varying vec3 v_world_pos;
varying vec3 v_world_normal;

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

void fragment() {
	vec3 paint = base_color.rgb;
	if (has_tattoo > 0.5) {
		vec3 cp = (car_world_to_local * vec4(v_world_pos, 1.0)).xyz;
		vec3 cn = normalize((car_world_to_local * vec4(v_world_normal, 0.0)).xyz);
		vec2 proj_uv = vec2(
			clamp(cp.x / max(body_half_w * 2.0, 0.1) + 0.5, 0.0, 1.0),
			clamp((body_half_l - cp.z) / max(body_half_l * 2.0, 0.1), 0.0, 1.0)
		);
		float top_mask = smoothstep(0.22, 0.52, abs(cn.y));
		float side_mask = smoothstep(0.45, 0.78, abs(cn.x)) * (1.0 - top_mask) * 0.35;
		float mask_sample = smoothstep(0.22, 0.68, texture(tattoo_texture, proj_uv).a);
		float blend = clamp(mask_sample * max(top_mask, side_mask), 0.0, 1.0);
		paint = mix(paint, tattoo_color.rgb, blend);
	}

	// Grounded Fresnel clearcoat sheen (no purple/blue washout, no SSR).
	float fresnel = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), 4.2);
	paint = mix(paint, sky_sheen_color, fresnel * clearcoat_val * 0.24);

	ALBEDO = paint;
	METALLIC = metallic_val;
	ROUGHNESS = roughness_val;
	CLEARCOAT = clamp(clearcoat_val * 1.15, 0.0, 1.0);
	CLEARCOAT_ROUGHNESS = 0.08;
}

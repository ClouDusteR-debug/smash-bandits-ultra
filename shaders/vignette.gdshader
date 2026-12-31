shader_type canvas_item;

// Subtle screen vignette; aspect-corrected for the 720x1280 portrait viewport.
uniform float intensity : hint_range(0.0, 1.0) = 0.4;
uniform float radius : hint_range(0.1, 1.0) = 0.38;
uniform float softness : hint_range(0.01, 1.0) = 0.25;

void fragment() {
	float d = length((UV - 0.5) * vec2(0.5625, 1.0));
	COLOR = vec4(0.0, 0.0, 0.02, smoothstep(radius, radius + softness, d) * intensity);
}

shader_type spatial;
// Spec v2.3 7.2: heat haze over fires, a camera-facing card (upright) that
// refracts what is behind it with the sourced shockwave distortion normal,
// scrolling upward, faded at its edges and top. VfxManager.hazes caps how
// many draw (the nearest).
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform sampler2D distort_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform float strength = 0.012;
uniform float rise = 0.35;

void vertex() {
	// Upright billboard: faces the camera about the world up axis.
	vec3 up = normalize(MODEL_MATRIX[1].xyz);
	vec3 to_cam = INV_VIEW_MATRIX[3].xyz - MODEL_MATRIX[3].xyz;
	vec3 side = normalize(cross(up, to_cam));
	vec3 world = MODEL_MATRIX[3].xyz + side * VERTEX.x * length(MODEL_MATRIX[0].xyz) + up * VERTEX.y * length(MODEL_MATRIX[1].xyz);
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(world, 1.0);
}

void fragment() {
	vec2 n = texture(distort_tex, UV * vec2(1.0, 0.6) + vec2(0.0, TIME * rise)).xy * 2.0 - 1.0;
	float mask = smoothstep(0.5, 0.15, abs(UV.x - 0.5)) * smoothstep(0.0, 0.25, UV.y) * smoothstep(1.0, 0.55, UV.y);
	ALBEDO = textureLod(screen_tex, SCREEN_UV + n * strength * mask, 0.0).rgb;
	ALPHA = mask;
}

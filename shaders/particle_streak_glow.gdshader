shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

// Glowing streaks (sparks, shrapnel, embers; spec v2.3 7.3): like
// particle_streak, a quad the emitter aligns along the velocity, its frame
// of the sourced sheet picked from the animation offset (INSTANCE_CUSTOM.z),
// drawn additive and unlit, `energy` times brighter than white, and never
// thinner than a pixel: a far one gets dimmer, not lost. COLOR (the ramp) is
// sRGB.

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap;
uniform ivec2 frames = ivec2(1, 1);
uniform float energy = 1.0;
uniform float in_front = 1.0;  // the cabin's own: Cockpit.IN_FRONT

void vertex() {
	float n = float(frames.x * frames.y);
	float f = clamp(floor(INSTANCE_CUSTOM.z * n), 0.0, n - 1.0);
	UV = (UV + vec2(mod(f, float(frames.x)), floor(f / float(frames.x)))) / vec2(frames);
	float pixel = distance(CAMERA_POSITION_WORLD, MODEL_MATRIX[3].xyz) / (PROJECTION_MATRIX[1][1] * VIEWPORT_SIZE.y);
	float thin = max(pixel / max(abs(VERTEX.x) * length(MODEL_MATRIX[0].xyz), 0.0001), 1.0);
	VERTEX.x *= thin;
	COLOR.a /= sqrt(thin);
	Z_CLIP_SCALE = in_front;
	COLOR.rgb = mix(pow((COLOR.rgb + vec3(0.055)) / 1.055, vec3(2.4)), COLOR.rgb / 12.92, lessThan(COLOR.rgb, vec3(0.04045)));
}

void fragment() {
	vec4 t = texture(albedo_tex, UV);
	ALBEDO = t.rgb * COLOR.rgb * COLOR.a * t.a * energy;
}

shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_opaque, shadows_disabled;

// Velocity-stretched droplets (spec v2.2 3.2): the emitter aligns each
// particle's Y to its velocity and Z to the camera
// (TRANSFORM_ALIGN_Z_BILLBOARD_Y_TO_VELOCITY), so this draws a tall quad
// without a billboard. A StandardMaterial3D only picks atlas frames for
// billboard particles; here each particle keeps the frame its random
// animation offset (INSTANCE_CUSTOM.z) points at. Lit with the sprite's
// normal map and some light through it (blood is translucent); COLOR (the
// fluid ramp) is sRGB.

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap;
uniform ivec2 frames = ivec2(4, 4);
uniform float roughness = 0.3;
uniform float specular = 0.5;
uniform float scissor = 0.4;

void vertex() {
	float n = float(frames.x * frames.y);
	float f = clamp(floor(INSTANCE_CUSTOM.z * n), 0.0, n - 1.0);
	UV = (UV + vec2(mod(f, float(frames.x)), floor(f / float(frames.x)))) / vec2(frames);
	COLOR.rgb = mix(pow((COLOR.rgb + vec3(0.055)) / 1.055, vec3(2.4)), COLOR.rgb / 12.92, lessThan(COLOR.rgb, vec3(0.04045)));
}

void fragment() {
	vec4 t = texture(albedo_tex, UV);
	ALBEDO = t.rgb * COLOR.rgb;
	ALPHA = t.a * COLOR.a;
	ALPHA_SCISSOR_THRESHOLD = scissor;
	NORMAL_MAP = texture(normal_tex, UV).rgb;
	BACKLIGHT = ALBEDO * 0.8;
	ROUGHNESS = roughness;
	SPECULAR = specular;
}

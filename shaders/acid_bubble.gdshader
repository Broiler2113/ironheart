shader_type spatial;
render_mode depth_draw_never, shadows_disabled, specular_schlick_ggx;
// A bubble in an acid pool (AcidPool): it swells out of the liquid, stretches
// thin and bursts, each in its own time (INSTANCE_CUSTOM: when, how fast, and
// where in the pool's drawing: only where that is wet).

uniform vec4 tint : source_color;
uniform sampler2D drawing : source_color;
uniform float there = 1.0;  // how much of the pool there is

varying flat float burst;

void vertex() {
	float t = fract(TIME * mix(0.3, 0.8, INSTANCE_CUSTOM.y) + INSTANCE_CUSTOM.x);
	float swell = smoothstep(0.0, 0.8, t);
	burst = smoothstep(0.84, 0.92, t);
	VERTEX *= vec3(1.0, mix(0.3, 1.0, swell), 1.0) * swell * (1.0 + 0.3 * burst) * there * step(burst, 0.99) * step(0.9, textureLod(drawing, INSTANCE_CUSTOM.zw, 2.0).a);
}

void fragment() {
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.0);
	ALBEDO = tint.rgb * mix(0.9, 2.0, rim);
	ALPHA = mix(0.6, 0.95, rim) * (1.0 - burst);
	ROUGHNESS = 0.05;
	SPECULAR = 0.6;
}

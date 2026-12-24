shader_type canvas_item;
render_mode blend_premul_alpha, unshaded;

// The glass HUD (spec v2.1 1.3): the GlassHudViewport's canvas lies on the
// window's plane and is seen through the pilot's camera. It goes over the
// finished picture (PostFx), so the upscaler and the pixel filter leave it
// sharp, and only where there is glass: none on the metal between the panes or
// on the console screens before them. A dark halo keeps it readable on the sky.
// Cracks, sensor damage, EMP and power loss distort, dim or blank it, and a
// shattered pane shows none of it.

#include "res://shaders/console_quads.gdshaderinc"

uniform sampler2D hud_tex : filter_linear, repeat_disable; // premultiplied
uniform mat3 to_canvas; // screen UV to canvas UV (homogeneous)
uniform vec2 px = vec2(0.0005); // one canvas pixel in canvas UV
uniform vec4 panes[8]; // the clear glass, two boxes a pane: canvas UV corners (left, top, right, bottom)
uniform vec4 pane_damage = vec4(0.0); // 0..1 per pane, 2 when shattered
uniform float brightness = 1.0;
uniform float contrast = 1.0;
uniform float degradation = 0.0;
uniform float emp = 0.0;
uniform float power_dim = 1.0;
uniform float crack_amount = 0.0;
uniform float reduced_flicker = 0.0;
uniform float halo = 0.6;

const vec2 AROUND[8] = { vec2(1.0, 0.0), vec2(0.7, 0.7), vec2(0.0, 1.0), vec2(-0.7, 0.7),
	vec2(-1.0, 0.0), vec2(-0.7, -0.7), vec2(0.0, -1.0), vec2(0.7, -0.7) };

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	vec3 q = to_canvas * vec3(SCREEN_UV, 1.0);
	vec2 at = q.xy / q.z;
	if (q.z <= 0.0 || at != clamp(at, vec2(0.0), vec2(1.0)) || on_console(SCREEN_UV)) {
		discard;
	}
	float crack = crack_amount;
	bool on_glass = false;
	for (int i = 0; i < 8; i++) {
		if (pane_damage[i / 2] <= 1.0 && all(greaterThan(at, panes[i].xy)) && all(lessThan(at, panes[i].zw))) {
			on_glass = true;
			crack = max(crack, pane_damage[i / 2]);
		}
	}
	if (!on_glass) {
		discard;
	}
	vec2 uv = at;
	float g = clamp(degradation + emp, 0.0, 1.0);
	float calm = mix(1.0, 0.15, reduced_flicker);
	// Cracks refract the lines behind them.
	if (crack > 0.01) {
		vec2 cell = floor(at / (px * 45.0));
		uv += (vec2(hash(cell + 3.1), hash(cell + 7.7)) - 0.5) * 22.0 * px * crack;
	}
	// Sensor damage and EMP tear it in bands.
	if (g > 0.01) {
		float row = floor(uv.y * 42.0);
		float band = step(0.97 - g * 0.16, hash(vec2(row, floor(TIME * 10.0 * calm))));
		uv.x += band * (hash(vec2(floor(TIME * 24.0 * calm), row)) - 0.5) * 0.05 * g * calm;
	}
	vec4 c = texture(hud_tex, uv);
	if (g > 0.01) {
		vec2 split = vec2(0.004 * g * calm, 0.0);
		c.r = texture(hud_tex, uv + split).r;
		c.b = texture(hud_tex, uv - split).b;
	}
	float dark = c.a;
	for (int i = 0; i < 8; i++) {
		dark = max(dark, texture(hud_tex, uv + AROUND[i] * px * 2.2).a);
	}
	vec3 col = max((c.rgb - 0.5 * c.a) * max(contrast, 0.5) + 0.5 * c.a, vec3(0.0)) * brightness;
	float flicker = 1.0 - g * 0.45 * calm * step(0.7, hash(vec2(floor(TIME * 16.0), 1.0)));
	// Short of power it fades, but its warnings stay readable.
	float lit = clamp(mix(0.5, 1.0, power_dim) * flicker * (1.0 - emp * 0.85), 0.0, 1.0);
	COLOR = vec4(col, max(c.a, dark * halo)) * lit;
}

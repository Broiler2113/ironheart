shader_type spatial;
render_mode unshaded, blend_premul_alpha, cull_disabled, depth_draw_never, shadows_disabled;

// The energy shield (tools/derive_shield.py: triangular plates on a sphere of
// radius 1, -Z ahead). The plates fly in from the middle outwards; a hit makes
// those round it flare and recoil, and its wave runs over the others. What a
// plate does is worked out once for all its corners, from its normal.
uniform vec3 tint : source_color = vec3(0.10, 0.50, 1.0);
uniform float strength = 1.0;  // the charge left, 0-1
uniform float up = 1.0;  // 0 away, 1 every plate in place
uniform float arc_cos = 0.34;
uniform vec4 hits[6];  // where it was hit, and how many seconds ago

varying flat vec4 plate;  // how far it is in place, how lit, its own number, how near the shield's end

void vertex() {
	vec3 to = NORMAL;
	float own = UV.y;
	float front = -to.z;
	float here = clamp((up * 1.6 - (1.0 - front) * 1.2 - 0.3 * own) / 0.3, 0.0, 1.0) * step(arc_cos, front);
	float lit = 0.0;
	for (int i = 0; i < 6; i++) {
		float age = hits[i].w;
		float away = acos(clamp(dot(to, hits[i].xyz), -1.0, 1.0));
		float ring = (away - 0.08 - age * 2.0) / (0.06 + age * 0.1);
		lit += 2.2 * exp(-away * away * 90.0 - age * 6.0) + (0.25 + 0.75 * own) * exp(-ring * ring - age * 4.5);
	}
	plate = vec4(here, lit, own, 1.0 - smoothstep(arc_cos, arc_cos + 0.3, front));
	vec3 middle = to * dot(VERTEX, to);
	vec3 arm = VERTEX - middle;
	float turn = (1.0 - here) * (2.0 + 3.0 * own);
	arm = arm * cos(turn) + to * dot(arm, normalize(cross(to, vec3(0.3, 1.0, 0.2)))) * sin(turn);
	VERTEX = here > 0.0 ? middle * (1.0 + 0.25 * (1.0 - here) * own - 0.035 * min(lit, 2.0)) + arm * here * 0.97 : vec3(0.0);
}

void fragment() {
	float px = fwidth(UV.x);
	float line = 1.0 - smoothstep(px * 0.6, px * 2.0, UV.x);
	float edge = pow(1.0 - UV.x, 4.0);
	float graze = pow(1.0 - abs(dot(NORMAL, VIEW)), 2.0);
	float lit = plate.y;
	float shimmer = 0.5 + 0.5 * sin(TIME * (0.6 + 1.6 * plate.z) + plate.z * 60.0);
	float coming = 1.0 - plate.x;
	float calm = (0.03 + 0.09 * shimmer * plate.z) + 0.2 * edge * (0.4 + 0.6 * shimmer) + 0.65 * line;
	calm *= 0.5 + 2.0 * plate.w + 1.2 * graze;
	calm += coming * (0.6 + 2.0 * edge);
	calm *= mix(0.4, 1.0, strength);
	float struck = lit * (0.5 + 1.6 * edge + 2.6 * line);
	vec3 hot = mix(tint, vec3(0.75, 0.93, 1.0), clamp(struck * 0.6, 0.0, 1.0));
	ALBEDO = tint * calm + hot * struck;
	// What it takes from behind: enough for its blue to stand against a bright sky.
	ALPHA = clamp(0.07 + 0.12 * plate.w + 0.35 * line + 0.10 * edge + 0.22 * lit, 0.0, 0.6);
}

shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;

// Front-arc energy shield on a sphere around the torso (local -Z forward).
uniform vec4 tint : source_color = vec4(0.3, 0.75, 1.0, 1.0);
uniform float strength = 1.0;
uniform float flash = 0.0;
uniform float arc_cos = 0.34;
uniform vec3 hit_local = vec3(0.0, 0.0, -1.0);

varying vec3 local_pos;

void vertex() {
	local_pos = VERTEX;
}

void fragment() {
	vec3 n = normalize(local_pos);
	float front = dot(n, vec3(0.0, 0.0, -1.0));
	if (front < arc_cos) {
		discard;
	}
	float edge = smoothstep(arc_cos, arc_cos + 0.1, front);
	float rim = smoothstep(arc_cos, arc_cos + 0.015, front) * (1.0 - smoothstep(arc_cos + 0.015, arc_cos + 0.05, front));
	float fres = pow(1.0 - abs(dot(NORMAL, VIEW)), 2.0);
	vec2 g = abs(fract(UV * vec2(64.0, 32.0)) * 2.0 - 1.0);
	float grid = smoothstep(0.97, 1.0, max(g.x, g.y));
	float scan = 0.5 + 0.5 * sin(TIME * 3.0 + local_pos.y * 0.8);
	float hit = flash * smoothstep(0.8, 1.0, dot(n, normalize(hit_local)));
	float a = ((0.03 + 0.25 * fres + 0.035 * grid * scan + 0.15 * flash + 1.2 * hit) * edge + 0.5 * rim) * strength;
	ALBEDO = tint.rgb * 2.0 + vec3(hit);
	ALPHA = clamp(a, 0.0, 1.0);
}

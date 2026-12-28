// The rooms behind the windows (spec v2.8 6). rooms_look holds a picture of
// every room of tools/furnish.py through its open side, and in alpha how deep it
// is; the ray through the pane is followed into that relief. In each a flat
// person (people_look, tools/derive_civilian.py) who sits, stands or walks and,
// once the building is hit, runs to and fro, waves at the window or is gone.
// INSTANCE_CUSTOM.a of a wall (Building.room_of): -1 - (picture + 128 who + 1024 how
// far the window is open, in eighths).

uniform sampler2DArray rooms_look : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2DArray people_look : filter_linear_mipmap, repeat_disable;
instance uniform vec2 rooms : instance_index(8) = vec2(1.0, 1.0e9);  // a storey against the kit's 3 m; when the building was first hit (GameState.shader_time)
#ifndef CLOCK
global uniform float ambient_time;
#endif

const float FRONT = 2.2;  // m from the cell's middle to the opening
const float STOREY = -0.9;  // where its floor lies
const float CLEAR = 2.4;  // from there to the ceiling
const float EYE = 4.6;  // tools/furnish.py: how far off the pictures' camera stood, and how deep alpha 1 is
const float RELIEF = 90.0;  // m: farther off, a room is a box with its picture on it
// Who sits: x (m, to the right as one looks in), how deep, which way (offices, meeting rooms, living rooms).
const vec3 SEATS[12] = {vec3(-1.15, 1.2, -1.0), vec3(-1.15, 1.7, -1.0), vec3(-1.15, 1.0, -1.0), vec3(-1.15, 1.1, -1.0),
	vec3(-1.65, 2.0, 1.0), vec3(0.95, 1.6, -1.0), vec3(1.75, 2.0, -1.0), vec3(-1.85, 1.6, 1.0),
	vec3(1.9, 2.0, -1.0), vec3(1.8, 1.6, -1.0), vec3(-1.9, 2.5, 1.0), vec3(-1.9, 2.2, 1.0)};

varying vec3 spot;  // on the pane, and the eye, in the cell's own space
varying vec3 eye;
varying flat vec3 face;
varying flat vec4 inside;  // picture, who, how far open, a hash

float own_hash(float n) {
	return fract(sin(n * 91.17) * 43758.5453);
}

vec4 behind(float code, float seed) {
	float c = max(-code - 1.0, 0.0);
	return vec4(mod(c, 128.0), mod(floor(c / 128.0), 8.0), floor(c / 1024.0) / 8.0, seed);
}

// For vertex(), before anything moves.
#define LOOK_IN(seed) spot = VERTEX; eye = (CAMERA_POSITION_WORLD - MODEL_MATRIX[3].xyz) * mat3(MODEL_MATRIX); face = abs(NORMAL.x) > abs(NORMAL.z) ? vec3(sign(NORMAL.x), 0.0, 0.0) : vec3(0.0, 0.0, sign(NORMAL.z)); inside = behind(INSTANCE_CUSTOM.a, seed)

vec4 seen(vec2 from, vec2 way, float z, float lod) {
	vec2 q = (from + way * z) * EYE / (EYE + z);
	return textureLod(rooms_look, vec3(0.5 + q.x, 0.5 - q.y, inside.x), lod);
}

// Where who (1 sits, 2 stands, 3 walks; +4: comes to the window) is: x, how deep, which way it looks, its picture.
vec4 stands(float now) {
	float a = own_hash(inside.w + 0.13);
	float b = own_hash(inside.w + 0.37);
	float who = mod(inside.y, 4.0);
	float since = now - rooms.y - 3.0 * a;
	if (since > 0.0) {
		float ran = since * 3.4 + 9.0 * b;
		float lap = mod(ran, 7.2);
		vec4 runs = vec4(abs(lap - 3.6) - 1.8, 0.7 + 2.4 * b, lap < 3.6 ? -1.0 : 1.0, 8.0 + floor(fract(ran / 2.6) * 4.0));
		if (since < 1.5 + 3.0 * b) {
			return runs;
		}
		if (inside.y >= 4.0) {
			return vec4(0.35 * (a - 0.5), 0.35, 1.0, inside.z > 0.0 ? 0.0 : 2.0 + step(0.5, fract(since * 1.7 + b)));
		}
		return since < 5.0 + 9.0 * a ? runs : vec4(0.0, 0.0, 0.0, -1.0);  // out of the door
	}
	if (who == 1.0) {
		vec3 s = SEATS[int(inside.x / 8.0) * 4 + int(mod(inside.x, 4.0))];
		return vec4(s, 1.0);
	}
	if (who == 2.0) {
		return vec4(2.6 * (a - 0.5), 0.9 + 1.8 * b, a > 0.5 ? 1.0 : -1.0, 0.0);
	}
	float went = now * 1.2 + 40.0 * a;
	float lap = mod(went, 7.2);
	return vec4(abs(lap - 3.6) - 1.8, 0.8 + 2.0 * b, lap < 3.6 ? -1.0 : 1.0, 4.0 + floor(fract(went / 1.5) * 4.0));
}

// What is seen through the pane, and in a how deep it lies (m).
vec4 room(float far) {
	vec3 v = spot - eye;
	vec3 right = vec3(face.z, 0.0, -face.x);  // as one looks in
	float ahead = max(-dot(v, face), 0.02);
	vec2 way = vec2(dot(v, right), v.y) / ahead;
	way /= 1.0 + 0.55 * max(length(way) - 0.35, 0.0);  // steeper than the pictures bear: a little less so
	way /= vec2(5.0, CLEAR * rooms.x);
	vec2 from = vec2(dot(spot, right) / 5.0, (spot.y / rooms.x - STOREY) / CLEAR - 0.5) + way * (dot(spot, face) - FRONT);
	if (from.y < -0.5) {
		return vec4(vec3(0.03), 0.1);  // the floor's edge
	}
	from = clamp(from, vec2(-0.488, -0.499), vec2(0.488, 0.499));
	vec2 wall = (vec2(0.488, 0.5) * sign(way) - from) / (way + vec2(1.0e-5) * sign(way + 1.0e-6));
	float end = clamp(min(min(wall.x, wall.y), 4.54), 0.0, 4.54);
	float lod = max(log2(max(length(dFdx(from)), length(dFdy(from))) * 420.0), 0.0);
	float z = end;
	if (far < RELIEF) {
		float was = 0.0;
		for (int i = 1; i <= 14; i++) {
			float at = end * float(i) / 14.0;
			if (at >= seen(from, way, at, lod).a * EYE) {
				z = at;
				for (int k = 0; k < 4; k++) {
					float mid = (was + z) * 0.5;
					if (mid >= seen(from, way, mid, lod).a * EYE) {
						z = mid;
					} else {
						was = mid;
					}
				}
				break;
			}
			was = at;
		}
	}
	vec4 c = vec4(seen(from, way, z, lod).rgb, z);
	if (inside.y > 0.0 && far < 260.0) {
		vec4 p = stands(ambient_time);
		if (p.w >= 0.0 && p.y < z + 0.05) {
			vec2 at = (from + way * p.y) * vec2(5.0, CLEAR * rooms.x);
			vec2 uv = vec2((at.x - p.x) * p.z / 1.8 + 0.5, 1.0 - (at.y + 0.5 * CLEAR * rooms.x + 0.05) / 2.4);
			vec4 s = uv == clamp(uv, 0.0, 1.0) ? textureLod(people_look, vec3(uv, p.w), max(lod - 1.0, 0.0)) : vec4(0.0);
			float h = own_hash(inside.w + 0.71);
			vec3 top = 0.5 + 0.5 * cos(6.28 * (own_hash(inside.w + 0.53) + vec3(0.0, 0.33, 0.67)));
			vec3 worn = s.r * mix(vec3(0.95, 0.68, 0.52), vec3(0.32, 0.2, 0.14), h * h) + s.g * mix(vec3(0.75), top, 0.45) + s.b * mix(vec3(0.12, 0.14, 0.2), vec3(0.4, 0.36, 0.3), h);
			c = mix(c, vec4(worn * 1.6 + 0.01, p.y), smoothstep(0.3, 0.6, s.a));
		}
	}
	return c;
}

// A room by the light that falls in through its window, and by its own lamp.
void light_room(vec4 c, float lamp, out vec3 albedo, out vec3 glow) {
	albedo = c.rgb * mix(0.55, 0.12, smoothstep(0.0, 3.6, c.a));
	float warm = own_hash(inside.w + 0.91);
	glow = c.rgb * lamp * mix(vec3(1.0, 0.72, 0.42), vec3(0.86, 0.93, 1.0), step(0.55, warm)) * (0.75 + 0.5 * own_hash(inside.w + 0.29));
}

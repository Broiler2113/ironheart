// The rooms behind the windows (spec v2.8 6). rooms_look holds a picture of
// every room of tools/furnish.py through its open side, and in alpha how deep it
// is; rooms_plan the same from above, and how high. The ray through the pane goes
// on until it is both behind the one and below the other: there something
// stands. What that hid of the walls is in rooms_bare. In each a flat
// person (people_look, tools/derive_civilian.py) who sits, stands or walks and,
// once the building is hit, runs to and fro, waves at the window or is gone.
// INSTANCE_CUSTOM.a of a wall (Building.room_of): -1 - (picture + 128 who + 1024 how
// far the window is open, in eighths, + 16384 what they wear, a row of
// AmbientLife.styles: whoever climbs out looks as he did behind the pane).

uniform sampler2DArray rooms_look : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2DArray rooms_bare : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2DArray rooms_plan : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D styles : source_color, filter_nearest, repeat_disable;
uniform sampler2DArray people_look : filter_linear_mipmap, repeat_disable;
instance uniform vec2 rooms : instance_index(8) = vec2(1.0, 1.0e9);  // a storey against the kit's 3 m; when the building was first hit (GameState.shader_time)
#ifndef CLOCK
global uniform float ambient_time;
#endif

const float FRONT = 2.2;  // m from the cell's middle to the opening
const float STOREY = -0.9;  // where its floor lies
const float CLEAR = 2.4;  // from there to the ceiling
const float EYE = 4.6;  // tools/furnish.py: how far off the pictures' camera stood, and how deep alpha 1 is
const float PLAN = 4.531;  // m it reaches in from the window
const float EMPTY = 80.0;  // Building.EMPTY
const float RELIEF = 90.0;  // m: farther off, a room is a box with its picture on it
// Who sits: x (m, to the right as one looks in), how deep, which way (offices, meeting rooms, living rooms).
const vec3 SEATS[12] = {vec3(-1.15, 1.2, -1.0), vec3(-1.15, 1.7, -1.0), vec3(-1.15, 1.0, -1.0), vec3(-1.15, 1.1, -1.0),
	vec3(-1.65, 2.0, 1.0), vec3(0.95, 1.6, -1.0), vec3(1.75, 2.0, -1.0), vec3(-1.85, 1.6, 1.0),
	vec3(1.9, 2.0, -1.0), vec3(1.8, 1.6, -1.0), vec3(-1.9, 2.5, 1.0), vec3(-1.9, 2.2, 1.0)};

varying vec3 spot;  // on the pane, and the eye, in the cell's own space
varying vec3 eye;
varying flat vec3 face;
varying flat vec4 inside;  // picture, who, how far open, the pane's seed
varying flat float wears;

float own_hash(float n) {
	return fract(sin(n * 91.17) * 43758.5453);
}

vec4 behind(float code, float seed) {
	float c = max(-code - 1.0, 0.0);
	return vec4(mod(c, 128.0), mod(floor(c / 128.0), 8.0), mod(floor(c / 1024.0), 16.0) / 8.0, seed);
}

// The lamp of the room behind the pane of `seed`: 1 - `chance` and more is on; room_wreck.gdshader has the same number (Building._lamp).
float lamp_of(float seed) {
	return fract(seed * 97.0);
}

vec3 lamp_colour(float t) {
	float b = fract(t * 13.0);
	return mix(vec3(1.0, 0.72, 0.42), vec3(0.86, 0.93, 1.0), step(0.55, fract(t * 7.0))) * (0.25 + b * b);
}

// For vertex(), before anything moves.
#define LOOK_IN(seed) spot = VERTEX; eye = (CAMERA_POSITION_WORLD - MODEL_MATRIX[3].xyz) * mat3(MODEL_MATRIX); face = abs(NORMAL.x) > abs(NORMAL.z) ? vec3(sign(NORMAL.x), 0.0, 0.0) : vec3(0.0, 0.0, sign(NORMAL.z)); inside = behind(INSTANCE_CUSTOM.a, seed); wears = floor(max(-INSTANCE_CUSTOM.a - 1.0, 0.0) / 16384.0)

// Of the look: what is seen from the front at `p` (x and up across the opening, z m in), a how deep it lies there.
vec4 seen(vec3 p, float lod) {
	vec2 q = p.xy * EYE / (EYE + p.z);
	return textureLod(rooms_look, vec3(0.5 + q.x, 0.5 - q.y, inside.x), lod);
}

// How high (up as in `p`) things reach there; what comes near the ceiling meets it.
float tall(vec3 p, float lod) {
	float a = textureLod(rooms_plan, vec3(0.5 + p.x, p.z / PLAN, inside.x), max(lod - 2.0, 0.0)).a;
	return a > 0.75 ? 1.0 : a - 0.49;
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
		if (inside.y >= 4.0 && since < EMPTY * (0.4 + 0.5 * b)) {
			return vec4(0.35 * (a - 0.5), 0.35, 1.0, inside.z > 0.0 ? 0.0 : 2.0 + step(0.5, fract(since * 1.7 + b)));
		}
		return since < (inside.y >= 4.0 ? EMPTY * (0.4 + 0.5 * b) + 3.0 : 5.0 + 9.0 * a) ? runs : vec4(0.0, 0.0, 0.0, -1.0);  // out of the door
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
	way /= vec2(5.0, CLEAR * rooms.x);
	vec2 from = vec2(dot(spot, right) / 5.0, (spot.y / rooms.x - STOREY) / CLEAR - 0.5) + way * (dot(spot, face) - FRONT);
	vec2 dx = dFdx(from);  // before any pixel goes its own way
	vec2 dy = dFdy(from);
	vec2 wx = dFdx(way);
	vec2 wy = dFdy(way);
	if (from.y < -0.5) {
		return vec4(vec3(0.0), 0.1);  // the floor's edge: no lamp reaches it
	}
	from = clamp(from, vec2(-0.488, -0.499), vec2(0.488, 0.499));
	vec2 wall = (vec2(0.488, 0.5) * sign(way) - from) / (way + vec2(1.0e-5) * sign(way + 1.0e-6));
	float end = clamp(min(min(wall.x, wall.y), 4.54), 0.0, 4.54);
	float lod = max(log2(max(length(dx), length(dy)) * 420.0), 0.0);
	vec3 to = vec3(way, 1.0);
	float z = end;
	int on = 0;  // walls, floor and ceiling; 1 the front or a side of something, 2 its top
	if (far < RELIEF) {
		float pace = end / 28.0;
		vec3 was = vec3(from, 0.0);
		for (int i = 1; i <= 28; i++) {
			vec3 p = vec3(from, 0.0) + to * pace * float(i);
			float top = tall(p, lod);
			if (p.y < top) {
				float low = was.z;
				if (was.y > top - 0.01) {  // heights waver by a hair
					low = mix(was.z, p.z, clamp((was.y - top) / (was.y - p.y), 0.0, 1.0));
				}
				vec3 land = vec3(from, 0.0) + to * low;  // from above; from the front there is nothing where the height only fades from one thing to the next
				if (was.y > top - 0.01 && abs(top + 0.46) > 0.02 && tall(land, lod) > top - 0.03 && low > seen(land, lod).a * EYE - 0.3) {
					z = low;
					on = 2;
					break;
				}
				if (p.z > seen(p, lod).a * EYE + 0.05) {
					z = p.z;
					for (int k = 0; k < 5; k++) {
						vec3 mid = vec3(from, 0.0) + to * (low + z) * 0.5;
						if (mid.y < tall(mid, lod) && mid.z > seen(mid, lod).a * EYE + 0.05) {
							z = mid.z;
						} else {
							low = mid.z;
						}
					}
					on = 1;
					break;
				}
			}
			was = p;
		}
	}
	float near = EYE / (EYE + z);
	vec3 hit = vec3(from + way * z, z);
	vec2 q = hit.xy * near;
	vec2 across = dx + wx * z;
	vec2 along = dy + wy * z;
	vec4 c = vec4(textureGrad(rooms_look, vec3(0.5 + q.x, 0.5 - q.y, inside.x), across * near, along * near).rgb, z);
	if (on == 2) {
		vec2 go = -vec2(across.y, along.y) / min(way.y, -0.02);  // on a level top, how far the next pixels' rays go
		vec4 s = textureGrad(rooms_plan, vec3(0.5 + hit.x, z / PLAN, inside.x), vec2(across.x + way.x * go.x, go.x / PLAN), vec2(along.x + way.x * go.y, go.y / PLAN));
		on = abs(s.a - 0.49 - hit.y) < 0.04 ? 3 : 0;  // else something higher beside it has run into the colour
		c.rgb = on == 3 ? s.rgb : c.rgb;
	}
	if (on == 0 && far < RELIEF && seen(hit, lod).a * EYE < z - 0.2) {
		c.rgb = textureGrad(rooms_bare, vec3(0.5 + q.x, 0.5 - q.y, inside.x), across * near, along * near).rgb;  // something stands before it, but not from here
	}
	if (inside.y > 0.0 && far < 260.0) {
		vec4 p = stands(ambient_time);
		if (p.w >= 0.0 && p.y < z + 0.05) {
			vec2 at = (from + way * p.y) * vec2(5.0, CLEAR * rooms.x);
			vec2 uv = vec2((at.x - p.x) * p.z / 1.8 + 0.5, 1.0 - (at.y + 0.5 * CLEAR * rooms.x + 0.05) / 2.4);
			vec4 s = uv == clamp(uv, 0.0, 1.0) ? textureLod(people_look, vec3(uv, p.w), max(lod - 1.0, 0.0)) : vec4(0.0);
			int row = int(wears);
			vec3 worn = s.r * texelFetch(styles, ivec2(0, row), 0).rgb + s.g * texelFetch(styles, ivec2(3, row), 0).rgb + s.b * texelFetch(styles, ivec2(4, row), 0).rgb;
			c = mix(c, vec4(worn * 1.6 + 0.01, p.y), smoothstep(0.3, 0.6, s.a));
		}
	}
	return c;
}

// A room by the light that falls in through its window, and by its own lamp.
void light_room(vec4 c, float lamp, out vec3 albedo, out vec3 glow) {
	albedo = c.rgb * mix(0.34, 0.06, smoothstep(0.0, 3.6, c.a));
	glow = c.rgb * lamp * lamp_colour(lamp_of(inside.w)) * (1.15 - 0.11 * (c.a - 2.3) * (c.a - 2.3));  // the lamp hangs in the middle
}

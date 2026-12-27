// Spec v2.3 4.4: the cars and people of the streets (AmbientSim), wrecks and
// the dead among them (StreetRemains). An instance's 12 floats are no
// transform but the leg it is on (AmbientSim.row), row by row:
//   yaw, how far off that it is at first, look, x
//   velocity x, velocity z, when it began, y
//   velocity before x, z, shape, z
// so these shaders skip the vertex transform and place the model themselves.
global uniform float ambient_now;
global uniform float ambient_time;

const float EASE = 0.9;
const float SLIDE = 1.5;
const float FLUNG = 0.55;

struct Leg {
	float yaw;
	float off;
	float look;
	float shape;
	vec2 vel;
	vec2 before;
	float t;  // s since it began
	vec3 at;
};

// `time`: TIME. The engine asks for every vertex as it was a frame ago too,
// for its motion vectors: TIME is that much behind then.
float ambient_clock(float time) {
	return ambient_now - clamp(ambient_time - time, 0.0, 0.1);
}

Leg ambient_leg(mat4 m, float time) {
	Leg l;
	l.yaw = m[0].x;
	l.off = m[1].x;
	l.look = m[2].x;
	l.vel = vec2(m[0].y, m[1].y);
	l.t = ambient_clock(time) - m[2].y;
	l.before = vec2(m[0].z, m[1].z);
	l.shape = m[2].z;
	l.at = m[3].xyz;
	return l;
}

vec3 ambient_turn(vec3 v, float yaw) {
	float c = cos(yaw);
	float s = sin(yaw);
	return vec3(c * v.x + s * v.z, v.y, c * v.z - s * v.x);
}

// Where a car is on its leg and (w) its yaw: it takes up its velocity and
// heading over EASE s, or slides and spins SLIDE s once it is wrecked (shape
// from 2 on; AmbientSim.spot and _yaw). A leg may be drawn just before it begins.
vec4 ambient_car(Leg l) {
	float ease = l.shape < 2.0 ? EASE : SLIDE;
	float rest = 1.0 - clamp(l.t / ease, 0.0, 1.0);
	vec2 go = l.t < 0.0 ? l.before * l.t : l.vel * l.t + (l.before - l.vel) * (1.0 - rest * rest * rest) * ease / 3.0;
	return vec4(l.at + vec3(go.x, 0.0, go.y), l.yaw + l.off * (l.shape < 2.0 ? smoothstep(0.0, 1.0, rest) : rest * rest * rest));
}

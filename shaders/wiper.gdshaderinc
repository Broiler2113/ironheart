// The windshield's wipers: where they stand and how far they reach
// (GlassFilm.Pane has the same sums). A window has one arm at each lower corner,
// mirrored; a side pane only the one next to the window. An arm lies along the
// lower edge and swings up to its own side. All lengths in pane heights.

const float WIPER_UNDER = 0.08;  // its axle, below the glass

bool wiper_has(float arms, int i) {  // arms: 1 the left one, 2 the right one, 3 both
	return ((int(arms + 0.5) >> i) & 1) == 1;
}

float wiper_side(float aspect, float arms) {  // its axle, from its side of the pane
	return aspect * (arms > 2.5 ? 0.12 : 0.06);
}

float wiper_reach(float aspect, float arms) {
	return length(vec2((arms > 2.5 ? aspect * 0.5 : aspect) - wiper_side(aspect, arms), 1.02));
}

float wiper_most(float aspect, float arms) {  // the angle at which its tip is at its side
	return acos(-wiper_side(aspect, arms) / wiper_reach(aspect, arms));
}

// How far round (0 along the lower edge, 1 up at its side) and how far out.
vec2 wiper_polar(vec2 uv, float aspect, float arms, int i) {
	vec2 q = vec2((i == 1 ? 1.0 - uv.x : uv.x) * aspect - wiper_side(aspect, arms), 1.0 + WIPER_UNDER - uv.y);
	return vec2(atan(q.y, q.x) / wiper_most(aspect, arms), length(q));
}

vec2 wiper_at(vec2 polar, float aspect, float arms, int i) {
	float a = polar.x * wiper_most(aspect, arms);
	float x = (cos(a) * polar.y + wiper_side(aspect, arms)) / aspect;
	return vec2(i == 1 ? 1.0 - x : x, 1.0 + WIPER_UNDER - sin(a) * polar.y);
}

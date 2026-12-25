// Blood as it is drawn (tools/fetch_blood.py), the same on the glass, on the
// mech's armor and in the air: distance fields with the edge at 0.5.

uniform sampler2D splat_tex : hint_default_black, filter_linear_mipmap;  // 4x4 splats that all flew up: straight on, at a slant, flat, single drops
uniform sampler2D run_tex : hint_default_black, filter_linear_mipmap;  // four drips side by side

// How far the fields go over a pixel (`px`: how much of a cell it covers).
float blood_edge(float px) {
	return clamp(px * 4.0, 0.02, 0.3);
}

// Splat `cell`, `e` from its middle (in cells, y down).
float splat_at(float cell, vec2 e, float px) {
	if (max(abs(e.x), abs(e.y)) > 0.49) {
		return 0.0;
	}
	return textureLod(splat_tex, (vec2(mod(cell, 4.0), floor(cell * 0.25)) + e + 0.5) * 0.25, log2(max(px * 256.0, 1.0))).r;
}

// Drip `lane`, `len` long and 2 x `wide` across, `r` below its thin top: the
// round end goes first and only the stem stretches.
float drip_at(float lane, vec2 r, float len, float wide, float px) {
	if (len < 0.02 || abs(r.x) > wide || r.y < 0.0 || r.y > len + 0.2 * wide) {
		return 0.0;
	}
	float up = len - r.y;  // a drip's cell is twice as long as wide
	float at = up < wide ? 0.84 - up / (4.0 * wide) : mix(0.15, 0.59, r.y / (len - wide));
	return textureLod(run_tex, vec2((lane + 0.5 + r.x / (2.0 * wide)) * 0.25, at), log2(max(px / wide * 64.0, 1.0))).r;
}

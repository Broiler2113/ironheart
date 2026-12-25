shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, skip_vertex_transform, fog_disabled, shadows_disabled;
// The streak a tracer or a beam draws in the air (EffectLibrary.glow): a quad
// along its path (the instance's Z axis, towards its tail, as many times as
// long as that axis, as wide as its X axis) turned to the camera, wearing a
// frame of a sourced sprite sheet. Its core is never thinner than a pixel and a
// half: seen end on a shot is a ball, far off a spark. VERTEX.xy is a corner
// (-1 to 1); INSTANCE_CUSTOM.w is how much dimmer than the others it burns.

global uniform vec2 street_light;  // how dark it is (0: day), the fog's density

uniform sampler2D sprite : source_color, filter_linear_mipmap, repeat_enable;
uniform vec4 frames = vec4(1.0, 0.0, 1.0, 0.0);  // frames across the sheet, the first of ours, how many, how many a second
uniform float rows = 1.0;  // of the sheet; ours are in the first
uniform vec3 color : source_color = vec3(1.0);
uniform float energy = 8.0;
uniform vec3 size = vec3(0.5, 1.0, 0.0);  // half its width and length (m), how far behind the shot it sits
uniform float core = 0.2;  // the lit share of the sprite's width
uniform float spin = 0.0;  // turns a second
uniform vec2 ends = vec2(0.0, 1.0);  // the part of the sprite's length it wears

varying flat float strength;

void vertex() {
	float len = length(MODEL_MATRIX[2].xyz);
	vec3 along = MODEL_MATRIX[2].xyz / len;
	vec3 at = MODEL_MATRIX[3].xyz + MODEL_MATRIX[2].xyz * size.z;
	vec3 to_eye = CAMERA_POSITION_WORLD - at;
	float far = length(to_eye);
	to_eye /= far;
	vec3 side = cross(along, to_eye);
	float across = length(side);
	side = across > 0.02 ? side / across : INV_VIEW_MATRIX[0].xyz;
	vec3 up = cross(to_eye, side);
	float thin = 1.5 * far / (PROJECTION_MATRIX[1][1] * VIEWPORT_SIZE.y) / core;
	float own = size.x * length(MODEL_MATRIX[0].xyz);
	float wide = max(own, thin);
	strength = energy * (1.0 - INSTANCE_CUSTOM.w) * sqrt(own / wide) * exp(-far * street_light.y * 0.5);
	float a = TAU * spin * TIME;
	vec2 c = mat2(vec2(cos(a), sin(a)), vec2(-sin(a), cos(a))) * VERTEX.xy;
	vec3 p = at + side * c.x * wide + (up * wide + along * max(size.y * len - wide, 0.0)) * c.y;
	float n = frames.y + mod(floor(TIME * frames.w) + float(INSTANCE_ID) * 7.0, frames.z);
	UV = vec2((UV.x + n) / frames.x, mix(ends.x, ends.y, UV.y) / rows);
	VERTEX = (VIEW_MATRIX * vec4(p, 1.0)).xyz;
}

void fragment() {
	vec4 t = texture(sprite, UV);
	float lit = max(t.r, max(t.g, t.b)) * t.a;
	// Its middle burns out to white, as film does.
	ALBEDO = mix(color, vec3(1.0), smoothstep(0.6, 1.0, lit) * 0.6) * lit * lit * strength;
}

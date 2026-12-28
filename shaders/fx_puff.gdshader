shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, skip_vertex_transform, vertex_lighting, diffuse_lambert_wrap, specular_disabled;
// Smoke, fire, dust and burning gas (EffectLibrary.PUFFS): a card that wears
// filmed footage as data. The sheet's red is the smoke's own light and dark,
// its green how hot it is, its alpha how much it covers. The smoke takes the
// sun, the shadows and the lamps like anything else (once per corner, as if
// the card were a ball), and in the dark what a city's windows and streets
// throw up at it; what is hot shines by itself in the colour of its
// heat and covers what is behind it, so that flames that overlap stay flames
// and do not add up to white. Frames fade into one another. INSTANCE_CUSTOM is
// what the engine's particles get: x the turn (radians), y the share of its
// life gone, z where in the sheet it is. COLOR tints the smoke (sRGB). Every
// other one is mirrored (a shot by the sign of its turn: it changes places).

global uniform vec2 street_light;  // how dark it is (0: day), the fog's density
uniform sampler2D sheet : filter_linear_mipmap, repeat_disable;
uniform sampler2D depth : hint_depth_texture, filter_nearest, repeat_disable;
uniform vec2 frames = vec2(1.0);  // across, down
uniform int plays = 0;  // 0 once, 1 round and round, 2 a frame each for good
uniform int along = 0;  // 0 turns whole to the camera, 1 and 2 stand along the instance's Y or Z axis
uniform bool shot = false;  // worn by a shot in flight (EffectLibrary.SHOTS), not a particle
uniform float behind = 0.0;  // how far along its Z axis it sits (a shot's tail)
uniform vec3 glow = vec3(1.0, 0.42, 0.1);  // what the hottest part shines (linear) ...
uniform vec3 falloff = vec3(1.2, 2.4, 4.5);  // ... and how fast its red, green and blue go out as it cools
uniform float energy = 0.0;
uniform vec2 cool = vec2(0.0);  // the shares of its life between which its fire cools and dims out (0, 0: never)
uniform vec4 tint : source_color = vec4(1.0);
uniform vec2 near = vec2(2.0, 7.0);  // gone and whole at these distances from the eye (m)
uniform float soft = 1.5;  // fades into what it touches over so much (m), a big card over a third of itself

const vec3 CITY = vec3(0.42, 0.31, 0.22);

varying vec4 uvs;
varying flat float fades;
varying flat vec2 part;  // how far into the next frame, how much of its heat is left

void vertex() {
	float n = frames.x * frames.y;
	float f = plays == 1 ? fract(INSTANCE_CUSTOM.z) * n : clamp(INSTANCE_CUSTOM.z * n, 0.0, n - 1.0);
	float a = floor(f);
	float b = plays == 1 ? mod(a + 1.0, n) : min(a + 1.0, n - 1.0);
	vec2 c = (shot ? INSTANCE_CUSTOM.x < 0.0 : (INSTANCE_ID & 1) == 1) ? vec2(1.0 - UV.x, UV.y) : UV;
	uvs = vec4(c + vec2(mod(a, frames.x), floor(a / frames.x)), c + vec2(mod(b, frames.x), floor(b / frames.x))) / frames.xyxy;
	part = vec2(plays == 2 ? 0.0 : f - a, cool.y > 0.0 ? 1.0 - smoothstep(cool.x, cool.y, INSTANCE_CUSTOM.y) : 1.0);

	int axis = max(along, 1);
	float size = length(MODEL_MATRIX[axis].xyz);
	fades = max(soft, size * 0.33);
	vec3 at = MODEL_MATRIX[3].xyz + MODEL_MATRIX[2].xyz * behind;
	vec3 to_eye = normalize(CAMERA_POSITION_WORLD - at);
	vec3 x;
	vec3 y;
	if (along > 0) {
		y = MODEL_MATRIX[axis].xyz / size;
		vec3 side = cross(y, to_eye);
		float across = length(side);
		x = across > 0.05 ? side / across : INV_VIEW_MATRIX[0].xyz;
	} else {
		float s = sin(INSTANCE_CUSTOM.x);
		float k = cos(INSTANCE_CUSTOM.x);
		x = INV_VIEW_MATRIX[0].xyz * k - INV_VIEW_MATRIX[1].xyz * s;
		y = INV_VIEW_MATRIX[0].xyz * s + INV_VIEW_MATRIX[1].xyz * k;
	}
	at += (x * VERTEX.x + y * VERTEX.y) * size;
	VERTEX = (VIEW_MATRIX * vec4(at, 1.0)).xyz;
	NORMAL = normalize(mat3(VIEW_MATRIX) * (x * (UV.x - 0.5) * 1.6 + y * (0.5 - UV.y) * 1.6 + to_eye * 0.6));
	COLOR.rgb = mix(pow((COLOR.rgb + vec3(0.055)) / 1.055, vec3(2.4)), COLOR.rgb / 12.92, lessThan(COLOR.rgb, vec3(0.04045))) * tint.rgb;
	COLOR.a *= tint.a;
	ROUGHNESS = 1.0;
}

void fragment() {
	vec4 t = mix(texture(sheet, uvs.xy), texture(sheet, uvs.zw), part.x);
	float hot = t.g * part.y;
	vec4 back = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, texture(depth, SCREEN_UV).r, 1.0);
	float fade = clamp((VERTEX.z - back.z / back.w) / fades, 0.0, 1.0) * smoothstep(near.x, near.y, -VERTEX.z);
	ALBEDO = COLOR.rgb * (0.12 + 0.88 * t.r);
	EMISSION = glow * energy * part.y * pow(vec3(hot), falloff) + ALBEDO * CITY * street_light.x;
	// Thin smoke lets one see through it, fire does not.
	ALPHA = t.a * mix(COLOR.a, 1.0, energy > 0.0 ? smoothstep(0.05, 0.4, hot) * step(0.004, COLOR.a) : 0.0) * fade;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}

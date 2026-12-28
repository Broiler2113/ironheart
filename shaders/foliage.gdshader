shader_type spatial;
render_mode cull_disabled;
// The trees (tools/derive_nature.py): a trunk and the crown's cards on one
// atlas, or the two far cards. COLOR.rgb is how much sky a spot sees through
// the crown, times a prop's tint (char); COLOR.a is 1 on leaves: they take
// the season's colour, let light through and shiver. Trees lean with the
// wind, more the higher up. Each tree is drawn whole nearer than
// `tree_detail` and as its far cards past it, dithered into each other. The
// cards cast every tree's shadow (the whole trees cast none: twice the woods).

global uniform vec3 weather_wind;  // m/s (WeatherView)
global uniform float weather_wetness;
global uniform float tree_detail;  // m (QualityPreset)

const float BAND = 16.0;  // m the change takes

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec3 season = vec3(1.0);  // the leaves' colour over their own (may exceed 1)
uniform float snow : hint_range(0.0, 1.0) = 0.0;
uniform bool stand_in = false;  // this mesh is the far cards
uniform bool always = false;  // ... at any distance
const uint IN_MIRROR = 16u;  // Layers.RENDER_MIRROR: only the far cards show in water and ice

varying flat float v_keep;

void vertex() {
	vec3 root = MODEL_MATRIX[3].xyz;
	float far = clamp((distance(root.xz, MAIN_CAM_INV_VIEW_MATRIX[3].xz) - tree_detail) / BAND + 0.5, 0.0, 1.0);
	v_keep = always || IN_SHADOW_PASS || (CAMERA_VISIBLE_LAYERS & IN_MIRROR) != 0u ? 1.0 : (stand_in ? far : 1.0 - far);
	if (v_keep <= 0.0) {
		VERTEX = vec3(0.0);  // nothing to draw
	} else {
		float t = TIME * 1.2 + dot(root.xz, vec2(0.031, 0.047));
		vec3 lean = weather_wind * VERTEX.y * VERTEX.y * 0.0002 * (1.0 + 0.7 * sin(t) + 0.3 * sin(t * 2.7));
		vec3 at = VERTEX * 1.7 + root;
		lean += COLOR.a * length(weather_wind) * 0.006 * sin(vec3(6.1, 5.3, 4.7) * TIME * 0.6 + at);
		// World-space lean into the model's own (turned, evenly scaled) space.
		VERTEX += (lean * mat3(MODEL_MATRIX)) / dot(MODEL_MATRIX[0].xyz, MODEL_MATRIX[0].xyz);
	}
}

void fragment() {
	vec4 t = texture(albedo_tex, UV);
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;  // crown normals point out of the crown on both sides of a card
	}
	float up = dot(NORMAL, (VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
	vec3 c = t.rgb * mix(vec3(1.0), season, COLOR.a) * mix(1.0, COLOR.g, COLOR.a * 0.7);  // deep in the crown it is dark
	float white = snow * smoothstep(0.3, 0.62, up * 0.55 + dot(t.rgb, vec3(0.7)) + 0.1);
	ALBEDO = mix(c, vec3(0.78, 0.82, 0.88), white) * COLOR.rgb;
	NORMAL_MAP = texture(normal_tex, UV).rgb;
	ROUGHNESS = mix(0.9, 0.5, weather_wetness);
	SPECULAR = 0.3;
	BACKLIGHT = c * COLOR.rgb * 0.5 * COLOR.a;  // none through snow
	float grain = fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715))));
	ALPHA = (stand_in ? 1.0 - grain : grain) < v_keep ? t.a : 0.0;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
}

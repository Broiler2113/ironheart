shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, shadows_disabled, fog_disabled, depth_draw_never;
// A lightning strike (WeatherView): one of the four in the sheet, upright and
// turned to the camera.

uniform sampler2D strikes : source_color, filter_linear_mipmap, repeat_disable;
uniform float which = 0.0;  // 0 to 3
uniform float energy = 14.0;

void vertex() {
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(vec4(normalize(cross(vec3(0.0, 1.0, 0.0), INV_VIEW_MATRIX[2].xyz)), 0.0), vec4(0.0, 1.0, 0.0, 0.0),
		vec4(normalize(cross(INV_VIEW_MATRIX[0].xyz, vec3(0.0, 1.0, 0.0))), 0.0), MODEL_MATRIX[3]);
}

void fragment() {
	ALBEDO = vec3(0.72, 0.80, 1.0) * energy;
	ALPHA = texture(strikes, vec2((UV.x + which) / 4.0, UV.y)).a;
}

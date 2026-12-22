shader_type spatial;
// Spec v2.3 4.4: the ambient traffic, moved by the GPU between crossings
// (ambient_motion). The car model's own texture; its body takes the car's
// paint (the instance colour).
#include "res://shaders/ambient_motion.gdshaderinc"

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap;
uniform bool painted = true;
varying vec3 paint;

void vertex() {
	paint = painted ? pow(COLOR.rgb, vec3(2.2)) : vec3(1.0);
	VERTEX += ambient_offset(MODEL_MATRIX, INSTANCE_CUSTOM);
}

void fragment() {
	ALBEDO = texture(albedo_tex, UV).rgb * paint;
	ROUGHNESS = 0.5;
}

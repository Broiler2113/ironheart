// Spec v2.3 4.4: an ambient agent (AmbientSim) set off from its instance
// transform at INSTANCE_CUSTOM.z on the `ambient_now` clock (AmbientLife's),
// moving at INSTANCE_CUSTOM.xy m/s along world x and z; moving instances are
// unscaled, so the model-space offset is the transpose's.
global uniform float ambient_now;

vec3 ambient_offset(mat4 model, vec4 custom) {
	return transpose(mat3(model)) * vec3(custom.x, 0.0, custom.y) * (ambient_now - custom.z);
}

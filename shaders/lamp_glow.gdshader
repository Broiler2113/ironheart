shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, skip_vertex_transform, fog_disabled, shadows_disabled;
// A street lamp from afar (StreetLamps): a point of light, never thinner than
// a pixel, and, past `reach`, where its real light is left out, the pool that
// light throws on the ground, by the engine's own falloff. VERTEX.xy is a
// corner (-1 to 1), VERTEX.z 0 for the point and 1 for the pool.

global uniform vec2 street_light;  // how bright they burn (0: out), the fog's density

uniform vec3 color : source_color;
uniform float energy;
uniform vec4 beam;  // its range (m), cone (cosine), falloff and softness
uniform vec3 axis;  // the way it points, in the lamp's own space
uniform float height;  // the light's over the ground (m)
uniform float reach = 150.0;  // m real lights are drawn out to
uniform float ground = 0.12;  // how much light the street throws back

varying flat float strength;
varying flat float pool;
varying vec2 at;

void vertex() {
	vec3 foot = MODEL_MATRIX[3].xyz;
	vec3 head = foot + vec3(0.0, height, 0.0);
	float far = distance(CAMERA_POSITION_WORLD, head);
	strength = street_light.x * exp(-far * street_light.y);
	pool = VERTEX.z;
	vec3 p;
	if (pool > 0.5) {
		strength *= energy * ground * smoothstep(reach * 0.75, reach, far);
		at = VERTEX.xy * beam.x * 0.8;
		p = foot + mat3(MODEL_MATRIX) * vec3(at.x, 0.0, at.y) + vec3(0.0, 0.35, 0.0);
	} else {
		float pixel = 2.0 * far / (PROJECTION_MATRIX[1][1] * VIEWPORT_SIZE.y);
		float size = max(0.8, pixel * 2.0);
		strength *= 0.8 / size * smoothstep(8.0, 40.0, far);
		at = VERTEX.xy;
		p = head + (INV_VIEW_MATRIX[0].xyz * at.x + INV_VIEW_MATRIX[1].xyz * at.y) * size;
		p = mix(p, CAMERA_POSITION_WORLD, min(0.6 / far, 0.5));  // before its own lantern
	}
	bool mirrored = (CAMERA_VISIBLE_LAYERS & 16u) != 0u;  // Layers.RENDER_MIRROR: seen from under the ground, so no pools
	if (length(MODEL_MATRIX[1].xyz) < 0.5 || strength <= 0.0 || (mirrored && pool > 0.5)) {
		p = CAMERA_POSITION_WORLD;  // it is out
	}
	VERTEX = (VIEW_MATRIX * vec4(p, 1.0)).xyz;
}

void fragment() {
	float light;
	if (pool > 0.5) {
		vec3 way = vec3(at.x, -height, at.y);
		float d = length(way);
		way /= d;
		float fade = max(1.0 - pow(d / beam.x, 4.0), 0.0);
		float rim = max((1.0 - max(dot(way, axis), beam.y)) / (1.0 - beam.y), 0.0001);
		light = fade * fade * pow(d, -beam.z) * (1.0 - pow(rim, beam.w)) * -way.y;
	} else {
		float r = min(length(at), 1.0);
		light = 6.0 * exp(-9.0 * r * r) * (1.0 - r);
	}
	ALBEDO = color * light * strength;
}

shader_type sky;
// A photographed sky (Poly Haven "*_puresky"; WeatherView picks it). Below
// the horizon the horizon's own haze goes on, so no dark band shows past the
// map's edge; what lights the world from below is dim ground.

uniform sampler2D panorama : source_color, filter_linear, repeat_enable, hint_default_black;
uniform float energy = 1.0;

void sky() {
	COLOR = textureLod(panorama, vec2(SKY_COORDS.x, min(SKY_COORDS.y, 0.497)), 0.0).rgb * energy;
	if (AT_CUBEMAP_PASS) {
		COLOR *= mix(1.0, 0.25, smoothstep(0.0, 0.15, -EYEDIR.y));
	}
}

shader_type canvas_item;

// Debug colours: the same hash as tools/build_map.py id_colour, so the map matches out/preview.png.
const vec3 SEA_COLOUR = vec3(164.0, 196.0, 222.0) / 255.0;
const float TIE_NUDGE = 0.01;

uniform float border_width = 1.0; // in screen pixels, at every zoom level
uniform vec4 border_colour : source_color = vec4(0.12, 0.12, 0.12, 0.55);
uniform vec4 coast_colour : source_color = vec4(0.16, 0.24, 0.34, 1.0);

int decode_id(vec4 texel) {
	return int(round(texel.r * 255.0)) + int(round(texel.g * 255.0)) * 256;
}

vec3 id_colour(int id) {
	uint h = uint(id) * 2654435761u;
	return vec3(
		float(80u + (h & 255u) * 150u / 255u),
		float(80u + ((h >> 8u) & 255u) * 150u / 255u),
		float(80u + ((h >> 16u) & 255u) * 150u / 255u)
	) / 255.0;
}

void fragment() {
	int id = decode_id(texture(TEXTURE, UV));
	vec3 colour = id == 0 ? SEA_COLOUR : id_colour(id);

	// Compare with the pixel to the right and the one below, in screen space, so each edge gets one line
	// of border_width screen pixels at every zoom. TIE_NUDGE reaches just past that pixel's centre: when
	// a texel edge sits exactly on it, the comparison then can't round the other way and leave a gap.
	vec2 steps[2] = vec2[](dFdx(UV), dFdy(UV));
	bool border = false;
	bool coast = false;
	for (int i = 0; i < 2; i++) {
		int other = decode_id(texture(TEXTURE, UV + steps[i] * (border_width + TIE_NUDGE)));
		if (other != id) {
			coast = coast || other == 0 || id == 0;
			border = true;
		}
	}
	if (coast) {
		colour = mix(colour, coast_colour.rgb, coast_colour.a);
	} else if (border) {
		colour = mix(colour, border_colour.rgb, border_colour.a);
	}
	COLOR = vec4(colour, 1.0);
}

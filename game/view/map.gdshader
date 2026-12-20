shader_type canvas_item;

const vec3 SEA_COLOUR = vec3(164.0, 196.0, 222.0) / 255.0;
const float TIE_NUDGE = 0.01;

// One texel per province ID: rgb is the owner's colour, alpha the owner's number (MapView).
uniform sampler2D owner_lut : filter_nearest;
uniform float border_width = 1.0; // in screen pixels, at every zoom level
uniform float country_border_width = 1.5; // reach to each side, so the line is about twice this wide
uniform vec4 border_colour : source_color = vec4(0.12, 0.12, 0.12, 0.45);
uniform vec4 country_border_colour : source_color = vec4(0.1, 0.1, 0.1, 0.85);
uniform vec4 coast_colour : source_color = vec4(0.16, 0.24, 0.34, 1.0);

int decode_id(vec4 texel) {
	return int(round(texel.r * 255.0)) + int(round(texel.g * 255.0)) * 256;
}

vec4 owner_texel(int id) {
	return texelFetch(owner_lut, ivec2(id, 0), 0);
}

int owner_number(int id) {
	return int(round(owner_texel(id).a * 255.0));
}

void fragment() {
	int id = decode_id(texture(TEXTURE, UV));
	vec3 colour = id == 0 ? SEA_COLOUR : owner_texel(id).rgb;
	int owner = id == 0 ? 0 : owner_number(id);

	// Province borders: compare with the pixel to the right and the one below, in screen space, so each
	// edge gets one line of border_width screen pixels at every zoom. TIE_NUDGE reaches just past that
	// pixel's centre: when a texel edge sits exactly on it, the comparison then can't round the other way.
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
	// Country borders: look both ways along each axis, every screen pixel out to country_border_width, so
	// the line straddles the border and a strip of another country thinner than the reach isn't skipped.
	bool country = false;
	if (id != 0) {
		for (int i = 0; i < 4; i++) {
			vec2 step = steps[i / 2] * (i % 2 == 0 ? 1.0 : -1.0);
			for (float reach = 1.0; reach < country_border_width + 1.0; reach += 1.0) {
				int other = decode_id(texture(TEXTURE, UV + step * (min(reach, country_border_width) + TIE_NUDGE)));
				country = country || (other != 0 && owner_number(other) != owner);
			}
		}
	}
	if (coast) {
		colour = mix(colour, coast_colour.rgb, coast_colour.a);
	} else if (country) {
		colour = mix(colour, country_border_colour.rgb, country_border_colour.a);
	} else if (border) {
		colour = mix(colour, border_colour.rgb, border_colour.a);
	}
	COLOR = vec4(colour, 1.0);
}

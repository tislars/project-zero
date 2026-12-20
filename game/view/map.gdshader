shader_type canvas_item;

const vec3 SEA_COLOUR = vec3(164.0, 196.0, 222.0) / 255.0;
const float TIE_NUDGE = 0.01;

// One column per province ID; row 0 is the owner, row 1 the controller: rgb is the country's colour,
// alpha its number (MapView).
uniform sampler2D province_lut : filter_nearest;
uniform float stripe_period = 14.0; // in screen pixels, so stripes look the same at every zoom
uniform int selected_id = 0;
uniform float selected_outline_width = 2.5; // in screen pixels, inside the selected province
uniform vec4 selected_outline_colour : source_color = vec4(1.0, 0.93, 0.55, 1.0);
uniform float selected_brighten = 0.3;
uniform float border_width = 1.0; // in screen pixels, at every zoom level
uniform float country_border_width = 1.5; // reach to each side, so the line is about twice this wide
uniform vec4 border_colour : source_color = vec4(0.12, 0.12, 0.12, 0.45);
uniform vec4 country_border_colour : source_color = vec4(0.1, 0.1, 0.1, 0.85);
uniform vec4 coast_colour : source_color = vec4(0.16, 0.24, 0.34, 1.0);

int decode_id(vec4 texel) {
	return int(round(texel.r * 255.0)) + int(round(texel.g * 255.0)) * 256;
}

vec4 owner_texel(int id) {
	return texelFetch(province_lut, ivec2(id, 0), 0);
}

vec4 controller_texel(int id) {
	return texelFetch(province_lut, ivec2(id, 1), 0);
}

int owner_number(int id) {
	return int(round(owner_texel(id).a * 255.0));
}

void fragment() {
	int id = decode_id(texture(TEXTURE, UV));
	vec3 colour = id == 0 ? SEA_COLOUR : owner_texel(id).rgb;
	int owner = id == 0 ? 0 : owner_number(id);
	if (id != 0) {
		vec4 controller = controller_texel(id);
		// Occupied: diagonal stripes in the controller's colour, half the period wide.
		if (int(round(controller.a * 255.0)) != owner && mod(FRAGCOORD.x + FRAGCOORD.y, stripe_period) < stripe_period * 0.5) {
			colour = controller.rgb;
		}
	}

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
	// Country borders and the selection outline: look both ways along each axis, every screen pixel out
	// to the line's width, so a strip thinner than the reach isn't skipped. The country line straddles the
	// border; the selection outline stays inside the selected province.
	bool selected = id != 0 && id == selected_id;
	float reach_max = selected ? max(country_border_width, selected_outline_width) : country_border_width;
	bool country = false;
	bool outline = false;
	if (id != 0) {
		for (int i = 0; i < 4; i++) {
			vec2 step = steps[i / 2] * (i % 2 == 0 ? 1.0 : -1.0);
			for (float reach = 1.0; reach < reach_max + 1.0; reach += 1.0) {
				float r = min(reach, reach_max);
				int other = decode_id(texture(TEXTURE, UV + step * (r + TIE_NUDGE)));
				country = country || (r <= country_border_width && other != 0 && owner_number(other) != owner);
				outline = outline || (selected && r <= selected_outline_width && other != id);
			}
		}
	}
	if (selected) {
		colour = mix(colour, vec3(1.0), selected_brighten);
	}
	if (outline) {
		colour = selected_outline_colour.rgb;
	} else if (coast) {
		colour = mix(colour, coast_colour.rgb, coast_colour.a);
	} else if (country) {
		colour = mix(colour, country_border_colour.rgb, country_border_colour.a);
	} else if (border) {
		colour = mix(colour, border_colour.rgb, border_colour.a);
	}
	COLOR = vec4(colour, 1.0);
}

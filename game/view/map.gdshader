shader_type canvas_item;

const vec3 SEA_COLOUR = vec3(46.0, 66.0, 82.0) / 255.0;
const float TIE_NUDGE = 0.01;
// Paper grain: value-noise octaves as (cell size in map pixels, weight).
const vec2 PAPER_OCTAVES[3] = vec2[](vec2(96.0, 0.5), vec2(20.0, 0.3), vec2(4.0, 0.2));

// One column per province ID; row 0 is the owner, row 1 the controller: rgb is the country's colour,
// alpha its number (MapView). Row 2 is the front: rgb the army's colour, alpha the number of the country faced.
// Row 3 is the veil: alpha is 1 over ground the player doesn't see.
uniform sampler2D province_lut : filter_nearest;
uniform float stripe_period = 14.0; // in screen pixels, so stripes look the same at every zoom
uniform int selected_id = 0;
uniform float selected_outline_width = 2.5; // in screen pixels, inside the selected province
uniform vec4 selected_outline_colour : source_color = vec4(1.0, 0.93, 0.55, 1.0);
uniform float selected_brighten = 0.3;
uniform vec4 veil_colour : source_color = vec4(0.12, 0.13, 0.17, 0.2);
uniform float snow = 0.0; // 1 in winter
uniform vec4 snow_colour : source_color = vec4(0.93, 0.95, 0.98, 0.42); // how white the ground gets at most
uniform float border_width = 1.0; // in screen pixels, at every zoom level
uniform float country_border_width = 1.5; // reach to each side, so the line is about twice this wide
uniform float front_width = 5.0; // in screen pixels, on the army's side of the border; MapView scales it with the density
const float FRONT_SAMPLES = 5.0;
uniform vec4 border_colour : source_color = vec4(0.11, 0.08, 0.05, 0.4);
uniform vec4 country_border_colour : source_color = vec4(0.09, 0.07, 0.05, 0.9);
uniform vec4 coast_colour : source_color = vec4(0.09, 0.07, 0.05, 0.75);
uniform float paper_strength = 0.16; // how far the grain darkens or lightens, as a share of the colour
uniform vec3 paper_tint : source_color = vec3(1.0, 0.95, 0.85); // aged paper: warm, a little dark
uniform float sea_paper_strength = 0.1;

// Hash without sine, stable at large coordinates in 32-bit floats (Dave Hoskins, hash12).
float hash(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

// Grain around 0, fixed to the map. Octaves finer than about two screen pixels fade out, so zooming out
// doesn't shimmer.
float paper(vec2 map_pixel, float map_pixels_per_screen_pixel) {
	float grain = 0.0;
	for (int i = 0; i < 3; i++) {
		float visible = clamp(PAPER_OCTAVES[i].x / map_pixels_per_screen_pixel - 1.0, 0.0, 1.0);
		if (visible > 0.0) {
			grain += (value_noise(map_pixel / PAPER_OCTAVES[i].x) - 0.5) * PAPER_OCTAVES[i].y * visible;
		}
	}
	return grain;
}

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
	bool front = false;
	vec4 front_texel = texelFetch(province_lut, ivec2(id, 2), 0);
	if (id != 0 && front_texel.a > 0.0) {
		int enemy = int(round(front_texel.a * 255.0));
		for (int i = 0; i < 4; i++) {
			vec2 step = steps[i / 2] * (i % 2 == 0 ? 1.0 : -1.0);
			for (float i_reach = 1.0; i_reach <= FRONT_SAMPLES; i_reach += 1.0) {
				int other = decode_id(texture(TEXTURE, UV + step * (front_width * i_reach / FRONT_SAMPLES + TIE_NUDGE)));
				front = front || (other != 0 && int(round(controller_texel(other).a * 255.0)) == enemy);
			}
		}
	}
	vec2 map_pixel = UV / TEXTURE_PIXEL_SIZE;
	float grain = paper(map_pixel, length(fwidth(map_pixel)) * 0.7071);
	if (id != 0) {
		// A little uneven, along the grain of the paper, and under the veil.
		colour = mix(colour, snow_colour.rgb, snow * snow_colour.a * clamp(0.85 + grain * 0.6, 0.0, 1.0));
		colour = mix(colour, veil_colour.rgb, veil_colour.a * texelFetch(province_lut, ivec2(id, 3), 0).a);
	}
	if (selected) {
		colour = mix(colour, vec3(1.0), selected_brighten);
	}
	if (outline) {
		colour = selected_outline_colour.rgb;
	} else if (front) {
		colour = front_texel.rgb;
	} else if (coast) {
		colour = mix(colour, coast_colour.rgb, coast_colour.a);
	} else if (country) {
		colour = mix(colour, country_border_colour.rgb, country_border_colour.a);
	} else if (border) {
		colour = mix(colour, border_colour.rgb, border_colour.a);
	}
	colour *= paper_tint * (1.0 + grain * 2.0 * (id == 0 ? sea_paper_strength : paper_strength));
	COLOR = vec4(colour, 1.0);
}

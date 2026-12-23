shader_type canvas_item;
// One pass of MapBorders. 0: mark the texels along a country border. 1: the distance to the nearest mark in the
// same row. 2: the distance over rows and columns together.

const int SHRINK = 4; // map pixels per texel, as in map_borders.gd
const int REACH = 16; // texels; map.gdshader knows it as BORDER_REACH in map pixels

uniform int step = 0;
uniform sampler2D ids : filter_nearest;
uniform sampler2D province_lut : filter_nearest;
uniform sampler2D previous : filter_nearest;

// The number of the country that owns this spot, 0 at sea and outside the game.
int owner_at(ivec2 texel) {
	ivec2 at = clamp(texel * SHRINK + SHRINK / 2, ivec2(0), textureSize(ids, 0) - 1);
	vec4 code = texelFetch(ids, at, 0);
	int id = int(round(code.r * 255.0)) + int(round(code.g * 255.0)) * 256;
	return int(round(texelFetch(province_lut, ivec2(id, 0), 0).a * 255.0));
}

void fragment() {
	ivec2 here = ivec2(FRAGCOORD.xy);
	ivec2 last = ivec2(1.0 / SCREEN_PIXEL_SIZE + 0.5) - 1;
	float nearest = 1.0;
	if (step == 0) {
		int owner = owner_at(here);
		ivec2 sides[4] = ivec2[](ivec2(1, 0), ivec2(-1, 0), ivec2(0, 1), ivec2(0, -1));
		for (int i = 0; i < 4; i++) {
			int other = owner_at(here + sides[i]);
			if (owner != 0 && other != 0 && other != owner) {
				nearest = 0.0;
			}
		}
	} else {
		ivec2 along = step == 1 ? ivec2(1, 0) : ivec2(0, 1);
		for (int i = -REACH; i <= REACH; i++) {
			ivec2 at = here + along * i;
			if (at == clamp(at, ivec2(0), last)) {
				float before = texelFetch(previous, at, 0).r;
				if (before < 1.0) {
					nearest = min(nearest, length(vec2(before, float(i) / float(REACH))));
				}
			}
		}
	}
	COLOR = vec4(vec3(nearest), 1.0);
}

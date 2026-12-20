shader_type canvas_item;

// Debug colours: the same hash as tools/build_map.py id_colour, so the map matches out/preview.png.
const vec3 SEA_COLOUR = vec3(164.0, 196.0, 222.0) / 255.0;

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
	COLOR = vec4(id == 0 ? SEA_COLOUR : id_colour(id), 1.0);
}

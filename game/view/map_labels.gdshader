shader_type canvas_item;

uniform vec2 province_sizes; // set by MapLabels, as are the next three
uniform float max_size;
uniform float ui_scale = 1.0;
uniform float field_range; // font texture pixels between the farthest distances the field holds
// Zoom, over the screen's density, where country names start to fade and where they are gone.
uniform vec2 country_zooms = vec2(0.5, 0.68);
// Font size on the screen, in density-independent pixels, where a country name starts to show and where it is fully drawn.
uniform vec2 country_sizes = vec2(8.0, 11.0);
uniform vec4 ink : source_color = vec4(0.09, 0.07, 0.05, 1.0);
uniform vec4 halo : source_color = vec4(0.95, 0.92, 0.84, 0.7);
// Country names are paler, so the counters and borders on top stand out.
uniform float country_ink = 0.8;
uniform float country_halo = 0.25;
const float STROKE_GAIN = 0.35; // screen pixels every edge moves out, so thin strokes don't fade in small letters
const float HALO_WIDTH = 0.4; // how far the halo fades out, as a share of field_range; at most half

varying flat float country;
varying flat float shown;

void vertex() {
	// MapLabels packs the font size in map pixels in red, and country or province in green.
	float zoom = length(CANVAS_MATRIX[0].xy) / ui_scale;
	country = COLOR.g;
	float size = COLOR.r * max_size * zoom;
	shown = country > 0.5 ? smoothstep(country_sizes.x, country_sizes.y, size) * (1.0 - smoothstep(country_zooms.x, country_zooms.y, zoom))
			: smoothstep(province_sizes.x, province_sizes.y, size);
	if (shown <= 0.0) {
		VERTEX = vec2(0.0); // a hidden name shrinks to nothing, so it costs no pixels
	}
}

void fragment() {
	vec4 field = texture(TEXTURE, UV * TEXTURE_PIXEL_SIZE); // UV is in texture pixels
	float letter = max(min(field.r, field.g), min(max(field.r, field.g), field.b)) - 0.5;
	float sharpness = max(field_range / (0.7071 * length(fwidth(UV))), 1.0);
	float ink_share = clamp(letter * sharpness + 0.5 + STROKE_GAIN, 0.0, 1.0);
	float halo_share = smoothstep(-HALO_WIDTH, 0.0, min(letter, field.a - 0.5));
	float ink_alpha = ink_share * ink.a * mix(1.0, country_ink, country);
	float halo_alpha = halo_share * (1.0 - ink_share) * mix(halo.a, country_halo, country);
	float alpha = ink_alpha + halo_alpha;
	COLOR = vec4((ink.rgb * ink_alpha + halo.rgb * halo_alpha) / max(alpha, 0.001), alpha * shown);
}

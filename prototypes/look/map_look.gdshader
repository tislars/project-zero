shader_type canvas_item;
// Prototype of the look options. 1 iron, 2 staff map, 3 blackout, 4 aerial.
uniform int look = 1;
uniform sampler2D relief : filter_linear_mipmap; // hill shade, height (0.5 is sea level), rivers and lakes
uniform sampler2D cover : filter_linear_mipmap; // forest, towns, land
uniform sampler2D province_lut : filter_nearest;
uniform int selected_id = 0;
uniform vec4 selected_outline_colour : source_color = vec4(1.0, 0.85, 0.4, 1.0);
uniform float front_width = 5.0;
const float DIRS = 12.0;
const float RINGS = 8.0;

float hash(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}
float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}
int decode_id(vec4 t) {
	return int(round(t.r * 255.0)) + int(round(t.g * 255.0)) * 256;
}
vec4 lut(int id, int row) {
	return texelFetch(province_lut, ivec2(id, row), 0);
}
int nr(vec4 t) {
	return int(round(t.a * 255.0));
}
vec3 grey(vec3 c, float keep) {
	return mix(vec3(dot(c, vec3(0.3, 0.59, 0.11))), c, keep);
}
vec3 terrain(float el, float forest, float town, vec2 uv, float n) {
	vec3 c = mix(vec3(0.33, 0.34, 0.215), vec3(0.43, 0.385, 0.27), smoothstep(0.56, 0.78, el) * 0.8 + 0.35 * smoothstep(0.55, 0.95, uv.y));
	c = mix(c, vec3(0.40, 0.385, 0.36), smoothstep(0.80, 0.90, el));
	c = mix(c, vec3(0.80, 0.82, 0.84), smoothstep(0.91, 0.965, el + (n - 0.5) * 0.03));
	c *= 0.86 + 0.28 * n;
	c = mix(c, vec3(0.135, 0.17, 0.105), forest * 0.8);
	return mix(c, vec3(0.50, 0.47, 0.43), town * 0.75);
}

void fragment() {
	int id = decode_id(texture(TEXTURE, UV));
	vec3 r = texture(relief, UV).rgb;
	vec3 cov = texture(cover, UV).rgb;
	vec2 px = UV / TEXTURE_PIXEL_SIZE;
	vec2 dx = dFdx(UV);
	vec2 dy = dFdy(UV);
	float scale = length(dFdx(px)); // map pixels per screen pixel
	float n = noise(px / 90.0) * 0.45 + noise(px / 23.0) * 0.35 + noise(px / 6.0) * 0.2;
	bool played = id != 0;
	bool land = played || cov.b > 0.5;
	vec4 own = lut(id, 0);
	vec4 held = lut(id, 1);
	vec4 front_t = lut(id, 2);

	// How near, in screen pixels, another country, another province, the coast and a front are.
	float reach = look == 1 ? 26.0 : look == 2 ? 20.0 : look == 3 ? 30.0 : 14.0;
	float d_country = 99.0;
	float d_coast = 99.0;
	float d_prov = 99.0;
	float d_front = 99.0;
	float d_sel = 99.0;
	float turn = 0.0;
	for (float i = 0.0; i < DIRS; i++) {
		float a = TAU * (i + 0.5 * turn) / DIRS;
		vec2 dir = cos(a) * dx + sin(a) * dy;
		for (float j = 1.0; j <= RINGS + 3.0; j++) {
			float d = j <= 5.0 ? j * 0.8 : 4.0 + (reach - 4.0) * (j - 5.0) / (RINGS - 2.0);
			vec2 at = UV + dir * d;
			int o = decode_id(texture(TEXTURE, at));
			if (o == id) {
				continue;
			}
			d_prov = min(d_prov, d);
			if (id == selected_id) {
				d_sel = min(d_sel, d);
			}
			if (o != 0 && played) {
				if (nr(lut(o, 0)) != nr(own)) {
					d_country = min(d_country, d);
				}
				if (front_t.a > 0.0 && nr(lut(o, 1)) == nr(front_t)) {
					d_front = min(d_front, d);
				}
			} else {
				bool other_land = o != 0 || texture(cover, at).b > 0.5;
				if (other_land != land) {
					d_coast = min(d_coast, d);
				} else if (played) {
					d_country = min(d_country, d); // the edge of the map in play
				}
			}
		}
	}
	float edge = d_country > 90.0 ? 0.0 : 1.0 - d_country / reach;
	float line = clamp(1.9 - d_country, 0.0, 1.0);
	float prov = played ? clamp(1.5 - d_prov, 0.0, 1.0) : 0.0;
	float shore = d_coast > 90.0 ? 0.0 : 1.0 - d_coast / reach;
	float coast = clamp(1.6 - d_coast, 0.0, 1.0);
	float shade = r.r * 2.0;
	float depth = clamp((0.5 - r.g) * 2.0, 0.0, 1.0);
	float river = r.b * (land ? 1.0 : 0.0);
	vec3 country = own.rgb;
	float hatch = 0.0;
	if (played && nr(held) != nr(own)) {
		hatch = smoothstep(0.42, 0.5, abs(fract((FRAGCOORD.x + FRAGCOORD.y) / 13.0) - 0.5) * 2.0);
		country = mix(country, held.rgb, hatch);
	}
	vec3 ground = terrain(r.g, cov.r, cov.g, UV, n);
	vec3 c;
	float fog = lut(id, 3).a;
	vec2 vig = SCREEN_UV - 0.5;
	float v = dot(vig, vig);

	if (look == 1) {
		if (land) {
			vec3 g = grey(ground, 0.55) * 0.82;
			vec3 tint = country * (0.62 + 0.5 * dot(g, vec3(1.0)));
			c = played ? mix(g, tint, 0.68 + 0.28 * edge) : g * 0.42;
			c *= mix(1.0, pow(shade, 1.35), 0.95) * 0.92;
			c *= 1.0 + 0.30 * edge * edge;
			c = mix(c, vec3(0.10, 0.135, 0.15), river * 0.75);
			c = mix(c, c * 0.55, prov * 0.65);
			c = mix(c, vec3(0.025), line * 0.95);
			c = mix(c, vec3(0.03, 0.035, 0.04), coast * 0.8);
			c *= 1.0 - 0.16 * fog;
		} else {
			c = mix(vec3(0.098, 0.135, 0.150), vec3(0.030, 0.048, 0.062), pow(depth, 0.55));
			c *= mix(1.0, shade, 0.7) * (0.93 + 0.14 * n);
			c += vec3(0.05, 0.065, 0.07) * shore * shore;
		}
		c *= 1.12 - v * 0.9;
	} else if (look == 2) {
		vec3 paper = vec3(0.735, 0.665, 0.51) * (0.86 + 0.22 * n) * (0.97 + 0.06 * hash(floor(FRAGCOORD.xy)));
		float fold = min(abs(fract(px.x / 700.0) - 0.5), abs(fract(px.y / 620.0) - 0.5)) * 640.0;
		paper *= 1.0 - 0.10 * exp(-fold * fold / 14.0);
		vec3 ink = vec3(0.16, 0.12, 0.08);
		if (land) {
			c = paper;
			vec3 wash = mix(vec3(1.0), country * 1.7, 0.24 + 0.52 * pow(edge, 0.8));
			c = played ? c * wash : c * vec3(0.66, 0.64, 0.60);
			c = mix(c, ink, clamp((1.0 - shade) * 0.75, 0.0, 0.7));
			c *= 1.0 + clamp(shade - 1.0, 0.0, 0.3) * 0.5;
			float metres = pow(max(r.g - 0.5, 0.0) * 2.0, 2.0) * 3200.0;
			float level = metres / 250.0;
			float contour = 1.0 - clamp(abs(fract(level - 0.5) - 0.5) / max(fwidth(level), 0.0001), 0.0, 1.0);
			c = mix(c, vec3(0.40, 0.24, 0.12), contour * 0.35 * step(0.6, level) * clamp(1.4 - scale * 0.5, 0.0, 1.0));
			c = mix(c, vec3(0.24, 0.27, 0.16), cov.r * 0.38);
			c = mix(c, vec3(0.22, 0.10, 0.07), cov.g * 0.55);
			c = mix(c, vec3(0.17, 0.25, 0.29), river * 0.8);
			c = mix(c, ink, prov * 0.42);
			c = mix(c, ink, line * 0.9);
			c = mix(c, ink, coast * 0.85);
			c *= 1.0 - 0.10 * fog;
		} else {
			c = paper * vec3(0.60, 0.66, 0.63) * (1.0 - 0.28 * depth);
			float waves = d_coast > 90.0 ? 0.0 : clamp(1.0 - abs(fract(d_coast / 5.0) - 0.5) * 4.0, 0.0, 1.0) * shore;
			c = mix(c, vec3(0.16, 0.22, 0.24), 0.45 * waves);
		}
		c *= 0.98 - smoothstep(0.02, 0.5, v) * 0.72; // a lamp over the table
		c *= vec3(0.96, 0.90, 0.80);
	} else if (look == 3) {
		if (land) {
			vec3 g = vec3(0.105, 0.112, 0.115) * (0.88 + 0.24 * n);
			g = mix(g, vec3(0.062, 0.070, 0.068), cov.r * 0.7);
			c = played ? mix(g, country * 0.30, 0.42) : g * 0.42;
			c *= pow(shade, 1.7);
			c += country * (played ? 1.0 : 0.0) * (0.42 * pow(edge, 2.2));
			c = mix(c, vec3(0.035, 0.055, 0.065), river * 0.8);
			c += vec3(0.95, 0.60, 0.25) * cov.g * (played ? 0.42 : 0.16) * (0.55 + 0.9 * hash(floor(px / 2.0)));
			c = mix(c, vec3(0.22, 0.235, 0.23), prov * 0.38);
			c = mix(c, country * 0.9 + 0.20, line * 0.85);
			c = mix(c, vec3(0.24, 0.27, 0.275), coast * 0.8);
			c *= 1.0 - 0.18 * fog;
		} else {
			c = mix(vec3(0.036, 0.047, 0.055), vec3(0.012, 0.017, 0.022), pow(depth, 0.6)) * mix(1.0, shade, 0.8);
			vec2 grid = abs(fract(px / 256.0) - 0.5) * 256.0 / scale;
			c += vec3(0.022, 0.030, 0.032) * clamp(1.2 - min(128.0 / scale - grid.x, 128.0 / scale - grid.y), 0.0, 1.0);
			c += vec3(0.04, 0.055, 0.06) * shore * shore;
		}
		c *= 1.15 - v * 1.1;
	} else {
		if (land) {
			c = ground * 0.80;
			c *= mix(1.0, pow(shade, 1.45), 1.0);
			if (played) {
				c = mix(c, country * (0.45 + 0.6 * shade * 0.5) , 0.20 + 0.30 * hatch * 0.6);
				float ribbon = d_country > 90.0 ? 0.0 : smoothstep(11.0, 7.0, d_country);
				c = mix(c, country * (0.55 + 0.4 * shade), ribbon * 0.78);
			} else {
				c = grey(c, 0.5) * 0.45;
			}
			c = mix(c, vec3(0.075, 0.115, 0.125), river * 0.85);
			c = mix(c, vec3(0.05, 0.05, 0.04), prov * 0.42);
			c = mix(c, vec3(0.88, 0.84, 0.72), line * 0.75);
			c *= 1.0 - 0.14 * fog;
			c = mix(c, c * 0.5, coast * 0.6);
		} else {
			c = mix(vec3(0.115, 0.170, 0.175), vec3(0.022, 0.048, 0.068), pow(depth, 0.5));
			c *= mix(1.0, shade, 0.6) * (0.94 + 0.12 * n);
			c += vec3(0.05, 0.075, 0.07) * shore * shore;
		}
		c *= 1.08 - v * 0.75;
	}
	if (id != 0 && id == selected_id) {
		c = mix(c, selected_outline_colour.rgb, 0.10);
		c = mix(c, selected_outline_colour.rgb, clamp(3.2 - d_sel, 0.0, 1.0));
	}
	if (d_front < front_width) {
		c = mix(front_t.rgb, vec3(0.03), clamp(d_front - front_width + 1.2, 0.0, 1.0) * 0.8);
	}
	COLOR = vec4(c, 1.0);
}

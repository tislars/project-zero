shader_type canvas_item;

// Symbol size on screen, in density-independent pixels, where it starts to show and where it is fully drawn.
uniform vec2 fade_size = vec2(8.0, 20.0);
uniform float ui_scale = 1.0;

void vertex() {
	// MapTerrain packs the symbol's size in map pixels in red.
	float on_screen = COLOR.r * 255.0 * length(CANVAS_MATRIX[0].xy) / ui_scale;
	COLOR = vec4(1.0, 1.0, 1.0, smoothstep(fade_size.x, fade_size.y, on_screen));
	if (on_screen <= fade_size.x) {
		VERTEX = vec2(0.0); // a faded symbol shrinks to nothing, so it costs no pixels
	}
}

shader_type canvas_item;

// Tears the strip round the command line (strip_top to strip_bottom, screen
// UV) into thin slices pushed sideways, with a ghost of it beside. The side
// panels, right of panel_left, twitch by a few pixels. Everything else is
// drawn as it is.

uniform sampler2D screen_texture : hint_screen_texture, filter_nearest;
uniform float amount : hint_range(0.0, 1.0) = 0.0;
uniform float strip_top = 0.85;
uniform float strip_bottom = 0.95;
uniform float panel_left = 0.669;

const float RATE = 14.0;
const float STRIP_SLICE = 3.0;
const float PANEL_SLICE = 24.0;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

void fragment() {
	vec2 uv = SCREEN_UV;
	float beat = floor(TIME * RATE);
	float line = uv.y / SCREEN_PIXEL_SIZE.y;
	vec3 colour;
	if (uv.y > strip_top && uv.y < strip_bottom) {
		float slice = floor(line / STRIP_SLICE);
		float torn = step(1.0 - amount * 0.6, hash(vec2(slice, beat)));
		uv.x += torn * (hash(vec2(beat, slice)) - 0.5) * 0.05 * amount;
		colour = texture(screen_texture, uv).rgb;
		float side = hash(vec2(beat, 3.0)) > 0.5 ? 1.0 : -1.0;
		vec2 ghost = uv + vec2(side * (0.006 + 0.02 * amount), 0.0);
		colour = max(colour, texture(screen_texture, ghost).rgb * 0.45 * amount);
	} else if (uv.x > panel_left) {
		float slice = floor(line / PANEL_SLICE);
		float torn = step(1.0 - amount * 0.35, hash(vec2(slice, beat + 7.0)));
		uv.x = max(uv.x + torn * (hash(vec2(beat, slice)) - 0.5) * 0.02 * amount, panel_left);
		colour = texture(screen_texture, uv).rgb;
	} else {
		colour = texture(screen_texture, uv).rgb;
	}
	COLOR = vec4(colour, 1.0);
}

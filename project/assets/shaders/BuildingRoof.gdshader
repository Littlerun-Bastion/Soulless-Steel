// CityGrain.gdshader for the roofs of a generated map's buildings: the same
// grain, stripes and per-building fade, and each roof is drawn at its
// building's height (BuildingFootprints.height), leaning away from the
// centre of the screen, with holes over the player and the bodies the player
// sees (BuildingLean.gdshaderinc).
//
// UV.x is the building id. UV.y is the stripe coordinate on a pitched roof
// face, as in CityGrain (STRIPE_BASE and up); elsewhere it is minus the
// vertex's rise above the roof in metres: what stands on a roof (a stair
// head, a tank) is drawn that much higher than its building, so it leans a
// little more than the roof. A building without a height is flat, rises
// and all.
// Grain is sampled at the ground position, so it stays put on the roof while
// the camera moves.
shader_type canvas_item;

#include "res://assets/shaders/BuildingLean.gdshaderinc"

const float STRIPE_BASE = 10000.0;

uniform sampler2D grain : filter_linear_mipmap, repeat_enable;
uniform float grain_scale = 600.0;
uniform float grain_strength : hint_range(0.0, 1.0) = 0.4;
uniform float speckle_scale = 45.0;
uniform float speckle_strength : hint_range(0.0, 1.0) = 0.0;
uniform bool use_fade = false;
uniform sampler2D fade_tex : filter_nearest, repeat_disable;
uniform float stripe_strength : hint_range(0.0, 1.0) = 0.45;
uniform float stripe_width : hint_range(0.0, 0.5) = 0.18;

varying vec2 world_pos;
varying vec2 drawn_pos;
varying flat float building_id;
varying float stripe;

void vertex() {
	vec2 world = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
	float height = building_info(UV.x).r;
	if (height > 0.0) {
		height += max(-UV.y, 0.0);
	}
	vec2 shift = lean_shift(world, height, lean_eye(CANVAS_MATRIX, SCREEN_MATRIX));
	world_pos = world;
	drawn_pos = world + shift;
	building_id = UV.x;
	stripe = UV.y;
	VERTEX += inverse(mat2(MODEL_MATRIX[0].xy, MODEL_MATRIX[1].xy)) * shift;
}

void fragment() {
	float g = texture(grain, world_pos / grain_scale).r * 0.6
			+ texture(grain, world_pos / (grain_scale * 0.17)).r * 0.4;
	COLOR.rgb *= mix(1.0, g * 2.0, grain_strength);
	float s = texture(grain, world_pos / speckle_scale + vec2(0.37, 0.61)).r;
	COLOR.rgb += vec3(smoothstep(0.74, 0.8, s) * speckle_strength);
	if (stripe > 1.0) {
		float t = stripe - STRIPE_BASE;
		float w = fwidth(t);
		float d = abs(fract(t) - 0.5) * 2.0;
		float line = smoothstep(1.0 - stripe_width - w, 1.0 - stripe_width + w, d);
		float visible = clamp(1.5 - w * 3.0, 0.0, 1.0);
		COLOR.rgb *= 1.0 - line * stripe_strength * visible;
	}
	if (use_fade && building_id >= 0.0) {
		int id = int(building_id + 0.5);
		ivec2 size = textureSize(fade_tex, 0);
		COLOR.a *= texelFetch(fade_tex, ivec2(id % size.x, id / size.x), 0).r;
	}
	COLOR.a *= reveal_keep(drawn_pos);
}

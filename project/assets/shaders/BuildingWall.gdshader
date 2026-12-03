// The walls of a map's buildings (the walls chunk meshes of the map
// generator, tools/helwan_map/style.py): one quad per footprint edge. The top two
// vertices of a quad are lifted by the building's height and every vertex
// leans away from the centre of the screen (BuildingLean.gdshaderinc), so a
// wall shows between a building's footprint and its leaning roof.
//
// Per vertex:
//   UV.x     building id (the height, style, tone and random value come from
//            info_tex)
//   UV.y     TOP_FLAG on a top vertex, plus the bay coordinate: 0 at the
//            edge's start, one more at the end of every bay
//   COLOR.r  the face's shade
//   COLOR.g  bay width in metres / BAY_SCALE
//   COLOR.b  the direction the face looks: its outward normal's angle, as a
//            share of a full turn
//
// A face that looks away from the centre of the screen is seen from behind,
// through a hole in its roof: it is drawn as a plain dark inside wall.
//
// The wall is drawn in metres: x across a bay, y up the wall, in storeys of
// STOREY_M. The style picks what goes in a bay (the BuildingFootprints
// styles):
//   0 plain       a door in some faces
//   1 windows     a square window per bay and storey
//   2 balcony     as windows, with a balcony and a door in some bays, from
//                 the first storey up
//   3 glass       a curtain wall: panes between mullions, a spandrel band at
//                 every floor
//   4 shop        shutters and a sign band on the ground floor, windows above
//   5 industrial  sheeting, a strip of glazing under the eaves, a big door in
//                 some bays
//   6 blank       nothing (tanks, chimneys, open shelters)
// Detail fades out as it gets smaller than a pixel.
//
// The building's alpha comes from fade_tex as on the roofs (CityGrain), so a
// wall fades with its roof.
//
// Set on a parent node; the meshes use it through use_parent_material.
shader_type canvas_item;

#include "res://assets/shaders/BuildingLean.gdshaderinc"

const float TOP_FLAG = 4096.0;
const float BAY_SCALE = 16.0;
const float STOREY_M = 3.2;
const float PX_PER_M = 20.0;
const float INSIDE_TONE = 0.7;

uniform sampler2D grain : filter_linear_mipmap, repeat_enable;
uniform float grain_scale = 700.0;
uniform float grain_strength : hint_range(0.0, 1.0) = 0.3;
uniform bool use_fade = false;
uniform sampler2D fade_tex : filter_nearest, repeat_disable;

varying vec2 drawn_pos;
varying vec2 wall_uv;
varying flat vec4 info;
varying flat float building_id;
varying flat vec3 face;
varying float inside;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

// 1 inside the box from lo to hi, 0 outside, with edges aa wide.
float box(vec2 p, vec2 lo, vec2 hi, vec2 aa) {
	vec2 a = smoothstep(lo - aa, lo + aa, p);
	vec2 b = 1.0 - smoothstep(hi - aa, hi + aa, p);
	return a.x * a.y * b.x * b.y;
}

void vertex() {
	building_id = UV.x;
	info = building_info(UV.x);
	float top = step(TOP_FLAG * 0.5, UV.y);
	float h = top * info.r;
	wall_uv = vec2(UV.y - top * TOP_FLAG, h);
	face = vec3(COLOR.r, COLOR.g * BAY_SCALE, fract(COLOR.b * 7.31 + info.a));
	vec2 world = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
	float angle = COLOR.b * TAU;
	vec2 outward = mat2(MODEL_MATRIX[0].xy, MODEL_MATRIX[1].xy) * vec2(cos(angle), sin(angle));
	vec3 eye = lean_eye(CANVAS_MATRIX, SCREEN_MATRIX);
	inside = step(0.0, dot(outward, world - eye.xy));
	vec2 shift = lean_shift(world, h, eye);
	drawn_pos = world + shift;
	VERTEX += inverse(mat2(MODEL_MATRIX[0].xy, MODEL_MATRIX[1].xy)) * shift;
}

void fragment() {
	float height = info.r;
	int style = int(info.g + 0.5);
	float tone = info.b;
	float seed = info.a;
	float bay_w = max(face.y, 0.1);
	float bay = floor(wall_uv.x);
	float x = fract(wall_uv.x) * bay_w;
	float y = wall_uv.y;
	float mid = bay_w * 0.5;
	float storeys = floor((height - 0.5) / STOREY_M);
	float storey = floor(y / STOREY_M);
	float yy = y - storey * STOREY_M;
	float in_storeys = step(storey + 0.5, storeys);
	vec2 aa = vec2(fwidth(wall_uv.x) * bay_w, fwidth(y)) * 0.7 + 0.0001;
	float detail = clamp(1.7 - max(aa.x, aa.y) * 3.0, 0.0, 1.0);
	vec2 p = vec2(x, yy);
	float pane = hash(vec2(bay + seed * 91.0, storey + face.z * 57.0));
	float bay_rand = hash(vec2(bay * 1.7 + face.z * 13.0, seed * 7.0));

	float g = tone;
	g *= mix(0.72, 1.0, smoothstep(0.0, 5.0, y));
	g *= 1.0 + 0.14 * step(height - 0.45, y);

	float window = box(p, vec2(mid - 0.6, 1.0), vec2(mid + 0.6, 2.35), aa) * in_storeys * step(2.0, bay_w);
	float sill = box(p, vec2(mid - 0.75, 0.85), vec2(mid + 0.75, 1.0), aa) * in_storeys * step(2.0, bay_w);
	float window_tone = tone * mix(0.2, 0.5, pane);

	if (style == 1) {
		g = mix(g, tone * 1.18, sill * detail);
		g = mix(g, window_tone, window * detail);
	} else if (style == 2) {
		float has_balcony = step(bay_rand, 0.6) * step(2.6, bay_w);
		float upper = step(0.5, storey) * in_storeys;
		float half_w = min(bay_w * 0.42, 1.7);
		if (has_balcony * upper > 0.5) {
			float door = box(p, vec2(mid - 0.5, 0.14), vec2(mid + 0.5, 2.3), aa);
			float rail = box(p, vec2(mid - half_w, 0.14), vec2(mid + half_w, 1.1), aa);
			float slab = box(p, vec2(mid - half_w - 0.1, 0.0), vec2(mid + half_w + 0.1, 0.16), aa);
			float bars = 0.84 + 0.16 * step(0.5, fract(x * 5.0));
			g = mix(g, window_tone, door * detail);
			g = mix(g, tone * 1.12 * bars, rail * detail);
			g = mix(g, tone * 1.35, slab * detail);
		} else {
			g = mix(g, tone * 1.18, sill * detail);
			g = mix(g, window_tone, window * detail);
		}
		float under = box(p, vec2(mid - half_w, STOREY_M - 0.55), vec2(mid + half_w, STOREY_M + 0.1), aa)
				* has_balcony * step(storey + 1.5, storeys);
		g *= 1.0 - 0.25 * under * detail;
	} else if (style == 3) {
		float glass = tone * mix(0.32, 0.6, pane);
		glass += tone * 0.22 * smoothstep(0.35, 0.65, fract(wall_uv.x * 0.11 + y * 0.045 + seed));
		glass *= mix(0.75, 1.0, step(0.5, storey));
		float spandrel = box(p, vec2(-1.0, -1.0), vec2(bay_w + 1.0, 0.75), aa);
		float mullion = 1.0 - box(p, vec2(0.07, -1.0), vec2(bay_w - 0.07, STOREY_M + 1.0), aa);
		float body = in_storeys;
		g = mix(g, glass, body * detail);
		g = mix(g, tone * 0.85, spandrel * body * detail);
		g = mix(g, tone * 1.3, mullion * body * detail);
	} else if (style == 4) {
		if (storey < 0.5) {
			float opening = box(p, vec2(0.35, -1.0), vec2(bay_w - 0.35, 2.5), aa) * step(1.5, bay_w);
			float shut = step(bay_rand, 0.7);
			float slats = 0.85 + 0.15 * step(0.5, fract(yy * 7.0));
			g = mix(g, mix(tone * 0.22, tone * 0.62 * slats, shut), opening * detail);
			float sign = box(p, vec2(0.2, 2.62), vec2(bay_w - 0.2, 3.08), aa);
			g = mix(g, tone * mix(0.6, 1.4, pane), sign * detail);
		} else {
			g = mix(g, tone * 1.18, sill * detail);
			g = mix(g, window_tone, window * detail);
		}
	} else if (style == 5) {
		g *= 1.0 - 0.07 * step(0.5, fract(wall_uv.x * bay_w * 2.0)) * detail;
		float strip = box(vec2(x, y), vec2(0.3, height - 2.4), vec2(bay_w - 0.3, height - 1.3), aa) * step(6.5, height);
		float glazing = 0.8 + 0.2 * step(0.12, fract(x * 1.1));
		g = mix(g, tone * mix(0.28, 0.45, pane) * glazing, strip * detail);
		float door_top = min(4.2, height - 1.0);
		float door = box(vec2(x, y), vec2(mid - 1.8, -1.0), vec2(mid + 1.8, door_top), aa)
				* step(bay_rand, 0.2) * step(4.2, bay_w);
		float slats = 0.88 + 0.12 * step(0.5, fract(y * 3.0));
		g = mix(g, tone * 0.5 * slats, door * detail);
	} else if (style == 0) {
		float door = box(vec2(x, y), vec2(mid - 0.45, -1.0), vec2(mid + 0.45, 2.0), aa)
				* step(face.z, 0.4) * step(1.6, bay_w);
		g = mix(g, tone * 0.35, door * detail);
	}

	vec2 grain_pos = vec2(wall_uv.x * bay_w, y) * PX_PER_M + vec2(seed, face.z) * 4000.0;
	float n = texture(grain, grain_pos / grain_scale).r * 0.6
			+ texture(grain, grain_pos / (grain_scale * 0.17)).r * 0.4;
	g *= mix(1.0, n * 2.0, grain_strength);
	float streak = texture(grain, vec2(grain_pos.x / 160.0, grain_pos.y / 2400.0)).r;
	g *= mix(0.86, 1.06, streak);

	float plain = tone * mix(0.45, 0.6, smoothstep(0.0, 5.0, y)) * mix(1.0, n * 2.0, grain_strength);
	g = mix(g, plain * INSIDE_TONE, step(0.5, inside));
	COLOR.rgb = vec3(g) * COLOR.r;
	if (use_fade) {
		int id = int(building_id + 0.5);
		ivec2 size = textureSize(fade_tex, 0);
		COLOR.a *= texelFetch(fade_tex, ivec2(id % size.x, id / size.x), 0).r;
	}
	COLOR.a *= reveal_keep(drawn_pos);
}

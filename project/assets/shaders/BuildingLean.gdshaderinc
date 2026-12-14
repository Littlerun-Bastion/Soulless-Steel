// Shared by BuildingRoof.gdshader and BuildingWall.gdshader: the lean of a
// map's buildings (ViewLean.gdshaderinc, the rule the talls use) and the
// holes that open over the player and the bodies the player sees.
// BuildingField.gd sets the holes' uniforms every frame.
//
// info_tex has one texel per building id, row by row: r the height in
// metres, g the wall style, b the wall tone, a a random value per building
// (BuildingFootprints.info_image). A generated map's scene has it in its
// materials, so the buildings stand in the editor too; with none, every
// building is flat.
//
// Where a building is drawn within reveal_radius of reveal_centre (the
// player) or within ghost_radius of a ghost (world px and a weight: the
// body's own visibility), it fades to reveal_alpha, so a leaning wall or
// roof never hides a body the player sees.
//
// reveal_walls are lines the player's hole stops at (where nobody can go into
// the buildings, BuildingField.solid): each is the wall of a building beside
// the player, as the direction from it to the player and its distance from
// the origin along that. Past the wall nothing covers the player, and a hole
// there would show the inside.

const int MAX_GHOSTS = 16;
const int MAX_REVEAL_WALLS = 4;

#include "res://assets/shaders/ViewLean.gdshaderinc"

uniform sampler2D info_tex : filter_nearest, repeat_disable, hint_default_black;
uniform vec2 reveal_centre = vec2(1e9, 1e9);
uniform float reveal_radius = 200.0;
uniform float reveal_alpha : hint_range(0.0, 1.0) = 0.0;
uniform float reveal_edge : hint_range(0.0, 1.0) = 0.6;
uniform vec3 reveal_walls[4];
uniform int reveal_wall_count = 0;
uniform vec3 ghosts[16];
uniform int ghost_count = 0;
uniform float ghost_radius = 170.0;

vec4 building_info(float id) {
	if (id < 0.0) {
		return vec4(0.0);
	}
	int i = int(id + 0.5);
	ivec2 size = textureSize(info_tex, 0);
	return texelFetch(info_tex, ivec2(i % size.x, i / size.x), 0);
}

// How much of a fragment drawn at `drawn` (world px) is kept: 1 away from
// every revealed body, reveal_alpha over one.
float reveal_keep(vec2 drawn) {
	float keep = mix(reveal_alpha, 1.0, smoothstep(reveal_radius * reveal_edge, reveal_radius, distance(drawn, reveal_centre)));
	for (int i = 0; i < MAX_REVEAL_WALLS; i++) {
		if (i >= reveal_wall_count) {
			break;
		}
		if (dot(drawn, reveal_walls[i].xy) < reveal_walls[i].z) {
			keep = 1.0;
		}
	}
	for (int i = 0; i < MAX_GHOSTS; i++) {
		if (i >= ghost_count) {
			break;
		}
		float t = smoothstep(ghost_radius * reveal_edge, ghost_radius, distance(drawn, ghosts[i].xy));
		keep = min(keep, mix(1.0, mix(reveal_alpha, 1.0, t), ghosts[i].z));
	}
	return keep;
}

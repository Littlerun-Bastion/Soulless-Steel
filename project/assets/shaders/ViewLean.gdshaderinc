// The lean of a map's tall things, shared by TallsLean.gdshader and the
// building shaders (BuildingLean.gdshaderinc).
//
// A point h metres up is drawn where an eye above the centre of the screen
// would see it: shifted away from the centre by
//   (point - centre) * h / (eye height - h)
// h is clamped to max_height_m, well below the eye.
//
// In the game the node's script (TallsLean.gd, BuildingField.gd) turns
// view_lean off and gives the centre every frame in camera_centre, with
// `lean` on while there is a camera; the eye is eye_m up.
//
// While view_lean is on, no script has spoken: that is the editor, where
// those scripts don't run. The centre is then read off the canvas matrices,
// so the map leans in the editor's 2D view as it does in the game. There
// the eye is eye_m up while the view is at most view_ref world px wide
// (what the game's screen shows) and rises in proportion as the view shows
// more, so the whole map seen at once leans no more at its edges than the
// game's screen does at its own.

uniform bool view_lean = true;
uniform float view_ref = 3840.0;
uniform bool lean = false;
uniform vec2 camera_centre = vec2(0.0, 0.0);
uniform float eye_m = 150.0;
uniform float max_height_m = 100.0;

// The eye: x, y the centre it is above (world px), z its height in metres,
// 0 with the lean off. For vertex(): pass its CANVAS_MATRIX and
// SCREEN_MATRIX.
vec3 lean_eye(mat4 canvas, mat4 screen) {
	if (!view_lean) {
		return vec3(camera_centre, lean ? eye_m : 0.0);
	}
	// The screen's centre is clip (0, 0); undo the screen matrix (a scale and
	// an offset), then the canvas matrix.
	vec2 centre = -screen[3].xy / vec2(screen[0].x, screen[1].y);
	mat2 basis = mat2(canvas[0].xy, canvas[1].xy);
	float width = abs(2.0 / screen[0].x) / length(canvas[0].xy);
	return vec3(inverse(basis) * (centre - canvas[3].xy), eye_m * max(1.0, width / view_ref));
}

vec2 lean_shift(vec2 world, float height_m, vec3 eye) {
	if (eye.z <= 0.0) {
		return vec2(0.0);
	}
	float h = clamp(height_m, 0.0, max_height_m);
	return (world - eye.xy) * (h / (eye.z - h));
}

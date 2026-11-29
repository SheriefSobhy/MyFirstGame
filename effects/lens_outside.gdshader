shader_type spatial;
// Scope attachments, outside the lens (High quality): the world around the
// scope blurred and a little darker towards the screen edge (PUBG Mobile).
// A quad just past the near plane, transparent pass at priority 99: after
// the world, before the lens (lens_view.gdshader) and the first-person gun,
// so the scope body stays sharp. The screen copy holds the opaque world
// only (the gun is in the transparent pass then). Low / Medium use
// lens_vignette.gdshader (no screen copy).
render_mode unshaded, blend_mix, depth_draw_never, depth_test_disabled, cull_disabled, shadows_disabled, skip_vertex_transform, fog_disabled;

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap, repeat_disable;
uniform vec2 center = vec2(0.5);
uniform float radius = 0.3;
uniform float depth = 0.032;
uniform float strength = 1.0;
uniform float blur_px = 7.0;     // at 1080 px high
uniform float dark = 0.3;

void vertex() {
	VERTEX = vec3(VERTEX.xy * depth * 4.0, -depth);
}

void fragment() {
	float aspect = VIEWPORT_SIZE.x / VIEWPORT_SIZE.y;
	vec2 p = (SCREEN_UV - center) * vec2(aspect, 1.0);
	float d = length(p);
	if (d < radius * 0.98) {
		discard;
	}
	float t = smoothstep(radius, radius * 2.4, d);
	// Five taps of a smaller mip (cheap on phones): centre and a ring.
	vec2 step_uv = vec2(blur_px / 1080.0) * vec2(1.0 / aspect, 1.0) * (0.6 + 0.8 * t);
	float lod = log2(max(blur_px * VIEWPORT_SIZE.y / 1080.0, 1.0)) - 0.5;
	vec3 c = textureLod(screen_tex, SCREEN_UV, lod).rgb * 0.2;
	c += textureLod(screen_tex, SCREEN_UV + vec2(step_uv.x, step_uv.y * 0.5), lod).rgb * 0.2;
	c += textureLod(screen_tex, SCREEN_UV + vec2(-step_uv.x, -step_uv.y * 0.5), lod).rgb * 0.2;
	c += textureLod(screen_tex, SCREEN_UV + vec2(-step_uv.x * 0.5, step_uv.y), lod).rgb * 0.2;
	c += textureLod(screen_tex, SCREEN_UV + vec2(step_uv.x * 0.5, -step_uv.y), lod).rgb * 0.2;
	ALBEDO = c * (1.0 - dark * t);
	ALPHA = strength;
}

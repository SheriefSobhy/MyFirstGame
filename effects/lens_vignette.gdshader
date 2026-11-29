shader_type spatial;
// Scope attachments, outside the lens (Low / Medium): a soft dark vignette
// round the lens instead of the blur (no screen copy). Same quad and draw
// order as lens_outside.gdshader.
render_mode unshaded, blend_mix, depth_draw_never, depth_test_disabled, cull_disabled, shadows_disabled, skip_vertex_transform, fog_disabled;

uniform vec2 center = vec2(0.5);
uniform float radius = 0.3;
uniform float depth = 0.032;
uniform float strength = 1.0;
uniform vec2 vignette = vec2(0.35, 0.78);   // darkness at the rim, at 2.2 x the radius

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
	float t = smoothstep(radius, radius * 2.2, d);
	ALBEDO = vec3(0.0);
	ALPHA = mix(vignette.x, vignette.y, t) * strength;
}

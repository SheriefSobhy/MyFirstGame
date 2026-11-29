shader_type spatial;
// Scope attachments (2x / 4x / 8x), inside the lens: a quad just past the
// camera's near plane, drawn after the world (transparent pass, priority
// 100) and before the first-person gun (player.gd puts its materials in the
// transparent pass at priority 101). Inside the lens circle it writes depth,
// so nothing of the gun, the arms or the scope's own body is drawn there:
// the (zoomed) world shows through. It also darkens the lens edge and draws
// the reticle on the screen centre (where the bullets go). Outside the lens
// it draws nothing. player.gd sets center / radius every frame from the
// scope's eyepiece (it sways a little; the reticle stays on the centre).
//  reticle 1: 2x, green circle and dot
//  reticle 2: 4x, red chevron, bullet-drop marks (4, 6, 8) below, side ticks
//  reticle 3: 8x, fine crosshair with mil dots, thick outer posts, red dot
render_mode unshaded, blend_mix, depth_draw_always, cull_disabled, shadows_disabled, skip_vertex_transform, fog_disabled;

uniform vec2 center = vec2(0.5);       // lens centre (screen UV)
uniform float radius = 0.3;            // lens radius, share of the screen height
uniform float depth = 0.032;           // m in front of the camera
uniform int reticle = 1;
uniform float strength = 1.0;          // fades the edge and reticle in
uniform vec2 edge = vec2(0.72, 0.6);   // dark edge: from this share of the radius, darkness
uniform vec3 red : source_color = vec3(1.0, 0.13, 0.06);
uniform vec3 green : source_color = vec3(0.25, 1.0, 0.3);

void vertex() {
	// A quad covering the whole view at `depth` (view space).
	VERTEX = vec3(VERTEX.xy * depth * 4.0, -depth);
}

float seg(vec2 p, vec2 a, vec2 b) {
	vec2 pa = p - a, ba = b - a;
	float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
	return length(pa - ba * h);
}

// A 7-segment digit (mask bits: a top, b top right, c bottom right, d bottom,
// e bottom left, f top left, g middle), p from its centre, y down.
float digit_dist(vec2 p, int mask, float h) {
	float hw = h * 0.28;
	float hh = h * 0.5;
	float d = 1e3;
	if ((mask & 1) != 0) d = min(d, seg(p, vec2(-hw, -hh), vec2(hw, -hh)));
	if ((mask & 2) != 0) d = min(d, seg(p, vec2(hw, -hh), vec2(hw, 0.0)));
	if ((mask & 4) != 0) d = min(d, seg(p, vec2(hw, 0.0), vec2(hw, hh)));
	if ((mask & 8) != 0) d = min(d, seg(p, vec2(-hw, hh), vec2(hw, hh)));
	if ((mask & 16) != 0) d = min(d, seg(p, vec2(-hw, 0.0), vec2(-hw, hh)));
	if ((mask & 32) != 0) d = min(d, seg(p, vec2(-hw, -hh), vec2(-hw, 0.0)));
	if ((mask & 64) != 0) d = min(d, seg(p, vec2(-hw, 0.0), vec2(hw, 0.0)));
	return d;
}

void fragment() {
	float aspect = VIEWPORT_SIZE.x / VIEWPORT_SIZE.y;
	float px = 1.0 / VIEWPORT_SIZE.y;   // one pixel, in screen heights
	vec2 p = (SCREEN_UV - center) * vec2(aspect, 1.0);
	float d = length(p);
	if (d > radius) {
		discard;
	}
	vec2 q = (SCREEN_UV - 0.5) * vec2(aspect, 1.0);   // reticle space: y down, 0 = screen centre
	float r = radius;
	float dark = 0.0;   // black ink
	float glow = 0.0;   // illuminated ink
	vec3 glow_col = red;
	// Line widths in pixels-ish (half widths, screen heights).
	float thin = max(0.0006, px * 0.6);
	float mid = max(0.0011, px * 1.0);
	if (reticle == 1) {
		glow_col = green;
		float ring = abs(length(q) - r * 0.3);
		glow = max(1.0 - smoothstep(mid, mid + px, ring), 1.0 - smoothstep(0.004, 0.004 + px, length(q)));
	} else if (reticle == 2) {
		float s = r * 0.1;
		float chev = min(seg(q, vec2(0.0), vec2(-s, s * 0.95)), seg(q, vec2(0.0), vec2(s, s * 0.95)));
		glow = 1.0 - smoothstep(0.0022, 0.0022 + px, chev);
		// The drop ladder: a stem below the chevron, bars getting shorter, 4 / 6 / 8.
		float ink_d = 1e3;
		ink_d = min(ink_d, seg(q, vec2(0.0, s * 1.6), vec2(0.0, r * 0.62)));
		int masks[3] = int[](102, 125, 127);
		for (int i = 0; i < 3; i++) {
			float y = r * (0.24 + 0.13 * float(i));
			float w = r * (0.12 - 0.025 * float(i));
			ink_d = min(ink_d, seg(q, vec2(-w, y), vec2(w, y)));
			ink_d = min(ink_d, digit_dist(q - vec2(w + r * 0.06, y), masks[i], r * 0.06));
		}
		// Horizontal marks left and right: a line with small ticks.
		for (int k = 0; k < 2; k++) {
			float side = k == 0 ? -1.0 : 1.0;
			ink_d = min(ink_d, seg(q, vec2(side * r * 0.24, 0.0), vec2(side * r * 0.95, 0.0)));
			for (int j = 1; j < 5; j++) {
				float x = side * r * (0.24 + 0.14 * float(j));
				float h = (j % 2 == 0) ? r * 0.045 : r * 0.025;
				ink_d = min(ink_d, seg(q, vec2(x, -h), vec2(x, h)));
			}
		}
		dark = 1.0 - smoothstep(mid, mid + px, ink_d);
	} else {
		float fine = min(abs(q.x), abs(q.y));
		// Thick posts from 0.6 of the radius out: left, right and below.
		float post = 1e3;
		if (abs(q.x) > r * 0.6) {
			post = min(post, abs(q.y) - 0.003);
		}
		if (q.y > r * 0.6) {
			post = min(post, abs(q.x) - 0.003);
		}
		float dots = 1e3;
		for (int i = 1; i < 6; i++) {
			float s = r * 0.1 * float(i);
			dots = min(dots, length(vec2(abs(q.x) - s, q.y)) - 0.0021);
			dots = min(dots, length(vec2(q.x, abs(q.y) - s)) - 0.0021);
		}
		float a = min(min(fine - thin, post), dots);
		dark = 1.0 - smoothstep(0.0, px, a);
		glow = 1.0 - smoothstep(0.0016, 0.0016 + px, length(q));
	}
	float rim = smoothstep(r * edge.x, r, d) * edge.y + smoothstep(r - px * 3.0, r, d) * 0.4;
	vec3 col = vec3(0.0);
	float a = max(rim, dark * 0.92);
	col = mix(col, glow_col, glow);
	a = max(a, glow);
	ALBEDO = col;
	ALPHA = clamp(a, 0.0, 1.0) * strength;
}

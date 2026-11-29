shader_type canvas_item;
// Full-screen scope: black everywhere except a round lens in the middle of
// the screen, a slight dark edge inside the lens and the scope's reticle:
//  0 Sniper's own scope: thin black crosshair
//  1 2x: red dot with a fine duplex cross
//  2 4x: red chevron over a bullet-drop ladder
//  3 8x: fine crosshair with mil-dots, thick outer posts, red centre dot
// hud.gd sets aspect, and radius / reticle for the optic in use.

uniform float aspect = 1.777;   // screen width / height
uniform float radius = 0.46;    // lens radius as a fraction of screen height
uniform int reticle = 0;
uniform vec3 glow = vec3(1.0, 0.12, 0.05);   // illuminated reticle colour

float seg(vec2 p, vec2 a, vec2 b) {
	vec2 pa = p - a, ba = b - a;
	float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
	return length(pa - ba * h);
}

// 1 on a line of half-width w (anti-aliased over ~1 px at 1080p).
float ink(float dist, float w) {
	return 1.0 - smoothstep(w, w + 0.0012, dist);
}

void fragment() {
	vec2 p = (UV - 0.5) * vec2(aspect, 1.0);   // y grows downwards
	float d = length(p);
	float outside = smoothstep(radius - 0.003, radius + 0.003, d);
	float edge = smoothstep(radius * 0.75, radius, d) * 0.45;
	float black = 0.0;   // black reticle ink
	float red = 0.0;     // illuminated ink
	if (reticle == 0) {
		float cross = (abs(p.x) < 0.0012 || abs(p.y) < 0.0012) ? 0.9 : 0.0;
		black = cross * step(0.012, d);   // small gap in the very centre
	} else if (reticle == 1) {
		red = ink(d, 0.0035);
		float lines = max(ink(abs(p.x), 0.0007) * step(0.06, abs(p.y)), ink(abs(p.y), 0.0007) * step(0.06, abs(p.x)));
		float posts = max(ink(abs(p.x), 0.0028) * step(radius * 0.55, abs(p.y)), ink(abs(p.y), 0.0028) * step(radius * 0.55, abs(p.x)));
		black = max(lines, posts) * 0.9;
	} else if (reticle == 2) {
		float chev = min(seg(p, vec2(0.0), vec2(-0.028, 0.026)), seg(p, vec2(0.0), vec2(0.028, 0.026)));
		red = ink(chev, 0.0022);
		float ladder = ink(abs(p.x), 0.0008) * step(0.034, p.y) * step(p.y, 0.2);
		for (int i = 0; i < 5; i++) {
			float y = 0.06 + float(i) * 0.032;
			float half_w = 0.03 - float(i) * 0.005;
			ladder = max(ladder, ink(abs(p.y - y), 0.0008) * step(abs(p.x), half_w));
		}
		float side = ink(abs(p.y), 0.0009) * step(0.05, abs(p.x)) * step(abs(p.x), radius * 0.8);
		black = max(ladder, side) * 0.9;
	} else {
		float fine = max(ink(abs(p.x), 0.0006), ink(abs(p.y), 0.0006));
		float posts = max(ink(abs(p.x), 0.003) * step(radius * 0.6, abs(p.y)), ink(abs(p.y), 0.003) * step(radius * 0.6, abs(p.x)));
		float dots = 0.0;
		for (int i = 1; i < 6; i++) {
			float s = float(i) * 0.042;
			dots = max(dots, ink(length(vec2(abs(p.x) - s, p.y)), 0.0022));
			dots = max(dots, ink(length(vec2(p.x, abs(p.y) - s)), 0.0022));
		}
		black = max(max(fine, posts), dots) * 0.92;
		red = ink(d, 0.0016);
	}
	float a = max(outside, max(edge, black));
	vec3 col = vec3(0.0);
	if (red > 0.0 && outside < 0.5) {
		col = mix(col, glow, red);
		a = max(a, red);
	}
	COLOR = vec4(col, a);
}

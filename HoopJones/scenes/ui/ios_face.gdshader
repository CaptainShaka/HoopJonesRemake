shader_type canvas_item;
// The iPhone OS 3 alert's glossy faces (the box and its buttons): a rounded rectangle with a
// border, a gloss band at the top shading from band_top to band_bottom, then the body shading
// from body_top to body_bottom. Sizes are in game pixels; ios_face.gd keeps `size` up to date.

uniform vec2 size = vec2(100.0, 40.0);
uniform float radius = 8.0;
uniform float border = 2.0;
uniform vec4 border_color : source_color = vec4(1.0, 1.0, 1.0, 0.72);
uniform float band_height = 22.0;
uniform vec4 band_top : source_color = vec4(0.5);
uniform vec4 band_bottom : source_color = vec4(0.3);
uniform vec4 body_top : source_color = vec4(0.0, 0.07, 0.26, 0.81);
uniform vec4 body_bottom : source_color = vec4(0.0, 0.07, 0.26, 0.81);

// Distance from p to the rounded rectangle's edge (negative inside).
float rounded_box(vec2 p, vec2 half_size, float r) {
	vec2 q = abs(p) - half_size + vec2(r);
	return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

void fragment() {
	vec2 p = UV * size;
	float d = rounded_box(p - size * 0.5, size * 0.5, radius);
	float inside = clamp(0.5 - d, 0.0, 1.0);   // one pixel of anti-aliasing
	vec4 fill;
	if (p.y < band_height) {
		fill = mix(band_top, band_bottom, p.y / max(band_height, 0.001));
	} else {
		fill = mix(body_top, body_bottom, (p.y - band_height) / max(size.y - band_height, 0.001));
	}
	// The border: the outermost `border` pixels, drawn over the fill.
	float on_border = clamp(d + border + 0.5, 0.0, 1.0);
	vec4 c = fill;
	c.rgb = mix(c.rgb, border_color.rgb, border_color.a * on_border);
	c.a = mix(c.a, 1.0 - (1.0 - c.a) * (1.0 - border_color.a), on_border);
	COLOR = vec4(c.rgb, c.a * inside);
}
